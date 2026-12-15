import 'package:flutter/material.dart';

import '../../../ios.dart';
import '../../workspaces/workspace.dart';
import '../components/card_model.dart';
import 'study_plan_model.dart';

StudyPlan draftStudyPlan(
  StudyPlanCardSpec card,
  String workspaceId, {
  String? origin,
  List<String> sourceUrls = const [],
}) {
  final today = calendarDate(DateTime.now());
  final dates = [
    for (final it in card.items)
      if (it.date != null) it.date!,
  ]..sort();
  return StudyPlan.create(
    workspaceId: workspaceId,
    origin: origin,
    sourceUrls: sourceUrls,
    title: card.title,
    startDate: dates.firstOrNull ?? today,
    endDate: dates.lastOrNull ?? today,
    tasks: [
      for (final it in card.items)
        StudyTask.create(
          subject: it.subject,
          title: it.task,
          date: it.date,
          start: it.start,
          end: it.end,
          plannedMinutes: it.minutes,
        ),
    ],
  );
}

/// 预览只编辑不可变草稿。点确认才把同一份草稿返回调用方，组件无法写入存储。
class StudyPlanPreview extends StatefulWidget {
  const StudyPlanPreview({
    super.key,
    required this.plan,
    required this.workspace,
    required this.revision,
    required this.allowSave,
  });

  final StudyPlan plan;
  final WorkspaceStore workspace;
  final int revision;
  final bool allowSave;

  @override
  State<StudyPlanPreview> createState() => _StudyPlanPreviewState();
}

class _StudyPlanPreviewState extends State<StudyPlanPreview> {
  late StudyPlan draft = widget.plan;
  bool confirming = false;

  void confirmOnce() {
    if (confirming || !widget.allowSave || !ModalRoute.of(context)!.isCurrent) {
      return;
    }
    confirming = true;
    Navigator.pop(context, draft);
  }

  String clock(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  int? minute(String? time) {
    if (time == null) return null;
    final parts = time.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts.first), m = int.tryParse(parts.last);
    return h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59
        ? null
        : h * 60 + m;
  }

  void change(int i, {int? start, int? duration, int days = 0}) {
    final t = draft.tasks[i];
    final date = DateTime.parse(t.date ?? draft.startDate);
    final day = calendarDate(DateTime(date.year, date.month, date.day + days));
    final from = start ?? minute(t.start);
    final minutes = duration ?? t.plannedMinutes;
    final tasks = [...draft.tasks];
    tasks[i] = t.copyWith(
      date: day,
      start: from != null ? clock(from) : null,
      end: from != null ? clock(from + minutes) : null,
      plannedMinutes: minutes,
    );
    final dates = tasks.map((t) => t.date).whereType<String>().toList()..sort();
    setState(
      () => draft = draft.copyWith(
        tasks: tasks,
        startDate: dates.first,
        endDate: dates.last,
      ),
    );
  }

  Widget task(int i) {
    final t = draft.tasks[i];
    final start = minute(t.start);
    final length = t.plannedMinutes;
    // 整组换行，日期和时间的前后按钮始终紧邻对应读数。
    Widget adjustment(Widget before, String value, Widget after) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        before,
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 100),
            child: Text(value, textAlign: TextAlign.center),
          ),
        ),
        after,
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.subject, style: Theme.of(context).textTheme.titleSmall),
          if (t.title != t.subject) Text(t.title),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              adjustment(
                IconButton(
                  tooltip: '提前一天',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => change(i, days: -1),
                ),
                t.date ?? '未排日期',
                IconButton(
                  tooltip: '推后一天',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => change(i, days: 1),
                ),
              ),
              if (start != null)
                adjustment(
                  IconButton(
                    tooltip: '提前 15 分钟',
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                    onPressed: start >= 15 && start - 15 + length < 1440
                        ? () => change(i, start: start - 15)
                        : null,
                  ),
                  '${t.start}–${t.end}',
                  IconButton(
                    tooltip: '推后 15 分钟',
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    onPressed: start + length + 15 < 1440
                        ? () => change(i, start: start + 15)
                        : null,
                  ),
                )
              else
                TextButton(
                  onPressed: () => change(i, start: 540),
                  child: const Text('从 09:00 开始安排'),
                ),
              PopupMenuButton<int>(
                tooltip: '调整时长',
                onSelected: (duration) => change(i, duration: duration),
                itemBuilder: (_) => [
                  for (final m in [15, 30, 45, 60, 90, 120, 150, 180])
                    if (start == null || start + m < 1440)
                      PopupMenuItem(value: m, child: Text('$m 分钟')),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text('$length 分钟')),
                      const Icon(Icons.expand_more_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final term = widget.workspace.book.active;
      final stale =
          widget.workspace.revision != widget.revision ||
          term.id != draft.workspaceId;
      final conflicts = stale
          ? <StudyPlanConflict>[]
          : detectStudyPlanConflicts(draft, term);
      final untimed = draft.tasks
          .where((t) => t.start == null || t.date == null)
          .length;
      final canSave =
          widget.allowSave && !stale && untimed == 0 && conflicts.isEmpty;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '预览与调整',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭预览',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(
                '${draft.title} · ${draft.tasks.length} 项 · 共 ${draft.totalPlannedMinutes} 分钟',
                style: TextStyle(color: IosColors.of(context).secondary),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemBuilder: (_, i) => task(i),
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemCount: draft.tasks.length,
                ),
              ),
              if (stale || conflicts.isNotEmpty)
                Text(
                  stale
                      ? '课表已变化，请关闭预览后重新核对。'
                      : '有 ${conflicts.length} 处冲突。 ${conflicts.first.description}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else
                Text(
                  untimed > 0
                      ? '还有 $untimed 项未排定时段，请补齐后保存。'
                      : '已核对课表、考试和计划内时段，未发现冲突。',
                ),
              const SizedBox(height: 12),
              if (widget.allowSave)
                FilledButton(
                  onPressed: canSave ? confirmOnce : null,
                  child: const Text('确认保存计划'),
                )
              else
                const Text('临时对话仅供预览，关闭后不保存。'),
            ],
          ),
        ),
      );
    },
  );
}
