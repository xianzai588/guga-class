import 'dart:convert';

import 'expression.dart';
import 'protocol.dart';

import 'schema.dart';
export 'schema.dart';

/// 完整解析一段 JSONL 文本（严格校验单行重复键、Schema、表达式、引用、树环与资源上限）。
GugaUiDocument parseGugaUiJsonl(
  String text, {
  bool partial = false,
  bool lenientNodes = false,
}) {
  final parser = GugaUiStreamParser(lenientNodes: lenientNodes);
  parser.addChunk(text);
  return parser.build(partial: partial);
}

/// 流式 JSONL 渐进解析器：
/// - 支持任意 SSE 随机分块与增量 UTF-8 字节解码；
/// - 缓冲至换行符逐行解析，流结束时单独检查尾部；
/// - 检测单行重复 JSON 键、重复节点 ID、循环引用、未知变量与资源上限；
/// - 在 [lenientNodes] 模式下对单个非法/未知节点做局部安全降级，绝不崩溃整条回复。
class GugaUiStreamParser {
  GugaUiStreamParser({this.lenientNodes = false});

  final bool lenientNodes;
  final StringBuffer _lineBuffer = StringBuffer();
  final List<String> _warnings = [];

  int _totalBytes = 0;
  int _recordCount = 0;
  GugaUiStartRecord? _header;
  final Map<String, GugaUiNodeRecord> _nodes = {};
  bool _ended = false;
  String? _fatalError;

  bool get hasHeader => _header != null;
  bool get ended => _ended;
  String? get fatalError => _fatalError;
  List<String> get warnings => List.unmodifiable(_warnings);

  /// 增量解码 UTF-8 字节流（安全处理跨分块的多字节 UTF-8 字符）。
  final List<int> _pendingUtf8 = [];
  void addBytes(List<int> bytes) {
    if (bytes.isEmpty) return;
    _pendingUtf8.addAll(bytes);
    // 尝试解码最大合法前缀，末尾被截断的多字节 UTF-8 留待下一分块
    var end = _pendingUtf8.length;
    while (end > 0 && end > _pendingUtf8.length - 4) {
      try {
        final decoded = utf8.decode(_pendingUtf8.sublist(0, end));
        _pendingUtf8.removeRange(0, end);
        addChunk(decoded);
        return;
      } on FormatException {
        end--;
      }
    }
    if (_pendingUtf8.length >= 4) {
      throw const GugaUiProtocolException('非法的 UTF-8 字节序列');
    }
  }

  void finishBytes() {
    if (_pendingUtf8.isNotEmpty) {
      final decoded = utf8.decode(_pendingUtf8);
      _pendingUtf8.clear();
      addChunk(decoded);
    }
  }

  void addChunk(String chunk) {
    if (chunk.isEmpty) return;
    _totalBytes += utf8.encode(chunk).length;
    if (_totalBytes > GugaUiLimits.maxPayloadBytes) {
      _fatalError = '生成式 UI 内容超过 256 KiB 上限';
      throw GugaUiProtocolException(_fatalError!);
    }
    _lineBuffer.write(chunk);
    final raw = _lineBuffer.toString();
    var start = 0;
    while (true) {
      final nl = raw.indexOf('\n', start);
      if (nl < 0) break;
      final line = raw.substring(start, nl).replaceFirst(RegExp(r'\r$'), '');
      start = nl + 1;
      if (line.trim().isNotEmpty) {
        _ingestLine(line);
      }
    }
    _lineBuffer
      ..clear()
      ..write(raw.substring(start));
  }

  /// 尝试冲刷末尾没有换行符的完整行。
  void flushTail({required bool partial}) {
    final tail = _lineBuffer.toString().trim();
    if (tail.isEmpty) return;
    if (partial) {
      // 流式中间态若尾部是一条尚未收完的不完整 JSON，保留缓冲等待下一块
      try {
        jsonDecode(tail);
      } on FormatException {
        return;
      }
    }
    _lineBuffer.clear();
    _ingestLine(tail);
  }

