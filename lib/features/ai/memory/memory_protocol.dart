import 'dart:convert';

import '../answer.dart' show fences;
import 'memory_filter.dart'
    show containsForbiddenMemory, containsSensitiveMemory, isLiveMemory;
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
    '自动记忆已开启：先正常回应用户，再附内部协议，不要只回复 JSON。仅当用户在自然对话中明确表达稳定的个人背景、带条件/适用范围的学习或工具偏好、作息习惯、目标或阶段进展（排除模型推测、假设场景、第三方人物、文章引用与敏感信息）时，可从同一句话拆分提取多条独立事实并在回答末尾附 {"memory_candidates":[{"type":"user","category":"preference","path":"user/preferences","scope":"global","text":"简短客观且保留适用条件/范围的陈述","confidence":0.85}]}，本地会结合用户原文证据严格核验与去重。提炼时沿用原文的重要词、时间、范围和条件，不新增身份或专业词；“明年”等相对时间必须原样保留，不换算成公历年份；作息保留“晚上 11 点半前”等完整时间边界。',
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

const automaticCandidatePrompt =
    '自然提到本人长期背景、讲解偏好、习惯、目标或进展时，正常回答后另附一个 json 围栏 '
    '{"memory_candidates":[{"category":"preference","text":"逐字完整摘录本轮用户的第一人称陈述","scope":"workspace"}]}。'
    'category 选 profile/preference/routine/goal/topic/project。保留条件，排除转述、否定、假设、临时要求、剧情、实时安排和隐私。不确定就省略。'
    '不为自动记忆调用工具，不声称已保存。明确要求记忆操作时只用工具提议，须确认。';

final _explicitRequest = RegExp(
  r'^(?:(?:请|麻烦你)?(?:帮我|你)?(?:记住|记一下|记下|帮我记|以后都|别忘了|更新我的偏好|保存到记忆)(?!吗|了吗|了没|不要|别)|(?:please\s+)?remember\s+(?:that\s+)?)(?=.+)',
  caseSensitive: false,
);

bool explicitMemoryIntent(String text) =>
    _explicitRequest.hasMatch(text.trim()) &&
    !RegExp(r'[?？]|不要记|别记|不用记|记住了吗|记住了什么|记住的').hasMatch(text);

final _negationPattern = RegExp(
  r'不(?!仅|过|但|论|管|如|少|错|止|同|妨|然|断|停|懈|易)|没(?:有|用|去|做|在|想)|从不|从来不|讨厌|拒绝|避开|别',
);
final _asciiAnchorPattern = RegExp(r'[A-Za-z][A-Za-z0-9+#._-]*|\d+(?:\.\d+)?');
final _summaryFillerPattern = RegExp(
  r'用户|平时|基本|主要|优先|一般|通常|习惯|喜欢|偏向|偏好|使用|采用|进行|任务|场景|的时候|时候|作为|用来|用于|只在|只有|仅在|仅有|仅|只|才|都|的|了|会|在|做|用|写|刷|学|看|去|时|和|与|及|对|把|将|是',
);
final _optOutPattern = RegExp(
  r'不要记|别记|不用记|请勿记录|不允许记|不保存|不要保存|别保存|'
  r"\b(?:don['’]t|do not|never)\s+(?:remember|save|store|retain|record)\b",
  caseSensitive: false,
);
final _ungroundedSentencePattern = RegExp(
  r'假如|如果|假设|例如|比如|据说|同学说|室友|朋友说|他说|她说|引用|小说|[“”「」"？?]|'
  r'^(?:我的?)?(?:朋友|同事|同学|家人|哥哥|姐姐|弟弟|妹妹|老师|父母)(?:说|的|喜欢|想|要|习惯|觉得|希望|打算|计划)|'
  r'\b(?:if I|suppose|fictional|pretend|role[- ]?play|imagine|he said|she said|they said)\b|'
  r'^\s*(?:he|she|they|my\s+(?:friend|roommate|classmate|colleague|sibling|mother|father|brother|sister))\b',
  caseSensitive: false,
);

Set<String> _asciiAnchors(String text) => {
  for (final m in _asciiAnchorPattern.allMatches(text))
    m.group(0)!.toLowerCase(),
};

List<String> _cjkSegments(String text) {
  final stripped = text
      .replaceAll(_asciiAnchorPattern, ' ')
      .replaceAll(_summaryFillerPattern, ' ');
  return [
    for (final m in RegExp(r'[\u4e00-\u9fff]{2,}').allMatches(stripped))
      m.group(0)!,
  ];
}

