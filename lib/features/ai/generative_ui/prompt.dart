import 'dart:convert';

import 'schema.dart';
import 'expression.dart';
import 'standard.dart';

const String gugaUiDecisionMarker = '[[GUGA_UI_CANDIDATE]]';

/// 保留旧候选标记的读取兼容。新请求直接把图解写进当前解释段落。
const String gugaUiAutoDecisionPrompt =
    '根据本轮问题与上下文选择表达方式。简单事实、寒暄、纯文字或纯代码要求不出图。'
    '图确实有帮助时，在正文讲到具体数据或关键变化的位置插入 ```guga-ui 围栏，闭合后继续解释结果和原因。不同段落可以分别插图，避免重复。'
    '先用完整的自然段建立直觉并引入本次例子，不要用卡片开场，不要把图堆到文末。不要输出占位标签。';

const String _inlineFigures =
    '围栏为独立行 ```guga-ui，下一行写一个严格 JSON 对象，再独立一行 ```，前后各留空行。'
    '要演示在整数序列中定位数值时优先用 kind="lookup"，字段为 title、items(1至16个不超过六位的整数)、target(整数)、method("linear"顺序或"binary"升序二分)。目标可改，客户端实时算出每一步，无需写帧，标题不写死目标。'
    '过程和状态变化用 kind="steps"，字段为 title(简洁标题)、frames(2至16帧)、可选的 labels(每格的短标签)。'
    '每帧是对象，items 为1至16个短字符串或数字组成的等长数组，note 用一句话讲这步及原因，focus 是当前格的零基下标。'
    '可选 sources 为最多两个来源下标，range 为当前闭区间[左下标,右下标]，命中时可设 hit=true。所有帧都有 range 或都不写。区间为空时省略 focus。'
    '若数组固定可只在顶层写一次 items。每步必须改变画面，计算中的未知值写"?"。'
    '若每帧均由两个来源格计算出当前格的数字，可在顶层写 operation="add"或"sub"或"mul"同步显示算式，数值须全部正确。'
    '需要学生练习时可在解释后用 kind="quiz" 做一道自测，title 为题干，options 为2到5个短选项，answer 为正确选项零基下标，explain 解释原因。不要每次都出题。'
    '单纯数值比较可用 kind="bars"，字段为 title、labels、items(与 labels 等长的非负数数组)、可选 unit。'
    '字段名使用英文双引号，面向学生的文字使用提问语言，不添加动作或链接。';

bool hasGugaUiDecisionMarker(String text) =>
    text.trimRight().split('\n').last.trim() == gugaUiDecisionMarker;

String stripGugaUiDecisionMarker(String text, {bool streaming = false}) {
  final clean = text.replaceAll(gugaUiDecisionMarker, '').trimRight();
  // 流中隐藏逐字到达的前缀。中断保存时只剥离可辨认的协议残片，保留普通方括号。
  final index = clean.lastIndexOf('[');
  if (index < 0) return clean;
  final start = index > 0 && clean[index - 1] == '[' ? index - 1 : index;
  final tail = clean.substring(start);
  if ((streaming || tail.startsWith('[[GUGA_')) &&
      gugaUiDecisionMarker.startsWith(tail)) {
    return clean.substring(0, start).trimRight();
  }
  return clean;
}

/// 按接口配置选择生成式 UI 能力模式，不按模型名称永久写死能力等级。
enum GugaUiMode {
  auto('自动'),
  basic('基础'),
  full('完整');

  const GugaUiMode(this.label);
  final String label;

  static GugaUiMode parse(String? raw) => switch (raw) {
    'basic' => GugaUiMode.basic,
    'full' => GugaUiMode.full,
    _ => GugaUiMode.auto,
  };
}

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

class GugaUiPromptBuilder {
  static const brief =
      r'普通聊天、简短事实和简单定义优先自然语言。只在画面能明确提高理解时使用下述格式。数学公式用 \( ... \) 或 \[ ... \]。'
      '$_inlineFigures';

