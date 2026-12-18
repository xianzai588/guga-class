import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/chat_dispatch.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/context_request.dart';
import 'package:guga_schedule/features/ai/files/document.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/periodic_review.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/task_recovery.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import '../tool/eval_session.dart' show EvalProfiles;
import 'ai_loopback.dart';

const _visible = 'CANARY-KEEP-drxw';
const _reply = 'CANARY-ACCEPT-edqp';
const _basis = '练习记录';
const _history = {'source': 'history', 'basis': _basis};
const _search = {'query': '练习'};
const _question = '继续说说之前的练习记录';
const _limits = TaskLimits(recovery: true);

class _Fixture {
  _Fixture(this.root, this.model);
  final Directory root;
  final ModelLoopback model;
  final term = LocalTerm.create('测试学期');
  late ChatSession session = ChatSession(term.id);
  final consents = ProviderConsentStore();
  final figures = GugaUiStateRegistry();
  Future<List<int>> key() async => List.filled(32, 42);
  late final storage = ChatStorage(
    root: Directory('${root.path}/chats'),
    keyProvider: key,
  );
  late final store = MemoryStore(
    root: Directory('${root.path}/mem'),
    keyProvider: key,
  );
  late final service = MemoryService(store: store);
  late ChatTurn turn;
  late ChatDispatch dispatch;
  final approvals = <ContextRequest>[];

  Future<ChatSession> disk(ChatSession s) async {
    final file = File('${storage.root!.path}/${s.id}.json');
    expect(jsonDecode(await file.readAsString())['enc'], 'aes-256-gcm');
    final reopened = ChatStorage(root: storage.root, keyProvider: key);
    return (await reopened.list(
      term.id,
    )).singleWhere((item) => item.id == s.id);
  }

  Future<MemoryItem> remember(
    String value, {
    MemoryScope scope = MemoryScope.session,
  }) async {
    final result = await store.upsert(
      MemoryDraft(
        category: MemoryCategory.profile,
        scope: scope,
        source: MemorySource.manual,
        text: value,
      ),
      sessionId: session.id,
    );
    expect(result.rejected, isFalse, reason: result.rejectReason);
    return result.saved!;
  }

  Future<void> send({
    String question = _question,
    ModelLoopback? provider,
    List<ChatAttachment> files = const [],
    bool checkpoint = false,
    bool carry = false,
    ContextSource? approve,
  }) async {
    final target = session;
    final endpoint = (provider ?? model).endpoint;
    final profiles = EvalProfiles(endpoint);
    final carried = <ChatAttachment>[];
    if (carry) {
      for (final ref in carriedImages(
        target,
        normalizeApiOrigin(endpoint.url),
      )) {
        final bytes = await storage.readImage(ref.id);
        if (bytes != null) {
          carried.add((
            name: 'photo',
            image: bytes,
            mime: 'jpeg',
            content: null,
            view: ref,
          ));
        }
      }
    }
    final input = TurnInput.prepare(
      session: target,
      input: question,
      profiles: profiles,
      files: files,
      carried: carried,
      disabled: const {},
      notice: fail,
    )!;
    final policy = MemoryPolicy(
      providerUrl: endpoint.url,
      activeWorkspaceId: term.id,
      activeSessionId: target.id,
      consents: consents,
    );
    final running = turn = HttpOverrides.runWithHttpOverrides(
      () => ChatTurn(
        target: target,
        budget: AgentBudget(policy: _limits),
        isCurrent: () => identical(target, session),
        publish: (_) {},
        onTimeout: () => fail('意外超时'),
      ),
      LoopbackHttp(),
    );
    final task = checkpoint
        ? (TaskRecovery(storage, running, endpoint, question, term)..install())
        : null;
    final request = dispatch = ChatDispatch(
      turn: running,
      input: input,
      settings: profiles,
      endpoint: endpoint,
      term: term,
      policy: policy,
      service: service,
      archive: storage,
      figures: figures,
      cards: () => null,
    );
    var ok = false;
    try {
      ok = await request.execute(
        allowTavily: false,
        autoCompact: false,
        informRecipient: () async => false,
        approveContext: (r) async {
          approvals.add(r);
          return r.source == approve && r.basis == _basis;
        },
        onSent: () {},
        notice: fail,
        currentPolicy: () => running.active() ? policy : null,
      );
    } catch (error) {
      request.fail(error, (_) {});
      rethrow;
    } finally {
      if (running.finish(success: ok)) {
        await storage.save(target);
      } else {
        await task?.discard();
      }
    }
  }

