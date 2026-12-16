import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'expression.dart';
import 'protocol.dart';
import 'registry.dart';
import 'renderer.dart' show gugaSeriesColor, gugaTextColor;
import 'teaching.dart' show gugaCardLine, gugaCellFill, gugaTint;

const _view = Size(320, 200);
const _empty = '当前状态没有可见图形';

extension on GugaVectorPoint {
  Offset get offset => Offset($1, $2);
}

/// 只绘制本次求值后的形状。参数与步骤由同一张卡片的现有控件管理。
Widget buildGugaVector(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  final scene = resolveGugaVector(node.props, render.controller.snapshot);
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  final fontSize = MediaQuery.textScalerOf(context).scale(13);
  final labels = scene.shapes.where((s) => s.kind == 'label').toList();
  final empty = scene.shapes.isEmpty;
  return Semantics(
    image: true,
    excludeSemantics: true,
    label: [
      scene.description,
      if (empty) _empty,
      for (final label in labels) label.text!,
    ].join('；'),
    child: LayoutBuilder(
      builder: (context, box) {
        final width = box.hasBoundedWidth ? box.maxWidth : _view.width;
        // 图内字号有上限。空间紧凑或用户设置较大字体时，图下保留完整的可换行标签。
        final legend = labels.where(
          (s) =>
              fontSize > 16 ||
              width < 260 ||
              s.text!.runes.length * fontSize > width * .55,
        );
        return SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: gugaCellFill(dark),
                  border: Border.all(color: gugaCardLine(dark)),
                  borderRadius: BorderRadius.circular(12),
                ),
                // 显隐切换保持画布高度，避免手指拖动时下方控件跟着跳动。
                child: AspectRatio(
                  aspectRatio: _view.aspectRatio,
                  child: empty
                      ? const Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_empty),
                          ),
                        )
                      : CustomPaint(
                          key: ValueKey('guga-vector-${node.id}'),
                          painter: _VectorPainter(
                            scene: scene,
                            dark: dark,
                            ink: theme.colorScheme.onSurface,
                            labelStyle:
                                theme.textTheme.bodyMedium ??
                                DefaultTextStyle.of(context).style,
                            direction: Directionality.of(context),
                            fontSize: fontSize.clamp(12, 17).toDouble(),
                          ),
                        ),
                ),
              ),
              if (legend.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      for (final label in legend)
                        Text(
                          label.text!,
                          style: TextStyle(
                            color: gugaTextColor(label.color, dark: dark),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _VectorPainter extends CustomPainter {
  const _VectorPainter({
    required this.scene,
    required this.dark,
    required this.ink,
    required this.labelStyle,
    required this.direction,
    required this.fontSize,
  });

  final GugaVectorScene scene;
  final bool dark;
  final Color ink;
  final TextStyle labelStyle;
  final TextDirection direction;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 8) return;
    // 等比缩放。留出描边空间，坐标方向与 Flutter 一致。
    final scale = math.min(
      (size.width - 4) / _view.width,
      (size.height - 4) / _view.height,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - _view.width * scale) / 2,
      (size.height - _view.height * scale) / 2,
    );
    canvas.scale(scale);
    canvas.clipRect(Offset.zero & _view);
    final occupied = <Rect>[];
    for (final shape in [
      ...scene.shapes.where((s) => s.kind != 'label'),
      ...scene.shapes.where((s) => s.kind == 'label'),
    ]) {
      final radians = shape.angle * math.pi / 180;
      final pivot = shape.pivot.offset;
      canvas.save();
      canvas.translate(pivot.dx, pivot.dy);
      canvas.rotate(radians);
      canvas.translate(-pivot.dx, -pivot.dy);
      if (shape.kind == 'label') {
        _label(canvas, shape, scale, radians, occupied);
      } else {
        _drawShape(canvas, shape, scale);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  void _drawShape(Canvas canvas, GugaVectorShape s, double scale) {
    final p = [for (final point in s.points) point.offset];
    final path = Path();
    final color = s.color == null ? ink : gugaSeriesColor(s.color, dark: dark);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (1.8 * scale).clamp(1.35, 3.2) / scale;
    switch (s.kind) {
      case 'line':
      case 'polyline':
      case 'polygon':
        path.addPolygon(p, s.kind == 'polygon');
      case 'arrow':
        final d = p.last - p.first;
        if (d.distance < 1e-6) return;
        final head = d / d.distance * math.min(9.0, d.distance * .45);
        final side = Offset(-head.dy, head.dx) * .46;
        final base = p.last - head;
        canvas.drawPath(
          Path()..addPolygon([p.last, base + side, base - side], true),
          Paint()..color = color,
        );
        path.addPolygon([p.first, base], false);
      case 'curve':
        path.moveTo(p.first.dx, p.first.dy);
        if (p.length == 3) {
          path.quadraticBezierTo(p[1].dx, p[1].dy, p[2].dx, p[2].dy);
        } else {
          path.cubicTo(p[1].dx, p[1].dy, p[2].dx, p[2].dy, p[3].dx, p[3].dy);
        }
      case 'rect':
        path.addRect(Rect.fromPoints(p.first, p.last));
      case 'ellipse':
        path.addOval(Rect.fromPoints(p.first, p.last));
      case 'circle':
        path.addOval(Rect.fromCircle(center: p.first, radius: s.radius));
    }
    if (s.fill) {
      final fill = s.kind == 'circle' && s.radius <= 6
          ? color
          : gugaTint(s.color, dark: dark);
      canvas.drawPath(path, Paint()..color = fill);
    }
    canvas.drawPath(s.dashed ? _dashes(path) : path, line);
  }

  static Path _dashes(Path path) {
    final dashed = Path();
    for (final edge in path.computeMetrics()) {
      // 长折线限制分段数，避免滑动时构造大量微小路径。
      final step = math.max(10.0, edge.length / 128);
      for (var i = 0; i < 128 && i * step < edge.length; i++) {
        dashed.addPath(
          edge.extractPath(i * step, (i + .56) * step),
          Offset.zero,
        );
      }
    }
    return dashed;
  }

  void _label(
    Canvas canvas,
    GugaVectorShape s,
    double scale,
    double angle,
    List<Rect> occupied,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: s.text!,
        style: labelStyle.copyWith(
          color: s.color == null ? ink : gugaTextColor(s.color, dark: dark),
          fontSize: fontSize / scale,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.18,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: direction,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: 176);
    // 在旋转后的视口内校正文字中心，再把位移变换回局部坐标。
    final c = math.cos(angle), sn = math.sin(angle);
    final anchor = s.points.first.offset, pivot = s.pivot.offset;
    final d = anchor - pivot;
    final center = pivot + Offset(d.dx * c - d.dy * sn, d.dx * sn + d.dy * c);
    final w = tp.width + 6, h = tp.height + 3;
    final dx = math.min(_view.width / 2, (w * c.abs() + h * sn.abs()) / 2 + 4);
    final dy = math.min(_view.height / 2, (h * c.abs() + w * sn.abs()) / 2 + 4);
    // 以实际排版、旋转后的包围盒避让。短引线保留标签所指位置。
    Offset anchorAt(double x, double y) =>
        Offset(x.clamp(dx, _view.width - dx), y.clamp(dy, _view.height - dy));
    final base = anchorAt(center.dx, center.dy);
    var position = base;
    for (final candidate in [
      base,
      for (final i in [1, -1, 2, -2, 3, -3]) ...[
        anchorAt(base.dx, base.dy + i * (dy * 2 + 1)),
        anchorAt(base.dx + i * (dx * 2 + 1), base.dy),
      ],
    ]) {
      final bounds = Rect.fromCenter(
        center: candidate,
        width: dx * 2,
        height: dy * 2,
      );
      if (!occupied.any(bounds.overlaps)) {
        position = candidate;
        break;
      }
    }
    occupied.add(
      Rect.fromCenter(center: position, width: dx * 2, height: dy * 2),
    );
    final x = position.dx - center.dx, y = position.dy - center.dy;
    final at = anchor + Offset(c * x + sn * y, c * y - sn * x);
    if (position != base) {
      canvas.drawLine(
        anchor,
        at,
        Paint()
          ..color = ink.withValues(alpha: .4)
          ..strokeWidth = 1 / scale,
      );
    }
    final box = Rect.fromCenter(center: at, width: w, height: h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(4)),
      Paint()..color = gugaCellFill(dark).withValues(alpha: .92),
    );
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_VectorPainter old) =>
      old.scene != scene ||
      old.dark != dark ||
      old.ink != ink ||
      old.labelStyle != labelStyle ||
      old.fontSize != fontSize ||
      old.direction != direction;
}
