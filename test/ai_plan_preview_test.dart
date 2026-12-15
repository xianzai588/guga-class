import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_model.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_preview.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_store.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _Workspace extends WorkspaceStore {
  _Workspace() : super(File('unused')) {
    book = Workbook.initial();
    book.active.start = DateTime(2026, 12, 14);
    parseAiReply(
      '{"courses":[{"name":"高等数学","date":"2026-12-14","start_section":1,"end_section":2}]}',
      book.active,
    ).forEach((c) => c.applyTo(book.active));
  }

  void revise() {
    revision++;
    notifyListeners();
  }
}

StudyPlan _draft(WorkspaceStore workspace) => StudyPlan.create(
  workspaceId: workspace.book.active.id,
  title: '算法与数学备赛',
  startDate: '2026-12-14',
  endDate: '2026-12-14',
  tasks: [
    for (final (subject, start, end) in [
      ('算法', '08:30', '09:30'),
      ('数学', '09:00', '10:00'),
    ])
      StudyTask.create(
        subject: subject,
        title: '练习',
        date: '2026-12-14',
        start: start,
        end: end,
      ),
  ],
);

void main() {
  test('写入前确认失效不会落盘，计划和出处重载后也只能确认一次', () async {
    final dir = await Directory.systemTemp.createTemp('plan-restart-');
    addTearDown(() => dir.delete(recursive: true));
    final store = StudyPlanStore(root: dir);
    addTearDown(store.dispose);
    await store.load();
    StudyPlan draft() => StudyPlan.create(
      workspaceId: 'w',
      origin: 'run/preview',
      sourceUrls: const ['https://example.org/notice'],
      title: '复习',
      startDate: '2027-03-10',
      endDate: '2027-03-10',
      tasks: [
        StudyTask.create(
          subject: '数学',
          title: '函数',
          date: '2027-03-10',
          start: '10:30',
          end: '11:15',
          plannedMinutes: 45,
        ),
      ],
    );
    final file = await store.file();
    var checks = 0;
    await expectLater(
      store.savePlan(draft(), canCommit: () => ++checks == 1),
      throwsStateError,
    );
    expect(await file.exists(), isFalse);
    expect(await dir.list().toList(), isEmpty);
    final accepted = draft();
    final save = store.savePlan(accepted);
    final duplicate = store.savePlan(draft());
    await save;
    await expectLater(duplicate, throwsA(isA<PlanAlreadySaved>()));
    final bytes = await file.readAsBytes();
    final restored = StudyPlanStore(root: dir);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.plansFor('w').single.toJson(), accepted.toJson());
    await expectLater(
      restored.savePlan(draft()),
      throwsA(isA<PlanAlreadySaved>()),
    );
    expect(await file.readAsBytes(), bytes);
  });

  testWidgets('调整时重新核对课程和内部重叠，课表修订使未确认草稿失效', (tester) async {
    final workspace = _Workspace();
    addTearDown(workspace.dispose);
    final draft = _draft(workspace);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyPlanPreview(
            workspace: workspace,
            plan: draft,
            revision: workspace.revision,
            allowSave: true,
          ),
        ),
      ),
    );
    bool canSave() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '确认保存计划'))
            .onPressed !=
        null;
    expect(canSave(), isFalse);
    expect(find.textContaining('高等数学'), findsOneWidget);
    await tester.tap(find.byTooltip('推后一天').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('推后一天').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('计划内部重叠'), findsOneWidget);
    expect(canSave(), isFalse);
    await tester.tap(find.byTooltip('推后一天').last);
    await tester.pumpAndSettle();
    expect(canSave(), isTrue);
    expect(draft.tasks.last.date, '2026-12-14');
    workspace.revise();
    await tester.pump();
    expect(canSave(), isFalse);
    expect(find.textContaining('课表已变化'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('临时对话没有保存入口，窄屏可调整预览', (tester) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = _Workspace();
    addTearDown(workspace.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudyPlanPreview(
            workspace: workspace,
            plan: _draft(workspace),
            revision: workspace.revision,
            allowSave: false,
          ),
        ),
      ),
    );
    expect(find.text('确认保存计划'), findsNothing);
    await tester.tap(find.byTooltip('推后 15 分钟').first);
    await tester.pumpAndSettle();
    expect(find.text('08:45–09:45'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('排队中的保存再次确认版本，写入失败后不残留虚假计划', () async {
    final workspace = _Workspace();
    addTearDown(workspace.dispose);
    final draft = _draft(workspace);
    final memory = StudyPlanStore.ephemeral();
    addTearDown(memory.dispose);
    final rev = workspace.revision;
    final pending = memory.savePlan(
      draft,
      canCommit: () => workspace.revision == rev,
    );
    workspace.revise();
    await expectLater(pending, throwsStateError);
    expect(memory.plansFor(draft.workspaceId), isEmpty);

    final dir = await Directory.systemTemp.createTemp('plan-rollback');
    final invalid = File('${dir.path}/file');
    await invalid.writeAsString('not a directory');
    addTearDown(() async {
      await invalid.delete();
      await dir.delete();
    });
    final broken = StudyPlanStore(root: Directory(invalid.path));
    addTearDown(broken.dispose);
    await expectLater(
      broken.savePlan(draft),
      throwsA(isA<FileSystemException>()),
    );
    expect(broken.byId(draft.id), isNull);
  });
}
