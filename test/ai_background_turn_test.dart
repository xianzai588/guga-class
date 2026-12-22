import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/task_recovery.dart';
import 'package:guga_schedule/features/ai/user_skills.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import 'ai_loopback.dart';

// 正式配置只接受 HTTPS。只把这个测试地址映射到本机回环服务。
const _origin = 'https://model.invalid';

class _LocalHttp extends LoopbackHttp {
  _LocalHttp(this.model);
  final ModelLoopback model;
  final clients = <_LocalClient>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = _LocalClient(super.createHttpClient(context), model);
    clients.add(client);
    return client;
  }
}

class _LocalClient extends Fake implements HttpClient {
  _LocalClient(this.inner, this.model);
  final HttpClient inner;
  final ModelLoopback model;
  bool closed = false;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    expectSync(url, Uri.parse('$_origin/v1/chat/completions'));
    return inner.postUrl(Uri.parse('${model.endpoint.url}/chat/completions'));
  }

  @override
  void close({bool force = false}) {
    closed = true;
    inner.close(force: force);
  }
}

// 仍用真实的加密写队列。仅检查最终文件会漏掉紧接着被删除的多余快照。
class _RecordingStorage extends ChatStorage {
  _RecordingStorage({required super.root, required super.keyProvider});

  final writes = <String>[];
  Completer<Directory>? nextDirectory;

  @override
  Future<Directory> directory() {
    final result = nextDirectory;
    nextDirectory = null;
    return result?.future ?? super.directory();
  }

  @override
  Future<void> save(ChatSession s, {bool delete = false}) {
    if (!delete) writes.add(s.id);
    return super.save(s, delete: delete);
  }
}

class _Flow {
  _Flow(this.t);
  final WidgetTester t;
  late final Directory root;
  late final WorkspaceStore store;
  late final ModelLoopback model;
  late final _LocalHttp http;
  late final disk = _RecordingStorage(
    root: Directory('${root.path}/sessions'),
    keyProvider: _key,
  );
  late final memory = MemoryStore(
    root: Directory('${root.path}/memory'),
    keyProvider: _key,
  );
  Future<List<int>> _key() async => List.filled(32, 31);
  ChatStorage reopen() => ChatStorage(root: disk.root, keyProvider: _key);
  late ChatSession history;
  final answers = <Completer<String>>[];