  void _ingestLine(String rawLine) {
    if (++_recordCount > GugaUiLimits.maxRecords) {
      throw const GugaUiProtocolException('记录行数超过上限（130）');
    }
    assertNoDuplicateJsonKeys(rawLine);
    final Object? decoded;
    try {
      decoded = jsonDecode(rawLine);
    } on FormatException {
      throw GugaUiProtocolException(
        '第 $_recordCount 行 JSON 解析失败',
        code: 'json',
      );
    }
    if (decoded is! Map) {
      throw const GugaUiProtocolException('JSONL 每行必须是 JSON 对象');
    }
    final record = Map<String, dynamic>.from(decoded);
    if (_ended) {
      throw const GugaUiProtocolException('end 标记之后不允许出现额外记录');
    }

    final kind = record['kind'];
    if (_header == null) {
      if (kind != 'start') {
        throw const GugaUiProtocolException('第一条记录必须为 start');
      }
      _header = _parseStart(record);
      return;
    }

    if (kind == 'end') {
      if (record.length != 1) {
        throw const GugaUiProtocolException('end 记录不允许包含额外字段');
      }
      _ended = true;
      return;
    }

    if (kind == 'node') {
      if (_nodes.length >= GugaUiLimits.maxNodes) {
        throw const GugaUiProtocolException('节点总数超过上限（128）');
      }
      late GugaUiNodeRecord node;
      try {
        node = _parseNode(record, _header!);
      } on GugaUiProtocolException catch (e) {
        throw GugaUiProtocolException(
          e.message,
          code: e.code == 'protocol' ? 'node' : e.code,
          nodeId: record['id'] is String ? record['id'] : null,
        );
      }
      if (_nodes.containsKey(node.id)) {
        throw GugaUiProtocolException('节点 ID 重复：${node.id}');
      }
      _nodes[node.id] = node;
      return;
    }

    throw GugaUiProtocolException('不支持的记录类型：$kind');
  }

  GugaUiStartRecord _parseStart(Map<String, dynamic> record) {
    if (record.keys.any(
      (k) =>
          !const {'kind', 'version', 'root', 'state', 'computed'}.contains(k),
    )) {
      throw const GugaUiProtocolException('start 记录包含未知字段');
    }
    if (record['version'] != 1) {
      throw GugaUiProtocolException('不支持的 Guga UI 协议版本：${record['version']}');
    }
    if (!isSafeGugaId(record['root'])) {
      throw const GugaUiProtocolException('非法的 root 节点 ID');
    }
    if (record['state'] is! Map || record['computed'] is! Map) {
      throw const GugaUiProtocolException('start 缺少合法的 state 或 computed 对象');
    }
    final rawState = Map<String, dynamic>.from(record['state'] as Map);
    final rawComputed = Map<String, dynamic>.from(record['computed'] as Map);
    if (rawState.length + rawComputed.length >
        GugaUiLimits.maxStateAndComputed) {
      throw const GugaUiProtocolException('状态与计算变量总数超过上限（64）');
    }

    final stateDefs = <String, GugaStateDef>{};
    for (final entry in rawState.entries) {
      stateDefs[entry.key] = GugaStateDef.parse(entry.key, entry.value);
    }

    final computedDefs = <String, Object?>{};
    for (final entry in rawComputed.entries) {
      if (!isSafeGugaId(entry.key) || stateDefs.containsKey(entry.key)) {
        throw GugaUiProtocolException('计算变量名非法或与状态冲突：${entry.key}');
      }
      computedDefs[entry.key] = entry.value;
    }

    final knownIds = {...stateDefs.keys, ...computedDefs.keys};
    for (final entry in computedDefs.entries) {
      validateGugaExpr(entry.value, knownIdentifiers: knownIds);
    }

    // 预检初始值下全部计算变量是否可安全求值（拦截循环依赖、除零、类型错配）
    final initialValues = <String, Object>{
      for (final e in stateDefs.entries) e.key: e.value.initial,
    };
    GugaExprEvaluator(
      stateValues: initialValues,
      computedDefs: computedDefs,
    ).evaluateAll();

    return GugaUiStartRecord(
      version: 1,
      root: record['root'] as String,
      state: stateDefs,
      computed: computedDefs,
    );
  }

