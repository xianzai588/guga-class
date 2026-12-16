/// 前两段来自方案，接着四段为兼容用例，随后三段展示布局与绘图。
const gugaPreviewExamples = <({String name, String source})>[
  (
    name: '网格与步进',
    source: r'''
{@state m = 4}
{@state n = 4}
{@state k = 0}
{@const dp = Array.from({length: m}, (_, i) => Array.from({length: n}, (_, j) =>
    Math.round(Array.from({length: i}, (_, t) => (j + t + 1) / (t + 1)).reduce((a, b) => a * b, 1))))}
{@const r = Math.floor(k / n)}
{@const c = k % n}
<card title="动态规划 · 网格路径" subtitle="从左上角出发，每次只能向右或向下">
  <slider label="行数" bind:value={m} min={2} max={5} onChange={() => k = 0}/>
  <slider label="列数" bind:value={n} min={2} max={5} onChange={() => k = 0}/>
  <svg viewBox="0 0 340 240">
    {#each dp as row, i}
      {#each row as v, j}
        <rect x={20 + j * 76} y={10 + i * 56} width="68" height="48" rx="6"
              fill={i == r && j == c ? "green" : (i == r - 1 && j == c) || (i == r && j == c - 1) ? "blue" : "gray"}
              opacity={i * n + j <= k ? 0.25 : 0.06}/>
        <text x={54 + j * 76} y={34 + i * 56}>{i * n + j <= k ? v : "?"}</text>
      {/each}
    {/each}
  </svg>
  {#if r == 0 || c == 0}
    <math value={`dp[${r}][${c}] = 1`}/>
  {:else}
    <math value={`dp[${r}][${c}] = dp[${r-1}][${c}] + dp[${r}][${c-1}] = ${dp[r-1][c]} + ${dp[r][c-1]} = ${dp[r][c]}`}/>
  {/if}
  <stepper label={`第 ${k + 1} / ${m * n} 个状态`} bind:value={k} min={0} max={m * n - 1}/>
</card>
''',
  ),
  (
    name: '坐标与读数',
    source: r'''
{@state F1 = 20}
{@state L1 = 2}
{@state L2 = 3}
{@const F2 = F1 * L1 / L2}
<card title="杠杆平衡">
  <svg viewBox="0 0 340 150">
    <rect x="10" y="80" width="320" height="8" rx="3" fill="gray"/>
    <polygon points="157,120 170,88 183,120" fill="gray" opacity="0.4"/>
    <arrow from={[170 - L1 * 30, 25]} to={[170 - L1 * 30, 76]} color="blue" label={`${F1} N`}/>
    <arrow from={[170 + L2 * 30, 25]} to={[170 + L2 * 30, 76]} color="green" label={`${F2.toFixed(1)} N`}/>
  </svg>
  <slider label="左侧作用力" unit="N" bind:value={F1} min={5} max={50} step={5}/>
  <slider label="左侧力臂" unit="m" bind:value={L1} min={1} max={5} step={0.5}/>
  <slider label="右侧力臂" unit="m" bind:value={L2} min={1} max={5} step={0.5}/>
  <grid columns={2}>
    <metric label="左侧力矩" value={F1 * L1} unit="N·m"/>
    <metric label="平衡所需力" value={F2} unit="N" digits={2} color="green"/>
  </grid>
  <math value={`F_2 = \\frac{F_1 L_1}{L_2} = \\frac{${F1} \\times ${L1}}{${L2}}`}/>
</card>
''',
  ),
  (
    name: '序列与操作',
    source: r'''
{@const a = [3,1,4,2,5]}
{@const steps = [{i:-1,s:[],ans:[null,null,null,null,null],msg:"初始状态，栈为空。"},{i:0,s:[0],ans:[null,null,null,null,null],msg:"3 直接入栈。"},{i:2,s:[2],ans:[4,4,null,null,null],msg:"集合 {1} 被弹出。"}]}
{@state idx = 0}
{@const st = steps[idx]}
<card gap={3}>
  <row align="center">**单调栈执行过程**<spacer/><caption>{idx}/{steps.length-1} 步</caption></row>
  <grid columns={5} gap={1}>
    {#each a as v,i}
      <grid-item>
        <box background={st.i===i?"#2563eb":st.s.includes(i)?"surface-tertiary":"surface-secondary"}><title>{v}</title></box>
      </grid-item>
    {/each}
  </grid>
  <svg viewBox="0 0 320 155">
    {#each st.s as j,k}
      <rect x="35" y={115-k*28} width="90" height="24"/>
      <text x="80" y={132-k*28}>{a[j]}</text>
      {#if k===st.s.length-1}<text x="140" y={131-k*28}>栈顶</text>{/if}
    {/each}
    {#if st.s.length===0}<text x="80" y="86">空栈</text>{/if}
    <text x="243" y="70">{a[st.i]??"—"}</text>
  </svg>
  {#each st.ans as v}<title color={v===null?"secondary":"success"}>{v??"?"}</title>{/each}
  <box minHeight={66}>{st.msg}</box>
  <slider min={0} max={2} step={1} bind:value={idx}/>
  <button onClick={() => idx = 0}><icon name="rotate-ccw"/></button>
  <button disabled={idx===0} onClick={() => idx = Math.max(0, idx-1)}>上一步</button>
  <button disabled={idx===2} onClick={() => idx = Math.min(2, idx+1)}>下一步 <icon name="chevron-right"/></button>
</card>
''',
  ),
  (
    name: '曲线路径',
    source: r'''
<svg viewBox="0 0 340 205">
  {#each [0,0.25,0.5,0.75,1] as v}<line y1={165-v*140}/><text>{Math.round(v*100)}%</text>{/each}
  <path d={"M"+Array.from({length:91},(_,i)=>`${37+i*3.1},${165-140*Math.sin(i*Math.PI/90)}`).join(" L")}/>
  {#each [0,15,30,45,60,75,90] as a}<circle cx={37+a*3.1} r={a===45?4.8:3} fill={a===45?"#16a34a":"#3b82f6"}/>{/each}
</svg>
''',
  ),
  (
    name: '分组与公式',
    source: r'''
{@state step = 4}
{@const vals = [1,1,2,3,5,8,13,21]}
<svg viewBox="0 0 240 210">
  {#each [[55,65,100,32],[100,32,200,32]] as e}<line x1={e[0]} y1={e[1]} x2={e[2]} y2={e[3]}/>{/each}
  {#each Array.from({length:4}) as _,i}
    {#each Array.from({length:6}) as _,j}
      <rect x={5+j*12} y={5+i*12} fill={j<=i+2?"#16a34a":"#94a3b8"}/>
    {/each}
  {/each}
  <g fill="white" fontSize="11"><text x="105">α-Fe（BCC）</text></g>
</svg>
<box border={{size:1,color:step>3?"#2563eb":"transparent"}} background="rgba(150,150,150,0.15)"/>
<math block value={`dp[${step}]=dp[${step-1}]+dp[${step-2}]=${vals[step-1]}+${vals[step-2]}=${vals[step]}`}/>
<slider min={2} max={7} bind:value={step} marks={[{value:2,label:"2"},{value:7,label:"7"}]}/>
''',
  ),
  (
    name: '组合赋值',
    source: r'''
{@state m = 5}
{@state k = 3}
<text>{m}-{k}</text>
<button onClick={() => (m = 4, k = 0)}>重置</button>
''',
  ),
  (
    name: '斜向投影与图例',
    source: r'''
<card title="分层结构" subtitle="三层节点 · 斜向投影">
  {@const pt=(i,j,k)=>[164+(i-j)*55,122+(i+j)*19-k*50]}
  <svg viewBox="0 0 328 218">
    <polygon points="164,113 294,165 164,217 34,165" fill="surface-secondary"/>
    {#each [0,1,2] as k}
      <g stroke="secondary" strokeWidth="1.1" opacity={0.42+k*0.16}>
        {#each [0,1,2] as i}
          <line x1={pt(i,0,k)[0]} y1={pt(i,0,k)[1]} x2={pt(i,2,k)[0]} y2={pt(i,2,k)[1]}/>
          <line x1={pt(0,i,k)[0]} y1={pt(0,i,k)[1]} x2={pt(2,i,k)[0]} y2={pt(2,i,k)[1]}/>
          {#if k<2}{#each [0,1,2] as j}
            <line x1={pt(i,j,k)[0]} y1={pt(i,j,k)[1]} x2={pt(i,j,k)[0]} y2={pt(i,j,k+1)[1]} strokeDasharray="3 3"/>
          {/each}{/if}
        {/each}
      </g>
      {#each [0,1,2] as i}{#each [0,1,2] as j}
        {@const p=pt(i,j,k)}
        <circle cx={p[0]} cy={p[1]} r="7" fill={["#8695ad","#3478d4","#159477"][k]}/>
        <circle cx={p[0]-2} cy={p[1]-2} r="2.4" fill="rgba(255,255,255,0.55)"/>
      {/each}{/each}
    {/each}
  </svg>
  <row justify="between">
    {#each ["底层","中层","顶层"] as name,i}
      <row gap={6}><box size={10} radius={5} background={["#8695ad","#3478d4","#159477"][i]}/><caption>{name}</caption></row>
    {/each}
  </row>
</card>
''',
  ),
  (
    name: '色条对比',
    source: r'''
<card title="分组对比" subtitle="同一刻度下的三组样本" gap={16}>
  {#each [{name:"甲组",v:83,c:"blue"},{name:"乙组",v:64,c:"green"},{name:"丙组",v:42,c:"purple"}] as item}
    <col gap={6}>
      <row align="center"><text weight="medium">{item.name}</text><spacer/><title tabularNums>{item.v}%</title></row>
      <row height={12} radius={6} clip background="surface-secondary">
        <box flex={item.v} height={12} radius={6} background={item.c}/><spacer flex={100-item.v}/>
      </row>
    </col>
  {/each}
  <divider/><caption>每条色带的完整宽度代表 100%。</caption>
</card>
''',
  ),
  (
    name: '编号连线与小图',
    source: r'''
<card title="图形的三个阶段">
  <list marker="number" connector="solid" gap={22}>
    {#each ["定位","连接","闭合"] as name,i}
      <list-item>
        <row align="center" gap={12}>
          <col flex={1} gap={3}><title>{name}</title><caption>{["标记四个顶点","依次连接相邻的点","将终点与起点相连"][i]}</caption></col>
          <svg width={72} height={54} viewBox="0 0 72 54">
            {#if i>0}<path d={i==1?"M10 43 L22 11 L62 11 L50 43":"M10 43 L22 11 L62 11 L50 43 Z"} fill={i==1?"none":"rgba(20,148,120,0.16)"} stroke="green" strokeWidth={2}/>{/if}
            {#each [[10,43],[22,11],[62,11],[50,43]] as p}<circle cx={p[0]} cy={p[1]} r="3.4" fill="green"/>{/each}
          </svg>
        </row>
      </list-item>
    {/each}
  </list>
</card>
''',
  ),
  (
    name: '网页端写法兼容样例 · stack',
    source: r'''
{@const a=[3,1,4,2,5]}
{@const steps=[{i:-1,s:[],ans:[null,null,null,null,null],msg:"初始状态，栈为空。"}, {i:0,s:[0],ans:[null,null,null,null,null],msg:"3 直接入栈。"}, {i:1,s:[0,1],ans:[null,null,null,null,null],msg:"1 小于栈顶 3，满足递减条件，直接入栈。"}, {i:2,s:[2],ans:[4,4,null,null,null],msg:"4 大于栈顶 1，弹出 1；4 又大于 3，弹出 3。两者的答案都是 4，最后将 4 入栈。"}, {i:3,s:[2,3],ans:[4,4,null,null,null],msg:"2 小于栈顶 4，直接入栈。"}, {i:4,s:[4],ans:[4,4,5,5,null],msg:"5 大于 2 和 4，依次弹出，记录答案为 5。"}, {i:5,s:[4],ans:[4,4,5,5,-1],msg:"遍历结束，栈中剩余的元素没有找到更大的元素，答案为 -1。"}]}
{@state idx=3}
{@const st=steps[idx]}
<card gap={3}>
  <row align="center">
    **单调栈执行过程**
    <spacer/>
    <caption>{idx}/{steps.length-1} 步</caption>
  </row>
  <caption>原数组</caption>
  <grid columns={5} gap={1}>
    {#each a as v,i}
      <grid-item>
        <box background={st.i===i?"#2563eb":st.s.includes(i)?"surface-tertiary":"surface-secondary"} radius="md" padding={3} align="center">
          <title color={st.i===i?"#ffffff":"default"} size="lg">{v}</title>
        </box>
        <caption textAlign="center">{i}</caption>
      </grid-item>
    {/each}
  </grid>
  <svg viewBox="0 0 320 155" width="100%">
    <text x="80" y="15" textAnchor="middle" fontSize="11" fill="currentColor">当前栈</text>
    <path d="M30 24 V143 H130 V24" fill="none" stroke="currentColor" strokeWidth="1.5"/>
    {#each st.s as j,k}
      <rect x="35" y={115-k*28} width="90" height="24" rx="4" fill="#3b82f6" fillOpacity=".18" stroke="#3b82f6"/>
      <text x="80" y={132-k*28} textAnchor="middle" fontSize="13" fill="currentColor">{a[j]}</text>
      {#if k===st.s.length-1}<text x="140" y={131-k*28} fontSize="10" fill="currentColor">栈顶</text>{/if}
    {/each}
    {#if st.s.length===0}<text x="80" y="86" textAnchor="middle" fontSize="12" fill="#888888">空栈</text>{/if}
    <text x="243" y="20" textAnchor="middle" fontSize="11" fill="currentColor">当前遍历元素</text>
    <rect x="215" y="40" width="56" height="48" rx="6" fill="#2563eb" fillOpacity=".12" stroke="#2563eb" strokeDasharray="4 3"/>
    <text x="243" y="70" textAnchor="middle" fontSize="23" fill="currentColor">{a[st.i]??"—"}</text>
  </svg>
  <caption>答案数组</caption>
  <grid columns={5} gap={1}>
    {#each st.ans as v}
      <grid-item>
        <box background={v===null?"surface-secondary":"rgba(22,163,74,0.12)"} radius="md" padding={2} align="center">
          <title size="lg" color={v===null?"secondary":"success"}>{v??"?"}</title>
        </box>
      </grid-item>
    {/each}
  </grid>
  <box minHeight={66}>
    {st.msg}
  </box>
  <slider min={0} max={6} step={1} bind:value={idx}/>
  <row>
    <button color="secondary" variant="outline" onClick={()=>idx=0}><icon name="rotate-ccw"/></button>
    <button block color="secondary" variant="outline" disabled={idx===0} onClick={()=>idx=Math.max(0,idx-1)}>上一步</button>
    <button block disabled={idx===6} onClick={()=>idx=Math.min(6,idx+1)}>下一步 <icon name="chevron-right"/></button>
  </row>
</card>
''',
  ),
  (
    name: '网页端写法兼容样例 · dp',
    source: r'''
{@state step=4}
{@const vals=[1,1,2,3,5,8,13,21]}
<card gap={3}>
  <row align="center">
    <text weight="medium">状态转移演示</text>
    <spacer/>
    <caption>i = {step}</caption>
  </row>
  <grid columns={8} gap={1}>
    {#each vals as v,i}
      <grid-item>
        <col align="center" gap={1}>
          <caption>{i}</caption>
          <box height="42px" radius="md" align="center" justify="center" background={i===step?"#2563eb":i===step-1||i===step-2?"#16a34a20":"surface-tertiary"} border={{size:1,color:i===step?"#2563eb":i===step-1||i===step-2?"#16a34a":"transparent"}}>
            <title size="lg" color={i===step?"#ffffff":i===step-1||i===step-2?"#16a34a":"default"}>{i<=step?v:"?"}</title>
          </box>
        </col>
      </grid-item>
    {/each}
  </grid>
  <math block value={`dp[${step}]=dp[${step-1}]+dp[${step-2}]=${vals[step-1]}+${vals[step-2]}=${vals[step]}`}/>
  <slider min={2} max={7} step={1} bind:value={step} marks={[{value:2,label:"2"},{value:7,label:"7"}]}/>
  <row>
    <button color="secondary" variant="outline" disabled={step<=2} onClick={()=>step=step-1}><icon name="chevron-left"/>上一步</button>
    <spacer/>
    <button color="secondary" variant="outline" disabled={step>=7} onClick={()=>step=step+1}>下一步<icon name="chevron-right"/></button>
  </row>
  <caption>绿色表示依赖的旧状态，蓝色表示正在计算的状态。</caption>
</card>
''',
  ),
  (
    name: '网页端写法兼容样例 · stairs',
    source: r'''
<box border radius="lg" padding={3} gap={2}>
  <svg viewBox="0 0 340 180" width="100%">
    {#each Array.from({length:6}) as _,i}
      <rect x={20+i*49} y={150-i*24} width="49" height={15+i*24} fill="#94a3b8" fillOpacity={0.16} stroke="#94a3b8" strokeWidth="1"/>
      <text x={44+i*49} y={143-i*24} fontSize="12" fill="currentColor" textAnchor="middle">{i}</text>
    {/each}
    <path d="M 191 78 Q 219 32 240 54" stroke="#16a34a" strokeWidth="2.5" fill="none" strokeDasharray="4 3"/>
    <path d="M 231 51 L 240 54 L 239 44" stroke="#16a34a" strokeWidth="2.5" fill="none"/>
    <path d="M 191 78 Q 235 -4 289 30" stroke="#3b82f6" strokeWidth="2.5" fill="none"/>
    <path d="M 280 30 L 289 30 L 285 21" stroke="#3b82f6" strokeWidth="2.5" fill="none"/>
    <circle cx="191" cy="78" r="4" fill="currentColor"/>
    <text x="210" y="47" fill="#16a34a" fontSize="12">+1</text>
    <text x="246" y="14" fill="#3b82f6" fontSize="12">+2</text>
  </svg>
  <caption textAlign="center">每次可以向前走一级或两级台阶</caption>
</box>
''',
  ),
  (
    name: '网页端写法兼容样例 · crystal',
    source: r'''
<card gap={2}>
  <grid columns={2} gap={2}>
    <grid-item>
      <svg viewBox="0 0 240 210" width="100%">
        {#each [[55,65,100,32],[100,32,200,32],[200,32,200,132],[200,132,155,165],[55,65,155,65],[155,65,155,165],[155,165,55,165],[55,165,55,65],[155,65,200,32]] as e}
          <line x1={e[0]} y1={e[1]} x2={e[2]} y2={e[3]} stroke="currentColor" strokeWidth="1.5" opacity="0.7"/>
        {/each}
        <path d="M55 165 L100 132 L200 132 M100 132 L100 32" stroke="currentColor" strokeWidth="1.4" strokeDasharray="4 4" fill="none" opacity="0.35"/>
        {#each [[100,132],[150,82],[127.5,148.5],[77.5,98.5]] as p,i}
          <circle cx={p[0]} cy={p[1]} r="10" fill={i===0?"#94a3b8":"#60a5fa"} opacity="0.35" stroke="#64748b" strokeDasharray="3 2"/>
        {/each}
        {#each [[55,65],[155,65],[55,165],[155,165],[100,32],[200,32],[200,132]] as p}
          <circle cx={p[0]} cy={p[1]} r="11" fill="#94a3b8" stroke="#64748b"/>
          <circle cx={p[0]-3} cy={p[1]-3} r="3" fill="#ffffff" opacity="0.45"/>
        {/each}
        {#each [[105,115],[127.5,48.5],[177.5,98.5]] as p}
          <circle cx={p[0]} cy={p[1]} r="12" fill="#3b82f6" stroke="#1d4ed8"/>
          <circle cx={p[0]-3} cy={p[1]-3} r="3.5" fill="#ffffff" opacity="0.6"/>
        {/each}
        <text x="125" y="199" fontSize="14" fill="#3b82f6" textAnchor="middle">6 个面心原子</text>
      </svg>
      <title size="md" textAlign="center">面心立方 FCC</title>
      <caption textAlign="center">8个顶点 + 6个面心</caption>
    </grid-item>
    <grid-item>
      <svg viewBox="0 0 240 210" width="100%">
        <path d="M55 65 L100 32 L200 32 L200 132 L155 165 L55 165 Z" stroke="currentColor" strokeWidth="1.5" fill="none" opacity="0.7"/>
        <path d="M55 65 L155 65 L200 32 M155 65 L155 165" stroke="currentColor" strokeWidth="1.5" fill="none" opacity="0.7"/>
        <path d="M55 165 L100 132 L200 132 M100 132 L100 32" stroke="currentColor" strokeWidth="1.4" strokeDasharray="4 4" fill="none" opacity="0.35"/>
        <circle cx="100" cy="132" r="10" fill="#94a3b8" stroke="#64748b" opacity="0.35" strokeDasharray="3 2"/>
        <path d="M55 165 L200 32" stroke="#ea580c" strokeDasharray="4 4" strokeWidth="1.5" opacity="0.5"/>
        {#each [[55,65],[155,65],[55,165],[155,165],[100,32],[200,32],[200,132]] as p}
          <circle cx={p[0]} cy={p[1]} r="11" fill="#94a3b8" stroke="#64748b"/>
          <circle cx={p[0]-3} cy={p[1]-3} r="3" fill="#ffffff" opacity="0.45"/>
        {/each}
        <circle cx="127.5" cy="98.5" r="14" fill="#f97316" stroke="#c2410c"/>
        <circle cx="123" cy="94" r="4" fill="white" opacity="0.6"/>
        <text x="125" y="199" fontSize="14" fill="#ea580c" textAnchor="middle">1 个体心原子</text>
      </svg>
      <title size="md" textAlign="center">体心立方 BCC</title>
      <caption textAlign="center">8个顶点 + 1个体心</caption>
    </grid-item>
  </grid>
  <row justify="center" wrap="wrap" gap={4}>
    <row align="center" gap={1}><box size="10px" radius="full" background="#94a3b8"/><caption>顶点原子</caption></row>
    <row align="center" gap={1}><box size="10px" radius="full" background="#3b82f6"/><caption>面心原子</caption></row>
    <row align="center" gap={1}><box size="10px" radius="full" background="#f97316"/><caption>体心原子</caption></row>
  </row>
</card>
''',
  ),
  (
    name: '网页端写法兼容样例 · density',
    source: r'''
<card gap={3}>
  <row align="center">
    **面心立方**
    <spacer/>
    <title size="lg" color="#3b82f6" tabularNums={true}>74%</title>
  </row>
  <box height="24px" radius="sm" background="rgba(150,150,150,0.15)" clip={true}>
    <box background="#3b82f6" width="74%" height="24px"/>
  </box>
  <row align="center">
    **体心立方**
    <spacer/>
    <title size="lg" color="#ea580c" tabularNums={true}>68%</title>
  </row>
  <box height="24px" radius="sm" background="rgba(150,150,150,0.15)" clip={true}>
    <box background="#f97316" width="68%" height="24px"/>
  </box>
  <caption>按照刚性球原子模型计算的空间占有率</caption>
</card>
''',
  ),
  (
    name: '网页端写法兼容样例 · curve',
    source: r'''
<box gap={1}>
  <svg viewBox="0 0 340 205" width="100%">
    {#each [0,0.25,0.5,0.75,1] as v}
      <line x1="37" y1={165-v*140} x2="320" y2={165-v*140} stroke="currentColor" opacity=".10" strokeDasharray="4 4"/>
      <text x="29" y={169-v*140} fontSize="10" fill="currentColor" textAnchor="end">{Math.round(v*100)}%</text>
    {/each}
    <path d="M37 15 V165 H325" fill="none" stroke="currentColor" strokeWidth="1.2"/>
    <path d={"M"+Array.from({length:91},(_,i)=>`${37+i*3.1},${165-140*Math.sin(i*Math.PI/90)}`).join(" L")} stroke="#3b82f6" strokeWidth="2.8" fill="none"/>
    <path d="M176.5 25 V165" stroke="#16a34a" strokeDasharray="4 4"/>
    {#each [0,15,30,45,60,75,90] as a}
      <circle cx={37+a*3.1} cy={165-140*Math.sin(a*Math.PI/90)} r={a===45?4.8:3} fill={a===45?"#16a34a":"#3b82f6"}/>
      <text x={37+a*3.1} y="182" fontSize="11" textAnchor="middle" fill="currentColor">{a}°</text>
    {/each}
    <text x="176.5" y="15" textAnchor="middle" fill="#16a34a" fontSize="11" fontWeight="bold">最大射程</text>
    <text x="37" y="9" fontSize="10" fill="currentColor">相对射程</text>
    <text x="315" y="201" textAnchor="end" fontSize="11" fill="currentColor">抛射角 θ</text>
  </svg>
</box>
''',
  ),
  (
    name: '网页端写法兼容样例 · types',
    source: r'''
<box border radius="lg" gap={0}>
  <row padding={3} align="center">
    <svg viewBox="0 0 80 58" width="76px">
      {#each [0,1,2,3] as i}
        <rect x={3+i*19} y="20" width="15" height="18" rx="3" fill="#3b82f6" fillOpacity={0.2+i*0.15} stroke="#3b82f6"/>
      {/each}
      <path d="M10 16 Q29 -4 48 16 M29 42 Q49 61 67 42" stroke="#3b82f6" fill="none" strokeWidth="1.5"/>
    </svg>
    <box flex={1} gap={1}>
      **线性 DP**
      <text size="sm">在序列上进行状态转移，例如最长上升子序列（LIS）。</text>
    </box>
  </row>
  <divider/>
  <row padding={3} align="center">
    <svg viewBox="0 0 80 58" width="76px">
      {#each Array.from({length:4}) as _,i}
        {#each Array.from({length:6}) as _,j}
          <rect x={5+j*12} y={5+i*12} width="10" height="10" rx="1" fill={j<=i+2?"#16a34a":"#94a3b8"} fillOpacity={j<=i+2?0.45:0.15}/>
        {/each}
      {/each}
    </svg>
    <box flex={1} gap={1}>
      **背包 DP**
      <text size="sm">考虑物品的选择与容量限制，例如 01 背包、完全背包。</text>
    </box>
  </row>
  <divider/>
  <row padding={3} align="center">
    <svg viewBox="0 0 80 58" width="76px">
      <g stroke="#94a3b8" strokeWidth="1.5"><path d="M40 9 L20 29 L8 48 M20 29 L32 48 M40 9 L60 29 L48 48 M60 29 L72 48" fill="none"/></g>
      {#each [[40,9],[20,29],[60,29],[8,48],[32,48],[48,48],[72,48]] as p,i}
        <circle cx={p[0]} cy={p[1]} r="6" fill="#0d9488" fillOpacity={i===0?1:0.35}/>
      {/each}
    </svg>
    <box flex={1} gap={1}>
      **树形 DP**
      <text size="sm">通过子树的状态计算父节点的状态，例如树上最大独立集。</text>
    </box>
  </row>
</box>
<list connector="solid" marker="number">
  <list-item>**线性 DP** — 爬楼梯、最大子段和、最长上升子序列</list-item>
  <list-item>**背包 DP** — 01 背包、完全背包、多重背包</list-item>
  <list-item>**二维 DP** — 最长公共子序列、编辑距离</list-item>
</list>
''',
  ),
];
