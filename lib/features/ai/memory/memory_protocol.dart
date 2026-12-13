import 'dart:convert';

import '../answer.dart' show fences;
import 'memory_model.dart';

const _maxProtocolPayloadBytes = 32 * 1024;
const _maxDraftsPerReply = 16;
const _maxTextLength = 240;
const _maxShortFieldLength = 80;
const _maxJsonDepth = 6;

/// 附在系统提示末尾的记忆协议说明；仅完整版且通过 MemoryPolicy 检查后启用。
String memoryProtocolPrompt({
  required bool autoMemory,
  bool nativeMemoryTools = false,
}) => [
  if (nativeMemoryTools)
    '记忆工具：必要时可调用 search_memories、get_memory、list_memory_paths、read_memory_path 检索历史记忆；当用户明确说「记住…」「以后…」或纠正偏好时，优先调用 update_memory 或 forget_memory。工具不可用时使用以下兼容协议，工具已执行时不要重复输出。',
  '记忆规则：当用户明确说「记住…」「以后…」要求记住长期偏好、作息、目标、个人背景、学科主题或临时任务时（严禁记住课表/考试安排及密码、API Key、学号、身份证号、手机号、具体住址），在回答末尾单独输出一个 json 围栏块：{"memory":[{"type":"user","category":"preference","path":"user/preferences","scope":"global","text":"简短客观陈述","days":7}]}（category 可选 profile/preference/routine/goal/task/topic/event/project；scope 可选 global/workspace/session；仅 task/event 或短期记忆可带 days；若是在纠正旧记忆可附 "replaces":"旧关键词"）。',
  if (autoMemory)
    '自动记忆已开启：先正常回应用户，再附内部协议，不要只回复 JSON。text 必须逐字摘录用户原文中的完整陈述句，仅当用户在自然对话中明确表达稳定的个人背景、学习偏好、作息习惯、目标或阶段进展（排除模型推测、假设场景、第三方人物、文章引用与敏感信息）时，可在回答末尾附 {"memory_candidates":[{"type":"user","category":"preference","path":"user/preferences","scope":"global","text":"简短客观陈述","confidence":0.85}]}，本地会严格筛选与去重。',
].join('\n');

bool _isMemoryJsonBlock(String body) {
  final trimmed = body.trim();
  if (!trimmed.startsWith('{')) return false;
  return RegExp(r'"(?:memory|memory_candidates)"\s*:').hasMatch(trimmed);
}

bool _exceedsDepth(Object? value, int depth) {
  if (depth > _maxJsonDepth) return true;
  if (value is List) {
    if (value.length > _maxDraftsPerReply * 2) return true;
    for (final e in value) {
      if (_exceedsDepth(e, depth + 1)) return true;
    }
  } else if (value is Map) {
    if (value.length > 32) return true;
    for (final e in value.values) {
      if (_exceedsDepth(e, depth + 1)) return true;
    }
  }
  return false;
}

String? _readShortString(Map item, String key) {
  final raw = item[key];
  if (raw == null) return null;
  if (raw is! String) return null;
  final s = raw.trim();
  if (s.isEmpty || s.length > _maxShortFieldLength) return null;
  return s;
}

class MemoryProtocolParseResult {
  const MemoryProtocolParseResult({
    required this.manual,
    required this.auto,
    this.droppedCount = 0,
  });

  final List<MemoryDraft> manual;
  final List<MemoryDraft> auto;
  final int droppedCount;
}