  GugaUiNodeRecord _parseNode(
    Map<String, dynamic> record,
    GugaUiStartRecord header,
  ) {
    if (record.keys.any(
      (k) => !const {'kind', 'id', 'type', 'props', 'children'}.contains(k),
    )) {
      throw const GugaUiProtocolException('node 记录包含未知字段');
    }
    if (!isSafeGugaId(record['id'])) {
      throw const GugaUiProtocolException('非法的节点 ID');
    }
    final id = record['id'] as String;
    final type = record['type'];
    if (type is! String || record['props'] is! Map) {
      throw GugaUiProtocolException('节点 $id 缺少合法的 type 或 props');
    }
    final props = Map<String, dynamic>.from(record['props'] as Map);

    if (!gugaUiKnownTypes.contains(type)) {
      if (lenientNodes) {
        _warnings.add('节点 $id 使用了未注册组件 $type，已安全降级');
        return GugaUiNodeRecord(
          id: id,
          type: type,
          props: props,
          degradedReason: '未支持组件：$type',
        );
      }
      throw GugaUiProtocolException('未知组件类型：$type');
    }

    final isContainer = gugaUiContainerTypes.contains(type);
    List<String>? children;
    if (isContainer) {
      final rawChildren = record['children'];
      if (rawChildren is! List ||
          rawChildren.length > GugaUiLimits.maxChildrenPerNode) {
        throw GugaUiProtocolException('容器节点 $id 的 children 非法');
      }
      final seen = <String>{};
      children = [];
      for (final c in rawChildren) {
        if (!isSafeGugaId(c) || !seen.add(c as String)) {
          throw GugaUiProtocolException('容器节点 $id 包含非法或重复子节点引用');
        }
        children.add(c);
      }
    } else if (record.containsKey('children')) {
      throw GugaUiProtocolException('叶子节点 $id 不允许包含 children');
    }

    try {
      final schema = gugaSchemas[type]!;
      schema.check(props);
      _validateNodeProps(id, type, props, header);
    } on GugaUiProtocolException catch (e) {
      if (lenientNodes) {
        _warnings.add('节点 $id 参数校验未通过：${e.message}');
        return GugaUiNodeRecord(
          id: id,
          type: type,
          props: props,
          children: children,
          degradedReason: e.message,
        );
      }
      throw GugaUiProtocolException(e.message, code: e.code, nodeId: id);
    }

    return GugaUiNodeRecord(
      id: id,
      type: type,
      props: props,
      children: children,
    );
  }

