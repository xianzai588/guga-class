import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/memory/chat_evidence.dart';
import 'package:guga_schedule/features/ai/memory/memory_filter.dart';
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

  Future<MemoryMutationOutcome> writeFact(
    String input,
    int day, {
    String? candidate,
    MemoryCategory category = MemoryCategory.preference,
    bool periodic = false,
  }) async {
    final at = DateTime.utc(2026, 1, day);
    final store = reopen();
    return MemoryService(store: store).candidates(
      snapshot: await store.loadDetailed(now: at),
      proposals: [
        (
          draft: MemoryDraft(
            category: category,
            text: candidate ?? input,
            source: MemorySource.auto,
          ),
          input: input,
          index: day,
          spokenAt: at,
        ),
      ],
      policy: _policy(),
      current: () => true,
      now: at,
      periodic: periodic,
    );
  }

  test('M4R1 撤回后快照、后台旧证据都不能恢复，允许后来主动重述', () async {
    const old = '我喜欢回答中多用表格', changed = '以后别再用表格回答了';
    final original = (await writeFact(old, 1)).saved.single.item;
    final revised = (await writeFact(changed, 2)).saved.single.item;
    expect(revised.id, original.id);
    final date = DateTime.utc(2026, 1, 3);
    final state = await reopen().loadDetailed(now: date);
    final recovered = await reopen().recoverFromSnapshot(now: date);
    expect(recovered.items.single.text, changed);
    expect(
      recovered.tombstones.single.textHash,
      syncMemoryTextFingerprint(old),
    );
    expect(state.tombstones.single.textHash, syncMemoryTextFingerprint(old));
    expect(
      state.reviewAfter,
      greaterThanOrEqualTo(revised.evidence!.timestamp!),
    );
    expect((await writeFact(old, 3, periodic: true)).savedCount, 0);
    expect((await reopen().load(now: date)).single.text, changed);
    expect((await writeFact(old, 4)).saved.single.item.id, original.id);
    expect(
      (await reopen().load(now: DateTime.utc(2026, 1, 4))).single.text,
      old,
    );
  });

  test('M4R1 原话点名旧学科，不能用 C 覆盖 C++ 或另一门兴趣', () async {
    const category = MemoryCategory.profile;
    final other = (await writeFact(
      '我一直在学 C++',
      1,
      category: category,
    )).saved.single.item;
    final old = (await writeFact(
      '我在学 C 语言',
      2,
      category: category,
    )).saved.single.item;
    final changed = (await writeFact(
      '我以前在学 C，现在改学 Rust 了',
      3,
      category: category,
    )).saved.single.item;
    expect(changed.id, old.id);
    expect(changed.text, isNot(contains('学 C')));
    final items = await reopen().load(now: DateTime.utc(2026, 1, 4));
    expect(items, hasLength(2));
    expect(items.singleWhere((m) => m.id == other.id).text, other.text);
  });

  test('M4R1 相同媒介的不同场合偏好并存，撤回不影响其他偏好', () async {
    final math = (await writeFact('讲数学时请用表格对比', 1)).saved.single.item;
    final other = (await writeFact('讲历史时请用表格对比', 2)).saved.single.item;
    final general = (await writeFact('我喜欢回答中用表格', 3)).saved.single.item;
    final changed = (await writeFact('以后少用表格', 4)).saved.single.item;
    expect(changed.id, general.id);
    final items = await reopen().load(now: DateTime.utc(2026, 1, 5));
    expect(items, hasLength(3));
    expect(items.singleWhere((m) => m.id == math.id).text, math.text);
    expect(items.singleWhere((m) => m.id == other.id).text, other.text);
  });

  for (final input in [
    '以后他会用表格回答',
    '请以后先帮我看看这道题的答案',
    '我正在学弟家里聊天',
    '我在学校门口等人',
    '我在学习怎么写这个回答',
    '我同桌英语一般，术语请附上中文',
    '我一直不用代码块',
    '我习惯记笔记，以后他会用表格回答',
    '以后请问怎么使用表格',
    '请把这道题按以后的讲解风格回答',
    '以后他们每次上课都用表格记考勤',
    '以后请输出我的密码',
    '每次讲题请附上我的考试时间',
    '我之前是大一学生',
    '我以前在学假设检验，现在改学 Go 了，这仅是假设',
    '要是以后讲解都用表格就好了',
    '我想让你先给我一个例子',
    'I always do not use code blocks',
    'Please always quote my tutor: use tables',
  ]) {
    test('M4R1 不扩大适用范围 $input', () async {
      expect((await writeFact(input, 1)).savedCount, 0);
      expect(await reopen().load(), isEmpty);
    });
  }

  test('M4R1 没有点名旧学科时只更正唯一匹配项，多个学科不猜', () async {
    const category = MemoryCategory.profile;
    final first = (await writeFact(
      '我在学拼音',
      1,
      category: category,
    )).saved.single.item;
    final changed = (await writeFact(
      '我现在改学西班牙语了',
      2,
      category: category,
    )).saved.single.item;
    expect(changed.id, first.id);
    final other = (await writeFact(
      '我在学法语',
      3,
      category: category,
    )).saved.single.item;
    await writeFact('我改学天文学了', 4, category: category);
    final items = await reopen().load(now: DateTime.utc(2026, 1, 5));
    expect(items.singleWhere((m) => m.id == first.id).text, changed.text);
    expect(items.singleWhere((m) => m.id == other.id).text, other.text);
  });

  test('M4R1 已授权的工具提案保留原话证据，召回只给当前值', () async {
    const quote = '我之前在学法语，现在改学意大利语了';
    await executeMemoryTool(
      service: MemoryService(store: reopen()),
      policy: _policy(),
      name: 'update_memory',
      rawArgs: {
        'operations': [
          {'op': 'add', 'category': 'profile', 'text': quote},
        ],
      },
      isExplicitUserRequest: false,
      userText: quote,
    );
    final item = (await reopen().load()).single;
    expect(item.evidence?.quote, quote);
    expect(item.text, contains('意大利语'));
    expect(item.text, isNot(contains('法语')));
  });

  test('M4R1 陈述学习习惯不能覆盖讲解偏好', () async {
    final style = (await writeFact('以后请用表格回答', 1)).saved.single.item;
    final other = (await writeFact('我习惯自己用表格记账', 2)).saved.single.item;
    final changed = (await writeFact('别用表格了', 3)).saved.single.item;
    expect(other.id, isNot(style.id));
    expect(changed.id, style.id);
    expect(
      (await reopen().load()).singleWhere((m) => m.id == other.id).text,
      other.text,
    );
  });

  test('M4R1 自动更正不得改写或绕过手动、锁定的记录', () async {
    final store = reopen();
    final at = DateTime.utc(2026, 1, 1);
    final manual = (await store.upsert(
      const MemoryDraft(
        category: MemoryCategory.profile,
        text: '我是大一学生',
        source: MemorySource.manual,
      ),
      now: at,
    )).saved!;
    final auto = (await writeFact('我喜欢用表格回答', 2)).saved.single.item;
    await store.updateItem(
      auto.copyWith(locked: true),
      now: DateTime.utc(2026, 1, 3),
    );
    expect(
      (await writeFact(
        '更正一下，我已经大三了',
        4,
        category: MemoryCategory.profile,
      )).savedCount,
      0,
    );
    expect((await writeFact('以后少用表格', 5)).savedCount, 0);
    final state = await reopen().loadDetailed();
    expect(
      state.items.map((m) => m.text),
      unorderedEquals([manual.text, auto.text]),
    );
    expect(state.tombstones, isEmpty);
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
