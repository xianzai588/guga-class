import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ai_endpoint.dart';
import '../../ios.dart';
import 'glass.dart';

/// 列表里显示的模型名：去掉「deepseek-ai/」这类服务商前缀。
String shortModel(String model) {
  final name = model.split('/').last.trim();
  return name.isEmpty ? model : name;
}

const _effortNotes = {
  'low': '日常提问，优先响应速度',
  'medium': '兼顾速度和回答质量',
  'high': '适合复杂分析和多步推导',
  'xhigh': '适合难题，耗时和用量较多',
  'max': '最高推理强度，耗时和用量最多',
};

Color effortColor(BuildContext context, String effort) => effort == 'max'
    ? (IosColors.of(context).dark
          ? const Color(0xffbb9aff)
          : const Color(0xff8148ed))
    : Theme.of(context).colorScheme.primary;

Future<String?> _picker(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext, StateSetter) rows,
) => showDialog<String>(
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (ctx, update) => SimpleDialog(
      constraints: const BoxConstraints(minWidth: 288, maxWidth: 336),
      backgroundColor: IosColors.of(ctx).cell,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      titlePadding: const EdgeInsets.only(top: 18),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      children: rows(ctx, update),
    ),
  ),
);

/// AI 设置与接口编辑页共用同一套档位和说明。
Future<String?> showEffortPicker(BuildContext context, AiEndpoint endpoint) {
  final current = selectedEffort(endpoint);
  return _picker(
    context,
    '思考强度',
    (ctx, _) => [
      for (final level in effortOptions(endpoint))
        ListTile(
          selected: level == current,
          selectedColor: effortColor(ctx, level),
          contentPadding: const EdgeInsets.symmetric(horizontal: 22),
          title: Text(effortLabels[level]!),
          subtitle: Text(
            _effortNotes[level]!,
            style: TextStyle(
              color: IosColors.of(ctx).secondary,
              fontSize: 12.5,
            ),
          ),
          trailing: level == current ? const Icon(Icons.check_rounded) : null,
          onTap: () => Navigator.pop(ctx, level),
        ),
    ],
  );
}

