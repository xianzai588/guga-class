import 'guga_lang.dart';

const gugaAnswerStrategy = '''先判断用户要解决什么，找出最难理解或最容易误读的一步。按问题决定深度，换话题时重新选择篇幅和形式。
带范围标注的偏好只在问题属于该范围时遵循，其余情况忽略。
单个知识点只给名称时，从入门直觉和用途讲起，结合小例子说明关键步骤、成立条件和常见误区，最后归纳。
一句能说清或要求纯文字时直接回答。关系、位置或对比难以看清时用静态图。只有改变参数或逐步操作能揭示难点时才用交互演示，说明操作与观察点。不要加无信息量的装饰卡片。
交付前核对双轴是否误用同一变量、箭头起终点、单位和初始读数与正文是否一致。检查参数极值，曲线不能超出绘图区。每个围栏首帧都要有可见元素，不能只写声明。仅用手册语法，不用 JavaScript 专有语句或库。''';

const _principles = r'''# 咕嘎图解手册

## 回答与用图
1. 文字建立直觉，图放在对应段落，图后解释现象。
2. 可配多张小图。用步进展示关键状态，用滑杆或切换控件比较参数，联动画面与读数。静态内容不加控件。
3. 正文只提图中已有的控件与读数。
4. 用表达式从原始数据计算数字，避免手写结论。核对两轴变量、刻度、单位及正文读数。
5. 优先用用户数据。
6. 寒暄、简单事实或要求纯文字时不画图。
7. 容器、标题、按钮不着色，分组用 card 或 border。数据只用语义色，对照 gray、当前值 blue。图标仅作点缀，每卡至多一个。SVG 文字优先 currentColor，确保深浅色对比度。
8. 手机竖屏内容约宽 340，SVG viewBox 宽取 320–360。给标签留边距，连线避开文字，长说明放在图外。''';

