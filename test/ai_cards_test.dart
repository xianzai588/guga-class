import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/components/card_model.dart';
import 'package:guga_schedule/features/ai/components/card_state.dart';
import 'package:guga_schedule/features/ai/components/cards.dart';
import 'package:guga_schedule/features/ai/components/renderer.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _InMemoryCardState extends CardStateStore {
  final Map<String, bool> _mem = {};
  @override
  bool isChecked(String cardKey, String itemId) =>
      _mem['$cardKey::$itemId'] == true;
  @override
  Future<void> setChecked(String cardKey, String itemId, bool value) async {
    if (value) {
      _mem['$cardKey::$itemId'] = true;
    } else {
      _mem.remove('$cardKey::$itemId');
    }
    notifyListeners();
  }
}

LocalTerm _sampleTerm() {
  final t = LocalTerm.create('卡片测试')..start = DateTime(2026, 12, 14);
  parseAiReply(
    '{"courses":[{"name":"高等数学","date":"2026-12-14","start_section":1,"end_section":2,"location":"一教101"},{"name":"大学英语","date":"2026-12-14","start_section":5,"end_section":6,"location":"外语楼202"}]}',
    t,
  ).forEach((c) => c.applyTo(t));
  t.saveExam(
    LocalExam(
      id: 'ex-math',
      name: '高等数学',
      date: '2026-12-18',
      start: '09:00',
      end: '11:00',
      location: '一教305',
    ),
  );
  return t;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 14, 10, 0);

  test('6 种原生卡片正常解析且时间、倒计时、冲突和课时均由本地重新计算', () {
    final term = _sampleTerm();

    // 1. free_time：忽略模型可能给的假时段，用本地 08:00-22:00 重算
    final free = parseGugaCard(
      jsonEncode({
        'type': 'free_time',
        'data': {
          'title': '周一空闲',
          'from': '2026-12-14',
          'to': '2026-12-14',
          'min_minutes': 60,
          'slots': ['00:00-23:59'],
        },
      }),
      term,
      now: now,
    );
    expect(free, isA<FreeTimeCardSpec>());
    final freeSpec = free as FreeTimeCardSpec;
    expect(freeSpec.slots, isNotEmpty);
    expect(freeSpec.slots.every((s) => s.minutes >= 60), isTrue);
    expect(freeSpec.slots.any((s) => s.start == '00:00'), isFalse);

    // 2. exam_countdown：从真实 term.exams 重算倒计时
    final exams = parseGugaCard(
      jsonEncode({
        'type': 'exam_countdown',
        'data': {'title': '考试倒计时', 'from': '2026-12-14'},
      }),
      term,
      now: now,
    );
    expect(exams, isA<ExamCountdownCardSpec>());
    final examSpec = exams as ExamCountdownCardSpec;
    expect(examSpec.exams.single.exam.id, 'ex-math');
    expect(examSpec.exams.single.daysLeft, 4);

    // 3. schedule：从真实课表生成当日时间轴
    final sched = parseGugaCard(
      jsonEncode({
        'type': 'schedule',
        'data': {'title': '周一课表', 'date': '2026-12-14'},
      }),
      term,
      now: now,
    );
    expect(sched, isA<ScheduleCardSpec>());
    final schedSpec = sched as ScheduleCardSpec;
    expect(schedSpec.entries.map((e) => e.title), ['高等数学', '大学英语']);

    // 4. study_plan：本地重算时长并检出与 1-2 节高等数学的冲突
    final plan = parseGugaCard(
      jsonEncode({
        'type': 'study_plan',
        'data': {
          'id': 'plan-1',
          'title': '冲刺复习',
          'items': [
            {
              'id': 'a',
              'date': '2026-12-14',
              'start': '08:30',
              'end': '09:30',
              'subject': '线代',
              'task': '刷真题',
            },
            {
              'id': 'b',
              'date': '2026-12-14',
              'start': '19:00',
              'end': '21:00',
              'subject': '英语',
              'task': '背作文',
            },
          ],
        },
      }),
      term,
      now: now,
    );
    expect(plan, isA<StudyPlanCardSpec>());
    final planSpec = plan as StudyPlanCardSpec;
    expect(planSpec.items[0].minutes, 60);
    expect(planSpec.items[0].conflicts, isNotEmpty);
    expect(planSpec.items[1].minutes, 120);
    expect(planSpec.items[1].conflicts, isEmpty);

    // 5. checklist：支持对象和纯字符串项
    final check = parseGugaCard(
      jsonEncode({
        'type': 'checklist',
        'data': {
          'id': 'ck-1',
          'title': '考前准备',
          'items': [
            {'id': '1', 'text': '带准考证', 'note': '提前打印'},
            '带 2B 铅笔',
          ],
        },
      }),
      term,
      now: now,
    );
    expect(check, isA<ChecklistCardSpec>());
    expect((check as ChecklistCardSpec).items.length, 2);

    // 6. chart：bar 与 donut 均以本地课时为准
    for (final style in ['bar', 'donut']) {
      final chart = parseGugaCard(
        jsonEncode({
          'type': 'chart',
          'data': {'title': '课时统计', 'style': style},
        }),
        term,
        now: now,
      );
      expect(chart, isA<ChartCardSpec>());
      final chartSpec = chart as ChartCardSpec;
      expect(chartSpec.donut, style == 'donut');
      expect(chartSpec.items.fold<int>(0, (s, e) => s + e.value), 4);
    }
  });

  test('缺字段、未知类型、坏 JSON 均返回 null 以便退回 Markdown', () {
    final term = _sampleTerm();
    final invalidCases = [
      '{坏 json',
      '[]',
      '{"type":"unknown","data":{}}',
      '{"type":"schedule"}',
      '{"type":"schedule","data":{"date":"2026-99-99"}}',
      '{"type":"free_time","data":{"from":"2026-12-20","to":"2026-12-14"}}',
      '{"type":"study_plan","data":{"items":[]}}',
      '{"type":"study_plan","data":{"items":[{"subject":"","task":""}]}}',
      '{"type":"checklist","data":{"items":[]}}',
      '{"type":"chart","data":{"style":"radar"}}',
    ];
    for (final raw in invalidCases) {
      expect(parseGugaCard(raw, term, now: now), isNull, reason: raw);
    }
  });

  test('勾选状态落盘持久化并在重新加载后保持', () async {
    final dir = await Directory.systemTemp.createTemp('guga-card-state-');
    addTearDown(() => dir.delete(recursive: true));

    final s1 = CardStateStore(root: dir);
    await s1.load();
    expect(s1.isChecked('checklist:ck-1', '1'), isFalse);
    await s1.toggle('checklist:ck-1', '1');
    expect(s1.isChecked('checklist:ck-1', '1'), isTrue);

    final s2 = CardStateStore(root: dir);
    await s2.load();
    expect(s2.isChecked('checklist:ck-1', '1'), isTrue);
    expect(s2.isChecked('checklist:ck-1', '2'), isFalse);
  });

  testWidgets('Answer 渲染合法卡片、交互回调生效，坏 JSON 退回原样代码块不崩溃', (tester) async {
    final term = _sampleTerm();
    final state = _InMemoryCardState();
    String? openedScheduleDate;
    LocalExam? openedExam;
    FreeSlotEntry? plannedSlot;
    var savedPlan = false;
    var replanned = false;

    const reply = '''以下是今日概览与计划：
```guga-card
{"type":"schedule","data":{"title":"周一课表","date":"2026-12-14"}}
```
```guga-card
{"type":"exam_countdown","data":{"title":"考试倒计时","from":"2026-12-14"}}
```
```guga-card
{"type":"free_time","data":{"title":"空闲时段","from":"2026-12-14","to":"2026-12-14","min_minutes":60}}
```
```guga-card
{"type":"study_plan","data":{"id":"sp1","title":"冲刺复习","items":[{"id":"1","date":"2026-12-14","start":"19:00","end":"21:00","subject":"高数","task":"做真题"}]}}
```
```guga-card
{"type":"checklist","data":{"id":"cl1","title":"考前清单","items":[{"id":"1","text":"带学生证"}]}}
```
```guga-card
{"type":"chart","data":{"title":"课时环形图","style":"donut"}}
```
```guga-card
{"type":"broken_json"
```''';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Answer(
              reply,
              cardBuilder: (body, fallback) => GugaCardRenderer(
                raw: body,
                term: term,
                state: state,
                actions: GugaCardActions(
                  onOpenSchedule: (d) => openedScheduleDate = d,
                  onOpenExam: (e) => openedExam = e,
                  onPlanFreeSlot: (s) => plannedSlot = s,
                  onSaveStudyPlan: (_) => savedPlan = true,
                  onReplanStudyPlan: (_) => replanned = true,
                ),
                fallback: fallback,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 验证 6 类卡片与坏 JSON 回退块全部渲染
    expect(find.text('周一课表'), findsOneWidget);
    expect(find.text('考试倒计时'), findsOneWidget);
    expect(find.text('空闲时段'), findsOneWidget);
    expect(find.text('冲刺复习'), findsOneWidget);
    expect(find.text('考前清单'), findsOneWidget);
    expect(find.text('课时环形图'), findsOneWidget);
    expect(find.text('guga-card'), findsOneWidget);

    // 交互验证
    await tester.ensureVisible(find.text('跳到课表'));
    await tester.tap(find.text('跳到课表'));
    expect(openedScheduleDate, '2026-12-14');

    await tester.ensureVisible(find.textContaining('一教305'));
    await tester.tap(find.textContaining('一教305'));
    expect(openedExam?.id, 'ex-math');

    await tester.ensureVisible(find.text('+ 复习计划').first);
    await tester.tap(find.text('+ 复习计划').first);
    expect(plannedSlot, isNotNull);

    await tester.ensureVisible(find.text('保存计划'));
    await tester.tap(find.text('保存计划'));
    await tester.pumpAndSettle();
    expect(savedPlan, isTrue);
    expect(find.text('已保存'), findsOneWidget);

    await tester.ensureVisible(find.text('重新安排'));
    await tester.tap(find.text('重新安排'));
    expect(replanned, isTrue);

    await tester.ensureVisible(find.text('带学生证'));
    await tester.tap(find.text('带学生证'));
    await tester.pumpAndSettle();
    expect(state.isChecked('checklist:cl1', '1'), isTrue);
    expect(find.text('1/1'), findsOneWidget);
  });
}
