import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _Local extends HttpOverrides {}

const bad = '```guga\n<box>\n<unknown/>\n</box>\n```';
const good = '```guga\n<box>已修正</box>\n```';
const sample =
    '```guga\n{@state x=1}<slider min={0} max={4} bind:value={x}/><metric value={2/x}/>\n```';
const corrected =
    '```guga\n{@state x=1}<slider min={1} max={4} bind:value={x}/><metric value={2/x}/>\n```';

typedef _Result = ({String body, String log, List<Map> requests, int count});

Future<_Result> _finish(
  String body, {
  String response = good,
  int limit = 64000,
  bool exhaust = false,
  bool private = false,
  bool v2 = true,
  int status = 200,
  String? Function(String)? check,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final client = HttpOverrides.runWithHttpOverrides(HttpClient.new, _Local());
  final endpoint = (
    url: 'http://127.0.0.1:${server.port}',
    key: 'local',
    model: 'local',
    effort: 'high',
  );
  final requests = <Map>[];
  server.listen((request) async {
    requests.add(jsonDecode(await utf8.decoder.bind(request).join()));
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    final json = jsonEncode({
      'choices': [
        {
          'delta': {'content': response},
        },
      ],
    });
    request.response.write(
      status == 200
          ? 'data: $json\n\ndata: [DONE]\n\n'
          : 'unsupported parameter reasoning_effort',
    );
    await request.response.close();
  });
  final run = AgentRun('local')..start();
  if (exhaust) {
    for (var i = 0; i < AgentBudget.maxModels; i++) {
      run.budget.model();
    }
  }
  final reply = AgentReply(run: run, active: () => true, publish: (_) {})
    ..renderCheck = check
    ..configure(question: '你好', explaining: false, basic: true, v2: v2);
  try {
    final completion = Completion()..text = body;
    reply.update(completion);
    expect(requests, isEmpty);
    final result = await reply.finalize(
      completion,
      question: '你好',
      privateInput: private,
      mode: GugaUiMode.auto,
      budget: limit,
      repair: (prompt) => repairUiCompletion(
        client,
        endpoint,
        prompt,
        () => true,
        budget: run.budget,
        singleRequest: v2,
        maxTokens: repairOutputLimit(prompt, limit),
      ),
    );
    expect(run.state.body, result);
    return (
      body: result,
      log: run.view.activities.join('\n'),
      requests: requests,
      count: run.metrics['modelRequests']!,
    );
  } finally {
    reply.close();
    run.finish();
    client.close(force: true);
    await server.close(force: true);
  }
}

void main() {
  testWidgets('布局首因和语法共用一次修复，候选重新渲染，TeX 源码保持原样', (t) async {
    final probe = GugaRenderProbe(
      view: t.view,
      width: 368,
      media: MediaQueryData.fromView(t.view),
      theme: ThemeData(),
    );
    const broken = '```guga\n<box height={1}><box height={45}/></box>\n```';
    const formula = r'<math block value="\frac{dx}{dt}=\varphi"/>';
    const fixed = '```guga\n$formula\n```';
    final result = (await t.runAsync(
      () =>
          _finish('前文\n$broken\n$bad\n尾段', response: fixed, check: probe.check),
    ))!;
    expect(result.count, 1);
    expect(result.body, '前文\n$fixed\n$bad\n尾段');
    final prompt =
        result.requests.single['messages'].single['content'] as String;
    expect(prompt, contains('RenderFlex overflowed'));
    expect(prompt, isNot(contains('unknown')));
    expect(prompt, isNot(contains('.dart')));
    expect(result.log, contains('布局或绘制失败'));
    expect(result.log, contains('修复成功'));
    expect(
      GugaParser().parse(fixed).evaluate().nodes.single.props['value'],
      r'\frac{dx}{dt}=\varphi',
    );
    final invalid = (await t.runAsync(
      () => _finish(bad, response: broken, check: probe.check),
    ))!;
    expect(invalid.body, bad);
    expect(invalid.requests, hasLength(1));
    expect(invalid.log, contains('布局或绘制失败'));
    final limited = (await t.runAsync(
      () => _finish(broken, exhaust: true, check: probe.check),
    ))!;
    expect(limited.requests, isEmpty);
    expect(limited.log, contains('预算不足'));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  test('解析修复只替换一段，保留相邻图、代码块和正文，请求不带工具或历史', () async {
    const prefix = '前文\n```guga\n<text>邻图</text>\n```\n中间\n';
    const suffix = '\n后文\n```dart\nx\n```';
    final r = await _finish('$prefix$bad$suffix');
    expect(r.body, '$prefix$good$suffix');
    expect(r.count, 1);
    expect(r.log, contains('图解 2 · 修复成功'));
    final request = r.requests.single;
    expect(request['model'], 'local');
    expect(request.containsKey('tools'), isFalse);
    final msg = (request['messages'] as List).single;
    expect(msg['role'], 'user');
    final prompt = msg['content'] as String;
    expect(prompt, contains(bad));
    expect(prompt, contains(gugaSyntax));
    expect(prompt, contains('第 2 行第'));
    expect(prompt, contains('unknown'));
    for (final other in ['前文', '邻图', '后文', '你好', '## 结构示例', '## 已注册组件']) {
      expect(prompt, isNot(contains(other)));
    }
  });

  testWidgets('修复仍失败时保留原始源码与正文，展开后能复制', (t) async {
    final result = await t.runAsync(
      () => _finish('前文\n$bad\n后文', response: bad),
    );
    expect(result!.requests, hasLength(1));
    expect(result.log, contains('修复失败'));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Answer(result.body, uiLanguage: UiLanguage.v2)),
      ),
    );
    expect(find.text('图解暂时无法显示'), findsOneWidget);
    expect(find.text('前文', findRichText: true), findsWidgets);
    expect(find.text('后文', findRichText: true), findsWidgets);
    expect(find.textContaining('第 2 行第'), findsNothing);
    expect(find.text('复制源码'), findsNothing);
    await t.tap(find.text('图解暂时无法显示'));
    await t.pumpAndSettle();
    expect(find.textContaining('第 2 行第'), findsOneWidget);
    String? copied;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await t.tap(find.text('复制源码'));
    await t.pump();
    expect(copied, '<box>\n<unknown/>\n</box>\n');
  });

  test('抽样发现除零并复查修复结果，失败则保留初始图', () async {
    final r = await _finish(sample, response: corrected);
    expect(r.requests, hasLength(1));
    expect(r.body, corrected);
    expect(r.log, contains('除数为零'));
    expect(r.log, contains('抽样 3 次通过'));
    final failed = await _finish(sample, response: sample);
    expect(failed.body, sample);
    expect(failed.log, contains('修复失败'));
    expect(failed.count, 1);
  });
  test('首次求值异常与抽样异常共用一次修复，优先修复无法显示的图', () async {
    const broken = '```guga\n<text>{null.x}</text>\n```';
    final r = await _finish('$sample\n$broken\n$bad');
    expect(r.requests, hasLength(1));
    expect(r.body, '$sample\n$good\n$bad');
    expect(r.log, contains('首次求值失败'));
    expect(r.log, contains('其余图解保留原文'));
  });
  test('拒绝围栏之外的文字、多个围栏和空围栏，不重试 HTTP 错误', () async {
    for (final text in ['说明\n$good', '$good\n$good', '```guga\n\n```']) {
      final r = await _finish(bad, response: text);
      expect(r.body, bad);
      expect(r.requests, hasLength(1));
    }
    final r = await _finish(bad, status: 400);
    expect(r.requests, hasLength(1));
    expect(r.body, bad);
  });
  test('上下文、模型请求数预算不足及隐私边界都不发送请求', () async {
    for (final r in [
      await _finish(bad, limit: 100),
      await _finish(bad, exhaust: true),
      await _finish(bad, private: true),
    ]) {
      expect(r.requests, isEmpty);
      expect(r.log, contains('未发起修复'));
      expect(r.body, bad);
    }
  });
  test('未知属性不单独发起修复，已有错误时只附上目标图的属性名', () async {
    const source =
        '<svg><text svgText="样式" x={10}>x < 3</text><rect paint="red"/></svg>';
    const clean = '```guga\n$source\n```';
    final quiet = await _finish(clean);
    expect(quiet.requests, isEmpty);
    expect(quiet.body, clean);

    for (final bad in [true, false]) {
      final result = await _finish(
        '```guga\n<box ignoredElsewhere/>\n```\n```guga\n$source${bad ? '<unknown/>' : ''}\n```',
        check: (s) =>
            s.contains('svgText') ? 'RenderBox was not laid out' : null,
      );
      final prompt =
          result.requests.single['messages'].single['content'] as String;
      expect(prompt, contains('忽略的未知属性：<text> svgText、<rect> paint\n'));
      expect(prompt, isNot(contains('ignoredElsewhere')));
      expect(result.log, contains('修复成功'));
    }
  });

  test('控件没有驱动输出时只记录警告', () async {
    const body = '```guga\n{@state x=1}<slider bind:value={x}/>\n```';
    final r = await _finish(body);
    expect(r.requests, isEmpty);
    expect(r.log, contains('未驱动可见输出'));
    expect(r.body, body);
  });
  test('无围栏语法修复只替换原位配对块，代码和正文不进入请求', () async {
    const raw = '<card><text>{1+}</text></card>';
    const prefix = '前文\n~~~md\n<box><unknown/></box>\n~~~\n';
    const suffix = '\n后文\n<box>不变</box>';
    final r = await _finish('$prefix$raw$suffix');
    expect(r.body, '$prefix<box>已修正</box>$suffix');
    final prompt = r.requests.single['messages'].single['content'];
    expect(prompt, contains(raw));
    expect(prompt, isNot(contains('前文')));
    expect(prompt, isNot(contains('unknown')));
    expect(prompt, isNot(contains('不变')));
    final failed = await _finish(raw, response: bad);
    expect(failed.body, raw);
    expect(failed.log, contains('修复失败'));
  });

  test('无围栏触发抽样修复，静态状态只记录，未配对不外发', () async {
    const badRaw =
        '<card>{@state x=1}<slider min={0} max={4} bind:value={x}/><metric value={2/x}/></card>';
    final goodRaw = badRaw.replaceFirst('min={0}', 'min={1}');
    final r = await _finish(
      '头\n$badRaw\n尾',
      response: '```guga\n$goodRaw\n```',
    );
    expect(r.body, '头\n$goodRaw\n尾');
    expect(r.log, contains('除数为零'));
    expect(r.log, contains('修复成功'));
    final quiet = await _finish(
      '<card>{@state t=0}<text>{t}</text></card>\n<card>\n后文',
    );
    expect(quiet.requests, isEmpty);
    expect(quiet.log, contains('静态状态'));
  });

  test('未闭合围栏不把后文当源码外发', () async {
    const body = '前文\n```guga\n<box>\n尾部文本';
    final r = await _finish(body);
    expect(r.body, body);
    expect(r.requests, isEmpty);
    expect(r.log, contains('围栏未闭合'));
  });
  test('legacy 不进入 v2 校验和修复', () async {
    final r = await _finish(bad, v2: false);
    expect(r.requests, isEmpty);
    expect(r.body, bad);
    expect(r.log, isNot(contains('抽样')));
  });

  test('不同控件从原快照独立抽样，按钮连续点击，遍历每个选项', () {
    final r = inspectGuga('''
{@state x=1}{@state b=false}{@state s="A"}{@state k=0}
<slider min={0} max={4} bind:value={x}/>
<stepper min={1} max={3} bind:value={x}/>
<checkbox bind:value={b}/>
<select bind:value={s} options={["A","B","C"]}/>
<segmented bind:value={s} options={[{label:"一",value:"A"},{label:"二",value:"B"}]}/>
<button disabled={k===2} onClick={()=>k=k+1}>切换</button>
<text>{s} {x} {k} {b} {b && x!==1 ? null.x : 0}</text>''');
    expect(r.error, isNull);
    expect(r.warnings, isEmpty);
    expect(r.samples, 3 + 3 + 2 + 3 + 2 + 2);
  });
  test('抽样遇到错误后仍检查同图其他控件', () {
    final r = inspectGuga(
      '{@state x=1}{@state b=false}<slider bind:value={x}/><checkbox bind:value={b}/><text>{1/x} {b}</text>',
    );
    expect(r.samples, 5);
    expect(r.error!.message, contains('除数为零'));
  });
  test('按钮第三次点击时的越界、选项错误和中点超限均能捕获', () {
    for (final source in [
      '{@state k=0}<button onClick={()=>k=k+1}>切换</button><text>{[{x:0},{x:1},{x:2}][k].x}</text>',
      '{@state x=0}<slider min={0} max={4} bind:value={x}/>{#if x===2}{#each Array.from({length:601}) as i}<box/>{/each}{/if}',
      '{@state v="A"}<select bind:value={v} options={["A","B","C"]}/><text>{v==="C"?null.x:v}</text>',
    ]) {
      final r = inspectGuga(source);
      expect(r.stage, '运行抽样');
      expect(r.samples, 3);
      expect(r.error, isNotNull);
    }
  });
  test('保留合法越界回退、未触发分支和普通 JS 的除零语义', () {
    final r = inspectGuga(
      '{@state k=0}<slider bind:value={k}/><text>{[1][k]??0}</text>',
    );
    expect(r.error, isNull);
    expect(
      GugaParser().parse('<text>{1/0}</text>').evaluate().nodes.single.text,
      'Infinity',
    );
    expect(
      inspectGuga('{@state k=0}<slider bind:value={k}/>', limit: 1).limited,
      isTrue,
    );
  });
}
