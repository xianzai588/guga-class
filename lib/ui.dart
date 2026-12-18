/// 咕嘎界面组件统一入口。分组页用法见 getting_started.dart 和
/// features/ai/generative_ui/lang/preview_page.dart。
library;

import 'package:flutter/material.dart';

import 'ios.dart';

export 'ios.dart';
export 'glass_dock.dart'
    show
        GlassSurface,
        GlassMenuEntry,
        showGlassMenu,
        showDockToast,
        GugaDock,
        DockAction,
        DockSwipe;

/// 设置类二级页。由调用方提供 ListView 或其他滚动容器，避免嵌套滚动。
class IosGroupedPage extends StatelessWidget {
  const IosGroupedPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.showBack = true,
    this.onBack,
    this.busy = false,
    this.maxWidth,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final bool showBack, busy;
  final VoidCallback? onBack;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: IosColors.of(context).page,
    appBar: IosSettingsBar(
      title,
      actions: actions,
      showBack: showBack,
      onBack: onBack,
      busy: busy,
    ),
    body: SafeArea(
      child: maxWidth == null
          ? body
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth!),
                child: body,
              ),
            ),
    ),
  );
}

/// 无点击操作的多行说明。可点击的设置项使用 [IosRow]。
class IosInfoRow extends StatelessWidget {
  const IosInfoRow(this.icon, this.tint, this.title, this.detail, {super.key});
  final IconData icon;
  final Color tint;
  final String title, detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IosTile(icon, tint),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: IosColors.of(context).secondary,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 可折叠的分组行。长列表中提供页面内唯一的稳定 key，滚出视口后可恢复状态。
class IosDisclosure extends StatefulWidget {
  const IosDisclosure({
    super.key,
    required this.title,
    required this.child,
    this.expandedTitle,
    this.icon,
    this.tint,
  });

  final String title;
  final String? expandedTitle;
  final IconData? icon;
  final Color? tint;
  final Widget child;

  @override
  State<IosDisclosure> createState() => _IosDisclosureState();
}

class _IosDisclosureState extends State<IosDisclosure> {
  // 与正文中 SelectableText 等控件的滚动偏移分开存储。
  Object get storageId => (IosDisclosure, widget.key);
  late bool expanded =
      widget.key != null &&
      PageStorage.maybeOf(context)?.readState(context, identifier: storageId) ==
          true;

  void toggle() {
    setState(() => expanded = !expanded);
    if (widget.key != null) {
      PageStorage.maybeOf(
        context,
      )?.writeState(context, expanded, identifier: storageId);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        expanded: expanded,
        child: IosRow(
          icon: widget.icon,
          tint: widget.tint,
          title: expanded ? widget.expandedTitle ?? widget.title : widget.title,
          trailing: AnimatedRotation(
            turns: expanded ? .25 : 0,
            duration: const Duration(milliseconds: 180),
            child: const IosChevron(),
          ),
          onTap: toggle,
        ),
      ),
      if (expanded)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: widget.child,
        ),
    ],
  );
}
