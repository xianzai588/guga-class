part of 'lang_view.dart';

extension _StructureDrawing on GugaFigurePainter {
  void _cell(Map<String, Object?> p, int i, Rect rect, String text) {
    panels.add((
      rect: rect,
      highlighted: (p['highlight'] as List? ?? []).contains(i),
      pointer: p['pointer'] == i,
    ));
    _label(text, rect.center + const Offset(0, 3));
  }

  void tiles(Map<String, Object?> p) {
    final rows = p['values'] as List;
    final int columns = rows.first.length;
    final names = [
      for (final row in rows)
        for (final v in row) _short(v),
    ];
    final w = math.max(
      44.0,
      22 + names.map((v) => _measure(v).width).reduce(math.max),
    );
    const h = 44.0;
    final matrix = p['matrix'] == true;
    final pad = matrix ? 14.0 : 2.0;
    viewBox = Size(w * columns + pad * 2, h * rows.length + 4);
    for (final (i, name) in names.indexed) {
      _cell(
        p,
        i,
        Rect.fromLTWH(
          pad + w * (i % columns) + 2,
          h * (i ~/ columns) + 4,
          w - 4,
          h - 4,
        ),
        name,
      );
    }
    if (matrix) {
      for (final sign in [1, -1]) {
        final x = sign == 1 ? 4.0 : viewBox.width - 4;
        final y = viewBox.height - 3;
        _path(
          [
            Offset(x + sign * 7, 3),
            Offset(x, 3),
            Offset(x, y),
            Offset(x + sign * 7, y),
          ],
          ink,
          width: 2,
        );
      }
    }
  }

  void network(Map<String, Object?> p) {
    final names = (p['nodes'] as List).map(_short).toList();
    final edges = [
      for (final e in p['edges'] as List? ?? [])
        ((e[0] as num).toInt(), (e[1] as num).toInt()),
    ];
    final n = names.length;
    final w = math.max(
      40.0,
      18 + names.map((v) => _measure(v).width).reduce(math.max),
    );
    const h = 40.0;
    final tree = p['tree'] == true;
    final centers = List.filled(n, Offset.zero);
    if (tree) {
      // 叶子各占一列，父节点居于首末子节点之间，兄弟子树的列区间不相交。
      final children = List.generate(n, (_) => <int>[]);
      final roots = {for (var i = 0; i < n; i++) i};
      for (final (a, b) in edges) {
        roots.remove(b);
        children[a].add(b);
      }
      var leaves = 0, depth = 0;
      void place(int i, int level) {
        final kids = children[i];
        for (final k in kids) {
          place(k, level + 1);
        }
        final x = kids.isEmpty
            ? (w + 14) * leaves++ + w / 2 + 4
            : (centers[kids.first].dx + centers[kids.last].dx) / 2;
        centers[i] = Offset(x, level * (h + 32) + h / 2 + 4);
        depth = math.max(depth, level);
      }

      place(roots.single, 0);
      viewBox = Size(leaves * (w + 14) - 6, depth * (h + 32) + h + 8);
    } else {
      // 外接圆包住每个节点。下界分别保证相邻节点分离、跨节点的弦不穿第三个节点。
      final r = Offset(w, h).distance / 2 + 5;
      final theta = 2 * math.pi / n;
      final radius = n == 1
          ? 0.0
          : math.max((r + 8) / math.sin(theta / 2), r / (1 - math.cos(theta)));
      viewBox = Size(2 * radius + w + 10, 2 * radius + h + 10);
      for (var i = 0; i < n; i++) {
        centers[i] =
            viewBox.center(Offset.zero) +
            Offset.fromDirection(i * theta - math.pi / 2, radius);
      }
    }
    Offset port(Offset a, Offset b) {
      final v = b - a;
      return a + v * math.min(w / v.dx.abs(), h / v.dy.abs()) * .5;
    }

    for (final (a, b) in edges) {
      final u = centers[a], v = centers[b];
      final start = tree ? u + const Offset(0, h / 2) : port(u, v);
      final end = tree ? v - const Offset(0, h / 2) : port(v, u);
      if (p['directed'] == true) {
        _arrow(start, end, _series(0));
      } else {
        _path([start, end], ink.withValues(alpha: .65));
      }
    }
    for (final (i, name) in names.indexed) {
      _cell(
        p,
        i,
        Rect.fromCenter(center: centers[i], width: w, height: h),
        name,
      );
    }
  }
}
