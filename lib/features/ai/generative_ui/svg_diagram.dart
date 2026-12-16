import 'dart:math' as math;
import 'dart:ui' show Color;

import 'schema.dart' show gugaLocalClaim;

/// 纯静态白名单 SVG 文档。严格拦截脚本、事件、外链、外部图片与嵌入 HTML。
class SafeSvgDocument {
  const SafeSvgDocument({
    required this.minX,
    required this.minY,
    required this.width,
    required this.height,
    required this.fitMinX,
    required this.fitMinY,
    required this.fitWidth,
    required this.fitHeight,
    required this.nodes,
    required this.markers,
    this.title,
    this.description,
  });

  final double minX, minY, width, height;
  final double fitMinX, fitMinY, fitWidth, fitHeight;
  final List<SafeSvgNode> nodes;
  final Map<String, SafeSvgMarker> markers;
  final String? title, description;

  /// 用于多轮对话上下文摘要和无障碍朗读的可见文字，不暴露原始 XML。
  List<String> get labels {
    final out = <String>[];
    void visit(List<SafeSvgNode> list) {
      for (final node in list) {
        if (node is SafeSvgText) {
          final t = node.fullText.trim();
          if (t.isNotEmpty) out.add(t);
        } else if (node is SafeSvgGroup) {
          visit(node.children);
        }
      }
    }

    visit(nodes);
    return out;
  }

  String get semanticSummary {
    final parts = <String>[];
    if (title != null && title!.trim().isNotEmpty) {
      parts.add(title!.trim());
    }
    if (description != null && description!.trim().isNotEmpty) {
      parts.add(description!.trim());
    }
    final seen = <String>{...parts};
    for (final label in labels) {
      if (seen.add(label)) parts.add(label);
      if (parts.length >= 14) break;
    }
    final joined = parts.join(' · ');
    if (joined.isEmpty) return '示意图';
    return joined.runes.length > 260
        ? '${String.fromCharCodes(joined.runes.take(260))}…'
        : joined;
  }
}

class SafeSvgMarker {
  const SafeSvgMarker({
    required this.id,
    required this.minX,
    required this.minY,
    required this.viewWidth,
    required this.viewHeight,
    required this.refX,
    required this.refY,
    required this.markerWidth,
    required this.markerHeight,
    required this.orient,
    required this.nodes,
  });

  final String id;
  final double minX, minY, viewWidth, viewHeight;
  final double refX, refY, markerWidth, markerHeight;
  final String orient; // 'auto' | 'auto-start-reverse' | numeric degrees
  final List<SafeSvgNode> nodes;
}

class SafeSvgStyle {
  const SafeSvgStyle({
    this.fill,
    this.fillNone = false,
    this.stroke,
    this.strokeNone = false,
    this.strokeWidth,
    this.strokeDasharray,
    this.strokeLinecap,
    this.strokeLinejoin,
    this.opacity = 1.0,
    this.fillOpacity = 1.0,
    this.strokeOpacity = 1.0,
    this.fontSize,
    this.fontWeight,
    this.textAnchor,
    this.dominantBaseline,
    this.markerStart,
    this.markerEnd,
    this.fillContextStroke = false,
    this.strokeContextStroke = false,
  });

  final Color? fill, stroke;
  final bool fillNone, strokeNone;
  final double? strokeWidth, fontSize;
  final List<double>? strokeDasharray;
  final String? strokeLinecap, strokeLinejoin;
  final double opacity, fillOpacity, strokeOpacity;
  final int? fontWeight;
  final String? textAnchor, dominantBaseline;
  final String? markerStart, markerEnd;
  final bool fillContextStroke, strokeContextStroke;

  SafeSvgStyle inheritFrom(SafeSvgStyle parent) => SafeSvgStyle(
    fill: fillNone ? null : (fill ?? (fillContextStroke ? null : parent.fill)),
    fillNone:
        fillNone || (fill == null && !fillContextStroke && parent.fillNone),
    stroke: strokeNone
        ? null
        : (stroke ?? (strokeContextStroke ? null : parent.stroke)),
    strokeNone:
        strokeNone ||
        (stroke == null && !strokeContextStroke && parent.strokeNone),
    strokeWidth: strokeWidth ?? parent.strokeWidth,
    strokeDasharray: strokeDasharray ?? parent.strokeDasharray,
    strokeLinecap: strokeLinecap ?? parent.strokeLinecap,
    strokeLinejoin: strokeLinejoin ?? parent.strokeLinejoin,
    opacity: opacity,
    fillOpacity: fillOpacity * parent.fillOpacity,
    strokeOpacity: strokeOpacity * parent.strokeOpacity,
    fontSize: fontSize ?? parent.fontSize,
    fontWeight: fontWeight ?? parent.fontWeight,
    textAnchor: textAnchor ?? parent.textAnchor,
    dominantBaseline: dominantBaseline ?? parent.dominantBaseline,
    markerStart: markerStart,
    markerEnd: markerEnd,
    fillContextStroke:
        fillContextStroke ||
        (fill == null && !fillNone && parent.fillContextStroke),
    strokeContextStroke:
        strokeContextStroke ||
        (stroke == null && !strokeNone && parent.strokeContextStroke),
  );
}

sealed class SafeSvgTransform {
  const SafeSvgTransform();
}

class SafeSvgTranslate extends SafeSvgTransform {
  const SafeSvgTranslate(this.dx, this.dy);
  final double dx, dy;
}

class SafeSvgRotate extends SafeSvgTransform {
  const SafeSvgRotate(this.degrees, [this.cx = 0, this.cy = 0]);
  final double degrees, cx, cy;
}

class SafeSvgScale extends SafeSvgTransform {
  const SafeSvgScale(this.sx, this.sy);
  final double sx, sy;
}

sealed class SafeSvgNode {
  const SafeSvgNode({required this.style, required this.transforms});
  final SafeSvgStyle style;
  final List<SafeSvgTransform> transforms;
}

class SafeSvgGroup extends SafeSvgNode {
  const SafeSvgGroup({
    required super.style,
    required super.transforms,
    required this.children,
  });
  final List<SafeSvgNode> children;
}

