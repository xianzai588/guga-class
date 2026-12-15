import 'dart:convert';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/ai/generative_ui/actions.dart';
import 'package:guga_schedule/features/ai/generative_ui/local_views.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/plots.dart';
import 'package:guga_schedule/features/ai/generative_ui/examples.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/standard.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/generative_ui/teaching.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

part 'ai_teaching_p1.dart';

LocalTerm _term() {
  final t = LocalTerm.create('讲解测试')..start = DateTime(2026, 12, 14);
  parseAiReply(
    '{"courses":[{"name":"高等数学","date":"2026-12-14","start_section":1,"end_section":2,"location":"一教101"},{"name":"大学英语","date":"2026-12-16","start_section":5,"end_section":6,"location":"外语楼202"}]}',
    t,
  ).forEach((c) => c.applyTo(t));
  t.saveExam(
    LocalExam(
      id: 'ex-math',
      name: '高等数学',
      date: '2026-12-18',
      start: '09:00',
      end: '11:00',
      location: '一教305',
    ),
  );
  t.saveExam(
    LocalExam(
      id: 'ex-clash',
      name: '线性代数',
      date: '2026-12-18',
      start: '10:00',
      end: '12:00',
      location: '二教201',
    ),
  );
  t.saveExam(
    LocalExam(
      id: 'ex-eng',
      name: '大学英语',
      date: '2026-12-24',
      start: '14:00',
      end: '16:00',
      location: '外语楼101',
    ),
  );
  return t;
}

String _doc(String nodeLine, {String state = '{}'}) =>
    '''
{"kind":"start","version":1,"root":"r","state":$state,"computed":{}}
{"kind":"node","id":"r","type":"card","props":{},"children":["n"]}
$nodeLine
{"kind":"end"}
''';

void _expectRejected(String nodeLine, {String state = '{}'}) {
  expect(
    () => parseGugaUiJsonl(_doc(nodeLine, state: state)),
    throwsA(isA<GugaUiProtocolException>()),
    reason: nodeLine,
  );
}

List<int> _highlightedLines(WidgetTester tester) => [
  for (var i = 1; i <= 60; i++)
    if (find.byKey(ValueKey('guga-code-highlight-$i')).evaluate().isNotEmpty) i,
];

