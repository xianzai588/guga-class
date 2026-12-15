import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ios.dart';
import '../../workspaces/workspace.dart';
import '../components/card_model.dart';
import '../tools.dart' show clockMinutes, slotClock;
import 'study_plan_model.dart';

StudyPlan draftStudyPlan(
  StudyPlanCardSpec card,
  String workspaceId, {
  String? origin,
  List<String> sourceUrls = const [],
}) {
  final today = calendarDate(schoolToday());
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
    this.previewOnly = false,
    this.validFor,
  });

  final StudyPlan plan;
  final WorkspaceStore workspace;
  final int revision;
  final bool allowSave;
  final bool previewOnly;
  final Duration? validFor;

  @override
  State<StudyPlanPreview> createState() => _StudyPlanPreviewState();
}

class _StudyPlanPreviewState extends State<StudyPlanPreview> {
  late StudyPlan draft = widget.plan;
  bool confirming = false;
  bool expired = false;
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    if (widget.validFor case final duration?) {
      _expiry = Timer(duration, () => setState(() => expired = true));
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void confirmOnce() {
    if (expired ||
        confirming ||
        !widget.allowSave ||
        !ModalRoute.of(context)!.isCurrent) {
      return;
    }
    confirming = true;
    Navigator.pop(context, draft);
  }

  void change(int i, {int? start, int? duration, int days = 0}) {
    final t = draft.tasks[i];
    final date = DateTime.parse(t.date ?? draft.startDate);
    final day = calendarDate(DateTime(date.year, date.month, date.day + days));
    final from = start ?? clockMinutes(t.start);
    final minutes = duration ?? t.plannedMinutes;
    final tasks = [...draft.tasks];
    tasks[i] = t.copyWith(
      date: day,
      start: from != null ? slotClock(from) : null,
      end: from != null ? slotClock(from + minutes) : null,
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
    final start = clockMinutes(t.start);
    final length = t.plannedMinutes;
    final ios = IosColors.of(context);
    final caption = TextStyle(fontSize: 14, color: ios.secondary);
    const valueStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final date = DateTime.tryParse(t.date ?? '');
    final dateText = date == null
        ? '未排日期'
        : '${date.month}月${date.day}日 周${'一二三四五六日'[date.weekday - 1]}';
    Widget adjust(
      String label,
      String value,
      Widget before,
      Widget after, {
      String? tooltip,
    }) {
      final group = Row(
        children: [
          before,
          Expanded(
            child: Text(value, style: valueStyle, textAlign: TextAlign.center),
          ),
          after,
        ],
      );
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Text(label, style: caption),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(
                      228.0,
                      MediaQuery.textScalerOf(context).scale(130) + 96,
                    ),
                  ),
                  child: tooltip == null
                      ? group
                      : Tooltip(message: tooltip, child: group),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 14),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                t.subject,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (t.title != t.subject) Text(t.title, style: caption),
            ],
          ),
        ),
        Divider(height: 1, thickness: .7, color: ios.separator),
        adjust(
          '日期',
          dateText,
          IconButton(
            tooltip: '提前一天',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => change(i, days: -1),
          ),
          IconButton(
            tooltip: '推后一天',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () => change(i, days: 1),
          ),
          tooltip: t.date,
        ),
        if (start != null)
          adjust(
            '时间',
            '${t.start}–${t.end}',
            IconButton(
              tooltip: '提前 15 分钟',
              icon: const Icon(Icons.remove_rounded),
              onPressed: start >= 15 && start - 15 + length < 1440
                  ? () => change(i, start: start - 15)
                  : null,
            ),
            IconButton(
              tooltip: '推后 15 分钟',
              icon: const Icon(Icons.add_rounded),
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
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Text('时长', style: caption),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: PopupMenuButton<int>(
                    tooltip: '调整时长',
                    onSelected: (duration) => change(i, duration: duration),
                    itemBuilder: (_) => [
                      for (final m in [15, 30, 45, 60, 90, 120, 150, 180])
                        if (start == null || start + m < 1440)
                          PopupMenuItem(value: m, child: Text('$m 分钟')),
                    ],
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text('$length 分钟', style: valueStyle),
                          ),
                          SizedBox(
                            width: 48,
                            child: Icon(
                              Icons.expand_more_rounded,
                              color: ios.secondary,
                              size: 21,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final term = widget.workspace.book.active;
      final stale =
          expired ||
          widget.workspace.revision != widget.revision ||
          term.id != draft.workspaceId;
      final conflicts = stale
          ? <StudyPlanConflict>[]
          : detectStudyPlanConflicts(draft, term);
      final untimed = draft.tasks
          .where((t) => t.start == null || t.date == null || t.end == null)
          .length;
      final canSave =
          widget.allowSave &&
          draft.tasks.isNotEmpty &&
          !stale &&
          untimed == 0 &&
          conflicts.isEmpty;
      final ios = IosColors.of(context);
      final issue = stale || conflicts.isNotEmpty || untimed > 0;
      final status = expired
          ? '预览已过期，请关闭后重新预览。'
          : stale
          ? '课表已变化，请关闭预览后重新核对。'
          : conflicts.isNotEmpty
          ? '有 ${conflicts.length} 处冲突。 ${conflicts.first.description}'
          : untimed > 0
          ? '还有 $untimed 项未排定时段，请补齐后保存。'
          : '与课程、考试和计划无冲突';
      final accent = ios.dark
          ? const Color(0xff91b9ff)
          : const Color(0xff326be2);
      final error = Theme.of(context).colorScheme.error;
      return Material(
        color: ios.dark ? const Color(0xff1c1e22) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 9, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 37,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ios.separator,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '预览与调整',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭预览',
                      icon: const Icon(Icons.close_rounded),
                      color: ios.secondary,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                if (draft.tasks.length > 1 || draft.title != '复习计划')
                  Text(
                    '${draft.title} · ${draft.tasks.length} 项 · 共 ${draft.totalPlannedMinutes} 分钟',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: ios.secondary),
                  ),
                Flexible(
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemBuilder: (_, i) => task(i),
                    separatorBuilder: (_, _) =>
                        Divider(height: 16, color: ios.separator),
                    itemCount: draft.tasks.length,
                  ),
                ),
                Divider(height: 1, thickness: .7, color: ios.separator),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      Icon(
                        issue
                            ? Icons.info_outline_rounded
                            : Icons.check_rounded,
                        size: 18,
                        color: issue
                            ? error
                            : ios.dark
                            ? const Color(0xff82d4a7)
                            : const Color(0xff218156),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          status,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: issue ? error : ios.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.allowSave)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                      backgroundColor: accent,
                      foregroundColor: ios.dark
                          ? const Color(0xff10294f)
                          : Colors.white,
                      textStyle: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    onPressed: canSave ? confirmOnce : null,
                    child: const Text('确认保存计划'),
                  )
                else
                  Text(
                    widget.previewOnly ? '仅供预览，关闭后不保存。' : '临时对话仅供预览，关闭后不保存。',
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
