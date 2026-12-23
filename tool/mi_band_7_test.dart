// 运行方式见 docs/mi-band-7.md。用 Flutter 的测试运行器加载与手机相同的资产。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/school_import/import_draft.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/platform/mi_band_7.dart';

LocalTerm demo() {
  final term = LocalTerm.create('示例');
  final today = schoolToday();
  ImportDraft.capture(
    {
      'rows': [
        for (var day = 1; day <= 7; day++)
          for (final (name, room, section) in [
            ('高等数学', '理学楼 A302', 1),
            ('大学英语', '文科楼 206', 3),
            ('数据结构与算法', '实验楼 B405', 5),
            ('计算机网络', '信息楼 308', 9),
          ])
            {
              'name': name,
              'position': room,
              'day': day,
              'startSection': section,
              'endSection': section + 1,
              'weeks': [for (var week = 1; week <= term.weeks; week++) week],
            },
      ],
    },
    term,
    '示例',
  ).reconcileInto(term);
  term.exams.add(
    LocalExam(
      id: 'demo',
      name: '线性代数',
      date: calendarDate(today.add(const Duration(days: 1))),
      start: '19:00',
      end: '20:30',
      location: '一教 203',
    ),
  );
  return term;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('从咕嘎存档或示例生成本地手环包', () async {
    const input = String.fromEnvironment('GUGA_ARCHIVE');
    final LocalTerm term;
    if (input.isEmpty) {
      term = demo();
    } else {
      final archive = jsonDecode(await File(input).readAsString());
      if (archive is! Json ||
          archive['schema'] != 1 ||
          archive['table'] is! Json) {
        throw const FormatException('请使用咕嘎存档 .guga.json');
      }
      term = LocalTerm.read(archive['table']);
    }
    final bytes = await miBand7Package(term);
    final file = File(
      input.isEmpty ? 'output/guga-band7-demo.bin' : 'output/guga-band7.bin',
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    expect(await file.length(), bytes.length);
  });
}