  /// 仅决定是否可以省略课表工具和记忆写入提示，不决定答案的例子或插图。
  static bool explanationOnly(
    String text, {
    required bool followingExplanation,
  }) {
    if (text.isEmpty ||
        declined(text) ||
        RegExp(
          r'记住|记忆|忘掉|偏好|课程表|课表|调课|上课|课时|考试|复习计划|我的安排|附件|引入工具|查一下|保存到|网页|html|guga-|作息|导入|日程|提醒|我喜欢|我的名字|我叫|我是|请记录|remember|schedule|remind',
          caseSensitive: false,
        ).hasMatch(text) ||
        RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text)) {
      return false;
    }
    if (followingExplanation &&
        RegExp(
          r'不太懂|不明白|没太懂|没懂|没明白|看不懂|听不懂|没听懂|没看懂|再说|再讲|再举|继续讲|换个|换成|改成|那如果|那要是|通俗|简单点|怎么来的|这一步|上一步|具体一点|举例|why|another example',
          caseSensitive: false,
        ).hasMatch(text)) {
      return true;
    }
    return (isTeachingTask(text) || interactive(text)) &&
      !RegExp(r'帮我写|安排|规划器|制定|课程|教室|任务清单|安排表|我今天|我的|文件|翻译|润色|帮我做').hasMatch(text);
  }

  static bool explicitlyVisual(String text) =>
      !declined(text) &&
      RegExp(_explicitVisual, caseSensitive: false).hasMatch(text);

  /// 自由选择示例与表达，避免真实对话收到与用户条件冲突的完整演示数据。
  static String forReply(
    String text, {
    required bool explaining,
    GugaUiMode mode = GugaUiMode.auto,
    bool compact = false,
  }) {
    if (declined(text)) return '用户要求只用文字、公式或代码回答。不要生成图解或组件。$math';
    final detailed = RegExp(
      r'矩阵|网格|二维|二叉树|图遍历|广度优先|深度优先|\b(?:bfs|dfs)\b|几何|勾股|三角形|函数|曲线|抛物线|导数|参数|滑块|可调|坐标|柱状图|折线图|占比|饼图|圆形|图像|时间线|规划器|计算器|模拟器|guga-ui|编程|高亮|geometry|quadratic|plot|calculator|graph|slider',
      caseSensitive: false,
    ).hasMatch(text);
    if (explaining && !detailed) {
      return [
        gugaUiAutoDecisionPrompt,
        '你自行设计最能解释问题的例子。优先采用用户提供的数据，明确区分自选的教学示例。'
            '解释有多步变化的过程时，通常在第一次比较、推导或演算处选合适的控件让学生能逐步尝试。'
            '用前文建立的问题引入图，图后解释关键一步、规律或限制，避免逐帧照读。没有必要演示时正常回答。'
            '如用户追问不懂，针对卡住的地方重新解释，不照搬上次的例子或强行出图。'
            '输出前核对每步数值、下标和结论。不能可靠演示时直接用文字。',
        _inlineFigures,
        math,
      ].join('\n');
    }
    if (!detailed && !interactive(text) && !isVisualTask(text)) {
      return '$gugaUiAutoDecisionPrompt\n$brief';
    }
    final basic = usesBasic(mode, compact: compact);
    return [
      gugaUiAutoDecisionPrompt,
      guidance,
      math,
      basic ? gugaBasicVisualStandard : gugaVisualStandard,
      basic ? basicRules : rules,
      '只输出与本轮任务直接相关的节点，示例数据由你根据用户的问题选择并核对。先用正文引出要观察的变化或关系，围栏结束后继续讲清理由。'
          '若只需逐帧演示一维序列或数值比较，允许用下列简写替代整段 JSONL，二选一。',
      _inlineFigures,
    ].join('\n');
  }

  static const _diagramIntent =
      r'函数图像|函数的图像|几何图|图表|可视化|画(?:个|出|一张)?图|visuali[sz]e';
  static const _explicitVisual =
      '$_diagramIntent|'
      r'交互(?!设计|逻辑|体验)|时间线|周课表|课表图|考试分布|考试日程|拖动|滑块|模拟器|计算器|规划器|可调|对比表|guga-ui|做.{0,6}交互|interactive demo';
  static const _educationIntent =
      r'讲(?:讲|解)|教(?:我|下|一下|一遍)|解释|讲清|原理|为什么|为何|'
      r'如何(?=理解|运作|运行|工作|推导|证明|变化|形成|构造)|'
      r'怎么(?=理解|运作|运行|工作|推导|证明|变化|形成|回事|推演|解|做|算)|'
      r'逐步|按步骤|每一步|推导|证明|机制|结构|流程|过程|'
      r'分析|比较|对比|区别|差异|关系|趋势|分布|变化|直观|入门|看不懂|'
      r'什么是|什么叫|是什么|介绍|概述|说明|概念|用法|举例|示例|演算|推演|思路|'
      r'explain|teach me|why\b|what (?:is|are|does)\b|how (?:does|do|is|are|can|to)\b|'
      r'step[- ]by[- ]step|walk(?: me)? through|derive|prove|mechanism|'
      r'process|compare|difference|relationship|trend|distribution|'
      r'overview|describe|demonstrate|tell me about';
  static const _nonUiIntent =
      r'交互设计|交互逻辑|交互体验|报错|调试|修复|改错|翻译|润色|考试时间|几点上课|什么教室|心情|不想学|好累|好烦|背单词打卡|聊天|陪我|笑话|怎么预约|如何预约|怎么查询|如何查询|怎么登录|如何登录';
  static const _stepwiseIntent =
      r'背包|动态规划|算法|反推|逐步|按步骤|每一步|步骤演示|过程演示|形成过程|推导|证明|递归|排序|查找|搜索|流程|step[- ]by[- ]step|walk(?: me)? through|algorithm|binary search';
  static const _interactiveIntent =
      r'交互|互动|可调|拖动|滑块|参数.{0,8}(?:变化|影响|调整|改变)|(?:变化|影响|调整|改变).{0,8}参数|模拟器|计算器|规划器|what[- ]if|adjustable|interactive|slider|simulator|calculator|planner';
  static const _visualAnswerSignal =
      r'guga[-_]ui|mermaid|vega|flowchart|sequenceDiagram|graph TD|'
      r'^\s*\|[^\n]+\|\s*\n\s*\|?\s*[-:| ]{3,}\s*\|?|'
      r'(?:(?:^|\n)\s*(?:[-*•]|\d{1,2}[.)、])\s+[^\n]{5,}){2,}|'
      r'(?:第.{0,3}(?:步|阶段)|首先|其次|最后).{0,35}(?:然后|接着|因此|结果|接下来)|'
      r'第一(?:步|种|项)|第二(?:步|种|项)|接着|随后|最后|相较|相比|差异|阶段|'
      r'由.{1,18}(?:组成|构成|决定)|(?:变化|影响|关系).{0,16}(?:因此|所以|可以看出)|'
      r'(?:分为|包括|包含|依次|分别是|循环经过|转化为|流向).{1,24}(?:阶段|步骤|状态|部分|条件|结果)';
  static bool declined(String text) => RegExp(
    r'(?:不要|不用|无需|别|禁止|不需要|不想要|不必)(?:再|给我|做|使用|生成|展示|提供|用|画|任何|添加|显示|输出|的|来|\s)*(?:图|表格|可视化|交互|演示|动画|卡片|组件|UI)|(?:纯|仅|只)(?:要|需|用|给我|给|返回|提供|输出|看|写)?\s*(?:纯|python|java|c\+\+|js|dart)?\s*(?:文字|文本|代码|答案|公式|结论)|text only|code only|no (?:visuals?|charts?|diagrams?|interactive)|without (?:a |any )?(?:visuals?|charts?|diagrams?|interactive)',
    caseSensitive: false,
  ).hasMatch(text);

  static bool interactive(String text) {
    if (declined(text)) return false;
    if (RegExp(_explicitVisual, caseSensitive: false).hasMatch(text)) {
      return true;
    }
    if (RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text)) {
      return false;
    }
    final topic = RegExp(
      r'动态规划|爬楼梯|走楼梯|背包问题|递推|递归|二分查找|二维状态表|矩阵|网格路径|二叉树|图遍历|广度优先|深度优先|\b(?:bfs|dfs)\b|排序算法|快速排序|冒泡排序|归并排序|最短路径|斐波那契|二次函数|抛物线|一次函数|指数函数|一元二次方程|勾股定理|导数|概率分布|复利|等比数列|等差数列|欧几里得算法|最大公约数|辗转相除|二分法|quadratic|compound interest|pythagorean|euclidean algorithm|dynamic programming|climbing stairs|binary search|knapsack',
      caseSensitive: false,
    );
    return (topic.hasMatch(text) &&
            (RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
                RegExp(
                  r'你?知道|你?了解|是什么|什么意思|怎么做|如何做|几种走法|多少种走法',
                ).hasMatch(text) ||
                topic.stringMatch(text) == text.trim())) ||
        RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
        RegExp(
          r'(?:制定|安排|分配|规划|做|设计|拟).{0,16}(?:复习计划|学习计划|复习时间|学习时间)|(?:算|估|反推).{0,12}(?:绩点|期末.{0,4}分|加权平均)|(?:分析|比较|对比).{0,18}(?:数据|趋势|占比|分布).{0,20}\d',
        ).hasMatch(text);
  }

  /// 用户需要观察参数变化或操作多步过程时，结果必须包含真实联动控件。
  static bool requiresInteractivity(String text) =>
      RegExp(_interactiveIntent, caseSensitive: false).hasMatch(text) &&
      !declined(text);

  /// 检查纯文字回答是否已经展示步骤、关系、结构或多维数据。
  static bool isVisualAnswer(String text) => RegExp(
    _visualAnswerSignal,
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(text);

  static bool usesBasic(GugaUiMode mode, {bool compact = false}) =>
      mode == GugaUiMode.basic || (mode == GugaUiMode.auto && compact);

  static Set<String> allowedOutputTypes(
    GugaUiMode mode, {
    bool compact = false,
  }) => usesBasic(mode, compact: compact) ? gugaUiBasicTypes : gugaUiKnownTypes;

  static bool supportsVisualIntent(
    String task,
    GugaUiMode mode, {
    bool compact = false,
  }) {
    final allowed = allowedOutputTypes(mode, compact: compact);
    final needed = requiresInteractivity(task)
        ? const {'slider', 'stepper', 'segmented', 'select', 'checkbox'}
        : const {
            'cells',
            'matrix',
            'graph',
            'function_plot',
            'geometry',
            'diagram',
            'table',
            'bar_chart',
            'line_chart',
            'donut_chart',
            'timeline',
            'week_grid',
          };
    return allowed.any(needed.contains);
  }

  /// 低成本本地意图门控后，让模型为未覆盖的知识主题自行判断是否值得补图。
  static bool shouldSupplement(
    String task,
    String answer, {
    bool candidate = false,
  }) {
    if ((!interactive(task) && !candidate) ||
        declined(task) ||
        RegExp(_nonUiIntent, caseSensitive: false).hasMatch(task) ||
        answer.trim().isEmpty ||
        RegExp(
          r'guga[-_]ui|(?:请|需要|必须)(?:先)?(?:提供|补充|给出).{0,18}(?:数据|参数|条件)|'
          r'信息不足|无法(?:判断|确定|回答|计算)|数据(?:不足|缺失)|'
          r'cannot determine|insufficient (?:data|information)',
          caseSensitive: false,
        ).hasMatch(answer)) {
      return false;
    }
    return candidate ||
        RegExp(_explicitVisual, caseSensitive: false).hasMatch(task) ||
        requiresStepper(task) ||
        isComplexTask(task) ||
        isVisualAnswer(answer) ||
        (answer.runes.length >= 180 &&
            RegExp(
              r'因为|由于|因此|所以|取决于|随着|导致|相比|相较|分别|组成|构成|'
              r'机制|过程|阶段|结构|状态|流向|变化|关系|对比|差异|'
              r'because|therefore|depends on|whereas|compared with|stages?|process|workflow',
              caseSensitive: false,
            ).hasMatch(answer));
  }

  static const guidance =
      '根据任务自主选择纯文字、公式、表格、图示或交互组件，不要因为收到协议就强行出卡片。解释过程、比较结构、展示关系或分析数据时，只有图示确实比文字更清晰才生成 guga-ui。静态说明不添加虚假控件；仅参数探索、计算器、规划器或多步演示需要能改变可见结果的控件。尊重用户要求纯文字或代码。卡片标题描述稳定概念，动态读数共享同一状态，坐标、单位和数据来源明确。小规模算例须逐步核算，禁止伪造数据；缺少必要数据时先询问。';
  static const math = r'数学公式行内用 \( ... \)，独立公式用 \[ ... \]，代码用带语言名的围栏。';
  static bool isComplexTask(String text) =>
      RegExp(_stepwiseIntent, caseSensitive: false).hasMatch(text);

  static bool requiresStepper(String text) => RegExp(
    r'背包|动态规划|二分(?:法|查找|搜索)|排序(?:算法|过程|步骤|演示)|(?:讲讲|讲解|演示|冒泡|快速|归并|插入|选择|堆|希尔|桶|基数)排序|最短路|图遍历|树遍历|遍历(?:图|树|二叉树)|广度优先|深度优先|递归|递推|爬楼梯|走楼梯|选数不相邻|斐波那契|辗转相除|欧几里得算法|按步骤|逐步|每一步|步骤演示|过程演示|算法(?:过程|演示|步骤)|step[- ]by[- ]step|walk(?: me)? through|binary search|knapsack|dynamic programming|climbing stairs|recursion|tree traversal|sorting algorithm|\b(?:dfs|bfs|dijkstra)\b',
    caseSensitive: false,
  ).hasMatch(text);

  static bool isVisualTask(String text) =>
      !declined(text) &&
      !RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text) &&
      (RegExp(_explicitVisual, caseSensitive: false).hasMatch(text) ||
          RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
          isComplexTask(text) ||
          requiresStepper(text));

  /// 仅讲解、逐步演示或明确要求图示时检查教学质量。
  /// 普通计算器和规划器可以只用联动读数展示结果。
  static bool isTeachingTask(String text) =>
      !declined(text) &&
      !RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text) &&
      (requiresStepper(text) ||
          RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
          RegExp(_diagramIntent, caseSensitive: false).hasMatch(text));

  static bool isStaticVisualTask(String text) =>
      isVisualTask(text) &&
      !requiresStepper(text) &&
      !requiresInteractivity(text);

  static String example(String text) {
    if (RegExp(
      r'二维动态规划|二维状态表|网格路径|不同路径|矩阵|2d dp',
      caseSensitive: false,
    ).hasMatch(text)) {
      return gugaUiExampleMatrix;
    }
    if (RegExp(
      r'二叉树|图遍历|广度优先|深度优先|最短路|图的遍历|遍历图|\b(?:bfs|dfs|dijkstra)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return gugaUiExampleGraph;
    }
    if (RegExp('爬楼梯|走楼梯|台阶|斐波那契|递推').hasMatch(text)) {
      return gugaUiExampleStairs;
    }
    if (RegExp('勾股|几何|三角形|圆的|相似').hasMatch(text)) {
      return gugaUiExamplePythagoras;
    }
    if (RegExp('二次函数|抛物线|函数图像|函数的图像|一次函数|指数函数').hasMatch(text)) {
      return RegExp(r'判别式|三个系数|bx|一次项').hasMatch(text)
          ? gugaUiExampleGeneralQuadratic
          : gugaUiExampleQuadratic;
    }
    if (RegExp(
      '二分|查找|搜索区间|binary search',
      caseSensitive: false,
    ).hasMatch(text)) {
      return RegExp(
            r'(?:找|目标(?:值)?|target)\s*(?:为|是|=|:|：)?\s*12(?!\d)|未找到|空区间|未命中',
            caseSensitive: false,
          ).hasMatch(text)
          ? gugaUiExampleBinarySearchMiss
          : gugaUiExampleBinarySearch;
    }
    if (RegExp('不相邻|打家劫舍|选数|动态规划').hasMatch(text)) {
      return gugaUiExampleNoAdjacent;
    }
    if (RegExp('时间线|周课表|课表图|考试分布|考试日程').hasMatch(text)) {
      return gugaUiExampleSchedule;
    }
    if (RegExp('绩点|GPA', caseSensitive: false).hasMatch(text)) {
      return gugaUiExampleGpa;
    }
    if (RegExp('优先级|备考顺序').hasMatch(text)) return gugaUiExampleExamPriority;
    if (RegExp('空闲|空档').hasMatch(text)) return gugaUiExampleFreeTimeFilter;
    if (RegExp('比较|对比').hasMatch(text)) return gugaUiExamplePlanComparison;
    if (RegExp('进度|完成率').hasMatch(text)) return gugaUiExampleTaskProgress;
    if (RegExp('复习|学习计划').hasMatch(text)) return gugaUiExampleStudyPlanner;
    // 陌生主题不套用“数值乘二”之类无关样例，减少内容锚定。
    return '';
  }

  static String build(
    String text, {
    bool compact = false,
    GugaUiMode mode = GugaUiMode.auto,
    bool allowAutomaticCandidate = false,
    bool allowExplicitTextOnly = false,
  }) {
    if (declined(text) && !allowExplicitTextOnly) {
      return '遵循用户的输出限制，不生成任何交互组件。$math';
    }
    if (!interactive(text) && !allowAutomaticCandidate && !isVisualTask(text)) {
      return brief;
    }
    if (usesBasic(mode, compact: compact)) {
      final complexityHint = isComplexTask(text)
          ? '当前为基础交互模式：若涉及多步复杂算法，请优先用清晰文字，若用卡片演示过程则必须提供 stepper，避免编写深层嵌套表达式。'
          : '当前为基础交互模式：优先使用卡片、指标、表格、单步滑块或固定量程柱状图。';
      return [
        basicRules,
        guidance,
        gugaBasicVisualStandard,
        math,
        complexityHint,
        '以下仅示范结构，严禁照搬示例中的变量名、标签或公式，请严格按用户要求设计。',
        wrap(minimal),
      ].join('\n');
    }
    final sample = (compact && mode != GugaUiMode.full)
        ? minimal
        : example(text);
    return [
      rules,
      guidance,
      gugaVisualStandard,
      math,
      if (sample.isNotEmpty) ...[
        '以下仅示范 JSONL 结构，严禁照搬示例中的变量名（如 gradeA/creditsA）、标题或公式，必须严格遵循用户指定的变量名、取值范围与计算公式。',
        wrap(sample),
      ] else
        '当前任务没有专用示例。只使用与你确实理解的题意相符的组件和公式，不编造数值、变量、业务数据或用户偏好；无法可靠表示时直接用文字回答。',
    ].join('\n');
  }

  static String wrap(String doc) => '```guga-ui\n${doc.trim()}\n```';
  static String get basicRules => _rulesFor(gugaUiBasicTypes, basic: true);
  static String get rules => _rulesFor(gugaSchemas.keys);
  // 基础模式保留旧版 v1 能力，解析器仍支持回放完整协议。
  static String _describe(String type, bool basic) {
    final schema = gugaSchemas[type]!;
    if (basic && type == 'metric') {
      return GugaSchema({...schema.fields}..remove('color')).describe(type);
    }
    if (basic && type == 'code') {
      return GugaSchema({
        ...schema.fields,
        'highlight': '?[int]',
      }).describe(type);
    }
    return schema.describe(type);
  }

  static String _rulesFor(Iterable<String> types, {bool basic = false}) => [
    '每张图独占一个 ```guga-ui 围栏，绝非函数。内为严格 JSONL，每条记录一行，无注释。先 start(version=1,root,state,computed)，再 node(id,type,props)，最后 {"kind":"end"}。id 英文字母开头，仅英文数字下划线，唯一，所有节点从 root 可达。仅 +children 容器在 props 外列子节点 ID，叶子严禁 children。card/column/row 的 props 必须是 {}，标题另用 text。',
    '状态示例 {"x":{"type":"number","initial":2,"min":1,"max":8,"step":1},"mode":{"type":"string","initial":"a","options":["a","b"]},"rest":{"type":"boolean","initial":true}}。bind 是状态名字符串。computed 为名称到 expr 的映射。expr 仅标量、{"ref":"x"} 或 {"op":"mul","args":[{"ref":"x"},2]}。操作 ${allowedGugaOps.join(",")}，if/clamp 三参，round/not/abs/floor/ceil/sqrt 一参，sqrt 非负，pow 为实数幂，mod 为非负余数且除数非零，sum/min/max 多参，at 按零基整数索引选择后续值（最多31项），例如 {"op":"at","args":[{"ref":"i"},4,6,9]} 在 i=0..2 时依次返回4、6、9，其余二参。禁用 JS 和公式字符串。',
    'props 仅允许如下字段，? 表示选填。series=[{"label":"时间","value":{"ref":"x"},"color":"blue"}]，color 仅 ${gugaUiAllowedColors.join(",")}。',
    for (final k in types) _describe(k, basic),
    '动作 action.type 仅 ${gugaUiAllowedActions.join(",")}。copy 需 fields，set_state 需 bind,value，send_prompt 需 template，open_schedule 可给 date，open_exam 可给 examId，计划需 plan={"title":"复习","days":7,"tasks":[{"subject":"高数","title":"练习","minutes":45}]}。',
    if (basic) basicTeachingRules else teachingRules,
    '选择可改变结果的控件，首屏突出关键指标，单位一致，避免小屏横向堆叠。时长变化用 scale=fixed 且 max 为覆盖所有可达值的正数，比较比例用 relative 不带 max。实际教务数据必须先查询。最多128节点、64变量、深度24。',
  ].join('\n');
  static const _bindings =
      'stepper 绑定整数 number 状态，步数 2–64，自带上一步/下一步/播放。math 的 tex 用 <<name>> 或 <<name:blue>> 引用 vars 中的表达式，带颜色的只能用 blue,teal,purple,orange,green,red，tex 内反斜杠在 JSON 里写成 \\\\。code 的 lang 如 python，source 用 \\n 换行，';
  static const _graphics =
      'matrix.values 为 1–12 行、1–12 列等宽表达式数组，行列标签数量与维度一致，marks 最多16个，行列下标从0开始，state 为 current/result/error。graph 最多32个顶点，id 唯一，label 简短，x,y 为 0..1 坐标（左上为原点），顶点留足间距，state 用 cells 的状态表达式；edges 最多64条，from/to 引用顶点 id，directed=true 表示有向边，label 可写权重。function_plot 的 fns[].y 用 {"ref":"x"} 表示自变量（会覆盖同名状态），x 范围跨度≤200，y 范围建议显式给出以免拖动时跳动；points 的 y 不给时落在第一条曲线上，coords=true 显示坐标，pin=true 在图上标字，hollow=true 画空心点，暂时不该出现的点把 x 设到范围外；guides 为 {"x":表达式} 或 {"y":表达式} 的虚线。';
  static const basicTeachingRules =
      'cells 的 items/states/captions 等长（最多16格），states 每项为表达式，结果只能是 done,srcA,srcB,cur,pick,skip,pend 之一：srcA 蓝色=来源或左边界，srcB 紫色=第二来源或右边界，cur/pick 绿色=结果或选中，skip 淡出=已排除，pend 浅灰=尚未计算，items 为 "?" 时按 pend 画；arcs 的 from/to 是格子下标表达式；marks=[{"at":下标,"label":"L","color":"blue","top":false}]（颜色与对应格子一致）在格子下方（top=true 在上方）标指针，label 最多8字，at 必须是 0 到格数减一的整数；range={"from":L,"to":R} 用虚线框圈出当前区间，from>to 时不画。'
      '$_bindings'
      'highlight 只允许从 1 起的整数行号，最多 8 项。过程演示使用 stepper，参数探索使用 slider。'
      '$_graphics';
  static const teachingRules =
      'cells 的 items/states/captions 等长（最多16格），states 每项为表达式，结果只能是 done,srcA,srcB,mid,cur,pick,skip,pend 之一：srcA 蓝色=来源或左边界，srcB 紫色=第二来源或右边界，mid 橙色=当前焦点（如中点），cur/pick 绿色=结果或选中，skip 淡出=已排除，pend 浅灰=尚未计算，items 为 "?" 时按 pend 画；arcs 的 from/to 是格子下标表达式；marks=[{"at":下标,"label":"L","color":"blue","top":false}]（颜色与对应格子一致）在格子下方（top=true 在上方）标指针，label 最多8字，at = -1 表示隐藏指针，其他值必须是 0 到格数减一的整数；range={"from":L,"to":R} 用虚线框圈出当前区间，from>to 时不画。'
      '$_bindings'
      'highlight 为最多 8 个从 1 起的行号表达式，旧整数也支持。过程演示须有 stepper，代码高亮随步骤变化，如 i=0..2 用 [{"op":"at","args":[{"ref":"i"},2,4,5]}]。参数探索用 slider。'
      '$_graphics'
      'diagram 的 kind 目前只能是 stairs，count 为 1–12，values 需 count+1 项，arrows 的 from/to 为台阶下标 0..count。timeline 与 week_grid 的日期、时间、教室都由本机课表计算，只可给 from/to/examIds/date，不要自己写日期、星期或教室。geometry 用数学坐标（y 向上），points={"A":[x,y]}，shapes 的 kind 取 segment/polygon/circle/angle/right/square：circle 的 of=[圆心,圆上一点]，angle 与 right 的 of=[点,顶点,点]，square 以 of=[P,Q] 为边向 P→Q 的左侧作正方形（按顺时针给三角形的边即朝外）；label 与 labels.text 可写 <<状态或计算变量>>。week_grid 的 changes 为调课预览，每项与课表修改 JSON 的 courses 行一致（op=move 带 name,date,start_section,to_date,to_start_section 等，或 op=cancel），只预览不会修改课表。';
  static const minimal = '''
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"y":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"box","type":"card","props":{},"children":["s","m","b"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"数量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"结果","value":{"ref":"y"}}}
{"kind":"node","id":"b","type":"bar_chart","props":{"scale":"fixed","max":16,"series":[{"label":"结果","value":{"ref":"y"},"color":"blue"}]}}
{"kind":"end"}
''';
}

