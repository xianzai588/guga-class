part of 'ai_lesson_test.dart';

class _MemoryChat extends _Chat {
  _MemoryChat([Data options = const {}]) {
    preferences.addAll(options);
  }
  final Data preferences = {
    'pet': 'off',
    'auto_memory': true,
    'memory_guide_seen': true,
    'provider_consents': {
      'chatMemory': {'https://example.org': 'allowAlways'},
    },
  };
  @override
  Future<Data> prefs() async => {...preferences};
  @override
  Future<void> savePrefs(Data value) async => preferences.addAll(value);
}

Future<_ChatFlow> _memoryFlow(
  WidgetTester t, {
  Data options = const {},
  int requests = 3,
}) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final dir = (await t.runAsync(
    () => Directory.systemTemp.createTemp('memory-flow-'),
  ))!;
  addTearDown(() => dir.delete(recursive: true));
  final flow = _ChatFlow(
    t,
    List.generate(requests, (_) => _Response(200)),
    chat: _MemoryChat(options),
    memory: MemoryStore(
      root: dir,
      keyProvider: () async => List.filled(32, 42),
    ),
  );
  await flow.start();
  return flow;
}

String _candidate(String text, [String category = 'preference']) =>
    '收到。\n```json\n${jsonEncode({
      'memory_candidates': [
        {'category': category, 'text': text},
      ],
    })}\n```';

extension on _ChatFlow {
  String system(int index) =>
      client.requests[index].body['messages'].first['content'] as String;
  Future<void> ask(int index, String text) async {
    await send(text);
    await until(() => client.requests.length > index);
  }

  Future<void> complete(int index, String body) async {
    await reply(index, body);
    await until(() => find.byTooltip('停止').evaluate().isEmpty);
    await flush();
  }

  MemoryStore reopen() =>
      MemoryStore(root: memory!.root, keyProvider: memory!.keyProvider);
  Future<List<MemoryItem>> records() async => (await tester.runAsync(
    () => MemoryStore(
      root: memory!.root,
      keyProvider: memory!.keyProvider,
    ).load(),
  ))!;
  Future<void> fresh() async {
    await tester.tap(find.byTooltip('新对话'));
    await flush();
  }
}

void _memoryFlows() {
  testWidgets('M3B S1 总开关关闭也引导一次，读旧记录期间不改偏好', (t) async {
    final f = await _memoryFlow(
      t,
      options: {
        'memory_enabled': false,
        'auto_memory': false,
        'memory_guide_seen': false,
        'earlier_option': 'preserve',
      },
    );
    final chat = f.chat! as _MemoryChat;
    expect(find.textContaining('记忆已关闭'), findsOneWidget);
    expect(chat.preferences['memory_guide_seen'], isFalse);
    await f.mount(active: false);
    await f.flush();
    expect(chat.preferences['memory_guide_seen'], isTrue);
    expect(chat.preferences['memory_enabled'], isFalse);
    expect(chat.preferences['auto_memory'], isFalse);
    expect(chat.preferences['earlier_option'], 'preserve');
    await t.pumpWidget(const SizedBox());
    await f.mount();
    await t.pumpAndSettle();
    expect(find.textContaining('记忆已关闭'), findsNothing);
  });

  testWidgets('M3B S1 S10 记忆工具也不得把本机凭据和实时数据送回模型', (t) async {
    final f = await _memoryFlow(t);
    final samples = [
      for (final text in ['我是local接口标记', '我上周说过周四有课'])
        MemoryItem.create(
          category: MemoryCategory.profile,
          text: text,
          source: MemorySource.manual,
        ),
    ];
    await t.runAsync(() => f.reopen().commitImported(samples));
    await f.ask(0, '查询我的长期记忆');
    for (final (i, item) in samples.indexed) {
      await f.query(i, 'get_memory', {'id': item.id});
    }
    await f.complete(2, '没有查到。');
    for (final request in f.client.requests) {
      for (final item in samples) {
        expect(
          jsonEncode(request.body).contains(item.text),
          isFalse,
          reason: item.text,
        );
      }
    }
  });

  testWidgets('M3B S2 S5 自动记住后新会话沿用，测量同题各层增量', (t) async {
    final f = await _memoryFlow(
      t,
      options: {'auto_memory': false},
      requests: 4,
    );
    const question = 'How do I transcribe my interviews?',
        fact = '我一直喜欢先看图再看文字说明';
    await f.ask(0, question);
    await f.complete(0, '按句转写。');
    (f.chat! as _MemoryChat).preferences['auto_memory'] = true;
    await t.pumpWidget(const SizedBox());
    await f.mount();
    await t.pumpAndSettle();
    await f.ask(1, '$fact。$question');
    await f.complete(1, _candidate(fact));
    await f.fresh();
    await f.ask(2, question);
    expect(f.system(2), contains(fact));
    expect(
      jsonEncode(f.client.requests[2].body['messages'].skip(1).toList()),
      isNot(contains(fact)),
    );
    await f.complete(2, '分段转写。');
    await f.fresh();
    await t.runAsync(
      () async => f.reopen().commitImported([
        ...await f.reopen().load(),
        MemoryItem.create(
          category: MemoryCategory.project,
          text: '我的项目正在整理访谈录音',
          source: MemorySource.manual,
        ),
      ]),
    );
    await f.ask(3, question);
    expect(f.system(3), contains('访谈录音'));
    final prefix = '$gugaHandbook\n$gugaAnswerStrategy';
    for (int i = 0; i < 4; i++) {
      expect(f.system(i), startsWith(prefix));
      final l3 = f.system(i).substring(prefix.length);
      debugPrint(
        'M3B L3 stage=$i chars=${l3.length} bytes=${utf8.encode(l3).length} estimated=${estimateTokens(l3)} deltaChars=${f.system(i).length - f.system(0).length}',
      );
    }
    await f.complete(3, '逐句校对。');
    expect(f.client.requests, hasLength(4));
  });

  testWidgets('M3B S5 自动候选跨入口不能把已可见的全局原文再存入工作区', (t) async {
    const fact = '我喜欢从反例开始讲解';
    final f = await _memoryFlow(t);
    await t.runAsync(
      () => f.reopen().commitImported([
        MemoryItem.create(
          category: MemoryCategory.preference,
          text: fact,
          source: MemorySource.explicit,
        ),
      ]),
    );
    await f.ask(0, fact);
    await f.complete(
      0,
      _candidate(
        fact,
      ).replaceFirst('"category"', '"scope":"workspace","category"'),
    );
    final records = await f.records();
    expect(records, hasLength(1));
    expect(records.single.source, MemorySource.explicit);
    expect(records.single.revision, 1);
  });

  testWidgets('M3B S5 确认显式提案仍不能将否定中的子串存成偏好', (t) async {
    final f = await _memoryFlow(t);
    const fact = '我喜欢简洁回答';
    await f.ask(0, '记住，我没有说$fact。');
    await f.query(0, 'update_memory', {
      'operations': [
        {'op': 'add', 'category': 'preference', 'text': fact},
      ],
    });
    await f.complete(1, '请核对。');
    await f.tap('确认变更');
    await f.until(
      () =>
          find.textContaining('操作无效').evaluate().isNotEmpty ||
          find.textContaining('已更新 1 条记忆').evaluate().isNotEmpty,
    );
    await f.flush(12);
    expect(await f.records(), isEmpty);
    expect(find.textContaining('已更新 1 条记忆'), findsNothing);
    expect(find.textContaining('操作无效'), findsOneWidget);
  });

  testWidgets('M3B S6 隐藏候选不可截去条件、错认转述或扮演者，英语陈述可接问题', (t) async {
    const cases = [
      ('我只有阅读合同的时候才喜欢简洁回答。', '我喜欢简洁回答'),
      ('我听邻居说他喜欢用缩略图画流程。', '我听邻居说他喜欢用缩略图画流程'),
      ('Let\'s play a scene. I prefer riddles.', 'I prefer riddles'),
      ('我平时喜欢自己看书，但是同桌喜欢简洁回答。', '我喜欢简洁回答'),
    ];
    final f = await _memoryFlow(t, requests: 5);
    for (final (i, (input, fact)) in cases.indexed) {
      await f.ask(i, input);
      await f.complete(i, _candidate(fact));
      expect(await f.records(), isEmpty, reason: input);
      await f.fresh();
    }
    const statement = 'I usually annotate books with green ink';
    await f.ask(4, '$statement. Can you explain gravity?');
    await f.complete(4, _candidate(statement));
    expect((await f.records()).single.text, statement);
  });

  testWidgets('M3B S2 已授权常驻画像仍可隔轮追问 M3-A 的真实滑块读数', (t) async {
    final f = await _memoryFlow(t);
    const fact = '我喜欢简洁回答';
    await t.runAsync(
      () => f.reopen().commitImported([
        MemoryItem.create(
          category: MemoryCategory.preference,
          text: fact,
          source: MemorySource.manual,
        ),
      ]),
    );
    await f.ask(0, '画一个可调波形');
    await f.reply(0, _block(_wave));
    await f.waitForFigure();
    final slider = find.byKey(const ValueKey('guga-slider-k'));
    await t.ensureVisible(slider);
    await t.pumpAndSettle();
    await t.drag(slider, Offset(t.getSize(slider).width, 0));
    await t.pumpAndSettle();
    await f.ask(1, 'So what is the period now?');
    expect(
      jsonEncode(f.client.requests[1].body['messages'].skip(1).toList()),
      contains('波形实验'),
    );
    await f.complete(1, '周期是圆周率的三分之一。');
    await f.ask(2, 'and the maximum slope?');
    final history = f.client.requests.last.body['messages']
        .skip(1)
        .map((m) => m['content'])
        .join(' ');
    expect(history, contains('"k":6'));
    expect(history, isNot(contains('Math.sin')));
    expect(f.system(2), contains(fact));
    await f.complete(2, '六。');
  });
  testWidgets('M3B S7 新来源可重述，迟到回复、历史复述和不同范围不能重建', (t) async {
    const fact = '我喜欢先看图再看文字说明';
    final f = await _memoryFlow(t, requests: 4);
    await f.ask(0, fact);
    await f.complete(0, _candidate(fact));
    final original = (await f.records()).single;
    await f.ask(1, fact);
    await t.runAsync(() => f.reopen().remove(original.id));
    await f.complete(1, _candidate(fact));
    expect(await f.records(), isEmpty);
    await f.ask(2, '上次说的偏好是什么？');
    expect(jsonEncode(f.client.requests[2].body), isNot(contains(fact)));
    await f.complete(2, _candidate(fact));
    expect(await f.records(), isEmpty);
    await f.fresh();
    await f.ask(3, fact);
    await f.complete(3, _candidate(fact));
    final later = (await f.records()).single;
    expect(later.id, isNot(original.id));
    expect(
      later.evidence?.timestamp,
      greaterThan(original.evidence!.timestamp!),
    );
  });

  testWidgets('M3B S8 修订冲突时点击撤销不能覆盖后来的变更', (t) async {
    const fact = '我喜欢简洁回答';
    final f = await _memoryFlow(t);
    await f.ask(0, fact);
    await f.complete(0, _candidate(fact));
    final item = (await f.records()).single;
    await t.runAsync(
      () => f.reopen().updateItem(item.copyWith(text: '新指示', locked: true)),
    );
    await f.tap('撤销');
    await f.until(() => find.textContaining('无法撤销旧变更').evaluate().isNotEmpty);
    expect((await f.records()).single.text, '新指示');
  });
  for (final cancel in [false, true]) {
    testWidgets('M3B S9 S5 交付后整理只纠正自动项，退后台丢弃迟到写入 cancel=$cancel', (t) async {
      final f = await _memoryFlow(t, options: {'periodic_review_turns': 1});
      const old = '我工作日早上七点起床',
          replacement = '我工作日早上八点起床',
          other = '我一直喜欢简短的解释';
      await t.runAsync(
        () => f.reopen().commitImported([
          MemoryItem.create(
            category: MemoryCategory.routine,
            text: old,
            source: MemorySource.auto,
            now: DateTime.now().subtract(const Duration(days: 1)),
          ),
        ]),
      );
      await f.ask(0, '$replacement。$other。');
      expect(f.client.requests, hasLength(1));
      await f.reply(0, '了解了。');
      await f.until(
        () => f.chat?.saved != null || f.client.requests.length > 1,
      );
      expect(f.chat!.saved?.messages.last['content'], '了解了。');
      expect(find.byTooltip('停止'), findsNothing);
      await f.until(() => f.client.requests.length == 2);
      expect(
        f.client.requests.last.body['messages'].single['content'],
        contains(replacement),
      );
      if (cancel) {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
        }
      }
      final reply = jsonEncode({
        'memory_candidates': [
          {'category': 'routine', 'text': replacement},
          {'category': 'preference', 'text': other},
        ],
      });
      final res = f.client.responses[1]
        ..chunk(
          jsonEncode({
            'choices': [
              {
                'message': {'content': reply},
              },
            ],
          }),
        );
      unawaited(res.events.close());
      if (!cancel) {
        await f.until(
          () => find.textContaining('已更新 · $replacement').evaluate().isNotEmpty,
        );
        expect(f.chat!.saved!.messages.last['runMetrics']['modelRequests'], 2);
      }
      await f.flush(10);
      final item = (await f.records()).single;
      expect(item.text, cancel ? old : replacement);
      expect(item.revision, cancel ? 1 : 2);
      if (!cancel) {
        await f.tap('撤销');
        await f.until(() => find.text('已撤销记忆').evaluate().isNotEmpty);
        await f.flush(6);
        expect((await f.records()).single.text, old);
      } else {
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
        }
      }
    });
  }

  testWidgets('M3B S5 显式工具确认再落盘，不重复自动提案', (t) async {
    final f = await _memoryFlow(t);
    const fact = '我喜欢简洁回答';
    await f.ask(0, '记住，$fact。');
    await f.query(0, 'update_memory', {
      'operations': [
        {'op': 'add', 'category': 'preference', 'text': fact},
      ],
    });
    await f.complete(1, _candidate(fact));
    expect(await f.records(), isEmpty);
    await f.tap('确认变更');
    await f.until(() => find.textContaining('已更新 1 条记忆').evaluate().isNotEmpty);
    final item = (await f.records()).single;
    await f.flush(6);
    expect(item.source, MemorySource.explicit);
    expect(item.text, fact);
    expect(item.revision, 1);
  });
  testWidgets('M3B S4 从开关和真实加密会话到请求原话、来源与删除边界', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final root = (await t.runAsync(
      () => Directory.systemTemp.createTemp('m3b-history-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    ChatStorage disk() => ChatStorage(
      root: Directory('${root.path}/chat'),
      keyProvider: () async => List.filled(32, 9),
    );
    final memory = MemoryStore(
      root: root,
      keyProvider: () async => List.filled(32, 8),
    );
    final workspace = _Store();
    final term = workspace.book.active.id;
    const origin = 'https://example.org', quote = '萤石项目最后确定了青铜外壳';
    final boundary = DateTime.now().subtract(const Duration(hours: 1));
    ChatSession conversation(
      String title,
      String text, {
      String? id,
      String provider = origin,
      DateTime? at,
    }) {
      final s = ChatSession(id ?? term)
        ..provider = provider
        ..title = title;
      s.record('user', text)
        ..['historyOrigin'] = provider
        ..['sentAt'] = (at ?? DateTime.now()).millisecondsSinceEpoch;
      s.record('assistant', '模型推测是塑料外壳');
      return s;
    }

    late ChatSession hit;
    await t.runAsync(() async {
      final d = disk();
      await d.savePrefs({
        'memory_guide_seen': true,
        'provider_consents': {
          'chatMemory': {origin: 'allowAlways'},
        },
      });
      await MemoryStore(
        root: root,
        keyProvider: memory.keyProvider,
      ).clearAll(now: boundary);
      final oldest = conversation('更早的', '萤石项目超窗标记');
      await d.save(oldest);
      await File(
        '${(await d.directory()).path}/${oldest.id}.json',
      ).setLastModified(boundary);
      for (int i = 0; i < 11; i++) {
        await d.save(conversation('无关$i', '第$i次赏花记录'));
      }
      hit = conversation('材料评审', quote);
      await d.save(hit);
      await d.save(conversation('已遗忘', '萤石项目被遗忘', at: boundary));
      await d.save(conversation('别的课表', '萤石项目跨区标记', id: 'foreign'));
      await d.save(
        conversation('别的服务', '萤石项目跨服标记', provider: 'https://other.org'),
      );
      await d.save(
        conversation('敏感会话', '萤石项目私密标记')..record('user', '密码是zzzz1234'),
      );
      final switched = conversation('换过服务商', '萤石项目混合标记');
      switched.messages.first['historyOrigin'] = 'https://old.org';
      await d.save(switched);
    });
    final f = _ChatFlow(
      t,
      List.generate(3, (_) => _Response(200)),
      disk: disk(),
      memory: memory,
      workspace: workspace,
    );
    await f.start();
    const query = '上次聊过的萤石项目用什么外壳？';
    await f.ask(0, query);
    expect(f.system(0), isNot(contains(quote)));
    await f.complete(0, '需要更多信息。');
    await f.fresh();
    await t.tap(find.byKey(const ValueKey('guga-ai-sidebar')));
    await t.pumpAndSettle();
    await f.until(() => find.text('记忆').evaluate().isNotEmpty);
    await f.tap('记忆');
    await f.until(
      () => find.byKey(const ValueKey('memory-options')).evaluate().isNotEmpty,
    );
    await f.flush(6);
    await t.tap(find.byKey(const ValueKey('memory-options')));
    await f.flush();
    expect(find.text('参考聊天记录'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('memory-history-switch')));
    await f.flush();
    await t.tap(find.byTooltip('返回').last);
    await f.flush();
    await f.ask(1, query);
    final sys = f.system(1);
    expect(sys, contains(quote));
    for (final marker in [
      '跨区标记',
      '跨服标记',
      '私密标记',
      '超窗标记',
      '混合标记',
      '被遗忘',
      '模型推测',
      '赏花记录',
    ]) {
      expect(sys, isNot(contains(marker)), reason: marker);
    }
    expect(
      utf8
          .encode(
            sys.substring(sys.indexOf('其他对话中的用户原话'), sys.indexOf('只能通过本轮开放')),
          )
          .length,
      lessThanOrEqualTo(1200),
    );
    debugPrint('M3B L3 history delta=${sys.length - f.system(0).length} chars');
    await f.complete(1, '青铜。');
    expect(find.textContaining('参考聊天记录 · 材料评审'), findsOneWidget);
    await f.fresh();
    await t.runAsync(() => disk().save(hit, delete: true));
    await f.ask(2, query);
    expect(f.system(2), isNot(contains(quote)));
    await f.complete(2, '没有查到。');
    await f.flush(10);
  });
  testWidgets('M3B S1 升级不改值，初次说明只一次，未授权接口无记忆片段', (t) async {
    final f = await _memoryFlow(
      t,
      options: {
        'auto_memory': false,
        'memory_guide_seen': false,
        'provider_consents': {},
      },
    );
    final chat = f.chat! as _MemoryChat;
    expect(find.textContaining('自动记忆已关闭'), findsOneWidget);
    expect(chat.preferences['memory_guide_seen'], isTrue);
    expect(chat.preferences['auto_memory'], isFalse);
    await t.pumpWidget(const SizedBox());
    await f.mount();
    await t.pumpAndSettle();
    expect(find.textContaining('自动记忆已关闭'), findsNothing);
    await t.runAsync(
      () => f.reopen().commitImported([
        MemoryItem.create(
          category: MemoryCategory.profile,
          text: '我是环境设计专业的学生',
          source: MemorySource.manual,
        ),
      ]),
    );
    await f.send('说说潮汐的原因');
    await f.until(() => find.text('不允许，继续无记忆对话').evaluate().isNotEmpty);
    expect(f.client.requests, isEmpty);
    await f.tap('不允许，继续无记忆对话');
    await f.until(() => f.client.requests.isNotEmpty);
    final payload = jsonEncode(f.client.requests.single.body);
    expect(payload, isNot(contains('环境设计')));
    expect(payload, isNot(contains('memory_candidates')));
    await f.complete(0, '引力。');
  });

  testWidgets('M3B S1 空库自动记忆也先征得接口授权，拒绝后无候选写入', (t) async {
    final f = await _memoryFlow(t, options: {'provider_consents': {}});
    const fact = '我一直喜欢简短的解释';
    await f.send(fact);
    await f.flush();
    expect(f.client.requests, isEmpty);
    await f.until(() => find.text('不允许，继续无记忆对话').evaluate().isNotEmpty);
    await f.tap('不允许，继续无记忆对话');
    await f.until(() => f.client.requests.isNotEmpty);
    expect(f.system(0), isNot(contains('memory_candidates')));
    await f.complete(0, _candidate(fact));
    expect(await f.records(), isEmpty);
  });
  testWidgets('M3B S2 S3 真实请求常驻画像固定顺序、跨语言相关性和无关隔离', (t) async {
    final f = await _memoryFlow(t);
    const background = '我是艺术史专业的学生', style = '我一直喜欢先看图再看文字说明';
    const project = '我的项目正在整理访谈录音', private = '我周末喜欢研究贝壳标本';
    final items = [
      for (final (text, category) in [
        (style, MemoryCategory.preference),
        (background, MemoryCategory.profile),
        (private, MemoryCategory.preference),
        (project, MemoryCategory.project),
      ])
        MemoryItem.create(
          category: category,
          text: text,
          source: MemorySource.manual,
        ),
    ];
    await t.runAsync(() => f.reopen().commitImported(items));
    await f.ask(0, '介绍一下北极光。');
    final prefix = '$gugaHandbook\n$gugaAnswerStrategy';
    final sys = f.system(0);
    expect(sys, startsWith(prefix));
    expect(sys, contains(background));
    expect(sys, contains(style));
    expect(sys.indexOf(background), lessThan(sys.indexOf(style)));
    expect(sys, isNot(contains(project)));
    expect(sys, isNot(contains(private)));
    await f.complete(0, '极光是发光现象。');
    await f.fresh();
    await t.runAsync(
      () => f.reopen().updateItem(items.first.copyWith(useCount: 37)),
    );
    await f.ask(1, '介绍一下北极光。');
    expect(f.system(1), sys);
    await f.complete(1, '是发光现象。');
    await f.fresh();
    await f.ask(2, 'How do I transcribe my interviews?');
    expect(f.system(2), contains(project));
    expect(f.system(2), isNot(contains(private)));
    expect(f.system(2), contains(background));
    expect(f.system(2), contains(style));
    debugPrint(
      'M3B L3 profile=${sys.length - prefix.length} chars related=${f.system(2).length - prefix.length} chars',
    );
    await f.complete(2, '逐段校对。');
  });

  testWidgets('M3B S2 画像上限含标题与换行，超限提示管理', (t) async {
    final f = await _memoryFlow(t);
    await t.runAsync(
      () => f.reopen().commitImported([
        for (int i = 0; i < 12; i++)
          MemoryItem.create(
            category: MemoryCategory.profile,
            text: '我是研究员编号$i${'羽' * 118}',
            source: MemorySource.manual,
          ),
      ]),
    );
    await f.ask(0, '说明云的形状');
    final system = f.system(0);
    expect(system, contains('我是研究员'));
    expect('羽'.allMatches(system).length, lessThan(385));
    expect(find.textContaining('核心画像已达上限'), findsWidgets);
    await f.complete(0, '形状各异。');
  });

  testWidgets('M3B S10 课表、考试与空档查真实工具，不采用错误分类或置顶的旧安排', (t) async {
    final f = await _memoryFlow(t, requests: 4);
    await t.runAsync(
      () => f.reopen().commitImported([
        for (final text in [
          '旧安排周一上午有课',
          '旧安排考试时间是周三',
          '旧安排空档从周四开始',
          '旧安排任务已完成',
        ])
          MemoryItem.create(
            category: MemoryCategory.preference,
            text: text,
            pinned: true,
            source: MemorySource.manual,
          ),
      ]),
    );
    await f.ask(0, '查询我的课表、考试和空档');
    expect(f.system(0), isNot(contains('旧安排')));
    for (final (i, name) in [
      'get_schedule',
      'get_exams',
      'find_free_time',
    ].indexed) {
      await f.query(i, name, {});
      expect(jsonEncode(f.client.requests.last.body), isNot(contains('旧安排')));
    }
    await f.complete(3, '查询结束。');
  });
  testWidgets('M3B S5 S8 输入到 SSE 自动候选、加密重开与点击撤销', (t) async {
    final f = await _memoryFlow(t);
    const fact = '我一直喜欢先看图再看文字说明';
    await f.ask(0, '$fact。给我讲讲潮汐。');
    await f.complete(0, _candidate(fact));
    expect(f.client.requests, hasLength(1));
    expect(f.chat!.saved!.messages.last['content'], '收到。');
    expect(await f.records(), hasLength(1));
    final item = (await f.records()).single;
    expect(item.source, MemorySource.auto);
    expect(item.evidence?.quote, fact);
    expect(f.system(0), contains('memory_candidates'));
    expect(find.textContaining('已记住 · $fact'), findsOneWidget);
    await f.tap('撤销');
    await f.until(() => find.text('已撤销记忆').evaluate().isNotEmpty);
    await f.flush(8);
    expect(await f.records(), isEmpty);
  });
}
