// 追加在旧逐轮表末尾。reportedInputTokens 复用旧列，避免改变已有列的位置。
const evalUsageFields = [
  'estimatedInputTokens',
  'reportedOutputTokens',
  'cacheReadTokens',
  'cacheWriteTokens',
  'usageRequests',
  'reportedRequests',
  'cacheComparableRequests',
  'cacheComparableInputTokens',
  'cacheComparableReadTokens',
  'cacheAnomalies',
  'cacheHitRate',
  'requestUsage',
];

// 评测输入和汇总共用同一套 CSV 转义。
Iterable<List<String>> evalCsvRows(String csv) sync* {
  final row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i <= csv.length; i++) {
    final c = i < csv.length ? csv[i] : '\n';
    if (c == '"') {
      if (quoted && i + 1 < csv.length && csv[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (c == ',' || c == '\n' || c == '\r')) {
      row.add(field.toString().trim());
      field.clear();
      if (c != ',') {
        if (row.any((v) => v.isNotEmpty)) yield List.of(row);
        row.clear();
      }
    } else {
      field.write(c);
    }
  }
  if (quoted) throw const FormatException('CSV 引号未闭合');
}

String evalCsvRow(Iterable<Object> fields) =>
    fields.map((v) => '"${v.toString().replaceAll('"', '""')}"').join(',');

/// 一个 id 是独立任务。换会话只清空历史，任务间不共享记忆。
class EvalCase {
  EvalCase(this.questions, {this.starts = const {}, this.memory = false});
  final List<String> questions;
  final Set<int> starts;
  final bool memory;
}

Map<String, EvalCase> evalCases(
  List<List<String>> rows,
  Map<String, String> expected,
) {
  if (rows.isEmpty) throw const FormatException('CSV 为空');
  final header = rows.first;
  if (!header.contains('id') || !header.contains('question')) {
    throw const FormatException('必须包含 id 和 question 列');
  }
  final seen = <String>{};
  final result = <String, EvalCase>{};
  for (final (i, row) in rows.skip(1).indexed) {
    String read(String name) {
      final index = header.indexOf(name);
      return index < 0 ? '' : row.elementAtOrNull(index) ?? '';
    }

    final id = read('id');
    final question = read('question');
    final line = '第 ${i + 2} 行';
    if (!RegExp(
          r'^[\p{L}\p{N}_-][\p{L}\p{N}_.-]{0,95}$',
          unicode: true,
        ).hasMatch(id) ||
        !seen.add(id.toLowerCase()) ||
        question.isEmpty) {
      throw FormatException('$line id 无效、重复或缺少问题');
    }
    if (header.contains('expect_visual')) {
      final value = read('expect_visual').toLowerCase();
      if (!{'yes', 'maybe', 'no'}.contains(value)) {
        throw FormatException('$line expect_visual 必须为 yes、maybe 或 no');
      }
      expected[id] = value;
    }
    final questions = [
      for (final q in read('前置问题').split('|'))
        if (q.trim().isNotEmpty) q.trim(),
      question,
    ];
    final memory = read('记忆').toLowerCase();
    if (!{'', 'yes', 'no'}.contains(memory)) {
      throw FormatException('$line 记忆必须为 yes、no 或空');
    }
    final starts = <int>{};
    if (read('新会话').isNotEmpty) {
      for (final value in read('新会话').split('|')) {
        final turn = int.tryParse(value.trim(), radix: 10);
        if (turn == null ||
            turn < 2 ||
            turn > questions.length ||
            !starts.add(turn)) {
          throw FormatException('$line 新会话须用 | 分隔不重复的轮号（从第 2 轮起）');
        }
      }
    }
    result[id] = EvalCase(questions, starts: starts, memory: memory == 'yes');
  }
  return result;
}
