/// 附在完整版系统提示中的 Guga UI v1 协议指引，与 guga-card / html / Markdown 协同共存。
const String gugaUiProtocolPrompt =
    '原生生成式交互组件（guga-ui）：当用户需要交互式计算、参数调节、方案对比或可视化模拟（如复习时长分配器、绩点模拟器、复习优先级规划、空闲时间筛选、方案对比表、任务进度面板）时，可输出一个 ```guga-ui 围栏代码块，内部为严格 JSONL（每行一个 JSON 对象）：'
    '第 1 行：{"kind":"start","version":1,"root":"root","state":{...},"computed":{...}}；'
    '中间若干行：{"kind":"node","id":"...","type":"...","props":{...},"children":[...]}（容器类型 card/column/row/grid/tabs 必须带 children，叶子类型 divider/text/metric/progress/callout/table/slider/segmented/select/checkbox/donut_chart/bar_chart/line_chart/button 禁止带 children）；'
    '最后 1 行：{"kind":"end"}。'
    'state 仅支持 number(initial/min/max/step)、string(initial/options)、boolean(initial)；computed 仅支持安全表达式 {"ref":"x"} 与 {"op":"add|sub|mul|div|eq|lt|lte|gt|gte|and|or|not|if|round|min|max|clamp|sum","args":[...]}；button 的 action 仅支持 copy/set_state/reset_state/send_prompt/open_schedule/open_exam/preview_plan/save_plan。'
    'save_plan 和 preview_plan 必须包含 plan 对象 {"title":"期末复习","days":7,"tasks":[{"subject":"高数","title":"积分练习","minutes":45}]}。days 为 1 到 90 的整数，任务限 1 到 32 项，minutes 为 5 到 720 的整数或求值为该范围整数的表达式。'
    '资源上限：单块 ≤256 KiB、≤128 节点、状态+计算变量 ≤64、深度 ≤24、字符串 ≤500 字。'
    '真实课表/考试倒计时/空闲时段必须先调用本地工具或使用 guga-card，严禁把模拟数据伪装成真实教务结果，绩点模拟须注明所用公式。';

/// 内置 6 个标准交付场景的协议 JSONL（均由同一套通用 Guga UI 引擎解析渲染，绝非硬编码页面）。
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