const String gugaUiExampleStudyPlanner = '''
{"kind":"start","version":1,"root":"root","state":{"days":{"type":"number","initial":7,"min":1,"max":30,"step":1},"hours":{"type":"number","initial":3.5,"min":0.5,"max":8,"step":0.5},"strategy":{"type":"string","initial":"balanced","options":["balanced","major","english"]},"rest":{"type":"boolean","initial":true}},"computed":{"total":{"op":"mul","args":[{"ref":"days"},{"ref":"hours"}]},"effective":{"op":"mul","args":[{"ref":"total"},{"op":"if","args":[{"ref":"rest"},0.9,1]}]},"majorShare":{"op":"if","args":[{"op":"eq","args":[{"ref":"strategy"},"major"]},0.65,{"op":"if","args":[{"op":"eq","args":[{"ref":"strategy"},"english"]},0.3,0.45]}]},"englishShare":{"op":"if","args":[{"op":"eq","args":[{"ref":"strategy"},"english"]},0.55,{"op":"if","args":[{"op":"eq","args":[{"ref":"strategy"},"major"]},0.2,0.35]}]},"otherShare":{"op":"sub","args":[1,{"op":"add","args":[{"ref":"majorShare"},{"ref":"englishShare"}]}]},"majorHours":{"op":"mul","args":[{"ref":"effective"},{"ref":"majorShare"}]},"englishHours":{"op":"mul","args":[{"ref":"effective"},{"ref":"englishShare"}]},"otherHours":{"op":"mul","args":[{"ref":"effective"},{"ref":"otherShare"}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["heading","metrics","d1","period","daily","strategy","rest","d2","distribution","ring","copy","foot"]}
{"kind":"node","id":"heading","type":"text","props":{"value":"个性化复习规划器","style":"heading","subtitle":"Guga UI Engine · 交互原型"}}
{"kind":"node","id":"metrics","type":"grid","props":{"columns":2},"children":["total","effective"]}
{"kind":"node","id":"total","type":"metric","props":{"label":"累计规划时间","value":{"ref":"total"},"digits":1,"unit":"h","accent":true}}
{"kind":"node","id":"effective","type":"metric","props":{"label":"有效学习时间","value":{"ref":"effective"},"digits":1,"unit":"h"}}
{"kind":"node","id":"d1","type":"divider","props":{}}
{"kind":"node","id":"period","type":"slider","props":{"label":"计划周期","bind":"days","unit":"天"}}
{"kind":"node","id":"daily","type":"slider","props":{"label":"每日学习时间","bind":"hours","unit":"小时"}}
{"kind":"node","id":"strategy","type":"segmented","props":{"label":"复习策略","bind":"strategy","options":[{"value":"balanced","label":"均衡"},{"value":"major","label":"专业课优先"},{"value":"english","label":"英语优先"}]}}
{"kind":"node","id":"rest","type":"checkbox","props":{"label":"预留 10% 的休息时间","bind":"rest"}}
{"kind":"node","id":"d2","type":"divider","props":{}}
{"kind":"node","id":"distribution","type":"text","props":{"value":"学习时长分配","style":"section"}}
{"kind":"node","id":"ring","type":"donut_chart","props":{"center":{"ref":"effective"},"centerLabel":"有效小时","digits":1,"unit":"h","series":[{"label":"专业课","value":{"ref":"majorHours"},"color":"blue"},{"label":"英语","value":{"ref":"englishHours"},"color":"teal"},{"label":"其他任务","value":{"ref":"otherHours"},"color":"purple"}]}}
{"kind":"node","id":"copy","type":"button","props":{"label":"复制当前规划参数","action":{"type":"copy","fields":["days","hours","strategy","rest","total","effective","majorHours","englishHours","otherHours"]}}}
{"kind":"node","id":"foot","type":"text","props":{"value":"拖动滑块或切换策略时，指标和图表立即重新计算，不需要重新请求模型。","style":"caption"}}
{"kind":"end"}
''';

