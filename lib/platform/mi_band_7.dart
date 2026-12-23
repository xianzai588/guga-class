import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../features/workspaces/transfer.dart';
import '../features/workspaces/workspace.dart';
import '../periods_page.dart' show clockMinutes;

/// 只导出显示用的字段。重复课次引用同一份名称和地点，避免在手环上解析整个存档。
String _schedule(LocalTerm term) {
  final labels = <(String, String, bool), int>{};
  final events = <List<int>>[];
  String clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  void add(
    DateTime day,
    int start,
    int end,
    String name,
    String room,
    bool exam,
  ) {
    if (start < 0 || end > 1440 || start >= end) {
      throw FormatException('请检查「$name」的起止时间');
    }
    final key = (clean(name), clean(room), exam);
    final label = labels.putIfAbsent(key, () => labels.length);
    // UTC 零点的天数只表示校历日期，时分另存为当天分钟数。
    events.add([
      day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay,
      start,
      end,
      label,
    ]);
  }

  for (final e in courseOccurrences(term)) {
    if (e.week > term.weeks) continue;
    add(
      e.day,
      clockMinutes(e.start),
      clockMinutes(e.end),
      e.course.name,
      e.course.location ?? '',
      false,
    );
  }
  for (final e in term.exams) {
    final date = e.parsedDate;
    if (date == null) throw FormatException('请检查「${e.name}」的考试日期');
    add(date, e.startMinute, e.endMinute, e.name, e.location, true);
  }
  if (events.isEmpty) throw const FormatException('课表里还没有课程或考试');
  events.sort((a, b) {
    for (var i = 0; i < a.length; i++) {
      final order = a[i].compareTo(b[i]);
      if (order != 0) return order;
    }
    return 0;
  });
  final data = jsonEncode({
    'labels': [
      for (final (name, room, exam) in labels.keys) [name, room, exam],
    ],
    'events': events,
  });
  // 这是本应用的内存预算，超限时拒绝导出，不能悄悄丢课。
  if (utf8.encode(data).length > 32 * 1024) {
    throw const FormatException('手环课表过大，请拆分课表后再导出');
  }
  return data;
}

/// 小米手环 7 的 .bin 是扁平的设备 ZIP 包，图标以 .png 命名，内容为 Zepp TGA。
Future<Uint8List> miBand7Package(LocalTerm term) async {
  final data = _schedule(term);
  const path = 'assets/mi_band_7';
  final page = await rootBundle.loadString('$path/index.js');
  // 把整个 JSON 编成一个字符串字面量，课名、地点不会被解释为脚本。
  final script = page.replaceFirst('/* GUGA_DATA */null', jsonEncode(data));
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'app.json',
        await rootBundle.loadString('$path/app.json'),
      ),
    )
    ..addFile(
      ArchiveFile.string('app.js', await rootBundle.loadString('$path/app.js')),
    )
    ..addFile(ArchiveFile.string('page/index.js', script))
    ..addFile(
      ArchiveFile.bytes(
        'assets/icon.png',
        Uint8List.sublistView(await rootBundle.load('$path/icon.tga')),
      ),
    )
    ..addFile(
      ArchiveFile.string('LICENSE', await rootBundle.loadString('LICENSE')),
    );
  return ZipEncoder().encodeBytes(archive);
}
