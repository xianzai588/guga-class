part of 'visual_evidence.dart';

/// 只解析完整、单变量、有界的多项式。先合并同类项再比较题面、正文和代入值。
/// 不运行模型生成的脚本，不推测自变量、缺失的定义域或未给出的函数。
class _Curve {
  const _Curve(this.name, this.variable, this.coefficients, this.lo, this.hi);

  final String name, variable;
  final List<num> coefficients;
  final num lo, hi;

  static const _real = r'\d{1,7}(?:\.\d{1,6})?';
  static final domain = RegExp(r'[A-Za-z]\s*(?:∈|\\in)\s*(?:\\left\s*)?\[');
  static final _interval = RegExp(
    r'([A-Za-z])\s*∈\s*\[\s*(-?'
    '$_real'
    r')\s*[,，]\s*(-?'
    '$_real'
    r')\s*\]',
  );
  static final _formula = RegExp(
    r'(?<![A-Za-z0-9_])([A-Za-z]{1,6})\s*(?:\(\s*([A-Za-z])\s*\))?\s*=\s*([^,，。；;：:！!?？\n]+)',
  );
  static final _term = RegExp(
    '([+-]?)(?:($_real)'
    r'\*?)?([A-Za-z])(?:\^([0-6]))?|([+-]?)'
    '($_real)',
  );
  static final _point = RegExp(
    r'(?<![A-Za-z0-9_])([A-Za-z]{1,6})\(\s*(-?'
    '$_real'
    r')\s*\)\s*=\s*(-?'
    '$_real'
    r')(?=\s*(?:[,，。；;！!?？\n]|$))',
  );
  static String _normalize(String s) => s
      .replaceAll(RegExp(r'\\(?:[()[\]]|left|right)|\$'), '')
      .replaceAll(RegExp(r'\\(?:cdot|times)|×|·'), '*')
      .replaceAll(r'\in', '∈')
      .replaceAll('−', '-')
      .replaceAll('²', '^2')
      .replaceAll('³', '^3')
      .replaceAllMapped(RegExp(r'\^\{(\d)\}'), (m) => '^${m[1]}');

  static List<num>? _parse(String rhs, String v) {
    if (rhs.length > 160 || RegExp(r'\d\s+\d').hasMatch(rhs)) return null;
    final text = rhs.replaceAll(RegExp(r'\s+'), '');
    final result = List<num>.filled(7, 0);
    var offset = 0;
    while (offset < text.length) {
      final item = _term.matchAsPrefix(text, offset);
      if (item == null || item[3] != null && item[3] != v) return null;
      final sign = (item[1] ?? item[5])!;
      if (offset != 0 && sign.isEmpty) return null;
      final power = item[3] == null ? 0 : int.parse(item[4] ?? '1');
      result[power] +=
          (sign == '-' ? -1 : 1) * num.parse(item[2] ?? item[6] ?? '1');
      offset = item.end;
    }
    return result.skip(1).every((c) => c == 0) ? null : result;
  }

  static bool _same(num a, num b) =>
      a.isFinite &&
      b.isFinite &&
      (a - b).abs() <= 1e-9 * math.max(1, math.max(a.abs(), b.abs()));

  num _value(num x) =>
      coefficients.reversed.fold<num>(0, (acc, c) => acc * x + c);

