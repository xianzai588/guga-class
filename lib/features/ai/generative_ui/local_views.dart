import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:timetable/timetable.dart';

import '../../../ai_import.dart';
import '../../../ios.dart';
import '../../workspaces/transfer.dart';
import '../../workspaces/workspace.dart';
import '../security/capabilities.dart';
import 'protocol.dart';
import 'registry.dart';
import 'renderer.dart' show gugaSeriesColor, gugaTextColor;
import 'teaching.dart';

/// 本机数据组件：timeline（考试时间线）、week_grid（周课表 + 调课预览）。
/// 日期、时间、节次全部由本机课表计算，模型只给范围，不给任何日期时间事实。
/// 视觉参数对应 output/design/guga-ui-components.html v1 设计稿。

const _tabular = [FontFeature.tabularFigures()];

DateTime _utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);

DateTime? _parseDay(String? s) {
  if (s == null) return null;
  final d = DateTime.tryParse(s);
  if (d == null || calendarDate(d) != s) return null;
  return DateTime.utc(d.year, d.month, d.day);
}

// ───────────────────────── 考试时间线：数据 ─────────────────────────

class GugaExamEntry {
  const GugaExamEntry({
    required this.exam,
    required this.daysLeft,
    required this.ongoing,
    required this.clashes,
    required this.overlaps,
    this.gapDays,
  });

  final LocalExam exam;
  String get locationLabel =>
      exam.location.trim().isEmpty ? '地点未录入' : exam.location.trim();
  final int daysLeft;
  final bool ongoing;

  /// 与之时间重叠的其他考试名称。
  final List<String> clashes;
  final List<GugaExamOverlap> overlaps;

  /// 距下一场考试之间完整空出的天数；没有下一场或相邻日期时为 null。
  final int? gapDays;
}

class GugaExamOverlap {
  const GugaExamOverlap({
    required this.start,
    required this.end,
    required this.withName,
  });
  final String start, end, withName;
}

class GugaDensityDay {
  const GugaDensityDay(this.date, this.count);
  final DateTime date;
  final int count;
}

class GugaTimelineModel {
  const GugaTimelineModel({
    required this.today,
    required this.from,
    required this.to,
    required this.entries,
    required this.days,
  });

  final DateTime today, from, to;
  final List<GugaExamEntry> entries;
  final List<GugaDensityDay> days;
}

GugaTimelineModel buildExamTimeline(
  LocalTerm term, {
  DateTime? today,
  String? from,
  String? to,
  Set<String>? ids,
  DateTime? now,
}) {
  final base = _utc(today ?? schoolToday());
  var start = _parseDay(from) ?? base;
  var end = _parseDay(to) ?? start.add(const Duration(days: 30));
  if (end.isBefore(start)) end = start;
  if (end.difference(start).inDays > 62) {
    end = start.add(const Duration(days: 62));
  }
  final startKey = calendarDate(start), endKey = calendarDate(end);
  final list = [
    for (final e in term.exams)
      if (e.date.compareTo(startKey) >= 0 &&
          e.date.compareTo(endKey) <= 0 &&
          (ids == null || ids.isEmpty || ids.contains(e.id)))
        e,
  ]..sort((a, b) => '${a.date}${a.start}'.compareTo('${b.date}${b.start}'));

  bool overlap(LocalExam a, LocalExam b) =>
      a.date == b.date &&
      a.startMinute < b.endMinute &&
      b.startMinute < a.endMinute;

  final clock = now ?? DateTime.now();
  final entries = <GugaExamEntry>[];
  for (final (i, e) in list.indexed) {
    final clashes = <String>[];
    final grouped = <(String, String), Set<String>>{};
    for (final other in list) {
      if (identical(other, e) || !overlap(e, other)) continue;
      clashes.add(other.name);
      final start = e.startMinute >= other.startMinute ? e.start : other.start;
      final end = e.endMinute <= other.endMinute ? e.end : other.end;
      (grouped[(start, end)] ??= <String>{}).add(other.name);
    }
    final overlaps = [
      for (final pair in grouped.entries)
        GugaExamOverlap(
          start: pair.key.$1,
          end: pair.key.$2,
          withName: pair.value.join('、'),
        ),
    ];
    int? gap;
    if (i + 1 < list.length) {
      final a = e.parsedDate, b = list[i + 1].parsedDate;
      if (a != null && b != null) {
        final d = b.difference(a).inDays - 1;
        if (d >= 1) gap = d;
      }
    }
    entries.add(
      GugaExamEntry(
        exam: e,
        daysLeft: e.daysUntil(base),
        ongoing: e.isOngoing(clock),
        clashes: clashes,
        overlaps: overlaps,
        gapDays: gap,
      ),
    );
  }

  final days = <GugaDensityDay>[];
  for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
    final key = calendarDate(d);
    final same = [
      for (final x in entries)
        if (x.exam.date == key) x,
    ];
    days.add(GugaDensityDay(d, same.length));
  }
  return GugaTimelineModel(
    today: base,
    from: start,
    to: end,
    entries: entries,
    days: days,
  );
}

