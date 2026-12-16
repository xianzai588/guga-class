import '../turn_shape.dart';
import 'schema.dart';
import 'expression.dart';
import 'standard.dart';

const String gugaUiDecisionMarker = '[[GUGA_UI_CANDIDATE]]';

/// 保留旧候选标记的读取兼容。新请求直接把图解写进当前解释段落。
const String gugaUiAutoDecisionPrompt =
    '$gugaFigurePrinciples'
    '根据问题自主选择表达方式；简单事实、寒暄、纯文字或纯代码要求不出图。'
    '讲到结构、过程、机制或对比时，在正文对应段落穿插图解：涉及逐步演进、状态依赖、可调参数或函数变化时用交互 ```guga-ui；纯静态结构、层级、时序或原理示意用 ```svg。同一主题不同章节可自然搭配多种互补图。'
    '先用自然段建立直觉，不用卡片开场，不把图堆到文末，不输出占位标签。每张图只用一个独立围栏，开始和结束标记各占一行。围栏外继续解释图中现象和原因。';

const String _shortSvg =
    '静态示意图用独立 ```svg 围栏写 <svg viewBox="0 0 W H">（面向手机竖屏，W 取 340–400，H 按内容自定，勿画外层整幅背景框），仅用 rect(可设rx)/circle/ellipse/line/polyline/polygon/path/text/tspan/defs/marker/desc，禁用脚本、style、事件、image、foreignObject与外链。';

const String _svgDiagramRules =
    '$_shortSvg'
    '字号 13–15 且留足间距，浅灰或淡彩圆角块（#f8fafc/#eff6ff/#ecfdf5/#fef2f2/#fff7ed）配语义色线条（蓝/绿/橙/红/灰），箭头用 marker，文字居中 text-anchor="middle" dominant-baseline="middle"。';

