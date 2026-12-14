import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/completion.dart'
    show testAiConnection;
import 'package:guga_schedule/features/ai/generative_ui/lesson.dart';
import 'package:guga_schedule/features/ai/generative_ui/lesson_view.dart';
import 'package:guga_schedule/ios.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _Store extends WorkspaceStore {
  _Store() : super(File('unused')) {
    book = Workbook.initial();
  }
}

class _Chat extends ChatStorage {
  ChatSession? saved;
  @override
  Future<List<ChatSession>> list(String? term) async => [];
  @override
  Future<void> save(ChatSession s, {bool delete = false}) async {
    saved = ChatSession.read(jsonDecode(jsonEncode(s.toJson())));
  }

  @override
  Future<Data> prefs() async => {'memory_enabled': false, 'pet': 'off'};
  @override
  Future<void> savePrefs(Data value) async {}
}

const _profile = {
  'url': 'https://example.org/v1',
  'key': 'local',
  'model': 'gpt-6.1-sol',
  'effort': 'auto',
};
void _seed({String? model}) => FlutterSecureStorage.setMockInitialValues({
  'ai.profiles': jsonEncode([
    {..._profile, if (model != null) 'model': model},
  ]),
});

class _Headers extends Fake implements HttpHeaders {
  final values = <String, Object>{};
  @override
  set contentType(ContentType? v) {}
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode);
  @override
  final int statusCode;
  final events = StreamController<List<int>>();
  void chunk(String text) => events.add(utf8.encode(text));
  void delta(String text) => chunk(
    'data: ${jsonEncode({
      'choices': [
        {
          'delta': {'content': text},
        },
      ],
    })}\n\n',
  );
  Future<void> finish() async {
    chunk('data: [DONE]\n\n');
    await events.close();
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => events.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.response);
  final _Response response;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  late Data body;
  @override
  void add(List<int> bytes) => body = jsonDecode(utf8.decode(bytes));
  @override
  Future<HttpClientResponse> close() async => response;
}

class _Client extends Fake implements HttpClient {
  _Client(this.responses);
  final List<_Response> responses;
  final requests = <_Request>[];
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    expect(url, Uri.parse('https://example.org/v1/chat/completions'));
    final req = _Request(responses[requests.length]);
    requests.add(req);
    return req;
  }

  @override
  void close({bool force = false}) {}
}

class _Overrides extends HttpOverrides {
  _Overrides(this.client);
  final _Client client;
  @override
  HttpClient createHttpClient(SecurityContext? context) => client;
}