  void _validateNodeProps(
    String id,
    String type,
    Map<String, dynamic> props,
    GugaUiStartRecord header,
  ) {
    final knownIds = {...header.state.keys, ...header.computed.keys};

    void checkStr(String field, {bool required = false}) {
      if (!props.containsKey(field)) {
        if (required) {
          throw GugaUiProtocolException('节点 $id 缺少必填字符串属性 $field');
        }
        return;
      }
      final v = props[field];
      if (v is! String || v.length > GugaUiLimits.maxStringLength) {
        throw GugaUiProtocolException('节点 $id 属性 $field 必须为合法短字符串');
      }
    }

    void checkDigits() {
      if (!props.containsKey('digits')) return;
      final d = props['digits'];
      if (d is! int || d < 0 || d > 6) {
        throw GugaUiProtocolException('节点 $id 的 digits 必须为 0–6 整数');
      }
    }

    void checkBind(GugaStateKind expected) {
      final b = props['bind'];
      if (!isSafeGugaId(b)) {
        throw GugaUiProtocolException('节点 $id 缺少合法 bind 标识');
      }
      final def = header.state[b];
      if (def == null || def.kind != expected) {
        throw GugaUiProtocolException('节点 $id 绑定的状态 $b 不存在或类型不匹配');
      }
    }

    void checkSeries(Object? raw) {
      if (raw is! List || raw.isEmpty || raw.length > GugaUiLimits.maxSeries) {
        throw GugaUiProtocolException('节点 $id 的 series 数量非法');
      }
      for (final item in raw) {
        if (item is! Map) {
          throw GugaUiProtocolException('节点 $id 的 series 元素非法');
        }
        final label = item['label'];
        final color = item['color'];
        if (label is! String ||
            label.length > GugaUiLimits.maxStringLength ||
            color is! String ||
            !gugaUiAllowedColors.contains(color)) {
          throw GugaUiProtocolException('节点 $id 的 series 标签或颜色非法');
        }
        validateGugaExpr(item['value'], knownIdentifiers: knownIds);
      }
    }

    switch (type) {
      case 'card':
      case 'column':
      case 'row':
      case 'divider':
        if (props.isNotEmpty) {
          throw GugaUiProtocolException('节点 $id 不接受额外属性');
        }
      case 'grid':
        final cols = props['columns'];
        if (cols is! int || cols < 1 || cols > 4) {
          throw GugaUiProtocolException('grid 节点 $id 的 columns 必须为 1–4 整数');
        }
      case 'tabs':
        if (props['labels'] is! List || (props['labels'] as List).isEmpty) {
          throw GugaUiProtocolException('tabs 节点 $id 需要非空 labels 列表');
        }
        for (final l in props['labels'] as List) {
          if (l is! String || l.length > GugaUiLimits.maxStringLength) {
            throw GugaUiProtocolException('tabs 节点 $id 的标签非法');
          }
        }
      case 'text':
        if (!props.containsKey('value')) {
          throw GugaUiProtocolException('text 节点 $id 缺少 value');
        }
        validateGugaExpr(props['value'], knownIdentifiers: knownIds);
        if (props.containsKey('style') &&
            !const {
              'heading',
              'section',
              'caption',
              'body',
            }.contains(props['style'])) {
          throw GugaUiProtocolException('text 节点 $id 的 style 非法');
        }
        checkStr('subtitle');
      case 'metric':
        checkStr('label', required: true);
        if (!props.containsKey('value')) {
          throw GugaUiProtocolException('metric 节点 $id 缺少 value');
        }
        validateGugaExpr(props['value'], knownIdentifiers: knownIds);
        checkDigits();
        checkStr('unit');
        if (props.containsKey('accent') && props['accent'] is! bool) {
          throw GugaUiProtocolException('metric 节点 $id 的 accent 必须为布尔值');
        }
      case 'progress':
        checkStr('label', required: true);
        if (!props.containsKey('value')) {
          throw GugaUiProtocolException('progress 节点 $id 缺少 value');
        }
        validateGugaExpr(props['value'], knownIdentifiers: knownIds);
        if (props.containsKey('max')) {
          validateGugaExpr(props['max'], knownIdentifiers: knownIds);
        }
        checkStr('unit');
        checkDigits();
      case 'callout':
        checkStr('title');
        if (!props.containsKey('value')) {
          throw GugaUiProtocolException('callout 节点 $id 缺少 value');
        }
        validateGugaExpr(props['value'], knownIdentifiers: knownIds);
        if (props.containsKey('tone') &&
            !const {
              'info',
              'warning',
              'success',
              'danger',
            }.contains(props['tone'])) {
          throw GugaUiProtocolException('callout 节点 $id 的 tone 非法');
        }
      case 'table':
        final cols = props['columns'];
        final rows = props['rows'];
        if (cols is! List ||
            cols.isEmpty ||
            cols.length > GugaUiLimits.maxTableColumns ||
            !cols.every(
              (c) => c is String && c.length <= GugaUiLimits.maxStringLength,
            )) {
          throw GugaUiProtocolException('table 节点 $id 的 columns 非法');
        }
        if (rows is! List || rows.length > GugaUiLimits.maxTableRows) {
          throw GugaUiProtocolException('table 节点 $id 的 rows 非法');
        }
        for (final row in rows) {
          if (row is! List || row.length != cols.length) {
            throw GugaUiProtocolException('table 节点 $id 行列数不匹配');
          }
          for (final cell in row) {
            validateGugaExpr(cell, knownIdentifiers: knownIds);
          }
        }
        checkStr('caption');
      case 'slider':
        checkStr('label', required: true);
        checkBind(gugaSchemas[type]!.binding!);
        checkStr('unit');
      case 'segmented':
      case 'select':
        checkStr('label', required: true);
        checkBind(gugaSchemas[type]!.binding!);
        final stateDef = header.state[props['bind']]!;
        final rawOpts = props['options'];
        if (rawOpts is! List ||
            rawOpts.isEmpty ||
            rawOpts.length > GugaUiLimits.maxOptions) {
          throw GugaUiProtocolException('节点 $id 的 options 非法');
        }
        for (final o in rawOpts) {
          if (o is! Map ||
              o['label'] is! String ||
              o['value'] is! String ||
              (o['label'] as String).length > GugaUiLimits.maxStringLength ||
              !stateDef.options.contains(o['value'])) {
            throw GugaUiProtocolException('节点 $id 选项值不在状态枚举范围内');
          }
        }
      case 'checkbox':
        checkStr('label', required: true);
        checkBind(gugaSchemas[type]!.binding!);
      case 'donut_chart':
        if (!props.containsKey('center')) {
          throw GugaUiProtocolException('donut_chart 节点 $id 缺少 center');
        }
        validateGugaExpr(props['center'], knownIdentifiers: knownIds);
        checkStr('centerLabel');
        checkDigits();
        checkStr('unit');
        checkSeries(props['series']);
      case 'bar_chart':
        if (props.containsKey('max')) {
          validateGugaExpr(props['max'], knownIdentifiers: knownIds);
        }
        if (props['scale'] == 'fixed' && !props.containsKey('max') ||
            props['scale'] == 'relative' && props.containsKey('max')) {
          throw const GugaUiProtocolException('固定量程必须提供 max，相对量程不可带 max');
        }
        checkStr('title');
        checkDigits();
        checkStr('unit');
        checkSeries(props['series']);
      case 'line_chart':
        checkStr('title');
        checkDigits();
        checkStr('unit');
        final points = props['points'];
        if (points is! List ||
            points.isEmpty ||
            points.length > GugaUiLimits.maxSeries) {
          throw GugaUiProtocolException('line_chart 节点 $id 的 points 非法');
        }
        for (final p in points) {
          if (p is! Map ||
              p['label'] is! String ||
              (p['label'] as String).length > GugaUiLimits.maxStringLength) {
            throw GugaUiProtocolException('line_chart 节点 $id 点位非法');
          }
          validateGugaExpr(p['value'], knownIdentifiers: knownIds);
        }
      case 'button':
        checkStr('label', required: true);
        final action = props['action'];
        if (action is! Map ||
            action['type'] is! String ||
            !gugaUiAllowedActions.contains(action['type'])) {
          throw GugaUiProtocolException('button 节点 $id 包含未授权动作');
        }
        final actionType = action['type'] as String;
        if (actionType == 'copy') {
          final fields = action['fields'];
          if (fields is! List ||
              fields.isEmpty ||
              fields.length > GugaUiLimits.maxStateAndComputed) {
            throw const GugaUiProtocolException('copy 动作 fields 非法');
          }
          for (final f in fields) {
            if (!isSafeGugaId(f) || !knownIds.contains(f)) {
              throw GugaUiProtocolException('copy 动作引用了未声明字段：$f');
            }
          }
        } else if (actionType == 'set_state') {
          final target = action['bind'];
          if (!isSafeGugaId(target) || !header.state.containsKey(target)) {
            throw GugaUiProtocolException('set_state 引用了未知状态：$target');
          }
          header.state[target]!.validateValue(action['value']);
        } else if (actionType == 'send_prompt') {
          if (action['template'] is! String ||
              (action['template'] as String).length >
                  GugaUiLimits.maxStringLength) {
            throw const GugaUiProtocolException('send_prompt 缺少合法模板');
          }
          if (action['fields'] is List) {
            for (final f in action['fields'] as List) {
              if (!isSafeGugaId(f) || !knownIds.contains(f)) {
                throw GugaUiProtocolException('send_prompt 引用了未声明字段：$f');
              }
            }
          }
        }
    }
  }

