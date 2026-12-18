part of 'ai_lesson_test.dart';

const _reportQuestion =
    '我这学期 GPA 从 3.1 提到 3.6，各科成绩：高数 72→88、英语 80→85、C++ 65→90、大学物理 70→78。帮我做一个可视化复盘，并给下学期建议。';
const _reportFigure =
    '\x60\x60\x60guga\n<metric label="均分" value={85.25}/>\n\x60\x60\x60';
const _completeReport =
    '## 一、总览\n$_reportFigure\n\n## 二、进步\n$_reportFigure\n\n## 三、目标\n$_reportFigure\n\n## 四、总结\n下一步先检查物理错题。';

const _studyReportTail = '''## 二、三周复习计划
```guga-card
{"type":"study_plan","data":{"title":"三周复习","items":[{"id":"1","date":"2027-01-05","start":"09:00","end":"10:00","subject":"高数","task":"限时做题"}]}}
```

## 三、四门课怎么练
| 科目 | 练习 |
|---|---|
| 高数 | 限时做题 |

## 四、来不及时怎么调
优先做错题。

## 五、今天先做什么
给两道错题标出出错步骤。''';

_Response _reportResponse(String body) {
  final response = _Response(200)..delta(body);
  unawaited(response.finish());
  return response;
}

Future<Completion> _reportRun(
  _Client client,
  AgentRun run, {
  String question = _reportQuestion,
  void Function(Completion)? update,
  int? maxTokens,
  int budget = 32000,
}) => runAgent(
  client,
  AiProfiles([
    {..._profile, 'model': 'gpt-6.2-sol'},
  ]).endpoint!,
  LocalTerm.create('学期'),
  [
    {'role': 'user', 'content': question},
  ],
  budget: budget,
  run: run,
  update: update ?? (_) {},
  onTool: (_) {},
  maxTokens: maxTokens,
);

