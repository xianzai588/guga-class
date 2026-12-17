import 'guga_lang.dart';

const gugaAnswerStrategy = '''先判断用户要解决什么，找出最难理解或最容易误读的一步。按问题决定深度，换话题时重新选择篇幅和形式。
带范围标注的偏好只在问题属于该范围时遵循，其余情况忽略。
单个知识点只给名称时，从入门直觉和用途讲起，结合小例子说明关键步骤、成立条件和常见误区，最后归纳。
一句能说清或要求纯文字时直接回答。关系、位置或对比难以看清时用静态图。只有改变参数或逐步操作能揭示难点时才用交互演示，说明操作与观察点。不要加无信息量的装饰卡片。
交付前核对双轴是否误用同一变量、箭头起终点、单位和初始读数与正文是否一致。检查参数极值，曲线不能超出绘图区。每个围栏首帧都要有可见元素，不能只写声明。仅用手册语法，不用 JavaScript 专有语句或库。''';

const _principles = r'''# 咕嘎图解手册

## 回答与用图
1. 先用文字建立直觉，把图放在对应段落，图后解释观察到的现象。
2. 可以配多张小图。演示先后顺序时用步进展示关键状态，比较参数时让滑杆或切换控件联动画面与读数。静态内容不加控件。
3. 正文只提图里真实存在的控件和读数。
4. 让表达式从原始数据计算图中数字，避免手写结论。核对横纵轴各自的变量、刻度和单位，确保正文与图中读数一致。
5. 优先使用用户给的数据。
6. 寒暄、简单事实或要求纯文字时不画图。
7. 颜色优先语义 token，SVG 文字优先用 currentColor，确保深浅色模式都有足够对比度。
8. 手机竖屏内容约宽 340，SVG viewBox 宽取 320–360。给标签留边距，连线避开文字，长说明放在图外。''';

const gugaSyntax = r'''## 语法
每张图写成独立的 Markdown 代码块，起始行是 ```guga，结束行是 ```。
围栏里只写组件语言。多个根节点自上而下排列，围栏之间不共享变量。
标签用 <box gap={8}>内容</box> 或 <divider/>，名称与属性区分大小写。
字符串属性加引号，数字、布尔、对象和计算用花括号，如 border={{size:1,color:"blue"}}。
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
button 默认 solid，可选 outline 或 ghost，block 平分余宽。icon 可用 rotate-ccw chevron-left chevron-right check plus minus。
list 可设 marker="number" 或 "dot"、connector="solid"。math 的 value 是 TeX 字符串。
slider 默认纯滑轨，有 label 才显示读数。marks 用 [{value:0,label:"起点"}]，options 用数组或 [{label,value}]。
自动布局和自由 <svg> 可混用。下列图均为自闭合标签，属性可以绑定派生值。
plot 的 x、y 是递增范围，默认 [-5,5]。curves 数组每项用单参箭头函数、{fn:函数} 或 {points:[[x,y],…]} 轨迹，后两种可加 color 和 fill:true 填至零线。断点用 null。marks 用 [[x,y,"短标签"]]，guides 用 {x:[值],y:[值]}。范围外的标注点和参考线不画。标签自动避让，过密时用引线、缩短或只留点。
如 <plot x={[-3,3]} curves={[x=>x*x,x=>1/x]} marks={[[1,1,"P"]]}/>
plane 的 points 用 {A:[x,y],B:[x,y],…}。segments、vectors、lengths 是点名对数组，polygons 是点名数组的数组，circles 为 [[圆心名,半径]]，angles 为 [["A","B","C"]]，在 B 标小角。长度自动计算。
tiles 的 values 是等长行组成的二维数组，matrix 加括号，index 标下标。network 的 nodes 为短标签数组，edges 为下标对数组，directed 加箭头，tree 按父到子排树。两者下标从 0 起、网格按行计：highlight 为选中，pointer 为指针，from 为一或两个来源，result 为结果，focus 为焦点，pending 为未算出或已排除，tones 用 {下标:"颜色"}。单行 tiles 加 arcs 画 from 到 result 的递推弧线，边界不连线。
如 {@state i=2}<tiles values={[[1,1,2,3,5]]} index arcs from={[i-1,i-2]} result={i} pending={i<4?[4]:[]}/><stepper min={2} max={4} bind:value={i}/>
数据色含义固定：blue、purple 为两个来源或左右边界，green 结果，orange 当前焦点，red 错误或冲突，teal 第三类。当前步、选中项和结果必须标色；只给数据上色，卡片、按钮、滑块不着色，每图至多四色。plot 的 marks 项与 guides 值可加颜色，如 [1,1,"P","green"]、[2,"orange"]；plane 的 segments、vectors、lengths 及 network 的 edges 项末尾可加颜色，plane 的 tones 用 {A:"green"}。SVG 图元和 text 的 color 也用这些名字。
SVG 的 viewBox 用 "0 0 340 180"，坐标向右向下增加，样式属性用 camelCase，g 的样式由子图元继承。
SVG 文字用 <text>，填充色用 fill，描边用 stroke。数据用上述颜色名，另可用 currentColor、hex、rgba() 和 none。arrow 的 from/to 与 label 的 at 用 [x,y]。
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
  'row 的直接子组件通用 flex。SVG 属性组如下',
  for (final group in gugaAttributeGroups.entries)
    '- ${group.key} = ${group.value}',
  '',
  '名称 | 属性 | 用途',
  '--- | --- | ---',
  for (final entry in handbookProperties.entries)
    '${entry.key} | ${_compact(entry.value)} | ${gugaComponentUses[entry.key]!}',
].join('\n');

const _examples = r'''## 结构示例

