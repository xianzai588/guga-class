part of 'teaching.dart';

/// Split a compound node label into a stable caption and a changing value.
/// Keep qualifiers (e.g. units and aggregation names) exactly as supplied.
(String, String) nodeLabelParts(String value) {
  final pair = RegExp(r'^(.{1,24}?)[：:=]\s*(.{1,28})$').firstMatch(value);
  if (pair != null) return (pair[1]!.trim(), pair[2]!.trim());
  final bracket = RegExp(r'^(\[[^\]]{1,16}\])\s*(.+)$').firstMatch(value);
  if (bracket != null) return (bracket[1]!, bracket[2]!);
  return ('', value);
}

class _TreeView extends StatelessWidget {
  factory _TreeView(
    TreeLayout tree,
    List<String> items,
    List<String> labels,
    List<String> states,
    List<String> initial,
  ) {
    if (labels.isEmpty) {
      final parts = items.map(nodeLabelParts).toList();
      final start = initial.map(nodeLabelParts).toList();
      if (parts.every((p) => p.$1.isNotEmpty) &&
          parts.indexed.every((e) => e.$2.$1 == start[e.$1].$1)) {
        return _TreeView._(
          tree,
          [for (final p in parts) p.$2],
          [for (final p in parts) p.$1],
          states,
          [for (final p in start) p.$2],
        );
      }
    }
    return _TreeView._(tree, items, labels, states, initial);
  }
  const _TreeView._(
    this.tree,
    this.items,
    this.labels,
    this.states,
    this.initial,
  );
  final TreeLayout tree;
  final List<String> items, labels, states, initial;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final colors = <String?>[
      for (final i in items.asMap().keys)
        switch (states.elementAtOrNull(i)) {
          'cur' || 'pick' => 'green',
          'mid' => 'orange',
          'srcA' => 'blue',
          'srcB' => 'purple',
          _ => null,
        },
    ];
    final changed = [for (final (i, v) in items.indexed) v != initial[i]];
    final hasChanges = changed.contains(true);
    String name(int i) => labels.elementAtOrNull(i) ?? '节点 ${i + 1}';
    String description(int i) {
      final parent = tree.parents[i];
      final role = switch (states.elementAtOrNull(i)) {
        'cur' || 'pick' || 'mid' => '当前节点，',
        'srcA' || 'srcB' => '来源，',
        _ => '',
      };
      return '$role${parent < 0 ? "根节点" : "${name(parent)} 的子节点"} ${name(i)}，${changed[i] ? "从 ${initial[i]} 变为 " : ""}${items[i]}';
    }

    return LayoutBuilder(
      builder: (context, box) {
        final gap = 8 * scale;
        final h = (labels.isEmpty ? 38 : 52) * scale;
        final pitch = h + 26 * scale;
        final height = (tree.levels - 1) * pitch + h;
        final available = box.maxWidth.isFinite ? box.maxWidth : 320.0;
        // Reserve space for both endpoints from the first frame. The tree
        // must not jump or shrink its text when a value changes.
        final longest = [...labels, ...initial].fold<int>(
          0,
          (n, v) => math.max(
            n,
            v.runes.fold<int>(0, (w, r) => w + (r > 255 ? 2 : 1)),
          ),
        );
        final minWidth =
            math.max(68.0, math.min(240.0, longest * 7.5 + 22)) * scale;
        final slot = (available / tree.leaves)
            .clamp(minWidth, math.max(minWidth, 124 * scale))
            .toDouble();
        final width = tree.leaves * slot;
        final points = [
          for (final i in items.asMap().keys)
            Offset(tree.x[i] * slot, tree.depth[i] * pitch),
        ];
        Widget tile(int i) {
          final token = colors[i];
          final active = token != null;
          final border = active
              ? gugaSeriesColor(token, dark: dark)
              : changed[i]
              ? gugaSeriesColor('green', dark: dark)
              : gugaOutline(dark);
          final fg = active
              ? gugaTextColor(token, dark: dark)
              : Theme.of(context).colorScheme.onSurface;
          Widget line(
            String value,
            double size,
            FontWeight weight,
            Color color,
          ) => FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: size,
                fontFeatures: _tabular,
                height: 1.25,
                fontWeight: weight,
                color: color,
              ),
            ),
          );
          return Positioned(
            left: points[i].dx - (slot - gap) / 2,
            top: points[i].dy,
            width: slot - gap,
            height: h,
            child: AnimatedContainer(
              key: ValueKey('tree-node-$i'),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: active
                    ? gugaTint(token, dark: dark)
                    : gugaCellFill(dark),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border, width: active ? 1.7 : 1),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (labels.isNotEmpty)
                    Flexible(
                      child: line(
                        name(i),
                        12,
                        FontWeight.w500,
                        active ? fg : gugaTextColor(null, dark: dark),
                      ),
                    ),
                  Flexible(
                    child: line(
                      changed[i] ? '${initial[i]} → ${items[i]}' : items[i],
                      changed[i] ? 14 : 17,
                      active || changed[i] ? FontWeight.w700 : FontWeight.w500,
                      fg,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Center(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Semantics(
              excludeSemantics: true,
              label:
                  '树形图，${tree.levels} 层。${items.asMap().keys.map(description).join("。")}',
              child: SizedBox(
                width: width,
                height: height,
                child: CustomPaint(
                  painter: _BranchPainter(tree.parents, points, h, [
                    for (final (i, p) in tree.parents.indexed)
                      if (p >= 0 && changed[i] && changed[p])
                        gugaSeriesColor('green', dark: dark)
                      else if (p >= 0 &&
                          !hasChanges &&
                          colors[p] != null &&
                          colors[i] != null)
                        gugaSeriesColor(colors[i], dark: dark)
                      else
                        null,
                  ], gugaOutline(dark)),
                  child: Stack(
                    children: [for (final i in items.asMap().keys) tile(i)],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BranchPainter extends CustomPainter {
  const _BranchPainter(
    this.parents,
    this.points,
    this.h,
    this.colors,
    this.neutral,
  );
  final List<int> parents;
  final List<Offset> points;
  final double h;
  final List<Color?> colors;
  final Color neutral;
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final active in [false, true]) {
      for (final (i, parent) in parents.indexed) {
        if (parent < 0 || (colors[i] != null) != active) continue;
        final a = points[parent] + Offset(0, h), b = points[i];
        final mid = (a.dy + b.dy) / 2;
        brush
          ..color = colors[i] ?? neutral
          ..strokeWidth = active ? 2.2 : 1.2;
        canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..cubicTo(a.dx, mid, b.dx, mid, b.dx, b.dy),
          brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BranchPainter old) => true;
}
