import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../timetable_core.dart';
import '../../timetable_theme.dart';
import 'course_colors.dart';
import 'week_header.dart';

/// 每节课槽的默认高度
const double defaultSlotHeight = 75.0;

/// 宿主提供的单周事项。能独占节次时用 [slot]，否则在周表上方显示 [summary]。
/// 平板当日概览也用 [summary]，不参与课程编辑或非本周课程预览。
class TimetableWeekEvent {
  const TimetableWeekEvent({
    required this.week,
    required this.weekday,
    required this.summary,
    this.slot,
  });

  final int week, weekday;
  final Widget summary;
  final ({int first, int last, Widget child})? slot;
}

/// 周分页由宿主持有，以便切换学期、重设开学日和前台恢复时定位到同一周。
class TimetableWeekView extends StatelessWidget {
  const TimetableWeekView({
    super.key,
    required this.header,
    required this.courses,
    required this.weekStart,
    required this.academicWeek,
    required this.semesterStart,
    required this.maxWeek,
    required this.slotCount,
    required this.controller,
    required this.onWeekSettled,
    required this.canDragWeek,
    required this.onCourseTap,
    this.events = const [],
    this.onDayTap,
    this.today,
    this.starts = scheduleSectionStarts,
    this.ends = scheduleSectionEnds,
    this.fontScale = 1,
    this.cardOpacity = .4,
    this.slotHeight = defaultSlotHeight,
    this.textColor,
    this.textOpacity = 1,
    this.tintedText = false,
    this.readableText,
    this.uniformInactive = false,
    this.locationPrefix = '',
    this.courseColor,
    this.titleStyle = timetableTitleStyle,
    this.emptyArt,
    this.firstSlot = 1,
  }) : assert(starts.length == ends.length);

  final Widget header;
  final List<CourseBlock> courses;
  final List<TimetableWeekEvent> events;
  final DateTime weekStart;
  final int academicWeek;
  final DateTime semesterStart;
  final int maxWeek;
  final int slotCount;
  final PageController controller;
  final VoidCallback onWeekSettled;
  final bool canDragWeek;
  final ValueChanged<CourseBlock> onCourseTap;
  final ValueChanged<DateTime>? onDayTap;
  final DateTime? today;
  final List<String> starts;
  final List<String> ends;
  final double fontScale;
  final double cardOpacity;
  final double slotHeight;
  final Color? textColor;

  /// 课程块文字不透明度（0~1），对固定字色、同色深字与自适应字色均生效。
  final double textOpacity;

  /// 每门课的文字用它自己块颜色的深色版（同色深字）；[textColor] 优先。
  final bool tintedText;

  /// 宿主按课程块实际颜色和透明度挑字色（如咕嘎跟随壁纸时在白字和同色深字里选对比度高的）；
  /// [textColor] 优先，非本周课程不用。
  final Color Function(Color card, double opacity)? readableText;

  /// 非本周课程的字色与本周课程同一规则，灰底用较深的灰色和同样的透明度。
  final bool uniformInactive;

  /// 网格课程块里地点前的前缀，咕嘎用「@」。
  final String locationPrefix;
  final Color? courseColor;
  final TextStyle Function(TextStyle) titleStyle;
  final Widget? emptyArt;

  /// 网格第一行是第几节。宿主只截一段节次做小预览时，课程块和节次栏一起从这节排起；
  /// [courses] 要先去掉早于它开始的课，[slotCount] 是显示的行数。
  final int firstSlot;