class SafeSvgRect extends SafeSvgNode {
  const SafeSvgRect({
    required super.style,
    required super.transforms,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rx = 0,
    this.ry = 0,
  });
  final double x, y, width, height, rx, ry;
}

class SafeSvgCircle extends SafeSvgNode {
  const SafeSvgCircle({
    required super.style,
    required super.transforms,
    required this.cx,
    required this.cy,
    required this.r,
  });
  final double cx, cy, r;
}

class SafeSvgEllipse extends SafeSvgNode {
  const SafeSvgEllipse({
    required super.style,
    required super.transforms,
    required this.cx,
    required this.cy,
    required this.rx,
    required this.ry,
  });
  final double cx, cy, rx, ry;
}

class SafeSvgLine extends SafeSvgNode {
  const SafeSvgLine({
    required super.style,
    required super.transforms,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });
  final double x1, y1, x2, y2;
}

class SafeSvgPoly extends SafeSvgNode {
  const SafeSvgPoly({
    required super.style,
    required super.transforms,
    required this.points,
    required this.closed,
  });
  final List<(double, double)> points;
  final bool closed;
}

class SafeSvgPath extends SafeSvgNode {
  SafeSvgPath({
    required super.style,
    required super.transforms,
    required this.d,
  }) : parsed = parseSvgPathData(d);
  final String d;
  final ParsedSvgPath parsed;
}

class SafeSvgTspan {
  const SafeSvgTspan({
    required this.text,
    required this.style,
    this.x,
    this.y,
    this.dx = 0,
    this.dy = 0,
  });
  final String text;
  final SafeSvgStyle style;
  final double? x, y;
  final double dx, dy;
}

class SafeSvgText extends SafeSvgNode {
  const SafeSvgText({
    required super.style,
    required super.transforms,
    required this.x,
    required this.y,
    required this.spans,
  });
  final double x, y;
  final List<SafeSvgTspan> spans;

  String get fullText => spans.map((s) => s.text).join(' ').trim();
}

const _maxSvgBytes = 64 * 1024;
const _maxSvgNodes = 260;
const _maxSvgDepth = 16;

const _allowedTags = {
  'svg',
  'g',
  'defs',
  'marker',
  'rect',
  'circle',
  'ellipse',
  'line',
  'polyline',
  'polygon',
  'path',
  'text',
  'tspan',
  'title',
  'desc',
};

final _forbiddenMarkup = RegExp(
  r'<\s*(?:script|foreignobject|iframe|object|embed|image|a|animate|set|use|style|link|meta)\b|'
  r'\bon[a-z]+\s*=|javascript\s*:|data\s*:|https?://|file://|<!doctype|<!entity',
  caseSensitive: false,
);

enum SvgIssue { syntax, unsupported, forbidden, claim }

typedef SvgInspection = ({SafeSvgDocument? document, SvgIssue? issue});

/// 调试只记录拒绝类别。XML 内容、标注和解析异常不进入日志。
SvgInspection inspectSvg(String raw) {
  var issue = SvgIssue.syntax;
  try {
    final doc = _parseSvg(raw, (reason) => issue = reason);
    return (document: doc, issue: doc == null ? issue : null);
  } on FormatException {
    return (document: null, issue: SvgIssue.syntax);
  }
}

final _svgXmlns = RegExp(
  r'''\s+xmlns\s*=\s*(?:"http://www\.w3\.org/2000/svg"|'http://www\.w3\.org/2000/svg')''',
  caseSensitive: false,
);

/// 严格白名单解析纯静态 SVG。任何不合法、含脚本/外链/未知危险标签的输入直接返回 null。
SafeSvgDocument? parseSafeSvg(String raw) => inspectSvg(raw).document;