### 预先列出各帧，共用一个步骤下标
```guga
{@const steps=[{values:[2,4,1],at:0},{values:[2,4,1],at:1},{values:[2,4,1],at:2}]}
{@state idx=0}
{@const frame=steps[idx]}
<card gap={8}>
  <title>第 {idx+1} / {steps.length} 帧</title>
  <grid columns={3} gap={6}>
    {#each frame.values as v,i}
      <box background={i===frame.at?"#2563eb":"surface-secondary"} radius="md" padding={10} align="center">{v}</box>
    {/each}
  </grid>
  <text>当前值 {frame.values[frame.at]}</text>
  <slider min={0} max={steps.length-1} step={1} bind:value={idx}/>
  <row>
    <button block variant="outline" disabled={idx===0} onClick={()=>idx=idx-1}>上一步</button>
    <button block disabled={idx===steps.length-1} onClick={()=>idx=idx+1}>下一步</button>
  </row>
</card>
```

### 一个参数同时驱动图形和读数
```guga
{@state p=40}
{@const x=20+3*p}
<card gap={8}>
  <svg viewBox="0 0 340 80" width="100%">
    <line x1={20} y1={40} x2={320} y2={40} stroke="currentColor" opacity={0.3}/>
    <circle cx={x} cy={40} r={9} fill="#3b82f6"/>
  </svg>
  <slider label="位置" min={0} max={100} step={1} unit="%" bind:value={p}/>
  <metric label="横坐标" value={x}/>
</card>
```

### 静态结构和图例共用颜色
```guga
{@const colors=["#3b82f6","#f97316"]}
<box border radius="lg" padding={12} gap={8}>
  <svg viewBox="0 0 340 110">
    <g stroke="currentColor" opacity={0.6}>
      <path d="M60 80 L170 24 L280 80 Z" fill="none"/>
    </g>
    {#each [[60,80],[170,24],[280,80]] as point,i}
      <circle cx={point[0]} cy={point[1]} r={12} fill={colors[i%2]}/>
    {/each}
  </svg>
  <row justify="center" gap={12}>
    {#each ["外侧","中心"] as name,i}
      <box size="10px" radius="full" background={colors[i]}/><caption>{name}</caption>
    {/each}
  </row>
</box>
```

### 用同一个分母比较两组数据
```guga
{@const total=80}
<card gap={8}>
  {#each [52,36] as count,i}
    {@const pct=Math.round(100*count/total)}
    <row><text>{["甲","乙"][i]}</text><spacer/><title>{pct}%</title></row>
    <box height="18px" radius="sm" clip background="surface-secondary">
      <box width={pct+"%"} height="18px" background={["#3b82f6","#16a34a"][i]}/>
    </box>
  {/each}
</card>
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
