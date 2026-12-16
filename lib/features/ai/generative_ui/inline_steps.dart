import 'dart:convert';

import 'expression.dart';
import 'protocol.dart';
import 'lookup.dart';
import 'tree_layout.dart';
import 'schema.dart';

const Set<String> gugaUiBasicTypes = {
  'card',
  'column',
  'row',
  'grid',
  'divider',
  'text',
  'metric',
  'progress',
  'callout',
  'table',
  'slider',
  'segmented',
  'checkbox',
  'bar_chart',
  'button',
  ...gugaUiTeachingBasicTypes,
};

const inlineFigureKinds = {
  'steps',
  'bars',
  'lookup',
  'quiz',
  'tree',
  'compose',
  'followups',
};

/// 模型可在解释中直接给出逐帧数据，省去重复的 JSONL 和 at 表达式。
/// 这里没有题库、题目识别或默认算例。只编译本次回答明确给出的内容。
String expandInlineFigure(Map<String, dynamic> record, {required bool basic}) {
  final type = record['kind'];
  if (type == 'compose') return _compose(record, basic);
  final steps = type == 'steps';
  if (!inlineFigureKinds.contains(type)) _reject();
  _keys(record, {
    'kind',
    'title',
    if (steps) ...{
      'labels',
      'items',
      'frames',
      'operation',
      'parents',
      'metrics',
      'indexFrom',
    },
    if (type == 'tree') ...{'labels', 'items', 'parents'},
    if (type == 'bars') ...{'labels', 'items', 'unit'},
    if (type == 'lookup') ...{'method', 'items', 'target', 'indexFrom'},
    if (type == 'quiz') ...{'options', 'answer', 'explain'},
    if (type == 'followups') 'items',
  });
  final title = type == 'followups' ? '继续探索' : _text(record['title'], 80);
  final nodes = <Map<String, Object>>[];
  final rootChildren = <String>[];
  void node(
    String id,
    String type,
    Map<String, Object> props, {
    List<String>? children,
    List<String>? parent,
  }) {
    (parent ?? rootChildren).add(id);
    nodes.add({
      'kind': 'node',
      'id': id,
      'type': type,
      'props': props,
      if (children != null) 'children': children,
    });
  }

  node('heading', 'text', {'value': title, 'style': 'heading'});
  final state = <String, Object>{};
  if (type == 'followups') {
    final items = record['items'];
    if (items is! List ||
        items.isEmpty ||
        items.length > 2 ||
        items.toSet().length != items.length ||
        !items.every(isDraftQuestion)) {
      _reject();
    }
    for (final (i, question) in items.indexed) {
      node('draft$i', 'button', {
        'label': question,
        'action': {'type': 'draft_prompt', 'text': question},
      });
    }
  } else if (type == 'lookup') {
    final items = lookupValues(record['items'], record['method']);
    final target = record['target'];
    if (target is! int || target.abs() > lookupLimit) _reject();
    state['step'] = {
      'type': 'number',
      'initial': 1,
      'min': 1,
      'max': items.length + 1,
      'step': 1,
    };
    state['target'] = {
      'type': 'number',
      'initial': target,
      'min': -lookupLimit,
      'max': lookupLimit,
      'step': 1,
    };
    node('view', 'lookup', {
      'method': record['method'],
      'items': items,
      if (record.containsKey('indexFrom')) 'indexFrom': lookupIndexFrom(record),
      'target': {'ref': 'target'},
      'bind': 'step',
    });
  } else if (type == 'quiz') {
    final entries = _row(record['options']).map((e) => '$e').toList();
    final answer = record['answer'];
    if (entries.length < 2 ||
        entries.length > 5 ||
        entries.toSet().length != entries.length ||
        answer is! int ||
        answer < 0 ||
        answer >= entries.length) {
      _reject();
    }
    final explain = _text(record['explain'], 200);
    state['choice'] = {
      'type': 'string',
      'options': ['unset', for (var i = 0; i < entries.length; i++) '$i'],
      'initial': 'unset',
    };
    node('choices', 'segmented', {
      'bind': 'choice',
      'label': '选一个答案试试',
      'options': [
        for (final (i, e) in entries.indexed) {'label': e, 'value': '$i'},
      ],
    });
    Object selected(String value) => {
      'op': 'eq',
      'args': [
        {'ref': 'choice'},
        value,
      ],
    };
    node('feedback', 'callout', {
      'value': {
        'op': 'if',
        'args': [
          selected('unset'),
          '选择后查看解析。',
          {
            'op': 'if',
            'args': [selected('$answer'), '答对了。$explain', '再想一想。$explain'],
          },
        ],
      },
    });
  } else if (type == 'tree') {
    final items = _row(record['items']);
    final props = <String, Object>{
      'items': items,
      'parents': TreeLayout.parse(record['parents'], items.length).parents,
      if (record.containsKey('labels'))
        'captions': _row(record['labels'], width: items.length),
    };
    TreeLayout.fromCells(props);
    node('view', 'cells', props);
  } else if (steps) {
    final raw = record['frames'];
    if (raw is! List || raw.length < 2 || raw.length > 16) _reject();
    final frames = [
      for (final frame in raw)
        _Frame.read(frame, record['items'], basic: basic),
    ];
    final width = frames.first.items.length;
    final range = frames.first.range != null;
    if (frames.any(
      (f) => f.items.length != width || (f.range != null) != range,
    )) {
      _reject();
    }
    if (record.containsKey('items')) _row(record['items'], width: width);
    if (!frames.skip(1).any((f) => f.visual != frames.first.visual)) {
      _reject();
    }
    state['step'] = {
      'type': 'number',
      'initial': 1,
      'min': 1,
      'max': frames.length,
      'step': 1,
    };
    // 每个位置只对应一个表达式。静态列不重复编码。
    Object series(List<Object> values) {
      if (values.every((v) => v == values.first)) return values.first;
      return {
        'op': 'at',
        'args': [
          {
            'op': 'sub',
            'args': [
              {'ref': 'step'},
              1,
            ],
          },
          ...values,
        ],
      };
    }

    Object at(Object Function(_Frame) get) => series(frames.map(get).toList());

    final arcs = frames
        .map((f) => f.sources.length)
        .reduce((a, b) => a < b ? a : b);
    final hierarchy = record.containsKey('parents');
    if (hierarchy && range) _reject();
    final base = record['indexFrom'];
    if (record.containsKey('indexFrom') &&
        (hierarchy || base is! int || base < 0 || base > 1)) {
      _reject();
    }
    final props = <String, Object>{
      if (base is int) 'indexFrom': base,
      if (hierarchy)
        'parents': TreeLayout.parse(record['parents'], width).parents,
      'items': [for (var i = 0; i < width; i++) at((f) => f.items[i])],
      'states': [for (var i = 0; i < width; i++) at((f) => f.states[i])],
      if (record.containsKey('labels'))
        'captions': _row(record['labels'], width: width),
      if (!hierarchy &&
          !range &&
          arcs > 0 &&
          frames.every((f) => f.focus >= 0 && !f.sources.contains(f.focus)))
        'arcs': [
          for (var i = 0; i < arcs; i++)
            {
              'from': at((f) => f.sources[i]),
              'to': at((f) => f.focus),
              'color': i == 0 ? 'blue' : 'purple',
            },
        ],
      if (range) ...{
        'range': {'from': at((f) => f.range!.$1), 'to': at((f) => f.range!.$2)},
        if (!basic)
          'marks': [
            {
              'at': at((f) => f.empty ? -1 : f.range!.$1),
              'label': 'L',
              'color': 'blue',
            },
            {
              'at': at((f) => f.empty ? -1 : f.range!.$2),
              'label': 'R',
              'color': 'purple',
            },
          ],
      },
    };
    if (hierarchy) TreeLayout.fromCells(props);
    node('view', 'cells', props);
    if (record.containsKey('metrics')) {
      // 将显式声明的读数编译成现有的指标节点，与画面共享同一个步数。
      // 模型给的序列只作示意，统计运算只能取本帧已校验的闭区间。
      final metrics = record['metrics'];
      if (metrics is! Map || metrics.isEmpty || metrics.length > 3) _reject();
      final names = <String>{};
      final children = <String>[];
      node('readings', 'row', {}, children: children);
      for (final entry in metrics.entries) {
        final label = _text(entry.key, 16);
        if (!names.add(label)) _reject();
        final spec = entry.value;
        final values = spec is List
            ? _row(spec, width: frames.length)
            : [for (final frame in frames) frame.statistic(spec)];
        if (values.any((v) => v is! num || !v.isFinite || v.abs() > 1e12)) {
          _reject();
        }
        final index = children.length;
        node('reading$index', 'metric', {
          'label': label,
          'value': series(values),
          'digits': 6,
          'trimZeros': true,
          if (index == 0) 'accent': true,
        }, parent: children);
      }
    }
    if (record.containsKey('operation')) {
      final op = record['operation'];
      if (!const {'add', 'sub', 'mul'}.contains(op)) _reject();
      for (final f in frames) {
        if (f.sources.length != 2 ||
            f.focus < 0 ||
            f.sources.contains(f.focus)) {
          _reject();
        }
        final a = f.items[f.sources[0]],
            b = f.items[f.sources[1]],
            y = f.items[f.focus];
        if (a is! num || b is! num || y is! num) _reject();
        final expected = op == 'add'
            ? a + b
            : op == 'sub'
            ? a - b
            : a.toDouble() * b;
        if (!expected.isFinite || (expected - y).abs() > 1e-8) _reject();
      }
      final symbol = op == 'add'
          ? '+'
          : op == 'sub'
          ? '-'
          : r'\times';
      node('equation', 'math', {
        'tex': '<<a:blue>> $symbol <<b:purple>> = <<result:green>>',
        'vars': {
          'a': at((f) => f.items[f.sources[0]]),
          'b': at((f) => f.items[f.sources[1]]),
          'result': at((f) => f.items[f.focus]),
        },
        'display': 'block',
      });
    }
    node('note', 'callout', {'value': at((f) => f.note)});
    node('progress', 'stepper', {'label': '第', 'unit': '步', 'bind': 'step'});
  } else {
    final items = _row(record['items']);
    final labels = _row(record['labels'], width: items.length);
    if (items.length < 2 ||
        items.length > 12 ||
        items.any((v) => v is! num || v < 0) ||
        items.every((v) => v == 0)) {
      _reject();
    }
    node('view', 'bar_chart', {
      'scale': 'relative',
      if (record.containsKey('unit')) 'unit': _text(record['unit'], 12),
      'series': [
        for (final (i, item) in items.indexed)
          {'label': '${labels[i]}', 'value': item, 'color': 'blue'},
      ],
    });
  }
  // 仅生成原有协议的白名单节点，后续仍经过同一解析和运行时校验。
  return [
    {
      'kind': 'start',
      'version': 1,
      'root': 'root',
      'state': state,
      'computed': {},
    },
    {
      'kind': 'node',
      'id': 'root',
      'type': 'card',
      'props': <String, Object>{},
      'children': rootChildren,
    },
    ...nodes,
    {'kind': 'end'},
  ].map(jsonEncode).join('\n');
}

