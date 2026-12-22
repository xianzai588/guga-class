import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../accent.dart';
import '../../feature_icons.dart';
import '../../ios.dart' show IosTheme;
import '../../oklch.dart';
import '../../wallpaper_tint.dart';
import '../workspaces/workspace.dart';

/// 自定义主色存进 [Workbook.aiAccent] 的值，颜色在 [Workbook.aiCustomAccent]。
const customAccentChoice = 'custom';

/// 还没选过自定义颜色时的起点。
const defaultCustomAccent = Color(0xFF187E95);

/// 自定义主色；没选过或存坏了时给默认起点。
Color customAccentSeed(Workbook book) =>
    parseHexColor(book.aiCustomAccent) ?? defaultCustomAccent;

/// 当前课表壁纸的主色，没有图片壁纸时为空。
Color? wallpaperAccentSeed(Workbook book) =>
    WallpaperTint.of(book.active, Brightness.light)?.swatches.firstOrNull;

/// 手动选的主色名（不看壁纸开关）；没选过时就是 App 的主色。
String chosenAiAccent(Workbook book) => book.aiAccent == customAccentChoice
    ? customAccentChoice
    : GugaAccent.parse(book.aiAccent ?? book.accent).name;

String chosenAiAccentLabel(Workbook book) =>
    chosenAiAccent(book) == customAccentChoice
    ? '自定义颜色'
    : GugaAccent.parse(chosenAiAccent(book)).label;

/// AI 页面实际生效的主色。
AccentColors resolveAiAccent(Workbook book) {
  final wall = book.aiWallpaperAccent ? wallpaperAccentSeed(book) : null;
  if (wall != null) return AccentColors.fromSeed(wall);
  final name = chosenAiAccent(book);
  return name == customAccentChoice
      ? AccentColors.fromSeed(customAccentSeed(book))
      : GugaAccent.parse(name).colors;
}

/// 由 App 主题 [app] 推出 AI 主题。深浅和主色都没有单独设时沿用 App 的，
/// 只多挂一个图标样式。
ThemeData aiThemeOf(ThemeData app, Workbook book) {
  final brightness = switch (book.aiTheme) {
    'light' => Brightness.light,
    'dark' => Brightness.dark,
    _ => app.brightness,
  };
  final colors = resolveAiAccent(book);
  final style = FeatureIconStyle.parse(book.aiIconStyle);
  final key = (app, brightness, colors.light, colors.dark, style);
  if (_last case (final k, final theme) when k == key) return theme;
  final base =
      brightness == app.brightness &&
          colors.of(brightness) == app.colorScheme.primary
      ? app
      : colors.theme(brightness);
  final theme = base.copyWith(
    extensions: [...base.extensions.values, FeatureIconTheme(style)],
  );
  _last = (key, theme);
  return theme;
}

/// 建一套主题不便宜，设置没变时重复用上一份。
((ThemeData, Brightness, Color, Color, FeatureIconStyle), ThemeData)? _last;

/// 让 [child] 用 AI 主题，设置改动立即生效；状态栏图标跟着换深浅。
/// 主题不会自己跟到新推出的页面，AI 里推二级页要用 [aiRoute]。
class AiTheme extends StatelessWidget {
  const AiTheme(this.store, {super.key, required this.child});
  final WorkspaceStore store;

  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, child) {
      final theme = aiThemeOf(Theme.of(context), store.book);
      return _AiThemeScope(
        store: store,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: theme.brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: IosTheme(data: theme, child: child!),
        ),
      );
    },
    child: child,
  );
}

class _AiThemeScope extends InheritedWidget {
  const _AiThemeScope({required this.store, required super.child});
  final WorkspaceStore store;

  @override
  bool updateShouldNotify(_AiThemeScope old) => old.store != store;
}

/// 从 AI 页面推出的二级页，继续用 AI 主题；从别处打开时就是普通页面。
CupertinoPageRoute<T> aiRoute<T>(BuildContext context, WidgetBuilder builder) =>
    CupertinoPageRoute<T>(builder: aiThemed(context, builder));

/// 同 [aiRoute]，给自定义过渡的路由用。
WidgetBuilder aiThemed(BuildContext context, WidgetBuilder builder) {
  final store = context.getInheritedWidgetOfExactType<_AiThemeScope>()?.store;
  if (store == null) return builder;
  return (_) => AiTheme(store, child: Builder(builder: builder));
}