Widget _host(Widget child, {bool dark = false, double width = 360}) =>
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _plotTests();
  _acceptanceTests();

  group('内置示例', () {
    for (final (name, source, stepwise) in [
      ('二维动态规划', gugaUiExampleMatrix, true),
      ('广度优先遍历', gugaUiExampleGraph, true),
      ('爬楼梯', gugaUiExampleStairs, true),
      ('选数不相邻', gugaUiExampleNoAdjacent, true),
      ('二分查找', gugaUiExampleBinarySearch, true),
      ('二分未命中', gugaUiExampleBinarySearchMiss, true),
      ('一般二次函数', gugaUiExampleGeneralQuadratic, false),
      ('二次函数图像', gugaUiExampleQuadratic, false),
      ('勾股定理', gugaUiExamplePythagoras, false),
      ('考试时间线与周课表', gugaUiExampleSchedule, false),
    ]) {
      test('$name 严格解析、通过运行时校验并符合总标准', () {
        final doc = parseGugaUiJsonl(source);
        expect(doc.nodes.values.where((n) => n.isDegraded), isEmpty);
        validateUiRuntime(doc);
        expect(gugaTeachingIssues(doc, stepwise: stepwise), isEmpty);
      });
    }

    test('总标准注入完整与基础两种模式的提示词', () {
      final full = GugaUiPromptBuilder.build(
        '讲讲二分查找的原理',
        mode: GugaUiMode.full,
      );
      final basic = GugaUiPromptBuilder.build(
        '讲讲二分查找的原理',
        mode: GugaUiMode.basic,
      );
      expect(full, contains(gugaVisualStandard));
      expect(basic, contains(gugaBasicVisualStandard));
      expect(full, isNot(contains('二分查找：找 13')));
      expect(full, contains('lookup'));
      expect(GugaUiPromptBuilder.build('你好'), isNot(contains('可视化总标准')));
    });

    test('提示词描述通用组件契约，不再按题名注入内置题目', () {
      for (final topic in ['讲讲二维动态规划的递推','画图演示 BFS','讲讲爬楼梯的动态规划','讲讲选数不相邻']) {
        final instructions=GugaUiPromptBuilder.build(topic,explaining:true);
        expect(instructions,isNot(contains('"kind":"start"')));
        expect(instructions,contains('steps'));
      }
      expect(GugaUiPromptBuilder.requiresStepper('按时间排序列出课表'), isFalse);
      expect(GugaUiPromptBuilder.requiresStepper('讲解快速排序'), isTrue);
      expect(GugaUiPromptBuilder.interactive('画一张考试时间线'), isTrue);
      expect(GugaUiPromptBuilder.interactive('画图解释二分查找算法'), isTrue);
      expect(GugaUiPromptBuilder.interactive('改一下高数考试日期'), isFalse);
      for (final t in ['cells', 'stepper', 'math', 'code']) {
        expect(gugaUiBasicTypes, contains(t));
      }
      expect(GugaUiPromptBuilder.basicRules, contains('srcA'));
      expect(GugaUiPromptBuilder.rules, contains('timeline'));
    });

    test('matrix 与 graph 在提示和注册表中均声明为支持能力', () {
      for (final type in ['matrix', 'graph']) {
        expect(gugaSchemas.containsKey(type), isTrue);
        expect(defaultGugaComponentRegistry.supports(type), isTrue);
        expect(GugaUiPromptBuilder.rules, contains('$type{'));
      }
    });
  });

  group('矩阵与图', () {
    for (final dark in [false, true]) {
      testWidgets('网格路径的数值和焦点随步骤更新 dark=$dark', (tester) async {
        final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleMatrix));
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          _host(GugaUiDocumentView(controller: ctrl), dark: dark, width: 320),
        );
        final last = find.byKey(const ValueKey('guga-matrix-1-2'));
        expect(
          find.descendant(of: last, matching: find.text('?')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('第 2 行，第 2 列，2，当前焦点')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('guga-step-next-c')));
        await tester.pump();
        expect(
          find.descendant(of: last, matching: find.text('3')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('第 2 行，第 3 列，3，当前焦点')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('遍历图的方向、节点状态和说明同步变化 dark=$dark', (tester) async {
        final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleGraph));
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          _host(GugaUiDocumentView(controller: ctrl), dark: dark, width: 320),
        );
        expect(
          find.bySemanticsLabel(RegExp('A，当前观察点.*A 指向 B.*A 指向 C')),
          findsOneWidget,
        );
        expect(find.textContaining('A 指向 B'), findsNothing);
        expect(ctrl.get('i'), 1);
        await tester.tap(find.byKey(const ValueKey('guga-step-next-i')));
        await tester.pump();
        expect(
          find.bySemanticsLabel(RegExp('A，已完成.*B，当前观察点.*C，待处理')),
          findsOneWidget,
        );
        expect(find.textContaining('访问队首 B'), findsOneWidget);
        expect(ctrl.get('i'), 2);
        await tester.tap(find.byKey(const ValueKey('guga-step-next-i')));
        await tester.pump();
        expect(ctrl.get('i'), 3);
        expect(find.textContaining('遍历顺序为 A、B、C'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('矩阵与图在三档宽度和字号下保留内容，大字图按行列出关系', (tester) async {
      final grid = GugaUiController(parseGugaUiJsonl(gugaUiExampleMatrix));
      final graph = GugaUiController(parseGugaUiJsonl(gugaUiExampleGraph));
      addTearDown(grid.dispose);
      addTearDown(graph.dispose);
      for (final dark in [false, true]) {
        for (final width in [320.0, 380.0, 600.0]) {
          for (final scale in [1.0, 1.3, 2.0]) {
            await tester.pumpWidget(
              _host(
                MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 800),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Column(
                    children: [
                      GugaUiDocumentView(controller: grid),
                      GugaUiDocumentView(controller: graph),
                    ],
                  ),
                ),
                dark: dark,
                width: width,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'dark=$dark width=$width scale=$scale',
            );
            expect(
              find.byKey(const ValueKey('guga-matrix-1-2')),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel(RegExp('A 指向 B.*A 指向 C')),
              findsOneWidget,
            );
            if (scale == 2) {
              expect(find.textContaining('A 指向 C'), findsOneWidget);
            }
          }
        }
      }
    });

    testWidgets('节点文字过长时显示完整的节点和边', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleGraph.replaceFirst('"label":"A"', '"label":"起始节点"'),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        _host(GugaUiDocumentView(controller: ctrl), width: 320),
      );
      expect(find.text('起始节点'),findsOneWidget);
      expect(find.byKey(const ValueKey('graph-links')),findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('graph-connections')));
      await tester.pumpAndSettle();
      expect(find.textContaining('起始节点 指向 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('矩阵标记越界、图节点状态错误时回滚到上一步', () {
      for (final (source, key, before) in [
        (gugaUiExampleMatrix.replaceFirst('"max":2', '"max":3'), 'c', 1),
        (
          gugaUiExampleGraph.replaceFirst(
            '"mid","done","done"',
            '"mid","done","invalid"',
          ),
          'i',
          1,
        ),
      ]) {
        final ctrl = GugaUiController(parseGugaUiJsonl(source));
        addTearDown(ctrl.dispose);
        expect(
          () => ctrl.set(key, before + 2),
          throwsA(isA<GugaUiProtocolException>()),
        );
        expect(ctrl.get(key), before);
      }
    });
  });

  group('协议校验', () {
    test('非法的新组件属性被拒绝', () {
      const st = '{"i":{"type":"number","initial":1,"min":0,"max":3,"step":1}}';
      _expectRejected(
        '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"states":[{"op":"add","args":[1,1]}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"arcs":[{"from":0,"to":1,"color":"pink"}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"math","props":{"tex":"x=<<y>>"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"math","props":{"tex":"\\\\def\\\\x{1}"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"code","props":{"lang":"py thon","source":"x"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"code","props":{"lang":"python","source":"x","highlight":[9]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"diagram","props":{"kind":"tree","count":3}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"matrix","props":{"values":[[1,2],[3]]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"graph","props":{"nodes":[{"id":"a","label":"A","x":0.2,"y":0.5}],"edges":[{"from":"a","to":"missing"}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"graph","props":{"nodes":[{"id":"a","label":"A","x":0,"y":0},{"id":"a","label":"B","x":1,"y":1}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"graph","props":{"nodes":[{"id":"a","label":"A","x":1.01,"y":0}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"matrix","props":{"values":[[1,2]],"columnLabels":["A"]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"timeline","props":{"from":"12月1日"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"timeline","props":{"from":"2026-02-30"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"week_grid","props":{"date":"明天"}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"stepper","props":{"label":"步","bind":"i"}}',
        state: '{"i":{"type":"number","initial":1,"min":1,"max":1,"step":1}}',
      );
      // 正例：同样的结构合法时能通过，避免上面全是因为别的原因失败。
      expect(
        () => parseGugaUiJsonl(
          _doc(
            '{"kind":"node","id":"n","type":"stepper","props":{"label":"步","bind":"i"}}',
            state: st,
          ),
        ),
        returnsNormally,
      );
    });

    test('cells 弧线下标越界时运行时校验报错', () {
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2,3],"arcs":[{"from":0,"to":5}]}}',
        ),
      );
      expect(() => validateUiRuntime(doc), throwsA(anything));
    });
  });

  group('讲解组件渲染', () {
    testWidgets('爬楼梯：浅色与深色、窄屏下都不溢出，下一步联动公式与格子', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleStairs));
      addTearDown(ctrl.dispose);

      for (final dark in [false, true]) {
        await tester.pumpWidget(
          _host(GugaUiDocumentView(controller: ctrl), dark: dark, width: 320),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(ctrl.get('i'), 2);
      await tester.tap(find.byKey(const ValueKey('guga-step-next-i')));
      await tester.pump();
      expect(ctrl.get('i'), 3);
      await tester.tap(find.byKey(const ValueKey('guga-step-prev-i')));
      await tester.pump();
      expect(ctrl.get('i'), 2);
      // 到最小步时“上一步”不再改变状态
      await tester.tap(find.byKey(const ValueKey('guga-step-prev-i')));
      await tester.pump();
      expect(ctrl.get('i'), 2);
      expect(tester.takeException(), isNull);
      expect(find.text('爬楼梯：到第 n 级有几种走法'), findsOneWidget);
    });

    testWidgets('stepper 播放会逐步前进并在末步自动停下', (tester) async {
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleNoAdjacent));
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      await tester.tap(find.byKey(const ValueKey('guga-step-play-i')));
      await tester.pump(const Duration(milliseconds: 950));
      expect(ctrl.get('i'), 3);
      await tester.pump(const Duration(milliseconds: 950));
      expect(ctrl.get('i'), 4.0);
      await tester.pump(const Duration(milliseconds: 950));
      expect(ctrl.get('i'), 4.0);
      // 已到末步，计时器被取消，不会再留下待处理的定时器。
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('播放时手动步进、触摸轨道、离开前台和销毁都会停止计时', (tester) async {
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleNoAdjacent));
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      final play = find.byKey(const ValueKey('guga-step-play-i'));
      final track = find.byKey(const ValueKey('guga-step-summary-i'));
      for (final action in [
        find.byKey(const ValueKey('guga-step-next-i')),
        track,
      ]) {
        await tester.tap(play);
        await tester.pump();
        expect(find.bySemanticsLabel('暂停'), findsOneWidget);
        await tester.tap(action);
        await tester.pump(const Duration(seconds: 2));
        expect(ctrl.get('i'), 3);
        expect(find.bySemanticsLabel('播放'), findsOneWidget);
        ctrl.resetState();
        await tester.pump();
      }
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.paused,
      ]) {
        await tester.tap(play);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump(const Duration(seconds: 2));
        expect(ctrl.get('i'), 2);
        expect(find.bySemanticsLabel('播放'), findsOneWidget);
      }
      await tester.tap(play);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(ctrl.get('i'), 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('方向键和读屏增减保持焦点，减少动态效果时格子和区间同步更新', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(gugaUiExampleBinarySearch),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: GugaUiDocumentView(controller: ctrl),
            ),
          ),
        ),
      );
      final track = find.byKey(const ValueKey('guga-step-summary-s'));
      final focus = Focus.of(tester.element(track));
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ctrl.get('s'), 2);
      final summary = tester.getSemantics(track);
      expect(summary.label, contains('第 2 步，共 3 步'));
      expect(summary.label, contains('2 次比较'));
      final semantics = summary.owner!;
      semantics.performAction(summary.id, SemanticsAction.increase);
      await tester.pump();
      expect(ctrl.get('s'), 3);
      expect(find.bySemanticsLabel('重新演示'), findsOneWidget);
      semantics.performAction(summary.id, SemanticsAction.decrease);
      await tester.pump();
      expect(ctrl.get('s'), 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(ctrl.get('s'), 1);
      expect(focus.hasPrimaryFocus, isTrue);
      expect(
        tester
            .widget<AnimatedPositioned>(find.byType(AnimatedPositioned))
            .duration,
        Duration.zero,
      );
      final cells = tester.widgetList<AnimatedContainer>(
        find.descendant(
          of: find.byKey(const ValueKey('guga-node-arr')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(cells, hasLength(7));
      expect(cells.every((cell) => cell.duration == Duration.zero), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('步进器在屏幕内滚出局部视口后暂停，滚回不会自动恢复', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          _doc(
            '{"kind":"node","id":"n","type":"stepper","props":{"label":"步","bind":"i"}}',
            state:
                '{"i":{"type":"number","initial":0,"min":0,"max":5,"step":1}}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 180,
                width: 350,
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      GugaUiDocumentView(controller: ctrl),
                      const SizedBox(height: 700),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('guga-step-play-i')));
      await tester.pump(const Duration(milliseconds: 950));
      expect(ctrl.get('i'), 1);
      scroll.jumpTo(160);
      await tester.pump();
      await tester.pump();
      scroll.jumpTo(0);
      await tester.pump(const Duration(seconds: 2));
      expect(ctrl.get('i'), 1);
      expect(find.bySemanticsLabel('播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('math 占位符替换为当前数值并带颜色', (tester) async {
      final out = gugaTexSubstitute(r'dp[<<i>>] = <<a:blue>> + <<b>>', {
        'i': 3,
        'a': 2.0,
        'b': 1.5,
      }, dark: false);
      expect(out, startsWith('dp[{3}]'));
      expect(out, contains(r'\textcolor{#204fa9}'));
      expect(out, contains('{2}'));
      expect(out, endsWith('{1.5}'));
    });

    testWidgets('code 组件显示行号、语言并保持行高一致', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          _doc(
            '{"kind":"node","id":"n","type":"code","props":{"lang":"python","source":"a = 1\\nb = 2\\nprint(a + b)","highlight":[2]}}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      expect(find.text('Python'), findsOneWidget);
      expect(_highlightedLines(tester), [2]);
      expect(find.text('1\n2\n3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('代码高亮按状态动态切换并拒绝越界状态', (tester) async {
      final doc = parseGugaUiJsonl('''
{"kind":"start","version":1,"root":"r","state":{"i":{"type":"number","initial":1,"min":1,"max":3,"step":1}},"computed":{}}
{"kind":"node","id":"r","type":"card","props":{},"children":["n"]}
{"kind":"node","id":"n","type":"code","props":{"lang":"python","source":"a = 1\\nb = 2\\nprint(a + b)","highlight":[{"ref":"i"}]}}
{"kind":"end"}
''');
      validateUiRuntime(doc);
      final ctrl = GugaUiController(doc);
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      expect(_highlightedLines(tester), [1]);
      ctrl.set('i', 3);
      await tester.pump();
      expect(_highlightedLines(tester), [3]);
      expect(tester.takeException(), isNull);
    });

    test('代码高亮拒绝未知引用、越界和非整数，状态提交失败时回滚', () {
      const line =
          r'{"kind":"node","id":"n","type":"code","props":{"lang":"python","source":"a\nb","highlight":[{"ref":"i"}]}}';
      _expectRejected(line);
      const state =
          '{"i":{"type":"number","initial":1,"min":1,"max":3,"step":1}}';
      final doc = parseGugaUiJsonl(_doc(line, state: state));
      final ctrl = GugaUiController(doc);
      addTearDown(ctrl.dispose);
      expect(() => ctrl.set('i', 3), throwsA(isA<GugaUiProtocolException>()));
      expect(ctrl.get('i'), 1);
      for (final expr in [
        '{"op":"div","args":[3,2]}',
        '{"op":"add","args":[1,2]}',
      ]) {
        final invalid = parseGugaUiJsonl(
          _doc(line.replaceFirst('{"ref":"i"}', expr)),
        );
        expect(
          () => validateUiRuntime(invalid),
          throwsA(isA<GugaUiProtocolException>()),
        );
      }
    });

    testWidgets('步进器联动代码与公式，末步返回后高亮恢复', (tester) async {
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleStairs));
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      final next = find.byKey(const ValueKey('guga-step-next-i'));
      await tester.ensureVisible(next);
      expect(_highlightedLines(tester), [4]);
      for (var i = 2; i < 5; i++) {
        await tester.tap(next);
        await tester.pump();
      }
      expect(_highlightedLines(tester), [5]);
      await tester.tap(find.byKey(const ValueKey('guga-step-prev-i')));
      await tester.pump();
      expect(_highlightedLines(tester), [4]);
    });

    testWidgets('标题素净：旧消息的 icon 不渲染成色块，tag 作为右侧灰色状态', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          _doc(
            '{"kind":"node","id":"n","type":"text","props":{"value":"爬楼梯","style":"heading","icon":"stairs","tag":"i = 4"}}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      expect(find.byIcon(Icons.stairs_rounded), findsNothing);
      final title = tester.getRect(find.text('爬楼梯'));
      final tag = tester.getRect(find.text('i = 4'));
      expect(tag.left, greaterThan(title.right));
      expect(tester.takeException(), isNull);
    });
  });

  group('本机课表组件', () {
    test('同日首尾相接的考试不产生冲突', () {
      final t = _term()
        ..saveExam(
          LocalExam(
            id: 'adjacent',
            name: '离散数学',
            date: '2026-12-18',
            start: '12:00',
            end: '13:00',
            location: '',
          ),
        );
      final timeline = buildExamTimeline(
        t,
        today: DateTime.utc(2026, 12, 14),
        now: DateTime(2026, 12, 14, 8),
      );
      expect(
        timeline.entries.singleWhere((e) => e.exam.id == 'adjacent').overlaps,
        isEmpty,
      );
      expect(
        timeline.entries.singleWhere((e) => e.exam.id == 'ex-clash').clashes,
        ['高等数学'],
      );
    });

    test('考试时间线：按日期排序、识别同日时间重叠、统计间隔', () {
      final m = buildExamTimeline(
        _term(),
        today: DateTime.utc(2026, 12, 14),
        now: DateTime(2026, 12, 14, 8),
      );
      expect(m.entries.map((e) => e.exam.id), [
        'ex-math',
        'ex-clash',
        'ex-eng',
      ]);
      expect(m.entries[0].daysLeft, 4);
      expect(m.entries[0].clashes, ['线性代数']);
      expect(m.entries[1].clashes, ['高等数学']);
      expect(m.entries[1].overlaps.single.start, '10:00');
      expect(m.entries[1].overlaps.single.end, '11:00');
      expect(m.entries[0].overlaps.single.start, '10:00');
      expect(m.entries[0].overlaps.single.end, '11:00');
      expect(m.entries[2].clashes, isEmpty);
      // 18 日到 24 日之间完整空出 5 天
      expect(m.entries[1].gapDays, 5);
      expect(m.days.where((d) => d.count > 1).length, 1);
      expect(m.days.first.date, DateTime.utc(2026, 12, 14));
      expect(m.days.length, 31);
    });

    test('考试时间线：examIds 过滤，范围外的考试不出现', () {
      final m = buildExamTimeline(
        _term(),
        today: DateTime.utc(2026, 12, 14),
        from: '2026-12-19',
        to: '2026-12-31',
      );
      expect(m.entries.map((e) => e.exam.id), ['ex-eng']);
      final only = buildExamTimeline(
        _term(),
        today: DateTime.utc(2026, 12, 14),
        ids: {'ex-math'},
      );
      expect(only.entries.map((e) => e.exam.id), ['ex-math']);
    });

    test('周课表：课程来自本机课表，考试按时间映射到节次', () {
      final m = buildWeekGrid(
        _term(),
        date: DateTime.utc(2026, 12, 16),
        today: DateTime.utc(2026, 12, 14),
      );
      expect(m.monday, DateTime.utc(2026, 12, 14));
      expect(m.days.length, 7);
      expect(m.todayCol, 0);
      final math = m.blocks.firstWhere((b) => b.title == '高等数学');
      expect((math.col, math.row1, math.row2), (0, 1, 2));
      final eng = m.blocks.firstWhere((b) => b.title == '大学英语');
      expect((eng.col, eng.row1, eng.row2), (2, 5, 6));
      final exam = m.blocks.firstWhere(
        (b) => b.kind == GugaWeekKind.exam && b.sub == '高等数学',
      );
      expect(exam.col, 4);
      expect(exam.row1, lessThanOrEqualTo(exam.row2));
      expect(m.hasChanges, isFalse);
    });

    test('周课表：调课预览用虚线标出原位置并在新位置画实心块，无法对应时只给提示', () {
      final term = _term();
      final m = buildWeekGrid(
        term,
        date: DateTime.utc(2026, 12, 14),
        today: DateTime.utc(2026, 12, 14),
        changes: [
          {
            'op': 'move',
            'name': '高等数学',
            'date': '2026-12-14',
            'start_section': 1,
            'to_date': '2026-12-15',
            'to_start_section': 3,
            'to_end_section': 4,
          },
        ],
      );
      expect(m.note, isNull, reason: m.note);
      expect(m.hasChanges, isTrue);
      final ghost = m.blocks.where((b) => b.kind == GugaWeekKind.ghost);
      final moved = m.blocks.where((b) => b.kind == GugaWeekKind.moved);
      expect(ghost.length, 1);
      expect((ghost.first.col, ghost.first.row1), (0, 1));
      expect(moved.length, 1);
      expect((moved.first.col, moved.first.row1, moved.first.row2), (1, 3, 4));
      // 被调走的那节课不再以普通块出现
      expect(
        m.blocks.where(
          (b) => b.kind == GugaWeekKind.course && b.title == '高等数学',
        ),
        isEmpty,
      );

      final cancel = buildWeekGrid(
        term,
        date: DateTime.utc(2026, 12, 14),
        today: DateTime.utc(2026, 12, 14),
        changes: [
          {
            'op': 'cancel',
            'name': '高等数学',
            'date': '2026-12-14',
            'start_section': 1,
          },
        ],
      );
      expect(cancel.note, isNull, reason: cancel.note);
      expect(
        cancel.blocks.where((b) => b.kind == GugaWeekKind.ghost).length,
        1,
      );
      expect(cancel.blocks.where((b) => b.kind == GugaWeekKind.moved), isEmpty);

      final bad = buildWeekGrid(
        term,
        date: DateTime.utc(2026, 12, 14),
        today: DateTime.utc(2026, 12, 14),
        changes: [
          {'name': '不存在的课', 'date': '2026-12-15'},
        ],
      );
      expect(bad.note, isNotNull);
      expect(bad.blocks.where((b) => b.kind == GugaWeekKind.moved), isEmpty);
    });

    testWidgets('timeline 与 week_grid 在浅色/深色/窄屏渲染且点击考试触发 open_exam', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final term = _term();
      final opened = <String>[];
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleSchedule.replaceFirst(
            '"type":"timeline","props":{}',
            '"type":"timeline","props":{"from":"2026-12-14"}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          _host(
            GugaUiDocumentView(
              controller: ctrl,
              term: term,
              dispatcher: GugaActionDispatcher(
                callbacks: GugaActionCallbacks(
                  onOpenExam: (id) async {
                    opened.add(id ?? '');
                    return true;
                  },
                ),
              ),
            ),
            dark: dark,
            width: 330,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('近期考试与课表'), findsOneWidget);
      await tester.tap(find.text('高等数学').first);
      await tester.pump();
      expect(opened, ['ex-math']);
    });

    testWidgets('冲突提示给出重叠时段，缺失地点显示占位', (tester) async {
      final term = _term()
        ..saveExam(
          LocalExam(
            id: 'ex-no-room',
            name: '无考场考试',
            date: '2026-12-18',
            start: '10:30',
            end: '11:30',
          ),
        );
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleSchedule.replaceFirst(
            '"type":"timeline","props":{}',
            '"type":"timeline","props":{"from":"2026-12-14"}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        _host(GugaUiDocumentView(controller: ctrl, term: term)),
      );
      final conflicts = tester.widgetList<Text>(find.textContaining('冲突'));
      expect(conflicts.length, 3);
      expect(
        conflicts.any((text) => text.data!.contains('10:00–11:00 冲突')),
        isTrue,
      );
      expect(
        conflicts.any((text) => text.data!.contains('10:30–11:00 冲突')),
        isTrue,
      );
      expect(find.textContaining('地点未录入'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('考试密度条保持普通颜色，冲突时间包含在考试行读屏文本中', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleSchedule.replaceFirst(
            '"type":"timeline","props":{}',
            '"type":"timeline","props":{"from":"2026-12-14"}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        _host(GugaUiDocumentView(controller: ctrl, term: _term())),
      );
      expect(
        find.bySemanticsLabel(RegExp('高等数学.*09:00–11:00.*冲突时段：10:00 到 11:00')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('没有课表数据时显示说明而不是崩溃', (tester) async {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleSchedule.replaceFirst(
            '"type":"timeline","props":{}',
            '"type":"timeline","props":{"from":"2026-12-14"}',
          ),
        ),
      );
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
      await tester.pump();
      expect(find.textContaining('需要本机课表'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('讲解质量兜底', () {
    const weak = '''
{"kind":"start","version":1,"root":"r","state":{"n":{"type":"number","initial":3,"min":1,"max":6,"step":1}},"computed":{"y":{"op":"at","args":[{"ref":"n"},1,1,2,3,5,8,13]}}}
{"kind":"node","id":"r","type":"card","props":{},"children":["h","s","m","f"]}
{"kind":"node","id":"h","type":"text","props":{"value":"爬楼梯","style":"heading"}}
{"kind":"node","id":"s","type":"slider","props":{"label":"台阶数","bind":"n"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"走法","value":{"ref":"y"},"digits":0}}
{"kind":"node","id":"f","type":"math","props":{"tex":"dp[3] = 2 + 1 = 3"}}
{"kind":"end"}
''';

    test('识别缺图示与公式写死；缺图标不算问题', () {
      final issues = gugaTeachingIssues(parseGugaUiJsonl(weak), stepwise: true);
      expect(issues, contains(GugaTeachingIssue.noVisual));
      expect(issues, contains(GugaTeachingIssue.staticFormula));
      expect(issues, hasLength(3));
      expect(issues, contains(GugaTeachingIssue.noStepper));
      expect(gugaTeachingNeedsUpgrade(issues), isTrue);
    });

    test('升级结果更好时采用，且只请求一次', () async {
      final prompts = <String>[];
      final out = await normalizeUiAnswer(
        '先看图：\n${GugaUiPromptBuilder.wrap(weak)}',
        userIntent: '讲讲爬楼梯动态规划',
        repair: (p) async {
          prompts.add(p);
          return GugaUiPromptBuilder.wrap(gugaUiExampleStairs);
        },
      );
      expect(prompts.length, 1);
      expect(prompts.single, contains('缺少图示'));
      expect(out, contains('"type":"diagram"'));
      expect(out, startsWith('先看图'));
    });

    test('升级失败或更差时保留原卡片，不降级成文字', () async {
      for (final reply in [
        '抱歉',
        GugaUiPromptBuilder.wrap(weak),
        GugaUiPromptBuilder.wrap('{"kind":"start"'),
      ]) {
        final out = await normalizeUiAnswer(
          GugaUiPromptBuilder.wrap(weak),
          userIntent: '讲讲爬楼梯动态规划',
          repair: (_) async => reply,
        );
        expect(out, contains('"id":"m"'), reason: reply);
        expect(out, contains('```guga-ui'));
      }
    });

    test('规划器和计算器已有联动指标时不为缺图重试，明确要图或逐步时仍检查', () async {
      final calculator = GugaUiPromptBuilder.wrap('''
{"kind":"start","version":1,"root":"r","state":{"days":{"type":"number","min":1,"initial":7,"max":30,"step":1}},"computed":{}}
{"kind":"node","id":"r","type":"card","props":{},"children":["s","n"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"天数","bind":"days"}}
{"kind":"node","id":"n","type":"metric","props":{"label":"合计","value":{"op":"mul","args":[{"ref":"days"},3]}}}
{"kind":"end"}
''');
      for (final (task, expected) in [
        ('制作交互式复习规划器，天数滑块，用指标显示总小时数', 0),
        ('做交互式绩点计算器，用滑块和指标', 0),
        ('做交互式成绩目标反推计算器，用滑块调节目标分数', 0),
        ('做一个滑块并画图展示学习总时长', 1),
        ('01 背包算法交互演示', 1),
      ]) {
        var calls = 0;
        final output = await normalizeUiAnswer(
          calculator,
          userIntent: task,
          repair: (_) async {
            calls++;
            return '';
          },
        );
        expect(calls, expected, reason: task);
        expect(output, calculator, reason: task);
      }
    });

    test('非讲解任务与达标卡片不会额外请求模型', () async {
      var calls = 0;
      Future<String> count(String _) async {
        calls++;
        return '';
      }

      await normalizeUiAnswer(
        GugaUiPromptBuilder.wrap(weak),
        userIntent: '帮我算算绩点',
        repair: count,
      );
      await normalizeUiAnswer(
        GugaUiPromptBuilder.wrap(gugaUiExampleBinarySearch),
        userIntent: '讲讲二分查找',
        repair: count,
      );
      expect(calls, 0);
    });
  });

  group('cells 指针与区间', () {
    testWidgets('二分查找：指针与虚线框随步骤移动，末步播放键变为重新演示', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final ctrl = GugaUiController(
        parseGugaUiJsonl(gugaUiExampleBinarySearch),
      );
      addTearDown(ctrl.dispose);
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          _host(GugaUiDocumentView(controller: ctrl), dark: dark, width: 320),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('L'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);
      expect(find.text('mid'), findsOneWidget);
      final l0 = tester.getCenter(find.text('L')).dx;
      await tester.tap(find.byKey(const ValueKey('guga-step-next-s')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getCenter(find.text('L')).dx, greaterThan(l0));
      await tester.tap(find.byKey(const ValueKey('guga-step-next-s')));
      await tester.pump(const Duration(milliseconds: 300));
      // 末步 L、R 落在同一格，合并成一个标签，不会互相压住。
      expect(find.text('L = R'), findsOneWidget);
      expect(find.byIcon(Icons.replay_rounded), findsOneWidget);
      expect(find.textContaining('找到了'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('标记越界或格式错误被拒', () {
      _expectRejected(
        '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"marks":[{"at":0,"label":"太长的指针名称超过八"}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"range":{"from":0}}}',
      );
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"marks":[{"at":5,"label":"L"}]}}',
        ),
      );
      expect(() => validateUiRuntime(doc), throwsA(anything));
    });
  });
}

void _plotTests() {
  group('function_plot', () {
    test('二次函数：顶点、零点、与 y 轴交点由本机计算，无实根时零点不出现', () {
      final ctrl = GugaUiController(
        parseGugaUiJsonl(gugaUiExampleGeneralQuadratic),
      );
      addTearDown(ctrl.dispose);
      final plot = ctrl.document.nodes['plot']!.props;
      var m = buildGugaPlot(plot, ctrl.snapshot);
      expect((m.y0, m.y1), (-8.0, 10.0));
      expect(m.points.first.x, 1);
      expect(m.points.first.y, -4);
      final roots = m.points.where((p) => p.hollow).map((p) => p.x).toList();
      expect(roots, [-1, 3]);
      expect(m.points.last.y, -3);
      expect(m.guides.single.v, 1);

      ctrl.set('c', 6.0); // Δ = 4 - 24 < 0
      m = buildGugaPlot(plot, ctrl.snapshot);
      final visible = m.points.where(
        (p) => p.hollow && p.x >= m.x0 && p.x <= m.x1,
      );
      expect(visible, isEmpty);
    });

    test('1/x 在 0 附近断线、自动纵轴不被渐近线压扁', () {
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"function_plot","props":{"x":[-4,4],"fns":[{"y":{"op":"div","args":[1,{"ref":"x"}]}}]}}',
        ),
      );
      final m = buildGugaPlot(doc.nodes['n']!.props, const {});
      expect(m.brokenNear(0, 0), isTrue);
      expect(m.y1 - m.y0, lessThan(200));
    });

    test('point 的 x 引用同名状态时不会被自变量覆盖', () {
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"function_plot","props":{"x":[-4,4],"y":[-1,20],"fns":[{"y":{"op":"mul","args":[{"ref":"x"},{"ref":"x"}]}}],"points":[{"x":{"ref":"x"}}]}}',
          state: '{"x":{"type":"number","initial":2,"min":0,"max":3,"step":1}}',
        ),
      );
      final ctrl = GugaUiController(doc);
      addTearDown(ctrl.dispose);
      final m = buildGugaPlot(doc.nodes['n']!.props, ctrl.snapshot);
      expect((m.points.single.x, m.points.single.y), (2.0, 4.0));
    });

    test('非法属性被拒，整段范围都画不出时运行时报错', () {
      _expectRejected(
        '{"kind":"node","id":"n","type":"function_plot","props":{"x":[0,500],"fns":[{"y":1}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"function_plot","props":{"x":[0,1],"fns":[]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"function_plot","props":{"x":[0,1],"fns":[{"y":{"ref":"zz"}}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"function_plot","props":{"x":[0,1],"fns":[{"y":1}],"guides":[{"x":1,"y":2}]}}',
      );
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"function_plot","props":{"x":[1,5],"fns":[{"y":{"op":"sqrt","args":[{"op":"sub","args":[0,{"ref":"x"}]}]}}]}}',
        ),
      );
      expect(() => validateUiRuntime(doc), throwsA(anything));
    });
  });

  group('geometry', () {
    test('勾股定理：三个正方形都朝外，面积文字随状态更新', () {
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExamplePythagoras));
      addTearDown(ctrl.dispose);
      final props = ctrl.document.nodes['fig']!.props;
      var m = computeGugaGeometry(props, ctrl.snapshot);
      final squares = m.shapes.where((s) => s.kind == 'square').toList();
      // a 边正方形在 y 轴左侧，b 边在 x 轴下方，c 边在斜边外侧（x/3+y/4>1 一侧）。
      expect(squares[0].pts.every((p) => p.dx <= 0), isTrue);
      expect(squares[1].pts.every((p) => p.dy <= 0), isTrue);
      expect(
        squares[2].pts.every((p) => p.dx / 4 + p.dy / 3 >= 1 - 1e-9),
        isTrue,
      );
      expect(squares.map((s) => s.label), ['a² = 9', 'b² = 16', 'c² = 25']);
      ctrl.set('a', 5.0);
      ctrl.set('b', 2.0);
      m = computeGugaGeometry(props, ctrl.snapshot);
      expect(m.shapes[2].label, 'c² = 29');
      expect(m.bounds.left, lessThan(-4.9));
    });

    test('非法属性被拒', () {
      _expectRejected(
        '{"kind":"node","id":"n","type":"geometry","props":{"points":{"A":[0,0],"B":[1,0]},"shapes":[{"kind":"segment","of":["A","Z"]}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"geometry","props":{"points":{"A":[0,0],"B":[1,0]},"shapes":[{"kind":"star","of":["A","B"]}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"geometry","props":{"points":{"A":[0,0],"B":[1,0]},"shapes":[{"kind":"polygon","of":["A","B"]}]}}',
      );
      _expectRejected(
        '{"kind":"node","id":"n","type":"geometry","props":{"points":{"A":[0,0],"B":[1,0]},"shapes":[{"kind":"segment","of":["A","B"],"label":"<<nope>>"}]}}',
      );
    });
  });

  group('绘图组件渲染', () {
    for (final (name, source) in [
      ('二次函数', gugaUiExampleQuadratic),
      ('勾股定理', gugaUiExamplePythagoras),
    ]) {
      testWidgets('$name 浅色/深色窄屏渲染、拖动后重绘不报错', (tester) async {
        tester.view.physicalSize = const Size(360 * 3, 1000 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final ctrl = GugaUiController(parseGugaUiJsonl(source));
        addTearDown(ctrl.dispose);
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            _host(GugaUiDocumentView(controller: ctrl), dark: dark, width: 320),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
        ctrl.set('a', ctrl.document.header.state['a']!.max!);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('未注册'), findsNothing);
        expect(find.textContaining('渲染异常'), findsNothing);
      });
    }
  });
}
