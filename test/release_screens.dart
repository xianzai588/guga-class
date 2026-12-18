// 离屏生成发布截图：flutter test --dart-define=GUGA_EDITION=full test/release_screens.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/preview_examples.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_view.dart';
import 'package:guga_schedule/features/school_import/import_page.dart';
import 'package:guga_schedule/features/school_import/school_import.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/glass_dock.dart';
import 'package:guga_schedule/main.dart';

import '../tool/lang_capture.dart';

const _output = 'build/release-2.0.0/screens';

// 使用内置学校目录，避免离屏测试等待原生存储或更新服务。
class _BundledSchools extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key == 'assets/schools.json') return File(key).readAsStringSync();
    return rootBundle.loadString(key, cache: cache);
  }
}

void _appFonts(WidgetTester t) {
  for (final p in t.allRenderObjects.whereType<RenderParagraph>()) {
    final span = p.text;
    if (span is TextSpan &&
        span.text != null &&
        span.children == null &&
        span.style?.fontFamily != 'MaterialIcons') {
      p.text = TextSpan(
        text: span.text,
        style: (span.style ?? const TextStyle()).copyWith(
          fontFamily: 'PreviewCJK',
          fontFamilyFallback: previewFallback,
        ),
      );
    }
  }
}

// 缺字时两个下标会画成相同的方框，组件本身不会报告渲染异常。
Future<Uint8List> _glyph(String digit, TextStyle style) async {
  final recorder = ui.PictureRecorder();
  final painter = TextPainter(
    text: TextSpan(text: digit, style: style.copyWith(fontSize: 32)),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(Canvas(recorder), Offset.zero);
  painter.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage(64, 64);
  picture.dispose();
  final pixels = await image.toByteData();
  image.dispose();
  return pixels!.buffer.asUint8List();
}

void main() {
  setUpAll(() async {
    await Directory(_output).create(recursive: true);
    await loadFonts();
    // 应用主题使用系统字体，离屏引擎默认只提供 Ahem。
    const path = String.fromEnvironment(
      'CJK_FONT',
      defaultValue: 'C:/Windows/Fonts/msyh.ttc',
    );
    final font = FontLoader('Roboto')
      ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
    await font.load();
  });

  testWidgets('离屏验收底栏与导入页', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory('build').createTempSync('release-book-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = WorkspaceStore(File('${dir.path}/book.json'));
    await t.runAsync(store.load);
    store.guidePending = false;
    store.book.startupAnimation = false;
    t.view.physicalSize = const Size(440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: DefaultAssetBundle(
          bundle: _BundledSchools(),
          child: GugaApp(store: store),
        ),
      ),
    );
    Future<void> capture(String file, String entry) async {
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('guga-dock-$entry')), findsOneWidget);
      _appFonts(t);
      await savePreview(t, key, File('$_output/$file.png'));
    }

    await capture('01-default-ai', 'ai');
    await t.runAsync(() => store.change((b) => b.dockEntry = 'import'));
    await capture('02-import-dock', 'import');
    await t.tap(find.byKey(const ValueKey('guga-dock-import')));
    await t.pumpAndSettle();
    // 导入顶替 AI 成为第三个标签，底栏留着，右下圆钮是搜索。
    expect(find.byType(ImportPage), findsNothing);
    expect(find.byType(SchoolDirectory), findsOneWidget);
    _appFonts(t);
    await savePreview(t, key, File('$_output/03-import-page.png'));
    await t.tap(find.byKey(const ValueKey('guga-dock-action')));
    await t.pumpAndSettle();
    _appFonts(t);
    await savePreview(t, key, File('$_output/03b-import-search.png'));
    await t.runAsync(() => store.change((b) => b.dockEntry = 'ai'));
    await capture('04-ai-restored', 'ai');
    await t.tap(find.byKey(const ValueKey('guga-dock-ai')));
    await capture('05-ai-tabs', 'ai');
    expect(find.byKey(const ValueKey('guga-ai-input')), findsNothing);
    expect(
      t.widget<GugaDock>(find.byType(GugaDock)).action.icon,
      Icons.edit_outlined,
    );
  });

  testWidgets('默认图解语言下离屏渲染回复与下标', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final book = Workbook.initial();
    expect(book.uiLanguage, UiLanguage.v2);
    for (final (file, source) in [
      ('06-v2-answer', gugaPreviewExamples.first.source),
      ('07-d2-subscript', _circuit),
    ]) {
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: previewTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: RepaintBoundary(
                key: key,
                child: Material(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Answer(
                      '```guga\n$source\n```',
                      uiLanguage: book.uiLanguage,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(GugaLangView), findsOneWidget);
      expect(find.text('图解暂时无法显示'), findsNothing);
      if (file == '06-v2-answer') expect(find.byType(Slider), findsWidgets);
      if (file == '07-d2-subscript') {
        final canvas = t.element(find.byType(InlineSvgCanvas));
        final style = DefaultTextStyle.of(canvas).style;
        await t.runAsync(() async {
          expect(
            await _glyph('₁', style),
            isNot(equals(await _glyph('₂', style))),
            reason: '请用 SYMBOL_FONT 指定包含数字下标的字体',
          );
        });
      }
      await savePreview(t, key, File('$_output/$file.png'));
    }
  });
}

const _circuit = r'''
<card title="电路图标注">
  <svg viewBox="0 0 340 110">
    <path d="M25 55 H85 M145 55 H200 M260 55 H315" stroke="currentColor" strokeWidth={2}/>
    <rect x={85} y={40} width={60} height={30} fill="none" stroke="currentColor" strokeWidth={2}/>
    <rect x={200} y={40} width={60} height={30} fill="none" stroke="currentColor" strokeWidth={2}/>
    <text x={115} y={29} textAnchor="middle" fontSize={18}>R₁</text>
    <text x={230} y={29} textAnchor="middle" fontSize={18}>R₂</text>
  </svg>
</card>
''';
