import 'dart:convert';

import 'lookup.dart';
import 'protocol.dart';

/// 只保留经过查找算法校验的原始参数。不会从会话、网页或任意一段正文猜测输入。
class LookupAnchor {
  const LookupAnchor._(this.items, this.method, this.target, this.indexFrom);
  final List<int> items;
  final String method;
  final int target, indexFrom;

  factory LookupAnchor.checked(Map args) {
    final target = args['target'];
    if (target is! int || target.abs() > lookupLimit) {
      throw const GugaUiProtocolException('目标必须为六位以内的整数');
    }
    final items = lookupValues(args['items'], args['method']);
    return LookupAnchor._(
      List.unmodifiable(items),
      args['method'],
      target,
      lookupIndexFrom(args),
    );
  }

  Map<String, dynamic> get parameters => {
    'method': method,
    'items': items,
    'target': target,
    'indexFrom': indexFrom,
  };

  Map<String, dynamic> get figure => {
    'kind': 'lookup',
    'title': method == 'binary' ? '二分查找' : '顺序查找',
    ...parameters,
  };

  bool same(LookupAnchor other) =>
      target == other.target &&
      indexFrom == other.indexFrom &&
      method == other.method &&
      jsonEncode(items) == jsonEncode(other.items);

  static final _binary = RegExp(
    r'二分(?:查找|搜索)|binary search',
    caseSensitive: false,
  );
  static final _linear = RegExp(
    r'(?:顺序|线性)(?:查找|搜索)|linear search',
    caseSensitive: false,
  );
  static final _arrays = RegExp(
    r'[\[【]\s*(-?\d{1,6}(?:\s*[,，、]\s*-?\d{1,6}){0,15})\s*[\]】]',
  );
  static final _targets = RegExp(
    r'(?:目标(?:值)?|查找|寻找|找|target|find)\s*(?:改成|换成|改为|取值|等于|是|为|=|:|：)?\s*(-?\d{1,6})(?![\d.])',
    caseSensitive: false,
  );
  static final _base = RegExp(
    r'(?:索引|下标|编号)\s*(?:从|自|起点为?|改成|改为|换成|换为)?\s*([01])(?:\s*(?:开始|起算|起)|(?=\s*[,，。；;]|$))|(?:从|自)\s*([01])\s*(?:开始)?(?:编号|计数)|([01])\s*[- ]?based',
    caseSensitive: false,
  );

  static bool mentionsLookup(String text) =>
      _binary.hasMatch(text) || _linear.hasMatch(text);
  static int? requestedIndex(String text) {
    final match = _base.firstMatch(text);
    return match == null ? null : int.parse(match[1] ?? match[2] ?? match[3]!);
  }

  static final _change = RegExp(
    r'^(?:请|那就|那|再|直接|现在|如果|把它|\s)*(?:改成|换成|变成|改为|换为|改到|change (?:it )?to)\s*(-?\d{1,6})(?=\s*(?:[，。！？,;；?!]|呢|吧|$))',
    caseSensitive: false,
  );
  static final _unsupported = RegExp(
    r'第一个|最后一个|最左|最右|首个|末个|插入点|lower.bound|upper.bound|\b(?:first|last)\b',
    caseSensitive: false,
  );

