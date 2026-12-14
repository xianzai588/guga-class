part of 'ai_teaching_components_test.dart';

Finder _node(String id) => find.byKey(ValueKey('guga-node-$id'));
Finder _step(String action) => find.byKey(ValueKey('guga-step-$action-s'));

GugaUiController _controller(String source) {
  final doc = parseGugaUiJsonl(source);
  validateUiRuntime(doc);
  final controller = GugaUiController(doc);
  addTearDown(controller.dispose);
  return controller;
}

List<Color> _borders(WidgetTester tester) => [
  for (final cell in tester.widgetList<AnimatedContainer>(
    find.descendant(of: _node('arr'), matching: find.byType(AnimatedContainer)),
  ))
    (cell.decoration! as BoxDecoration).border!.top.color,
];

void _acceptanceTests() {
  const colors = {
    'blue': (0xFF346BD9, 0xFF204FA9, 0xFF7EB0F7, 0xFFA5C9FF),
    'purple': (0xFF7A55D3, 0xFF6235B1, 0xFFB59AF2, 0xFFCDB7FF),
    'orange': (0xFFC9731E, 0xFF914408, 0xFFF0A35A, 0xFFFFC58B),
    'green': (0xFF149478, 0xFF08614E, 0xFF4CC4AC, 0xFF81E2CE),
    'red': (0xFFBB3444, 0xFF982031, 0xFFFF8995, 0xFFFFADB5),
  };
  test('A1 五种数据角色的浅深色线条和文字逐值匹配', () {
    for (final entry in colors.entries) {
      final c = entry.value;
      expect(gugaSeriesColor(entry.key, dark: false), Color(c.$1));
      expect(gugaTextColor(entry.key, dark: false), Color(c.$2));
      expect(gugaSeriesColor(entry.key, dark: true), Color(c.$3));
      expect(gugaTextColor(entry.key, dark: true), Color(c.$4));
    }
  });
  test('A2 卡片底上文字对比度至少 4.5，图形至少 3', () {
    for (final dark in [false, true]) {
      final bg = gugaCellFill(dark);
      expect(bg, dark ? const Color(0xFF1E2126) : Colors.white);
      double contrast(Color color) {
        final l1 = bg.computeLuminance() + .05;
        final l2 = color.computeLuminance() + .05;
        return l1 > l2 ? l1 / l2 : l2 / l1;
      }

      for (final role in colors.keys) {
        expect(
          contrast(gugaSeriesColor(role, dark: dark)),
          greaterThanOrEqualTo(3),
          reason: role,
        );
        expect(
          contrast(gugaTextColor(role, dark: dark)),
          greaterThanOrEqualTo(4.5),
          reason: role,
        );
      }
    }
  });

  testWidgets('A3 第二步格框、指针、指标与公式字符共享颜色角色', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch)..set('s', 2);
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        _host(GugaUiDocumentView(controller: ctrl), dark: dark),
      );
      await tester.pumpAndSettle();
      for (final (i, role, mark, id) in [
        (4, 'blue', 'L', 'mL'),
        (5, 'orange', 'mid', 'mM'),
        (6, 'purple', 'R', 'mR'),
      ]) {
        final ink = gugaTextColor(role, dark: dark);
        expect(_borders(tester)[i], gugaSeriesColor(role, dark: dark));
        expect(tester.widget<Text>(find.text(mark)).style!.color, ink);
        final metric = tester.widget<Text>(
          find.descendant(
            of: _node(id),
            matching: find.text('$i', findRichText: false),
          ),
        );
        expect(
          (metric.textSpan! as TextSpan).children!.first.style!.color,
          ink,
        );
        final symbols = tester.widgetList<RichText>(
          find.descendant(of: _node('eq'), matching: find.byType(RichText)),
        );
        expect(
          symbols
              .singleWhere((w) => w.text.toPlainText() == '$i')
              .text
              .style!
              .color,
          ink,
        );
      }
    }
  });

  testWidgets('A4 命中仅最后一格为绿，合并指针上下分离', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch)..set('s', 3);
    await tester.pumpWidget(
      _host(GugaUiDocumentView(controller: ctrl), width: 320),
    );
    expect(_borders(tester), [
      ...List.filled(6, gugaFaintLine(false)),
      gugaSeriesColor('green', dark: false),
    ]);
    for (final mark in ['mid', 'L = R']) {
      expect(
        tester.widget<Text>(find.text(mark)).style!.color,
        gugaTextColor('green', dark: false),
      );
    }
    for (final id in ['mL', 'mM', 'mR']) {
      final value = tester.widget<Text>(
        find.descendant(of: _node(id), matching: find.text('6')),
      );
      expect(
        (value.textSpan! as TextSpan).children!.first.style!.color,
        gugaTextColor('green', dark: false),
      );
    }
    final sixes = tester
        .widgetList<RichText>(
          find.descendant(of: _node('eq'), matching: find.byType(RichText)),
        )
        .where((v) => v.text.toPlainText() == '6');
    expect(sixes, hasLength(3));
    expect(
      sixes.every(
        (v) => v.text.style?.color == gugaTextColor('green', dark: false),
      ),
      isTrue,
    );
    final top = tester.getRect(find.text('mid'));
    final bottom = tester.getRect(find.text('L = R'));
    final cell = tester.getRect(
      find
          .descendant(
            of: _node('arr'),
            matching: find.byType(AnimatedContainer),
          )
          .last,
    );
    expect(top.bottom, lessThanOrEqualTo(cell.top));
    expect(bottom.top, greaterThanOrEqualTo(cell.bottom));
    expect(top.center.dx, closeTo(bottom.center.dx, .1));
    expect(find.text('L'), findsNothing);
    expect(find.text('R'), findsNothing);
  });

  test('A5 基础提示快照和修复请求只声明兼容能力', () async {
    final basic = GugaUiPromptBuilder.build('讲讲二分查找', mode: GugaUiMode.basic);
    expect(GugaUiPromptBuilder.build('讲讲二分查找', compact: true), basic);
    const types = [
      'card',
      'column',
      'row',
      'grid',
      'divider',
      'text',
      'metric',
      'progress',
      'callout',
      'table',
      'slider',
      'segmented',
      'checkbox',
      'bar_chart',
      'button',
      'function_plot',
      'cells',
      'matrix',
      'graph',
      'stepper',
      'math',
      'code',
    ];
    void check(String prompt) {
      expect(
        RegExp(
          r'^(\w+)(?: \+children)?\{',
          multiLine: true,
        ).allMatches(prompt).map((m) => m[1]),
        types,
      );
      expect(prompt, contains('done,srcA,srcB,cur,pick,skip,pend'));
      expect(
        prompt,
        contains(
          'metric{label:str,value:expr,digits:?0..6,unit:?str,accent:?bool}',
        ),
      );
      expect(prompt, contains('highlight:?[int]'));
      expect(
        RegExp(
          r'\b(mid|tabs|diagram|geometry|timeline|week_grid|line_chart|donut_chart|select)\b',
        ).hasMatch(prompt),
        isFalse,
      );
      expect(prompt, isNot(contains('at = -1')));
    }

    check(basic);
    final upgrade = teachingUpgradeRequest(
      GugaUiPromptBuilder.minimal,
      GugaTeachingIssue.values,
      basic: true,
    );
    check(upgrade);
    expect(upgrade, isNot(contains('highlight 请引用')));
    final requests = <String>[];
    for (final raw in [
      GugaUiPromptBuilder.minimal,
      '{"kind":"start","version":1}',
    ]) {
      await normalizeUiAnswer(
        GugaUiPromptBuilder.wrap(raw),
        userIntent: '讲讲二分查找',
        mode: GugaUiMode.basic,
        repair: (p) async {
          requests.add(p);
          return '';
        },
      );
    }
    expect(requests, hasLength(2));
    requests.forEach(check);
  });

  testWidgets('A5 旧版标题和整数高亮回放不重试', (tester) async {
    final lines = gugaUiExampleStairs
        .trim()
        .split('\n')
        .map((line) {
          final record = jsonDecode(line) as Map;
          if (record['id'] == 'h') {
            record['props'].addAll({'icon': 'stairs', 'tag': '复习'});
          }
          if (record['type'] == 'code') record['props']['highlight'] = [4];
          return jsonEncode(record);
        })
        .join('\n');
    var calls = 0;
    final answer = await normalizeUiAnswer(
      GugaUiPromptBuilder.wrap(lines),
      userIntent: '讲讲爬楼梯的递推过程',
      repair: (p) async {
        calls++;
        return '';
      },
    );
    expect(calls, 0);
    final ctrl = _controller(uiBody(answer)!);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    expect(find.text('复习'), findsOneWidget);
    expect(_highlightedLines(tester), [4]);
    ctrl.set('i', 5);
    await tester.pump();
    expect(_highlightedLines(tester), [4]);
  });

  test('B1 过程题需要步进器，函数几何及图表探索可只用滑块', () {
    for (final source in [
      gugaUiExampleBinarySearch,
      gugaUiExampleNoAdjacent,
      gugaUiExampleStairs,
    ]) {
      final slider = parseGugaUiJsonl(
        source.replaceFirst('"type":"stepper"', '"type":"slider"'),
      );
      expect(
        gugaTeachingIssues(slider, stepwise: true),
        contains(GugaTeachingIssue.noStepper),
      );
    }
    for (final source in [
      gugaUiExampleQuadratic,
      gugaUiExamplePythagoras,
      GugaUiPromptBuilder.minimal,
    ]) {
      expect(
        gugaTeachingIssues(parseGugaUiJsonl(source), stepwise: false),
        isEmpty,
      );
    }
    for (final query in ['讲解二分查找', '讲递推', '排序过程']) {
      expect(GugaUiPromptBuilder.requiresStepper(query), isTrue);
    }
  });

  test('B2 中间帧越界高亮在播放前拦下', () {
    final invalid = gugaUiExampleStairs.replaceFirst(
      '{"ref":"i"},5]},5,4]',
      '{"ref":"i"},3]},6,4]',
    );
    expect(invalid, isNot(gugaUiExampleStairs));
    final doc = parseGugaUiJsonl(invalid);
    expect(
      () => validateUiRuntime(doc),
      throwsA(
        isA<GugaUiProtocolException>().having((e) => e.nodeId, '节点', 'code'),
      ),
    );
  });

  test('B3 降级、问题增多和非复制按钮不替换，升级和修复共享一次请求', () async {
    final slide = gugaUiExampleNoAdjacent.replaceFirst('"stepper"', '"slider"');
    final original = GugaUiPromptBuilder.wrap(slide);
    final broken = GugaUiPromptBuilder.wrap('{"kind":"start","version":1}');
    final degraded = gugaUiExampleNoAdjacent.replaceFirst(
      '"id":"foot","type":"text"',
      '"id":"foot","type":"unknown"',
    );
    final action = gugaUiExampleNoAdjacent.replaceFirst(
      RegExp(r'"id":"foot".*'),
      '"id":"foot","type":"button","props":{"label":"打开","action":{"type":"open_schedule"}}}',
    );
    final worse = slide.replaceFirst(
      RegExp(r'"id":"eq".*'),
      '"id":"eq","type":"math","props":{"tex":"1+1=2"}}',
    );
    expect(
      parseGugaUiJsonl(degraded, lenientNodes: true).nodes['foot']!.isDegraded,
      isTrue,
    );
    final withButton = parseGugaUiJsonl(action);
    validateUiRuntime(withButton);
    expect(withButton.nodes['foot']!.props['action']['type'], 'open_schedule');
    expect(gugaTeachingIssues(withButton, stepwise: true), isEmpty);
    expect(gugaTeachingIssues(parseGugaUiJsonl(slide), stepwise: true), [
      GugaTeachingIssue.noStepper,
    ]);
    expect(gugaTeachingIssues(parseGugaUiJsonl(worse), stepwise: true), [
      GugaTeachingIssue.noStepper,
      GugaTeachingIssue.staticFormula,
    ]);
    for (final reply in [degraded, action, worse]) {
      var calls = 0;
      final result = await normalizeUiAnswer(
        '$original\n$broken',
        userIntent: '动态规划选数不相邻',
        repair: (p) async {
          calls++;
          return GugaUiPromptBuilder.wrap(reply);
        },
      );
      expect(calls, 1);
      expect(result, '$original\n$uiFallback');
    }
    var calls = 0;
    final result = await normalizeUiAnswer(
      '$broken\n$original',
      userIntent: '动态规划选数不相邻',
      repair: (p) async {
        calls++;
        return '';
      },
    );
    expect(calls, 1);
    expect(result, '$uiFallback\n$original');
  });

  testWidgets('B4 首帧静止、首尾禁用和重新演示', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    await tester.pump(const Duration(seconds: 3));
    expect(ctrl.get('s'), 1);
    bool clickable(String action) => tester
        .getSemantics(_step(action))
        .getSemanticsData()
        .hasAction(SemanticsAction.tap);
    expect(clickable('prev'), isFalse);
    expect(clickable('next'), isTrue);
    for (var i = 0; i < 2; i++) {
      await tester.tap(_step('next'));
      await tester.pump();
    }
    expect(clickable('next'), isFalse);
    expect(clickable('prev'), isTrue);
    expect(find.bySemanticsLabel('重新演示'), findsOneWidget);
    await tester.tap(_step('play'));
    await tester.pump();
    expect(ctrl.get('s'), 1);
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    await tester.tap(_step('play'));
    await tester.pump(const Duration(seconds: 2));
    expect(ctrl.get('s'), 1);
  });

  testWidgets('C1 播放中回退或拖动轨道均停止计时', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    for (final drag in [false, true]) {
      await tester.tap(_step('play'));
      await tester.pump(const Duration(milliseconds: 950));
      expect(ctrl.get('s'), 2);
      if (drag) {
        await tester.drag(_step('summary'), const Offset(-120, 0));
      } else {
        await tester.tap(_step('prev'));
      }
      await tester.pump(const Duration(seconds: 2));
      expect(ctrl.get('s'), 1);
      expect(find.bySemanticsLabel('播放'), findsOneWidget);
    }
  });
  testWidgets('C5 C6 Tab 从轨道到下一步和播放，语义焦点与键盘同步', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    Focus.of(tester.element(_step('summary'))).requestFocus();
    await tester.pump();
    for (final action in ['summary', 'next', 'play']) {
      if (action != 'summary') {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      final data = tester.getSemantics(_step(action)).getSemanticsData();
      expect(data.flagsCollection.isFocused, Tristate.isTrue, reason: action);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(seconds: 2));
    expect(ctrl.get('s'), 1);
  });

  testWidgets('C6 数组仅提供一段合并的读屏描述', (tester) async {
    final ctrl = _controller(gugaUiExampleBinarySearch)..set('s', 2);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    expect(
      find.bySemanticsLabel(RegExp('数组 1，3，5，7，9，11，13.*mid 在 5.*区间 4 到 6')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('11'), findsNothing);
    expect(tester.getSemantics(_step('summary')).label, contains('11 小于 13'));
  });

  testWidgets('C6 读屏摘要只跟随本步关联的解释，其他参数变化时同步更新', (tester) async {
    final ctrl = _controller("""
{"kind":"start","version":1,"root":"root","state":{"s":{"type":"number","initial":1,"min":1,"max":3,"step":1},"x":{"type":"number","initial":2,"min":1,"max":3,"step":1}},"computed":{"v":{"op":"add","args":[{"ref":"s"},{"ref":"x"}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["note","why","p","sl"]}
{"kind":"node","id":"note","type":"callout","props":{"value":{"op":"if","args":[{"op":"lt","args":[{"ref":"x"},3]},"无关信息","普通说明"]}}}
{"kind":"node","id":"why","type":"callout","props":{"value":{"op":"if","args":[{"op":"lt","args":[{"ref":"v"},4]},"继续寻找","已经找到"]}}}
{"kind":"node","id":"p","type":"stepper","props":{"label":"演示","bind":"s"}}
{"kind":"node","id":"sl","type":"slider","props":{"label":"参数","bind":"x"}}
{"kind":"end"}
""");
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    String label() => tester.getSemantics(_step('summary')).label;
    expect(label(), contains('继续寻找'));
    expect(label(), isNot(contains('无关信息')));
    ctrl.set('x', 3);
    await tester.pump();
    expect(label(), contains('已经找到'));
    expect(label(), isNot(contains('普通说明')));
  });

  test('D1 仅指针可以用 −1 隐藏，其余非法下标拒绝', () {
    expect(GugaUiPromptBuilder.rules, contains('at = -1'));
    for (final at in [-1, -2, 2, 0.5]) {
      final doc = parseGugaUiJsonl(
        _doc(
          '{"kind":"node","id":"n","type":"cells","props":{"items":[1,2],"marks":[{"at":$at,"label":"L"}]}}',
        ),
      );
      if (at == -1) {
        validateUiRuntime(doc);
      } else {
        expect(
          () => validateUiRuntime(doc),
          throwsA(isA<GugaUiProtocolException>()),
        );
      }
    }
  });
  testWidgets('D2 D3 找 12 逐帧清空并回退复原', (tester) async {
    expect(
      GugaUiPromptBuilder.example('二分查找目标为 12'),
      gugaUiExampleBinarySearchMiss,
    );
    final ctrl = _controller(gugaUiExampleBinarySearchMiss);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    List<Color>? third;
    Rect? frame;
    final range = find.byType(AnimatedPositioned);
    for (final (step, l, m, r, v) in [
      (1, 0, 3, 6, 7),
      (2, 4, 5, 6, 11),
      (3, 6, 6, 6, 13),
      (4, 6, -1, 5, '—'),
    ]) {
      if (step > 1) {
        await tester.tap(_step('next'));
        await tester.pumpAndSettle();
      }
      expect(
        (ctrl.get('lo'), ctrl.get('mid'), ctrl.get('hi'), ctrl.get('val')),
        (l, m, r, v),
      );
      expect(range, step < 4 ? findsOneWidget : findsNothing);
      expect(find.text('mid'), step < 4 ? findsOneWidget : findsNothing);
      if (step == 3) {
        third = _borders(tester);
        frame = tester.getRect(range);
        expect(third.last, gugaSeriesColor('orange', dark: false));
      }
    }
    expect(ctrl.get('count'), 3);
    expect(find.textContaining('未找到'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('数组 .*mid')), findsNothing);
    expect(_borders(tester), List.filled(7, gugaFaintLine(false)));
    await tester.tap(_step('prev'));
    await tester.pumpAndSettle();
    expect(find.text('mid'), findsOneWidget);
    expect(find.text('L = R'), findsOneWidget);
    expect(tester.getRect(range), frame);
    expect(_borders(tester), third);
    expect(find.textContaining('未找到'), findsNothing);
  });

  test('E1 同一坐标范围下的抛物线、水平线和无实根分支', () {
    final ctrl = _controller(gugaUiExampleQuadratic);
    for (final a in [1, 0, -1]) {
      ctrl.set('a', a);
      final m = buildGugaPlot(
        ctrl.document.nodes['plot']!.props,
        ctrl.snapshot,
      );
      expect((m.x0, m.x1, m.y0, m.y1), (-5, 5, -8, 10));
      expect(m.points.length, a == 1 ? 3 : (a == 0 ? 0 : 1));
      if (a == 0) {
        expect(m.curves.single.ys.toSet(), {-4});
        expect(m.guides, isEmpty);
      } else {
        final vertex = m.points.first;
        expect(
          (vertex.x, vertex.y, vertex.color, vertex.hollow),
          (0, -4, 'green', false),
        );
        expect(
          m.points.skip(1).map((p) => (p.x, p.y, p.hollow, p.color)),
          a == 1 ? [(-2, 0, true, 'purple'), (2, 0, true, 'purple')] : isEmpty,
        );
        expect(
          m.curves.single.ys.first!,
          a > 0 ? greaterThan(-4) : lessThan(-4),
        );
      }
    }
  });
  testWidgets('E1 拖动后屏幕与读屏都不残留失效坐标', (tester) async {
    final ctrl = _controller(gugaUiExampleQuadratic);
    await tester.pumpWidget(_host(GugaUiDocumentView(controller: ctrl)));
    expect(
      find.textContaining('顶点 (0, −4)', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('函数图像.*零点 .−2, 0.*零点 .2, 0')),
      findsOneWidget,
    );
    for (final a in [0, -1]) {
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('上一步'));
        await tester.pumpAndSettle();
      }
      expect(ctrl.get('a'), a);
      expect(find.textContaining(a == 0 ? '水平直线' : '没有实零点'), findsOneWidget);
      expect(
        find.textContaining('顶点', findRichText: true),
        a == 0 ? findsNothing : findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('函数图像.*顶点')),
        a == 0 ? findsNothing : findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('函数图像.*零点')), findsNothing);
      expect(find.textContaining('零点 (', findRichText: true), findsNothing);
    }
  });
  test('E3 零边、三点共线和非直角不画直角符号且解释原因', () {
    for (final (point, reason) in [
      ([0, 0], '边长为 0'),
      ([-1, 0], '共线'),
      ([2, 0], '共线'),
      ([1, 1], '不垂直'),
      ([0, 1], ''),
    ]) {
      final model = computeGugaGeometry({
        'points': {
          'A': [1, 0],
          'B': [0, 0],
          'C': point,
        },
        'shapes': [
          {
            'kind': 'right',
            'of': ['A', 'B', 'C'],
          },
        ],
      }, const {});
      expect(model.shapes.length, reason.isEmpty ? 1 : 0);
      if (reason.isNotEmpty) expect(model.notices.single, contains(reason));
      expect(model.bounds.isFinite, isTrue);
    }
  });
  testWidgets('E4 考试行、日期柱和周课表不标红，仅冲突区间用红色', (tester) async {
    final term = _term();
    final week = buildWeekGrid(term, date: DateTime.utc(2026, 12, 14));
    final exams = week.blocks.where((b) => b.kind == GugaWeekKind.exam);
    expect(exams, hasLength(2));
    expect(exams.every((b) => b.title == '考试' && b.color != 'red'), isTrue);
    final ctrl = _controller(
      _doc(
        '{"kind":"node","id":"n","type":"timeline","props":{"from":"2026-12-14","to":"2026-12-31"}}',
      ),
    );
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        _host(
          GugaUiDocumentView(controller: ctrl, term: term),
          dark: dark,
        ),
      );
      await tester.pumpAndSettle();
      final red = gugaTextColor('red', dark: dark);
      final conflicts = tester.widgetList<Text>(
        find.textContaining('10:00–11:00 冲突'),
      );
      expect(conflicts, hasLength(2));
      expect(conflicts.every((w) => w.style?.color == red), isTrue);
      expect(find.textContaining(RegExp('考试 .*–')), findsNWidgets(3));
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        if (text.style?.color == red) {
          expect(text.data, contains('10:00–11:00 冲突'));
        }
      }
      for (final c in tester.widgetList<Container>(find.byType(Container))) {
        final color = (c.decoration as BoxDecoration?)?.color;
        if (color != null) {
          expect(
            color.withValues(alpha: 1),
            isNot(gugaSeriesColor('red', dark: dark)),
          );
        }
      }
    }
  });
  test('E5 同一天首尾相接的考试无冲突，地点缺失有占位', () {
    final term = _term()
      ..saveExam(
        LocalExam(
          id: 'ex-clash',
          name: '线性代数',
          date: '2026-12-18',
          start: '11:00',
          end: '12:00',
        ),
      );
    final entries = buildExamTimeline(
      term,
      today: DateTime.utc(2026, 12, 14),
    ).entries;
    expect(entries, hasLength(3));
    expect(
      entries.every((e) => e.clashes.isEmpty && e.overlaps.isEmpty),
      isTrue,
    );
    expect(entries[1].locationLabel, '地点未录入');
  });
  testWidgets('E6 打开、取消调课预览并重开课表后逐字段不变', (tester) async {
    final term = _term()..exams.clear();
    final before = jsonDecode(jsonEncode(term.toJson()));
    final preview = _controller(
      _doc(
        '{"kind":"node","id":"n","type":"week_grid","props":{"date":"2026-12-14","changes":[{"op":"move","name":"高等数学","date":"2026-12-14","start_section":1,"to_date":"2026-12-15","to_start_section":3,"to_end_section":4}]}}',
      ),
    );
    final normal = _controller(
      _doc(
        '{"kind":"node","id":"n","type":"week_grid","props":{"date":"2026-12-14"}}',
      ),
    );
    await tester.pumpWidget(
      _host(GugaUiDocumentView(controller: preview, term: term)),
    );
    expect(find.textContaining('原来的安排'), findsOneWidget);
    expect(find.text('高等数学'), findsNWidgets(2));
    expect(term.toJson(), before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _host(GugaUiDocumentView(controller: normal, term: term)),
    );
    expect(find.textContaining('原来的安排'), findsNothing);
    expect(term.toJson(), before);
    expect(tester.takeException(), isNull);
  });
}