const String gugaUiExampleGpa = '''
{"kind":"start","version":1,"root":"root","state":{"creditsA":{"type":"number","initial":3,"min":1,"max":6,"step":1},"gradeA":{"type":"number","initial":3.5,"min":0,"max":4,"step":0.1},"creditsB":{"type":"number","initial":2,"min":1,"max":6,"step":1},"gradeB":{"type":"number","initial":3,"min":0,"max":4,"step":0.1}},"computed":{"gpa":{"op":"div","args":[{"op":"add","args":[{"op":"mul","args":[{"ref":"creditsA"},{"ref":"gradeA"}]},{"op":"mul","args":[{"ref":"creditsB"},{"ref":"gradeB"}]}]},{"op":"add","args":[{"ref":"creditsA"},{"ref":"creditsB"}]}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["title","gpa","d","a","b","c","e","note","copy"]}
{"kind":"node","id":"title","type":"text","props":{"value":"绩点模拟器","style":"heading","subtitle":"同一组件协议 · 两门课程示例"}}
{"kind":"node","id":"gpa","type":"metric","props":{"label":"加权平均绩点","value":{"ref":"gpa"},"digits":2,"accent":true}}
{"kind":"node","id":"d","type":"divider","props":{}}
{"kind":"node","id":"a","type":"slider","props":{"label":"课程 A 学分","bind":"creditsA","unit":"学分"}}
{"kind":"node","id":"b","type":"slider","props":{"label":"课程 A 绩点","bind":"gradeA"}}
{"kind":"node","id":"c","type":"slider","props":{"label":"课程 B 学分","bind":"creditsB","unit":"学分"}}
{"kind":"node","id":"e","type":"slider","props":{"label":"课程 B 绩点","bind":"gradeB"}}
{"kind":"node","id":"note","type":"text","props":{"value":"仅演示 4.0 制加权公式：Σ(学分×绩点)/Σ学分；不代表学校官方绩点规则。","style":"caption"}}
{"kind":"node","id":"copy","type":"button","props":{"label":"复制模拟结果","action":{"type":"copy","fields":["creditsA","gradeA","creditsB","gradeB","gpa"]}}}
{"kind":"end"}
''';