MaterialApp _app(
  Widget page, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => MaterialApp(
  theme: ThemeData(platform: TargetPlatform.iOS, brightness: brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: page,
);

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('提问只改变能力说明和工具权限，既不选题也不注入本地演示数据', () {
    for (final topic in ['动态规划', '二分查找', '介绍一下相邻差分', '讲讲新概念']) {
      final instructions = GugaUiPromptBuilder.forReply(topic, explaining: true);
      expect(instructions, contains('steps'));
      expect(instructions, contains('正文'));
      for (final example in LearningExample.values) {
        expect(instructions, isNot(contains(example.document)));
      }
      expect(instructions, isNot(contains('"kind":"start"')));
      expect(instructions, isNot(contains('爬楼梯')));
    }
    for (final request in ['不太懂', '换个例子', '改成 27']) {
      expect(GugaUiPromptBuilder.explanationOnly(request, followingExplanation: true), isTrue);
    }
    for (final request in ['看看我的课表', '记住我的偏好', '查询考试时间', '只用文字讲解']) {
      expect(GugaUiPromptBuilder.explanationOnly(request, followingExplanation: true), isFalse);
    }
  });

  test('所有内置演示均通过协议校验，路线按走法枚举且每条路恰好走到所选级数', () {
    for (final item in LearningExample.values) {
      final doc = parseGugaUiJsonl(item.document);
      expect(doc.warnings, isEmpty, reason: item.name);
      expect(doc.nodes.values.any((n) => n.isDegraded), isFalse);
      expect(
        doc.nodes.values.any((n) => n.type == 'stepper' || n.type == 'slider'),
        isTrue,
      );
    }
    final doc = parseGugaUiJsonl(LearningExample.paths.document);
    final ctrl = GugaUiController(doc);
    addTearDown(ctrl.dispose);
    for (var i = 1; i <= 5; i++) {
      ctrl.set('i', i);
      final paths =
          (ctrl.evaluate(doc.nodes['routes']!.props['value']) as String).split(
            '\n',
          );
      expect(paths.length, [1, 1, 2, 3, 5, 8][i]);
      final seen = <String>{};
      for (final line in paths) {
        final path = line.split('.').last.trim();
        expect(seen.add(path), isTrue);
        final steps = path.split(' + ').map(int.parse);
        expect(steps.every((v) => v == 1 || v == 2), isTrue);
        expect(steps.reduce((a, b) => a + b), i);
      }
    }
  });

  test('五档思考从轻度到 Ultra，旧关闭或自动配置按轻度读取', () async {
    _seed();
    final e = (await AiProfiles.load()).endpoint!;
    expect(e.effort, 'low');
    expect(effortFields(e), {'reasoning_effort': 'low'});
    const levels = ['low', 'medium', 'high', 'xhigh', 'max'];
    expect(effortOptions(e), levels);
    expect(effortLabels.values, ['轻度', '中', '高', '极高', 'Ultra']);
    final other = (
      url: e.url,
      key: e.key,
      model: 'vendor/gpt-5.4',
      effort: 'auto',
    );
    expect(effortOptions(other), levels.take(4));
    expect(selectedEffort(other), 'low');
    final legacy = AiProfiles([
      {..._profile, 'effort': 'off'},
    ]);
    expect(legacy.endpoint!.effort, 'low');
    legacy.active['model'] = 'other';
    legacy.active['effort'] = 'auto';
    expect(legacy.endpoint!.effort, 'low');
    expect(effortLabels, isNot(contains('auto')));
    FlutterSecureStorage.setMockInitialValues({
      'ai.key': 'local',
      'ai.url': e.url,
      'ai.model': other.model,
      'ai.effort': 'off',
    });
    expect(effortFields((await AiProfiles.load()).endpoint!), {
      'reasoning_effort': 'low',
    });
    final saved = AiProfiles([
      {..._profile, 'effort': 'high'},
    ]);
    expect(saved.endpoint!.effort, 'high');
    saved.active['model'] = 'gpt-4';
    expect(effortOptions(saved.endpoint!), isEmpty);
    expect(effortFields(saved.endpoint!), isEmpty);
    expect(rejectsEffort(502, 'unsupported reasoning_effort'), isFalse);
    expect(rejectsEffort(400, 'reasoning is available'), isFalse);
  });

  test('连接测试验证有效正文，识别 SSE、整段返回和 200 内的上游过载', () async {
    _seed();
    final e = (await AiProfiles.load()).endpoint!;
    final stream = _Response(200)
      ..chunk(': ping\n\n')
      ..delta('收')
      ..delta('到');
    unawaited(stream.finish());
    final plain = _Response(200)
      ..chunk('{"choices":[{"message":{"content":"收到"}}]}');
    unawaited(plain.events.close());
    final overloaded = _Response(200)
      ..chunk(
        'data: {"error":{"type":"upstream_error","message":"overloaded, local-secret"}}\n\n',
      );
    unawaited(overloaded.events.close());
    final client = _Client([stream, plain, overloaded]);
    expect((await testAiConnection(client, e)).streamed, isTrue);
    expect((await testAiConnection(client, e)).streamed, isFalse);
    await expectLater(
      testAiConnection(client, e),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          'message',
          '模型服务繁忙，请稍后重试',
        ),
      ),
    );
    expect(client.requests, hasLength(3));
    for (final r in client.requests) {
      expect(r.followRedirects, isFalse);
      expect(r.body['reasoning_effort'], 'low');
      expect(r.body['stream'], isTrue);
      expect(r.body['messages'], hasLength(1));
      expect(r.body.containsKey('tools'), isFalse);
    }
  });
  test('五档实际发送各自的参数，接口拒绝 Ultra 时仅按原有兼容规则重试', () async {
    _seed(model: 'gpt-6.3-astra');
    final p = await AiProfiles.load();
    _Response reply([bool reject = false]) {
      final res = _Response(reject ? 400 : 200)
        ..chunk(
          reject
              ? 'Model does not support reasoning effort max'
              : '{"choices":[{"message":{"content":"收到"}}]}',
        );
      unawaited(res.events.close());
      return res;
    }

    for (final level in effortOptions(p.endpoint!)) {
      p.active['effort'] = level;
      final client = _Client([reply()]);
      await testAiConnection(client, p.endpoint!);
      expect(client.requests.single.body['reasoning_effort'], level);
    }
    final e = p.endpoint!;
    final c = _Client([
      reply(true),
      reply(),
      reply(true),
      reply(),
      reply(true),
      reply(),
      reply(true),
    ]);
    await runAgent(
      c,
      e,
      LocalTerm.create('示例'),
      [
        {'role': 'user', 'content': '测试'},
      ],
      budget: 12000,
      update: (_) {},
      onTool: (_) {},
    );
    expect(await askAiEndpoint(c, e, '测试'), '收到');
    expect(await repairUiCompletion(c, e, '测试', () => true), '收到');
    await expectLater(
      testAiConnection(c, e),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          'message',
          contains('思考强度'),
        ),
      ),
    );
    expect(c.requests.map((r) => r.body['reasoning_effort']), [
      'max',
      null,
      'max',
      null,
      'max',
      null,
      'max',
    ]);
  });

  test('教学请求无业务工具，不带样例，首字先于 DONE，兼容被拒的思考档', () async {
    _seed();
    final denied = _Response(422)
      ..chunk('unsupported parameter reasoning_effort');
    unawaited(denied.events.close());
    final success = _Response(200);
    final client = _Client([denied, success]);
    final first = Completer<void>();
    final stages = <String>[], chunks = <String>[];
    final pending = runAgent(
      client,
      (await AiProfiles.load()).endpoint!,
      LocalTerm.create('不可泄露'),
      [
        {'role': 'user', 'content': '你知道动态规划吗'},
      ],
      budget: 2048,
      explanationOnly: true,
      update: (v) {
        chunks.add(v.text);
        if (!first.isCompleted) first.complete();
      },
      cardProtocol: '不发送业务卡',
      generativeUiProtocol: GugaUiPromptBuilder.forReply('你知道动态规划吗', explaining: true),
      memoryProtocol: '不发送写入协议',
      memorySection: '用户喜欢例子',
      onTool: (_) => fail('unexpected tool'),
      onStage: stages.add,
    );
    success.chunk(': ping\r\n\r\ndata: \r\n');
    success.delta('第');
    await first.future.timeout(const Duration(seconds: 5));
    expect(chunks, ['第']);
    success.delta('一级');
    await success.finish();
    await pending;
    expect(chunks.last, '第一级');
    expect(stages.last, '正在接收');
    expect(client.requests.length, 2);
    final req = client.requests.first;
    expect(req.body['stream'], isTrue);
    expect(req.body['reasoning_effort'], 'low');
    expect(client.requests.last.body, isNot(contains('reasoning_effort')));
    expect(req.body, isNot(contains('tools')));
    expect(req.headers.values['accept'], contains('text/event-stream'));
    expect(req.headers.values['accept-encoding'], 'identity');
    final system = req.body['messages'][0]['content'] as String;
    expect(system, contains('用户喜欢例子'));
    expect(system, isNot(contains('不发送')));
    expect(system, isNot(contains('不可泄露')));
    expect(system, isNot(contains('"kind"')));
    expect(system, contains('steps'));
    expect(system, isNot(contains('爬到第')));
    expect(system.length, lessThan(2300));
  });
  test('连接测试不信任 200 中的错误、畸形选择项或工具参数，也不回显服务端原文', () async {
    _seed();
    final endpoint = (await AiProfiles.load()).endpoint!;
    for (final payload in [
      '{"type":"error","message":"overloaded local-secret"}',
      '[{"local-secret":1}]',
      '{"choices":"local-secret"}',
      '{"choices":[null]}',
      '{"choices":[{"delta":{"tool_calls":[{"function":"local-secret"}]}}]}',
    ]) {
      final bad = _Response(200)..chunk('data: $payload\n\n');
      unawaited(bad.events.close());
      await expectLater(
        testAiConnection(_Client([bad]), endpoint),
        throwsA(
          isA<AiEndpointException>().having(
            (e) => e.message,
            'message',
            isNot(contains('local-secret')),
          ),
        ),
      );
    }
  });
  test('正常请求不吞格式异常，失败不自动重发，兼容一次性分段正文', () async {
    _seed();
    final error = _Response(502)..chunk('Bad Gateway');
    unawaited(error.events.close());
    final client = _Client([error]);
    await expectLater(
      runAgent(
        client,
        (await AiProfiles.load()).endpoint!,
        LocalTerm.create('课表'),
        [
          {'role': 'user', 'content': '你好'},
        ],
        budget: 32000,
        update: (_) {},
        onTool: (_) {},
      ),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          'message',
          contains('502'),
        ),
      ),
    );
    expect(client.requests.length, 1);
    final bytes = utf8.encode(
      jsonEncode({
        'choices': [
          {
            'message': {
              'content': [
                {'type': 'text', 'text': '第'},
                {'type': 'text', 'text': '三级'},
              ],
            },
          },
        ],
      }),
    );
    final answer = await readCompletion(
      Stream.fromIterable(bytes.map((b) => [b])),
      (_) {},
    );
    expect(answer.text, '第三级');
  });

  for (final brightness in Brightness.values) {
    testWidgets('iOS 320 宽与大字号 $brightness 教学组件可操作且没有 JSONL', (tester) async {
      _size(tester, const Size(320, 680));
      final state = GugaUiStateRegistry();
      addTearDown(state.disposeAll);
      for (final lesson in LearningExample.values) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: GugaUiRenderer(
                  key: ValueKey(lesson.name),
                  raw: lesson.document,
                  stateRegistry: state,
                  scopeKey: lesson.name,
                  fallback: (_) => const Text('无效演示'),
                ),
              ),
            ),
            brightness: brightness,
            scale: 1.22,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('无效演示'), findsNothing);
        expect(find.textContaining('"kind"'), findsNothing);
        expect(tester.takeException(), isNull, reason: lesson.name);
        if (lesson == LearningExample.paths ||
            lesson == LearningExample.stairs) {
          await tester.ensureVisible(find.text('下一步'));
          await tester.tap(find.text('下一步'));
          await tester.pumpAndSettle();
          expect(find.textContaining('共 5 种'), findsOneWidget);
          if (lesson == LearningExample.paths) {
            expect(find.textContaining('2 + 2'), findsOneWidget);
          }
        }
      }
    });
  }
  testWidgets('中文标点紧邻强调语法，保留代码星号与坏图解前的正文', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Answer(
            '这里**「例子」**紧跟。**重复使用。**而且保留 `a**b`。\n```guga_ui\n{"kind":"start","version":91}\n',
            uiBuilder: (raw, i, streaming, fallback) => GugaUiRenderer(
              raw: raw,
              scopeKey: 'bad',
              streaming: streaming,
              fallback: fallback,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('这里「例子」紧跟。重复使用。而且保留', findRichText: true),
      findsWidgets,
    );
    expect(find.textContaining('a**b', findRichText: true), findsWidgets);
    expect(find.textContaining('"kind"', findRichText: true), findsNothing);
    expect(find.textContaining('图解暂时无法显示'), findsOneWidget);
  });

  test('复制回答保留普通代码与数学正文，内部组件只留下可读标记', () {
    const a =
        '先看代码\n```dart\nvar x = 7;\n```\n然后看图\n```guga-ui\n{"kind":"start"}\n```\n结束。';
    expect(
      copyableReply(a),
      '先看代码\n```dart\nvar x = 7;\n```\n然后看图\n[互动图解]\n结束。',
    );
    expect(copyableReply('看这里\n```guga_card\n{"version":1}'), '看这里\n[互动卡片]');
    expect(copyableReply('{"kind":"start"}\n{"kind":"end"}'), '[互动图解]');
    expect(copyableReply('普通 **加粗** 以及 `a+b`'), '普通 **加粗** 以及 `a+b`');
  });

  testWidgets('流式裸 JSONL 和未闭合业务卡不显示源码', (tester) async {
    for (final text in [
      '{"kind":"start"}\n{"kind":"node"}',
      '介绍\n```guga-card\n{"kind":"start"}',
      '介绍\n```guga_card\n{"kind":"start"}\n```',
    ]) {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Answer(
              text,
              streaming: true,
              uiBuilder: (raw, i, streaming, _) => const Text('正在整理图解…'),
            ),
          ),
        ),
      );
      expect(find.textContaining('正在整理'), findsOneWidget);
      expect(find.textContaining('kind', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('新对话本机体验三张图解，未配置也可操作，不发请求不存消息', (tester) async {
    _size(tester, const Size(320, 690));
    FlutterSecureStorage.setMockInitialValues({});
    final before = HttpOverrides.current;
    final client = _Client([]);
    HttpOverrides.global = _Overrides(client);
    addTearDown(() => HttpOverrides.global = before);
    final chat = _Chat();
    await tester.pumpWidget(
      _app(AssistantPage(_Store(), storage: chat), scale: 1.22),
    );
    await tester.pumpAndSettle();
    final demo = find.text('体验互动图解');
    if (!aiBuiltinEnabled) {
      expect(demo, findsNothing);
      return;
    }
    await tester.ensureVisible(demo);
    await tester.tap(demo);
    await tester.pumpAndSettle();
    expect(find.text('爬到第 5 级，有几种走法？'), findsOneWidget);
    await tester.ensureVisible(find.text('下一步'));
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('共 5 种'), findsOneWidget);
    for (final tab in {'二分查找': LearningExample.binary, '二次函数': LearningExample.quadratic}.entries) {
      await tester.tap(find.text(tab.key));
      await tester.pumpAndSettle();
      expect(tester.widget<GugaUiRenderer>(find.byType(GugaUiRenderer)).raw, tab.value.document);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('关闭图解'));
    await tester.pumpAndSettle();
    expect(find.text('互动图解'), findsNothing);
    expect(client.requests, isEmpty);
    expect(chat.saved?.messages ?? [], isEmpty);
  });

  testWidgets('预览打开时切换系统深浅色，底色跟随且保留选中的演示', (tester) async {
    _size(tester, const Size(393, 852));
    Widget preview(Brightness brightness) => _app(
      Scaffold(body: Builder(builder:(context)=>TextButton(onPressed:()=>showLessonPreview(context),child:const Text('打开')))),
      brightness: brightness,
    );
    await tester.pumpWidget(preview(Brightness.light));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('二分查找'));
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('lesson-preview-surface'));
    Color? color() => tester.widget<Material>(surface).color;
    final light = color();
    expect(light, IosColors.of(tester.element(surface)).page);
    await tester.pumpWidget(preview(Brightness.dark));
    await tester.pumpAndSettle();
    expect(color(), isNot(light));
    expect(color(), IosColors.of(tester.element(surface)).page);
    expect(tester.widget<GugaUiRenderer>(find.byType(GugaUiRenderer)).raw, LearningExample.binary.document);
    await tester.pumpWidget(preview(Brightness.light));
    await tester.pumpAndSettle();
    expect(color(), light);
    await tester.tap(find.byTooltip('关闭图解'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS 附件和思考小窗互斥，保留键盘和草稿，五档都能保存', (tester) async {
    if (!aiBuiltinEnabled) return;
    _size(tester, const Size(393, 852));
    _seed();
    await tester.pumpWidget(_app(AssistantPage(_Store(), storage: _Chat())));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    await tester.enterText(input, '这是草稿');
    await tester.pumpAndSettle();
    final add = find.byTooltip('添加附件');
    final model = find.byTooltip('模型与思考强度');
    final slider = find.bySemanticsLabel('思考强度');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('文件'), findsOneWidget);
    await tester.tap(model);
    await tester.pumpAndSettle();
    expect(slider, findsOneWidget);
    expect(find.text('文件'), findsNothing);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('文件'), findsOneWidget);
    expect(slider, findsNothing);
    await tester.tap(model);
    await tester.pumpAndSettle();
    for (final i in [1,2,3,4,0]) {
      final rect = tester.getRect(slider);
      await tester.tapAt(Offset(rect.left+16+(rect.width-32)*i/4, rect.center.dy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      final profile = (await AiProfiles.load()).endpoint!;
      expect(profile.effort, effortOptions(profile)[i]);
    }
    await tester.tap(input);
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    expect(find.text('这是草稿'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(model);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(14, 200));
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    expect(find.text('这是草稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('接口页首屏只保留常用设置，手动模型、折叠高级与删除确认', (tester) async {
    if (!aiBuiltinEnabled) return;
    _size(tester, const Size(375, 824));
    _seed();
    await tester.pumpWidget(_app(const AiSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('默认模型'), findsOneWidget);
    expect(find.byTooltip('获取模型列表'), findsOneWidget);
    expect(find.text('默认思考强度'), findsOneWidget);
    expect(find.text('上下文窗口'), findsNothing);
    expect(find.text('删除此接口'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'gpt-6.1-sol'), 'custom-test');
    await tester.pumpAndSettle();
    expect(find.text('custom-test'), findsOneWidget);
    await tester.ensureVisible(find.text('高级设置'));
    await tester.tap(find.text('高级设置'));
    await tester.pumpAndSettle();
    expect(find.text('上下文窗口'), findsOneWidget);
    await tester.ensureVisible(find.text('删除此接口'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除此接口'));
    await tester.pumpAndSettle();
    expect(find.text('删除此接口？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await AiProfiles.load()).items, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS 按回答顺序显示图解，收到后文前可点，完成不重置，失败重试保留草稿', (tester) async {
    if (!aiBuiltinEnabled) return;
    _size(tester, const Size(393, 920));
    _seed();
    final first = _Response(200),
        second = _Response(502),
        retry = _Response(200);
    final client = _Client([first, second, retry]);
    final previous = HttpOverrides.current;
    HttpOverrides.global = _Overrides(client);
    addTearDown(() => HttpOverrides.global = previous);
    final chat = _Chat();
    await tester.pumpWidget(_app(AssistantPage(_Store(), storage: chat)));
    await tester.pumpAndSettle();
    Future<void> ask(String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.pump();
      await tester.tap(find.byTooltip('发送'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 360));
    }

    Future<void> finishFrame() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 3));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byTooltip('停止'), findsNothing);
    }

    await ask('你知道动态规划吗');
    expect(client.requests, hasLength(1));
    expect(find.byType(GugaUiRenderer), findsNothing);
    first.delta('先记住已经算过的答案。');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('先记住', findRichText: true), findsWidgets);
    first.delta('\n\n```guga-ui\n{"kind":"steps","title":"累计图书",');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(GugaUiRenderer), findsNothing);
    expect(find.textContaining('"kind"', findRichText: true), findsNothing);
    first.delta('"frames":[{"items":[17,"?"],"focus":0,"note":"已读十七本。"},{"items":[17,24],"sources":[0],"focus":1,"note":"又读七本，一共二十四本。"}]}\n```\n');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('停止'), findsOneWidget);
    expect(find.text('累计图书'), findsOneWidget);
    await tester.ensureVisible(find.text('下一步'));
    await tester.tap(find.text('下一步'));
    await tester.pump(const Duration(milliseconds: 230));
    first.delta('\n这里用到了上一步的结果。');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('一共二十四本'), findsOneWidget);
    unawaited(first.finish());
    await finishFrame();
    expect(find.textContaining('一共二十四本'), findsOneWidget);
    expect(chat.saved!.messages.last['explanation'], true);
    expect(chat.saved!.messages.last.containsKey('lesson'), isFalse);
    final content = chat.saved!.messages.last['content'] as String;
    expect(content.indexOf('先记住'), lessThan(content.indexOf('累计图书')));
    expect(content.indexOf('累计图书'), lessThan(content.indexOf('这里用到')));
    await ask('不太懂');
    expect(find.text('一步一步，数出所有走法'), findsNothing);
    second.chunk('Bad Gateway');
    unawaited(second.events.close());
    await finishFrame();
    expect(find.textContaining('502', findRichText: true), findsWidgets);
    expect(find.text('重试讲解'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '新草稿');
    await tester.ensureVisible(find.text('重试讲解'));
    await tester.tap(find.text('重试讲解'));
    await tester.pump();
    expect(client.requests, hasLength(3));
    expect(client.requests.last.body['messages'].last['content'], '不太懂');
    retry.delta('可以把它理解成记账，先算小计，再接着加。');
    unawaited(retry.finish());
    await finishFrame();
    expect(find.text('新草稿'), findsOneWidget);
    expect(find.text('重试讲解'), findsNothing);
    expect(chat.saved!.messages, hasLength(4));
    expect(chat.saved!.messages.last['explanation'], true);
    expect(chat.saved!.messages.last.containsKey('lesson'), isFalse);
    expect(chat.saved!.messages.last['content'], '可以把它理解成记账，先算小计，再接着加。');
    expect(client.requests, hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
