import 'expression.dart';
import 'protocol.dart';

/// 咕嘎可视化回答机器质检规则。行为和免检任务需与 docs/ai-visual-standard.md 同步。
/// 只写可本地机械验证的约束。自然语言中的可视化选择交由提示词和意图门控决定。
/// 发给模型的是构图原则。图中对象、关系、交互和插入位置由模型自行决定。
const gugaFigurePrinciples =
    '【图形表达规范】先想清读者需要看见哪些对象、关系或变化，再决定画什么、如何组合。沿用用户给的数据和上一轮当前状态。'
    '图要直接呈现关键关系。层级要分层并连接父子，网络要画边及必要的方向，二维关系保留行列，连续量标清坐标和单位。只有顺序本身重要时才排成一行。'
    '要求画图、重画或指出图形不对时，在对应段落给出修正后的原生 guga-ui。除非明确要求源码或字符画，不用 text 代码块、ASCII、树枝字符、Mermaid 或空格拼图。'
    '标清节点含义，突出本步变化和它的依据，保留未变化的参照。颜色只标数据，蓝紫区分来源，绿表示结果，红表示错误。读数、图形、公式共享状态，检查初值、边界和最后一步。';

const _structure =
    '【可视化总标准】'
    '1 结构：标题 text(style=heading) 写稳定的任务名，tag 只放一句短状态（可省）→ 图示 → 必要读数 → 当步原因与公式 → 逐步控件或参数控件 → 代码 → 一句 caption。没有的部分跳过，顺序不变。icon 可省略且不会显示。';
const String gugaVisualStandard =
    '$_structure'
    '自定义空间结构或运动过程可用 vector 表达，标为模型示意，不用它模拟已有的数据图表。'
    '2 选型：一维序列与数组用 cells；二维状态表与矩阵运算用 matrix；网络用 graph，层级用带 parents 的 cells 或 tree；台阶递推用 diagram(kind=stairs)；多步过程用 stepper；连续参数用 slider；连续函数与参数影响用 function_plot；几何关系与面积用 geometry；数量对比用 bar_chart；趋势用 line_chart；占比用 donut_chart；多行对照用 table；公式用 math；实现用 code；考试与课表只用 timeline、week_grid。只需一句结论或用户说只要文字时不出卡片。'
    '3 颜色语义全局固定，只用于数据元素（格子、指针、点、图形、与之对应的读数）：blue=来源 A/左边界，purple=来源 B/右边界，orange=当前观察点（如 mid），green=已确认结果/命中，red=错误或冲突，灰=普通、已排除或未计算。同一张卡片内同一颜色只表示一种含义；比较次数等普通统计值不着色。'
    '$_sharedRules';
const String gugaBasicVisualStandard =
    '$_structure'
    '2 选型：序列用 cells，矩阵用 matrix，网络用 graph，层级用带 parents 的 cells 或 tree，函数用 function_plot，数量对比用 bar_chart，对照用 table，公式用 math，实现用 code。简单结论直接用文字。'
    '3 颜色只用于数据。蓝和紫区分两个来源，绿表示结果，红表示错误或冲突。'
    '$_sharedRules';
const _sharedRules =
    '4 联动：图示、公式、指标、解释文字的数值都由同一组状态驱动；math 用 <<变量>> 引用，严禁写死会随步骤变化的数字。'
    '5 算例：尊重给定数据，举例时选足以展示规律的小规模数据，每一步都要能手算核对；边界步（第一步、最后一步）必须正确；每帧显示相关状态及变化原因。'
    '6 文案：标题只写不变的任务；每步解释一句话，先说比较或结论再说原因；图例标签不超过五个字。'
    '7 数据：日期、时间、教室、考试只取本机数据，模型不得编造；修改课表必须走变更 JSON 由用户确认。'
    '8 克制：一张卡片只讲一个概念，控件不超过 3 个且每个都要改变图示；演示过程必须用 stepper，参数探索才用 slider。卡片、提示、公式与按钮由客户端统一画成中性样式，不要试图用颜色装饰容器。';

/// 讲解质量问题。只用于明确展示关系/过程的回答，且只触发一次升级请求：
/// 升级失败时保留原本已通过校验的卡片，绝不因此把可用卡片降级成文字。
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