({List<MemoryDraft> items, int dropped}) _parseList(
  Object? raw,
  MemorySource source, {
  String? workspaceId,
}) {
  if (raw is! List && raw is! Map) {
    return (items: const [], dropped: 1);
  }
  final list = raw is List ? raw : [raw];
  final out = <MemoryDraft>[];
  var dropped = 0;

  for (final item in list) {
    if (out.length >= _maxDraftsPerReply) {
      dropped++;
      continue;
    }
    if (item is! Map) {
      dropped++;
      continue;
    }
    // 拒绝未知操作字段（防止模型借 JSON 协议注入非法 op）
    if (item.containsKey('op')) {
      final op = item['op'];
      if (op is! String || !const {'add', 'replace', 'update'}.contains(op)) {
        dropped++;
        continue;
      }
    }
    final rawText = item['text'];
    if (rawText is! String) {
      dropped++;
      continue;
    }
    final text = rawText.trim();
    if (text.isEmpty || text.length > _maxTextLength) {
      dropped++;
      continue;
    }

    // 严格校验 category，拒绝非法未知类别（单条局部降级，不影响其他合法条目）
    final rawCat = item['category'];
    final MemoryCategory? category;
    if (rawCat == null) {
      category = MemoryCategory.preference;
    } else if (rawCat is String) {
      category = MemoryCategory.byName(rawCat);
    } else {
      category = null;
    }
    if (category == null) {
      dropped++;
      continue;
    }

    // 校验可选 type
    MemoryType? type;
    if (item['type'] != null) {
      if (item['type'] is! String) {
        dropped++;
        continue;
      }
      type = MemoryType.byName(item['type'] as String);
      if (type == null) {
        dropped++;
        continue;
      }
    }

    // 校验可选 scope
    var scope = MemoryScope.global;
    if (item['scope'] != null) {
      if (item['scope'] is! String) {
        dropped++;
        continue;
      }
      final parsedScope = MemoryScope.byName(item['scope'] as String);
      if (parsedScope == null) {
        dropped++;
        continue;
      }
      scope = parsedScope;
    }

    // 校验可选 days
    int? days;
    if (item['days'] != null) {
      final rawDays = item['days'];
      if (rawDays is int) {
        days = rawDays;
      } else if (rawDays is num &&
          rawDays.isFinite &&
          rawDays == rawDays.truncate()) {
        days = rawDays.toInt();
      } else if (rawDays is String) {
        days = int.tryParse(rawDays.trim());
      } else {
        dropped++;
        continue;
      }
      if (days == null || days < 1 || days > 365) {
        dropped++;
        continue;
      }
    }

    // 校验可选 confidence
    double? confidence;
    if (item['confidence'] != null) {
      final rawConf = item['confidence'];
      if (rawConf is! num || !rawConf.isFinite || rawConf < 0 || rawConf > 1) {
        dropped++;
        continue;
      }
      confidence = rawConf.toDouble();
    }

    out.add(
      MemoryDraft(
        category: category,
        type: type,
        path: _readShortString(item, 'path'),
        scope: scope,
        workspaceId: scope == MemoryScope.workspace ? workspaceId : null,
        text: text,
        subject: _readShortString(item, 'subject'),
        semanticKey: _readShortString(item, 'key'),
        semanticValue: _readShortString(item, 'value'),
        qualifier: _readShortString(item, 'qualifier'),
        confidence: confidence,
        source: source,
        days: days,
        replaces: _readShortString(item, 'replaces'),
        reason: _readShortString(item, 'reason'),
      ),
    );
  }
  return (items: out, dropped: dropped);
}

/// 解析回复里的手动 `memory` 提案与（当 [allowAuto] 为真时的）自动 `memory_candidates`。
/// 逐字段严格校验类型、长度与嵌套深度；单条错误局部降级，绝不让整条回答失败。
({List<MemoryDraft> manual, List<MemoryDraft> auto}) parseMemoryPayloads(
  String text, {
  required bool allowAuto,
  String? workspaceId,
}) {
  final res = parseMemoryPayloadsDetailed(
    text,
    allowAuto: allowAuto,
    workspaceId: workspaceId,
  );
  return (manual: res.manual, auto: res.auto);
}