  /// 生成当前文档快照，并按 [partial] 执行树完整性校验（环、深度、多父节点、缺失节点、不可达节点）。
  GugaUiDocument build({bool partial = false}) {
    flushTail(partial: partial);
    final header = _header;
    if (header == null) {
      throw const GugaUiProtocolException('缺少 start 协议头');
    }
    if (!partial && (!_ended || !_nodes.containsKey(header.root))) {
      throw const GugaUiProtocolException('生成式 UI 流未完整结束或缺少根节点');
    }

    final visited = <String>{};
    final stack = <String>{};

    void walk(String id, int depth) {
      if (depth > GugaUiLimits.maxDepth) {
        throw const GugaUiProtocolException('组件树深度超过上限（24）');
      }
      if (!stack.add(id)) {
        throw GugaUiProtocolException('组件树存在循环引用：$id');
      }
      final node = _nodes[id];
      if (node == null) {
        if (partial) {
          stack.remove(id);
          return;
        }
        throw GugaUiProtocolException('缺少被引用的子节点：$id');
      }
      if (!visited.add(id)) {
        throw GugaUiProtocolException('节点 $id 被多个父容器重复引用');
      }
      for (final childId in node.children ?? const <String>[]) {
        walk(childId, depth + 1);
      }
      stack.remove(id);
    }

    if (_nodes.containsKey(header.root)) {
      walk(header.root, 0);
    }
    if (!partial && visited.length != _nodes.length) {
      throw const GugaUiProtocolException('存在未挂载到根树的孤立节点');
    }

    final document = GugaUiDocument(
      header: header,
      nodes: Map.unmodifiable(_nodes),
      ended: _ended,
      warnings: List.unmodifiable(_warnings),
    );
    if (!partial && !lenientNodes) {
      final evaluator = GugaExprEvaluator(
        stateValues: {
          for (final e in header.state.entries) e.key: e.value.initial,
        },
        computedDefs: header.computed,
      );
      evaluator.evaluateAll();
      validateBarRanges(document, evaluator);
    }
    return document;
  }
}
