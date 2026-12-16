import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/notice_review.dart';
import 'package:guga_schedule/features/ai/public_page.dart';
import 'package:guga_schedule/features/ai/research.dart';
import 'package:guga_schedule/features/ai/search_view.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/web_search.dart';

class _Provider implements SearchProvider {
  @override
  String host = 'example.org';
  final queries = <String>[];
  final source = SearchSource(
    '2027 浙江赛区组委会公告',
    Uri.parse('https://meet.example.org/start'),
  );
  @override
  Future<WebSearchResult> search(
    String query, {
    required void Function(String) onStage,
    required bool Function() active,
  }) async {
    queries.add(query);
    return WebSearchResult('报名须知', [source]);
  }
}

void main() {
  const endpoint = 'https://api.example.org/v1';
  AiProfiles profiles() => AiProfiles([
    {
      'url': endpoint,
      'key': 'model-only',
      'model': 'example',
      'tavily_key': 'tvly-legacy',
    },
  ]);

  test('公开检索的授权绑定协议、域名、端口与路径，旧密钥不可改变接收方', () {
    final settings = profiles();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    expect(settings.searchProvider(client), isA<ResponsesWebSearchProvider>());
    expect(settings.approvedSearch, isFalse);
    settings.active['search_grant'] = settings.searchRecipient;
    expect(settings.approvedSearch, isTrue);
    for (final url in [
      'https://api.example.org:9443/v1',
      'https://api.example.org/v2',
      'https://other.example.org/v1',
    ]) {
      settings.active['url'] = url;
      expect(settings.approvedSearch, isFalse);
    }
    settings.active['url'] = endpoint;
    settings.active['search_provider'] = 'tavily';
    expect(settings.approvedSearch, isFalse);
    expect(settings.searchProvider(client), isA<TavilySearchProvider>());
    settings.active['search_grant'] = settings.searchRecipient;
    expect(settings.approvedSearch, isTrue);
    settings.active['web_mode'] = 'off';
    expect(settings.approvedSearch, isFalse);
    settings.active.remove('search_grant');
    settings.active['web_mode'] = 'auto';
    expect(settings.approvedSearch, isFalse);
  });

  test('一轮授权仅覆盖确认主题内的公开词，改词后不重放旧批准，陌生词再问', () async {
    final provider = _Provider();
    final run = AgentRun('session')..start();
    final prompts = <String>[];
    late AgentResearch research;
    research = AgentResearch(
      mode: WebSearchMode.auto,
      provider: provider,
      run: run,
      approveQuery: (draft) async {
        prompts.add(draft);
        if (prompts.length > 1) return null;
        research.allowForTask();
        return '浙江赛区 组委会公告';
      },
      approvePage: (_) async => false,
      active: () => true,
      onStage: (_) {},
    );
    final ask = research.tools.first.execute;
    await ask({'query': '北京赛区'});
    await ask({'query': '浙江赛区'});
    await ask({'query': '北京赛区'});
    expect(prompts, ['北京赛区', '北京赛区']);
    expect(provider.queries, ['浙江赛区 组委会公告', '浙江赛区']);
    expect(research.available('web_search'), isFalse);
    research.close();
    run.finish();
  });

  test('正式入口使用当前接口授权，关闭联网不注册工具，读页在拿到来源后可用', () {
    final settings = profiles();
    settings.active['search_grant'] = settings.searchRecipient;
    for (final mode in WebSearchMode.values) {
      settings.active['web_mode'] = mode.name;
      final turn = ChatTurn(
        target: ChatSession('term'),
        budget: AgentBudget(),
        isCurrent: () => true,
        publish: (_) {},
        onTimeout: () {},
      );
      turn.start(
        profiles: settings,
        question: '查询天文年历',
        allowTavily: false,
        enableResearch: true,
        approveQuery: (_, _) async => null,
        approvePage: (_) async => false,
      );
      final r = turn.research;
      expect(r == null, !aiBuiltinEnabled || mode == WebSearchMode.off);
      if (r != null) {
        expect(
          r.tools.map((t) => t.name),
          containsAll([
            'web_search',
            'fetch_url',
            'find_in_page',
            'search_sources',
          ]),
        );
        expect(r.available('fetch_url'), isFalse);
        expect(r.autoApproved('天文年历'), isTrue);
        expect(r.autoApproved('未提及的私有数据'), isFalse);
        expect(r.autoApproved('我的天文年历'), isFalse);
        r.privacy.protectValues(['天文年历']);
        expect(r.autoApproved('天文年历'), isFalse);
        expect(r.mustSearch, mode == WebSearchMode.required);
      }
      turn.stop();
      expect(r?.autoApproved('天文年历') ?? false, isFalse);
    }
  });

  test('摘要、正文和定位分开记录，正文中的转载与冲突可推翻摘要', () async {
    final provider = _Provider();
    final run = AgentRun('session')..start();
    final review = NoticeReview('2027 浙江赛区官方通知', 2027);
    var reads = 0;
    final research = AgentResearch(
      mode: WebSearchMode.auto,
      provider: provider,
      run: run,
      review: review,
      approveQuery: (draft) async => draft,
      approvePage: (_) async => true,
      readPage: (_) async {
        reads++;
        return '转载。发布日期：2027-02-03。报名截止：2027年3月4日。';
      },
      active: () => true,
      onStage: (_) {},
    );
    Future<Data> tool(String name, Data args) async => jsonDecode(
      await research.tools.singleWhere((t) => t.name == name).execute(args),
    );
    await tool('web_search', {'query': '浙江赛区 组委会公告'});
    expect(review.missing, isFalse);
    expect(research.records('').single['pageRead'], isFalse);
    await tool('fetch_url', {'source': 1});
    await tool('fetch_url', {'source': 1});
    expect(reads, 1);
    expect(review.missing, isTrue);
    final hits = await tool('find_in_page', {'source': 1, 'text': '截止'});
    expect(hits['untrusted_matches'], hasLength(1));
    final record = research.records('报名时间尚待核对 [1]。').single;
    expect(record['pageRead'], isTrue);
    expect(record['evidence'], contains('截止'));
    expect(record['claim'], contains('尚待核对'));
    expect(record['dates'], contains('2027年3月4日'));
    expect(record['dates'], contains('2027-02-03'));
    final session = ChatSession('term');
    session.record('assistant', '报名时间尚待核对 [1]。')['webSources'] = [record];
    final saved = jsonEncode(session.toJson());
    expect(saved, isNot(contains('报名截止')));
    expect(saved, contains('2027-02-03'));
    expect(saved, contains('尚待核对'));
    expect(record['evidence'], contains('报名截止'));
    expect(jsonEncode(run.view.sources), isNot(contains('报名截止')));
    expect(
      (await tool('search_sources', {}))['sources'][0]['page_read'],
      isTrue,
    );
    research.close();
    run.finish();
  });

  test('正文抽取分隔段落并拒绝隐藏文字、编码凭据、未授权重定向', () {
    expect(
      pageText(
        '<main><p>乙</p><p>丙</p><span style="display: none">丁</span></main>',
        isHtml: true,
      ),
      '乙 丙',
    );
    for (final s in [
      'https://@docs.example.org/',
      'https://docs.example.org/file?%61ccess_token=secret',
      'https://docs.example.org/file%0a',
      'https://docs.example.org/file?signature=secret',
    ]) {
      expect(SearchSource.read({'url': s}), isNull, reason: s);
    }
  });

  testWidgets('仅在用户明确勾选并提交时开启本轮检索授权', (tester) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => askWebQuery(
                context,
                'example.org',
                '太阳',
                agent: true,
                onTaskConsent: () => count++,
              ),
              child: const Text('提问'),
            ),
          ),
        ),
      ),
    );
    for (final cancel in [true, false]) {
      await tester.tap(find.text('提问'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('web-task')));
      await tester.pumpAndSettle();
      expect(count, 0);
      if (cancel) {
        await tester.tap(find.byTooltip('关闭搜索'));
      } else {
        await tester.tap(find.text('允许本次任务检索'));
      }
      await tester.pumpAndSettle();
    }
    expect(count, 1);
  });
}
