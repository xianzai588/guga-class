part of 'guga_lang.dart';

double? gugaNumber(Object? value) {
  final n = value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value)
      : null;
  return n != null && n.isFinite ? n.clamp(-100000.0, 100000.0) : null;
}

extension GugaControlProperties on GugaNode {
  double number(String key, [double fallback = 0]) =>
      gugaNumber(props[key]) ?? fallback;

  /// 与渲染控件共用同一离散取值范围，避免探测不可到达的小数步。
  (double, double, int) get controlRange {
    final min = number('min', type == 'lookup' ? 1 : 0);
    final max = math.max(min + 1e-6, number('max', min + 100));
    final requested = number('step', 1);
    final step = (requested > 0 ? requested : 1.0).clamp(
      (max - min) / 100000,
      max - min,
    );
    final count = ((max - min) / step + 1e-9).floor().clamp(1, 100000);

    return (min, step, count);
  }
}

/// 没有保留节点、闭包或快照，可由后台 isolate 直接返回。
class GugaInspection {
  const GugaInspection(
    this.stage, {
    this.error,
    this.renderError,
    this.samples = 0,
    this.staticStates = const {},
    this.warnings = const [],
    this.ignoredAttributes = const {},
    this.limited = false,
  });
  final String stage;
  final GugaLangException? error;
  final String? renderError;
  final int samples;
  final Set<String> staticStates;
  final List<String> warnings;
  final Set<String> ignoredAttributes;
  final bool limited;
  bool get initialFailure => stage != '运行抽样';

  bool get failed => error != null || renderError != null;

  GugaInspection withRenderError(String message) => GugaInspection(
    '布局或绘制',
    renderError: message,
    samples: samples,
    staticStates: staticStates,
    warnings: warnings,
    ignoredAttributes: ignoredAttributes,
    limited: limited,
  );
  String get summary {
    if (renderError != null) {
      return '解析与首次求值通过，抽样 $samples 次，$stage失败，$renderError';
    }
    final status = error == null ? '通过' : '失败，$error';
    if (stage == '解析') return '解析$status，未抽样';
    if (stage == '首次求值') return '解析通过，首次求值$status，未抽样';
    return '解析与首次求值通过，抽样 $samples 次$status${limited ? "（达到抽样上限）" : ""}';
  }
}

Iterable<Object?> _samples(GugaNode node) sync* {
  switch (node.type) {
    case 'slider':
    case 'stepper':
    case 'lookup':
      final (min, step, count) = node.controlRange;
      for (final i in {0, count, (count / 2).round()}) {
        yield min + i * step;
      }
    case 'select':
    case 'segmented':
      if (node.props['options'] case final List options) {
        final seen = <String>{};
        for (final option in options.take(32)) {
          final v = option is Map ? option['value'] : option;
          if ((v is num || v is bool || v is String) && seen.add('$v')) yield v;
        }
      }
    case 'checkbox':
      yield false;
      yield true;
  }
}

/// 第一遍与展示路径完全相同。每个值独立从原始事件快照出发，只有
/// 连续点击在自己的分支上前进，且不跨越条件分支点击另一个按钮。
GugaInspection inspectGuga(String source, {int limit = 192}) {
  var stage = '解析';
  var samples = 0;
  GugaLangException? firstError;
  final warnings = <String>[];
  final ignoredAttributes = <String>{};
  final staticStates = <String>{};
  GugaInspection finish({GugaLangException? error, bool limited = false}) =>
      GugaInspection(
        stage,
        error: error ?? firstError,
        samples: samples,
        staticStates: staticStates,
        warnings: warnings,
        ignoredAttributes: ignoredAttributes,
        limited: limited,
      );
  try {
    final template = _Parser(
      source,
      gugaComponentNames,
      ignoredAttributes: ignoredAttributes,
    ).parse();
    stage = '首次求值';
    final run = _Runtime(template);
    final first = run.render(const {});
    stage = '运行抽样';
    // 遍历源码中所有分支，避免把尚未显示的写入控件误判为缺失。
    staticStates.addAll(template.stateNames);
    void visit(List<_Block> body) {
      for (final block in body) {
        switch (block) {
          case _Element():
            staticStates.remove(block.binding);
            for (final event in block.events.values) {
              for (final write in event.writes) {
                staticStates.remove(write.$1);
              }
            }
            visit(block.body);
          case _Each():
            visit(block.body);
          case _If():
            for (final branch in block.branches) {
              visit(branch.$2);
            }
          default:
            break;
        }
      }
    }

    visit(template._body);
    for (final key in staticStates) {
      warnings.add('静态状态 @state $key 没有控件或事件写入');
    }
    final controls = first.allNodes
        .where(
          (n) => const {
            'slider',
            'stepper',
            'lookup',
            'segmented',
            'select',
            'checkbox',
            'button',
          }.contains(n.type),
        )
        .toList();
    for (final (i, node) in controls.indexed) {
      if (!first.drivesOutput(node)) {
        warnings.add('控件 ${i + 1} <${node.type}> 未驱动可见输出');
      }
    }
    run.probing = true;
    final occurrences = <int, int>{};
    for (final node in controls) {
      if (node.type == 'button') {
        final occurrence = occurrences[node._offset] ?? 0;
        occurrences[node._offset] = occurrence + 1;
        GugaNode? button = node;
        for (var i = 0; i < 3; i++) {
          if (button == null || button.props['disabled'] == true) break;
          final click = button.events['onClick'];
          if (click == null) break;
          if (samples >= limit) return finish(limited: true);
          samples++;
          late final GugaResult next;
          try {
            next = click();
          } on GugaLangException catch (e) {
            firstError ??= e;
            break;
          }
          button = next.allNodes
              .where((n) => n._offset == node._offset && n.type == 'button')
              .elementAtOrNull(occurrence);
        }
      } else {
        final change = node.events['onChange'];
        if (change == null) continue;
        for (final value in _samples(node)) {
          if (samples >= limit) return finish(limited: true);
          samples++;
          try {
            change(value);
          } on GugaLangException catch (e) {
            firstError ??= e;
          }
        }
      }
    }
    return finish();
  } on GugaLangException catch (e) {
    return finish(error: e);
  }
}