// ───────────────────────── 考试时间线：界面 ─────────────────────────

Widget buildGugaTimeline(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  if (!render.capabilities.allows(AiCapability.readExams)) {
    return const _LocalNotice('未授权读取考试');
  }
  final term = render.term;
  if (term == null) return const _LocalNotice('需要本机课表才能显示考试时间线');
  final p = node.props;
  final model = buildExamTimeline(
    term,
    from: p['from'] as String?,
    to: p['to'] as String?,
    ids: {for (final id in (p['examIds'] as List?) ?? const []) '$id'},
  );
  return _TimelineView(model: model, render: render);
}

class _LocalNotice extends StatelessWidget {
  const _LocalNotice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ios.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(text, style: TextStyle(fontSize: 13.5, color: ios.secondary)),
    );
  }
}

class _TimelineView extends StatelessWidget {
  const _TimelineView({required this.model, required this.render});
  final GugaTimelineModel model;
  final GugaRenderContext render;

  String _chip(GugaExamEntry e) {
    if (e.ongoing) return '进行中';
    if (e.daysLeft < 0) return '已结束';
    if (e.daysLeft == 0) return '今天';
    if (e.daysLeft == 1) return '明天';
    return '${e.daysLeft} 天后';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ios = IosColors.of(context);
    if (model.entries.isEmpty) {
      return const _LocalNotice('这段时间没有考试安排');
    }
    final green = gugaTextColor('green', dark: dark);
    final examColor = {
      for (final (i, entry) in model.entries.indexed)
        entry.exam.date: i.isEven ? 'blue' : 'purple',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _DensityStrip(model: model, colorOf: (d) => examColor[calendarDate(d)]),
        const SizedBox(height: 14),
        for (final (i, e) in model.entries.indexed) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.only(
                left: 64,
                top: model.entries[i - 1].gapDays == null ? 8 : 6,
                bottom: model.entries[i - 1].gapDays == null ? 0 : 6,
              ),
              child: model.entries[i - 1].gapDays == null
                  ? const SizedBox.shrink()
                  : Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 12, color: ios.secondary),
                        children: [
                          const TextSpan(text: '间隔 '),
                          TextSpan(
                            text: '${model.entries[i - 1].gapDays}',
                            style: TextStyle(
                              color: green,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: model.entries[i - 1].gapDays! >= 2
                                ? ' 天 · 可安排整块复习'
                                : ' 天',
                          ),
                        ],
                      ),
                    ),
            ),
          _ExamRow(
            entry: e,
            chip: _chip(e),
            role: i.isEven ? 'blue' : 'purple',
            dark: dark,
            onTap: () => render.dispatcher.dispatch(
              context: context,
              controller: render.controller,
              action: {'type': 'open_exam', 'examId': e.exam.id},
            ),
          ),
        ],
      ],
    );
  }
}

