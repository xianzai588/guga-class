import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

const previewFallback = ['PreviewCJK', 'PreviewSymbols'];

Future<void> loadFonts() async {
  const path = String.fromEnvironment(
    'CJK_FONT',
    defaultValue: 'C:/Windows/Fonts/msyh.ttc',
  );
  final loader = FontLoader('PreviewCJK')
    ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
  await loader.load();
  // 微软雅黑缺少 ₁、₂ 等上下标，离屏引擎也没有手机的系统字体回退。
  const symbols = String.fromEnvironment(
    'SYMBOL_FONT',
    defaultValue: 'C:/Windows/Fonts/segoeui.ttf',
  );
  if (File(symbols).existsSync()) {
    final fallback = FontLoader('PreviewSymbols')
      ..addFont(File(symbols).readAsBytes().then(ByteData.sublistView));
    await fallback.load();
  }
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest) {
    final fonts = FontLoader(entry['family']);
    for (final font in entry['fonts']) {
      fonts.addFont(rootBundle.load(font['asset']));
    }
    await fonts.load();
  }
}

ThemeData previewTheme(Brightness brightness) => ThemeData(
  brightness: brightness,
  fontFamily: 'PreviewCJK',
  fontFamilyFallback: previewFallback,
);

Future<GlobalKey> mountPreview(
  WidgetTester tester,
  String source,
  GugaLangDiagnostics log, {
  Brightness brightness = Brightness.light,
  Color? paper,
  bool incomplete = false,
  bool unfenced = false,
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: previewTheme(brightness),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RepaintBoundary(
            key: key,
            child: Material(
              color:
                  paper ??
                  (brightness == Brightness.dark
                      ? const Color(0xff121419)
                      : const Color(0xfff3f4f6)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: GugaLangView(
                  source,
                  diagnostics: log,
                  incomplete: incomplete,
                  unfenced: unfenced,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return key;
}

// flutter_math_fork 逐字构造 RichText，不继承 ThemeData。测试引擎没有
// Android 的系统字体回退，给这些独立字形补上同一个回退字体。
Future<void> settlePreview(WidgetTester tester) async {
  for (final paragraph
      in tester.allRenderObjects.whereType<RenderParagraph>()) {
    final span = paragraph.text;
    if (span is TextSpan &&
        span.style?.fontFamily?.startsWith('packages/flutter_math_fork/') ==
            true &&
        span.children == null &&
        span.style?.fontFamilyFallback == null) {
      paragraph.text = TextSpan(
        text: span.text,
        style: span.style!.copyWith(fontFamilyFallback: previewFallback),
      );
    }
  }
  await tester.pumpAndSettle();
}

Future<void> savePreview(
  WidgetTester tester,
  GlobalKey key,
  File file, {
  String? rootPath,
}) async {
  await settlePreview(tester);
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  Rect? clip;
  if (rootPath != null) {
    final box = tester.renderObject<RenderBox>(find.byKey(ValueKey(rootPath)));
    final origin = box.localToGlobal(Offset.zero, ancestor: boundary);
    clip = (origin & box.size)
        .inflate(6)
        .intersect(Offset.zero & boundary.size);
  }
  await tester.runAsync(() async {
    final image = clip == null
        ? await boundary.toImage(pixelRatio: 2)
        : await (boundary.debugLayer! as OffsetLayer).toImage(
            clip,
            pixelRatio: 2,
          );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  });
}
