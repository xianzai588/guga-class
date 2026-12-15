part of 'cards.dart';

String _timeLength(int minutes) => [
  if (minutes >= 60) '${minutes ~/ 60} 小时',
  if (minutes % 60 != 0 || minutes == 0) '${minutes % 60} 分钟',
].join(' ');

String _md(String day) {
  final d = DateTime.parse(day);
  return '${d.month}月${d.day}日';
}

class FreeTimeCard extends StatefulWidget {
  const FreeTimeCard(
    this.spec, {
    super.key,
    this.initial,
    this.onChange,
    this.actions = const GugaCardActions(),
  });
  final FreeTimeCardSpec spec;
  final GugaCardActions actions;
  final AvailabilitySelection? initial;
  final ValueChanged<AvailabilitySelection>? onChange;

  @override
  State<FreeTimeCard> createState() => _FreeTimeCardState();
}

class _FreeTimeCardState extends State<FreeTimeCard> {
  late int minutes = widget.initial?.minutes ?? widget.spec.minMinutes;
  late FreePeriod period = widget.initial?.period ?? widget.spec.options.period;
  late String? day = widget.initial?.date, start = widget.initial?.start;
  bool previewing = false;

  void update({int? minimum, FreePeriod? filter, String? date, String? clock}) {
    setState(() {
      minutes = minimum ?? minutes;
      period = filter ?? period;
      day = date ?? day;
      start = clock;
    });
    final chosen = selection(widget.spec.matching(minutes, period));
    widget.onChange?.call((
      minutes: minutes,
      period: period,
      date: chosen?.date,
      start: chosen?.start,
    ));
  }

  FreeSlotEntry? selection(List<FreeSlotEntry> slots) =>
      slots.where((s) => s.date == day && s.start == start).firstOrNull ??
      slots.where((s) => s.date == day).firstOrNull ??
      slots.firstOrNull;

