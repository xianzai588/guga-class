import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:timetable/timetable.dart';

import '../../../ai_import.dart';
import '../../../ios.dart';
import '../../workspaces/transfer.dart';
import '../../workspaces/workspace.dart';
import 'protocol.dart';
import 'registry.dart';
import 'renderer.dart' show gugaSeriesColor;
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
    this.gapDays,
  });

  final LocalExam exam;
  final int daysLeft;
  final bool ongoing;

  /// 与之时间重叠的其他考试名称。
  final List<String> clashes;

  /// 距下一场考试之间完整空出的天数；没有下一场或相邻日期时为 null。
  final int? gapDays;
}

class GugaDensityDay {
  const GugaDensityDay(this.date, this.count, this.clash);
  final DateTime date;
  final int count;
  final bool clash;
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
    final clashes = [
      for (final o in list)
        if (!identical(o, e) && overlap(e, o)) o.name,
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
    days.add(
      GugaDensityDay(d, same.length, same.any((x) => x.clashes.isNotEmpty)),
    );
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
    final blue = gugaSeriesColor('blue', dark: dark);
    final purple = gugaSeriesColor('purple', dark: dark);
    final red = gugaSeriesColor('red', dark: dark);
    final green = gugaSeriesColor('green', dark: dark);
    final colors = [
      for (final (i, e) in model.entries.indexed)
        e.clashes.isNotEmpty ? 'red' : (i.isEven ? 'blue' : 'purple'),
    ];
    final examColor = {
      for (final (i, e) in model.entries.indexed) e.exam.date: colors[i],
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
            accent: switch (colors[i]) {
              'red' => red,
              'purple' => purple,
              _ => blue,
            },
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
                      height: d.count == 0 ? 6 : (d.clash ? 34 : 24),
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
    required this.accent,
    required this.dark,
    required this.onTap,
  });

  final GugaExamEntry entry;
  final String chip;
  final Color accent;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final red = gugaSeriesColor('red', dark: dark);
    final e = entry.exam;
    final day = e.parsedDate;
    final meta = [
      '${e.start}–${e.end}',
      if (e.location.isNotEmpty) e.location,
      if (e.seat.isNotEmpty) '座位 ${e.seat}',
    ].join(' · ');
    return Semantics(
      button: true,
      label: '${e.name} ${e.date} $meta，点按查看详情',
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
                      color: accent.withValues(alpha: dark ? .2 : .12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      chip,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accent,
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
                              color: red.withValues(alpha: dark ? .2 : .1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '时间冲突 · 与「${entry.clashes.join('、')}」重叠',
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
    this.color = 'blue',
  });

  final int col, row1, row2;
  final String title;
  final String? sub;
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
  for (final e in term.exams) {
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
        kind: GugaWeekKind.exam,
        color: 'red',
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
  final term = render.term;
  if (term == null) return const _LocalNotice('需要本机课表才能显示周课表');
  final p = node.props;
  final model = buildWeekGrid(
    term,
    date: _parseDay(p['date'] as String?),
    changes: (p['changes'] as List?) ?? const [],
  );
  return _WeekGridView(model: model);
}

class _WeekGridView extends StatelessWidget {
  const _WeekGridView({required this.model});
  final GugaWeekModel model;

  static const _left = 22.0, _head = 42.0, _rowH = 22.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ios = IosColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final blue = gugaSeriesColor('blue', dark: dark);
    return LayoutBuilder(
      builder: (context, box) {
        final colW = (box.maxWidth - _left) / 7;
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
        color.withValues(alpha: dark ? .22 : .1),
        color,
        Border.all(color: color, width: 1.5),
      ),
      GugaWeekKind.ghost => (Colors.transparent, color, null),
      GugaWeekKind.moved => (
        color,
        dark ? const Color(0xFF0F141C) : Colors.white,
        null,
      ),
      GugaWeekKind.course => (tint, color, null),
    };
    final lines = ((block.row2 - block.row1 + 1) * 22 - 3) ~/ 11;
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