Never _reject() => throw const GugaUiProtocolException('图解数据不完整或超出范围');

void _keys(Map<String, dynamic> fields, Set<String> allowed) {
  if (fields.keys.any((k) => !allowed.contains(k))) _reject();
}

String _text(Object? value, int limit) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > limit ||
      value.contains('```') ||
      value.contains('\n')) {
    _reject();
  }
  return value.trim();
}

List<Object> _row(Object? values, {int? width}) {
  if (values is! List ||
      values.isEmpty ||
      values.length > 16 ||
      (width != null && values.length != width)) {
    _reject();
  }
  return [
    for (final v in values)
      if (v is num && v.isFinite && v.abs() <= 1e12) v else _text(v, 32),
  ];
}

class _Frame {
  _Frame(
    this.items,
    this.states,
    this.focus,
    this.sources,
    this.range,
    this.note,
  );
  final List<Object> items;
  final List<String> states;
  final int focus;
  final List<int> sources;
  final (int, int)? range;
  final String note;
  bool get empty => range != null && range!.$1 > range!.$2;
  num statistic(Object? op) {
    final bounds = range;
    if (bounds == null) _reject();
    final selected = items.sublist(bounds.$1, bounds.$2 + 1);
    if (op == 'count') return selected.length;
    if (selected.isEmpty || selected.any((v) => v is! num)) _reject();
    final values = selected.cast<num>();
    return switch (op) {
      'min' => values.reduce((a, b) => a < b ? a : b),
      'max' => values.reduce((a, b) => a > b ? a : b),
      'sum' => values.reduce((a, b) => a + b),
      'mean' => values.reduce((a, b) => a + b) / values.length,
      _ => _reject(),
    };
  }

