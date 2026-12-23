import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../features/workspaces/workspace.dart';
import 'mi_band_7.dart';
import 'vela_rpk.dart';
import 'wear_devices.dart';
import 'wear_schedule.dart';

typedef WearExport = (Uint8List, String);

Uint8List _archive(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, e.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// 只在导出时由手机绘制离散的外环，手环每分钟按需换一张小图。
Future<Uint8List> _frame(BandModel model, int step) async {
  final recorder = ui.PictureRecorder(),
      w = model.width.toDouble(),
      h = model.height.toDouble();
  final canvas = ui.Canvas(recorder);
  final r = model.capsule ? w / 2 - 7 : 42.0;
  const inset = 7.0;
  final outline = ui.Path()
    ..moveTo(w / 2, inset)
    ..lineTo(w - inset - r, inset)
    ..arcToPoint(ui.Offset(w - inset, r + inset), radius: ui.Radius.circular(r))
    ..lineTo(w - inset, h - r - inset)
    ..arcToPoint(
      ui.Offset(w - r - inset, h - inset),
      radius: ui.Radius.circular(r),
    )
    ..lineTo(r + inset, h - inset)
    ..arcToPoint(ui.Offset(inset, h - r - inset), radius: ui.Radius.circular(r))
    ..lineTo(inset, r + inset)
    ..arcToPoint(ui.Offset(inset + r, inset), radius: ui.Radius.circular(r))
    ..close();
  final paint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 6
    ..strokeCap = ui.StrokeCap.round
    ..color = const ui.Color(0xff545661);
  canvas.drawPath(outline, paint);
  if (step > 0) {
    final path = outline.computeMetrics().first;
    canvas.drawPath(
      path.extractPath(0, path.length * step / 24),
      paint..color = const ui.Color(0xffa69bfa),
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(model.width, model.height);
  picture.dispose();
  try {
    return Uint8List.sublistView(
      (await image.toByteData(format: ui.ImageByteFormat.png))!,
    );
  } finally {
    image.dispose();
  }
}

Future<Map<String, Uint8List>> velaFiles(
  LocalTerm term,
  BandModel model, {
  required bool compiled,
}) async {
  if (model.app != WristApp.vela) throw const FormatException('请选择 Vela 手环');
  final (:data, :colors) = packWearEvents(wearEvents(term));
  Future<String> read(String path) =>
      rootBundle.loadString('assets/vela/$path');
  final manifest = jsonDecode(await read('manifest.json'));
  manifest['config']['designWidth'] = model.capsule ? 192 : 288;
  final ext = compiled ? 'js' : 'ux';
  final script = await read('index.$ext');
  const marker = '"GUGA_SCHEDULE_V1"';
  if (marker.allMatches(script).length != 1) {
    throw const FormatException('请更新手环模板');
  }
  // 工程的 UX 还要防止课名中的结束标签提前关闭 script。
  final value = jsonEncode(data)
      .replaceAll('<', r'\u003c')
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');
  final files = <String, Uint8List>{
    if (compiled) 'manifest-watch.json': utf8.encode(jsonEncode(manifest)),
    'manifest.json': utf8.encode(
      jsonEncode({
        ...manifest,
        if (compiled) ...{'minAPILevel': 1, 'packageInfo': _toolkit},
      }),
    ),
    'app.$ext': utf8.encode(await read('app.$ext')),
    'pages/index/index.$ext': utf8.encode(script.replaceFirst(marker, value)),
    'common/icon.png': await wearIcon(png: true),
    'common/LICENSE.txt': utf8.encode(await rootBundle.loadString('LICENSE')),
    for (final c in colors) 'common/p$c.png': await wearPlane(c, png: true),
    for (var step = 0; step <= 24; step++)
      'common/r$step.png': await _frame(model, step),
    if (compiled)
      'META-INF/build.txt': utf8.encode('toolkit=2.0.5\ncomponent=true'),
  };
  return files;
}

const _toolkit = {'toolkit': '2.0.5', 'component': true};

Future<Uint8List> velaPackage(
  LocalTerm term,
  BandModel model,
  VelaSigner signer,
) async {
  final files = await velaFiles(term, model, compiled: true);
  return buildVelaRpk(files, signer, jsonEncode(_toolkit));
}

Future<WearExport> velaExport(
  LocalTerm term,
  BandModel model, {
  bool project = false,
}) async {
  final suffix = 'vela-${model.width}x${model.height}';
  if (Platform.isAndroid && !project) {
    final key = await VelaSigner.android();
    return (await velaPackage(term, model, key), '$suffix.rpk');
  }
  final files = await velaFiles(term, model, compiled: false);
  return (
    _archive({
      'package.json': utf8.encode(
        jsonEncode({
          'name': 'guga-wrist',
          'private': true,
          'scripts': {'build': 'aiot build'},
          'devDependencies': {'aiot-toolkit': '2.0.5'},
        }),
      ),
      'LICENSE': utf8.encode(await rootBundle.loadString('LICENSE')),
      'README.txt': utf8.encode(
        '解压后在工程目录执行 npm install 和 npm run build。安装包在 dist 目录。请避免在名为 build 的目录中编译。',
      ),
      for (final entry in files.entries) 'src/${entry.key}': entry.value,
    }),
    '$suffix.zip',
  );
}

/// 将页面交给 Zeus 的 Page 注册器。Zeus 负责编译和目标机图片转换。
Future<WearExport> zeppExport(LocalTerm term) async {
  final (:data, :colors) = packWearEvents(wearEvents(term));
  Future<String> read(String path) =>
      rootBundle.loadString('assets/mi_band_7/$path');
  final base = jsonDecode(await read('app.json'));
  final script = (await read('index.js'))
      .replaceFirst('/* GUGA_AMAZFIT */false', 'true')
      .replaceFirst(
        r'__$$hmAppManager$$__.currentApp.current.module = DeviceRuntimeCore.Page(',
        'Page(',
      )
      .replaceFirst('/* GUGA_DATA */null', data);
  final manifest = {
    'configVersion': 'v2',
    'app': base['app'],
    'runtime': base['runtime'],
    'targets': {
      'band': {
        'module': base['module'],
        'designWidth': 194,
        'platforms': [
          for (final id in [252, 253, 254])
            {'name': 'amazfit-band-7', 'deviceSource': id},
        ],
      },
    },
    'permissions': [],
    'i18n': base['i18n'],
    'defaultLanguage': base['defaultLanguage'],
  };
  return (
    _archive({
      'app.json': utf8.encode(jsonEncode(manifest)),
      'app.js': utf8.encode('App({globalData:{},onCreate(){},onDestroy(){}})'),
      'page/index.js': utf8.encode(script),
      'assets/band/icon.png': await wearIcon(png: true),
      'assets/band/raw/LICENSE.txt': utf8.encode(
        await rootBundle.loadString('LICENSE'),
      ),
      for (final c in colors)
        'assets/band/plane-$c.png': await wearPlane(c, png: true),
      'LICENSE': utf8.encode(await rootBundle.loadString('LICENSE')),
      'README.txt': utf8.encode(
        '需要 Zepp 开发者模式。用你在 Zepp 开放平台申请的 appId 替换 app.json 的示例值，再运行 zeus build 或 zeus preview。',
      ),
    }),
    'amazfit-band7.zip',
  );
}
