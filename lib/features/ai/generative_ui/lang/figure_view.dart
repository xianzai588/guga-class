part of 'lang_view.dart';

Widget _figure(GugaNode node, GugaLangDiagnostics log) => LayoutBuilder(
  builder: (context, constraints) {
    final theme = Theme.of(context);
    final d = GugaFigurePainter._(
      theme.colorScheme.onSurface,
      theme.brightness == Brightness.dark,
      theme.textTheme.bodyMedium ?? DefaultTextStyle.of(context).style,
    );
    try {
      switch (node.type) {
        case 'plot':
          d.plot(context, node.props, log);
        case 'plane':
          d.plane(node.props);
        case 'tiles':
          d.tiles(node.props);
        case 'network':
          d.network(node.props);
      }
      d._verify();
      final width = math.min(
        constraints.maxWidth,
        math.min(520.0, d.viewBox.width),
      );
      final height = width * d.viewBox.height / d.viewBox.width;
      if (width <= 0 || height > constraints.maxHeight + 0.01) {
        throw const FormatException('图形容器尺寸不足，布局溢出');
      }
      return Align(
        heightFactor: 1,
        child: Semantics(
          image: true,
          label: d.labels.map((l) => l.text).join('，'),
          child: CustomPaint(size: Size(width, height), painter: d),
        ),
      );
    } on FormatException catch (e) {
      log.renderErrors.add(e.message);
      return Text(e.message);
    }
  },
);

typedef _Stroke = ({
  List<Offset> points,
  Color color,
  double width,
  bool fill,
  bool clipped,
});
typedef _Dot = ({Offset center, double radius, Color color, bool fill});
typedef _Panel = ({Rect rect, bool highlighted, bool pointer});

/// 每帧只布局一次。离屏探测和实际绘制共用同一组坐标、字体度量及边界。
class GugaFigurePainter extends CustomPainter {
  GugaFigurePainter._(this.ink, this.dark, this.labelStyle);
  final Color ink;
  final bool dark;
  final TextStyle labelStyle;
  final labels = <({String text, Rect bounds})>[];
  final strokes = <_Stroke>[];
  final circles = <_Dot>[];
  final panels = <_Panel>[];
  late Size viewBox;
  Rect? plotArea;
  final _sizes = <String, Size>{};

  Color _series(int i) => (dark
      ? const [
          Color(0xff80baff),
          Color(0xffffaf68),
          Color(0xff62dbc3),
          Color(0xffc6a5ff),
          Color(0xffff93b4),
          Color(0xffccda75),
        ]
      : const [
          Color(0xff2463cb),
          Color(0xffb64a0b),
          Color(0xff087868),
          Color(0xff784bc0),
          Color(0xffb32b65),
          Color(0xff677606),
        ])[i % 6];

