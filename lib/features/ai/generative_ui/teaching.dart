import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../../glass_dock.dart';
import '../../../ios.dart';
import '../answer_format.dart';
import 'expression.dart';
import 'protocol.dart';
import 'registry.dart';
import 'renderer.dart' show gugaSeriesColor;

/// 讲解类组件：cells（数组格子）、stepper（步骤播放器）、math（公式）、code（代码）、diagram（台阶图）。
/// 视觉参数对应 output/design/guga-ui-components.html v1 设计稿。

const _tabular = [FontFeature.tabularFigures()];

/// 浅底色，用于格子、算式条、图标槽，随深浅色主题切换。
Color gugaTint(String? token, {required bool dark}) => switch (token) {
  'blue' => dark ? const Color(0xFF1F3050) : const Color(0xFFE6EEFC),
  'purple' => dark ? const Color(0xFF2C2640) : const Color(0xFFEFEAFB),
  'green' => dark ? const Color(0xFF163A33) : const Color(0xFFDDF2EC),
  'teal' => dark ? const Color(0xFF16332E) : const Color(0xFFDEF1ED),
  'orange' => dark ? const Color(0xFF3A2D18) : const Color(0xFFFBEFDD),
  'red' => dark ? const Color(0xFF40201F) : const Color(0xFFFCE5E7),
  _ => dark ? const Color(0xFF232B3A) : const Color(0xFFF1F3F8),
};

Color gugaOutline(bool dark) =>
    dark ? const Color(0xFF394457) : const Color(0xFFCDD5E3);
Color gugaCardLine(bool dark) =>
    dark ? const Color(0xFF2A3448) : const Color(0xFFD9E5FA);
Color gugaCellFill(bool dark) => dark ? const Color(0xFF1E2634) : Colors.white;

