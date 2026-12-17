import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 用单元格实际排版宽度计入字体、缩放、行内样式和内边距。
class AnswerTable extends StatelessWidget {
  const AnswerTable({
    super.key,
    required this.children,
    required this.border,
    required this.horizontalPadding,
  });

  final List<TableRow> children;
  final TableBorder? border;
  final double Function(int column) horizontalPadding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
      final count = children.first.children.length;
      final em = MediaQuery.textScalerOf(context).scale(14);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: width),
          // 将最少所需宽度与可用宽度中较大者作为表宽，避免按比例扩展时
          // 一列达到下限，另一列却把整表挤出屏幕。
          child: IntrinsicWidth(
            child: Table(
              border: border,
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              defaultColumnWidth: const IntrinsicColumnWidth(),
              columnWidths: {
                if (width > 0 && count <= 4)
                  for (var i = 0; i < count; i++)
                    i: _ContentColumn(width, em, horizontalPadding(i)),
              },
              children: children,
            ),
          ),
        ),
      );
    },
  );
}

class _ContentColumn extends IntrinsicColumnWidth {
  const _ContentColumn(this.width, this.em, this.padding);
  final double width;
  final double em;
  final double padding;

  double _peak(Iterable<RenderBox> cells) =>
      super.maxIntrinsicWidth(cells, double.infinity);

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) {
    final peak = _peak(cells);
    final text = peak - padding;
    if (text <= width / 2) return peak.ceilToDouble();
    // 长列至少给约四个汉字。若最长单元格预计超过八行，优先横滑，
    // 单列至多占一个视口，避免一行长句需要来回横滑才能读完。
    final readable = padding + math.max(4 * em, text / 8);
    return math.min(peak, math.min(width, readable));
  }

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      maxIntrinsicWidth(cells, containerWidth);

  @override
  double? flex(Iterable<RenderBox> cells) {
    final text = _peak(cells) - padding;
    return text > width / 2 ? text : null;
  }
}