  TextPainter _text(String text) => TextPainter(
    text: TextSpan(
      text: text,
      style: labelStyle.copyWith(
        color: ink,
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w500,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  Size _measure(String text) => _sizes.putIfAbsent(text, () {
    final t = _text(text);
    final size = t.size;
    t.dispose();
    return size;
  });
  Rect _box(String text, Offset center) =>
      center - _measure(text).center(Offset.zero) & _measure(text);
  void _label(String text, Offset center) =>
      labels.add((text: text, bounds: _box(text, center)));

  void _path(
    List<Offset> points,
    Color color, {
    double width = 1.6,
    bool fill = false,
    bool clipped = false,
  }) {
    strokes.add((
      points: points,
      color: color,
      width: width,
      fill: fill,
      clipped: clipped,
    ));
  }

  void _dot(Offset center, double radius, Color color, {bool fill = true}) {
    circles.add((center: center, radius: radius, color: color, fill: fill));
  }

  void _arrow(Offset a, Offset b, Color color, {double width = 2}) {
    final len = (b - a).distance;
    if (len < 3) throw const FormatException('向量或箭头太短，无法分辨方向');
    final delta = (b - a) / len * math.min(9.0, len * 0.45);
    final side = Offset(-delta.dy, delta.dx) * 0.45;
    _path([a, b - delta * 0.5], color, width: width);
    _path([b, b - delta + side, b - delta - side, b], color, fill: true);
  }

  // 矩形与线段在 x、y 和线段法线三个投影上都相交才会碰撞。
  bool _crosses(Rect r, Offset a, Offset b) {
    if (math.max(a.dx, b.dx) < r.left ||
        math.min(a.dx, b.dx) > r.right ||
        math.max(a.dy, b.dy) < r.top ||
        math.min(a.dy, b.dy) > r.bottom) {
      return false;
    }
    final n = Offset(a.dy - b.dy, b.dx - a.dx);
    final d = r.center - a;
    return (n.dx * d.dx + n.dy * d.dy).abs() * 2 <=
        n.dx.abs() * r.width + n.dy.abs() * r.height;
  }

  bool _free(Rect box) {
    final r = box.inflate(2);
    if (!_inside(r) || labels.any((l) => l.bounds.inflate(1).overlaps(r))) {
      return false;
    }
    for (final c in circles) {
      final dx = (r.center.dx - c.center.dx).abs(),
          dy = (r.center.dy - c.center.dy).abs();
      final near = Offset(
        math.max(0, dx - r.width / 2),
        math.max(0, dy - r.height / 2),
      ).distance;
      final far = Offset(dx + r.width / 2, dy + r.height / 2).distance;
      if (near <= c.radius + 1 && (c.fill || far >= c.radius - 1)) return false;
    }
    for (final s in strokes) {
      if (s.fill && s.clipped) continue;
      final area = r.inflate(s.width / 2);
      for (var i = 1; i < s.points.length; i++) {
        if (_crosses(area, s.points[i - 1], s.points[i])) return false;
      }
    }
    return true;
  }

  // 先试标注的法线/角平分线，再试邻近方向。无解时显式报告，不把文字压在线上。
  void _place(
    String text,
    Offset anchor, {
    double direction = -math.pi / 2,
    double clearance = 7,
  }) {
    final size = _measure(text);
    for (final extra in [0, 8, 18, 30, 44]) {
      for (final step in [0, 1, -1, 2, -2, 3, -3, 4]) {
        final u = Offset.fromDirection(direction + math.pi * step / 4);
        final radius = (size.width * u.dx.abs() + size.height * u.dy.abs()) / 2;
        final box = _box(text, anchor + u * (radius + clearance + extra));
        if (!_free(box)) continue;
        labels.add((text: text, bounds: box));
        return;
      }
    }
    throw const FormatException('标注过密，无法在 viewBox 内避开线条与文字');
  }

  bool _inside(Rect box) =>
      box.isFinite &&
      box.left >= -0.001 &&
      box.top >= -0.001 &&
      box.right <= viewBox.width + 0.001 &&
      box.bottom <= viewBox.height + 0.001;
  void _verify() {
    const error = FormatException('图元超出 viewBox');
    if (viewBox.isEmpty || !viewBox.isFinite || viewBox.longestSide > 5000) {
      throw error;
    }
    for (final (i, l) in labels.indexed) {
      if (!_inside(l.bounds)) throw error;
      if (labels.take(i).any((other) => other.bounds.overlaps(l.bounds))) {
        throw const FormatException('图中文字重叠');
      }
    }
    for (final (i, p) in panels.indexed) {
      if (!_inside(p.rect.inflate(1))) throw error;
      if (panels.take(i).any((other) => other.rect.overlaps(p.rect))) {
        throw const FormatException('节点重叠');
      }
    }
    for (final c in circles) {
      if (!_inside(Rect.fromCircle(center: c.center, radius: c.radius + 1))) {
        throw error;
      }
    }
    for (final s in strokes) {
      for (final p in s.points) {
        if (!p.isFinite ||
            (s.clipped
                ? !plotArea!.inflate(0.001).contains(p)
                : !_inside(Rect.fromCircle(center: p, radius: s.width / 2)))) {
          throw error;
        }
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / viewBox.width, size.height / viewBox.height);
    final pen = Paint()
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final s in strokes) {
      if (s.clipped) {
        canvas.save();
        canvas.clipRect(plotArea!);
      }
      canvas.drawPath(
        Path()..addPolygon(s.points, s.fill),
        pen
          ..color = s.color
          ..style = s.fill ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = s.width,
      );
      if (s.clipped) canvas.restore();
    }
    for (final c in circles) {
      canvas.drawCircle(
        c.center,
        c.radius,
        pen
          ..color = c.color
          ..strokeWidth = 1.6
          ..style = c.fill ? PaintingStyle.fill : PaintingStyle.stroke,
      );
    }
    for (final p in panels) {
      final box = RRect.fromRectAndRadius(p.rect, const Radius.circular(7));
      final color = p.highlighted ? _series(0) : ink;
      canvas.drawRRect(
        box,
        pen
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: p.highlighted ? .18 : .04),
      );
      canvas.drawRRect(
        box,
        pen
          ..style = PaintingStyle.stroke
          ..strokeWidth = p.highlighted ? 2 : 1
          ..color = p.highlighted ? color : color.withValues(alpha: .27),
      );
      if (p.pointer) {
        final tip = p.rect.topCenter + const Offset(0, 9);
        canvas.drawPath(
          Path()..addPolygon([
            tip,
            tip - const Offset(5, 7),
            tip + const Offset(5, -7),
          ], true),
          pen
            ..style = PaintingStyle.fill
            ..color = _series(1),
        );
      }
    }
    for (final l in labels) {
      final t = _text(l.text);
      t.paint(canvas, l.bounds.topLeft);
      t.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GugaFigurePainter oldDelegate) => oldDelegate != this;
}