  String get visual => jsonEncode([items, states, range?.$1, range?.$2]);

  factory _Frame.read(Object? data, Object? common, {required bool basic}) {
    if (data is! Map<String, dynamic>) _reject();
    _keys(data, {'items', 'focus', 'sources', 'range', 'hit', 'note'});
    final items = _row(data.containsKey('items') ? data['items'] : common);
    final n = items.length;
    final note = _text(data['note'], 200);
    final focus = data['focus'] ?? -1;
    final hit = data['hit'] ?? false;
    if (focus is! int ||
        focus < -1 ||
        focus >= n ||
        hit is! bool ||
        (hit && focus < 0)) {
      _reject();
    }
    final src = data['sources'] ?? const [];
    if (src is! List ||
        src.length > 2 ||
        src.any((v) => v is! int || v < 0 || v >= n) ||
        src.toSet().length != src.length) {
      _reject();
    }
    final sources = src.cast<int>();
    (int, int)? range;
    if (data.containsKey('range')) {
      final raw = data['range'];
      final bounds =
          raw is Map &&
              raw.length == 2 &&
              raw.containsKey('from') &&
              raw.containsKey('to')
          ? [raw['from'], raw['to']]
          : raw;
      if (bounds is! List ||
          bounds.length != 2 ||
          bounds[0] is! int ||
          bounds[1] is! int) {
        _reject();
      }
      final l = bounds[0] as int, r = bounds[1] as int;
      if (l < 0 ||
          l > n ||
          r < -1 ||
          r >= n ||
          l > r + 1 ||
          (focus != -1 && (focus < l || focus > r))) {
        _reject();
      }
      range = (l, r);
    }
    String state(int i) {
      if (range != null && (i < range.$1 || i > range.$2)) return 'skip';
      if (i == focus) {
        return hit
            ? 'pick'
            : range != null && !basic
            ? 'mid'
            : 'cur';
      }
      if (i == sources.firstOrNull || i == range?.$1) return 'srcA';
      if (i == sources.elementAtOrNull(1) || i == range?.$2) return 'srcB';
      return items[i] == '?' ? 'pend' : 'done';
    }

    return _Frame(items, List.generate(n, state), focus, sources, range, note);
  }
}

