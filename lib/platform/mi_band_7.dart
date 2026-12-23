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
import '../sky_card.dart' show SkyFlightPainter;

/// 手环只显示一行，地点优先保留末尾的教室号。在手机端限制长度。
String _line(String raw, int length, {bool tail = false}) {
  final text = raw.replaceAll(RegExp(r'[\s\x00-\x1f\x7f]+'), ' ').trim();
  final chars = text.runes;
  if (chars.length <= length) return text;
  if (tail) {
    return '…${String.fromCharCodes(chars.skip(chars.length - length + 1))}';
  }
  return '${String.fromCharCodes(chars.take(length - 1))}…';
}

/// 每个课次用 11 个 ASCII 字符保存，手环可按位置读数，避免展开整学期的对象。
({String data, Set<int> colors}) _schedule(LocalTerm term) {
  final labels = <(String, String, bool, int), int>{};
  final uniform = courseColorSetting(term.appearance);
  final events = <String>[];
  String digits(int number, int width) {
    final s = number.toRadixString(36);
    if (number < 0 || s.length > width) {
      throw const FormatException('课表超出手环支持的日期或容量范围');
    }
    return s.padLeft(width, '0');
  }

  void add(
    DateTime day,
    int start,
    int end,
    String name,
    String room,
    bool exam,
    String? courseCode,
  ) {
    if (start < 0 || end > 1440 || start >= end) {
      throw FormatException('请检查「$name」的起止时间');
    }
    final title = _line(name, 7);
    final place = _line(room, 8, tail: true);
    // 和 TodayPage 使用同一套深色调色板，先用完整课名取色再缩短显示。
    final color =
        uniform ??
        getCourseColor(
          name,
          palette: gugaCoursePalette,
          slots: term.colors,
          courseCode: courseCode,
          location: exam ? null : room,
        );
    final key = (
      title.isEmpty ? (exam ? '考试' : '课程') : title,
      place.isEmpty ? '地点待定' : place,
      exam,
      color.toARGB32() & 0xffffff,
    );
    final id = labels.putIfAbsent(key, () => labels.length);
    // 使用学校的日历日期，配合手环的 UTC 分钟数加 480。
    final midnight =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerMinute;
    events.add(
      '${digits(midnight + start, 6)}${digits(end - start, 3)}${digits(id, 2)}',
    );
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
      e.course.courseCode,
    );
  }
  for (final e in term.exams) {
    final date = e.parsedDate;
    if (date == null) throw FormatException('请检查「${e.name}」的考试日期');
    add(date, e.startMinute, e.endMinute, e.name, e.location, true, null);
  }
  if (events.isEmpty) throw const FormatException('课表里还没有课程或考试');
  events.sort();
  final data = jsonEncode([
    events.join(),
    [
      for (final (name, room, exam, color) in labels.keys)
        [name, room, exam, color],
    ],
  ]);
  // 应用自身的导出预算。明确拒绝过大的课表，避免静默漏课。
  if (utf8.encode(data).length > 12 * 1024 || labels.length > 128) {
    throw const FormatException('手环课表过大，请拆分课表后再导出');
  }
  return (data: data, colors: labels.keys.map((key) => key.$4).toSet());
}

/// 复用「今天」课程卡的静态最后一帧。同色课次共用小图，手环不播放动画。
Future<Uint8List> _plane(int color) {
  final recorder = ui.PictureRecorder();
  SkyFlightPainter(
    1,
    ui.Color(0xff000000 | color),
  ).paint(ui.Canvas(recorder), const ui.Size(52, 42));
  return _encodeAsset(recorder.endRecording(), 52, 42);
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
  // 整个数组由 jsonEncode 生成，课名、地点始终作为字符串字面量。
  final script = page.replaceFirst('/* GUGA_DATA */null', data);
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
