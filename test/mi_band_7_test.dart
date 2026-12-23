import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/school_import/import_draft.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/platform/mi_band_7.dart';
import 'package:timetable/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('手环包只含实际课次、考试和设备资源，按日期排序并复用标签', () async {
    final t = LocalTerm.create('隐私课表')..start = DateTime(2026, 9, 7);
    ImportDraft.capture(
      {
        'rows': [
          {
            'name': '概率论',
            'teacher': '隐私教师',
            'position': '旧教室',
            'day': 1,
            'startSection': 1,
            'endSection': 2,
            'weeks': [1, 2, 3, 4],
          },
        ],
      },
      t,
      '示例',
    ).reconcileInto(t);
    final course = t.blocks.single;
    const name = '数学");一';
    t.renameCourse(course.courseKey!, name);
    t.adjust(course, ScheduleOverrideType.cancel, {3});
    t.adjust(
      course,
      ScheduleOverrideType.reschedule,
      {1},
      target: (weekday: 2, startSection: 3, endSection: 4, newRoom: '南楼 201'),
    );
    t.datedPeriods.add(
      DatedPeriods.create(
        '秋季',
        DateTime(2026, 9, 8),
        DateTime(2026, 9, 8),
        ['08:00', '09:00', '10:15', '11:15'],
        ['08:45', '09:45', '11:00', '12:00'],
      ),
    );
    t.exams.add(
      LocalExam(
        id: 'e',
        name: '英语',
        date: '2026-09-07',
        start: '15:30',
        end: '17:00',
        location: '东楼',
        seat: '隐私座位',
        note: '隐私备注',
      ),
    );

    final zip = ZipDecoder().decodeBytes(await miBand7Package(t), verify: true);
    String read(String path) => utf8.decode(zip.findFile(path)!.content);
    expect(
      zip.files.map((f) => f.name),
      unorderedEquals([
        'app.js',
        'app.json',
        'page/index.js',
        'assets/icon.png',
        'LICENSE',
      ]),
    );
    final manifest = jsonDecode(read('app.json'));
    expect(manifest['module']['page']['pages'], ['page/index']);
    expect(manifest['designWidth'], 192);
    expect(manifest['permissions'], isEmpty);
    final icon = zip.findFile('assets/icon.png')!.content;
    expect(icon.sublist(12, 18), [100, 0, 100, 0, 32, 32]);
    expect(icon.sublist(18, 22), ascii.encode('SOMH'));
    expect(icon.length, 64 + 100 * 100 * 4);
    int alpha(int x, int y) => icon[64 + (100 * y + x) * 4 + 3];
    for (final x in [0, 99]) {
      for (final y in [0, 99]) {
        expect(alpha(x, y), 0);
      }
    }
    for (final n in [2, 50, 97]) {
      expect(alpha(n, 50), 255);
      expect(alpha(50, n), 255);
    }
    final script = read('page/index.js');
    expect(script, isNot(contains('隐私')));
    expect(script, isNot(contains('JSON.parse(')));
    final data = jsonDecode(
      RegExp(r'const data = (.*)').firstMatch(script)![1]!,
    );
    final rows = data[0] as String;
    final labels = data[1] as List;
    expect(labels.length, 3);
    expect(rows.length, 4 * 11);
    final events = <List<Object?>>[];
    for (var i = 0; i < rows.length; i += 11) {
      int field(int a, int b) =>
          int.parse(rows.substring(i + a, i + b), radix: 36);
      final start = field(0, 6);
      events.add([
        start ~/ 1440,
        start % 1440,
        start % 1440 + field(6, 9),
        ...(labels[field(9, 11)] as List),
      ]);
    }
    final monday = DateTime.utc(2026, 9, 7).millisecondsSinceEpoch ~/ 86400000;
    expect(events, [
      [monday, 930, 1020, '英语', '东楼', true],
      [monday + 1, 615, 720, name, '南楼 201', false],
      [monday + 7, 480, 580, name, '旧教室', false],
      [monday + 21, 480, 580, name, '旧教室', false],
    ]);
  });

  test('长课名和地点先在手机缩短，不写入整段原文，保留末尾教室号', () async {
    final t = LocalTerm.create('测试');
    t.exams.add(
      LocalExam(
        id: 'e',
        name: '计算机网络原理${'长' * 12000}',
        location: '南区\n  第三教学楼-305',
        date: '2026-12-30',
        start: '10:00',
        end: '11:30',
      ),
    );
    final zip = ZipDecoder().decodeBytes(await miBand7Package(t), verify: true);
    final page = utf8.decode(zip.findFile('page/index.js')!.content);
    expect(page, contains('计算机网络原…'));
    expect(page, contains('…教学楼-305'));
    expect(page, isNot(contains('长长')));
  });

  test('空课表、错误时间和超出内存预算的数据不得生成残缺的手环包', () async {
    final t = LocalTerm.create('测试');
    await expectLater(miBand7Package(t), throwsFormatException);
    t.exams.add(
      LocalExam(
        id: 'e',
        name: '测试',
        date: '2026-09-07',
        start: '10:00',
        end: '09:00',
      ),
    );
    await expectLater(miBand7Package(t), throwsFormatException);
    t.exams.single.end = '12:00';
    for (var n = 1; n <= 1120; n++) {
      t.exams.add(
        LocalExam(
          id: 'e$n',
          name: '同一科目',
          date: '2026-09-07',
          start: '10:00',
          end: '11:30',
        ),
      );
    }
    await expectLater(miBand7Package(t), throwsFormatException);
  });
}