const String gugaUiExampleExamPriority = '''
{"kind":"start","version":1,"root":"root","state":{"mathDifficulty":{"type":"number","initial":4,"min":1,"max":5,"step":1},"englishDifficulty":{"type":"number","initial":3,"min":1,"max":5,"step":1},"csDifficulty":{"type":"number","initial":5,"min":1,"max":5,"step":1},"totalBudget":{"type":"number","initial":20,"min":5,"max":60,"step":1}},"computed":{"weightSum":{"op":"sum","args":[{"ref":"mathDifficulty"},{"ref":"englishDifficulty"},{"ref":"csDifficulty"}]},"mathHours":{"op":"mul","args":[{"ref":"totalBudget"},{"op":"div","args":[{"ref":"mathDifficulty"},{"ref":"weightSum"}]}]},"englishHours":{"op":"mul","args":[{"ref":"totalBudget"},{"op":"div","args":[{"ref":"englishDifficulty"},{"ref":"weightSum"}]}]},"csHours":{"op":"mul","args":[{"ref":"totalBudget"},{"op":"div","args":[{"ref":"csDifficulty"},{"ref":"weightSum"}]}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","b","s1","s2","s3","bars","save"]}
{"kind":"node","id":"h","type":"text","props":{"value":"考试复习优先级规划器","style":"heading","subtitle":"按各科难度权重自动分配小时"}}
{"kind":"node","id":"b","type":"slider","props":{"label":"总复习时长预算","bind":"totalBudget","unit":"小时"}}
{"kind":"node","id":"s1","type":"slider","props":{"label":"高等数学难度权重","bind":"mathDifficulty","unit":"分"}}
{"kind":"node","id":"s2","type":"slider","props":{"label":"大学英语难度权重","bind":"englishDifficulty","unit":"分"}}
{"kind":"node","id":"s3","type":"slider","props":{"label":"数据结构难度权重","bind":"csDifficulty","unit":"分"}}
{"kind":"node","id":"bars","type":"bar_chart","props":{"title":"建议分配时长","unit":"h","digits":1,"series":[{"label":"高等数学","value":{"ref":"mathHours"},"color":"blue"},{"label":"大学英语","value":{"ref":"englishHours"},"color":"teal"},{"label":"数据结构","value":{"ref":"csHours"},"color":"purple"}]}}
{"kind":"node","id":"save","type":"button","props":{"label":"保存到复习计划","action":{"type":"save_plan","plan":{"title":"期末优先级复习计划","days":7,"tasks":[{"subject":"高等数学","title":"专题复习","minutes":{"op":"round","args":[{"op":"mul","args":[{"ref":"mathHours"},60]}]}},{"subject":"大学英语","title":"专题复习","minutes":{"op":"round","args":[{"op":"mul","args":[{"ref":"englishHours"},60]}]}},{"subject":"数据结构","title":"专题复习","minutes":{"op":"round","args":[{"op":"mul","args":[{"ref":"csHours"},60]}]}}]}}}}
{"kind":"end"}
''';

const String gugaUiExampleFreeTimeFilter = '''
{"kind":"start","version":1,"root":"root","state":{"minMinutes":{"type":"number","initial":90,"min":30,"max":240,"step":30},"period":{"type":"string","initial":"all","options":["all","afternoon","evening"]},"avoidEarly":{"type":"boolean","initial":true}},"computed":{"matchedSlots":{"op":"if","args":[{"op":"eq","args":[{"ref":"period"},"all"]},{"op":"if","args":[{"op":"lte","args":[{"ref":"minMinutes"},90]},6,3]},{"op":"if","args":[{"op":"lte","args":[{"ref":"minMinutes"},120]},3,1]}]},"usableHours":{"op":"mul","args":[{"ref":"matchedSlots"},{"op":"div","args":[{"ref":"minMinutes"},60]}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","g","sl","seg","ck","note","open"]}
{"kind":"node","id":"h","type":"text","props":{"value":"空闲时间筛选器","style":"heading","subtitle":"按连续时长与偏好时段筛选自习空档"}}
{"kind":"node","id":"g","type":"grid","props":{"columns":2},"children":["m1","m2"]}
{"kind":"node","id":"m1","type":"metric","props":{"label":"符合条件时段","value":{"ref":"matchedSlots"},"digits":0,"unit":"段","accent":true}}
{"kind":"node","id":"m2","type":"metric","props":{"label":"最低可用总时长","value":{"ref":"usableHours"},"digits":1,"unit":"h"}}
{"kind":"node","id":"sl","type":"slider","props":{"label":"最短连续时长","bind":"minMinutes","unit":"分钟"}}
{"kind":"node","id":"seg","type":"segmented","props":{"label":"偏好时段","bind":"period","options":[{"value":"all","label":"全天"},{"value":"afternoon","label":"下午"},{"value":"evening","label":"晚间"}]}}
{"kind":"node","id":"ck","type":"checkbox","props":{"label":"避开早八前时段","bind":"avoidEarly"}}
{"kind":"node","id":"note","type":"callout","props":{"title":"数据说明","value":"具体空档请以本地 08:00–22:00 课表工具查询结果为准。","tone":"info"}}
{"kind":"node","id":"open","type":"button","props":{"label":"跳转到课表核对","action":{"type":"open_schedule"}}}
{"kind":"end"}
''';

const String gugaUiExamplePlanComparison = '''
{"kind":"start","version":1,"root":"root","state":{"days":{"type":"number","initial":10,"min":3,"max":21,"step":1},"dailyHours":{"type":"number","initial":4,"min":1,"max":8,"step":0.5}},"computed":{"steadyTotal":{"op":"mul","args":[{"ref":"days"},{"op":"mul","args":[{"ref":"dailyHours"},0.85]}]},"sprintTotal":{"op":"mul","args":[{"ref":"days"},{"op":"mul","args":[{"ref":"dailyHours"},1.15]}]},"balancedTotal":{"op":"mul","args":[{"ref":"days"},{"ref":"dailyHours"}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","s1","s2","tbl","btn"]}
{"kind":"node","id":"h","type":"text","props":{"value":"多方案复习对比表","style":"heading","subtitle":"实时比较稳健、均衡与冲刺三种节奏"}}
{"kind":"node","id":"s1","type":"slider","props":{"label":"备考天数","bind":"days","unit":"天"}}
{"kind":"node","id":"s2","type":"slider","props":{"label":"基准每日学习","bind":"dailyHours","unit":"h"}}
{"kind":"node","id":"tbl","type":"table","props":{"caption":"不同节奏总投入对比（小时）","columns":["方案","日均系数","累计小时"],"rows":[["稳健模式","0.85x",{"ref":"steadyTotal"}],["均衡模式","1.00x",{"ref":"balancedTotal"}],["冲刺模式","1.15x",{"ref":"sprintTotal"}]]}}
{"kind":"node","id":"btn","type":"button","props":{"label":"重置基准参数","action":{"type":"reset_state"}}}
{"kind":"end"}
''';

