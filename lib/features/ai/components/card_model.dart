import 'dart:convert';

import '../../workspaces/transfer.dart';
import '../../workspaces/workspace.dart';
import '../tools.dart';

enum GugaCardType {
  freeTime('free_time', '空闲时段'),
  examCountdown('exam_countdown', '考试倒计时'),
  schedule('schedule', '当日课表'),
  studyPlan('study_plan', '复习计划'),
  checklist('checklist', '任务清单'),
  chart('chart', '课时统计');

  const GugaCardType(this.wire, this.defaultTitle);
  final String wire, defaultTitle;

  static GugaCardType? fromWire(Object? raw) {
    if (raw is! String) return null;
    final key = raw.trim().toLowerCase();
    for (final t in values) {
      if (t.wire == key) return t;
    }
    return null;
  }
}

class FreeSlotEntry {
  const FreeSlotEntry({
    required this.date,
    required this.start,
    required this.end,
    required this.minutes,
  });

  final String date, start, end;
  final int minutes;
}

class ExamCountdownEntry {
  const ExamCountdownEntry({
    required this.exam,
    required this.daysLeft,
    required this.ongoing,
  });

  final LocalExam exam;
  final int daysLeft;
  final bool ongoing;
}

class ScheduleTimelineEntry {
  const ScheduleTimelineEntry({
    required this.title,
    required this.start,
    required this.end,
    this.subtitle,
    this.isExam = false,
  });

  final String title, start, end;
  final String? subtitle;
  final bool isExam;
}

class StudyPlanEntry {
  const StudyPlanEntry({
    required this.id,
    required this.subject,
    required this.task,
    this.date,
    this.start,
    this.end,
    this.minutes,
    this.conflicts = const [],
  });

  final String id, subject, task;
  final String? date, start, end;
  final int? minutes;
  final List<String> conflicts;
}

class ChecklistEntry {
  const ChecklistEntry({required this.id, required this.text, this.note});

  final String id, text;
  final String? note;
}

class ChartEntry {
  const ChartEntry({required this.label, required this.value});

  final String label;
  final int value;
}

sealed class GugaCardSpec {
  const GugaCardSpec({
    required this.type,
    required this.title,
    required this.cardKey,
  });

  final GugaCardType type;
  final String title;
  final String cardKey;
}

class FreeTimeCardSpec extends GugaCardSpec {
  const FreeTimeCardSpec({
    required super.title,
    required super.cardKey,
    required this.from,
    required this.to,
    required this.minMinutes,
    required this.slots,
  }) : super(type: GugaCardType.freeTime);

  final String from, to;
  final int minMinutes;
  final List<FreeSlotEntry> slots;
}

class ExamCountdownCardSpec extends GugaCardSpec {
  const ExamCountdownCardSpec({
    required super.title,
    required super.cardKey,
    required this.exams,
  }) : super(type: GugaCardType.examCountdown);

  final List<ExamCountdownEntry> exams;
}

class ScheduleCardSpec extends GugaCardSpec {
  const ScheduleCardSpec({
    required super.title,
    required super.cardKey,
    required this.date,
    required this.entries,
    required this.conflicts,
  }) : super(type: GugaCardType.schedule);

  final String date;
  final List<ScheduleTimelineEntry> entries;
  final List<String> conflicts;
}

class StudyPlanCardSpec extends GugaCardSpec {
  const StudyPlanCardSpec({
    required super.title,
    required super.cardKey,
    required this.items,
  }) : super(type: GugaCardType.studyPlan);

  final List<StudyPlanEntry> items;
}

class ChecklistCardSpec extends GugaCardSpec {
  const ChecklistCardSpec({
    required super.title,
    required super.cardKey,
    required this.items,
  }) : super(type: GugaCardType.checklist);

  final List<ChecklistEntry> items;
}

class ChartCardSpec extends GugaCardSpec {
  const ChartCardSpec({
    required super.title,
    required super.cardKey,
    required this.donut,
    required this.unit,
    required this.items,
  }) : super(type: GugaCardType.chart);

  final bool donut;
  final String unit;
  final List<ChartEntry> items;
}

int? _clockMinutes(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
  if (m == null) return null;
  final h = int.parse(m[1]!), min = int.parse(m[2]!);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return h * 60 + min;
}

String? _validDate(Object? raw) {
  if (raw is! String) return null;
  final s = raw.trim();
  final d = DateTime.tryParse(s);
  if (d == null || calendarDate(d) != s) return null;
  return s;
}

