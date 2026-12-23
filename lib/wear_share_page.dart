import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'features/workspaces/archives.dart';
import 'features/workspaces/workspace.dart';
import 'platform/mi_band_7.dart';
import 'platform/wear_devices.dart';
import 'platform/wear_image.dart';
import 'platform/wear_packages.dart';
import 'platform/wear_schedule.dart';
import 'ui.dart';

typedef WearFile =
    Future<void> Function(Uint8List data, String mime, String name);

enum WearAlerts {
  wrist('课程和考试'),
  courses('仅课程'),
  off('关闭提醒');

  const WearAlerts(this.label);
  final String label;
}

typedef WearLive = ({
  WearAlerts Function() mode,
  bool Function() calendarOn,
  Future<void> Function(WearAlerts) alerts,
  Future<void> Function() calendar,
  Future<void> Function() test,
  Future<void> Function(WearEvent) send,
});

class WearSharePage extends StatelessWidget {
  const WearSharePage({
    super.key,
    required this.term,
    required this.share,
    this.live,
  });
  final LocalTerm term;
  final WearFile share;
  final WearLive? live;

  Future<void> choose(BuildContext context, BandFamily family) async {
    final model = family.models.length == 1
        ? family.models.first
        : await Navigator.push<BandModel>(
            context,
            MaterialPageRoute(
              builder: (context) => IosGroupedPage(
                title: family.name,
                maxWidth: 560,
                body: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                    IosGroup(
                      header: '选择型号',
                      children: [
                        for (final m in family.models)
                          IosRow(
                            title: m.name,
                            subtitle: switch (m.app) {
                              WristApp.mi7 => '离线应用 BIN · 通知 · 日历 · 图片',
                              WristApp.vela => '离线快应用 RPK · 通知 · 日历 · 图片',
                              WristApp.zepp => 'Zepp OS · 通知 · 日历 · 图片',
                              null =>
                                m.supportsImage
                                    ? '通知 · 日历 · 图片 ${m.size}'
                                    : '通知 · 日历',
                            },
                            onTap: () => Navigator.pop(context, m),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
    if (model == null || !context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _DevicePage(source: this, family: family, model: model),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => IosGroupedPage(
    title: '分享至手环',
    maxWidth: 560,
    body: ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        IosGroup(
          header: '选择品牌',
          footer:
              '正在分享「${term.name}」。使用手机通知时，需在配套应用中允许转发咕嘎的消息。离线应用只在支持安装的型号上提供。',
          children: [
            for (final f in bandFamilies)
              IosRow(
                title: f.name,
                icon: Icons.watch_rounded,
                tint: switch (f.name) {
                  '小米 / REDMI' => const Color(0xffff792f),
                  '华为' => const Color(0xffed4545),
                  'OPPO / 一加' => const Color(0xff27ae70),
                  '三星' => const Color(0xff4861ce),
                  '其他品牌' => const Color(0xff83858e),
                  _ => Theme.of(context).colorScheme.primary,
                },
                subtitle: f.models.length == 1 ? f.models.first.name : null,
                onTap: () => choose(context, f),
              ),
          ],
        ),
      ],
    ),
  );
}

class _DevicePage extends StatefulWidget {
  const _DevicePage({
    required this.source,
    required this.family,
    required this.model,
  });
  final WearSharePage source;
  final BandFamily family;
  final BandModel model;
  @override
  State<_DevicePage> createState() => _DeviceState();
}

class _DeviceState extends State<_DevicePage> {
  LocalTerm get term => widget.source.term;
  WearLive? get live => widget.source.live;
  BandModel get model => widget.model;
  String get name => archiveFileName(wearLine(term.name, 40));
  bool busy = false;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on FormatException catch (e) {
      if (mounted) showDockToast(context, e.message);
    } catch (_) {
      if (mounted) showDockToast(context, '操作未完成，请检查系统权限或文件分享设置');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> exportApp() async {
    final (data, suffix) = switch (model.app!) {
      WristApp.mi7 => (await miBand7Package(term), 'band7-1.5.bin'),
      WristApp.vela => await velaExport(term, model),
      WristApp.zepp => await zeppExport(term),
    };
    if (mounted) {
      await widget.source.share(
        data,
        suffix.endsWith('.zip')
            ? 'application/zip'
            : 'application/octet-stream',
        '$name-$suffix',
      );
    }
  }

  Future<void> exportCalendar() async {
    final events = wearEvents(term);
    final today = calendarDate(schoolToday());
    final week = calendarDate(schoolToday().add(const Duration(days: 7)));
    final group = await showIosActions(
      context,
      title: '包含课程和考试',
      actions: const ['未来 7 天', '整张课表'],
    );
    if (group == null || !mounted) return;
    final all = group == '整张课表';
    final selected = all
        ? events
        : events
              .where(
                (e) =>
                    e.date.compareTo(today) >= 0 && e.date.compareTo(week) < 0,
              )
              .toList();
    if (selected.isEmpty) throw const FormatException('未来 7 天没有课程或考试');
    final data = wearCalendar(selected, term.advance);
    await widget.source.share(
      utf8.encode(data),
      'text/calendar',
      '$name-${all ? "全部" : "七天"}-提醒.ics',
    );
  }

  Future<void> image() async {
    final lessons = wearEvents(term);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _PicturePage(
          model: model,
          events: lessons,
          send: widget.source.share,
          name: name,
        ),
      ),
    );
  }

  Future<void> sendNext() async {
    final event = wristNext(wearEvents(term), DateTime.now());
    if (event == null) throw const FormatException('这张课表已没有后续安排');
    await live!.send(event);
  }

  Future<void> chooseAlerts() async {
    final choice = await showIosActions(
      context,
      title: '当前课表的手机提醒',
      actions: [for (final mode in WearAlerts.values) mode.label],
      subtitles: const {
        '课程和考试': '手环短通知，优先显示时间、课名和教室',
        '仅课程': '使用咕嘎原有的手机课前提醒',
        '关闭提醒': '同时关闭手机与手环的自动提醒',
      },
    );
    if (choice == null || !mounted) return;
    await live!.alerts(WearAlerts.values.firstWhere((m) => m.label == choice));
  }

  @override
  Widget build(BuildContext context) {
    final app = model.app;
    final tint = Theme.of(context).colorScheme.primary;
    final phone = live;
    final lead = term.advance == 0 ? '上课时' : '提前 ${term.advance} 分钟';
    return IosGroupedPage(
      title: model.name,
      maxWidth: 560,
      busy: busy,
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          if (app != null)
            IosGroup(
              header: '离线倒计时与今日课程',
              footer: switch (app) {
                WristApp.mi7 => '通过兼容的安装工具发送到小米手环 7。上滑看今天，下滑返回倒计时。课表有变动时需重新导出。',
                WristApp.vela =>
                  '需设备固件和安装工具支持 Vela 快应用。上下滑动切换页面。课表变动后重新导出。${Platform.isAndroid ? '' : '请在电脑上用小米工具编译工程。'}',
                WristApp.zepp =>
                  '使用 Zepp 开发者工具安装，需支持相应的开发者模式。请勿与小米手环 7 的安装包混用。',
              },
              children: [
                IosRow(
                  icon: Icons.watch_rounded,
                  tint: tint,
                  title: switch (app) {
                    WristApp.mi7 => '导出手环应用 BIN',
                    WristApp.vela =>
                      Platform.isAndroid ? '导出快应用 RPK' : '导出 Vela 工程 ZIP',
                    WristApp.zepp => '导出 Zepp 工程 ZIP',
                  },
                  subtitle: '${model.size} · ${term.name}',
                  onTap: () => run(exportApp),
                ),
              ],
            ),
          if (phone != null)
            IosGroup(
              header: '通过手机提醒',
              footer:
                  '在「${widget.family.notificationPath(model)}」中允许咕嘎。保持蓝牙连接，锁屏后测试。手机无法确认手环是否收到通知。',
              children: [
                IosRow(
                  icon: Icons.notifications_active_rounded,
                  tint: const Color(0xffff9f0a),
                  title: '自动提醒',
                  subtitle: phone.mode() == WearAlerts.off
                      ? '已关闭 · 可选课程和考试'
                      : '${phone.mode().label} · $lead',
                  onTap: () => run(chooseAlerts),
                ),
                IosRow(
                  icon: Icons.send_rounded,
                  title: '发送当前或下一项',
                  subtitle: '将课名、地点和时间发到手机通知栏',
                  onTap: () => run(sendNext),
                ),
                IosRow(
                  icon: Icons.vibration_rounded,
                  title: '测试手环通知',
                  subtitle: '5 秒后发送一条测试提醒',
                  onTap: () => run(phone.test),
                ),
              ],
            ),
          IosGroup(
            header: '课表与日历',
            footer:
                '${phone == null ? "存档或非当前课表只导出文件，不改变手机设置。" : ""}将 ICS 导入手机日历，再在${widget.family.companion}开启日历通知或日程同步。重复导入或同时开启课前提醒可能收到多次通知。',
            children: [
              if (phone != null)
                IosRow(
                  icon: Icons.sync_rounded,
                  title: phone.calendarOn() ? '系统日历同步已开启' : '同步到系统日历',
                  subtitle: '跟随当前课表更新，仅课程，不设闹钟',
                  onTap: phone.calendarOn() ? null : () => run(phone.calendar),
                ),
              IosRow(
                icon: Icons.event_rounded,
                tint: const Color(0xffff453a),
                title: '导出提醒日历 ICS',
                subtitle: '课程与考试 · $lead · 可选 7 天或全部',
                onTap: () => run(exportCalendar),
              ),
              if (model.supportsImage)
                IosRow(
                  icon: Icons.image_rounded,
                  tint: const Color(0xff34c759),
                  title: '生成课表图片',
                  subtitle: '${model.size} · 适用于支持相册表盘的型号',
                  onTap: () => run(image),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PicturePage extends StatefulWidget {
  const _PicturePage({
    required this.model,
    required this.events,
    required this.send,
    required this.name,
  });
  final BandModel model;
  final List<WearEvent> events;
  final WearFile send;
  final String name;
  @override
  State<_PicturePage> createState() => _PictureState();
}

class _PictureState extends State<_PicturePage> {
  late final dates = widget.events.map((e) => e.date).toSet().toList();
  late int selected = dates.indexOf(
    (wristNext(widget.events, DateTime.now()) ?? widget.events.first).date,
  );
  ClockSpace clock = ClockSpace.top;
  int page = 0;
  bool busy = false;

  void select(int day) => setState(() {
    selected = day;
    page = 0;
  });

  Future<void> pickDay() async {
    final day = await showIosDatePicker(
      context,
      initial: DateTime.parse(dates[selected]),
      title: '选择有课或考试的日期',
    );
    if (day == null || !mounted) return;
    final index = dates.indexOf(calendarDate(day));
    if (index < 0) {
      showDockToast(context, '这天没有课程或考试');
      return;
    }
    select(index);
  }

  Future<void> changeClock() async {
    final choice = await showIosActions(
      context,
      title: '给表盘时间留出位置',
      actions: ClockSpace.values.map((c) => c.label).toList(),
    );
    if (choice != null && mounted) {
      setState(() {
        clock = ClockSpace.values.firstWhere((c) => c.label == choice);
        page = 0;
      });
    }
  }

  Future<void> send(WearImage painter) async {
    if (busy) return;
    setState(() => busy = true);
    final file = '${widget.name}-${dates[selected]}-${page + 1}.png';
    try {
      final data = await painter.png();
      if (mounted) await widget.send(data, 'image/png', file);
    } catch (_) {
      if (mounted) showDockToast(context, '图片分享未完成，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final day = dates[selected];
    final lessons = widget.events.where((e) => e.date == day).toList();
    final painter = WearImage(model, lessons, clock, page);
    final height = MediaQuery.sizeOf(context).height.clamp(480, 900) * .4;
    final width = height * model.width / model.height;
    return IosGroupedPage(
      title: '课表图片',
      maxWidth: 560,
      busy: busy,
      actions: [
        IosTextButton(
          '分享',
          bold: true,
          onPressed: busy ? null : () => send(painter),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                model.capsule ? width / 2 : width * .14,
              ),
              child: CustomPaint(size: Size(width, height), painter: painter),
            ),
          ),
          if (painter.pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IosTextButton(
                  '上一页',
                  onPressed: page > 0 ? () => setState(() => page--) : null,
                ),
                Text('${page + 1} / ${painter.pages}'),
                IosTextButton(
                  '下一页',
                  onPressed: page + 1 < painter.pages
                      ? () => setState(() => page++)
                      : null,
                ),
              ],
            ),
          IosGroup(
            header: '${model.name} · ${model.size}',
            footer: '分享当前页 PNG，保存后在配套应用的相册表盘中选择。图片不会自动换日，时钟位置由表盘决定。',
            children: [
              IosRow(
                icon: Icons.event_rounded,
                title: day,
                subtitle: '${lessons.length} 项安排',
                onTap: pickDay,
              ),
              if (dates.length > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IosTextButton(
                      '上个课日',
                      onPressed: selected == 0
                          ? null
                          : () => select(selected - 1),
                    ),
                    IosTextButton(
                      '下个课日',
                      onPressed: selected + 1 == dates.length
                          ? null
                          : () => select(selected + 1),
                    ),
                  ],
                ),
              IosRow(
                icon: Icons.schedule_rounded,
                title: '时钟位置',
                value: clock.label,
                onTap: changeClock,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
