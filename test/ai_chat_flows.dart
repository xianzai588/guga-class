part of 'ai_lesson_test.dart';

// 只在应用的 HTTP 和存储边界提供测试环境，所有操作都从正式聊天入口触发。
class _ChatFlow {
  _ChatFlow(
    this.tester,
    List<_Response> responses, {
    this.chat,
    this.plans,
    List<String>? paths,
  }) : client = _Client(responses, paths: paths);

  final WidgetTester tester;
  final _Client client;
  final _Chat? chat;
  final StudyPlanStore? plans;
  final store = _Store();

  Future<void> mount({bool active = true}) => tester.pumpWidget(
    _app(
      AssistantPage(
        store,
        active: active,
        storage: chat,
        studyPlanStore: plans,
      ),
    ),
  );

  Future<void> start() async {
    _size(tester, const Size(393, 940));
    _seed();
    final previous = HttpOverrides.current;
    HttpOverrides.global = _Overrides(client);
    addTearDown(() => HttpOverrides.global = previous);
    addTearDown(store.dispose);
    await mount();
    await tester.pumpAndSettle();
  }

  Future<void> flush([int frames = 4]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
  }

  Future<void> send(String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await flush();
  }

  Future<void> reply(int index, String text) async {
    final response = client.responses[index];
    response.delta(text);
    unawaited(response.finish());
    await flush(6);
  }

  Future<void> tap(String label) async {
    await tester.ensureVisible(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await flush();
  }
}

const _planner = '''
下面是可以调整的规划。
```guga-ui
{"kind":"start","version":1,"root":"root","state":{"duration":{"type":"number","initial":35,"min":15,"max":90,"step":5}},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{},"children":["s","save"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"练习时长","bind":"duration","unit":"分钟"}}
{"kind":"node","id":"save","type":"button","props":{"label":"检查并安排","action":{"type":"save_plan","plan":{"title":"周练习","days":5,"tasks":[{"subject":"语言","title":"听力","minutes":{"ref":"duration"}},{"subject":"实验","title":"记录","minutes":50}]}}}}
{"kind":"end"}
```
''';

void _chatFlowTests() {
  testWidgets('完整规划器经统一分行预览、调整和确认，重开仓库校验真实字段和来源去重', (tester) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('plan-flow-'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final plans = StudyPlanStore(root: dir);
    addTearDown(plans.dispose);
    final chat = _Chat();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat, plans: plans);
    await flow.start();
    final workspaceId = flow.store.book.active.id;
    await flow.send('给我可调节的学习规划器');
    await flow.reply(0, _planner);
    expect(flow.client.requests, hasLength(1));
    parseGugaUiJsonl(
      _planner.split('```guga-ui').last.split('```').first.trim(),
    );
    expect(chat.saved?.messages.last['content'], contains('检查并安排'));
    expect(find.text('检查并安排'), findsOneWidget);
    await flow.tap('检查并安排');
    expect(find.text('预览与调整'), findsOneWidget);
    expect(find.text('时长'), findsNWidgets(2));
    expect(plans.plansFor(workspaceId), isEmpty);
    final originalStart = tester
        .widget<Text>(find.textContaining(RegExp(r'^\d\d:\d\d–')).first)
        .data!
        .split('–')
        .first;
    int minute(String value) =>
        int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));
    await tester.tap(find.byTooltip('推后 15 分钟').first);
    await flow.flush();
    await flow.tap('确认保存计划');
    for (var i = 0; i < 40 && plans.plansFor(workspaceId).isEmpty; i++) {
      await flow.flush(1);
    }
    expect(plans.plansFor(workspaceId), hasLength(1));
    final saved = plans.plansFor(workspaceId).single;
    expect(saved.origin, contains(chat.saved!.messages.last['runId']));
    expect(saved.tasks.map((t) => t.plannedMinutes), [35, 50]);
    expect(saved.tasks.every((t) => t.hasValidSlot), isTrue);
    expect(minute(saved.tasks.first.start!), minute(originalStart) + 15);
    final before = await tester.runAsync(
      () async => (await plans.file()).readAsBytes(),
    );
    await flow.tap('检查并安排');
    if (find.text('确认保存计划').evaluate().isNotEmpty) {
      await flow.tap('确认保存计划');
    }
    await flow.flush(15);
    await tester.runAsync(() async {
      final restarted = StudyPlanStore(root: dir);
      await restarted.load();
      expect(restarted.plansFor(workspaceId).single.toJson(), saved.toJson());
      expect(await (await restarted.file()).readAsBytes(), before);
      restarted.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