String _stableCardKey(GugaCardType type, Map<String, dynamic> data, String seed) {
  final explicit = data['id'];
  if (explicit is String && explicit.trim().isNotEmpty) {
    return '${type.wire}:${explicit.trim()}';
  }
  var hash = 0x811c9dc5;
  for (final unit in '${type.wire}:$seed'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return '${type.wire}:${hash.toRadixString(16)}';
}

/// 解析 ```guga-card 代码块，并用本地课表工具重新计算全部时间、倒计时、冲突和课时，
/// 绝不直接信任模型给出的数字。任何格式错误、未知 type 或缺必填字段都返回 null 以退回 Markdown。
GugaCardSpec? parseGugaCard(
  String raw,
  LocalTerm term, {
  DateTime? now,
}) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith('{')) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final type = GugaCardType.fromWire(decoded['type']);
  if (type == null) return null;
  final dataObj = decoded['data'];
  if (dataObj is! Map) return null;
  final data = Map<String, dynamic>.from(dataObj);
  final title = data['title'] is String && (data['title'] as String).trim().isNotEmpty
      ? (data['title'] as String).trim()
      : type.defaultTitle;
  final clock = now ?? DateTime.now();
  final todayDate = now != null
      ? DateTime.utc(now.year, now.month, now.day)
      : () {
          final t = schoolToday();
          return DateTime.utc(t.year, t.month, t.day);
        }();
  final todayStr = calendarDate(todayDate);

  switch (type) {
    case GugaCardType.freeTime:
      final fromStr = data['from'] == null ? todayStr : _validDate(data['from']);
      if (fromStr == null) return null;
      final fromDt = DateTime.parse(fromStr);
      final toStr = data['to'] == null
          ? calendarDate(fromDt.add(const Duration(days: 6)))
          : _validDate(data['to']);
      if (toStr == null) return null;
      final toDt = DateTime.parse(toStr);
      final span = toDt.difference(fromDt).inDays;
      if (span < 0 || span > 30) return null;
      final minMinutes = switch (data['min_minutes']) {
        final int n => n.clamp(15, 840),
        final num n => n.toInt().clamp(15, 840),
        _ => 60,
      };
      final busy = events(term).where(
        (e) => e.day.compareTo(fromStr) >= 0 && e.day.compareTo(toStr) <= 0,
      ).toList();
      final slots = <FreeSlotEntry>[];
      for (var i = 0; i <= span; i++) {
        final d = calendarDate(fromDt.add(Duration(days: i)));
        var cursor = '08:00';
        void addGap(String end) {
          final a = _clockMinutes(cursor), b = _clockMinutes(end);
          if (a != null && b != null && b - a >= minMinutes) {
            slots.add(FreeSlotEntry(date: d, start: cursor, end: end, minutes: b - a));
          }
        }
        for (final e in busy.where((e) => e.day == d)) {
          if (e.start.compareTo('22:00') >= 0) break;
          if (e.start.compareTo(cursor) > 0) addGap(e.start);
          if (e.end.compareTo(cursor) > 0) cursor = e.end;
        }
        if (cursor.compareTo('22:00') < 0) addGap('22:00');
      }
      return FreeTimeCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, '$fromStr-$toStr-$minMinutes'),
        from: fromStr,
        to: toStr,
        minMinutes: minMinutes,
        slots: slots,
      );

    case GugaCardType.examCountdown:
      final fromStr = data['from'] == null ? todayStr : _validDate(data['from']);
      if (fromStr == null) return null;
      final toStr = data['to'] == null ? null : _validDate(data['to']);
      if (data['to'] != null && toStr == null) return null;
      final idFilter = data['exam_ids'] is List
          ? (data['exam_ids'] as List).whereType<String>().toSet()
          : const <String>{};
      final matched = [
        for (final e in term.exams)
          if ((idFilter.isEmpty || idFilter.contains(e.id)) &&
              e.date.compareTo(fromStr) >= 0 &&
              (toStr == null || e.date.compareTo(toStr) <= 0))
            e,
      ]..sort((a, b) => '${a.date}${a.start}'.compareTo('${b.date}${b.start}'));
      final entries = [
        for (final e in matched)
          ExamCountdownEntry(
            exam: e,
            daysLeft: e.daysUntil(todayDate),
            ongoing: e.isOngoing(clock),
          ),
      ];
      return ExamCountdownCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, '$fromStr-${toStr ?? ""}'),
        exams: entries,
      );

    case GugaCardType.schedule:
      final dateStr = data['date'] == null ? todayStr : _validDate(data['date']);
      if (dateStr == null) return null;
      final entries = <ScheduleTimelineEntry>[
        for (final o in courseOccurrences(term))
          if (calendarDate(o.day) == dateStr)
            ScheduleTimelineEntry(
              title: o.course.name,
              start: o.start,
              end: o.end,
              subtitle: [
                '${o.course.startSection}-${o.course.endSection}节',
                if (o.course.location?.trim().isNotEmpty == true)
                  o.course.location!.trim(),
              ].join(' · '),
            ),
        for (final e in term.exams)
          if (e.date == dateStr)
            ScheduleTimelineEntry(
              title: e.name,
              start: e.start,
              end: e.end,
              subtitle: [
                '考试',
                if (e.location.trim().isNotEmpty) e.location.trim(),
              ].join(' · '),
              isExam: true,
            ),
      ]..sort((a, b) => a.start.compareTo(b.start));
      final dayEvents = events(term).where((e) => e.day == dateStr).toList();
      return ScheduleCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, dateStr),
        date: dateStr,
        entries: entries,
        conflicts: conflicts(dayEvents).toList(),
      );

    case GugaCardType.studyPlan:
      final rawItems = data['items'];
      if (rawItems is! List || rawItems.isEmpty) return null;
      final allEvents = events(term);
      final items = <StudyPlanEntry>[];
      for (var i = 0; i < rawItems.length; i++) {
        final row = rawItems[i];
        if (row is! Map) return null;
        final subject = row['subject'] is String
            ? (row['subject'] as String).trim()
            : '';
        final task = row['task'] is String ? (row['task'] as String).trim() : '';
        if (subject.isEmpty && task.isEmpty) return null;
        final date = row['date'] == null ? null : _validDate(row['date']);
        if (row['date'] != null && date == null) return null;
        final start = row['start'] is String ? (row['start'] as String).trim() : null;
        final end = row['end'] is String ? (row['end'] as String).trim() : null;
        final sMin = _clockMinutes(start);
        final eMin = _clockMinutes(end);
        final minutes = (sMin != null && eMin != null && eMin > sMin)
            ? eMin - sMin
            : null;
        final slotConflicts = <String>[];
        if (date != null && minutes != null && start != null && end != null) {
          for (final ev in allEvents) {
            if (ev.day != date) continue;
            if (start.compareTo(ev.end) < 0 && end.compareTo(ev.start) > 0) {
              slotConflicts.add('${ev.title} (${ev.start}–${ev.end})');
            }
          }
        }
        final id = row['id'] is String && (row['id'] as String).trim().isNotEmpty
            ? (row['id'] as String).trim()
            : 'p$i';
        items.add(
          StudyPlanEntry(
            id: id,
            subject: subject.isEmpty ? task : subject,
            task: task,
            date: date,
            start: minutes != null ? start : null,
            end: minutes != null ? end : null,
            minutes: minutes,
            conflicts: slotConflicts,
          ),
        );
      }
      final seed = '$title|${items.map((e) => '${e.date ?? ''}:${e.subject}:${e.task}').join('|')}';
      return StudyPlanCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, seed),
        items: items,
      );

    case GugaCardType.checklist:
      final rawItems = data['items'];
      if (rawItems is! List || rawItems.isEmpty) return null;
      final items = <ChecklistEntry>[];
      for (var i = 0; i < rawItems.length; i++) {
        final row = rawItems[i];
        if (row is String) {
          final t = row.trim();
          if (t.isEmpty) return null;
          items.add(ChecklistEntry(id: 'c$i', text: t));
        } else if (row is Map) {
          final t = row['text'] is String ? (row['text'] as String).trim() : '';
          if (t.isEmpty) return null;
          final note = row['note'] is String && (row['note'] as String).trim().isNotEmpty
              ? (row['note'] as String).trim()
              : null;
          final id = row['id'] is String && (row['id'] as String).trim().isNotEmpty
              ? (row['id'] as String).trim()
              : 'c$i';
          items.add(ChecklistEntry(id: id, text: t, note: note));
        } else {
          return null;
        }
      }
      final seed = '$title|${items.map((e) => e.text).join('|')}';
      return ChecklistCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, seed),
        items: items,
      );

    case GugaCardType.chart:
      final style = (data['style'] is String ? data['style'] as String : 'bar')
          .trim()
          .toLowerCase();
      if (style != 'bar' && style != 'donut') return null;
      final fromStr = data['from'] == null ? null : _validDate(data['from']);
      final toStr = data['to'] == null ? null : _validDate(data['to']);
      if ((data['from'] != null && fromStr == null) ||
          (data['to'] != null && toStr == null)) {
        return null;
      }
      // 始终用本地课表重新统计课时，不轻信模型数字
      final totals = <String, int>{};
      for (final o in courseOccurrences(term)) {
        final d = calendarDate(o.day);
        if (fromStr != null && d.compareTo(fromStr) < 0) continue;
        if (toStr != null && d.compareTo(toStr) > 0) continue;
        final c = o.course;
        totals[c.name] =
            (totals[c.name] ?? 0) + c.endSection - c.startSection + 1;
      }
      final entries = [
        for (final e in totals.entries) ChartEntry(label: e.key, value: e.value),
      ]..sort((a, b) => b.value.compareTo(a.value));
      return ChartCardSpec(
        title: title,
        cardKey: _stableCardKey(type, data, '$style-${fromStr ?? ""}-${toStr ?? ""}'),
        donut: style == 'donut',
        unit: '节',
        items: entries,
      );
  }
}