  Future<void> preview() async {
    if (previewing) return;
    final slot = selection(widget.spec.matching(minutes, period));
    if (slot == null) return;
    if (widget.actions.onPlanFreeSlot case final select?) {
      select(slot);
      return;
    }
    setState(() => previewing = true);
    try {
      await widget.actions.onSaveStudyPlan?.call(slot.draft(minutes));
    } finally {
      if (mounted) setState(() => previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final ios = IosColors.of(context);
    final accent = gugaTextColor('blue', dark: ios.dark);
    final slots = spec.matching(minutes, period);
    final byDay = <String, List<FreeSlotEntry>>{
      for (final d in spec.gaps.keys) d: [],
    };
    var total = 0;
    for (final slot in slots) {
      total += slot.minutes;
      byDay[slot.date]!.add(slot);
    }
    final view = spec.layout(slots);
    final selected = selection(slots);
    final visible = view == AvailabilityView.list || selected == null
        ? slots
        : byDay[selected.date]!;
    final count = byDay.values.where((s) => s.isNotEmpty).length;
    final caption = TextStyle(fontSize: 12, color: ios.secondary);
    final action = widget.actions;
    final available =
        action.onSaveStudyPlan != null || action.onPlanFreeSlot != null;
    final range = spec.from == spec.to
        ? _md(spec.from)
        : '${_md(spec.from)} – ${_md(spec.to)}';
    return _CardShell(
      icon: Icons.schedule_rounded,
      title: spec.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(range, style: caption),
              Text('范围 08:00–22:00', style: caption),
            ],
          ),
          for (final section in spec.options.sections)
            switch (section) {
              AvailabilitySection.summary => Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _timeLength(total),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '$count 天',
                      style: TextStyle(fontSize: 14, color: ios.secondary),
                    ),
                    if (view == AvailabilityView.hours &&
                        slots.length == count &&
                        slots.every((s) => s.minutes == slots.first.minutes))
                      Text(
                        '每天 ${_timeLength(slots.first.minutes)}',
                        style: caption,
                      ),
                    if (slots.length > count)
                      Text(
                        '${slots.length} 段',
                        style: TextStyle(fontSize: 14, color: ios.secondary),
                      ),
                  ],
                ),
              ),
              AvailabilitySection.chart
                  when view != AvailabilityView.list && selected != null =>
                _AvailabilityChart(
                  days: byDay,
                  selected: selected.date,
                  view: view,
                  onSelect: (date) => update(date: date),
                ),
              AvailabilitySection.filters => _filters(ios),
              _ => const SizedBox.shrink(),
            },
          Divider(height: 16, thickness: .6, color: ios.separator),
          if (selected == null) ...[
            Text(
              '这段时间没有符合条件的空档',
              style: TextStyle(color: ios.secondary, fontSize: 14),
            ),
            if (minutes != 15 || period != FreePeriod.all)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => update(minimum: 15, filter: FreePeriod.all),
                  child: const Text('查看全部时段 · 15 分钟起'),
                ),
              ),
          ] else ...[
            for (final slot in visible)
              _slot(slot, selected == slot, visible.length > 1, accent),
            if (available) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: previewing ? null : preview,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  side: BorderSide(color: ios.separator),
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: action.onPlanFreeSlot == null
                    ? const Icon(Icons.add_rounded, size: 19)
                    : null,
                label: Text(
                  action.onPlanFreeSlot == null ? '安排复习计划' : '+ 复习计划',
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _slot(FreeSlotEntry slot, bool selected, bool multiple, Color accent) {
    final row = Wrap(
      spacing: 9,
      runSpacing: 2,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Text(
          _shortDate(slot.date),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        Text(
          '${slot.start}–${slot.end}',
          style: const TextStyle(
            fontSize: 14,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    if (!multiple) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: row,
      );
    }
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: () => update(date: slot.date, clock: slot.start),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(child: row),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 20,
                color: selected ? accent : IosColors.of(context).chevron,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filters(IosColors ios) {
    Widget step(int delta) => IconButton(
      tooltip: delta < 0 ? '减少 15 分钟' : '增加 15 分钟',
      onPressed: (delta < 0 ? minutes <= 15 : minutes >= 840)
          ? null
          : () => update(minimum: (minutes + delta).clamp(15, 840)),
      icon: Icon(
        delta < 0 ? Icons.remove_rounded : Icons.add_rounded,
        size: 19,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              const Text(
                '最短连续时间',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
              Text(
                _timeLength(minutes),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Row(
            children: [
              step(-15),
              Expanded(
                child: SliderTheme(
                  data: gugaSliderTheme(context),
                  child: Semantics(
                    label: '最短连续时间',
                    child: Slider(
                      key: const ValueKey('availability-minutes'),
                      min: 15,
                      max: 840,
                      divisions: 55,
                      value: minutes.toDouble(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      semanticFormatterCallback: (v) => _timeLength(v.round()),
                      onChanged: (v) => update(minimum: v.round()),
                    ),
                  ),
                ),
              ),
              step(15),
            ],
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: ios.fill,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                children: [
                  for (final part in FreePeriod.values)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: part == period,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => update(filter: part),
                          child: AnimatedContainer(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 150),
                            constraints: const BoxConstraints(minHeight: 42),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: part == period ? ios.cell : null,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              part.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: part == period
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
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

class _AvailabilityChart extends StatelessWidget {
  const _AvailabilityChart({
    required this.days,
    required this.selected,
    required this.view,
    required this.onSelect,
  });
  final Map<String, List<FreeSlotEntry>> days;
  final String selected;
  final AvailabilityView view;
  final ValueChanged<String> onSelect;
  int duration(String date) => days[date]!.fold(0, (n, s) => n + s.minutes);

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = gugaSeriesColor('blue', dark: ios.dark);
    final dates = days.keys.toList();
    final page = dates.indexOf(selected) ~/ 7;
    final week = dates.skip(page * 7).take(7).toList();
    final hours = view == AvailabilityView.hours;
    final font = TextStyle(color: ios.secondary, fontSize: 12);
    final start = dates.indexOf(week.first);
    final earlier = dates
        .take(start)
        .where((d) => days[d]!.isNotEmpty)
        .lastOrNull;
    final later = dates
        .skip(start + 7)
        .where((d) => days[d]!.isNotEmpty)
        .firstOrNull;
    Widget button(String date) {
      final available = duration(date);
      final active = date == selected;
      final tint = active ? accent : accent.withValues(alpha: .45);
      final wd = timetableWeekdayNames[DateTime.parse(date).weekday - 1];
      final label = Text(
        '周$wd',
        style: font.copyWith(
          fontWeight: active ? FontWeight.w700 : FontWeight.w400,
          color: active ? accent : null,
        ),
      );
      return Semantics(
        selected: active,
        button: true,
        enabled: available > 0,
        excludeSemantics: true,
        label: '${_shortDate(date)}，空闲${_timeLength(available)}',
        onTap: available > 0 ? () => onSelect(date) : null,
        child: InkWell(
          key: ValueKey('availability-day-$date'),
          borderRadius: BorderRadius.circular(10),
          onTap: available > 0 ? () => onSelect(date) : null,
          child: hours
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Container(
                        height: 66,
                        width: 22,
                        alignment: Alignment.bottomCenter,
                        decoration: BoxDecoration(
                          color: ios.fill,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          width: 22,
                          height: math.max(2, 66 * available / 840),
                          decoration: BoxDecoration(
                            color: available == 0 ? ios.fill : tint,
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      label,
                    ],
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      SizedBox(width: 48, child: label),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, box) => SizedBox(
                            height: 14,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: ios.fill,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                                for (final s in days[date]!)
                                  Positioned(
                                    top: 0,
                                    bottom: 0,
                                    left:
                                        box.maxWidth *
                                        (s.startMinute - 480) /
                                        840,
                                    width: box.maxWidth * s.minutes / 840,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: tint,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        key: ValueKey('availability-${view.name}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dates.length > 7)
            Row(
              children: [
                IconButton(
                  tooltip: '上一组日期',
                  onPressed: earlier == null ? null : () => onSelect(earlier),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${_md(week.first)} – ${_md(week.last)}',
                    style: font,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: '下一组日期',
                  onPressed: later == null ? null : () => onSelect(later),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          if (hours)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final d in week) Expanded(child: button(d))],
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(18),
                child: Stack(
                  children: [
                    for (final t in [8, 12, 18, 22])
                      Align(
                        alignment: Alignment((t - 8) / 7 - 1, 0),
                        child: Text(t.toString().padLeft(2, '0'), style: font),
                      ),
                  ],
                ),
              ),
            ),
            for (final d in week) button(d),
          ],
        ],
      ),
    );
  }
}
