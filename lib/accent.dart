import 'package:flutter/material.dart';
import 'package:timetable/campus_theme.dart';

import 'oklch.dart';

/// 课程块调色板：前 5 色与沈理相同，后 7 色补齐色相；
/// 顺序让依次分配的相邻课程色相拉开。
const gugaCoursePalette = <Color>[
  Color(0xFF448AFF),
  Color(0xFFFF9800),
  Color(0xFF9C27B0),
  Color(0xFF00C853),
  Color(0xFFFF5252),
  Color(0xFF26A69A),
  Color(0xFF5C6BC0),
  Color(0xFFE6A100),
  Color(0xFFEC407A),
  Color(0xFF29B6F6),
  Color(0xFF8D6E63),
  Color(0xFF7CB342),
];

/// 界面主色预设：学期标签、今天列、底栏选中项、添加按钮与弹层选中项。
/// App 设置里给 [appChoices] 三种，AI 主题里全部可选；课程块颜色不受影响。
enum GugaAccent {
  blue(
    '晴空蓝',
    AccentColors(
      Color(0xFF2F7CF6),
      Color(0xFF1F5FCC),
      Color(0xFF7AB0FF),
      Color(0xFF0B1F3F),
      Color(0xFF9CC3FF),
    ),
  ),
  purple(
    '葡萄紫',
    AccentColors(
      Color(0xFF7A5AF0),
      Color(0xFF5B3FCB),
      Color(0xFFB4A0FF),
      Color(0xFF23154F),
      Color(0xFFC9BAFF),
    ),
  ),
  ink(
    '墨黑',
    AccentColors(
      Color(0xFF1F2328),
      Color(0xFF1F2328),
      Color(0xFFE6E8E8),
      Color(0xFF111315),
      Color(0xFFF2F4F3),
    ),
  ),
  teal(
    '青绿',
    AccentColors(
      Color(0xFF0E8F7E),
      Color(0xFF0A6B5F),
      Color(0xFF5CD0BD),
      Color(0xFF0A2B26),
      Color(0xFF86E0D1),
    ),
  ),
  pink(
    '樱粉',
    AccentColors(
      Color(0xFFD6457A),
      Color(0xFFAD2B5C),
      Color(0xFFFF9DBD),
      Color(0xFF45132A),
      Color(0xFFFFBDD2),
    ),
  ),
  amber(
    '琥珀',
    AccentColors(
      Color(0xFFB26A00),
      Color(0xFF875000),
      Color(0xFFF5B95A),
      Color(0xFF382500),
      Color(0xFFFFCF87),
    ),
  );

  const GugaAccent(this.label, this.colors);
  final String label;
  final AccentColors colors;

  static const appChoices = [blue, purple, ink];

  static GugaAccent parse(Object? name) =>
      values.where((a) => a.name == name).firstOrNull ?? blue;

  ThemeData theme(Brightness brightness, {List<Color>? coursePalette}) =>
      colors.theme(brightness, coursePalette: coursePalette);
}

/// 一种主色在深浅两套界面里用到的颜色。
class AccentColors {
  const AccentColors(
    this.light,
    this.lightText,
    this.dark,
    this.onDark,
    this.darkText,
  );

  /// 由任意颜色推出整套：保留色相，只调明度，直到白字压在浅色主色上、
  /// 深色主色压在夜间卡片上都看得清。
  factory AccentColors.fromSeed(Color seed) {
    final o = toOklch(seed);
    Color until(double from, double step, double c, bool Function(Color) ok) {
      var l = from;
      while (true) {
        final color = fromOklch(l, c, o.h);
        if (ok(color) || l + step < .05 || l + step > .97) return color;
        l += step;
      }
    }

    final light = until(
      o.l,
      -.01,
      o.c,
      (c) => contrastRatio(c, Colors.white) >= 4.5,
    );
    final chroma = o.c.clamp(0.0, .13).toDouble();
    final dark = until(
      o.l < .7 ? .7 : o.l,
      .01,
      chroma,
      (c) => contrastRatio(c, const Color(0xFF262A30)) >= 6,
    );
    return AccentColors(
      light,
      until(
        toOklch(light).l,
        -.01,
        o.c,
        (c) => contrastRatio(c, const Color(0xFFF2F2F7)) >= 5.5,
      ),
      dark,
      fromOklch(.24, chroma.clamp(0, .05).toDouble(), o.h),
      until(
        toOklch(dark).l,
        .01,
        chroma,
        (c) => contrastRatio(c, const Color(0xFF262A30)) >= 7.5,
      ),
    );
  }

  final Color light, lightText, dark, onDark, darkText;

  Color of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// [coursePalette] 为空用咕嘎默认课程配色（跟随壁纸时由课表外观算出）。
  ThemeData theme(Brightness brightness, {List<Color>? coursePalette}) {
    final isDark = brightness == Brightness.dark;
    final base = AppPalette.defaults(brightness);
    final primary = isDark ? dark : light;
    final text = isDark ? darkText : lightText;
    Color tint(double a) =>
        Color.alphaBlend(primary.withValues(alpha: a), base.background);
    return AppTheme.build(
      brightness: brightness,
      useSystemFont: true,
      palette: base.copyWith(
        // 夜间底色用带一点蓝的石墨灰，不用接近纯黑的深色。
        background: isDark ? const Color(0xFF14161A) : null,
        surface: isDark ? const Color(0xFF1E2126) : null,
        card: isDark ? const Color(0xFF1E2126) : null,
        surfaceElevated: isDark ? const Color(0xFF262A30) : null,
        surfaceMuted: isDark ? const Color(0xFF262A30) : null,
        inputFill: isDark ? const Color(0xFF262A30) : null,
        searchFill: isDark ? const Color(0xFF262A30) : null,
        cardBorder: isDark ? const Color(0xFF2E333A) : null,
        outline: isDark ? const Color(0xFF2E333A) : null,
        divider: isDark ? const Color(0xFF2A2E35) : null,
        appBarBackground: isDark ? const Color(0xFF14161A) : null,
        primary: primary,
        onPrimary: isDark ? onDark : Colors.white,
        primaryContainer: tint(isDark ? .16 : .12),
        onPrimaryContainer: text,
        tagBackground: tint(isDark ? .14 : .10),
        tagText: text,
        navSelected: primary,
        coursePalette: coursePalette ?? gugaCoursePalette,
      ),
    ).copyWith(
      // 按 iOS 习惯：按下只铺浅色状态层，不扩散水波纹；进出页面横向推入，可从左缘滑回。
      splashFactory: NoSplash.splashFactory,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final p in TargetPlatform.values)
            p: const CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
