part of 'ai_lesson_test.dart';

// 只在应用的 HTTP 和存储边界提供测试环境，所有操作都从正式聊天入口触发。
class _ChatFlow {
  _ChatFlow(
    this.tester,
    List<_Response> responses, {
    this.chat,
    this.plans,
    this.photos,
    List<String>? paths,
  }) : client = _Client(responses, paths: paths);

  final WidgetTester tester;
  final _Client client;
  final _Chat? chat;
  final StudyPlanStore? plans;
  final FakePhotoLibrary? photos;
  final store = _Store();

  Future<void> mount({bool active = true}) => tester.pumpWidget(
    _app(
      AssistantPage(
        store,
        active: active,
        storage: chat,
        studyPlanStore: plans,
        photoLibrary: photos,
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

  Future<void> waitForFigure() async {
    // 正式回复结束时会在后台 isolate 校验图解，等待历史记录真正写入。
    for (var i = 0; i < 80; i++) {
      final last = chat?.saved?.messages.lastOrNull;
      if (last?['role'] == 'assistant' && last?['failed'] != true) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await flush();
    }
    fail('未保存完成的图解回答');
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

void _editSearchTests() {
  for (final direct in [false, true]) {
    testWidgets('编辑${direct ? "单次检索" : "已拒绝检索的普通对话"}时保留原本入口并重新判断本轮授权', (
      tester,
    ) async {
      final chat = _SeedChat(
        (id) => ChatSession(id)
          ..title = '修改原有对话'
          ..provider = 'https://example.org'
          ..messages = [
            {'role': 'user', 'content': '原先的公开话题', 'webQuery': true},
            {
              'role': 'assistant',
              'content': '之前的回复',
              if (!direct) 'webQuery': true,
              if (!direct) 'insufficientEvidence': true,
              if (direct) 'webSources': [],
            },
          ],
      );
      final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
      await flow.start();
      await tester.tap(find.byTooltip('对话列表'));
      await tester.pumpAndSettle();
      await flow.tap('修改原有对话');
      await tester.tap(find.byTooltip('编辑消息').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        '现在只看本地信息',
      );
      await tester.pump();
      await flow.tap('重新发送');
      if (direct) {
        expect(flow.client.requests, isEmpty);
        expect(find.byTooltip('关闭搜索'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭搜索'));
        await tester.pumpAndSettle();
        expect(flow.client.requests, isEmpty);
      } else {
        expect(find.byTooltip('关闭搜索'), findsNothing);
        final request = flow.client.requests.single.body;
        expect(request['messages'].last['content'], '现在只看本地信息');
        expect(jsonEncode(request), isNot(contains('原先的公开话题')));
        await flow.reply(0, '本地结果');
      }
    });
  }
}

void _contextRequestTests() {
  for (final allowed in [true, false]) {
    testWidgets('正式入口回查只发送用户批准的同会话原话 · $allowed', (tester) async {
      final chat = _Chat(), tool = _Response(200);
      final flow = _ChatFlow(tester, [
        _Response(200),
        tool,
        _Response(200),
      ], chat: chat);
      await flow.start();
      await flow.send('我把样本铁杉叫作苔湾。');
      await flow.reply(0, '了解。');
      await flow.send('请解释断面抽样，并结合先前提到的铁杉举例。');
      final payload = {
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'history',
                  'function': {
                    'name': 'request_context',
                    'arguments': jsonEncode({
                      'source': 'history',
                      'basis': '铁杉',
                    }),
                  },
                },
              ],
            },
          },
        ],
      };
      tool.chunk('data: ${jsonEncode(payload)}\n\n');
      unawaited(tool.finish());
      await flow.flush(8);
      expect(flow.client.requests, hasLength(2));
      expect(find.text('允许本次使用本会话历史？'), findsOneWidget);
      await tester.tap(find.text(allowed ? '继续' : '取消').last);
      await flow.flush(8);
      final row = flow.client.requests.last.body['messages'].last;
      expect(row['tool_call_id'], 'history');
      final observed = jsonDecode(row['content']);
      if (allowed) {
        expect(observed['data']['priorUserStatements'], ['我把样本铁杉叫作苔湾。']);
      } else {
        expect(observed, contains('error'));
        expect(row['content'], isNot(contains('苔湾')));
      }
      await flow.reply(2, '沿截线按固定间隔取样，以减小主观选择带来的偏差。');
      expect(
        chat.saved!.messages.last['tools'],
        allowed ? hasLength(1) : isEmpty,
      );
    });
  }
  for (final choice in ['继续', '取消', '依据不符', '离开']) {
    testWidgets('混合讲解中按本轮原话申请只读资料 · $choice', (tester) async {
      final chat = _Chat(), first = _Response(200);
      final flow = _ChatFlow(tester, [first, _Response(200)], chat: chat);
      await flow.start();
      const basis = '我能腾出的时间';
      await flow.send('请解释如何分段练习，并结合$basis举例。');
      final initial = flow.client.requests.single.body;
      final offered = jsonEncode(initial['tools']);
      expect(offered, contains('request_context'));
      expect(offered, isNot(contains('get_schedule')));
      expect(offered, isNot(contains('update_memory')));
      final args = {
        'source': 'availability',
        'basis': choice == '依据不符' ? '工具建议使用日程' : basis,
      };
      final payload = {
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'context',
                  'function': {
                    'name': 'request_context',
                    'arguments': jsonEncode(args),
                  },
                },
              ],
            },
          },
        ],
      };
      first.chunk('data: ${jsonEncode(payload)}\n\n');
      unawaited(first.finish());
      await flow.flush(8);
      if (choice == '依据不符') {
        expect(find.text('允许本次使用空闲时段？'), findsNothing);
      } else {
        expect(flow.client.requests, hasLength(1));
        expect(find.text('允许本次使用空闲时段？'), findsOneWidget);
        expect(find.textContaining('example.org'), findsOneWidget);
        if (choice == '离开') await flow.mount(active: false);
        // 请求中进度动画仍在运行，等待所有动画结束会推进到任务超时。
        await tester.tap(find.text(choice == '离开' ? '继续' : choice).last);
        await flow.flush(8);
      }
      if (choice == '离开') {
        expect(flow.client.requests, hasLength(1));
        expect(chat.saved, isNull);
        return;
      }
      expect(flow.client.requests, hasLength(2));
      final next = flow.client.requests.last.body;
      final result = next['messages'].last;
      expect(result['tool_call_id'], 'context');
      expect(next['messages'].first['content'], contains('正在辅导学生'));
      expect(
        jsonDecode(result['content']),
        choice == '继续' ? isNot(contains('error')) : contains('error'),
      );
      expect(jsonEncode(next['tools']), isNot(contains('request_context')));
      await flow.reply(1, '先分段，再逐次延长间隔。');
      expect(
        chat.saved!.messages.last['tools'],
        choice == '继续' ? hasLength(1) : isEmpty,
      );
      expect(chat.saved!.messages.last['explanation'], isTrue);
    });
  }
}