SafeSvgDocument? _parseSvg(String raw, void Function(SvgIssue) reject) {
  final source = raw.trim();
  if (source.isEmpty || source.length > _maxSvgBytes) return null;
  final sanitizedCheck = source.replaceAll(_svgXmlns, '');
  if (_forbiddenMarkup.hasMatch(sanitizedCheck)) {
    reject(SvgIssue.forbidden);
    return null;
  }
  final cleaned = source
      .replaceAll(RegExp(r'<\?xml[\s\S]*?\?>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
      .trim();
  if (!cleaned.toLowerCase().startsWith('<svg')) return null;

  final root = _XmlParser(cleaned).parseRoot();
  if (root == null || root.tag != 'svg') return null;
  // 检查整棵树，不能静默漏掉某条边、标注或 defs 中不支持的对象。
  var elements = 0;
  bool allowed(_XmlElement el, int depth) {
    if (depth > _maxSvgDepth ||
        ++elements > _maxSvgNodes ||
        !_allowedTags.contains(el.tag) ||
        (depth > 0 && el.tag == 'svg')) {
      reject(SvgIssue.unsupported);
      return false;
    }
    if (el.attrs.keys.any(
      (k) =>
          k == 'href' ||
          k.endsWith(':href') ||
          k.startsWith('on') ||
          k == 'style',
    )) {
      reject(SvgIssue.forbidden);
      return false;
    }
    return el.children.every((child) => allowed(child, depth + 1));
  }

  if (!allowed(root, 0)) return null;
  final visible = _cleanText(
    root.innerText,
  ).replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '');
  if (gugaLocalClaim.hasMatch(visible) ||
      gugaLocalClaim.hasMatch(visible.replaceAll(RegExp(r'\s+'), ''))) {
    reject(SvgIssue.claim);
    return null;
  }

  final bounds = _parseViewBox(root.attrs);
  if (bounds == null) return null;
  final (minX, minY, width, height) = bounds;
  if (width < 40 ||
      width > 2400 ||
      height < 40 ||
      height > 2800 ||
      width / height > 8 ||
      height / width > 5) {
    return null;
  }

  final markers = <String, SafeSvgMarker>{};
  String? title, desc;
  var nodeCount = 0;

  SafeSvgNode? buildNode(_XmlElement el, SafeSvgStyle parentStyle, int depth) {
    if (depth > _maxSvgDepth || nodeCount >= _maxSvgNodes) return null;
    if (!_allowedTags.contains(el.tag)) return null;
    final style = _parseStyle(el.attrs).inheritFrom(parentStyle);
    final transforms = parseSafeSvgTransforms(el.attrs['transform']);
    if (transforms == null) throw const FormatException();

    switch (el.tag) {
      case 'defs':
        for (final child in el.children) {
          if (child.tag == 'marker') {
            final marker = _buildMarker(child, buildNode, depth + 1);
            if (marker != null && markers.length < 24) {
              markers[marker.id] = marker;
            }
          }
        }
        return null;
      case 'title':
        title ??= _cleanText(el.innerText);
        return null;
      case 'desc':
        desc ??= _cleanText(el.innerText);
        return null;
      case 'marker':
        final marker = _buildMarker(el, buildNode, depth + 1);
        if (marker != null && markers.length < 24) {
          markers[marker.id] = marker;
        }
        return null;
      case 'g':
        final kids = <SafeSvgNode>[];
        for (final child in el.children) {
          final built = buildNode(child, style, depth + 1);
          if (built != null) kids.add(built);
        }
        if (kids.isEmpty) return null;
        return SafeSvgGroup(
          style: style,
          transforms: transforms,
          children: kids,
        );
      case 'rect':
        final w = _parseNum(el.attrs['width']);
        final h = _parseNum(el.attrs['height']);
        if (w == null || h == null || w <= 0 || h <= 0) return null;
        final x = _parseNum(el.attrs['x']) ?? 0;
        final y = _parseNum(el.attrs['y']) ?? 0;
        final rxRaw = _parseNum(el.attrs['rx']);
        final ryRaw = _parseNum(el.attrs['ry']);
        final rx = (rxRaw ?? ryRaw ?? 0).clamp(0.0, w / 2);
        final ry = (ryRaw ?? rxRaw ?? 0).clamp(0.0, h / 2);
        nodeCount++;
        return SafeSvgRect(
          style: style,
          transforms: transforms,
          x: x,
          y: y,
          width: w,
          height: h,
          rx: rx,
          ry: ry,
        );
      case 'circle':
        final r = _parseNum(el.attrs['r']);
        if (r == null || r <= 0) return null;
        nodeCount++;
        return SafeSvgCircle(
          style: style,
          transforms: transforms,
          cx: _parseNum(el.attrs['cx']) ?? 0,
          cy: _parseNum(el.attrs['cy']) ?? 0,
          r: r,
        );
      case 'ellipse':
        final rx = _parseNum(el.attrs['rx']);
        final ry = _parseNum(el.attrs['ry']);
        if (rx == null || ry == null || rx <= 0 || ry <= 0) return null;
        nodeCount++;
        return SafeSvgEllipse(
          style: style,
          transforms: transforms,
          cx: _parseNum(el.attrs['cx']) ?? 0,
          cy: _parseNum(el.attrs['cy']) ?? 0,
          rx: rx,
          ry: ry,
        );
      case 'line':
        final x1 = _parseNum(el.attrs['x1']) ?? 0;
        final y1 = _parseNum(el.attrs['y1']) ?? 0;
        final x2 = _parseNum(el.attrs['x2']) ?? 0;
        final y2 = _parseNum(el.attrs['y2']) ?? 0;
        nodeCount++;
        return SafeSvgLine(
          style: style,
          transforms: transforms,
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
        );
      case 'polyline':
      case 'polygon':
        final pts = _parsePoints(el.attrs['points']);
        if (pts == null || pts.length < 2) return null;
        nodeCount++;
        return SafeSvgPoly(
          style: style,
          transforms: transforms,
          points: pts,
          closed: el.tag == 'polygon',
        );
      case 'path':
        final d = el.attrs['d']?.trim();
        if (d == null || d.isEmpty || d.length > 4096) return null;
        if (!RegExp(r'^[MmLlHhVvCcSsQqTtAaZz0-9eE.,+\-\s]+$').hasMatch(d)) {
          return null;
        }
        nodeCount++;
        return SafeSvgPath(style: style, transforms: transforms, d: d);
      case 'text':
        final x = _parseNum(el.attrs['x']) ?? 0;
        final y = _parseNum(el.attrs['y']) ?? 0;
        final spans = <SafeSvgTspan>[];
        if (el.children.isEmpty) {
          final txt = _cleanText(el.text);
          if (txt.isNotEmpty) {
            spans.add(SafeSvgTspan(text: txt, style: style));
          }
        } else {
          for (final item in el.content) {
            if (item is String) {
              final txt = _cleanText(item);
              if (txt.isNotEmpty) {
                spans.add(SafeSvgTspan(text: txt, style: style));
              }
            } else if (item is _XmlElement && item.tag == 'tspan') {
              final txt = _cleanText(item.innerText);
              if (txt.isEmpty) continue;
              final spanStyle = _parseStyle(item.attrs).inheritFrom(style);
              spans.add(
                SafeSvgTspan(
                  text: txt,
                  style: spanStyle,
                  x: _parseNum(item.attrs['x']),
                  y: _parseNum(item.attrs['y']),
                  dx: _parseNum(item.attrs['dx']) ?? 0,
                  dy: _parseNum(item.attrs['dy']) ?? 0,
                ),
              );
            }
          }
        }
        if (spans.isEmpty) return null;
        nodeCount++;
        return SafeSvgText(
          style: style,
          transforms: transforms,
          x: x,
          y: y,
          spans: spans,
        );
      default:
        return null;
    }
  }

  final rootStyle = _parseStyle(root.attrs);
  final nodes = <SafeSvgNode>[];
  for (final child in root.children) {
    final built = buildNode(child, rootStyle, 1);
    if (built != null) nodes.add(built);
  }
  if (nodes.isEmpty) return null;

  final foreground = _stripBackdrop(nodes, minX, minY, width, height);
  final fit = _computeFitBounds(foreground, minX, minY, width, height);

  return SafeSvgDocument(
    minX: minX,
    minY: minY,
    width: width,
    height: height,
    fitMinX: fit.$1,
    fitMinY: fit.$2,
    fitWidth: fit.$3,
    fitHeight: fit.$4,
    nodes: List.unmodifiable(foreground),
    markers: Map.unmodifiable(markers),
    title: title,
    description: desc,
  );
}

/// 去掉模型在最外层手画的整幅浅灰/纯白背景底框，避免手机端出现“卡片里套卡片”吃掉宽度。
List<SafeSvgNode> _stripBackdrop(
  List<SafeSvgNode> nodes,
  double minX,
  double minY,
  double width,
  double height,
) {
  if (nodes.length < 2) return nodes;
  final first = nodes.first;
  if (first is! SafeSvgRect || first.transforms.isNotEmpty) return nodes;
  if (first.width < width * 0.80 || first.height < height * 0.80) return nodes;
  final fill = first.style.fill;
  final neutralBackdrop =
      first.style.fillNone || (fill != null && _isLightNeutral(fill));
  final stroke = first.style.stroke;
  final subtleBorder =
      stroke == null || first.style.strokeNone || _isLightNeutral(stroke);
  if (!neutralBackdrop || !subtleBorder) return nodes;
  return nodes.sublist(1);
}

bool _isLightNeutral(Color c) {
  final r = c.r, g = c.g, b = c.b;
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final l = (maxC + minC) / 2;
  // 高明度区间用 RGB 色度差（而非 HSL 饱和度）判断中性浅灰/白底，准确覆盖 #f8fafc/#e2e8f0 等色值。
  return (maxC - minC) < 0.065 && l > 0.80;
}

/// 紧贴实际内容裁剪多余外边距，保留舒适呼吸留白，让手机窄屏也能清晰阅读。
(double, double, double, double) _computeFitBounds(
  List<SafeSvgNode> nodes,
  double minX,
  double minY,
  double width,
  double height,
) {
  var left = double.infinity, top = double.infinity;
  var right = double.negativeInfinity, bottom = double.negativeInfinity;
  var bail = false;

  void include(double x, double y) {
    if (!x.isFinite || !y.isFinite) return;
    if (x < left) left = x;
    if (x > right) right = x;
    if (y < top) top = y;
    if (y > bottom) bottom = y;
  }

  void walk(List<SafeSvgNode> list, double tx, double ty) {
    for (final node in list) {
      var dx = tx, dy = ty;
      for (final t in node.transforms) {
        if (t is SafeSvgTranslate) {
          dx += t.dx;
          dy += t.dy;
        } else {
          bail = true;
          return;
        }
      }
      final sw = (node.style.strokeWidth ?? 1.5) / 2 + 2;
      switch (node) {
        case SafeSvgGroup(:final children):
          walk(children, dx, dy);
        case SafeSvgRect(:final x, :final y, :final width, :final height):
          include(dx + x - sw, dy + y - sw);
          include(dx + x + width + sw, dy + y + height + sw);
        case SafeSvgCircle(:final cx, :final cy, :final r):
          include(dx + cx - r - sw, dy + cy - r - sw);
          include(dx + cx + r + sw, dy + cy + r + sw);
        case SafeSvgEllipse(:final cx, :final cy, :final rx, :final ry):
          include(dx + cx - rx - sw, dy + cy - ry - sw);
          include(dx + cx + rx + sw, dy + cy + ry + sw);
        case SafeSvgLine(:final x1, :final y1, :final x2, :final y2):
          final m = sw + 6;
          include(dx + math.min(x1, x2) - m, dy + math.min(y1, y2) - m);
          include(dx + math.max(x1, x2) + m, dy + math.max(y1, y2) + m);
        case SafeSvgPoly(:final points):
          for (final (px, py) in points) {
            include(dx + px - sw, dy + py - sw);
            include(dx + px + sw, dy + py + sw);
          }
        case SafeSvgPath(:final parsed):
          for (final cmd in parsed.commands) {
            switch (cmd) {
              case SvgMoveTo(:final x, :final y):
              case SvgLineTo(:final x, :final y):
                include(dx + x - sw, dy + y - sw);
                include(dx + x + sw, dy + y + sw);
              case SvgCubicTo(
                :final x1,
                :final y1,
                :final x2,
                :final y2,
                :final x,
                :final y,
              ):
                include(dx + x1, dy + y1);
                include(dx + x2, dy + y2);
                include(dx + x, dy + y);
              case SvgQuadTo(:final x1, :final y1, :final x, :final y):
                include(dx + x1, dy + y1);
                include(dx + x, dy + y);
              case SvgArcTo(:final x, :final y):
                include(dx + x - sw, dy + y - sw);
                include(dx + x + sw, dy + y + sw);
              case SvgClosePath():
                break;
            }
          }
        case SafeSvgText(:final x, :final y, :final spans):
          var curX = x, curY = y;
          for (final span in spans) {
            if (span.x != null) curX = span.x!;
            if (span.y != null) curY = span.y!;
            curX += span.dx;
            curY += span.dy;
            final fs = span.style.fontSize ?? 14.0;
            var estW = 0.0;
            for (final r in span.text.runes) {
              estW += r < 128 ? fs * 0.65 : fs * 1.05;
            }
            final ax = dx + curX;
            final ay = dy + curY;
            switch (span.style.textAnchor) {
              case 'middle':
                include(ax - estW / 2, ay - fs);
                include(ax + estW / 2, ay + fs * 0.55);
              case 'end':
                include(ax - estW, ay - fs);
                include(ax, ay + fs * 0.55);
              default:
                include(ax, ay - fs);
                include(ax + estW, ay + fs * 0.55);
            }
          }
      }
      if (bail) return;
    }
  }

  walk(nodes, 0, 0);
  if (bail || !left.isFinite || right <= left || bottom <= top) {
    return (minX, minY, width, height);
  }
  const pad = 12.0;
  final fLeft = math.max(minX, left - pad);
  final fTop = math.max(minY, top - pad);
  final fRight = math.min(minX + width, right + pad);
  final fBottom = math.min(minY + height, bottom + pad);
  final fW = fRight - fLeft;
  final fH = fBottom - fTop;
  if (fW < 40 || fH < 40 || fW / fH > 8 || fH / fW > 5) {
    return (minX, minY, width, height);
  }
  return (fLeft, fTop, fW, fH);
}

SafeSvgMarker? _buildMarker(
  _XmlElement el,
  SafeSvgNode? Function(_XmlElement, SafeSvgStyle, int) buildNode,
  int depth,
) {
  final id = el.attrs['id']?.trim();
  if (id == null || !RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,47}$').hasMatch(id)) {
    return null;
  }
  final vb = _parseViewBox(el.attrs) ?? (0.0, 0.0, 10.0, 10.0);
  final refX = _parseNum(el.attrs['refx']) ?? 0;
  final refY = _parseNum(el.attrs['refy']) ?? 0;
  final mw = (_parseNum(el.attrs['markerwidth']) ?? 8).clamp(2.0, 32.0);
  final mh = (_parseNum(el.attrs['markerheight']) ?? 8).clamp(2.0, 32.0);
  final orient = (el.attrs['orient'] ?? 'auto').trim().toLowerCase();
  final baseStyle = _parseStyle(el.attrs);
  final nodes = <SafeSvgNode>[];
  for (final child in el.children) {
    final built = buildNode(child, baseStyle, depth + 1);
    if (built != null) nodes.add(built);
  }
  if (nodes.isEmpty) return null;
  return SafeSvgMarker(
    id: id,
    minX: vb.$1,
    minY: vb.$2,
    viewWidth: vb.$3 <= 0 ? 10 : vb.$3,
    viewHeight: vb.$4 <= 0 ? 10 : vb.$4,
    refX: refX,
    refY: refY,
    markerWidth: mw,
    markerHeight: mh,
    orient: orient,
    nodes: List.unmodifiable(nodes),
  );
}

