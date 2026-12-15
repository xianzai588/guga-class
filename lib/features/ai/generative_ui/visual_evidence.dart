import 'dart:convert';
import 'dart:math' as math;

import '../decision_diagnostics.dart';
import 'expression.dart';
import 'lookup_anchor.dart';
import 'protocol.dart';

part 'curve_evidence.dart';

typedef TeachingFigure = ({Map<String, dynamic> block, SupplementKind kind});
typedef _Edge = (String, String);
typedef _Numbers = List<List<num>>;

/// 从已有结构生成只读视图。图的控件不授予工具权限，也不产生新的业务数据。
class VisualEvidence {
  static bool hasStructure(String text) =>
      _arrow.hasMatch(text) ||
      _matrixStart.hasMatch(text) ||
      _Curve.domain.hasMatch(text);

  static TeachingFigure? read(String task, String prose) {
    final together = '$task\n$prose';
    final matrix = _matrixStart.hasMatch(together);
    final relation = _arrow.hasMatch(together);
    final curve = _Curve.domain.hasMatch(together);
    if ([matrix, relation, curve].where((e) => e).length != 1) return null;
    if (relation) {
      final edges = _edges(task, prose);
      if (edges == null || edges.length < 2) return null;
      return (block: _network(edges), kind: SupplementKind.localGraph);
    }
    if (matrix) {
      final data = _numbers(task, prose);
      if (data == null) return null;
      final base = LookupAnchor.requestedIndex(task);
      final other = LookupAnchor.requestedIndex(prose);
      if (base != null && other != null && base != other) return null;
      return (
        block: _grid(data, base ?? other ?? 1),
        kind: SupplementKind.localMatrix,
      );
    }
    final fn = _Curve.read(task, prose);
    return fn == null
        ? null
        : (block: fn.build(), kind: SupplementKind.localCurve);
  }

  /// 同时校对模型直接给出的组件。只在题面或正文存在可比对的结构时施加约束。
  static bool agrees(GugaUiDocument doc, String task, String prose) {
    if (task.length > 12000 || prose.length > 12000) return true;
    final text = '$task\n$prose';
    // 示意坐标没有数据单位。题面给了可核对的结构时，仍须由对应组件承载它。
    final types = doc.nodes.values
        .where((n) => !n.isDegraded)
        .map((n) => n.type)
        .toSet();
    if (types.contains('vector')) {
      if (!types.contains('matrix') && _numbers(task, '') != null ||
          !types.contains('graph') && _parseEdges(task) != null ||
          !types.contains('function_plot') &&
              _Curve._readAll(task, '') != null) {
        return false;
      }
    }
    for (final node in doc.nodes.values) {
      final props = node.props;
      switch (node.type) {
        case 'graph':
          if (!_arrow.hasMatch(text)) continue;
          final expected = _edges(task, prose);
          if (expected == null) {
            if (_parseEdges(task) != null && _arrow.hasMatch(prose)) {
              return false;
            }
            continue;
          }
          final labels = {
            for (final n in props['nodes'] as List) n['id']: n['label'],
          };
          final edges = props['edges'] as List;
          final actual = {
            for (final e in edges)
              if (e['directed'] == true) (labels[e['from']], labels[e['to']]),
          };
          if (edges.length != expected.length ||
              !actual.containsAll(expected)) {
            return false;
          }
        case 'matrix':
          if (!_matrixStart.hasMatch(text)) continue;
          final data = _numbers(task, prose);
          if (data == null) return false;
          final values = props['values'] as List;
          if (values.length != data.length ||
              values.first.length != data.first.length) {
            return false;
          }
          final eval = _evaluator(doc);
          for (final (i, row) in data.indexed) {
            for (final (j, value) in row.indexed) {
              if (eval.evaluate(values[i][j]) != value) return false;
            }
          }
          final supplied = LookupAnchor.requestedIndex(task);
          final stated = LookupAnchor.requestedIndex(prose);
          if (supplied != null && stated != null && supplied != stated) {
            return false;
          }
          final base = supplied ?? stated;
          if (base != null) {
            for (final field in ['rowLabels', 'columnLabels']) {
              final labels = props[field] as List?;
              if (labels == null) continue;
              for (final (i, label) in labels.indexed) {
                final index = int.tryParse(label.toString());
                if (index != null && index != base + i) return false;
              }
            }
          }
        case 'function_plot':
          if (!_Curve.agrees(doc, props, task, prose)) return false;
      }
    }
    return true;
  }