const String _inlineFigures =
    '围栏为独立行 ```guga-ui，下一行写一个严格 JSON 对象，再独立一行 ```，前后各留空行。'
    '下面是可选简写，每个围栏只用一种格式。'
    '静态层级用 kind="tree"，title、items 为标题和节点值，labels 放稳定的节点名或区间，items 只放节点值，勿把标签和数值合写。parents 和 items 等长，每项为父节点零基下标，唯一根填 -1。'
    '演示变化用 kind="steps"，title、frames(2至16帧)、可选 labels。层级变化加顶层 parents，每帧保持节点顺序，不用 range。'
    '每帧 items 为1至16个短字符串或数字的等长数组，note 解释变化原因，focus 可选，表示当前项零基下标。可选 sources 为最多两个来源下标，range:[左,右] 为零基闭区间，focus 必须在其中，命中可设 hit=true。'
    '涉及数量变化时用顶层 metrics 联动显示最有用的1到3项读数。键是短标签，值是与 frames 等长的数字数组；每帧有 range 时也可填 "sum"/"mean"/"min"/"max"/"count" 统计当帧选区。'
    '固定 items 可只在顶层写一次。顶层 indexFrom=0或1 仅调整显示下标，内部下标仍从零开始。每帧都改变画面，未知值写"?"。若每步均为两个来源求值，可在顶层写 operation="add"或"sub"或"mul"。'
    '在整数序列中定位数值可用 kind="lookup"，title 不写死目标，items(1至16个不超过六位的整数)、target(整数)、method("linear"顺序或"binary"升序二分)、indexFrom(下标起点0或1，默认0)。保留原数组、目标和用户指定的下标约定，目标可改，客户端计算每一步。'
    '可选 kind="quiz" 自测，title 题干、options 2到5个短选项、answer 正确选项零基下标、explain 原因。'
    '静态比较可用 kind="bars"，title、labels、items(与 labels 等长的非负数)、可选 unit。'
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
  /// 首轮就按本次目标决定讲解深度、工具及表达形式，不向用户索要路由标签。
  static const answerPolicy =
      '每轮按当前问题判断目标和已有基础。明确追问沿用相关条件，另起话题时不要沿用前一任务的篇幅或格式。'
      '日常问题先给直接可用的答案。只给知识点名称也按完整入门问题处理，先建立直觉，再用一个例子解释关键因果，核对结论和边界。熟练用户优先解释难点。遵守用户的详略和输出限制。'
      '先辨别当前目标是独立问题、追问、纠错还是同时有多项目标。任务提示仅是建议，即使未提示教学也可完整讲解，已掌握的步骤无需复述。'
      '稳定知识直接回答。需要当前外部事实时核对来源；精确数值按需调用计算工具。根据观察决定补查或结束，严禁把请求、失败或待授权描述成已完成。依据与要求冲突或缺少条件时说明，不机械复述上文或追问。文字、公式、图表、交互和代码可以组合。交付前检查每项目标是否已回答，核对例子、数值、单位、状态依赖和图文一致性。不要输出决策过程。';
  static const brief =
      '$gugaUiAutoDecisionPrompt\n图解属于回答正文，不可将它当作工具调用。'
      r'普通聊天、简短事实和简单定义优先自然语言。只在画面能明确提高理解时使用下述格式。数学公式用 \( ... \) 或 \[ ... \]。'
      '$_shortFigures';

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
          r'重画|重新画|画出来|再画|那张图|这张图|示意图|图形|图呢|画个|换张图|一排|没连线|不太懂|不明白|没太懂|没懂|没明白|看不懂|听不懂|没听懂|没看懂|再说|再讲|再举|继续讲|换个|换成|改成|那如果|那要是|通俗|简单点|怎么来的|这一步|上一步|具体一点|举例|why|another example',
          caseSensitive: false,
        ).hasMatch(text)) {
      return true;
    }
    return (isTeachingTask(text) ||
            interactive(text) ||
            TurnShape.title(text)) &&
        !RegExp(
          r'帮我写|安排|规划器|制定|课程|教室|任务清单|安排表|我今天|我的|文件|翻译|润色|帮我做',
        ).hasMatch(text);
  }

  static bool explicitlyVisual(String text) =>
      !declined(text) &&
      RegExp(_explicitVisual, caseSensitive: false).hasMatch(text);

  /// 只有独立题名或明确引入的新主题才切分讲解上下文。指代、补充条件和比较仍需前文。
  static bool startsTopic(String text) => TurnShape.startsTopic(text);

  /// 讲解风格和是否允许组件是不同的决定。限定纯文字仍可以充分解释。
  static bool asksForExplanation(String text) =>
      !RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text) &&
      (RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
          TurnShape.title(text));

  static String lessonGuidance(String text) {
    if (TurnShape.concise(text) || declined(text)) return '';
    return '对于学习问题，按读者的程度解释为什么需要这个概念、它如何起作用，选有帮助的例子推到结论。按需讨论边界、反例或与相近概念的区别。追问直接解开卡点。'
        '过程或参数变化要沿用同一个例子，说明初值、变化依据和最后结果。能动手验证时用 ```guga-ui，逐步推演优先 kind="steps"，每帧 note 写变化原因；连续参数让控件驱动图形与读数。'
        '正文自洽，图前指出关键变化，图后解释原因和验证方法。不要预设颜色、读数位置或未提供的按钮。不同机制分别举例推演，每节讲到结论，别停在标题、图解或追问选项。'
        '需明确数据关系时写清有向边、行列或函数定义域，不猜未给量，不用反问代替讲解。';
  }

  static const _shortFigures =
      '单个 JSON 对象，独占 ```guga-ui 围栏。可选简写 kind="tree" 含 title、items、parents(父节点下标，根 -1)、可选 labels。'
      'kind="steps" 含 title、可选 labels、可选 parents 和 frames，每帧含等长 items、focus 下标、note，来源用 sources。下标从零开始。';

  /// 当历史占用过多上下文时，保留通用绘图原则、状态和联动，不注入题目。
  static String conciseExplanation(String protocol) {
    if (!protocol.contains('kind="compose"')) return protocol;
    return [
      '【图形表达规范】先讲直觉，按需要在正文中间插入图解。逐步或可调的变化用 ```guga-ui；静态结构可用 ```svg，含 viewBox，只用简单形状和文字，无脚本或外链。围栏独立成行，图后说明原因。无需图时直接回答。',
      _shortFigures,
      if (protocol.contains('vector{'))
        'vector{description,shapes} 画布 320×200。shape 含 kind 和 points:[[x,y],...]，line/arrow/rect 用两个点，circle 用圆心和 radius，label 为一点加 text。坐标、angle、visible 可绑定表达式。',
      '自由组合用 kind="compose"、children 组件数组。每项直接写 type 和属性。可嵌套 column、row，混合 text(value)、cells(items,captions?,parents?)、graph(nodes 含 id,label,x,y，坐标 0..1，edges 含 from,to)、matrix(values)、metric(label,value)、slider(label,bind)、stepper(label,bind)。'
          '顶层 state 的数字变量包含 type="number",initial,min,max,step。bind 写变量名，读数用 {"ref":"变量名"}，运算用 {"op":"运算名","args":[表达式,...]}。支持 add、sub、mul、div、at。实际值和布局按本题决定。',
      math,
    ].join('\n');
  }

  /// 所有讲解共享相同的组件词汇。只由接口能力和上下文决定描述长度。
  static String compositionRules(bool basic) {
    final types = basic ? gugaUiBasicTypes : gugaUiKnownTypes;
    return [
      '自由设计用 kind="compose"，一个 JSON 对象，children 是组件数组，可选 state、computed 两个对象。组件写 type 和下列字段，不套 props。+children 表示可嵌套子组件数组。? 为可选。'
          'state 是变量名到定义的映射，数字定义含 type="number",initial,min,max,step，布尔含 type="boolean",initial，字符串含 type="string",initial,options。bind 写变量名。computed 是名称到表达式的映射。'
          'expr 为常量、{"ref":"变量名"} 或 {"op":"运算名","args":[表达式,...]}，不接受公式字符串。运算 ${allowedGugaOps.join(",")}，at 第一项为零基索引，if/clamp 三参，min/max/sum 多参，add/sub/mul/div 各两参。$gugaMathOps 多条曲线要分别标明名称，主函数放在第一条。若主线在后，点必须给出对应的 y。',
      parameterPanel,
      for (final type in types)
        if (composableNode(type)) _describe(type, basic),
      if (!basic) _vectorRules,
      'cells 的 parents 按 items 顺序给出父节点下标，根为 -1，与 range、marks、arcs 互斥。series 为含 label、value 表达式的对象数组。graph 坐标在 0 到 1 之间。cells.states 和节点状态可用 ${gugaCellStates.join(",")}。stepper 绑定整数。颜色仅 ${gugaUiAllowedColors.join(",")}。',
      if (!basic)
        'geometry 的 shapeKind 可用 ${gugaGeometryKinds.keys.join(",")}。matrixState 用 current、result、error。',
    ].join('\n');
  }

  /// 自由选择示例与表达，避免真实对话收到与用户条件冲突的完整演示数据。
  static const parameterPanel =
      '要让读者改变参数并看结果，优先用 compose 的简写。仅写 kind、可选 title、sliders 和 metrics，不再写 children 或 state。格式如 {"kind":"compose","sliders":{"t":{"label":"参数名","initial":1,"min":0,"max":5,"step":1}},"metrics":{"读数名":{"op":"mul","args":[{"ref":"t"},2]}}}。'
      '变量名用英文字母。1 至 3 个滑块，1 至 4 个读数。按本题替换全部量名、数据和关系，覆盖整个可调范围和分段边界。mean、median、sum 直接接收一到 32 个数值表达式作为 args，分别求均值、中位数、总和。'
      '带单位的读数使用 {"value":表达式,"unit":"单位","digits":2}。不要把单位放入运算符的 args 里。需要同时画其他图形才用 children 完整写法，范围仅写在 state。只引用本轮真正提供的控件。';

  static String build(
    String text, {
    bool explaining = false,
    GugaUiMode mode = GugaUiMode.auto,
    bool compact = false,
  }) {
    if (requestsSvgSource(text)) {
      return '用户要 SVG 源代码。将完整 XML 放在独立的 ```xml 代码块中，保留缩进和换行，不生成预览、图解或组件。';
    }
    if (requestsTextDrawing(text)) {
      return '按用户要求直接输出字符画或图形源码，保留对齐和缩进，不生成原生交互组件。$math';
    }
    if (declined(text)) return '用户要求只用文字、公式或代码回答。不要生成图解或组件。$math';
    if (explaining) {
      return [
        gugaUiAutoDecisionPrompt,
        '优先使用用户给的数据，标清自选的例子，核对边界、单位、数值、因果和连线。需核算或按步操作的部分用原生联动组件；SVG 仅画静态原理，不得替代用户要求的交互或计算结果。'
            '追问时结合当前操作换角度解释。篇幅不足先讲清推理与结论，缩减装饰和次要图。无需图时直接回答。',
        compositionRules(usesBasic(mode, compact: compact)),
        if (compact) _shortFigures else _inlineFigures,
        _svgDiagramRules,
        '讲清后若有自然的延伸方向，可在末尾单独用一个 guga-ui 围栏写 kind="followups"，items 是一到两个可独立理解的短追问。点击仅回填输入框，不能带操作、变量或链接。不要用追问代替讲解，简短回答无需附加。',
        math,
      ].join('\n');
    }
    if (!interactive(text) && !isVisualTask(text)) {
      if (RegExp(_nonUiIntent, caseSensitive: false).hasMatch(text) ||
          RegExp(
            r'^(?:你好|您好|嗨|hello|hi|谢谢|再见)[！!。. ]*$',
            caseSensitive: false,
          ).hasMatch(text.trim())) {
        return brief;
      }
      return [
        gugaUiAutoDecisionPrompt,
        _svgDiagramRules,
        compositionRules(usesBasic(mode, compact: compact)),
        if (compact) _shortFigures else _inlineFigures,
        math,
      ].join('\n');
    }
    final basic = usesBasic(mode, compact: compact);
    return [
      gugaUiAutoDecisionPrompt,
      guidance,
      math,
      _svgDiagramRules,
      basic ? gugaBasicVisualStandard : gugaVisualStandard,
      basic ? basicRules : rules,
      if (basic) '基础交互模式下的复杂推导优先用清晰文字，过程演示选用逐步控件，避免过度嵌套。',
      '只输出与本轮任务直接相关的节点，示例数据由你根据用户的问题选择并核对。先用正文引出要观察的变化或关系，围栏结束后继续讲清理由。'
          '每张图独立选择一种格式，能用以下简写表达时优先采用，不要与 JSONL 混写。',
      _inlineFigures,
    ].join('\n');
  }

  static const _diagramIntent =
      r'重画|重新画|再画|画出来|画成|画一|画个|画下|示意图|结构图|关系图|图形化|函数图像|函数的图像|几何图|图表|可视化|画(?:个|出|一张)?图|visuali[sz]e';
  static const _explicitVisual =
      '$_diagramIntent|'
      r'交互(?!设计|逻辑|体验)|时间线|周课表|课表图|考试分布|考试日程|拖动|滑块|模拟器|计算器|规划器|可调|对比表|guga-ui|做.{0,6}交互|interactive demo';
  static const _educationIntent =
      r'你(?:知道|了解)|讲(?:讲|解)|教(?:我|下|一下|一遍)|解释|讲清|原理|为什么|为何|'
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
      r'交互设计|交互逻辑|交互体验|报错|调试|修复|改错|翻译|润色|考试时间|几点上课|什么教室|心情|不想学|好累|好烦|背单词打卡|聊天|聊两句|陪我|笑话|怎么预约|如何预约|怎么查询|如何查询|怎么登录|如何登录';
  static const _stepwiseIntent =
      r'反推|逐步|按步骤|每一步|步骤演示|过程演示|形成过程|推导|证明|流程|step[- ]by[- ]step|walk(?: me)? through';
  static const _interactiveIntent =
      r'交互|互动|可调|拖动|滑块|(?:让我|可以自行).{0,6}(?:调整|调节|改变)|参数.{0,8}(?:变化|影响|调整|改变)|(?:变化|影响|调整|改变).{0,8}参数|模拟器|计算器|规划器|what[- ]if|adjustable|interactive|slider|simulator|calculator|planner|(?:let|allow) me (?:to )?(?:change|adjust|vary|move|drag)\b';
  static const _visualAnswerSignal =
      r'guga[-_]ui|mermaid|vega|flowchart|sequenceDiagram|graph TD|'
      r'^\s*\|[^\n]+\|\s*\n\s*\|?\s*[-:| ]{3,}\s*\|?|'
      r'(?:(?:^|\n)\s*(?:[-*•]|\d{1,2}[.)、])\s+[^\n]{5,}){2,}|'
      r'(?:第.{0,3}(?:步|阶段)|首先|其次|最后).{0,35}(?:然后|接着|因此|结果|接下来)|'
      r'第一(?:步|种|项)|第二(?:步|种|项)|接着|随后|最后|相较|相比|差异|阶段|'
      r'由.{1,18}(?:组成|构成|决定)|(?:变化|影响|关系).{0,16}(?:因此|所以|可以看出)|'
      r'(?:分为|包括|包含|依次|分别是|循环经过|转化为|流向).{1,24}(?:阶段|步骤|状态|部分|条件|结果)';
  static bool requestsTextDrawing(String text) {
    final intent = RegExp(
      r'(?:用|要|给我|输出|生成|保留|画|返回|only|draw|show|use|give me|as)\s*(?:一[个幅张])?\s*(?:纯文本[图树]|字符[画图树]|ascii\b|mermaid\b)|^(?:字符画|ascii\b|mermaid\b)',
      caseSensitive: false,
    );
    return intent.hasMatch(text.trim()) &&
        !RegExp(
          r'(?:不要|别|不用|无需|不想|禁止|不需要|不许|no |without |not ).{0,10}(?:字符|ascii|mermaid|纯文本)',
          caseSensitive: false,
        ).hasMatch(text);
  }

  static bool requestsSvgSource(String text) =>
      RegExp(r'svg', caseSensitive: false).hasMatch(text) &&
      RegExp(
        r'源码|源代码|代码|源文件|标记文本|\b(?:source|code|markup)\b',
        caseSensitive: false,
      ).hasMatch(text) &&
      !RegExp(
        r'(?:不要|不用|无需|别|不想要|no |without ).{0,8}(?:源码|源代码|代码|source|code)',
        caseSensitive: false,
      ).hasMatch(text);

  static bool keepSvgCode(String text) =>
      requestsSvgSource(text) ||
      RegExp(
        r'(?:只|仅)(?:给我|给|要|输出|返回|写|提供|需)?\s*(?:源)?代码|code only',
        caseSensitive: false,
      ).hasMatch(text);

  static bool declined(String text) =>
      requestsSvgSource(text) ||
      requestsTextDrawing(text) ||
      RegExp(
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
    return RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
        RegExp(r'几种走法|多少种走法').hasMatch(text) ||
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
            'vector',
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
    bool verifiedInput = false,
  }) {
    if ((!interactive(task) && !candidate) ||
        declined(task) ||
        RegExp(_nonUiIntent, caseSensitive: false).hasMatch(task) ||
        (answer.trim().isEmpty && !verifiedInput) ||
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

  static bool requestsSteps(String text) =>
      !declined(text) &&
      RegExp(
        r'按步骤|逐步|每一步|一步一步|逐帧|逐项演示|步骤演示|过程演示|'
        r'step[- ]by[- ]step|walk(?: me)? through|trace (?:the|each) ',
        caseSensitive: false,
      ).hasMatch(text);

  static bool requiresStepper(String text) {
    if (declined(text)) return false;
    // 旧的过程描述仅作为生成建议。拒绝成图时只依据明确的逐步要求。
    return requestsSteps(text) ||
        RegExp(
          r'状态转移过程|'
          r'(?:讲(?:讲|解)?|演示|推演|图解).{0,18}(?:遍历|查找|排序|递推|递归)(?:过程|算法|的步骤|[?？。！!]|$)|'
          r'(?:查找|排序|遍历|递推|递归|算法)(?:过程|步骤|(?:交互)?演示)',
          caseSensitive: false,
        ).hasMatch(text);
  }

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
          TurnShape.title(text) ||
          RegExp(_educationIntent, caseSensitive: false).hasMatch(text) ||
          RegExp(_diagramIntent, caseSensitive: false).hasMatch(text));

  static bool isStaticVisualTask(String text) =>
      isVisualTask(text) &&
      !requiresStepper(text) &&
      !requiresInteractivity(text);

  static String wrap(String doc) => '```guga-ui\n${doc.trim()}\n```';
  static String get basicRules => _rulesFor(gugaUiBasicTypes, basic: true);
  static String get rules => _rulesFor(gugaSchemas.keys);
  static const _vectorRules =
      '空间结构、运动或自定义演示可用 vector，description 简述图意，shapes 按顺序叠加（最多48个、共128点）。不用来替代可核算的公式、图表或查找。'
      '左上原点，x 向右 0..320，y 向下 0..200。每项含 kind 和 points:[[x,y],...]。point 单点，axis/line/arrow 两端点，rect/ellipse 两个对角点，circle 一个圆心加 radius(0,200]，polyline/polygon 至多16点，curve 三或四个贝塞尔点，label 一点加 text（最多24字，可用 <<数字变量>>）。'
      '坐标、radius、scale（绕 pivot 等比缩放 0.01..10）、translate（旋转后平移 [dx,dy]）、angle（顺时针度数）、pivot（旋转中心[x,y]，默认首点）、visible（布尔值）可用 state 或 computed 表达式。slider 连续调参，stepper 分步显隐，联动标注和读数。封闭图形可 fill，线条可 dashed，禁止脚本、事件、外链和 SVG 源码。';
  // 基础模式保留旧版 v1 能力，解析器仍支持回放完整协议。
  static String _describe(String type, bool basic) {
    final schema = gugaSchemas[type]!;
    if (basic && type == 'metric') {
      // 基础模式只向模型公开核心字段，颜色和小数排版由客户端决定。
      return GugaSchema(
        {...schema.fields}
          ..remove('color')
          ..remove('trimZeros'),
      ).describe(type);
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
    '状态示例 {"x":{"type":"number","initial":2,"min":1,"max":8,"step":1},"mode":{"type":"string","initial":"a","options":["a","b"]},"rest":{"type":"boolean","initial":true}}。bind 是状态名字符串。computed 为名称到 expr 的映射。expr 仅标量、{"ref":"x"} 或 {"op":"mul","args":[{"ref":"x"},2]}。操作 ${allowedGugaOps.join(",")}，if/clamp 三参，round/not/abs/floor/ceil/sqrt 一参，sqrt 非负，pow 为实数幂，mod 为非负余数且除数非零，sum/min/max 多参，at 按零基整数索引选择后续值（最多31项），例如 {"op":"at","args":[{"ref":"i"},4,6,9]} 在 i=0..2 时依次返回4、6、9，$gugaMathOps 其余二参。禁用 JS 和公式字符串。',
    'props 仅允许如下字段，? 表示选填。series=[{"label":"时间","value":{"ref":"x"},"color":"blue"}]，color 仅 ${gugaUiAllowedColors.join(",")}。',
    for (final k in types) _describe(k, basic),
    'lookup 的 items 是 1 至 16 个不超过六位的整数，binary 要求升序。indexFrom 是下标起点 0 或 1，默认 0。bind 绑定从 1 到数组长度加一、初值 1 的整数步骤，target 的 ref 指向范围 -999999 到 999999 的整数状态。',
    '动作 action.type 仅 ${gugaUiAllowedActions.join(",")}。copy 需 fields，set_state 需 bind,value，send_prompt 需 template，draft_prompt 的 text 必须与按钮文字一致且只填入草稿，open_schedule 可给 date，open_exam 可给 examId，计划需 plan={"title":"复习","days":7,"tasks":[{"subject":"高数","title":"练习","minutes":45}]}。',
    if (basic) basicTeachingRules else teachingRules,
    if (!basic) _vectorRules,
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
}
