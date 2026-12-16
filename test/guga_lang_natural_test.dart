import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/reply_blocks.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

GugaResult render(String source) => GugaParser().parse(source).evaluate();
String value(String expr) => render('<text>{$expr}</text>').nodes.single.text;
final rejected = throwsA(
  isA<GugaLangException>()
      .having((e) => e.line, '行', greaterThan(0))
      .having((e) => e.column, '列', greaterThan(0)),
);

Future<void> show(
  WidgetTester t,
  String src, {
  bool streaming = false,
  UiLanguage mode = UiLanguage.v2,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Answer(src, streaming: streaming, uiLanguage: mode),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  test('同一条声明从左到右解析，状态快照保留后续变量初值', () {
    final r = render(
      '{@const w=2,v=3,cap=6}{@state x=w,y=x+v}{@const a=1,b=2,c=a+b}<text>{x}/{y}/{c}/{cap}</text>',
    );
    expect(r.nodes.single.text, '2/5/3/6');
    expect(r.update({'x': 8}).nodes.single.text, '8/5/3/6');
    expect(() => render('{@const a=b,b=1}'), rejected);
    expect(() => render('{@state a=1,a=2}'), rejected);
    final prefix = GugaParser().parsePrefix(
      '{@state z=1}<text>{z}</text>{@state x=1,y=',
    );
    expect(prefix.stateNames, {'z'});
    expect(prefix.evaluate().nodes.single.text, '1');
  });

  test('元素内声明在后续兄弟中可见，条件与循环局部不会泄漏', () {
    final r = render('''<card gap={8}>
{@state deg=45}
{@const t=deg*Math.PI/180}
<slider bind:value={deg}/></card>
<card><text>{t}</text><slider bind:value={deg}/></card>''');
    final next = r.nodes.last.children.last.events['onChange']!(0);
    expect(next.nodes.first.children.single.props['value'], 0);
    expect(next.nodes.last.children.first.text, '0');
    expect(next.nodes.last.children.first.dependencies, {'deg'});
    expect(() => render('<text>{x}</text><box>{@const x=0}</box>'), rejected);
    expect(
      () => render(
        '{#each [1] as i}<card>{@const x=i}</card>{/each}<text>{x}</text>',
      ),
      rejected,
    );
    expect(
      () => render('{#if true}<box>{@const x=2}</box>{/if}<text>{x}</text>'),
      rejected,
    );
    expect(
      render(
        '{#each [1,2] as n}<box>{@state x=n}{x}</box>{/each}',
      ).nodes.map((n) => n.text),
      ['1', '1'],
    );
  });

  test('数组回调块体与模板字符串，嵌套调用和负数', () {
    final r = render(r'''{@const px=x=>x,py=x=>-x,f=x=>x*2}
{@const path=Array.from({length:61},(_,i)=>{const x=i*6;return `${i===0?"M":"L"}${px(x).toFixed(1)} ${py(f(x)).toFixed(1)}`}).join(" ")}
<text>{path}</text>''');
    expect(r.nodes.single.text, startsWith('M0.0 0.0 L6.0 -12.0'));
    expect(r.nodes.single.text, endsWith('L360.0 -720.0'));
  });
  test('局部变量、条件、表达式语句、提前返回和依赖', () {
    const src = '''{@state a=2}
{@const f=n=>{ const x=2,y=x+1;let u,v=y;
  Math.abs(n);
  if(n<0) return null;
  else if(n===0){return 8}
  else {let y=5; u=y+n; v=u*2;}
  return v+a;
}}
<text>{[-1,0,1,2].map(f).join(",")}</text>''';
    final r = render(src);
    expect(r.nodes.single.text, ',8,14,16');
    expect(r.nodes.single.dependencies, {'a'});
    expect(r.update({'a': 3}).nodes.single.text, ',8,15,17');
    expect(value('(()=>{let x=3\nx=x+1\nreturn x})()'), '4');
    expect(value('(()=>{if(true)return;return 42})()'), 'null');
    expect(value('(()=>{let x=2; return y=>{return x+y}})()(4)'), '6');
    expect(value('true?"?"："→"'), '?');
  });

  for (final body in [
    'while(true){}',
    'for(;;){}',
    'do{}while(true)',
    'try{}catch(e){}',
    'function f(){}',
    'class X{}',
    'new Array(1)',
    'return globalThis',
    'return ({}).constructor',
    'return [].__proto__',
    'return [1]["pro"+"totype"]',
    'const x=1; x=2',
    'x=2',
    'let a=[]; a[0]=1',
    'n=5',
    'let y=1; const f=()=>{y=2}; f()',
    'if(false){fetch("x")}',
    'if(true){let z=1;} return z',
  ]) {
    test('拒绝越权语句 $body', () {
      expect(
        () => render('{@state x=1}{@const f=n=>{$body}}<text>{f(0)}</text>'),
        rejected,
      );
    });
  }
  test('语句作用域、深度、步数、字符串限制', () {
    expect(
      () => render('{@const f=()=>{let x=1;return x}}<text>{x}</text>'),
      rejected,
    );
    for (final (source, part) in [
      ('{@const f=x=>{return f(x)}}<text>{f(0)}</text>', '调用深度'),
      (
        '<text>{Array.from({length:500},()=>{return Array.from({length:500},()=>{return 1})})}</text>',
        '步数',
      ),
      (
        '<text>{(()=>{let x="${"a" * 65}";return Array.from({length:500},()=>x).join("")})()}</text>',
        '字符串',
      ),
      ('<text>{(()=>{${'if(true)' * 150}return 1})()}</text>', '嵌套'),
    ]) {
      expect(
        () => render(source),
        throwsA(
          isA<GugaLangException>().having(
            (e) => e.message,
            '限制',
            contains(part),
          ),
        ),
      );
    }
  });
  test('标题中的比较符在完整、流式和无围栏解析中保持原文', () {
    const source = '<card><title>点数 < 3，x<2，x<=4，x<{5}，符号<</title></card>';
    const expected = '点数 < 3，x<2，x<=4，x<5，符号<';
    expect(render(source).nodes.single.children.single.text, expected);
    final prefix = GugaParser().parsePrefix(source.split('</title>').first);
    expect(prefix.evaluate().nodes.single.children.single.text, endsWith('符号'));
    final block = replyBlocks('前文\n$source\n尾段').single;
    expect(block.raw, isTrue);
    expect(block.source, source);
    expect(render('<title>{2<3}</title>').nodes.single.text, 'true');
  });

  test('比较符兼容不接纳未知组件、未闭合标签、声明或错误属性', () {
    for (final source in [
      '<title>x<unknown/></title>',
      '<title>x<y</title>',
      '<title>x</text>',
      '<title><!DOCTYPE html></title>',
      '<title value=<3/>',
      '<title>{1<}</title>',
    ]) {
      expect(() => render(source), rejected, reason: source);
    }
  });

  test('文本、字符串属性与数字实体单次解码，不重新执行', () {
    final r = render(
      '''{@state r=3}<title>已知“点数 &gt; {r}”时的条件概率</title>
<box title="&quot;&#39;&nbsp;&amp;&lt;title&gt;" other={"&#x1F601;"}>&lt;card/&gt;&#123;r&#125;&amp;gt;&#65;&#xD800;&#99999999;</box>''',
    );
    expect(r.nodes.first.text, contains('点数 > 3'));
    expect(r.nodes.last.props['title'], '"\'\u00a0&<title>');
    expect(r.nodes.last.props['other'], '😁');
    expect(r.nodes.last.text, '<card/>{r}&gt;A��');
  });

  test('静态状态只给警告，隐藏分支与多目标事件也算写入', () {
    final r = inspectGuga('{@state t=0}<text>{t}</text>');
    expect(r.staticStates, {'t'});
    expect(r.warnings.single, contains('@state t'));
    expect(r.error, isNull);
    expect(
      inspectGuga(
        '{@state t=0,y=1}{#if false}<button onClick={()=>(t=1,y=2)}/>{/if}',
      ).staticStates,
      isEmpty,
    );
  });
  test('按标签栈匹配，跳过表达式、嵌套模板和引号里的伪闭合标签', () {
    const code = r'''{@const n=2}
<card title="</card>"><row><row/></row>
<text>{n<3?`${`</card>`}`:"x"}</text></card>''';
    final block = replyBlocks('前\n$code\n后').single;
    expect(block.source, code);
    expect(block.raw, isTrue);
    expect(render(block.source).nodes.single.children.last.text, '</card>');
  });
  test('相邻卡片内的派生变量沿用前卡作用域，独立的坏图不吞并前卡', () {
    const src =
        '<card>{@state a=1,b=2}</card>\n<card>{@const c=b+1}<text>{c}</text></card>\n<box>{1+}</box>';
    final parts = replyBlocks(src).toList();
    expect(parts.map((b) => b.roots), [2, 1]);
    expect(render(parts.first.source).nodes.last.children.single.text, '3');
    expect(parts.last.source, '<box>{1+}</box>');
  });

  test('围栏屏障、普通比较、行内标签及未闭合代码不能识别为图解', () {
    const src = '前 <card/>';
    expect(
      replyBlocks('a<b\n<b>甲</b>\n$src\n<unknown/>\n    <card/>'),
      isEmpty,
    );
    for (final mark in ['```', '~~~~', '````']) {
      final s =
          '$mark\ndemo\n<card/>\n$mark\n$mark js\n<box/>\n$mark\n$mark txt\n<card/>';
      expect(replyBlocks(s, streaming: true).where((b) => b.raw), isEmpty);
    }
    expect(
      replyBlocks('````md\n```guga\n<card/>\n```\n````').single.language,
      'md',
    );
  });
  testWidgets('无围栏保留前后正文、嵌套结构和并列卡片，严格语法无效则显示原文', (t) async {
    const broken = '<box><unknown/></box>';
    await show(
      t,
      '上文\n<card><text>甲</text></card>\n中间\n<box>乙</box>\n$broken\n下文',
    );
    for (final s in ['上文', '甲', '中间', '乙', broken, '下文']) {
      expect(find.text(s, findRichText: true), findsWidgets);
    }
    expect(find.text('图解暂时无法显示'), findsNothing);
    await show(t, '<card><text>甲</text></card>', mode: UiLanguage.legacy);
    expect(find.byType(GugaLangView), findsNothing);
  });
  testWidgets('无围栏逐步显示、启用控件、后续同级卡保留已操作的值', (t) async {
    const src =
        '<card>{@state x=1}<slider min={0} max={8} bind:value={x}/><text>值{x}</text>';
    await show(t, src, streaming: true);
    expect(find.text('值1'), findsOneWidget);
    Slider slider() => t.widget<Slider>(find.byType(Slider));
    expect(slider().onChanged, isNull);
    await show(t, '$src</card>', streaming: true);
    slider().onChanged!(4);
    await t.pumpAndSettle();
    expect(find.text('值4'), findsOneWidget);
    const more = '$src</card>\n\n<card><text>同级{x}</text>';
    await show(t, more, streaming: true);
    expect(find.text('值4'), findsOneWidget);
    expect(find.text('同级4'), findsOneWidget);
    await show(t, '$more</card>');
    expect(slider().onChanged, isNotNull);
    expect(find.text('同级4'), findsOneWidget);
  });
}