void _reportTests() {
  test('R4 同一任务从补充请求的断点恢复也不重领续写额度', () async {
    final run = AgentRun('before')..start();
    addTearDown(run.finish);
    late Data snapshot;
    run.checkpoint = ({required bool unsafe}) async {
      snapshot = run.budget.snapshot;
    };
    final client = _Client([_reportResponse('第一节'), _reportResponse('第二节')]);
    await _reportRun(client, run);
    expect(snapshot['modelRequests'], 2);
    expect(snapshot['reportSupplements'], 1);
    final restored = AgentRun(
      'restored',
      budget: AgentBudget.restore(snapshot, run.budget.policy),
    )..start();
    addTearDown(restored.finish);
    final again = _Client([_reportResponse('恢复后'), _reportResponse('重复补充')]);
    final result = await _reportRun(again, restored);
    expect(result.text, '恢复后');
    expect(again.requests, hasLength(1));
    expect(restored.metrics['reportSupplements'], 1);
  });

  test('R4 补充不执行工具，也不能输出课表变更或记忆协议', () async {
    final tool = _Response(200)
      ..chunk(
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"extra","function":{"name":"calculate","arguments":"{}"}}]}}]}\n\n',
      );
    unawaited(tool.finish());
    for (final r in [
      tool,
      _reportResponse('{"courses":[]}'),
      _reportResponse('{"tool":"update_memory"}'),
      _reportResponse('{"memory":{"value":"不能写入"}}'),
    ]) {
      final run = AgentRun('extra')..start();
      addTearDown(run.finish);
      final client = _Client([_reportResponse('保留原文'), r]);
      final result = await _reportRun(client, run);
      expect(result.text, '保留原文');
      expect(client.requests, hasLength(2));
      expect(run.state.tools, isEmpty);
      expect(run.metrics['toolAttempts'], isNull);
    }
  });
  if (aiBuiltinEnabled) _reportChatTests();
  test('R4 简答、纯文字、寒暄、事实和明确拒绝长答既不续写也不注入', () async {
    for (final q in [
      '一句话复盘期末成绩',
      '粗略评估一下，别写太长',
      '不要用工具，纯文字对比 HTTP 和 HTTPS',
      '你好',
      '对比一下 9 和 10 哪个大',
    ]) {
      final run = AgentRun('short')..start();
      addTearDown(run.finish);
      final client = _Client([_ok()]);
      final result = await _reportRun(client, run, question: q);
      expect(result.text, '好的');
      expect(
        client.requests.single.body['messages'].first['content'],
        isNot(contains(ReportWriting.prompt)),
        reason: q,
      );
    }
  });

  _Response measured(
    String text,
    int input,
    int output, {
    String reason = 'stop',
  }) {
    final r = _Response(200)..delta(text);
    final event = {
      'choices': [
        {'finish_reason': reason},
      ],
      'usage': {
        'prompt_tokens': input,
        'completion_tokens': output,
        'total_tokens': input + output,
      },
    };
    r.chunk('data: ${jsonEncode(event)}\n\n');
    unawaited(r.finish());
    return r;
  }

  test('R4 补充与首次生成共用输出和费用余额，界面上下文采用最后请求用量', () async {
    final run = AgentRun(
      'meters',
      budget: AgentBudget(
        policy: const TaskLimits(
          output: 9000,
          inputPrice: 1,
          outputPrice: 2,
          cost: 0.1,
        ),
      ),
    )..start();
    addTearDown(run.finish);
    final client = _Client([
      measured('首稿', 5000, 1200),
      measured('补充', 6500, 800),
    ]);
    final answer = await _reportRun(client, run);
    expect(client.requests.map((r) => r.body['max_tokens']), [8192, 7800]);
    expect(run.metrics['reportedTokens'], 13500);
    expect(run.metrics['estimatedMicros'], 15500);
    expect(answer.usage, 7300);
    expect(answer.text, '首稿\n\n补充');
  });

  test('R4 次数、输入、费用、输出额度耗尽或服务端停止时不续写', () async {
    for (final (policy, reply) in [
      (const TaskLimits(input: 32000), measured('初稿', 32000, 300)),
      (const TaskLimits(output: 6000), _reportResponse('初稿')),
      (
        const TaskLimits(cost: 0.03, inputPrice: 1, outputPrice: 1),
        measured('初稿', 29900, 100),
      ),
      (const TaskLimits(), measured('初稿', 5000, 8192)),
      (const TaskLimits(), measured('初稿', 5000, 200, reason: 'content_filter')),
    ]) {
      final run = AgentRun('cap', budget: AgentBudget(policy: policy))..start();
      addTearDown(run.finish);
      final client = _Client([reply]);
      expect((await _reportRun(client, run)).text, '初稿');
      expect(client.requests, hasLength(1));
      expect(run.metrics['modelRequests'], 1);
      expect(run.metrics['reportSupplements'], isNull);
    }
    final budget = AgentBudget();
    for (var i = 1; i < AgentBudget.maxModels; i++) {
      budget.model();
    }
    final run = AgentRun('count', budget: budget)..start();
    addTearDown(run.finish);
    final client = _Client([_ok()]);
    expect((await _reportRun(client, run)).text, '好的');
    expect(client.requests, hasLength(1));
  });

  test('R4 输出截断和首轮异常不能发起补充', () async {
    for (final responses in [
      [measured('截断', 6000, 300, reason: 'length')],
      _gatewayFailures(503, 'busy'),
    ]) {
      final run = AgentRun('failed')..start();
      addTearDown(run.finish);
      final client = _Client(responses);
      await expectLater(
        _reportRun(client, run),
        throwsA(isA<AiEndpointException>()),
      );
      expect(client.requests, hasLength(responses.length));
      expect(run.budget.reportSupplemented, isFalse);
      for (final request in client.requests) {
        expect(request.body, client.requests.first.body);
      }
    }
  });

  test('R4 补充接口拒绝参数时保留首稿，不重试', () async {
    final run = AgentRun('rejection')..start();
    addTearDown(run.finish);
    final client = _Client([_reportResponse('首稿'), _rejected('max_tokens')]);
    final result = await _reportRun(client, run);
    expect(result.text, '首稿');
    expect(client.requests, hasLength(2));
    expect(run.metrics['modelRequests'], 2);
    expect(run.metrics['compatibilityRetries'], isNull);
    expect(run.state.activities, contains('报告未补充，保留首稿'));
  });
  test('R4b 学习计划 guga-card 与一张图同在时不再补写', () async {
    const draft = '''## 一、时间安排
```guga
<metric label="每周复习" value={10} unit="小时"/>
```

$_studyReportTail''';
    final run = AgentRun('cards')..start();
    addTearDown(run.finish);
    final client = _Client([_reportResponse(draft), _reportResponse('多余的补写')]);
    final result = await _reportRun(client, run, question: '帮我做一份期末三周学习规划');
    expect(
      client.requests.first.body['messages'].first['content'],
      contains(ReportWriting.prompt),
    );
    expect(client.requests, hasLength(1), reason: '五节中学习计划卡应计入第二张图，不应在收尾后发起补写');
    expect(result.text, draft);
    expect(run.metrics['reportSupplements'], isNull);
  });

  test('R4b 课表卡兼容旧拼写，空卡、半截卡、示例和 Markdown 表格不计图', () {
    const base = '## 一、课时\n$_reportFigure\n## 二、课程\n## 三、任务\n## 四、安排\n';
    const data = '{"type":"schedule","data":{"date":"2027-01-05"}}';
    const card = '~~~guga-card\n$data\n~~~';
    for (final language in ['guga-card', 'guga_card']) {
      expect(ReportWriting.supplement('$base~~~$language\n$data\n~~~'), isNull);
    }
    for (final ignored in [
      '~~~guga-card\n \t\n~~~',
      '~~~guga-card\n$data',
      '~~~~markdown\n$card\n~~~~',
      '~~~json\n$data\n~~~',
      '| 科目 | 练习 |\n|---|---|\n| 英语 | 精读 |',
    ]) {
      expect(
        ReportWriting.supplement('$base$ignored'),
        isNotNull,
        reason: ignored,
      );
    }
  });

  test('R4b 只依据末节标题识别收尾，不把正文、列举或示例当成末节', () {
    for (final draft in [
      '## 一、诊断\n## 二、总结\n1. 先做题\n2. 再检查',
      '一、总览\n二、下一步',
      '## 1. 总览\n## 2. **行动起点**',
      '## 一、总览\n## 今天先做什么？\n整理错题。',
      '## 一、总览\n## 本周先做一件事\n$_reportFigure',
    ]) {
      expect(ReportWriting.supplement(draft), contains('已收尾'), reason: draft);
    }
    for (final draft in [
      '## 一、总结\n## 二、时间分配\n下一步要看负荷。',
      '## 一、总览\n~~~markdown\n## 二、下一步\n~~~',
      '## 一、总览\n## 二、安排\n1. 总结错因',
      '## 一、总结\n## 科目对比',
    ]) {
      final prompt = ReportWriting.supplement(draft);
      expect(prompt, isNotNull, reason: draft);
      expect(prompt, isNot(contains('已收尾')), reason: draft);
    }
    expect(ReportWriting.supplement('## 一、总览\n## 总结'), contains('1 个编号小节'));
  });

  test('R4b 不足四节或不足两图才补，代码示例和节内列表不充数', () async {
    const charts = '$_reportFigure\n\n$_reportFigure\n\n$_reportFigure';
    const headings = '## 一、总览\n## 2. 诊断\n## （三）目标\n## 第四节 行动';
    const code =
        '\x60\x60\x60\x60markdown\n## 一、示例\n## 二、示例\n## 三、示例\n$_reportFigure\n\x60\x60\x60\x60';
    for (final (draft, expected) in [
      ('$headings\n$charts', 1),
      ('## 1 总览\n## 2 诊断\n## 3 目标\n## 4 行动\n$charts', 1),
      ('一、总览\n二、诊断\n三、目标\n四、行动\n$charts', 1),
      ('## 一、总览\n## 二、变化\n## 三、行动\n$charts', 2),
      ('$headings\n$_reportFigure\n\n$_reportFigure', 1),
      ('$headings\n$_reportFigure\n\n$_reportFigure\n$code', 1),
      ('$headings\n$_reportFigure\n$code', 2),
      ('$headings\n$_reportFigure', 2),
      (headings, 2),
      ('$headings\n## 五、总结\n$_reportFigure', 2),
      ('## 一、总览\n$code\n$charts', 2),
      ('## 一、总览\n1. 周一\n2. 周二\n3. 周三\n$charts', 2),
      ('只给了结论。', 2),
    ]) {
      final run = AgentRun('report')..start();
      addTearDown(run.finish);
      final client = _Client([
        _reportResponse(draft),
        _reportResponse('仍只写了一句。'),
      ]);
      final result = await _reportRun(client, run);
      expect(client.requests, hasLength(expected), reason: draft);
      expect(result.text, expected == 1 ? draft : '$draft\n\n仍只写了一句。');
    }
  });

  test('R4 判定按写作请求识别，不把简单事实或拒绝展开变成长报告', () {
    const yes = [
      _reportQuestion,
      '请做一份期末成绩复盘',
      '梳理一下人工智能发展的几个关键阶段，每个阶段的代表成果和局限，用可视化方式呈现。',
      '对比 HTTP/1.1、HTTP/2 和 HTTP/3，做一份可视化总结：关键差异、演进过程和各自适用场景。',
      '分析一下我的学习情况并提出建议',
      '分析下我这学期的各科成绩',
      '帮我做个总结',
      '把这次实习经历做一个总结',
      '做一份下学期学习规划',
      '请评估我的备考计划',
      '评估一下两个方案的优缺点',
      '比较两种方案的优缺点',
      '我喜欢数据，帮我梳理人工智能的发展阶段。',
      '人工智能的发展历程',
      '各发展阶段有什么特点',
      '做一份研究报告',
      'Write a comparison of two methods.',
    ];
    const no = [
      '我喜欢用表格对比',
      '请记住我习惯做个总结。',
      '皮亚杰的认知发展阶段有哪些？',
      '人工智能的发展阶段有几个',
      '早上好',
      '你好，感谢你的报告',
      '谢谢，复盘很有用',
      '明天见',
      '一句话对比两个版本',
      '简要评估这个项目',
      '不要图，分析一下我的成绩',
      '只用文字做个总结',
      '纯文字总结报告',
      '复盘一下，不用长篇大论',
      '别写太长，给我学习规划',
      '请复盘，不要长答',
      '报告控制在100字内',
      '简单对比一下甲乙两组',
      'No charts, write a report.',
      '对比一下 a 和 b 哪个大',
      '对比 9.9 和 9.11 谁更大？',
      '比较 12 和 14 的大小',
      '请对比 3 和 5',
      '评估是什么意思？',
      '什么是风险评估',
      '学习规划怎么拼音',
      '请问实验报告什么时候交？',
      '我的报告在哪里',
      '报告有多少页',
      '报告天气',
      '今天星期几',
      '分析一下我的名字有几个字',
      '评估一下这题对不对',
      '不要做报告，告诉我结果',
      '不画图，给我复盘',
      '只需要文字对比这三门课程',
      '我不想看图，给出评估',
      '做个总结，不要展开太多',
      '报告别写那么多',
      '分析一下我的总分是多少？',
      '针对比赛查报名时间',
      '请核对比赛通知',
      '请不要长篇回答，梳理这件事',
      '我比较喜欢第二种方案',
      'Write a report without images',
      '成绩单报告是哪天出的',
      '对比度是什么意思',
      'What is a report?',
      '请翻译这份报告',
      '给我写一个生成报告的程序',
    ];
    final missed = [
      for (final q in yes)
        if (!ReportWriting.requested(q)) q,
    ];
    final extra = [
      for (final q in no)
        if (ReportWriting.requested(q)) q,
    ];
    expect([missed, extra], [isEmpty, isEmpty], reason: '漏判 $missed，误判 $extra');
  });
  test('R4 报告写法单独计长', () {
    debugPrint('报告写法 ${ReportWriting.prompt.runes.length} 字符');
    expect(ReportWriting.prompt.runes.length, lessThanOrEqualTo(600));
    for (final step in ['5–7', '2–4', '逐项', '频次', '假设', '总结']) {
      expect(ReportWriting.prompt, contains(step));
    }
  });
  test('R4 报告写法仅注入本次 L3，普通请求保持相同前缀', () async {
    for (final q in ['不要用工具，$_reportQuestion', '你好', '一句话复盘成绩', '只用文字写评估报告']) {
      final client = _Client([_reportResponse(_completeReport)]);
      final run = AgentRun('report')..start();
      addTearDown(run.finish);
      await _reportRun(client, run, question: q);
      final messages = client.requests.single.body['messages'] as List;
      final system = messages.first['content'] as String;
      expect(system, startsWith('$gugaHandbook\n$gugaAnswerStrategy\n'));
      expect(messages.last['content'], q);
      final layer = system.split(gugaAnswerStrategy).last;
      if (q.contains(_reportQuestion)) {
        expect(layer, contains('报告写法'), reason: '正式请求的 L3 应附带报告写法');
        expect(layer, contains(ReportWriting.prompt));
        expect(client.requests.single.body['max_tokens'], 8192);
      } else {
        expect(layer, isNot(contains('报告写法')), reason: q);
      }
    }
  });
}

