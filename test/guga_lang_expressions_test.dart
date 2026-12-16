import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';

Object? value(String expression) => GugaParser()
    .parse('<metric value={$expression}/>')
    .evaluate()
    .nodes
    .single
    .props['value'];

void main() {
  group('字面量和运算优先级', () {
    final cases = <String, Object?>{
      '[true, false, null, .25, 2e-2, 0b11, 0o10, 0xff]': [
        true,
        false,
        null,
        0.25,
        0.02,
        3,
        8,
        255,
      ],
      r'''['\u4e2d',"\x41",'\n\t\\',"}",'\'' ]''': [
        '中',
        'A',
        '\n\t\\',
        '}',
        "'",
      ],
      r'`a${1+2}${`b${{x: 4}.x}`}\${q}\``': r'a3b4${q}`',
      '1 + 3 * 4 / (7 - 5) - 1': 6,
      '2 ** 3 ** 2': 512,
      '-5 % 3': -2,
      '+ "5" + true + null': 6,
      '"v" + 2 + 3': 'v23',
      '[1=="1", 1===1, null!=false, 0!==false]': [false, true, true, true],
      '[1<2, 2<=2, 3>2, 3>=3, "a"<"b", []==[]]': [
        true,
        true,
        true,
        true,
        true,
        false,
      ],
      '1+1==2 && 0 || !false ? "a" : "b"': 'a',
      'false ? 1 : null ?? 3': 3,
      'false ? 1 : true ? 2 : 3': 2,
      '[false && null.x, 1 || null.x, 0 ?? null.x, ![], !{}]': [
        false,
        1,
        0,
        false,
        false,
      ],
      '[null?.a.b(), null?.[null.x], {}.missing?.(), [1]?.[0], {}.x ?? 7]': [
        null,
        null,
        null,
        1,
        7,
      ],
      '((n)=>({n, [n+1]: n, ...{x:1}, x:2}))(3)': {'n': 3, '4': 3, 'x': 2},
      '[...[1,2],..."ab",...[],3,]': [1, 2, 'a', 'b', 3],
      '((a,b)=>a+b)(...[1,2])': 3,
      '(x=>y=>x+y)(2)(4)': 6,
      '(x=>[1,2].map(x=>x*2).map(v=>v+x))(3)': [5, 7],
      '((项)=>项.内容)({内容:"值"})': '值',
    };
    for (final entry in cases.entries) {
      test(entry.key, () => expect(value(entry.key), entry.value));
    }
  });

  group('数组与对象', () {
    final cases = <String, Object?>{
      'Array.from({length:3},(_,i)=>i+1)': [1, 2, 3],
      'Array.from({0:2, length:2})': [2, null],
      'Array.from("a😄")': ['a', '😄'],
      'Array.from([1,2],v=>v*3)': [3, 6],
      'Object.keys({x:1,y:2})': ['x', 'y'],
      'Object.values({a:1,b:2})': [1, 2],
      'Object.entries({a:2,b:3})': [
        ['a', 2],
        ['b', 3],
      ],
      '[1,2].map((v,i,a)=>v+i+a.length)': [3, 5],
      '[1,2,3,4].filter(v=>v%2==0)': [2, 4],
      '[1,2,3].reduce((a,b)=>a+b)': 6,
      '[1,2].reduce((a,v,i,x)=>a+v+i+x.length,2)': 10,
      '[].reduce((a,b)=>a+b,4)': 4,
      '[1,2,3,4].slice(-3,-1)': [2, 3],
      '[1].concat(2,[3,[4]])': [
        1,
        2,
        3,
        [4],
      ],
      '[1,2].includes(1,1)': false,
      '[0/0].includes(0/0)': true,
      '[0,1,0].indexOf(0,-1)': 2,
      '[1,2].find(v=>v>1)': 2,
      '[].find(v=>true)': null,
      '[1,2].findIndex(v=>v>2)': -1,
      '[1,null].some(v=>v==1 || v.a)': true,
      '[0,null].every(v=>v && v.a)': false,
      '[1,null,2].join("-")': '1--2',
      '[1,2,3].fill(0,1,-1)': [1, 0, 3],
      '[1,[2,[3]]].flat()': [
        1,
        2,
        [3],
      ],
      '[1,[2,[3]]].flat(2)': [1, 2, 3],
      '[3,10,2].sort()': [10, 2, 3],
      '[3,10,2].sort((a,b)=>b-a)': [10, 3, 2],
      '[1,2,3].reverse()': [3, 2, 1],
      '((a)=>[a.reverse(),a.sort(),a.fill(4),a])([3,1,2])': [
        [2, 1, 3],
        [1, 2, 3],
        [4, 4, 4],
        [3, 1, 2],
      ],
    };
    for (final entry in cases.entries) {
      test(entry.key, () => expect(value(entry.key), entry.value));
    }
  });

  group('转换、字符串与数学函数', () {
    final cases = <String, Object?>{
      '["3","4"].map(Number)': [3, 4],
      '[Number(),Number("  "),Number(true),Number("0x1f")]': [0, 0, 1, 31],
      '[String(),String(null),String([1,2]),String(4.0)]': [
        '',
        'null',
        '1,2',
        '4',
      ],
      '(4.5).toFixed(3)': '4.500',
      '(0.1).toFixed(25)': '0.1000000000000000055511151',
      '(0).toFixed(100)': "0.${'0' * 100}",
      '(10.625).toString(2)': '1010.101',
      r'"aba".replace("b","[$&]$$")': r'a[b]$a',
      '(255).toString(16)': 'ff',
      '(3).toString().padStart(4,"ab")': 'aba3',
      '" a.b.c ".trim().split(".",2)': ['a', 'b'],
      '"aa".replace("a","b")': 'ba',
      '["abc"[1],"abc".length]': ['b', 3],
      'Math.max(...[2,3],Math.min(9,5))': 5,
      '[Math.round(-1.5),Math.ceil(2.2),Math.floor(-0.1),Math.trunc(-2.5)]': [
        -1,
        3,
        -1,
        -2,
      ],
      'Math.pow(Math.sqrt(4),3)+Math.abs(-1)': 9,
      'Math.hypot(3,4)': 5,
      'Math.log(Math.E)+Math.sin(Math.PI/2)+Math.cos(0)': 3,
      'Math.atan2(1,0)': math.pi / 2,
      '[1,-2].map(Math.abs)': [1, 2],
    };
    for (final entry in cases.entries) {
      test(entry.key, () => expect(value(entry.key), entry.value));
    }
  });
}