MemoryProtocolParseResult parseMemoryPayloadsDetailed(
  String text, {
  required bool allowAuto,
  String? workspaceId,
}) {
  final manual = <MemoryDraft>[];
  final auto = <MemoryDraft>[];
  var dropped = 0;

  final candidates = <String>[
    for (final m in fences.allMatches(text))
      if (['json', ''].contains(m[1]!.trim().toLowerCase())) m[2]!.trim(),
    if (_isMemoryJsonBlock(text)) text.trim(),
  ];
  for (final block in candidates) {
    if (!_isMemoryJsonBlock(block)) continue;
    if (utf8.encode(block).length > _maxProtocolPayloadBytes) {
      dropped++;
      continue;
    }
    try {
      final data = jsonDecode(block);
      if (data is! Map || _exceedsDepth(data, 0)) {
        dropped++;
        continue;
      }
      if (data.containsKey('memory')) {
        final parsed = _parseList(
          data['memory'],
          MemorySource.manual,
          workspaceId: workspaceId,
        );
        manual.addAll(parsed.items);
        dropped += parsed.dropped;
      }
      if (allowAuto && data.containsKey('memory_candidates')) {
        final parsed = _parseList(
          data['memory_candidates'],
          MemorySource.auto,
          workspaceId: workspaceId,
        );
        auto.addAll(parsed.items);
        dropped += parsed.dropped;
      }
    } on FormatException {
      dropped++;
      continue;
    }
  }
  return MemoryProtocolParseResult(
    manual: manual,
    auto: auto,
    droppedCount: dropped,
  );
}

/// 隐藏回复里纯记忆提案的 json 围栏块，避免原样暴露给用户或落盘至会话正文；
/// 含 courses/exams 的变动块保持不动（若混在同一对象里，仅剥离 memory/memory_candidates 字段）。
String withoutMemoryPayload(String text) {
  var result = text;
  final matches = fences.allMatches(text).toList().reversed;
  for (final m in matches) {
    final lang = m[1]!.trim().toLowerCase();
    final body = m[2]!.trim();
    if (!['json', ''].contains(lang) || !_isMemoryJsonBlock(body)) continue;
    if (RegExp(r'"(?:courses|exams)"\s*:').hasMatch(body)) {
      // 混合块：仅移除 memory/memory_candidates 字段，保留 courses/exams
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final cleaned = Map<String, dynamic>.from(decoded)
            ..remove('memory')
            ..remove('memory_candidates');
          final replacement = '```json\n${jsonEncode(cleaned)}\n```';
          result =
              result.substring(0, m.start) +
              replacement +
              result.substring(m.end);
          continue;
        }
      } on FormatException {
        // 非法混合块整体丢弃。
      }
    }
    result = (result.substring(0, m.start) + result.substring(m.end)).trim();
  }
  final marker = RegExp(
    r'"(?:memory|memory_candidates)"\s*:',
  ).firstMatch(result);
  if (marker != null) {
    final start = result.lastIndexOf('{', marker.start);
    if (start >= 0) {
      try {
        final obj = jsonDecode(result.substring(start)) as Map;
        obj.remove('memory');
        obj.remove('memory_candidates');
        return (result.substring(0, start) +
                (obj.isEmpty ? '' : jsonEncode(obj)))
            .trimRight();
      } catch (_) {
        final fence = result.lastIndexOf('\x60\x60\x60', start);
        return result.substring(0, fence >= 0 ? fence : start).trimRight();
      }
    }
  }
  return result;
}

