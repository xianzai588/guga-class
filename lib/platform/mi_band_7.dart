import 'dart:convert';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:timetable/timetable.dart' show getCourseColor;

import '../accent.dart';
import '../appearance_page.dart' show courseColorSetting;
import '../features/workspaces/transfer.dart';
import '../features/workspaces/workspace.dart';
import '../periods_page.dart' show clockMinutes;
import '../sky_card.dart';

int _day(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

/// 只导出显示用的字段。重复课次引用同一份名称和地点，避免在手环上解析整个存档。
({String data, Set<int> colors}) _schedule(LocalTerm term) {
  final labels = <(String, String, bool, int, int, int), int>{};
  final uniform = courseColorSetting(term.appearance);
  final events = <List<int>>[];
  String clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  void add(
    DateTime day,
    int start,
    int end,
    String name,
    String room,
    int first,
    int last,
  ) {
    if (start < 0 || end > 1440 || start >= end) {
      throw FormatException('请检查「$name」的起止时间');
    }
    final exam = first == 0;
    final color = exam
        ? 0xffae42
        : (uniform ??
                      getCourseColor(
                        name,
                        palette: gugaCoursePalette,
                        slots: term.colors,
                      ))
                  .toARGB32() &
              0xffffff;
    final key = (clean(name), clean(room), exam, color, first, last);
    final label = labels.putIfAbsent(key, () => labels.length);
    // UTC 零点的天数只表示校历日期，时分另存为当天分钟数。
    events.add([_day(day), start, end, label]);
  }

  for (final e in courseOccurrences(term)) {
    if (e.week > term.weeks) continue;
    add(
      e.day,
      clockMinutes(e.start),
      clockMinutes(e.end),
      e.course.name,
      e.course.location ?? '',
      e.course.startSection,
      e.course.endSection,
    );
  }
  for (final e in term.exams) {
    final date = e.parsedDate;
    if (date == null) throw FormatException('请检查「${e.name}」的考试日期');
    add(date, e.startMinute, e.endMinute, e.name, e.location, 0, 0);
  }
  if (events.isEmpty) throw const FormatException('课表里还没有课程或考试');
  events.sort((a, b) {
    for (var i = 0; i < a.length; i++) {
      final order = a[i].compareTo(b[i]);
      if (order != 0) return order;
    }
    return 0;
  });
  List<int> bells(List<String> times) => times.map(clockMinutes).toList();
  final data = jsonEncode({
    'monday': _day(term.start) - term.start.weekday + 1,
    'weeks': term.weeks,
    'starts': bells(term.starts),
    'seasons': [
      for (final plan in term.datedPeriods)
        [
          _day(DateTime.parse(plan.first)),
          _day(DateTime.parse(plan.last)),
          bells(plan.periods.starts),
        ],
    ],
    'labels': [
      for (final (name, room, exam, color, first, last) in labels.keys)
        [name, room, exam, color, first, last],
    ],
    'events': events,
  });
  // 这是本应用的内存预算，超限时拒绝导出，不能悄悄丢课。
  if (utf8.encode(data).length > 32 * 1024) {
    throw const FormatException('手环课表过大，请拆分课表后再导出');
  }
  return (data: data, colors: labels.keys.map((key) => key.$4).toSet());
}

/// 填满手环的 100 像素圆形图标位，避免小尺寸图标偏在左上角。
Future<Uint8List> _launcherIcon() async {
  final data = await rootBundle.load('assets/branding/app-icon.jpg');
  final codec = await ui.instantiateImageCodec(
    Uint8List.sublistView(data),
    targetWidth: 100,
    targetHeight: 100,
  );
  try {
    final frame = await codec.getNextFrame();
    final recorder = ui.PictureRecorder();
    const bounds = ui.Rect.fromLTWH(0, 0, 100, 100);
    ui.Canvas(recorder)
      ..clipPath(ui.Path()..addOval(bounds))
      ..drawImage(frame.image, ui.Offset.zero, ui.Paint());
    frame.image.dispose();
    return _encodeAsset(recorder.endRecording(), 100, 100);
  } finally {
    codec.dispose();
  }
}

/// 直接用手机主卡的画笔生成小图，按课程颜色复用。
Future<Uint8List> _plane(int color) async {
  final recorder = ui.PictureRecorder();
  SkyFlightPainter(
    1,
    ui.Color(0xff000000 | color),
  ).paint(ui.Canvas(recorder), const ui.Size(58, 47));
  return _encodeAsset(recorder.endRecording(), 58, 47);
}

/// Zepp TGA-32 使用 BGRA，设备包内仍使用 .png 文件名。
Future<Uint8List> _encodeAsset(
  ui.Picture picture,
  int width,
  int height,
) async {
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!;
    final bytes = Uint8List(64 + pixels.lengthInBytes);
    bytes.setAll(0, [46, 0, 2]);
    bytes.setAll(12, [
      width,
      0,
      height,
      0,
      32,
      32,
      ...ascii.encode('SOMH'),
      width,
    ]);
    for (var i = 0; i < pixels.lengthInBytes; i += 4) {
      bytes[64 + i] = pixels.getUint8(i + 2);
      bytes[65 + i] = pixels.getUint8(i + 1);
      bytes[66 + i] = pixels.getUint8(i);
      bytes[67 + i] = pixels.getUint8(i + 3);
    }
    return bytes;
  } finally {
    image.dispose();
  }
}

/// 小米手环 7 的 .bin 是扁平的设备 ZIP 包，图标以 .png 命名，内容为 Zepp TGA。
Future<Uint8List> miBand7Package(LocalTerm term) async {
  final (:data, :colors) = _schedule(term);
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
    ..addFile(ArchiveFile.bytes('assets/icon.png', await _launcherIcon()))
    ..addFile(
      ArchiveFile.string('LICENSE', await rootBundle.loadString('LICENSE')),
    );
  for (final color in colors) {
    archive.addFile(
      ArchiveFile.bytes('assets/plane-$color.png', await _plane(color)),
    );
  }
  return ZipEncoder().encodeBytes(archive);
}