  /// 本轮明确修改一个有界目标或下标时沿用原序列。含新输入或目标不明确则交回讲解。
  LookupAnchor? followUp(String text) {
    if (RegExp(r'[\[【\]】]').hasMatch(text) ||
        _unsupported.hasMatch(text) ||
        RegExp(
          r'新例子|另一个|换个例子|重新举例|换(?:个|一组|成|掉)?(?:新)?(?:数组|序列|数据)',
        ).hasMatch(text) ||
        (_binary.hasMatch(text) && _linear.hasMatch(text))) {
      return null;
    }
    final base = _base.allMatches(text).toList();
    final targets = _targets.allMatches(text).toList();
    final shorthand = _change.firstMatch(text);
    if (base.length > 1 || targets.length + (shorthand == null ? 0 : 1) > 1) {
      return null;
    }
    final replacement = targets.firstOrNull ?? shorthand;
    if (replacement == null &&
        base.isEmpty &&
        !RegExp(
          r'这一步|上一步|下一步|这张图|那张图|继续|当前|刚才|现在的|目标|重画|再画|接着|下标|索引|\b(?:current|previous|this step|continue|target)\b',
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    // 排除已识别的字段后，其他数字可能是在改元素、步数或指定另一个候选值。
    final residue = text
        .replaceAll(_base, '')
        .replaceAll(_targets, '')
        .replaceAll(_change, '');
    if (RegExp(r'改成|换成|改为|换为|改到|变成').hasMatch(residue) ||
        ((replacement != null || base.isNotEmpty) &&
            RegExp(r'\d').hasMatch(residue)) ||
        RegExp(
          r'(?:目标(?:值)?|target|索引|下标)\s*(?:[=:：是为]|等于)?\s*[-+]?\d',
          caseSensitive: false,
        ).hasMatch(residue)) {
      return null;
    }
    try {
      return LookupAnchor.checked({
        ...parameters,
        if (_binary.hasMatch(text)) 'method': 'binary',
        if (_linear.hasMatch(text)) 'method': 'linear',
        if (replacement != null) 'target': int.parse(replacement[1]!),
        if (requestedIndex(text) case final int index) 'indexFrom': index,
      });
    } on GugaUiProtocolException {
      return null;
    }
  }

  /// 仅识别明确给出的一组带括号整数和一个目标。含多组数据或特殊命中约定时放弃补图。
  static LookupAnchor? fromTask(String text) {
    final binary = _binary.hasMatch(text);
    if (binary == _linear.hasMatch(text) || _unsupported.hasMatch(text)) {
      return null;
    }
    final arrays = _arrays.allMatches(text).toList();
    final targets = _targets.allMatches(text).toList();
    if (arrays.length != 1 ||
        targets.length != 1 ||
        _base.allMatches(text).length > 1) {
      return null;
    }
    try {
      return LookupAnchor.checked({
        'items': arrays.single[1]!
            .split(RegExp('[,，、]'))
            .map((s) => int.parse(s.trim()))
            .toList(),
        'method': binary ? 'binary' : 'linear',
        'target': int.parse(targets.single[1]!),
        'indexFrom': requestedIndex(text) ?? 0,
      });
    } on GugaUiProtocolException {
      return null;
    }
  }

  /// 没写明算法也可能明确给出目标或下标。不能把“不足以自动建图”解释成“参数不限”。
  static bool allowsParameters(String task, Map props, Object? target) {
    if (_unsupported.hasMatch(task)) return false;
    final base = lookupIndexFrom(props);
    if (_base
        .allMatches(task)
        .any((m) => int.parse(m[1] ?? m[2] ?? m[3]!) != base)) {
      return false;
    }
    if (_binary.hasMatch(task) && props['method'] != 'binary') return false;
    if (_linear.hasMatch(task) && props['method'] != 'linear') return false;
    if (_targets.allMatches(task).any((m) => int.parse(m[1]!) != target)) {
      return false;
    }
    final arrays = _arrays.allMatches(task);
    if (arrays.length > 1) return false;
    if (arrays.isNotEmpty) {
      final given = arrays.single[1]!
          .split(RegExp('[,，、]'))
          .map((s) => int.parse(s.trim()));
      if (given.join(',') != (props['items'] as List).join(',')) return false;
    }
    return true;
  }

  bool consistentWith(String prose) {
    if ((method == 'binary' ? _linear : _binary).hasMatch(prose)) return false;
    if (_arrays
        .allMatches(prose)
        .any(
          (m) =>
              m[1]!
                  .split(RegExp('[,，、]'))
                  .map((s) => int.parse(s.trim()))
                  .join(',') !=
              items.join(','),
        )) {
      return false;
    }
    if (_targets.allMatches(prose).any((m) => int.parse(m[1]!) != target)) {
      return false;
    }
    if (_base
        .allMatches(prose)
        .any((m) => int.parse(m[1] ?? m[2] ?? m[3]!) != indexFrom)) {
      return false;
    }
    final end = lookupTrace(items, target, binary: method == 'binary').last;
    final index = end.hit ? end.current + indexFrom : -1;
    if (end.hit &&
        RegExp(
          r'没找到|未找到|不存在|未命中|not found',
          caseSensitive: false,
        ).hasMatch(prose)) {
      return false;
    }
    return !RegExp(
      r'(?:命中|返回|找到|对应|最终|结果为?)\s*(?:下标|索引)\s*(?:是|为|=|:|：)?\s*(-?\d+)',
    ).allMatches(prose).any((m) => int.parse(m[1]!) != index);
  }

  bool matches(GugaUiDocument doc) {
    final nodes = doc.nodes.values.where((n) => n.type == 'lookup');
    if (nodes.length != 1) return false;
    final p = nodes.single.props;
    final initial = doc.header.state[p['target']['ref']]?.initial;
    return initial == target &&
        method == p['method'] &&
        indexFrom == lookupIndexFrom(p) &&
        jsonEncode(p['items']) == jsonEncode(items);
  }
}