final gugaSyntax =
    r'''## 语法
每张图写成独立的 Markdown 代码块，起始行是 ```guga，结束行是 ```。
围栏里只写组件语言。多个根节点自上而下排列，围栏之间不共享变量。
标签用 <box gap={8}>内容</box> 或 <divider/>，名称与属性区分大小写。
字符串属性加引号，数字、布尔、对象和计算用花括号，如 border={{size:1}}。
无值属性等于 true。正文可混排 **粗体**、`代码`、\(公式\) 和 {表达式}。
{@state x=2} 声明可变状态，初值只算一次。
{@const y=x*2} 声明派生值，按依赖重算。先声明再引用。
{#each items as item,i}<text>{i} {item.name}</text>{/each} 下标从 0 开始，可省略下标。
{#if x>1}多{:else if x===1}一{:else}无{/if} 可以嵌套。
bind:value={x} 双向绑定 state，onChange={v=>x=v} 接收新值。
onClick={()=>x=x+1} 只能给已声明的 state 赋值。
事件中多次赋值用括号和逗号，如 onClick={()=>(x=1,k=0)}，从左到右执行。
表达式支持数字、字符串、模板字符串 `值 ${x}`、布尔、null、数组、对象、... 展开。
支持算术、比较、!、&&、||、??、?:、属性、下标与可选链，== 按 === 比较。
箭头函数只有表达式体，如 (v,i)=>v*i。没有语句、new、循环语句、原型、全局对象或 I/O。
内置 Math、Number、String、Array.from({length:n},(_,i)=>i)、Object.keys/values/entries。
数组支持 length、map filter reduce slice concat includes indexOf find findIndex some every join fill flat reverse sort，返回新值。
数字和字符串支持 toFixed toString padStart split trim replace，replace 用字符串参数。
尺寸用数值、"24px" 或 "74%"，size 同时设宽高。gap 和 padding 用数值。
radius 可用数字或 none sm md lg xl full。align 对齐交叉轴，justify 对齐主轴，支持 center。
row 中 spacer 占空白，flex={1} 分配余宽，wrap 可换行。grid 的 columns 为列数。
字号 sm md lg xl 2xl，颜色 default secondary success danger warning surface-secondary surface-tertiary。
button 默认 solid，可选 outline 或 ghost，block 平分余宽。math 的 value 是 TeX 字符串。
icon 的 name 和 grid-item 的 icon 可用 '''
    '${gugaIconPaths.keys.join(" ")}'
    r'''。
list 的 marker 可用 number、dot。connector 用 solid 连线、divider 分行、arrow 串流程（text 原话、list-item 框、grid 分叉）。分层用 <list-item title="核对" tag="本机">说明</list-item>，版本用 label 和 current。
progress 默认显示 value/max，max 默认 100。showMax={false} 隐去分母，加 before 画灰蓝双条。状态用 <callout inline tone="success" value="通过"/>，tone 还可选 danger、warning、info。
bar_chart 和 donut_chart 的 series 项用 {label,value,color}。bar_chart 加 labels 切换分组柱图，1–16 个横轴标签，1–4 个系列各给等长非负 values，color 可省，点按查值。
slider 默认纯滑轨，有 label 才显示读数。marks 用 [{value:0,label:"起点"}]，options 用数组或 [{label,value}]。
自动布局和自由 <svg> 可混用。下列图均为自闭合标签，属性可以绑定派生值。
plot 的 x、y 是递增范围，默认 [-5,5]。curves 数组每项用单参箭头函数、{fn:函数} 或 {points:[[x,y],…]} 轨迹，后两种可加 color 和 fill:true 填至零线。断点用 null。marks 用 [[x,y,"短标签"]]，guides 用 {x:[值],y:[值]}。范围外的标注点和参考线不画。标签自动避让，过密时用引线、缩短或只留点。
plane 的 points 用 {A:[x,y],B:[x,y],…}。segments、vectors、lengths 是点名对数组，polygons 是点名数组的数组，circles 为 [[圆心名,半径]]，angles 为 [["A","B","C"]]，在 B 标小角。长度自动计算。
tiles 的 values 是等长行组成的二维数组，matrix 加括号，index 标下标。network 的 nodes 为短标签数组，edges 为下标对数组，directed 加箭头，tree 按父到子排树。两者下标从 0 起、网格按行计：highlight 为选中，pointer 为指针，from 为一或两个来源，result 为结果，focus 为焦点，pending 为未算出或已排除，tones 用 {下标:"颜色"}。单行 tiles 加 arcs 画 from 到 result 的递推弧线，边界不连线。
数据色含义固定：blue、purple 为两个来源或左右边界，green 结果，orange 当前焦点，red 错误或冲突，teal 第三类。当前步、选中项和结果必须标色；只给数据上色，卡片、按钮、滑块不着色，每图至多四色。plot 的 marks 项与 guides 值可加颜色，如 [1,1,"P","green"]、[2,"orange"]；plane 的 segments、vectors、lengths 及 network 的 edges 项末尾可加颜色，plane 的 tones 用 {A:"green"}。SVG 图元和 text 的 color 也用这些名字。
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

自动坐标如 <plot x={[-3,3]} curves={[x=>x*x,x=>1/x]} marks={[[1,1,"P"]]}/>
递推如 {@state i=2}<tiles values={[[1,1,2,3,5]]} index arcs from={[i-1,i-2]} result={i} pending={i<4?[4]:[]}/><stepper min={2} max={4} bind:value={i}/>

### 共用步骤下标，焦点与读数同步
```guga
{@const a=[2,4,1]}
{@state i=0}
<tiles values={[a]} focus={i} index/>
<text>第 {i+1} 步，当前值 {a[i]}，前缀和 {a.slice(0,i+1).reduce((s,v)=>s+v,0)}</text>
<stepper min={0} max={a.length-1} bind:value={i}/>
<button variant="outline" onClick={()=>i=0}><icon name="rotate-ccw"/>重置</button>
```

### 共用分母，调节通过数观察进度与剩余量
```guga
{@state n=8}
<slider label="通过" min={0} max={12} bind:value={n}/>
<progress label="上次" value={3} max={12} color="gray"/>
<progress label="本次" value={n} max={12}/>
<grid><metric label="通过率" value={100*n/12} digits={1} unit="%"/><metric label="未通过" value={12-n}/></grid>
<callout inline tone={n===12?"success":"info"} value={n===12?"全部通过":"还有项目待核对"}/>
<caption>两次各检查十二项。通过率只反映这批样本。</caption>
```

### 原话、流程与分叉。居中短格省略 title
```guga
<list connector="arrow">
  <text>我学算法用 C++，分析数据时用 Python。</text>
  <list-item>从原话识别编程语言偏好</list-item>
  <list-item>核对每种偏好的适用场景</list-item>
  <grid>
    <grid-item icon="code" title="算法">用 C++</grid-item>
    <grid-item icon="chart" title="分析">用 Python</grid-item>
  </grid>
</list>
<caption>学算法时优先用 C++ 举例，数据分析时沿用 Python。</caption>
```

### 同量程比较两版覆盖率及耗时
```guga
<list connector="divider">
  <list-item label="v1" title="原版">逐项读取</list-item>
  <list-item label="v2" current title="新版">合并读取</list-item>
</list>
<progress label="覆盖率" before={88} value={93} unit="%"/>
{@const old=[6,8]}{@const now=[4,7]}
<bar_chart unit="秒" labels={["甲","乙"]} series={[{label:"原版",values:old},{label:"新版",values:now}]}/>
<caption>点按任务名查看两版耗时。甲缩短 {old[0]-now[0]} 秒，乙缩短 {old[1]-now[1]} 秒。</caption>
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
