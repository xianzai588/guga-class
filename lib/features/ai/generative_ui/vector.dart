part of 'expression.dart';

/// 仅支持固定视口的声明式原语。点的单位为逻辑坐标，角度为顺时针度数。
const gugaVectorKinds = <String, (int, int)>{
  'line': (2, 2),
  'point': (1, 1),
  'axis': (2, 2),
  'arrow': (2, 2),
  'polyline': (2, 16),
  'polygon': (3, 16),
  'rect': (2, 2),
  'ellipse': (2, 2),
  'circle': (1, 1),
  'curve': (3, 4),
  'label': (1, 1),
};

typedef GugaVectorPoint = (double, double);

class GugaVectorShape {
  const GugaVectorShape({
    required this.kind,
    required this.points,
    required this.angle,
    required this.pivot,
    required this.radius,
    required this.text,
    required this.color,
    required this.fill,
    required this.dashed,
  });
  final String kind;
  final List<GugaVectorPoint> points;
  final double angle, radius;
  final GugaVectorPoint pivot;
  final String? color, text;
  final bool fill, dashed;

  GugaVectorPoint _rotate(GugaVectorPoint point, double c, double s) {
    final dx = point.$1 - pivot.$1, dy = point.$2 - pivot.$2;
    return (pivot.$1 + dx * c - dy * s, pivot.$2 + dx * s + dy * c);
  }

  GugaVectorPoint get _circleCenter {
    if (angle == 0 || points.first == pivot) return points.first;
    final radians = angle * math.pi / 180;
    return _rotate(points.first, math.cos(radians), math.sin(radians));
  }

  /// 以旋转后的逻辑包围盒判断，保留贴边或仅部分可见的图形。
  bool get _inView {
    const epsilon = 1e-6;
    bool overlaps(double left, double top, double right, double bottom) =>
        right >= -epsilon &&
        left <= 320 + epsilon &&
        bottom >= -epsilon &&
        top <= 200 + epsilon;
    if (kind == 'circle') {
      final (x, y) = _circleCenter;
      return overlaps(x - radius, y - radius, x + radius, y + radius);
    }
    final (x0, y0) = points.first;
    final (x1, y1) = points.last;
    final dx = x1 - x0, dy = y1 - y0;
    if (kind == 'arrow' && dx * dx + dy * dy < epsilon * epsilon) return false;

    final radians = angle * math.pi / 180;
    final c = math.cos(radians), s = math.sin(radians);
    if (kind == 'rect' || kind == 'ellipse') {
      final (x, y) = _rotate(((x0 + x1) / 2, (y0 + y1) / 2), c, s);
      double extent(double a, double b) =>
          (kind == 'rect' ? a.abs() + b.abs() : math.sqrt(a * a + b * b)) / 2;
      final rx = extent(dx * c, dy * s), ry = extent(dx * s, dy * c);
      return overlaps(x - rx, y - ry, x + rx, y + ry);
    }
    // 贝塞尔曲线使用控制点包围盒。箭头的两翼也可能单独进入视口。
    var left = double.infinity, right = double.negativeInfinity;
    var top = double.infinity, bottom = double.negativeInfinity;
    void include(GugaVectorPoint p) {
      final (x, y) = _rotate(p, c, s);
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }

    points.forEach(include);
    if (kind == 'arrow') {
      final scale = math.min(.45, 9 / math.sqrt(dx * dx + dy * dy));
      final hx = dx * scale, hy = dy * scale;
      include((x1 - hx - hy * .46, y1 - hy + hx * .46));
      include((x1 - hx + hy * .46, y1 - hy - hx * .46));
    }
    return overlaps(left, top, right, bottom);
  }
}

class GugaVectorScene {
  const GugaVectorScene(this.description, this.shapes);
  final String description;
  final List<GugaVectorShape> shapes;
  List<String> get labels => [
    for (final s in shapes)
      if (s.text != null) s.text!,
  ];

  /// 只比较实际显示的属性，避免隐藏的变化或零角度下移动的轴心冒充联动。
  List<Object> get displayValues => [
    for (final shape in shapes)
      [
        shape.kind,
        shape.color,
        shape.fill,
        shape.dashed,
        shape.text,
        shape.radius,
        // 实线圆自转不可见，虚线圆还需要比较虚线相位。
        for (final (x, y)
            in shape.kind == 'circle' ? [shape._circleCenter] : shape.points)
          [x, y],
        if (shape.kind == 'circle' && shape.dashed) shape.angle,
        if (shape.kind != 'circle' && shape.angle != 0)
          [shape.angle, shape.pivot.$1, shape.pivot.$2],
      ],
  ];
}

Never _vectorError(String message) =>
    throw GugaUiProtocolException('vector $message', code: 'vector');

final _slot = RegExp(r'<<([A-Za-z][A-Za-z0-9_]*)>>');
final _unsafeVectorText = RegExp(
  r'[\p{C}\p{Zl}\p{Zp}<>{}\x60]|://|(?:javascript|data):',
  unicode: true,
  caseSensitive: false,
);

bool _vectorText(Object? value, int max) =>
    value is String &&
    value.trim().isNotEmpty &&
    value.runes.length <= max &&
    !_unsafeVectorText.hasMatch(value) &&
    !gugaLocalClaim.hasMatch(value);

