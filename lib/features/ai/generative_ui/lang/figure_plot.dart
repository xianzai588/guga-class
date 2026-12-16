part of 'lang_view.dart';

typedef _Tick = ({double value, String text});

// 从同一个步长得到位置和标签，不反复累加小数。跨度极小时保留足够的有效位。
List<_Tick> _ticks(double min, double max, int target) {
  final raw = (max - min) / target;
  final base = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final step = base * const [1, 2, 5, 10].firstWhere((v) => v * base >= raw);
  final start = (min / step - 1e-9).ceil(), end = (max / step + 1e-9).floor();
  String format(double v) {
    if (v == 0) return '0';
    if (v.abs() >= 1e5 || step < 0.001) {
      final digits = (math.log(v.abs() / step) / math.ln10).ceil().clamp(0, 13);
      return v.toStringAsExponential(digits);
    }
    return v.toStringAsFixed(
      (-math.log(step) / math.ln10 - 1e-9).ceil().clamp(0, 12),
    );
  }

  return [
    for (var i = start; i <= end; i++)
      (value: i * step, text: format(i * step)),
  ];
}

extension _PlotDrawing on GugaFigurePainter {
  void plot(BuildContext context, Map<String, Object?> p) {
    final [double x0, double x1] = p['x'] as List;
    final [double y0, double y1] = p['y'] as List;
    final ys = _ticks(y0, y1, 5);
    double widest(List<_Tick> ticks) =>
        ticks.map((t) => _measure(t.text).width).reduce(math.max);
    var xs = _ticks(x0, x1, 5);
    double needed(List<_Tick> ticks) =>
        (widest(ticks) + 6) * (x1 - x0) / (ticks[1].value - ticks[0].value);
    for (var count = 4; count >= 2; count--) {
      if (needed(xs) <= 260) {
        break;
      }
      final fewer = _ticks(x0, x1, count);
      if (fewer.length >= 2) xs = fewer;
    }
    final left = math.max(widest(ys) + 14, widest(xs) / 2 + 5);
    final right = math.max(_measure('x').width + 8, widest(xs) / 2 + 5);
    final width = math.max(needed(xs), math.max(260.0, 340 - left - right));
    final rowHeight = [
      ...xs,
      ...ys,
    ].map((v) => _measure(v.text).height).reduce(math.max);
    final area = Rect.fromLTWH(
      left,
      _measure('y').height + rowHeight / 2 + 5,
      width,
      188,
    );
    plotArea = area;
    viewBox = Size(area.right + right, area.bottom + 1.5 * rowHeight + 6);
    double x(num v) => area.left + (v - x0) / (x1 - x0) * width;
    double y(num v) => area.bottom - (v - y0) / (y1 - y0) * area.height;
    Offset point(List pair) => Offset(x(pair.first), y(pair[1]));
    final axis = ink.withValues(alpha: .67);
    _label('x', Offset(area.right + right / 2, area.center.dy));
    _label('y', Offset(area.left, _measure('y').height / 2 + 1));
    void rule(Offset a, Offset b, bool zero) {
      _path(
        [a, b],
        zero ? axis : ink.withValues(alpha: .13),
        width: zero ? 1.3 : 0.8,
        clipped: true,
      );
    }

    for (final tick in xs) {
      final u = x(tick.value);
      rule(Offset(u, area.top), Offset(u, area.bottom), tick.value == 0);
      _label(tick.text, Offset(u, area.bottom + rowHeight + 3));
    }
    for (final tick in ys) {
      final v = y(tick.value);
      rule(Offset(area.left, v), Offset(area.right, v), tick.value == 0);
      _label(
        tick.text,
        Offset(area.left - 7 - _measure(tick.text).width / 2, v),
      );
    }
    if (x0 > 0 || x1 < 0) rule(area.topLeft, area.bottomLeft, true);
    if (y0 > 0 || y1 < 0) rule(area.bottomLeft, area.bottomRight, true);
    final guides = p['guides'] as Map? ?? {};
    for (final key in ['x', 'y']) {
      for (final value in guides[key] as List? ?? []) {
        final start = key == 'x'
            ? Offset(x(value), area.top)
            : Offset(area.left, y(value));
        final unit = key == 'x' ? const Offset(0, 1) : const Offset(1, 0);
        final span = key == 'x' ? area.height : area.width;
        for (var i = 0.0; i < span; i += 8) {
          _path(
            [start + unit * i, start + unit * math.min(span, i + 4)],
            _series(3),
            width: 1.4,
            clipped: true,
          );
        }
      }
    }
    final baseline = y(0).clamp(area.top, area.bottom);
    final lines = <({List<Offset> points, Color color})>[];
    for (final (i, curve) in (p['curves'] as List).indexed) {
      final explicit = _color(context, curve['color'], foreground: true);
      final color = explicit == null || explicit.a == 0 ? _series(i) : explicit;
      for (final path in curve['paths'] as List) {
        final coords = [for (final pair in path as List) point(pair)];
        if (curve['fill'] == true) {
          _path(
            [
              Offset(coords.first.dx, baseline),
              ...coords,
              Offset(coords.last.dx, baseline),
            ],
            color.withValues(alpha: .14),
            fill: true,
            clipped: true,
          );
        }
        lines.add((points: coords, color: color));
      }
    }
    for (final line in lines) {
      _path(line.points, line.color, width: 2.2, clipped: true);
    }
    final marks = p['marks'] as List? ?? [];
    for (final m in marks) {
      _dot(point(m), 4, _series(1));
    }
    for (final m in marks) {
      if (m.length == 3) {
        _place(_short(m[2]), point(m), direction: -math.pi / 4);
      }
    }
  }
}
