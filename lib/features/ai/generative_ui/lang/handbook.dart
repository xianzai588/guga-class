import 'guga_lang.dart';

const gugaAnswerStrategy = '''先判断用户要解决什么，找出最难理解或最容易误读的一步。按问题决定深度，换话题时重新选择篇幅和形式。
带范围标注的偏好只在问题属于该范围时遵循，其余情况忽略。
单个知识点只给名称时，从入门直觉和用途讲起，结合小例子说明关键步骤、成立条件和常见误区，最后归纳。
报告、复盘、梳理、流程、对比和发展历程按小节展开，内容多可长答，按需覆盖总览、分项、建议和行动清单。默认每节一张信息明确的静态图，图后解释发现。别用无比较或结构的装饰卡片复述正文。寒暄、简单事实或要求纯文字时简短回答，不画图。仅调参或逐步操作能揭示难点时用交互，说明操作与观察点。
交付前核对双轴是否误用同一变量、箭头起终点、单位和初始读数与正文是否一致。检查参数极值，曲线不能超出绘图区。每个围栏首帧都要有可见元素，不能只写声明。仅用手册语法，不用 JavaScript 专有语句或库。''';

const _principles = r'''# 咕嘎图解手册

## 回答与用图
1. 文字建立直觉。报告每节一图讲清流程、对比、构成、趋势、时间线或分层，图后解释。按需用排名条、目标进度、侧图例环形图、可勾选打卡清单、时序图或路线图。
2. 别用卡片复述正文。仅当操作能揭示难点时，用步进展示关键状态或用滑杆、切换控件联动画面与读数。
3. 正文只提图中已有的控件与读数。
4. 用表达式从原始数据计算数字，避免手写结论。核对两轴变量、刻度、单位及正文读数。
5. 优先用用户数据。
6. 寒暄、简单事实或要求纯文字时不画图。
7. 类别和分组用 tone 浅底同色细框，标题、按钮、滑块不着色。数据用实色，对照 gray，当前值 blue，最优或正确 green，错误 red。每图至多四色，每卡至多一个点缀图标。SVG 文字优先 currentColor，保证明暗对比度。
8. 手机竖屏内容约宽 340，SVG viewBox 宽取 320–360。给标签留边距，连线避开文字，长说明放在图外。''';

