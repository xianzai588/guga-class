// flutter test tool/handbook_preview_test.dart --dart-define=HANDBOOK_DIR=...
// 默认检查手册中的示例。指定 HANDBOOK_DIR 时只读取两份外部回归回复。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

import 'lang_capture.dart';
import 'handbook_sources.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Directory('build/lang-preview')..createSync(recursive: true);
  setUpAll(loadFonts);
  for (final entry in handbookSources().entries) {
    for (final brightness in Brightness.values) {
      final name = '${entry.key}-${brightness.name}';
      testWidgets(name, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 2000);
        addTearDown(tester.view.reset);
        final log = GugaLangDiagnostics();
        final key = await mountPreview(
          tester,
          entry.value,
          log,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(log.warnings, isEmpty);
        expect(find.text('图解暂时无法显示'), findsNothing);
        expect(find.text('组件数据不完整'), findsNothing);
        final file = File('${out.path}/$name.png');
        await savePreview(tester, key, file);
        expect(file.lengthSync(), greaterThan(1000));
      });
    }
  }
}
