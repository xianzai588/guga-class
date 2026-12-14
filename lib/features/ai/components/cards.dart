import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:timetable/timetable.dart';

import '../../../ios.dart';
import '../../workspaces/workspace.dart';
import 'card_model.dart';
import 'card_state.dart';

class GugaCardActions {
  const GugaCardActions({
    this.onPlanFreeSlot,
    this.onOpenExam,
    this.onOpenSchedule,
    this.onSaveStudyPlan,
    this.planButton = '保存计划',
    this.onReplanStudyPlan,
  });

  final void Function(FreeSlotEntry slot)? onPlanFreeSlot;
  final void Function(LocalExam exam)? onOpenExam;
  final void Function(String date)? onOpenSchedule;
  final FutureOr<bool> Function(StudyPlanCardSpec spec)? onSaveStudyPlan;
  final String planButton;
  final void Function(StudyPlanCardSpec spec)? onReplanStudyPlan;
}

String _shortDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final wd = timetableWeekdayNames[d.weekday - 1];
  return '${d.month}月${d.day}日 周$wd';
}

String _durationLabel(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h > 0 && m > 0) return '${h}h${m}m';
  if (h > 0) return '${h}h';
  return '${m}m';
}

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.icon,
    required this.title,
    this.trailing,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: ios.dark ? ios.cell : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ios.separator, width: .6),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: ink),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class FreeTimeCard extends StatelessWidget {
  const FreeTimeCard(
    this.spec, {
    super.key,
    this.actions = const GugaCardActions(),
  });

  final FreeTimeCardSpec spec;
  final GugaCardActions actions;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return _CardShell(
      icon: Icons.schedule_rounded,
      title: spec.title,
      trailing: Text(
        '08:00–22:00',
        style: TextStyle(fontSize: 11.5, color: ios.secondary),
      ),
      child: spec.slots.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '该时段没有满足条件（≥ ${_durationLabel(spec.minMinutes)}）的空闲空档',
                style: TextStyle(fontSize: 13.5, color: ios.secondary),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, slot) in spec.slots.indexed) ...[
                  if (i > 0)
                    Divider(height: .5, thickness: .5, color: ios.separator),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: actions.onPlanFreeSlot == null
                        ? null
                        : () => actions.onPlanFreeSlot!(slot),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _shortDate(slot.date),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${slot.start}–${slot.end} · ${_durationLabel(slot.minutes)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: ios.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (actions.onPlanFreeSlot != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '+ 复习计划',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class ExamCountdownCard extends StatelessWidget {
  const ExamCountdownCard(
    this.spec, {
    super.key,
    this.actions = const GugaCardActions(),
  });

  final ExamCountdownCardSpec spec;
  final GugaCardActions actions;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final red = ios.dark ? const Color(0xffff453a) : const Color(0xffd70015);
    final amber = ios.dark ? const Color(0xffff9f0a) : const Color(0xffc96f00);

    return _CardShell(
      icon: Icons.event_note_outlined,
      title: spec.title,
      trailing: Text(
        '${spec.exams.length} 场',
        style: TextStyle(fontSize: 12, color: ios.secondary),
      ),
      child: spec.exams.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '当前范围内没有待考安排',
                style: TextStyle(fontSize: 13.5, color: ios.secondary),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, entry) in spec.exams.indexed) ...[
                  if (i > 0)
                    Divider(height: .5, thickness: .5, color: ios.separator),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: actions.onOpenExam == null
                        ? null
                        : () => actions.onOpenExam!(entry.exam),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.exam.name,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  [
                                    _shortDate(entry.exam.date),
                                    '${entry.exam.start}–${entry.exam.end}',
                                    if (entry.exam.location.trim().isNotEmpty)
                                      entry.exam.location.trim(),
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: ios.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Builder(
                            builder: (_) {
                              final urgent =
                                  entry.ongoing || entry.daysLeft <= 1;
                              final soon = !urgent && entry.daysLeft <= 7;
                              final color = urgent
                                  ? red
                                  : soon
                                  ? amber
                                  : accent;
                              final label = entry.ongoing
                                  ? '考试中'
                                  : entry.daysLeft <= 0
                                  ? '今天'
                                  : entry.daysLeft == 1
                                  ? '明天'
                                  : '${entry.daysLeft} 天';
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: .13),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: color,
                                  ),
                                ),
                              );
                            },
                          ),
                          if (actions.onOpenExam != null)
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: ios.chevron,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class ScheduleCard extends StatelessWidget {
  const ScheduleCard(
    this.spec, {
    super.key,
    this.actions = const GugaCardActions(),
  });

  final ScheduleCardSpec spec;
  final GugaCardActions actions;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final amber = ios.dark ? const Color(0xffff9f0a) : const Color(0xffc96f00);

    return _CardShell(
      icon: Icons.calendar_today_outlined,
      title: spec.title,
      trailing: Text(
        _shortDate(spec.date),
        style: TextStyle(fontSize: 12, color: ios.secondary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (spec.entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '这一天没有课程或考试安排',
                style: TextStyle(fontSize: 13.5, color: ios.secondary),
              ),
            )
          else
            for (final (i, item) in spec.entries.indexed) ...[
              if (i > 0)
                Divider(height: .5, thickness: .5, color: ios.separator),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.start,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            item.end,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: ios.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 3,
                      height: 30,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: item.isExam ? amber : accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (item.subtitle != null &&
                              item.subtitle!.isNotEmpty)
                            Text(
                              item.subtitle!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ios.secondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          for (final w in spec.conflicts)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '时间冲突 · $w',
                style: TextStyle(fontSize: 12.5, color: amber),
              ),
            ),
          if (actions.onOpenSchedule != null) ...[
            const SizedBox(height: 6),
            Divider(height: .5, thickness: .5, color: ios.separator),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => actions.onOpenSchedule!(spec.date),
              child: Padding(
                padding: const EdgeInsets.only(top: 9, bottom: 2),
                child: Row(
                  children: [
                    Text(
                      '跳到课表',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                    const Spacer(),
                    Icon(Icons.chevron_right_rounded, size: 18, color: accent),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class StudyPlanCard extends StatefulWidget {
  const StudyPlanCard(
    this.spec, {
    super.key,
    required this.state,
    this.actions = const GugaCardActions(),
    this.workspaceId,
    this.sessionId,
    this.messageId,
  });

  final StudyPlanCardSpec spec;
  final CardStateStore state;
  final GugaCardActions actions;
  final String? workspaceId;
  final String? sessionId;
  final String? messageId;

  @override
  State<StudyPlanCard> createState() => _StudyPlanCardState();
}

class _StudyPlanCardState extends State<StudyPlanCard> {
  bool saved = false;
  bool saving = false;

  Future<void> save() async {
    if (saving || saved) return;
    setState(() => saving = true);
    try {
      saved = await widget.actions.onSaveStudyPlan!(widget.spec);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final ink = Theme.of(context).colorScheme.onSurface;
    final paper = ios.dark ? ios.page : Colors.white;
    final amber = ios.dark ? const Color(0xffff9f0a) : const Color(0xffc96f00);

    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final done = widget.spec.items
            .where(
              (it) => widget.state.isCheckedScoped(
                widget.spec.cardKey,
                it.id,
                workspaceId: widget.workspaceId,
                sessionId: widget.sessionId,
                messageId: widget.messageId,
              ),
            )
            .length;
        return _CardShell(
          icon: Icons.menu_book_outlined,
          title: widget.spec.title,
          trailing: Text(
            '$done/${widget.spec.items.length}',
            style: TextStyle(fontSize: 12.5, color: ios.secondary),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, item) in widget.spec.items.indexed) ...[
                if (i > 0)
                  Divider(height: .5, thickness: .5, color: ios.separator),
                Builder(
                  builder: (_) {
                    final checked = widget.state.isCheckedScoped(
                      widget.spec.cardKey,
                      item.id,
                      workspaceId: widget.workspaceId,
                      sessionId: widget.sessionId,
                      messageId: widget.messageId,
                    );
                    final timeText = [
                      if (item.date != null) _shortDate(item.date!),
                      if (item.start != null && item.end != null)
                        '${item.start}–${item.end}',
                      if (item.minutes != null) _durationLabel(item.minutes!),
                    ].join(' · ');
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => widget.state.toggleScoped(
                        widget.spec.cardKey,
                        item.id,
                        workspaceId: widget.workspaceId,
                        sessionId: widget.sessionId,
                        messageId: widget.messageId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                checked
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 21,
                                color: checked ? accent : ios.secondary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.subject,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      decoration: checked
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: checked ? ios.secondary : null,
                                    ),
                                  ),
                                  if (item.task.isNotEmpty &&
                                      item.task != item.subject)
                                    Text(
                                      item.task,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: ios.secondary,
                                      ),
                                    ),
                                  if (timeText.isNotEmpty)
                                    Text(
                                      timeText,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: ios.secondary,
                                      ),
                                    ),
                                  for (final c in item.conflicts)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        '与课表冲突 · $c',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: amber,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
              if (widget.actions.onSaveStudyPlan != null ||
                  widget.actions.onReplanStudyPlan != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (widget.actions.onReplanStudyPlan != null)
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: ios.fill,
                              foregroundColor: ink,
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () =>
                                widget.actions.onReplanStudyPlan!(widget.spec),
                            child: const Text('重新安排'),
                          ),
                        ),
                      ),
                    if (widget.actions.onReplanStudyPlan != null &&
                        widget.actions.onSaveStudyPlan != null)
                      const SizedBox(width: 8),
                    if (widget.actions.onSaveStudyPlan != null)
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: ink,
                              foregroundColor: paper,
                              shape: const StadiumBorder(),
                            ),
                            onPressed: saved || saving ? null : save,
                            child: Text(
                              saved ? '已保存' : widget.actions.planButton,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class ChecklistCard extends StatelessWidget {
  const ChecklistCard(
    this.spec, {
    super.key,
    required this.state,
    this.workspaceId,
    this.sessionId,
    this.messageId,
  });

  final ChecklistCardSpec spec;
  final CardStateStore state;
  final String? workspaceId;
  final String? sessionId;
  final String? messageId;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final done = spec.items
            .where(
              (it) => state.isCheckedScoped(
                spec.cardKey,
                it.id,
                workspaceId: workspaceId,
                sessionId: sessionId,
                messageId: messageId,
              ),
            )
            .length;
        final ratio = spec.items.isEmpty ? 0.0 : done / spec.items.length;
        return _CardShell(
          icon: Icons.checklist_rounded,
          title: spec.title,
          trailing: Text(
            '$done/${spec.items.length}',
            style: TextStyle(fontSize: 12.5, color: ios.secondary),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 5,
                  backgroundColor: ios.fill,
                  color: accent,
                ),
              ),
              const SizedBox(height: 6),
              for (final (i, item) in spec.items.indexed) ...[
                if (i > 0)
                  Divider(height: .5, thickness: .5, color: ios.separator),
                Builder(
                  builder: (_) {
                    final checked = state.isCheckedScoped(
                      spec.cardKey,
                      item.id,
                      workspaceId: workspaceId,
                      sessionId: sessionId,
                      messageId: messageId,
                    );
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => state.toggleScoped(
                        spec.cardKey,
                        item.id,
                        workspaceId: workspaceId,
                        sessionId: sessionId,
                        messageId: messageId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              checked
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 21,
                              color: checked ? accent : ios.secondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.text,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      decoration: checked
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: checked ? ios.secondary : null,
                                    ),
                                  ),
                                  if (item.note != null)
                                    Text(
                                      item.note!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: ios.secondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class ChartCard extends StatelessWidget {
  const ChartCard(this.spec, {super.key});

  final ChartCardSpec spec;

  static const _palette = [
    Color(0xff2f7cf6),
    Color(0xff34c759),
    Color(0xffff9500),
    Color(0xffaf52de),
    Color(0xffff3b30),
    Color(0xff5ac8fa),
    Color(0xff5856d6),
    Color(0xffff2d55),
  ];

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final total = spec.items.fold<int>(0, (sum, e) => sum + e.value);
    final maxVal = spec.items.isEmpty
        ? 1
        : spec.items.map((e) => e.value).reduce(math.max);

    return _CardShell(
      icon: spec.donut ? Icons.donut_large_rounded : Icons.bar_chart_rounded,
      title: spec.title,
      trailing: Text(
        '共 $total ${spec.unit}',
        style: TextStyle(fontSize: 12.5, color: ios.secondary),
      ),
      child: spec.items.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '当前范围没有课时数据',
                style: TextStyle(fontSize: 13.5, color: ios.secondary),
              ),
            )
          : spec.donut
          ? Row(
              children: [
                SizedBox(
                  width: 112,
                  height: 112,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size.square(112),
                        painter: _DonutPainter(
                          values: [for (final e in spec.items) e.value],
                          colors: _palette,
                          track: ios.fill,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            spec.unit,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: ios.secondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, item) in spec.items.take(8).indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: _palette[i % _palette.length],
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              Text(
                                '${item.value}${spec.unit}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: ios.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, item) in spec.items.take(10).indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Text(
                              '${item.value} ${spec.unit}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ios.secondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: maxVal == 0 ? 0 : item.value / maxVal,
                            minHeight: 7,
                            backgroundColor: ios.fill,
                            color: _palette[i % _palette.length],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.values,
    required this.colors,
    required this.track,
  });

  final List<int> values;
  final List<Color> colors;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<int>(0, (s, v) => s + v);
    final rect = Offset.zero & size;
    const stroke = 14.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    final arcRect = rect.deflate(stroke / 2);
    if (total <= 0) {
      canvas.drawArc(arcRect, 0, math.pi * 2, false, paint..color = track);
      return;
    }
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = (values[i] / total) * math.pi * 2;
      if (sweep <= 0) continue;
      canvas.drawArc(
        arcRect,
        start,
        sweep,
        false,
        paint..color = colors[i % colors.length],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values || old.track != track;
}
