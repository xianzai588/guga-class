import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_diagram.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_view.dart';

// 竖线固定视口，文字和底框分组平移，模拟手机上的 TCP 收包顺序图。
const _tcp = '''
<svg viewBox="0 0 320 120">
  <line x1="1" y1="1" x2="1" y2="119" stroke="#888888"/>
  <line x1="319" y1="1" x2="319" y2="119" stroke="#888888"/>
  <text x="320" y="8" font-size="14" fill="#ffffff">TCP</text>
  <g transform="translate(90 40)">
    <rect width="140" height="36" rx="6" fill="#dcfce7"/>
  </g>
  <text x="160" y="58" text-anchor="middle" dominant-baseline="middle" font-size="16">按顺序交给应用：你好世界</text>
  <rect x="100" y="82" width="120" height="32" fill="#facc15"/>
  <text x="160" y="98" text-anchor="middle" dominant-baseline="middle" font-size="14">② 世界（先到）</text>
</svg>
''';

void main() {
  testWidgets('浅色图例加深颜色后仍保留橙色，避免坐标文字重叠', (tester) async {
    final card = InlineSvgCanvas(
      parseSafeSvg('''
<svg viewBox="0 0 320 120">
  <text x="70" y="14" font-size="13" fill="#f97316">45° 最大</text>
  <text x="70" y="14" font-size="13" fill="#222222">R/m</text>
</svg>''')!,
    );
    await tester.pumpWidget(MaterialApp(home: Center(child: card)));
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byWidget(card),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
    painter.paint(canvas, const Size(320, 120));
    final picture = recorder.endRecording();
    final pixels = (await tester.runAsync(() async {
      final image = await picture.toImage(320, 120);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes;
    }))!;
    picture.dispose();
    var orange = 0, darkBelow = 0;
    for (var y = 0; y < 48; y++) {
      for (var x = 48; x < 184; x++) {
        final i = (320 * y + x) * 4;
        final r = pixels.getUint8(i),
            g = pixels.getUint8(i + 1),
            b = pixels.getUint8(i + 2);
        if (r > g + 40 && g > b + 15 && r < 226) orange++;
        if (y > 18 && r < 95 && g < 95 && b < 95) darkBelow++;
      }
    }
    expect(orange, greaterThan(10));
    expect(darkBelow, greaterThan(10));
  });

  for (final wire in [
    '<line x1="128" y1="82" x2="254" y2="82"/>',
    '<path d="M112 69 V95 M128 82 H254 V37 H206"/>',
    '<polyline points="128,82 140,82 150,82 160,82 170,82 180,82 190,82 200,82 254,82"/>',
  ]) {
    testWidgets('跨组水平导线穿过文字中部时移动标签，保留导线 $wire', (tester) async {
      final doc = parseSafeSvg('''
<svg viewBox="0 0 320 120">
  <line x1="1" y1="1" x2="1" y2="119" stroke="#888888"/>
  <line x1="319" y1="1" x2="319" y2="119" stroke="#888888"/>
  <g stroke="#00bbff" stroke-width="2" fill="none" transform="translate(50 0)">$wire</g>
  <text x="200" y="87" text-anchor="middle" font-size="13">电源</text>
</svg>''')!;
      final card = InlineSvgCanvas(doc);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Center(child: SizedBox(width: 320, child: card)),
        ),
      );
      final painter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byWidget(card),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(Colors.black, BlendMode.src);
      painter.paint(canvas, const Size(320, 120));
      final picture = recorder.endRecording();
      final data = (await tester.runAsync(() async {
        final image = await picture.toImage(320, 120);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes;
      }))!;
      picture.dispose();
      var label = 0, onWire = 0;
      for (var y = 54; y < 110; y++) {
        for (var x = 184; x < 216; x++) {
          final i = (320 * y + x) * 4;
          if (data.getUint8(i) > 180) {
            label++;
            if ((y - 82).abs() <= 2) onWire++;
          }
          if (y == 82) expect(data.getUint8(i + 2), greaterThan(150));
        }
      }
      expect(label, greaterThan(100));
      expect(onWire, 0);
    });
  }
  for (final inline in [false, true]) {
    testWidgets('${inline ? '内嵌' : '旧版'} SVG 深色文字与底框保持对比，长标签和边缘文字完整显示', (
      tester,
    ) async {
      final doc = parseSafeSvg(
        inline ? _tcp.replaceAll('#dcfce7', '#225334') : _tcp,
      )!;
      final card = inline ? InlineSvgCanvas(doc) : SvgDiagramCard(doc);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: const ColorScheme.dark(onSurface: Colors.white),
          ),
          home: Center(child: SizedBox(width: 340, child: card)),
        ),
      );
      final paint = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byWidget(card),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(const Color(0xff1e2126), BlendMode.src);
      paint.paint(canvas, const Size(320, 120));
      final picture = recorder.endRecording();
      final data = (await tester.runAsync(() async {
        final image = await picture.toImage(320, 120);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes;
      }))!;
      picture.dispose();
      int brightPixels(int left, int top, int right, int bottom) {
        var count = 0;
        for (var y = top; y < bottom; y++) {
          for (var x = left; x < right; x++) {
            if (data.getUint8((320 * y + x) * 4) > 200) count++;
          }
        }
        return count;
      }

      expect(brightPixels(90, 40, 230, 76), greaterThan(250));
      expect(brightPixels(2, 40, 90, 76) + brightPixels(230, 40, 318, 76), 0);
      expect(brightPixels(260, 0, 318, 25), greaterThan(120));
      // 明黄色底上的默认白字应切换为深色，不能统一提亮所有标签。
      expect(brightPixels(100, 82, 220, 114), lessThan(120 * 32 - 200));
    });
  }
}