  Future<void> mount({
    bool active = true,
    Brightness brightness = Brightness.light,
  }) => t.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS, brightness: brightness),
      home: AssistantPage(
        store,
        storage: disk,
        userSkillStore: UserSkillStore(root: root),
        memoryStore: memory,
        active: active,
      ),
    ),
  );

  Future<void> start({
    bool recovery = false,
    bool auto = false,
    bool prompt = false,
  }) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.runAsync(() async {
      root = await Directory('build').createTemp('bg-turn-');
      addTearDown(() => root.delete(recursive: true));
      store = WorkspaceStore(File('${root.path}/book'))
        ..book = Workbook.initial();
      store.book.active.start = DateTime(2027, 5, 3);
      addTearDown(store.dispose);
      history = ChatSession(store.book.activeId)
        ..title = '已有对话'
        ..provider = _origin
        ..record('user', '历史问题')
        ..record('assistant', '历史回答');
      await disk.save(history);
      await disk.savePrefs({
        'pet': 'off',
        'memory_guide_seen': true,
        'memory_enabled': auto,
        'auto_memory': auto,
        if (!prompt)
          'provider_consents': {
            'chatMemory': {_origin: 'allowAlways'},
          },
      });
      model = await ModelLoopback.start();
      for (var i = 0; i < 2; i++) {
        final answer = Completer<String>();
        answers.add(answer);
        model.replies.add((res) async {
          final text = await answer.future;
          if (text.isEmpty) {
            res.statusCode = 400;
          } else {
            res.write(jsonEncode(ModelLoopback.answer(text)));
          }
        });
      }
    });
    FlutterSecureStorage.setMockInitialValues({
      'ai.profiles': jsonEncode([
        {
          'url': '$_origin/v1',
          'key': model.endpoint.key,
          'model': 'test',
          'taskLimits': {
            'test': {'recovery': recovery},
          },
        },
      ]),
    });
    final previous = HttpOverrides.current;
    HttpOverrides.global = http = _LocalHttp(model);
    addTearDown(() => HttpOverrides.global = previous);
    await mount();
    await flush();
  }

  Future<void> flush() async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 130));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 80 && !done(); i++) {
      await flush();
    }
    expect(done(), isTrue);
  }

  Future<void> send(String text, {String? consent}) async {
    final n = model.bytes.length;
    await t.enterText(find.byType(TextField).first, text);
    await t.pump();
    await t.tap(find.byTooltip('发送'));
    if (consent != null) {
      await until(() => find.text(consent).evaluate().isNotEmpty);
      await tap(find.text(consent));
    }
    await until(() => model.bytes.length > n);
  }

  Future<void> tap(Finder finder) async {
    await t.tap(finder);
    await flush();
  }

  Future<void> fresh() => tap(find.byTooltip('新对话'));
  Future<void> sidebar() async {
    await tap(find.byTooltip('对话列表'));
    await until(() => find.text('我的对话').evaluate().isNotEmpty);
    await flush();
  }

  Future<void> select(String title) async {
    await sidebar();
    await tap(find.text(title).last);
  }

  Future<List<ChatSession>> read() async {
    // 排空页面自己的写队列，再用全新的存储实例解密文件。
    var ready = false;
    unawaited(disk.list(null).then((_) => ready = true));
    await until(() => ready);
    return (await t.runAsync(() => reopen().list(null)))!;
  }

  // 模拟派发时进程退出。磁盘仅有已提交的消息和最新目标，尚无失败问答。
  Future<void> saveGoal(ChatSession session, String question) async {
    await t.runAsync(() async {
      // 模拟旧进程的客户端不能占用 finish() 等待的本轮客户端位置。
      final turn = HttpOverrides.runWithHttpOverrides(
        () => ChatTurn(
          target: session,
          budget: AgentBudget(policy: const TaskLimits(recovery: true)),
          isCurrent: () => true,
          publish: (_) {},
          onTimeout: () => fail('超时'),
        ),
        LoopbackHttp(),
      );
      TaskRecovery(
        reopen(),
        turn,
        (
          url: '$_origin/v1',
          key: model.endpoint.key,
          model: 'test',
          effort: null,
        ),
        question,
        store.book.active,
      ).install();
      try {
        turn.run.start();
        session.record('user', question);
        turn.run.budget.model();
        await turn.run.beforeDispatch();
      } finally {
        turn.stop();
        turn.finish(success: false);
      }
    });
  }

  Future<void> finish(int index, String text) async {
    answers[index].complete(text);
    await until(() => http.clients[index].closed);
    await flush();
  }

  Future<HttpResponse> openStream(String question) async {
    final answer = answers[model.bytes.length];
    late HttpResponse response;
    model.replies.first = (res) async {
      res.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      res.bufferOutput = false;
      response = res;
      await answer.future;
      res.write('data: [DONE]\n\n');
    };
    await send(question);
    return response;
  }

  Future<void> delta(HttpResponse response, Data delta) async {
    await t.runAsync(() async {
      final chunk = {
        'choices': [
          {'delta': delta},
        ],
      };
      response.write('data: ${jsonEncode(chunk)}\n\n');
      await response.flush();
    });
    await flush();
  }

  Future<void> stream(String partial, {String question = '谈谈星空'}) async {
    final response = await openStream(question);
    await delta(response, {'content': partial});
    await until(() => find.textContaining(partial).evaluate().isNotEmpty);
  }
}

