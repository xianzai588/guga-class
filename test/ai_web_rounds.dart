part of 'ai_lesson_test.dart';

void _webRoundTests() {
  testWidgets('R3 未匹配的 /search 仍从聊天输入框直接检索', (tester) async {
    final response = _Response(403)..chunk('denied');
    unawaited(response.events.close());
    final flow = _ChatFlow(
      tester,
      [response],
      chat: _Chat(),
      paths: ['responses'],
    );
    await flow.start();
    const q = '/search 月食日期';
    await flow.send(q);
    expect(flow.client.requests, hasLength(1));
    expect(jsonEncode(flow.client.requests.single.body['input']), contains(q));
    await flow.flush();
  });

  const chatPath = 'chat/completions';
  const sequence = [chatPath, 'responses', chatPath, 'responses', chatPath];
  const question = '这两个展览的展期有什么区别？';
  const intro = '先核对两个展馆的展期。';
  const middle = '甲馆五月开放 [1]。';
  const end = '乙馆六月开放 [2]。';
  Finder words(String text) => find.textContaining(text, findRichText: true);
  final liveProcess = find.byKey(const ValueKey('agent-progress'));

  Future<void> toggleProcess(WidgetTester t) async {
    await t.ensureVisible(liveProcess);
    await t.tap(liveProcess);
    await t.pump();
  }

  Future<void> result(
    _ChatFlow flow,
    int index,
    String site, {
    String? fact,
  }) async {
    final web = flow.client.responses[index];
    for (final event in [
      {'type': 'response.web_search_call.completed'},
      {'type': 'response.output_text.delta', 'delta': fact ?? '$site 展览开放。'},
      {
        'type': 'response.output_text.annotation.added',
        'annotation': {
          'type': 'url_citation',
          'title': '$site 展期说明',
          'url': 'https://$site.example.org/season',
        },
      },
      {
        'type': 'response.completed',
        'response': {'status': 'completed', 'output': []},
      },
    ]) {
      web.chunk('data: ${jsonEncode(event)}\n\n');
    }
    unawaited(web.finish());
    await flow.flush(8);
    expect(flow.client.requests, hasLength(index + 2));
  }

  Future<void> openHistory(_ChatFlow flow, ChatSession saved) async {
    final t = flow.tester;
    flow.chat!.initial = saved;
    await t.pumpWidget(const SizedBox.shrink());
    await flow.mount();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('对话列表'));
    await t.pumpAndSettle();
    await flow.tap(saved.title);
  }

  Future<void> tapControl(WidgetTester t, String tooltip) async {
    final control = find.byTooltip(tooltip);
    await t.ensureVisible(control);
    await t.pumpAndSettle();
    await t.tap(control);
    await t.pumpAndSettle();
  }

  Future<String?> copy(WidgetTester t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    String? text;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') text = call.arguments['text'];
      return null;
    });
    try {
      await tapControl(t, '复制回答');
      return text;
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    }
  }

  testWidgets('R4 续写的无效引用不能覆盖已核验的正文和来源', (t) async {
    const paths = [chatPath, 'responses', chatPath, chatPath];
    final chat = _Chat();
    final flow = _ChatFlow(
      t,
      [for (final _ in paths) _Response(200)],
      chat: chat,
      paths: paths,
    );
    await flow.start(model: 'gpt-6.2-sol');
    await flow.send('帮我做一份甲馆展期的对比报告，附核验清单');
    flow.requestTool(0, 'web_search', {'query': '甲馆 展期'});
    await flow.flush(8);
    await result(flow, 1, 'spring');
    await flow.reply(2, middle);
    expect(flow.client.requests, hasLength(4));
    final extra = flow.client.responses.last..delta('乙馆闭馆 [9]。');
    await flow.flush();
    expect(words('甲馆五月'), findsOneWidget);
    unawaited(extra.finish());
    await flow.flush(8);
    await t.pumpAndSettle();
    expect(chat.saved!.messages.last['content'], middle);
    expect(words('spring.example.org'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('R3 补充 三轮检索保留原判断和明确修正，收起过程、展开来源并回放', (t) async {
    const paths = [...sequence, 'responses', chatPath];
    final chat = _Chat();
    final flow = _ChatFlow(
      t,
      [for (final _ in paths) _Response(200)],
      chat: chat,
      paths: paths,
    );
    const parts = [
      '先核对展期，再查延期通知。',
      '按原公告，甲馆五月闭馆 [1]。',
      '修正前文。新通知将甲馆闭馆日推迟至六月 [1,2]。',
      '两馆六月都开放，建议同日参观 [2,3]。',
    ];
    const visible = [
      '先核对展期，再查延期通知。',
      '按原公告，甲馆五月闭馆。',
      '修正前文。新通知将甲馆闭馆日推迟至六月。',
      '两馆六月都开放，建议同日参观。',
    ];
    const queries = ['甲馆 原公告', '甲馆 延期通知', '乙馆 参观时间'];
    const sites = ['spring', 'notice', 'summer'];
    const facts = ['甲馆原定五月闭馆。', '延期至六月，原公告作废。', '乙馆六月开放。'];
    await flow.start();
    await flow.send(question);
    for (var i = 0; i < 3; i++) {
      flow.client.responses[i * 2].delta(parts[i]);
      await flow.flush();
      flow.requestTool(i * 2, 'web_search', {'query': queries[i]});
      await flow.flush(7);
      expect(flow.client.requests, hasLength(2 * i + 2));
      for (final line in visible.take(i + 1)) {
        expect(
          words(line),
          findsOneWidget,
          reason: '第 ${i + 1} 次检索时，之前显示的段落必须仍在',
        );
      }
      expect(words(queries[i]), findsNothing);
      await toggleProcess(t);
      expect(find.bySemanticsLabel('搜索，${queries[i]}，进行中'), findsOneWidget);
      await result(flow, i * 2 + 1, sites[i], fact: facts[i]);
      expect(
        jsonEncode(flow.client.requests.last.body['messages']),
        contains(facts[i]),
      );
      expect(words(queries[i]), findsOneWidget);
      await toggleProcess(t);
      expect(words(queries[i]), findsNothing);
    }
    await flow.reply(6, parts.last);
    await t.pumpAndSettle();
    final saved = chat.saved!;
    final m = saved.messages.last;
    expect(m['content'], parts.join('\n\n'));
    expect((m['toolSteps'] as List).map((s) => s['at']), [
      for (var n = 1; n <= 3; n++) parts.take(n).join('\n\n').length,
    ]);
    for (final replay in [false, true]) {
      if (replay) await openHistory(flow, saved);
      expect(find.bySemanticsLabel('搜索 等 3 步'), findsOneWidget);
      for (final q in queries) {
        expect(words(q), findsNothing);
      }
      double y = double.negativeInfinity;
      for (final line in visible) {
        expect(words(line), findsOneWidget);
        final dy = t.getTopLeft(words(line)).dy;
        expect(dy, greaterThan(y));
        y = dy;
      }
      expect(words('[1]'), findsNothing);
      expect(words('[1,2]'), findsNothing);
      expect(words('[2,3]'), findsNothing);
      expect(find.text('spring.example.org +1'), findsOneWidget);
      expect(find.text('notice.example.org +1'), findsOneWidget);
      await tapControl(t, '查看过程');
      y = double.negativeInfinity;
      for (final query in queries) {
        final dy = t.getTopLeft(words(query)).dy;
        expect(dy, greaterThan(y));
        y = dy;
      }
      expect(find.byType(BottomSheet), findsNothing);
      for (final (index, site) in sites.indexed) {
        await t.ensureVisible(words(queries[index]));
        await t.tap(words(queries[index]));
        await t.pumpAndSettle();
        expect(find.text('$site 展期说明'), findsOneWidget);
      }
      await tapControl(t, '查看过程');
      expect(words(queries.first), findsNothing);
      final copied = await copy(t);
      expect(copied, startsWith(parts.join('\n\n')));
      for (final (index, site) in sites.indexed) {
        expect(copied, contains('[${index + 1}] $site 展期说明'));
        expect(copied, contains('https://$site.example.org/season'));
      }
      expect(copied, isNot(contains(queries.first)));
      expect(copied, isNot(contains('原公告作废')));
      expect(m['content'], parts.join('\n\n'));
      expect(t.takeException(), isNull);
    }
    expect(flow.client.requests, hasLength(7));
  });

  testWidgets('R3 补充 末轮引错编号时保留已展示的框架和有效段落，屏蔽无效结论', (t) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      t,
      [for (final _ in sequence) _Response(200)],
      chat: chat,
      paths: sequence,
    );
    await flow.start();
    await flow.send(question);
    flow.client.responses[0].delta(intro);
    flow.requestTool(0, 'web_search', {'query': '甲馆 展期'});
    await flow.flush(8);
    await result(flow, 1, 'spring');
    flow.client.responses[2].delta(middle);
    flow.requestTool(2, 'web_search', {'query': '乙馆 展期'});
    await flow.flush(8);
    await result(flow, 3, 'summer');
    expect(words('甲馆五月开放。'), findsOneWidget);
    await flow.reply(4, '乙馆永久闭馆 [9]。');
    await t.pumpAndSettle();
    final message = chat.saved!.messages.last;
    expect(message['insufficientEvidence'], isTrue);
    expect(message['content'], isNot(contains('乙馆永久闭馆')));
    expect(message['content'], startsWith('$intro\n\n$middle\n\n'));
    expect(words('甲馆五月开放。'), findsOneWidget);
    expect(words('引用与本轮检索结果不符'), findsOneWidget);
    expect(find.text('spring.example.org'), findsOneWidget);
    expect(words('乙馆永久闭馆'), findsNothing);
  });

  testWidgets('R3 补充 旧单段消息的数字、代码和复制不变', (t) async {
    final flow = _ChatFlow(t, [], chat: _Chat());
    await flow.start();
    const original = '数组的第二项是 \x60a[1]\x60，区间 [1,2]。';
    final saved = ChatSession(flow.store.book.active.id)
      ..title = '旧单段'
      ..provider = 'https://example.org'
      ..messages = [
        {'role': 'user', 'content': '说明数组'},
        {'role': 'assistant', 'content': original},
      ];
    await openHistory(
      flow,
      ChatSession.read(jsonDecode(jsonEncode(saved.toJson()))),
    );
    expect(words('区间 [1,2]'), findsOneWidget);
    expect(find.byTooltip('查看过程'), findsNothing);
    expect(find.byTooltip('查看来源'), findsNothing);
    expect(await copy(t), original);
    expect(flow.client.requests, isEmpty);
  });

  testWidgets('R3 补充 引用仅在对应来源返回后转为胶囊，代码、数字链接与未知编号区别处理', (t) async {
    const first = '例子 [1]。';
    const body =
        '$first\n\n依据【来源：1、2】。另见 [1](https://a.example.org/info)。\n\n'
        '代码 \x60a[1]\x60 与未匹配编号 [8]。\n\n'
        '\x60\x60\x60text\n原文 [1,2]\n\x60\x60\x60';
    await t.pumpWidget(
      _app(
        const Scaffold(
          body: SingleChildScrollView(
            child: Answer(
              body,
              uiLanguage: UiLanguage.v2,
              toolSteps: [
                {
                  'at': first.length,
                  'label': '联网搜索',
                  'query': '展览',
                  'refs': [1, 2],
                },
              ],
              sources: [
                {'title': '资料甲', 'url': 'https://a.example.org/info'},
                {'title': '资料乙', 'url': 'https://b.example.org/info'},
              ],
            ),
          ),
        ),
      ),
    );
    expect(words(first), findsOneWidget);
    expect(words('依据。另见。'), findsOneWidget);
    expect(find.text('a.example.org +1'), findsOneWidget);
    expect(words('a[1]'), findsOneWidget);
    expect(words('未匹配编号 [8]'), findsOneWidget);
    expect(words('原文 [1,2]'), findsOneWidget);
    expect(words('已搜索'), findsNothing);
  });

  for (final stop in [false, true]) {
    testWidgets('R3 automatic rounds ${stop ? "stop" : "history"}', (t) async {
      final chat = _Chat();
      final flow = _ChatFlow(
        t,
        [for (final _ in sequence) _Response(200)],
        chat: chat,
        paths: sequence,
      );
      await flow.start();
      await flow.send(question);
      flow.client.responses[0].delta(intro);
      await flow.flush();
      expect(words(intro), findsOneWidget);
      flow.requestTool(0, 'web_search', {'query': '甲馆 展期'});
      await flow.flush(8);
      expect(flow.client.requests, hasLength(2), reason: '同接口应自动发出首次检索');
      expect(find.text('确认检索词'), findsNothing);
      expect(flow.client.requests[1].body['input'], '甲馆 展期');
      expect(words(intro), findsOneWidget, reason: '检索时仍应显示先前正文');
      expect(words('甲馆 展期'), findsNothing);
      await toggleProcess(t);
      final pending = find.bySemanticsLabel('搜索，甲馆 展期，进行中');
      expect(pending, findsOneWidget);
      expect(t.getTopLeft(pending).dy, lessThan(t.getTopLeft(words(intro)).dy));

      await result(flow, 1, 'spring');
      expect(pending, findsNothing);
      await toggleProcess(t);
      flow.client.responses[2].delta(middle);
      await flow.flush();
      expect(words('甲馆五月'), findsOneWidget);
      flow.requestTool(2, 'web_search', {'query': '乙馆 展期'});
      await flow.flush(8);
      expect(flow.client.requests, hasLength(4));
      await result(flow, 3, 'summer');
      flow.client.responses[4].delta(end);
      await flow.flush();
      void checkOrder() {
        final ordered = [
          words(intro),
          words('甲馆五月'),
          find.text('spring.example.org'),
          words('乙馆六月'),
          find.text('summer.example.org'),
        ];
        double y = double.negativeInfinity;
        for (final f in ordered) {
          expect(f, findsOneWidget);
          final next = t.getTopLeft(f).dy;
          expect(next, greaterThan(y), reason: '正文和对应来源顺序');
          y = next;
        }
        expect(words('甲馆 展期'), findsNothing);
        expect(words('乙馆 展期'), findsNothing);
      }

      checkOrder();
      if (stop) {
        await t.tap(find.byTooltip('停止'));
        await flow.flush();
        expect(find.text('已停止'), findsOneWidget);
      } else {
        unawaited(flow.client.responses[4].finish());
        await flow.flush(8);
        await t.pumpAndSettle();
        final saved = chat.saved!;
        final m = saved.messages.last;
        expect(m['content'], '$intro\n\n$middle\n\n$end');
        expect(m['toolSteps'], hasLength(2));
        expect((m['toolSteps'] as List).map((e) => e['refs']), [
          [1],
          [2],
        ]);
        await openHistory(flow, saved);
      }
      checkOrder();
      expect(find.bySemanticsLabel('搜索 等 2 步'), findsOneWidget);
      await tapControl(t, '查看过程');
      expect(words('甲馆 展期'), findsOneWidget);
      expect(words('乙馆 展期'), findsOneWidget);
      await tapControl(t, '查看过程');
      final chip = find.text('spring.example.org');
      await t.ensureVisible(chip);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(words('spring 展期说明'), findsOneWidget);
      expect(words('summer 展期说明'), findsNothing);
    });
  }

  testWidgets('R3 automatic 读页和跨轮图解走同一份交付正文', (t) async {
    final chat = _Chat();
    var reads = 0;
    const paths = [chatPath, 'responses', chatPath, chatPath];
    final flow = _ChatFlow(
      t,
      [for (final _ in paths) _Response(200)],
      chat: chat,
      paths: paths,
      readPage: (s) async {
        expect(s.uri.toString(), 'https://spring.example.org/season');
        reads++;
        return '五月开放，六月闭馆。';
      },
    );
    await flow.start();
    await flow.send(question);
    const first =
        '总览\n\n~~~guga\n<card title="展期总览"><text>五月和六月</text></card>\n~~~';
    final firstText = first.replaceAll('~~~', '\x60\x60\x60');
    flow.client.responses[0].delta(
      '$firstText\n\n\x60\x60\x60json\n{"memory":{"value":"不可写入"}}\n\x60\x60\x60',
    );
    flow.requestTool(0, 'web_search', {'query': '甲馆 展期'});
    await flow.flush(6);
    expect(flow.client.requests, hasLength(2));
    await result(flow, 1, 'spring');
    flow.client.responses[2].delta(middle);
    await flow.query(2, 'fetch_url', {'source': 1});
    expect(reads, 1);
    expect(find.text('读取这个来源？'), findsNothing);
    await flow.reply(
      3,
      '原文确认 [1]。\n\n\x60\x60\x60guga\n<card title="闭馆"><text>六月</text></card>\n\x60\x60\x60',
    );
    await flow.waitForFigure();
    final m = chat.saved!.messages.last;
    final body = m['content'] as String;
    expect(body, startsWith('$firstText\n\n$middle\n\n原文确认'));
    expect(body, isNot(contains('不可写入')));
    expect(body, contains('闭馆'));
    expect(copyableReply(body), contains('$middle\n\n原文确认'));
    expect(m['webSources'].single['pageRead'], true);
    expect(m['toolSteps'].last['refs'], [1]);
    expect(find.text('展期总览'), findsOneWidget);
    expect(find.text('闭馆'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final (i, query) in ['北 楼 机 考 规则', 'local 展览'].indexed) {
    testWidgets('R3 私有考试名称和凭据均不能被自动检索外发 $i', (t) async {
      final flow = _ChatFlow(t, [
        _Response(200),
        _Response(200),
      ], chat: _Chat());
      flow.store.book.active.exams.add(
        LocalExam(
          id: 'local-id',
          name: '北楼机考',
          date: '2026-06-01',
          start: '09:00',
          end: '11:00',
        ),
      );
      await flow.start();
      await flow.send(question);
      flow.requestTool(0, 'web_search', {'query': query});
      await flow.until(() => flow.client.requests.length == 2);
      final sent = flow.client.requests.last.body;
      expect(sent['messages'].last['content'], contains('不合规'));
      expect(sent.containsKey('input'), isFalse);
      await flow.reply(1, '无检索依据。');
    });
  }

  testWidgets('R3 第一轮图解修订改长后，工具和后续内容仍在围栏之后', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final chat = _Chat();
    final flow = _ChatFlow(t, [
      _Response(200),
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await flow.send('展示单价与数量的关系，算一下 7 乘 3');
    const state = '{@state n=3}{@const rate=7}';
    const fence = '\x60\x60\x60';
    const fixed =
        '${fence}guga\n$state<slider label="数量" min={1} max={8} bind:value={n}/><text>总计 {n*rate}</text>\n$fence';
    flow.client.responses[0].delta('先看数量。\n${fence}guga\n$state\n$fence');
    await flow.query(0, 'calculate', {
      'expr': {
        'op': 'mul',
        'args': [7, 3],
      },
    });
    expect(words('已完成 · 计算表达式'), findsNothing);
    expect(find.bySemanticsLabel('计算'), findsOneWidget);
    await flow.reply(1, '购买三件共 21 元。');
    await flow.until(
      () =>
          flow.client.requests.length == 3 ||
          chat.saved?.messages.lastOrNull?['role'] == 'assistant',
    );
    expect(
      flow.client.requests,
      hasLength(3),
      reason: chat.saved?.messages.lastOrNull?.toString(),
    );
    expect(
      flow.client.requests.last.body['messages'].single['content'],
      contains(state),
    );
    await flow.reply(2, fixed);
    await flow.waitForFigure();
    final message = chat.saved!.messages.last;
    expect(message['content'], '先看数量。\n$fixed\n\n购买三件共 21 元。');
    expect(message['runMetrics']['repairSucceeded'], 1);
    expect(message['toolSteps'].single['at'], '先看数量。\n$fixed'.length);
    expect(
      t.getTopLeft(words('总计 21')).dy,
      lessThan(t.getTopLeft(words('购买三件')).dy),
    );
    expect(words('已完成 · 计算表达式'), findsNothing);
    await tapControl(t, '查看过程');
    final details = find.textContaining('详细信息 ›');
    await t.ensureVisible(details);
    await t.tap(details);
    await t.pumpAndSettle();
    expect(words('已完成 · 计算表达式'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(words('总计 21'), findsOneWidget);
  });

  for (final off in [true, false]) {
    testWidgets('R3 禁止联网 ${off ? "设置" : "仅本轮"}', (t) async {
      final flow = _ChatFlow(t, [_Response(200)], chat: _Chat());
      await flow.start(profile: {'web_mode': off ? 'off' : 'required'});
      await flow.send(off ? question : '不要联网，$question');
      expect(flow.client.requests, hasLength(1));
      expect(
        jsonEncode(flow.client.requests.single.body['tools']),
        isNot(contains('web_search')),
      );
      await flow.reply(0, '只能按现有信息回答。');
      expect(flow.client.requests, hasLength(1));
    });
  }

  testWidgets('R3 Tavily 首次使用告知一次，下一轮自动检索', (t) async {
    const paths = [
      chatPath,
      'https://api.tavily.com/search',
      chatPath,
      chatPath,
      'https://api.tavily.com/search',
      chatPath,
    ];
    final flow = _ChatFlow(
      t,
      [for (final _ in paths) _Response(200)],
      chat: _Chat(),
      paths: paths,
    );
    await flow.start(
      profile: {'search_provider': 'tavily', 'tavily_key': 'tvly-test-only'},
    );
    for (final i in [0, 3]) {
      await flow.send('展馆 $i 几点开门？');
      flow.requestTool(i, 'web_search', {'query': '展馆 $i 开门'});
      await flow.flush(8);
      if (i == 0) {
        expect(flow.client.requests, hasLength(1));
        expect(words('api.tavily.com'), findsWidgets);
        await t.tap(find.text('知道了'));
        await flow.flush(8);
      }
      expect(find.text('知道了'), findsNothing);
      expect(flow.client.requests, hasLength(i + 2));
      final web = flow.client.responses[i + 1];
      web.chunk(
        jsonEncode({
          'results': [
            {
              'url': 'https://spring.example.org/time',
              'title': '开放时间',
              'content': '上午九点',
            },
          ],
        }),
      );
      unawaited(web.finish());
      await flow.flush(8);
      await flow.reply(i + 2, '九点 [1]。');
      await t.pumpAndSettle();
    }
  });
}
