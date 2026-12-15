import 'package:uuid/uuid.dart';

import '../../workspaces/workspace.dart';
import '../tools.dart';

class StudyTask {
  const StudyTask({
    required this.id,
    required this.subject,
    required this.title,
    this.date,
    this.start,
    this.end,
    required this.plannedMinutes,
    this.completed = false,
    this.completedAt,
    this.note,
  });

  factory StudyTask.create({
    required String subject,
    required String title,
    String? date,
    String? start,
    String? end,
    int? plannedMinutes,
    String? note,
  }) {
    final computed = plannedMinutes ?? studySlotDuration(start, end) ?? 60;
    return StudyTask(
      id: const Uuid().v4(),
      subject: subject.trim(),
      title: title.trim().isEmpty ? subject.trim() : title.trim(),
      date: date?.trim().isEmpty == true ? null : date?.trim(),
      start: start?.trim().isEmpty == true ? null : start?.trim(),
      end: end?.trim().isEmpty == true ? null : end?.trim(),
      plannedMinutes: computed.clamp(5, 720),
      completed: false,
      note: note?.trim().isEmpty == true ? null : note?.trim(),
    );
  }

  factory StudyTask.fromJson(Map<String, dynamic> data) => StudyTask(
    id: '${data['id'] ?? ''}',
    subject: '${data['subject'] ?? ''}'.trim(),
    title: '${data['title'] ?? ''}'.trim(),
    date: data['date'] is String ? data['date'] as String : null,
    start: data['start'] is String ? data['start'] as String : null,
    end: data['end'] is String ? data['end'] as String : null,
    plannedMinutes: ((data['plannedMinutes'] as num?)?.toInt() ?? 60).clamp(
      5,
      720,
    ),
    completed: data['completed'] == true,
    completedAt: (data['completedAt'] as num?)?.toInt(),
    note: data['note'] is String ? data['note'] as String : null,
  );

  final String id;
  final String subject;
  final String title;
  final String? date;
  final String? start;
  final String? end;
  final int plannedMinutes;
  final bool completed;
  final int? completedAt;
  final String? note;

  bool get hasValidSlot =>
      validStudyDate(date) &&
      plannedMinutes >= 5 &&
      plannedMinutes <= 720 &&
      studySlotDuration(start, end) == plannedMinutes;

  StudyTask copyWith({
    String? subject,
    String? title,
    String? date,
    String? start,
    String? end,
    int? plannedMinutes,
    bool? completed,
    int? completedAt,
    bool clearCompletedAt = false,
    String? note,
  }) => StudyTask(
    id: id,
    subject: (subject ?? this.subject).trim(),
    title: (title ?? this.title).trim(),
    date: date ?? this.date,
    start: start ?? this.start,
    end: end ?? this.end,
    plannedMinutes: (plannedMinutes ?? this.plannedMinutes).clamp(5, 720),
    completed: completed ?? this.completed,
    completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'title': title,
    if (date != null) 'date': date,
    if (start != null) 'start': start,
    if (end != null) 'end': end,
    'plannedMinutes': plannedMinutes,
    'completed': completed,
    if (completedAt != null) 'completedAt': completedAt,
    if (note != null && note!.isNotEmpty) 'note': note,
  };
}

class StudyPlanRevision {
  const StudyPlanRevision({required this.timestamp, required this.summary});

  factory StudyPlanRevision.fromJson(Map<String, dynamic> data) =>
      StudyPlanRevision(
        timestamp: (data['timestamp'] as num?)?.toInt() ?? 0,
        summary: '${data['summary'] ?? ''}',
      );

  final int timestamp;
  final String summary;

  Map<String, dynamic> toJson() => {'timestamp': timestamp, 'summary': summary};
}