  static final _arrow = RegExp(r'→|->');
  static final _name = RegExp(
    r'^[\u3400-\u9fffA-Za-z][\u3400-\u9fffA-Za-z0-9 _-]{0,15}$',
  );
  static List<_Edge>? _parseEdges(String text) {
    final edges = <_Edge>{};
    for (final line in text.split(RegExp(r'[\n。；;：:！!?？，,、]'))) {
      if (!_arrow.hasMatch(line)) continue;
      final labels = line
          .replaceFirst(RegExp(r'^\s*(?:[-*•]|\d{1,2}[.)])\s+'), '')
          .split(_arrow)
          .map((s) => s.trim())
          .toList();
      if (labels.any(
        (s) =>
            !_name.hasMatch(s) || RegExp(r'错误|不是|并非|不能|不会|不应|反向').hasMatch(s),
      )) {
        return null;
      }
      for (var i = 1; i < labels.length; i++) {
        if (labels[i - 1] == labels[i] ||
            !edges.add((labels[i - 1], labels[i])) ||
            edges.length > 12) {
          return null;
        }
      }
    }
    return edges.isEmpty ? null : edges.toList();
  }

  static List<_Edge>? _edges(String task, String prose) {
    final given = _parseEdges(task), shown = _parseEdges(prose);
    if (given == null && _arrow.hasMatch(task) ||
        shown == null && _arrow.hasMatch(prose)) {
      return null;
    }
    if (given != null &&
        shown != null &&
        (given.length != shown.length || !given.toSet().containsAll(shown))) {
      return null;
    }
    final edges = shown ?? given;
    if (edges == null) return null;
    final seen = {edges.first.$1};
    for (var i = 0; i < edges.length; i++) {
      for (final (a, b) in edges) {
        if (seen.contains(a) || seen.contains(b)) seen.addAll([a, b]);
      }
    }
    if (seen.length > 12 || edges.any((e) => !seen.contains(e.$1))) return null;
    return edges;
  }

  static Map<String, dynamic> _network(List<_Edge> edges) {
    final labels = {
      for (final (a, b) in edges) ...[a, b],
    }.toList();
    final ids = {for (final (i, name) in labels.indexed) name: 'n$i'};
    final remaining = labels.toSet(), rows = <List<String>>[];
    while (remaining.isNotEmpty) {
      final next = remaining
          .where(
            (s) => !edges.any((e) => e.$2 == s && remaining.contains(e.$1)),
          )
          .toList();
      if (next.isEmpty) break;
      rows.add(next);
      remaining.removeAll(next);
    }
    final point = <String, (num, num)>{};
    if (remaining.isNotEmpty ||
        rows.length > 6 ||
        rows.any((r) => r.length > 5)) {
      for (final (i, label) in labels.indexed) {
        final angle = 2 * math.pi * i / labels.length;
        point[label] = (.5 + .44 * math.sin(angle), .5 - .44 * math.cos(angle));
      }
    } else {
      for (final (y, row) in rows.indexed) {
        for (final (x, s) in row.indexed) {
          point[s] = ((x + .5) / row.length, (y + .5) / rows.length);
        }
      }
    }
    Object current(List<String> states) => _at(_index('edge', 1), states);
    return _compose(
      '关系示意',
      {'edge': _range(1, edges.length)},
      [
        {
          'type': 'graph',
          'nodes': [
            for (final label in labels)
              {
                'id': ids[label],
                'label': label,
                'x': point[label]!.$1,
                'y': point[label]!.$2,
                'state': current([
                  for (final (a, b) in edges)
                    label == a
                        ? 'srcA'
                        : label == b
                        ? 'cur'
                        : 'pend',
                ]),
              },
          ],
          'edges': [
            for (final (a, b) in edges)
              {'from': ids[a], 'to': ids[b], 'directed': true},
          ],
        },
        {
          'type': 'text',
          'value': current([for (final (a, b) in edges) '$a → $b']),
        },
        {'type': 'stepper', 'label': '第', 'unit': '条关系', 'bind': 'edge'},
      ],
    );
  }