final gugaSyntax =
    r'''## 语法
每图独立用 Markdown 围栏，首行 ```guga，末行 ```。只写组件语言，多根上下排列，围栏间变量独立。
<box gap={8}>内容</box> 或 <divider/>，区分大小写。
字符串用引号，其余属性用花括号，如 border={{size:1}}。
无值属性即 true。正文混排 **粗体**、`代码`、\(公式\) 和 {表达式}。
{@state x=2} 声明可变状态，初值只算一次。
{@const y=x*2} 声明派生值，按依赖重算。先声明再引用。
{#each items as item,i}<text>{i} {item.name}</text>{/each} 下标从 0 开始，可省略下标。
{#if x>1}多{:else if x===1}一{:else}无{/if} 可以嵌套。
bind:value={x} 双向绑定 state，onChange={v=>x=v} 接收新值。
onClick={()=>x=x+1} 只能给已声明的 state 赋值。
多次赋值如 onClick={()=>(x=1,k=0)}，从左到右执行。
表达式支持数字、字符串、模板字符串 `值 ${x}`、布尔、null、数组、对象、... 展开。
支持算术、比较、!、&&、||、??、?:、属性、下标与可选链，== 按 === 比较。
箭头函数只有表达式体，如 (v,i)=>v*i。没有语句、new、循环语句、原型、全局对象或 I/O。
内置 Math、Number、String、Array.from({length:n},(_,i)=>i)，Object.keys/values/entries。
数组支持 length、map filter reduce slice concat includes indexOf find findIndex some every join fill flat reverse sort，返回新值。
数和字符串支持 toFixed toString padStart split trim replace（字符串参数）。
尺寸用数、"24px" 或 "74%"，size 设宽高，gap 和 padding 用数。
radius 用数或 none sm md lg xl full。align 交叉轴、justify 主轴，支持 center。
row 用 spacer 占位，flex={1} 分余宽，wrap 换行。grid 用 columns 设列数。
字号 sm md lg xl 2xl，颜色 default secondary success danger warning surface-secondary surface-tertiary。
button 默认 solid，可选 outline 或 ghost，block 平分余宽。math 的 value 是 TeX 字符串。
图标名可用 '''
    '${gugaIconPaths.keys.join(" ")}'
    r'''。
list 的 marker 用 number、dot。connector 用 solid 连线、divider 分行、arrow 串流程，连续同 group 加括号。list-item 加 icon 为图标方块。
sequence 为 2–4 人时序图，messages 项为 [发送下标,接收下标,消息,颜色?,说明?]，从 0 起。
progress 显示 value/max，max 默认 100，showMax={false} 隐分母。before 双条或 target 给目标值，增量用浅色。callout 用 info、success、warning、danger。
横条和环图的 series 项用 {label,value,color?}，value 非负。环图加 percent 显示占比。横条默认量程取最大值，ranked 按增量降序。加 labels 切换分组柱图，1–16 个横轴标签，1–4 个系列各给等长非负 values 替代 value，点按查值。
slider 默认纯滑轨，有 label 才显示读数。marks 用 [{value:0,label:"起点"}]，options 用数组或 [{label,value}]。
自动布局可混用 <svg>。下列图自闭合，可绑派生值。
plot 的 x、y 是递增范围，默认 [-5,5]。curves 数组每项用单参箭头函数、{fn:函数} 或 {points:[[x,y],…]} 轨迹，后两种可加 color 和 fill:true 填至零线。断点用 null。marks 用 [[x,y,"短标签"]]，guides 用 {x:[值],y:[值]}。范围外的标注点和参考线不画。标签自动避让，过密时用引线、缩短或只留点。
plane 的 points 用 {A:[x,y],B:[x,y],…}。segments、vectors、lengths 是点名对数组，polygons 是点名数组的数组，circles 为 [[圆心名,半径]]，angles 为 [["A","B","C"]]，在 B 标小角。长度自动计算。
tiles 的 values 是等长行组成的二维数组，matrix 加括号，index 标下标。network 的 nodes 为短标签数组，edges 为下标对数组，directed 加箭头，tree 按父到子排树。两者下标从 0 起、网格按行计：highlight 为选中，pointer 为指针，from 为一或两个来源，result 为结果，focus 为焦点，pending 为未算出或已排除，tones 用 {下标:"颜色"}。单行 tiles 加 arcs 画 from 到 result 的递推弧线，边界不连线。
数据色含义固定：blue、purple 为两个来源或左右边界，green 结果，orange 当前焦点，red 错误或冲突，teal 第三类。当前步、选中项和结果必须标色。plot 的 marks 项与 guides 值可加颜色，如 [1,1,"P","green"]、[2,"orange"]；plane 的 segments、vectors、lengths 及 network 的 edges 项末尾可加颜色，plane 的 tones 用 {A:"green"}。SVG 图元和 text 的 color 也用这些名字。
SVG 的 viewBox 用 "0 0 340 180"，坐标向右向下增加，样式属性用 camelCase，g 的样式由子图元继承。
SVG 文字用 <text>，填充用 fill，描边用 stroke。数据用上述颜色名，仅 SVG 另支持 currentColor、hex、rgba() 和 none。arrow 的 from/to 与 label 的 at 用 [x,y]。
每图上限 600 节点、100000 步、调用深度 64、单个字面量 8000 字符、生成字符串 32000 字符。''';

const _compatibilityOnly = {
  'diagram',
  'vector',
  'geometry',
  'function_plot',
  'lookup',
  'graph',
};

// 部分兼容属性仅供读取旧消息，不推荐生成。
final handbookProperties = {
  for (final e in gugaComponentProperties.entries)
    if (!_compatibilityOnly.contains(e.key))
      e.key: e.value.difference({
        'flex',
        if (e.key == 'grid') ...['align', 'justify'],
        if (e.key == 'svg' || e.key == 'g') ...['x', 'y', 'dx', 'dy'],
        if (e.key == 'svg' || e.key == 'marker') 'transform',
        if (e.key == 'marker') ...['markerStart', 'markerEnd'],
        if (e.key == 'math') ...['tex', 'vars', 'display'],
      }),
};

String _compact(Set<String> fields) {
  final names = {...fields};
  for (final group in gugaAttributeGroups.entries) {
    final keys = group.value.split(' ');
    if (names.containsAll(keys)) {
      names
        ..removeAll(keys)
        ..add(group.key);
    }
  }
  return names.isEmpty ? '—' : names.join(' ');
}