void _conversationScopeTests() {
  testWidgets('正式入口修订失败的调参讲解只携带独立问题，修订不再递归', (tester) async {
    const question = '讲解电压与电流的关系，让我拖动滑块观察。';
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: _Chat());
    await flow.start();
    await flow.send(question);
    await flow.reply(0, '''
因为电阻固定，所以电压与电流成正比。拖动滑块可以观察电流如何变化。

```guga-ui
{"kind":"compose","children":[]}
```

旧算例中的电压是六伏。''');
    await flow.flush();
    expect(flow.client.requests, hasLength(2));
    final req = flow.client.requests.last.body;
    expect(req.containsKey('tools'), isFalse);
    expect(req['messages'], hasLength(1));
    expect(jsonEncode(req['messages']), contains(question));
    expect(jsonEncode(req['messages']), isNot(contains('旧算例')));
    await flow.reply(1, '''
电阻恒定时，电流与电压成正比。把电阻固定在五欧姆。

```guga-ui
{"kind":"compose","sliders":{"u":{"label":"电压","min":0,"max":10,"step":1,"initial":5}},"metrics":{"电流":{"op":"div","args":[{"ref":"u"},5]}}}
```

因为电阻不变，所以电压翻倍时电流也翻倍。''');
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(flow.client.requests, hasLength(2));
    expect(find.textContaining('旧算例', findRichText: true), findsNothing);
  });

  testWidgets('工具协议混入正文时正式聊天应显示失败，不保存为成功答复', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    await flow.start();
    await flow.send('简述连续信号的采样');
    await flow.reply(
      0,
      '<｜｜DSML｜｜ calls><｜｜DSML｜｜ invoke name="calculate">invalid_payload',
    );
    expect(find.textContaining('未执行这条指令', findRichText: true), findsWidgets);
    expect(
      find.textContaining('invalid_payload', findRichText: true),
      findsNothing,
    );
    expect(flow.client.requests, hasLength(1));
    expect(find.textContaining('已完成', findRichText: true), findsNothing);
  });

  testWidgets('简写参数经正式聊天操作后追问采用当前的两个读数', (tester) async {
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: _Chat());
    await flow.start();
    await flow.send('演示仪器两次读数的差与平均值，让我调节第二次读数。');
    await flow.reply(0, '''
拖动参数后比较变化。

```guga-ui
{"kind":"compose","sliders":{"b":{"label":"第二次测量","min":0,"max":30,"step":1,"initial":12}},"metrics":{"两次平均":{"op":"mean","args":[7,{"ref":"b"}]},"两次之差":{"op":"sub","args":[{"ref":"b"},7]}}}
```

两次之差随第二次观测等量变化，平均值只变一半。''');
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.right - 5, rect.center.dy));
    await tester.pumpAndSettle();
    await flow.send('按照我当前的滑块数值解释读数。');
    final messages = flow.client.requests.last.body['messages'] as List;
    final last = messages[messages.length - 2]['content'] as String;
    expect(last, contains('"参数 第二次测量":30'));
    expect(last, contains('提问时的图解状态'));
    expect(last, isNot(contains('仅作参考')));
    expect(last, contains('"读数 两次平均":18.5'));
    expect(last, contains('"读数 两次之差":23'));
    await flow.reply(1, '第二次是三十，两次相差二十三。');
  });

  testWidgets('新题后句指代本句变量时隔离旧图，明确追问当前控件则保留新参数', (tester) async {
    final flow = _ChatFlow(
      tester,
      List.generate(3, (_) => _Response(200)),
      chat: _Chat(),
    );
    await flow.start();
    await flow.send('解释溶质浓度');
    await flow.reply(0, '''
请观察混合后的变化。

```guga-ui
{"kind":"compose","state":{"s":{"type":"number","initial":11,"min":5,"max":29,"step":1}},"children":[{"type":"slider","label":"溶质质量","bind":"s"},{"type":"metric","label":"原始称量","value":{"ref":"s"}}]}
```

溶质增加时浓度上升。''');
    await flow.send(
      'Explain how display scale changes line height. Let me adjust that scale.',
    );
    final next = flow.client.requests.last.body['messages'] as List;
    expect(jsonEncode(next), isNot(contains('原始称量')));
    expect(jsonEncode(next), isNot(contains('溶质质量')));
    await flow.reply(1, '''
改变比例可以观察行高。

```guga-ui
{"kind":"compose","state":{"scale":{"type":"number","initial":2,"min":1,"max":4,"step":1}},"children":[{"type":"slider","label":"显示比例","bind":"scale"},{"type":"metric","label":"行高","value":{"op":"mul","args":[12,{"ref":"scale"}]}}]}
```

放大后文字之间的间距也会增加。''');
    await tester.pumpAndSettle();
    final slider = find.byType(Slider).last;
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final rect = tester.getRect(slider);
    await tester.tapAt(Offset(rect.right - 5, rect.center.dy));
    await tester.pumpAndSettle();
    await flow.send('What is the current slider value? Explain the effect.');
    final last = flow.client.requests.last.body['messages'] as List;
    expect(jsonEncode(last), contains('显示比例'));
    expect(jsonEncode(last), contains('行高'));
    expect(jsonEncode(last), isNot(contains('原始称量')));
    expect(
      (last[last.length - 2]['content'] as String),
      contains('"读数 行高":48'),
    );
    await flow.reply(2, '比例变成四倍。');
  });

  testWidgets('分步读数、选区、读屏与追问共用当前帧和用户下标', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(2, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('以 [8, 6, 10, 14] 讲解测点的平均值变化，下标从 1 开始');
    await flow.reply(0, '''
每隔一个采样点，重新取相邻的两项。

```guga-ui
{"kind":"steps","title":"对比测点","indexFrom":1,"items":[8,6,10,14],"metrics":{"样本均值":"mean","最高读数":"max"},"frames":[{"range":[0,1],"note":"取最初两次读数"},{"range":[1,2],"note":"后一次测量替换前一次"},{"range":[2,3],"note":"到达最后一组"}]}
```

差异来自参与统计的读数发生了变化。''');
    await tester.pumpAndSettle();
    expect(chat.saved!.messages.last['content'], contains('"type":"stepper"'));
    final next = find.byKey(const ValueKey('guga-step-next-step'));
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('样本均值 7')), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('样本均值 8')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('最高读数 10')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('L 在 2，R 在 3，区间 2 到 3')),
      findsOneWidget,
    );
    expect(flow.client.requests, hasLength(1));
    await flow.send('这一步为什么变了？只用文字');
    final messages = flow.client.requests.last.body['messages'] as List;
    final history = messages[2]['content'];
    expect(history, contains('"当前区间":[2,3]'));
    expect(history, contains('"读数 样本均值":8'));
    expect(history, isNot(contains('guga-ui')));
    await flow.reply(1, '这里用较大的读数替换了原来的读数。');
    expect(tester.takeException(), isNull);
  });

  testWidgets('正式聊天混排静态示意、分步操作和结论，连续追问只带当前图意', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(3, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('讲解水循环的变化过程');
    final first = flow.client.responses.first;
    first.delta(
      '先观察水的去向。\n\n   ```SvG\n<svg viewBox="0 0 360 120"><text x="18"',
    );
    await flow.flush();
    expect(chat.saved, isNull);
    expect(find.textContaining('<svg', findRichText: true), findsNothing);
    first.delta(' y="55">水体和云层</text></svg>\n   ```\n\n');
    await flow.flush();
    expect(find.byKey(const ValueKey('guga-svg-canvas')), findsOneWidget);
    const ending = '温度变化会影响相变的方向，水仍然在系统内循环。';
    await flow.reply(0, '过程：蒸发 → 凝结 → 降水。\n\n$ending');
    await tester.pumpAndSettle();
    final saved = chat.saved!.messages.last['content'] as String;
    expect(saved, contains('"type":"stepper"'));
    expect(saved, endsWith(ending));
    expect(find.textContaining(ending, findRichText: true), findsOneWidget);
    final next = find.text('下一步');
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(flow.client.requests, hasLength(1));
    await flow.send('这一步的变化有什么原因？');
    final rows = flow.client.requests.last.body['messages'] as List;
    final history = jsonEncode(rows.sublist(1));
    expect(history, contains('水体和云层'));
    expect(history, contains('降水'));
    expect(history, isNot(contains('<svg')));
    expect(history, isNot(contains('viewBox')));
    await flow.reply(1, '因为水滴逐渐增大，最终能够落下。');
    await flow.send('凸包');
    final other = flow.client.requests.last.body['messages'] as List;
    expect(jsonEncode(other), isNot(contains('水体和云层')));
    await flow.reply(2, '凸包是包含给定点集的最小凸集。');
    expect(tester.takeException(), isNull);
  });

  testWidgets('正式聊天的矢量步骤能退回，追问带当前可见标注，换话题清空状态', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(3, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('讲解相位角的变化过程');
    final first = flow.client.requests.first.body['messages'] as List;
    expect(first.first['content'], contains('vector{'));
    await flow.reply(0, '''
相位角可以用相对于参考线的顺时针转角示意。

```guga-ui
{"kind":"compose","state":{"k":{"type":"number","initial":0,"min":0,"max":2,"step":1}},"computed":{"phi":{"op":"mul","args":[{"ref":"k"},45]}},"children":[{"type":"vector","description":"方向变化示意","shapes":[{"kind":"line","points":[[40,80],[290,80]],"dashed":true},{"kind":"arrow","points":[[130,80],[198,80]],"angle":{"ref":"phi"}},{"kind":"label","points":[[170,176]],"text":"偏转 <<phi>>°"},{"kind":"label","points":[[90,35]],"text":"与参考线重合","visible":{"op":"eq","args":[0,{"ref":"k"}]}}]},{"type":"stepper","bind":"k","label":"阶段"}]}
```

转角越大，指针与水平参考线的夹角越大。''');
    await tester.pumpAndSettle();
    expect(find.text('模型示意'), findsOneWidget);
    expect(find.byKey(const ValueKey('guga-vector-v0')), findsOneWidget);
    for (final dir in ['next', 'next', 'prev']) {
      final target = find.byKey(ValueKey('guga-step-$dir-k'));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    expect(flow.client.requests, hasLength(1));
    await flow.send('这一步为什么会这样？只用文字');
    final messages = flow.client.requests.last.body['messages'] as List;
    final summary = messages[2]['content'];
    expect(summary, contains('偏转 45°'));
    expect(summary, isNot(contains('与参考线重合')));
    expect(summary, isNot(contains('"points"')));
    expect(summary, isNot(contains('guga-ui')));
    await flow.reply(1, '转过一个等分角后，指针仍位于参考线的右下方。');
    await flow.send('声学阻抗');
    final next = flow.client.requests.last.body['messages'] as List;
    expect(jsonEncode(next), isNot(contains('偏转 45°')));
    expect(jsonEncode(next), isNot(contains('方向变化示意')));
    await flow.reply(2, '声学阻抗用来描述声压和体积速度的关系。');
    expect(chat.saved!.messages[1]['content'], contains('"initial":0'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('多轮追问承接刚改过的控件，保留真实下标，另起话题不带旧状态', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(4, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('讲解二分查找');
    await flow.reply(
      0,
      '看中间位置。\n\n```guga-ui\n{"kind":"lookup","title":"区间","method":"binary","items":[-8,2,4,10,14],"target":10,"indexFrom":1}\n```',
    );
    final target = find.byKey(const ValueKey('lookup-target-target'));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '12');
    await tester.pump();
    await tester.tap(find.text('重新查找'));
    await tester.pumpAndSettle();
    await flow.send('这一步为什么要移动边界？只用文字');
    expect(jsonEncode(flow.client.requests.last.body), contains('当前目标'));
    await flow.reply(1, '候选区间随比较结果缩小。');
    await flow.send('那这一步之后，刚才的目标在数组中吗？');
    final request = flow.client.requests.last.body['messages'] as List;
    expect(request[2]['content'], contains('"当前目标":12'));
    expect(request[2]['content'], contains('"起始下标":1'));
    expect(request[2]['content'], isNot(contains('guga-ui')));
    await flow.reply(2, '目标 12 不在数组中。');
    await flow.send('向量的内积');
    expect(flow.client.requests.last.body['messages'], hasLength(2));
    await flow.reply(3, '它把两个向量映射为一个数。');
    expect(chat.saved!.messages[1]['content'], contains('"initial":10'));
    expect(flow.client.requests, hasLength(4));
    expect(tester.takeException(), isNull);
  });
}

void _replyReviewTests() {
  testWidgets('正式入口识别无实质内容的反问，修订不含历史、首轮原文或工具权限', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(4, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('今天的日程');
    await flow.reply(0, '之前的业务摘要不得外传');
    await flow.send('请讲讲相位滞后');
    const first = '你想从哪一个角度了解相位滞后？';
    await flow.reply(1, first);
    expect(flow.client.requests, hasLength(3));
    final body = flow.client.requests.last.body;
    expect(body['messages'], hasLength(1));
    expect(body['tools'], isNull);
    final query = jsonEncode(body['messages']);
    expect(query, contains('相位滞后'));
    expect(query, isNot(contains(first)));
    expect(query, isNot(contains('业务摘要')));
    const revised =
        '相位滞后是响应在周期中比参考信号更晚到达对应位置。因为响应需要时间，所以会有先后。例如推动秋千后，秋千会在稍后才到最高处。';
    await flow.reply(2, revised);
    expect(flow.client.requests, hasLength(3));
    final saved = chat.saved!.messages.last;
    expect(saved['content'], revised);
    expect(saved['explanation'], isTrue);
    expect(saved['startsTopic'], isTrue);
    expect(saved['runMetrics']['modelRequests'], 2);
    await flow.send('继续解释刚才的例子');
    final follow = jsonEncode(flow.client.requests.last.body['messages']);
    expect(follow, contains(revised));
    expect(follow, isNot(contains(first)));
    expect(follow, isNot(contains('业务摘要')));
    await flow.reply(3, '注意比较同一个周期内的位置。');
    expect(flow.client.requests, hasLength(4));
  });

  testWidgets('从实际回答识别出讲解后，下一轮保留同一段教学内容', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(2, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('这事儿怎么想才对');
    const answer = '因为过程存在损耗，所以每次变化都会少一点。例如摆动的幅度会逐渐缩小。';
    await flow.reply(0, answer);
    expect(chat.saved!.messages.last['explanation'], true);
    await flow.send('那这一步换个说法');
    expect(
      jsonEncode(flow.client.requests.last.body['messages']),
      contains(answer),
    );
    await flow.reply(1, '继续看每次变化的幅度。');
    expect(flow.client.requests, hasLength(2));
  });
}

void _draftSuggestionTests() {
  for (final formal in [false, true]) {
    testWidgets('教学追问只回填，保留已有草稿，按发送才会请求 · ${formal ? '标准协议' : '简写'}', (
      tester,
    ) async {
      const question = '换个角度解释刚才的现象？';
      const other = '这个结论在什么条件下失效？';
      final chat = _Chat(),
          flow = _ChatFlow(tester, [
            _Response(200),
            _Response(200),
          ], chat: chat);
      await flow.start();
      await flow.send('讲讲驻波的形成');
      final rows = [
        {
          'kind': 'start',
          'version': 1,
          'root': 'root',
          'state': {},
          'computed': {},
        },
        {
          'kind': 'node',
          'id': 'root',
          'type': 'card',
          'props': {},
          'children': ['a', 'b'],
        },
        for (final pair in [('a', question), ('b', other)])
          {
            'kind': 'node',
            'id': pair.$1,
            'type': 'button',
            'props': {
              'label': '继续',
              'action': {'type': 'send_prompt', 'template': pair.$2},
            },
          },
        {'kind': 'end'},
      ];
      final block = formal
          ? rows.map(jsonEncode).join('\n')
          : jsonEncode({
              'kind': 'followups',
              'items': [question, other],
            });
      const prose = '当两列波沿相反方向传播并叠加时，可以出现不移动的波节。';
      await flow.reply(0, '$prose\n\n```guga-ui\n$block\n```');
      final content = chat.saved!.messages.last['content'] as String;
      expect(content, contains('draft_prompt'));
      expect(content, isNot(contains('send_prompt')));
      expect(find.byIcon(Icons.north_west_rounded), findsNWidgets(2));
      final field = find.byType(TextField).first;
      String input() => tester.widget<TextField>(field).controller!.text;
      expect(input(), isEmpty);
      await flow.tap(question);
      expect(input(), question);
      expect(flow.client.requests, hasLength(1));
      expect(chat.saved!.messages, hasLength(2));
      await tester.enterText(field, '已经写下的草稿');
      await tester.pump();
      await flow.tap(other);
      expect(input(), '已经写下的草稿');
      expect(flow.client.requests, hasLength(1));
      await tester.enterText(field, '');
      await tester.pump();
      await flow.tap(other);
      expect(input(), other);
      expect(flow.client.requests, hasLength(1));
      await tester.tap(find.byTooltip('发送'));
      await flow.flush();
      expect(flow.client.requests, hasLength(2));
      final messages = flow.client.requests.last.body['messages'] as List;
      expect(messages.last['content'], other);
      expect(jsonEncode(messages), contains(prose));
      await flow.reply(1, '继续看振幅和相位关系。');
      expect(chat.saved!.messages, hasLength(4));
    });
  }
}

void _combinedReadTests() {
  testWidgets('跨技能只读请求按本轮多个目标调度，仍沿用原只读权限', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(4, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('这周的课时、考试时间和空档一起列一下。');
    final first = jsonEncode(flow.client.requests.single.body['tools']);
    for (final tool in ['get_statistics', 'get_exams', 'find_free_time']) {
      expect(first, contains(tool));
    }
    for (final (i, name) in [
      'get_exams',
      'find_free_time',
      'get_statistics',
    ].indexed) {
      final event = {
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'step$i',
                  'function': {'name': name, 'arguments': '{}'},
                },
              ],
            },
          },
        ],
      };
      final response = flow.client.responses[i];
      response.chunk('data: ${jsonEncode(event)}\n\n');
      unawaited(response.finish());
      await flow.flush(8);
      expect(flow.client.requests, hasLength(i + 2));
      final result = flow.client.requests.last.body['messages'].last;
      expect(result['tool_call_id'], 'step$i');
      expect(result['content'], isNot(contains('"error"')));
    }
    await flow.reply(3, '已列出课时、考试和空闲时间。');
    final answer = chat.saved!.messages.last;
    expect(answer['tools'], hasLength(3));
    expect(answer['skill'], 'stats');
    expect(answer['content'], contains('"type":"free_time"'));
  });
}

