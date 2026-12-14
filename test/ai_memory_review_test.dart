import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_protocol.dart';
import 'package:guga_schedule/features/ai/memory/memory_recall.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/memory_tools.dart';
import 'package:guga_schedule/features/ai/memory/periodic_review.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/skills.dart';

const endpoint = (
  url: 'https://example.org/v1',
  key: 'test',
  model: 'test',
  effort: null,
);
const fact = '我喜欢用番茄钟学习';
const reply =
    '{"memory_candidates":[{"category":"preference","scope":"workspace","text":"我喜欢用番茄钟学习","confidence":0.9},{"category":"goal","text":"我想去国外读研"}]}';

class _Loopback extends HttpOverrides {}

void main() {
  late MemoryStore store;
  late ChatSession session;
  late ProviderConsentStore consents;
  MemoryPolicy policy({
    bool incognito = false,
    String workspace = 'A',
    String? sid,
    bool enabled = true,
    String? provider,
  }) => MemoryPolicy(
    builtinEnabled: true,
    memoryEnabled: enabled,
    autoMemory: true,
    incognito: incognito,
    periodicReviewTurns: 5,
    providerUrl: provider ?? endpoint.url,
    activeSessionId: sid ?? session.id,
    activeWorkspaceId: workspace,
    consents: consents,
  );
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('memory-review-');
    addTearDown(() => dir.delete(recursive: true));
    store = MemoryStore(root: dir, keyProvider: () async => List.filled(32, 4));
    consents = ProviderConsentStore()
      ..record(endpoint.url, ProviderConsentDecision.allowAlways);
    session = ChatSession('A')
      ..messages = [
        {'role': 'user', 'content': '未授权旧消息'},
        for (int i = 0; i < 5; i++) ...[
          {
            'role': 'user',
            'reviewOrigin': 'https://example.org',
            'content': '第 $i 次。$fact。',
          },
          {'role': 'assistant', 'content': '模型推测'},
        ],
      ];
  });
  Future<MemoryItem> add(
    String text, {
    String workspace = 'A',
    String? sid,
  }) async => (await store.upsert(
    MemoryDraft(
      category: MemoryCategory.preference,
      text: text,
      source: MemorySource.manual,
      scope: sid == null ? MemoryScope.workspace : MemoryScope.session,
      workspaceId: sid == null ? workspace : null,
    ),
    sessionId: sid ?? session.id,
  )).saved!;
  test('周期整理只发送当前范围内相关信息，完整提示限额，拒绝无证据事实', () async {
    await add('番茄钟学习当前课表');
    await add('番茄钟学习外部课表', workspace: 'B');
    await add('番茄钟学习历史会话', sid: 'other');
    String? sent;
    final reviewer = PeriodicMemoryReviewer(
      store: store,
      maxPromptTokens: 420,
      askModel: (_, _, prompt) async {
        sent = prompt;
        return reply;
      },
    );
    final result = await reviewer.runIfDue(
      session: session,
      endpoint: endpoint,
      policy: policy(),
      currentPolicy: () => policy(),
    );
    expect(result.executed, isTrue);
    expect(estimateTokens(sent!), lessThanOrEqualTo(420));
    expect(sent, contains('当前课表'));
    for (final hidden in ['外部课表', '历史会话', '模型推测', '未授权旧消息']) {
      expect(sent, isNot(contains(hidden)));
    }
    expect(result.savedCount, 1);
    expect(
      (await store.load()).where((e) => e.evidence?.quote == fact),
      hasLength(1),
    );
    expect(session.reviewedMessages, session.messages.length);
  });
  test('权限、课表、会话、接口变化及主动取消均丢弃在途结果', () async {
    for (final updated in [
      policy(incognito: true),
      policy(enabled: false),
      policy(workspace: 'B'),
      policy(sid: 'other'),
      policy(provider: 'https://other.org'),
      null,
    ]) {
      var live = policy();
      late PeriodicMemoryReviewer reviewer;
      reviewer = PeriodicMemoryReviewer(
        store: store,
        askModel: (_, _, _) async {
          if (updated == null) {
            reviewer.cancel();
          } else {
            live = updated;
          }
          return reply;
        },
      );
      final result = await reviewer.runIfDue(
        session: session,
        endpoint: endpoint,
        policy: policy(),
        currentPolicy: () => live,
      );
      expect(result.executed, isFalse);
      expect(session.reviewedMessages, 0);
      expect(await store.load(), isEmpty);
    }
  });
  test('仅一次授权允许本轮读取，禁止额外整理，清除后重新询问', () {
    consents.revokeAll();
    consents.record(endpoint.url, ProviderConsentDecision.allowOnce);
    final p = policy();
    expect(p.evaluate(MemoryOperation.autoRecall).isAllowed, isTrue);
    expect(p.evaluate(MemoryOperation.periodicReview).isAllowed, isFalse);
    consents.clearOnce();
    expect(
      p.evaluate(MemoryOperation.activeSearch).requiresProviderConsent,
      isTrue,
    );
  });
  test('自动记忆、手动协议和失败恢复使用本地证据', () {
    const manual = '{"memory":[{"category":"preference","text":"我喜欢用番茄钟学习"}]}';
    for (final s in ['你好', '别记住这个', '我想知道你记住了吗？', '他说请记住这个']) {
      expect(
        authorizedMemoryPayloads(
          manual,
          userText: s,
          allowAuto: false,
          workspaceId: 'A',
        ).manual,
        isEmpty,
      );
    }
    expect(
      authorizedMemoryPayloads(
        manual,
        userText: '请记住$fact',
        allowAuto: false,
        workspaceId: 'A',
      ).manual,
      hasLength(1),
    );
    const partial = '已回答\n\x60\x60\x60json\n{"memory":[{"text":"私密';
    session.messages.add({
      'role': 'assistant',
      'failed': true,
      'content': partial,
      'reasoning': manual,
    });
    session.sanitize(stripInternalProtocol: withoutMemoryPayload);
    expect(session.messages.last['content'], '已回答');
    expect(session.messages.last['reasoning'], isEmpty);
    expect(stripStreamingMemoryProtocol(partial), '已回答');
  });
  test('确认变更仅生效一次，拒绝、超时、跨作用域及版本冲突均失败', () async {
    final a = await add('喜欢高等数学');
    final b = await add('英语阅读训练', workspace: 'B');
    final service = MemoryService(store: store);
    final bad = await service.applyToolOperations(
      policy: policy(),
      operations: [
        {
          'op': 'merge',
          'ids': [a.id, b.id],
          'text': '合并测试',
        },
      ],
      isExplicitUserRequest: true,
    );
    expect(bad.ok, isFalse);
    expect(bad.pendingConfirmation, isNull);
    Future<PendingMemoryConfirmation> propose() async => (await service.forget(
      policy: policy(),
      id: a.id,
      isExplicitUserRequest: true,
    )).pendingConfirmation!;
    final rejected = await propose()
      ..reject();
    expect((await service.confirm(rejected, policy: policy())).ok, isFalse);
    final expired = await propose();
    expect(
      (await service.confirm(
        expired,
        policy: policy(),
        now: expired.expires,
      )).ok,
      isFalse,
    );
    final stale = await propose();
    await store.updateItem(a.copyWith(text: '更喜欢微积分', locked: true));
    expect((await service.confirm(stale, policy: policy())).ok, isFalse);
    final allowed = await propose();
    expect((await service.confirm(allowed, policy: policy())).ok, isTrue);
    expect((await service.confirm(allowed, policy: policy())).ok, isFalse);
    expect((await store.load()).single.id, b.id);
  });
  test('工具共享结果预算，按会话隔离相同内容', () async {
    final item = await add(fact, sid: session.id);
    final other = await add(fact, sid: 'other');
    expect(other.id, isNot(item.id));
    final quota = MemoryToolBudget();
    final service = MemoryService(store: store);
    Future<Data> read(String id) async => jsonDecode(
      await executeMemoryTool(
        service: service,
        policy: policy(),
        name: 'get_memory',
        rawArgs: {'id': id},
        isExplicitUserRequest: false,
        budget: quota,
      ),
    );
    expect((await read(other.id))['found'], isFalse);
    expect((await read(item.id))['found'], isTrue);
    for (int i = 0; i < 11; i++) {
      await read(item.id);
    }
    expect((await read(item.id))['error'], isNotNull);
  });
  test('60 轮合成评测覆盖提取、连续召回、偏好纠正、跨课表隔离与遗忘', () async {
    var positives = 0;
    for (int i = 0; i < 60; i++) {
      final text = [
        fact,
        '如果$fact',
        '我不喜欢用番茄钟学习',
        '他说$fact',
        '请问今天的安排？',
      ][i % 5];
      final parsed = authorizedMemoryPayloads(
        reply,
        userText: '练习第 $i 轮。$text',
        allowAuto: true,
        workspaceId: 'A',
      );
      expect(parsed.auto.length, i % 5 == 0 ? 1 : 0);
      positives += parsed.auto.length;
      if (i == 0) {
        final saved = await store.upsert(
          groundedDraft(parsed.auto.single, 's0'),
        );
        expect(saved.saved?.evidence?.quote, fact);
      }
      if (i == 20) {
        await store.upsert(
          const MemoryDraft(
            category: MemoryCategory.preference,
            scope: MemoryScope.workspace,
            workspaceId: 'A',
            text: '我改用思维导图学习',
            replaces: '番茄钟',
            source: MemorySource.explicit,
          ),
          sessionId: 's2',
        );
      }
      if (i == 40) {
        final item = (await store.load()).single;
        await store.remove(item.id);
        final replay = await store.upsert(
          MemoryDraft(
            category: item.category,
            text: item.text,
            scope: item.scope,
            workspaceId: item.workspaceId,
            source: MemorySource.periodic,
          ),
        );
        expect(replay.blockedByTombstone, isTrue);
      }
      final recalled = recallMemoriesHierarchical(
        await store.load(),
        skill: AiSkill.free,
        query: '学习',
        workspaceId: i.isOdd ? 'B' : 'A',
        sessionId: 's${i ~/ 8}',
      ).all;
      if (i.isOdd || i >= 40) {
        expect(recalled, isEmpty);
      } else {
        expect(recalled.single.text, i < 20 ? fact : '我改用思维导图学习');
      }
    }
    expect(positives, 12);
  });

  if (aiBuiltinEnabled) {
    test('本机 HTTP 多轮 SSE 串联记忆工具、结构化组件和兼容 JSON 提案', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = HttpOverrides.runWithHttpOverrides(
        HttpClient.new,
        _Loopback(),
      );
      addTearDown(() async {
        client.close(force: true);
        await server.close(force: true);
      });
      final url = 'http://127.0.0.1:${server.port}';
      consents.record(url, ProviderConsentDecision.allowOnce);
      await add('番茄钟学习当前课表');
      await add('番茄钟学习别的课表', workspace: 'B');
      final requests = <Data>[];
      server.listen((req) async {
        requests.add(jsonDecode(await utf8.decoder.bind(req).join()));
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        void event(Data delta) {
          final body = jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          });
          req.response.write('data: $body\n\n');
        }

        if (requests.length == 1) {
          event({
            'tool_calls': [
              {
                'index': 0,
                'id': 'one',
                'function': {
                  'name': 'search_memories',
                  'arguments': '{"query":"番茄钟"}',
                },
              },
            ],
          });
        } else {
          for (final line in gugaUiExampleExamPriority.trim().split('\n')) {
            event({'content': '$line\n'});
          }
          event({'content': '\x60\x60\x60json\n$reply\n\x60\x60\x60'});
        }
        req.response.write('data: [DONE]\n\n');
        await req.response.close();
      });
      var output = '';
      await runAgent(
        client,
        (url: url, key: 'test', model: 'loopback', effort: null),
        LocalTerm.create('模拟课表'),
        [
          {'role': 'user', 'content': fact},
        ],
        userText: fact,
        memoryPolicy: policy(provider: url),
        memoryService: MemoryService(store: store),
        sessionId: session.id,
        update: (value) => output = value.text,
        onTool: (_) {},
        budget: 32000,
      );
      expect(requests, hasLength(2));
      final toolOutput = requests.last['messages'].last['content'] as String;
      expect(toolOutput, contains('当前课表'));
      expect(toolOutput, isNot(contains('别的课表')));
      expect(parseGugaUiJsonl(withoutMemoryPayload(output)).isComplete, isTrue);
      expect(
        authorizedMemoryPayloads(
          output,
          userText: fact,
          allowAuto: true,
          workspaceId: 'A',
        ).auto.single.text,
        fact,
      );
    });
  }

  test('evidenceQuote 分离原文证据与归纳事实，并拒绝假设与否定句', () {
    expect(evidenceQuote('喜欢用番茄钟学习', '今天很忙。我喜欢用番茄钟学习！'), '我喜欢用番茄钟学习');
    expect(evidenceQuote('喜欢用番茄钟学习', '同学说我喜欢用番茄钟学习。'), isNull);
    expect(evidenceQuote('喜欢用番茄钟学习', '不要记，我喜欢用番茄钟学习。'), isNull);
    expect(evidenceQuote('喜欢用番茄钟学习', '我喜欢用番茄钟学习吗？'), isNull);
  });

  test('周期整理命中提示词预算时前向推进游标，不跳过未处理消息', () async {
    final longSession = ChatSession('A')
      ..messages = [
        for (int i = 0; i < 6; i++) ...[
          {
            'role': 'user',
            'reviewOrigin': 'https://example.org',
            'content': '第$i批偏长学习记录，包含足够字符用来触发周期整理提示词预算限制测试数据。$fact。',
          },
          {'role': 'assistant', 'content': '好的'},
        ],
      ];
    final batches = <String>[];
    final reviewer = PeriodicMemoryReviewer(
      store: store,
      maxPromptTokens: 280,
      askModel: (_, _, prompt) async {
        batches.add(prompt);
        return '{"memory_candidates":[]}';
      },
    );
    final first = await reviewer.runIfDue(
      session: longSession,
      endpoint: endpoint,
      policy: policy(sid: longSession.id),
      currentPolicy: () => policy(sid: longSession.id),
    );
    expect(first.executed, isTrue);
    expect(longSession.reviewedMessages, greaterThan(0));
    expect(longSession.reviewedMessages, lessThan(longSession.messages.length));
    expect(batches.first, contains('第0批'));
    expect(batches.first, isNot(contains('第5批')));

    // 放宽预算后继续整理剩余未审查区间，不会跳过中间消息
    final nextReviewer = PeriodicMemoryReviewer(
      store: store,
      maxPromptTokens: 2000,
      askModel: (_, _, prompt) async {
        batches.add(prompt);
        return '{"memory_candidates":[]}';
      },
    );
    final remainingPolicy = MemoryPolicy(
      builtinEnabled: true,
      memoryEnabled: true,
      autoMemory: true,
      incognito: false,
      periodicReviewTurns: 1,
      providerUrl: endpoint.url,
      activeSessionId: longSession.id,
      activeWorkspaceId: 'A',
      consents: consents,
    );
    final second = await nextReviewer.runIfDue(
      session: longSession,
      endpoint: endpoint,
      policy: remainingPolicy,
      currentPolicy: () => remainingPolicy,
    );
    expect(second.executed, isTrue);
    expect(batches.last, contains('第5批'));
    expect(longSession.reviewedMessages, longSession.messages.length);
  });

  test('空正文兜底严格反映真实保存、待确认与未保存结果', () {
    expect(
      emptyReplyFallback(
        savedCount: 1,
        pendingConfirmations: 0,
        hadMemoryPayload: true,
      ),
      '已保存 1 条记忆。',
    );
    expect(
      emptyReplyFallback(
        savedCount: 0,
        pendingConfirmations: 2,
        hadMemoryPayload: true,
      ),
      '请确认下方的记忆变更。',
    );
    expect(
      emptyReplyFallback(
        savedCount: 0,
        pendingConfirmations: 0,
        hadMemoryPayload: true,
      ),
      '这条信息没有保存到长期记忆。',
    );
    expect(
      emptyReplyFallback(
        savedCount: 0,
        pendingConfirmations: 0,
        hadMemoryPayload: false,
      ),
      '这次没有可显示的回复。',
    );
  });

  group('AI 3.0.3：自然对话多事实保守核验、原生工具回执与输出预算降级', () {
    test('单句提取多条带条件偏好并共享原文证据，严格拒绝跨分句拼凑、否定反转与弱重合', () {
      const sentence = '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用。';
      expect(
        evidenceQuote('算法题优先使用 C++', sentence),
        '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用',
      );
      expect(
        evidenceQuote('数据分析任务使用 Python', sentence),
        '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用',
      );

      // 反例：跨分句错误拼凑、捏造技术栈、否定反转、弱关键词重合均必须拒绝
      expect(evidenceQuote('算法题优先使用 Python', sentence), isNull);
      expect(evidenceQuote('平时用 Java 写后端', sentence), isNull);
      expect(evidenceQuote('数据分析不使用 Python', sentence), isNull);
      expect(evidenceQuote('算法题使用 Python', '我从来不用 Python 刷算法题。'), isNull);
      expect(evidenceQuote('考研目标是计算机', '今天复习了计算机。'), isNull);

      // 跨逗号同一条件的自然表达
      expect(evidenceQuote('晚自习习惯去图书馆', '平时晚自习，我一般去图书馆。'), '平时晚自习，我一般去图书馆');

      // 陈述句后紧跟问句的自然对话：陈述句事实可提取，问句本身仍拒绝
      const mixedTurn = '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用。快排平均时间复杂度是多少？';
      expect(
        evidenceQuote('刷算法题时基本使用 C++', mixedTurn),
        '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用',
      );
      expect(
        evidenceQuote('仅在做数据分析时使用 Python', mixedTurn),
        '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用',
      );
      expect(evidenceQuote('快排平均时间复杂度', mixedTurn), isNull);
    });

    test('自然对话批量评测集：多事实提取、反例拒绝、偏好纠正与跨会话召回', () async {
      final service = MemoryService(store: store);
      const userLine = '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用。';
      var toolSaved = 0;
      final outJson = await executeMemoryTool(
        service: service,
        policy: policy(),
        name: 'update_memory',
        rawArgs: {
          'operations': [
            {
              'op': 'add',
              'type': 'user',
              'category': 'preference',
              'path': 'user/preferences/programming',
              'scope': 'global',
              'text': '算法题优先使用 C++',
            },
            {
              'op': 'add',
              'type': 'user',
              'category': 'preference',
              'path': 'user/preferences/data-analysis',
              'scope': 'global',
              'text': '数据分析任务使用 Python',
            },
          ],
        },
        isExplicitUserRequest: false,
        userText: userLine,
        sessionId: session.id,
        onMemorySaved: (n) => toolSaved += n,
      );
      expect(jsonDecode(outJson)['ok'], isTrue);
      expect(toolSaved, 2);
      expect(
        emptyReplyFallback(
          savedCount: toolSaved,
          pendingConfirmations: 0,
          hadMemoryPayload: false,
        ),
        '已保存 2 条记忆。',
      );

      final items = await store.load();
      expect(items, hasLength(2));
      expect(items.map((e) => e.path).toSet(), {
        'user/preferences/programming',
        'user/preferences/data-analysis',
      });
      expect(
        items.every(
          (e) => e.evidence?.quote == '我平时刷算法题基本都用 C++，Python 只有做数据分析的时候才用',
        ),
        isTrue,
      );

      // 新会话跨会话召回
      final recalled = await service.search(
        policy: policy(sid: 'new-session-2'),
        query: '算法题 语言',
        limit: 4,
      );
      expect(recalled.any((e) => e.text.contains('C++')), isTrue);
    });

    if (aiBuiltinEnabled) {
      test('runAgent 交互请求携带 max_tokens 且服务端拒绝时自动降级重试', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final client = HttpClient();
        addTearDown(() async {
          client.close(force: true);
          await server.close(force: true);
        });
        final seenMaxTokens = <Object?>[];
        server.listen((req) async {
          final body =
              jsonDecode(await utf8.decoder.bind(req).join())
                  as Map<String, dynamic>;
          seenMaxTokens.add(body['max_tokens']);
          if (seenMaxTokens.length == 1) {
            req.response.statusCode = 400;
            req.response.write(
              '{"error":{"message":"unsupported parameter max_tokens"}}',
            );
            await req.response.close();
            return;
          }
          req.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          req.response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {'content': '收到'},
                },
              ],
            })}\n\n',
          );
          req.response.write('data: [DONE]\n\n');
          await req.response.close();
        });
        var replyText = '';
        await runAgent(
          client,
          (
            url: 'http://127.0.0.1:${server.port}/v1',
            key: 'test',
            model: 'loopback',
            effort: null,
          ),
          LocalTerm.create('模拟课表'),
          [
            {'role': 'user', 'content': '做一个滑块演示'},
          ],
          userText: '做一个滑块演示',
          maxTokens: 4096,
          update: (c) => replyText = c.text,
          onTool: (_) {},
          budget: 32000,
        );
        expect(seenMaxTokens, [4096, null]);
        expect(replyText, '收到');
      });
    }
  });
}
