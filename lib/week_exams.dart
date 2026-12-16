import 'package:flutter/material.dart';
import 'package:timetable/timetable.dart';

import 'features/workspaces/workspace.dart';
import 'ios.dart';
import 'periods_page.dart' show clockMinutes;
import 'today_page.dart' show teachingWeekOf;

/// 只在显示时对齐节次。考试仍按原日期和钟点保存，不会变成重复的课。
List<TimetableWeekEvent> weekExamEvents(
  LocalTerm term,
  List<CourseBlock> courses, {
  required ValueChanged<LocalExam>? onTap,
  double fontScale = 1,
}) {
  final events = <TimetableWeekEvent>[];
  final occupied = <(String, int)>{};
  for (final exam in term.exams) {
    final day = exam.parsedDate;
    if (day == null) continue;
    final week = teachingWeekOf(term, day);
    if (week == null) continue;
    final periods = term.periodsOn(day);
    final start = exam.startMinute, end = exam.endMinute;
    // 恰好在上课时结束或下课时开始，均不占该节。
    final slots = [
      for (var i = 0; i < periods.starts.length; i++)
        if (start < end &&
            start < clockMinutes(periods.ends[i]) &&
            end > clockMinutes(periods.starts[i]))
          i + 1,
    ];
    final fits =
        slots.isNotEmpty &&
        !slots.any((s) => occupied.contains((exam.date, s))) &&
        !courses.any(
          (c) =>
              c.weekday == day.weekday &&
              c.isActiveInWeek(week) &&
              c.startSection <= slots.last &&
              c.endSection >= slots.first,
        );
    if (fits) occupied.addAll(slots.map((s) => (exam.date, s)));
    final open = onTap == null ? null : () => onTap(exam);
    events.add(
      TimetableWeekEvent(
        week: week,
        weekday: day.weekday,
        summary: _ExamCard(exam, onTap: open, summary: true),
        slot: fits
            ? (
                first: slots.first,
                last: slots.last,
                child: _ExamCard(exam, onTap: open, fontScale: fontScale),
              )
            : null,
      ),
    );
  }
  return events;
}

class _ExamCard extends StatelessWidget {
  const _ExamCard(
    this.exam, {
    required this.onTap,
    this.summary = false,
    this.fontScale = 1,
  });

  final LocalExam exam;
  final VoidCallback? onTap;
  final bool summary;
  final double fontScale;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xffffe3ad) : const Color(0xff633505);
    final accent = dark ? const Color(0xffffbf59) : const Color(0xff9a4900);
    final day = exam.parsedDate!;
    final date =
        '周${timetableWeekdayNames[day.weekday - 1]} ${day.month}/${day.day}';
    final time = '${exam.start}–${exam.end}';
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          '考试',
          style: TextStyle(
            color: dark ? const Color(0xff452400) : Colors.white,
            fontSize: summary ? 12 : 10,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
      ),
    );
    return Padding(
      padding: summary
          ? const EdgeInsets.fromLTRB(12, 0, 12, 6)
          : EdgeInsets.zero,
      child: Semantics(
        label: '考试，${exam.name}，$date，$time，${exam.location}',
        button: onTap != null,
        onTap: onTap,
        excludeSemantics: true,
        child: IosPressable(
          onTap: onTap,
          pressedScale: .97,
          child: Container(
            decoration: BoxDecoration(
              color: dark ? const Color(0xff482f16) : const Color(0xffffefcc),
              border: Border.all(color: const Color(0xffe8890c)),
              borderRadius: BorderRadius.circular(
                TimetableShape.of(context).sm,
              ),
            ),
            padding: summary
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
                : const EdgeInsets.all(3),
            child: summary
                ? Row(
                    children: [
                      badge,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                exam.name,
                                if (exam.location.isNotEmpty) exam.location,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '$date  $time',
                              style: TextStyle(fontSize: 12, color: accent),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: accent,
                      ),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      final compact = box.maxHeight < 85;
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: box.maxWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(fit: BoxFit.scaleDown, child: badge),
                              const SizedBox(height: 3),
                              Text(
                                exam.name,
                                maxLines: box.maxHeight < 60
                                    ? 1
                                    : compact
                                    ? 2
                                    : 4,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink,
                                  fontSize: (compact ? 11 : 13) * fontScale,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  box.maxWidth >= 68
                                      ? time
                                      : '${exam.start}\n${exam.end}',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 11 * fontScale,
                                    height: 1.15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!compact && exam.location.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  '@${exam.location}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 11 * fontScale,
                                    height: 1.15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