(double, double, double, double)? _parseViewBox(Map<String, String> attrs) {
  final vb = attrs['viewbox'];
  if (vb != null && vb.trim().isNotEmpty) {
    final nums = _parseNumberList(vb);
    if (nums.length == 4 && nums[2] > 0 && nums[3] > 0) {
      return (nums[0], nums[1], nums[2], nums[3]);
    }
    return null;
  }
  final w = _parseNum(attrs['width']);
  final h = _parseNum(attrs['height']);
  if (w != null && h != null && w > 0 && h > 0) {
    return (0, 0, w, h);
  }
  return null;
}

String _cleanText(String raw) => _decodeEntities(raw)
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _decodeEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(
    RegExp(r'&(?:#x([0-9a-fA-F]+)|#(\d+)|([a-zA-Z]+));'),
    (m) {
      if (m[1] != null) {
        final code = int.tryParse(m[1]!, radix: 16);
        return code != null && code > 0 && code <= 0x10FFFF
            ? String.fromCharCode(code)
            : '';
      }
      if (m[2] != null) {
        final code = int.tryParse(m[2]!);
        return code != null && code > 0 && code <= 0x10FFFF
            ? String.fromCharCode(code)
            : '';
      }
      return switch (m[3]) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        'nbsp' => ' ',
        'times' => '×',
        'rarr' => '→',
        'larr' => '←',
        'harr' => '↔',
        'uarr' => '↑',
        'darr' => '↓',
        'le' => '≤',
        'ge' => '≥',
        'ne' => '≠',
        'pi' => 'π',
        _ => m[0]!,
      };
    },
  );
}

