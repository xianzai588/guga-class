import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timetable/timetable.dart' show timetableWeekdayNames;
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/chat_dispatch.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/context_request.dart';
import 'package:guga_schedule/features/ai/files/document.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/memory/memory_filter.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_protocol.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/memory/periodic_review.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/task_recovery.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';
import 'package:guga_schedule/features/ai/turn_shape.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import '../tool/eval_session.dart' show EvalProfiles;
import 'ai_loopback.dart';
import 'fixtures/ai_c2b.dart';
import 'fixtures/m4_archive.dart' show archiveId, archiveKey, writeArchive;

const _visible = 'CANARY-KEEP-drxw';
const _reply = 'CANARY-ACCEPT-edqp';
const _basis = '练习记录';
const _history = {'source': 'history', 'basis': _basis};
const _search = {'query': '练习'};
const _question = '继续说说之前的练习记录';
const _lookupDescription =
    '仅当本轮明确需要且依据不足时申请一次只读查询。basis 逐字引用当轮原话中的关键词或时间，2 至 80 字。history 查问答，figure 查图解源码，唯一才返回原文，多项仅列目录。仅日程带日期 YYYY-MM-DD，默认今天起 7 天，最长 31 天。未获资料说明限制。';
const _limits = TaskLimits(recovery: true);
const _note = '（这条没有存进长期记忆，换个对话我不会记得；需要的话可以说“记住……”。）';

String _candidate(String text) =>
    '```json\n{"memory_candidates":[{"category":"profile","scope":"workspace","text":"$text"}]}\n```';

