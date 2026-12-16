import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/schema.dart';

GugaResult render(String source) => GugaParser().parse(source).evaluate();

void main() {
  group('标签与控制块', () {
    test('旧图的分组样式保留动态依赖，独立属性优先，禁止通过分组注入事件', () {
      final result = render('''
{@state px=13}
<svg>
  <text fill="blue" paint={{fill:"red"}} svgText={{fontSize:px,textAnchor:"middle"}}>P</text>
  <label paint="#f97316" value="Q"/>
  <path paint={{stroke:"red",onClick:"bogus"}}/>
  <rect paint={{fill:"green"}} fill="blue"/>
</svg>''');
      final nodes = result.nodes.single.children;
      expect(nodes.first.props, {
        'fill': 'blue',
        'fontSize': 13,
        'textAnchor': 'middle',
      });
      expect(nodes.first.propDependencies['fontSize'], {'px'});
      expect(
        result.update({'px': 16}).nodes.single.children.first.props['fontSize'],
        16,
      );
      expect(nodes[1].props['fill'], '#f97316');
      expect(nodes[2].props.keys, ['paint']);
      expect(nodes[2].events, isEmpty);
      expect(nodes[3].props, {'fill': 'blue'});
    });

    test('默认组件表包含已有组件和全部 SVG 图元', () {
      const shapes = [
        'svg',
        'rect',
        'circle',
        'ellipse',
        'line',
        'polyline',
        'polygon',
        'path',
        'text',
        'arrow',
        'label',
        'g',
      ];
      final names = {...gugaSchemas.keys, ...shapes};
      expect(
        render(names.map((n) => '<$n/>').join()).nodes.map((n) => n.type),
        names.toList(),
      );
    });
    test('组件表由调用方替换', () {
      final parser = GugaParser(knownComponents: {'custom-tag'});
      expect(
        parser.parse('<custom-tag/>').evaluate().nodes.single.type,
        'custom-tag',
      );
      expect(() => parser.parse('<card/>'), throwsA(isA<GugaLangException>()));
    });
    test('原文、插值、混排顺序与字面量类型', () {
      final n = render('''<card title="1" n={1} data-id='a'>
        <text>甲{1} {2}乙</text>丙<row/>丁</card>''').nodes.single;
      expect(n.props, {'title': '1', 'n': 1, 'data-id': 'a'});
      expect(n.children.map((n) => n.type), ['text', '#text', 'row', '#text']);
      expect(n.children.map((n) => n.text), ['甲1 2乙', '丙', '', '丁']);
    });
    test('嵌套循环、局部声明与遮蔽', () {
      final tree = render('''{@const i=9}{#each [[1],[2,3]] as row,i}
        {@const n=i*10}{#each row as v}<text>{n+v}</text>{/each}
        {/each}<text>{i}</text>''');
      expect(tree.nodes.map((n) => n.text), ['1', '12', '13', '9']);
    });
    test('if、else if、else 只执行命中分支，记录沿途条件', () {
      final first = render('''{@state a=true}{@state b=false}
        {#if a}<text>A</text>{:else if b}<text>B</text>{:else}<text>C</text>{/if}
        {#if false}<text>{null.x}</text>{/if}''');
      expect(first.nodes.single.text, 'A');
      expect(first.nodes.single.structureDependencies, {'a'});
      final second = first.update({'a': false, 'b': true});
      expect(second.nodes.single.text, 'B');
      expect(second.nodes.single.structureDependencies, {'a', 'b'});
      expect(second.update({'b': false}).nodes.single.text, 'C');
    });
  });

  group('状态、闭包和依赖', () {
    test('已有快照跳过初值，后续更新不重新初始化', () {
      final template = GugaParser().parse('''{@state a=1}{@state b=a+1}
        {@const c=a+b}<text>{c}</text>''');
      expect(template.stateNames, {'a', 'b'});
      final first = template.evaluate();
      expect(first.state, {'a': 1, 'b': 2});
      final next = first.update({'a': 10});
      expect(next.state, {'a': 10, 'b': 2});
      expect(next.nodes.single.text, '12');
      expect(template.evaluate(next.state).nodes.single.text, '12');
      expect(first.nodes.single.text, '3');
      expect(
        GugaParser()
            .parse('{@state x=null.x}<text>{x}</text>')
            .evaluate({'x': null})
            .nodes
            .single
            .text,
        'null',
      );
    });
    test('循环中的点击事件捕获各自局部值，更新后生成新闭包', () {
      final first = render(
        '''{@state x=0}
        {#each [2,5] as n}<button onClick={()=>x=x+n}/>{/each}<text>{x}</text>''',
      );
      final second = first.nodes[1].events['onClick']!();
      expect(second.nodes.last.text, '5');
      expect(second.nodes.first.events['onClick']!().state['x'], 7);
      expect(first.nodes.first.events['onClick']!().state['x'], 2);
    });
    test('绑定和值参数在同一次更新生效', () {
      final tree = render('''{@state a=2}{@state b=3}
        <slider bind:value={a} onChange={v=>b=v*2}/><metric value={a+b}/>''');
      final next = tree.nodes.first.events['onChange']!(4);
      expect(next.state, {'a': 4, 'b': 8});
      expect(next.nodes.first.props['value'], 4);
      expect(next.nodes.last.props['value'], 12);
    });
    test('动态依赖更新，未命中路径上的 state 不驱动输出', () {
      final tree = render('''{@state flag=true}{@state x=2}{@state y=3}
        {@const scale=n=>flag?n*x:n*y}
        {@const a=[1,2].map(scale)}
        <slider bind:value={x}/><slider bind:value={y}/>
        <svg><g><rect x={a[1]} width={5}/></g></svg>''');
      expect(tree.drivesOutput(tree.nodes.first), isTrue);
      expect(tree.drivesOutput(tree.nodes[1]), isFalse);
      expect(tree.affectedOutputs('x').single.type, 'rect');
      final next = tree.update({'flag': false});
      expect(next.affectedOutputs('x'), isEmpty);
      final rect = next.affectedOutputs('y').single;
      expect(rect.props['x'], 6);
      expect(rect.propDependencies, {
        'x': {'y', 'flag'},
        'width': <String>{},
      });
    });
    test('嵌套集合中的闭包不保留旧快照', () {
      final tree = render('''{@state x=1}{@const a=[{f:()=>x}]}
        {@const b=a[0]}{@const c=b.f()}<text>{c}</text>''');
      expect(tree.update({'x': 4}).nodes.single.text, '4');
    });
    test('只读控制流驱动结构，绑定回显和未执行事件不算输出', () {
      final tree = render('''{@state count=1}{@state idle=0}
        <stepper bind:value={count}/><slider label={idle} bind:value={idle}/>
        <button onClick={()=>idle=idle+1}/>
        {#each Array.from({length:count}) as item}<g><line/></g>{/each}''');
      expect(tree.affectedOutputs('idle'), isEmpty);
      expect(tree.drivesOutput(tree.nodes[1]), isFalse);
      expect(tree.affectedOutputs('count').map((n) => n.type), ['g', 'line']);
      expect(
        tree.nodes.first.events['onChange']!(2).affectedOutputs('count'),
        hasLength(4),
      );
    });
    test('短路运算与可选链不读取跳过的表达式', () {
      final tree = render('''{@state x=3}{@state a=null}
        <text>{a?.[x] ?? 0}{false && x}{1 || x}</text>''');
      expect(tree.nodes.single.textDependencies, {'a'});
      expect(
        tree
            .update({
              'a': [0, 1, 2, 3],
            })
            .nodes
            .single
            .textDependencies,
        {'a', 'x'},
      );
    });
    test('缓存未受影响的派生数组，变更依赖时重算', () {
      final tree = render('''{@state n=2}{@state other=0}
        {@const list=Array.from({length:n},(_,i)=>i)}
        <text>{list.length}</text>''');
      expect(tree.update({'other': 1}).nodes.single.text, '2');
      expect(tree.update({'n': 3}).nodes.single.text, '3');
    });
    test('未变更的派生数组不消耗下一次求值的构造预算', () {
      const code = '''{@state n=30000}{@state extra=0}
        {@const a=Array.from({length:n})}
        {@const b=Array.from({length:extra})}
        <text>{a.length+b.length}</text>''';
      final first = render(code);
      final second = first.update({'extra': 30000});
      expect(second.nodes.single.text, '60000');
      expect(
        () => GugaParser().parse(code).evaluate(second.state),
        throwsA(
          isA<GugaLangException>().having(
            (e) => e.message,
            '原因',
            contains('100000'),
          ),
        ),
      );
    });
    test('只暴露不可变数据快照', () {
      final input = [1];
      final tree = GugaParser()
          .parse('{@state x=[]}<metric value={{a:x}}/>')
          .evaluate({'x': input});
      input.add(2);
      expect(tree.state['x'], [1]);
      expect(() => (tree.state['x'] as List).clear(), throwsUnsupportedError);
      expect(
        () => (tree.nodes.single.props['value'] as Map).clear(),
        throwsUnsupportedError,
      );
      expect(() => tree.nodes.clear(), throwsUnsupportedError);
      expect(
        () => tree.nodes.single.dependencies.clear(),
        throwsUnsupportedError,
      );
    });
  });
}
