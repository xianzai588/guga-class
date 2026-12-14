import 'package:flutter/material.dart';

import '../../ios.dart';
import 'agent_run.dart';
import 'glass.dart';

/// 同一轮里可多次思考、调用工具、继续回答。正文开始时收起，手动操作优先。
class RunProgress extends StatefulWidget {
  const RunProgress(this.progress, {super.key});
  final AgentRunView progress;

  @override
  State<RunProgress> createState() => _RunProgressState();
}

class _RunProgressState extends State<RunProgress> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final v = widget.progress;
    final ios = IosColors.of(context);
    final style = TextStyle(color: ios.secondary, fontSize: 13, height: 1.55);
    final details = v.activities.isNotEmpty || v.reasoning.isNotEmpty;
    final expanded =
        details &&
        (_open ?? (v.thinking || (v.body.isEmpty && v.reasoning.isEmpty)));
    final label = [
      v.stage,
      if (v.seconds >= 3) '${v.seconds} 秒',
      if (!expanded && v.tools.isNotEmpty) '${v.tools.length} 次调用',
      if (v.sources.isNotEmpty) '${v.sources.length} 个来源',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: details,
          expanded: details ? expanded : null,
          child: InkWell(
            key: const ValueKey('agent-progress'),
            borderRadius: BorderRadius.circular(10),
            onTap: details ? () => setState(() => _open = !expanded) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AiShimmerLabel(
                        label,
                        size: v.body.isEmpty ? 15 : 13,
                      ),
                    ),
                  ),
                  if (details)
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: ios.secondary,
                      size: 18,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          Container(
            margin: const EdgeInsets.only(left: 6, bottom: 10),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: ios.separator, width: 2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final activity in v.activities)
                  Text(activity, style: style),
                if (v.reasoning.isNotEmpty) ...[
                  if (v.activities.isNotEmpty) const SizedBox(height: 6),
                  Text(v.reasoning, style: style),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
