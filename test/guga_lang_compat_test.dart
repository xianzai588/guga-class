import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';

/// 审查用：改写自 ChatGPT 网页端真实回答的写法。不提交。
final _tags = {
  ...gugaComponentNames,
  'box', 'title', 'caption', 'spacer', 'icon', 'grid-item', 'col', 'list',
  'list-item', 'button', 'math',
};

GugaResult _run(String src, [Map<String, Object?> state = const {}]) =>
    GugaParser(knownComponents: _tags).parse(src).evaluate(state);

List<GugaNode> _of(GugaResult r, String t) =>
    r.allNodes.where((n) => n.type == t).toList();

String _texts(GugaResult r) =>
    r.allNodes.map((n) => n.text).where((t) => t.isNotEmpty).join('|');

void main() {
  test('单调栈步进卡片：对象数组、includes、越界下标 ??、字符串里的花括号', () {
    const src = r'''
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
''';
    final r0 = _run(src);
    expect(_texts(r0), contains('空栈'));
    expect(_texts(r0), contains('—'), reason: 'a[-1] 应为 undefined，?? 回落');
    final next = _of(r0, 'button')[2].events['onClick']!();
    final r2 = _of(next, 'button')[2].events['onClick']!();
    expect(r2.state['idx'], 2);
    expect(_texts(r2), contains('集合 {1} 被弹出。'));
    expect(_of(r2, 'title').where((n) => n.text == '4'), hasLength(3));
    expect(_of(r2, 'box').first.props['background'], 'surface-secondary');
    expect(_of(r2, 'box')[2].props['background'], '#2563eb');
    final slider = _of(r2, 'slider').single;
    expect(r2.drivesOutput(slider), isTrue);
  });

  test('射程曲线：模板字符串拼路径，整数值按 JS 格式输出', () {
    const src = r'''
<svg viewBox="0 0 340 205">
  {#each [0,0.25,0.5,0.75,1] as v}<line y1={165-v*140}/><text>{Math.round(v*100)}%</text>{/each}
  <path d={"M"+Array.from({length:91},(_,i)=>`${37+i*3.1},${165-140*Math.sin(i*Math.PI/90)}`).join(" L")}/>
  {#each [0,15,30,45,60,75,90] as a}<circle cx={37+a*3.1} r={a===45?4.8:3} fill={a===45?"#16a34a":"#3b82f6"}/>{/each}
</svg>
''';
    final r = _run(src);
    final d = _of(r, 'path').single.props['d'] as String;
    expect(d.startsWith('M37,165 L40.1,'), isTrue, reason: d.substring(0, 40));
    expect(d.split(' L'), hasLength(91));
    expect(_texts(r), contains('25%'));
    expect(_of(r, 'circle')[3].props['r'], 4.8);
  });

  test('晶胞与 DP 小图：二维数组下标、Array.from 仅 length、下划线形参嵌套、g、双花括号对象属性、无值布尔属性', () {
    const src = r'''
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
''';
    final r = _run(src);
    expect(_of(r, 'line').first.props['x2'], 100);
    expect(_of(r, 'rect'), hasLength(24));
    expect(_of(r, 'rect')[2].props['fill'], '#16a34a');
    expect(_of(r, 'rect')[3].props['fill'], '#94a3b8');
    expect(_of(r, 'box').single.props['border'], {'size': 1, 'color': '#2563eb'});
    final math = _of(r, 'math').single;
    expect(math.props['block'], isTrue);
    expect(math.props['value'], 'dp[4]=dp[3]+dp[2]=3+2=5');
    expect((_of(r, 'slider').single.props['marks'] as List).length, 2);
    expect(r.drivesOutput(_of(r, 'slider').single), isTrue);
  });

  test('一个事件同时重置多个 state', () {
    const src = r'''
{@state m = 5}
{@state k = 3}
<text>{m}-{k}</text>
<button onClick={() => (m = 4, k = 0)}>重置</button>
''';
    final r = _run(src);
    final after = _of(r, 'button').single.events['onClick']!();
    expect(after.state, {'m': 4, 'k': 0});
  });

  test('数字格式与 JS 一致', () {
    const src = r'''
<text>{10/2}|{2/3}|{0.1+0.2}|{(7).toFixed(1)}|{(4/3).toFixed(2)}|{Math.max(...[3,9,2])}|{[1,2,3].map(x=>x*1.5).join(",")}|{-0}|{1/0}|{5%3}|{2**10}</text>
''';
    final t = _texts(_run(src));
    expect(t, '5|0.6666666666666666|0.30000000000000004|7.0|1.33|9|1.5,3,4.5|0|Infinity|2|1024');
  });
}
