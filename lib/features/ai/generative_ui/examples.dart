import 'dart:convert';

/// 仅供本机预览、历史回放和协议测试。此文件不被在线提示构建器引用。
const gugaUiMinimal = '''
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"y":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"box","type":"card","props":{},"children":["s","m","b"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"数量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"结果","value":{"ref":"y"}}}
{"kind":"node","id":"b","type":"bar_chart","props":{"scale":"fixed","max":16,"series":[{"label":"结果","value":{"ref":"y"},"color":"blue"}]}}
{"kind":"end"}
''';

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

/// 同一闭区间示例覆盖命中与空区间，只用于本机回放和回归测试。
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