  static _Curve? read(String task, String prose) {
    final text = _normalize('$task\n$prose');
    final intervals = _interval.allMatches(text).toList();
    if (intervals.isEmpty ||
        intervals.length > 2 ||
        intervals.length != domain.allMatches(text).length) {
      return null;
    }
    final variable = intervals.first[1]!;
    final lo = num.parse(intervals.first[2]!),
        hi = num.parse(intervals.first[3]!);
    if (lo >= hi ||
        hi - lo > 200 ||
        (hi - lo) < 1e-4 ||
        intervals.any(
          (m) =>
              m[1] != variable ||
              num.parse(m[2]!) != lo ||
              num.parse(m[3]!) != hi,
        )) {
      return null;
    }
    _Curve? answer;
    for (final m in _formula.allMatches(text)) {
      final name = m[1]!;
      if ((m[2] != null && m[2] != variable) || name == variable) return null;
      final rhs = m[3]!
          .trim()
          .replaceFirst(RegExp(r'\s+[\u3400-\u9fff]{3,}$'), '')
          .replaceFirst(RegExp(r'[.。]$'), '');
      final body = _parse(rhs, variable);
      if (body == null) return null;
      if (answer != null &&
          (name != answer.name ||
              body.indexed.any(
                (e) => !_same(e.$2, answer!.coefficients[e.$1]),
              ))) {
        return null;
      }
      answer = _Curve(name, variable, body, lo, hi);
    }
    if (answer == null) return null;
    final maxAbs = math.max(lo.abs(), hi.abs()).toDouble();
    final bound = answer.coefficients.reversed.fold<double>(
      0,
      (b, c) => b * maxAbs + c.abs(),
    );
    if (!bound.isFinite || bound > 1e6) return null;
    for (final item in _point.allMatches(text)) {
      final x = num.parse(item[2]!);
      if (item[1] != answer.name ||
          x < lo ||
          x > hi ||
          !_same(answer._value(x), num.parse(item[3]!))) {
        return null;
      }
    }
    return answer;
  }

  static bool agrees(
    GugaUiDocument doc,
    Map<String, dynamic> props,
    String task,
    String prose,
  ) {
    if (!domain.hasMatch(task) && !domain.hasMatch(prose)) return true;
    final range = props['x'] as List;
    for (final m in _interval.allMatches(_normalize(task))) {
      if (num.parse(m[2]!) != range[0] || num.parse(m[3]!) != range[1]) {
        return false;
      }
    }
    final curve = read(task, prose);
    if (curve == null) {
      // 正文与题面可分别解析，但合在一起不能得到同一个关系。
      return read(task, '') == null && read('', prose) == null;
    }
    if (curve.lo != range[0] || curve.hi != range[1]) return false;
    final fns = props['fns'] as List;
    if (fns.length != 1) return false;
    // 对模型曲线做一致性筛查，不能据此宣称经过本地证明。
    for (int i = 0; i <= 16; i++) {
      final x = curve.lo + (curve.hi - curve.lo) * i / 16;
      final v = _evaluator(doc, x).evaluate(fns.single['y']);
      if (v is! num || !_same(v, curve._value(x))) return false;
    }
    return true;
  }

  Object _expr(String ref) {
    final terms = <Object>[];
    for (final (power, c) in coefficients.indexed) {
      if (c == 0) continue;
      if (power == 0) {
        terms.add(c);
        continue;
      }
      final x = {'ref': ref};
      final v = power == 1
          ? x
          : {
              'op': 'pow',
              'args': [x, power],
            };
      terms.add(
        c == 1
            ? v
            : {
                'op': 'mul',
                'args': [c, v],
              },
      );
    }
    return terms.length == 1 ? terms.single : {'op': 'sum', 'args': terms};
  }

  Map<String, dynamic> build() => _compose(
    '函数与取值',
    {'probe': _range(lo, hi, (hi - lo) / 40)},
    [
      {
        'type': 'function_plot',
        'x': [lo, hi],
        'fns': [
          {'label': name, 'y': _expr('x')},
        ],
        'points': [
          {
            'x': {'ref': 'probe'},
            'coords': true,
          },
        ],
        'guides': [
          {
            'x': {'ref': 'probe'},
          },
        ],
      },
      {
        'type': 'metric',
        'label': name,
        'value': _expr('probe'),
        'digits': 6,
        'trimZeros': true,
      },
      {'type': 'slider', 'label': variable, 'bind': 'probe'},
    ],
  );
}
