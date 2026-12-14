import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'study_plan_model.dart';

class PlanAlreadySaved implements Exception {
  const PlanAlreadySaved();
}

/// 独立复习计划与任务业务存储（ApplicationSupportDirectory/ai_plans/plans.json）。
/// 不使用长期记忆替代业务数据，也不混入课表分享文件；任务完成状态一律由本地数据决定。
class StudyPlanStore extends ChangeNotifier {
  StudyPlanStore({this.root, this.ephemeral = false});

  factory StudyPlanStore.ephemeral() => StudyPlanStore(ephemeral: true);

  final Directory? root;
  final bool ephemeral;
  final List<StudyPlan> _plans = [];
  Future<void> _tail = Future.value();
  bool _loaded = false;

  List<StudyPlan> plansFor(
    String workspaceId, {
    bool includeArchived = false,
  }) => [
    for (final p in _plans)
      if (p.workspaceId == workspaceId && (includeArchived || !p.archived)) p,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  StudyPlan? byId(String id) {
    for (final p in _plans) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<File> file() async {
    final dir =
        root ??
        Directory('${(await getApplicationSupportDirectory()).path}/ai_plans');
    return File('${dir.path}/plans.json');
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final task = _tail.then((_) => action());
    _tail = task.then((_) {}, onError: (_) {});
    return task;
  }

  Future<void> _persist({
    bool Function()? canCommit,
    List<StudyPlan>? next,
  }) async {
    if (ephemeral) return;
    final f = await file();
    await f.parent.create(recursive: true);
    final payload = jsonEncode({
      'v': 1,
      'plans': [for (final p in next ?? _plans) p.toJson()],
    });
    final pending = File('${f.path}.tmp');
    await pending.writeAsString(payload, flush: true);
    if (canCommit != null && !canCommit()) {
      await pending.delete();
      throw StateError('确认已过期');
    }
    await pending.rename(f.path);
  }

  Future<void> load({bool force = false}) => _serialize(() async {
    if (_loaded && !force) return;
    _loaded = true;
    if (ephemeral) return;
    final f = await file();
    if (!await f.exists()) return;
    try {
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map && decoded['plans'] is List) {
        _plans
          ..clear()
          ..addAll([
            for (final e in decoded['plans'] as List)
              if (e is Map) StudyPlan.fromJson(Map<String, dynamic>.from(e)),
          ]);
        notifyListeners();
      }
    } catch (_) {}
  });

  Future<StudyPlan> savePlan(StudyPlan plan, {bool Function()? canCommit}) =>
      _serialize(() async {
        if (canCommit != null && !canCommit()) throw StateError('计划预览已失效');
        if (plan.origin != null &&
            _plans.any(
              (p) =>
                  p.workspaceId == plan.workspaceId &&
                  p.origin == plan.origin &&
                  (p.id != plan.id || canCommit != null),
            )) {
          throw const PlanAlreadySaved();
        }
        final idx = _plans.indexWhere((p) => p.id == plan.id);
        final next = [..._plans];
        if (idx >= 0) {
          next[idx] = plan;
        } else {
          next.add(plan);
        }
        await _persist(next: next, canCommit: canCommit);
        _plans
          ..clear()
          ..addAll(next);
        notifyListeners();
        return plan;
      });

  Future<StudyPlan?> toggleTask(
    String planId,
    String taskId, {
    DateTime? now,
  }) => _serialize(() async {
    final idx = _plans.indexWhere((p) => p.id == planId);
    if (idx < 0) return null;
    final plan = _plans[idx];
    final clock = now ?? DateTime.now();
    StudyTask? toggled;
    final nextTasks = [
      for (final t in plan.tasks)
        if (t.id == taskId)
          toggled = t.copyWith(
            completed: !t.completed,
            completedAt: !t.completed ? clock.millisecondsSinceEpoch : null,
            clearCompletedAt: t.completed,
          )
        else
          t,
    ];
    if (toggled == null) return plan;
    final updated = plan.copyWith(
      tasks: nextTasks,
      revisionSummary:
          '${toggled.completed ? '完成' : '取消完成'}任务「${toggled.title}」',
      now: clock,
    );
    _plans[idx] = updated;
    await _persist();
    notifyListeners();
    return updated;
  });

  Future<StudyPlan?> rescheduleTask({
    required String planId,
    required String taskId,
    required String date,
    required String start,
    required String end,
    DateTime? now,
  }) => _serialize(() async {
    final idx = _plans.indexWhere((p) => p.id == planId);
    if (idx < 0) return null;
    final plan = _plans[idx];
    StudyTask? moved;
    final nextTasks = [
      for (final t in plan.tasks)
        if (t.id == taskId)
          moved = t.copyWith(date: date, start: start, end: end)
        else
          t,
    ];
    if (moved == null) return plan;
    final updated = plan.copyWith(
      tasks: nextTasks,
      revisionSummary: '改期任务「${moved.title}」至 $date $start–$end',
      now: now,
    );
    _plans[idx] = updated;
    await _persist();
    notifyListeners();
    return updated;
  });

  Future<StudyPlan?> setArchived(
    String planId,
    bool archived, {
    DateTime? now,
  }) => _serialize(() async {
    final idx = _plans.indexWhere((p) => p.id == planId);
    if (idx < 0) return null;
    final updated = _plans[idx].copyWith(
      archived: archived,
      revisionSummary: archived ? '归档计划' : '恢复计划',
      now: now,
    );
    _plans[idx] = updated;
    await _persist();
    notifyListeners();
    return updated;
  });

  Future<void> deletePlan(String planId) => _serialize(() async {
    _plans.removeWhere((p) => p.id == planId);
    await _persist();
    notifyListeners();
  });
}
