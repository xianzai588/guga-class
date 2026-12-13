import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../ai_endpoint.dart';
import '../../glass_dock.dart';
import '../../ios.dart';

/// 各档思考强度的一行说明，配置面板和滑杆共用。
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
    final ultra = effort == 'xhigh' || effort == 'max';
    final i = options.indexOf(effort);
    void commit() => widget.onChanged(effort);
    return GlassSurface(
      radius: 26,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const ValueKey('guga-ai-config'),
                borderRadius: BorderRadius.circular(14),
                onTap: widget.onConfig,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        effort == 'off'
                            ? Icons.bolt_outlined
                            : Icons.bolt_rounded,
                        size: 17,
                        color: colors.secondary,
                      ),
                      Flexible(
                        child: Text(
                          ' ${e.model}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: colors.secondary,
                          ),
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
              ),
              Text(
                effortLabels[effort]!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.4,
                  color: ultra ? const Color(0xff9650ff) : scheme.onSurface,
                ),
              ),
              Text(
                effortNotes[effort]!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.secondary),
              ),
              const SizedBox(height: 12),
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
                    const knob = 34.0;
                    final width = c.maxWidth - knob;
                    final at = i < 0 ? (options.length - 1) / 2 : i.toDouble();
                    final x = width * at / (options.length - 1);
                    void move(double dx) {
                      final next =
                          (((dx - knob / 2) / width) * (options.length - 1))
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
                      decreasedValue: i > 0
                          ? effortLabels[options[i - 1]]
                          : null,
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
                        child: SizedBox(
                          height: 44,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              Container(
                                height: 34,
                                decoration: BoxDecoration(
                                  color: colors.fill,
                                  borderRadius: BorderRadius.circular(17),
                                ),
                              ),
                              if (effort != 'off' && i >= 0)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  height: 34,
                                  width: x + knob,
                                  decoration: BoxDecoration(
                                    color: ultra
                                        ? const Color(0xff9650ff)
                                        : scheme.onSurface,
                                    borderRadius: BorderRadius.circular(17),
                                  ),
                                ),
                              for (var j = 0; j < options.length; j++)
                                Positioned(
                                  left:
                                      knob / 2 -
                                      2 +
                                      width * j / (options.length - 1),
                                  child: CircleAvatar(
                                    radius: 2,
                                    backgroundColor: j <= i && effort != 'off'
                                        ? scheme.surface.withValues(alpha: .6)
                                        : colors.chevron,
                                  ),
                                ),
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 120),
                                left: x,
                                child: Container(
                                  width: knob,
                                  height: knob,
                                  decoration: effort == 'off'
                                      ? BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: scheme.onSurface,
                                            width: 2.5,
                                          ),
                                        )
                                      : BoxDecoration(
                                          color: i < 0
                                              ? colors.cell.withValues(
                                                  alpha: .7,
                                                )
                                              : colors.cell,
                                          shape: BoxShape.circle,
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black26,
                                              blurRadius: 4,
                                              offset: Offset(0, 1),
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
              if (options.length >= 2)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Text(
                        effortLabels[options.first]!,
                        style: TextStyle(fontSize: 12, color: colors.secondary),
                      ),
                      const Spacer(),
                      Text(
                        effortLabels[options.last]!,
                        style: TextStyle(fontSize: 12, color: colors.secondary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
