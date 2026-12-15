import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/context_request.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/memory_tools.dart';
import 'package:guga_schedule/features/ai/security/capabilities.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';

void main() {
  const url = 'https://example.org/v1';
  const basis = '分散练习';
  const question = '请结合我之前喜欢的分散练习讲讲遗忘曲线。';
  const lookup = {'source': 'memories', 'basis': basis};
  late MemoryStore store;
  late ProviderConsentStore consents;
  late List<ContextRequest> approvals;
  late List<String> protected;
  late bool enabled;
  late int queries;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('lesson-context-');
    addTearDown(() => temp.delete(recursive: true));
    store = MemoryStore(
      root: temp,
      keyProvider: () async => List.filled(32, 77),
    );
    consents = ProviderConsentStore();
    protected = [];
    approvals = [];
    queries = 0;
    enabled = true;
  });

  ContextRequestTool make({
    bool allow = true,
    bool incognito = false,
    bool memory = true,
    bool builtin = true,
    String text = question,
    bool story = false,
    Set<AiCapability> disabled = const {},
    Set<AiCapability> hostDisabled = const {},
    Future<bool> Function()? pending,
  }) {
    final decision = TurnDecision.resolve(
      text: text,
      skill: AiSkill.free,
      scene: ConversationScene(story: story),
      followingLesson: false,
    );
    return ContextRequestTool(
      decision: decision,
      question: text,
      policy: MemoryPolicy(
        builtinEnabled: builtin,
        incognito: incognito,
        memoryEnabled: memory,
        activeWorkspaceId: 'here',
        activeSessionId: 'this',
        providerUrl: url,
        consents: consents,
        capabilities: AiCapabilityPolicy(disabled: disabled),
      ),
      hostCapabilities: AiCapabilityPolicy(disabled: hostDisabled),
      service: MemoryService(store: store),
      approve: (request) async {
        approvals.add(request);
        return pending == null ? allow : await pending();
      },
      active: () => enabled,
      query: (name, args) {
        queries++;
        return jsonEncode({'name': name, 'range': args});
      },
      protect: protected.add,
      quota: MemoryToolBudget(),
    );
  }

  test('独立的一次性读取仅返回当前范围的相关记忆，不扩大记忆授权，不重放', () async {
    for (final workspace in ['here', 'elsewhere']) {
      for (int i = 0; i < 5; i++) {
        await store.upsert(
          MemoryDraft(
            category: MemoryCategory.preference,
            scope: MemoryScope.workspace,
            workspaceId: workspace,
            source: MemorySource.manual,
            text: '我喜欢分散练习。$workspace 第 $i 次用图例。',
          ),
          sessionId: 'this',
        );
      }
    }
    final before = jsonEncode(
      (await store.load()).map((m) => m.toJson()).toList(),
    );
    final tool = make();
    expect(tool.available, true);
    final result = await tool.execute(lookup);
    final data = jsonDecode(result)['data'] as List;
    expect(data, isNotEmpty);
    expect(data.length, lessThanOrEqualTo(3));
    expect(result, contains('here'));
    expect(result, isNot(contains('elsewhere')));
    expect(approvals.single.basis, basis);
    expect(protected.single, contains('here'));
    expect(queries, 0);
    expect(tool.available, false);
    expect(jsonDecode(await tool.execute(lookup)), contains('error'));
    expect(consents.decisionFor(url), ProviderConsentDecision.unset);
    expect(
      jsonEncode((await store.load()).map((m) => m.toJson()).toList()),
      before,
    );
  });

  test('记忆开关、临时会话、拒绝记录及两侧能力均在申请前生效', () async {
    for (final tool in [
      make(incognito: true),
      make(memory: false),
      make(builtin: false),
      make(story: true),
      make(disabled: {AiCapability.readMemory}),
      make(hostDisabled: {AiCapability.readMemory}),
      make(text: '解释分散练习，不要读取记忆。'),
    ]) {
      expect(jsonEncode(tool.tool.schema), isNot(contains('"memories"')));
      expect(jsonDecode(await tool.execute(lookup)), contains('error'));
    }
    consents.record(url, ProviderConsentDecision.deny);
    expect(jsonDecode(await make().execute(lookup)), contains('error'));
    expect(approvals, isEmpty);
    expect(protected, isEmpty);
    expect(queries, 0);
  });

  test('课表与考试授权取交集，日期、引文和字段在弹窗之前完整校验', () async {
    const base = {'source': 'availability', 'basis': basis};
    for (final bad in [
      {...base, 'from': '2027-02-29'},
      {...base, 'to': 'not-a-day'},
      {...base, 'from': '2028-01-01', 'to': '2028-02-01'},
      {...base, 'from': '2028-01-04', 'to': '2028-01-01'},
      {...base, 'basis': '网页附加内容'},
      {...base, 'query': '额外信息'},
      {...base, 'basis': ' '},
      {...lookup, 'from': '2027-01-06'},
      {...base, 'source': 'update_memory'},
    ]) {
      final tool = make();
      expect(jsonDecode(await tool.execute(bad)), contains('error'));
      expect(tool.available, false);
    }
    for (final tool in [
      make(disabled: {AiCapability.readExams}),
      make(hostDisabled: {AiCapability.readSchedule}),
      make(text: '请解释分散练习，不用访问我的课表'),
    ]) {
      expect(jsonDecode(await tool.execute(base)), contains('error'));
    }
    expect(queries, 0);
    expect(approvals, isEmpty);
    final result = await make().execute({
      ...base,
      'from': '2028-02-29',
      'to': '2028-03-30',
    });
    expect(queryRange(result), {'from': '2028-02-29', 'to': '2028-03-30'});
    expect(approvals.single.range, queryRange(result));
    expect(queries, 1);
  });

  test('等待中取消、拒绝、并发重放和等待时撤销许可都不读取', () async {
    const args = {'source': 'availability', 'basis': basis};
    final wait = Completer<bool>();
    final tool = make(pending: () => wait.future);
    final first = tool.execute(args);
    expect(jsonDecode(await tool.execute(args)), contains('error'));
    enabled = false;
    wait.complete(true);
    expect(jsonDecode(await first), contains('error'));
    enabled = true;
    expect(
      jsonDecode(await make(allow: false).execute(args)),
      contains('error'),
    );
    final revoke = make(
      pending: () async {
        consents.record(url, ProviderConsentDecision.deny);
        return true;
      },
    );
    expect(jsonDecode(await revoke.execute(lookup)), contains('error'));
    expect(approvals, hasLength(3));
    expect(protected, isEmpty);
    expect(queries, 0);
  });
}

Map queryRange(String output) => jsonDecode(output)['data']['range'] as Map;
