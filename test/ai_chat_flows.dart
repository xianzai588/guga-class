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

  Future<void> start({int? limit}) async {
    _size(tester, const Size(393, 940));
    if (limit == null) {
      _seed();
    } else {
      FlutterSecureStorage.setMockInitialValues({
        'ai.profiles': jsonEncode([
          {..._profile, 'limit': limit},
        ]),
      });
    }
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

class _SeedChat extends _Chat {
  _SeedChat(this.create);
  final ChatSession Function(String id) create;
  @override
  Future<List<ChatSession>> list(String? term) async => [create(term!)];
}

void _turnPolicyTests() {
  testWidgets('正式入口跨学科短标题按当前问题组织上下文，指代追问保留最近一轮', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(6, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('今天的日程');
    await flow.reply(0, '前一次业务摘要');
    for (final (index, title) in [
      (1, '晶体塑性形变'),
      (2, 'Modular forms'),
      (3, '压强与流速的关系'),
    ]) {
      await flow.send(title);
      final body = flow.client.requests[index].body;
      final messages = body['messages'] as List;
      expect(messages, hasLength(2));
      expect(messages.first['content'], contains('正在辅导学生'));
      expect(messages.last['content'], title);
      expect(jsonEncode(body['tools']), isNot(contains('get_schedule')));
      await flow.reply(index, '解释概念 $index。');
    }
    await flow.send('上一步能用更直观的方式说吗');
    final last = flow.client.requests[4].body['messages'] as List;
    expect(last, hasLength(4));
    expect(jsonEncode(last), contains('解释概念 3'));
    await flow.reply(4, '再用一种角度说明。');
    await flow.send('只用文字解释驻波的成因');
    final text = flow.client.requests[5].body;
    expect(text['messages'], hasLength(2));
    expect(text['messages'].first['content'], contains('不要生成图解'));
    expect(jsonEncode(text['tools']), isNot(contains('get_schedule')));
    await flow.reply(5, '文字解释。');
    expect(chat.saved!.messages, hasLength(12));
    expect(flow.client.requests, hasLength(6));
  });

  testWidgets('同轮讲解和查本地安排同时成立，工具最小授权且取到结果后保留教学要求', (tester) async {
    final chat = _Chat();
    final first = _Response(200);
    final flow = _ChatFlow(tester, [first, _Response(200)], chat: chat);
    await flow.start();
    await flow.send('向初学者解释相位差，然后看我的空档，推荐今天适合做练习的时段。');
    final request = flow.client.requests.single.body;
    expect(request['messages'].first['content'], contains('正在辅导学生'));
    final tools = jsonEncode(request['tools']);
    expect(tools, contains('find_free_time'));
    expect(tools, isNot(contains('get_schedule')));
    expect(tools, isNot(contains('update_memory')));
    first.chunk(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'gap',
                  'function': {'name': 'find_free_time', 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      })}\n\n',
    );
    unawaited(first.finish());
    await flow.flush(8);
    expect(flow.client.requests, hasLength(2));
    final next = flow.client.requests.last.body['messages'];
    expect(next.first['content'], contains('正在辅导学生'));
    expect(next.last['role'], 'tool');
    await flow.reply(1, '将同一周期的两个位置相比较。');
    expect(chat.saved!.messages.last['explanation'], isTrue);
    expect(chat.saved!.messages.last['tools'], hasLength(1));
  });
}

void _conversationTests() {
  testWidgets('角色扮演中切换剧情和提及业务不会重置角色或变成真实操作，明确退出后隔离前文', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(5, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    for (final (i, pair) in [
      ('现在开始角色扮演，你扮演木匠，我是顾客，钥匙交给邻居。', '木门开了。'),
      ('记住我的课表上明天有考试，等我回来再修。', '工具留在木箱里。'),
      ('钥匙转交给送货员，原来的邻居搬走了。', '交接已完成。'),
      ('解释钥匙在哪', '在送货员那里。'),
    ].indexed) {
      await flow.send(pair.$1);
      final body = flow.client.requests[i].body;
      expect(body['messages'].first['content'], contains('虚构对话'));
      expect(body['messages'], hasLength(2 + i * 2));
      expect(body.containsKey('tools'), isFalse);
      await flow.reply(i, pair.$2);
    }
    await flow.send('退出角色扮演，今天有哪些课？');
    final fresh = flow.client.requests.last.body;
    expect(fresh['messages'], hasLength(2));
    expect(jsonEncode(fresh), isNot(contains('钥匙')));
    expect(jsonEncode(fresh['tools']), contains('get_schedule'));
    await flow.reply(4, '需要确认。');
    expect(chat.saved!.messages, hasLength(10));
    expect(
      chat.saved!.messages.take(8).every((m) => m['excludeFromReview'] == true),
      isTrue,
    );
  });

  testWidgets('长会话选择整轮原文，保留首轮、中间修订和近期消息，清除边界之前的内容不出站', (tester) async {
    final chat = _SeedChat(
      (id) => ChatSession(id)
        ..title = '会话选择检查'
        ..provider = 'https://example.org'
        ..boundary = 2
        ..messages = [
          {'role': 'user', 'content': '窗口外的信箱资料'},
          {'role': 'assistant', 'content': '不应重现'},
          {'role': 'user', 'content': '我们来角色扮演，你扮演飞行员，胸牌ZY982。'},
          {'role': 'assistant', 'content': '我佩戴胸牌。'},
          for (var i = 0; i < 80; i++) ...[
            {
              'role': 'user',
              'content':
                  '来信 $i：${i == 22
                      ? '蜡封信箱移交到星光谷'
                      : i == 49
                      ? '蜡封信箱改送青塘岛'
                      : '随笔内容' * 40}',
            },
            {'role': 'assistant', 'content': '回执 $i。'},
          ],
          {'role': 'user', 'content': '本轮网络信息禁止沿用', 'webQuery': true},
          {'role': 'assistant', 'content': '外部网页', 'webSources': []},
        ],
    );
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    await flow.start(limit: 4096);
    await tester.tap(find.byTooltip('对话列表'));
    await tester.pumpAndSettle();
    await flow.tap('会话选择检查');
    await flow.send('蜡封信箱的最后去向是？');
    expect(flow.client.requests, hasLength(1));
    final body = flow.client.requests.single.body;
    final items = body['messages'] as List;
    expect(estimateTokens(jsonEncode(items)), lessThanOrEqualTo(4096));
    expect(items.last['content'], '蜡封信箱的最后去向是？');
    final wire = jsonEncode(items);
    for (final required in ['ZY982', '星光谷', '青塘岛', '回执 79。']) {
      expect(wire, contains(required));
    }
    expect(wire.indexOf('星光谷'), lessThan(wire.indexOf('青塘岛')));
    for (final hidden in ['窗口外', '不应重现', '本轮网络', '外部网页']) {
      expect(wire, isNot(contains(hidden)));
    }
    for (int i = 1; i < items.length - 1; i += 2) {
      expect(items[i]['role'], 'user');
      expect(items[i + 1]['role'], 'assistant');
    }
    await flow.reply(0, '答复。');
    expect(chat.saved!.boundary, 2);
    expect(chat.saved!.messages, hasLength(168));
    expect(chat.saved!.summary, isEmpty);
  });
}

void _chatFlowTests() {
  _conversationTests();
  _turnPolicyTests();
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