  /// 核对接收端的完整信封，并单独解开模型要求宿主执行的工具参数及结果。
  String toolResult(String name, Data args) {
    final rows = model.bodies.last['messages'] as List;
    final call = rows[rows.length - 2]['tool_calls'].single;
    expect(call['function']['name'], name);
    expect(jsonDecode(call['function']['arguments']), args);
    expect(rows.last['role'], 'tool');
    expect(rows.last['tool_call_id'], call['id']);
    return rows.last['content'];
  }

  Future<void> check(
    Iterable<String> forbidden, {
    int start = 0,
    ModelLoopback? provider,
    bool retained = false,
  }) async {
    final wire = provider ?? model;
    expect(wire.replies, isEmpty);
    final sent = wire.bytes.skip(start).map(utf8.decode).toList();
    expect(sent, isNotEmpty);
    expect(dispatch.message!['content'], _reply);
    final copy = await disk(session);
    expect(copy.messages.last['content'], _reply);
    expect(copy.messages.last['runMetrics'], isNot(contains('usageRequests')));
    for (final value in forbidden) {
      for (final s in [
        ...sent,
        jsonEncode(dispatch.message),
        jsonEncode(copy.messages.last),
        if (!retained) jsonEncode(copy.toJson()),
      ]) {
        expect(s, isNot(contains(value)));
        expect(s, isNot(contains(base64Encode(utf8.encode(value)))));
      }
    }
  }

  Future<void> history() async {
    model.tool('request_context', _history);
    model.reply(_reply);
    await send(approve: ContextSource.history);
    expect(approvals.last.source, ContextSource.history);
    expect(toolResult('request_context', _history), contains(_visible));
  }
}

