part of 'plots.dart';

/// Large labels and large text still get a diagram. Retain the model's axes,
/// reserving enough space for the measured labels before drawing links.
class _NetworkView extends StatelessWidget {
  const _NetworkView(this.nodes, this.edges, this.description, this.available);
  final List<Map> nodes, edges;
  final List<String> description;
  final double available;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(13) / 13,
    );
    final parts = [for (final n in nodes) nodeLabelParts(n['label'] as String)];
    final twoLines = parts.any((p) => p.$1.isNotEmpty);
    final longest = parts
        .expand((p) => [p.$1, p.$2])
        .fold<int>(
          0,
          (len, word) => math.max(
            len,
            word.runes.fold<int>(0, (w, r) => w + (r > 255 ? 2 : 1)),
          ),
        );
    final tileW = (longest * 7.5 + 16).clamp(54.0, 240.0) * scale;
    final tileH = (twoLines ? 52.0 : 38.0) * scale;
    final col = tileW + 12 * scale, row = tileH + 32 * scale;
    final raw = [
      for (final n in nodes)
        Offset((n['x'] as num).toDouble(), (n['y'] as num).toDouble()),
    ];
    final xMin = raw.map((p) => p.dx).reduce(math.min),
        xMax = raw.map((p) => p.dx).reduce(math.max);
    final yMin = raw.map((p) => p.dy).reduce(math.min),
        yMax = raw.map((p) => p.dy).reduce(math.max);
    final normal = [
      for (final p in raw)
        Offset(
          xMin == xMax ? 0 : (p.dx - xMin) / (xMax - xMin),
          yMin == yMax ? 0 : (p.dy - yMin) / (yMax - yMin),
        ),
    ];
    var w = math.max(0.0, available - tileW - 4);
    var h = yMax == yMin ? 0.0 : row;
    // Preserve x/y order without exploding the canvas for almost coincident
    // positions. Residual collisions are resolved locally below.
    for (final (i, p) in normal.indexed) {
      for (final other in normal.take(i)) {
        final dx = (p.dx - other.dx).abs(), dy = (p.dy - other.dy).abs();
        if (dy >= .16 && (dy > dx || dx < .12)) {
          h = math.max(h, row / dy);
        } else if (dx >= .12) {
          w = math.max(w, col / dx);
        }
      }
    }
    final boxes = <String, Rect>{};
    for (final (i, p) in normal.indexed) {
      var rect = Rect.fromLTWH(
        (xMax == xMin ? w / 2 : w * p.dx) + 2,
        h * p.dy + 2,
        tileW,
        tileH,
      );
      while (boxes.values.any((old) => old.inflate(7 * scale).overlaps(rect))) {
        rect = rect.shift(Offset(0, row));
      }
      boxes[nodes[i]['id'] as String] = rect;
    }
    final height = boxes.values.map((r) => r.bottom).reduce(math.max) + 2;
    Widget vertex(int i) {
      final n = nodes[i];
      final (caption, value) = parts[i];
      final token =
          n['color'] as String? ??
          switch (n['state']) {
            'srcA' => 'blue',
            'srcB' => 'purple',
            'cur' || 'pick' => 'green',
            'mid' => 'orange',
            _ => 'gray',
          };
      final ink = gugaTextColor(token == 'gray' ? null : token, dark: dark);
      Widget line(String value, double size, FontWeight weight) => Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              color: ink,
              fontFeatures: _tabular,
              fontWeight: weight,
              fontSize: size,
              height: 1.25,
            ),
          ),
        ),
      );
      return Positioned.fromRect(
        rect: boxes[n['id']]!,
        child: Container(
          key: ValueKey('graph-node-${n['id']}'),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: token == 'gray'
                  ? gugaOutline(dark)
                  : gugaSeriesColor(token, dark: dark),
              width: token == 'gray' ? 1 : 1.6,
            ),
            color: token == 'gray'
                ? gugaCellFill(dark)
                : gugaTint(token, dark: dark),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (caption.isNotEmpty) line(caption, 12, FontWeight.w500),
              line(value, 14, FontWeight.w600),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: w + tileW + 4,
            height: height,
            child: CustomPaint(
              key: const ValueKey('graph-links'),
              painter: _NetworkEdges(boxes, edges, dark),
              child: Stack(
                children: [for (var i = 0; i < nodes.length; i++) vertex(i)],
              ),
            ),
          ),
        ),
        if (edges.isNotEmpty && scale >= 1.25)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              description.skip(nodes.length).join('\n'),
              style: const TextStyle(fontSize: 14, height: 1.55),
            ),
          )
        else if (edges.isNotEmpty)
          ExpansionTile(
            key: const ValueKey('graph-connections'),
            minTileHeight: 44,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text(
              '查看连接关系',
              style: TextStyle(
                fontSize: 13,
                color: gugaTextColor(null, dark: dark),
              ),
            ),
            initiallyExpanded: edges.any((e) => e['label'] != null),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  description.skip(nodes.length).join('\n'),
                  style: const TextStyle(fontSize: 14, height: 1.55),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _NetworkEdges extends CustomPainter {
  const _NetworkEdges(this.boxes, this.edges, this.dark);
  final Map<String, Rect> boxes;
  final List<Map> edges;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in edges) {
      final a = boxes[e['from']]!, b = boxes[e['to']]!;
      final delta = b.center - a.center;
      if (delta.distance == 0) continue;
      final u = delta / delta.distance;
      final extent = math.min(
        a.width / 2 / u.dx.abs(),
        a.height / 2 / u.dy.abs(),
      );
      final start = a.center + u * extent, end = b.center - u * extent;
      final color = e['color'] is String
          ? gugaSeriesColor(e['color'] as String, dark: dark)
          : gugaTextColor(null, dark: dark);
      final brush = Paint()
        ..color = color
        ..strokeWidth = 1.6;
      canvas.drawLine(start, end, brush);
      if (e['directed'] == true) {
        final d = math.min(8.0, (end - start).distance * .6);
        final left = end - u * d + Offset(-u.dy, u.dx) * (d * .55);
        final right = end - u * d - Offset(-u.dy, u.dx) * (d * .55);
        canvas.drawPath(
          Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(left.dx, left.dy)
            ..lineTo(right.dx, right.dy)
            ..close(),
          brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_NetworkEdges old) =>
      old.boxes != boxes || old.edges != edges || dark != old.dark;
}