const String gugaUiExampleTaskProgress = '''
{"kind":"start","version":1,"root":"root","state":{"doneMath":{"type":"number","initial":3,"min":0,"max":5,"step":1},"doneEnglish":{"type":"number","initial":2,"min":0,"max":4,"step":1},"doneCs":{"type":"number","initial":4,"min":0,"max":6,"step":1}},"computed":{"totalDone":{"op":"sum","args":[{"ref":"doneMath"},{"ref":"doneEnglish"},{"ref":"doneCs"}]},"completionPct":{"op":"mul","args":[{"op":"div","args":[{"ref":"totalDone"},15]},100]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","m","p1","p2","p3","s1","s2","s3","trend"]}
{"kind":"node","id":"h","type":"text","props":{"value":"学习任务进度面板","style":"heading","subtitle":"动态调整各科完成项并查看整体进度"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"总体完成率","value":{"ref":"completionPct"},"digits":1,"unit":"%","accent":true}}
{"kind":"node","id":"p1","type":"progress","props":{"label":"高数专题","value":{"ref":"doneMath"},"max":5,"unit":"项","color":"blue"}}
{"kind":"node","id":"p2","type":"progress","props":{"label":"英语真题","value":{"ref":"doneEnglish"},"max":4,"unit":"项","color":"teal"}}
{"kind":"node","id":"p3","type":"progress","props":{"label":"数据结构实验","value":{"ref":"doneCs"},"max":6,"unit":"项","color":"purple"}}
{"kind":"node","id":"s1","type":"slider","props":{"label":"已完成高数专题","bind":"doneMath","unit":"项"}}
{"kind":"node","id":"s2","type":"slider","props":{"label":"已完成英语真题","bind":"doneEnglish","unit":"项"}}
{"kind":"node","id":"s3","type":"slider","props":{"label":"已完成数据结构实验","bind":"doneCs","unit":"项"}}
{"kind":"node","id":"trend","type":"line_chart","props":{"title":"各科完成对比","unit":"项","digits":0,"color":"blue","points":[{"label":"高数","value":{"ref":"doneMath"}},{"label":"英语","value":{"ref":"doneEnglish"}},{"label":"数据结构","value":{"ref":"doneCs"}}]}}
{"kind":"end"}
''';

const String gugaUiExampleMatrix = r'''
{"kind":"start","version":1,"root":"root","state":{"c":{"type":"number","initial":1,"min":1,"max":2,"step":1}},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","grid","reason","step"]}
{"kind":"node","id":"h","type":"text","props":{"style":"heading","value":"网格路径计数","subtitle":"从左上角出发，只能向右或向下走。首行和首列各格都只有一种走法。"}}
{"kind":"node","id":"grid","type":"matrix","props":{"values":[[1,1,1],[1,2,{"op":"if","args":[{"op":"eq","args":[{"ref":"c"},2]},3,"?"]}]],"marks":[{"row":1,"column":{"ref":"c"},"state":"current"}]}}
{"kind":"node","id":"reason","type":"text","props":{"value":{"op":"if","args":[{"op":"eq","args":[{"ref":"c"},1]},"中间格从上方或左侧进入，共 1 + 1 = 2 条路径。","右下角从上方或左侧进入，共 1 + 2 = 3 条路径。"]}}}
{"kind":"node","id":"step","type":"stepper","props":{"label":"计算步骤","bind":"c"}}
{"kind":"end"}
''';

const String gugaUiExampleGraph = r'''
{"kind":"start","version":1,"root":"root","state":{"i":{"type":"number","initial":1,"min":1,"max":3,"step":1}},"computed":{"index":{"op":"sub","args":[{"ref":"i"},1]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","tree","reason","step"]}
{"kind":"node","id":"h","type":"text","props":{"style":"heading","value":"广度优先遍历","subtitle":"从根节点 A 出发，按从左到右的顺序入队。"}}
{"kind":"node","id":"tree","type":"graph","props":{"nodes":[{"id":"a","label":"A","x":0.5,"y":0,"state":{"op":"at","args":[{"ref":"index"},"mid","done","done"]}},{"id":"b","label":"B","x":0.2,"y":1,"state":{"op":"at","args":[{"ref":"index"},"pend","mid","done"]}},{"id":"c","label":"C","x":0.8,"y":1,"state":{"op":"at","args":[{"ref":"index"},"pend","pend","mid"]}}],"edges":[{"from":"a","to":"b","directed":true},{"from":"a","to":"c","directed":true}]}}
{"kind":"node","id":"reason","type":"text","props":{"value":{"op":"at","args":[{"ref":"index"},"访问 A，将 B、C 依次加入队尾。","访问队首 B，队列中还剩 C。","访问 C，队列已空。遍历顺序为 A、B、C。"]}}}
{"kind":"node","id":"step","type":"stepper","props":{"label":"访问次序","bind":"i"}}
{"kind":"end"}
''';

const String gugaUiExampleStairs = r'''
{"kind":"start","version":1,"root":"root","state":{"i":{"type":"number","initial":2,"min":2,"max":5,"step":1}},"computed":{"cur":{"op":"at","args":[{"ref":"i"},1,1,2,3,5,8]},"a":{"op":"at","args":[{"op":"sub","args":[{"ref":"i"},1]},1,1,2,3,5,8]},"b":{"op":"at","args":[{"op":"sub","args":[{"ref":"i"},2]},1,1,2,3,5,8]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","stairs","cells","eq","step","code","foot"]}
{"kind":"node","id":"h","type":"text","props":{"value":"爬楼梯：到第 n 级有几种走法","style":"heading","subtitle":"一次走 1 级或 2 级，逐级累加"}}
{"kind":"node","id":"stairs","type":"diagram","props":{"kind":"stairs","count":5,"cur":{"ref":"i"},"values":[{"op":"if","args":[{"op":"lte","args":[0,{"ref":"i"}]},1,"?"]},{"op":"if","args":[{"op":"lte","args":[1,{"ref":"i"}]},1,"?"]},{"op":"if","args":[{"op":"lte","args":[2,{"ref":"i"}]},2,"?"]},{"op":"if","args":[{"op":"lte","args":[3,{"ref":"i"}]},3,"?"]},{"op":"if","args":[{"op":"lte","args":[4,{"ref":"i"}]},5,"?"]},{"op":"if","args":[{"op":"lte","args":[5,{"ref":"i"}]},8,"?"]}],"arrows":[{"from":{"op":"sub","args":[{"ref":"i"},1]},"to":{"ref":"i"},"label":"走一级","color":"blue"},{"from":{"op":"sub","args":[{"ref":"i"},2]},"to":{"ref":"i"},"label":"走两级","color":"purple"}]}}
{"kind":"node","id":"step","type":"stepper","props":{"label":"计算到第","bind":"i","unit":"级"}}
{"kind":"node","id":"cells","type":"cells","props":{"items":[{"op":"if","args":[{"op":"lte","args":[0,{"ref":"i"}]},1,"?"]},{"op":"if","args":[{"op":"lte","args":[1,{"ref":"i"}]},1,"?"]},{"op":"if","args":[{"op":"lte","args":[2,{"ref":"i"}]},2,"?"]},{"op":"if","args":[{"op":"lte","args":[3,{"ref":"i"}]},3,"?"]},{"op":"if","args":[{"op":"lte","args":[4,{"ref":"i"}]},5,"?"]},{"op":"if","args":[{"op":"lte","args":[5,{"ref":"i"}]},8,"?"]}],"states":[{"op":"if","args":[{"op":"gt","args":[0,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[0,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[0,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[0,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[1,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[1,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[1,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[1,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[2,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[2,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[2,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[2,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[3,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[3,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[3,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[3,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[4,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[4,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[4,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[4,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[5,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[5,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[5,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[5,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]}],"arcs":[{"from":{"op":"sub","args":[{"ref":"i"},2]},"to":{"ref":"i"},"color":"blue"},{"from":{"op":"sub","args":[{"ref":"i"},1]},"to":{"ref":"i"},"color":"green"}],"size":"l"}}
{"kind":"node","id":"eq","type":"math","props":{"tex":"dp[<<i>>] = <<a:blue>> + <<b:purple>> = <<cur:green>>","vars":{"i":{"ref":"i"},"a":{"ref":"a"},"b":{"ref":"b"},"cur":{"ref":"cur"}},"display":"block"}}
{"kind":"node","id":"code","type":"code","props":{"lang":"python","source":"def climb(n):\n    dp = [1, 1]\n    for i in range(2, n + 1):\n        dp.append(dp[i - 1] + dp[i - 2])\n    return dp[n]","highlight":[{"op":"if","args":[{"op":"eq","args":[{"ref":"i"},5]},5,4]}]}}
{"kind":"node","id":"foot","type":"text","props":{"value":"点“下一步”或拖动圆点，台阶、格子、公式与代码同步变化；dp[0]=dp[1]=1 是边界。","style":"caption"}}
{"kind":"end"}
''';

