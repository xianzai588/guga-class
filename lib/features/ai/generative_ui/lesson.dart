import 'dart:convert';

import 'examples.dart';

/// 固定示例只用于用户主动打开的体验页和旧消息回放。
/// 在线回答的图解和插入位置由本轮模型输出决定。
enum LearningExample {
  stairs,
  paths,
  binary,
  pythagoras,
  quadratic,
  grid,
  breadthFirst,
  nonAdjacent;

  String get document => switch (this) {
    stairs => _stairs,
    paths => _paths,
    binary => gugaUiExampleBinarySearch,
    pythagoras => gugaUiExamplePythagoras,
    quadratic => gugaUiExampleQuadratic,
    grid => gugaUiExampleMatrix,
    breadthFirst => gugaUiExampleGraph,
    nonAdjacent => gugaUiExampleNoAdjacent,
  };

  static LearningExample? stored(Object? id) {
    for (final item in values) {
      if (item.name == id) return item;
    }
    return null;
  }
}

final _stairs = _stairDocument(showRoutes: false);
final _paths = _stairDocument(showRoutes: true);

/// 两种讲法共享同一份枚举结果。第 0 级的空路径是递推的起点。
final List<List<List<int>>> stairRoutes = _enumerate();

List<List<List<int>>> _enumerate() {
  final routes = <List<List<int>>>[
    [[]],
  ];
  for (var i = 1; i <= 5; i++) {
    routes.add([
      for (final last in [1, 2])
        if (i >= last)
          for (final prefix in routes[i - last]) [...prefix, last],
    ]);
  }
  return routes;
}

String _stairDocument({required bool showRoutes}) {
  final routes = stairRoutes;
  final counts = [for (final r in routes) r.length];
  const index = {'ref': 'i'};
  Map<String, Object> op(String name, List<Object> args) => {
    'op': name,
    'args': args,
  };
  Map<String, Object> before(int distance) => op('sub', [index, distance]);
  final nodes = <Map<String, Object>>[];
  void node(String id, String type, Map<String, Object> props) {
    nodes.add({'kind': 'node', 'id': id, 'type': type, 'props': props});
  }

  node('title', 'text', {
    'style': 'heading',
    'value': showRoutes ? '一步一步，数出所有走法' : '爬到第 5 级，有几种走法？',
    'subtitle': showRoutes
        ? '每块表示一步。先走 1 再走 2，和先走 2 再走 1 是两条路。'
        : '每次走 1 级或 2 级。上面的数字是台阶，下面是走法数。',
  });
  if (!showRoutes) {
    node('stairs', 'diagram', {
      'kind': 'stairs',
      'count': 5,
      'cur': index,
      'values': [
        for (var i = 0; i <= 5; i++)
          op('if', [
            op('lte', [i, index]),
            counts[i],
            '?',
          ]),
      ],
      'arrows': [
        {'from': before(1), 'to': index, 'color': 'blue', 'label': '走 1 级'},
        {'from': before(2), 'to': index, 'color': 'purple', 'label': '走 2 级'},
      ],
    });
    node('eq', 'math', {
      'tex': '<<a:blue>> + <<b:purple>> = <<cur:green>>',
      'vars': {
        'a': op('at', [before(1), ...counts]),
        'b': op('at', [before(2), ...counts]),
        'cur': op('at', [index, ...counts]),
      },
      'display': 'block',
    });
  }
  node('reason', 'callout', {
    'value': op('at', [
      index,
      '起点',
      '第 1 级只能一步走到。',
      for (var i = 2; i <= 5; i++)
        '从第 ${i - 1} 级走 1 级有 ${counts[i - 1]} 种，从${i == 2 ? "起点" : "第 ${i - 2} 级"}走 2 级有 ${counts[i - 2]} 种，共 ${counts[i]} 种。',
    ]),
  });
  node('step', 'stepper', {'label': '到第', 'bind': 'i', 'unit': '级'});
  if (showRoutes) {
    node('routes', 'text', {
      'value': op('at', [
        index,
        '起点',
        for (final options in routes.skip(1))
          [
            for (final (i, route) in options.indexed)
              '${i + 1}.    ${route.join(" + ")}',
          ].join('\n'),
      ]),
    });
  }
  return [
    {
      'kind': 'start',
      'version': 1,
      'root': 'root',
      'state': {
        'i': {
          'type': 'number',
          'initial': 3,
          'min': showRoutes ? 1 : 2,
          'max': 5,
          'step': 1,
        },
      },
      'computed': <String, Object>{},
    },
    {
      'kind': 'node',
      'id': 'root',
      'type': 'card',
      'props': <String, Object>{},
      'children': [for (final n in nodes) n['id']],
    },
    ...nodes,
    {'kind': 'end'},
  ].map(jsonEncode).join('\n');
}