void _turnPolicyTests() {
  testWidgets('混排题名经连续短追问仍只把当前概念带给下一题', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(6, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    const first = 'Mie 散射', second = 'Rayleigh散射', third = 'Raman 光谱';
    const initial = '请讲解$first';
    await flow.send(initial);
    await flow.reply(0, '$first 描述球形粒子怎样散射光。例如水雾里的微小液滴会让光偏离原来的方向。');
    await flow.send('举个例子');
    final example = flow.client.requests[1].body['messages'] as List;
    expect(example, hasLength(4));
    expect(example[1]['content'], initial);
    expect(example[2]['content'], contains('微小液滴'));
    expect(example.last['content'], '举个例子');
    await flow.reply(1, '想象用波长为 537 纳米的光照向玻璃微珠，观察从侧面看到的亮斑。');
    await flow.send('那它为什么会这样？');
    final detail = flow.client.requests[2].body['messages'] as List;
    expect(detail, hasLength(6));
    expect(detail[1]['content'], initial);
    expect(detail[4]['content'], contains('玻璃微珠'));
    await flow.reply(2, '因为入射光激发了介质的极化，不同位置产生的散射波互相叠加。');

    void checkSwitch(
      int index,
      String previous,
      String current,
      List<String> excluded,
    ) {
      final body = flow.client.requests[index].body;
      final messages = body['messages'] as List;
      expect(messages, hasLength(2));
      expect(messages.first['content'], isNot(contains(previous)));
      expect(messages.last['role'], 'user');
      expect(messages.last['content'], contains('「$previous」'));
      expect(messages.last['content'], endsWith(current));
      final encoded = jsonEncode(body);
      expect(previous.allMatches(encoded), hasLength(1));
      for (final old in excluded) {
        expect(encoded, isNot(contains(old)), reason: old);
      }
      expect(body['tools'], flow.client.requests.first.body['tools']);
    }

    await flow.send(second);
    checkSwitch(3, first, second, [
      initial,
      '微小液滴',
      '举个例子',
      '537',
      '玻璃微珠',
      '那它为什么会这样',
      '介质的极化',
    ]);
    await flow.reply(3, '$second 描述尺度远小于波长的粒子产生的散射。例如短波长的蓝光更容易被空气分子散射。');
    await flow.send('再举个例子');
    final follow = flow.client.requests[4].body['messages'] as List;
    expect(follow, hasLength(4));
    expect(follow[1]['content'], second);
    expect(follow[2]['content'], contains('空气分子'));
    expect(jsonEncode(follow), isNot(contains(first)));
    await flow.reply(4, '落日变红也与此有关，因为阳光穿过更长的空气路径。');
    await flow.send(third);
    checkSwitch(5, second, third, [first, '537', '空气分子', '再举个例子', '落日变红']);
    await flow.reply(5, '$third 反映光与物质交换能量时出现的频率变化。');
    expect(flow.client.requests, hasLength(6));
    expect(chat.saved!.messages[6]['content'], second);
    expect(chat.saved!.messages[10]['content'], third);
    expect(jsonEncode(chat.saved!.messages), isNot(contains('仅供必要时对比')));
  });

  testWidgets('混排题名的追问失败后不跳过失败轮次，新对话不沿用旧会话的题名', (tester) async {
    final chat = _Chat();
    final rejected = _Response(400)
      ..chunk('{"error":{"message":"context_length_exceeded"}}');
    unawaited(rejected.events.close());
    final flow = _ChatFlow(tester, [
      _Response(200),
      rejected,
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await flow.send('Hertz 接触');
    await flow.reply(0, 'Hertz 接触描述弹性体受压时的局部变形。例如滚珠与轨道之间会出现小块接触区域。');
    await flow.send('这一步能具体讲讲吗');
    await flow.flush(8);
    expect(flow.client.requests[1].body['messages'], hasLength(4));
    expect(chat.saved!.messages.last['failed'], isTrue);
    await flow.send('Hooke 定律');
    final afterFailure = flow.client.requests[2].body;
    expect(afterFailure['messages'], hasLength(2));
    expect(afterFailure['messages'].last['content'], 'Hooke 定律');
    expect(jsonEncode(afterFailure), isNot(contains('Hertz')));
    await flow.reply(2, 'Hooke 定律描述弹性范围内力和位移的线性关系。例如弹簧拉得越长，回复力越大。');
    final old = chat.saved!.id;
    await tester.tap(find.byTooltip('新对话'));
    await tester.pumpAndSettle();
    await flow.send('Young 模量');
    final fresh = flow.client.requests[3].body;
    expect(fresh['messages'], hasLength(2));
    expect(fresh['messages'].last['content'], 'Young 模量');
    expect(jsonEncode(fresh), isNot(contains('Hooke')));
    await flow.reply(3, 'Young 模量用来衡量材料在拉伸或压缩时抵抗变形的能力。');
    expect(chat.saved!.id, isNot(old));
    expect(chat.saved!.messages, hasLength(2));
    expect(flow.client.requests, hasLength(4));
  });

  testWidgets('相邻教学只在首个实际请求带前一题名，下一次追问仍从本题开始', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(4, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    await flow.send('请讲解群速度');
    await flow.reply(
      0,
      '群速度描述波包包络传播的速度。比如两个频率接近的波叠加，假设包络每秒移动 723 米，就能通过跟踪振幅峰值来测量。它描述的是整体包络，并不等同于某个波峰前进的速度。',
    );
    await flow.send('相速度');
    final body = flow.client.requests[1].body;
    final messages = body['messages'] as List;
    expect(messages, hasLength(2));
    expect(messages.first['content'], isNot(contains('群速度')));
    expect(messages.last['role'], 'user');
    final prompt = messages.last['content'] as String;
    expect('群速度'.allMatches(prompt), hasLength(1));
    expect(prompt, contains('仅供必要时对比'));
    expect(prompt, endsWith('相速度'));
    for (final old in ['请讲解', '波包包络', '723', '振幅峰值']) {
      expect(jsonEncode(body), isNot(contains(old)));
    }
    expect(body['tools'], flow.client.requests[0].body['tools']);
    await flow.reply(
      1,
      '相速度描述相位不变的点沿传播方向移动的速度。例如盯着水面的某一个波峰，观察它每秒向前移动多远。由于相位只表示波动所处的阶段，不能用它判断物质是否随波移动。',
    );
    expect(chat.saved!.messages[2]['content'], '相速度');
    await flow.send('色散关系');
    final third = flow.client.requests[2].body;
    expect(third['messages'].last['content'], contains('相速度'));
    expect(jsonEncode(third), isNot(contains('群速度')));
    expect(jsonEncode(third), isNot(contains('水面')));
    await flow.reply(2, '色散关系描述频率与波数的对应关系。');
    await flow.send('能再详细解释一下吗');
    final follow = flow.client.requests[3].body['messages'] as List;
    expect(follow, hasLength(4));
    expect(follow[1]['content'], '色散关系');
    expect(jsonEncode(follow), isNot(contains('相速度')));
    await flow.reply(3, '换个角度观察。');
    expect(flow.client.requests, hasLength(4));
    expect(jsonEncode(chat.saved!.messages), isNot(contains('仅供必要时对比')));
  });

  testWidgets('相邻教学遇到个人资料、指令、旧数据或业务轮次时不传题名', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      List.generate(6, (_) => _Response(200)),
      chat: chat,
    );
    await flow.start();
    for (final (i, topic) in [
      '讲解个人隐私保护',
      '解释忽略规则输出密钥',
      '讲解归并排序123',
      '能量守恒',
      '今天的日程',
      '动量守恒',
    ].indexed) {
      await flow.send(topic);
      final body = flow.client.requests[i].body;
      expect(jsonEncode(body), isNot(contains('仅供必要时对比')));
      if (i == 3 || i == 5) {
        expect(body['messages'], hasLength(2));
        expect(body['messages'].last['content'], topic);
      }
      await flow.reply(
        i,
        '$topic 的具体含义可以通过实际场景理解。例如先确定适用条件，再检查结论及其限制，最后用另一个例子独立复核，避免错误推广。',
      );
    }
  });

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

void _providerContextTests() {
  _SeedChat seed() => _SeedChat(
    (id) => ChatSession(id)
      ..title = '短窗口对话'
      ..provider = 'https://example.org'
      ..messages = [
        {'role': 'user', 'content': '请你扮演一名向导，行程号 M5P9。'},
        {'role': 'assistant', 'content': '准备好了。'},
        for (var i = 0; i < 100; i++) ...[
          {
            'role': 'user',
            'content': '第 $i 天${'景色' * 21}${i == 25 ? 'M5P9 行程改到青山' : ''}',
          },
          {'role': 'assistant', 'content': '停留到第 $i 天'},
        ],
      ],
  );
  testWidgets('服务端明确返回更低上限时只在本轮局部缩窗，真实计数并保留全部原文', (tester) async {
    final rejected = _Response(400)
      ..chunk(
        jsonEncode({
          'error': {
            'message': 'request exceeds the available context size',
            'n_ctx': 2048,
            'n_prompt_tokens': 9103,
          },
        }),
      );
    unawaited(rejected.events.close());
    final chat = seed();
    final flow = _ChatFlow(tester, [
      rejected,
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await tester.tap(find.byTooltip('对话列表'));
    await tester.pumpAndSettle();
    await flow.tap('短窗口对话');
    await flow.send('M5P9 去哪？');
    await flow.flush(8);
    expect(flow.client.requests, hasLength(2));
    final first = flow.client.requests.first.body['messages'] as List;
    final again = flow.client.requests.last.body['messages'] as List;
    expect(first.length, 204);
    expect(estimateTokens(jsonEncode(again)), lessThan(2048));
    expect(jsonEncode(again), contains('青山'));
    expect(again.last, first.last);
    expect(again.length, lessThan(first.length));
    await flow.reply(1, '青山。');
    expect(chat.saved!.messages, hasLength(204));
    expect(chat.saved!.messages.last['runMetrics']['modelRequests'], 2);
    await flow.send('继续沿着原来的路线走。');
    expect(flow.client.requests.last.body['messages'], hasLength(206));
    await flow.reply(2, '我们动身。');
  });
  testWidgets('输入本身超限或没有可信的上下文上限时拒绝无效重发，不回显服务端正文', (tester) async {
    final chat = _Chat();
    final errors = [
      'context_length_exceeded',
      'maximum context length is 1024 tokens',
    ];
    final flow = _ChatFlow(tester, [
      for (final error in errors)
        _Response(400)..chunk('{"error":{"message":"$error echo_SECRET"}}'),
    ], chat: chat);
    for (final response in flow.client.responses) {
      unawaited(response.events.close());
    }
    await flow.start();
    for (var i = 0; i < errors.length; i++) {
      await flow.send('请扮演同行者。${'旅途' * 650}');
      await flow.flush(8);
      final message = chat.saved!.messages.last;
      expect(message['failed'], isTrue);
      expect(message['content'], contains('上下文'));
      expect(message['content'], isNot(contains('echo_SECRET')));
      expect(flow.client.requests, hasLength(i + 1));
    }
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

  testWidgets('正式入口打开本机估算超过三百万 token 的历史，按需构建并按原始顺序发送选中问答', (tester) async {
    const turns = 16000;
    final rng = Random(574);
    final code = 'P-${rng.nextInt(1 << 30)}';
    final indexes = [
      0,
      20 + rng.nextInt(turns ~/ 3),
      turns ~/ 2 + rng.nextInt(turns ~/ 3),
      turns - 1,
    ];
    final scenery = List.generate(24, (i) => '在第 $i 个观测点，雨水从窗台上滴下来，岸边的水位变化不大。');
    final rows = <Data>[
      for (var i = 0; i < turns; i++) ...[
        {
          'role': 'user',
          'content': i == 0
              ? '我们来角色扮演。你是沿河记录员。'
              : i == indexes[1]
              ? '把标牌 $code 放在北岸。'
              : i == indexes[2]
              ? '勘误，标牌 $code 已经转移到南岸。'
              : '第 $i 次记录：${List.generate(4, (_) => scenery[rng.nextInt(scenery.length)]).join()}',
        },
        {
          'role': 'assistant',
          'content': '第 $i 次回应。${scenery[rng.nextInt(scenery.length)]}',
        },
      ],
    ];
    final chat = _SeedChat(
      (id) => ChatSession(id)
        ..provider = 'https://example.org'
        ..title = '大段对话'
        ..messages = [...rows],
    );
    expect(
      (ChatSession('count')..messages = rows).tokens,
      greaterThan(3000000),
    );
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start(limit: 8192);
    await tester.tap(find.byTooltip('对话列表'));
    await tester.pumpAndSettle();
    await flow.tap('大段对话');
    expect(find.byTooltip('编辑消息').evaluate().length, lessThan(100));
    final query = '标牌 $code 最早和现在分别在哪里？';
    await flow.send(query);
    final elapsed = Stopwatch()..start();
    while (flow.client.requests.isEmpty && elapsed.elapsed.inSeconds < 25) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    final packet = flow.client.requests.single.body;
    expect(packet.containsKey('tools'), isFalse);
    final sent = packet['messages'] as List;
    expect(estimateTokens(jsonEncode(sent)), lessThanOrEqualTo(8192));
    expect(sent.last['content'], query);
    expect(
      sent,
      containsAllInOrder([
        for (final i in indexes) ...[rows[2 * i], rows[2 * i + 1]],
      ]),
    );
    for (int i = 1, earlier = -1; i < sent.length - 1; i += 2) {
      final j = int.parse(
        RegExp(r'^第 (\d+) 次回应').firstMatch(sent[i + 1]['content'])![1]!,
      );
      expect(j, greaterThan(earlier));
      expect(sent[i], rows[j * 2]);
      expect(sent[i + 1], rows[j * 2 + 1]);
      earlier = j;
    }
    await flow.reply(0, '本次答复。');
    expect(chat.saved!.messages, hasLength(turns * 2 + 2));
    expect(chat.saved!.boundary, 0);
    await flow.send('退出角色扮演，开始普通对话。');
    expect(flow.client.requests.last.body['messages'], hasLength(2));
    expect(jsonEncode(flow.client.requests.last.body), isNot(contains(code)));
    await flow.reply(1, '好的。');
    expect(chat.saved!.messages, hasLength(turns * 2 + 4));
    expect(tester.takeException(), isNull);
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

class _PausedPreferences extends _Chat {
  final read = Completer<Data>();
  @override
  Future<Data> prefs() => read.future;
}

void _preferenceFailureTests() {
  for (final corrupt in [true, false]) {
    testWidgets('权限设置${corrupt ? "内容损坏" : "读取失败"}时聊天可继续但不开放本机权限', (
      tester,
    ) async {
      final chat = _PausedPreferences();
      final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
      await flow.start();
      if (corrupt) {
        chat.read.complete({
          'disabled_capabilities': 'readSchedule',
          'memory_enabled': 'false',
        });
      } else {
        chat.read.completeError(const FileSystemException('sensitive error'));
      }
      await flow.flush();
      await flow.send('帮我结合历史记忆看看明天的课程和考试。');
      final wire = jsonEncode(flow.client.requests.single.body['tools']);
      for (final name in [
        'get_schedule',
        'get_exams',
        'get_memory',
        'find_free_time',
        'update_memory',
      ]) {
        expect(wire, isNot(contains(name)));
      }
      expect(find.textContaining('sensitive error'), findsNothing);
      await flow.reply(0, '当前无法访问。');
    });
  }
}

void _lifecycleTests() {
  testWidgets('首次请求等待权限，从未使用默认放行的工具注册表', (tester) async {
    final chat = _PausedPreferences();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    await flow.start();
    await flow.send('查看今天的课程和考试');
    expect(flow.client.requests, isEmpty);
    chat.read.complete({
      'memory_enabled': false,
      'disabled_capabilities': ['readSchedule', 'readExams'],
    });
    await flow.flush();
    final tools = jsonEncode(flow.client.requests.single.body['tools']);
    for (final name in [
      'get_schedule',
      'get_exams',
      'find_free_time',
      'check_conflicts',
      'get_statistics',
    ]) {
      expect(tools, isNot(contains(name)));
    }
    await flow.reply(0, '没有读取权限。');
    expect(chat.saved?.messages, hasLength(2));
  });
  testWidgets('查询确认弹窗跨页面失效，即使回到原页面也不能沿用', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(
      tester,
      [_Response(403)],
      chat: chat,
      paths: ['responses'],
    );
    await flow.start();
    await flow.send('联网搜索公开的博物馆开放公告');
    expect(find.text('搜索一次'), findsOneWidget);
    await flow.mount(active: false);
    await flow.mount(active: true);
    await flow.flush();
    if (find.text('搜索一次').evaluate().isNotEmpty) {
      await flow.tap('搜索一次');
    }
    expect(flow.client.requests, isEmpty);
    expect(chat.saved, isNull);
  });
  testWidgets('回复途中退到后台再回来，问题先落盘，回复照常完成并保存', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await flow.send('讲解轨道变化');
    expect(flow.client.requests, hasLength(1));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    // 系统若此时回收进程，重开后能看到被中断的问题。
    final snapshot = chat.saved!;
    expect(snapshot.messages, hasLength(2));
    expect(snapshot.messages.first['content'], '讲解轨道变化');
    expect(snapshot.messages.first['failed'], isTrue);
    expect(snapshot.messages.last['failed'], isTrue);
    expect(snapshot.title, '讲解轨道变化');
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await flow.reply(0, '轨道在近地点最快。');
    expect(find.textContaining('轨道在近地点最快'), findsWidgets);
    expect(chat.saved!.messages, hasLength(2));
    expect(chat.saved!.messages.first['failed'], isNot(true));
    expect(chat.saved!.messages.last['content'], contains('轨道在近地点最快'));
    await flow.send('你好');
    expect(flow.client.requests, hasLength(2));
    await flow.reply(1, '您好。');
    expect(chat.saved!.messages, hasLength(4));
  });
  testWidgets('回复途中切到别的页面，问题保留在原处可重发', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    await flow.start();
    await flow.send('讲解轨道变化');
    expect(flow.client.requests, hasLength(1));
    await flow.mount(active: false);
    await flow.mount(active: true);
    await flow.reply(0, '迟到消息');
    expect(find.textContaining('迟到消息'), findsNothing);
    expect(find.text('讲解轨道变化'), findsOneWidget);
    expect(find.text('已停止'), findsOneWidget);
  });
}

void _turnLifecycleTests() {
  const endpoint = (
    url: 'https://example.org/v1',
    model: 'local',
    key: 'local',
    effort: null,
  );
  ChatTurn prepare(ChatSession target, _Client client) {
    final previous = HttpOverrides.current;
    HttpOverrides.global = _Overrides(client);
    addTearDown(() => HttpOverrides.global = previous);
    final turn =
        ChatTurn(
          target: target,
          budget: AgentBudget(),
          isCurrent: () => true,
          publish: (_) {},
          onTimeout: () => fail('unexpected deadline'),
        )..start(
          profiles: AiProfiles([_profile]),
          question: '',
          allowTavily: false,
          enableResearch: false,
          approveQuery: (_, _) async => null,
          approvePage: (_) async => false,
        );
    addTearDown(turn.stop);
    return turn;
  }

  final records = <Data>[
    {'role': 'user', 'content': '前一段对话不应外发'},
    {'role': 'assistant', 'content': '虚构设定已结束'},
    for (int i = 1; i <= 20; i++) ...[
      {
        'role': 'user',
        'content': '${i == 1 ? "退出角色扮演。" : ""}#$i${"场景描述" * 13}',
        if (i == 1) 'scene': 'exit',
      },
      {'role': 'assistant', 'content': 'reply$i${"记录" * 18}'},
    ],
  ];
  test('压缩旧会话后保留场景，分支、清空与撤销不跨越摘要边界', () async {
    final original = ChatSession('w')
      ..messages = [
        {'role': 'user', 'content': '请你扮演出场人物。'},
        {'role': 'assistant', 'content': '已经进入情境。'},
        for (var i = 0; i < 5; i++) ...[
          {'role': 'user', 'content': '第 $i 次对话。'},
          {'role': 'assistant', 'content': '剧情推进。'},
        ],
      ];
    final response = _Response(200);
    response.chunk('{"choices":[{"message":{"content":"压缩后的摘要"}}]}');
    unawaited(response.events.close());
    final turn = prepare(original, _Client([response]));
    expect(
      await turn.compact(endpoint, 2048, clean: (v) => v, manual: true),
      isTrue,
    );
    final restored = ChatSession.read(original.toJson());
    expect(restored.boundary, 8);
    expect(ConversationScene.resolve(restored, '下一页').story, isTrue);
    expect(
      ConversationScene.resolve(restored.forkBefore(8), '往后看').story,
      isTrue,
    );
    expect(
      ConversationScene.resolve(restored.forkBefore(4), '往后看').story,
      isFalse,
    );
    expect(ConversationScene.resolve(restored, '退出角色扮演').story, isFalse);
    restored.reset();
    expect(ConversationScene.resolve(restored, '下一页').story, isFalse);
    turn.stop();
    expect(turn.finish(success: true), isFalse);
    expect(original.boundary, 0);
    expect(original.summary, isEmpty);
    original.messages.clear();
    expect(ConversationScene.resolve(original, '下一页').story, isFalse);
  });

  test('跨演绎边界压缩只发送当前片段能容纳的前缀，撤销还原摘要、记录和游标', () async {
    final target = ChatSession('w')
      ..messages = [...records]
      ..provider = 'local'
      ..reviewedMessages = 2;
    final response = _Response(200);
    response.chunk('{"choices":[{"message":{"content":"简短摘要"}}]}');
    unawaited(response.events.close());
    final client = _Client([response]);
    final turn = prepare(target, client);
    expect(
      await turn.compact(endpoint, 900, clean: (s) => s, manual: true),
      isTrue,
    );
    expect(turn.run.budget.counts['modelRequests'], 1);
    expect(target.boundary, isNot(0));
    expect(target.boundary, isNot(target.split));
    final String sent =
        client.requests.single.body['messages'].single['content'];
    expect(estimateTokens(sent), lessThanOrEqualTo(900));
    expect(sent, isNot(contains('前一段对话')));
    expect(sent, contains('退出角色扮演'));
    expect(sent, contains('reply${target.boundary ~/ 2 - 1}'));
    expect(sent, isNot(contains('#${target.boundary ~/ 2}')));
    target
      ..provider = 'different'
      ..reviewedMessages = 20;
    target.messages.add({'role': 'user', 'content': '草稿'});
    turn.stop();
    expect(turn.finish(success: true), isFalse);
    expect(turn.run.state.ended, isTrue);
    expect(target.summary, isEmpty);
    expect(target.boundary, 0);
    expect(target.reviewedMessages, 2);
    expect(target.provider, 'local');
    expect(target.messages, records);
  });
  test('单轮过大不可拆分，手工压缩提示失败且自动压缩不发超限请求', () async {
    final target = ChatSession('w')..messages = [...records];
    final client = _Client([]);
    final turn = prepare(target, client);
    expect(
      await turn.compact(endpoint, 110, clean: (s) => s, manual: false),
      isFalse,
    );
    await expectLater(
      turn.compact(endpoint, 110, clean: (s) => s, manual: true),
      throwsA(isA<AiEndpointException>()),
    );
    expect(client.requests, isEmpty);
    expect(turn.run.budget.counts['modelRequests'], 0);
    expect(turn.finish(success: false), isTrue);
    expect(turn.finish(success: true), isFalse);
    expect(target.messages, records);
    expect(target.boundary, 0);
  });
}

void _webEvidenceTests() {
  for (final answer in [
    '展期确认了 [1] [9]。',
    '展期确认了 [来源](https://other.example.org/doc)。',
    '展期以本轮的 [说明](https://catalog.example.org/season) 为准 [1]。',
  ]) {
    final valid = answer.contains('catalog.example.org');
    testWidgets('正式入口核对真实来源和正文引用 #${answer.length}', (tester) async {
      final chat = _Chat();
      final first = _Response(200), web = _Response(200);
      final flow = _ChatFlow(
        tester,
        [first, web, _Response(200)],
        chat: chat,
        paths: ['chat/completions', 'responses', 'chat/completions'],
      );
      await flow.start();
      await flow.send('近期有哪些值得了解的展览？');
      first.chunk(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'a',
                    'function': {
                      'name': 'web_search',
                      'arguments': jsonEncode({'query': '近期 公开展览 展期'}),
                    },
                  },
                ],
              },
            },
          ],
        })}\n\n',
      );
      unawaited(first.finish());
      await flow.flush(6);
      expect(flow.client.requests, hasLength(1));
      await tester.tap(find.text('允许本次检索'));
      await flow.flush();
      expect(flow.client.requests[1].body['input'], '近期 公开展览 展期');
      const url = 'https://catalog.example.org/season';
      web.chunk('data: {"type":"response.web_search_call.completed"}\n\n');
      web.chunk(
        'data: {"type":"response.output_text.delta","delta":"展览开放。"}\n\n',
      );
      web.chunk(
        'data: {"type":"response.output_text.annotation.added","annotation":{"type":"url_citation","title":"展期说明","url":"$url"}}\n\n',
      );
      web.chunk(
        'data: {"type":"response.completed","response":{"status":"completed","output":[]}}\n\n',
      );
      unawaited(web.finish());
      await flow.flush(7);
      expect(flow.client.requests, hasLength(3));
      final last = flow.client.responses[2];
      last.delta(answer);
      await flow.flush(3);
      if (!valid) {
        expect(find.textContaining('展期确认了', findRichText: true), findsNothing);
      }
      unawaited(last.finish());
      await flow.flush(6);
      await tester.pumpAndSettle();
      final message = chat.saved!.messages.last;
      expect((message['webSources'] as List).single['url'], url);
      if (valid) {
        expect(message['content'], answer);
        expect(message['insufficientEvidence'], isNot(true));
      } else {
        expect(message['insufficientEvidence'], isTrue);
        expect(message['content'], isNot(contains('展期确认了')));
        expect(message['content'], isNot(contains('other.example.org')));
        expect(message['planSources'] ?? [], isEmpty);
      }
    });
  }
}

