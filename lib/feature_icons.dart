import 'package:flutter/material.dart';

import 'features/ai/glass.dart' show svgPath;

/// 设置和各二级页图标的样式。三种都只用一个颜色，跟着界面主色走。
enum FeatureIconStyle {
  /// 浅色大形加深色重点。
  duotone('双色'),

  /// 整块实心，细节镂空。
  solid('几何'),

  /// 前后两片叠放，前片磨砂。
  glass('玻璃');

  const FeatureIconStyle(this.label);
  final String label;

  static FeatureIconStyle parse(Object? name) =>
      values.where((s) => s.name == name).firstOrNull ?? duotone;
}

/// 挂在主题上的图标样式，[FeatureIcon] 从这里取。
class FeatureIconTheme extends ThemeExtension<FeatureIconTheme> {
  const FeatureIconTheme(this.style);
  final FeatureIconStyle style;

  static FeatureIconStyle of(BuildContext context) =>
      Theme.of(context).extension<FeatureIconTheme>()?.style ??
      FeatureIconStyle.duotone;

  @override
  FeatureIconTheme copyWith({FeatureIconStyle? style}) =>
      FeatureIconTheme(style ?? this.style);

  @override
  FeatureIconTheme lerp(FeatureIconTheme? other, double t) =>
      t < .5 || other == null ? this : other;
}

/// 按 [IconData] 找到对应的自绘图形，用当前样式画。没有画过的图标退回原来的字形。
class FeatureIcon extends StatelessWidget {
  const FeatureIcon(
    this.icon, {
    super.key,
    this.size = 28,
    this.color,
    this.style,
  });
  final IconData icon;
  final double size;

  /// 默认用界面主色。
  final Color? color;

  /// 默认用主题里选的样式。
  final FeatureIconStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = this.color ?? theme.colorScheme.primary;
    final style = this.style ?? FeatureIconTheme.of(context);
    final glyph = featureGlyphs[icon];
    if (glyph == null) return Icon(icon, size: size * .86, color: color);
    return CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(
        style == FeatureIconStyle.glass ? glyph.glass ?? glyph : glyph,
        color,
        style,
        theme.brightness == Brightness.dark,
      ),
    );
  }
}

/// 一个图标的分层图形，坐标是 24×24。每一笔是一行文字：
/// `r x y 宽 高 圆角`、`c x y 半径`、`p 路径`（填充）、`s 线宽 路径`（描边）。
/// 三种样式都从同一组图层推出来，新图标只画一次。
class FeatureGlyph {
  const FeatureGlyph(
    this.base, {
    this.detail = const [],
    this.solidDetail,
    this.extra = const [],
    this.badge = const [],
    this.glassBadge = true,
    this.squareBack = false,
    this.glass,
  });

  /// 主体大形，只能用填充。
  final List<String> base;

  /// 主体里面的重点：双色时是深色，几何时镂空。
  final List<String> detail;

  /// 几何样式的镂空和 [detail] 不同时才给。
  final List<String>? solidDetail;

  /// 主体外面的部件，始终实心。
  final List<String> extra;

  /// 压在主体上的部件，几何时四周留一圈空隙。
  final List<String> badge;

  /// 玻璃样式的后片已经占了角标的位置时不再画 [badge]。
  final bool glassBadge;

  /// 玻璃样式的后片用圆角方形，默认是圆形。
  final bool squareBack;

  /// 分层图形叠上后片会显得乱时，玻璃样式改画这一个。
  final FeatureGlyph? glass;
}

typedef _Stroke = ({Path path, double? width});

final _strokes = <String, _Stroke>{};
final _bases = <FeatureGlyph, Path>{};

_Stroke _parse(String line) => _strokes.putIfAbsent(line, () {
  final body = line.substring(2);
  List<double> numbers() => body.split(' ').map(double.parse).toList();
  switch (line[0]) {
    case 'r':
      final [x, y, w, h, r] = numbers();
      return (
        path: Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h),
              Radius.circular(r),
            ),
          ),
        width: null,
      );
    case 'c':
      final [x, y, r] = numbers();
      return (
        path: Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r)),
        width: null,
      );
    case 's':
      final space = body.indexOf(' ');
      return (
        path: svgPath(body.substring(space + 1)),
        width: double.parse(body.substring(0, space)),
      );
    default:
      return (path: svgPath(body), width: null);
  }
});

