part of 'guga_lang.dart';

/// 比较严格解析后的结构。位置、属性顺序及组件忽略的属性不参与，
/// 数组、对象展开、节点和事件写入顺序保留。表达式只比较结构，不推断等价。
Object? _expressionShape(_Expr? e) => switch (e) {
  null => null,
  _Literal() => [e.runtimeType, e.value],
  _Name() => [e.runtimeType, e.name],
  _Unary() => [e.runtimeType, e.op, _expressionShape(e.value)],
  _Binary() => [
    e.runtimeType,
    e.op,
    _expressionShape(e.left),
    _expressionShape(e.right),
  ],
  _Conditional() => [
    e.runtimeType,
    _expressionShape(e.test),
    _expressionShape(e.yes),
    _expressionShape(e.no),
  ],
  _Arrow() => [e.runtimeType, e.parameters, _expressionShape(e.body)],
  _Array() => [e.runtimeType, e.items.map(_expressionShape).toList()],
  _Object() => [
    e.runtimeType,
    for (final (k, v) in e.entries) [_expressionShape(k), _expressionShape(v)],
  ],
  _TemplateString() => [e.runtimeType, e.parts.map(_expressionShape).toList()],
  _Chain() => [
    e.runtimeType,
    _expressionShape(e.base),
    for (final a in e.accesses)
      [
        a.optional,
        _expressionShape(a.key),
        a.arguments?.map(_expressionShape).toList(),
      ],
  ],
  _Statements() => [e.runtimeType, _statementShapes(e.body)],
};

List<Object> _statementShapes(List<_Statement> body) => [
  for (final s in body)
    switch (s) {
      _Local() => [s.runtimeType, s.name, s.assign, _expressionShape(s.value)],
      _RunExpression() => [s.runtimeType, s.returns, _expressionShape(s.value)],
      _Branch() => [
        s.runtimeType,
        _expressionShape(s.test),
        _statementShapes(s.yes),
        _statementShapes(s.no),
      ],
    },
];

bool _sameShape(Object? a, Object? b) {
  if (a is! List || b is! List) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_sameShape(a[i], b[i])) return false;
  }
  return true;
}

// 同类控件、绑定和各事件的写入目标分别计数，允许新增写入和移动节点。
typedef _Connection = (
  String type,
  String? binding,
  String? event,
  String? target,
);

class _EditShape {
  _EditShape(GugaTemplate template) {
    tree = _blockShapes(template._body);
  }

  late final List<Object> tree;
  final connections = <_Connection, int>{};
  final fields = <String, List<Object?>>{};

  // 仅用固定的字段名做诊断，不记录表达式、用户数据或状态变量名。
  Object? _field(String key, _Expr? value) {
    final shape = _expressionShape(value);
    (fields[key] ??= []).add(shape);
    return shape;
  }

  void _count(_Connection key) =>
      connections[key] = (connections[key] ?? 0) + 1;

  List<Object> _blockShapes(List<_Block> body) => [
    for (final b in body)
      switch (b) {
        _Declaration() => [
          b.runtimeType,
          b.state,
          b.name,
          _field(b.state ? '@state' : '@const', b.value),
        ],
        _Text() => [b.runtimeType, _field('文本', b.value)],
        _Each() => [
          b.runtimeType,
          b.item,
          b.index,
          _expressionShape(b.list),
          _blockShapes(b.body),
        ],
        _If() => [
          b.runtimeType,
          for (final (test, branch) in b.branches)
            [_expressionShape(test), _blockShapes(branch)],
        ],
        _Element() => _elementShape(b),
      },
  ];

  List<Object?> _elementShape(_Element e) {
    final allowed = gugaComponentProperties[e.type]!;
    if (_controls.contains(e.type)) {
      final binding = allowed.contains('bind:value') ? e.binding : null;
      _count((e.type, null, null, null));
      if (binding != null) _count((e.type, binding, null, null));
      for (final entry in e.events.entries) {
        if (!allowed.contains(entry.key)) continue;
        for (final target in entry.value.writes.map((w) => w.$1).toSet()) {
          _count((e.type, null, entry.key, target));
        }
      }
    }
    return [
      e.runtimeType,
      e.type,
      if (allowed.contains('bind:value')) e.binding,
      for (final key in e.props.keys.where(allowed.contains).toList()..sort())
        [key, _field('${e.type}.$key', e.props[key])],
      for (final key in e.events.keys.where(allowed.contains).toList()..sort())
        [
          key,
          e.events[key]!.parameters,
          for (final (target, value) in e.events[key]!.writes)
            [target, _expressionShape(value)],
        ],
      _blockShapes(e.body),
    ];
  }
}

String? _checkEdit(
  GugaTemplate original,
  GugaTemplate candidate,
  List<String> changes,
) {
  final before = _EditShape(original), after = _EditShape(candidate);
  if (_sameShape(before.tree, after.tree)) return '图解内容未发生变化';

  // 结构减少只记入过程。用固定类别和数量，避免把原图中的私有文本写进记录。
  final removed = <String, int>{};
  for (final entry in before.connections.entries) {
    final count = entry.value - (after.connections[entry.key] ?? 0);
    if (count <= 0) continue;
    final (type, binding, event, _) = entry.key;
    final kind = switch (type) {
      _ when event != null => '事件写入目标',
      _ when binding != null => '绑定',
      'slider' => '滑块',
      'stepper' => '步进器',
      'lookup' => '查找框',
      'segmented' => '分段选择器',
      'select' => '选择框',
      'checkbox' => '复选框',
      'button' => '按钮',
      _ => '控件',
    };
    removed[kind] = (removed[kind] ?? 0) + count;
  }
  final states = original.stateNames.difference(candidate.stateNames);
  if (states.isNotEmpty) removed['状态'] = states.length;
  if (removed.isNotEmpty) {
    final items = removed.entries.map((e) => '${e.value} 个${e.key}');
    changes.add('移除了 ${items.join("、")}');
  }
  for (final key in {...before.fields.keys, ...after.fields.keys}) {
    if (!_sameShape(before.fields[key], after.fields[key])) changes.add(key);
  }
  if (changes.isEmpty) changes.add('节点或交互结构');
  return null;
}
