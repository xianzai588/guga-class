import 'tree_layout.dart';

/// Decode only explicit edges in plain-text diagrams. Ambiguous or partial
/// drawings stay text. Never infer an answer from a topic name or compute
/// missing labels. The result must still pass the normal diagram validator.
Map<String, dynamic>? readTextDiagram(String raw) {
  if (raw.length > 4096 || raw.contains('`') || raw.contains('\t')) return null;
  final lines = raw.trimRight().split(RegExp(r'\r?\n'));
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  if (lines.length < 3 || lines.length > 32) return null;
  final names = <String>[], values = <String>[], parents = <int>[];

  // A structured outline: every indentation level has one identifiable parent.
  if (lines[1].trimLeft().startsWith(RegExp('[├└]'))) {
    final root = lines[0].trim();
    if (root.isEmpty || root.length > 32) return null;
    values.add(root);
    parents.add(-1);
    final path = [0];
    final prefix = lines[0].length - lines[0].trimLeft().length;
    final marker = RegExp(r'^([ │]*)(?:├|└)(─{1,3}) (.+)$');
    int? indent;
    for (final line in lines.skip(1)) {
      if (!line.startsWith(' ' * prefix)) return null;
      final m = marker.firstMatch(line.substring(prefix));
      if (m == null) return null;
      indent ??= m[2]!.length + 2;
      final width = m[1]!.length;
      final label = m[3]!.trim();
      if (width % indent != 0 || label.isEmpty || label.length > 32) {
        return null;
      }
      final depth = width ~/ indent;
      if (depth >= path.length) return null;
      parents.add(path[depth]);
      path.length = depth + 1;
      path.add(values.length);
      values.add(label);
    }
  } else {
    // Interval labels identify their own parent. Check the visible row depths
    // and branch counts as well, so unrelated numbers cannot become a tree.
    final entry = RegExp(
      r'([\[［]\s*-?\d{1,9}\s*[,，]\s*-?\d{1,9}\s*[\]］])\s*[:：=]\s*(-?\d{1,15}(?:\.\d{1,10})?|\?)',
    );
    final levels = <int>[];
    var level = 0;
    var branches = 0;
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      if (RegExp(r'^[ /\\│╱╲]+$').hasMatch(line)) {
        if (values.isEmpty) return null;
        branches = line.replaceAll(' ', '').length;
        continue;
      }
      final row = entry.allMatches(line).toList();
      if (row.isEmpty ||
          line.replaceAll(entry, '').trim().isNotEmpty ||
          (level == 0 ? row.length != 1 : row.length != branches)) {
        return null;
      }
      for (final item in row) {
        names.add(item[1]!);
        values.add(item[2]!);
        levels.add(level);
      }
      branches = 0;
      level++;
    }
    if (branches != 0) return null;
    final layout = TreeLayout.intervals(names);
    if (layout == null || layout.depth.indexed.any((e) => levels[e.$1] != e.$2)) {
      return null;
    }
    parents.addAll(layout.parents);
  }
  if (values.length < 3 || values.length > 16) return null;
  return {
    'kind': 'compose',
    'children': [
      {
        'type': 'cells',
        'items': values,
        'parents': parents,
        if (names.isNotEmpty) 'captions': names,
      },
    ],
  };
}
