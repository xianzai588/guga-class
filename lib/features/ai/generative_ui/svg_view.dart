import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ios.dart';
import 'svg_diagram.dart';

/// 原生渲染白名单静态 SVG 示意图：继承应用字体、自动适配深浅色、支持点击放大查看。
class SvgDiagramCard extends StatelessWidget {
  const SvgDiagramCard(this.doc, {super.key});

  final SafeSvgDocument doc;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final caption = doc.description?.trim();
    final showCaption =
        caption != null && caption.isNotEmpty && caption.runes.length <= 120;

    return Semantics(
      image: true,
      label: doc.semanticSummary,
      child: GestureDetector(
        onTap: () => _showZoomPreview(context, doc),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ios.cell,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ios.separator, width: .8),
          ),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: (doc.fitWidth / doc.fitHeight).clamp(0.45, 2.8),
                child: CustomPaint(
                  key: const ValueKey('guga-svg-canvas'),
                  painter: _SafeSvgPainter(
                    doc: doc,
                    dark: dark,
                    ink: theme.colorScheme.onSurface,
                    surface: ios.cell,
                    labelStyle:
                        theme.textTheme.bodyMedium ??
                        DefaultTextStyle.of(context).style,
                    direction: Directionality.of(context),
                  ),
                ),
              ),
              if (showCaption)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 2, right: 2),
                  child: Text(
                    caption,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: ios.secondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static void _showZoomPreview(BuildContext context, SafeSvgDocument doc) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: IosColors.of(context).page,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final ios = IosColors.of(ctx);
        final theme = Theme.of(ctx);
        final dark = theme.brightness == Brightness.dark;
        return FractionallySizedBox(
          heightFactor: 0.88,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        doc.title?.trim().isNotEmpty == true
                            ? doc.title!.trim()
                            : '图解预览（双指缩放）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: ios.cell,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: ios.separator, width: .8),
                  ),
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    boundaryMargin: const EdgeInsets.all(48),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: AspectRatio(
                          aspectRatio: (doc.fitWidth / doc.fitHeight).clamp(
                            0.45,
                            2.8,
                          ),
                          child: CustomPaint(
                            painter: _SafeSvgPainter(
                              doc: doc,
                              dark: dark,
                              ink: theme.colorScheme.onSurface,
                              surface: ios.cell,
                              labelStyle:
                                  theme.textTheme.bodyMedium ??
                                  DefaultTextStyle.of(ctx).style,
                              direction: Directionality.of(ctx),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SafeSvgPainter extends CustomPainter {
  const _SafeSvgPainter({
    required this.doc,
    required this.dark,
    required this.ink,
    required this.surface,
    required this.labelStyle,
    required this.direction,
  });

  final SafeSvgDocument doc;
  final bool dark;
  final Color ink, surface;
  final TextStyle labelStyle;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 8 || doc.fitWidth <= 0 || doc.fitHeight <= 0) {
      return;
    }
    final scale = math.min(
      size.width / doc.fitWidth,
      size.height / doc.fitHeight,
    );
    final dx = (size.width - doc.fitWidth * scale) / 2;
    final dy = (size.height - doc.fitHeight * scale) / 2;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(dx, dy);
    canvas.scale(scale);
    canvas.translate(-doc.fitMinX, -doc.fitMinY);
    for (final node in doc.nodes) {
      _paintNode(canvas, node, 1.0, null, scale);
    }
    canvas.restore();
  }

  void _applyTransforms(Canvas canvas, List<SafeSvgTransform> transforms) {
    for (final t in transforms) {
      switch (t) {
        case SafeSvgTranslate(:final dx, :final dy):
          canvas.translate(dx, dy);
        case SafeSvgRotate(:final degrees, :final cx, :final cy):
          if (cx != 0 || cy != 0) canvas.translate(cx, cy);
          canvas.rotate(degrees * math.pi / 180);
          if (cx != 0 || cy != 0) canvas.translate(-cx, -cy);
        case SafeSvgScale(:final sx, :final sy):
          canvas.scale(sx, sy);
      }
    }
  }

  Color _adaptColor(Color raw, {required bool isFill}) {
    if (!dark) return raw;
    final hsl = HSLColor.fromColor(raw);
    final alpha = raw.a;
    // 浅色中性底在深色模式下转为深灰卡面，深色中性文字转为浅灰亮字。
    if (hsl.saturation < 0.16) {
      if (isFill) {
        if (hsl.lightness > 0.94) {
          return surface.withValues(alpha: alpha);
        }
        if (hsl.lightness > 0.78) {
          final l = (0.16 + (1.0 - hsl.lightness) * 0.45).clamp(0.14, 0.28);
          return hsl.withLightness(l).toColor().withValues(alpha: alpha);
        }
      }
      if (hsl.lightness < 0.38) {
        final l = (0.90 - hsl.lightness * 0.45).clamp(0.70, 0.94);
        return hsl.withLightness(l).toColor().withValues(alpha: alpha);
      }
      if (hsl.lightness < 0.58) {
        return hsl.withLightness(0.68).toColor().withValues(alpha: alpha);
      }
      return raw;
    }
    // 浅马卡龙色块底在深色模式下转为同色相低明度柔和底色。
    if (isFill && hsl.lightness > 0.82) {
      return hsl
          .withSaturation((hsl.saturation * 0.65).clamp(0.25, 0.7))
          .withLightness(0.22)
          .toColor()
          .withValues(alpha: alpha);
    }
    // 过暗的彩色描边/文字提亮到清晰对比度。
    if (hsl.lightness < 0.46) {
      return hsl.withLightness(0.64).toColor().withValues(alpha: alpha);
    }
    return raw;
  }

  Color? _resolveFill(
    SafeSvgStyle style, {
    required bool defaultFilled,
    Color? contextStroke,
  }) {
    if (style.fillNone) return null;
    if (style.fillContextStroke && contextStroke != null) {
      return contextStroke;
    }
    final base = style.fill ?? (defaultFilled ? ink : null);
    if (base == null) return null;
    return _adaptColor(base, isFill: true);
  }

  Color? _resolveStroke(SafeSvgStyle style, {Color? contextStroke}) {
    if (style.strokeNone) return null;
    if (style.strokeContextStroke && contextStroke != null) {
      return contextStroke;
    }
    final base = style.stroke;
    if (base == null) return null;
    return _adaptColor(base, isFill: false);
  }

  void _paintNode(
    Canvas canvas,
    SafeSvgNode node,
    double parentOpacity,
    Color? contextStroke,
    double scale,
  ) {
    final opacity = (parentOpacity * node.style.opacity).clamp(0.0, 1.0);
    if (opacity <= 0.001) return;

    canvas.save();
    _applyTransforms(canvas, node.transforms);

    switch (node) {
      case SafeSvgGroup(:final children):
        for (final child in children) {
          _paintNode(canvas, child, opacity, contextStroke, scale);
        }
      case SafeSvgRect(
        :final x,
        :final y,
        :final width,
        :final height,
        :final rx,
        :final ry,
      ):
        final path = Path();
        if (rx > 0 || ry > 0) {
          path.addRRect(
            RRect.fromRectXY(Rect.fromLTWH(x, y, width, height), rx, ry),
          );
        } else {
          path.addRect(Rect.fromLTWH(x, y, width, height));
        }
        _paintPath(canvas, path, node.style, opacity, contextStroke, scale);
      case SafeSvgCircle(:final cx, :final cy, :final r):
        final path = Path()
          ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
        _paintPath(canvas, path, node.style, opacity, contextStroke, scale);
      case SafeSvgEllipse(:final cx, :final cy, :final rx, :final ry):
        final path = Path()
          ..addOval(
            Rect.fromCenter(
              center: Offset(cx, cy),
              width: rx * 2,
              height: ry * 2,
            ),
          );
        _paintPath(canvas, path, node.style, opacity, contextStroke, scale);
      case SafeSvgLine(:final x1, :final y1, :final x2, :final y2):
        final path = Path()
          ..moveTo(x1, y1)
          ..lineTo(x2, y2);
        final stroke = _paintPath(
          canvas,
          path,
          node.style,
          opacity,
          contextStroke,
          scale,
          defaultFilled: false,
        );
        final dx = x2 - x1, dy = y2 - y1;
        if (dx * dx + dy * dy > 1e-9) {
          final angle = math.atan2(dy, dx);
          _paintMarkers(
            canvas,
            node.style,
            opacity,
            stroke,
            scale,
            startPoint: (x1, y1),
            startAngle: angle,
            endPoint: (x2, y2),
            endAngle: angle,
          );
        }
      case SafeSvgPoly(:final points, :final closed):
        final path = Path()
          ..addPolygon([for (final (x, y) in points) Offset(x, y)], closed);
        final stroke = _paintPath(
          canvas,
          path,
          node.style,
          opacity,
          contextStroke,
          scale,
          defaultFilled: closed,
        );
        if (!closed && points.length >= 2) {
          final (x0, y0) = points.first;
          final (x1, y1) = points[1];
          final (xn1, yn1) = points[points.length - 2];
          final (xn, yn) = points.last;
          _paintMarkers(
            canvas,
            node.style,
            opacity,
            stroke,
            scale,
            startPoint: (x0, y0),
            startAngle: math.atan2(y1 - y0, x1 - x0),
            endPoint: (xn, yn),
            endAngle: math.atan2(yn - yn1, xn - xn1),
          );
        }
      case SafeSvgPath(:final parsed):
        final path = _buildFlutterPath(parsed.commands);
        final inMarker = contextStroke != null && node.style.fill == null;
        final stroke = _paintPath(
          canvas,
          path,
          node.style,
          opacity,
          contextStroke,
          scale,
          defaultFilled: node.style.stroke == null,
          markerFallbackFill: inMarker ? contextStroke : null,
        );
        _paintMarkers(
          canvas,
          node.style,
          opacity,
          stroke,
          scale,
          startPoint: parsed.startPoint,
          startAngle: parsed.startAngle,
          endPoint: parsed.endPoint,
          endAngle: parsed.endAngle,
        );
      case SafeSvgText():
        _paintText(canvas, node, opacity, contextStroke, scale);
    }

    canvas.restore();
  }

  Color? _paintPath(
    Canvas canvas,
    Path path,
    SafeSvgStyle style,
    double opacity,
    Color? contextStroke,
    double scale, {
    bool defaultFilled = true,
    Color? markerFallbackFill,
  }) {
    final fillColor =
        _resolveFill(
          style,
          defaultFilled: defaultFilled && markerFallbackFill == null,
          contextStroke: contextStroke,
        ) ??
        (style.fillNone ? null : markerFallbackFill);
    if (fillColor != null) {
      final a = (fillColor.a * opacity * style.fillOpacity).clamp(0.0, 1.0);
      canvas.drawPath(
        path,
        Paint()
          ..color = fillColor.withValues(alpha: a)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
    final strokeColor = _resolveStroke(style, contextStroke: contextStroke);
    if (strokeColor != null) {
      final a = (strokeColor.a * opacity * style.strokeOpacity).clamp(0.0, 1.0);
      final rawSw = style.strokeWidth ?? 1.5;
      final sw = scale > 0.05 ? math.max(rawSw, 1.15 / scale) : rawSw;
      final paint = Paint()
        ..color = strokeColor.withValues(alpha: a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = switch (style.strokeLinecap) {
          'butt' => StrokeCap.butt,
          'square' => StrokeCap.square,
          _ => StrokeCap.round,
        }
        ..strokeJoin = switch (style.strokeLinejoin) {
          'miter' => StrokeJoin.miter,
          'bevel' => StrokeJoin.bevel,
          _ => StrokeJoin.round,
        }
        ..isAntiAlias = true;
      final drawn = style.strokeDasharray != null
          ? _dashPath(path, style.strokeDasharray!)
          : path;
      canvas.drawPath(drawn, paint);
    }
    return strokeColor ?? fillColor;
  }

  void _paintMarkers(
    Canvas canvas,
    SafeSvgStyle style,
    double opacity,
    Color? strokeColor,
    double scale, {
    (double, double)? startPoint,
    double? startAngle,
    (double, double)? endPoint,
    double? endAngle,
  }) {
    final sw = style.strokeWidth ?? 1.5;
    if (style.markerStart != null && startPoint != null && startAngle != null) {
      final marker = doc.markers[style.markerStart];
      if (marker != null) {
        _drawMarker(
          canvas,
          marker,
          startPoint,
          startAngle,
          sw,
          opacity,
          strokeColor,
          scale,
          isStart: true,
        );
      }
    }
    if (style.markerEnd != null && endPoint != null && endAngle != null) {
      final marker = doc.markers[style.markerEnd];
      if (marker != null) {
        _drawMarker(
          canvas,
          marker,
          endPoint,
          endAngle,
          sw,
          opacity,
          strokeColor,
          scale,
          isStart: false,
        );
      }
    }
  }

  void _drawMarker(
    Canvas canvas,
    SafeSvgMarker marker,
    (double, double) at,
    double tangentRadians,
    double strokeWidth,
    double opacity,
    Color? strokeColor,
    double scale, {
    required bool isStart,
  }) {
    final angle = switch (marker.orient) {
      'auto-start-reverse' =>
        isStart ? tangentRadians + math.pi : tangentRadians,
      'auto' => tangentRadians,
      _ => (double.tryParse(marker.orient) ?? 0) * math.pi / 180,
    };
    final unit = strokeWidth.clamp(1.0, 3.0);
    final sx = (marker.markerWidth * unit) / marker.viewWidth;
    final sy = (marker.markerHeight * unit) / marker.viewHeight;

    canvas.save();
    canvas.translate(at.$1, at.$2);
    canvas.rotate(angle);
    canvas.scale(sx, sy);
    canvas.translate(-marker.refX, -marker.refY);
    for (final node in marker.nodes) {
      _paintNode(canvas, node, opacity, strokeColor, scale);
    }
    canvas.restore();
  }

  void _paintText(
    Canvas canvas,
    SafeSvgText node,
    double opacity,
    Color? contextStroke,
    double scale,
  ) {
    var curX = node.x;
    var curY = node.y;
    for (final span in node.spans) {
      final s = span.style;
      if (span.x != null) curX = span.x!;
      if (span.y != null) curY = span.y!;
      curX += span.dx;
      curY += span.dy;
      final fill =
          _resolveFill(s, defaultFilled: true, contextStroke: contextStroke) ??
          ink;
      final a = (fill.a * opacity * s.fillOpacity).clamp(0.0, 1.0);
      final baseSize = s.fontSize ?? 14.0;
      // 避免桌面大 viewBox 缩到手机屏后文字缩成蚂蚁字，按比例温和兜底可读字号。
      final minLogical = scale > 0.05 ? 11.2 / scale : baseSize;
      final fontSize = baseSize < minLogical
          ? math.min(minLogical, baseSize * 1.4)
          : baseSize;
      final weight = _fontWeight(s.fontWeight);
      final tp = TextPainter(
        text: TextSpan(
          text: span.text,
          style: labelStyle.copyWith(
            color: fill.withValues(alpha: a),
            fontSize: fontSize,
            fontWeight: weight,
            height: 1.2,
          ),
        ),
        textDirection: direction,
        maxLines: 2,
      )..layout(maxWidth: math.max(120, doc.fitWidth * 0.94));

      final dx = switch (s.textAnchor) {
        'middle' => curX - tp.width / 2,
        'end' => curX - tp.width,
        _ => curX,
      };
      final dy = switch (s.dominantBaseline) {
        'middle' || 'central' => curY - tp.height / 2,
        'hanging' || 'text-before-edge' => curY,
        'text-after-edge' || 'ideographic' => curY - tp.height,
        _ => curY - tp.height * 0.78,
      };
      tp.paint(canvas, Offset(dx, dy));
      tp.dispose();
    }
  }

  static FontWeight _fontWeight(int? w) => switch (w) {
    null => FontWeight.w500,
    <= 300 => FontWeight.w300,
    <= 400 => FontWeight.w400,
    <= 500 => FontWeight.w500,
    <= 600 => FontWeight.w600,
    _ => FontWeight.w700,
  };

  static Path _buildFlutterPath(List<SvgPathCommand> commands) {
    final path = Path();
    for (final cmd in commands) {
      switch (cmd) {
        case SvgMoveTo(:final x, :final y):
          path.moveTo(x, y);
        case SvgLineTo(:final x, :final y):
          path.lineTo(x, y);
        case SvgCubicTo(
          :final x1,
          :final y1,
          :final x2,
          :final y2,
          :final x,
          :final y,
        ):
          path.cubicTo(x1, y1, x2, y2, x, y);
        case SvgQuadTo(:final x1, :final y1, :final x, :final y):
          path.quadraticBezierTo(x1, y1, x, y);
        case SvgArcTo(
          :final rx,
          :final ry,
          :final rotation,
          :final largeArc,
          :final clockwise,
          :final x,
          :final y,
        ):
          if (rx <= 0 || ry <= 0) {
            path.lineTo(x, y);
          } else {
            path.arcToPoint(
              Offset(x, y),
              radius: Radius.elliptical(rx, ry),
              rotation: rotation,
              largeArc: largeArc,
              clockwise: clockwise,
            );
          }
        case SvgClosePath():
          path.close();
      }
    }
    return path;
  }

  static Path _dashPath(Path source, List<double> pattern) {
    final out = Path();
    final dashes = pattern.length.isOdd ? [...pattern, ...pattern] : pattern;
    for (final metric in source.computeMetrics()) {
      var dist = 0.0;
      var idx = 0;
      var segments = 0;
      while (dist < metric.length && segments < 256) {
        final len = dashes[idx % dashes.length].clamp(1.0, 200.0);
        final next = math.min(dist + len, metric.length);
        if (idx.isEven) {
          out.addPath(metric.extractPath(dist, next), Offset.zero);
          segments++;
        }
        dist = next;
        idx++;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(_SafeSvgPainter old) =>
      old.doc != doc ||
      old.dark != dark ||
      old.ink != ink ||
      old.surface != surface ||
      old.labelStyle != labelStyle ||
      old.direction != direction;
}
