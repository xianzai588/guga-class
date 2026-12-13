import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ai_endpoint.dart';
import '../../ios.dart';

/// 各档思考强度的一行说明，配置面板和滑杆共用。
/// 列表里显示的模型名：去掉「deepseek-ai/」这类服务商前缀。
String shortModel(String model) {
  final name = model.split('/').last.trim();
  return name.isEmpty ? model : name;
}

const effortNotes = {
  'auto': '交给服务商决定',
  'off': '不思考，直接回答，最快',
  'low': '简单查询和改动',
  'medium': '速度和质量兼顾',
  'high': '复杂安排、冲突检查',
  'xhigh': '最深入，较慢，耗费更多 Token',
  'max': '最深入，较慢，耗费更多 Token',
};

/// 思考强度滑杆卡：浮在输入框（或键盘）上方，键盘不收起。
/// 顶部「⚡ 模型 档位 ›」点开配置面板；拖到最左是「关闭」，滑块变成空心圆。
/// 「自动」不在滑杆上，在配置面板里选或「重置为默认设置」。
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
  late String effort = widget.endpoint.effort ?? 'auto';

  @override
  void didUpdateWidget(EffortCard old) {
    super.didUpdateWidget(old);
    if (old.endpoint != widget.endpoint) {
      effort = widget.endpoint.effort ?? 'auto';
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.endpoint;
    final options = effortOptions(e).where((o) => o != 'auto').toList();
    final colors = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final i = options.indexOf(effort);
    final off = effort == 'off';
    void commit() => widget.onChanged(effort);
    // 设计稿 2：白卡片、圆角 28；顶部「⚡ 模型名 档位 ›」，下面一根蓝色大滑杆。
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: colors.cell,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: 36,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              key: const ValueKey('guga-ai-config'),
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onConfig,
              child: SizedBox(
                height: 30,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              shortModel(e.model),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            ' ${effortLabels[effort] ?? effort}',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              color: off ? colors.secondary : accent,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: colors.secondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (options.length < 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '这个模型不支持调节思考强度',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.secondary),
                ),
              )
            else
              LayoutBuilder(
                builder: (ctx, c) {
                  const knob = 40.0, inset = 4.0;
                  final width = c.maxWidth - knob - inset * 2;
                  final at = i < 0 ? (options.length - 1) / 2 : i.toDouble();
                  final x = inset + width * at / (options.length - 1);
                  void move(double dx) {
                    final next =
                        (((dx - inset - knob / 2) / width) *
                                (options.length - 1))
                            .round()
                            .clamp(0, options.length - 1);
                    if (options[next] != effort) {
                      HapticFeedback.selectionClick();
                      setState(() => effort = options[next]);
                    }
                  }

                  return Semantics(
                    label: '思考强度',
                    value: effortLabels[effort],
                    increasedValue: i < options.length - 1
                        ? effortLabels[options[i + 1]]
                        : null,
                    decreasedValue: i > 0 ? effortLabels[options[i - 1]] : null,
                    onIncrease: i == options.length - 1
                        ? null
                        : () {
                            setState(() => effort = options[i + 1]);
                            commit();
                          },
                    onDecrease: i <= 0
                        ? null
                        : () {
                            setState(() => effort = options[i - 1]);
                            commit();
                          },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) {
                        move(d.localPosition.dx);
                        commit();
                      },
                      onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
                      onHorizontalDragEnd: (_) => commit(),
                      child: Container(
                        height: 48,
                        decoration: BoxDecoration(
                          color: colors.fill,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Stack(
                          children: [
                            if (!off && i >= 0)
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 120),
                                left: inset,
                                top: inset,
                                bottom: inset,
                                width: x - inset + knob,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: .9),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            for (var j = 0; j < options.length; j++)
                              Positioned(
                                left:
                                    inset +
                                    knob / 2 -
                                    3 +
                                    width * j / (options.length - 1),
                                top: 21,
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: j <= i && !off
                                        ? Colors.white.withValues(alpha: .55)
                                        : colors.chevron,
                                  ),
                                ),
                              ),
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 120),
                              left: x,
                              top: inset,
                              child: Container(
                                width: knob,
                                height: knob,
                                decoration: off
                                    ? BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: accent.withValues(alpha: .9),
                                          width: 2.5,
                                        ),
                                      )
                                    : BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: .22,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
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
