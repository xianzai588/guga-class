import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

void main() {
  for (final (kind, source) in [
    ('plot', '<plot curves={[x=>x]} marks={[[1,3,"课"]]}/>'),
    ('plane', '<plane points={{"课":[0,0]}}/>'),
    ('tiles', '<tiles values={[["课"]]}/>'),
    ('network', '<network nodes={["课"]}/>'),
  ]) {
    testWidgets('M3A S10 $kind 同宽汉字离屏截图有不同字形', (t) async {
      const path = String.fromEnvironment('CJK_FONT');
      await t.runAsync(() async {
        final font = FontLoader('PreviewCJK')
          ..addFont(
            path.isEmpty
                ? rootBundle.load('assets/fonts/GugaKuaiLe.ttf')
                : File(path).readAsBytes().then(ByteData.sublistView),
          );
        await font.load();
      });
      final theme = ThemeData(fontFamily: 'PreviewCJK');
      Future<Uint8List> capture(String letter) async {
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: ColoredBox(
                    color: Colors.white,
                    child: GugaLangView(source.replaceAll('课', letter)),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final drawing = t
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<GugaFigurePainter>()
            .single;
        expect(drawing.labels.map((l) => l.text), contains(letter));
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await t.runAsync(() async {
          final image = await box.toImage(pixelRatio: 3);
          const out = String.fromEnvironment('M3A_SCREENSHOTS');
          if (out.isNotEmpty) {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File(
              '$out/$kind-$letter.png',
            ).writeAsBytesSync(png!.buffer.asUint8List());
          }
          final pixels = await image.toByteData();
          image.dispose();
          return pixels!.buffer.asUint8List();
        }))!;
      }

      final a = await capture('课');
      final b = await capture('表');
      expect(a.length, b.length);
      final changed = [
        for (var i = 0; i < a.length; i += 4)
          if (a[i] != b[i]) i,
      ].length;
      expect(changed, greaterThan(40), reason: '两个不同汉字不能绘成同一占位方块');
    });
  }
}
