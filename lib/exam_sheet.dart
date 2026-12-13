import 'package:flutter/material.dart';
import 'package:timetable/timetable.dart';

import 'features/workspaces/workspace.dart';
import 'glass_dock.dart';
import 'ios.dart';

/// iOS 卡片式的添加 / 编辑考试：取消 · 标题 · 保存，支持从已有课程快速点选科目名。
Future<void> showExamSheet(
  BuildContext context, {
  LocalExam? exam,
  DateTime? initialDay,
  required List<String> courseNames,
  required Future<void> Function(LocalExam saved) onSave,
  Future<void> Function(String id)? onDelete,
  VoidCallback? onAiImport,
}) => showModalBottomSheet<void>(
  context: context,
  sheetAnimationStyle: iosSheetAnimation,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: IosColors.of(context).page,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
  ),
  builder: (_) => _ExamSheet(
    exam: exam,
    initialDay: initialDay,
    courseNames: courseNames,
    onSave: onSave,
    onDelete: onDelete,
    onAiImport: onAiImport,
  ),
);

/// 查看全部考试记录（含已结束考试）的底部面板。
Future<void> showExamHistorySheet(
  BuildContext context, {
  required WorkspaceStore store,
  required void Function(LocalExam? exam) onEdit,
  VoidCallback? onAiImport,
}) => showModalBottomSheet<void>(
  context: context,
  sheetAnimationStyle: iosSheetAnimation,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: IosColors.of(context).page,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
  ),
  builder: (sheetContext) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final now = DateTime.now(), today = schoolToday(now);
      final term = store.book.active;
      final upcoming = term.upcomingExams(now, withinDays: 3650);
      final finished = term.finishedExams(now);
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .72,
        minChildSize: .45,
        maxChildSize: .92,
        builder: (context, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '本学期考试',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      onEdit(null);
                    },
                    child: const Text('添加'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('完成'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: controller,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 24,
                ),
                children: [
                  if (upcoming.isEmpty && finished.isEmpty)
                    IosGroup(
                      footer: '可以手动添加考试，或用 AI 识别考表截图与通知。',
                      children: [
                        IosRow(
                          icon: Icons.add_rounded,
                          tint: scheme.primary,
                          title: '添加一场考试',
                          chevron: true,
                          onTap: () {
                            Navigator.pop(sheetContext);
                            onEdit(null);
                          },
                        ),
                        if (onAiImport != null)
                          IosRow(
                            icon: Icons.auto_awesome_outlined,
                            tint: const Color(0xFFAF52DE),
                            title: '咕嘎 AI',
                            chevron: true,
                            onTap: () {
                              Navigator.pop(sheetContext);
                              onAiImport();
                            },
                          ),
                      ],
                    ),
                  if (upcoming.isNotEmpty)
                    IosGroup(
                      header: '待考 · ${upcoming.length} 场',
                      children: [
                        for (final e in upcoming)
                          _ExamHistoryRow(
                            exam: e,
                            today: today,
                            ended: false,
                            onTap: () {
                              Navigator.pop(sheetContext);
                              onEdit(e);
                            },
                          ),
                      ],
                    ),
                  if (finished.isNotEmpty)
                    IosGroup(
                      header: '已结束 · ${finished.length} 场',
                      footer: '已结束的考试会保留在当前课表记录中，不会占据首页倒计时。',
                      children: [
                        for (final e in finished)
                          _ExamHistoryRow(
                            exam: e,
                            today: today,
                            ended: true,
                            onTap: () {
                              Navigator.pop(sheetContext);
                              onEdit(e);
                            },
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  ),
);

class _ExamHistoryRow extends StatelessWidget {
  const _ExamHistoryRow({
    required this.exam,
    required this.today,
    required this.ended,
    required this.onTap,
  });
  final LocalExam exam;
  final DateTime today;
  final bool ended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context), scheme = Theme.of(context).colorScheme;
    final days = exam.daysUntil(today);
    final badge = ended
        ? '已结束'
        : days <= 0
        ? '今天'
        : days == 1
        ? '明天'
        : '$days 天后';
    final sub = [
      '${exam.date} ${exam.start}–${exam.end}',
      if (exam.location.isNotEmpty) exam.location,
      if (exam.seat.isNotEmpty) exam.seat,
    ].join(' · ');
    return Opacity(
      opacity: ended ? .62 : 1,
      child: IosRow(
        title: exam.name,
        subtitle: sub,
        trailing: Text(
          badge,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: ended
                ? ios.secondary
                : days <= 7
                ? scheme.primary
                : ios.secondary,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _ExamSheet extends StatefulWidget {
  const _ExamSheet({
    required this.exam,
    required this.initialDay,
    required this.courseNames,
    required this.onSave,
    required this.onDelete,
    required this.onAiImport,
  });

  final LocalExam? exam;
  final DateTime? initialDay;
  final List<String> courseNames;
  final Future<void> Function(LocalExam saved) onSave;
  final Future<void> Function(String id)? onDelete;
  final VoidCallback? onAiImport;

  @override
  State<_ExamSheet> createState() => _ExamSheetState();
}

class _ExamSheetState extends State<_ExamSheet> {
  late final name = TextEditingController(text: widget.exam?.name ?? '');
  late final location = TextEditingController(
    text: widget.exam?.location ?? '',
  );
  late final seat = TextEditingController(text: widget.exam?.seat ?? '');
  late final note = TextEditingController(text: widget.exam?.note ?? '');
  late DateTime date;
  late TimeOfDay start;
  late TimeOfDay end;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.exam;
    final base = e?.parsedDate ?? widget.initialDay ?? schoolToday();
    date = DateTime(base.year, base.month, base.day);
    start = _parseTime(e?.start) ?? const TimeOfDay(hour: 9, minute: 0);
    end = _parseTime(e?.end) ?? const TimeOfDay(hour: 11, minute: 0);
  }

  @override
  void dispose() {
    name.dispose();
    location.dispose();
    seat.dispose();
    note.dispose();
    super.dispose();
  }

  static TimeOfDay? _parseTime(String? s) {
    if (s == null) return null;
    final parts = s.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  static String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  int get _startMinutes => start.hour * 60 + start.minute;
  int get _endMinutes => end.hour * 60 + end.minute;

  Future<void> pickDate() async {
    final today = schoolToday();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(today.year - 1, 1, 1),
      lastDate: DateTime(today.year + 2, 12, 31),
      currentDate: today,
      locale: const Locale('zh', 'CN'),
    );
    if (mounted && picked != null) {
      setState(() => date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> pickTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? start : end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (isStart) {
        start = picked;
        if (_endMinutes <= _startMinutes) {
          final next = (_startMinutes + 120).clamp(0, 23 * 60 + 59);
          end = TimeOfDay(hour: next ~/ 60, minute: next % 60);
        }
      } else {
        end = picked;
      }
    });
  }

  Future<void> save() async {
    final trimmed = name.text.trim();
    if (trimmed.isEmpty) {
      showDockToast(context, '请先填写考试科目');
      return;
    }
    if (_endMinutes < _startMinutes) {
      showDockToast(context, '结束时间不能早于开始时间');
      return;
    }
    setState(() => saving = true);
    final saved = LocalExam(
      id: widget.exam?.id ?? localId(),
      name: trimmed,
      date: calendarDate(date),
      start: _formatTime(start),
      end: _formatTime(end),
      location: location.text.trim(),
      seat: seat.text.trim(),
      note: note.text.trim(),
    );
    try {
      await widget.onSave(saved);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> remove() async {
    final id = widget.exam?.id;
    final onDelete = widget.onDelete;
    if (id == null || onDelete == null) return;
    setState(() => saving = true);
    try {
      await onDelete(id);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context), scheme = Theme.of(context).colorScheme;
    final editing = widget.exam != null;
    final weekday = '周${timetableWeekdayNames[date.weekday - 1]}';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .82,
        minChildSize: .55,
        maxChildSize: .94,
        builder: (context, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
              child: Row(
                children: [
                  TextButton(
                    onPressed: saving ? null : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  Expanded(
                    child: Text(
                      editing ? '编辑考试' : '添加考试',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: saving ? null : save,
                    child: Text(
                      saving ? '保存中…' : '保存',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: controller,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 24,
                ),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  if (!editing && widget.onAiImport != null)
                    IosGroup(
                      children: [
                        IosRow(
                          icon: Icons.auto_awesome_outlined,
                          tint: const Color(0xFFAF52DE),
                          title: '咕嘎 AI',
                          subtitle: '批量识别多场考试的时间、考场与座位号',
                          chevron: true,
                          onTap: () {
                            Navigator.pop(context);
                            widget.onAiImport!();
                          },
                        ),
                      ],
                    ),
                  IosGroup(
                    header: '科目',
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: TextField(
                          key: const ValueKey('guga-exam-name'),
                          controller: name,
                          textInputAction: TextInputAction.next,
                          style: const TextStyle(fontSize: 16),
                          decoration: InputDecoration.collapsed(
                            hintText: '考试科目名称，例如：数字图像处理',
                            hintStyle: TextStyle(color: ios.secondary),
                          ),
                        ),
                      ),
                      if (widget.courseNames.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                          child: SizedBox(
                            height: 32,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: widget.courseNames.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, i) {
                                final item = widget.courseNames[i];
                                return ActionChip(
                                  label: Text(
                                    item,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      setState(() => name.text = item),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                  IosGroup(
                    header: '时间',
                    children: [
                      IosRow(
                        icon: Icons.calendar_today_rounded,
                        tint: scheme.primary,
                        title: '考试日期',
                        value: '${date.year}年${date.month}月${date.day}日 $weekday',
                        chevron: true,
                        onTap: pickDate,
                      ),
                      IosRow(
                        icon: Icons.schedule_rounded,
                        tint: const Color(0xFF34C759),
                        title: '开始时间',
                        value: _formatTime(start),
                        chevron: true,
                        onTap: () => pickTime(isStart: true),
                      ),
                      IosRow(
                        icon: Icons.timelapse_rounded,
                        tint: const Color(0xFFFF9500),
                        title: '结束时间',
                        value: _formatTime(end),
                        chevron: true,
                        onTap: () => pickTime(isStart: false),
                      ),
                    ],
                  ),
                  IosGroup(
                    header: '考场与备注（可选）',
                    children: [
                      _FieldRow(
                        label: '考场',
                        hint: '例如 XX-430',
                        controller: location,
                      ),
                      _FieldRow(
                        label: '座位号',
                        hint: '例如 24号',
                        controller: seat,
                      ),
                      _FieldRow(
                        label: '备注',
                        hint: '例如 开卷、带计算器',
                        controller: note,
                      ),
                    ],
                  ),
                  if (editing && widget.onDelete != null)
                    IosGroup(
                      children: [
                        IosRow(
                          title: '删除这场考试',
                          titleColor: scheme.error,
                          chevron: false,
                          onTap: saving ? null : remove,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.label,
    required this.hint,
    required this.controller,
  });
  final String label, hint;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              style: const TextStyle(fontSize: 15.5),
              decoration: InputDecoration.collapsed(
                hintText: hint,
                hintStyle: TextStyle(color: ios.secondary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