const String gugaUiExampleNoAdjacent = r'''
{"kind":"start","version":1,"root":"root","state":{"i":{"type":"number","initial":2,"min":2,"max":4,"step":1}},"computed":{"cur":{"op":"at","args":[{"ref":"i"},2,7,11,11,12]},"a":{"op":"at","args":[{"op":"sub","args":[{"ref":"i"},1]},2,7,11,11,12]},"b":{"op":"at","args":[{"op":"sub","args":[{"ref":"i"},2]},2,7,11,11,12]},"n":{"op":"at","args":[{"ref":"i"},2,7,9,3,1]},"pickNew":{"op":"add","args":[{"op":"at","args":[{"op":"sub","args":[{"ref":"i"},2]},2,7,11,11,12]},{"op":"at","args":[{"ref":"i"},2,7,9,3,1]}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","nums","dp","eq","step","foot"]}
{"kind":"node","id":"h","type":"text","props":{"value":"选数不相邻：最大和","style":"heading","subtitle":"相邻两个数不能同时选"}}
{"kind":"node","id":"step","type":"stepper","props":{"label":"计算到下标","bind":"i"}}
{"kind":"node","id":"nums","type":"cells","props":{"items":[2,7,9,3,1],"states":[{"op":"if","args":[{"op":"eq","args":[0,{"ref":"i"}]},"cur","done"]},{"op":"if","args":[{"op":"eq","args":[1,{"ref":"i"}]},"cur","done"]},{"op":"if","args":[{"op":"eq","args":[2,{"ref":"i"}]},"cur","done"]},{"op":"if","args":[{"op":"eq","args":[3,{"ref":"i"}]},"cur","done"]},{"op":"if","args":[{"op":"eq","args":[4,{"ref":"i"}]},"cur","done"]}],"captions":["a0","a1","a2","a3","a4"]}}
{"kind":"node","id":"dp","type":"cells","props":{"items":[{"op":"if","args":[{"op":"lte","args":[0,{"ref":"i"}]},2,"?"]},{"op":"if","args":[{"op":"lte","args":[1,{"ref":"i"}]},7,"?"]},{"op":"if","args":[{"op":"lte","args":[2,{"ref":"i"}]},11,"?"]},{"op":"if","args":[{"op":"lte","args":[3,{"ref":"i"}]},11,"?"]},{"op":"if","args":[{"op":"lte","args":[4,{"ref":"i"}]},12,"?"]}],"states":[{"op":"if","args":[{"op":"gt","args":[0,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[0,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[0,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[0,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[1,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[1,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[1,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[1,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[2,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[2,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[2,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[2,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[3,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[3,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[3,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[3,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]},{"op":"if","args":[{"op":"gt","args":[4,{"ref":"i"}]},"pend",{"op":"if","args":[{"op":"eq","args":[4,{"ref":"i"}]},"cur",{"op":"if","args":[{"op":"eq","args":[4,{"op":"sub","args":[{"ref":"i"},1]}]},"srcA",{"op":"if","args":[{"op":"eq","args":[4,{"op":"sub","args":[{"ref":"i"},2]}]},"srcB","done"]}]}]}]}],"captions":["dp0","dp1","dp2","dp3","dp4"],"arcs":[{"from":{"op":"sub","args":[{"ref":"i"},1]},"to":{"ref":"i"},"color":"blue"},{"from":{"op":"sub","args":[{"ref":"i"},2]},"to":{"ref":"i"},"color":"purple"}],"size":"l"}}
{"kind":"node","id":"eq","type":"math","props":{"tex":"dp[<<i>>] = \\max(<<a:blue>>,\\ <<b:purple>> + <<n>>) = <<cur:green>>","vars":{"i":{"ref":"i"},"a":{"ref":"a"},"b":{"ref":"b"},"n":{"ref":"n"},"cur":{"ref":"cur"}},"display":"block"}}
{"kind":"node","id":"foot","type":"text","props":{"value":"蓝色是不选当前数（沿用前一格），紫色是选当前数（加上隔一格的最优）。","style":"caption"}}
{"kind":"end"}
''';

const String gugaUiExampleSchedule = r'''
{"kind":"start","version":1,"root":"root","state":{},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","tabs","foot"]}
{"kind":"node","id":"h","type":"text","props":{"value":"近期考试与课表","style":"heading","subtitle":"日期、时间和教室都来自本机课表","icon":"calendar","tag":"本机数据"}}
{"kind":"node","id":"tabs","type":"tabs","props":{"labels":["考试时间线","本周课表"]},"children":["tl","wk"]}
{"kind":"node","id":"tl","type":"timeline","props":{}}
{"kind":"node","id":"wk","type":"week_grid","props":{}}
{"kind":"node","id":"foot","type":"text","props":{"value":"点考试行可打开详情；调课请直接说，我会先给出变更预览再让你确认。","style":"caption"}}
{"kind":"end"}
''';

/// 同一闭区间示例覆盖命中与空区间，生成的 JSONL 也供模型学习。
final gugaUiExampleBinarySearch = _binarySearchExample(found: true);
final gugaUiExampleBinarySearchMiss = _binarySearchExample(found: false);

String _binarySearchExample({required bool found}) {
  const items = [1, 3, 5, 7, 9, 11, 13];
  final target = found ? 13 : 12;
  const lo = {'ref': 'lo'}, hi = {'ref': 'hi'}, mid = {'ref': 'mid'};
  Map<String, Object> op(
    String name,
    Object first, [
    Object? second,
    Object? third,
  ]) => {
    'op': name,
    'args': [first, ?second, ?third],
  };
  Map<String, Object> frames(List<Object> values) => {
    'op': 'at',
    'args': [
      op('sub', {'ref': 's'}, 1),
      ...values,
    ],
  };
  Map<String, Object> node(
    String id,
    String type,
    Map<String, Object> props, [
    List<String>? children,
  ]) => {
    'kind': 'node',
    'id': id,
    'type': type,
    'props': props,
    'children': ?children,
  };
  Map<String, Object> metric(
    String id,
    String label,
    String color,
    String ref,
  ) => node(id, 'metric', {
    'label': label,
    'color': color,
    'value': {'ref': ref},
    'digits': 0,
  });
  Object state(int i) => op(
    'if',
    op('or', op('lt', i, lo), op('gt', i, hi)),
    'skip',
    op(
      'if',
      op('eq', i, mid),
      items[i] == target ? 'cur' : 'mid',
      op(
        'if',
        op('eq', i, lo),
        'srcA',
        op('if', op('eq', i, hi), 'srcB', 'done'),
      ),
    ),
  );
  return [
    {
      'kind': 'start',
      'version': 1,
      'root': 'root',
      'state': {
        's': {
          'type': 'number',
          'initial': 1,
          'min': 1,
          'max': found ? 3 : 4,
          'step': 1,
        },
      },
      'computed': {
        'lo': frames([0, 4, 6, if (!found) 6]),
        'hi': frames([6, 6, 6, if (!found) 5]),
        'mid': op(
          'if',
          op('gt', lo, hi),
          -1,
          op('floor', op('div', op('add', lo, hi), 2)),
        ),
        'val': op('if', op('lt', mid, 0), '—', {
          'op': 'at',
          'args': [mid, ...items],
        }),
        'count': op('min', {'ref': 's'}, 3),
      },
    },
    node('root', 'card', {}, [
      'h',
      'arr',
      'g',
      'why',
      if (found) 'eq',
      'step',
      'foot',
    ]),
    node('h', 'text', {
      'value': '二分查找：找 $target',
      'style': 'heading',
      'subtitle': '每次和中间值比较，排除一半',
    }),
    node('arr', 'cells', {
      'items': items,
      'states': [for (var i = 0; i < items.length; i++) state(i)],
      'size': 'l',
      'marks': [
        {'at': lo, 'label': 'L', 'color': 'blue'},
        {'at': hi, 'label': 'R', 'color': 'purple'},
        {'at': mid, 'label': 'mid', 'top': true, 'color': 'orange'},
      ],
      'range': {'from': lo, 'to': hi},
    }),
    node('g', 'grid', {'columns': 3}, ['mL', 'mM', 'mR']),
    metric('mL', '左边界 L', 'blue', 'lo'),
    if (found)
      metric('mM', '中间 mid', 'orange', 'mid')
    else
      metric('mM', '比较值', 'orange', 'val'),
    metric('mR', '右边界 R', 'purple', 'hi'),
    node('why', 'callout', {
      'value': frames([
        '7 小于 $target，下标 0 到 3 都太小，下一步从 4 开始。',
        '11 小于 $target，排除 9 和 11，下一步只剩下标 6。',
        if (found)
          '13 等于目标值，找到了，返回下标 6。'
        else ...[
          '13 大于 12，右边界退到下标 5。',
          '未找到。左边界 6 已超过右边界 5，区间为空。',
        ],
      ]),
      'tone': 'info',
    }),
    if (found)
      node('eq', 'math', {
        'tex':
            r'mid = \lfloor (<<lo:blue>> + <<hi:purple>>) / 2 \rfloor = <<mid:orange>>',
        'vars': {'lo': lo, 'hi': hi, 'mid': mid},
      }),
    node('step', 'stepper', {
      'label': '第',
      'bind': 's',
      'unit': found ? '次比较' : '步',
    }),
    node('foot', 'text', {
      'value': '7 个数最多比较 3 次。每次排除一半，区间为空时停止。',
      'style': 'caption',
    }),
    {'kind': 'end'},
  ].map(jsonEncode).join('\n');
}