bool _clauseSupportsFact(
  String clause,
  Set<String> factAscii,
  List<String> factCjk,
  bool factNegated,
) {
  if (_negationPattern.hasMatch(clause) != factNegated) return false;
  // 词袋重叠不能证明“谁对谁做了什么”。纯英文只走整句或分句的
  // 精确对齐；中英混排按原文顺序检查每个实体，不允许部分命中。
  if (factCjk.isEmpty) return false;
  final ascii = _asciiAnchorPattern.allMatches(clause).iterator;
  for (final anchor in factAscii) {
    do {
      if (!ascii.moveNext()) return false;
    } while (ascii.current[0]!.toLowerCase() != anchor);
  }
  var position = 0;
  for (final seg in factCjk) {
    final hit = clause.indexOf(seg, position);
    if (hit < 0) return false;
    position = hit + seg.length;
  }
  final totalEvidence = factAscii.length + factCjk.length;
  if (totalEvidence >= 2) return true;
  return factCjk.first.length >= 4;
}

// 只在整条事实能与同一原分句对齐时接受这些等价写法。核验后仍返回原句。
final _clockTime = RegExp(
  r'(晚上|晚间|早上|上午)?(\d{1,2})(?:点(半|[0-5]?\d分?)?|[:：]([0-5]\d))(之前|以前|前|之后|以后|后)?',
);
final _relativeYear = RegExp(r'今年|明年|后年|[12]\d{3}年');
final _examGoal = RegExp(
  r'^(?:计划|准备)于?(今年|明年|后年|[12]\d{3}年)参加([\u4e00-\u9fff]{1,16}专业)考研$',
);
final _grade = RegExp(r'大[一二三四五]|研[一二三]|本科生|硕士生|博士生');
final _correction = RegExp(r'改用|改为|换成|不再(?:使)?用');

String _factForm(String text, DateTime? spokenAt) {
  var result = text
      .replaceAll(RegExp(r'\s+'), '')
      .toLowerCase()
      .replaceFirst(RegExp(r'^(?:记住[，,])?(?:用户|我)(?:是)?'), '')
      .replaceAll('专业本科生', '本科生')
      .replaceAll('研究生入学考试', '考研')
      .replaceAll('入睡', '睡觉')
      // 只调整完整目标的语序，年份和专业仍需逐字匹配。
      .replaceFirstMapped(_examGoal, (m) => '准备${m[1]}考研${m[2]}');
  if (spokenAt != null) {
    result = result.replaceAllMapped(_relativeYear, (m) {
      final offset = const ['今年', '明年', '后年'].indexOf(m[0]!);
      return offset < 0 ? m[0]! : '${spokenAt.year + offset}年';
    });
  }
  result = result.replaceAllMapped(_clockTime, (m) {
    var hour = int.parse(m[2]!);
    if (hour > 23) return m[0]!;
    if (m[1] == '晚上' || m[1] == '晚间') {
      // “晚上 11 点半”和“晚上 23:30”表示同一时刻。
      if (hour < 1 || (hour >= 12 && hour < 18)) return m[0]!;
      if (hour <= 11) hour += 12;
    } else if (m[1] != null && hour >= 12) {
      return m[0]!;
    }
    final min = m[3] == '半'
        ? '30'
        : (m[4] ?? m[3] ?? '00').replaceAll('分', '').padLeft(2, '0');
    final limit = m[5]?.substring(m[5]!.length - 1) ?? '';
    return '$hour:$min$limit';
  });
  return result.replaceFirst(RegExp(r'在(?=\d{1,2}:\d{2}(?:前|后))'), '');
}

// “改用 X，不再用 Y”必须按相同顺序逐段吻合，不能用两个技术词的集合代替。
String _correctionForm(String text) => text
    .replaceAll(',', '，')
    .replaceFirst(RegExp(r'^刷(?=算法题)'), '')
    .replaceAll(RegExp(r'现在(?=改用|改为|换成)'), '')
    .replaceAll(RegExp(r'改为|换成'), '改用')
    .replaceAll('不再使用', '不再用')
    .replaceAll(RegExp(r'了(?=，|$)'), '');

