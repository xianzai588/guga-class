# 公开回归样本 M2-B 第一版

手工冻结的模拟输出。每题一对，仅表达方式不同，先 SVG 后高层组件。每份只生成一次，限 512 估算输出 token，无追加请求。刻意纳入手算边界错误和可正常绘制的对照。衡量交付前检查对这组输入的结果，不能外推真实模型的生成概率。L1 不判断数学等价性。

## 画出横纵轴和过原点的对角线，横纵范围均为正负 2
```guga
<svg viewBox="0 0 320 200"><line x1={10} x2={310} y1={100} y2={100}/><line x1={160} x2={160} y1={10} y2={190}/><line x1={10} x2={310} y1={190} y2={10} stroke="#2563eb"/></svg>
```
```guga
<plot x={[-2,2]} y={[-2,2]} curves={[x=>x]}/>
```

## 横轴从 -2 到 2，纵轴从 -3 到 3，画斜率可调的直线
```guga
{@state a=1}
<svg viewBox="0 0 320 180"><line x1={0} y1={90} x2={320} y2={90}/><line x1={160} x2={160} y2={180}/><line x1={0} y1={90+60*a} x2={320} y2={90-60*a} stroke="#2563eb"/></svg>
<slider min={0} max={3} bind:value={a}/>
```
```guga
{@state a=1}
<plot x={[-2,2]} y={[-3,3]} curves={[x=>a*x]}/>
<slider min={0} max={3} bind:value={a}/>
```

## 在 x 和 y 都限于正负 2 的窗口内画 x 的平方
```guga
<svg viewBox="0 0 320 200"><line y1={100} y2={100} x2={320}/><line x1={160} x2={160} y2={200}/><polyline points={Array.from({length:41},(_,i)=>[8*i,100-50*(i/10-2)**2])} stroke="currentColor"/></svg>
```
```guga
<plot x={[-2,2]} y={[-2,2]} curves={[x=>x*x]}/>
```

## 把 (1,1)、(2,3)、(4,2) 依次连成折线，标记终点 P
```guga
<svg viewBox="0 0 320 200"><polyline points="80,150 140,70 260,110"/><circle cx={260} cy={110} r={4}/><text x={270} y={100}>P</text></svg>
```
```guga
<plot x={[0,5]} y={[0,5]} curves={[{points:[[1,1],[2,3],[4,2]]}]} marks={[[4,2,"P"]]}/>
```

## 等比例画圆与向右的半径向量，标记圆心 O 和端点 R
```guga
<svg viewBox="0 0 260 200"><circle cx={120} cy={100} r={100} stroke="currentColor"/><arrow from={[120,100]} to={[220,100]}/><text x={110} y={92}>O</text><text x={226} y={92}>R</text></svg>
```
```guga
<plane points={{O:[0,0],R:[1,0]}} vectors={[["O","R"]]} circles={[["O",1]]}/>
```

## 画直角三角形 ABC，两直角边长 5 和 4，标顶点
```guga
<svg viewBox="0 0 300 200"><polygon points="20,180 270,180 270,-20" stroke="currentColor"/><text x={8} y={195}>A</text><text x={280} y={190}>B</text><text x={278} y={-24}>C</text></svg>
```
```guga
<plane points={{A:[0,0],B:[5,0],C:[5,4]}} polygons={[["A","B","C"]]}/>
```

## 一行四格依次显示 2、4、6、8，指针从首格步进到末格
```guga
{@state k=0}
<svg viewBox="0 0 320 80">{#each [2,4,6,8] as v,i}<rect x={8+80*i} y={30} width={76} height={40}/><text x={40+80*i} y={55}>{v}</text>{/each}<arrow from={[46+80*k,4]} to={[46+80*k,26]}/></svg>
<stepper max={3} bind:value={k}/>
```
```guga
{@state k=0}
<tiles values={[[2,4,6,8]]} pointer={k}/>
<stepper max={3} bind:value={k}/>
```

## 把根节点 A 与左右两个孩子 B、C 相连
```guga
<svg viewBox="0 0 300 140"><line x1={150} y1={35} x2={70} y2={106}/><line x1={150} y1={35} x2={230} y2={106}/><text x={144} y={26}>A</text><text x={64} y={125}>B</text><text x={224} y={125}>C</text></svg>
```
```guga
<network nodes={["A","B","C"]} edges={[[0,1],[0,2]]} tree/>
```
