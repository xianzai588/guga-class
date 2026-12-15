import 'protocol.dart';

/// Place each subtree in its own span of leaf columns, independent of input order.
class TreeLayout {
  TreeLayout._(this.parents, this.children, this.root) {
    void place(int i, int level) {
      depth[i] = level;
      if (level >= levels) levels = level + 1;
      final kids = children[i];
      if (kids.isEmpty) {
        x[i] = leaves++ + .5;
      } else {
        for (final child in kids) {
          place(child, level + 1);
        }
        x[i] = (x[kids.first] + x[kids.last]) / 2;
      }
    }

    place(root, 0);
  }
  final List<int> parents;
  final List<List<int>> children;
  final int root;
  late final x = List<double>.filled(parents.length, 0);
  late final depth = List<int>.filled(parents.length, 0);
  int levels = 0, leaves = 0;

  static TreeLayout parse(Object? raw, int count) {
    Never invalid() =>
        throw const GugaUiProtocolException('每个节点需指向有效父节点，整棵树只有一个根且不能有环');
    if (count < 1 ||
        count > 16 ||
        raw is! List ||
        raw.length != count ||
        raw.any((v) => v is! int || v < -1 || v >= count) ||
        raw.where((v) => v == -1).length != 1) {
      invalid();
    }
    final parents = List<int>.from(raw);
    final children = List.generate(count, (_) => <int>[]);
    for (final (i, parent) in parents.indexed) {
      if (parent < 0) continue;
      children[parent].add(i);
      var p = parent;
      for (var j = 0; p >= 0; j++) {
        if (j >= count) invalid();
        p = parents[p];
      }
    }
    return TreeLayout._(parents, children, parents.indexOf(-1));
  }

  /// Old cards only expose captions. Infer relationships solely for a complete,
  /// unambiguous partition into closed integer intervals.
  static TreeLayout? intervals(List labels) {
    if (labels.length < 3 || labels.length > 16) return null;
    final bounds = <(int, int)>[];
    for (final label in labels) {
      if (label is! String) return null;
      final m = RegExp(
        r'^\s*[\[［]\s*(-?\d{1,9})\s*[,，]\s*(-?\d{1,9})\s*[\]］]\s*$',
      ).firstMatch(label);
      if (m == null) return null;
      final pair = (int.parse(m[1]!), int.parse(m[2]!));
      if (pair.$1 > pair.$2 || bounds.contains(pair)) return null;
      bounds.add(pair);
    }
    final parents = <int>[];
    for (final child in bounds) {
      var parent = -1, width = 1 << 32;
      for (final (i, b) in bounds.indexed) {
        if (b != child &&
            b.$1 <= child.$1 &&
            b.$2 >= child.$2 &&
            b.$2 - b.$1 < width) {
          parent = i;
          width = b.$2 - b.$1;
        }
      }
      parents.add(parent);
    }
    if (parents.where((i) => i < 0).length != 1) return null;
    final children = List.generate(bounds.length, (_) => <int>[]);
    for (final (i, p) in parents.indexed) {
      if (p >= 0) children[p].add(i);
    }
    for (final (i, kids) in children.indexed) {
      final (lo, hi) = bounds[i];
      if (lo == hi) continue;
      kids.sort((a, b) => bounds[a].$1.compareTo(bounds[b].$1));
      var next = lo;
      for (final k in kids) {
        if (bounds[k].$1 != next) return null;
        next = bounds[k].$2 + 1;
      }
      if (next != hi + 1) return null;
    }
    return TreeLayout._(parents, children, parents.indexOf(-1));
  }

  static TreeLayout? fromCells(Map props) {
    final labels = props['captions'];
    final inferred = labels is List ? intervals(labels) : null;
    if (props.containsKey('parents')) {
      final tree = parse(props['parents'], (props['items'] as List).length);
      if (inferred != null &&
          tree.parents.indexed.any((e) => e.$2 != inferred.parents[e.$1])) {
        throw const GugaUiProtocolException('区间包含关系与父节点不一致');
      }
      return inferred ?? tree;
    }
    if (['range', 'marks', 'indexFrom'].any(props.containsKey)) return null;
    return inferred;
  }
}
