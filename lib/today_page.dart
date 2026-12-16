import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:timetable/timetable.dart';

import 'appearance_page.dart' show todayPageTone, courseColorSetting;
import 'wallpaper_tint.dart' show readableText;
import 'features/workspaces/workspace.dart';
import 'glass/scene.dart';
import 'glass_dock.dart';
import 'ios.dart';
import 'periods_page.dart';
import 'sky_card.dart';

DateTime _dayOnly(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
DateTime _firstDay(LocalTerm term) =>
    _dayOnly(timetableWeekStartForPage(term.start, 0));
int termDayIndex(LocalTerm term, DateTime day) =>
    _dayOnly(day).difference(_firstDay(term)).inDays;
int? _teachingWeek(LocalTerm term, int index) =>
    index < 0 || index >= term.weeks * 7 ? null : index ~/ 7 + 1;

/// 某天所在的教学周，不在学期内为空；添加课程按它预选周次。
int? teachingWeekOf(LocalTerm term, DateTime day) =>
    _teachingWeek(term, termDayIndex(term, day));

typedef _DailyCourse = ({CourseBlock course, String? start, String? end});

List<_DailyCourse> _coursesOn(
  LocalTerm term,
  DateTime day, [
  List<CourseBlock>? blocks,
]) {
  final week = teachingWeekOf(term, day);
  if (week == null) return const [];
  final periods = term.periodsOn(day);
  final result = <_DailyCourse>[];
  for (final course in blocks ?? term.blocks) {
    if (course.weekday != day.weekday || !course.isActiveInWeek(week)) {
      continue;
    }
    final custom = term.customClock(course);
    result.add((
      course: course,
      start:
          custom?.$1 ?? periods.starts.elementAtOrNull(course.startSection - 1),
      end: custom?.$2 ?? periods.ends.elementAtOrNull(course.endSection - 1),
    ));
  }
  return result..sort((a, b) {
    final clock = (a.start ?? '23:59').compareTo(b.start ?? '23:59');
    return clock == 0
        ? a.course.startSection.compareTo(b.course.startSection)
        : clock;
  });
}

int _schoolMinute(DateTime now) {
  final local = now.toUtc().add(const Duration(hours: 8));
  return local.hour * 60 + local.minute;
}

int _start(_DailyCourse course) =>
    course.start == null ? 1440 : clockMinutes(course.start!);
int _end(_DailyCourse course) =>
    course.end == null ? 1440 : clockMinutes(course.end!);
bool _timed(_DailyCourse c) => c.start != null && c.end != null;
bool _isOngoing(_DailyCourse course, int minute) =>
    _timed(course) && _start(course) <= minute && minute < _end(course);
String _remainingToday(int remaining) =>
    remaining == 0 ? '今天的课已上完' : '今天还有 $remaining 节课';

String todayScheduleStatus(LocalTerm term, DateTime now) {
  final today = schoolToday(now);
  if (teachingWeekOf(term, today) == null) return '';
  final courses = _coursesOn(term, today);
  if (courses.isEmpty) return '今天没课';
  final minute = _schoolMinute(now);
  return _remainingToday(courses.where((c) => _end(c) > minute).length);
}

String _weekday(DateTime day) => '周${timetableWeekdayNames[day.weekday - 1]}';

/// 「49」「分钟后上课」：一小时以内只说分钟，再久换成小时。
(String, String) _countdown(int minutes, String verb) {
  if (minutes < 60) return ('$minutes', '分钟后$verb');
  final rest = minutes % 60;
  return ('${minutes ~/ 60}', rest == 0 ? '小时后$verb' : '小时 $rest 分后$verb');
}

String _duration(int minutes) {
  final rest = minutes % 60;
  if (minutes < 60) return '$minutes 分钟';
  return rest == 0
      ? '${minutes ~/ 60} 小时'
      : '${minutes ~/ 60}h${rest.toString().padLeft(2, '0')}';
}

/// 底栏上方「下一节」小条的内容：正在上的课，或两周内最近的一节。
typedef NextClass = ({CourseBlock course, String time, String when});

NextClass? nextClassOf(LocalTerm term, DateTime now) {
  final today = schoolToday(now), minute = _schoolMinute(now);
  final blocks = term.blocks;
  for (var i = 0; i <= 14; i++) {
    final day = _dayOnly(today).add(Duration(days: i));
    for (final c in _coursesOn(term, day, blocks)) {
      final start = c.start ?? '第 ${c.course.startSection} 节';
      if (i > 0) {
        final when = i == 1 ? '明天' : (i < 7 ? _weekday(day) : '$i 天后');
        return (course: c.course, time: start, when: when);
      }
      // 今天只看有钟点、还没下课的。
      if (!_timed(c) || _end(c) <= minute) continue;
      if (_start(c) <= minute) {
        final left = _end(c) - minute;
        return (course: c.course, time: '正在上课', when: '还剩 $left 分钟');
      }
      final (n, unit) = _countdown(_start(c) - minute, '');
      return (course: c.course, time: start, when: '$n $unit');
    }
  }
  return null;
}

/// 课表、导入、设置页底栏上方的「下一节」小条，点它回到今天。
/// 底栏随滚动收起时它连贯地落进底栏中间，[fold] 跟着形变走：0 是托在底栏上方的完整样式，
/// 1 是嵌在底栏中间、和底栏同高的样式，只留课名和倒计时；中间值逐帧过渡，地点在前半程淡出。
class NextClassBar extends StatelessWidget {
  const NextClassBar(
    this.term,
    this.next, {
    super.key,
    required this.onTap,
    this.fold = 0,
  });
  final LocalTerm term;
  final NextClass next;
  final VoidCallback onTap;
  final double fold;
  static const height = GugaDock.accessoryHeight;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final course = next.course;
    final ongoing = next.time == '正在上课';
    final color = _colorOf(context, term, course);
    final detail = [
      next.time,
      if (course.location case final room? when room.isNotEmpty) room,
    ].join(' · ');
    final f = fold.clamp(0.0, 1.0);
    final h = height + (GugaDock.height - height) * f;
    // 地点在形变前半程淡出，过半后从排版里拿掉，课名不必再给它让位。
    final place = (1 - f * 2).clamp(0.0, 1.0);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: '下一节：${course.name}，$detail，${next.when}',
      excludeSemantics: true,
      child: IosPressable(
        // 液态玻璃的按压：按住时胀大一点，松手回弹。
        pressedScale: 1.04,
        onTap: onTap,
        child: SizedBox(
          height: h,
          child: GlassSurface(
            radius: h / 2,
            child: Padding(
              padding: EdgeInsets.fromLTRB(14 + 2 * f, 0, 16, 0),
              child: Row(
                children: [
                  // 上课中用会呼吸的点，和今天页的进行中卡片一致；状态同时写在文字里。
                  SizedBox.square(
                    dimension: 8,
                    child: Center(
                      child: _LiveDot(
                        key: ValueKey(ongoing),
                        color: color,
                        live: ongoing,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // 换到另一节课时整行往上推出，新课从下面推上来，对应 iOS 的 push 转场。
                  Expanded(
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: still
                            ? Duration.zero
                            : IosSpring.smooth.settle,
                        switchInCurve: IosSpring.smooth.curve,
                        switchOutCurve: IosSpring.smooth.curve,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, animation) {
                          final entering =
                              child.key == ValueKey((course.name, next.time));
                          return SlideTransition(
                            position: Tween(
                              begin: Offset(0, entering ? .9 : -.9),
                              end: Offset.zero,
                            ).animate(animation),
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                        // 课名和详情排成一行，放不下时从末尾截断，课名优先完整。
                        child: Text.rich(
                          key: ValueKey((course.name, next.time)),
                          TextSpan(
                            text: course.name,
                            style: TextStyle(
                              fontSize: 14.5 + .5 * f,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                            children: [
                              if (place > 0)
                                TextSpan(
                                  text: '  $detail',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    color: ios.secondary.withValues(
                                      alpha: ios.secondary.a * place,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IosRollingText(
                    next.when,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「今天」标签：大标题、本周日期条和按天左右滑动的单日课表。
/// 今天突出正在上或下一节课；其他日期列出当天课程。
class TodayPage extends StatefulWidget {
  const TodayPage({
    super.key,
    required this.store,
    required this.day,
    required this.onCourseTap,
    required this.onImport,
    required this.bottomInset,
    this.onExamTap,
    this.onAddExam,
    this.onExamHistory,
  });

  final WorkspaceStore store;

  /// 选中的日期：课表页点星期栏、底栏重点「今天」都改它，右下角 ＋ 按它预选星期与周次。
  final ValueNotifier<DateTime> day;
  final void Function(CourseBlock course, int week) onCourseTap;
  final VoidCallback onImport;
  final double bottomInset;
  final void Function(LocalExam exam)? onExamTap;
  final void Function(DateTime? day)? onAddExam;
  final VoidCallback? onExamHistory;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  /// 学期前后各多留一周，滑到边上能看到「不在教学周内」。
  static const _adjacentDays = 7;

  LocalTerm get term => widget.store.book.active;
  late final Timer clock;
  PageController? controller;
  Object? controllerTerm;
  LiquidGlassSceneSource? glass;
  List<CourseBlock>? _blocks;
  final _days = <DateTime, List<_DailyCourse>>{};
  List<CourseBlock> get blocks => _blocks ??= term.blocks;

  List<_DailyCourse> coursesOn(DateTime day) =>
      _days[_dayOnly(day)] ??= _coursesOn(term, day, blocks);

  /// 点隔得远的日期时直接跳页，目标页用淡入加横向滑入代替硬切。
  int _jumpPage = -1, _jumpTick = 0;
  double _jumpDir = 0;

  void _invalidate() {
    _blocks = null;
    _days.clear();
  }

  void _refresh() => setState(_invalidate);

  int pageOf(DateTime day) =>
      termDayIndex(
        term,
        day,
      ).clamp(-_adjacentDays, term.weeks * 7 + _adjacentDays - 1) +
      _adjacentDays;
  DateTime dayAt(int page) =>
      _firstDay(term).add(Duration(days: page - _adjacentDays));

  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(_invalidate),
    );
    widget.day.addListener(follow);
    widget.store.addListener(_refresh);
  }

  @override
  void didUpdateWidget(TodayPage old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day) {
      old.day.removeListener(follow);
      widget.day.addListener(follow);
    }
    if (old.store != widget.store) {
      old.store.removeListener(_refresh);
      widget.store.addListener(_refresh);
    }
    _invalidate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    glass = LiquidGlassScene.maybeOf(context);
    // 订阅单日页会用到的主题与系统设置，变了就清缓存重画。
    Theme.of(context);
    IosColors.of(context);
    MediaQuery.textScalerOf(context);
    MediaQuery.disableAnimationsOf(context);
    _invalidate();
  }

  @override
  void dispose() {
    clock.cancel();
    widget.day.removeListener(follow);
    widget.store.removeListener(_refresh);
    controller?.dispose();
    super.dispose();
  }

  /// 外部改了日期（星期栏、日期条、回到今天）时把单日页翻过去；滑动引起的改动不再回推。
  void follow() {
    final c = controller;
    if (c == null || !c.hasClients) return;
    final target = pageOf(widget.day.value);
    final current = c.page?.round() ?? c.initialPage;
    if (target == current) return;
    final still = MediaQuery.disableAnimationsOf(context);
    if ((target - current).abs() == 1 && !still) {
      c.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutQuart,
      );
    } else {
      if (!still) {
        _jumpPage = target;
        _jumpDir = (target - current).sign.toDouble();
        _jumpTick++;
      }
      c.jumpToPage(target);
    }
  }

  /// 切换课表或改开学日期后页码对应的日期变了，按选中日期重建翻页位置。
  PageController pages() {
    final key = (term.id, term.start, term.weeks);
    if (key != controllerTerm) {
      final old = controller;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      controller = PageController(
        initialPage: pageOf(widget.day.value),
        onAttach: (position) =>
            glass?.pageScrolling = position.isScrollingNotifier,
        onDetach: (position) {
          if (glass?.pageScrolling == position.isScrollingNotifier) {
            glass?.pageScrolling = null;
          }
        },
      );
      controllerTerm = key;
    }
    return controller!;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = schoolToday(now);
    final controller = pages();
    final upcomingExams = term.upcomingExams(now);
    final finishedExams = term.finishedExams(now);
    final still = MediaQuery.disableAnimationsOf(context);
    // 换日期只更新标题和星期栏，不重新创建正在拖动的分页器。
    return ValueListenableBuilder<DateTime>(
      valueListenable: widget.day,
      child: PageView.builder(
        key: ValueKey(controllerTerm),
        controller: controller,
        allowImplicitScrolling: true,
        itemCount: term.weeks * 7 + 2 * _adjacentDays,
        onPageChanged: (page) => widget.day.value = dayAt(page),
        itemBuilder: (context, page) {
          // 只预排相邻两天。滚动时缓存范围会多伸出一页，等落定再创建那一页。
          late final body = RepaintBoundary(
            child: _dayBody(
              context,
              dayAt(page),
              now,
              upcomingExams,
              finishedExams,
            ),
          );
          final dir = _jumpDir;
          final jump = !still && page == _jumpPage;
          late final content = jump
              ? TweenAnimationBuilder<double>(
                  key: ValueKey(_jumpTick),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  tween: Tween(begin: 0, end: 1),
                  child: body,
                  builder: (_, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(16 * dir * (1 - t), 0),
                      child: child,
                    ),
                  ),
                )
              : body;
          var prepared = false;
          return AnimatedBuilder(
            animation: controller,
            builder: (_, _) {
              final current =
                  controller.hasClients &&
                      controller.position.hasContentDimensions
                  ? controller.page
                  : null;
              final distance =
                  ((current ?? controller.initialPage.toDouble()) - page).abs();
              if (!prepared && distance > 1) return const SizedBox.shrink();
              prepared = true;
              return Offstage(
                offstage: distance >= 1,
                child: Transform.scale(
                  scale: still ? 1 : 1 - distance * .05,
                  alignment: Alignment.topCenter,
                  child: content,
                ),
              );
            },
          );
        },
      ),
      builder: (context, day, pager) {
        final week = teachingWeekOf(term, day);
        final ios = IosColors.of(context);
        final scheme = Theme.of(context).colorScheme;
        final offset = _dayOnly(day).difference(_dayOnly(today)).inDays;
        final title = switch (offset) {
          0 => '今天',
          1 => '明天',
          -1 => '昨天',
          _ => _weekday(day),
        };
        final showExamHistory =
            term.exams.isNotEmpty &&
            upcomingExams.isEmpty &&
            widget.onExamHistory != null;
        final tone = todayPageTone(context, term);
        final dark = Theme.of(context).brightness == Brightness.dark;
        // 直接压在壁纸上的文字跟底色走：底色暗用白字、亮用深字，再加一圈反色光晕压住图里的细节。
        final light =
            tone.wallpaper &&
            readableText(tone.color, 0, tone.color, scheme.onSurface) ==
                Colors.white;
        final ink = light ? Colors.white : scheme.onSurface;
        final inkSoft = light
            ? Colors.white.withValues(alpha: .82)
            : tone.wallpaper
            ? Color.lerp(scheme.onSurface, ios.secondary, .55)!
            : dark
            ? ios.secondary
            : const Color(0xff687692);
        final glow = tone.wallpaper
            ? [
                Shadow(
                  color: (light ? Colors.black : Colors.white).withValues(
                    alpha: .85,
                  ),
                  blurRadius: 10,
                ),
              ]
            : null;
        return _Tones(
          ink: ink,
          inkSoft: inkSoft,
          glow: glow,
          cell: tone.wallpaper
              ? dark
                    ? ios.cell.withValues(alpha: .8)
                    : Colors.white.withValues(alpha: .9)
              : ios.cell,
          // 卡内小块：纯色背景取页面底色的浅一档；壁纸背景只叠一层淡灰，不跟着图的平均色发脏。
          tile: dark
              ? tone.wallpaper
                    ? Colors.black.withValues(alpha: .25)
                    : ios.page
              : tone.wallpaper
              ? Colors.black.withValues(alpha: .05)
              : Color.alphaBlend(
                  Colors.black.withValues(alpha: .04),
                  Color.lerp(tone.color, Colors.white, .4)!,
                ),
          // 日期栏与每天的纵向列表联动，横向翻页时仍共用同一条周历。
          child: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: week == null ? '不在教学周内' : '第 $week 周',
                                    style: TextStyle(color: scheme.primary),
                                  ),
                                  TextSpan(
                                    text: offset.abs() <= 1
                                        ? ' · ${day.month}月${day.day}日 ${_weekday(day)}'
                                        : ' · ${day.month}月${day.day}日',
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: inkSoft,
                                shadows: glow,
                              ),
                            ),
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                                color: ink,
                                shadows: glow,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showExamHistory)
                        Padding(
                          padding: const EdgeInsets.only(right: 8, bottom: 6),
                          child: IosPressable(
                            pressedScale: .92,
                            onTap: widget.onExamHistory,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: ios.cell,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '考试记录',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: ios.secondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (offset == 0)
                        Material(
                          color: ios.cell,
                          shape: const CircleBorder(),
                          elevation: 2,
                          shadowColor: const Color(0x33305298),
                          child: IconButton(
                            tooltip: '选择日期',
                            icon: Icon(
                              Icons.calendar_month_outlined,
                              color: scheme.primary,
                              size: 21,
                            ),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: dayAt(pageOf(day)),
                                firstDate: dayAt(0),
                                lastDate: dayAt(
                                  term.weeks * 7 + 2 * _adjacentDays - 1,
                                ),
                                currentDate: today,
                                locale: const Locale('zh', 'CN'),
                              );
                              if (mounted && picked != null) {
                                widget.day.value = _dayOnly(picked);
                              }
                            },
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: IosPressable(
                            key: const ValueKey('guga-today-back'),
                            pressedScale: .92,
                            onTap: () => widget.day.value = today,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '回到今天',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _WeekStrip(
                  controller: controller,
                  selectedPage: pageOf(day),
                  coursesOn: coursesOn,
                  term: term,
                  selected: day,
                  today: today,
                  onSelect: (d) => widget.day.value = d,
                ),
              ),
            ],
            body: pager!,
          ),
        );
      },
    );
  }

  Widget _dayBody(
    BuildContext context,
    DateTime day,
    DateTime now,
    List<LocalExam> upcomingExams,
    List<LocalExam> finishedExams,
  ) {
    final week = teachingWeekOf(term, day);
    final courses = coursesOn(day);
    final today = schoolToday(now);
    final isToday = calendarDate(day) == calendarDate(today);
    final past = _dayOnly(day).isBefore(_dayOnly(today));
    final minute = isToday ? _schoolMinute(now) : null;
    final examSectionKey = GlobalKey();
    void jumpToExams() {
      final ctx = examSectionKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          alignment: .08,
        );
      } else if (upcomingExams.isNotEmpty && widget.onExamTap != null) {
        widget.onExamTap!(upcomingExams.first);
      }
    }

    final children = <Widget>[];
    void section(String title, [String? subtitle, Widget? action]) =>
        children.add(_Section(title, subtitle, action: action));

    if (blocks.isEmpty) {
      if (upcomingExams.isNotEmpty) {
        children
          ..add(const SizedBox(height: 10))
          ..add(
            _ExamHero(
              exam: upcomingExams.first,
              totalUpcoming: upcomingExams.length,
              today: today,
              now: now,
              onTap: jumpToExams,
            ),
          );
      }
      children
        ..add(const SizedBox(height: 12))
        ..add(
          _Calm(
            compact: upcomingExams.isNotEmpty,
            title: '还没有课程',
            subtitle: '点「去导入」选择学校或文件，或点右下角 ＋ 手动添加',
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonal(
                key: const ValueKey('guga-today-import'),
                onPressed: widget.onImport,
                child: const Text('去导入'),
              ),
            ),
          ),
        );
    } else if (week == null || courses.isEmpty) {
      if (upcomingExams.isNotEmpty) {
        children
          ..add(const SizedBox(height: 10))
          ..add(
            _ExamHero(
              exam: upcomingExams.first,
              totalUpcoming: upcomingExams.length,
              today: today,
              now: now,
              onTap: jumpToExams,
            ),
          );
      }
      final next = isToday ? _nextAfter(day) : null;
      children
        ..add(SizedBox(height: upcomingExams.isNotEmpty ? 12 : 18))
        ..add(
          _Calm(
            compact: upcomingExams.isNotEmpty,
            kicker: week != null && day.weekday >= 6 ? '周末' : _weekday(day),
            title: isToday ? '今天没课' : '这天没课',
            subtitle: !isToday
                ? null
                : next == null
                ? '近两周都没有课'
                : '好好休息，下一节课在 ${next.$2} 天后',
            child: next == null
                ? null
                : _NextUp(
                    lesson: next.$1,
                    color: _courseColor(context, next.$1.course),
                    when:
                        '${_weekday(next.$3)} ${next.$1.start ?? '第 ${next.$1.course.startSection} 节'}',
                    after: next.$2 == 1 ? '明天' : '${next.$2} 天后',
                    onTap: () => widget.onCourseTap(
                      next.$1.course,
                      teachingWeekOf(term, next.$3)!,
                    ),
                  ),
          ),
        );
    } else if (minute != null) {
      final ongoing = courses.indexWhere((c) => _isOngoing(c, minute));
      final next = courses.indexWhere((c) => _timed(c) && _start(c) > minute);

      final last = courses.lastWhere(_timed, orElse: () => courses.last);
      if (ongoing >= 0 || next >= 0) {
        final focus = courses[ongoing >= 0 ? ongoing : next];
        children.add(const SizedBox(height: 10));
        children.add(
          _Hero(
            lesson: focus,
            color: _courseColor(context, focus.course),
            minute: minute,
            ongoing: ongoing >= 0,
            onTap: () => widget.onCourseTap(focus.course, week),
          ),
        );
        if (upcomingExams.isNotEmpty) {
          children
            ..add(const SizedBox(height: 10))
            ..add(
              _ExamAlertBar(
                exam: upcomingExams.first,
                totalUpcoming: upcomingExams.length,
                today: today,
                now: now,
                onTap: jumpToExams,
              ),
            );
        }
      } else {
        if (upcomingExams.isNotEmpty) {
          children
            ..add(const SizedBox(height: 10))
            ..add(
              _ExamHero(
                exam: upcomingExams.first,
                totalUpcoming: upcomingExams.length,
                today: today,
                now: now,
                onTap: jumpToExams,
              ),
            );
        }
        final total = courses
            .where(_timed)
            .fold(0, (sum, c) => sum + _end(c) - _start(c));
        final tomorrow = _dayOnly(day).add(const Duration(days: 1));
        final upcoming = coursesOn(tomorrow);
        children
          ..add(SizedBox(height: upcomingExams.isNotEmpty ? 12 : 18))
          ..add(
            _Calm(
              compact: upcomingExams.isNotEmpty,
              kicker: '今日已完成',
              title: '今天的课上完了',
              subtitle: upcoming.isEmpty
                  ? '辛苦了，明天没课'
                  : '明天 ${upcoming.length} 节课，第一节 ${upcoming.first.start ?? '第 ${upcoming.first.course.startSection} 节'}',
              child: Column(
                children: [
                  // 今天每节课一段，用课程色排满，课上完了也留着颜色。
                  Row(
                    children: [
                      for (final (i, c) in courses.indexed) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: _courseColor(context, c.course),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  _Stats([
                    ('${courses.length}', '节课'),
                    (_duration(total), '上课时长'),
                    (last.end ?? '—', '放学'),
                  ]),
                ],
              ),
            ),
          );
      }
      section('今日课程', '共 ${courses.length} 门');
      children.add(
        _Timeline(
          courses: courses,
          minute: minute,
          ongoing: ongoing,
          next: next,
          colorOf: (c) => _courseColor(context, c),
          onTap: (c) => widget.onCourseTap(c, week),
        ),
      );
    } else {
      if (past && upcomingExams.isNotEmpty) {
        children
          ..add(const SizedBox(height: 10))
          ..add(
            _ExamHero(
              exam: upcomingExams.first,
              totalUpcoming: upcomingExams.length,
              today: today,
              now: now,
              onTap: jumpToExams,
            ),
          );
      } else if (!past && _timed(courses.first)) {
        children.add(const SizedBox(height: 10));
        children.add(
          _Hero(
            lesson: courses.first,
            color: _courseColor(context, courses.first.course),
            past: past,
            onTap: () => widget.onCourseTap(courses.first.course, week),
          ),
        );
      }
      section('这天的课', '共 ${courses.length} 节${past ? ' · 已过去' : ''}');
      children.add(
        _Timeline(
          courses: courses,
          ended: past,
          colorOf: (c) => _courseColor(context, c),
          onTap: (c) => widget.onCourseTap(c, week),
        ),
      );
    }

    final ahead = [
      for (var i = 1; i <= 6; i++) _dayOnly(day).add(Duration(days: i)),
    ].where((d) => teachingWeekOf(term, d) != null).toList();
    if (blocks.isNotEmpty && ahead.isNotEmpty) {
      section('接下来');
      children.add(
        _Upcoming(
          days: ahead,
          today: today,
          coursesOn: coursesOn,
          colorOf: (c) => _courseColor(context, c),
          onSelect: (d) => widget.day.value = d,
        ),
      );
    }

    if (upcomingExams.isNotEmpty) {
      children.add(
        KeyedSubtree(
          key: examSectionKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Section(
                '考试日历',
                '未来 45 天 · ${upcomingExams.length} 场',
                action: widget.onAddExam == null
                    ? null
                    : IosPressable(
                        pressedScale: .92,
                        onTap: () => widget.onAddExam!(day),
                        child: Text(
                          '＋ 添加',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
              ),
              _ExamCalendarCard(
                term: term,
                upcoming: upcomingExams,
                finished: finishedExams,
                today: today,
                now: now,
                onTapExam: (e) => widget.onExamTap?.call(e),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      primary: true,
      padding: EdgeInsets.only(top: 4, bottom: widget.bottomInset + 24),
      children: children,
    );
  }

  /// 今天之后最近一节课：（课程，几天后，日期）；只看两周内。
  (_DailyCourse, int, DateTime)? _nextAfter(DateTime day) {
    for (var i = 1; i <= 14; i++) {
      final d = _dayOnly(day).add(Duration(days: i));
      final list = coursesOn(d);
      if (list.isNotEmpty) return (list.first, i, d);
    }
    return null;
  }

  Color _courseColor(BuildContext context, CourseBlock course) =>
      _colorOf(context, term, course);
}

/// 课程配色跟周视图一致：课表外观指定了单色就用它，否则按课名取色。
Color _colorOf(BuildContext context, LocalTerm term, CourseBlock course) =>
    courseColorSetting(term.appearance) ??
    getCourseColor(
      course.name,
      palette: TimetableColors.of(context).coursePalette,
      slots: CourseColorSlots.of(context),
      courseCode: course.courseCode,
      location: course.location,
    ).withValues(alpha: 1);

/// 今天页跟着页面底色走的颜色：卡片和卡内小块的底（壁纸背景下卡片微透），
/// 以及直接压在页面上的文字色 [ink]/[inkSoft] 和壁纸背景下的光晕 [glow]。
class _Tones extends InheritedWidget {
  const _Tones({
    required this.cell,
    required this.tile,
    required this.ink,
    required this.inkSoft,
    required this.glow,
    required super.child,
  });
  final Color cell, tile, ink, inkSoft;
  final List<Shadow>? glow;

  static _Tones of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Tones>()!;

  @override
  bool updateShouldNotify(_Tones old) =>
      old.cell != cell ||
      old.tile != tile ||
      old.ink != ink ||
      old.inkSoft != inkSoft ||
      old.glow?.firstOrNull != glow?.firstOrNull;
}

/// 日期条：选中填实心圆，今天用主色字，圆点是当天前 3 节课的课程色，过去的日子淡一些。
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.controller,
    required this.coursesOn,
    required this.selectedPage,
    required this.term,
    required this.selected,
    required this.today,
    required this.onSelect,
  });
  final PageController controller;
  final List<_DailyCourse> Function(DateTime) coursesOn;
  final int selectedPage;
  final LocalTerm term;
  final DateTime selected, today;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final tones = _Tones.of(context);
    final scheme = Theme.of(context).colorScheme;
    final monday = _dayOnly(
      selected,
    ).subtract(Duration(days: selected.weekday - 1));
    final todayKey = calendarDate(today);
    final still = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth / 7;
                return TweenAnimationBuilder<double>(
                  key: ValueKey(monday),
                  tween: Tween(end: (selected.weekday - 1).toDouble()),
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 310),
                  curve: const Cubic(.23, 1, .32, 1.06),
                  builder: (_, tweenIndex, child) => AnimatedBuilder(
                    animation: controller,
                    builder: (_, child) {
                      // 手势和相邻日动画使用真实页位置。跨日跳转时保留选中圆自己的弹性过渡。
                      final page =
                          !still &&
                              controller.hasClients &&
                              controller.position.hasContentDimensions
                          ? controller.page
                          : null;
                      final index =
                          page != null && (page - page.round()).abs() > .001
                          ? (selected.weekday - 1 + page - selectedPage).clamp(
                              0.0,
                              6.0,
                            )
                          : tweenIndex;
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: Offset((index + .5) * width - 18, 0),
                          child: Transform.scale(
                            scaleX: 1 + .36 * (index - index.round()).abs() * 2,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: scheme.primary,
                                boxShadow: [
                                  BoxShadow(
                                    color: scheme.primary.withValues(
                                      alpha: .24,
                                    ),
                                    blurRadius: 9,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final d = monday.add(Duration(days: i));
                      final isSelected =
                          calendarDate(d) == calendarDate(selected);
                      final isToday = calendarDate(d) == todayKey;
                      final past = calendarDate(d).compareTo(todayKey) < 0;
                      final courses = coursesOn(d), count = courses.length;
                      final text = isSelected
                          ? scheme.onPrimary
                          : isToday
                          ? scheme.primary
                          : tones.ink;
                      return Semantics(
                        button: true,
                        selected: isSelected,
                        label:
                            '${d.month}月${d.day}日 ${_weekday(d)}，${count == 0 ? '没课' : '$count 节课'}',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          // 换日期时给一下选择震动，和系统日历、滚轮一致；点已选中的那天不震。
                          onTap: () {
                            if (!isSelected) HapticFeedback.selectionClick();
                            onSelect(d);
                          },
                          child: ExcludeSemantics(
                            child: Column(
                              children: [
                                Text(
                                  timetableWeekdayNames[i],
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? scheme.primary
                                        : tones.inkSoft,
                                    shadows: tones.glow,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                SizedBox.square(
                                  dimension: 36,
                                  child: Center(
                                    child: AnimatedDefaultTextStyle(
                                      duration: still
                                          ? Duration.zero
                                          : const Duration(milliseconds: 120),
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: text,
                                        shadows: isSelected ? null : tones.glow,
                                      ),
                                      child: Text('${d.day}'),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 4,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      for (final c in courses.take(3))
                                        Container(
                                          width: 4,
                                          height: 4,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _colorOf(
                                              context,
                                              term,
                                              c.course,
                                            ).withValues(alpha: past ? .5 : 1),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.subtitle, {this.action});
  final String title;
  final String? subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final tones = _Tones.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: tones.ink,
                    shadows: tones.glow,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: tones.inkSoft,
                        shadows: tones.glow,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

Color _chipText(BuildContext context, Color color) =>
    Theme.of(context).brightness == Brightness.dark
    ? Color.lerp(color, Colors.white, .35)!
    : Color.lerp(color, Colors.black, .38)!;

class _Hero extends StatelessWidget {
  const _Hero({
    required this.lesson,
    required this.onTap,
    required this.color,
    this.minute,
    this.ongoing = false,
    this.past = false,
  });
  final _DailyCourse lesson;
  final Color color;
  final int? minute;
  final bool ongoing, past;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final course = lesson.course;
    final start = _start(lesson), end = _end(lesson);
    final now = minute;
    final caption = ongoing
        ? '上课中'
        : now != null
        ? '下一节'
        : past
        ? '已结束'
        : '第一节课';
    final meta = [
      if (course.location case final room? when room.isNotEmpty)
        (Icons.place_outlined, room),
      if (course.teacher case final teacher? when teacher.isNotEmpty)
        (Icons.person_outline_outlined, teacher),
    ];
    return SkyCard(
      onTap: onTap,
      color: color,
      background: _Tones.of(context).cell,
      title: course.name,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LiveDot(color: color, live: ongoing),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              '$caption · 第 ${course.startSection}–${course.endSection} 节',
            ),
          ),
        ],
      ),
      details: meta.isEmpty
          ? null
          : Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final (icon, label) in meta)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ongoing && now != null) ...[
            LinearProgressIndicator(
              value: (now - start) / (end - start),
              color: color,
              backgroundColor: color.withValues(alpha: .14),
              minHeight: 5,
              borderRadius: BorderRadius.circular(5),
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                '${lesson.start} – ${lesson.end}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (now != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: ongoing ? '距下课 ' : '距上课 '),
                      TextSpan(
                        text: '${(ongoing ? end : start) - now}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: _chipText(context, color),
                        ),
                      ),
                      const TextSpan(text: ' 分钟'),
                    ],
                  ),
                  semanticsLabel: ongoing
                      ? '已上 ${now - start} / ${end - start} 分钟，距下课 ${end - now} 分钟'
                      : '距上课 ${start - now} 分钟',
                )
              else
                Text('共 ${end - start} 分钟'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot({super.key, required this.color, required this.live});
  final Color color;
  final bool live;
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.live && !MediaQuery.disableAnimationsOf(context)) {
      pulse.repeat(count: 3);
    } else {
      pulse.stop();
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: pulse,
    builder: (context, _) => Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: widget.color,
        shape: BoxShape.circle,
        boxShadow: [
          if (pulse.isAnimating)
            BoxShadow(
              color: widget.color.withValues(alpha: 1 - pulse.value),
              spreadRadius: 6 * pulse.value,
            ),
        ],
      ),
    ),
  );
}

class _Calm extends StatelessWidget {
  const _Calm({
    required this.title,
    this.kicker,
    this.subtitle,
    this.child,
    this.compact = false,
  });
  final String title;
  final String? kicker, subtitle;
  final Widget? child;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context), scheme = Theme.of(context).colorScheme;
    if (compact) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: _Tones.of(context).cell,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: ios.secondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (kicker != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      kicker!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            if (child != null) ...[const SizedBox(height: 12), child!],
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SkyCard(
          background: _Tones.of(context).cell,
          title: title,
          label: Text(kicker ?? '今日安排'),
          details: subtitle == null ? null : Text(subtitle!),
        ),
        if (child != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _Tones.of(context).cell,
              borderRadius: BorderRadius.circular(22),
            ),
            child: child,
          ),
      ],
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats(this.items);
  final List<(String, String)> items;
  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Row(
      children: [
        for (final (i, (value, label)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _Tones.of(context).tile,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyle(fontSize: 12, color: ios.secondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _NextUp extends StatelessWidget {
  const _NextUp({
    required this.lesson,
    required this.color,
    required this.when,
    required this.after,
    required this.onTap,
  });
  final _DailyCourse lesson;
  final Color color;
  final String when, after;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final course = lesson.course;
    final details = [
      if (course.location case final room? when room.isNotEmpty) room,
      if (course.teacher case final t? when t.isNotEmpty) t,
    ].join(' · ');
    return IosPressable(
      pressedScale: .97,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _Tones.of(context).tile,
          borderRadius: BorderRadius.circular(18),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 5,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      course.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: ios.secondary),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    when,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    after,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 竖向时间轴：节点表示状态（实心＝上课中，淡课程色＝已结束），
/// 今天在当前时刻插一条「现在」线，空档超过半小时标出来。
class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.courses,
    required this.colorOf,
    required this.onTap,
    this.minute,
    this.ongoing = -1,
    this.next = -1,
    this.ended = false,
  });
  final List<_DailyCourse> courses;
  final Color Function(CourseBlock) colorOf;
  final ValueChanged<CourseBlock> onTap;
  final int? minute;
  final int ongoing, next;

  /// 已过去的日期：全部按结束样式画。
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final rows = <Widget>[];
    // 没有正在上的课时，「现在」线插在下一节前面。
    final nowBefore = minute != null && ongoing < 0 ? next : -1;
    for (final (i, lesson) in courses.indexed) {
      if (i > 0 && _timed(courses[i - 1]) && _timed(lesson)) {
        final gap = _start(lesson) - _end(courses[i - 1]);
        if (gap >= 30) {
          final lunch =
              _end(courses[i - 1]) <= 12 * 60 && _start(lesson) >= 13 * 60;
          rows.add(_GapRow('${lunch ? '午休' : '空档'} $gap 分钟'));
        }
      }
      if (i == nowBefore) rows.add(_NowRow(minute!, first: i == 0));
      final done = ended || (minute != null && _end(lesson) <= minute!);
      final isOngoing = i == ongoing;
      String? tag;
      Color? tagColor;
      if (isOngoing) {
        tag = '上课中';
        tagColor = scheme.primary;
      } else if (i == next && minute != null) {
        if (ongoing >= 0) {
          tag = '下一节';
          tagColor = colorOf(lesson.course);
        } else {
          final wait = _start(lesson) - minute!;
          tag = wait < 60 ? '$wait 分钟后' : '${wait ~/ 60} 小时后';
          tagColor = scheme.primary;
        }
      } else if (done) {
        tag = '已结束';
        tagColor = ios.secondary;
      } else {
        tag = '待上课';
        tagColor = colorOf(lesson.course);
      }
      rows.add(
        _LessonRow(
          lesson: lesson,
          color: colorOf(lesson.course),
          first: i == 0 && nowBefore != 0,
          last: i == courses.length - 1,
          done: done,
          ongoing: isOngoing,
          tag: tag,
          tagColor: tagColor,
          onTap: () => onTap(lesson.course),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: _Tones.of(context).cell,
          borderRadius: BorderRadius.circular(23),
        ),
        child: Column(children: rows),
      ),
    );
  }
}

const _timeColumn = 52.0, _nodeColumn = 22.0;

/// 时间轴的竖线：[top] 为假时从节点处（距顶 [offset]）往下画，[bottom] 为假时只画到节点。
class _Rail extends StatelessWidget {
  const _Rail({
    this.top = true,
    this.bottom = true,
    this.dashed = false,
    this.offset = 35,
  });
  final bool top, bottom, dashed;
  final double offset;
  @override
  Widget build(BuildContext context) => Positioned(
    left: 14 + _timeColumn + _nodeColumn / 2 - 1,
    width: 2,
    top: top ? 0 : offset,
    bottom: bottom ? 0 : null,
    height: bottom ? null : offset,
    child: CustomPaint(
      painter: _RailPainter(IosColors.of(context).separator, dashed),
    ),
  );
}

class _RailPainter extends CustomPainter {
  const _RailPainter(this.color, this.dashed);
  final Color color;
  final bool dashed;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (!dashed) return canvas.drawRect(Offset.zero & size, paint);
    for (var y = 0.0; y < size.height; y += 6) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 3), paint);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.color != color || old.dashed != dashed;
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({
    required this.lesson,
    required this.color,
    required this.first,
    required this.last,
    required this.done,
    required this.ongoing,
    required this.onTap,
    this.tag,
    this.tagColor,
  });
  final _DailyCourse lesson;
  final Color color;
  final bool first, last, done, ongoing;
  final String? tag;
  final Color? tagColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final course = lesson.course;
    final details = [
      if (course.location case final room? when room.isNotEmpty) room,
      if (course.teacher case final t? when t.isNotEmpty) t,
    ].join(' · ');
    // 上完的课字色退半档、节点留淡课程色，不整行变灰。
    final strong = ongoing
        ? scheme.primary
        : done
        ? Color.lerp(scheme.onSurface, ios.secondary, .4)!
        : scheme.onSurface;
    return IosPressable(
      onTap: onTap,
      child: Stack(
        children: [
          if (!last)
            Positioned(
              left: 94,
              right: 16,
              bottom: 0,
              child: Divider(height: 1, thickness: .6, color: ios.separator),
            ),
          if (!(first && last))
            first
                ? const _Rail(top: false)
                : last
                ? const _Rail(bottom: false)
                : const _Rail(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 15, 16, 15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: _timeColumn,
                  child: _timed(lesson)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              lesson.start!,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: strong,
                              ),
                            ),
                            Text(
                              lesson.end!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ios.secondary,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          '第 ${course.startSection}–${course.endSection} 节',
                          style: TextStyle(fontSize: 12.5, color: strong),
                        ),
                ),
                SizedBox(
                  width: _nodeColumn,
                  child: Padding(
                    padding: EdgeInsets.zero,
                    child: Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: ongoing ? scheme.primary : color,
                          boxShadow: [
                            if (ongoing)
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: .2),
                                spreadRadius: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: strong,
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: ios.secondary),
                        ),
                    ],
                  ),
                ),
                if (tag != null)
                  Container(
                    margin: const EdgeInsets.only(left: 8, top: 1),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tagColor!.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      tag!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _chipText(context, tagColor!),
                      ),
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

class _GapRow extends StatelessWidget {
  const _GapRow(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const _Rail(dashed: true),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          14 + _timeColumn + _nodeColumn + 6,
          4,
          16,
          4,
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: IosColors.of(context).secondary,
          ),
        ),
      ),
    ],
  );
}

/// 当前时刻的红线，和系统日历一致。
class _NowRow extends StatelessWidget {
  const _NowRow(this.minute, {required this.first});
  final int minute;

  /// 排在第一行时竖线只从红点往下画。
  final bool first;
  @override
  Widget build(BuildContext context) {
    final red = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFF6961)
        : const Color(0xFFFF3B30);
    final clock = '${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')}';
    return Semantics(
      label: '现在 $clock',
      child: ExcludeSemantics(
        child: Stack(
          children: [
            _Rail(top: !first, offset: 10),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 16, 2),
              child: Row(
                children: [
                  SizedBox(
                    width: _timeColumn,
                    child: Text(
                      clock,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: red,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: _nodeColumn,
                    child: Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: red,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: Container(height: 1.5, color: red)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 接下来几天：横向卡片按时间列出每门课，点卡片切到那天。
class _Upcoming extends StatelessWidget {
  const _Upcoming({
    required this.days,
    required this.today,
    required this.coursesOn,
    required this.colorOf,
    required this.onSelect,
  });
  final List<DateTime> days;
  final DateTime today;
  final List<_DailyCourse> Function(DateTime) coursesOn;
  final Color Function(CourseBlock) colorOf;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return SizedBox(
      height: 158 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final d = days[i];
          final list = coursesOn(d);
          final gap = _dayOnly(d).difference(_dayOnly(today)).inDays;
          return IosPressable(
            pressedScale: .96,
            onTap: () => onSelect(d),
            child: Container(
              width: 156,
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
              decoration: BoxDecoration(
                color: _Tones.of(context).cell,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _weekday(d),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        switch (gap) {
                          1 => '明天',
                          2 => '后天',
                          _ => '${d.month}/${d.day}',
                        },
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ios.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        '没课',
                        style: TextStyle(fontSize: 13.5, color: ios.secondary),
                      ),
                    )
                  else
                    for (final lesson in list.take(2))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Container(
                              width: 4,
                              height: 26 * scale,
                              decoration: BoxDecoration(
                                color: colorOf(lesson.course),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    lesson.start ??
                                        '第 ${lesson.course.startSection} 节',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: ios.secondary,
                                    ),
                                  ),
                                  Text(
                                    lesson.course.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  if (list.length > 2)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '还有 ${list.length - 2} 节',
                        style: TextStyle(fontSize: 11, color: ios.secondary),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

String _examCountdownText(LocalExam exam, DateTime today, DateTime now) {
  if (exam.isOngoing(now)) return '考试中';
  final days = exam.daysUntil(today);
  if (days <= 0) return '今天';
  if (days == 1) return '明天';
  return '$days 天后';
}

String _examDateLabel(LocalExam exam) {
  final d = exam.parsedDate;
  if (d == null) return exam.date;
  return '${d.month}月${d.day}日 ${_weekday(d)}';
}

Color _examColor(BuildContext context, LocalTerm term, LocalExam exam) =>
    courseColorSetting(term.appearance) ??
    getCourseColor(
      exam.name,
      palette: TimetableColors.of(context).coursePalette,
      slots: CourseColorSlots.of(context),
    ).withValues(alpha: 1);

/// 方案 A 升格主卡：无课 / 课已上完 / 历史日期时，若 45 天内有考试，在主卡位展示最近一场考试。
class _ExamHero extends StatelessWidget {
  const _ExamHero({
    required this.exam,
    required this.totalUpcoming,
    required this.today,
    required this.now,
    required this.onTap,
  });
  final LocalExam exam;
  final int totalUpcoming;
  final DateTime today, now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ongoing = exam.isOngoing(now);
    final days = exam.daysUntil(today);
    final badge = ongoing
        ? '考试中'
        : days <= 0
        ? '今天考试'
        : days == 1
        ? '最近考试 · 明天'
        : '最近考试 · 还有 $days 天';
    final place = [
      if (exam.location.isNotEmpty) exam.location,
      if (exam.seat.isNotEmpty) exam.seat,
    ].join(' · ');
    final meta = [
      if (place.isNotEmpty) (Icons.place_outlined, place),
      (Icons.event_outlined, _examDateLabel(exam)),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = Theme.of(context).colorScheme.onSurface;
    final soft = IosColors.of(context).secondary;
    // 考试统一用琥珀色；考试进行中换绿色。
    final accent = ongoing ? const Color(0xFF10B981) : const Color(0xFFE8890C);
    final chipInk = _chipText(context, accent);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: IosPressable(
        pressedScale: .98,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _Tones.of(context).cell,
            borderRadius: BorderRadius.circular(25),
            boxShadow: dark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .04),
                      offset: const Offset(0, 2),
                      blurRadius: 10,
                    ),
                  ],
          ),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 24,
                bottom: 24,
                width: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(3),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 17, 19, 16),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                  child: IconTheme(
                    data: IconThemeData(color: soft, size: 15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(
                                  alpha: dark ? .22 : .13,
                                ),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _LiveDot(color: accent, live: ongoing),
                                  const SizedBox(width: 6),
                                  Text(
                                    badge,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: chipInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '共 $totalUpcoming 场 ›',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: chipInk,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 11),
                        Text(
                          exam.name,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.24,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            for (final (icon, label) in meta)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      label,
                                      style: TextStyle(color: soft),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.only(top: 10),
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color: ink.withValues(alpha: .08),
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${exam.start} – ${exam.end}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '点击查看考试日历',
                                style: TextStyle(fontSize: 12, color: soft),
                              ),
                            ],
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
}

/// 方案 A 紧凑提醒条：正在上课 / 即将上课时挂在上课主卡下方，点击滚动到底部考试日历。
class _ExamAlertBar extends StatelessWidget {
  const _ExamAlertBar({
    required this.exam,
    required this.totalUpcoming,
    required this.today,
    required this.now,
    required this.onTap,
  });
  final LocalExam exam;
  final int totalUpcoming;
  final DateTime today, now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context), scheme = Theme.of(context).colorScheme;
    final days = exam.daysUntil(today);
    final ongoing = exam.isOngoing(now);
    final badgeTop = ongoing
        ? '进行'
        : days <= 0
        ? '今天'
        : '$days';
    final badgeBottom = ongoing || days <= 0 ? '考试' : '天后';
    final detail = [
      '${_examDateLabel(exam)} ${exam.start}',
      if (exam.location.isNotEmpty) exam.location,
      if (exam.seat.isNotEmpty) exam.seat,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: IosPressable(
        pressedScale: .98,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          decoration: BoxDecoration(
            color: _Tones.of(context).cell,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      badgeTop,
                      style: TextStyle(
                        fontSize: ongoing || days <= 0 ? 11.5 : 14,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        color: scheme.primary,
                      ),
                    ),
                    Text(
                      badgeBottom,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '最近考试 · ${exam.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: ios.secondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$totalUpcoming 场 ›',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 首页底部的完整考试日历：月历打点可筛选 + 待考列表 + 已结束折叠区。
class _ExamCalendarCard extends StatefulWidget {
  const _ExamCalendarCard({
    required this.term,
    required this.upcoming,
    required this.finished,
    required this.today,
    required this.now,
    required this.onTapExam,
  });
  final LocalTerm term;
  final List<LocalExam> upcoming, finished;
  final DateTime today, now;
  final ValueChanged<LocalExam> onTapExam;

  @override
  State<_ExamCalendarCard> createState() => _ExamCalendarCardState();
}

class _ExamCalendarCardState extends State<_ExamCalendarCard> {
  late DateTime month;
  String? selectedDate;
  bool showFinished = false;

  @override
  void initState() {
    super.initState();
    final first = widget.upcoming.firstOrNull?.parsedDate ?? widget.today;
    month = DateTime(first.year, first.month, 1);
  }

  void shiftMonth(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta, 1);
    selectedDate = null;
  });

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context), scheme = Theme.of(context).colorScheme;
    final tones = _Tones.of(context);
    final todayKey = calendarDate(widget.today);
    final upcomingByDate = <String, List<LocalExam>>{};
    final finishedByDate = <String, List<LocalExam>>{};
    for (final e in widget.upcoming) {
      (upcomingByDate[e.date] ??= []).add(e);
    }
    for (final e in widget.finished) {
      (finishedByDate[e.date] ??= []).add(e);
    }

    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leadingBlanks = DateTime(month.year, month.month, 1).weekday - 1;
    final visibleUpcoming = selectedDate == null
        ? widget.upcoming
        : widget.upcoming.where((e) => e.date == selectedDate).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: tones.cell,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '${month.year} 年 ${month.month} 月',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const Spacer(),
                if (selectedDate != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () => setState(() => selectedDate = null),
                      child: Text(
                        '查看全部',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: Icon(
                    Icons.chevron_left_rounded,
                    size: 20,
                    color: ios.secondary,
                  ),
                  onPressed: () => shiftMonth(-1),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: ios.secondary,
                  ),
                  onPressed: () => shiftMonth(1),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final w in timetableWeekdayNames)
                  Expanded(
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: ios.secondary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: leadingBlanks + daysInMonth,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
                childAspectRatio: 1.05,
              ),
              itemBuilder: (context, index) {
                if (index < leadingBlanks) return const SizedBox.shrink();
                final dayNum = index - leadingBlanks + 1;
                final key = calendarDate(
                  DateTime(month.year, month.month, dayNum),
                );
                final isToday = key == todayKey;
                final isSelected = key == selectedDate;
                final activeList = upcomingByDate[key] ?? const [];
                final doneList = finishedByDate[key] ?? const [];
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      setState(() => selectedDate = isSelected ? null : key),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? scheme.primary.withValues(alpha: .12)
                          : null,
                      borderRadius: BorderRadius.circular(10),
                      border: isSelected
                          ? Border.all(
                              color: scheme.primary.withValues(alpha: .5),
                            )
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: isToday
                              ? BoxDecoration(
                                  color: scheme.primary,
                                  shape: BoxShape.circle,
                                )
                              : null,
                          child: Text(
                            '$dayNum',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isToday || activeList.isNotEmpty
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isToday
                                  ? scheme.onPrimary
                                  : activeList.isNotEmpty
                                  ? scheme.onSurface
                                  : ios.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          height: 5,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final e in activeList.take(3))
                                Container(
                                  width: 4.5,
                                  height: 4.5,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: .8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _examColor(context, widget.term, e),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              if (activeList.isEmpty && doneList.isNotEmpty)
                                Container(
                                  width: 4.5,
                                  height: 4.5,
                                  decoration: BoxDecoration(
                                    color: ios.secondary.withValues(alpha: .45),
                                    shape: BoxShape.circle,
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
            Divider(height: 20, thickness: .6, color: ios.separator),
            if (visibleUpcoming.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  selectedDate == null ? '未来 45 天暂无待考科目' : '所选日期没有待考科目',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: ios.secondary),
                ),
              )
            else
              for (final (i, e) in visibleUpcoming.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                IosPressable(
                  pressedScale: .98,
                  onTap: () => widget.onTapExam(e),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: tones.tile,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 32,
                          decoration: BoxDecoration(
                            color: _examColor(context, widget.term, e),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  '${_examDateLabel(e)} ${e.start}–${e.end}',
                                  if (e.location.isNotEmpty) e.location,
                                  if (e.seat.isNotEmpty) e.seat,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ios.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _examCountdownText(e, widget.today, widget.now),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: e.daysUntil(widget.today) <= 7
                                ? scheme.primary
                                : ios.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            if (widget.finished.isNotEmpty) ...[
              Divider(height: 20, thickness: .6, color: ios.separator),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => showFinished = !showFinished),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Text(
                        '已结束的考试（${widget.finished.length} 场）',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: ios.secondary,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        showFinished
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: ios.secondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (showFinished) ...[
                const SizedBox(height: 8),
                for (final (i, e) in widget.finished.indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Opacity(
                    opacity: .6,
                    child: IosPressable(
                      pressedScale: .98,
                      onTap: () => widget.onTapExam(e),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tones.tile,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  Text(
                                    [
                                      '${_examDateLabel(e)} ${e.start}',
                                      if (e.location.isNotEmpty) e.location,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: ios.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '已结束',
                              style: TextStyle(
                                fontSize: 12,
                                color: ios.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}
