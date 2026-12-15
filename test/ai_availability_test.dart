import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/components/card_model.dart';
import 'package:guga_schedule/features/ai/components/availability_binding.dart';
import 'package:guga_schedule/features/ai/components/card_state.dart';
import 'package:guga_schedule/features/ai/components/cards.dart';
import 'package:guga_schedule/features/ai/components/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/notice_review.dart';
import 'package:guga_schedule/features/ai/tools.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

Widget _card(
  LocalTerm term,
  CardStateStore state, {
  Map<String, dynamic> options = const {},
  GugaCardActions actions = const GugaCardActions(),
  String session = 's',
  double width = 354,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: Scaffold(
    body: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: SingleChildScrollView(
        child: Center(
          child: SizedBox(
            width: width,
            child: GugaCardRenderer(
              raw: jsonEncode({
                'type': 'free_time',
                'data': {
                  'from': '2027-05-03',
                  'to': '2027-05-09',
                  'min_minutes': 120,
                  ...options,
                },
              }),
              term: term,
              state: state,
              workspaceId: term.id,
              sessionId: session,
              messageId: 'one',
              actions: actions,
              fallback: (_) => const Text('解析失败'),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  test('新旧协议只接受本轮真实范围和有限组合，纯文本、未查询及权限关闭均不出卡', () {
    final session = SessionAvailability();
    var permitted = true;
    InlineUiReply answer(String request, {bool automatic = true}) =>
        InlineUiReply(
          basic: false,
          allowFigures: !GugaUiPromptBuilder.declined(request),
          explaining: false,
          question: request,
          availability: AvailabilityBinding(
            session,
            request,
            automatic: automatic,
            allowed: () => permitted,
          ),
        );
    const suggested =
        '正文\n```guga-ui\n{"kind":"availability","source":"find_free_time","period":"morning","min_minutes":60,"view":"timeline","sections":["chart","send","filters"],"slots":["虚假"],"url":"外部","save":true}\n```';
    const old =
        '正文\n```guga-card\n{"type":"free_time","data":{"from":"2099-01-01","to":"2099-01-31","title":"假标题","id":"假ID"}}\n```';
    final reply = answer('下午找一个半小时的空档');
    expect(reply.present(suggested, streaming: false), '正文');
    expect(reply.present(old, streaming: false), '正文');
    session.observe('{"error":"失败"}');
    expect(reply.present(suggested, streaming: false), '正文');
    session.observe('{"2027-06-16":[],"2027-06-17":["15:15–17:45"]}');
    final result = reply.present('$suggested\n$old', streaming: false);
    expect(RegExp('```guga-card').allMatches(result), hasLength(1));
    expect(result, contains('"from":"2027-06-16"'));
    expect(result, contains('"to":"2027-06-17"'));
    expect(result, contains('"min_minutes":90'));
    expect(result, contains('"period":"afternoon"'));
    expect(result, contains('"view":"timeline"'));
    expect(result, contains('"sections":["summary","chart","filters"]'));
    for (final rejected in ['虚假', '2099', '假标题', '假ID', '外部', 'send', 'save']) {
      expect(result, isNot(contains(rejected)));
    }
    expect(answer('查空档，只要文字').present(suggested, streaming: false), '正文');
    expect(answer('只要代码').present(old, streaming: false), '正文');
    expect(
      answer('没有图', automatic: false).present('正文', streaming: false),
      '正文',
    );
    expect(reply.present('正文', streaming: true), '正文');
    expect(reply.present('正文', streaming: false), contains('"min_minutes":90'));
    expect(reply.present(old, streaming: false), isNot(contains('2099')));
    expect(
      answer('找1小时30分钟的空档').present('正文', streaming: false),
      contains('"min_minutes":90'),
    );
    expect(answer('连续十五小时的空档').present('正文', streaming: false), '正文');
    final long = const FreeSlotEntry(
      date: '2027-07-16',
      start: '08:00',
      end: '22:00',
      minutes: 840,
    ).draft(840).items.single;
    expect(long.minutes, 720);
    expect(long.end, '20:00');
    permitted = false;
    expect(reply.present(suggested, streaming: false), '正文');
    expect(
      parseGugaCard(
        old.split('\n')[2],
        LocalTerm.create('课表'),
        allowFreeTime: false,
      ),
      isNull,
    );
  });

  test('起止时间与课表工具一致，对照独立的分钟占用表验证重叠与时段边界', () {
    final rng = Random(52081);
    final from = DateTime.utc(2027, 5, 3);
    for (var attempt = 0; attempt < 48; attempt++) {
      final term = LocalTerm.create('课表');
      final taken = List.filled(24 * 60, false);
      for (var i = 0; i < attempt % 9; i++) {
        final begin = rng.nextInt(1400);
        final end = min(begin + rng.nextInt(360) + 1, 1439);
        taken.fillRange(begin, end, true);
        term.saveExam(
          LocalExam(
            id: 'e$i',
            name: '考试',
            date: '2027-05-03',
            start: slotClock(begin),
            end: slotClock(end),
            location: '',
          ),
        );
      }
      final gaps = freeTimeByDay(events(term), from, from).values.single;
      expect(
        [
          for (final s in gaps)
            for (var i = s.start; i < s.end; i++) i,
        ],
        [
          for (var i = 480; i < 1320; i++)
            if (!taken[i]) i,
        ],
      );
      final card =
          parseGugaCard(
                '{"type":"free_time","data":{"from":"2027-05-03","to":"2027-05-03"}}',
                term,
              )
              as FreeTimeCardSpec;
      final result = jsonDecode(
        queryTerm(term, 'find_free_time', {'from': card.from, 'to': card.to}),
      );
      expect(result[card.from], [
        for (final s in card.matching(1, FreePeriod.all)) '${s.start}–${s.end}',
      ]);
      for (final period in FreePeriod.values) {
        final minutes = rng.nextInt(200) + 15;
        final expected = <int>[];
        for (var j = period.start; j < period.end;) {
          if (taken[j]) {
            j++;
            continue;
          }
          final start = j;
          while (j < period.end && !taken[j]) {
            j++;
          }
          if (j - start >= minutes) {
            expected.addAll(List.generate(j - start, (i) => start + i));
          }
        }
        expect([
          for (final s in card.matching(minutes, period))
            for (var i = 0; i < s.minutes; i++) s.startMinute + i,
        ], expected);
      }
    }
  });

  test('独立题名和指代追问分开处理，简答、纯代码不强求长推导', () {
    expect(GugaUiPromptBuilder.startsTopic('斐波那契'), isTrue);
    expect(GugaUiPromptBuilder.lessonGuidance('动态规划，简单点'), isEmpty);
    for (final task in ['快速排序', '讲解傅里叶变换', '什么是协程？', '动态规划？']) {
      expect(GugaUiPromptBuilder.startsTopic(task), isTrue, reason: task);
    }
    for (final task in [
      '讲解一下',
      '解释一下刚才的题',
      '二分查找这一步',
      '那如果换成负数',
      '讲讲第二种方法',
      '怎么来的？',
    ]) {
      expect(GugaUiPromptBuilder.startsTopic(task), isFalse, reason: task);
    }
    expect(GugaUiPromptBuilder.lessonGuidance('一句话解释递归'), isEmpty);
    expect(GugaUiPromptBuilder.lessonGuidance('只要代码，演示归并排序'), isEmpty);
    expect(GugaUiPromptBuilder.lessonGuidance('背包问题'), contains('逐步推演'));
  });

  testWidgets('重叠考试切开空档，调整门槛恢复短时段，跨会话隔离，实时刷新课表', (tester) async {
    final state = CardStateStore.ephemeral();
    addTearDown(state.dispose);
    final term = LocalTerm.create('课表');
    void busy(String id, String begin, String end) => term.saveExam(
      LocalExam(
        id: id,
        name: id,
        date: '2027-05-03',
        start: begin,
        end: end,
        location: '',
      ),
    );
    busy('a', '09:00', '14:00');
    busy('b', '11:00', '17:00');
    busy('c', '18:00', '22:30');
    Widget build(String session) => _card(
      term,
      state,
      session: session,
      width: 286,
      scale: 1.65,
      brightness: Brightness.dark,
    );
    await tester.pumpWidget(build('a'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('availability-timeline')), findsOneWidget);
    expect(find.text('84 小时'), findsOneWidget);
    final slider = find.byKey(const ValueKey('availability-minutes'));
    tester.widget<Slider>(slider).onChanged!(60);
    await tester.pumpAndSettle();
    expect(find.text('86 小时'), findsOneWidget);
    final mon = find.byKey(const ValueKey('availability-day-2027-05-03'));
    await tester.ensureVisible(mon);
    await tester.tap(mon);
    await tester.pumpAndSettle();
    expect(find.text('08:00–09:00'), findsOneWidget);
    expect(find.text('17:00–18:00'), findsOneWidget);
    await tester.pumpWidget(build('b'));
    await tester.pumpAndSettle();
    expect(find.text('84 小时'), findsOneWidget);
    busy('d', '07:50', '09:05');
    await tester.pumpWidget(build('a'));
    await tester.pumpAndSettle();
    expect(find.text('85 小时'), findsOneWidget);
    expect(find.text('08:00–09:00'), findsNothing);
    expect(find.text('17:00–18:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('仅有两段时用简表，没有匹配可放宽条件，预览按选中的起点和时长生成', (tester) async {
    final state = CardStateStore.ephemeral();
    addTearDown(state.dispose);
    final term = LocalTerm.create('两天课表');
    StudyPlanCardSpec? preview;
    await tester.pumpWidget(
      _card(
        term,
        state,
        options: {'to': '2027-05-04', 'min_minutes': 300},
        actions: GugaCardActions(
          onSaveStudyPlan: (spec) {
            preview = spec;
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('availability-hours')), findsNothing);
    expect(find.text('08:00–22:00'), findsNWidgets(2));
    await tester.tap(find.text('晚上'));
    await tester.pumpAndSettle();
    expect(find.text('安排复习计划'), findsNothing);
    await tester.tap(find.textContaining('查看全部时段'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00–22:00').last);
    await tester.tap(find.text('安排复习计划'));
    await tester.pumpAndSettle();
    expect(preview?.items.single.date, '2027-05-04');
    expect(preview?.items.single.start, '08:00');
    expect(preview?.items.single.end, '08:15');
    expect(tester.takeException(), isNull);
  });

  testWidgets('一周相同空档只展示一次，切换时段即时复算总时长和选中的计划日期', (tester) async {
    final state = CardStateStore.ephemeral();
    addTearDown(state.dispose);
    final term = LocalTerm.create('空白课表');
    FreeSlotEntry? selection;
    await tester.pumpWidget(
      _card(
        term,
        state,
        actions: GugaCardActions(onPlanFreeSlot: (slot) => selection = slot),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('98 小时'), findsOneWidget);
    expect(find.text('7 天'), findsOneWidget);
    expect(find.byKey(const ValueKey('availability-hours')), findsOneWidget);
    expect(find.text('+ 复习计划'), findsOneWidget);
    await tester.tap(find.text('下午'));
    await tester.pumpAndSettle();
    expect(find.text('42 小时'), findsOneWidget);
    expect(find.textContaining('12:00–18:00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('availability-day-2027-05-07')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 复习计划'));
    expect(selection?.date, '2027-05-07');
    expect(selection?.start, '12:00');
    expect(selection?.end, '18:00');
    expect(tester.takeException(), isNull);
  });
}
