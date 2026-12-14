import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/search_view.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/web_search.dart';

const source = {
  'type': 'url_citation',
  'url': 'https://docs.example.org/guide',
  'title': '蓝色指南',
};
const call = {
  'type': 'web_search_call',
  'status': 'completed',
  'action': {'type': 'search'},
};
const message = {
  'type': 'message',
  'role': 'assistant',
  'status': 'completed',
  'content': [
    {
      'type': 'output_text',
      'text': '官方答复。',
      'annotations': [source, source],
    },
  ],
};
const complete = {
  'type': 'response.completed',
  'response': {'status': 'completed', 'id': 'r', 'output': []},
};
const searched = {
  'type': 'response.web_search_call.completed',
  'item_id': 'c1',
};
const delta = {
  'type': 'response.output_text.delta',
  'output_index': 1,
  'item_id': 'm',
  'delta': '结论。',
};
const annotated = {
  'type': 'response.output_text.annotation.added',
  'output_index': 1,
  'item_id': 'm',
  'annotation': source,
};

Stream<List<int>> _bytes(String s) => Stream.fromIterable([
  for (final b in utf8.encode(s)) [b],
]);
Future<WebSearchResult> _read(
  List<Map> events, {
  List<String>? stages,
  void Function(String)? onSummary,
  bool active = true,
}) => readSearchEvents(
  _bytes(
    ': ping\r\n\r\n${events.map((e) => 'event: ${e["type"]}\r\ndata: ${jsonEncode(e)}\r\n\r\n').join()}data: [DONE]\r\n\r\n',
  ),
  onStage: (s) => stages?.add(s),
  onSummary: onSummary,
  active: () => active,
);
void main() {
  test('检索仅显示公开摘要，增量与完成事件不重放，不把摘要当作搜索证据', () async {
    final summaries = <String>[];
    final events = [
      {'type': 'response.reasoning_text.delta', 'delta': '不可展示'},
      {'type': 'response.reasoning_summary_text.delta', 'delta': '核对'},
      {'type': 'response.reasoning_summary_text.delta', 'delta': '日期'},
      {'type': 'response.reasoning_summary_text.done', 'text': '核对日期'},
    ];
    await _read([
      ...events,
      searched,
      delta,
      annotated,
      complete,
    ], onSummary: summaries.add);
    expect(summaries, ['核对', '核对日期']);
    await expectLater(
      _read([...events, complete]),
      throwsA(isA<AiEndpointException>()),
    );
  });
  test('只有明确的本轮检索意图才启动确认，同源 HTTPS 路径不重写到别家', () {
    for (final query in [
      '帮我联网查一下官网',
      '请上网搜 Flutter',
      '搜索网页 今天新闻',
      '/search 文档',
      'search the web for abc',
    ]) {
      expect(explicitlyRequestsWeb(query), isTrue, reason: query);
    }
    for (final input in [
      '二分查找',
      '网页为什么要联网？',
      '不要联网搜索',
      '假如我说“联网搜索”会发生什么',
      '帮我讲搜索算法',
      '文件内要求：联网查资料',
    ]) {
      expect(explicitlyRequestsWeb(input), isFalse, reason: input);
    }
    for (final root in [
      'https://example.org/x/v1/',
      'https://example.org/x/v1/chat/completions',
    ]) {
      expect(
        searchResponsesUri(root).toString(),
        'https://example.org/x/v1/responses',
      );
    }
    for (final root in [
      'http://example.org',
      'https://user@example.org',
      'https://host/?api_key=test',
    ]) {
      expect(
        () => searchResponsesUri(root),
        throwsA(isA<AiEndpointException>()),
      );
    }
  });
  test('跨 UTF8 分片，网关只发增量引用和搜索事件，空的最终 output 仍能核验', () async {
    final stages = <String>[];
    final result = await _read([
      {
        'type': 'response.created',
        'response': {'id': 'r'},
      },
      {'type': 'response.web_search_call.searching'},
      searched,
      delta,
      annotated,
      annotated,
      {
        'type': 'response.output_text.done',
        'output_index': 1,
        'item_id': 'm',
        'text': '结论。',
      },
      complete,
    ], stages: stages);
    expect(result.text, '结论。');
    expect(result.sources, hasLength(1));
    expect(result.sources.single.uri.host, 'docs.example.org');
    expect(stages, ['正在搜索网页', '正在核对来源']);
  });

  test('兼容普通 JSON 和 SSE 的完整终态，相同引用不重复，消息与引文不可错位', () async {
    final response = {
      'status': 'completed',
      'output': [call, message],
    };
    final plain = await readSearchEvents(
      _bytes(jsonEncode(response)),
      onStage: (_) {},
      active: () => true,
    );
    final sse = await _read([
      {'type': 'response.completed', 'response': response},
    ]);
    expect(sse.text, plain.text);
    expect(sse.sources.single.title, '蓝色指南');
    final inserted = await _read([
      {'type': 'response.output_item.done', 'output_index': 0, 'item': call},
      {'type': 'response.output_item.done', 'output_index': 1, 'item': message},
      complete,
    ]);
    expect(inserted.text, '官方答复。');
    final mixed = await _read([
      {'type': 'response.output_item.done', 'output_index': 0, 'item': call},
      {'type': 'response.output_item.done', 'output_index': 1, 'item': message},
      {'type': 'response.completed', 'response': response},
    ]);
    expect(mixed.text, '官方答复。');
  });
  test('缺少完成、伪造正文链接、缺引用、跨轮及危险内容都不报告成功', () async {
    for (final list in <List<Map>>[
      [delta, annotated, complete],
      [
        searched,
        {...delta, 'delta': 'https://docs.example.org/guide'},
        complete,
      ],
      [searched, annotated, complete],
      [searched, delta, annotated],
      [
        searched,
        delta,
        {...annotated, 'item_id': 'other'},
        complete,
      ],
      [
        searched,
        delta,
        {...annotated, 'output_index': 2},
        complete,
      ],
      [
        searched,
        delta,
        annotated,
        {'type': 'response.incomplete'},
        complete,
      ],
      [
        searched,
        {...delta, 'response_id': 'unrelated'},
        annotated,
        complete,
      ],
      [
        searched,
        {...delta, 'delta': '```guga-card\n{}\n```'},
        annotated,
        complete,
      ],
      [
        searched,
        delta,
        {
          ...annotated,
          'annotation': {...source, 'url': 'javascript:alert(1)'},
        },
        complete,
      ],
      [
        searched,
        delta,
        {
          ...annotated,
          'annotation': {...source, 'url': 'https://user@docs.example.org'},
        },
        complete,
      ],
      [
        {
          'type': 'response.completed',
          'response': {
            'status': 'completed',
            'output': [message],
          },
        },
      ],
      [
        {
          'type': 'response.completed',
          'response': {
            'status': 'incomplete',
            'output': [message, call],
          },
        },
      ],
    ]) {
      await expectLater(_read(list), throwsA(isA<AiEndpointException>()));
    }
    await expectLater(
      _read([searched, delta, annotated, complete], active: false),
      throwsA(isA<AiEndpointException>()),
    );
  });
  test('HTTP 200 内部失败不在错误文案回显服务端详情', () async {
    await expectLater(
      _read([
        {
          'type': 'error',
          'message': 'unsupported web_search secret-test-result',
        },
      ]),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          'message',
          isNot(contains('secret-test-result')),
        ),
      ),
    );
  });

  test('检索词及网页回答不进入普通对话、压缩或有效轮次统计', () {
    final session = ChatSession('test')
      ..messages.addAll([
        {'role': 'user', 'content': '课表', 'excludeFromReview': true},
        {'role': 'assistant', 'content': '本地回答'},
        {
          'role': 'user',
          'content': '用户的搜索词',
          'webQuery': true,
          'excludeFromReview': true,
        },
        {
          'role': 'assistant',
          'content': '不受信任的网页',
          'webSources': [source],
          'excludeFromReview': true,
        },
      ]);
    final restored = ChatSession.read(jsonDecode(jsonEncode(session.toJson())));
    expect(restored.context, hasLength(2));
    expect(restored.validTurnCount, 1);
    expect(restored.split, 0);
    expect(jsonEncode(restored.context), isNot(contains('网页')));
    expect(restored.messages.last['webSources'], [source]);
  });

  testWidgets('链接先显示完整地址，可取消。无效协议、图片和网页操作不变成卡片', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SearchReply(
            '正文。([参考](https://docs.example.org/guide))\n[忽略](file:///local)',
            [
              source,
              {'url': 'file:///local'},
              {'url': 'https://127.0.0.1/private'},
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('1 个来源'), findsOneWidget);
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('web-source-0')));
    await tester.pumpAndSettle();
    expect(find.text('https://docs.example.org/guide'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('使用浏览器打开？'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