  @override
  Widget build(BuildContext context) {
    final mainContent = Column(
      children: [
        header,
        Expanded(child: _buildCourseGrid(context)),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // 扣除侧栏后按实际可用宽度决定是否双栏，避免 840–940px 窗口挤扁周网格。
        if (constraints.maxWidth >= 840) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTodayOverview(context),
              Expanded(
                child: TimetableSurface(
                  key: const ValueKey('schedule-tablet-grid'),
                  margin: const EdgeInsets.fromLTRB(8, 28, 32, 28),
                  decoration: BoxDecoration(
                    borderRadius:
                        BorderRadius.circular(TimetableShape.of(context).sheet),
                    border: Border.all(
                        color: TimetableColors.of(context).cardBorder),
                  ),
                  child: mainContent,
                ),
              ),
            ],
          );
        }
        return mainContent;
      },
    );
  }

  Widget _buildTodayOverview(BuildContext context) {
    final tokens = TimetableColors.of(context);
    final shape = TimetableShape.of(context);
    final today = this.today ?? DateTime.now();
    final targetDate = weekStart.add(Duration(days: today.weekday - 1));
    final isRealToday = targetDate.year == today.year &&
        targetDate.month == today.month &&
        targetDate.day == today.day;

    final todayEvents = events
        .where((e) => e.week == academicWeek && e.weekday == today.weekday)
        .toList();
    final todayCourses = courses.where((c) {
      if (c.weekday != today.weekday) return false;
      if (c.weeks.isNotEmpty && !c.weeks.contains(academicWeek)) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.startSection.compareTo(b.startSection));

    final textColor0 = textColor ?? tokens.courseCardText;

    return TimetableSurface(
      key: const ValueKey('schedule-tablet-overview'),
      width: 320,
      margin: const EdgeInsets.fromLTRB(32, 28, 24, 28),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(shape.sheet),
        border: Border.all(
          color: tokens.cardBorder,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isRealToday
                      ? '今日概览'
                      : '周${timetableWeekdayNames[today.weekday - 1]}概览',
                  style: titleStyle(
                    TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${targetDate.month}月${targetDate.day}日 周${timetableWeekdayNames[today.weekday - 1]}',
                  style: TextStyle(
                    fontSize: 14,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: todayCourses.isEmpty && todayEvents.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        emptyArt ??
                            Icon(
                              Icons.coffee,
                              size: 48,
                              color: tokens.textTertiary,
                            ),
                        const SizedBox(height: 16),
                        Text(
                          '今日无课，好好休息',
                          style: TextStyle(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: todayEvents.length + todayCourses.length,
                    itemBuilder: (context, index) {
                      if (index < todayEvents.length) {
                        return todayEvents[index].summary;
                      }
                      final c = todayCourses[index - todayEvents.length];

                      final providerPeriodLabel = coursePeriodLabel(c);
                      final color = courseColor ??
                          getCourseColor(
                            c.name,
                            palette: tokens.coursePalette,
                            slots: CourseColorSlots.of(context),
                            courseCode: c.courseCode,
                            location: c.location,
                          ).withValues(alpha: 1.0);
                      final rawTextColor = this.textColor == null && tintedText
                          ? tintedTextColor(color)
                          : textColor0;
                      final textColor = rawTextColor.withValues(
                          alpha: rawTextColor.a * textOpacity);

                      return GestureDetector(
                        onTap: () => onCourseTap(c),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(shape.lg),
                            border:
                                Border.all(color: color.withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: textColor.withValues(
                                          alpha: textColor.a * 0.16),
                                      borderRadius:
                                          BorderRadius.circular(shape.sm),
                                    ),
                                    child: Text(
                                      providerPeriodLabel ??
                                          periodTimeLabel(c.startSection,
                                              c.endSection, starts, ends),
                                      style: TextStyle(
                                        color: textColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12 * fontScale,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (providerPeriodLabel == null)
                                    Text(
                                      '第${c.startSection}-${c.endSection}节',
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 12 * fontScale,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                c.name,
                                style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16 * fontScale,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (c.location != null &&
                                  c.location!.isNotEmpty) ...[
                                Row(
                                  children: [
                                    Icon(
                                      Icons.location_on,
                                      size: 14,
                                      color: textColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        c.location!,
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 13 * fontScale,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (c.teacher != null &&
                                  c.teacher!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.person,
                                      size: 14,
                                      color: textColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        c.teacher!,
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 13 * fontScale,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekEmptyPlaceholder(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
      child: Column(
        children: [
          Icon(
            Icons.free_breakfast_rounded,
            size: 42,
            color: TimetableColors.of(context).textTertiary,
          ),
          const SizedBox(height: 12),
          Text(
            '本周暂无课程',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: TimetableColors.of(context).textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '可以切换周次，或检查开学周设置是否正确',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: TimetableColors.of(context).textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  // ====== 课程网格 ======
  Widget _buildCourseGrid(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalH = slotCount * slotHeight;
        // 在平板模式下，主课表区域不是全屏宽度，必须使用 LayoutBuilder 获取实际可用宽度
        final screenW = constraints.maxWidth;
        final exactW = (screenW - timeColumnWidth) / 7;
        final headerH = weekHeaderHeight(context, tappable: onDayTap != null);

        final grid = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 左侧固定时间轴（顶部留出与星期表头同高的空位，使时间标签与网格行对齐）
              Column(
                children: [
                  SizedBox(height: headerH),
                  SizedBox(
                    height: totalH,
                    child: _buildTimeColumn(context),
                  ),
                ],
              ),
              // 有限周次分页器：星期表头 + 网格（网格线 + 课程卡片）整页随动，
              // 只有时间轴固定在左侧，避免拖动时卡片与星期列错位。
              Expanded(
                child: SizedBox(
                  height: headerH + totalH,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollEndNotification &&
                          notification.metrics.axis == Axis.horizontal) {
                        onWeekSettled();
                      }
                      return false;
                    },
                    child: _WeekLag(
                      controller: controller,
                      enabled: canDragWeek,
                      child: PageView.builder(
                        controller: controller,
                        physics: canDragWeek
                            ? const PageScrollPhysics()
                            : const NeverScrollableScrollPhysics(),
                        itemCount: maxWeek,
                        itemBuilder: (context, page) {
                          final weekStart =
                              timetableWeekStartForPage(semesterStart, page);
                          return _WeekPage(
                            header: TimetableWeekdayHeader(weekStart,
                                onDayTap: onDayTap, today: today),
                            body: SizedBox(
                              height: totalH,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  _buildGridLines(
                                    context,
                                    exactW,
                                    slotCount,
                                    slotHeight,
                                  ),
                                  Positioned.fill(
                                    child: _buildCourseCardsOnly(
                                      context,
                                      page + 1,
                                      exactW,
                                      slotHeight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        return SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).padding.bottom + 100,
          ),
          child: Column(
            children: [
              for (final event in events)
                if (event.week == academicWeek && event.slot == null)
                  event.summary,
              grid,
            ],
          ),
        );
      },
    );
  }

  Widget _buildTimeColumn(
    BuildContext context,
  ) {
    final timeTextColor = TimetableColors.of(context).textSecondary;

    return Column(
      children: List.generate(
        slotCount,
        (row) => Container(
          height: slotHeight,
          alignment: Alignment.center,
          child: Text(
            switch (row + firstSlot - 1) {
              final i when i < starts.length =>
                '${i + 1}\n${starts[i]}\n${ends[i]}',
              final i => '${i + 1}',
            },
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: timeTextColor,
              height: 1.3,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridLines(
    BuildContext context,
    double exactW,
    int slotCount,
    double slotHeight,
  ) {
    final lineColor = TimetableColors.of(context).timetableGrid;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 网格线（7 天 × 当前课表行数），随分页页一起移动。
        for (int d = 0; d < 7; d++)
          Positioned(
            left: d * exactW,
            top: 0,
            bottom: 0,
            width: exactW,
            child: Column(
              children: List.generate(
                slotCount,
                (i) => Container(
                  height: slotHeight,
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: lineColor,
                        width: 0.5,
                      ),
                      bottom: BorderSide(
                        color: lineColor,
                        width: 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCourseCardsOnly(
    BuildContext context,
    int wn,
    double exactW,
    double slotHeight,
  ) {
    final weekEvents = events.where((e) => e.week == wn).toList();
    final activeGroups = <List<CourseBlock>>[];
    final activeSlots = <String>{};

    for (int day = 1; day <= 7; day++) {
      final dayCourses = courses
          .where((c) =>
              c.weekday == day && (c.weeks.isEmpty || c.weeks.contains(wn)))
          .toList()
        ..sort((a, b) => a.startSection.compareTo(b.startSection));

      if (dayCourses.isEmpty) continue;

      var currentGroup = <CourseBlock>[dayCourses.first];
      int currentEnd = dayCourses.first.endSection;

      for (int i = 1; i < dayCourses.length; i++) {
        final c = dayCourses[i];
        if (c.startSection <= currentEnd) {
          currentGroup.add(c);
          if (c.endSection > currentEnd) currentEnd = c.endSection;
        } else {
          activeGroups.add(currentGroup);
          currentGroup = [c];
          currentEnd = c.endSection;
        }
      }
      activeGroups.add(currentGroup);
    }

    for (final grp in activeGroups) {
      for (final c in grp) {
        activeSlots.addAll(_slotKeys(c));
      }
    }
    for (final event in weekEvents) {
      final slot = event.slot;
      if (slot == null) continue;
      for (var i = slot.first; i <= slot.last; i++) {
        activeSlots.add('${event.weekday}_$i');
      }
    }

    final allInactive = <CourseBlock>[];
    final inactiveSeen = <String>{};
    for (final c in courses) {
      if (c.weekday < 1 || c.weekday > 7) continue;
      final keys = _slotKeys(c);
      if (c.weeks.isNotEmpty && !c.weeks.contains(wn)) {
        if (c.weeks.every((w) => w < wn)) continue;
        if (!keys.any(activeSlots.contains) &&
            !keys.any(inactiveSeen.contains)) {
          allInactive.add(c);
          inactiveSeen.addAll(keys);
        }
      }
    }

    if (activeGroups.isEmpty && allInactive.isEmpty && weekEvents.isEmpty &&
        (courses.isNotEmpty || events.isNotEmpty)) {
      return Center(
        child: _buildWeekEmptyPlaceholder(context),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final c in allInactive)
          _buildCard(context, c, false, exactW, wn, slotHeight),
        for (final grp in activeGroups)
          if (grp.length == 1)
            _buildCard(context, grp.first, true, exactW, wn, slotHeight)
          else
            _buildConflictCard(context, grp, exactW, slotHeight),
        for (final event in weekEvents)
          if (event.slot case final slot?)
            Positioned(
              left: (event.weekday - 1) * exactW + 1.5,
              width: exactW - 3,
              top: (slot.first - firstSlot) * slotHeight,
              height: (slot.last - slot.first + 1) * slotHeight - 2,
              child: _CourseLag(column: event.weekday - 1, child: slot.child),
            ),
      ],
    );
  }

  Widget _buildConflictCard(
    BuildContext context,
    List<CourseBlock> courses,
    double exactW,
    double slotHeight,
  ) {
    final first = courses.first;
    final minStart =
        courses.map((c) => c.startSection).reduce((a, b) => a < b ? a : b);
    final maxEnd =
        courses.map((c) => c.endSection).reduce((a, b) => a > b ? a : b);
    final top = (minStart - firstSlot) * slotHeight;
    final h = (maxEnd - minStart + 1) * slotHeight - 2;

    final double scale = (exactW / 45.0).clamp(1.0, 1.35);
    final double paddingVal = exactW > 80 ? 6.0 : 3.0;

    return Positioned(
      key: ValueKey('conflict_${first.weekday}_${minStart}_${courses.length}'),
      left: (first.weekday - 1) * exactW + 1.5,
      width: exactW - 3,
      top: top,
      height: h,
      child: GestureDetector(
        onTap: () => _showConflictCoursesSheet(context, courses),
        child: TimetableSurface(
          surfaceOpacity: 0.90,
          applyCardStyle: false,
          themeArt: false,
          alignment: Alignment.topLeft,
          padding: EdgeInsets.all(paddingVal),
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: const Color(0xFFE65100), // theme: fixed 调课状态识别色
            borderRadius: BorderRadius.circular(TimetableShape.of(context).sm),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.6),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Colors.white, size: 12),
                  const SizedBox(width: 2),
                  Flexible(
                    child: Text(
                      '${courses.length}门课程冲突',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9.5 * scale * fontScale,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Expanded(
                child: Text(
                  courses.map((c) => c.name).join(' / '),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10 * scale * fontScale,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Iterable<String> _slotKeys(CourseBlock course) sync* {
    for (var section = course.startSection;
        section <= course.endSection;
        section++) {
      yield '${course.weekday}_$section';
    }
  }

  // ====== 课程卡片 ======
  Widget _buildCard(
    BuildContext context,
    CourseBlock c,
    bool isActive,
    double exactW,
    int wn,
    double slotHeight,
  ) {
    final tokens = TimetableColors.of(context);
    final cardOpacity = isActive || uniformInactive ? this.cardOpacity : 0.2;
    final top = (c.startSection - firstSlot) * slotHeight;
    final h = c.span * slotHeight - 2;
    String? inactiveLabel;
    if (!isActive && c.weeks.isNotEmpty) {
      inactiveLabel = c.weeks.first > wn ? '后期' : '前期';
    }
    final base = (isActive ? courseColor : null) ??
        getCourseColor(
          c.name,
          palette: tokens.coursePalette,
          slots: CourseColorSlots.of(context),
          isActive: isActive,
          courseCode: c.courseCode,
          location: c.location,
        ).withValues(alpha: 1);
    final cardColor =
        uniformInactive && !isActive ? const Color(0xFF8E8E93) : base;
    // 非本周课程默认使用半透明灰底，文字跟随页面前景色。
    final rawTextColor = this.textColor ??
        (!isActive && !uniformInactive
            ? tokens.textPrimary
            : readableText != null && isActive
                ? readableText!(cardColor, cardOpacity)
                : tintedText
                    ? tintedTextColor(cardColor)
                    : tokens.courseCardText);
    final textColor =
        rawTextColor.withValues(alpha: rawTextColor.a * textOpacity);

    // 独立透明度由 TimetableSurface 应用；底色再次设 alpha 会使简洁模式变成平方。

    // 根据可用宽度动态放大字体和内边距，解决大屏下太空的问题
    final double scale = (exactW / 45.0).clamp(1.0, 1.35);
    final double paddingVal = exactW > 80 ? 6.0 : 3.0;

    // 根据可用高度决定显示内容（优先课名+地点）
    final bool isCompact = h < 70;
    final isGraduatePhone =
        c.periodOrder != null && MediaQuery.sizeOf(context).shortestSide < 600;

    return Positioned(
      key: ValueKey('${c.id}_${c.weekday}_${c.startSection}'),
      left: (c.weekday - 1) * exactW + 1.5,
      width: exactW - 3,
      top: top,
      height: h,
      child: _CourseLag(
        column: c.weekday - 1,
        child: RepaintBoundary(
          child: GestureDetector(
            onTap: () => onCourseTap(c),
            child: TimetableSurface(
              surfaceOpacity: cardOpacity,
              applyCardStyle: false,
              themeArt: false,
              alignment: Alignment.topLeft,
              padding: EdgeInsets.all(paddingVal),
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius:
                    BorderRadius.circular(TimetableShape.of(context).sm),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.35),
                  width: 0.5,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (inactiveLabel != null)
                    Text(
                      inactiveLabel,
                      style: TextStyle(
                        fontSize: 8 * scale * fontScale,
                        fontWeight: FontWeight.w700,
                        color: textColor.withValues(
                            alpha: textColor.a * Colors.white54.a),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      c.name.isNotEmpty ? c.name : '未知课名',
                      style: TextStyle(
                        color: textColor,
                        fontSize: (isCompact ? 11 : 13) * scale * fontScale,
                        fontWeight: FontWeight.bold,
                        height: 1.15,
                      ),
                      textAlign: TextAlign.left,
                      maxLines: isCompact ? 2 : 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (c.location != null && c.location!.isNotEmpty) ...[
                    SizedBox(height: 1 * scale),
                    Text(
                      '$locationPrefix${c.location}',
                      style: TextStyle(
                        color: textColor,
                        fontSize: (isCompact ? 9 : 11) * scale * fontScale,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ),
                      textAlign: TextAlign.left,
                      maxLines: isCompact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (!isCompact &&
                      !isGraduatePhone &&
                      c.teacher != null &&
                      c.teacher!.isNotEmpty) ...[
                    SizedBox(height: 1 * scale),
                    Text(
                      c.teacher!,
                      style: TextStyle(
                          color: textColor.withValues(alpha: textColor.a * 0.6),
                          fontSize: 10 * scale * fontScale),
                      textAlign: TextAlign.left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showConflictCoursesSheet(
      BuildContext context, List<CourseBlock> courses) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final tokens = TimetableColors.of(ctx);
        return SafeArea(
          top: false,
          child: TimetableSurface(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: tokens.warning, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      '${courses.length}门课程冲突',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '当前时间段同时存在以下课程，点击可查看详情：',
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                ),
                const SizedBox(height: 14),
                ...courses.map((c) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: tokens.inputBackground,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.outline),
                    ),
                    child: ListTile(
                      title: Text(
                        c.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: tokens.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${c.teacher ?? '未知教师'} · ${c.location ?? '未知教室'} · 第${c.startSection}-${c.endSection}节',
                        style: TextStyle(
                            fontSize: 12, color: tokens.textSecondary),
                      ),
                      trailing: Icon(Icons.chevron_right,
                          color: tokens.textSecondary),
                      onTap: () {
                        Navigator.pop(ctx);
                        onCourseTap(c);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }
}

String? coursePeriodLabel(CourseBlock course) {
  final label = course.periodLabel?.trim();
  return label == null || label.isEmpty ? null : label;
}

String periodTimeLabel(
    int first, int last, List<String> starts, List<String> ends) {
  if (starts.isEmpty) return '第$first-$last节';
  return '${starts[(first - 1).clamp(0, starts.length - 1)]} - ${ends[(last - 1).clamp(0, ends.length - 1)]}';
}

DateTime timetableWeekStartForPage(DateTime semesterStart, int page) {
  final start = DateUtils.dateOnly(semesterStart);
  return start
      .subtract(Duration(days: start.weekday - 1))
      .add(Duration(days: page * 7));
}

/// 同色深字：课程块颜色压暗到能在半透明块上读清的深色。
Color tintedTextColor(Color base) =>
    Color.lerp(base.withValues(alpha: 1), const Color(0xFF000000), .58)!;

/// 一周的表头 + 网格，翻页时整页平移。
class _WeekPage extends StatelessWidget {
  const _WeekPage({required this.header, required this.body});
  final Widget header, body;
  @override
  Widget build(BuildContext context) => Column(children: [header, body]);
}

/// 错落跟随：翻页越快，课程卡越落后于网格；靠近翻页方向的列先走，后面的列慢一点跟上。
/// 停下后用一个欠阻尼弹簧把卡片拉回原位，带一点回弹。所有可见周共用同一个偏移量。
class _WeekLag extends StatefulWidget {
  const _WeekLag(
      {required this.controller, required this.enabled, required this.child});
  final PageController controller;
  final bool enabled;
  final Widget child;
  @override
  State<_WeekLag> createState() => _WeekLagState();
}

class _WeekLagState extends State<_WeekLag>
    with SingleTickerProviderStateMixin {
  /// 最右（或最左）一列课程卡相对网格的横向偏移，单位逻辑像素。
  final lag = ValueNotifier<double>(0);
  late final Ticker ticker;
  Duration last = Duration.zero;
  double? lastPage;
  double velocity = 0, lagVelocity = 0;

  @override
  void initState() {
    super.initState();
    ticker = createTicker(tick);
    widget.controller.addListener(scrolled);
  }

  @override
  void didUpdateWidget(_WeekLag old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(scrolled);
      widget.controller.addListener(scrolled);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(scrolled);
    ticker.dispose();
    lag.dispose();
    super.dispose();
  }

  void scrolled() {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return;
    if (!ticker.isActive) {
      last = Duration.zero;
      ticker.start();
    }
  }

  void tick(Duration elapsed) {
    final c = widget.controller;
    if (!c.hasClients || !c.position.hasContentDimensions) return;
    final dt = ((elapsed - last).inMicroseconds / 1e6).clamp(0.0, .032);
    last = elapsed;
    final page = c.page ?? 0;
    if (dt == 0) {
      lastPage = page;
      return;
    }
    final previous = lastPage;
    lastPage = page;
    if (previous != null) {
      velocity = velocity * .4 + (page - previous) / dt * .6;
    }
    final width = c.position.viewportDimension;
    final target = (velocity * width * .032).clamp(-width * .14, width * .14);
    // 欠阻尼弹簧：停下时越过原位一点再回来。
    final accel = -150 * (lag.value - target) - 17 * lagVelocity;
    lagVelocity += accel * dt;
    final next = lag.value + lagVelocity * dt;
    if (next.abs() < .3 &&
        lagVelocity.abs() < 4 &&
        velocity.abs() < .02 &&
        (page - page.round()).abs() < .001) {
      lag.value = 0;
      lagVelocity = velocity = 0;
      lastPage = null;
      ticker.stop();
      return;
    }
    lag.value = next;
  }

  @override
  Widget build(BuildContext context) =>
      _WeekLagScope(lag: lag, child: widget.child);
}

class _WeekLagScope extends InheritedWidget {
  const _WeekLagScope({required this.lag, required super.child});
  final ValueNotifier<double> lag;
  @override
  bool updateShouldNotify(_WeekLagScope old) => old.lag != lag;
}

/// 单张课程卡按所在列取偏移：往左翻时右侧列落后更多，往右翻时左侧列落后更多。
class _CourseLag extends StatelessWidget {
  const _CourseLag({required this.column, required this.child});
  final int column;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final lag =
        context.dependOnInheritedWidgetOfExactType<_WeekLagScope>()?.lag;
    if (lag == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: lag,
      child: child,
      builder: (_, value, child) {
        final share = value > 0 ? column / 6 : (6 - column) / 6;
        return Transform.translate(
            offset: Offset(value * share, 0), child: child);
      },
    );
  }
}
