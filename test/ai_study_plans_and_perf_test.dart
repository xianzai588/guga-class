import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/examples.dart';

import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_portability.dart';
import 'package:guga_schedule/features/ai/memory/memory_recall.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_model.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_page.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_store.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

final _perfKey = List<int>.generate(32, (i) => (i * 13 + 7) & 0xff);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('阶段五：复习计划与任务业务模块 (StudyPlanStore)', () {
    test('完整 CRUD、任务完成状态本地持久化、修订记录与双层冲突检测', () async {
      final dir = await Directory.systemTemp.createTemp('guga-plans-');
      addTearDown(() => dir.delete(recursive: true));

      final term = LocalTerm.create('2026秋')..start = DateTime(2026, 12, 14);
      parseAiReply(
        '{"courses":[{"name":"高等数学","date":"2026-12-14","start_section":1,"end_section":2}]}',
        term,
      ).forEach((c) => c.applyTo(term));

      final store = StudyPlanStore(root: dir);
      final plan = StudyPlan.create(
        workspaceId: term.id,
        title: '期末冲刺一周计划',
        startDate: '2026-12-14',
        endDate: '2026-12-20',
        tasks: [
          StudyTask.create(
            subject: '线代',
            title: '刷第一章真题',
            date: '2026-12-14',
            start: '08:30',
            end: '09:30',
          ),
          StudyTask.create(
            subject: '英语',
            title: '精听一套卷子',
            date: '2026-12-14',
            start: '09:00',
            end: '10:30',
          ),
        ],
      );

      // 冲突检测：同时检出与 1-2 节高数的课表冲突 & 线代/英语计划内部重叠冲突
      final conflicts = detectStudyPlanConflicts(plan, term);
      expect(
        conflicts.any((c) => c.kind == StudyConflictKind.scheduleConflict),
        isTrue,
      );
      expect(
        conflicts.any((c) => c.kind == StudyConflictKind.internalOverlap),
        isTrue,
      );

      await store.savePlan(plan);
      await store.toggleTask(plan.id, plan.tasks.first.id);
      await store.rescheduleTask(
        planId: plan.id,
        taskId: plan.tasks.last.id,
        date: '2026-12-14',
        start: '19:00',
        end: '20:30',
      );

      // 重新从磁盘加载验证完成状态、改期与修订历史持久化
      final reloaded = StudyPlanStore(root: dir);
      await reloaded.load();
      final saved = reloaded.byId(plan.id)!;
      expect(saved.completedCount, 1);
      expect(saved.tasks.last.start, '19:00');
      expect(saved.revisions.length, 3);

      // 归档与删除
      await reloaded.setArchived(plan.id, true);
      expect(reloaded.plansFor(term.id, includeArchived: false), isEmpty);
      expect(reloaded.plansFor(term.id, includeArchived: true).length, 1);
      await reloaded.deletePlan(plan.id);
      expect(reloaded.byId(plan.id), isNull);
    });

    testWidgets('StudyPlansPage 渲染计划、冲突提示并支持勾选完成', (tester) async {
      final term = LocalTerm.create('计划 UI 测试')..start = DateTime(2026, 12, 14);
      final store = StudyPlanStore.ephemeral();
      final plan = StudyPlan.create(
        workspaceId: term.id,
        title: '高数期末复习',
        startDate: '2026-12-14',
        endDate: '2026-12-18',
        tasks: [
          StudyTask.create(
            subject: '高等数学',
            title: '完成极限专题练习',
            date: '2026-12-14',
            start: '19:00',
            end: '21:00',
          ),
        ],
      );
      await store.savePlan(plan);

      await tester.pumpWidget(
        MaterialApp(
          home: StudyPlansPage(store: store, term: term),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('高数期末复习'), findsOneWidget);
      expect(find.textContaining('0/1 已完成'), findsOneWidget);

      await tester.tap(find.text('高等数学 · 完成极限专题练习'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1/1 已完成'), findsOneWidget);
    });
  });

  group('阶段验收 8.4：性能与主线程非阻塞基准测量', () {
    test('100 / 1000 / 5000 条记忆两阶段召回延迟、加密读写耗时与生成式 UI 滑块联动性能', () async {
      final now = DateTime(2026, 12, 13, 12);

      // 1. 记忆召回延迟测量（100 / 1000 / 5000 条）
      for (final count in [100, 1000, 5000]) {
        final corpus = [
          for (var i = 0; i < count; i++)
            MemoryItem.create(
              category: i % 4 == 0
                  ? MemoryCategory.preference
                  : MemoryCategory.topic,
              type: i % 4 == 0 ? MemoryType.user : MemoryType.context,
              path: i % 5 == 0 ? 'study/english/cet6' : 'study/general/note_$i',
              text: i == count ~/ 2
                  ? '英语六级听力重点练长对话和新闻听力'
                  : '第 $i 条学习背景记录：每周固定复盘错题并调整计划',
              source: MemorySource.manual,
              now: now.subtract(Duration(minutes: i)),
            ),
        ];
        final sw = Stopwatch()..start();
        final res = recallMemoriesHierarchical(
          corpus,
          skill: AiSkill.study,
          query: '帮我安排英语六级听力复习',
          now: now,
        );
        sw.stop();
        // 打印真实实测数据便于验收记录
        // ignore: avoid_print
        print(
          '[PERF] recall($count items): ${sw.elapsedMilliseconds} ms (returned ${res.all.length}, ~${res.estimatedTokens} tokens)',
        );
        expect(res.all, isNotEmpty);
        expect(sw.elapsedMilliseconds, lessThan(2000));
      }

      // 2. 加密存储读写耗时（200 条记忆）
      final dir = await Directory.systemTemp.createTemp('guga-perf-mem-');
      addTearDown(() => dir.delete(recursive: true));
      final memStore = MemoryStore(root: dir, keyProvider: () async => _perfKey);
      final seed = [
        for (var i = 0; i < 200; i++)
          MemoryItem.create(
            category: MemoryCategory.preference,
            text: '性能测试记忆条目 #$i：偏好下午高效刷题',
            source: MemorySource.manual,
            now: now,
          ),
      ];
      final swWrite = Stopwatch()..start();
      await memStore.commitImported(seed);
      swWrite.stop();
      final swRead = Stopwatch()..start();
      final loaded = await memStore.load();
      swRead.stop();
      // ignore: avoid_print
      print(
        '[PERF] MemoryStore encrypt+write(200): ${swWrite.elapsedMilliseconds} ms; decrypt+read(200): ${swRead.elapsedMilliseconds} ms',
      );
      expect(loaded.length, 200);

      // 3. Argon2id 在独立 Isolate 中运行，主线程事件循环心跳不阻塞
      var heartbeats = 0;
      final hbTimer = Timer.periodic(
        const Duration(milliseconds: 10),
        (_) => heartbeats++,
      );
      final swKdf = Stopwatch()..start();
      final archive = await exportMemoryArchive(
        items: seed.take(20).toList(),
        passphrase: 'Bench-Passphrase-2026!',
        kdfParams: const MemoryKdfParams(
          memoryKiB: MemoryKdfParams.minMemoryKiB,
          iterations: MemoryKdfParams.minIterations,
          parallelism: 1,
        ),
      );
      swKdf.stop();
      hbTimer.cancel();
      // ignore: avoid_print
      print(
        '[PERF] Argon2id+AES-GCM export in Isolate: ${swKdf.elapsedMilliseconds} ms (main-isolate heartbeats=$heartbeats)',
      );
      expect(archive, isNotEmpty);

      // 4. 生成式 UI 解析 + 200 次连续滑块状态更新耗时（目标远低于 16.6ms/帧）
      final swParse = Stopwatch()..start();
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleStudyPlanner));
      swParse.stop();
      final swSlide = Stopwatch()..start();
      for (var i = 0; i < 200; i++) {
        ctrl.set('hours', 0.5 + (i % 16) * 0.5);
      }
      swSlide.stop();
      // ignore: avoid_print
      print(
        '[PERF] GugaUI parse+init: ${swParse.elapsedMicroseconds} us; 200 slider updates: ${swSlide.elapsedMilliseconds} ms (${(swSlide.elapsedMicroseconds / 200).toStringAsFixed(1)} us/update)',
      );
      expect(swSlide.elapsedMilliseconds, lessThan(500));
    });
  });
}
