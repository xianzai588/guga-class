// flutter test tool/lang_preview_test.dart --reporter expanded
// 可用 --dart-define=CJK_FONT=/path/to/font.ttf 指定其他中文字体。
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/preview_examples.dart';
import 'lang_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Directory('build/lang-preview');
  setUpAll(() async {
    await out.create(recursive: true);
    await loadFonts();
  });
  for (final brightness in Brightness.values) {
    for (final (index, sample) in gugaPreviewExamples.indexed) {
      final name =
          '${(index + 1).toString().padLeft(2, "0")}-${brightness.name}';
      testWidgets(name, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 1600);
        addTearDown(tester.view.reset);
        final log = GugaLangDiagnostics();
        final key = await mountPreview(
          tester,
          sample.source,
          log,
          brightness: brightness,
        );
        Future<void> save(String suffix) async {
          expect(tester.takeException(), isNull);
          expect(log.warnings, isEmpty);
          expect(find.text('图解暂时无法显示'), findsNothing);
          final file = File('${out.path}/$name$suffix.png');
          await savePreview(tester, key, file);
          expect(file.lengthSync(), greaterThan(1000));
        }

        await save('');
        final keyName = switch (index) {
          0 => 'guga-step-next-k',
          1 => 'guga-slider-F1',
          2 || 9 => 'guga-slider-idx',
          4 || 10 => 'guga-slider-step',
          _ => null,
        };
        if (keyName != null || index == 5) {
          final target = keyName == null
              ? find.text('重置')
              : find.byKey(ValueKey(keyName));
          for (var i = 0; i < (index == 0 ? 5 : 1); i++) {
            if (index == 0 || index == 5) {
              await tester.tap(target);
            } else {
              final rect = tester.getRect(target);
              await tester.tapAt(
                Offset(rect.left + rect.width * .83, rect.center.dy),
              );
            }
            await tester.pumpAndSettle();
          }
          expect(log.evaluations, greaterThan(1));
          await save('-after');
        }
      });
    }
  }
}
