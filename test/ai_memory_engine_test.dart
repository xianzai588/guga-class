import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/memory/chat_evidence.dart';
import 'package:guga_schedule/features/ai/memory/memory_recall.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/periodic_review.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/memory_tools.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';

const _url = 'https://example.org/v1';

MemoryPolicy _policy([String sessionId = "s", String workspace = 'A']) =>
    MemoryPolicy(
      builtinEnabled: true,
      autoMemory: true,
      referenceChats: true,
      periodicReviewTurns: 1,
      activeWorkspaceId: workspace,
      activeSessionId: sessionId,
      providerUrl: _url,
      consents: ProviderConsentStore()
        ..record(_url, ProviderConsentDecision.allowAlways),
    );

void main() {
  late Directory root;
  MemoryStore reopen() =>
      MemoryStore(root: root, keyProvider: () async => List.filled(32, 73));
  setUp(() async {
    root = await Directory.systemTemp.createTemp('m3b-engine');
    addTearDown(() => root.delete(recursive: true));
  });

  test('M3B S7 墓碑拦截删除后重新出现的同句历史，即使该行时间晚于 reviewAfter', () async {
    const fact = '我喜欢在早晨读诗';
    final first = DateTime.utc(2026, 1, 1), later = DateTime.utc(2026, 2, 1);
    final store = reopen();
    final original = await store.upsert(
      const MemoryDraft(
        category: MemoryCategory.preference,
        text: fact,
        source: MemorySource.manual,
      ),
      now: first,
    );
    await store.remove(
      original.saved!.id,
      now: first.add(const Duration(days: 1)),
    );
    final session = ChatSession('A');
    session.record('user', fact)
      ..['reviewOrigin'] = 'https://example.org'
      ..['sentAt'] = later.millisecondsSinceEpoch;
    session.record('assistant', '了解了');
    final policy = _policy(session.id);
    final result =
        await PeriodicMemoryReviewer(
          store: reopen(),
          askModel: (_, _, prompt) async {
            expect(prompt, contains(fact));
            return jsonEncode({
              'memory_candidates': [
                {'category': 'preference', 'text': fact},
              ],
            });
          },
        ).runIfDue(
          session: session,
          endpoint: (url: _url, key: '', model: 'test', effort: null),
          policy: policy,
          currentPolicy: () => policy,
          now: later,
        );
    expect(result.executed, isTrue);
    expect(result.savedCount, 0);
    expect(await reopen().load(now: later), isEmpty);
  });

  test('M3B S4 真实加密会话按需检索，溢出整句舍弃，记录首轮和重复耗时', () async {
    final disk = ChatStorage(
      root: root,
      keyProvider: () async => List.filled(32, 4),
    );
    for (int i = 0; i < 12; i++) {
      final session = ChatSession('A')
        ..provider = 'https://example.org'
        ..title = '方案$i';
      session.record('user', '萤石项目第${i + 1}份记录${'黛' * 68}。')['historyOrigin'] =
          session.provider;
      session.record('assistant', '模型草案');
      await disk.save(session);
    }
    final policy = _policy();
    Future<ChatEvidence> search(String query) => ChatEvidence.retrieve(
      storage: disk,
      policy: policy,
      query: query,
      reviewAfter: 0,
      tombstones: const [],
      current: () => true,
    );
    expect((await search('讲一个故事')).section, isEmpty);
    final times = <int>[];
    int bytes = 0, count = 0;
    for (int i = 0; i < 21; i++) {
      final timer = Stopwatch()..start();
      final result = await search('上次说的萤石项目有哪些记录？');
      times.add(timer.elapsedMicroseconds);
      bytes = memoryCost(result.section);
      count = result.sources.length;
      expect(bytes, inInclusiveRange(940, 1200));
      expect(count, inInclusiveRange(1, 5));
      expect('黛'.allMatches(result.section).length, 68 * count);
      expect(result.section, isNot(contains('模型草案')));
    }
    final first = times.removeAt(0);
    times.sort();
    // ignore: avoid_print
    print(
      'M3B retrieve 12 sessions first=${first}us warm20=${times}us p50=${times[9]}us p95=${times[18]}us bytes=$bytes sources=$count',
    );
  });

  test('M3B S4 同秒写入仍取最近十二份加密会话，两个工作区各自可见', () async {
    final disk = ChatStorage(
      root: root,
      keyProvider: () async => List.filled(32, 4),
    );
    const origin = 'https://example.org';
    final ids = <String>[];
    final stamp = DateTime.utc(2026, 1, 2);
    for (int i = 0; i < 16; i++) {
      final session = ChatSession(i == 15 ? 'B' : 'A')
        ..provider = origin
        ..title = '方案$i';
      session.record('user', '萤石项目第${i + 1}份记录')['historyOrigin'] = origin;
      session.record('assistant', '已读');
      await disk.save(session);
      ids.add(session.id);
      await File('${root.path}/${session.id}.json').setLastModified(stamp);
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    for (final workspace in ['A', 'B']) {
      final result = await ChatEvidence.retrieve(
        storage: disk,
        policy: _policy('s', workspace),
        query: '上次萤石项目记录？',
        reviewAfter: 0,
        tombstones: const [],
        current: () => true,
      );
      expect(
        result.sources.map((s) => s['id']),
        unorderedEquals(workspace == 'A' ? ids.sublist(3, 15) : [ids.last]),
      );
    }
  });

  final samples =
      jsonDecode(File('test/fixtures/m3b_statements.json').readAsStringSync())
          as List;
  for (final (i, example) in samples.indexed) {
    final [bool accept, String input, String fact] = example as List;
    test('M3B S6 ${i + 1} ${accept ? "收录" : "拒绝"} $input', () async {
      await executeMemoryTool(
        service: MemoryService(store: reopen()),
        policy: _policy(),
        name: 'update_memory',
        rawArgs: {
          'operations': [
            {'op': 'add', 'category': 'preference', 'text': fact},
          ],
        },
        isExplicitUserRequest: false,
        userText: input,
      );
      final records = await reopen().load();
      expect(records.map((m) => m.text), accept ? [fact] : isEmpty);
      if (accept) expect(records.single.evidence?.quote, fact);
    });
  }
}