/// 流式输出期间隐藏已完成及尚未闭合的内部记忆协议围栏块，避免流式阶段泄漏内部协议 JSON。
String stripStreamingMemoryProtocol(String text) {
  final stripped = withoutMemoryPayload(text);
  // 检查尾部是否存在尚未闭合的 ```json / ``` 围栏且包含 memory/memory_candidates 关键字
  final openFence = RegExp(
    r'```(?:json)?[ \t]*\r?\n([\s\S]*)$',
    caseSensitive: false,
  ).firstMatch(stripped);
  if (openFence != null) {
    final tail = openFence.group(1) ?? '';
    final isClosed = RegExp(r'^```[ \t]*\r?$', multiLine: true).hasMatch(tail);
    if (!isClosed) {
      final trimmedTail = tail.trim();
      final looksLikeMemory =
          RegExp(r'"(?:memory|memory_candidates)"\s*:').hasMatch(trimmedTail) ||
          RegExp(r'^\{\s*"memory(?:_candidates)?').hasMatch(trimmedTail);
      final looksLikeSchedule = RegExp(
        r'"(?:courses|exams)"\s*:',
      ).hasMatch(trimmedTail);
      if (looksLikeMemory && !looksLikeSchedule) {
        return stripped.substring(0, openFence.start).trimRight();
      }
    }
  }
  return stripped;
}

bool explicitMemoryIntent(String text) =>
    RegExp(
      r'^(?:请|麻烦你)?(?:帮我|你)?(?:记住|记一下|记下|帮我记|以后都|别忘了|更新我的偏好|保存到记忆)(?!吗|了吗|了没|不要|别)(?=.+)',
    ).hasMatch(text.trim()) &&
    !RegExp(r'[?？]|不要记|别记|不用记|记住了吗|记住了什么|记住的').hasMatch(text);

/// 只接收用户亲口陈述的完整分句，不能通过截去否定词改变原意。
bool supportedByUser(String candidate, String userText) =>
    evidenceQuote(candidate, userText) != null;
String? evidenceQuote(String candidate, String userText) {
  if (RegExp(
    r'假如|如果|假设|例如|比如|据说|同学说|他说|她说|引用|小说|不要记|别记|不用记|[“”「」"？?]',
  ).hasMatch(userText)) {
    return null;
  }
  String clean(String s) => s.trim().replaceAll(RegExp(r'[。！!，,；;]+$'), '');
  final fact = clean(candidate);
  if (fact.length < 4) return null;
  for (final part in userText.split(RegExp(r'[。！!；;\n]'))) {
    final statement = clean(part);
    if (statement == fact || statement == '我$fact') return part.trim();
  }
  return null;
}

MemoryDraft groundedDraft(
  MemoryDraft d,
  String sessionId, {
  String? quote,
  bool periodic = false,
  DateTime? now,
}) => MemoryDraft(
  category: d.category,
  text: d.text,
  source: periodic ? MemorySource.periodic : MemorySource.auto,
  type: d.type,
  scope: d.scope,
  workspaceId: d.workspaceId,
  confidence: d.confidence,
  days: d.days,
  evidence: MemoryEvidence(
    sessionId: sessionId,
    timestamp: (now ?? DateTime.now()).millisecondsSinceEpoch,
    quote: quote ?? d.text,
  ),
);

/// 只把输入框原文作为授权和证据，附件与模型输出不能授予手动写权限。
({List<MemoryDraft> manual, List<MemoryDraft> auto}) authorizedMemoryPayloads(
  String reply, {
  required String userText,
  required bool allowAuto,
  required String workspaceId,
}) {
  final parsed = parseMemoryPayloads(
    reply,
    allowAuto: allowAuto,
    workspaceId: workspaceId,
  );
  return (
    manual: explicitMemoryIntent(userText)
        ? parsed.manual
        : const <MemoryDraft>[],
    auto: parsed.auto.where((d) => supportedByUser(d.text, userText)).toList(),
  );
}

String emptyReplyFallback({
  required int savedCount,
  required int pendingConfirmations,
  required bool hadMemoryPayload,
}) {
  if (savedCount > 0) return '已保存 $savedCount 条记忆。';
  if (pendingConfirmations > 0) return '请确认下方的记忆变更。';
  if (hadMemoryPayload) return '这条信息没有保存到长期记忆。';
  return '这次没有可显示的回复。';
}
