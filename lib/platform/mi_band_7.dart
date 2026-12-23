import 'dart:convert';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../features/workspaces/workspace.dart';
import '../sky_card.dart' show SkyFlightPainter;
import 'wear_schedule.dart';

/// 复用「今天」课程卡的静态最后一帧。同色课次共用小图，手环不播放动画。
Future<Uint8List> wearPlane(int color, {bool png = false}) {
  final recorder = ui.PictureRecorder();
  SkyFlightPainter(
    1,
    ui.Color(0xff000000 | color),
  ).paint(ui.Canvas(recorder), const ui.Size(52, 42));
  return _encodeAsset(recorder.endRecording(), 52, 42, png);
}

/// 填满手环的 100 像素圆形图标位，避免小尺寸图标偏在左上角。
Future<Uint8List> wearIcon({bool png = false}) async {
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
    return _encodeAsset(recorder.endRecording(), 100, 100, png);
  } finally {
    codec.dispose();
  }
}

/// Zepp TGA-32 使用 BGRA，设备包内仍使用 .png 文件名。
Future<Uint8List> _encodeAsset(
  ui.Picture picture,
  int width,
  int height,
  bool png,
) async {
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    if (png) {
      return Uint8List.sublistView(
        (await image.toByteData(format: ui.ImageByteFormat.png))!,
      );
    }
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
  final (:data, :colors) = packWearEvents(wearEvents(term));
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
    ..addFile(ArchiveFile.bytes('assets/icon.png', await wearIcon()))
    ..addFile(
      ArchiveFile.string('LICENSE', await rootBundle.loadString('LICENSE')),
    );
  for (final color in colors) {
    archive.addFile(
      ArchiveFile.bytes('assets/plane-$color.png', await wearPlane(color)),
    );
  }
  return ZipEncoder().encodeBytes(archive);
}