// 先确定主句的施事者。领属结构只有属性本身可以作主语，不能把其后的某个人当成用户。
// 中文省略主语的后续分句由 evidenceQuote 按原有实体顺序校验，自动摘录还要整句一致。
final _selfStatement = RegExp(
  r'^(?:(?:工作日|周末|每天|平时|早上|晚上|通常|一般|一直|现在|\s)*我'
  r'(?:的(?:母语|专业|名字|昵称|目标|项目|偏好|习惯|年级|职业|研究方向|第一语言|家乡|长期计划)|'
  r'(?:是|叫|在|读|学|主修|就读|任职|从事|擅长|准备|希望|打算|计划|已经|工作|研究|偏[爱好向]|喜欢|惯于|习惯|爱|更|常|倾向|平[常时]|每|总|一直|经常|通常|长期|向来|往往|始终|大多|一般|比较|现在|刷|最|周末|睡|早上|晚上|固定|目前|改用|默认))|'
  r"(?:i\b|i['’](?:m|ve)\b|my\s+(?:name|major|native language|first language|goal|project|background|preference|field|job|occupation|focus)\b))",
  caseSensitive: false,
);
final _reported = RegExp(
  r'(?:听|据|转|曾|提到|转告|表示|认为|告诉|问|写).{0,12}(?:说|道|他|她|人家)|说过|这么说|这样说|'
  r'[，,](?:但[是]?|可[是]?|而)?(?:他|她|你|别人|同桌|我(?:的|家))|'
  r"\b(?:i (?:heard|hear|think|guess|read|wrote|told|said|was told)|she|he|they|we|you)\b",
  caseSensitive: false,
);
final _nonAssertion = RegExp(
  r'[\x60“”‘’「」『』"《》]|(?:^|\s)‘?[\x27]|假如|假设|如果|倘若|要是|譬如|例如|比如|据说|引用|转述|原话|台词|扮演|设定|虚构|扮作|模仿|演一|小说|剧情|角色|故事里|举例说|翻译|代入|'
  r'本次|这(?:一次|回|题|次|轮)|仅限|暂时|临时|今天|今晚|这几天|刚刚|昨天|昨日|上周|上一题|本轮|此刻|眼下|只用这次|刚才|过去|曾经|原来|以前|当年|一度|或许|也许|可能|并非|未必|'
  r"\b(?:let['’]s (?:play|act)|in (?:a|the|my) (?:scene|story|script|novel)|the narrator)\b|"
  r'\b(?:suppose|assuming|provided that|if|imagine|pretend|role[- ]?play|fictional|character|quote|quoted|example sentence|translate|used to|previously|once|formerly|today|tonight|this (?:time|answer|chat|session|turn)|for now|maybe|might|would|could|perhaps|temporarily|yesterday|just (?:this|for)|for (?:one|this) (?:turn|answer|round|task|question)|was|were|said|says)\b',
  caseSensitive: false,
);
final _denial = RegExp(
  r'不(?!仅|但|过|同|错|断)|没[有想在]|从未|绝非|讨厌|拒绝|无意|'
  r"\b(?:not|never|no|neither|hardly|none)\b|n['’]t\b",
  caseSensitive: false,
);
final _durable = RegExp(
  r'习惯|喜欢|偏[爱好向]|主修|专业|经常|平[时常]|一直|惯于|一般|通常|总[是爱会]|向来|倾向|长期|最好|默认|每[天晚周次日]|工作日|周末|改[为用成]|目标|项目|进度|已[经完成]|计划|打算|准备|就读|从事|擅长|希望|母语|起床|睡觉|'
  r'^我(?:是|叫|读|学|在读)|'
  r"\b(?:prefer|like|love|enjoy|usually|always|generally|regularly|typically|study|often|learn best|tend to|major|goal|project|background|native language|first language|name|have been|work as|am a|am an)\b|^i['’]m an? ",
  caseSensitive: false,
);

bool declinesMemoryStorage(String text) =>
    _optOutPattern.hasMatch(text) ||
    RegExp(
      r'忘掉|忘记|删除记忆|清空记忆|别存|勿存|禁止保存|\b(?:forget|erase|delete)\b',
      caseSensitive: false,
    ).hasMatch(text);

String? personalEvidence(
  String fact,
  String input,
  DateTime at, {
  bool verbatim = false,
}) {
  if (input.isEmpty ||
      input.length > 8192 ||
      declinesMemoryStorage(input) ||
      containsSensitiveMemory(input) ||
      _nonAssertion.hasMatch(input) ||
      isLiveMemory(fact) ||
      containsForbiddenMemory(fact)) {
    return null;
  }
  final quote = evidenceQuote(fact, input, spokenAt: at);
  if (quote == null ||
      !_selfStatement.hasMatch(quote) ||
      _reported.hasMatch(quote) ||
      verbatim && quote != fact.trim().replaceFirst(RegExp(r'[。！!.]+$'), '') ||
      !_durable.hasMatch(quote) ||
      _denial.hasMatch(quote) ||
      _denial.hasMatch(fact) ||
      isLiveMemory(quote)) {
    return null;
  }
  return quote;
}

