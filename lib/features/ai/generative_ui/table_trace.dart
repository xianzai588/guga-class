import 'lookup_anchor.dart';

/// 只重放正文表内明确的区间、算式和结果。列的位置、区间次序和长度
/// 由表格决定，不能仅凭输入序列猜测操作方式。
abstract final class TableTrace {
  static final _array = RegExp(r'[\[【]([^\]】\n]+)[\]】]');
  static final _value = RegExp(r'^-?\d{1,8}(?:\.\d{1,16})?$');
  static final _interval = RegExp(
    r'^(?:\[(\d{1,2})\s*[,，]\s*(\d{1,2})\]|(\d{1,2})\s*(?:–|—|~|～|-|\.\.|至)\s*(\d{1,2}))$',
  );
  static final _divider = RegExp(r'^:?-{2,}:?$');
  static final _operand = RegExp(r'(-?\d{1,8}(?:\.\d{1,8})?)\s*([+*/-]|$)\s*');

  static List<String> _fields(String line) =>
      line.replaceAll(RegExp(r'^\||\|$'), '').split('|').map((v) {
        final s = v.trim();
        return s.replaceAllMapped(
          RegExp(r'^(?:\*\*([^*]+)\*\*|\x60([^\x60]+)\x60)$'),
          (m) => m[1] ?? m[2]!,
        );
      }).toList();

  static Map<String, dynamic>? read(String task, String prose) {
    if (!prose.contains('|') || task.length > 12000 || prose.length > 12000) {
      return null;
    }
    final input = _array.allMatches(task).singleOrNull;
    if (input == null) return null;
    final tokens = input[1]!
        .split(RegExp('[,，、]'))
        .map((s) => s.trim())
        .toList();
    if (tokens.length < 2 ||
        tokens.length > 16 ||
        !tokens.every(_value.hasMatch)) {
      return null;
    }
    final items = tokens.map(num.parse).toList();
    final lines = prose.split('\n').map((l) => l.trim()).toList();
    final indices = [
      for (final (i, line) in lines.indexed)
        if (line.contains('|')) i,
    ];
    if (indices.length < 4 ||
        indices.length > 18 ||
        indices.last - indices.first + 1 != indices.length) {
      return null;
    }
    final rows = indices.map((i) => _fields(lines[i])).toList();
    if (rows.any((r) => r.length != 3) || !rows[1].every(_divider.hasMatch)) {
      return null;
    }
    final bounds = rows[2].indexWhere(_interval.hasMatch);
    final result = rows[2].indexWhere(_value.hasMatch);
    if (bounds < 0 || result < 0) return null;
    final expression = 3 - bounds - result;
    final label = rows[0][result];
    if (!RegExp(
      r'^[\p{L}][\p{L}\p{N} ()（）%°·_-]{0,15}$',
      unicode: true,
    ).hasMatch(label)) {
      return null;
    }
    final fromTask = LookupAnchor.requestedIndex(task);
    final fromText = LookupAnchor.requestedIndex(prose);
    if (fromTask != null && fromText != null && fromTask != fromText) {
      return null;
    }
    final base = fromTask ?? fromText;
    final valid = <Map<String, dynamic>>[];
    for (final offset in base == null ? [0, 1] : [base]) {
      final trace = _check(
        rows.skip(2),
        items,
        offset,
        bounds,
        expression,
        result,
        label,
      );
      if (trace != null) valid.add(trace);
    }
    return valid.singleOrNull;
  }

  static Map<String, dynamic>? _check(
    Iterable<List<String>> rows,
    List<num> items,
    int base,
    int bounds,
    int expression,
    int result,
    String label,
  ) {
    final frames = <Map<String, Object>>[], readings = <num>[];
    for (final row in rows) {
      final range = _interval.firstMatch(row[bounds]);
      if (range == null || !_value.hasMatch(row[result])) return null;
      final lo = int.parse(range[1] ?? range[3]!) - base;
      final hi = int.parse(range[2] ?? range[4]!) - base;
      if (lo < 0 || hi >= items.length || lo >= hi) return null;
      final formula = row[expression]
          .replaceAll('×', '*')
          .replaceAll('÷', '/')
          .replaceAll('−', '-');
      if (formula.length > 120) return null;
      var pos = 0;
      String? op;
      num value = items[lo];
      // 仅接收同一种四则运算，逐项核对原始数据。无表达式求值器或脚本入口。
      for (var i = lo; i <= hi; i++) {
        final term = _operand.matchAsPrefix(formula, pos);
        if (term == null || num.parse(term[1]!) != items[i]) return null;
        pos = term.end;
        if (i > lo) {
          final x = items[i];
          value = switch (op) {
            '+' => value + x,
            '-' => value - x,
            '*' => value * x,
            '/' => value / x,
            _ => double.nan,
          };
          if (!value.isFinite || value.abs() > 1e12) return null;
        }
        if (i == hi) {
          if (term[2]!.isNotEmpty || pos != formula.length) return null;
        } else {
          op ??= term[2];
          if (op != term[2] || op!.isEmpty) return null;
        }
      }
      final stated = num.parse(row[result]);
      if ((stated - value).abs() > 1e-10) return null;
      readings.add(value);
      frames.add({
        'range': [lo, hi],
        'note': '${row[bounds]}   ${row[expression]} = ${row[result]}',
      });
    }
    return {
      'kind': 'steps',
      'title': '逐行对照',
      'items': items,
      'indexFrom': base,
      'frames': frames,
      'metrics': {label: readings},
    };
  }
}
