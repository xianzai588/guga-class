import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/accent.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/color_picker.dart';
import 'package:guga_schedule/feature_icons.dart';
import 'package:guga_schedule/features/ai/ai_theme.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/glass.dart' show AiIcon;
import 'package:guga_schedule/features/ai/theme_page.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/glass_dock.dart';
import 'package:guga_schedule/ios.dart';
import 'package:guga_schedule/main.dart';
import 'package:guga_schedule/oklch.dart';
import 'package:guga_schedule/settings_tab.dart';

void main() {
  late Directory dir;
  late WorkspaceStore store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('guga-ai-theme-');
    store = WorkspaceStore(File('${dir.path}/workbook.json'));
    await store.load();
    store.guidePending = false;
    store.book.startupAnimation = false;
  });
  tearDown(() => dir.delete(recursive: true));

  void screen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  ThemeData themeAt(WidgetTester tester, Finder finder) =>
      Theme.of(tester.element(finder));

  Future<void> pick(WidgetTester tester, String key) async {
    await tester.runAsync(() async {
      await tester.tap(find.byKey(ValueKey(key)));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('AI 主题只改 AI 页面：设置、底栏和外面的图标不变，二级页和弹窗跟着变', (tester) async {
    screen(tester, const Size(393, 1400));
    await tester.pumpWidget(GugaApp(store: store));
    await tester.pumpAndSettle();
    // 外面的三行设置还在，图标仍是彩色方块。
    await tester.tap(find.byKey(const ValueKey('guga-dock-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guga-theme-system')), findsOneWidget);
    expect(find.byKey(const ValueKey('guga-accent-ink')), findsOneWidget);
    expect(find.byKey(const ValueKey('guga-accent-teal')), findsNothing);
    expect(find.byType(FeatureIcon), findsNothing);

    await tester.tap(find.byKey(const ValueKey('guga-dock-ai')));
    await tester.pumpAndSettle();
    final assistant = find.byType(AssistantPage);
    // 没单独设过时和 App 一样。
    expect(themeAt(tester, assistant).brightness, Brightness.light);
    expect(
      themeAt(tester, assistant).colorScheme.primary,
      GugaAccent.blue.colors.light,
    );
    await tester.tap(find.byKey(const ValueKey('guga-dock-settings')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('咕嘎 AI'));
      // 先等 AI 页读完本机设置，设置页才会推出来。
      await Future.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.text('跟随 App · 晴空蓝'), findsOneWidget);
    expect(find.byType(FeatureIcon), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('guga-ai-theme')));
    await tester.pumpAndSettle();

    final page = find.byType(ThemePage);
    await pick(tester, 'guga-theme-dark');
    await pick(tester, 'guga-accent-teal');
    await pick(tester, 'guga-icons-glass');
    expect(themeAt(tester, page).brightness, Brightness.dark);
    expect(
      themeAt(tester, page).colorScheme.primary,
      GugaAccent.teal.colors.dark,
    );
    // App 自己的设置没有动。
    expect(store.book.theme, 'system');
    expect(store.book.accent, 'blue');

    // 返回后 AI 设置页已经换好；它弹出的确认框也是深色。
    await tester.tap(find.byTooltip('返回').last);
    await tester.pumpAndSettle();
    expect(find.text('深色 · 青绿'), findsOneWidget);
    expect(themeAt(tester, find.text('深色 · 青绿')).brightness, Brightness.dark);
    await tester.tap(find.text('陪伴形象'));
    await tester.pumpAndSettle();
    final sheet = find.byType(CupertinoActionSheet);
    expect(sheet, findsOneWidget);
    expect(themeAt(tester, sheet).brightness, Brightness.dark);
    expect(
      CupertinoTheme.of(tester.element(sheet)).brightness,
      Brightness.dark,
    );
    while (find.byType(SettingsTab).hitTestable().evaluate().isEmpty) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('guga-dock-ai')));
    await tester.pumpAndSettle();
    // 底栏在 AI 标签里也保持 App 主题。
    final dock = find.byType(GugaDock);
    expect(themeAt(tester, assistant).brightness, Brightness.dark);
    expect(
      DefaultSelectionStyle.of(tester.element(assistant)).cursorColor,
      GugaAccent.teal.colors.dark,
    );
    expect(themeAt(tester, dock).brightness, Brightness.light);
    expect(
      themeAt(tester, dock).colorScheme.primary,
      GugaAccent.blue.colors.light,
    );
    // 底栏拉成输入条后仍是浅色底，文字和图标也得是深色，不能用 AI 页的白字。
    await tester.tapAt(tester.getBottomRight(dock) - const Offset(32, 32));
    await tester.pumpAndSettle();
    final ink = GugaAccent.blue.theme(Brightness.light).colorScheme.onSurface;
    final plus = find.descendant(
      of: find.descendant(of: dock, matching: find.byTooltip('添加附件')),
      matching: find.byType(AiIcon),
    );
    expect(tester.widget<AiIcon>(plus).color, ink);
    await tester.tap(find.byKey(const ValueKey('guga-dock-field-exit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guga-dock-settings')));
    await tester.pumpAndSettle();
    expect(themeAt(tester, dock).brightness, Brightness.light);
    final settings = find.byType(SettingsTab);
    expect(themeAt(tester, settings).brightness, Brightness.light);
    expect(
      themeAt(tester, settings).colorScheme.primary,
      GugaAccent.blue.colors.light,
    );
    expect(tester.takeException(), isNull);
    final reopened = WorkspaceStore(store.file);
    await tester.runAsync(reopened.load);
    expect(reopened.book.aiTheme, 'dark');
    expect(reopened.book.aiAccent, 'teal');
    expect(reopened.book.aiIconStyle, 'glass');
  }, skip: !aiBuiltinEnabled);

  test('没选过 AI 主色时跟随 App 的主色，选过后互不影响', () {
    final book = store.book..accent = 'purple';
    expect(chosenAiAccent(book), 'purple');
    book.aiAccent = 'amber';
    expect(resolveAiAccent(book).light, GugaAccent.amber.colors.light);
    final app = GugaAccent.purple.theme(Brightness.dark);
    final ai = aiThemeOf(app, book..aiTheme = 'light');
    expect(ai.brightness, Brightness.light);
    expect(app.extension<FeatureIconTheme>(), isNull);
    expect(ai.extension<FeatureIconTheme>()!.style, FeatureIconStyle.duotone);
  });

  testWidgets('拖自定义色条时连续保存不冲突，最后停在松手的颜色', (tester) async {
    await tester.runAsync(
      () => store.change((b) => b.aiAccent = customAccentChoice),
    );
    final errors = <Object>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ThemePage(
          store: store,
          guard: (action) async {
            try {
              await action();
            } catch (e) {
              errors.add(e);
            }
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strips = tester.widget<HueLightStrips>(find.byType(HueLightStrips));
    await tester.runAsync(() async {
      for (var i = 0; i < 8; i++) {
        strips.onChanged(i * 40.0, .5);
        strips.onEnd();
      }
      await Future.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(errors, isEmpty);
    expect(store.book.aiCustomAccent, hexColor(fromOklch(.5, .13, 280)));
  });

  testWidgets('主色跟随壁纸：开着时预设不可点，壁纸没了退回原来选的颜色', (tester) async {
    screen(tester, const Size(320, 1400));
    const wall = Color(0xFF3E8E57);
    await tester.runAsync(
      () => store.change((b) {
        b
          ..aiAccent = 'purple'
          ..aiWallpaperAccent = true;
        b.active.appearance
          ..['background'] = '图片'
          ..['image'] = 'wall.png'
          ..['palette'] = [wall.toARGB32()]
          ..['average'] = wall.toARGB32();
      }),
    );
    expect(
      resolveAiAccent(store.book).light,
      AccentColors.fromSeed(wall).light,
    );
    expect(themeSummary(store.book), '跟随 App · 壁纸颜色');
    await tester.pumpWidget(
      MaterialApp(
        // 大字号加窄屏，不能溢出。
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: ThemePage(store: store, guard: (action) => action()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.byKey(const ValueKey('guga-accent-blue')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(store.book.aiAccent, 'purple');
    await tester.runAsync(
      () => store.change((b) => b.active.appearance.remove('image')),
    );
    await tester.pumpAndSettle();
    expect(resolveAiAccent(store.book).light, GugaAccent.purple.colors.light);
    expect(
      tester
          .widget<IosSwitch>(
            find.byKey(const ValueKey('guga-accent-wallpaper')),
          )
          .onChanged,
      isNull,
    );
  });

  test('任意自定义色推出的主色在深浅两套里都读得清', () {
    for (var hue = 0; hue < 360; hue += 20) {
      for (final l in const [.22, .5, .8, .96]) {
        final c = AccentColors.fromSeed(fromOklch(l, .13, hue.toDouble()));
        expect(contrastRatio(c.light, Colors.white), greaterThanOrEqualTo(4.5));
        expect(
          contrastRatio(c.lightText, const Color(0xFFF2F2F7)),
          greaterThanOrEqualTo(5.5),
        );
        expect(
          contrastRatio(c.dark, const Color(0xFF262A30)),
          greaterThanOrEqualTo(6),
        );
        expect(contrastRatio(c.onDark, c.dark), greaterThanOrEqualTo(4.5));
      }
    }
  });
}
