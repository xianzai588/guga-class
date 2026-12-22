import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/accent.dart';
import 'package:guga_schedule/feature_icons.dart';

/// `(` 起到配对的 `)`。
String _call(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')' && --depth == 0) return source.substring(open, i + 1);
  }
  return source.substring(open);
}

void main() {
  test('AI 页面设置行用到的图标都画过', () {
    // IconData 没有名字，按图形表源码里的名字比对。
    final drawn = RegExp(r'^  Icons\.(\w+):', multiLine: true)
        .allMatches(File('lib/feature_icons.dart').readAsStringSync())
        .map((m) => m[1]!)
        .toSet();
    expect(drawn, hasLength(featureGlyphs.length));
    final missing = <String>{};
    for (final file in [
      ...Directory('lib/features/ai').listSync(recursive: true),
      File('lib/ai_settings.dart'),
      File('lib/ai_import.dart'),
    ]) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final m in RegExp(
        r'\b(IosRow|IosInfoRow|IosTile|IosDisclosure)\(',
      ).allMatches(source)) {
        final call = _call(source, m.end - 1);
        // 具名的 icon: 取到下一个具名参数为止；按位置传的取第一个参数。
        final named = RegExp(
          r'\bicon:([\s\S]*?)(?:\n\s*\w+:\s|\)$)',
        ).firstMatch(call)?[1];
        final icon =
            named ??
            (m[1] == 'IosRow' || m[1] == 'IosDisclosure'
                ? ''
                : call.split(',').first);
        for (final i in RegExp(r'Icons\.(\w+)').allMatches(icon)) {
          if (!drawn.contains(i[1])) missing.add('${i[1]} (${file.path})');
        }
      }
    }
    expect(missing, isEmpty);
  });

  testWidgets('每个图标三种样式在深浅色下都能画，且三种样子不同', (tester) async {
    tester.view.physicalSize = const Size(1240, 1240);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      final shots = <FeatureIconStyle, List<int>>{};
      for (final style in FeatureIconStyle.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey((brightness, style)),
            debugShowCheckedModeBanner: false,
            theme: GugaAccent.blue
                .theme(brightness)
                .copyWith(extensions: [FeatureIconTheme(style)]),
            home: RepaintBoundary(
              child: Scaffold(
                body: Wrap(
                  children: [
                    for (final icon in featureGlyphs.keys)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: FeatureIcon(icon, size: 84),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byType(RepaintBoundary).first,
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final raw = await image.toByteData();
          shots[style] = raw!.buffer.asUint8List();
          // 看稿用：GUGA_ICON_SHEET=目录 时把整套图标存成 PNG。
          final dir = Platform.environment['GUGA_ICON_SHEET'];
          if (dir != null) {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$dir/${brightness.name}-${style.name}.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          }
          image.dispose();
        });
      }
      final [a, b, c] = FeatureIconStyle.values;
      expect(shots[a], isNot(shots[b]));
      expect(shots[b], isNot(shots[c]));
    }
  });
}
