import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/getting_started.dart';
import 'package:guga_schedule/ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('分组页 $brightness 使用统一背景，窄屏大字可滚动到教程操作', (t) async {
      t.view.physicalSize = const Size(320, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 600),
              textScaler: TextScaler.linear(1.5),
            ),
            child: GettingStarted(firstLaunch: true),
          ),
        ),
      );
      await t.pumpAndSettle();
      final colors = IosColors.of(t.element(find.byType(IosGroupedPage)));
      expect(
        t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        colors.page,
      );
      expect(
        t.widget<AppBar>(find.byType(AppBar)).backgroundColor,
        colors.page,
      );
      expect(find.byTooltip('返回'), findsNothing);
      expect(find.text('跳过'), findsOneWidget);
      await t.scrollUntilVisible(find.text('手动添加课程'), 200);
      await t.pumpAndSettle();
      expect(find.text('手动添加课程').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('分组折叠项独立保存展开状态，滚出视口后可恢复和收起', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: IosGroupedPage(
          title: '预览',
          body: ListView.builder(
            itemCount: 80,
            itemBuilder: (_, i) => IosGroup(
              children: [
                IosDisclosure(
                  key: ValueKey(i),
                  title: '展开$i',
                  expandedTitle: '收起$i',
                  child: SelectableText('正文$i'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('展开0'));
    await t.pumpAndSettle();
    expect(find.text('正文0'), findsOneWidget);
    expect(find.text('正文1'), findsNothing);
    final list = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('展开50'), 400, scrollable: list);
    expect(find.text('正文0'), findsNothing);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey(0)),
      -400,
      scrollable: list,
    );
    await t.pumpAndSettle();
    expect(find.text('正文0'), findsOneWidget);
    await t.tap(find.text('收起0'));
    await t.pumpAndSettle();
    expect(find.text('正文0'), findsNothing);
  });
}