double? _parseNum(String? raw) {
  if (raw == null) return null;
  final s = raw.trim().replaceFirst(RegExp(r'(?:px|pt|em|rem|%)$'), '');
  final v = double.tryParse(s);
  return v != null && v.isFinite ? v : null;
}

List<double> _parseNumberList(String raw) => [
  for (final m in RegExp(
    r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
  ).allMatches(raw))
    if (double.tryParse(m[0]!) case final double v when v.isFinite) v,
];

List<(double, double)>? _parsePoints(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final nums = _parseNumberList(raw);
  if (nums.length < 4 || nums.length.isOdd || nums.length > 256) return null;
  return [for (var i = 0; i < nums.length; i += 2) (nums[i], nums[i + 1])];
}

String? _parseMarkerRef(String? raw) {
  if (raw == null) return null;
  final m = RegExp(
    r'^url\(\s*#([A-Za-z][A-Za-z0-9_-]{0,47})\s*\)$',
  ).firstMatch(raw.trim());
  return m?[1];
}

SafeSvgStyle _parseStyle(Map<String, String> attrs) {
  final merged = <String, String>{...attrs};
  final inline = attrs['style'];
  if (inline != null && inline.trim().isNotEmpty) {
    for (final part in inline.split(';')) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final k = part.substring(0, colon).trim().toLowerCase();
      final v = part.substring(colon + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) merged[k] = v;
    }
  }

  final fillRaw = merged['fill']?.trim().toLowerCase();
  final strokeRaw = merged['stroke']?.trim().toLowerCase();
  final fillNone = fillRaw == 'none' || fillRaw == 'transparent';
  final strokeNone = strokeRaw == 'none' || strokeRaw == 'transparent';
  final fillContextStroke = fillRaw == 'context-stroke';
  final strokeContextStroke = strokeRaw == 'context-stroke';

  List<double>? dash;
  final dashRaw = merged['stroke-dasharray']?.trim().toLowerCase();
  if (dashRaw != null && dashRaw != 'none' && dashRaw.isNotEmpty) {
    final nums = _parseNumberList(dashRaw).where((n) => n > 0).toList();
    if (nums.isNotEmpty) dash = nums.take(8).toList();
  }

  int? fontWeight;
  final fw = merged['font-weight']?.trim().toLowerCase();
  if (fw != null) {
    fontWeight = switch (fw) {
      'bold' => 700,
      'semibold' => 600,
      'medium' => 500,
      'normal' => 400,
      'light' => 300,
      _ => int.tryParse(fw),
    };
  }

  return SafeSvgStyle(
    fill: fillNone || fillContextStroke ? null : parseSvgColor(fillRaw),
    fillNone: fillNone,
    stroke: strokeNone || strokeContextStroke ? null : parseSvgColor(strokeRaw),
    strokeNone: strokeNone,
    strokeWidth: _parseNum(merged['stroke-width'])?.clamp(0.25, 24.0),
    strokeDasharray: dash,
    strokeLinecap: merged['stroke-linecap']?.trim().toLowerCase(),
    strokeLinejoin: merged['stroke-linejoin']?.trim().toLowerCase(),
    opacity: (_parseNum(merged['opacity']) ?? 1.0).clamp(0.0, 1.0),
    fillOpacity: (_parseNum(merged['fill-opacity']) ?? 1.0).clamp(0.0, 1.0),
    strokeOpacity: (_parseNum(merged['stroke-opacity']) ?? 1.0).clamp(0.0, 1.0),
    fontSize: _parseNum(merged['font-size'])?.clamp(7.0, 64.0),
    fontWeight: fontWeight,
    textAnchor: merged['text-anchor']?.trim().toLowerCase(),
    dominantBaseline:
        (merged['dominant-baseline'] ?? merged['alignment-baseline'])
            ?.trim()
            .toLowerCase(),
    markerStart: _parseMarkerRef(merged['marker-start']),
    markerEnd: _parseMarkerRef(merged['marker-end']),
    fillContextStroke: fillContextStroke,
    strokeContextStroke: strokeContextStroke,
  );
}

