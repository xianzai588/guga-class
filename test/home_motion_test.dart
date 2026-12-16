import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/glass_dock.dart';
import 'package:guga_schedule/today_page.dart';
import 'package:timetable/timetable.dart';

class _Term extends LocalTerm {
  _Term() : super('workspace', 'term', '课表', '秋季', DateTime(2026, 12, 14));

  int reads = 0;

  @override
  List<CourseBlock> get blocks {
    reads++;
    return super.blocks;
  }
}

class _Store extends WorkspaceStore {
  _Store(_Term term) : super(File('unused')) {
    book = Workbook(term.id, [term]);
  }

  void refresh() => notifyListeners();
}

void main() {
  testWidgets('首页连滑跨周时复用课程，编辑后星期栏和列表一起更新', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 890);
    addTearDown(tester.view.reset);
    final day = ValueNotifier(DateTime.utc(2026, 12, 19));
    final term = _Term();
    final store = _Store(term);
    addTearDown(store.dispose);
    addTearDown(day.dispose);
    void add(String name, int weekday) => term.saveManual((
      name: name,
      weekday: weekday,
      startSection: 1,
      endSection: 2,
      weeks: [1, 2],
      location: 'A101',
      teacher: null,
      note: null,
    ));
    add('周六课程', 6);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayPage(
            store: store,
            day: day,
            onCourseTap: (_, _) {},
            onImport: () {},
            bottomInset: 90,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    term.reads = 0;
    final pages = find.byType(PageView);
    for (final direction in [-1, -1, 1, -1]) {
      await tester.dragFrom(
        tester.getTopLeft(pages) + Offset(direction < 0 ? 330 : 70, 35),
        Offset(direction * 275, 0),
      );
      await tester.pumpAndSettle();
    }
    expect(day.value, DateTime.utc(2026, 12, 21));
    expect(term.reads, 0, reason: '换日期无需重新解析课表');
    expect(find.text('周一课程'), findsNothing);
    add('周一课程', 1);
    store.refresh();
    await tester.pumpAndSettle();
    expect(term.reads, 1);
    expect(find.text('周一课程'), findsWidgets);
    expect(find.bySemanticsLabel('12月21日 周一，1 节课'), findsOneWidget);
  });

  testWidgets('窗口尺寸初始化和输入栏切换时底栏能从零宽恢复', (tester) async {
    Widget dock(double width) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: width,
          child: GugaDock(
            tab: 2,
            onTab: (_) {},
            action: DockAction(icon: Icons.add, label: '添加', onTap: () {}),
            field: const Text('输入'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(dock(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(dock(360));
    await tester.pumpAndSettle();
    expect(find.text('输入'), findsOneWidget);
  });
}
