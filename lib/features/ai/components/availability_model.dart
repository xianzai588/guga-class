part of 'card_model.dart';

enum FreePeriod {
  all('全部', 480, 1320),
  morning('上午', 480, 720),
  afternoon('下午', 720, 1080),
  evening('晚上', 1080, 1320);

  const FreePeriod(this.label, this.start, this.end);
  final String label;
  final int start, end;
}

enum AvailabilityView { auto, hours, timeline, list }

enum AvailabilitySection { summary, chart, filters }

/// 只接受原生展示选项，始终保留本地筛选器和时段选择。名单外的样式和动作没有执行入口。
class AvailabilityOptions {
  const AvailabilityOptions({
    this.view = AvailabilityView.auto,
    this.period = FreePeriod.all,
    this.sections = AvailabilitySection.values,
  });
  final AvailabilityView view;
  final FreePeriod period;
  final List<AvailabilitySection> sections;

  factory AvailabilityOptions.read(Map data) {
    final sections = data['sections'];
    final known = AvailabilitySection.values.asNameMap();
    return AvailabilityOptions(
      view:
          AvailabilityView.values.asNameMap()[data['view']] ??
          AvailabilityView.auto,
      period: FreePeriod.values.asNameMap()[data['period']] ?? FreePeriod.all,
      sections:
          sections is List &&
              sections.length <= known.length &&
              sections.every(known.containsKey) &&
              sections.toSet().length == sections.length &&
              sections.contains('filters')
          ? [for (final name in sections) known[name]!]
          : AvailabilitySection.values,
    );
  }
}

typedef AvailabilitySelection = ({
  int minutes,
  FreePeriod period,
  String? date,
  String? start,
});

class FreeTimeCardSpec extends GugaCardSpec {
  const FreeTimeCardSpec({
    required super.title,
    required super.cardKey,
    required this.from,
    required this.to,
    required this.minMinutes,
    required this.gaps,
    required this.options,
  }) : super(type: GugaCardType.freeTime);

  final String from, to;
  final int minMinutes;
  final Map<String, List<FreeInterval>> gaps;
  final AvailabilityOptions options;

  List<FreeSlotEntry> get slots => matching(minMinutes, options.period);

  // 保留原始空档的顺序，未达门槛的区间收为零宽，供时间轴原位过渡。
  Iterable<FreeInterval> segments(
    String date,
    int minutes,
    FreePeriod period,
  ) sync* {
    for (final gap in gaps[date]!) {
      final start = gap.start.clamp(period.start, period.end);
      final end = gap.end.clamp(period.start, period.end);
      yield (start: start, end: end - start >= minutes ? end : start);
    }
  }

  List<FreeSlotEntry> matching(int minutes, FreePeriod period) {
    final result = <FreeSlotEntry>[];
    for (final date in gaps.keys) {
      for (final (:start, :end) in segments(date, minutes, period)) {
        if (end > start) {
          result.add(
            FreeSlotEntry(
              date: date,
              start: slotClock(start),
              end: slotClock(end),
              minutes: end - start,
            ),
          );
        }
      }
    }
    return result;
  }

  AvailabilityView layout(List<FreeSlotEntry> visible) {
    if (visible.length <= 2 ||
        gaps.length == 1 ||
        !options.sections.contains(AvailabilitySection.chart)) {
      return AvailabilityView.list;
    }
    if (options.view != AvailabilityView.auto) return options.view;
    final first = visible.first;
    final uniform =
        visible.length == gaps.length &&
        visible.every(
          (slot) => slot.start == first.start && slot.end == first.end,
        );
    return uniform ? AvailabilityView.hours : AvailabilityView.timeline;
  }
}

extension SlotTime on FreeSlotEntry {
  int get startMinute => clockMinutes(start)!;
  StudyPlanCardSpec draft(int minimum) {
    // StudyTask 的单项时长上限为 720 分钟，预览的结束时间须与实际保存的时长一致。
    final duration = minimum.clamp(15, 720);
    return StudyPlanCardSpec(
      title: '复习计划',
      cardKey: 'free_time:$date:$start',
      items: [
        StudyPlanEntry(
          id: 'review',
          subject: '自主复习',
          task: '复习与练习',
          date: date,
          start: start,
          end: slotClock(startMinute + duration),
          minutes: duration,
        ),
      ],
    );
  }
}