final _reference = [
  _principles,
  '',
  gugaSyntax,
  '',
  '## 已注册组件',
  'row 的直接子组件通用 flex。下表属性组须展开写',
  for (final group in gugaAttributeGroups.entries)
    '- ${group.key} = ${group.value}',
  '',
  '名称 | 属性 | 用途',
  '--- | --- | ---',
  for (final entry in handbookProperties.entries)
    '${entry.key} | ${_compact(entry.value)} | ${gugaComponentUses[entry.key]!}',
].join('\n');

const _examples = r'''## 结构示例

递推如 {@state i=2}<tiles values={[[1,1,2,3,5]]} index arcs from={[i-1,i-2]} result={i} pending={i<4?[4]:[]}/><stepper min={2} max={4} bind:value={i}/>

函数交点可用 <plot x={[-3,3]} curves={[x=>x*x,x=>1/x]} marks={[[1,1,"P"]]}/>
阶段成果用 <list-item icon="brain" tone="blue" label="年代" title="阶段">说明</list-item>。分隔列表里去掉 icon，label 配 tone 作大字左标，current 标当前版本。
流程中可放 text 原话、list-item 节点、grid 分叉。时序如 <sequence actors={["浏览器","服务器"]} messages={[[0,1,"请求"],[1,0,"应答","green"]]}/>

### 步进联动，观察橙色焦点与前缀和同步变化
```guga
{@const a=[2,4,1]}{@state i=0}
<tiles values={[a]} focus={i} index/>
<text>前缀和 {a.slice(0,i+1).reduce((s,v)=>s+v,0)}</text>
<stepper min={0} max={a.length-1} bind:value={i}/>
```

### 同量程比较
调通过数观察读数。已知总数用总数做分母。横条比较同一时刻的大小可省略 max。比较多帧时取覆盖各帧的最小共同上限，避免轨道大半留空或每帧比例不同。
```guga
{@state n=8}
<slider label="通过" min={0} max={12} bind:value={n}/>
<progress label="通过数" before={3} value={n} max={12}/>
<metric label="通过率" value={100*n/12} digits={1} unit="%"/>
<callout inline tone={n===12?"success":"info"} value={n===12?"全部通过":"仍有项目待核对"}/>
```

### 打卡与重置
```guga
{@state a=[false,false,false,false,false]}
{#each ["阅读","听力","高数","物理","编程"] as s,i}
<checkbox label={s} value={a[i]} onChange={v=>a=a.map((x,j)=>j===i?v:x)}/>
{/each}
{@const n=a.filter(x=>x).length}
<text>完成 {n}/5 · {n*20}%</text>
<button onClick={()=>a=a.fill(false)}>重置</button>
```

并排看两组变化用 <bar_chart labels={["甲","乙"]} series={[{label:"之前",values:[5,6]},{label:"现在",values:[7,9]}]}/>。点按其中一组读数。

### 路线图
```guga
<list connector="arrow" marker="number">
<list-item group="网络" tone="blue" title="查址" tag="DNS">域名转为 IP</list-item>
<list-item group="网络" tone="blue" title="连接">建立安全通道</list-item>
<list-item tone="green" title="请求">发送 HTTP 请求</list-item>
</list>
```''';

/// 不含日期、用户数据、技能或本轮意图，始终置于系统消息开头。
final gugaHandbook = '$_reference\n\n$_examples';
// 窗口连组件表和必要的历史都容不下时，仍保留同一语言的核心语法。
final gugaHandbookCore =
    '# 咕嘎图解手册\n${gugaSyntax.split('\n').take(12).join('\n')}\n'
    '组件：${handbookProperties.keys.join(" ")}。每图独立，SVG 画布宽约 340，给文字留边距。';
String get gugaHandbookWithoutExamples => _reference;

/// L1 只能从固定版本中选择。L2 只含决策原则，所有本轮资料和授权都在 L3。
enum HandbookLevel {
  full,
  reference,
  core;

  String compose(String capabilities) {
    final prefix = switch (this) {
      full => gugaHandbook,
      reference => gugaHandbookWithoutExamples,
      core => gugaHandbookCore,
    };
    return '$prefix\n$gugaAnswerStrategy\n$capabilities';
  }
}