List<SafeSvgTransform>? parseSafeSvgTransforms(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  final out = <SafeSvgTransform>[];
  final pattern = RegExp(r'([a-zA-Z]+)\s*\(([^)]*)\)');
  var consumed = 0;
  for (final m in pattern.allMatches(raw)) {
    final gap = raw.substring(consumed, m.start).trim();
    if (gap.isNotEmpty && gap != ',') return null;
    consumed = m.end;
    final fn = m[1]!.toLowerCase();
    final nums = _parseNumberList(m[2]!);
    switch (fn) {
      case 'translate':
        if (nums.isEmpty || nums.length > 2) return null;
        out.add(SafeSvgTranslate(nums[0], nums.length == 2 ? nums[1] : 0));
      case 'rotate':
        if (nums.isEmpty || (nums.length != 1 && nums.length != 3)) return null;
        out.add(
          SafeSvgRotate(
            nums[0],
            nums.length == 3 ? nums[1] : 0,
            nums.length == 3 ? nums[2] : 0,
          ),
        );
      case 'scale':
        if (nums.isEmpty || nums.length > 2) return null;
        out.add(SafeSvgScale(nums[0], nums.length == 2 ? nums[1] : nums[0]));
      default:
        return null;
    }
  }
  if (raw.substring(consumed).trim().isNotEmpty) return null;
  return out;
}