void main() {
  if (!aiBuiltinEnabled) return;
  testWidgets('U02 聊天输入框点名，气泡保留原输入，再次点名读取当前版本', (t) async {
    final f = _Flow(t);
    await f.start();
    final skills = UserSkillStore(root: f.root);
    final item = (await t.runAsync(
      () => skills.create(
        name: '归纳',
        description: '概括',
        body: 'CANARY_SKILL_FIRST',
        source: UserSkillSource.user,
      ),
    ))!;
    const q = '/归纳 请说明原因';
    await f.send(q);
    expect(jsonEncode(f.model.bodies.single), contains(item.body));
    await f.finish(0, '答复');
    expect(find.text(q), findsOneWidget);
    final disk = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(disk.title, '请说明原因');
    expect(jsonEncode(disk.toJson()), isNot(contains(item.body)));
    await t.runAsync(() => skills.update(item.id, body: 'CANARY_SKILL_SECOND'));
    await f.send(q);
    expect(jsonEncode(f.model.bodies.last), contains('CANARY_SKILL_SECOND'));
    expect(jsonEncode(f.model.bodies.last), isNot(contains(item.body)));
    await f.finish(1, '新答复');
  });
  testWidgets('首轮切走立即落盘并可搜索，后台完成只写回原对话', (t) async {
    final f = _Flow(t);
    await f.start();
    const q = '讲一下月相变化';
    await f.send(q);
    await f.select('已有对话');
    expect(find.text('历史回答'), findsOneWidget);
    final saved = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(saved.messages.first['content'], q);
    expect(saved.messages.first['failed'], isTrue);
    await f.sidebar();
    expect(find.text(q), findsOneWidget);
    await f.tap(find.byTooltip('搜索对话'));
    await t.enterText(find.byType(CupertinoSearchTextField), '月相');
    await t.pump();
    expect(find.text(q), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('已有对话')),
      findsNothing,
    );
    await f.finish(0, '太阳照亮月球的一半。');
    final rows = await f.read();
    final original = rows.singleWhere((s) => s.id == saved.id);
    expect(original.messages.map((m) => m['content']), [q, '太阳照亮月球的一半。']);
    expect(
      rows.singleWhere((s) => s.id == f.history.id).messages,
      f.history.messages,
    );
    await f.tap(find.text(q));
    expect(find.textContaining('太阳照亮月球的一半'), findsWidgets);
  });

  testWidgets('旧对话点新对话后保留历史与问题，切回读取完整回答', (t) async {
    final f = _Flow(t);
    await f.start();
    await f.select('已有对话');
    await f.send('继续讲讲海浪');
    await f.fresh();
    final interrupted = (await f.read()).single;
    expect(interrupted.messages[2]['content'], '继续讲讲海浪');
    await f.finish(0, '海浪由风引起。');
    expect(find.textContaining('海浪由风引起'), findsNothing);
    await f.select('已有对话');
    expect(find.textContaining('海浪由风引起'), findsWidgets);
    expect((await f.read()).single.messages.map((m) => m['content']), [
      '历史问题',
      '历史回答',
      '继续讲讲海浪',
      '海浪由风引起。',
    ]);
  });

  testWidgets('深色窄屏长问题切走后暂停并置顶，恢复点和最终回答都保留', (t) async {
    final f = _Flow(t);
    await f.start(recovery: true);
    t.view.physicalSize = const Size(340, 800);
    await f.mount(brightness: Brightness.dark);
    final q = '请讲讲月亮的变化。' * 10;
    final title = q.substring(0, 24);
    await f.send(q);
    await f.fresh();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await f.sidebar();
    await t.longPress(find.text(title));
    await f.flush();
    await f.tap(find.text('置顶'));
    final copy = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(copy.pinned, isTrue);
    expect(copy.pendingTask?['text'], q);
    expect(copy.messages.first['content'], q);
    await f.finish(0, '从新月到满月。');
    await f.tap(find.text(title));
    expect(find.textContaining('从新月到满月'), findsWidgets);
    final done = (await f.read()).singleWhere((s) => s.id == copy.id);
    expect(done.pinned, isTrue);
    expect(done.pendingTask, isNull);
    expect(done.messages.map((m) => m['content']), [q, '从新月到满月。']);
  });

  testWidgets('后台和前台各计一次预算，允许互切，第三个对话等待', (t) async {
    final f = _Flow(t);
    await f.start();
    await f.send('甲的问题');
    await f.select('已有对话');
    await f.send('乙的问题');
    expect(f.http.clients, hasLength(2));
    expect(f.http.clients.every((c) => !c.closed), isTrue);
    expect(jsonEncode(f.model.bodies[1]), isNot(contains('甲的问题')));
    await f.fresh();
    expect(find.text('乙的问题'), findsOneWidget);
    expect(find.byTooltip('停止'), findsOneWidget);
    await f.select('甲的问题');
    expect(find.byTooltip('停止'), findsOneWidget);
    await f.finish(1, '乙的回答');
    expect(find.textContaining('乙的回答'), findsNothing);
    expect(find.byTooltip('停止'), findsOneWidget);
    await f.finish(0, '甲的回答');
    final rows = await f.read();
    expect(rows, hasLength(2));
    for (final row in rows) {
      final who = row.id == f.history.id ? '乙' : '甲';
      expect(row.messages.last['runMetrics']['modelRequests'], 1);
      expect(row.messages.last['content'], '$who的回答');
      expect(row.messages[row.messages.length - 2]['content'], '$who的问题');
    }
  });

  testWidgets('后台流式正文和推理不串入当前页，切回才显示进度', (t) async {
    final f = _Flow(t);
    await f.start();
    const q = '讲讲月食';
    const reasoning = '先判断三个天体的位置';
    const intro = '月食出现时，';
    const body = '月球进入地球的影子';
    const foreground = '海风吹向陆地';
    final progress = find.byKey(const ValueKey('agent-progress'));
    final background = await f.openStream(q);
    await f.select('已有对话');
    await f.delta(background, {'reasoning_content': reasoning});
    expect(find.text('历史回答'), findsOneWidget);
    expect(find.textContaining(reasoning), findsNothing);
    expect(progress, findsNothing);
    expect(find.byTooltip('停止'), findsNothing);
    await f.delta(background, {'content': intro});
    expect(find.textContaining(intro), findsNothing);
    expect(progress, findsNothing);
    expect(find.byTooltip('停止'), findsNothing);

    // 空闲页不构建流式区域。让前台也开始回复，才能看到进度被覆盖的问题。
    await f.stream(foreground, question: '讲讲海风');
    // 前台只有正文，没有可展开的步骤。
    expect(t.getSemantics(progress).flagsCollection.isButton, isFalse);
    await f.delta(background, {'content': body});
    expect(find.textContaining(body), findsNothing);
    expect(find.textContaining(reasoning), findsNothing);
    expect(find.textContaining(foreground), findsWidgets);
    await f.finish(1, '结束前台回复');
    expect(progress, findsNothing);
    expect(find.byTooltip('停止'), findsNothing);
    expect(find.textContaining(body), findsNothing);

    await f.select(q);
    expect(find.textContaining('$intro$body'), findsWidgets);
    expect(find.textContaining(foreground), findsNothing);
    expect(find.byTooltip('停止'), findsOneWidget);
    await f.tap(progress);
    expect(find.textContaining(reasoning), findsOneWidget);
    await f.finish(0, '结束后台回复');
  });

  testWidgets('切走重读保留已接收的正文，切回能继续显示和停止', (t) async {
    final f = _Flow(t);
    await f.start();
    await f.stream('已接收的星光');
    await f.fresh();
    final saved = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(saved.messages.first['content'], '谈谈星空');
    expect(saved.messages.last['content'], contains('已接收的星光'));
    await f.select('谈谈星空');
    expect(find.textContaining('已接收的星光'), findsWidgets);
    await f.tap(find.byTooltip('停止'));
    expect(f.http.clients.single.closed, isTrue);
    expect(find.text('已停止'), findsOneWidget);
    expect(find.text('谈谈星空'), findsOneWidget);
    await f.finish(0, '忽略迟到回答');
    expect(find.textContaining('忽略迟到回答'), findsNothing);
  });

  testWidgets('后台流式超时保存问题和已接收的正文', (t) async {
    final f = _Flow(t);
    await f.start();
    await f.stream('收到的正文');
    await f.fresh();
    await t.pump(const Duration(seconds: 181));
    await f.flush();
    expect(f.http.clients.single.closed, isTrue);
    final row = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(row.messages.first['content'], '谈谈星空');
    expect(row.messages.last['content'], contains('收到的正文'));
    expect(row.messages.last['content'], contains('超时'));
    expect(row.messages.last['failed'], isTrue);
    expect(find.textContaining('超时'), findsNothing);
  });

  testWidgets('后台课表提案不进入待应用列表，切回点按过期提示不改课表', (t) async {
    final f = _Flow(t);
    await f.start();
    final before = jsonEncode(f.store.book.active.toJson());
    final revision = f.store.revision;
    const q = '识别课表和考试通知，新增语言实践课程';
    await f.send(q);
    await f.select('已有对话');
    await f.finish(
      0,
      '请确认。\n```json\n{"courses":[{"name":"语言实践","date":"2027-05-03","start_section":1,"end_section":2}]}\n```',
    );
    expect(find.textContaining('课表变动'), findsNothing);
    expect(find.textContaining('原提案已过期'), findsNothing);
    final saved = (await f.read()).singleWhere((s) => s.id != f.history.id);
    expect(
      saved.messages.last['status'],
      '待确认',
      reason: saved.messages.last.toString(),
    );
    // 切换对话会清空这三张表，切回前就要检查后台回复没有注册提案。
    final dynamic page = t.state(find.byType(AssistantPage));
    expect(page.pending, isEmpty);
    expect(page.checked, isEmpty);
    expect(page.stamps, isEmpty);
    await f.select(q);
    expect(page.pending, isEmpty);
    final expired = find.textContaining('原提案已过期');
    expect(expired, findsOneWidget);
    expect(find.textContaining(RegExp(r'^应用')), findsNothing);
    await f.tap(expired);
    expect(expired, findsOneWidget);
    expect(f.store.revision, revision);
    expect(jsonEncode(f.store.book.active.toJson()), before);
  });

  testWidgets('后台工具提出记忆变更，当前对话不弹卡，原对话只留过期提示', (t) async {
    final f = _Flow(t);
    await f.start(auto: true);
    const q = '记住，我喜欢简洁回答。';
    f.model.tool('update_memory', {
      'operations': [
        {'op': 'add', 'category': 'preference', 'text': '我喜欢简洁回答'},
      ],
    });
    final tool = f.model.replies.removeLast();
    f.model.replies[0] = (res) async {
      await f.answers.first.future;
      await tool(res);
    };
    await f.send(q);
    await f.fresh();
    f.answers.first.complete('放行工具调用');
    await f.until(() => f.model.bytes.length == 2);
    f.answers.last.complete('请确认。');
    await f.until(() => f.http.clients.first.closed);
    expect(find.text('确认变更'), findsNothing);
    await f.select(q);
    expect(find.textContaining('原提案已过期'), findsOneWidget);
    expect(find.textContaining('等待你确认'), findsNothing);
    expect(find.text('确认变更'), findsNothing);
    expect(
      await t.runAsync(
        () => MemoryStore(
          root: f.memory.root,
          keyProvider: f.memory.keyProvider,
        ).load(),
      ),
      isEmpty,
    );
  });

  for (final action in ['保持授权', '关闭记忆', '撤销授权']) {
    testWidgets('后台自动记忆 · $action', (t) async {
      final f = _Flow(t);
      await f.start(auto: true);
      const fact = '讲化学时多画结构图';
      await f.send(fact);
      await f.fresh();
      expect(f.http.clients.single.closed, isFalse);
      if (action != '保持授权') {
        await f.select('记忆');
        await f.flush();
        await f.tap(find.byKey(const ValueKey('memory-options')));
        if (action == '关闭记忆') {
          await f.tap(find.byKey(const ValueKey('memory-master-switch')));
        } else {
          await t.ensureVisible(find.text('重置服务商记忆授权'));
          await f.tap(find.text('重置服务商记忆授权'));
          await f.tap(find.text('重置授权'));
        }
      }
      await f.finish(
        0,
        '收到。\n```json\n{"memory_candidates":[{"category":"preference","text":"$fact"}]}\n```',
      );
      final records = await t.runAsync(
        () => MemoryStore(
          root: f.memory.root,
          keyProvider: f.memory.keyProvider,
        ).load(),
      );
      if (action == '保持授权') {
        final s = (await f.read()).singleWhere((s) => s.id != f.history.id);
        expect(records!.single.text, fact);
        expect(records.single.evidence?.sessionId, s.id);
      } else {
        expect(records, isEmpty);
        // 设置页异步保存授权和记忆开关。等偏好写入队列排空后再清理临时目录。
        var settled = false;
        unawaited(f.disk.prefs().then((_) => settled = true));
        await f.until(() => settled);
      }
      expect(find.text('确认变更'), findsNothing);
    });
  }

  testWidgets('切走消耗本次记忆授权，后台不能借用新对话的始终授权', (t) async {
    final f = _Flow(t);
    await f.start(auto: true, prompt: true);
    const fact = '讲化学时多画结构图';
    await f.send(fact, consent: '本次允许');
    await f.fresh();
    await f.send('讲讲数学', consent: '始终允许此服务商');
    await f.finish(
      0,
      '收到。\n```json\n{"memory_candidates":[{"category":"preference","text":"$fact"}]}\n```',
    );
    expect(find.byTooltip('停止'), findsOneWidget);
    await f.finish(1, '数学的基础。');
    final saved = (await f.read()).singleWhere((s) => s.title == fact);
    expect(saved.messages.last['content'], '收到。');
    expect(
      await t.runAsync(
        () => MemoryStore(
          root: f.memory.root,
          keyProvider: f.memory.keyProvider,
        ).load(),
      ),
      isEmpty,
    );
  });

  testWidgets('删除已落盘的后台对话不再写快照，迟到回复不会让它重现', (t) async {
    final f = _Flow(t);
    await f.start(recovery: true);
    const q = '讲一下光合作用';
    const lateAnswer = '迟到的叶绿素说明';
    final respond = f.model.replies.first;
    var replied = false;
    f.model.replies.first = (res) async {
      await respond(res);
      unawaited(res.done.then((_) => replied = true));
    };
    await f.send(q);
    await f.fresh();
    final snapshot = (await f.read()).singleWhere((s) => s.title == q);
    expect(snapshot.messages.first['failed'], isTrue);
    expect(snapshot.pendingTask?['text'], q);
    final file = File('${f.disk.root!.path}/${snapshot.id}.json');
    expect(file.existsSync(), isTrue);
    expect(f.disk.writes, contains(snapshot.id));
    expect(f.http.clients.single.closed, isFalse);

    await f.sidebar();
    await t.longPress(find.text(q));
    await f.flush();
    f.disk.writes.clear();
    await f.tap(find.text('删除'));
    await f.until(() => find.textContaining(q).evaluate().isEmpty);
    expect(f.http.clients.single.closed, isTrue);
    expect((await f.read()).single.id, f.history.id);
    expect(file.existsSync(), isFalse);
    await f.tap(find.text('已有对话'));

    await f.finish(0, lateAnswer);
    await f.until(() => replied);
    final remaining = (await f.read()).single;
    expect(remaining.id, f.history.id);
    expect(remaining.messages, f.history.messages);
    expect(file.existsSync(), isFalse);
    await f.sidebar();
    expect(find.text('已有对话'), findsWidgets);
    expect(find.textContaining(q), findsNothing);
    await f.tap(find.byTooltip('搜索对话'));
    for (final query in ['光合作用', '叶绿素']) {
      await t.enterText(find.byType(CupertinoSearchTextField), query);
      await t.pump();
      expect(find.text('没有找到'), findsOneWidget);
    }
    expect(f.disk.writes, isNot(contains(snapshot.id)));
  });

  for (final action in ['切换学期', '临时对话', '退出页面']) {
    testWidgets('后台中止 · $action', (t) async {
      final f = _Flow(t);
      await f.start(recovery: true);
      const q = '讲一下光合作用';
      await f.send(q);
      await f.fresh();
      expect(f.http.clients.single.closed, isFalse);
      switch (action) {
        case '切换学期':
          await t.runAsync(
            () => f.store.change((book) {
              final next = LocalTerm.create('新学期');
              book.tables.add(next);
              book.activeId = next.id;
            }),
          );
        case '临时对话':
          await f.tap(find.byTooltip('更多'));
          await f.tap(find.text('临时对话'));
        case '退出页面':
          await f.mount(active: false);
      }
      await f.flush();
      expect(f.http.clients.single.closed, isTrue);
      await f.finish(0, '不应保存的迟到消息');
      final rows = await f.read();
      expect(
        jsonEncode(rows.map((s) => s.toJson()).toList()),
        isNot(contains('不应保存')),
      );
      expect(
        rows.singleWhere((s) => s.id != f.history.id).messages.first['content'],
        q,
      );
    });
  }

  testWidgets('T13 新格式压缩会话确认继续纯目标，保留可见问答且不重发隐藏原文', (t) async {
    final f = _Flow(t);
    await f.start(recovery: true);
    final s = ChatSession(f.store.book.activeId)
      ..title = '压缩会话'
      ..record('user', '重置前原文')
      ..record('assistant', '重置前回答')
      ..reset()
      ..record('user', '压缩前原文')
      ..record('assistant', '压缩前回答')
      ..compact(4, '已经讨论过植物')
      ..provider = _origin
      ..record('user', '可见问题')
      ..record('assistant', '可见回答');
    const q = '继续讲植物的分类';
    await f.saveGoal(s, q);
    final before = (await f.read()).singleWhere((row) => row.id == s.id);
    expect(before.pendingTask?['text'], q);
    expect(before.hasInterruptedTask, isFalse);
    await f.select('待继续 · ${s.title}');
    await f.until(() => find.text('继续未完成的任务？').evaluate().isNotEmpty);
    expect(f.model.bytes, isEmpty);
    await f.tap(find.text('继续'));
    await f.until(() => f.model.bytes.isNotEmpty);
    expect(f.http.clients, hasLength(1));
    final sent = utf8.decode(f.model.bytes.single);
    expect(sent, contains(q));
    expect(sent, contains('可见问题'));
    expect(sent, isNot(contains('重置前')));
    expect(sent, isNot(contains('压缩前')));
    await f.finish(0, '恢复完成');
    final saved = (await f.read()).singleWhere((row) => row.id == s.id);
    expect(saved.pendingTask, isNull);
    expect([saved.accessFrom, saved.compactedTo], [2, 4]);
    expect(saved.messages.skip(4).map((m) => m['content']), [
      '可见问题',
      '可见回答',
      q,
      '恢复完成',
    ]);
    expect(saved.messages.last['runMetrics']['modelRequests'], 2);
  });

  for (final empty in [true, false]) {
    final scenario = empty ? '空会话取消继续' : '清除断点写盘迟到失败后置顶';
    testWidgets('T13 $scenario，重置后恢复点不能重现', (t) async {
      final f = _Flow(t);
      await f.start(recovery: true);
      final s = ChatSession(f.store.book.activeId)..title = '恢复测试';
      if (!empty) {
        s.record('user', '历史问题');
        s.record('assistant', '历史回答');
      }
      const q = '重置前的任务目标';
      await f.saveGoal(s, q);
      Future<ChatSession> read() async =>
          (await f.read()).singleWhere((row) => row.id == s.id);
      final original = await read();
      expect(original.pendingTask?['text'], q);
      expect(original.messages, hasLength(empty ? 0 : 2));
      await f.select('待继续 · ${s.title}');
      await f.until(() => find.text('继续未完成的任务？').evaluate().isNotEmpty);
      final blocked = Completer<Directory>();
      if (!empty) f.disk.nextDirectory = blocked;
      await f.tap(find.text(empty ? '取消' : '继续'));
      expect(f.disk.nextDirectory, isNull);
      await f.tap(find.byTooltip('更多'));
      await f.tap(find.text('上下文'));
      await f.tap(find.text('清空上下文，保留历史'));
      if (!empty) {
        // 重置已入队后才让旧保存失败，下一次元数据写入也不能带回旧目标。
        blocked.completeError(const FileSystemException('清除恢复点失败'));
        await f.flush();
        expect((await read()).pendingTask, isNull);
        await f.tap(find.byTooltip('更多'));
        await f.tap(find.text('置顶'));
      }
      final saved = await read();
      expect(saved.toJson()['boundary'], empty ? 0 : 2);
      expect(saved.pinned, !empty);
      expect(saved.pendingTask, isNull);
      await f.sidebar();
      expect(find.text('待继续 · ${s.title}'), findsNothing);
      expect(f.model.bytes, isEmpty);
    });
  }

  for (final success in [true, false]) {
    testWidgets('后台任务恢复 · ${success ? "完成后清除" : "失败后保留"}', (t) async {
      final f = _Flow(t);
      await f.start(recovery: true);
      const q = '讲一下植物的分类';
      await f.send(q);
      await f.select('已有对话');
      final row = (await f.read()).singleWhere((s) => s.id != f.history.id);
      expect(row.pendingTask?['session'], row.id);
      expect(row.pendingTask?['text'], q);
      expect(row.messages.first['content'], q);
      await f.finish(0, success ? '分为种子植物等。' : '');
      final rows = await f.read();
      expect(rows.singleWhere((s) => s.id == f.history.id).pendingTask, isNull);
      final saved = rows.singleWhere((s) => s.id == row.id);
      expect(saved.messages, hasLength(2));
      if (success) {
        expect(saved.pendingTask, isNull);
        expect(saved.messages.last['content'], '分为种子植物等。');
      } else {
        expect(saved.pendingTask, row.pendingTask);
        expect(saved.messages.last['failed'], isTrue);
        await f.select('待继续 · $q');
        await f.until(() => find.text('继续未完成的任务？').evaluate().isNotEmpty);
        await f.tap(find.text('继续'));
        await f.until(() => f.model.bytes.length == 2);
        await f.finish(1, '恢复后的回答。');
        final resumed = (await f.read()).singleWhere((s) => s.id == row.id);
        expect(resumed.pendingTask, isNull);
        expect(resumed.messages.map((m) => m['content']), [q, '恢复后的回答。']);
        expect(resumed.messages.last['runMetrics']['modelRequests'], 2);
      }
    });
  }
}
