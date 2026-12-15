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

  // 自动补图只在单一函数时进行。模型已经提供对照图时，逐式核对。
  static _Curve? read(String task, String prose) =>
      _readAll(task, prose)?.values.singleOrNull;

  static Map<String, _Curve>? _readAll(String task, String prose) {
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
    final curves = <String, _Curve>{};
    final maxAbs = math.max(lo.abs(), hi.abs()).toDouble();
    for (final m in _formula.allMatches(text)) {
      final name = m[1]!;
      if ((m[2] != null && m[2] != variable) || name == variable) return null;
      final rhs = m[3]!
          .trim()
          .replaceFirst(RegExp(r'\s+[\u3400-\u9fff]{3,}$'), '')
          .replaceFirst(RegExp(r'[.。]$'), '');
      final body = _parse(rhs, variable);
      if (body == null) return null;
      final previous = curves[name];
      if (previous != null &&
          body.indexed.any((e) => !_same(e.$2, previous.coefficients[e.$1]))) {
        return null;
      }
      final bound = body.reversed.fold<double>(
        0,
        (b, c) => b * maxAbs + c.abs(),
      );
      if (!bound.isFinite || bound > 1e6) return null;
      curves[name] = _Curve(name, variable, body, lo, hi);
      if (curves.length > 3) return null;
    }
    if (curves.isEmpty) return null;
    for (final item in _point.allMatches(text)) {
      final x = num.parse(item[2]!);
      final answer = curves[item[1]];
      if (answer == null ||
          x < lo ||
          x > hi ||
          !_same(answer._value(x), num.parse(item[3]!))) {
        return null;
      }
    }
    return curves;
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
    final curves = _readAll(task, prose);
    if (curves == null) {
      // 正文与题面可分别解析，但合在一起不能得到同一个关系。
      return _readAll(task, '') == null && _readAll('', prose) == null;
    }
    final main = curves.values.first;
    if (main.lo != range[0] || main.hi != range[1]) return false;
    final fns = (props['fns'] as List).cast<Map>();
    if (fns.length < curves.length) return false;
    // 标注原函数名时必须是该条曲线与原式一致。对照线需要能独立辨认，
    // 不能让不同曲线各对上几个采样点就算主曲线正确。
    final labels = <String>{};
    final named = <String, int>{};
    for (final (index, fn) in fns.indexed) {
      final label = (fn['label'] as String? ?? '').replaceAll(
        RegExp(r'\s+'),
        '',
      );
      if (fns.length > 1 && (label.isEmpty || !labels.add(label))) return false;
      final lhs = label.split('=').first;
      for (final curve in curves.values) {
        if (lhs == curve.name || lhs == '${curve.name}(${curve.variable})') {
          if (named.containsKey(curve.name)) return false;
          named[curve.name] = index;
        }
      }
    }
    bool agreesWith(_Curve curve, int index) {
      for (int i = 0; i <= 16; i++) {
        final x = curve.lo + (curve.hi - curve.lo) * i / 16;
        final v = _evaluator(doc, x).evaluate(fns[index]['y']);
        if (v is! num || !_same(v, curve._value(x))) return false;
      }
      return true;
    }

    final available = {for (var i = 0; i < fns.length; i++) i}
      ..removeAll(named.values);
    for (final curve in curves.values) {
      final fixed = named[curve.name];
      final choices = fixed == null ? available : {fixed};
      final index = choices.where((i) => agreesWith(curve, i)).firstOrNull;
      if (index == null) return false;
      available.remove(index);
      // 渲染器将省略 y 的点绑定到首条曲线。主线在后时不能让动点沿对照线移动。
      if (curve == main &&
          index != 0 &&
          ((props['points'] as List?) ?? const []).any(
            (p) => !(p as Map).containsKey('y'),
          )) {
        return false;
      }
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
