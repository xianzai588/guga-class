import 'schema.dart';
import 'expression.dart';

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
};

class GugaUiPromptBuilder {
  static const brief =
      r'一般聊天只用自然语言。数学公式用 \( ... \) 或 \[ ... \]。用户明确要求交互时可用正文 guga-ui 围栏，不可将它当作工具调用。';
  static bool declined(String text) => RegExp(
    r'(?:不要|不用|无需|别|禁止|不需要|不想要|不必)(?:再|给我|做|使用|生成|展示|提供|用|画|任何|添加|显示|输出|的|来|\s)*(?:图|表格|可视化|交互|演示|动画|卡片|UI)|(?:纯|仅|只)(?:要|需|用|给我|给|返回|提供|输出|看|写)?\s*(?:纯|python|java|c\+\+|js|dart)?\s*(?:文字|文本|代码|答案|公式|结论)|text only|code only|no (?:visuals?|charts?|diagrams?|interactive)|without (?:a |any )?(?:visuals?|charts?|diagrams?|interactive)',
    caseSensitive: false,
  ).hasMatch(text);

  static bool interactive(String text) {
    if (declined(text)) return false;
    if (RegExp(
      r'交互(?!设计|逻辑|体验)|拖动|滑块|模拟器|计算器|规划器|可调|图表|可视化|对比表|guga-ui|画(?:个|出|一张)?图|做.{0,6}交互|visuali[sz]e|interactive demo',
      caseSensitive: false,
    ).hasMatch(text)) {
      return true;
    }
    if (RegExp(
      r'报错|调试|修复|改错|翻译|润色|考试时间|几点上课|什么教室|心情|不想学|好累|好烦|背单词打卡',
    ).hasMatch(text)) {
      return false;
    }
    final topic = RegExp(
      r'动态规划|爬楼梯|走楼梯|背包问题|递推|递归|二分查找|排序算法|快速排序|冒泡排序|归并排序|最短路径|斐波那契|二次函数|抛物线|一次函数|指数函数|一元二次方程|勾股定理|导数|概率分布|复利|等比数列|等差数列|欧几里得算法|最大公约数|辗转相除|二分法|quadratic|compound interest|pythagorean|euclidean algorithm|dynamic programming|climbing stairs|binary search|knapsack',
      caseSensitive: false,
    );
    final explain = RegExp(
      r'讲|教|推导|怎么|如何|演示|举例|理解|原理|思路|解释|学会|入门|分析|过程|变化|示范|看不懂|什么意思|是什么|几种|多少种|LeetCode|explain|how (?:to|does)',
      caseSensitive: false,
    );
    return (topic.hasMatch(text) &&
            (explain.hasMatch(text) ||
                topic.stringMatch(text) == text.trim())) ||
        RegExp(
          r'(?:制定|安排|分配|规划|做|设计|拟).{0,16}(?:复习计划|学习计划|复习时间|学习时间)|(?:算|估|反推).{0,12}(?:绩点|期末.{0,4}分|加权平均)|(?:分析|比较|对比).{0,18}(?:数据|趋势|占比|分布).{0,20}\d',
        ).hasMatch(text);
  }

  static const guidance =
      '先用一两句说明关键关系，随后在正文给出可直接操作的 guga-ui 卡片，最后按需解释或附代码。不要只给代码。卡片标题描述不随输入改变的关系，标题和静态标签严禁写入可调参数的初值或计算结果。当前数值仅通过绑定表达式呈现；若需解释具体数字，必须明确标为“初始示例”。至少一个输入驱动可观察的结果，坐标和单位明确。计数类指标和柱图使用 digits=0，图例标签尽量不超过五个字。算法用小规模真实算例、整数步骤滑块和联动指标或柱图展示前后状态，逐步核算所有边界，禁止伪造数据。缺少必要数据先询问。';
  static const math = r'数学公式行内用 \( ... \)，独立公式用 \[ ... \]，代码用带语言名的围栏。';
  static bool isComplexTask(String text) => RegExp(
    r'背包|动态规划|算法|反推|二次函数|分步|模拟演示|递归|排序',
    caseSensitive: false,
  ).hasMatch(text);
  static String example(String text) {
    if (RegExp('绩点|GPA', caseSensitive: false).hasMatch(text)) {
      return gugaUiExampleGpa;
    }
    if (RegExp('优先级|备考顺序').hasMatch(text)) return gugaUiExampleExamPriority;
    if (RegExp('空闲|空档').hasMatch(text)) return gugaUiExampleFreeTimeFilter;
    if (RegExp('比较|对比').hasMatch(text)) return gugaUiExamplePlanComparison;
    if (RegExp('进度|完成率').hasMatch(text)) return gugaUiExampleTaskProgress;
    if (RegExp('复习|学习计划').hasMatch(text)) return gugaUiExampleStudyPlanner;
    return minimal;
  }