/// 标签仅允许纯文本和数字占位，不能把任意字符串状态拼进图注或后续请求。
void validateGugaVector(
  Map<String, dynamic> props,
  Set<String> ids, {
  bool Function(Object?)? acceptsColor,
}) {
  gugaSchemas['vector']!.check(props);
  if (!_vectorText(props['description'], 80)) _vectorError('需要简短的纯文本说明');
  final shapes = props['shapes'];
  if (shapes is! List || shapes.isEmpty || shapes.length > 48) {
    _vectorError('需要 1–48 个图形');
  }
  void expr(Object? e) => validateGugaExpr(e, knownIdentifiers: ids);
  void point(Object? pair) {
    if (pair is! List || pair.length != 2) _vectorError('点需要两个坐标');
    expr(pair[0]);
    expr(pair[1]);
  }

  var count = 0;
  for (final s in shapes) {
    if (s is! Map) _vectorError('图形需要是对象');
    final kind = s['kind'];
    final limits = gugaVectorKinds[kind];
    if (limits == null) _vectorError('不支持的图形');
    final points = s['points'];
    if (points is! List ||
        points.length < limits.$1 ||
        points.length > limits.$2) {
      _vectorError('图形的点数不符合要求');
    }
    count += points.length;
    if (count > 128) _vectorError('图形总点数超过 128');
    for (final p in points) {
      point(p);
    }
    final allowed = {
      'kind',
      'points',
      'visible',
      'color',
      'angle',
      'pivot',
      'translate',
      'scale',
      if (kind == 'label') 'text' else 'dashed',
      if (kind == 'circle') 'radius',
      if (const {'polygon', 'circle', 'rect', 'ellipse'}.contains(kind)) 'fill',
    };
    if (!s.keys.every(allowed.contains) ||
        (s.containsKey('color') &&
            !(acceptsColor ?? gugaUiAllowedColors.contains)(s['color'])) ||
        (s.containsKey('fill') && s['fill'] is! bool) ||
        (s.containsKey('dashed') && s['dashed'] is! bool)) {
      _vectorError('图形字段或样式不允许');
    }
    if (s.containsKey('visible')) expr(s['visible']);
    if (s.containsKey('angle')) expr(s['angle']);
    if (s.containsKey('translate')) point(s['translate']);
    if (s.containsKey('scale')) expr(s['scale']);
    if (s.containsKey('pivot')) point(s['pivot']);
    if (kind == 'circle') expr(s['radius']);
    if (kind == 'label') {
      final t = s['text'];
      if (t is! String ||
          t.length > 96 ||
          !_vectorText(t.replaceAll(_slot, '0'), 24) ||
          _slot.allMatches(t).any((m) => !ids.contains(m[1]))) {
        _vectorError('标注需要短文本或已定义的数字变量');
      }
    }
  }
}

/// 绘制、状态事务和追问共用同一次快照的取值规则，隐藏图形也必须合法。
GugaVectorScene resolveGugaVector(
  Map<String, dynamic> props,
  Map<String, Object> snapshot,
) {
  final evaluator = GugaExprEvaluator(
    stateValues: snapshot,
    computedDefs: const {},
  );
  final budget = _EvalBudget(GugaUiLimits.maxEvalSteps);
  Object value(Object? e) => evaluator._eval(e, const {}, {}, budget, 0);
  double number(Object? e, double lo, double hi) {
    final v = value(e);
    if (v is! num || !v.isFinite || v < lo || v > hi) {
      _vectorError('数值须在 $lo 到 $hi 之间');
    }
    return v.toDouble();
  }

  GugaVectorPoint point(dynamic v) =>
      (number(v[0], 0, 320), number(v[1], 0, 200));
  final result = <GugaVectorShape>[];
  for (final s in props['shapes'] as List) {
    final visible = value(s['visible'] ?? true);
    if (visible is! bool) _vectorError('visible 需要布尔值');
    final raw = [for (final v in s['points'] as List) point(v)];
    final origin = s['pivot'] == null ? raw.first : point(s['pivot']);
    final shift = s['translate'] ?? const [0, 0];
    final dx = number(shift[0], -320, 320), dy = number(shift[1], -200, 200);
    final factor = number(s['scale'] ?? 1, 0.01, 10);
    final pivot = (origin.$1 + dx, origin.$2 + dy);
    final points = [
      for (final p in raw)
        (
          pivot.$1 + (p.$1 - origin.$1) * factor,
          pivot.$2 + (p.$2 - origin.$2) * factor,
        ),
    ];

    final angle = number(s['angle'] ?? 0, -3600, 3600).remainder(360);
    final kind = switch (s['kind']) {
      'point' => 'circle',
      'axis' => 'arrow',
      _ => s['kind'] as String,
    };
    final radius = kind == 'circle'
        ? (s['kind'] == 'point' ? 3.5 : number(s['radius'], 0, 200)) * factor
        : 0.0;
    if (kind == 'circle' && radius <= 0) _vectorError('圆的半径必须大于零');
    String? text;
    if (kind == 'label') {
      final template = s['text'] as String;
      for (final slot in _slot.allMatches(template)) {
        final n = snapshot[slot[1]];
        if (n is! num || !n.isFinite || n.abs() > _displayLimit) {
          _vectorError('标注变量必须为可显示的数字');
        }
      }
      text = gugaFillText(template, snapshot);
      if (!_vectorText(text, 24)) _vectorError('标注求值后需要 1–24 个字符');
    }
    if (!visible) continue;
    final shape = GugaVectorShape(
      kind: kind,
      points: points,
      pivot: pivot,
      angle: angle,
      radius: radius,
      text: text,
      color: s['color'] as String?,
      fill: s['kind'] == 'point' || s['fill'] == true,
      dashed: s['dashed'] == true,
    );
    if (shape._inView) result.add(shape);
  }
  return GugaVectorScene(props['description'] as String, result);
}
