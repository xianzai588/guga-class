import 'dart:convert';

import '../answer.dart' show fences;
import 'memory_model.dart';

/// 附在系统提示末尾的记忆协议说明；仅完整版且非临时对话时启用。
String memoryProtocolPrompt({required bool autoMemory}) => [
  '记忆规则：当用户明确说「记住…」「以后…」要求记住长期偏好、作息、目标、个人背景或临时任务时（严禁记住课表/考试安排及密码、API Key、学号、身份证号、手机号、具体住址），在回答末尾单独输出一个 json 围栏块：{"memory":[{"category":"preference","text":"简短客观陈述","days":7}]}（category 可选 profile/preference/routine/goal/task；仅 task 可带 days 表示几天后过期；若是在纠正旧记忆可附 "replaces":"旧关键词"）。',
  if (autoMemory)
    '自动记忆已开启：若用户在对话中自然透露了稳定的学习偏好、作息习惯或目标（非课表/考试/敏感信息），可在回答末尾附一个 json 围栏块 {"memory_candidates":[{"category":"preference","text":"简短客观陈述"}]}，本地会筛选去重后再决定是否保存。',
].join('\n');

bool _isMemoryJsonBlock(String body) {
  final trimmed = body.trim();
  if (!trimmed.startsWith('{')) return false;
  return RegExp(r'"(?:memory|memory_candidates)"\s*:').hasMatch(trimmed);
}

List<MemoryDraft> _parseList(Object? raw, MemorySource source) {
  final list = raw is List ? raw : (raw is Map ? [raw] : const []);
  final out = <MemoryDraft>[];
  for (final item in list) {
    if (item is! Map) continue;
    final text = item['text'] is String ? (item['text'] as String).trim() : '';
    if (text.isEmpty) continue;
    final category =
        MemoryCategory.byName(item['category'] as String?) ??
        MemoryCategory.preference;
    final days = switch (item['days']) {
      final int n => n,
      final num n => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };
    final replaces = item['replaces'] is String
        ? (item['replaces'] as String).trim()
        : null;
    out.add(
      MemoryDraft(
        category: category,
        text: text,
        source: source,
        days: days,
        replaces: replaces?.isEmpty == true ? null : replaces,
      ),
    );
  }
  return out;
}

/// 解析回复里的手动 `memory` 提案与（当 [allowAuto] 为真时的）自动 `memory_candidates`。
/// 遇到坏 JSON 或缺字段静默忽略，绝不让整条回答失败。
({List<MemoryDraft> manual, List<MemoryDraft> auto}) parseMemoryPayloads(
  String text, {
  required bool allowAuto,
}) {
  final manual = <MemoryDraft>[];
  final auto = <MemoryDraft>[];
  final candidates = <String>[
    for (final m in fences.allMatches(text))
      if (['json', ''].contains(m[1]!.trim().toLowerCase())) m[2]!.trim(),
    if (_isMemoryJsonBlock(text)) text.trim(),
  ];
  for (final block in candidates) {
    if (!_isMemoryJsonBlock(block)) continue;
    try {
      final data = jsonDecode(block);
      if (data is! Map) continue;
      if (data.containsKey('memory')) {
        manual.addAll(_parseList(data['memory'], MemorySource.manual));
      }
      if (allowAuto && data.containsKey('memory_candidates')) {
        auto.addAll(_parseList(data['memory_candidates'], MemorySource.auto));
      }
    } on FormatException {
      continue;
    }
  }
  return (manual: manual, auto: auto);
}

/// 隐藏回复里纯记忆提案的 json 围栏块，避免原样暴露给用户；含 courses/exams 的变动块保持不动。
String withoutMemoryPayload(String text) {
  var result = text;
  final matches = fences.allMatches(text).toList().reversed;
  for (final m in matches) {
    final lang = m[1]!.trim().toLowerCase();
    final body = m[2]!.trim();
    if (!['json', ''].contains(lang) || !_isMemoryJsonBlock(body)) continue;
    if (RegExp(r'"(?:courses|exams)"\s*:').hasMatch(body)) continue;
    result = (result.substring(0, m.start) + result.substring(m.end)).trim();
  }
  if (_isMemoryJsonBlock(result) &&
      !RegExp(r'"(?:courses|exams)"\s*:').hasMatch(result)) {
    return '';
  }
  return result;
}