void _reportChatTests() {
  testWidgets('R4b 五节一张计划卡已收尾，补写承接行动并保持工具位置', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final chat = _Chat();
    final flow = _ChatFlow(t, [
      _Response(200),
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start(model: 'gpt-6.2-sol');
    await flow.send('帮我做一份期末三周学习规划，每天能复习两小时。');
    const intro = '## 一、时间安排\n先算每周能用的复习时间。';
    const draft = '每天两小时，每周共 14 小时。\n\n$_studyReportTail';
    const before = '$intro\n\n$draft';
    flow.client.responses.first.delta(intro);
    await flow.query(0, 'calculate', {
      'expr': {
        'op': 'mul',
        'args': [2, 7],
      },
    });
    await flow.reply(1, draft);
    expect(flow.client.requests, hasLength(3));
    final request = flow.client.requests.last.body['messages'] as List;
    final prompt = request.last['content'] as String;
    expect(prompt, contains('5 个编号小节'));
    expect(prompt, contains('1 个图解'));
    expect(prompt, contains('已收尾'));
    expect(prompt, contains('新分析小节'));
    expect(prompt, contains('新的简短收尾'));
    void checkStream(String body) {
      final answer = t
          .widgetList<Answer>(find.byType(Answer))
          .singleWhere((a) => a.streaming);
      expect(answer.text, body);
      expect(answer.toolSteps.single['at'], intro.length);
    }

    checkStream(before);
    const analysis = '## 六、怎么用错因安排下一轮练习\n标完这两道题的错因，明天先闭卷重做。';
    const ending = '\n\n两题都能独立做对再换题，否则回看出错的那一步。';
    final response = flow.client.responses.last..delta(analysis);
    await flow.flush();
    checkStream('$before\n\n$analysis');
    response.delta(ending);
    await flow.flush();
    checkStream('$before\n\n$analysis$ending');
    unawaited(response.finish());
    await flow.flush(8);
    await t.pumpAndSettle();
    final saved = chat.saved!.messages.last;
    expect(saved['content'], '$before\n\n$analysis$ending');
    expect(saved['toolSteps'].single['at'], intro.length);
    expect(saved['runMetrics']['reportSupplements'], 1);
    expect(flow.client.requests, hasLength(3));
    expect(t.takeException(), isNull);
  });

  testWidgets('R4 工具失败后允许答复，不再发起补充', (t) async {
    final chat = _Chat();
    final flow = _ChatFlow(t, [_Response(200), _Response(200)], chat: chat);
    await flow.start();
    await flow.send(_reportQuestion);
    flow.requestTool(0, 'calculate', {
      'expr': {'op': 'unknown'},
    });
    await flow.flush(8);
    expect(
      flow.client.requests.last.body['messages'].last['content'],
      contains('"error"'),
    );
    await flow.reply(1, '本轮计算未完成。');
    await t.pumpAndSettle();
    expect(chat.saved!.messages.last['content'], '本轮计算未完成。');
    expect(flow.client.requests, hasLength(2));
    expect(t.takeException(), isNull);
  });
  testWidgets('R4 工具前后的章节与图解共同达标，不再请求补充', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final chat = _Chat();
    final flow = _ChatFlow(t, [_Response(200), _Response(200)], chat: chat);
    await flow.start();
    await flow.send(_reportQuestion);
    const before = '## 一、总览\n$_reportFigure\n\n## 二、诊断\n$_reportFigure';
    const after = '## 三、目标\n$_reportFigure\n\n## 四、总结\n补强物理。';
    flow.client.responses[0].delta(before);
    await flow.query(0, 'calculate', {
      'expr': {
        'op': 'add',
        'args': [88, 85],
      },
    });
    await flow.reply(1, after);
    await flow.waitForFigure();
    expect(chat.saved!.messages.last['content'], '$before\n\n$after');
    expect(flow.client.requests, hasLength(2));
    expect(t.takeException(), isNull);
  });
  for (final during in [false, true]) {
    testWidgets('R4 停止${during ? "续写" : "首稿"}后保留已读正文，迟到回包不再发起请求', (t) async {
      final flow = _ChatFlow(t, [
        _Response(200),
        _Response(200),
      ], chat: _Chat());
      await flow.start();
      await flow.send(_reportQuestion);
      const first = '## 一、总览\n四科都进步。';
      const more = '## 二、行动\n物理每周做两次练习。';
      if (during) {
        await flow.reply(0, first);
        expect(flow.client.requests, hasLength(2));
      }
      final pending = flow.client.responses[during ? 1 : 0]
        ..delta(during ? more : first);
      await flow.flush();
      await t.tap(find.byTooltip('停止'));
      await flow.flush();
      pending.delta('迟来的内容');
      unawaited(pending.finish());
      await flow.flush();
      expect(find.text('已停止'), findsOneWidget);
      expect(
        t.widget<Answer>(find.byType(Answer)).text,
        during ? '$first\n\n$more' : first,
      );
      expect(flow.client.requests, hasLength(during ? 2 : 1));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('R4 续写图解和首稿共同交付，修复只发错误图块', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final chat = _Chat();
    final flow = _ChatFlow(t, [
      _Response(200),
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start();
    await flow.send(_reportQuestion);
    const first = '## 一、均分\n$_reportFigure';
    const head = '## 二、每周练习';
    const state = '{@state n=3}{@const rate=7}';
    const fence = '\x60\x60\x60';
    const bad = '${fence}guga\n$state\n$fence';
    const fixed =
        '${fence}guga\n$state<slider label="次数" min={1} max={8} bind:value={n}/><text>总计 {n*rate}</text>\n$fence';
    await flow.reply(0, first);
    expect(flow.client.requests, hasLength(2));
    await flow.reply(1, '$head\n$bad');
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
    final prompt = flow.client.requests.last.body['messages'].single['content'];
    expect(prompt, contains(state));
    expect(prompt, isNot(contains('85.25')));
    await flow.reply(2, fixed);
    await flow.waitForFigure();
    final saved = chat.saved!.messages.last;
    expect(saved['content'], '$first\n\n$head\n$fixed');
    expect(saved['runMetrics']['repairSucceeded'], 1);
    expect(saved['runMetrics']['modelRequests'], 3);
    expect(saved['runMetrics']['reportSupplements'], 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('R4 正式入口续写只能追加，流式、交付、位置和预算共用一轮', (t) async {
    final chat = _Chat();
    final flow = _ChatFlow(t, [
      _Response(200),
      _Response(200),
      _Response(200),
    ], chat: chat);
    await flow.start(model: 'gpt-6.2-sol');
    await flow.send(_reportQuestion);
    const preface = '先核对四科的总分。';
    const first = '## 一、核心变化\n四科均分达到 85.25。';
    const more = '## 二、逐项诊断\n大学物理需要优先练习。';
    flow.client.responses.first.delta(preface);
    await flow.query(0, 'calculate', {
      'expr': {
        'op': 'add',
        'args': [88, 85],
      },
    });
    await flow.reply(1, first);
    expect(flow.client.requests, hasLength(3), reason: '报告只有一节，应该追加一次补充请求');
    final request = flow.client.requests.last.body;
    expect(request, isNot(contains('tools')));
    final messages = request['messages'] as List;
    expect(messages[messages.length - 2], {
      'role': 'assistant',
      'content': first,
    });
    expect(messages.last['role'], 'user');
    expect(messages.last['content'], contains('接着'));
    expect(messages.last['content'], contains('不重复'));
    expect(messages.first['content'], contains(ReportWriting.prompt));
    final response = flow.client.responses.last;
    response.delta(more);
    await flow.flush();
    final progress = t
        .widgetList<Answer>(find.byType(Answer))
        .singleWhere((a) => a.streaming);
    expect(
      progress.text,
      '$preface\n\n$first\n\n$more',
      reason: '流式补充必须追加在首轮正文后',
    );
    expect(progress.toolSteps.single['at'], preface.length);
    unawaited(response.finish());
    await flow.flush(8);
    await t.pumpAndSettle();
    expect(flow.client.requests, hasLength(3));
    final saved = chat.saved!.messages;
    expect(saved, hasLength(2));
    expect(saved.last['content'], '$preface\n\n$first\n\n$more');
    expect(saved.last['toolSteps'].single['at'], preface.length);
    expect(saved.last['runMetrics']['modelRequests'], 3);
    expect(saved.last['runMetrics']['reportSupplements'], 1);
    expect(jsonEncode(saved), isNot(contains(messages.last['content'])));
    expect(t.takeException(), isNull);
  });
}

/// 画廊也走正式聊天和交付路径，截图仅取实际保存的那条助手消息。
Future<String> simulateGradeReport(
  WidgetTester t,
  String first,
  String more,
) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final chat = _Chat();
  final flow = _ChatFlow(t, [_Response(200), _Response(200)], chat: chat);
  await flow.start(model: 'gpt-6.2-sol');
  await flow.send(_reportQuestion);
  await flow.reply(0, first);
  expect(flow.client.requests, hasLength(2));
  await flow.reply(1, more);
  await flow.waitForFigure();
  final saved = chat.saved!.messages.last;
  expect(saved['runMetrics']['reportSupplements'], 1);
  expect(saved['runMetrics']['repairRequests'], 0);
  expect(saved['content'], '$first\n\n$more');
  expect(t.takeException(), isNull);
  return saved['content'] as String;
}