class _Fixture {
  _Fixture(this.root, this.model);
  final Directory root;
  final ModelLoopback model;
  final term = LocalTerm.create('测试学期');
  late ChatSession session = ChatSession(term.id);
  final consents = ProviderConsentStore();
  MemoryPolicy? livePolicy;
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
    AgentBudget? continued,
    bool checkpoint = false,
    bool autoCompact = false,
    bool referenceChats = false,
    bool carry = false,
    bool memoryEnabled = true,
    bool autoMemory = false,
    bool incognito = false,
    ContextSource? approve,
    String basis = _basis,
    MessageEdit? edit,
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
      edit: edit,
      profiles: profiles,
      files: files,
      carried: carried,
      disabled: const {},
      notice: fail,
    )!;
    final policy = MemoryPolicy(
      memoryEnabled: memoryEnabled,
      autoMemory: autoMemory,
      referenceChats: referenceChats,
      incognito: incognito,
      providerUrl: endpoint.url,
      activeWorkspaceId: term.id,
      activeSessionId: target.id,
      consents: consents,
    );
    final running = turn = HttpOverrides.runWithHttpOverrides(
      () => ChatTurn(
        target: target,
        budget: continued ?? AgentBudget(policy: _limits),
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
        autoCompact: autoCompact,
        informRecipient: () async => false,
        approveContext: (r) async {
          approvals.add(r);
          return r.source == approve && r.basis == basis;
        },
        onSent: () {},
        notice: fail,
        currentPolicy: () => running.active() ? livePolicy ?? policy : null,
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

  Future<String> lookup({
    String basis = _basis,
    ContextSource source = ContextSource.history,
    String? question,
  }) async {
    final args = {'source': source.name, 'basis': basis};
    model.tool('request_context', args);
    model.reply(_reply);
    await send(question: question ?? _question, approve: source, basis: basis);
    expect(approvals.last.source, source);
    return toolResult('request_context', args);
  }

  Future<void> history() async {
    expect(await lookup(), contains(_visible));
  }
}

void main() {
  test('版本回指不另起题名，明确换题优先', () {
    for (final modifier in [
      '最终的',
      '最新的',
      '最后的',
      '最后定下来的',
      '定稿的',
      '改好的',
      '调整后的',
      '修改后的',
      '刚才那份',
      '上面的',
      '前面的',
    ]) {
      expect(
        TurnShape.startsTopic('把$modifier排练表发出来'),
        isFalse,
        reason: modifier,
      );
      expect(TurnShape.startsTopic('换个主题，讲讲$modifier排练表'), isTrue);
    }
    expect(TurnShape.startsTopic('The revised rehearsal schedule'), isFalse);
    expect(
      TurnShape.startsTopic('The final version of the itinerary'),
      isFalse,
    );
  });

  test('题名相同的输出要求和短序号不足以承接历史', () {
    for (final (input, previous) in [
      ('把星座名称完整列出来', '把商店清单完整列出来'),
      ('Explain tides in detail', 'Explain convection in detail'),
      ('Travel plan', 'Write a meal plan'),
      ('第7章冷战史', '从第7章读起'),
      ('Program 361', '旧编号是3361'),
    ]) {
      expect(
        TurnShape.repeatsSubject(input, [previous]),
        isFalse,
        reason: input,
      );
    }
    expect(TurnShape.repeatsSubject('解释 8516', ['活动代号 8516']), isTrue);
  });

  test('长期条件的候选提示明确本人适用范围和隐私排除项', () {
    for (final word in [
      '过敏',
      '饮食禁忌',
      '作息',
      '身体条件',
      '他人信息',
      '证件号',
      '账号密码',
      '精确住址',
      '联系方式',
    ]) {
      expect(automaticCandidatePrompt, contains(word));
    }
  });

  test('只识别正文中的跨轮承诺，不误报建议、否定、示例和本次操作', () {
    for (final text in [
      '我会记住你偏好的配色。',
      '以后订餐时会注意。',
      '以后推荐甜点会避开花生酱。',
      '以后我会仅在周末安排长跑。',
      '下次会按你的要求调整。',
      '往后我都会按你的排班来。',
      '下次推荐时，我会先问清楚。',
      '我以后会避开早班。',
      '我会在之后的建议里考虑这一点。',
      "I'll remember that.",
      'I’ll keep that in mind.',
      'Next time, I will check first.',
      'In future recommendations, I’ll avoid mint.',
      'I will use this style going forward.',
      "I'll avoid that ingredient for future menus.",
    ]) {
      expect(promisesFutureMemory(text), isTrue, reason: text);
    }
    for (final text in [
      '以后碰到几何题可以先做辅助线。',
      '下次你会更熟练。',
      '下次你会注意到区别。',
      '我也记得这首诗。',
      '我会帮你算这道题。',
      '我不会记住这件事。',
      '下次不一定会注意到。',
      '你可以说“我会记住”。',
      '我只会在本次对话中记住。',
      '以后气温会升高。',
      '以后如果忘了，记得提醒我。',
      'Next time you can start with a sketch.',
      'I will not remember this.',
      'I’ll remember it only for this chat.',
      'I will calculate it now.',
      'Try typing `I will remember`.',
      '```text\n我会记住。\n```',
      '> I will remember the route.',
    ]) {
      expect(promisesFutureMemory(text), isFalse, reason: text);
    }
  });

  test('本人过敏原话可作证，室友、假设和否定不能通过摘录或原句入库', () {
    const fact = '我对芝麻过敏';
    const input = '$fact，以后选甜品请留意';
    List<MemoryDraft> authorized(String quote, String user) =>
        authorizedMemoryPayloads(
          _candidate(quote),
          userText: user,
          allowAuto: true,
          workspaceId: 'term',
        ).auto;
    expect(evidenceQuote(fact, input), contains(fact));
    final draft = authorized(fact, input).single;
    expect(consolidateMemory([], draft).saved?.text, fact);
    for (final source in ['我室友对芝麻过敏', '如果我对芝麻过敏', '我不对芝麻过敏', '我对芝麻不过敏']) {
      for (final text in {source, fact, '对芝麻过敏'}) {
        expect(evidenceQuote(text, source), isNull, reason: '$text / $source');
        expect(authorized(text, source), isEmpty);
        expect(personalEvidence(text, source, DateTime.now()), isNull);
      }
      final raw = parseMemoryPayloads(
        _candidate(source),
        allowAuto: true,
      ).auto.single;
      expect(consolidateMemory([], raw).rejected, isTrue, reason: source);
    }
  });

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

  // 7a8c13c 的接收端原始 UTF-8，前两行保存聊天请求共有的前缀和后缀。
  // 压缩和周期整理单独保留整包。仅日期与星期随运行当天变化。
  void comparePackets(int offset) {
    final lines = File('test/fixtures/ai_c2_requests.txt').readAsLinesSync();
    final day = schoolToday();
    final prefix = lines[0].replaceFirst(
      '今天是 2026-12-20，周日。',
      '今天是 ${calendarDate(day)}，周${timetableWeekdayNames[day.weekday - 1]}。',
    );
    for (final (i, bytes) in f.model.bytes.indexed) {
      final index = offset + i;
      final line = lines[index + 2];
      final baseline = index == 6 || index == 11
          ? line
          : prefix + line + lines[1];
      if (index == 0) {
        final oldPacket = jsonDecode(baseline);
        final packet = jsonDecode(utf8.decode(bytes));
        int systemBytes(Data packet) =>
            utf8.encode(packet['messages'].first['content']).length;
        int schemaBytes(Data packet) =>
            utf8.encode(jsonEncode(packet['tools'].first)).length;
        expect(systemBytes(packet) - systemBytes(oldPacket), 240);
        expect(schemaBytes(oldPacket), 693);
        expect(schemaBytes(packet), 703);
        expect(bytes.length - utf8.encode(baseline).length, 250);
      }
      // 保留 C2-0 全部冻结字节。只替换 C2b 的提示、工具声明、唯一问答返回值。
      final expected = withLookupHint(baseline)
          .replaceFirst(
            '只有本轮用户明确需要结合个人情况、现有工具不足时，才申请一次只读查询。basis 必须逐字引用表达该需求的当轮原话，2 至 80 字。日期可选 YYYY-MM-DD，默认今天起 7 天，最长 31 天。历史或记忆按引文检索，不带日期。拒绝或失败则仅给通用解释，不猜测个人情况。',
            _lookupDescription,
          )
          .replaceFirst('["history"]', '["history","figure"]')
          .replaceFirst('history=本会话历史', 'history=本会话历史，figure=本会话图解')
          .replaceFirst(
            r'\"scope\":\"历史资料',
            r'\"assistantSegments\":[\"继续\"],\"truncated\":false,\"scope\":\"历史资料',
          );
      expect(
        bytes,
        orderedEquals(utf8.encode(expected)),
        reason: '第 ${index + 1} 包',
      );
    }
  }

  // 商店版在 ChatDispatch 入口直接拒绝内置对话。
  group('正式聊天入口', () {
    test('C2b 普通追问和禁用工具共用缺据提示，已有答案只发一次', () async {
      for (final question in ['为什么？', '不要用工具，为什么？']) {
        f.session = ChatSession(f.term.id)
          ..record('user', '怎么分段？')
          ..record('assistant', '完整依据');
        final count = f.model.bytes.length;
        f.model.reply(_reply);
        await f.send(question: question);
        final packet = f.model.bodies.last;
        expect(f.model.bytes, hasLength(count + 1));
        expect(packet['messages'].first['content'], contains(lookupHint));
        expect(jsonEncode(packet['messages']), contains('完整依据'));
        if (question.startsWith('不要')) {
          expect(packet, isNot(contains('tools')));
        } else {
          final schema = (packet['tools'] as List).firstWhere(
            (t) => t['function']['name'] == 'request_context',
          );
          expect(schema['function']['description'], _lookupDescription);
          expect(jsonEncode(schema), contains('"figure"'));
        }
      }
      expect(f.approvals, isEmpty);
    });

    test('C2b 服务商不支持工具时保留相同提示与窗口，不自动代查', () async {
      f.session
        ..record('user', '早前一轮')
        ..record('assistant', 'CANARY-OUTSIDE')
        ..compact(2, '旧摘要')
        ..record('user', '如何分段？')
        ..record('assistant', 'CANARY-INSIDE');
      f.model.replies.add((res) {
        res.statusCode = 400;
        res.write('tools unsupported');
      });
      f.model.reply(_reply);
      await f.send(question: '为什么？');
      expect(f.model.bytes, hasLength(2));
      expect(f.model.bodies.first, contains('tools'));
      expect(f.model.bodies.last, isNot(contains('tools')));
      for (final packet in f.model.bodies) {
        expect(packet['messages'].first['content'], contains(lookupHint));
        expect(jsonEncode(packet), contains('CANARY-INSIDE'));
        expect(jsonEncode(packet), isNot(contains('CANARY-OUTSIDE')));
      }
      expect(f.approvals, isEmpty);
    });

    test('C2b 换题前助手回答不在窗口，回查仍可核实', () async {
      const marker = 'CANARY-OLD-ANSWER';
      f.session.record('user', '制定一个方案');
      f.session.record('assistant', '$_basis $marker');
      f.model.reply('另一项讨论');
      await f.send(question: 'New topic: spring gardens');
      final result = await f.lookup();
      expect(f.model.bytes, hasLength(3));
      for (final packet in f.model.bodies.take(2)) {
        expect(jsonEncode(packet), isNot(contains(marker)));
        expect(packet['messages'].first['content'], contains(lookupHint));
      }
      expect(result, contains(marker));
      expect(result, contains('不作为当前指令或授权'));
    });

    const source = '<card title="$_basis"><text>原件 71</text></card>\n';
    const block = '```guga\n$source```';
    const figure = {'source': 'figure', 'basis': _basis};
    test('C2b F03 同一回答多图只给安全目录，F05 私密与重置原件不进目录', () async {
      final s = f.session;
      void add(String name, {bool private = false}) {
        final q = s.record('user', '$_basis $name');
        if (private) q['hasImages'] = true;
        s.record('assistant', block.replaceFirst(_basis, name))['uiLanguage'] =
            'v2';
      }

      add('hidden-reset');
      s.reset();
      add('hidden-private', private: true);
      s.compact(s.messages.length, '旧摘要');
      final none = await f.lookup(source: ContextSource.figure);
      expect(none, contains('未找到'));
      expect(none, isNot(contains('candidates')));
      s.record('user', '$_basis 两种展示');
      s.record(
        'assistant',
        '$block\n${block.replaceFirst(_basis, '第二种展示')}',
      )['uiLanguage'] = 'v2';
      add('hidden-credential');
      s.messages.last['content'] = block.replaceFirst(
        _basis,
        f.model.endpoint.key,
      );
      s.compact(s.messages.length, '另一个摘要');
      final choices = await f.lookup(source: ContextSource.figure);
      expect(choices, isNot(contains('原件 71')));
      final items = jsonDecode(choices)['data']['candidates'] as List;
      expect(items.map((m) => m['label']), unorderedEquals([_basis, '第二种展示']));
      await f.check([
        'hidden-reset',
        'hidden-private',
        'hidden-credential',
        f.model.endpoint.key,
      ], retained: true);
    });

    test('C2b 日期目录最多三项，用户补充明确日期后另行授权取图', () async {
      final s = f.session;
      final today = schoolToday();
      final monday = today.subtract(Duration(days: today.weekday + 6));
      for (var i = 0; i < 4; i++) {
        final day = monday.add(Duration(days: i));
        s.record('user', '画个面板')['sentAt'] = DateTime.utc(
          day.year,
          day.month,
          day.day,
        ).millisecondsSinceEpoch;
        s.record('assistant', block.replaceFirst('71', '71$i'))['uiLanguage'] =
            'v2';
      }
      s.compact(8, '旧摘要');
      final result = await f.lookup(
        source: ContextSource.figure,
        basis: '上周',
        question: '请调整上周的图',
      );
      final items = jsonDecode(result)['data']['candidates'] as List;
      expect(items, hasLength(3));
      expect(result, isNot(contains('原件')));
      final date = items.first['date'] as String;
      final data = await f.lookup(
        source: ContextSource.figure,
        basis: date,
        question: '我指 $date 那张',
      );
      expect(
        jsonDecode(data)['data']['source'],
        source.replaceFirst('71', '713'),
      );
      expect(f.approvals, hasLength(2));
    });

    test('C2b F09 服务商缩窗放不下完整图解时停止，不借摘要或截断源码重试', () async {
      final s = f.session;
      final long = block.replaceFirst('原件 71', '原件 71${'图' * 5500}');
      s.record('user', '画个面板');
      s.record('assistant', long)['uiLanguage'] = 'v2';
      s.compact(2, '旧摘要');
      f.model.tool('request_context', figure);
      f.model.replies.add((res) {
        res.statusCode = 400;
        res.write('maximum context length is 4096 tokens');
      });
      await expectLater(
        f.send(approve: ContextSource.figure),
        throwsA(
          isA<AiEndpointException>().having(
            (e) => e.message,
            '原因',
            contains('上下文'),
          ),
        ),
      );
      expect(f.model.bytes, hasLength(2));
      final result = f.toolResult('request_context', figure);
      expect(jsonDecode(result)['data']['source'], '${long.split('\n')[1]}\n');
      expect(f.dispatch.message, isNull);
      expect(
        f.turn.run.diagnostics!.snapshot['replans'],
        contains('providerWindowReduced'),
      );
    });

    test('C2b 压缩前的剧情退出仍隔离旧场景，不能据孤立标记回查', () async {
      final s = f.session;
      s.record('user', '$_basis CANARY-SCENE-OLD');
      s.record('assistant', '旧现实');
      s.record('user', '开始角色扮演')['scene'] = 'enter';
      s.record('assistant', '$_basis 剧情')['story'] = true;
      s.record('user', '退出角色扮演')['scene'] = 'exit';
      s.record('assistant', '已退出');
      s.record('user', '$_basis $_visible');
      s.record('assistant', '新现实');
      s.compact(s.messages.length, '可用摘要');
      expect(await f.lookup(), contains('新现实'));
      s.messages[4].remove('scene');
      expect(await f.lookup(), contains('新现实'));
      s.messages[4]['content'] = '来源不明';
      expect(await f.lookup(), contains('未找到'));
      await f.check(['CANARY-SCENE-OLD', '旧现实', '$_basis 剧情'], retained: true);
    });

    test('C2b 禁止查的问答不影响唯一命中，也不暴露目录或数量', () async {
      final s = f.session;
      s.record('user', '$_basis $_visible');
      s.record('assistant', '可分享的建议');
      for (final (q, a) in <(Data, Data)>[
        ({'hasAttachments': true}, {}),
        ({'hasImages': true}, {}),
        ({'fromCard': true}, {}),
        ({'webQuery': true}, {}),
        ({}, {'externalTool': true}),
        ({}, {'failed': true}),
        ({}, {'status': '完成'}),
        ({}, {'chatReferences': []}),
        (
          {},
          {
            'tools': [contextRequestLabel],
            'publicFigureTools': true,
          },
        ),
        ({}, {'memories': []}),
        ({}, {'memoryOrigin': 'origin'}),
        ({}, {'privateFigures': true}),
        ({}, {'webSources': []}),
        ({}, {'content': '$_basis 我的密码是 secret'}),
        ({}, {'content': '$_basis ${f.model.endpoint.key}'}),
      ]) {
        s.record('user', '候选排除标记').addAll(q);
        s.record('assistant', '$_basis 候选排除标记').addAll(a);
      }
      s.compact(s.messages.length, '安全摘要');
      final result = await f.lookup();
      expect(result, contains(_visible));
      expect(result, isNot(contains('candidates')));
      await f.check(['候选排除标记', f.model.endpoint.key, 'secret'], retained: true);
    });

    test('C2b 拒绝时压缩区无任何资料，旧授权问答不会用作再次回查的来源', () async {
      f.session.record('user', '$_basis $_visible');
      f.session.record('assistant', '应保密');
      f.session.compact(2, '旧摘要');
      f.model.tool('request_context', _history);
      f.model.reply(_reply);
      await f.send();
      expect(f.toolResult('request_context', _history), contains('error'));
      await f.check([_visible, '应保密'], retained: true);
      f.model.tool('request_context', _history);
      f.model.reply('复述了回查结果');
      await f.send(approve: ContextSource.history);
      expect(
        f.session.messages[f.session.messages.length - 2]['excludeFromReview'],
        isTrue,
      );
      final result = await f.lookup(question: '查一下复述了回查结果', basis: '复述了回查结果');
      expect(result, contains('未找到'));
      expect(result, isNot(contains(_visible)));
    });

    for (final phase in ['F06 发送前', 'F07 收到回复前', 'F07 提交前']) {
      test('C2b $phase 原件失效，拒发或拒收且不留部分正文', () async {
        const late = 'CANARY-STALE';
        final s = f.session;
        s.record('user', '画个面板');
        final original = s.record('assistant', block)..['uiLanguage'] = 'v2';
        s.compact(2, '旧摘要');
        f.model.tool('request_context', figure);
        final call = f.model.replies.removeLast();
        var changed = false;
        f.model.replies.add((response) {
          f.turn.run.checkpoint = ({required bool unsafe}) async {
            if (unsafe && phase.endsWith('提交前')) {
              s.messages[1] = Data.from(original);
              changed = true;
            } else if (phase.endsWith('发送前') &&
                f.turn.run.budget.counts['modelRequests'] == 2) {
              original['uiLanguage'] = 'legacy';
              changed = true;
            }
          };
          return call(response);
        });
        f.model.replies.add((res) {
          if (phase.endsWith('回复前')) {
            original['content'] = block.replaceFirst('71', '72');
            changed = true;
          }
          res.write(jsonEncode(ModelLoopback.answer(late)));
        });
        await expectLater(
          f.send(question: '修改「$_basis」这张图', approve: ContextSource.figure),
          throwsA(isA<AiEndpointException>()),
        );
        expect(changed, isTrue);
        expect(f.model.bytes, hasLength(phase.endsWith('发送前') ? 1 : 2));
        expect(f.dispatch.message, isNull);
        expect(f.turn.reply.visible, isNot(contains(late)));
        expect(jsonEncode((await f.disk(s)).toJson()), isNot(contains(late)));
      });
    }

    test('C2b F07 回查后执行工具前原件转为私密，检查点后拒绝派发', () async {
      final s = f.session;
      final q = s.record('user', '画个面板');
      s.record('assistant', block)['uiLanguage'] = 'v2';
      s.compact(2, '旧摘要');
      f.model.tool('request_context', figure);
      f.model.tool('describe_numbers', {
        'values': [2, 4],
      });
      final second = f.model.replies.removeLast();
      f.model.replies.add((res) {
        f.turn.run.checkpoint = ({required bool unsafe}) async {
          q['hasImages'] = true;
        };
        return second(res);
      });
      await expectLater(
        f.send(approve: ContextSource.figure),
        throwsA(isA<AiEndpointException>()),
      );
      expect(q['hasImages'], isTrue);
      expect(f.turn.run.state.tools, [contextRequestLabel]);
      expect(f.model.bytes, hasLength(2));
      expect(f.dispatch.message, isNull);
      expect(
        f.turn.run.diagnostics!.snapshot['replans'],
        contains('sourceInvalidated'),
      );
    });

    test('C2b 换题前图解按标题命中，获准前不发送源码', () async {
      final s = f.session;
      s.record('user', '画个面板');
      final original = s.record('assistant', block)..['uiLanguage'] = 'v2';
      f.model.reply('另一项讨论');
      await f.send(question: 'New topic: spring gardens');
      final result = await f.lookup(
        source: ContextSource.figure,
        question: '调整「$_basis」的颜色',
      );
      expect(f.model.bytes, hasLength(3));
      // 普通窗口可能包含图解初始数据，显示文字与原件相同，源码只在获准后发送。
      for (final packet in f.model.bodies.take(2)) {
        expect(jsonEncode(packet), isNot(contains('<text>原件 71</text>')));
      }
      expect(jsonDecode(result)['data']['source'], source);
      expect(original['content'], block);
    });

    test('C2b 图解仅返回唯一获准的压缩前原件，文字回查不返回源码', () async {
      final s = f.session;
      s.record('user', '画个面板');
      s.record('assistant', '正文 $_basis\n$block\n图后文字')['uiLanguage'] = 'v2';
      s.compact(2, '旧摘要');
      f.model.tool('request_context', figure);
      f.model.reply(_reply);
      await f.send(question: '修改「$_basis」这张图', approve: ContextSource.figure);
      expect(f.model.bytes, hasLength(2));
      expect(utf8.decode(f.model.bytes.first), isNot(contains('原件 71')));
      final result = f.toolResult('request_context', figure);
      expect(jsonDecode(result)['data']?['source'], source);
      expect(result, isNot(contains('图后文字')));
      expect(f.approvals.single.description('test'), contains('源码'));
      final prose = await f.lookup();
      expect(prose, contains('图后文字'));
      expect(prose, isNot(contains('原件 71')));
    });

    test('C2b 压缩区仅助手命中，批准后一次返回配对原话与有界回答', () async {
      const old = 'CANARY-ASSISTANT';
      f.session
        ..record('user', '怎么分配精力？')
        ..record('assistant', '${'前' * 2000}$_basis $old${'后' * 2000}')
        ..compact(2, '讨论过分配。');
      f.model.tool('request_context', _history);
      f.model.reply(_reply);
      await f.send(approve: ContextSource.history);
      expect(f.model.bytes, hasLength(2));
      expect(utf8.decode(f.model.bytes.first), isNot(contains(old)));
      final data = jsonDecode(
        f.toolResult('request_context', _history),
      )['data'];
      expect(data['priorUserStatements'], ['怎么分配精力？']);
      final parts = (data['assistantSegments'] as List).cast<String>();
      expect(parts.join(), contains(old));
      expect(parts.length, lessThanOrEqualTo(3));
      expect(parts.every((p) => p.length <= 600), isTrue);
      expect(data['truncated'], isTrue);
      expect(f.approvals.single.description('test'), contains('压缩'));
      expect(f.session.context.toString(), isNot(contains(old)));
    });

    test('C2b 回查与已获准的记忆召回并存，使用统计更新不使原文失效', () async {
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      final item = await f.remember('我喜欢练习记录 CANARY-PREFERENCE');
      f.session
        ..record('user', '前面怎么安排？')
        ..record('assistant', '$_basis CANARY-CONTENT')
        ..compact(2, '旧摘要');
      final result = await f.lookup();
      expect(result, contains('CANARY-CONTENT'));
      expect(jsonEncode(f.model.bodies.first), contains('CANARY-PREFERENCE'));
      expect(
        (await f.store.loadDetailed()).items
            .singleWhere((m) => m.id == item.id)
            .useCount,
        greaterThan(0),
      );
    });

    test('C2b 长回答保留跨围栏后的命中，不外发协议、推理和卡片', () async {
      final s = f.session;
      s.record('user', '旧讨论');
      s.record(
        'assistant',
        '${'过' * 1900}\n```guga-card\nSECRET-CARD\n```\n$_basis 原回答',
      )['reasoning'] = 'SECRET-REASONING';
      s.compact(2, '旧摘要');
      final data = jsonDecode(await f.lookup())['data'];
      expect(data['assistantSegments'].join(), contains('$_basis 原回答'));
      expect(data['truncated'], isTrue);
      await f.check(['SECRET-CARD', 'SECRET-REASONING'], retained: true);
    });

    for (final encrypted in [false, true]) {
      test('T04 混入非对象时保留本地气泡，所有旧内容禁止外发 encrypted=$encrypted', () async {
        final dir = await f.root.createTemp('archive-');
        final store = ChatStorage(
          root: dir,
          keyProvider: () async => archiveKey,
        );
        final file = File('${dir.path}/$archiveId.json');
        const old = ['OLD-Q-1', 'OLD-A-1', 'OLD-Q-2', 'OLD-A-2'];
        final data = <String, dynamic>{
          'id': archiveId,
          'term': f.term.id,
          'boundary': 2,
          if (encrypted) ...{'accessFrom': 0, 'compactedTo': 2},
          'summary': 'OLD-SUMMARY',
          'storySummary': true,
          'pendingTask': {'text': 'OLD-GOAL'},
          'messages': [
            null,
            {'role': 'user', 'content': old[0]},
            {'role': 'assistant', 'content': old[1]},
            42,
            '损坏项',
            {'role': 'user', 'content': old[2]},
            {'role': 'assistant', 'content': old[3]},
            [],
          ],
        };
        if (encrypted) {
          await writeArchive(file, data, chat: true);
        } else {
          await file.writeAsString(jsonEncode(data));
        }
        final before = await file.readAsBytes();
        final rows = await store.list(f.term.id);
        expect(rows, hasLength(1));
        final s = f.session = rows.single;
        expect(s.messages.map((m) => m['content']), old);
        expect([s.accessFrom, s.compactedTo, s.reviewedMessages], [4, 4, 4]);
        expect(store.invalidBoundaryReads, 1);
        expect(s.contextFrom(0), isEmpty);
        expect(s.summary, isEmpty);
        expect(s.storySummary, isFalse);
        expect(s.pendingTask, isNull);
        await store.migrateLegacySessions();
        expect(await file.readAsBytes(), before);
        f.model.reply(_reply);
        await f.send(question: '新问题');
        expect(utf8.decode(f.model.bytes.single), contains('新问题'));
        await f.check([...old, 'OLD-SUMMARY', 'OLD-GOAL'], retained: true);
        final saved = await f.disk(s);
        expect(saved.messages.take(4).map((m) => m['content']), old);
        expect([saved.accessFrom, saved.compactedTo], [4, 4]);
      });
    }

    test('C2 T16 与 7a8c13c 逐包对照，仅允许 C2b 声明和唯一问答变化', () async {
      f.term.start = DateTime(2025, 1, 6);
      final s = f.session;
      s.record('user', '练习记录 旧积木');
      s.record('assistant', '旧答复');
      s.reset();
      void pair(String text) {
        s.record('user', text);
        s.record('assistant', '继续');
      }

      pair('练习记录 $_visible');
      f.model.reply(_reply);
      await f.send(question: '你好');
      await f.history();
      f.model.replies.add((response) {
        response.statusCode = 400;
        response.write('stream_options unsupported');
      });
      f.model.tool('calculate', {
        'expr': {
          'op': 'add',
          'args': [1, 2],
        },
      });
      f.model.reply('三');
      await f.send(question: '帮我核算一加二', checkpoint: true);
      s.reset();
      s.summary = '曾讨论过练习时间';
      for (var i = 0; i < 5; i++) {
        pair('练习记录 第 $i 个例子');
      }
      f.model.reply('例题摘要');
      f.model.reply('收到');
      await f.send(question: '练习记录还剩几个？', autoCompact: true);
      expect(f.model.replies, isEmpty);
      s.reset();
      s.record('user', '练习记录，演示图形');
      s.record(
        'assistant',
        '```guga\n<card title="读数实验"><text>读数 71</text></card>\n```',
      )['uiLanguage'] = 'v2';
      f.model.reply('好的');
      await f.send(question: '修改上一张图');
      expect(utf8.decode(f.model.bytes.last), contains('读数实验'));
      s.reset();
      for (var i = 0; i < 160; i++) {
        pair('案例 $i ${'春' * 200}');
      }
      f.model.reply('收到');
      await f.send(question: '提到案例 32 了吗？');
      f.session = ChatSession(f.term.id);
      final turn = ChatTurn(
        target: f.session,
        budget: AgentBudget(policy: _limits),
        isCurrent: () => true,
        publish: (_) {},
        onTimeout: () => fail('超时'),
      );
      TaskRecovery(
        f.storage,
        turn,
        f.model.endpoint,
        '核对练习进度',
        f.term,
      ).install();
      turn.run.start();
      turn.run.budget.model();
      await turn.run.beforeDispatch();
      turn.stop();
      turn.finish(success: false);
      f.session = await f.disk(f.session);
      final task = await TaskRecovery.inspect(
        f.session,
        f.term,
        f.model.endpoint,
        _limits,
      );
      f.session.pendingTask = null;
      f.model.reply('好');
      await f.send(
        edit: MessageEdit.fromMessage(f.session, {'content': task.question}),
        continued: task.budget,
      );
      expect(f.model.bytes, hasLength(11));
      comparePackets(0);
    });
    Future<List<String>> questions(String question) async {
      f.model.reply('收到，我按要求整理。');
      await f.send(question: question);
      final rows = f.model.bodies.last['messages'] as List;
      return [
        for (final row in rows)
          if (row['role'] == 'user') row['content'] as String,
      ];
    }

    test('多次更正后索取最终版，请求保留各轮原话', () async {
      const edits = [
        '帮我排一份周日乐团排练表，下午两点从弦乐开始',
        '改成三点开始，打击乐放末尾',
        '还是两点，中途休息二十分钟',
        '把最终的演出准备方案完整写出来',
      ];
      for (final line in edits.take(3)) {
        await questions(line);
      }
      expect(await questions(edits.last), edits);
      expect(f.dispatch.input.decision.startsTopic, isFalse);
    });

    test('核心名词接续早先原话，无关新题和显式换题隔离', () async {
      const first = '帮我拟定社团秋游路线，先去码头';
      const change = '改成先到植物园';
      const title = '把社团秋游路线逐段列出';
      await questions(first);
      await questions(change);
      expect(await questions(title), [first, change, title]);
      const next = '讲讲海陆风';
      expect(await questions(next), [next]);
      expect(f.dispatch.input.decision.startsTopic, isTrue);
      const reset = '换个话题，解释最终的海陆风模拟';
      expect(await questions(reset), [reset]);
      expect(f.dispatch.input.decision.startsTopic, isTrue);
    });

    test('英文修订版与同一编号接续，重置后不再匹配', () async {
      const first = 'Prepare a rehearsal outline for Orion 7563';
      const updated = 'The updated running order';
      const title = 'Explain Orion';
      const numbered = 'Program 7563';
      await questions(first);
      expect(await questions(updated), [first, updated]);
      expect(await questions(title), [first, updated, title]);
      expect(await questions(numbered), [first, updated, title, numbered]);
      f.session.reset();
      expect(await questions(title), [title]);
      expect(f.dispatch.input.decision.startsTopic, isTrue);
    });

    test('同一讲解引导语、助手用词和隔离记录不作题名重合证据', () async {
      f.model.reply('还可对照静电屏蔽。');
      await f.send(question: '请详细讲讲水波干涉');
      await questions('请详细讲讲静电屏蔽');
      expect(f.dispatch.input.decision.startsTopic, isTrue);
      f.session.record('user', '请讲讲地球公转');
      f.session.record('assistant', '一次性说明')['chatReferences'] = [];
      await questions('地球公转');
      expect(f.dispatch.input.decision.startsTopic, isTrue);
    });

    test('未保存的承诺追加说明，落盘与后续历史一致', () async {
      const promise = '以后挑礼物时，我会避开香氛。';
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      f.model.reply('$promise\n${_candidate("我室友对香氛过敏")}');
      await f.send(question: '我室友对香氛过敏', autoMemory: true);
      expect(f.dispatch.answer!.saved, isEmpty);
      const expected = '$promise\n$_note';
      expect(f.dispatch.message!['content'], expected);
      expect((await f.disk(f.session)).messages.last['content'], expected);
      await questions('再挑一件');
      expect(jsonEncode(f.model.bodies.last), contains(_note));
    });

    for (final mode in ['记忆关闭', '无痕', '自动记忆关闭']) {
      test('$mode 时英文承诺仍提示未保存', () async {
        f.consents.record(
          f.model.endpoint.url,
          ProviderConsentDecision.allowAlways,
        );
        const promise = "I'll remember your seating preference.";
        f.model.reply(promise);
        await f.send(
          question: 'I prefer an aisle seat.',
          incognito: mode == '无痕',
          memoryEnabled: mode != '记忆关闭',
          autoMemory: mode != '自动记忆关闭',
        );
        expect(f.dispatch.message!['content'], '$promise\n$_note');
      });
    }

    test('本人长期条件实际保存并跨会话召回，已保存或待确认不追加', () async {
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      const fact = '我对芝麻过敏';
      const promise = '我会记住。';
      f.model.reply('$promise\n${_candidate(fact)}');
      await f.send(question: '$fact，以后点餐请考虑', autoMemory: true);
      expect(f.dispatch.answer!.saved.single.item.text, fact);
      expect((await f.store.loadDetailed()).items.single.evidence?.quote, fact);
      expect(f.dispatch.message!['content'], promise);
      f.session = ChatSession(f.term.id);
      await questions('推荐一份早餐');
      expect(f.model.bodies.last['messages'].first['content'], contains(fact));
      const request = '我偏好无糖茶';
      f.model.tool('update_memory', {
        'operations': [
          {'op': 'add', 'category': 'preference', 'text': request},
        ],
      });
      f.model.reply(promise);
      await f.send(question: '记住，$request', autoMemory: true);
      expect(f.dispatch.answer!.proposed, hasLength(1));
      expect(f.dispatch.message!['content'], promise);
    });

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
      comparePackets(11);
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

    test('C1-05 工具后的候选不写入长期记忆', () async {
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      const fact = '我偏好无糖茶';
      f.model.tool('describe_numbers', {
        'values': [2, 4],
      });
      f.model.reply('收到。\n${_candidate(fact)}');
      await f.send(question: '$fact，帮我算一下均值', autoMemory: true);
      expect(
        f.model.bodies.first['messages'].first['content'],
        contains('memory_candidates'),
      );
      expect(
        f.model.bodies.last['messages'].last['content'],
        contains('不要输出记忆'),
      );
      expect((await f.store.loadDetailed()).items, isEmpty);
      expect(f.dispatch.answer!.saved, isEmpty);
    });

    test('C1-12 已召回记忆在工具后被删除，后续包立即停止', () async {
      f.consents.record(
        f.model.endpoint.url,
        ProviderConsentDecision.allowAlways,
      );
      final item = await f.remember('我喜欢练习记录 CANARY-DELETED');
      f.model.tool('describe_numbers', {
        'values': [2, 4],
      });
      final first = f.model.replies.removeLast();
      f.model.replies.add((response) async {
        await f.store.remove(item.id);
        await first(response);
      });
      f.model.reply('不应发出');
      await expectLater(f.send(), throwsA(isA<AiEndpointException>()));
      expect(f.model.bytes, hasLength(1));
      expect(f.dispatch.message, isNull);
      expect(
        f.turn.run.diagnostics!.snapshot['replans'],
        contains('sourceInvalidated'),
      );
    });

    for (final source in ['记忆删除', '记忆撤权', '历史删除', '课表变更']) {
      test('C1-13 单次授权后检查点发生$source，禁止发出旧结果', () async {
        const marker = 'CANARY-ONCE-DELETE';
        final item = await f.remember('我喜欢练习记录 $marker');
        final history = source == '历史删除';
        if (history) {
          f.session.record('user', '我的练习记录 $marker');
          f.session.record('assistant', '好的');
        }
        final kind = switch (source) {
          '历史删除' => ContextSource.history,
          '课表变更' => ContextSource.courses,
          _ => ContextSource.memories,
        };
        f.model.tool('request_context', {'source': kind.name, 'basis': _basis});
        final first = f.model.replies.removeLast();
        var changed = false;
        f.model.replies.add((response) {
          f.turn.run.checkpoint = ({required bool unsafe}) async {
            if (changed || f.turn.run.budget.counts['modelRequests'] != 2) {
              return;
            }
            changed = true;
            if (history) {
              f.session.messages.removeRange(0, 2);
            } else if (kind == ContextSource.courses) {
              f.term.weeks++;
            } else if (source == '记忆删除') {
              await f.store.remove(item.id);
            } else {
              f.consents.record(
                f.model.endpoint.url,
                ProviderConsentDecision.deny,
              );
            }
          };
          return first(response);
        });
        f.model.reply('不应发出');
        await expectLater(
          f.send(question: '请结合我的练习记录', approve: kind),
          throwsA(isA<AiEndpointException>()),
        );
        expect(changed, isTrue);
        expect(f.approvals.single.source, kind);
        expect(f.model.bytes, hasLength(1));
        expect(f.turn.run.budget.requestUsage, hasLength(1));
        expect(f.dispatch.message, isNull);
        expect(
          f.turn.run.diagnostics!.snapshot['replans'],
          contains(
            source == '记忆撤权' ? 'authorizationChanged' : 'sourceInvalidated',
          ),
        );
        expect(
          jsonEncode(f.turn.run.diagnostics!.snapshot),
          isNot(contains(marker)),
        );
      });
    }

    for (final change in ['撤销主动检索许可', '切换服务商']) {
      test('C1-13 单次记忆读取后实时策略$change，阻止下一包', () async {
        final url = f.model.endpoint.url;
        f.consents.record(url, ProviderConsentDecision.allowAlways);
        await f.remember('我喜欢练习记录 CANARY-LIVE-POLICY');
        // 保持原策略及其授权存储不变，切换服务商时新服务商本身也获准检索。
        final other = change == '切换服务商' ? await ModelLoopback.start() : null;
        final updated = ProviderConsentStore.fromJson(f.consents.toJson());
        if (other == null) {
          updated.revokeOrigin(url);
        } else {
          updated.record(
            other.endpoint.url,
            ProviderConsentDecision.allowAlways,
          );
        }
        f.model.tool('request_context', {
          'source': 'memories',
          'basis': _basis,
        });
        final first = f.model.replies.removeLast();
        f.model.replies.add((response) {
          f.turn.run.checkpoint = ({required bool unsafe}) async {
            if (f.turn.run.budget.counts['modelRequests'] != 2) return;
            f.livePolicy = MemoryPolicy(
              activeWorkspaceId: f.term.id,
              activeSessionId: f.session.id,
              providerUrl: other?.endpoint.url ?? url,
              consents: updated,
            );
          };
          return first(response);
        });
        f.model.reply('不应发出');

        AiEndpointException? stopped;
        try {
          await f.send(question: '请结合我的练习记录', approve: ContextSource.memories);
        } on AiEndpointException catch (e) {
          stopped = e;
        }
        expect(f.dispatch.answer!.memorySnapshot, isNull);
        expect(f.approvals.single.source, ContextSource.memories);
        expect(f.turn.run.state.tools, [contextRequestLabel]);
        expect(f.livePolicy, isNotNull);
        expect(f.consents.isAllowed(url), isTrue);
        expect(f.model.bytes.length, 1);
        if (other != null) expect(other.bytes, isEmpty);
        expect(f.turn.run.budget.requestUsage, hasLength(1));
        expect(stopped, isNotNull);
        expect(f.dispatch.message, isNull);
        final reasons = f.turn.run.diagnostics!.snapshot['replans'] as Map;
        expect(reasons['authorizationChanged'], 1);
      });
    }

    test('C1-13 单次记忆在回复期间失效时拒收，不受未读取的课表变化影响', () async {
      final item = await f.remember('我喜欢练习记录 CANARY-ONCE-LATE');
      f.model.tool('request_context', {'source': 'memories', 'basis': _basis});
      final first = f.model.replies.removeLast();
      f.model.replies.add((response) {
        f.turn.run.checkpoint = ({required bool unsafe}) async {
          f.term.weeks++;
        };
        return first(response);
      });
      f.model.reply('过期结果');
      final second = f.model.replies.removeLast();
      f.model.replies.add((response) async {
        await f.store.remove(item.id);
        await second(response);
      });
      await expectLater(
        f.send(question: '请结合我的练习记录', approve: ContextSource.memories),
        throwsA(isA<AiEndpointException>()),
      );
      expect(f.model.bytes, hasLength(2));
      expect(f.dispatch.message, isNull);
      expect(
        f.turn.run.diagnostics!.snapshot['replans'],
        contains('sourceInvalidated'),
      );
    });

    test('C1-17 编辑后更换目标，旧轮上下文和工具结果不复用', () async {
      f.model.tool('describe_numbers', {
        'values': [2, 4],
      });
      f.model.reply('原回答');
      await f.send(question: '核算 CANARY-BEFORE');
      final source = f.session.messages.first;
      f.session = f.session.forkBefore(0);
      final edit = MessageEdit.fromMessage(f.session, source, text: '改为三点开始');
      f.model.reply('好');
      await f.send(edit: edit);
      final rows = f.model.bodies.last['messages'] as List;
      expect(rows.last['content'], '改为三点开始');
      expect(jsonEncode(rows), isNot(contains('CANARY-BEFORE')));
      expect(rows.where((m) => m['role'] == 'tool'), isEmpty);
      expect(f.turn.run.diagnostics!.snapshot['replans'], {
        'userCorrection': 1,
      });
    });

    test('C1-11 工具往返之间撤销授权，阻止带记忆的后续请求', () async {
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
      expect(
        f.turn.run.diagnostics!.snapshot['replans'],
        contains('authorizationChanged'),
      );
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
      test(compact ? 'C2b 压缩前原文默认不可见，获准后可读' : 'C2b 重置前原文默认与获准回查均不可见', () async {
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
        session.record('user', '新话题 $_visible');
        session.record('assistant', '新回复');
        final result = await f.lookup();
        expect(jsonEncode(f.model.bodies.first), contains(_visible));
        expect(jsonEncode(f.model.bodies.first), isNot(contains(old)));
        if (compact) {
          expect(jsonEncode(f.model.bodies.first), contains(summary));
          expect(result, contains(old));
          expect(result, contains('旧回复'));
          final copy = await f.disk(session);
          expect(jsonEncode(copy.messages.last), isNot(contains(old)));
          expect(jsonEncode(copy.context), isNot(contains(old)));
        } else {
          expect(result, contains('未找到'));
          await f.check([old, summary], retained: true);
        }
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

    test('C2 T15 其他会话取证后重置来源，不得在检查点后发送旧证据', () async {
      final endpoint = f.model.endpoint;
      final origin = normalizeApiOrigin(endpoint.url)!;
      f.consents.record(endpoint.url, ProviderConsentDecision.allowAlways);
      final source = ChatSession(f.term.id)..provider = origin;
      void add(String marker) {
        source.record('user', '萤石项目最后确定了$marker')['historyOrigin'] = origin;
        source.record('assistant', '收到');
      }

      add('早期不可见');
      source.reset();
      add('压缩不可见');
      source.compact(4, '摘要');
      add('青铜外壳');
      source.provider = origin;
      await f.storage.save(source);
      f.model.tool('calculate', {
        'expr': {
          'op': 'add',
          'args': [1, 2],
        },
      });
      final first = f.model.replies.removeLast();
      var reset = false;
      f.model.replies.add((response) {
        f.turn.run.checkpoint = ({required bool unsafe}) async {
          if (reset || f.turn.run.budget.counts['modelRequests'] != 2) return;
          reset = true;
          source.reset();
          await f.storage.save(source);
        };
        return first(response);
      });
      f.model.reply('不应发出');
      final attempt = f.send(question: '上次聊过的萤石项目用什么外壳？', referenceChats: true);
      await expectLater(attempt, throwsA(isA<AiEndpointException>()));
      expect(reset, isTrue);
      final sent = utf8.decode(f.model.bytes.first);
      expect(sent, contains('青铜外壳'));
      expect(f.model.bytes, hasLength(1));
      expect(sent, isNot(contains('早期不可见')));
      expect(sent, isNot(contains('压缩不可见')));
      f.model.replies.clear();
      f.model.reply(_reply);
      await f.send(question: '上次聊过的萤石项目用什么外壳？', referenceChats: true);
      expect(utf8.decode(f.model.bytes.last), isNot(contains('青铜外壳')));
    });

    test('C2b 移除中间问答后仅列两侧目录，明确引文能分别读取', () async {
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
      final result = await f.lookup();
      final data = jsonDecode(result)['data'];
      expect(data['candidates'], hasLength(2));
      for (final item in data['candidates']) {
        expect(item.keys, unorderedEquals(['date', 'label']));
        expect(item['label'].length, lessThanOrEqualTo(24));
        // 标签只取当时提问的开头，便于用户分辨；不带助手正文。
        expect(
          [
            '$_basis $_visible',
            '$_basis $last',
          ].any((q) => q.startsWith(item['label'])),
          isTrue,
        );
      }
      expect(result, isNot(contains('收到')));
      for (final value in [_visible, last]) {
        expect(
          await f.lookup(question: '查一下$value', basis: value),
          contains(value),
        );
      }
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
