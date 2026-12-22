import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../accent.dart';
import '../../color_picker.dart';
import '../../feature_icons.dart';
import '../../oklch.dart';
import '../../theme_reveal.dart';
import '../../ui.dart';
import '../workspaces/workspace.dart';
import 'ai_theme.dart';

/// 深浅色三个选项，顺序就是卡片顺序。
const themeModes = {'light': '浅色', 'dark': '深色', 'app': '跟随 App'};

/// AI 设置里「主题」一行的副标题，如「跟随 App · 晴空蓝」。
String themeSummary(Workbook book) {
  final wall = book.aiWallpaperAccent && wallpaperAccentSeed(book) != null;
  return '${themeModes[book.aiTheme]} · ${wall ? '壁纸颜色' : chosenAiAccentLabel(book)}';
}

/// AI 设置 → 主题：深浅色、主色和图标样式，只作用于 AI 页面，改动立即生效。
class ThemePage extends StatefulWidget {
  const ThemePage({super.key, required this.store, required this.guard});
  final WorkspaceStore store;
  final Future<void> Function(Future<void> Function()) guard;

  @override
  State<ThemePage> createState() => _ThemePageState();
}

class _ThemePageState extends State<ThemePage> {
  static const chroma = .13;

  /// 拖自定义色条时的色相和明暗；AI 页面每 120ms 换一次色，松手再存最后一下。
  (double, double)? draft;
  Timer? commit;

  Workbook get book => widget.store.book;

  @override
  void dispose() {
    // 拖到一半直接返回：补上还没存的最后一下。
    if (commit?.isActive ?? false) {
      commit!.cancel();
      save();
    }
    super.dispose();
  }

  /// [WorkspaceStore.change] 写盘时不接受第二次改动：这期间的改动先攒着，
  /// 写完合并成一次再存，拖色条时也就只留最新的颜色。
  final queue = <void Function(Workbook)>[];
  bool saving = false;

  Future<void> change(void Function(Workbook) edit) async {
    queue.add(edit);
    if (saving) return;
    saving = true;
    while (queue.isNotEmpty) {
      final edits = [...queue];
      queue.clear();
      await widget.guard(
        () => widget.store.change((b) {
          for (final edit in edits) {
            edit(b);
          }
        }),
      );
    }
    saving = false;
  }

  void pickMode(BuildContext card, String mode) {
    if (mode == book.aiTheme) return;
    final now = Theme.of(context).brightness;
    final next = switch (mode) {
      'light' => Brightness.light,
      'dark' => Brightness.dark,
      _ => switch (book.theme) {
        'light' => Brightness.light,
        'dark' => Brightness.dark,
        _ => MediaQuery.platformBrightnessOf(context),
      },
    };
    if (now == next) {
      change((b) => b.aiTheme = mode);
      return;
    }
    final box = card.findRenderObject()! as RenderBox;
    ThemeReveal.run(
      context,
      box.localToGlobal(box.size.center(Offset.zero)),
      () => change((b) => b.aiTheme = mode),
    );
  }

  (double, double) get custom {
    if (draft case final d?) return d;
    final o = toOklch(customAccentSeed(book));
    return (o.h, o.l.clamp(HueLightStrips.minLight, HueLightStrips.maxLight));
  }

