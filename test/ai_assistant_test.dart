import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/tools.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _LocalHttp extends HttpOverrides {}

class _MemoryChat extends ChatStorage {
  @override
  Future<List<ChatSession>> list(String? term) async => [];
  @override
  Future<void> save(ChatSession s, {bool delete = false}) async {}
}

class _MemoryStore extends WorkspaceStore {
  _MemoryStore() : super(File('unused')) {
    book = Workbook.initial();
  }
  @override
  Future<void> change(void Function(Workbook) update, {int? expected}) async {
    expect(expected, revision);
    final copy = Workbook.read(book.toJson());
    update(copy);
    book = copy;
    revision++;
    notifyListeners();
  }
}

void main() {
  test('考试修改验证 ID、同名、时间和删除', () {
    final t = LocalTerm.create('示例');
    for (final id in ['a', 'b']) {
      t.saveExam(
        LocalExam(
          id: id,
          name: '数学',
          date: '2026-12-18',
          start: '09:00',
          end: '10:00',
          location: '图书馆',
        ),
      );
    }
    AiChange parse(String body) =>
        parseAiReply('{"exams":[{"name":"数学",$body}]}', t).single;
    expect(() => parse('"op":"delete"'), throwsFormatException);
    expect(
      () => parse('"op":"update","id":"a","start":"11:00"'),
      throwsFormatException,
    );
    parse('"op":"update","id":"a","date":"2026-12-20"').applyTo(t);
    expect(t.exams.last.location, '图书馆');
    expect(t.exams.last.id, 'a');
    parse('"op":"delete","from_date":"2026-12-20"').applyTo(t);
    expect(t.exams.single.id, 'b');
  });
  test('真实课表查询合并重叠时间并统计，删除只允许手动课', () {
    final t = LocalTerm.create('示例')..start = DateTime(2026, 12, 14);
    const row =
        '"name":"数学","date":"2026-12-14","start_section":1,"end_section":2';
    parseAiReply('{"courses":[{$row}]}', t).single.applyTo(t);
    t.saveExam(
      LocalExam(
        id: 'e',
        name: '听力',
        date: '2026-12-14',
        start: '08:00',
        end: '12:00',
      ),
    );
    const args = {'from': '2026-12-14', 'to': '2026-12-14'};
    expect(queryTerm(t, 'find_free_time', args), contains('12:00–22:00'));
    expect(queryTerm(t, 'get_statistics', args), contains('"数学":2'));
    expect(queryTerm(t, 'check_conflicts', args), contains('听力'));
    parseAiReply('{"courses":[{$row,"op":"delete"}]}', t).single.applyTo(t);
    expect(t.courses, isEmpty);
  });
  test('SSE 跨 UTF8 字节解析思考、工具增量、用量和断流', () async {
    final bytes = utf8.encode(
      'data: {"choices":[{"delta":{"reasoning_content":"想","tool_calls":[{"index":0,"id":"1","function":{"name":"get_exams","arguments":"{"}}]}}]}\n\ndata: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"}"}}]}}]}\ndata: {"choices":[],"usage":{"total_tokens":98}}\ndata: [DONE]\n',
    );
    final c = await readCompletion(
      Stream.fromIterable(bytes.map((v) => [v])),
      (_) {},
    );
    expect(c.calls[0]!['function']['arguments'], '{}');
    expect(c.usage, 98);
    expect(c.reasoning, '想');
    await expectLater(
      readCompletion(
        Stream.value(
          utf8.encode('data: {"choices":[{"delta":{"content":"中"}}]}\n'),
        ),
        (_) {},
      ),
      throwsA(isA<AiEndpointException>()),
    );
  });
  test('服务不支持工具时用 JSON 查询，查询后返回回答', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = HttpOverrides.runWithHttpOverrides(
      HttpClient.new,
      _LocalHttp(),
    );
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    final requests = <Data>[];
    server.listen((req) async {
      requests.add(jsonDecode(await utf8.decoder.bind(req).join()));
      if (requests.length == 1) {
        req.response.statusCode = 400;
        req.response.write('tools unsupported');
      } else {
        req.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': requests.length == 2
                      ? '{"tool":"get_exams"}'
                      : '暂无考试',
                },
              },
            ],
          }),
        );
      }
      await req.response.close();
    });
    final log = <String>[];
    var text = '';
    await runAgent(
      client,
      (
        url: 'http://127.0.0.1:${server.port}',
        key: 'local',
        model: 'local',
        effort: null,
      ),
      LocalTerm.create('测试'),
      [
        {'role': 'user', 'content': '查考试'},
      ],
      update: (v) => text = v.text,
      onTool: log.add,
      budget: 32000,
    );
    expect(requests.first['tools'], isNotEmpty);
    expect(requests.last['tools'], isNull);
    expect(log, ['查询考试']);
    expect(text, '暂无考试');
  });
  test('摘要只替换发送内容，存储隔离、重读和删除', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final storage = ChatStorage(root: dir);
    final s = ChatSession('a');
    for (var i = 0; i < 4; i++) {
      s.messages.add({'role': 'user', 'content': '问题 $i'});
      s.messages.add({'role': 'assistant', 'content': '回答 $i'});
    }
    expect(s.split, 4);
    s.compact(s.split, '旧摘要');
    expect(s.context.length, 5);
    await storage.save(s);
    expect(await storage.list('b'), isEmpty);
    final saved = (await storage.list('a')).single;
    expect(saved.messages.length, 8);
    saved.reset();
    expect(saved.context, isEmpty);
    await storage.save(saved, delete: true);
    expect(await storage.list('a'), isEmpty);
  });
  test('思考模式关闭按服务商映射', () {
    expect(
      effortFields((
        url: 'https://api.deepseek.com',
        key: '',
        model: 'deepseek',
        effort: 'off',
      )),
      {
        'thinking': {'type': 'disabled'},
      },
    );
    expect(
      effortFields((
        url: 'https://example.com',
        key: '',
        model: 'unknown',
        effort: 'auto',
      )),
      isEmpty,
    );
  });
  testWidgets('小屏助手输入、预览与确认', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final store = _MemoryStore();
    await tester.pumpWidget(
      MaterialApp(home: AssistantPage(store, storage: _MemoryChat())),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '**考试**\n```json\n{"exams":[{"name":"数学","date":"2026-12-20","start":"09:00"}]}\n```\n```html\n<h1>测试</h1>\n```',
    );
    // 有字之后发送键才亮起。
    await tester.pump();
    await tester.tap(find.byTooltip('预览回复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('打开预览'), findsOneWidget);
    expect(find.text('应用 1 项'), findsOneWidget);
    expect(store.book.active.exams, isEmpty);
    await tester.ensureVisible(find.text('应用 1 项'));
    await tester.tap(find.text('应用 1 项'));
    await tester.pumpAndSettle();
    expect(store.book.active.exams.single.name, '数学');
    expect(find.text('应用 1 项'), findsNothing);
    await tester.ensureVisible(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, '撤销')).enabled,
      isTrue,
    );
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(store.book.active.exams, isEmpty);
    expect(
      previewDocument('<script>1</script>'),
      contains('sandbox="allow-scripts"'),
    );
  });
  if (aiBuiltinEnabled) {
    testWidgets('模型弹层切换强度和模型、设置不丢草稿', (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'ai.profiles': jsonEncode([
          {
            'key': 'local',
            'url': 'https://example.org',
            'model': 'gpt-6',
            'models': ['gpt-6', 'other'],
            'effort': 'medium',
          },
        ]),
      });
      final store = _MemoryStore();
      await tester.pumpWidget(
        MaterialApp(home: AssistantPage(store, storage: _MemoryChat())),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '草稿');
      // 输入框上的「⚡ 中」弹出强度滑杆卡，键盘不收。
      await tester.tap(find.byTooltip('模型与思考强度'));
      await tester.pumpAndSettle();
      final slider = find.bySemanticsLabel('思考强度');
      await tester.tapAt(tester.getTopRight(slider) + const Offset(-12, 22));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ultra'), findsWidgets);
      // 卡片顶部直接选模型，完整配置从对话列表进入。
      await tester.tap(find.byKey(const ValueKey('guga-ai-config')));
      await tester.pumpAndSettle();
      expect(find.text('gpt-6'), findsWidgets);
      await tester.tap(find.text('other'));
      await tester.pumpAndSettle();
      expect(find.text('other'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('guga-ai-sidebar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('配置'));
      await tester.pumpAndSettle();
      expect(find.text('other'), findsWidgets);
      await tester.ensureVisible(find.text('管理接口与 API Key'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('管理接口与 API Key'));
      await tester.pumpAndSettle();
      expect(find.text('保存'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('草稿'), findsOneWidget);
    });
  }
}
