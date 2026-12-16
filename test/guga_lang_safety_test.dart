import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';

Matcher error([String message = '']) => throwsA(
  isA<GugaLangException>()
      .having((e) => e.line, '行号', greaterThan(0))
      .having((e) => e.column, '列号', greaterThan(0))
      .having((e) => e.message, '原因', contains(message)),
);

GugaResult render(String code) => GugaParser().parse(code).evaluate();

void main() {
  group('语法错误定位', () {
    test('多行源代码中的具体行列与修复建议', () {
      const code =
          '<card>\r\n  <row/>\r\n  <text a={new Array(3)}/>\r\n</card>';
      expect(
        () => GugaParser().parse(code),
        throwsA(
          isA<GugaLangException>().having(
            (e) => e.toString(),
            '完整错误',
            '第 3 行第 12 列：不支持 new，请改用 Array.from',
          ),
        ),
      );
    });
    test('完整围栏保留原始行号', () {
      expect(
        () => render('```guga\n<card>\n  <unknown/>\n</card>\n```'),
        throwsA(
          isA<GugaLangException>().having(
            (e) => e.toString(),
            '错误',
            '第 3 行第 3 列：未知组件 <unknown>',
          ),
        ),
      );
    });
    test('动态错误定位在成员访问', () {
      expect(
        () => render('<card>\n  <text>{null.x}</text>\n</card>'),
        throwsA(
          isA<GugaLangException>().having(
            (e) => e.toString(),
            '错误',
            startsWith('第 2 行第 14 列：'),
          ),
        ),
      );
    });
    for (final code in [
      '<card></row>',
      '<card>',
      '<text a="x/>',
      '<text x={1} x={2}/>',
      '<text>{1 + }</text>',
      '<text>{`a${1}b}</text>',
      '<card>{#each [1] as item}{/if}</card>',
      '{#if true}{:else}{:else}{/if}',
      '{/each}',
      '{:else}',
      '{@state x=1}{@const x=2}',
      '{@const x=1}<slider bind:value={x}/>',
      '<slider bind:value={x}/>',
      '{@state x=0}<slider bind:value={x+1}/>',
      '{@state x=0}<slider bind:value={x} value={x}/>',
      '<button onClick={()=>x=1}/>',
      '{@const x=0}<button onClick={()=>x=1}/>',
      '{@state x=0}<button onClick={x=>x=1}/>',
      '{@state x=[]}<button onClick={()=>x[0]=1}/>',
      '{@state x=0}<button onClick={()=>x++}/>',
      '{@state x=0}<text>{x=1}</text>',
      '{@state x=0}<button onClick={()=>{x=1}}/>',
      '{#each [1] as x}{/each}<text>{x}</text>',
      '{@const f=()=>{return new Array(1)}}',
      '{@const f=(x,x)=>x}',
      '```guga\n<text/>',
      '<text x={a=>a=1}/>',
    ]) {
      test('拒绝 $code', () => expect(() => GugaParser().parse(code), error()));
    }
  });

  group('沙盒', () {
    for (final expr in [
      'function(){}',
      'class X{}',
      'new Array(3)',
      'while(true){}',
      'for(;;){}',
      'this',
      'eval("1")',
      '/x/g',
      'window',
      'fetch("x")',
      'globalThis',
      'false && Math.unknown(1)',
      'true || [].push(1)',
      'true ? 0 : Object.assign({}, {})',
      'document',
      'require("x")',
      'process',
      'Function("x")',
      'unknownName',
      '[].constructor',
      '{}.prototype',
      '({__proto__:2})',
      '(x=>x).__proto__',
      'Math["constructor"]',
      '{}?.["prototype"]',
      r'{}["\u005f_proto__"]',
    ]) {
      test(
        '解析时拒绝 $expr',
        () => expect(() => GugaParser().parse('<text a={$expr}/>'), error()),
      );
    }
    for (final expr in [
      '{}["con"+"structor"]',
      '{["__"+"proto__"]:true}',
      '[]["proto"+"type"]',
      '({}).valueOf()',
      '[].push(0)',
      'Math.unknown(1)',
      'Array.from({length:0},false)',
      '"a".replace("a",x=>x)',
      '(1).toFixed(999)',
      '[].reduce((x,y)=>x+y)',
      'null.x',
      '[...1]',
      'x=>x',
    ]) {
      test(
        '求值拒绝 $expr',
        () => expect(() => render('<metric value={$expr}/>'), error()),
      );
    }
    test('插值中的正则字面量定位到斜线', () {
      expect(() => GugaParser().parse('<text>{/x/}</text>'), error('正则字面量'));
    });
    test('外部快照不允许注入未声明变量、宿主函数或原型键', () {
      final parsed = GugaParser().parse('{@state x=1}<text>{x}</text>');
      expect(() => parsed.evaluate({'y': 0}), error('未声明'));
      expect(() => parsed.evaluate({'x': () => 42}), error('宿主'));
      expect(
        () => parsed.evaluate({
          'x': {'constructor': 1},
        }),
        error('原型'),
      );
      final cycle = <Object?>[];
      cycle.add(cycle);
      expect(() => parsed.evaluate({'x': cycle}), error('深度'));
    });
  });

  group('资源边界', () {
    test('600 个节点可用，第 601 个被拒绝', () {
      String body(int n) =>
          '<card>{#each Array.from({length:$n}) as v}<rect/>{/each}</card>';
      expect(render(body(599)).allNodes, hasLength(600));
      expect(() => render(body(600)), error('600'));
    });
    test('调用 64 层可用，第 65 层被拒绝', () {
      String body(int n) => '{@const f=n=>n==1?1:f(n-1)}<text>{f($n)}</text>';
      expect(render(body(64)).nodes.single.text, '1');
      expect(() => render(body(65)), error('调用深度超过 64'));
    });
    test('自调用与高阶函数递归受同一个深度上限约束', () {
      for (final code in [
        '{@const f=()=>f()}<text>{f()}</text>',
        '<text>{(x=>x(x))(x=>x(x))}</text>',
        '{@const f=()=>[0].map(f)}<text>{f()}</text>',
      ]) {
        expect(() => render(code), error('调用深度'));
      }
    });
    test('事件执行同样受限并且失败时保持原快照', () {
      final initial = render(
        '{@state x=1}{@const f=()=>f()}<button onClick={()=>x=f()}/>',
      );
      expect(() => initial.nodes.single.events['onClick']!(), error('调用深度'));
      expect(initial.state['x'], 1);
    });
    test('巨大数组在分配前终止', () {
      expect(
        () => render('{@const a=Array.from({length:1e100})}'),
        error('100000'),
      );
      expect(
        () => render('{@const a=Array.from({length:1/0})}'),
        error('100000'),
      );
    });
    test('按实际求值步数限制嵌套回调、空循环、复制与共享子树展开', () {
      for (final code in [
        '{@const a=Array.from({length:500},()=>Array.from({length:500},()=>1))}',
        '{@const a=Array.from({length:500})}{#each a as x}{#each a as y}{/each}{/each}',
        '{@const a=Array.from({length:500})}{@const b=a.map(()=>a.slice())}',
        '{@const a=Array.from({length:500})}<metric value={a.map(()=>a)}/>',
        '{@const a=Array.from({length:500})}{@const b=a.map(()=>a).flat()}',
      ]) {
        expect(() => render(code), error('100000'));
      }
    });
    test('源码字面量最多 8000，运行时结果最多 32000，字符串构造按长度扣步数', () {
      final s = 'a' * 8000;
      expect(render('<text>$s</text>').nodes.single.text, s);
      for (final code in [
        '<text>${s}a</text>',
        '<text a="${s}b"/>',
        '<text>{"${s}c"}</text>',
      ]) {
        expect(() => render(code), error('8000'));
      }
      const prefix = '{@const s="a".padStart(32000,"a")}';
      expect(render('$prefix<text>{s}</text>').nodes.single.text, 'a' * 32000);
      for (final body in [
        '<text>{s+"a"}</text>',
        '<text>{s}a</text>',
        r'<text>{`${s}a`}</text>',
        '<text>{[s,""].join(",")}</text>',
        '<text>{s.replace("a","aa")}</text>',
        '<text>{"a".padStart(1e99,"x")}</text>',
      ]) {
        expect(() => render(prefix + body), error('32000'));
      }
      expect(
        () => GugaParser().parse('{@state x=1}').evaluate({'x': 'b' * 32001}),
        error('32000'),
      );
      expect(
        () => render(
          '$prefix{@const a=[s].join("")}{@const b=[s].join("")}{@const c=[s].join("")}',
        ),
        error('100000'),
      );
    });
    test('布尔简写和事件顺序、作用域、原子性', () {
      final first = render('''{@state a=0}{@state b=1}{@const f=()=>a}
        <button block onClick={()=>(a=b+1,b=f()+2,a=b+1)}/>
        <button onClick={()=>(a=3,b=null.x)}/>''');
      expect(first.nodes.first.props['block'], true);
      expect(first.nodes.first.events['onClick']!().state, {'a': 5, 'b': 4});
      expect(() => first.nodes.last.events['onClick']!(), error());
      expect(first.state, {'a': 0, 'b': 1});
      for (final code in [
        '<button onClick/>',
        '<slider bind:value/>',
        '{@state x=0}<button onClick={()=>(x=1,y=2)}/>',
        '{@state x=0}<text>{(x=1,x=2)}</text>',
      ]) {
        expect(() => GugaParser().parse(code), error());
      }
    });
    test('深层语法结构失败时不泄漏宿主栈异常', () {
      for (final code in [
        '<card>' * 10000,
        '<text>{${'(' * 10000}0${')' * 10000}}</text>',
        '<text>{${'!' * 10000}0}</text>',
        '<text>{${'1+' * 10000}0}</text>',
        '<text>{${'x=>' * 10000}0}</text>',
      ]) {
        expect(() => render(code), error());
      }
    });
    test('固定种子的截断和混合标记只返回结果或语言错误', () {
      final rng = math.Random(42);
      const alphabet = '{}()<>/@#:[]=+ -,.?`"\$a03\n';
      for (var i = 0; i < 500; i++) {
        final body = List.generate(
          rng.nextInt(50),
          (_) => alphabet[rng.nextInt(alphabet.length)],
        ).join();
        try {
          render(i.isEven ? '<text>{$body}</text>' : body);
        } on GugaLangException catch (e) {
          expect(e.line, greaterThanOrEqualTo(1));
          expect(e.column, greaterThanOrEqualTo(1));
        }
      }
    });
  });
}