Color? parseSvgColor(String? raw) {
  if (raw == null) return null;
  final s = raw.trim().toLowerCase();
  if (s.isEmpty || s == 'none' || s == 'transparent' || s == 'inherit') {
    return null;
  }
  if (s.startsWith('#')) {
    final hex = s.substring(1);
    if (hex.length == 3) {
      final r = int.tryParse('${hex[0]}${hex[0]}', radix: 16);
      final g = int.tryParse('${hex[1]}${hex[1]}', radix: 16);
      final b = int.tryParse('${hex[2]}${hex[2]}', radix: 16);
      if (r != null && g != null && b != null) {
        return Color.fromARGB(255, r, g, b);
      }
    } else if (hex.length == 6) {
      final v = int.tryParse(hex, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    } else if (hex.length == 8) {
      final rgb = int.tryParse(hex.substring(0, 6), radix: 16);
      final a = int.tryParse(hex.substring(6, 8), radix: 16);
      if (rgb != null && a != null) return Color((a << 24) | rgb);
    }
    return null;
  }
  final rgbMatch = RegExp(
    r'^rgba?\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)(?:\s*,\s*([0-9.]+))?\s*\)$',
  ).firstMatch(s);
  if (rgbMatch != null) {
    final r = double.tryParse(rgbMatch[1]!)?.round().clamp(0, 255);
    final g = double.tryParse(rgbMatch[2]!)?.round().clamp(0, 255);
    final b = double.tryParse(rgbMatch[3]!)?.round().clamp(0, 255);
    final a = rgbMatch[4] == null
        ? 255
        : ((double.tryParse(rgbMatch[4]!) ?? 1.0).clamp(0.0, 1.0) * 255)
              .round();
    if (r != null && g != null && b != null) {
      return Color.fromARGB(a, r, g, b);
    }
  }
  return _namedColors[s];
}

const _namedColors = <String, Color>{
  'black': Color(0xFF000000),
  'white': Color(0xFFFFFFFF),
  'gray': Color(0xFF6B7280),
  'grey': Color(0xFF6B7280),
  'lightgray': Color(0xFFE5E7EB),
  'lightgrey': Color(0xFFE5E7EB),
  'darkgray': Color(0xFF4B5563),
  'darkgrey': Color(0xFF4B5563),
  'silver': Color(0xFFD1D5DB),
  'red': Color(0xFFDC2626),
  'crimson': Color(0xFFDC2626),
  'orange': Color(0xFFEA580C),
  'amber': Color(0xFFD97706),
  'yellow': Color(0xFFCA8A04),
  'green': Color(0xFF16A34A),
  'emerald': Color(0xFF059669),
  'teal': Color(0xFF0D9488),
  'cyan': Color(0xFF0891B2),
  'blue': Color(0xFF2563EB),
  'royalblue': Color(0xFF2563EB),
  'dodgerblue': Color(0xFF2563EB),
  'steelblue': Color(0xFF3B82F6),
  'navy': Color(0xFF1E3A8A),
  'indigo': Color(0xFF4F46E5),
  'purple': Color(0xFF7C3AED),
  'violet': Color(0xFF7C3AED),
  'pink': Color(0xFFDB2777),
  'brown': Color(0xFF92400E),
  'lightblue': Color(0xFFDBEAFE),
  'lightgreen': Color(0xFFDCFCE7),
  'lightyellow': Color(0xFFFEF9C3),
  'lightcoral': Color(0xFFFEE2E2),
};

class _XmlElement {
  _XmlElement(this.tag, this.attrs);
  final String tag;
  final Map<String, String> attrs;
  final content = <Object>[]; // String | _XmlElement

  Iterable<_XmlElement> get children => content.whereType<_XmlElement>();
  String get text => content.whereType<String>().join('');
  String get innerText => content
      .map((c) => c is String ? c : (c as _XmlElement).innerText)
      .join(' ');
}

/// 轻量只读 XML 解析器，专为白名单 SVG 树设计。
class _XmlParser {
  _XmlParser(this.s);
  final String s;
  int i = 0;

  void _skipWs() {
    while (i < s.length && s.codeUnitAt(i) <= 32) {
      i++;
    }
  }

  _XmlElement? parseRoot() {
    _skipWs();
    if (i >= s.length || s[i] != '<') return null;
    final el = _parseElement(0);
    _skipWs();
    return i == s.length ? el : null;
  }

  _XmlElement? _parseElement(int depth) {
    if (depth > _maxSvgDepth + 2 || i >= s.length || s[i] != '<') return null;
    i++; // '<'
    final nameStart = i;
    while (i < s.length && _isNameChar(s.codeUnitAt(i))) {
      i++;
    }
    if (i == nameStart) return null;
    final tag = s.substring(nameStart, i).toLowerCase();
    final attrs = <String, String>{};
    while (i < s.length) {
      _skipWs();
      if (i >= s.length) return null;
      if (s[i] == '/') {
        i++;
        if (i >= s.length || s[i] != '>') return null;
        i++;
        return _XmlElement(tag, attrs);
      }
      if (s[i] == '>') {
        i++;
        break;
      }
      final kStart = i;
      while (i < s.length && _isNameChar(s.codeUnitAt(i))) {
        i++;
      }
      if (i == kStart) return null;
      final key = s.substring(kStart, i).toLowerCase();
      _skipWs();
      if (i >= s.length || s[i] != '=') return null;
      i++;
      _skipWs();
      if (i >= s.length) return null;
      final quote = s[i];
      if (quote != '"' && quote != "'") return null;
      i++;
      final vStart = i;
      while (i < s.length && s[i] != quote) {
        i++;
      }
      if (i >= s.length) return null;
      final value = _decodeEntities(s.substring(vStart, i));
      i++;
      if (attrs.containsKey(key)) return null;
      attrs[key] = value;
    }

    final el = _XmlElement(tag, attrs);
    while (i < s.length) {
      if (s[i] == '<') {
        if (i + 1 < s.length && s[i + 1] == '/') {
          i += 2;
          final endStart = i;
          while (i < s.length && _isNameChar(s.codeUnitAt(i))) {
            i++;
          }
          final closeTag = s.substring(endStart, i).toLowerCase();
          _skipWs();
          if (i >= s.length || s[i] != '>' || closeTag != tag) return null;
          i++;
          return el;
        }
        final child = _parseElement(depth + 1);
        if (child == null) return null;
        el.content.add(child);
      } else {
        final tStart = i;
        while (i < s.length && s[i] != '<') {
          i++;
        }
        el.content.add(s.substring(tStart, i));
      }
    }
    return null;
  }

  static bool _isNameChar(int c) =>
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (c >= 48 && c <= 57) ||
      c == 45 || // -
      c == 95 || // _
      c == 58; // :
}

/// 解析后的单条 SVG 路径及其起止方向（用于 marker-start / marker-end 自动朝向）。
class ParsedSvgPath {
  const ParsedSvgPath({
    required this.commands,
    this.startPoint,
    this.startAngle,
    this.endPoint,
    this.endAngle,
  });

  final List<SvgPathCommand> commands;
  final (double, double)? startPoint, endPoint;
  final double? startAngle, endAngle;
}

sealed class SvgPathCommand {
  const SvgPathCommand();
}

class SvgMoveTo extends SvgPathCommand {
  const SvgMoveTo(this.x, this.y);
  final double x, y;
}

class SvgLineTo extends SvgPathCommand {
  const SvgLineTo(this.x, this.y);
  final double x, y;
}

class SvgCubicTo extends SvgPathCommand {
  const SvgCubicTo(this.x1, this.y1, this.x2, this.y2, this.x, this.y);
  final double x1, y1, x2, y2, x, y;
}

class SvgQuadTo extends SvgPathCommand {
  const SvgQuadTo(this.x1, this.y1, this.x, this.y);
  final double x1, y1, x, y;
}

class SvgArcTo extends SvgPathCommand {
  const SvgArcTo(
    this.rx,
    this.ry,
    this.rotation,
    this.largeArc,
    this.clockwise,
    this.x,
    this.y,
  );
  final double rx, ry, rotation, x, y;
  final bool largeArc, clockwise;
}

class SvgClosePath extends SvgPathCommand {
  const SvgClosePath();
}

/// 完整解析标准 SVG path `d` 字符串（支持 M/L/H/V/C/S/Q/T/A/Z 及相对小写命令）。
ParsedSvgPath parseSvgPathData(String d) {
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtAaZz]|[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
  ).allMatches(d).map((m) => m[0]!).toList();

  final cmds = <SvgPathCommand>[];
  var idx = 0;
  var cx = 0.0, cy = 0.0;
  var sx = 0.0, sy = 0.0;
  double? lastCpx, lastCpy;
  String? lastCmd;
  (double, double)? firstStart, lastEnd;
  double? firstAngle, lastAngle;

  void recordSegment(double x0, double y0, double x1, double y1) {
    final dx = x1 - x0, dy = y1 - y0;
    if (dx * dx + dy * dy < 1e-9) return;
    final a = math.atan2(dy, dx);
    firstStart ??= (x0, y0);
    firstAngle ??= a;
    lastEnd = (x1, y1);
    lastAngle = a;
  }

  bool isNum(int at) =>
      at < tokens.length && !RegExp(r'^[A-Za-z]$').hasMatch(tokens[at]);
  double nextNum() {
    final value = double.parse(tokens[idx++]);
    if (!value.isFinite || value.abs() > 100000) throw const FormatException();
    return value;
  }

  bool nextFlag() => switch (nextNum()) {
    0 => false,
    1 => true,
    _ => throw const FormatException(),
  };

  var active = '';
  if (tokens.isEmpty || tokens.first.toUpperCase() != 'M') {
    throw const FormatException();
  }
  while (idx < tokens.length && cmds.length < 512) {
    if (!isNum(idx)) {
      active = tokens[idx++];
      if (active == 'Z' || active == 'z') {
        recordSegment(cx, cy, sx, sy);
        cmds.add(const SvgClosePath());
        cx = sx;
        cy = sy;
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
        continue;
      }
    }
    // 残缺指令必须立即失败，尤其是只有一个坐标的 M/L，不能原地循环。
    final count = switch (active.toUpperCase()) {
      'H' || 'V' => 1,
      'M' || 'L' || 'T' => 2,
      'Q' || 'S' => 4,
      'C' => 6,
      'A' => 7,
      _ => throw const FormatException(),
    };
    if (idx + count > tokens.length || !isNum(idx)) {
      throw const FormatException();
    }

    switch (active) {
      case 'M':
      case 'm':
        if (idx + 1 >= tokens.length) break;
        final nx = nextNum() + (active == 'm' ? cx : 0);
        final ny = nextNum() + (active == 'm' ? cy : 0);
        cx = sx = nx;
        cy = sy = ny;
        cmds.add(SvgMoveTo(cx, cy));
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
        active = active == 'm' ? 'l' : 'L';
      case 'L':
      case 'l':
        if (idx + 1 >= tokens.length) break;
        final nx = nextNum() + (active == 'l' ? cx : 0);
        final ny = nextNum() + (active == 'l' ? cy : 0);
        recordSegment(cx, cy, nx, ny);
        cx = nx;
        cy = ny;
        cmds.add(SvgLineTo(cx, cy));
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
      case 'H':
      case 'h':
        final nx = nextNum() + (active == 'h' ? cx : 0);
        recordSegment(cx, cy, nx, cy);
        cx = nx;
        cmds.add(SvgLineTo(cx, cy));
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
      case 'V':
      case 'v':
        final ny = nextNum() + (active == 'v' ? cy : 0);
        recordSegment(cx, cy, cx, ny);
        cy = ny;
        cmds.add(SvgLineTo(cx, cy));
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
      case 'C':
      case 'c':
        if (idx + 5 >= tokens.length) {
          idx = tokens.length;
          break;
        }
        final rel = active == 'c';
        final x1 = nextNum() + (rel ? cx : 0);
        final y1 = nextNum() + (rel ? cy : 0);
        final x2 = nextNum() + (rel ? cx : 0);
        final y2 = nextNum() + (rel ? cy : 0);
        final nx = nextNum() + (rel ? cx : 0);
        final ny = nextNum() + (rel ? cy : 0);
        if (firstStart == null) recordSegment(cx, cy, x1, y1);
        recordSegment(x2, y2, nx, ny);
        cmds.add(SvgCubicTo(x1, y1, x2, y2, nx, ny));
        lastCpx = x2;
        lastCpy = y2;
        cx = nx;
        cy = ny;
        lastCmd = active;
      case 'S':
      case 's':
        if (idx + 3 >= tokens.length) {
          idx = tokens.length;
          break;
        }
        final rel = active == 's';
        final hasPrev = const {'C', 'c', 'S', 's'}.contains(lastCmd);
        final x1 = hasPrev && lastCpx != null ? 2 * cx - lastCpx : cx;
        final y1 = hasPrev && lastCpy != null ? 2 * cy - lastCpy : cy;
        final x2 = nextNum() + (rel ? cx : 0);
        final y2 = nextNum() + (rel ? cy : 0);
        final nx = nextNum() + (rel ? cx : 0);
        final ny = nextNum() + (rel ? cy : 0);
        if (firstStart == null) recordSegment(cx, cy, x1, y1);
        recordSegment(x2, y2, nx, ny);
        cmds.add(SvgCubicTo(x1, y1, x2, y2, nx, ny));
        lastCpx = x2;
        lastCpy = y2;
        cx = nx;
        cy = ny;
        lastCmd = active;
      case 'Q':
      case 'q':
        if (idx + 3 >= tokens.length) {
          idx = tokens.length;
          break;
        }
        final rel = active == 'q';
        final x1 = nextNum() + (rel ? cx : 0);
        final y1 = nextNum() + (rel ? cy : 0);
        final nx = nextNum() + (rel ? cx : 0);
        final ny = nextNum() + (rel ? cy : 0);
        if (firstStart == null) recordSegment(cx, cy, x1, y1);
        recordSegment(x1, y1, nx, ny);
        cmds.add(SvgQuadTo(x1, y1, nx, ny));
        lastCpx = x1;
        lastCpy = y1;
        cx = nx;
        cy = ny;
        lastCmd = active;
      case 'T':
      case 't':
        if (idx + 1 >= tokens.length) {
          idx = tokens.length;
          break;
        }
        final rel = active == 't';
        final hasPrev = const {'Q', 'q', 'T', 't'}.contains(lastCmd);
        final x1 = hasPrev && lastCpx != null ? 2 * cx - lastCpx : cx;
        final y1 = hasPrev && lastCpy != null ? 2 * cy - lastCpy : cy;
        final nx = nextNum() + (rel ? cx : 0);
        final ny = nextNum() + (rel ? cy : 0);
        if (firstStart == null) recordSegment(cx, cy, x1, y1);
        recordSegment(x1, y1, nx, ny);
        cmds.add(SvgQuadTo(x1, y1, nx, ny));
        lastCpx = x1;
        lastCpy = y1;
        cx = nx;
        cy = ny;
        lastCmd = active;
      case 'A':
      case 'a':
        if (idx + 6 >= tokens.length) {
          idx = tokens.length;
          break;
        }
        final rel = active == 'a';
        final rx = nextNum().abs();
        final ry = nextNum().abs();
        final rot = nextNum();
        final large = nextFlag();
        final sweep = nextFlag();
        final nx = nextNum() + (rel ? cx : 0);
        final ny = nextNum() + (rel ? cy : 0);
        recordSegment(cx, cy, nx, ny);
        cmds.add(SvgArcTo(rx, ry, rot, large, sweep, nx, ny));
        cx = nx;
        cy = ny;
        lastCpx = null;
        lastCpy = null;
        lastCmd = active;
      default:
        idx = tokens.length;
    }
  }

  if (idx != tokens.length) throw const FormatException();
  return ParsedSvgPath(
    commands: cmds,
    startPoint: firstStart,
    startAngle: firstAngle,
    endPoint: lastEnd,
    endAngle: lastAngle,
  );
}
