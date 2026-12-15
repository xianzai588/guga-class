import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/answer_format.dart';
import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/examples.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';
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
  '$example\n\n${GugaUiPromptBuilder.wrap(steps)}\n\n$code',
  uiBuilder: (body, index, streaming, fallback) =>
      GugaUiRenderer(raw: body, scopeKey: 'lesson', fallback: fallback),
);

void main() {
  test('自动补图标记逐字符隐藏，只有独立末行触发陌生主题', () async {
    const prose = '示例中，热端和冷端之间有温差。';
    const task = '热电效应';
    expect(GugaUiPromptBuilder.interactive(task), isFalse);
    for (var i = 1; i <= gugaUiDecisionMarker.length; i++) {
      final chunk = '$prose\n${gugaUiDecisionMarker.substring(0, i)}';
      expect(stripGugaUiDecisionMarker(chunk, streaming: true), prose);
    }
    expect(stripGugaUiDecisionMarker('$prose\n[[GUGA_UI_CANDI'), prose);
    expect(stripGugaUiDecisionMarker('数组 a['), '数组 a[');
    final prompts = <String>[];
    Future<String> check(
      String text, {
      String question = task,
      bool allow = true,
    }) => normalizeUiAnswer(
      text,
      userIntent: question,
      supplementMode: allow ? GugaUiMode.auto : null,
      repair: (prompt) async {
        prompts.add(prompt);
        return '''
{"kind":"start","version":1,"root":"r","state":{},"computed":{}}
{"kind":"node","id":"r","type":"card","props":{},"children":["h","n"]}
{"kind":"node","id":"h","type":"text","props":{"value":"热电效应","style":"heading"}}
{"kind":"node","id":"n","type":"cells","props":{"items":["热端","冷端"]}}
{"kind":"end"}
$gugaUiDecisionMarker''';
      },
    );
    const raw = '$prose\n$gugaUiDecisionMarker';
    final result = await check(raw);
    expect(result, startsWith(prose));
    expect(result, isNot(contains(gugaUiDecisionMarker)));
    expect(uiBody(result), contains('热电效应'));
    expect(prompts.single, contains(GugaUiPromptBuilder.rules));
    expect(prompts.single, isNot(contains(prose)));
    expect(await check('$prose$gugaUiDecisionMarker'), prose);
    expect(await check(raw, allow: false), prose);
    expect(await check(raw, question: '纯文字讲热电效应'), prose);
    expect(await check(raw, question: '热电效应 学号12345678'), prose);
    expect(await check('信息不足\n$gugaUiDecisionMarker'), '信息不足');
    expect(prompts, hasLength(1));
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
  test('自然教学、明确拒绝和非教学语境', () {
    for (final query in [
      '给我讲讲动态规划',
      '爬楼梯有几种走法',
      '如何理解二次函数',
      'Explain binary search',
      '制定期末复习计划',
      '分析数据趋势 3 6 9',
      '帮我算一下绩点',
      '背包问题怎么做',
    ]) {
      expect(GugaUiPromptBuilder.interactive(query), isTrue, reason: query);
    }
    for (final query in [
      '今天爬楼梯好累',
      '只给代码，讲解递归',
      '爬楼梯怎么解，只要 Python 代码',
      'Explain binary search without a chart',
      '不要可视化，讲讲动态规划',
      '动态规划几点上课',
      '翻译二次函数的原理',
      '你好',
      '我的递归代码报错怎么办',
      '纯文字解释二分查找',
      '讲讲交互设计',
    ]) {
      expect(GugaUiPromptBuilder.interactive(query), isFalse, reason: query);
    }
  });
  test('算法缺少锚点时不另造算例，概念补图只尝试一次且不能加入原文没有的标签', () async {
    const query = '讲讲爬楼梯的动态规划';
    var calls = 0;
    Future<String> run(
      String input,
      String reply, {
      String task = query,
      bool active = true,
    }) => normalizeUiAnswer(
      input,
      userIntent: task,
      supplementMode: GugaUiMode.auto,
      active: () => active,
      repair: (prompt) async {
        calls++;
        expect(prompt, isNot(contains('私有正文')));
        return reply;
      },
    );
    final demo = steps.replaceFirst('"slider"', '"stepper"');
    expect(await run('私有正文', demo), '私有正文');
    expect(calls, 0);
    final result = await run('私有正文\n\n${GugaUiPromptBuilder.wrap(demo)}', demo);
    expect(result, startsWith('私有正文'));
    expect(uiBody(result), demo.trim());
    expect(await run(result, steps), result);
    expect(await run(result, steps, task: '不要图表'), '私有正文');
    for (final task in ['你好', '讲讲爬楼梯，学号12345678', '讲讲动态规划，只要文字']) {
      expect(await run('私有正文', steps, task: task), '私有正文');
    }
    expect(await run('私有正文', steps, active: false), '私有正文');
    expect(calls, 0);
    const topic = '画图说明热电效应';
    const prose = '私有正文含热端和冷端。';
    for (final bad in [
      'broken',
      steps,
      gugaUiMinimal,
      steps.replaceFirst('"green"', '"unknown"'),
      '''
{"kind":"start","version":1,"root":"r","state":{},"computed":{}}
{"kind":"node","id":"r","type":"card","props":{},"children":["h","n"]}
{"kind":"node","id":"h","type":"text","props":{"value":"热电效应","style":"heading"}}
{"kind":"node","id":"n","type":"cells","props":{"items":["热端","第三种材料"]}}
{"kind":"end"}''',
    ]) {
      expect(await run(prose, bad, task:topic), prose);
    }
    expect(calls, 5);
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
        find.descendant(
          of: find.byType(CodeCard),
          matching: find.byType(Container),
        ).first,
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
