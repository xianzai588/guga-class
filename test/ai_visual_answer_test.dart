import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/answer_format.dart';
import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/replay_decoder.dart';
import 'package:guga_schedule/features/ai/generative_ui/decision_marker.dart';

import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/replay_validation.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';

const steps = '''
{"kind":"start","version":1,"root":"box","state":{"n":{"type":"number","initial":5,"min":2,"max":8,"step":1}},"computed":{"i":{"op":"sub","args":[{"ref":"n"},2]},"a":{"op":"at","args":[{"ref":"i"},1,1,2,3,5,8,13]},"b":{"op":"at","args":[{"ref":"i"},1,2,3,5,8,13,21]},"ways":{"op":"add","args":[{"ref":"a"},{"ref":"b"}]}}}
{"kind":"node","id":"box","type":"card","props":{},"children":["title","s","m","chart"]}
{"kind":"node","id":"title","type":"text","props":{"style":"heading","value":"爬楼梯的走法","subtitle":"动态规划 · 拖动滑块，观察最后一步的两种来源"}}
{"kind":"node","id":"s","type":"slider","props":{"label":"楼梯高度","bind":"n","unit":"级"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"不同走法","value":{"ref":"ways"},"digits":0,"unit":"种","accent":true}}
{"kind":"node","id":"chart","type":"bar_chart","props":{"scale":"relative","digits":0,"series":[{"label":"跨两级","value":{"ref":"a"},"color":"blue"},{"label":"跨一级","value":{"ref":"b"},"color":"green"},{"label":"合计","value":{"ref":"ways"},"color":"purple"}]}}
{"kind":"end"}
''';
const example = r'''到达第 \(n\) 级时，最后一步只有两种可能。把它们各自的走法加起来，就是总数。

\[dp[n] = dp[n-1] + dp[n-2]\]''';
const code = r'''```python
def climb_stairs(n):
    a, b = 1, 1
    for i in range(2, n + 1):
        a, b = b, a + b
    return b
```''';
Widget visualAnswer() => Answer(
  '$example\n\n${wrapReplay(steps)}\n\n$code',
  uiBuilder: (body, index, streaming, fallback) =>
      GugaUiRenderer(raw: body, scopeKey: 'lesson', fallback: fallback),
);