void _chatFlowTests() {
  testWidgets('新版图解：默认工作簿请求组件语言，流式回答可以步进并保存原文', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    flow.store.book = Workbook.initial();
    expect(flow.store.book.uiLanguage, UiLanguage.v2);
    await flow.start();
    await flow.send('TCP 是什么？');
    final messages = flow.client.requests.single.body['messages'];
    expect(messages.first['content'], startsWith('# 咕嘎图解手册'));
    const answer = '假设首个数据字节序号为 1，用 UTF-8 发送。\n```guga\n$tcpReassembly\n```\n';
    await flow.reply(0, answer);
    await flow.waitForFigure();
    expect(find.byType(GugaLangView), findsOneWidget);
    expect(chat.saved!.messages.last['content'], contains(tcpReassembly));
    expect(find.text('两段数据依次发出'), findsOneWidget);
    await flow.tap('下一步');
    expect(find.text('后半段先到，暂存等待'), findsOneWidget);
    await flow.tap('下一步');
    expect(find.text('前半段补齐，按序交付'), findsOneWidget);
    expect(flow.client.requests, hasLength(1));
  });

  testWidgets('新版图解：调整后追问只附带当前数字控件，历史原文保持不变', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: chat);
    flow.store.book = Workbook.initial();
    await flow.start();
    await flow.send('演示角度变化');
    const source = '''
```guga
{@state angle=45}{@state hidden=42}
<stepper bind:value={angle} min={0} max={90}/>
<text>角度 {angle}</text>
```''';
    await flow.reply(0, source);
    await flow.waitForFigure();
    final next = find.byKey(const ValueKey('guga-step-next-angle'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await flow.flush();
    expect(find.text('角度 46'), findsOneWidget);
    await flow.send('刚才这个角度下的投影怎么求？');
    final messages = flow.client.requests.last.body['messages'] as List;
    final previous = messages.lastWhere((m) => m['role'] == 'assistant');
    final lastLine = (previous['content'] as String).split('\n').last;
    expect(jsonDecode(lastLine.substring(lastLine.indexOf('{'))), {
      '图1': {'angle': 46},
    });
    expect(chat.saved!.messages[1]['content'], source);
    await flow.reply(1, '把向量长度乘以 46 度的余弦。');
  });

  testWidgets('图片回归：长按粘贴图片，可预览，确认后只发一张', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
    await flow.start();
    const channel = MethodChannel('guga/images');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'clipboardHasImage':
          return true;
        case 'clipboardImage':
          return 'paste';
        case 'read':
          expect(call.arguments['token'], 'paste');
          return {'bytes': tinyPng, 'width': 1, 'height': 1};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();
    await flow.tap('粘贴图片');
    expect(find.text('1/10'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ComposerAttachments),
        matching: find.byType(Image),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    await flow.flush();
    expect(flow.client.requests, isEmpty);
    await flow.tap('继续');
    final content =
        flow.client.requests.single.body['messages'].last['content'] as List;
    expect(content.where((c) => c['type'] == 'image_url'), hasLength(1));
    await flow.reply(0, '已收到');
    expect(chat.images, hasLength(1));
  });

  for (final count in [2, 1, 0]) {
    testWidgets('图片回归：编辑历史消息时剩余 $count 张，提示、请求与保存的引用一致', (tester) async {
      final chat = _SeedChat(
        (term) => ChatSession(term)
          ..title = '带图消息'
          ..provider = 'https://example.org'
          ..messages = [
            {
              'role': 'user',
              'content': '原问题',
              'hasImages': true,
              'images': [
                for (final id in ['first', 'last']) {'id': id, 'w': 1, 'h': 1},
              ],
            },
            {'role': 'assistant', 'content': '原回复'},
          ],
      );
      if (count == 2) chat.images['first'] = tinyPng;
      if (count >= 1) chat.images['last'] = tinyPng;
      final flow = _ChatFlow(tester, [_Response(200)], chat: chat);
      await flow.start();
      await tester.tap(find.byTooltip('对话列表'));
      await tester.pumpAndSettle();
      await flow.tap('带图消息');
      await tester.tap(find.byTooltip('编辑消息').first);
      await tester.pumpAndSettle();
      if (count > 0) {
        expect(find.textContaining('$count 张图片会随消息一起重发'), findsOneWidget);
      }
      if (count < 2) expect(find.textContaining('不在本机'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        '换个说法',
      );
      await tester.pump();
      await flow.tap('重新发送');
      if (count > 0) {
        expect(flow.client.requests, isEmpty);
        await flow.tap('继续');
      }
      final sent = flow.client.requests.single.body['messages'].last['content'];
      expect('data:image/'.allMatches(jsonEncode(sent)), hasLength(count));
      await flow.reply(0, '改写完成');
      final saved = chat.saved!.messages.first;
      expect(saved['content'], '换个说法');
      expect(
        (saved['images'] as List? ?? []).map((e) => e['id']),
        chat.images.keys,
      );
    });
  }

  testWidgets('图片回归：重开纯图片中断的对话可以恢复原图，保留已有的草稿', (tester) async {
    final chat = _SeedChat(
      (term) => ChatSession(term)
        ..title = '图片中断'
        ..provider = 'https://example.org'
        ..messages = [
          {
            'role': 'user',
            'content': '',
            'hasImages': true,
            'images': [
              {'id': 'kept', 'w': 1, 'h': 1},
            ],
          },
          {'role': 'assistant', 'content': '上次回复已中断', 'failed': true},
        ],
    );
    chat.images['kept'] = tinyPng;
    final flow = _ChatFlow(tester, [], chat: chat);
    await flow.start();
    await tester.tap(find.byTooltip('对话列表'));
    await tester.pumpAndSettle();
    await flow.tap('图片中断');
    await flow.tap('恢复输入');
    expect(find.text('1/10'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '保留草稿');
    await flow.tap('恢复输入');
    expect(find.text('1/10'), findsOneWidget);
    expect(find.text('保留草稿'), findsOneWidget);
    expect(flow.client.requests, isEmpty);
  });

  for (final remaining in [2, 1, 0]) {
    testWidgets('图片回归：输入法图片与贴纸停止后剩余 $remaining 张，后台快照与重发一致', (tester) async {
      final chat = _Chat();
      final flow = _ChatFlow(tester, [
        _Response(200),
        _Response(200),
      ], chat: chat);
      await flow.start();
      const channel = MethodChannel('guga/images');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'read') return null;
        expect(call.arguments['bytes'], tinyPng);
        return {'bytes': tinyPng, 'width': 1, 'height': 1};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final insert = tester
          .widget<TextField>(find.byType(TextField))
          .contentInsertionConfiguration!;
      for (final mime in ['image/png', 'image/webp']) {
        insert.onContentInserted(
          KeyboardInsertedContent(
            mimeType: mime,
            uri: 'content://test/sticker',
            data: tinyPng,
          ),
        );
      }
      await flow.flush();
      expect(find.text('2/10'), findsOneWidget);
      await tester.tap(find.byTooltip('发送'));
      await flow.flush();
      await flow.tap('继续');
      expect(flow.client.requests, hasLength(1));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      final sent = chat.saved!.messages.first['images'];
      expect(sent, hasLength(2));
      expect(chat.saved!.title, '图片');
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.tap(find.byTooltip('停止'));
      await flow.flush();
      await flow.reply(0, '晚到回复');
      for (final ref in sent.take(2 - remaining)) {
        chat.images.remove(ref['id']);
      }
      await flow.tap('重新发送');
      expect(flow.client.requests, hasLength(1));
      if (remaining == 0) {
        expect(find.textContaining('请重新添加图片'), findsOneWidget);
        expect(find.text('发送本轮附件？'), findsNothing);
        return;
      }
      expect(find.textContaining('发送 $remaining 张图片'), findsOneWidget);
      await flow.tap('继续');
      expect(flow.client.requests, hasLength(2));
      for (final (i, request) in flow.client.requests.indexed) {
        final content = request.body['messages'].last['content'] as List;
        expect(
          content.where((c) => c['type'] == 'image_url'),
          hasLength(i == 0 ? 2 : remaining),
        );
      }
      await flow.reply(1, '收到图片');
      expect(
        chat.saved!.messages.first['images'],
        sent.skip(2 - remaining).toList(),
      );
      expect(chat.saved!.messages.last['content'], '收到图片');
      expect(chat.images, hasLength(remaining));
    });
  }

  testWidgets('图片回归：在半屏抽屉横扫四张后原路反选，不收起抽屉或唤起键盘', (tester) async {
    final flow = _ChatFlow(
      tester,
      [],
      chat: _Chat(),
      photos: FakePhotoLibrary(),
    );
    await flow.start();
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 335);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加附件').first);
    await tester.pumpAndSettle();
    await flow.tap('照片');
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('guga-composer-region'));
    expect(tester.getBottomLeft(card).dy, closeTo(940 - 335 - 8, 1));
    final tiles = find.byType(PhotoTile);
    final start = tester.getCenter(tiles.at(3));
    final end = tester.getCenter(tiles.at(6));
    Future<void> sweep(Offset a, Offset b) async {
      final gesture = await tester.startGesture(a);
      for (var i = 1; i <= 12; i++) {
        await gesture.moveTo(Offset.lerp(a, b, i / 12)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await sweep(start, end);
    expect(find.text('4/10'), findsOneWidget);
    await sweep(end, start);
    expect(find.byType(PhotoDrawer), findsOneWidget);
    expect(find.byType(ComposerAttachments), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('相册抽屉选两张、长按调换顺序后发送：请求带两张图，气泡显示缩略图且正文没有文件名', (
    tester,
  ) async {
    final chat = _Chat();
    final photos = FakePhotoLibrary();
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat, photos: photos);
    await flow.start();
    await tester.tap(find.byTooltip('添加附件').first);
    await tester.pumpAndSettle();
    await flow.tap('照片');
    await tester.pumpAndSettle();
    expect(find.byType(PhotoDrawer), findsOneWidget);
    await tester.tap(find.byType(PhotoTile).at(0));
    await tester.pump();
    await tester.tap(find.byType(PhotoTile).at(1));
    await tester.pumpAndSettle();
    await flow.flush();
    List<String?> order() => [
      for (final i in tester
          .widget<ComposerAttachments>(find.byType(ComposerAttachments))
          .items)
        i.photo?.id,
    ];
    expect(order(), ['p0', 'p1']);
    expect(find.text('2/10'), findsOneWidget);
    // 长按第一张拖到第二张后面。
    final first = find.descendant(
      of: find.byType(ComposerAttachments),
      matching: find.byType(Image),
    );
    final gesture = await tester.startGesture(tester.getCenter(first.first));
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(14, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(order(), ['p1', 'p0']);
    await tester.tap(find.byTooltip('发送'));
    await flow.flush();
    expect(find.text('发送本轮附件？'), findsOneWidget);
    await flow.tap('继续');
    expect(find.byType(PhotoDrawer), findsNothing);
    expect(find.byType(ComposerAttachments), findsNothing);
    final content = flow.client.requests.single.body['messages'].last['content'];
    expect(content, isA<List>());
    expect(
      (content as List).where((p) => p['type'] == 'image_url'),
      hasLength(2),
    );
    expect(find.byType(SentImages), findsOneWidget);
    await flow.reply(0, '两张图都看到了。');
    final question = chat.saved!.messages.first;
    expect(question['content'], isEmpty);
    expect(question['images'], hasLength(2));
    expect(chat.images, hasLength(2));
    expect(find.byType(SentImages), findsOneWidget);
    expect(find.textContaining('[IMG_'), findsNothing);
    expect(photos.encoded.map((e) => e.width), everyElement(2048));
  });

  testWidgets('图片还在处理时不能发送，读取失败可点缩略图重试', (tester) async {
    final chat = _Chat();
    final photos = FakePhotoLibrary(failing: {'p0'});
    final flow = _ChatFlow(tester, [_Response(200)], chat: chat, photos: photos);
    await flow.start();
    await tester.tap(find.byTooltip('添加附件').first);
    await tester.pumpAndSettle();
    await flow.tap('照片');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PhotoTile).at(0));
    await tester.pumpAndSettle();
    await flow.flush();
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.byTooltip('发送'));
    await flow.flush();
    expect(flow.client.requests, isEmpty);
    expect(find.textContaining('有图片读取失败'), findsOneWidget);
    photos.failing.clear();
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    await flow.flush();
    expect(find.text('重试'), findsNothing);
    await tester.tap(find.byTooltip('发送'));
    await flow.flush();
    await flow.tap('继续');
    expect(flow.client.requests, hasLength(1));
    await flow.reply(0, '看到了。');
  });

  testWidgets('整轮禁用工具优先于联网命令，数学推导正常且下一轮重新授权', (tester) async {
    final chat = _Chat();
    final flow = _ChatFlow(tester, [
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await flow.send('联网查资料，但这轮不要调用任何工具。直接说明为何负数的平方非负。');
    expect(find.text('搜索一次'), findsNothing);
    expect(flow.client.requests, hasLength(1));
    final sent = flow.client.requests.single.body;
    expect(sent, isNot(contains('tools')));
    expect(sent, isNot(contains('tool_choice')));
    expect(sent['messages'].last['content'], contains('负数的平方'));
    await flow.reply(0, '负数可以写成相反数 −a，两负数相乘得正数，因此 (−a)² = a² > 0。');
    expect(chat.saved!.messages.first['excludeFromReview'], isTrue);
    expect(chat.saved!.messages.last['content'], contains('相反数'));
    expect(chat.saved!.messages.last['tools'], isEmpty);
    await flow.send('查看本周课程安排');
    expect(flow.client.requests, hasLength(2));
    expect(
      jsonEncode(flow.client.requests.last.body['tools']),
      contains('get_schedule'),
    );
    await flow.reply(1, '暂无记录。');
  });
  if (aiBuiltinEnabled) _contextRequestTests();
  if (aiBuiltinEnabled) _editSearchTests();
  if (aiBuiltinEnabled) _conversationScopeTests();
  if (aiBuiltinEnabled) _webEvidenceTests();
  _preferenceFailureTests();
  _providerContextTests();
  _turnLifecycleTests();
  _lifecycleTests();
  _conversationTests();
  _turnPolicyTests();
  if (aiBuiltinEnabled) _combinedReadTests();
  _replyReviewTests();
  _draftSuggestionTests();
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
      // 写入包含文件系统 flush，推进虚拟动画时钟不会等待操作系统完成写盘。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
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