  static String build(
    String text, {
    bool compact = false,
    GugaUiMode mode = GugaUiMode.auto,
  }) {
    if (declined(text)) return '遵循用户的输出限制，不生成任何交互组件。$math';
    if (!interactive(text)) return brief;
    final useBasic =
        mode == GugaUiMode.basic || (mode == GugaUiMode.auto && compact);
    if (useBasic) {
      final complexityHint = isComplexTask(text)
          ? '当前为基础交互模式：若涉及多步复杂算法，请优先用清晰文字、静态表格或单步指标演示，避免编写深层嵌套表达式。'
          : '当前为基础交互模式：优先使用卡片、指标、表格、单步滑块或固定量程柱状图。';
      return [
        basicRules,
        guidance,
        math,
        complexityHint,
        '以下仅示范结构，严禁照搬示例中的变量名、标签或公式，请严格按用户要求设计。',
        wrap(minimal),
      ].join('\n');
    }
    final sample = (compact && mode != GugaUiMode.full)
        ? minimal
        : example(text);
    return '$rules\n$guidance\n$math\n以下仅示范 JSONL 结构，严禁照搬示例中的变量名（如 gradeA/creditsA）、标题或公式，必须严格遵循用户指定的变量名、取值范围与计算公式。\n${wrap(sample)}';
  }

  static String wrap(String doc) => '```guga-ui\n${doc.trim()}\n```';
  static String get basicRules => _rulesFor(gugaUiBasicTypes);
  static String get rules => _rulesFor(gugaSchemas.keys);
  static String _rulesFor(Iterable<String> types) => [
    '只在正文输出一个 ```guga-ui 围栏，绝非函数。内为严格 JSONL，每条记录一行，无注释。先 start(version=1,root,state,computed)，再 node(id,type,props)，最后 {"kind":"end"}。id 英文字母开头，仅英文数字下划线，唯一，所有节点从 root 可达。仅 +children 容器在 props 外列子节点 ID，叶子严禁 children。card/column/row 的 props 必须是 {}，标题另用 text。',
    '状态示例 {"x":{"type":"number","initial":2,"min":1,"max":8,"step":1},"mode":{"type":"string","initial":"a","options":["a","b"]},"rest":{"type":"boolean","initial":true}}。bind 是状态名字符串。computed 为名称到 expr 的映射。expr 仅标量、{"ref":"x"} 或 {"op":"mul","args":[{"ref":"x"},2]}。操作 ${allowedGugaOps.join(",")}，if/clamp 三参，round/not/abs/floor/ceil/sqrt 一参，sqrt 非负，pow 为实数幂，mod 为非负余数且除数非零，sum/min/max 多参，at 按零基整数索引选择后续值（最多31项），例如 {"op":"at","args":[{"ref":"i"},4,6,9]} 在 i=0..2 时依次返回4、6、9，其余二参。禁用 JS 和公式字符串。',
    'props 仅允许如下字段，? 表示选填。series=[{"label":"时间","value":{"ref":"x"},"color":"blue"}]，color 仅 ${gugaUiAllowedColors.join(",")}。',
    for (final k in types)
      if (gugaSchemas[k] case final schema?) schema.describe(k),
    '动作 action.type 仅 ${gugaUiAllowedActions.join(",")}。copy 需 fields，set_state 需 bind,value，send_prompt 需 template，open_schedule 可给 date，open_exam 可给 examId，计划需 plan={"title":"复习","days":7,"tasks":[{"subject":"高数","title":"练习","minutes":45}]}。',
    '选择可改变结果的控件，首屏突出关键指标，单位一致，避免小屏横向堆叠。时长变化用 scale=fixed 且 max 为覆盖所有可达值的正数，比较比例用 relative 不带 max。实际教务数据必须先查询。最多128节点、64变量、深度24。',
  ].join('\n');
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
