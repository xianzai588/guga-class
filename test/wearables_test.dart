import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/features/workspaces/transfer.dart'
    show backupSchedule;
import 'package:guga_schedule/platform/projection.dart';
import 'package:flutter/services.dart';
import 'package:guga_schedule/platform/wear_devices.dart';
import 'package:guga_schedule/platform/wear_image.dart';
import 'package:guga_schedule/platform/wear_packages.dart';
import 'package:guga_schedule/platform/wear_schedule.dart';
import 'package:guga_schedule/wear_share_page.dart';

LocalTerm fixture() {
  final t = LocalTerm.create('秋季学期的很长课表名称' * 4);
  for (var i = 0; i < 7; i++) {
    t.exams.add(
      LocalExam(
        id: 'exam$i',
        name: i == 0 ? '长课名</script>测验,;\\🚲' * 5 : '考试科目$i',
        location: '第一教学楼东区南楼 50$i',
        date: '2026-12-${i == 6 ? 31 : 30}',
        start: '${10 + i}:00',
        end: '${11 + i}:00',
        seat: '座位隐私',
        note: '备注隐私',
      ),
    );
  }
  return t;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('短通知仅在选中课程和考试后启用，闹钟按学校时间去除过期，存档不传递开关', () async {
    final t = fixture()..reminders = true;
    final mock =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    List<dynamic> alarms = [];
    mock.setMockMethodCallHandler(schedulePlatform, (call) async {
      if (call.method == 'project') {
        alarms = jsonDecode(call.arguments)['reminders'];
      }
      return null;
    });
    addTearDown(() => mock.setMockMethodCallHandler(schedulePlatform, null));
    expect(wristExamReminders(t, DateTime.utc(2026, 12, 30, 1, 49)).length, 7);
    final first = wristExamReminders(
      t,
      DateTime.utc(2026, 12, 30, 1, 50),
    ).first;
    expect(first['title'], startsWith('11:00 考试'));
    expect(first['body'], contains('501'));
    expect(
      first['time'],
      DateTime.utc(2026, 12, 30, 2, 50).millisecondsSinceEpoch,
    );
    expect(first.toString(), isNot(contains('隐私')));
    for (final e in t.exams) {
      e.date = calendarDate(schoolToday().add(const Duration(days: 2)));
    }
    await projectSchedule(t);
    expect(alarms, isEmpty);
    t.wristMode = true;
    await projectSchedule(t);
    expect(alarms, hasLength(7));
    expect(alarms.toString(), isNot(contains('隐私')));
    expect(LocalTerm.read(t.toJson()).wristMode, isTrue);
    expect(jsonDecode(backupSchedule(t))['table']['wristMode'], isNull);
    t.reminders = false;
    await projectSchedule(t);
    expect(alarms, isEmpty);
  });

  test('手环日历按学校时区编码，支持提醒、转义、UTF-8 折行、同名事件和零提前', () {
    final events = wearEvents(fixture());
    events.add(events.first);
    final calendar = wearCalendar(events, 10);
    expect(calendar.endsWith('END:VCALENDAR\r\n'), isTrue);
    final lines = calendar.split('\r\n');
    expect(lines.every((s) => utf8.encode(s).length <= 75), isTrue);
    final unfolded = calendar.replaceAll('\r\n ', '');
    expect(unfolded, contains('DTSTART:20261230T020000Z'));
    expect(unfolded, contains('DTEND:20261230T030000Z'));
    expect(unfolded, contains(r'测验\,\;\\🚲'));
    expect(unfolded, isNot(contains('隐私')));
    expect('BEGIN:VALARM'.allMatches(unfolded), hasLength(8));
    expect('TRIGGER:-PT10M'.allMatches(unfolded), hasLength(8));
    final ids = lines.where((s) => s.startsWith('UID:')).toSet();
    expect(ids, hasLength(8));
    final zero = wearCalendar(events, 0);
    expect(zero, contains('TRIGGER:PT0M'));
    expect(ids.every(zero.contains), isTrue);
  });

  test('通知使用当前或下一节，冲突优先考试，过期不发送', () {
    final list = wearEvents(fixture());
    final course = WearEvent(
      DateTime.utc(2026, 12, 30, 9),
      DateTime.utc(2026, 12, 30, 12),
      '数学',
      'A202',
      false,
      0,
    );
    final all = [course, ...list];
    expect(wristNext(all, DateTime.utc(2026, 12, 30, 1, 59)), course);
    expect(wristNext(all, DateTime.utc(2026, 12, 30, 2)), list.first);
    expect(wristNext(all, DateTime.utc(2026, 12, 30, 3)), list[1]);
    expect(wristNext(all, DateTime.utc(2026, 12, 31, 9)), isNull);
    final msg = wristMessage(list.first);
    expect(msg['title'], startsWith('10:00 考试'));
    expect(msg['body'], contains('500'));
    expect(msg['end'], DateTime.utc(2026, 12, 30, 3).millisecondsSinceEpoch);
    expect(msg.toString(), isNot(contains('隐私')));
  });

  test('图片按所有声明的像素尺寸输出，留白和翻页不会遗漏课程', () async {
    final lessons = wearEvents(fixture()).take(6).toList();
    final sizes = <String>{};
    for (final model in bandFamilies.expand((f) => f.models)) {
      if (!model.supportsImage || !sizes.add(model.size)) continue;
      for (final clock in ClockSpace.values) {
        final painter = WearImage(model, lessons, clock, 0);
        expect(painter.pages * painter.perPage, greaterThanOrEqualTo(6));
        expect((painter.pages - 1) * painter.perPage, lessThan(6));
        final png = ByteData.sublistView(
          await WearImage(model, lessons, clock, painter.pages - 1).png(),
        );
        expect(png.getUint32(16), model.width);
        expect(png.getUint32(20), model.height);
      }
    }
    expect(sizes.length, greaterThanOrEqualTo(12));
  });

  test('Vela 手机模板与工程用同一数据，课名不能关闭脚本标签，所有进度帧齐备', () async {
    final t = fixture();
    final models = bandFamilies.first.models;
    for (final m in [models[1], models[2], models[4]]) {
      final files = await velaFiles(t, m, compiled: true);
      expect(files['common/LICENSE.txt'], isNotEmpty);
      final manifest = jsonDecode(utf8.decode(files['manifest.json']!));
      expect(manifest['config']['designWidth'], m.capsule ? 192 : 288);
      final code = utf8.decode(files['pages/index/index.js']!);
      expect(code, isNot(contains('GUGA_SCHEDULE_V1')));
      expect(code, isNot(contains('隐私')));
      for (var i = 0; i <= 24; i++) {
        final raw = ByteData.sublistView(files['common/r$i.png']!);
        expect(raw.getUint32(16), m.width);
        expect(raw.getUint32(20), m.height);
      }
    }
    final (bytes, suffix) = await velaExport(t, models[1], project: true);
    expect(suffix, endsWith('.zip'));
    final z = ZipDecoder().decodeBytes(bytes, verify: true);
    final ux = utf8.decode(z.findFile('src/pages/index/index.ux')!.content);
    expect('</script>'.allMatches(ux), hasLength(1));
    expect(ux, isNot(contains('GUGA_SCHEDULE_V1')));
    expect(ux, isNot(contains('隐私')));
    expect(
      () => velaFiles(t, models.first, compiled: true),
      throwsFormatException,
    );
  });

  test('Amazfit 使用独立的 Zeus 入口、屏幕和 PNG 资源', () async {
    final (data, ext) = await zeppExport(fixture());
    expect(ext, 'amazfit-band7.zip');
    final z = ZipDecoder().decodeBytes(data, verify: true);
    expect(z.findFile('assets/band/raw/LICENSE.txt'), isNotNull);
    final manifest = jsonDecode(utf8.decode(z.findFile('app.json')!.content));
    final band = manifest['targets']['band'];
    expect(band['designWidth'], 194);
    expect((band['platforms'] as List).map((e) => e['deviceSource']), [
      252,
      253,
      254,
    ]);
    final js = utf8.decode(z.findFile('page/index.js')!.content);
    expect(js, contains('const compact = true'));
    expect(js, contains('Page({'));
    expect(js, isNot(contains('DeviceRuntimeCore')));
    expect(js, isNot(contains('隐私')));
    expect(z.findFile('assets/band/icon.png')!.content.take(4), [
      137,
      80,
      78,
      71,
    ]);
  });

  for (final dark in [false, true]) {
    testWidgets('手环分享在窄屏${dark ? "深色" : "浅色"}下切换设备、日历、图片和返回', (tester) async {
      tester.view.physicalSize = const Size(320, 630);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: WearSharePage(
            term: fixture(),
            share: (data, mime, file) async {
              sent.add(file);
            },
          ),
        ),
      );
      Future<void> tap(String value) async {
        final item = find.text(value).last;
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        await tester.tap(find.byTooltip('返回').last);
        await tester.pumpAndSettle();
      }

      await tap('华为');
      await tap('华为手环 9 / 10');
      expect(find.text('发送当前或下一项'), findsNothing);
      expect(find.text('导出手环应用 BIN'), findsNothing);
      await tap('导出提醒日历 ICS');
      await tap('整张课表');
      expect(sent.single, endsWith('.ics'));
      await tap('生成课表图片');
      await tap('下一页');
      await tap('时钟位置');
      await tap('底部留空');
      await tap('下个课日');
      expect(find.text('2026-12-31'), findsOneWidget);
      await back();
      await back();
      await tap('Garmin 佳明');
      expect(find.text('生成课表图片'), findsNothing);
      await back();
      expect(tester.takeException(), isNull);
    });
  }
}