Future<String?> showModelPicker(
  BuildContext context,
  String current,
  List<String> models,
) {
  final groups = groupModels([current, ...models], current: current);
  var more = false;
  return _picker(context, '模型', (ctx, update) {
    Widget row(String model) => ListTile(
      title: Text(
        shortModel(model),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      selected: model == current,
      trailing: model == current ? const Icon(Icons.check_rounded) : null,
      onTap: () => Navigator.pop(ctx, model),
    );
    return [
      for (final model in groups.latest) row(model),
      if (groups.rest.isNotEmpty) ...[
        const Divider(height: 1, indent: 16, endIndent: 16),
        ListTile(
          title: const Text('更多模型'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${groups.rest.length}'),
              AnimatedRotation(
                turns: more ? .25 : 0,
                duration: const Duration(milliseconds: 180),
                child: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          onTap: () => update(() => more = !more),
        ),
        if (more)
          for (final model in groups.rest) row(model),
      ],
    ];
  });
}

/// 与输入框共享焦点区域，拖动时保留键盘。
class EffortCard extends StatefulWidget {
  const EffortCard(
    this.endpoint, {
    super.key,
    required this.onChanged,
    required this.onConfig,
  });
  final AiEndpoint endpoint;
  final ValueChanged<String> onChanged;
  final VoidCallback onConfig;
  @override
  State<EffortCard> createState() => _EffortCardState();
}

class _EffortCardState extends State<EffortCard> {
  String? preview;

  @override
  Widget build(BuildContext context) {
    final e = widget.endpoint;
    final options = effortOptions(e);
    if (options.isEmpty) return const SizedBox.shrink();
    final effort = options.contains(preview)
        ? preview!
        : selectedEffort(e) ?? options.first;
    final colors = IosColors.of(context);
    final accent = effortColor(context, effort);
    final ultra = effort == 'max';
    final steps = options.length - 1;
    void commit(String level) {
      setState(() => preview = null);
      widget.onChanged(level);
    }

    return AiGlass(
      raised: true,
      radius: 20,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AiPressable(
              key: const ValueKey('guga-ai-config'),
              tooltip: '切换模型',
              scale: .97,
              onTap: widget.onConfig,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      effortLabels[effort]!,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            shortModel(e.model),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.secondary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: colors.secondary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Semantics(
              label: '思考强度',
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 28,
                  trackShape: ultra
                      ? const _ParticleTrackShape()
                      : const RoundedRectSliderTrackShape(),
                  activeTrackColor: accent,
                  inactiveTrackColor: colors.fill,
                  tickMarkShape: ultra
                      ? SliderTickMarkShape.noTickMark
                      : const RoundSliderTickMarkShape(tickMarkRadius: 2.3),
                  activeTickMarkColor: const Color(0x90ffffff),
                  inactiveTickMarkColor: colors.secondary.withValues(
                    alpha: .42,
                  ),
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 15,
                    elevation: 2,
                    pressedElevation: 3,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: SizedBox(
                  height: 44,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (ultra) const IgnorePointer(child: _UltraTrack()),
                      Slider(
                        padding: EdgeInsets.zero,
                        max: steps.toDouble(),
                        divisions: steps,
                        value: options.indexOf(effort).toDouble(),
                        semanticFormatterCallback: (v) =>
                            effortLabels[options[v.round()]]!,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          setState(() => preview = options[v.round()]);
                        },
                        onChangeEnd: (v) => commit(options[v.round()]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 轨道由下层绘制。保留圆角轨道的几何尺寸，避免透明轨道让滑块越过末端。
class _ParticleTrackShape extends RoundedRectSliderTrackShape {
  const _ParticleTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {}
}

/// 仅在 Ultra 档挂载。粒子单独重绘，不重建滑杆、弹窗或后面的对话。
class _UltraTrack extends StatefulWidget {
  const _UltraTrack();

  @override
  State<_UltraTrack> createState() => _UltraTrackState();
}

class _UltraTrackState extends State<_UltraTrack>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      clock.stop();
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _UltraPainter(clock)));
}

class _UltraPainter extends CustomPainter {
  _UltraPainter(this.clock) : super(repaint: clock);
  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, (size.height - 28) / 2, size.width, 28);
    const gradient = LinearGradient(
      colors: [
        Color(0xff2247dd),
        Color(0xff7661fc),
        Color(0xffad80ff),
        Color(0xff7158f9),
      ],
    );
    final track = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    canvas.drawRRect(track, Paint()..shader = gradient.createShader(rect));
    canvas.save();
    canvas.clipRRect(track);
    final t = clock.value;
    final angle = t * 2 * math.pi;
    final star = Paint();
    // 每层在一个周期内走整数圈，位置和亮度在循环边界连续。
    for (var i = 0; i < 32; i++) {
      final phase = i * 2.4;
      final x = (i * .618034 + t * (1 + i % 2)) % 1;
      final y =
          .18 + (i * .414214 % 1) * .64 + .11 * math.sin(angle * 3 + phase);
      final glow = .5 + .5 * math.sin(angle * (5 + i % 4) + phase);
      final center = Offset(
        rect.left + rect.width * x,
        rect.top + rect.height * y,
      );
      final radius = .55 + .16 * (i % 4) + .26 * glow;
      if (i % 4 == 3) {
        star.color = Colors.white.withValues(alpha: .12 * glow);
        canvas.drawCircle(center, radius * 2.3, star);
      }
      star.color = Colors.white.withValues(alpha: .18 + .74 * glow);
      canvas.drawCircle(center, radius, star);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UltraPainter oldDelegate) => oldDelegate.clock != clock;
}

/// 服务商的模型列表里混着向量、重排、语音、画图模型，聊天用不了，选模型时先去掉。
bool isChatModel(String model) {
  final m = model.toLowerCase();
  const skip = [
    'embed',
    'bge',
    'rerank',
    'voice',
    'tts',
    'asr',
    'whisper',
    'speech',
    'audio',
    'kolors',
    'flux',
    'stable-diffusion',
    'sdxl',
    'image-',
    'video',
    'wan2',
    'cosy',
    'moderation',
    'dall-e',
    'lora/',
    '-image',
    'ocr',
    'caption',
  ];
  return !skip.any(m.contains);
}

/// 同一系列只留最新的一个：「DeepSeek-V3.2」「DeepSeek-V3.1-Terminus」「DeepSeek-V3」
/// 归成一组，留 V3.2。系列名是去掉版本号、参数量和 Instruct 之类后缀后剩下的部分。
({List<String> latest, List<String> rest}) groupModels(
  Iterable<String> models, {
  String? current,
}) {
  final chat = {
    for (final m in models)
      if (isChatModel(m)) m,
  }.toList();
  String family(String m) => shortModel(m)
      .toLowerCase()
      .replaceAll(RegExp(r'-?\b(a?\d+(\.\d+)?b)\b'), '')
      .replaceAll(
        RegExp(r'-(instruct|chat|preview|terminus|exp|latest|\d{4,})'),
        '',
      )
      .replaceAll(RegExp(r'[\d.]+'), '')
      .replaceAll(RegExp(r'-+$'), '');
  List<num> version(String m) => [
    for (final x in RegExp(r'\d+(\.\d+)?').allMatches(
      shortModel(
        m,
      ).replaceAll(RegExp(r'\b\d+(\.\d+)?b\b', caseSensitive: false), ''),
    ))
      num.parse(x.group(0)!),
  ];
  int newer(String a, String b) {
    final va = version(a), vb = version(b);
    for (var i = 0; i < math.min(va.length, vb.length); i++) {
      if (va[i] != vb[i]) return va[i].compareTo(vb[i]);
    }
    // 版本相同：名字短的是主型号（V3.2 胜过 V3.2-Exp）。
    return shortModel(b).length.compareTo(shortModel(a).length);
  }

  final best = <String, String>{};
  for (final m in chat) {
    final f = family(m);
    final old = best[f];
    if (old == null || newer(m, old) > 0) best[f] = m;
  }
  // 主列表不要太长：每个厂商只列一个最新的通用模型（VL、Coder、Omni 这类专用型号往后放），
  // 当前模型排第一，最多 6 个；其余都收进「更多模型」。
  String org(String m) => m.contains('/')
      ? m.split('/').first.toLowerCase()
      : shortModel(m).split(RegExp(r'[-_.\d]')).first.toLowerCase();
  bool special(String m) => RegExp(
    r'vl|coder|omni|math|guard|thinking',
    caseSensitive: false,
  ).hasMatch(shortModel(m));
  final pick = <String, String>{};
  for (final m in best.values) {
    final o = org(m), old = pick[o];
    if (old == null ||
        (special(old) && !special(m)) ||
        (special(old) == special(m) && newer(m, old) > 0)) {
      pick[o] = m;
    }
  }
  final latest = [
    ?current,
    for (final m in pick.values)
      if (m != current && (current == null || org(m) != org(current))) m,
  ].take(6).toList();
  return (
    latest: latest,
    rest: [
      for (final m in chat)
        if (!latest.contains(m)) m,
    ],
  );
}