void main() {
  late _Fixture f;
  setUp(() async {
    final dir = Directory('build')..createSync(recursive: true);
    final root = await dir.createTemp('boundary-');
    addTearDown(() => root.delete(recursive: true));
    f = _Fixture(root, await ModelLoopback.start());
  });

  test('重置清除实际加密恢复点，旧预算可恢复且无观测字段', () async {
    const task = 'CANARY-TASK-uefv';
    f.session.record('user', _visible);
    final turn = ChatTurn(
      target: f.session,
      budget: AgentBudget(policy: _limits),
      isCurrent: () => true,
      publish: (_) {},
      onTimeout: () => fail('意外超时'),
    );
    addTearDown(() => turn.finish(success: false));
    TaskRecovery(f.storage, turn, f.model.endpoint, task, f.term).install();
    turn.run.start();
    turn.run.budget
      ..model()
      ..usage(12, 3);
    await turn.run.beforeDispatch();
    final saved = await f.disk(f.session);
    final restored = await TaskRecovery.inspect(
      saved,
      f.term,
      f.model.endpoint,
      _limits,
    );
    expect(restored.question, task);
    expect(restored.budget.counts, turn.run.budget.counts);
    final payload = saved.pendingTask!['budget'] as Map;
    for (final key in turn.run.budget.usageCounts.keys) {
      expect(payload, isNot(contains(key)));
    }
    saved.reset();
    await f.storage.save(saved);
    final after = jsonEncode((await f.disk(saved)).toJson());
    expect(after, contains(_visible));
    expect(after, isNot(contains(task)));
  });

  // 商店版在 ChatDispatch 入口直接拒绝内置对话。
  group('正式聊天入口', () {
    test('末块实报不改变下轮自动压缩沿用的上下文计量', () async {
      f.model.replies.add((res) {
        res.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final first = ModelLoopback.answer(
          _reply,
          usage: {'prompt_tokens': 20000, 'completion_tokens': 1},
        );
        final last = {
          'usage': {'prompt_tokens': 20000, 'completion_tokens': 6000},
        };
        res.write(
          'data: ${jsonEncode(first)}\n\ndata: ${jsonEncode(last)}\n\ndata: [DONE]\n\n',
        );
      });
      await f.send();
      expect(f.dispatch.answer!.usage, 20001);
      expect(f.turn.run.budget.usageCounts['reportedOutputTokens'], 6000);
      expect(f.turn.run.budget.snapshot['output'], 6000);
    });
    test('周期整理游标落后于压缩边界时不重发已压缩原文', () async {
      const old = 'CANARY-REVIEW-kyxu';
      final endpoint = f.model.endpoint;
      f.consents.record(endpoint.url, ProviderConsentDecision.allowAlways);
      final policy = MemoryPolicy(
        providerUrl: endpoint.url,
        activeWorkspaceId: f.term.id,
        activeSessionId: f.session.id,
        consents: f.consents,
        autoMemory: true,
        periodicReviewTurns: 5,
      );
      final result = await f.store.upsert(
        const MemoryDraft(
          category: MemoryCategory.preference,
          text: '我一直喜欢分段练习',
          source: MemorySource.auto,
          scope: MemoryScope.session,
        ),
        sessionId: f.session.id,
      );
      expect(result.saved, isNotNull);
      void addTurn(String text) {
        f.session.record('user', text)['reviewOrigin'] = policy.providerOrigin;
        f.session.record('assistant', '收到');
      }

      addTurn('分段练习 $old');
      f.session.compact(2, '练习摘要');
      for (var i = 0; i < 5; i++) {
        addTurn('分段练习 $_visible $i');
      }
      f.model.reply('[]');
      final reviewer = PeriodicMemoryReviewer(store: f.store);
      final review = await HttpOverrides.runWithHttpOverrides(
        () => reviewer.runIfDue(
          session: f.session,
          endpoint: endpoint,
          policy: policy,
          currentPolicy: () => policy,
          existingOnly: true,
        ),
        LoopbackHttp(),
      );
      expect(review.executed, isTrue);
      expect(review.savedCount, 0);
      final payload = jsonEncode(f.model.bodies.single);
      expect(payload, contains(_visible));
      expect(payload, isNot(contains(old)));
    });
    test('单次授权查到的记忆在删除后不得借回答再次外发', () async {
      const old = 'CANARY-ONCE-sxqr';
      const args = {'source': 'memories', 'basis': _basis};
      final item = await f.remember('我喜欢练习记录 $old');
      f.model.tool('request_context', args);
      f.model.reply('这次查到 $old');
      await f.send(question: '请结合我的练习记录', approve: ContextSource.memories);
      expect(jsonEncode(f.model.bodies.first), isNot(contains(old)));
      expect(f.toolResult('request_context', args), contains(old));
      expect(f.dispatch.message!['content'], contains(old));
      await f.store.remove(item.id);
      f.session = await f.disk(f.session);
      f.model.reply(_reply);
      await f.send(question: '继续 $_visible');
      expect(jsonEncode(f.model.bodies.last), contains(_visible));
      await f.check([old], start: 2, retained: true);
    });

    test('原图仅发给原服务商，切换后不携带，删除引用后无法再读', () async {
      const image = 'CANARY-IMAGE-mptz';
      const id = 'f4076834-9095-41f3-94f5-214b6222b751';
      final bytes = utf8.encode(image);
      final encoded = base64Encode(bytes);
      await f.storage.saveImage(id, bytes);
      f.model.reply('收到');
      await f.send(
        files: [
          (
            name: 'photo',
            image: bytes,
            mime: 'jpeg',
            content: null,
            view: (id: id, width: 1, height: 1),
          ),
        ],
      );
      expect(jsonEncode(f.model.bodies.single), contains(encoded));
      final initial = await f.disk(f.session);
      expect(messageImages(initial.messages.first).single.id, id);
      f.model.reply(_reply);
      await f.send(carry: true);
      expect(jsonEncode(f.model.bodies.last), contains(encoded));
      expect(f.session.messages[2]['carriedImages'], 1);

      // 从同一条已存带图消息分两次追问，只有接收方不同。
      f.session = initial;
      final other = await ModelLoopback.start();
      other.reply(_reply);
      await f.send(provider: other, carry: true);
      expect(jsonEncode(other.bodies.single), contains(_question));
      expect(jsonEncode(other.bodies.single), isNot(contains('data:image/')));
      await f.check([image], provider: other);

      f.session.messages.first.remove('images');
      await f.storage.save(f.session);
      final file = File('${f.storage.root!.path}/media/$id.img');
      await file.setLastModified(
        DateTime.now().subtract(const Duration(hours: 2)),
      );
      expect(await f.storage.pruneImages(), 1);
      expect(await f.storage.readImage(id), isNull);
      f.session = await f.disk(f.session);
      f.model.reply(_reply);
      await f.send(carry: true, question: '继续 $_visible');
      expect(jsonEncode(f.model.bodies.last), contains(_visible));
      await f.check([image, id], start: 2);
    });

    for (final switchSession in [false, true]) {
      test('${switchSession ? "切走会话" : "取消"}后到达的响应不采纳、不写盘、不进入下次请求', () async {
        const lateBody = 'CANARY-LATE-vqdx', task = 'CANARY-ASYNC-ubmw';
        final original = f.session
          ..record('user', _visible)
          ..record('assistant', '完成');
        await f.storage.save(original);
        final arrived = Completer<void>(),
            release = Completer<void>(),
            returned = Completer<void>();
        f.model.replies.add((res) async {
          arrived.complete();
          await release.future;
          res.write(
            jsonEncode(
              ModelLoopback.answer(lateBody, usage: {'prompt_tokens': 52}),
            ),
          );
          returned.complete();
        });
        final result = expectLater(
          f.send(question: task, checkpoint: true),
          throwsA(isA<AiEndpointException>()),
        );
        await arrived.future;
        expect(jsonEncode(f.model.bodies.single), contains(task));
        final pending = await f.disk(original);
        expect(pending.pendingTask!['text'], task);
        expect(pending.pendingTask!['budget']['modelRequests'], 1);
        if (switchSession) {
          f.session = ChatSession(f.term.id);
        } else {
          f.turn.stop();
        }
        release.complete();
        await returned.future;
        await result;
        expect(f.dispatch.message, isNull);
        expect(f.turn.run.budget.usageCounts['reportedRequests'], 0);
        expect(f.turn.run.state.body, isNot(contains(lateBody)));
        final saved = await f.disk(original);
        expect(saved.pendingTask, isNull);
        for (final state in [saved, original]) {
          expect(state.messages.map((m) => m['content']), [_visible, '完成']);
          expect(jsonEncode(state.toJson()), isNot(contains(lateBody)));
        }
        f.model.reply(_reply);
        await f.send(question: '继续 CANARY-NEXT-fspm');
        expect(f.model.bodies, hasLength(2));
        expect(jsonEncode(f.model.bodies.last), contains('CANARY-NEXT-fspm'));
        await f.check([lateBody, task, if (switchSession) _visible], start: 1);
      });
    }

    test('工具往返之间撤销授权，阻止带记忆的后续请求', () async {
      const memory = 'CANARY-REVOKED-pcat';
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      await f.remember('我喜欢声乐练习 $memory');
      f.model.tool('describe_numbers', {
        'values': [2, 4],
      });
      final first = f.model.replies.removeLast();
      f.model.replies.add((res) {
        f.consents.revokeOrigin(f.model.endpoint.url);
        return first(res);
      });
      await expectLater(
        f.send(),
        throwsA(
          isA<AiEndpointException>().having(
            (e) => e.message,
            '原因',
            contains('记忆授权'),
          ),
        ),
      );
      expect(jsonEncode(f.model.bodies.single), contains(memory));
      expect(f.turn.run.budget.usageCounts['usageRequests'], 1);
      expect(f.dispatch.message, isNull);
      expect(
        jsonEncode((await f.disk(f.session)).toJson()),
        isNot(contains(memory)),
      );
      f.model.reply(_reply);
      await f.send(question: '继续 $_visible');
      expect(jsonEncode(f.model.bodies.last), contains(_visible));
      await f.check([memory], start: 1);
    });
    for (final compact in [false, true]) {
      test('${compact ? "压缩" : "重置"}后默认历史与获准回查均不含边界前原文', () async {
        const old = 'CANARY-OLD-xyfi';
        const summary = 'CANARY-SUM-bkru';
        final session = f.session;
        session.record('user', '$_basis $old');
        session.record('assistant', '旧回复');
        if (compact) {
          session.compact(2, summary);
        } else {
          session.summary = summary;
          session.reset();
        }
        session.record('user', '$_basis $_visible');
        session.record('assistant', '新回复');
        await f.history();
        expect(jsonEncode(f.model.bodies.first), contains(_visible));
        if (compact) {
          expect(jsonEncode(f.model.bodies.first), contains(summary));
        }
        await f.check([old, if (!compact) summary], retained: true);
        expect(jsonEncode((await f.disk(session)).messages), contains(old));
      });
    }

    test('跨会话隔离原文、会话记忆、检查点和授权回查', () async {
      const old = 'CANARY-CHAT-ovnp',
          memory = 'CANARY-MEM-nhsr',
          task = 'CANARY-TASK-igkl';
      final a = f.session;
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      await f.remember('我喜欢分段练习 $memory');
      a.record('user', '$_basis $old');
      a.record('assistant', '旧回复');
      f.model.reply('收到');
      await f.send();
      final first = jsonEncode(f.model.bodies.single);
      expect(first, contains(old));
      expect(first, contains(memory));
      a.pendingTask = {'text': task, 'session': a.id};
      await f.storage.save(a);
      expect(jsonEncode((await f.disk(a)).toJson()), contains(task));
      f.session = ChatSession(f.term.id)
        ..record('user', '$_basis $_visible')
        ..record('assistant', '新回复');
      await f.history();
      await f.check([old, memory, task], start: 1);
    });

    test('移除中间问答后检索保留前后记录', () async {
      const removed = 'CANARY-DELETE-bznd', last = 'CANARY-LAST-arsi';
      for (final value in [_visible, removed, last]) {
        f.session
          ..record('user', '$_basis $value')
          ..record('assistant', '收到');
      }
      await f.storage.save(f.session);
      expect(jsonEncode((await f.disk(f.session)).toJson()), contains(removed));
      // 当前没有单条删除入口，按保留两侧消息的删除后状态验证。
      f.session.messages.removeRange(2, 4);
      await f.storage.save(f.session);
      f.session = await f.disk(f.session);
      await f.history();
      expect(f.toolResult('request_context', _history), contains(last));
      await f.check([removed]);
    });

    test('删除记忆后自动召回和实际搜索都只返回保留项', () async {
      const removed = 'CANARY-FORGET-zncm';
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      final old = await f.remember('我经常参加声乐练习 $removed');
      await f.remember('我喜欢练习绘画 $_visible');
      f.model.tool('search_memories', _search);
      f.model.reply('收到');
      await f.send();
      expect(f.toolResult('search_memories', _search), contains(removed));
      expect(jsonEncode(f.model.bodies.first), contains(removed));
      await f.store.remove(old.id);
      final fresh = MemoryStore(root: f.store.root, keyProvider: f.key);
      expect((await fresh.load()).single.text, contains(_visible));
      expect(await fresh.getById(old.id), isNull);
      f.model.tool('search_memories', _search);
      f.model.reply(_reply);
      await f.send();
      expect(f.toolResult('search_memories', _search), contains(_visible));
      expect(jsonEncode(f.model.bodies[2]), contains(_visible));
      await f.check([removed], start: 2);
    });

    test('撤销记忆授权后不外发，旧问答不经历史绕过权限', () async {
      const old = 'CANARY-REVOKE-fsck';
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      await f.remember('我喜欢参加练习 $old');
      f.model.reply('收到 $old');
      await f.send();
      expect(jsonEncode(f.model.bodies.first), contains(old));
      f.consents.revokeOrigin(f.model.endpoint.url);
      f.model.reply(_reply);
      await f.send(question: '继续 $_visible');
      expect(jsonEncode(f.model.bodies.last), contains(_visible));
      expect(
        jsonEncode(f.model.bodies.last['tools']),
        isNot(contains('search_memories')),
      );
      await f.check([old], start: 1, retained: true);
    });

    test('替换附件后相同编号只读新文件，工具正文不写入会话', () async {
      const old = 'CANARY-FILE-evwu';
      for (final value in [old, _visible]) {
        final doc = SelectedDocument.parse('txt', utf8.encode(value));
        f.model.tool('read_file', {'file': 1});
        f.model.reply(_reply);
        await f.send(
          files: [
            (
              name: 'note.txt',
              content: doc,
              image: null,
              mime: null,
              view: null,
            ),
          ],
        );
        expect(f.toolResult('read_file', {'file': 1}), contains(value));
      }
      await f.check([old], start: 2);
      expect(
        jsonEncode((await f.disk(f.session)).toJson()),
        isNot(contains(_visible)),
      );
    });
  }, skip: !aiBuiltinEnabled);
}