class _DensityStrip extends StatelessWidget {
  const _DensityStrip({required this.model, required this.colorOf});
  final GugaTimelineModel model;
  final String? Function(DateTime) colorOf;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ios = IosColors.of(context);
    final blue = gugaSeriesColor('blue', dark: dark);
    final many = model.days.length > 31;
    return SizedBox(
      height: 48,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in model.days)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: d.count == 0 ? 6 : 16 + 4.0 * d.count.clamp(1, 4),
                      decoration: BoxDecoration(
                        color: d.count == 0
                            ? ios.fill
                            : gugaSeriesColor(
                                colorOf(d.date) ?? 'blue',
                                dark: dark,
                              ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 12,
                      child:
                          (many && d.date.day % 5 != 0 && d.date != model.from)
                          ? null
                          : FittedBox(
                              child: Text(
                                '${d.date.day}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: d.date == model.today
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: d.date == model.today
                                      ? blue
                                      : ios.secondary,
                                  fontFeatures: _tabular,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ExamRow extends StatelessWidget {
  const _ExamRow({
    required this.entry,
    required this.chip,
    required this.role,
    required this.dark,
    required this.onTap,
  });

  final GugaExamEntry entry;
  final String chip;
  final String role;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = gugaSeriesColor(role, dark: dark);
    final red = gugaTextColor('red', dark: dark);
    final e = entry.exam;
    final day = e.parsedDate;
    final meta = [
      '考试 ${e.start}–${e.end}',
      entry.locationLabel,
      if (e.seat.isNotEmpty) '座位 ${e.seat}',
    ].join(' · ');
    final conflicts = entry.overlaps
        .map((o) => '${o.start} 到 ${o.end} 与 ${o.withName}')
        .join('，');
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      label:
          '${e.name} ${e.date} $meta${conflicts.isEmpty ? '' : '，冲突时段：$conflicts'}，点按查看详情',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Column(
                children: [
                  Text(
                    day == null ? '--' : '${day.day}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      letterSpacing: -.5,
                      fontFeatures: _tabular,
                    ),
                  ),
                  Text(
                    day == null
                        ? ''
                        : '周${timetableWeekdayNames[day.weekday - 1]}',
                    style: TextStyle(fontSize: 11.5, color: ios.secondary),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: gugaTint(role, dark: dark),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        chip,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: gugaTextColor(role, dark: dark),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                decoration: BoxDecoration(
                  color: gugaCellFill(dark),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: gugaCardLine(dark)),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -16,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        width: 4,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.name,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: ios.secondary,
                          ),
                        ),
                        if (entry.clashes.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: gugaTint('red', dark: dark),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              entry.overlaps
                                  .map(
                                    (o) =>
                                        '${o.start}–${o.end} 冲突 · 与「${o.withName}」重叠',
                                  )
                                  .join('；'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: red,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 周课表：数据 ─────────────────────────

enum GugaWeekKind { course, exam, ghost, moved }

class GugaWeekBlock {
  const GugaWeekBlock({
    required this.col,
    required this.row1,
    required this.row2,
    required this.title,
    required this.kind,
    this.sub,
    this.examTime,
    this.color = 'blue',
  });

  final int col, row1, row2;
  final String title;
  final String? sub, examTime;
  final GugaWeekKind kind;
  final String color;
}

class GugaWeekModel {
  const GugaWeekModel({
    required this.monday,
    required this.week,
    required this.rows,
    required this.days,
    required this.todayCol,
    required this.blocks,
    required this.hasChanges,
    this.note,
  });

  final DateTime monday;
  final int week;
  final int rows;
  final List<DateTime> days;
  final int todayCol;
  final List<GugaWeekBlock> blocks;
  final bool hasChanges;
  final String? note;
}

const _courseColors = ['blue', 'purple', 'teal', 'orange', 'green'];
String _colorFor(String name) {
  var h = 0;
  for (final u in name.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _courseColors[h % _courseColors.length];
}

int? _minutes(String s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// [changes] 是与 `{"courses":[...]}` 相同的变更行；先经 [parseAiReply] 对着真实课表校验，
/// 校验失败时不画预览，只在 [GugaWeekModel.note] 里说明原因。
GugaWeekModel buildWeekGrid(
  LocalTerm term, {
  DateTime? date,
  List<Object?> changes = const [],
  bool includeExams = true,
  DateTime? today,
}) {
  final base = _utc(date ?? today ?? schoolToday());
  final monday = base.subtract(Duration(days: base.weekday - 1));
  final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
  final keys = [for (final d in days) calendarDate(d)];
  final firstMonday = _utc(timetableWeekStartForPage(term.start, 0));
  final week = monday.difference(firstMonday).inDays ~/ 7 + 1;
  final todayKey = calendarDate(_utc(today ?? schoolToday()));
  String? note;

  List<AiChange> parsed = const [];
  final rows = [
    for (final c in changes)
      if (c is Map) Map<String, dynamic>.from(c),
  ];
  if (rows.isNotEmpty) {
    try {
      parsed = parseAiReply(jsonEncode({'courses': rows}), term);
    } on FormatException catch (e) {
      note = '调课预览无法对应到课表：${e.message}';
    }
  }

  bool sameSlot(CourseBlock a, CourseBlock b) =>
      a.courseKey == b.courseKey &&
      a.meetingKey == b.meetingKey &&
      a.weekday == b.weekday &&
      a.startSection == b.startSection;
  final replaced = <CourseBlock>[
    for (final c in parsed)
      if (c.block != null && c.weeks.contains(week)) c.block!,
  ];

  final blocks = <GugaWeekBlock>[];
  try {
    for (final o in courseOccurrences(term)) {
      final key = calendarDate(o.day);
      final col = keys.indexOf(key);
      if (col < 0) continue;
      if (replaced.any((b) => sameSlot(b, o.course))) continue;
      blocks.add(
        GugaWeekBlock(
          col: col,
          row1: o.course.startSection,
          row2: o.course.endSection,
          title: o.course.name,
          sub: o.course.location,
          kind: GugaWeekKind.course,
          color: _colorFor(o.course.name),
        ),
      );
    }
  } on FormatException catch (e) {
    note ??= e.message;
  }

  final sections = term.starts.length.clamp(1, 14);
  for (final e in includeExams ? term.exams : const <LocalExam>[]) {
    final col = keys.indexOf(e.date);
    if (col < 0) continue;
    final periods = term.periodsOn(days[col]);
    final s = _minutes(e.start), f = _minutes(e.end);
    var r1 = 1, r2 = 1;
    if (s != null && f != null) {
      int? first, last;
      for (var i = 0; i < periods.starts.length && i < sections; i++) {
        final ps = _minutes(periods.starts[i]), pe = _minutes(periods.ends[i]);
        if (ps == null || pe == null) continue;
        if (pe > s && ps < f) {
          first ??= i + 1;
          last = i + 1;
        }
      }
      r1 = first ?? (s >= (_minutes(periods.ends.last) ?? 1440) ? sections : 1);
      r2 = last ?? r1;
    }
    blocks.add(
      GugaWeekBlock(
        col: col,
        row1: r1,
        row2: r2,
        title: '考试',
        sub: e.name,
        examTime: '${e.start}–${e.end}',
        kind: GugaWeekKind.exam,
        color: 'blue',
      ),
    );
  }

  for (final c in parsed) {
    if (c.course case final d?) {
      if (d.weeks.contains(week)) {
        blocks.add(
          GugaWeekBlock(
            col: d.weekday - 1,
            row1: d.startSection,
            row2: d.endSection,
            title: d.name,
            sub: '新增',
            kind: GugaWeekKind.moved,
            color: 'purple',
          ),
        );
      }
      continue;
    }
    final b = c.block;
    if (b == null) continue;
    final here = c.weeks.contains(week);
    if (c.deleting || c.type == ScheduleOverrideType.cancel) {
      if (here) {
        blocks.add(
          GugaWeekBlock(
            col: b.weekday - 1,
            row1: b.startSection,
            row2: b.endSection,
            title: b.name,
            sub: '停课',
            kind: GugaWeekKind.ghost,
            color: 'purple',
          ),
        );
      }
      continue;
    }
    final t = c.target!;
    if (c.type == ScheduleOverrideType.changeRoom) {
      if (here) {
        blocks.add(
          GugaWeekBlock(
            col: b.weekday - 1,
            row1: b.startSection,
            row2: b.endSection,
            title: b.name,
            sub: t.newRoom,
            kind: GugaWeekKind.moved,
            color: 'purple',
          ),
        );
      }
      continue;
    }
    if (here) {
      blocks.add(
        GugaWeekBlock(
          col: b.weekday - 1,
          row1: b.startSection,
          row2: b.endSection,
          title: b.name,
          sub: '原',
          kind: GugaWeekKind.ghost,
          color: 'purple',
        ),
      );
    }
    if (c.weeks.any((w) => w + c.offset == week)) {
      blocks.add(
        GugaWeekBlock(
          col: t.weekday - 1,
          row1: t.startSection,
          row2: t.endSection,
          title: b.name,
          sub: t.newRoom ?? '新',
          kind: GugaWeekKind.moved,
          color: 'purple',
        ),
      );
    }
  }

  final used = blocks.fold<int>(0, (m, b) => math.max(m, b.row2));
  return GugaWeekModel(
    monday: monday,
    week: week,
    rows: math.min(sections, math.max(used, 8)),
    days: days,
    todayCol: keys.indexOf(todayKey),
    blocks: blocks,
    hasChanges: parsed.isNotEmpty,
    note: note,
  );
}

// ───────────────────────── 周课表：界面 ─────────────────────────

Widget buildGugaWeekGrid(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  if (!render.capabilities.allows(AiCapability.readSchedule)) {
    return const _LocalNotice('未授权读取课表');
  }
  final term = render.term;
  if (term == null) return const _LocalNotice('需要本机课表才能显示周课表');
  final p = node.props;
  final model = buildWeekGrid(
    term,
    date: _parseDay(p['date'] as String?),
    changes: (p['changes'] as List?) ?? const [],
    includeExams: render.capabilities.allows(AiCapability.readExams),
  );
  return _WeekGridView(model: model);
}

class _WeekGridView extends StatelessWidget {
  const _WeekGridView({required this.model});
  final GugaWeekModel model;

  static const _left = 22.0, _head = 50.0, _rowH = 24.0;

  bool get _overlapping {
    final taken = <(int, int)>{};
    for (final b in model.blocks) {
      for (var section = b.row1; section <= b.row2; section++) {
        if (!taken.add((b.col, section))) return true;
      }
    }
    return false;
  }

  // 多项共用同一格或字号放大时，按日期列出完整记录，避免叠盖。
  Widget _agenda() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (col, day) in model.days.indexed)
        for (final b in model.blocks.where((b) => b.col == col))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              [
                '${day.month} 月 ${day.day} 日',
                if (b.kind != GugaWeekKind.exam) '第 ${b.row1}–${b.row2} 节',
                if (b.kind == GugaWeekKind.ghost) '原来的安排',
                if (b.kind == GugaWeekKind.moved) '调整后',
                b.title,
                if (b.sub != null && !['', '原', '新'].contains(b.sub)) b.sub!,
                if (b.examTime != null) b.examTime!,
              ].join(' · '),
            ),
          ),
      if (model.note != null) Text(model.note!),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ios = IosColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final blue = gugaSeriesColor('blue', dark: dark);
    return LayoutBuilder(
      builder: (context, box) {
        final colW = (box.maxWidth - _left) / 7;
        if (model.blocks.isNotEmpty &&
            (_overlapping ||
                MediaQuery.textScalerOf(context).scale(11) > 13 ||
                colW < 32)) {
          return _agenda();
        }
        final height = _head + model.rows * _rowH;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: height,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GridPainter(
                        rows: model.rows,
                        left: _left,
                        head: _head,
                        rowH: _rowH,
                        line: gugaCardLine(dark),
                        label: ios.secondary,
                      ),
                    ),
                  ),
                  for (var i = 0; i < 7; i++)
                    Positioned(
                      left: _left + i * colW,
                      width: colW,
                      top: 2,
                      height: _head - 6,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          children: [
                            Text(
                              timetableWeekdayNames[i],
                              style: TextStyle(
                                fontSize: 11,
                                color: ios.secondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: i == model.todayCol
                                  ? BoxDecoration(
                                      color: blue,
                                      shape: BoxShape.circle,
                                    )
                                  : null,
                              child: Text(
                                '${model.days[i].day}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: i == model.todayCol
                                      ? (dark
                                            ? const Color(0xFF0F141C)
                                            : Colors.white)
                                      : ink,
                                  fontFeatures: _tabular,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final b in model.blocks)
                    if (b.col >= 0 && b.col < 7)
                      Positioned(
                        left: _left + b.col * colW + 1.5,
                        width: colW - 3,
                        top: _head + (b.row1 - 1) * _rowH + 1.5,
                        height: (b.row2 - b.row1 + 1) * _rowH - 3,
                        child: _WeekBlockView(block: b, dark: dark),
                      ),
                ],
              ),
            ),
            if (model.hasChanges || model.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  model.note ?? '虚线 = 原来的安排，实心 = 调整后',
                  style: TextStyle(
                    fontSize: 12,
                    color: model.note != null
                        ? gugaSeriesColor('orange', dark: dark)
                        : ios.secondary,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.rows,
    required this.left,
    required this.head,
    required this.rowH,
    required this.line,
    required this.label,
  });

  final int rows;
  final double left, head, rowH;
  final Color line, label;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = line
      ..strokeWidth = .8;
    final colW = (size.width - left) / 7;
    for (var r = 0; r <= rows; r++) {
      final y = head + r * rowH;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), paint);
    }
    for (var c = 0; c <= 7; c++) {
      final x = left + c * colW;
      canvas.drawLine(Offset(x, head), Offset(x, head + rows * rowH), paint);
    }
    for (var r = 1; r <= rows; r++) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$r',
          style: TextStyle(fontSize: 10, color: label, fontFeatures: _tabular),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(left - 6 - tp.width, head + (r - .5) * rowH - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.rows != rows || old.line != line || old.label != label;
}

class _WeekBlockView extends StatelessWidget {
  const _WeekBlockView({required this.block, required this.dark});
  final GugaWeekBlock block;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final color = gugaSeriesColor(block.color, dark: dark);
    final tint = gugaTint(block.color, dark: dark);
    final (Color fill, Color fg, BoxBorder? border) = switch (block.kind) {
      GugaWeekKind.exam => (
        tint,
        gugaTextColor(block.color, dark: dark),
        Border.all(color: color, width: 1.5),
      ),
      GugaWeekKind.ghost => (
        Colors.transparent,
        gugaTextColor(block.color, dark: dark),
        null,
      ),
      GugaWeekKind.moved => (
        color,
        dark ? const Color(0xFF0F141C) : Colors.white,
        null,
      ),
      GugaWeekKind.course => (
        tint,
        gugaTextColor(block.color, dark: dark),
        null,
      ),
    };
    final lines =
        ((block.row2 - block.row1 + 1) * 24 - 10) ~/
        MediaQuery.textScalerOf(context).scale(12.5);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            block.title,
            maxLines: lines >= 4 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
          if (block.sub != null && block.sub!.isNotEmpty && lines >= 3)
            Text(
              block.sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                height: 1.15,
                color: fg.withValues(alpha: .85),
              ),
            ),
        ],
      ),
    );
    final shape = BorderRadius.circular(8);
    if (block.kind == GugaWeekKind.ghost) {
      return CustomPaint(
        painter: GugaDashedRRect(color: color, radius: 8),
        child: content,
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: shape,
        border: border,
        boxShadow: block.kind == GugaWeekKind.moved
            ? [
                BoxShadow(
                  color: color.withValues(alpha: .4),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: content,
    );
  }
}
