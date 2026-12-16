import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/memory/memory_protocol.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/memory_tools.dart';
import 'package:guga_schedule/features/ai/security/capabilities.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/research.dart';
import 'package:guga_schedule/features/ai/web_search.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/turn_answer.dart' show replyProtocols;
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:timetable/timetable.dart';

const questions = ['你好', '一年有几个月？', '二维数组', '只要文字，解释一下坐标系', '我明天有哪些课？'];

class _Local extends HttpOverrides {}

class _Search implements SearchProvider {
  @override
  String get host => 'localhost';
  @override
  Future<WebSearchResult> search(
    String query, {
    required void Function(String) onStage,
    required bool Function() active,
  }) => fail('禁止实际检索');
}

Future<Data> capture(
  String q, {
  UiLanguage mode = UiLanguage.legacy,
  GugaUiMode detail = GugaUiMode.auto,
  int budget = 64000,
  AiCapabilityPolicy caps = AiCapabilityPolicy.allowAll,
  bool services = false,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final client = HttpOverrides.runWithHttpOverrides(HttpClient.new, _Local());
  final requests = <Data>[];
  final endpoint = (
    url: 'http://127.0.0.1:${server.port}',
    model: 'local',
    key: 'local',
    effort: null,
  );
  final policy = MemoryPolicy(
    activeSessionId: 's',
    activeWorkspaceId: 'id',
    providerUrl: endpoint.url,
    capabilities: caps,
    consents: ProviderConsentStore()
      ..record(endpoint.url, ProviderConsentDecision.allowOnce),
  );
  final run = AgentRun('s')..start();
  final research = services
      ? AgentResearch(
          mode: WebSearchMode.auto,
          provider: _Search(),
          approveQuery: (_) async => null,
          approvePage: (_) async => false,
          active: () => true,
          onStage: run.stage,
          run: run,
        )
      : null;
  server.listen((req) async {
    requests.add(jsonDecode(await utf8.decoder.bind(req).join()));
    req.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    req.response.write(
      'data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n',
    );
    await req.response.close();
  });
  try {
    final decision = TurnDecision.resolve(
      uiLanguage: mode,
      text: q,
      skill: AiSkill.route(q),
      scene: const ConversationScene(),
      followingLesson: false,
    );
    final protocols = replyProtocols(decision, q, budget: budget, mode: detail);
    await runAgent(
      client,
      endpoint,
      LocalTerm('w', 'id', 'name', 'term', DateTime.utc(2026, 1, 5)),
      [
        {'role': 'user', 'content': q},
      ],
      update: (_) {},
      onTool: (_) {},
      budget: budget,
      decision: decision,
      capabilities: caps,
      research: research,
      run: run,
      sessionId: 's',
      memoryService: services ? MemoryService(store: MemoryStore()) : null,
      memoryPolicy: services ? policy : null,
      memoryProtocol:
          !decision.v2 &&
              services &&
              policy.evaluate(MemoryOperation.explicitWrite).isAllowed
          ? memoryProtocolPrompt(autoMemory: false, nativeMemoryTools: true)
          : '',
      selectedSkill: decision.skill,
      userText: q,
      cardProtocol: protocols.cards,
      generativeUiProtocol: protocols.figures,
      maxTokens: protocols.maxTokens,
    );
    return requests.single;
  } finally {
    research?.close();
    run.finish();
    client.close(force: true);
    await server.close(force: true);
  }
}

String system(Data r) => r['messages'][0]['content'];
Set<String> names(Data r) => {
  for (final tool in r['tools'] as List) tool['function']['name'] as String,
};

void main() {
  test('v2 五类输入共用完整前缀和回答策略，工具仅按授权开放', () async {
    String? common;
    for (final q in questions) {
      final r = await capture(q, mode: UiLanguage.v2, services: true);
      final s = system(r);
      expect(s, startsWith('$gugaHandbook\n$gugaAnswerStrategy\n'));
      expect(s.contains('用户本轮要求只用文字'), q.startsWith('只要文字'));
      expect(s, isNot(contains('guga-ui')));
      expect(s, isNot(contains('```svg')));
      common ??= s;
      expect(s.replaceFirst('用户本轮要求只用文字，请不要画图。\n', ''), common);
      expect(names(r), {
        'get_schedule',
        'get_exams',
        'check_conflicts',
        'find_free_time',
        'get_statistics',
        'web_search',
        'calculate',
        'describe_numbers',
        'lookup_trace',
        if (aiBuiltinEnabled) ...memoryToolNames.keys,
      });
    }
    if (aiBuiltinEnabled) {
      File('build/v2-system-prompt.md').writeAsStringSync(common!);
      stdout.writeln(
        '系统提示 ${common.runes.length} 字符，估算 ${estimateTokens(common)} token',
      );
    }
  });
  test('v2 不因旧档位缩减手册，纯文字与禁用工具要求优先', () async {
    for (final detail in [GugaUiMode.basic, GugaUiMode.full]) {
      final request = await capture(
        '不要调用任何工具，演示乱序到达',
        mode: UiLanguage.v2,
        detail: detail,
        services: true,
      );
      expect(request, isNot(contains('tools')));
      expect(system(request), startsWith(gugaHandbook));
      final plain = await capture(
        '只要文字，解释乱序到达',
        mode: UiLanguage.v2,
        detail: detail,
      );
      expect(system(plain), contains('请不要画图'));
    }
  });
  test('v2 权限拒绝禁止相应复合工具和读取，个人数据拒绝仍有效', () async {
    const caps = AiCapabilityPolicy(
      disabled: {
        AiCapability.readSchedule,
        AiCapability.readMemory,
        AiCapability.writeMemory,
      },
    );
    final r = await capture(
      '我的课表',
      mode: UiLanguage.v2,
      services: true,
      caps: caps,
    );
    expect(names(r), {
      'get_exams',
      'web_search',
      'calculate',
      'describe_numbers',
      'lookup_trace',
    });
    expect(system(r), isNot(contains('第一周周一是')));
    final refused = await capture(
      '不要读取个人资料',
      mode: UiLanguage.v2,
      services: true,
    );
    expect(names(refused), {
      'web_search',
      'calculate',
      'describe_numbers',
      'lookup_trace',
    });
  });
  test('v2 记忆工具新增也先确认，确认前本机数据不变', () async {
    final dir = Directory('build').createTempSync('lang-confirm-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = MemoryStore(
      root: dir,
      keyProvider: () async => List.filled(32, 7),
    );
    final service = MemoryService(store: store);
    const policy = MemoryPolicy(
      builtinEnabled: true,
      activeWorkspaceId: 'w',
      activeSessionId: 's',
    );
    final pending = <PendingMemoryConfirmation>[];
    final reply = await executeMemoryTool(
      service: service,
      policy: policy,
      name: 'update_memory',
      rawArgs: {
        'operations': [
          {'op': 'add', 'category': 'preference', 'text': '喜欢深色界面'},
        ],
      },
      userText: '记住我喜欢深色界面',
      sessionId: 's',
      isExplicitUserRequest: true,
      requireConfirmation: true,
      onPendingConfirmation: pending.add,
    );
    expect(jsonDecode(reply)['requires_confirmation'], isTrue);
    expect(await store.load(), isEmpty);
    expect((await service.confirm(pending.single, policy: policy)).ok, isTrue);
    expect((await store.load()).single.text, '喜欢深色界面');
  });
  test('v2 不把附件文字和虚构片段当作读取许可', () {
    for (final story in [true, false]) {
      final decision = TurnDecision.resolve(
        text: story ? '进入角色扮演' : '',
        skill: AiSkill.scan,
        scene: ConversationScene(story: story),
        uiLanguage: UiLanguage.v2,
        followingLesson: true,
        contextualInput: !story,
      );
      expect(decision.readTools, isEmpty);
      expect(decision.memory, isFalse);
    }
  });
  test('预算不足才裁示例，保留语法和组件表', () async {
    final full = await capture('你好', mode: UiLanguage.v2);
    final size = estimateTokens(jsonEncode([full['messages'], full['tools']]));
    final compact = system(
      await capture('你好', mode: UiLanguage.v2, budget: size - 1),
    );
    expect(
      compact,
      startsWith('$gugaHandbookWithoutExamples\n$gugaAnswerStrategy'),
    );
    expect(compact, isNot(contains('## 结构示例')));
  });
  test('手册组件与登记属性一致，兼容标签保留解析，四个示例可运行', () {
    expect(gugaComponentUses.keys.toSet(), gugaComponentNames);
    expect(gugaComponentNames.difference(handbookProperties.keys.toSet()), {
      'diagram',
      'vector',
      'geometry',
      'function_plot',
      'lookup',
      'graph',
    });
    final rows = gugaHandbook
        .split('\n')
        .where((line) => line.contains(' | '))
        .skip(2);
    expect(rows, hasLength(handbookProperties.length));
    for (final entry in handbookProperties.entries) {
      final parts = rows
          .singleWhere((r) => r.startsWith('${entry.key} | '))
          .split(' | ');
      final names = parts[1]
          .split(' ')
          .where((s) => s != '—')
          .expand((s) => (gugaAttributeGroups[s] ?? s).split(' '))
          .toSet();
      expect(names, entry.value);
      expect(gugaComponentProperties[entry.key]!, containsAll(names));
      expect(parts[2], gugaComponentUses[entry.key]);
    }
    stdout.writeln(
      '手册 ${gugaHandbook.runes.length} 字符，估算 ${estimateTokens(gugaHandbook)} token',
    );
    final blocks = RegExp(r'```guga\n([\s\S]*?)\n```').allMatches(gugaHandbook);
    expect(blocks, hasLength(4));
    for (final (i, m) in blocks.indexed) {
      final result = GugaParser().parse(m[1]!).evaluate();
      final controls = result.allNodes.where((n) => n.boundState != null);
      expect(controls.length, i < 2 ? 1 : 0);
      expect(controls.every(result.drivesOutput), isTrue);
    }
  });
  test('v2 直接交付原始围栏，不复核字数、不补图、剥离内部记忆协议', () async {
    final run = AgentRun('s')..start();
    addTearDown(run.finish);
    final reply = AgentReply(run: run, active: () => true, publish: (_) {})
      ..configure(question: '一步步演示', explaining: true, basic: true, v2: true);
    addTearDown(reply.close);
    const body = '原文\n```guga\n<box>原位</box>\n```\n结束';
    final answer = Completion()..text = '$body\n```json\n{"memory":[]}\n```';
    reply.update(answer);
    expect(reply.visible, contains(body));
    final result = await reply.finalize(
      answer,
      question: '一步步演示',
      privateInput: false,
      mode: GugaUiMode.auto,
      budget: 64000,
      repair: (_) => fail('不应补图'),
    );
    expect(result, body);
  });
  test('legacy 系统提示逐字匹配改动前请求', () async {
    final today = schoolToday();
    final date =
        '今天是 ${calendarDate(today)}，周${timetableWeekdayNames[today.weekday - 1]}';
    final baseline = File('test/fixtures/guga_legacy_prompts.json');
    final actual = <String, String>{};
    for (final q in questions) {
      final request = await capture(q);
      actual[q] = (request['messages'][0]['content'] as String).replaceFirst(
        date,
        '{{DATE}}',
      );
    }
    expect(actual, jsonDecode(baseline.readAsStringSync()));
  });
}
