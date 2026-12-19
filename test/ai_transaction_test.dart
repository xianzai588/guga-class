import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_model.dart';
import 'package:guga_schedule/features/ai/plans/study_plan_store.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  Future<List<int>> key() async => List.generate(32, (i) => i);
  setUp(
    () async => root = await Directory.systemTemp.createTemp('guga-commit-'),
  );
  tearDown(() => root.delete(recursive: true));

  test('连续修改偏好按调用时顺序落盘，修改原始权限数组不会改变已经排队的内容', () async {
    final chat = ChatStorage(root: root, keyProvider: key);
    final policy = ['readMemory'];
    final version = {'disabled_capabilities': policy, 'memory_enabled': false};
    final first = chat.savePrefs(version);
    policy.clear();
    await first;
    expect((await chat.prefs())['disabled_capabilities'], ['readMemory']);
    await Future.wait([
      for (var i = 0; i < 12; i++)
        chat.savePrefs({
          'periodic_review_turns': i,
          'memory_enabled': i.isEven,
        }),
    ]);
    expect(await ChatStorage(root: root, keyProvider: key).prefs(), {
      'periodic_review_turns': 11,
      'memory_enabled': false,
    });
    expect(
      await root.list().where((f) => f.path.endsWith('.tmp')).isEmpty,
      isTrue,
    );
  });

  test('长对话加密中立刻修改内存对象，冷启动仍完整读到之前的问答、边界与角色状态', () async {
    final chat = ChatStorage(root: root, keyProvider: key);
    final scene = ChatSession('field')
      ..messages = [
        for (int i = 0; i < 1150; i++) ...[
          {
            'role': 'user',
            'content': '第 $i 号记录 🐚${'沿途留影' * 24}',
            'scene': 'story',
          },
          {
            'role': 'assistant',
            'content': '已记入第 $i 页${'书签' * 24}',
            'story': true,
          },
        ],
      ];
    scene.compact(2, '旅行开始', story: true);
    final last = Map.of(scene.messages.last);
    final first = chat.save(scene);
    scene.messages.last['content'] = '后来改动';
    scene.reset();
    await first;
    final restarted = (await ChatStorage(
      root: root,
      keyProvider: key,
    ).list('field')).single;
    expect(restarted.messages.length, 2300);
    expect(restarted.messages.last, last);
    expect(restarted.accessFrom, 0);
    expect(restarted.compactedTo, 2);
    expect(restarted.summary, '旅行开始');
    expect(restarted.storySummary, isTrue);
    expect(restarted.messages.first['scene'], 'story');
    final f = (await root.list().single) as File;
    final raw = await f.readAsString();
    expect(raw, contains('"enc":"aes-256-gcm"'));
    expect(raw, isNot(contains('沿途留影')));
    final wrong = ChatStorage(
      root: root,
      keyProvider: () async => List.filled(32, 0),
    );
    expect(await wrong.list('field'), isEmpty);
    expect(await f.readAsString(), raw);
  });

  test('排队保存使用调用当时的深快照，不能夹带下一轮暂存消息', () async {
    final chat = ChatStorage(root: root, keyProvider: key);
    final entry = <String, dynamic>{
      'role': 'assistant',
      'content': '已回答',
      'tools': ['查询课程'],
    };
    final s = ChatSession('w')..messages.add(entry);
    final pending = chat.save(s);
    s.title = '后来改过';
    entry['tools'].add('未执行');
    s.messages.add({'role': 'user', 'content': '未完成'});
    await pending;
    final restored = (await ChatStorage(
      root: root,
      keyProvider: key,
    ).list('w')).single;
    expect(restored.messages, hasLength(1));
    expect(restored.messages.single['tools'], ['查询课程']);
    expect(restored.title, isEmpty);
  });

  test('取消写入不触碰主文件、恢复快照或暂存文件', () async {
    final store = MemoryStore(root: root, keyProvider: key);
    for (final text in ['学习时先看概念', '做题喜欢分次复习']) {
      await store.upsert(
        MemoryDraft(
          category: MemoryCategory.preference,
          source: MemorySource.manual,
          text: text,
        ),
      );
    }
    Future<Map<String, List<int>>> snapshot() async => {
      await for (final f in root.list())
        if (f is File) f.path: await f.readAsBytes(),
    };
    final before = await snapshot();
    expect(before, hasLength(2));
    await expectLater(
      store.upsertWithOptions(
        const MemoryDraft(
          category: MemoryCategory.preference,
          source: MemorySource.manual,
          text: '喜欢多看例子',
        ),
        canCommit: () => false,
      ),
      throwsStateError,
    );
    expect(await snapshot(), before);

    // 在主文件和备份已经暂存之后撤销授权。
    final ids = (await store.load()).map((m) => m.id).toList();
    await expectLater(
      store.recordUsage(
        ids,
        canCommit: () => !root.listSync().any((f) => f.path.endsWith('.tmp')),
      ),
      throwsStateError,
    );
    expect(await snapshot(), before);
  });

  test('重新打开计划仓库直接保存时仍需复核持久化的来源，不能覆盖旧记录', () async {
    StudyPlan draft(String origin) => StudyPlan.create(
      workspaceId: 'w',
      origin: origin,
      title: '复习',
      startDate: '2030-01-07',
      endDate: '2030-01-07',
      tasks: [
        StudyTask.create(
          subject: '学科',
          title: '练习',
          date: '2030-01-07',
          start: '10:00',
          end: '10:25',
        ),
      ],
    );
    final store = StudyPlanStore(root: root);
    final original = draft('origin');
    await store.savePlan(original);
    store.dispose();
    final reopened = StudyPlanStore(root: root);
    addTearDown(reopened.dispose);
    final file = await reopened.file();
    final before = await file.readAsBytes();
    await expectLater(
      reopened.savePlan(draft('origin'), canCommit: () => true),
      throwsA(isA<PlanAlreadySaved>()),
    );
    expect(await file.readAsBytes(), before);
    await reopened.savePlan(draft('another'), canCommit: () => true);
    expect(reopened.plansFor('w'), hasLength(2));
    expect(reopened.byId(original.id)?.toJson(), original.toJson());

    final other = StudyPlanStore(root: root);
    addTearDown(other.dispose);
    await other.load();
    final results = await Future.wait([
      for (final db in [reopened, other])
        db
            .savePlan(draft('concurrent'), canCommit: () => true)
            .then<bool>((_) => true)
            .onError<PlanAlreadySaved>((_, _) => false),
    ]);
    expect(results.where((saved) => saved), hasLength(1));
    await other.load(force: true);
    expect(other.plansFor('w'), hasLength(3));
  });

  test('无法读取旧计划时不能用新计划覆盖，保留恢复机会', () async {
    final store = StudyPlanStore(root: root);
    addTearDown(store.dispose);
    final file = await store.file();
    await file.writeAsString('{"plans":[');
    await store.load();
    final attempted = store.savePlan(
      StudyPlan.create(
        workspaceId: 'w',
        title: '新计划',
        startDate: '2030-01-01',
        endDate: '2030-01-01',
        tasks: [StudyTask.create(subject: '学习', title: '整理')],
      ),
    );
    await expectLater(attempted, throwsA(isA<FormatException>()));
    expect(await file.readAsString(), '{"plans":[');
  });

  test('时间字段解析失败、日期不存在或实际时长与声明不符都不能作为无冲突时段', () {
    final term = LocalTerm.create('测试');
    for (final (date, start, end, duration) in [
      ('2031-02-29', '12:00', '12:30', 30),
      ('2032-02-29', '25:00', '26:00', 60),
      ('2032-02-29', '12:01', '12:00', 60),
      ('2032-02-29', '12:01', '12:02', 5),
      ('2032-02-29', '07:00', '21:00', 720),
      ('2032-02-29', '17:50', '18:00', 30),
    ]) {
      final task = StudyTask.create(
        subject: '科目',
        title: '练习',
        date: date,
        start: start,
        end: end,
        plannedMinutes: duration,
      );
      final plan = StudyPlan.create(
        workspaceId: term.id,
        title: '计划',
        startDate: date,
        endDate: date,
        tasks: [task],
      );
      expect(
        detectStudyPlanConflicts(plan, term),
        isNotEmpty,
        reason: '$date $start–$end $duration',
      );
    }
  });
}