// 仅提供数值控件与读数时，模型只声明一次变量及其范围。编译后仍然走
// compose 的组件白名单、表达式验证、运行时检查和追问状态提取。
Map<String, dynamic> _parameterLayout(Map<String, dynamic> input) {
  _keys(input, {'kind', 'title', 'sliders', 'metrics'});
  final sliders = input['sliders'], metrics = input['metrics'];
  if (sliders is! Map ||
      sliders.isEmpty ||
      sliders.length > 3 ||
      metrics is! Map ||
      metrics.isEmpty ||
      metrics.length > 4) {
    _reject();
  }
  final state = <String, dynamic>{};
  final controls = <Map<String, dynamic>>[];
  for (final entry in sliders.entries) {
    final id = entry.key;
    final def = entry.value;
    if (id is! String || !isSafeGugaId(id) || def is! Map<String, dynamic>) {
      _reject();
    }
    _keys(def, {'label', 'min', 'max', 'initial', 'step', 'unit'});
    final label = _text(def['label'], 40);
    state[id] = {
      'type': 'number',
      for (final k in ['min', 'max', 'initial', 'step']) k: def[k],
    };
    controls.add({
      'type': 'slider',
      'bind': id,
      'label': label,
      if (def.containsKey('unit')) 'unit': _text(def['unit'], 16),
    });
  }
  final expressions = <Object?>[];
  final known = state.keys.toSet();
  for (final reading in metrics.entries) {
    // 属性只在读数最外层拆分。包装形式必须恰有一个值，内层表达式绝不丢弃未知字段。
    Object? value = reading.value;
    final display = <String, dynamic>{'digits': 3, 'trimZeros': true};
    if (value is Map<String, dynamic>) {
      final fields = Map.of(value);
      if (fields.containsKey('unit')) {
        display['unit'] = _text(fields.remove('unit'), 16);
      }
      for (final key in ['digits', 'trimZeros']) {
        if (fields.containsKey(key)) display[key] = fields.remove(key);
      }
      if (fields.containsKey('expr') || fields.containsKey('value')) {
        if (fields.length != 1) _reject();
        value = fields.values.single;
      } else {
        value = fields;
      }
    }
    validateGugaExpr(value, knownIdentifiers: known);
    expressions.add(value);
    controls.add({
      'type': 'metric',
      'label': _text(reading.key, 40),
      'value': value,
      ...display,
    });
  }
  for (final id in state.keys) {
    if (!expressions.any((value) => gugaUsesState(value, {id}, const {}))) {
      _reject();
    }
  }
  return {
    'kind': 'compose',
    if (input.containsKey('title')) 'title': input['title'],
    'state': state,
    'children': controls,
  };
}