/// 保守事实证据核验：支持原文精确匹配以及单句多事实、带条件/范围归纳的保守对齐，
/// 严禁否定反转、跨分句实体拼凑或弱关键词重合，返回用户原始陈述句作为独立证据。
bool supportedByUser(String candidate, String userText) =>
    evidenceQuote(candidate, userText) != null;
String? evidenceQuote(String candidate, String userText, {DateTime? spokenAt}) {
  if (_optOutPattern.hasMatch(userText)) return null;
  String clean(String s) => s.trim().replaceAll(RegExp(r'[.。！!，,；;？?]+$'), '');
  final fact = clean(candidate);
  if (fact.length < 4) return null;
  final lines = userText.replaceAll(RegExp(r'(?<=\.)\s+(?=[A-Z])'), '\n');
  final rawSentences = [
    for (final m in RegExp(r'[^。！!；;\n？?]+[。！!；;\n？?]?').allMatches(lines))
      m.group(0)!.trim(),
  ].where((s) => s.isNotEmpty).toList();
  final sentences = <String>[
    for (final s in rawSentences)
      if (!_ungroundedSentencePattern.hasMatch(s) &&
          !containsForbiddenMemory(s))
        clean(s),
  ].where((s) => s.isNotEmpty).toList();
  if (sentences.isEmpty) return null;
  for (final part in sentences) {
    if (part == fact || part == '我$fact') return part;
  }

  final normalized = _factForm(fact, spokenAt);
  final clock = _clockTime.hasMatch(normalized);
  final year = _relativeYear.hasMatch(normalized);
  final grade = _grade.hasMatch(normalized);
  final correction = _correction.hasMatch(normalized);
  final factNegated = _negationPattern.hasMatch(fact);
  final factAscii = _asciiAnchors(fact);
  final factCjk = _cjkSegments(fact);
  if (factAscii.isEmpty && factCjk.isEmpty) return null;

  for (final sentence in sentences) {
    if (correction &&
        _correctionForm(normalized) ==
            _correctionForm(_factForm(sentence, spokenAt))) {
      return sentence;
    }
    final clauses = sentence
        .split(RegExp(r'[，,]'))
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    for (final clause in clauses) {
      final source = _factForm(clause, spokenAt);
      if (normalized.length >= 4 && normalized == source) return sentence;
      if (correction) {
        if (_correctionForm(normalized) == _correctionForm(source)) {
          return sentence;
        }
        continue;
      }
      if (clock || _clockTime.hasMatch(source)) {
        // 时间方向和半小时都需要精确匹配，禁止“前”被摘要成“后”。
        if (!clock ||
            _clockTime.firstMatch(normalized)?[0] !=
                _clockTime.firstMatch(source)?[0]) {
          continue;
        }
        if (source.replaceFirst('每天', '').replaceFirst('必须', '') ==
                normalized.replaceFirst('每天', '').replaceFirst('必须', '') &&
            (!normalized.contains('每天') || source.contains('每天')) &&
            (!normalized.contains('必须') || source.contains('必须'))) {
          return sentence;
        }
        continue;
      }
      if (grade ||
          year ||
          _relativeYear.hasMatch(source) ||
          _grade.hasMatch(source)) {
        if (source == '准备$normalized' && normalized.length >= 4) {
          return sentence;
        }
        continue;
      }
      if (_clauseSupportsFact(clause, factAscii, factCjk, factNegated)) {
        return sentence;
      }
    }
    if (clauses.length > 1 &&
        !correction &&
        !clock &&
        !year &&
        !grade &&
        !_clockTime.hasMatch(sentence) &&
        !_relativeYear.hasMatch(sentence) &&
        !_grade.hasMatch(sentence)) {
      final perClauseAscii = clauses
          .map(_asciiAnchors)
          .where((s) => s.isNotEmpty)
          .toList();
      final splitTechAnchors = perClauseAscii.length >= 2;
      final uniformPolarity = clauses.every(
        (c) => _negationPattern.hasMatch(c) == factNegated,
      );
      if (!splitTechAnchors &&
          uniformPolarity &&
          _clauseSupportsFact(sentence, factAscii, factCjk, factNegated)) {
        return sentence;
      }
    }
  }
  return null;
}

