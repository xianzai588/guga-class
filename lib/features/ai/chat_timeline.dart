import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 从最近几条开始布局。旧消息向上按需构建，打开长会话时无需先估算
/// 数万条可变高度消息的总高度，也不需要逐个渲染才能跳到最后一条。
class ChatTimeline extends StatefulWidget {
  const ChatTimeline({
    super.key,
    required this.controller,
    required this.padding,
    required this.count,
    required this.buildEntry,
  });
  final ScrollController controller;
  final EdgeInsets padding;
  final int count;
  final IndexedWidgetBuilder buildEntry;
  @override
  State<ChatTimeline> createState() => _ChatTimelineState();
}

class _ChatTimelineState extends State<ChatTimeline> {
  final _center = UniqueKey();
  late final int _initial = math.max(0, widget.count - 6);

  @override
  Widget build(BuildContext context) {
    final pivot = math.min(_initial, widget.count);
    final padding = widget.padding;
    if (pivot == 0) {
      return ListView.builder(
        controller: widget.controller,
        padding: padding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: widget.count,
        itemBuilder: widget.buildEntry,
      );
    }
    return CustomScrollView(
      controller: widget.controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      center: _center,
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: 0),
          sliver: SliverList.builder(
            itemCount: pivot,
            itemBuilder: (context, index) =>
                widget.buildEntry(context, pivot - 1 - index),
          ),
        ),
        SliverPadding(
          key: _center,
          padding: padding.copyWith(top: 0),
          sliver: SliverList.builder(
            itemCount: widget.count - pivot,
            itemBuilder: (context, i) => widget.buildEntry(context, pivot + i),
          ),
        ),
      ],
    );
  }
}