const String gugaUiExampleQuadratic = r'''
{"kind":"start","version":1,"root":"root","state":{"a":{"type":"number","initial":1,"min":-3,"max":3,"step":0.5}},"computed":{"r":{"op":"if","args":[{"op":"gt","args":[{"ref":"a"},0]},{"op":"sqrt","args":[{"op":"div","args":[4,{"ref":"a"}]}]},6]},"v":{"op":"if","args":[{"op":"eq","args":[{"ref":"a"},0]},6,0]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","plot","eq","why","sa"]}
{"kind":"node","id":"h","type":"text","props":{"value":"二次函数的图像","style":"heading","subtitle":"改变 a，观察曲线与横轴的交点"}}
{"kind":"node","id":"plot","type":"function_plot","props":{"x":[-5,5],"y":[-8,10],"fns":[{"y":{"op":"sub","args":[{"op":"mul","args":[{"ref":"a"},{"op":"mul","args":[{"ref":"x"},{"ref":"x"}]}]},4]},"color":"blue"}],"points":[{"x":{"ref":"v"},"y":-4,"label":"顶点","color":"green","coords":true},{"x":{"op":"sub","args":[0,{"ref":"r"}]},"y":0,"label":"零点","color":"purple","hollow":true,"coords":true},{"x":{"ref":"r"},"y":0,"label":"零点","color":"purple","hollow":true,"coords":true}]}}
{"kind":"node","id":"eq","type":"math","props":{"tex":"y = <<a:blue>>x^2 - 4","vars":{"a":{"ref":"a"}}}}
{"kind":"node","id":"why","type":"callout","props":{"value":{"op":"if","args":[{"op":"eq","args":[{"ref":"a"},0]},"a = 0，图像是水平直线 y = −4。",{"op":"if","args":[{"op":"lt","args":[{"ref":"a"},0]},"开口向下，最高点仍低于横轴，没有实零点。","开口向上，曲线与横轴有两个交点。"]}]},"tone":"info"}}
{"kind":"node","id":"sa","type":"slider","props":{"label":"系数 a","bind":"a"}}
{"kind":"end"}
''';

const String gugaUiExampleGeneralQuadratic = r'''
{"kind":"start","version":1,"root":"root","state":{"a":{"type":"number","initial":1,"min":-3,"max":3,"step":0.5},"b":{"type":"number","initial":-2,"min":-6,"max":6,"step":1},"c":{"type":"number","initial":-3,"min":-6,"max":6,"step":1}},"computed":{"d":{"op":"sub","args":[{"op":"mul","args":[{"ref":"b"},{"ref":"b"}]},{"op":"mul","args":[{"op":"mul","args":[4,{"ref":"a"}]},{"ref":"c"}]}]},"vx":{"op":"if","args":[{"op":"eq","args":[{"ref":"a"},0]},0,{"op":"div","args":[{"op":"sub","args":[0,{"ref":"b"}]},{"op":"mul","args":[2,{"ref":"a"}]}]}]},"vy":{"op":"sum","args":[{"op":"mul","args":[{"op":"mul","args":[{"ref":"a"},{"ref":"vx"}]},{"ref":"vx"}]},{"op":"mul","args":[{"ref":"b"},{"ref":"vx"}]},{"ref":"c"}]},"r1":{"op":"if","args":[{"op":"and","args":[{"op":"gte","args":[{"ref":"d"},0]},{"op":"not","args":[{"op":"eq","args":[{"ref":"a"},0]}]}]},{"op":"div","args":[{"op":"sub","args":[{"op":"sub","args":[0,{"ref":"b"}]},{"op":"sqrt","args":[{"op":"if","args":[{"op":"gte","args":[{"ref":"d"},0]},{"ref":"d"},0]}]}]},{"op":"mul","args":[2,{"ref":"a"}]}]},999]},"r2":{"op":"if","args":[{"op":"and","args":[{"op":"gte","args":[{"ref":"d"},0]},{"op":"not","args":[{"op":"eq","args":[{"ref":"a"},0]}]}]},{"op":"div","args":[{"op":"add","args":[{"op":"sub","args":[0,{"ref":"b"}]},{"op":"sqrt","args":[{"op":"if","args":[{"op":"gte","args":[{"ref":"d"},0]},{"ref":"d"},0]}]}]},{"op":"mul","args":[2,{"ref":"a"}]}]},999]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","plot","eq","sa","sb","sc","why"]}
{"kind":"node","id":"h","type":"text","props":{"value":"二次函数的图像","style":"heading","subtitle":"拖动系数看开口、顶点、零点"}}
{"kind":"node","id":"plot","type":"function_plot","props":{"x":[-5,5],"y":[-8,10],"fns":[{"y":{"op":"sum","args":[{"op":"mul","args":[{"op":"mul","args":[{"ref":"a"},{"ref":"x"}]},{"ref":"x"}]},{"op":"mul","args":[{"ref":"b"},{"ref":"x"}]},{"ref":"c"}]},"color":"blue"}],"points":[{"x":{"ref":"vx"},"y":{"ref":"vy"},"label":"顶点","color":"green","coords":true,"pin":true},{"x":{"ref":"r1"},"y":0,"color":"purple","hollow":true},{"x":{"ref":"r2"},"y":0,"color":"purple","hollow":true},{"x":0,"label":"与 y 轴交点","color":"orange","coords":true}],"guides":[{"x":{"ref":"vx"},"color":"green"}]}}
{"kind":"node","id":"eq","type":"math","props":{"tex":"y = <<a:blue>>x^2 + (<<b:purple>>)x + (<<c:orange>>),\\quad \\Delta = <<d>>","vars":{"a":{"ref":"a"},"b":{"ref":"b"},"c":{"ref":"c"},"d":{"ref":"d"}}}}
{"kind":"node","id":"sa","type":"slider","props":{"label":"a（开口与宽窄）","bind":"a"}}
{"kind":"node","id":"sb","type":"slider","props":{"label":"b","bind":"b"}}
{"kind":"node","id":"sc","type":"slider","props":{"label":"c（与 y 轴交点）","bind":"c"}}
{"kind":"node","id":"why","type":"callout","props":{"title":"零点个数看判别式","value":{"op":"if","args":[{"op":"eq","args":[{"ref":"a"},0]},"a = 0 时退化为直线，不再是抛物线。",{"op":"if","args":[{"op":"gt","args":[{"ref":"d"},0]},"Δ > 0：抛物线与 x 轴有两个交点（紫色空心点）。",{"op":"if","args":[{"op":"eq","args":[{"ref":"d"},0]},"Δ = 0：顶点正好落在 x 轴上，只有一个零点。","Δ < 0：抛物线不碰 x 轴，没有实数零点。"]}]}]},"tone":"info"}}
{"kind":"end"}
''';

const String gugaUiExamplePythagoras = r'''
{"kind":"start","version":1,"root":"root","state":{"a":{"type":"number","initial":3,"min":1,"max":8,"step":1},"b":{"type":"number","initial":4,"min":1,"max":8,"step":1}},"computed":{"a2":{"op":"mul","args":[{"ref":"a"},{"ref":"a"}]},"b2":{"op":"mul","args":[{"ref":"b"},{"ref":"b"}]},"c2":{"op":"add","args":[{"ref":"a2"},{"ref":"b2"}]},"c":{"op":"sqrt","args":[{"ref":"c2"}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","fig","eq","sa","sb","foot"]}
{"kind":"node","id":"h","type":"text","props":{"value":"勾股定理：为什么 a² + b² = c²","style":"heading","subtitle":"三个正方形的面积关系"}}
{"kind":"node","id":"fig","type":"geometry","props":{"points":{"C":[0,0],"A":[{"ref":"b"},0],"B":[0,{"ref":"a"}]},"shapes":[{"kind":"square","of":["C","B"],"color":"blue","label":"a² = <<a2>>"},{"kind":"square","of":["A","C"],"color":"purple","label":"b² = <<b2>>"},{"kind":"square","of":["B","A"],"color":"green","label":"c² = <<c2>>"},{"kind":"polygon","of":["C","A","B"],"fill":true},{"kind":"right","of":["A","C","B"]}]}}
{"kind":"node","id":"eq","type":"math","props":{"tex":"<<a:blue>>^2 + <<b:purple>>^2 = <<a2:blue>> + <<b2:purple>> = <<c2:green>> \\;\\Rightarrow\\; c = <<c:green>>","vars":{"a":{"ref":"a"},"b":{"ref":"b"},"a2":{"ref":"a2"},"b2":{"ref":"b2"},"c2":{"ref":"c2"},"c":{"ref":"c"}}}}
{"kind":"node","id":"sa","type":"slider","props":{"label":"直角边 a","bind":"a"}}
{"kind":"node","id":"sb","type":"slider","props":{"label":"直角边 b","bind":"b"}}
{"kind":"node","id":"foot","type":"text","props":{"value":"蓝、紫两块正方形的面积加起来，正好等于斜边上的绿色正方形。","style":"caption"}}
{"kind":"end"}
''';