MemoryDraft groundedDraft(
  MemoryDraft d,
  String sessionId, {
  String? quote,
  String? messageId,
  bool periodic = false,
  DateTime? now,
}) => MemoryDraft(
  category: d.category,
  text: d.text,
  path: d.path,
  source: periodic ? MemorySource.periodic : MemorySource.auto,
  type: d.type,
  scope: d.scope,
  workspaceId: d.workspaceId,
  confidence: d.confidence,
  days: d.days,
  evidence: MemoryEvidence(
    sessionId: sessionId,
    messageId: messageId,
    timestamp: (now ?? DateTime.now()).millisecondsSinceEpoch,
    quote: quote ?? d.text,
  ),
);

/// 用户限定的可见范围不能被提案扩大。期限和路径不得由模型自行指定。
bool withinMemoryRequest(MemoryScope scope, String userText, {int? days}) {
  if (RegExp(
        r'(?:仅|只|限|本次|当前|这次|这个).{0,8}(?:会话|对话|聊天)|不要长期|临时记|\b(?:this|current) (?:chat|conversation|session)\b',
        caseSensitive: false,
      ).hasMatch(userText) &&
      scope != MemoryScope.session) {
    return false;
  }
  if (RegExp(
        r'(?:仅|只|限|本|当前|这学期).{0,8}(?:课表|工作区|学期)|\b(?:this|current) (?:workspace|term|semester)\b',
        caseSensitive: false,
      ).hasMatch(userText) &&
      scope == MemoryScope.global) {
    return false;
  }
  final limit = RegExp(
    r'(?:只记|仅记|保存|保留|有效期|记住)\s*(\d+)\s*天',
  ).firstMatch(userText);
  if (limit != null) return days == int.tryParse(limit[1]!);
  return days == null;
}

/// 明确的记忆动词不是任意写入许可。只认请求本句，避免模型把后面的其他对话也存下来。
/// 如果纠正提案混合了旧上下文，能对应到用户纠正的对象时仅保留本次原话。
String? explicitMemoryText(
  String candidate,
  String userText, {
  DateTime? spokenAt,
}) {
  if (!explicitMemoryIntent(userText)) return null;
  final source = userText
      .trim()
      .replaceFirst(_explicitRequest, '')
      .replaceFirst(RegExp(r'^[\s，,：:]+'), '')
      .split(RegExp(r'[。；;！!\n]'))
      .first
      .trim();
  if (source.isEmpty ||
      _ungroundedSentencePattern.hasMatch(source) ||
      _reported.hasMatch(source) ||
      _nonAssertion.hasMatch(source) ||
      _denial.hasMatch(source) && !_correction.hasMatch(source)) {
    return null;
  }
  final clean = candidate.trim().replaceFirst(RegExp(r'[。！!]+$'), '');
  if (clean.isEmpty) return null;
  if (source == clean ||
      evidenceQuote(clean, source, spokenAt: spokenAt) != null) {
    return candidate;
  }
  if (source.length > _maxTextLength ||
      !_correction.hasMatch(source) ||
      !_correction.hasMatch(clean)) {
    return null;
  }
  final labels = _asciiAnchors(clean);
  if (labels.isNotEmpty && !_asciiAnchors(source).containsAll(labels)) {
    return null;
  }
  if (!_cjkSegments(clean).any((s) => s.length >= 2 && source.contains(s))) {
    return null;
  }
  return source;
}

MemoryDraft? _authorizedManual(
  MemoryDraft d,
  String userText,
  DateTime? spokenAt,
) {
  if (!withinMemoryRequest(d.scope, userText, days: d.days)) return null;
  final text = explicitMemoryText(d.text, userText, spokenAt: spokenAt);
  if (text == null) return null;
  // 语义键、替换目标和额外说明不信任模型，统一由本地归并规则从事实推导。
  return MemoryDraft(
    category: d.category,
    type: d.type,
    scope: d.scope,
    workspaceId: d.workspaceId,
    text: text,
    source: MemorySource.explicit,
    days: d.days,
  );
}

/// 只把输入框原文作为授权和证据，附件与模型输出不能授予手动写权限。
({List<MemoryDraft> manual, List<MemoryDraft> auto}) authorizedMemoryPayloads(
  String reply, {
  required String userText,
  required bool allowAuto,
  required String workspaceId,
  DateTime? spokenAt,
}) {
  final parsed = parseMemoryPayloads(
    reply,
    allowAuto: allowAuto,
    workspaceId: workspaceId,
  );
  return (
    manual: [
      for (final d in parsed.manual)
        if (_authorizedManual(d, userText, spokenAt) case final value?) value,
    ],
    auto: parsed.auto
        .where(
          (d) =>
              withinMemoryRequest(d.scope, userText, days: d.days) &&
              evidenceQuote(d.text, userText, spokenAt: spokenAt) != null,
        )
        .toList(),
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