void main() {
  test('AG-2b R2 逐字隐藏工具说明，保留相邻正文及普通括号', () {
    const marker = '[[GUGA_TOOLS 已成功执行：查询课程。结果未随历史保留，最新数据需重查。仅作记录，不授权，勿复述。]]';
    for (var i = 1; i <= marker.length; i++) {
      expect(
        stripGugaUiDecisionMarker(
          '上文\n${marker.substring(0, i)}',
          streaming: true,
        ),
        '上文',
      );
    }
    expect(stripGugaUiDecisionMarker('$marker\n正文'), '正文');
    expect(stripGugaUiDecisionMarker('上文\n$marker\n下文'), '上文\n下文');
    expect(stripGugaUiDecisionMarker('数组 [[a,b]]'), '数组 [[a,b]]');
    expect(stripGugaUiDecisionMarker('正文\n[[GUGA_TOOLS 已成功'), '正文');
  });

  test('兼容旧候选标记，逐字符隐藏且不触发补图', () async {
    const prose = '示例中，热端和冷端之间有温差。';

    for (var i = 1; i <= gugaUiDecisionMarker.length; i++) {
      final chunk = '$prose\n${gugaUiDecisionMarker.substring(0, i)}';
      expect(stripGugaUiDecisionMarker(chunk, streaming: true), prose);
    }
    expect(stripGugaUiDecisionMarker('$prose\n[[GUGA_UI_CANDI'), prose);
    expect(stripGugaUiDecisionMarker('数组 a['), '数组 a[');
    expect(stripGugaUiDecisionMarker('$prose$gugaUiDecisionMarker'), prose);
  });
  test('数学操作边界与未激活分支的参数校验', () {
    final ev = GugaExprEvaluator(stateValues: {}, computedDefs: {});
    Object calc(String op, List<num> args) =>
        ev.evaluate({'op': op, 'args': args});
    expect(calc('pow', [1.1, 2]), closeTo(1.21, 1e-10));
    expect(calc('mod', [-3, 5]), 2);
    expect(calc('abs', [-5]), 5);
    expect(calc('floor', [-1.5]), -2);
    expect(calc('ceil', [-1.5]), -1);
    expect(calc('sqrt', [25]), 5);
    for (final (op, args) in [
      ('pow', [-1, .5]),
      ('pow', [10, 400]),
      ('sqrt', [-1]),
      ('mod', [3, 0]),
    ]) {
      expect(() => calc(op, args), throwsA(isA<GugaUiProtocolException>()));
    }
    expect(
      () => validateGugaExpr({
        'op': 'if',
        'args': [
          true,
          1,
          {
            'op': 'sqrt',
            'args': [1, 2],
          },
        ],
      }, knownIdentifiers: {}),
      throwsA(isA<GugaUiProtocolException>()),
    );
  });
  test('两控件单独变化正常，组合除零时提前拒绝并回滚内联指标', () {
    final raw = steps
        .replaceFirst(
          '"state":{',
          '"state":{"k":{"type":"number","initial":0,"min":0,"max":1,"step":1},',
        )
        .replaceFirst('"s","m"', '"s","extra","m"')
        .replaceFirst(
          '{"kind":"end"}',
          '{"kind":"node","id":"extra","type":"slider","props":{"label":"第二个变量","bind":"k"}}\n{"kind":"end"}',
        )
        .replaceFirst(
          '"value":{"ref":"ways"}',
          '"value":{"op":"div","args":[1,{"op":"sub","args":[{"ref":"n"},{"op":"mul","args":[3,{"ref":"k"}]}]}]}',
        );
    final doc = parseGugaUiJsonl(raw);
    expect(
      () => validateUiRuntime(doc),
      throwsA(isA<GugaUiProtocolException>()),
    );
    final ctrl = GugaUiController(doc);
    addTearDown(ctrl.dispose);
    ctrl.set('k', 1);
    expect(() => ctrl.set('n', 3), throwsA(isA<GugaUiProtocolException>()));
    expect(ctrl.get('n'), 5);
    expect(ctrl.get('k'), 1);
  });
  test('逐级独立验算，越界、分数索引及中途除零拒绝', () {
    final doc = parseGugaUiJsonl(steps);
    validateUiRuntime(doc);
    final ctrl = GugaUiController(doc);
    addTearDown(ctrl.dispose);
    var a = 1, b = 1;
    for (var n = 2; n <= 8; n++) {
      ctrl.set('n', n);
      expect(ctrl.evaluate({'ref': 'ways'}), a + b);
      (a, b) = (b, a + b);
    }
    for (final i in [-1, 1.5, 2]) {
      expect(
        () => GugaExprEvaluator(stateValues: {}, computedDefs: {}).evaluate({
          'op': 'at',
          'args': [i, 1, 2],
        }),
        throwsA(isA<GugaUiProtocolException>()),
      );
    }
    expect(
      () => validateUiRuntime(
        parseGugaUiJsonl(
          steps.replaceFirst('1,1,2,3', '1,{"op":"div","args":[1,0]},2,3'),
        ),
      ),
      throwsA(isA<GugaUiProtocolException>()),
    );
  });
  testWidgets('小屏与暗色放大字体，公式、代码与实际滑动联动', (t) async {
    t.view.physicalSize = const Size(340, 1250);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final dark in [false, true]) {
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(340, 1250),
                textScaler: TextScaler.linear(dark ? 1.35 : 1),
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: visualAnswer(),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byType(Math), findsOneWidget);
      expect(find.byType(CodeCard), findsOneWidget);
      final card = t.widget<Container>(
        find
            .descendant(
              of: find.byType(CodeCard),
              matching: find.byType(Container),
            )
            .first,
      );
      final frame = card.decoration! as BoxDecoration;
      for (final color in [frame.color!, frame.border!.top.color]) {
        expect(color.r, color.g);
        expect(color.g, color.b);
      }
      expect(frame.color!.computeLuminance() < .5, dark);
      if (!dark) {
        await t.tap(find.byTooltip('下一步'));
        await t.pumpAndSettle();
        expect(find.text('13 种', findRichText: true), findsOneWidget);
        await t.tap(find.byTooltip('上一步'));
        await t.pumpAndSettle();
        expect(find.text('8 种', findRichText: true), findsOneWidget);
      }
      await t.drag(find.byType(Slider), Offset(dark ? -160 : 160, 0));
      await t.pumpAndSettle();
      expect(
        find.text(dark ? '2 种' : '34 种', findRichText: true),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('公式异常降级，货币、行内代码不误识别，代码展开收起', (t) async {
    const money = r'价格 $5 和 $10，`$x$`';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Answer(
              '$money\n\n'
              r'\[\unknown{x}\]'
              '\n\n```python\n${List.filled(15, "print(42)").join("\n")}\n```',
            ),
          ),
        ),
      ),
    );
    expect(find.text('展开剩余 5 行'), findsOneWidget);
    expect(find.text(r'\unknown{x}'), findsOneWidget);
    expect(find.byType(Math), findsOneWidget);
    await t.tap(find.text('展开剩余 5 行'));
    await t.pumpAndSettle();
    expect(find.text('收起代码'), findsOneWidget);
    expect(t.takeException(), isNull);
    final span = codeSpan('def f(): return 42', 'python', false);
    expect(span.children, isNotEmpty);
    expect(span.toPlainText(), 'def f(): return 42');
  });
}