/// Compile the model's own layout, preserving all state references and order.
/// No template selection, executable code, business actions or native data.
String _compose(Map<String, dynamic> input, bool basic) {
  if (input.containsKey('sliders')) input = _parameterLayout(input);
  _keys(input, {'kind', 'title', 'children', 'state', 'computed'});
  final rows = <Map<String, dynamic>>[];
  final state = input['state'] ?? {}, computed = input['computed'] ?? {};
  if (state is! Map || computed is! Map) _reject();
  List<String> children(Object? raw, int depth) {
    if (depth > 24 || raw is! List || raw.isEmpty) _reject();
    final ids = <String>[];
    for (final child in raw) {
      if (child is! Map<String, dynamic> || rows.length >= 127) _reject();
      final type = child['type'];
      if (type is! String ||
          !composableNode(type) ||
          (basic && !gugaUiBasicTypes.contains(type))) {
        _reject();
      }
      final id = 'v${rows.length}';
      ids.add(id);
      final props = Map.of(child)..remove('type');
      final row = <String, dynamic>{
        'kind': 'node',
        'id': id,
        'type': type,
        'props': props,
      };
      rows.add(row);
      if (gugaSchemas[type]!.container) {
        row['children'] = children(props.remove('children'), depth + 1);
      }
      gugaSchemas[type]!.check(props);
    }
    return ids;
  }

  final ids = children(input['children'], 1);
  if (input.containsKey('title')) {
    final title = _text(input['title'], 80);
    if (rows.length >= 127) _reject();
    rows.insert(0, {
      'kind': 'node',
      'id': 'heading',
      'type': 'text',
      'props': {'value': title, 'style': 'heading'},
    });
    ids.insert(0, 'heading');
  }
  return [
    {
      'kind': 'start',
      'version': 1,
      'root': 'root',
      'state': state,
      'computed': computed,
    },
    {
      'kind': 'node',
      'id': 'root',
      'type': 'card',
      'props': {},
      'children': ids,
    },
    ...rows,
    {'kind': 'end'},
  ].map(jsonEncode).join('\n');
}