/// 数字整数不带小数，其余最多两位并去掉末尾 0；字符串原样。
String gugaDisplay(Object? v) {
  if (v is num) {
    final d = v.toDouble();
    if ((d - d.roundToDouble()).abs() < 1e-9) return '${d.round()}';
    var s = formatGugaNumber(d, digits: 2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }
  return '$v';
}

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

// ───────────────────────── cells ─────────────────────────

typedef _Arc = ({int from, int to, String color});

Widget buildGugaCells(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  final p = node.props;
  final c = render.controller;
  final items = [
    for (final e in p['items'] as List) gugaDisplay(c.evaluate(e)),
  ];
  List<String> strings(String key) => [
    for (final e in (p[key] as List?) ?? const []) '${c.evaluate(e)}',
  ];
  final arcs = <_Arc>[];
  for (final a in (p['arcs'] as List?) ?? const []) {
    final from = c.evaluate((a as Map)['from']);
    final to = c.evaluate(a['to']);
    if (from is num &&
        to is num &&
        from == from.truncate() &&
        to == to.truncate() &&
        from >= 0 &&
        to >= 0 &&
        from < items.length &&
        to < items.length &&
        from != to) {
      arcs.add((
        from: from.toInt(),
        to: to.toInt(),
        color: (a['color'] as String?) ?? 'blue',
      ));
    }
  }
  return Semantics(
    label: '数组 ${items.join('，')}',
    child: _CellsView(
      items: items,
      states: strings('states'),
      captions: strings('captions'),
      arcs: arcs,
      large: p['size'] == 'l',
      indexFrom: (p['indexFrom'] as int?) ?? 0,
    ),
  );
}

class _CellsView extends StatelessWidget {
  const _CellsView({
    required this.items,
    required this.states,
    required this.captions,
    required this.arcs,
    required this.large,
    required this.indexFrom,
  });

  final List<String> items, states, captions;
  final List<_Arc> arcs;
  final bool large;
  final int indexFrom;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    return LayoutBuilder(
      builder: (context, box) {
        final gap = large ? 6.0 : 4.0;
        final n = items.length;
        var cw = large ? 50.0 : 31.0;
        final minCw = large ? 36.0 : 24.0;
        if (n * cw + (n - 1) * gap > box.maxWidth) {
          cw = math.max(minCw, (box.maxWidth - (n - 1) * gap) / n);
        }
        final width = n * cw + (n - 1) * gap;
        final arcH = arcs.isEmpty ? 0.0 : 50.0;
        final centers = [for (var i = 0; i < n; i++) i * (cw + gap) + cw / 2];
        final row = SizedBox(
          width: width,
          child: Stack(
            children: [
              if (arcs.isNotEmpty)
                Positioned(
                  left: 0,
                  top: 0,
                  width: width,
                  height: arcH,
                  child: CustomPaint(
                    painter: _ArcsPainter(
                      arcs: arcs,
                      centers: centers,
                      dark: dark,
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(top: arcH),
                child: Row(
                  children: [
                    for (var i = 0; i < n; i++) ...[
                      SizedBox(
                        width: cw,
                        child: _CellItem(
                          text: items[i],
                          state: i < states.length
                              ? states[i]
                              : (items[i] == '?' ? 'pend' : 'done'),
                          caption: i < captions.length
                              ? captions[i]
                              : '${indexFrom + i}',
                          large: large,
                          dark: dark,
                        ),
                      ),
                      if (i < n - 1) SizedBox(width: gap),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
        if (width <= box.maxWidth + .5) {
          return Align(alignment: Alignment.centerLeft, child: row);
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: row,
        );
      },
    );
  }
}

class _CellItem extends StatelessWidget {
  const _CellItem({
    required this.text,
    required this.state,
    required this.caption,
    required this.large,
    required this.dark,
  });

  final String text, state, caption;
  final bool large, dark;

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final blue = gugaSeriesColor('blue', dark: dark);
    final purple = gugaSeriesColor('purple', dark: dark);
    final green = gugaSeriesColor('green', dark: dark);
    final (Color fill, Color line, Color fg) = switch (state) {
      'srcA' => (gugaTint('blue', dark: dark), blue, blue),
      'srcB' => (gugaTint('purple', dark: dark), purple, purple),
      'cur' || 'pick' => (gugaTint('green', dark: dark), green, green),
      'skip' => (gugaTint(null, dark: dark), gugaOutline(dark), ios.secondary),
      'pend' => (Colors.transparent, gugaOutline(dark), ios.secondary),
      _ => (gugaTint(null, dark: dark), gugaOutline(dark), ink),
    };
    final h = large ? 54.0 : 38.0;
    final glow = state == 'cur' || state == 'pick';
    final inner = Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Text(
            text,
            style: TextStyle(
              fontSize: large ? 22 : 17,
              fontWeight: state == 'pend' ? FontWeight.w500 : FontWeight.w700,
              color: fg,
              fontFeatures: _tabular,
            ),
          ),
        ),
      ),
    );
    final captionColor = switch (state) {
      'pick' => green,
      _ => ios.secondary,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: h,
          decoration: state == 'pend'
              ? null
              : BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(large ? 12 : 9),
                  border: Border.all(color: line, width: 1.5),
                  boxShadow: glow
                      ? [
                          BoxShadow(
                            color: green.withValues(alpha: .16),
                            spreadRadius: 3,
                          ),
                        ]
                      : null,
                ),
          child: state == 'pend'
              ? CustomPaint(
                  painter: GugaDashedRRect(color: line, radius: large ? 12 : 9),
                  child: inner,
                )
              : inner,
        ),
        const SizedBox(height: 4),
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(
            fontSize: large ? 12.5 : 11.5,
            fontWeight: state == 'pick' ? FontWeight.w700 : FontWeight.w400,
            color: captionColor,
            fontFeatures: _tabular,
          ),
        ),
      ],
    );
  }
}

class GugaDashedRRect extends CustomPainter {
  const GugaDashedRRect({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(GugaDashedRRect old) =>
      old.color != color || old.radius != radius;
}

class _ArcsPainter extends CustomPainter {
  const _ArcsPainter({
    required this.arcs,
    required this.centers,
    required this.dark,
  });
  final List<_Arc> arcs;
  final List<double> centers;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final landing = <int, int>{};
    for (final (i, a) in arcs.indexed) {
      final color = gugaSeriesColor(a.color, dark: dark);
      final k = landing[a.to] = (landing[a.to] ?? -1) + 1;
      final total = arcs.where((e) => e.to == a.to).length;
      final dx = (k - (total - 1) / 2) * 7;
      final x1 = centers[a.from];
      final x2 = centers[a.to] + dx;
      final span = (a.to - a.from).abs();
      final lift = math.min(size.height - 10, 12.0 + 9.0 * span + i * 2);
      final yb = size.height - 4;
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(x1, yb)
        ..cubicTo(x1, yb - lift * 1.4, x2, yb - lift * 1.4, x2, yb - 3);
      canvas.drawPath(path, paint);
      final head = Path()
        ..moveTo(x2 - 4.5, yb - 9)
        ..lineTo(x2, yb - 2)
        ..lineTo(x2 + 4.5, yb - 9);
      canvas.drawPath(head, paint..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(_ArcsPainter old) =>
      old.arcs != arcs || old.centers != centers || old.dark != dark;
}

// ───────────────────────── stepper ─────────────────────────

Widget buildGugaStepper(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) => _StepperView(node: node, render: render);

class _StepperView extends StatefulWidget {
  const _StepperView({required this.node, required this.render});
  final GugaUiNodeRecord node;
  final GugaRenderContext render;

  @override
  State<_StepperView> createState() => _StepperViewState();
}

class _StepperViewState extends State<_StepperView> {
  Timer? _timer;

  String get _bind => widget.node.props['bind'] as String;
  GugaStateDef get _def =>
      widget.render.controller.document.header.state[_bind]!;
  int get _count => ((_def.max! - _def.min!) / _def.step!).round() + 1;
  int get _index {
    final v = (widget.render.controller.get(_bind) as num).toDouble();
    return ((v - _def.min!) / _def.step!).round().clamp(0, _count - 1);
  }

  void _goto(int i) {
    final next = i.clamp(0, _count - 1);
    if (next == _index) return;
    HapticFeedback.selectionClick();
    try {
      widget.render.controller.set(_bind, _def.min! + next * _def.step!);
    } catch (_) {}
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _togglePlay() {
    if (_timer != null) {
      setState(_stop);
      return;
    }
    if (_index >= _count - 1) _goto(0);
    setState(() {
      _timer = Timer.periodic(const Duration(milliseconds: 900), (t) {
        if (!mounted) return t.cancel();
        if (_index >= _count - 1) {
          setState(_stop);
          return;
        }
        _goto(_index + 1);
      });
    });
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final ios = IosColors.of(context);
    final blue = gugaSeriesColor('blue', dark: dark);
    final label = widget.node.props['label'] as String;
    final unit = widget.node.props['unit'] as String?;
    final value = (widget.render.controller.get(_bind) as num).toDouble();
    final idx = _index, n = _count;
    final shown =
        '${gugaDisplay(value)}${unit != null && unit.isNotEmpty ? ' $unit' : ''}';
    return Semantics(
      label: '$label $shown，第 ${idx + 1} 步，共 $n 步',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: '  $shown',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: blue,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                '第 ${idx + 1} 步 / 共 $n 步',
                style: TextStyle(
                  fontSize: 13,
                  color: ios.secondary,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _StepTrack(count: n, index: idx, dark: dark, onSelect: _goto),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _StepButton(
                  key: ValueKey('guga-step-prev-$_bind'),
                  label: '上一步',
                  icon: Icons.chevron_left_rounded,
                  iconFirst: true,
                  dark: dark,
                  onTap: idx > 0 ? () => _goto(idx - 1) : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StepButton(
                  key: ValueKey('guga-step-next-$_bind'),
                  label: '下一步',
                  icon: Icons.chevron_right_rounded,
                  primary: true,
                  dark: dark,
                  onTap: idx < n - 1 ? () => _goto(idx + 1) : null,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                child: _StepButton(
                  key: ValueKey('guga-step-play-$_bind'),
                  label: _timer == null ? '播放' : '暂停',
                  icon: _timer == null
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  iconOnly: true,
                  dark: dark,
                  onTap: _togglePlay,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    required this.label,
    required this.icon,
    required this.dark,
    required this.onTap,
    this.primary = false,
    this.iconOnly = false,
    this.iconFirst = false,
  });

  final String label;
  final IconData icon;
  final bool dark, primary, iconOnly, iconFirst;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final blue = gugaSeriesColor('blue', dark: dark);
    final enabled = onTap != null;
    final fg = primary
        ? (dark ? const Color(0xFF0F141C) : Colors.white)
        : Theme.of(context).colorScheme.onSurface;
    final text = Text(
      label,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg),
    );
    final ic = Icon(icon, size: iconOnly ? 22 : 18, color: fg);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: enabled ? 1 : .4,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: primary ? blue : gugaCellFill(dark),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary ? blue : gugaCardLine(dark)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: iconOnly
                  ? [ic]
                  : iconFirst
                  ? [ic, text]
                  : [text, ic],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepTrack extends StatelessWidget {
  const _StepTrack({
    required this.count,
    required this.index,
    required this.dark,
    required this.onSelect,
  });

  final int count, index;
  final bool dark;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        const pad = 11.0;
        void pick(double dx) {
          final w = box.maxWidth - pad * 2;
          onSelect(((dx - pad) / w * (count - 1)).round().clamp(0, count - 1));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => pick(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
          child: SizedBox(
            height: 26,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrackPainter(
                count: count,
                index: index,
                dark: dark,
                pad: pad,
                rail: IosColors.of(context).fill,
                card: gugaCellFill(dark),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TrackPainter extends CustomPainter {
  const _TrackPainter({
    required this.count,
    required this.index,
    required this.dark,
    required this.pad,
    required this.rail,
    required this.card,
  });
  final int count, index;
  final bool dark;
  final double pad;
  final Color rail, card;

  @override
  void paint(Canvas canvas, Size size) {
    final blue = gugaSeriesColor('blue', dark: dark);
    final y = size.height / 2;
    final w = size.width - pad * 2;
    double x(int i) => pad + (count == 1 ? 0 : w * i / (count - 1));
    final railPaint = Paint()
      ..color = rail
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, y), Offset(pad + w, y), railPaint);
    canvas.drawLine(
      Offset(pad, y),
      Offset(x(index), y),
      railPaint..color = blue,
    );
    if (count <= 24) {
      for (var i = 0; i < count; i++) {
        if (i == index) continue;
        canvas.drawCircle(
          Offset(x(i), y),
          3.6,
          Paint()..color = i < index ? blue : rail,
        );
        canvas.drawCircle(
          Offset(x(i), y),
          3.6,
          Paint()
            ..color = card
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }
    final c = Offset(x(index), y);
    canvas.drawCircle(
      c.translate(0, 1.5),
      10,
      Paint()..color = blue.withValues(alpha: .25),
    );
    canvas.drawCircle(c, 9.5, Paint()..color = card);
    canvas.drawCircle(
      c,
      9.5,
      Paint()
        ..color = blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.count != count ||
      old.index != index ||
      old.dark != dark ||
      old.rail != rail;
}

// ───────────────────────── math ─────────────────────────

final _placeholder = RegExp(r'<<([A-Za-z][A-Za-z0-9_]*)(?::([a-z]+))?>>');

/// 把 `<<name>>` / `<<name:blue>>` 替换成当前数值；带颜色时用 \textcolor 着色。
String gugaTexSubstitute(
  String tex,
  Map<String, Object?> values, {
  required bool dark,
}) => tex.replaceAllMapped(_placeholder, (m) {
  final raw = gugaDisplay(
    values[m[1]],
  ).replaceAll(RegExp(r'[\\{}$%&#^_~]'), '');
  final color = m[2];
  if (color == null) return '{$raw}';
  final hex = gugaSeriesColor(
    color,
    dark: dark,
  ).toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
  return '{\\textcolor{#$hex}{$raw}}';
});

Widget buildGugaMath(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  final dark = _dark(context);
  final p = node.props;
  final values = <String, Object?>{
    for (final e in ((p['vars'] as Map?) ?? const {}).entries)
      e.key as String: render.controller.evaluate(e.value),
  };
  final tex = gugaTexSubstitute(p['tex'] as String, values, dark: dark);
  final block = p['display'] != 'inline';
  final ink = Theme.of(context).colorScheme.onSurface;
  final formula = SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Math.tex(
      tex,
      mathStyle: block ? MathStyle.display : MathStyle.text,
      settings: const TexParserSettings(maxExpand: 128),
      textStyle: TextStyle(fontSize: block ? 18 : 16, color: ink),
      onErrorFallback: (_) => Text(
        tex.replaceAll(RegExp(r'\\textcolor\{[^}]*\}'), ''),
        style: TextStyle(fontSize: 15, color: ink),
      ),
    ),
  );
  return Semantics(
    label: '公式 $tex',
    child: block
        ? Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF171D28) : const Color(0xFFFAFCFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: gugaCardLine(dark), width: .9),
            ),
            child: formula,
          )
        : Align(alignment: Alignment.centerLeft, child: formula),
  );
}

// ───────────────────────── code ─────────────────────────

Widget buildGugaCode(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  final dark = _dark(context);
  final ios = IosColors.of(context);
  final ink = Theme.of(context).colorScheme.onSurface;
  final lang = (node.props['lang'] as String).toLowerCase();
  final source = (node.props['source'] as String).trimRight();
  final marks = {
    for (final n in (node.props['highlight'] as List?) ?? const []) n as int,
  };
  final lines = source.split('\n');
  const fontSize = 12.5, height = 1.6;
  const lineH = fontSize * height;
  final style = TextStyle(
    fontFamily: 'monospace',
    fontSize: fontSize,
    height: height,
    color: ink,
  );
  const strut = StrutStyle(
    fontFamily: 'monospace',
    fontSize: fontSize,
    height: height,
    forceStrutHeight: true,
  );
  final numberStyle = style.copyWith(
    color: ios.secondary.withValues(alpha: .7),
  );
  return Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: dark ? const Color(0xFF192230) : const Color(0xFFF5F7FB),
      border: Border.all(
        color: dark ? const Color(0xFF2A3448) : const Color(0xFFE3E9F1),
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  lang,
                  style: TextStyle(fontSize: 12, color: ios.secondary),
                ),
              ),
              IconButton(
                tooltip: '复制代码',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: source));
                  showDockToast(context, '已复制');
                },
                icon: Icon(Icons.copy_rounded, size: 16, color: ios.secondary),
              ),
              const SizedBox(width: 2),
            ],
          ),
        ),
        Divider(height: 1, thickness: .5, color: ios.separator),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Stack(
              children: [
                for (final n in marks)
                  if (n <= lines.length)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: (n - 1) * lineH,
                      height: lineH,
                      child: ColoredBox(
                        color: gugaSeriesColor(
                          'green',
                          dark: dark,
                        ).withValues(alpha: .13),
                      ),
                    ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          [
                            for (var i = 1; i <= lines.length; i++) '$i',
                          ].join('\n'),
                          textAlign: TextAlign.left,
                          style: numberStyle,
                          strutStyle: strut,
                        ),
                      ),
                      Text.rich(
                        codeSpan(source, lang, dark),
                        style: style,
                        strutStyle: strut,
                        softWrap: false,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

// ───────────────────────── diagram（台阶图） ─────────────────────────

typedef _StairArrow = ({int from, int to, String color, String? label});

Widget buildGugaDiagram(
  BuildContext context,
  GugaUiNodeRecord node,
  GugaRenderContext render,
) {
  final p = node.props;
  final c = render.controller;
  final count = (c.evaluate(p['count']) as num).toInt().clamp(1, 12);
  final cur = p.containsKey('cur')
      ? (c.evaluate(p['cur']) as num).toInt().clamp(0, count)
      : count;
  final values = [
    for (final e in (p['values'] as List?) ?? const [])
      gugaDisplay(c.evaluate(e)),
  ];
  final arrows = <_StairArrow>[
    for (final a in (p['arrows'] as List?) ?? const [])
      (
        from: (c.evaluate((a as Map)['from']) as num).toInt().clamp(0, count),
        to: (c.evaluate(a['to']) as num).toInt().clamp(0, count),
        color: (a['color'] as String?) ?? 'blue',
        label: a['label'] as String?,
      ),
  ];
  final ios = IosColors.of(context);
  final dark = _dark(context);
  return Semantics(
    label: '台阶图，共 $count 级，当前第 $cur 级',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            const vw = 342.0;
            final arcTop = arrows.isEmpty ? 6.0 : 22.0 + 20.0 * arrows.length;
            final vh = arcTop + 124;
            final s = box.maxWidth / vw;
            return SizedBox(
              height: vh * s,
              child: CustomPaint(
                painter: _StairsPainter(
                  count: count,
                  cur: cur,
                  values: values,
                  arrows: arrows,
                  arcTop: arcTop,
                  dark: dark,
                  secondary: ios.secondary,
                  ink: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            );
          },
        ),
        if (arrows.any((a) => a.label != null)) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final a in arrows)
                if (a.label != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 4,
                        decoration: BoxDecoration(
                          color: gugaSeriesColor(a.color, dark: dark),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        a.label!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: ios.secondary,
                        ),
                      ),
                    ],
                  ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _StairsPainter extends CustomPainter {
  const _StairsPainter({
    required this.count,
    required this.cur,
    required this.values,
    required this.arrows,
    required this.arcTop,
    required this.dark,
    required this.secondary,
    required this.ink,
  });

  final int count, cur;
  final List<String> values;
  final List<_StairArrow> arrows;
  final double arcTop;
  final bool dark;
  final Color secondary, ink;

  @override
  void paint(Canvas canvas, Size size) {
    const vw = 342.0;
    canvas.scale(size.width / vw);
    final n = count + 1;
    final bw = math.min(46.0, (vw - 20) / n);
    final x0 = (vw - bw * n) / 2;
    final base = arcTop + 116;
    final step = math.min(22.0, 90 / count);
    double hgt(int i) => 26 + i * step;
    double top(int i) => base - hgt(i);
    double cx(int i) => x0 + i * bw + bw / 2;

    final tint = <int, String>{for (final a in arrows) a.from: a.color};
    for (var i = 0; i <= count; i++) {
      final isCur = i == cur;
      final token = isCur ? 'green' : tint[i];
      final fill = gugaTint(token, dark: dark);
      final line = token == null
          ? gugaOutline(dark)
          : gugaSeriesColor(token, dark: dark);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x0 + i * bw + 1, top(i), bw - 2, hgt(i)),
        const Radius.circular(7),
      );
      canvas.drawRRect(rect, Paint()..color = fill);
      canvas.drawRRect(
        rect,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = token == null ? 1.2 : 1.6,
      );
      final color = token == null ? secondary : line;
      _text(canvas, '$i', Offset(cx(i), top(i) + 6), 16, color, bold: true);
      if (i < values.length) {
        _text(canvas, values[i], Offset(cx(i), top(i) + 26), 12, color);
      }
    }
    canvas.drawLine(
      Offset(4, base + 1),
      Offset(vw - 4, base + 1),
      Paint()
        ..color = gugaOutline(dark)
        ..strokeWidth = 1.5,
    );

    final order = [...arrows]
      ..sort((a, b) => (a.to - a.from).abs().compareTo((b.to - b.from).abs()));
    final landing = <int, int>{};
    for (final (rank, a) in order.indexed) {
      final color = gugaSeriesColor(a.color, dark: dark);
      final k = landing[a.to] = (landing[a.to] ?? -1) + 1;
      final total = order.where((e) => e.to == a.to).length;
      final dx = (k - (total - 1) / 2) * 9;
      final start = Offset(cx(a.from), top(a.from) - 8);
      final end = Offset(cx(a.to) + dx, top(a.to) - 6);
      final peak = math.min(start.dy, end.dy) - 22 - rank * 20;
      final c1 = Offset(start.dx, peak - 6);
      final c2 = Offset(end.dx, peak - 6);
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
      if ((a.to - a.from).abs() >= 2) {
        for (final m in path.computeMetrics()) {
          var d = 0.0;
          while (d < m.length) {
            canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
            d += 11;
          }
        }
      } else {
        canvas.drawPath(path, paint);
      }
      final ang = math.atan2(end.dy - c2.dy, end.dx - c2.dx);
      final tip = end.translate(math.cos(ang) * 2, math.sin(ang) * 2);
      final head = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(
          tip.dx - math.cos(ang - .45) * 9,
          tip.dy - math.sin(ang - .45) * 9,
        )
        ..lineTo(
          tip.dx - math.cos(ang + .45) * 9,
          tip.dy - math.sin(ang + .45) * 9,
        )
        ..close();
      canvas.drawPath(head, Paint()..color = color);
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset topCenter,
    double size,
    Color color, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          fontFeatures: _tabular,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 44);
    tp.paint(canvas, topCenter.translate(-tp.width / 2, 0));
  }

  @override
  bool shouldRepaint(_StairsPainter old) =>
      old.count != count ||
      old.cur != cur ||
      old.dark != dark ||
      '${old.values}${old.arrows}' != '$values$arrows';
}
