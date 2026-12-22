import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/process_step.dart';
import 'package:guga_schedule/features/ai/run_progress.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart'
    show UiLanguage;

import 'lang_capture.dart';

// 模拟两次检索的存档。仅使用保留示例域名，不发送网络请求。
void main() {
  testWidgets('393 宽的分段检索消息和来源展开态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 844);
    addTearDown(tester.view.reset);
    await tester.runAsync(loadFonts);
    final dir = Directory('build/v1-gallery-r3b')..createSync(recursive: true);
    const lead = '## 两场展览可以同一天看吗？\n\n先核对展期，再看两个场馆的入场时间。';
    const first = '**5 月 18 日到 25 日**，两场展览同时开放。河岸馆的摄影展结束得更早，建议先去。 [1,2]';
    const last =
        '两馆相隔一站地铁，午后再去设计馆即可。周一两馆都闭馆，订票时记得避开。 [3]\n\n'
        '\x60\x60\x60guga\n'
        '<list connector="divider">\n'
        ' <list-item icon="image" tone="blue" title="10:00　河岸馆">看摄影展，预留 90 分钟。</list-item>\n'
        ' <list-item icon="layers" tone="green" title="14:00　设计馆">参观常设展和临时展厅。</list-item>\n'
        '</list>\n\x60\x60\x60';
    const data = [
      {
        'url': 'https://river.example.org/photo',
        'title': '河岸馆 · 春季摄影展',
        'pageRead': false,
      },
      {
        'url': 'https://design.example.org/may',
        'title': '设计馆 · 五月展览日历',
        'pageRead': false,
      },
      {
        'url': 'https://city.example.org/open',
        'title': '开放时间与交通指南',
        'pageRead': false,
      },
    ];
    final steps = [
      {
        'at': lead.length,
        'label': '联网搜索',
        'query': '春季摄影展 设计展 展期',
        'refs': [1, 2],
      },
      {
        'at': '$lead\n\n$first'.length,
        'label': '联网搜索',
        'query': '两馆 交通及开放时间',
        'refs': [3],
      },
    ];
    for (final mode in Brightness.values) {
      final key = GlobalKey();
      final screen = GlobalKey();
      final background = mode == Brightness.light
          ? Colors.white
          : const Color(0xff151619);
      await tester.pumpWidget(
        RepaintBoundary(
          key: screen,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: previewTheme(mode),
            home: Scaffold(
              backgroundColor: background,
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: key,
                  child: Material(
                    color: background,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(17, 22, 17, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RunProgress(
                            AgentRunView(
                              toolSteps: steps,
                              sources: data,
                              processSteps: [
                                for (final step in steps)
                                  ProcessStep(
                                    'web_search',
                                    '搜索',
                                    summary: step['query'] as String,
                                    refs: step['refs'] as List<int>,
                                  ).completed(null),
                              ],
                            ),
                            details: (_) => const SizedBox.shrink(),
                          ),
                          Answer(
                            '$lead\n\n$first\n\n$last',
                            uiLanguage: UiLanguage.v2,
                            sources: data,
                            toolSteps: steps,
                            verifiedLinks: data
                                .map((e) => e['url'] as String)
                                .toSet(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chip = find.text('river.example.org +1');
      expect(chip, findsOneWidget);
      expect(find.text('city.example.org'), findsOneWidget);
      expect(find.textContaining('[1,2]', findRichText: true), findsNothing);
      expect(find.textContaining('[3]', findRichText: true), findsNothing);
      expect(find.bySemanticsLabel('搜索 等 2 步'), findsOneWidget);
      await tester.tap(find.byTooltip('查看过程'));
      await tester.pumpAndSettle();
      for (final state in ['process', 'sources']) {
        if (state == 'sources') {
          await tester.tap(find.textContaining('春季摄影展 设计展 展期'));
          await tester.pumpAndSettle();
          expect(find.text('河岸馆 · 春季摄影展'), findsOneWidget);
        }
        await savePreview(
          tester,
          screen,
          File('${dir.path}/${mode.name}-$state.png'),
        );
      }
      await tester.tap(find.byTooltip('查看过程'));
      await tester.pumpAndSettle();
      for (final expanded in [false, true]) {
        if (expanded) {
          await tester.tap(chip);
          await tester.pumpAndSettle();
          expect(find.text('设计馆 · 五月展览日历'), findsOneWidget);
          expect(find.text('开放时间与交通指南'), findsNothing);
        }
        await savePreview(
          tester,
          key,
          File(
            '${dir.path}/${mode.name}-${expanded ? 'expanded' : 'collapsed'}.png',
          ),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });
}