  static final _matrixStart = RegExp(r'\[\s*\[|\\begin\{[bp]?matrix\}');
  static final _matrix = RegExp(
    r'\[\s*\[[\s\d.,+-]+\](?:\s*,\s*\[[\s\d.,+-]+\])+\s*\]',
  );
  static final _latex = RegExp(
    r'\\begin\{([bp]?matrix)\}([\s\d.&+\\-]+)\\end\{\1\}',
  );
  static _Numbers? _numbers(String task, String prose) {
    _Numbers? result;
    for (final original in [task, prose]) {
      if (!_matrixStart.hasMatch(original)) continue;
      final text = original.replaceAllMapped(
        _latex,
        (m) => '[[${m[2]!.replaceAll(r'\\', '],[').replaceAll('&', ',')}]]',
      );
      final matches = _matrix.allMatches(text);
      if (matches.length != 1 ||
          _matrixStart.allMatches(original).length != 1) {
        return null;
      }
      final raw = matches.single[0]!;
      if (raw.length > 1200 || RegExp(r'\d{10}|\.\d{7}').hasMatch(raw)) {
        return null;
      }
      try {
        final rows = jsonDecode(raw) as List;
        if (rows.length > 8 ||
            rows.first.length < 2 ||
            rows.first.length > 8 ||
            rows.any(
              (r) =>
                  r.length != rows.first.length ||
                  (r as List).any(
                    (v) => v is! num || !v.isFinite || v.abs() > 1e7,
                  ),
            )) {
          return null;
        }
        final current = [for (final row in rows) (row as List).cast<num>()];
        if (result != null && jsonEncode(current) != jsonEncode(result)) {
          return null;
        }
        result = current;
      } on FormatException {
        return null;
      }
    }
    return result;
  }

  static Map<String, dynamic> _grid(_Numbers data, int base) {
    final row = _index('r', base), col = _index('c', base);
    List<String> labels(int n) => [for (var i = 0; i < n; i++) '${i + base}'];
    return _compose(
      '矩阵读数',
      {
        'r': _range(base, data.length - 1 + base),
        'c': _range(base, data.first.length - 1 + base),
      },
      [
        {
          'type': 'matrix',
          'values': data,
          'rowLabels': labels(data.length),
          'columnLabels': labels(data.first.length),
          'marks': [
            {'row': row, 'column': col, 'state': 'current'},
          ],
        },
        {
          'type': 'metric',
          'label': '所选元素',
          'value': _at(row, [for (final values in data) _at(col, values)]),
          'digits': 6,
          'trimZeros': true,
        },
        {'type': 'slider', 'label': '行', 'bind': 'r'},
        {'type': 'slider', 'label': '列', 'bind': 'c'},
      ],
    );
  }
}

GugaExprEvaluator _evaluator(GugaUiDocument doc, [num? x]) => GugaExprEvaluator(
  stateValues: {
    for (final e in doc.header.state.entries) e.key: e.value.initial,
    if (x != null) 'x': x,
  },
  computedDefs: doc.header.computed,
);
Map<String, dynamic> _range(num min, num max, [num step = 1]) => {
  'type': 'number',
  'min': min,
  'max': max,
  'step': step,
  'initial': min,
};
Map<String, dynamic> _index(String key, int base) => base == 0
    ? {'ref': key}
    : {
        'op': 'sub',
        'args': [
          {'ref': key},
          base,
        ],
      };
Map<String, dynamic> _at(Object index, List<Object> values) => {
  'op': 'at',
  'args': [index, ...values],
};
Map<String, dynamic> _compose(
  String title,
  Map<String, dynamic> state,
  List<Map<String, dynamic>> nodes,
) => {
  'kind': 'compose',
  'state': state,
  'children': [
    {'type': 'text', 'value': title, 'style': 'heading'},
    ...nodes,
  ],
};