  void save() {
    final (h, l) = custom;
    final value = hexColor(fromOklch(l, chroma, h));
    change((b) => b.aiCustomAccent = value);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final seed = wallpaperAccentSeed(book);
      final wall = book.aiWallpaperAccent && seed != null;
      final style = FeatureIconStyle.parse(book.aiIconStyle);
      final (hue, light) = custom;
      return IosGroupedPage(
        title: '主题',
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            IosGroup(
              header: '外观',
              footer: '只改 AI 对话和 AI 设置，课表和其他页面不变。',
              children: [
                _Choices(
                  height: 124,
                  children: [
                    for (final MapEntry(:key, :value) in themeModes.entries)
                      Builder(
                        builder: (card) => _Choice(
                          key: ValueKey('guga-theme-$key'),
                          label: value,
                          selected: book.aiTheme == key,
                          onTap: () => pickMode(card, key),
                          child: CustomPaint(
                            painter: _PagePreview(key, resolveAiAccent(book)),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            IosGroup(
              header: '颜色',
              children: [
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: wall ? .35 : 1,
                  child: IgnorePointer(
                    ignoring: wall,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final a in GugaAccent.values)
                                _AccentDot(
                                  key: ValueKey('guga-accent-${a.name}'),
                                  label: a.label,
                                  colors: a.colors,
                                  enabled: !wall,
                                  selected:
                                      !wall && chosenAiAccent(book) == a.name,
                                  onTap: () =>
                                      change((b) => b.aiAccent = a.name),
                                ),
                              _AccentDot(
                                key: const ValueKey('guga-accent-custom'),
                                label: '自定义',
                                colors: AccentColors.fromSeed(
                                  customAccentSeed(book),
                                ),
                                ring: true,
                                enabled: !wall,
                                selected:
                                    !wall &&
                                    book.aiAccent == customAccentChoice,
                                onTap: () => change(
                                  (b) => b
                                    ..aiAccent = customAccentChoice
                                    ..aiCustomAccent ??= hexColor(
                                      defaultCustomAccent,
                                    ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SpringReveal(
                          open: !wall && book.aiAccent == customAccentChoice,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            child: HueLightStrips(
                              hue: hue,
                              light: light,
                              chroma: chroma,
                              onChanged: (h, l) {
                                setState(() => draft = (h, l));
                                commit ??= Timer(
                                  const Duration(milliseconds: 120),
                                  () {
                                    commit = null;
                                    save();
                                  },
                                );
                              },
                              onEnd: () {
                                commit?.cancel();
                                commit = null;
                                save();
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IosRow(
                  title: '使用壁纸颜色',
                  subtitle: seed == null
                      ? '先在「课表外观」里选一张背景图片'
                      : wall
                      ? '取自课表壁纸，关闭后恢复${chosenAiAccentLabel(book)}'
                      : '主色跟随课表壁纸',
                  enabled: seed != null,
                  trailing: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: IosSwitch(
                      key: const ValueKey('guga-accent-wallpaper'),
                      value: wall,
                      onChanged: seed == null
                          ? null
                          : (v) => change((b) => b.aiWallpaperAccent = v),
                    ),
                  ),
                ),
              ],
            ),
            IosGroup(
              header: '功能图标',
              footer: '用在 AI 设置和它的二级页里。',
              children: [
                _Choices(
                  height: 96,
                  children: [
                    for (final s in FeatureIconStyle.values)
                      _Choice(
                        key: ValueKey('guga-icons-${s.name}'),
                        label: s.label,
                        selected: s == style,
                        onTap: () => change((b) => b.aiIconStyle = s.name),
                        child: _IconSample(s),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// 三张等宽的选择卡。
class _Choices extends StatelessWidget {
  const _Choices({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(13, 13, 13, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 7),
          Expanded(
            child: _ChoiceHeight(height: height, child: child),
          ),
        ],
      ],
    ),
  );
}

class _ChoiceHeight extends InheritedWidget {
  const _ChoiceHeight({required this.height, required super.child});
  final double height;

  @override
  bool updateShouldNotify(_ChoiceHeight old) => old.height != height;
}

/// 一张选择卡：选中时外面套一圈主色。
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: IosPressable(
        pressedScale: .96,
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: selected ? primary : primary.withValues(alpha: 0),
                  width: 2,
                ),
              ),
              child: Container(
                height: context
                    .dependOnInheritedWidgetOfExactType<_ChoiceHeight>()!
                    .height,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ios.separator, width: .8),
                ),
                decoration: BoxDecoration(
                  color: ios.page,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: child,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: selected ? primary : ios.secondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 深浅色卡里的小界面；跟随 App 时左浅右深各一半。
class _PagePreview extends CustomPainter {
  const _PagePreview(this.mode, this.accent);
  final String mode;
  final AccentColors accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (mode != 'dark') _page(canvas, size, false);
    if (mode == 'light') return;
    canvas.save();
    if (mode == 'app') {
      canvas.clipRect(
        Rect.fromLTRB(size.width / 2, 0, size.width, size.height),
      );
    }
    _page(canvas, size, true);
    canvas.restore();
  }

  void _page(Canvas canvas, Size size, bool dark) {
    final w = size.width, h = size.height;
    void box(double x, double y, double bw, double bh, double r, Color c) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, bw, bh),
            Radius.circular(r),
          ),
          Paint()..color = c,
        );
    final card = dark ? const Color(0xFF262A30) : Colors.white;
    final line = dark ? const Color(0xFF3B4049) : const Color(0xFFD5D7DE);
    final strong = dark ? const Color(0xFF4A505B) : const Color(0xFFC4C7D0);
    final primary = dark ? accent.dark : accent.light;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = dark ? const Color(0xFF14161A) : const Color(0xFFF2F2F7),
    );
    box(12, 13, w * .34, 7, 3.5, strong);
    box(w * .55, 30, w * .45 - 10, 15, 7.5, primary);
    box(10, 52, w - 20, 34, 8, card);
    box(17, 60, w - 44, 5, 2.5, strong);
    box(17, 71, w - 58, 5, 2.5, line);
    box(10, h - 26, w - 20, 16, 8, card);
    canvas.drawCircle(Offset(w - 18, h - 18), 5, Paint()..color = primary);
  }

  @override
  bool shouldRepaint(_PagePreview old) =>
      old.mode != mode ||
      old.accent.light != accent.light ||
      old.accent.dark != accent.dark;
}

class _IconSample extends StatelessWidget {
  const _IconSample(this.style);
  final FeatureIconStyle style;

  @override
  Widget build(BuildContext context) {
    Widget row(IconData a, IconData b) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FeatureIcon(a, size: 26, style: style),
        const SizedBox(width: 11),
        FeatureIcon(b, size: 26, style: style),
      ],
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        row(Icons.event_rounded, Icons.auto_awesome_rounded),
        const SizedBox(height: 11),
        row(Icons.notifications_rounded, Icons.palette_rounded),
      ],
    );
  }
}

/// 一个主色圆点和名字。[ring] 是「自定义」：外面一圈彩虹，选中后中间是选好的颜色。
class _AccentDot extends StatelessWidget {
  const _AccentDot({
    super.key,
    required this.label,
    required this.colors,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.ring = false,
  });
  final String label;
  final AccentColors colors;
  final bool selected, enabled, ring;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? colors.dark : colors.light;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: selected,
        label: label,
        excludeSemantics: true,
        onTap: enabled ? onTap : null,
        child: IosPressable(
          pressedScale: .88,
          onTap: enabled && !selected ? onTap : null,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color.withValues(alpha: selected ? 1 : 0),
                    width: 2,
                  ),
                ),
                child: ring
                    ? CustomPaint(
                        painter: _HueRing(selected ? color : null),
                        child: selected
                            ? null
                            : Icon(
                                Icons.add_rounded,
                                size: 14,
                                color: ios.secondary,
                              ),
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                        ),
                        child: selected
                            ? Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: dark ? colors.onDark : Colors.white,
                              )
                            : null,
                      ),
              ),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : ios.secondary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HueRing extends CustomPainter {
  const _HueRing(this.center);
  final Color? center;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2, at = size.center(Offset.zero);
    canvas.drawCircle(
      at,
      r - 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..shader = SweepGradient(
          colors: [for (var i = 0; i <= 12; i++) fromOklch(.72, .15, i * 30.0)],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
    if (center case final c?) {
      canvas.drawCircle(at, math.max(0, r - 7), Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_HueRing old) => old.center != center;
}
