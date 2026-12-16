import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';

// 只用于复核旧图样本中保留的读数和交互。
enum GugaTeachingIssue {
  noVisual('缺少图示：请用 cells、diagram 或图表把数据画出来'),
  noStepper('缺少逐步演示：多步过程请用 stepper 绑定步骤'),
  staticHighlight('代码高亮未联动：highlight 请引用 stepper 的绑定状态或其派生值'),
  staticFormula('公式写死了数字：math 请用 <<变量>> 引用状态');

  const GugaTeachingIssue(this.hint);
  final String hint;

  String hintFor({required bool basic}) => switch (this) {
    noVisual when basic => '缺少图示：请用 cells 或基础模式支持的图表展示数据',
    staticHighlight when basic => '基础模式的代码高亮只允许整数行号，不需要高亮时省略该字段',
    _ => hint,
  };
}

const _visualTypes = {
  'cells',
  'lookup',
  'function_plot',
  'geometry',
  'vector',
  'diagram',
  'bar_chart',
  'line_chart',
  'donut_chart',
  'timeline',
  'week_grid',
  'matrix',
  'graph',
};

List<GugaTeachingIssue> gugaTeachingIssues(
  GugaUiDocument doc, {
  required bool stepwise,
}) {
  final nodes = [
    for (final n in doc.nodes.values)
      if (!n.isDegraded) n,
  ];
  final types = {for (final n in nodes) n.type};
  final issues = <GugaTeachingIssue>[];
  if (types.intersection(_visualTypes).isEmpty) {
    issues.add(GugaTeachingIssue.noVisual);
  }
  if (stepwise) {
    final stepBindings = {
      for (final node in nodes)
        if (node.type == 'stepper' || node.type == 'lookup')
          node.props['bind'] as String,
    };
    if (stepBindings.isEmpty) {
      issues.add(GugaTeachingIssue.noStepper);
    } else {
      // 旧版整数高亮是合法的静态注释，不能仅因此重试。
      if (nodes.where((n) => n.type == 'code').any((n) {
        final lines = n.props['highlight'] as List?;
        return lines != null &&
            lines.any((e) => e is Map) &&
            !gugaUsesState(lines, stepBindings, doc.header.computed);
      })) {
        issues.add(GugaTeachingIssue.staticHighlight);
      }
    }
  }
  if (doc.header.state.isNotEmpty &&
      nodes.any(
        (n) =>
            n.type == 'math' &&
            ((n.props['vars'] as Map?)?.isEmpty ?? true) &&
            RegExp(r'\d').hasMatch(n.props['tex'] as String? ?? ''),
      )) {
    issues.add(GugaTeachingIssue.staticFormula);
  }
  return issues;
}

/// 缺图标、缺标签等纯视觉偏好不检查，也不触发模型重试。
bool gugaTeachingNeedsUpgrade(List<GugaTeachingIssue> issues) =>
    issues.isNotEmpty;