Path _basePath(FeatureGlyph glyph) => _bases.putIfAbsent(
  glyph,
  () => glyph.base
      .map((line) => _parse(line).path)
      .reduce((a, b) => Path.combine(PathOperation.union, a, b)),
);

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.style, this.dark);
  final FeatureGlyph glyph;
  final Color color;
  final FeatureIconStyle style;
  final bool dark;

  /// [grow] 让每一笔向外多出一圈，用来在底下的图形上抠出空隙。
  void _draw(
    Canvas canvas,
    List<String> lines,
    Paint paint, {
    double grow = 0,
  }) {
    for (final line in lines) {
      final (:path, :width) = _parse(line);
      if (width == null) {
        canvas.drawPath(path, paint..style = PaintingStyle.fill);
        if (grow == 0) continue;
      }
      canvas.drawPath(
        path,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = (width ?? 0) + grow * 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    switch (style) {
      case FeatureIconStyle.duotone:
        canvas.drawPath(
          _basePath(glyph),
          Paint()..color = color.withValues(alpha: dark ? .36 : .28),
        );
        for (final layer in [glyph.detail, glyph.extra, glyph.badge]) {
          _draw(canvas, layer, Paint()..color = color);
        }
      case FeatureIconStyle.solid:
        const area = Rect.fromLTWH(-2, -2, 28, 28);
        canvas.saveLayer(area, Paint());
        canvas.drawPath(_basePath(glyph), Paint()..color = color);
        _draw(canvas, glyph.extra, Paint()..color = color);
        Paint hole() => Paint()..blendMode = BlendMode.dstOut;
        _draw(canvas, glyph.solidDetail ?? glyph.detail, hole());
        _draw(canvas, glyph.badge, hole(), grow: 1.4);
        _draw(canvas, glyph.badge, Paint()..color = color);
        canvas.restore();
      case FeatureIconStyle.glass:
        _paintGlass(canvas);
    }
    canvas.restore();
  }

  void _paintGlass(Canvas canvas) {
    Color light(double t) => Color.lerp(color, Colors.white, t)!;
    const area = Rect.fromLTWH(0, 0, 24, 24);
    Shader gradient(Color from, Color to) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [from, to],
    ).createShader(area);
    final back = _parse(
      glyph.squareBack ? 'r 9 2.2 12.8 12.8 4.2' : 'c 16 7.8 5.8',
    ).path;
    canvas.drawPath(back, Paint()..shader = gradient(light(.35), color));
    canvas
      ..translate(.2, 4.4)
      ..scale(.8);
    final front = _basePath(glyph);
    // 前片盖住的范围里只留模糊后的后片，做出磨砂透光；底色取卡片色。
    canvas.save();
    canvas.clipPath(front);
    canvas.drawPath(
      front,
      Paint()..color = dark ? const Color(0xFF1E2126) : Colors.white,
    );
    canvas
      ..scale(1 / .8)
      ..translate(-.2, -4.4);
    canvas.drawPath(
      back,
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
    canvas.restore();
    canvas.drawPath(
      front,
      Paint()
        ..shader = gradient(
          light(.8).withValues(alpha: dark ? .5 : .8),
          light(.45).withValues(alpha: dark ? .3 : .5),
        ),
    );
    canvas.drawPath(
      front,
      Paint()
        ..color = Colors.white.withValues(alpha: dark ? .45 : .9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85,
    );
    final mark = dark ? light(.75) : Color.lerp(color, Colors.black, .12)!;
    for (final layer in [
      glyph.detail,
      glyph.extra,
      if (glyph.glassBadge) glyph.badge,
    ]) {
      _draw(canvas, layer, Paint()..color = mark);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.style != style ||
      old.dark != dark;
}

// —— 图形 ——

const _disc = 'c 12 12 9.5';
const _card = 'r 3 3 18 18 5';
const _page =
    'p M7.5 2.5h6.2a3 3 0 0 1 2.1 .9l3.3 3.4a3 3 0 0 1 .9 2.1v8.100a4.500 4.500 0 0 1 -4.500 4.500h-8a4.500 4.500 0 0 1 -4.500 -4.500v-10a4.500 4.500 0 0 1 4.500 -4.500z';
const _calendar = 'r 3 4.3 18 16.7 4.5';
const _calendarHead =
    'p M3 10v-1.200a4.500 4.500 0 0 1 4.500 -4.500h9a4.500 4.500 0 0 1 4.500 4.500v1.200z';
const _calendarPegs = ['r 7 2 2.4 4.6 1.2', 'r 14.6 2 2.4 4.6 1.2'];
const _calendarGap = 'r 3 9.2 18 1.6 0';
const _bell =
    'p M12 2.800a6.600 6.600 0 0 0 -6.600 6.600v3.700l-1.700 2.900c-.7 1.200 .1 2.500 1.400 2.500h13.800c1.300 0 2.100 -1.300 1.400 -2.500l-1.700 -2.900v-3.700a6.600 6.600 0 0 0 -6.600 -6.600z';
const _bellClap = 'p M8.800 20h6.400a3.200 2.600 0 0 1 -6.400 0z';
const _bubble =
    'p M7.500 3h9a5 5 0 0 1 5 5v5.500a5 5 0 0 1 -5 5h-4l-4.300 3.100c-.7 .5 -1.400 .1 -1.400 -.7v-2.450a5 5 0 0 1 -4.300 -4.950v-5.500a5 5 0 0 1 5 -5z';
const _bubbleStar =
    'p M12 5.100q1.340 4.260 5.600 5.600q-4.260 1.340 -5.600 5.600q-1.340 -4.260 -5.600 -5.600q4.260 -1.340 5.600 -5.600z';
const _shield =
    'p M10.900 2.700a3 3 0 0 1 2.200 0l5.400 2.100a3 3 0 0 1 1.900 2.800v4.200c0 4.600 -3 8 -7.300 9.700a3 3 0 0 1 -2.200 0c-4.300 -1.700 -7.300 -5.100 -7.300 -9.700v-4.200a3 3 0 0 1 1.900 -2.800z';
const _image = 'r 2.5 4 19 16 4.5';
const _mountain =
    'p M2.500 15.800l4 -3.900a2.200 2.200 0 0 1 3 0l3.200 3.100l1.500 -1.400a2.200 2.200 0 0 1 3 0l4.300 4a4.500 4.500 0 0 1 -4.500 2.400h-10a4.500 4.500 0 0 1 -4.500 -4.200z';
const _mountainGap =
    's 1.7 M1.500 17.300l5.500 -5l5 4.700l3.700 -3.200l7 5.700';
const _sun = 'c 16.2 8.7 1.9';
const _padlock = 'r 3.8 9.8 16.4 11.7 4';
const _shackle = 's 2.4 M7.800 10v-2.300a4.200 4.200 0 0 1 8.400 0v2.300';
const _stack = 's 2.2 M8.200 2.900h8.800a4 4 0 0 1 4 4v8.800';
const _stacked = 'r 2.500 6 15.5 15.5 4.2';

const _calendarGlass = FeatureGlyph(
  ['r 2.8 3.2 19.4 18.1 5.2'],
  detail: ['s 2.4 M7.600 9.600h9.500M7.600 14.800h4.500'],
  squareBack: true,
);

const _aiGlyph = FeatureGlyph([_bubble], detail: [_bubbleStar]);
const _imageGlyph = FeatureGlyph(
  [_image],
  detail: [_mountain, _sun],
  solidDetail: [_mountainGap, _sun],
);
const _dateGlyph = FeatureGlyph(
  [_calendar],
  detail: [_calendarHead, 'r 12.8 13 4.8 4.8 1.6'],
  solidDetail: [_calendarGap, 'r 13 13.4 4.4 4.4 1.4'],
  extra: _calendarPegs,
  glass: _calendarGlass,
);
const _clockGlyph = FeatureGlyph(
  [_disc],
  detail: ['s 2.2 M12 6.800v5.400l3.600 2.200'],
);
const _restoreGlyph = FeatureGlyph(
  [_disc],
  detail: [
    's 2.1 M8.200 6.800v3.400h3.400',
    's 2.1 M8.400 10a4.700 4.700 0 1 1 -.9 4',
  ],
);
const _refreshGlyph = FeatureGlyph(
  [_disc],
  detail: [
    's 2.1 M15.800 6.800v3.400h-3.400',
    's 2.1 M15.600 10a4.700 4.700 0 1 0 .9 4',
  ],
);
const _moonGlyph = FeatureGlyph(
  [
    'p M10.200 3.200c.9 -.2 1.500 .7 1 1.500a7 7 0 0 0 8.300 10c.9 -.3 1.700 .5 1.300 1.400a9.300 9.300 0 1 1 -10.600 -12.900z',
  ],
  extra: [
    'p M17.500 3q.9 2.900 3.800 3.800q-2.900 .9 -3.800 3.800q-.9 -2.900 -3.800 -3.800q2.900 -.9 3.800 -3.800z',
  ],
);
const _downloadGlyph = FeatureGlyph(
  ['r 2.5 12 19 9.5 4.2'],
  badge: ['s 2.4 M12 3v11.500', 's 2.4 M7.800 10.600l4.200 4.200l4.200 -4.200'],
);
const _shieldCheck = FeatureGlyph(
  [_shield],
  detail: ['s 2.3 M8.300 12l2.600 2.600l4.900 -5'],
);

/// 设置行、说明行和关于页用到的全部图标。新增设置行时在这里补图形，
/// `test/feature_icons_test.dart` 会查漏。
final featureGlyphs = <IconData, FeatureGlyph>{
  Icons.add_rounded: const FeatureGlyph(
    [_disc],
    detail: ['s 2.4 M12 7.800v8.400M7.800 12h8.400'],
  ),
  Icons.remove_rounded: const FeatureGlyph(
    [_disc],
    detail: ['s 2.4 M7.800 12h8.400'],
  ),
  Icons.alarm_rounded: const FeatureGlyph(
    ['c 12 13 8.3'],
    detail: ['s 2.1 M12 8.800v4.400l2.900 1.700'],
    extra: ['s 2.6 M3.200 6.200l3 -2.600M20.800 6.200l-3 -2.600'],
  ),
  Icons.auto_awesome_outlined: _aiGlyph,
  Icons.auto_awesome_rounded: _aiGlyph,
  Icons.autorenew_rounded: _refreshGlyph,
  Icons.refresh_rounded: _refreshGlyph,
  Icons.restore_rounded: _restoreGlyph,
  Icons.history_rounded: const FeatureGlyph(
    [_bubble],
    detail: ['s 2.1 M12 6.600v4.500l3 1.800'],
  ),
  Icons.badge_rounded: const FeatureGlyph(
    ['r 2 4.5 20 15 4.2'],
    detail: [
      'c 8 10 2.1',
      'p M4.600 16.200a3.400 2.900 0 0 1 6.800 0z',
      's 1.9 M14.500 10h3.700M14.500 14h2.500',
    ],
  ),
  Icons.balance_rounded: const FeatureGlyph(
    [
      'p M1.800 13.200h8.400a4.200 4.200 0 0 1 -8.400 0z',
      'p M13.800 13.200h8.400a4.200 4.200 0 0 1 -8.400 0z',
    ],
    extra: [
      's 2.2 M12 3.500v17M8 20.500h8M6 7l6 -1.500l6 1.500',
      's 1.6 M6 7l-3.200 6M6 7l3.200 6M18 7l-3.200 6M18 7l3.200 6',
    ],
  ),
  Icons.bookmark_rounded: const FeatureGlyph(
    [
      'p M8.500 2.500h7a4 4 0 0 1 4 4v13.200c0 1.500 -1.600 2.300 -2.800 1.500l-4.700 -3.200l-4.700 3.200c-1.200 .8 -2.800 0 -2.800 -1.500v-13.200a4 4 0 0 1 4 -4z',
    ],
    detail: [
      'p M12 5.200q1.200 3.600 4.800 4.800q-3.600 1.200 -4.800 4.800q-1.200 -3.600 -4.800 -4.800q3.600 -1.200 4.800 -4.800z',
    ],
  ),
  Icons.collections_bookmark_rounded: const FeatureGlyph(
    [_stacked],
    detail: [
      'p M7.200 6h6.200v8.700c0 .8 -.8 1.200 -1.400 .7l-1.700 -1.400l-1.700 1.400c-.6 .5 -1.400 .1 -1.400 -.7z',
    ],
    extra: [_stack],
    squareBack: true,
  ),
  Icons.bubble_chart_rounded: const FeatureGlyph(
    ['c 8.6 14 6.6'],
    detail: ['c 6.8 12.2 1.7'],
    extra: ['c 17.3 6.8 4.2', 'c 18.4 17.8 2.6'],
  ),
  Icons.bug_report_rounded: const FeatureGlyph(
    ['r 6.5 8 11 13.5 5.5'],
    detail: ['s 2 M10 12.800h4M10 16.500h4'],
    extra: [
      's 2 M5 11.200l-2.300 -1.500M19 11.200l2.300 -1.500M4.600 15h-2.600M19.400 15h2.600M5.200 18.600l-2.200 1.600M18.800 18.600l2.200 1.600',
      'p M8 7a4 4 0 0 1 8 0z',
    ],
  ),
  Icons.calendar_month_rounded: const FeatureGlyph(
    [_calendar],
    detail: [
      _calendarHead,
      'c 8 13.6 1.25',
      'c 12 13.6 1.25',
      'c 16 13.6 1.25',
      'c 8 17.4 1.25',
      'c 12 17.4 1.25',
    ],
    solidDetail: [
      _calendarGap,
      'c 8 13.8 1.25',
      'c 12 13.8 1.25',
      'c 16 13.8 1.25',
      'c 8 17.5 1.25',
      'c 12 17.5 1.25',
    ],
    extra: _calendarPegs,
    glass: _calendarGlass,
  ),
  Icons.calendar_today_rounded: _dateGlyph,
  Icons.event_rounded: _dateGlyph,
  Icons.event_note_rounded: const FeatureGlyph(
    [_calendar],
    detail: [_calendarHead, 's 2 M7.500 13.700h9M7.500 17.300h5'],
    solidDetail: [_calendarGap, 's 2 M7.500 14h9M7.500 17.500h5'],
    extra: _calendarPegs,
    glass: _calendarGlass,
  ),
  Icons.campaign_rounded: const FeatureGlyph(
    [
      'p M15.500 4.200c1.100 -.7 2.500 .1 2.500 1.400v11.800c0 1.300 -1.400 2.100 -2.500 1.400l-4.500 -2.800h-4.500a4 4 0 0 1 -4 -4v-1a4 4 0 0 1 4 -4h4.500z',
    ],
    detail: ['s 2 M7 11.500h4.500'],
    extra: [
      'p M6 17.500h4v2.500a2 2 0 0 1 -4 0z',
      's 2.200 M20.800 9.300a4 4 0 0 1 0 4.400',
    ],
  ),
  Icons.clear_all_rounded: const FeatureGlyph(
    [_card],
    detail: ['s 2.1 M10 8.200h6.500M8.700 12h6.500M7.500 15.800h6.500'],
  ),
  Icons.code_rounded: const FeatureGlyph(
    [_card],
    detail: [
      's 2.1 M9.300 8.800l-3.200 3.200l3.200 3.200M14.700 8.800l3.200 3.200l-3.200 3.200',
    ],
    squareBack: true,
  ),
  Icons.code_off_rounded: const FeatureGlyph(
    ['r 3 2.5 12.5 19 4.2'],
    badge: ['s 2.4 M9.500 12h11.300M17.300 8.300l3.700 3.700l-3.700 3.700'],
  ),
  Icons.content_copy_rounded: const FeatureGlyph(
    [_stacked],
    detail: ['s 2 M6.500 12h7.500M6.500 16h4.500'],
    extra: [_stack],
    squareBack: true,
  ),
  Icons.content_paste_rounded: const FeatureGlyph(
    ['r 3.8 4 16.4 17.5 4.2'],
    detail: ['s 2 M8.200 12.300h7.600M8.200 16.300h4.600'],
    badge: ['r 8 2 8 4.8 2.2'],
  ),
  Icons.crop_rounded: const FeatureGlyph(
    ['r 6.500 6.500 11 11 1.5'],
    extra: [
      's 2.4 M6.500 2.500v12.500a2.500 2.500 0 0 0 2.500 2.500h12.500',
      's 2.4 M2.500 6.500h12.500a2.500 2.500 0 0 1 2.500 2.500v12.500',
    ],
    solidDetail: ['r 9 9 6 6 1'],
  ),
  Icons.data_object_rounded: const FeatureGlyph(
    [_card],
    detail: [
      's 2 M10 7.500h-.8a1.700 1.700 0 0 0 -1.700 1.700v1.300l-1.300 1.500l1.300 1.500v1.300a1.700 1.700 0 0 0 1.700 1.700h.8',
      's 2 M14 7.500h.8a1.700 1.700 0 0 1 1.700 1.700v1.300l1.300 1.500l-1.300 1.500v1.300a1.700 1.700 0 0 1 -1.700 1.700h-.8',
    ],
    squareBack: true,
  ),
  Icons.delete_outline_rounded: const FeatureGlyph(
    [
      'p M4.800 8.500h14.400l-.8 9.200a4.200 4.200 0 0 1 -4.200 3.800h-4.400a4.200 4.200 0 0 1 -4.200 -3.800z',
    ],
    detail: ['s 2 M10 12.300v5M14 12.300v5'],
    extra: ['s 2.4 M4 5.800h16M9.500 3.200h5'],
  ),
  Icons.description_rounded: const FeatureGlyph(
    [_page],
    detail: ['s 2 M8 11.500h8M8 15.500h5'],
  ),
  Icons.notes_rounded: const FeatureGlyph(
    [_card],
    detail: ['s 2.1 M7.500 8.300h9M7.500 12h9M7.500 15.700h5'],
  ),
  Icons.edit_note_rounded: const FeatureGlyph(
    [_page],
    detail: ['s 2 M7.500 8.500h4.500M7.500 12.500h3'],
    badge: [
      'p M18.700 10.600a2 2 0 0 1 2.800 2.800l-6.700 6.700l-3.600 .8l.8 -3.600z',
    ],
  ),
  Icons.directions_run_rounded: const FeatureGlyph(
    ['r 7 10 10 4 1.2'],
    extra: [
      'r 1.500 8.500 3.200 7 1.6',
      'r 4.600 5.500 4.200 13 2',
      'r 15.200 5.500 4.200 13 2',
      'r 19.300 8.500 3.200 7 1.6',
    ],
  ),
  Icons.directions_walk_rounded: const FeatureGlyph(
    [
      'p M12 2.500a7.500 7.500 0 0 1 7.500 7.500c0 4.500 -3.500 8.300 -6 10.800a2.100 2.100 0 0 1 -3 0c-2.500 -2.500 -6 -6.300 -6 -10.800a7.500 7.500 0 0 1 7.500 -7.500z',
    ],
    detail: ['c 12 10 2.8'],
  ),
  Icons.dns_rounded: const FeatureGlyph(
    ['r 2.500 3.200 19 8 3', 'r 2.500 12.800 19 8 3'],
    detail: [
      'c 7 7.2 1.4',
      'c 7 16.8 1.4',
      's 2 M12.500 7.200h5M12.500 16.800h5',
    ],
  ),
  Icons.download_rounded: _downloadGlyph,
  Icons.file_download_outlined: _downloadGlyph,
  Icons.extension_outlined: const FeatureGlyph(
    ['r 2.800 7 14.2 14.2 3.6'],
    badge: ['c 10 6 3', 'c 18 14 3'],
  ),
  Icons.folder_open_rounded: const FeatureGlyph(
    [
      'p M6 3.500h3.200a3 3 0 0 1 2.300 1l1.100 1.300h5.400a3.500 3.500 0 0 1 3.500 3.500v7.700a3.500 3.500 0 0 1 -3.500 3.500h-12a3.500 3.500 0 0 1 -3.500 -3.500v-10a3.500 3.500 0 0 1 3.500 -3.500z',
    ],
    badge: ['r 2.500 11 19 9.500 3.500'],
  ),
  Icons.free_breakfast_rounded: const FeatureGlyph(
    ['p M3 9.500h14.500v5.500a6 6 0 0 1 -6 6h-2.500a6 6 0 0 1 -6 -6z'],
    detail: ['s 2 M7 13.300v1.500a2.500 2.500 0 0 0 1.500 2.200'],
    extra: [
      's 2.2 M18 11.500h.7a2.500 2.500 0 0 1 0 5h-1.500',
      's 2 M7.500 3v3M12.800 3v3',
    ],
  ),
  Icons.image_search_rounded: const FeatureGlyph(
    [_image],
    detail: ['c 7.700 9.200 1.9'],
    badge: [
      's 2.300 M13.300 13.800a3.400 3.400 0 1 0 6.800 0a3.400 3.400 0 1 0 -6.800 0M19.300 16.400l2.700 2.700',
    ],
  ),
  Icons.photo_rounded: _imageGlyph,
  Icons.wallpaper_rounded: _imageGlyph,
  Icons.import_export_rounded: const FeatureGlyph(
    [_disc],
    detail: [
      's 2.1 M9 16.500v-8.500M6.500 10.300l2.500 -2.500l2.500 2.500M15 7.500v8.500M12.500 13.700l2.500 2.500l2.500 -2.500',
    ],
  ),
  Icons.info_outline_rounded: const FeatureGlyph(
    [_disc],
    detail: ['s 2.4 M12 11.500v5', 'c 12 7.700 1.4'],
  ),
  Icons.inventory_2_rounded: const FeatureGlyph(
    ['r 3.800 6 16.4 15.5 4'],
    detail: ['r 8.800 12.500 6.4 2.4 1.2'],
    badge: ['r 2.300 3 19.4 5.4 2.2'],
  ),
  Icons.key_rounded: const FeatureGlyph(
    ['c 8.300 15.200 6.300'],
    detail: ['c 7.600 15.900 2'],
    extra: ['s 2.600 M12.900 10.600l7.100 -7.100M16.800 6.700l3 3'],
  ),
  Icons.layers_rounded: const FeatureGlyph(
    [
      'p M10.600 9.500a3 3 0 0 1 2.800 0l6.900 3.600c1.300 .7 1.300 2.500 0 3.200l-6.900 3.700a3 3 0 0 1 -2.800 0l-6.900 -3.700c-1.300 -.7 -1.300 -2.500 0 -3.200z',
    ],
    badge: [
      'p M10.600 3.200a3 3 0 0 1 2.800 0l6.900 3.600c1.300 .7 1.300 2.500 0 3.200l-6.900 3.700a3 3 0 0 1 -2.800 0l-6.900 -3.700c-1.300 -.7 -1.300 -2.500 0 -3.200z',
    ],
  ),
  Icons.link_rounded: const FeatureGlyph(
    [_disc],
    detail: [
      's 2.1 M10.700 13.300a2.700 2.700 0 0 0 3.900 0l2 -2a2.750 2.750 0 0 0 -3.900 -3.900l-.7 .7',
      's 2.1 M13.300 10.700a2.700 2.700 0 0 0 -3.900 0l-2 2a2.750 2.750 0 0 0 3.900 3.900l.7 -.7',
    ],
  ),
  Icons.link_off_rounded: const FeatureGlyph(
    [_disc],
    detail: [
      's 2.1 M14.800 13.100l1.800 -1.800a2.750 2.750 0 0 0 -3.900 -3.900l-1.800 1.800',
      's 2.1 M9.200 10.900l-1.800 1.800a2.750 2.750 0 0 0 3.900 3.900l1.800 -1.800',
    ],
  ),
  Icons.lock_rounded: const FeatureGlyph(
    [_padlock],
    detail: ['s 2.600 M12 14.500v2.300'],
    extra: [_shackle],
  ),
  Icons.lock_clock_rounded: const FeatureGlyph(
    [_padlock],
    detail: ['s 2 M12 12.800v3l2 1.300'],
    extra: [_shackle],
  ),
  Icons.menu_book_rounded: const FeatureGlyph(
    [
      'p M2 6.500a2.500 2.500 0 0 1 2.900 -2.500c2.700 .3 5.200 1 7.100 2.200c1.900 -1.200 4.400 -1.900 7.100 -2.200a2.500 2.500 0 0 1 2.900 2.500v10a2.500 2.500 0 0 1 -2.300 2.500c-2.600 .2 -4.700 .8 -6.700 1.900a2 2 0 0 1 -2 0c-2 -1.100 -4.100 -1.700 -6.700 -1.900a2.500 2.500 0 0 1 -2.300 -2.500z',
    ],
    detail: ['s 2 M12 7v13', 's 1.800 M5.500 9.300l3 .7M5.500 13l3 .7'],
  ),
  Icons.nightlight_round: _moonGlyph,
  Icons.nights_stay_rounded: _moonGlyph,
  Icons.notifications_rounded: const FeatureGlyph(
    [_bell],
    extra: [_bellClap],
    badge: ['c 17.800 5.600 3.3'],
    glassBadge: false,
  ),
  Icons.notifications_active_rounded: const FeatureGlyph(
    [_bell],
    detail: ['s 2 M8.900 9.600a3.100 3.100 0 0 1 3.100 -3.100'],
    extra: [
      _bellClap,
      's 2 M2.200 8.500a8 8 0 0 1 2.300 -4.800M21.800 8.500a8 8 0 0 0 -2.300 -4.800',
    ],
  ),
  Icons.person_rounded: const FeatureGlyph(
    [
      'p M3.500 19.200a8.500 6.700 0 0 1 17 0a2.300 2.300 0 0 1 -2.300 2.300h-12.400a2.300 2.300 0 0 1 -2.300 -2.300z',
    ],
    extra: ['c 12 6.700 4.4'],
  ),
  Icons.pets_rounded: const FeatureGlyph(
    [
      'p M12 11.500c2.800 0 6.300 4 6.300 6.800a3 3 0 0 1 -3.800 2.900a9 9 0 0 0 -5 0a3 3 0 0 1 -3.800 -2.900c0 -2.800 3.500 -6.800 6.300 -6.800z',
    ],
    extra: [
      'c 4.300 11.500 2.2',
      'c 8.700 5.700 2.5',
      'c 15.300 5.700 2.5',
      'c 19.700 11.500 2.2',
    ],
  ),
  Icons.phone_iphone_rounded: const FeatureGlyph(
    ['r 5.500 2 13 20 4'],
    detail: ['s 2 M10 5.500h4', 's 2 M9.500 18.300h5'],
  ),
  Icons.play_circle_rounded: const FeatureGlyph(
    [_disc],
    detail: [
      'p M9.700 8.500v7c0 1 1 1.500 1.800 1l5.500 -3.500c.8 -.5 .8 -1.500 0 -2l-5.500 -3.500c-.8 -.5 -1.800 0 -1.800 1z',
    ],
  ),
  Icons.palette_rounded: const FeatureGlyph(
    [
      'p M12 2.500a9.500 9.500 0 1 0 0 19c1.900 0 2.700 -1.300 2.300 -2.700c-.5 -1.700 .5 -3.100 2.300 -3.100h1.700a3.200 3.200 0 0 0 3.200 -3.300c-.2 -5.600 -4.300 -9.900 -9.500 -9.900z',
    ],
    detail: [
      'c 7.300 12.200 1.65',
      'c 10.300 7.400 1.65',
      'c 15.600 7.900 1.65',
    ],
  ),
  Icons.push_pin_rounded: const FeatureGlyph(
    [
      'p M8.500 2.500h7a1.800 1.800 0 0 1 .8 3.400v4.300l2.500 2.700a1.900 1.900 0 0 1 -1.400 3.100h-10.800a1.900 1.900 0 0 1 -1.400 -3.100l2.500 -2.700v-4.300a1.800 1.800 0 0 1 .8 -3.400z',
    ],
    detail: ['s 2 M9.500 12.500h5'],
    extra: ['s 2.300 M12 17v4.500'],
  ),
  Icons.schedule_rounded: _clockGlyph,
  Icons.school_rounded: const FeatureGlyph(
    [
      'p M5.500 9h13v7.500c0 2.600 -3.300 4.300 -6.500 4.300s-6.500 -1.700 -6.500 -4.300z',
    ],
    badge: [
      'p M10.700 3.300a3 3 0 0 1 2.600 0l8 3.900c1.100 .6 1.100 2.100 0 2.700l-8 3.900a3 3 0 0 1 -2.600 0l-8 -3.900c-1.100 -.6 -1.100 -2.100 0 -2.700z',
    ],
    extra: ['s 2 M21.300 9.500v6'],
  ),
  Icons.search_rounded: const FeatureGlyph(
    ['c 10.500 10.500 8'],
    detail: ['s 2.1 M6.800 10.500a3.700 3.700 0 0 1 3.700 -3.700'],
    extra: ['s 2.900 M17 17l4 4'],
  ),
  Icons.shield_outlined: const FeatureGlyph(
    [_shield],
    detail: ['c 12 10.300 2.1', 's 2.200 M12 11v4.500'],
  ),
  Icons.verified_user_outlined: _shieldCheck,
  Icons.verified_user_rounded: _shieldCheck,
  Icons.speed_rounded: const FeatureGlyph(
    [
      'p M12 3.500a10 10 0 0 1 8.700 14.900a3 3 0 0 1 -2.600 1.600h-12.200a3 3 0 0 1 -2.600 -1.600a10 10 0 0 1 8.700 -14.900z',
    ],
    detail: ['c 12 14.500 2.1', 's 2.200 M12 14.500l3.700 -5'],
  ),
  Icons.timelapse_rounded: const FeatureGlyph(
    [_disc],
    detail: ['p M12 6a6 6 0 1 1 -6 6h6z'],
  ),
  Icons.timer_rounded: const FeatureGlyph(
    ['c 12 13.500 8'],
    detail: ['s 2.200 M12 9.300v4.500'],
    extra: ['s 2.400 M9.500 2.500h5', 's 2.200 M19 5.500l1.300 1.300'],
  ),
  Icons.tune_rounded: const FeatureGlyph(
    [_card],
    detail: [
      's 1.900 M6.800 9h10.400M6.800 15h10.400',
      'c 14.500 9 2.2',
      'c 9.500 15 2.2',
    ],
  ),
  Icons.vibration_rounded: const FeatureGlyph(
    ['r 6.500 2.500 11 19 3.6'],
    detail: ['s 2 M10.300 18h3.400'],
    extra: ['s 2.200 M3 8.500v7M21 8.500v7'],
  ),
  Icons.view_carousel_outlined: const FeatureGlyph(
    [_card],
    detail: ['r 6 13.600 12 4.4 2.2'],
    squareBack: true,
  ),
  Icons.view_quilt_outlined: const FeatureGlyph(
    ['r 3 3 8.200 18 2.7', 'r 12.800 12.800 8.200 8.200 2.7'],
    extra: ['r 12.800 3 8.200 8.200 2.7'],
  ),
  Icons.view_week_rounded: const FeatureGlyph(
    ['r 2.500 4 5.500 16 2.2', 'r 16 4 5.500 16 2.2'],
    extra: ['r 9.250 4 5.500 16 2.2'],
  ),
  Icons.visibility_outlined: const FeatureGlyph(
    [
      'p M12 4.500c4.500 0 7.800 2.900 9.500 5.900a3.200 3.200 0 0 1 0 3.200c-1.700 3 -5 5.900 -9.500 5.900s-7.800 -2.900 -9.500 -5.900a3.200 3.200 0 0 1 0 -3.200c1.700 -3 5 -5.900 9.500 -5.900z',
    ],
    detail: ['c 12 12 3.4'],
  ),
  Icons.wb_sunny_rounded: const FeatureGlyph(
    ['c 12 12 5.6'],
    extra: [
      's 2.300 M12 2v1.300M12 20.700v1.300M2 12h1.300M20.700 12h1.300M4.900 4.900l.9 .9M18.200 18.200l.9 .9M4.900 19.100l.9 -.9M18.200 5.800l.9 -.9',
    ],
  ),
  Icons.wb_twilight_rounded: const FeatureGlyph(
    ['p M5.500 16.500a6.500 6.500 0 0 1 13 0z'],
    extra: [
      's 2.300 M2.500 20h19M12 4v2.200M4 8.300l1.500 1.500M20 8.300l-1.500 1.500',
    ],
  ),
  Icons.widgets_rounded: const FeatureGlyph(
    [
      'r 3 3 8.200 8.200 2.7',
      'r 3 12.800 8.200 8.200 2.7',
      'r 12.800 12.800 8.200 8.200 2.7',
    ],
    extra: ['c 16.900 7.100 4.2'],
    glass: FeatureGlyph(
      ['r 3 4 18 17.4 5.2'],
      detail: [
        'r 6.700 7.700 4.3 4.3 1.4',
        'r 13 7.700 4.3 4.3 1.4',
        'r 6.700 13.700 4.3 4.3 1.4',
        'r 13 13.700 4.3 4.3 1.4',
      ],
    ),
  ),
};