class StudyPlan {
  const StudyPlan({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.startDate,
    required this.endDate,
    required this.tasks,
    this.origin,
    this.sourceUrls = const [],
    this.archived = false,
    this.revisions = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  factory StudyPlan.create({
    required String workspaceId,
    required String title,
    required String startDate,
    required String endDate,
    required List<StudyTask> tasks,
    String? origin,
    List<String> sourceUrls = const [],
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return StudyPlan(
      id: const Uuid().v4(),
      origin: origin,
      sourceUrls: List.unmodifiable(sourceUrls),
      workspaceId: workspaceId,
      title: title.trim().isEmpty ? '复习计划' : title.trim(),
      startDate: startDate,
      endDate: endDate,
      tasks: List<StudyTask>.unmodifiable(tasks),
      archived: false,
      revisions: [
        StudyPlanRevision(timestamp: ts, summary: '创建计划（${tasks.length} 项任务）'),
      ],
      createdAt: ts,
      updatedAt: ts,
    );
  }

  factory StudyPlan.fromJson(Map<String, dynamic> data) => StudyPlan(
    origin: data['origin'] as String?,
    sourceUrls: data['sourceUrls'] is List
        ? (data['sourceUrls'] as List)
              .whereType<String>()
              .take(16)
              .toList(growable: false)
        : const [],
    id: '${data['id'] ?? ''}',
    workspaceId: '${data['workspaceId'] ?? ''}',
    title: '${data['title'] ?? '复习计划'}',
    startDate: '${data['startDate'] ?? ''}',
    endDate: '${data['endDate'] ?? ''}',
    tasks: [
      for (final t in (data['tasks'] as List? ?? const []))
        if (t is Map) StudyTask.fromJson(Map<String, dynamic>.from(t)),
    ],
    archived: data['archived'] == true,
    revisions: [
      for (final r in (data['revisions'] as List? ?? const []))
        if (r is Map) StudyPlanRevision.fromJson(Map<String, dynamic>.from(r)),
    ],
    createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (data['updatedAt'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String workspaceId;
  final String? origin;
  final List<String> sourceUrls;
  final String title;
  final String startDate;
  final String endDate;
  final List<StudyTask> tasks;
  final bool archived;
  final List<StudyPlanRevision> revisions;
  final int createdAt;
  final int updatedAt;

  int get completedCount => tasks.where((t) => t.completed).length;
  int get totalPlannedMinutes =>
      tasks.fold<int>(0, (sum, t) => sum + t.plannedMinutes);
  int get completedMinutes => tasks
      .where((t) => t.completed)
      .fold<int>(0, (sum, t) => sum + t.plannedMinutes);
  double get completionRatio =>
      tasks.isEmpty ? 0.0 : completedCount / tasks.length;

  StudyPlan copyWith({
    String? title,
    String? startDate,
    String? endDate,
    List<StudyTask>? tasks,
    bool? archived,
    String? revisionSummary,
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final nextRevs = [
      ...revisions,
      if (revisionSummary != null && revisionSummary.isNotEmpty)
        StudyPlanRevision(timestamp: ts, summary: revisionSummary),
    ];
    if (nextRevs.length > 30) {
      nextRevs.removeRange(0, nextRevs.length - 30);
    }
    return StudyPlan(
      id: id,
      origin: origin,
      sourceUrls: sourceUrls,
      workspaceId: workspaceId,
      title: (title ?? this.title).trim(),
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      tasks: tasks != null ? List<StudyTask>.unmodifiable(tasks) : this.tasks,
      archived: archived ?? this.archived,
      revisions: List<StudyPlanRevision>.unmodifiable(nextRevs),
      createdAt: createdAt,
      updatedAt: ts,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'workspaceId': workspaceId,
    if (origin != null) 'origin': origin,
    if (sourceUrls.isNotEmpty) 'sourceUrls': sourceUrls,
    'title': title,
    'startDate': startDate,
    'endDate': endDate,
    'tasks': [for (final t in tasks) t.toJson()],
    if (archived) 'archived': true,
    'revisions': [for (final r in revisions) r.toJson()],
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

enum StudyConflictKind { scheduleConflict, internalOverlap, invalidTime }

class StudyPlanConflict {
  const StudyPlanConflict({
    required this.kind,
    required this.taskId,
    required this.description,
  });

  final StudyConflictKind kind;
  final String taskId;
  final String description;
}

int? _clockMinutes(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
  if (m == null) return null;
  final h = int.parse(m[1]!);
  final min = int.parse(m[2]!);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return h * 60 + min;
}

bool validStudyDate(String? date) {
  if (date == null || !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(date)) {
    return false;
  }
  final day = DateTime.tryParse(date);
  return day != null && calendarDate(day) == date;
}

int? studySlotDuration(String? start, String? end) {
  final s = _clockMinutes(start);
  final e = _clockMinutes(end);
  if (s == null || e == null || e <= s) return null;
  return e - s;
}

/// 同时校验「与本地真实课表/考试的冲突」及「计划内部任务之间的重叠冲突」。
List<StudyPlanConflict> detectStudyPlanConflicts(
  StudyPlan plan,
  LocalTerm term,
) {
  final out = <StudyPlanConflict>[];
  final termEvents = events(term);

  final timedTasks = <({StudyTask task, int startMin, int endMin})>[];
  for (final task in plan.tasks) {
    if (task.start == null &&
        task.end == null &&
        (task.date == null || validStudyDate(task.date)))
      continue;
    if (!task.hasValidSlot) {
      out.add(
        StudyPlanConflict(
          kind: StudyConflictKind.invalidTime,
          taskId: task.id,
          description: '「${task.subject}」的日期、时段或时长无效，请重新选择。',
        ),
      );
      continue;
    }
    final s = _clockMinutes(task.start)!;
    final e = _clockMinutes(task.end)!;
    timedTasks.add((task: task, startMin: s, endMin: e));

    // 1. 与本地真实课程和考试的冲突
    for (final ev in termEvents) {
      if (ev.day != task.date) continue;
      final es = _clockMinutes(ev.start);
      final ee = _clockMinutes(ev.end);
      if (es == null || ee == null) continue;
      if (s < ee && es < e) {
        out.add(
          StudyPlanConflict(
            kind: StudyConflictKind.scheduleConflict,
            taskId: task.id,
            description:
                '${task.date} ${task.start}–${task.end}「${task.subject}」与「${ev.title}」(${ev.start}–${ev.end}) 冲突',
          ),
        );
      }
    }
  }

  // 2. 计划内部任务时间重叠冲突
  for (var i = 0; i < timedTasks.length; i++) {
    final a = timedTasks[i];
    for (var j = i + 1; j < timedTasks.length; j++) {
      final b = timedTasks[j];
      if (a.task.date != b.task.date) continue;
      if (a.startMin < b.endMin && b.startMin < a.endMin) {
        out.add(
          StudyPlanConflict(
            kind: StudyConflictKind.internalOverlap,
            taskId: a.task.id,
            description:
                '${a.task.date} 计划内部重叠：「${a.task.subject}」(${a.task.start}–${a.task.end}) 与「${b.task.subject}」(${b.task.start}–${b.task.end})',
          ),
        );
      }
    }
  }
  return out;
}
