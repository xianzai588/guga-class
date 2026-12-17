import 'package:flutter/material.dart';

import '../../glass/glass_bar.dart';
import '../../glass/scene.dart';
import '../../glass_dock.dart';
import '../../ios.dart';
import '../workspaces/workspace.dart';
import 'school_import.dart';

/// 课表页右上角圆钮推进来的「导入」页：内容和原来的导入标签一样，
/// 底部没有标签栏，左边小圆返回，右边圆钮点开拉长成搜索框（和原来底栏的搜索同一套动作）。
/// 导入写入后带 true 返回。
class ImportPage extends StatefulWidget {
  const ImportPage(this.store, {super.key, this.onImportFile});
  final WorkspaceStore store;

  /// 「从文件导入」：先关掉本页，再交给课表页打开「课表与存档」。
  final VoidCallback? onImportFile;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage>
    with SingleTickerProviderStateMixin {
  final query = TextEditingController();
  final focus = FocusNode();
  late final stretch = AnimationController.unbounded(vsync: this);
  bool searching = false;

  @override
  void initState() {
    super.initState();
    focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    stretch.dispose();
    query.dispose();
    focus.dispose();
    super.dispose();
  }

  void toggle(bool open) {
    if (!open) {
      query.clear();
      focus.unfocus();
    }
    setState(() => searching = open);
    if (MediaQuery.disableAnimationsOf(context)) {
      stretch.value = open ? 1 : 0;
    } else {
      stretch.animateWith(
        IosSpring.smooth.simulation(
          stretch.value,
          open ? 1 : 0,
          stretch.velocity,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final pad = MediaQuery.paddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // 搜索框聚焦时托在键盘上方，否则贴着底部安全区。
    final lift = (focus.hasFocus && keyboard > pad ? keyboard : pad) + 12;
    final inset = lift + GugaDock.height;
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) toggle(false);
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: ios.page,
        body: LiquidGlassScene(
          background: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: ios.page,
                child: SafeArea(
                  bottom: false,
                  child: SchoolDirectory(
                    widget.store,
                    query: query,
                    bottomInset: keyboard > inset ? keyboard : inset,
                    onImported: () => Navigator.pop(context, true),
                    onImportFile: widget.onImportFile == null
                        ? null
                        : () {
                            Navigator.pop(context);
                            widget.onImportFile!();
                          },
                  ),
                ),
              ),
              // 搜索框弹着键盘时，点上方只收起键盘，不点到后面的学校。
              if (focus.hasFocus)
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => focus.unfocus(),
                ),
            ],
          ),
          overlay: Positioned(
            left: 16,
            right: 16,
            bottom: lift,
            height: GugaDock.height,
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth - GugaDock.height - 8;
                return AnimatedBuilder(
                  animation: stretch,
                  builder: (context, _) {
                    final s = stretch.value;
                    final content = ((s - .35) / .4).clamp(0.0, 1.0);
                    return Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: GugaDock.height,
                          child: GlassBar(
                            alwaysAccent: true,
                            onTap: (_) => searching
                                ? toggle(false)
                                : Navigator.maybePop(context),
                            items: [
                              GlassItem(
                                Icons.arrow_back_ios_new_rounded,
                                '',
                                key: const ValueKey('guga-import-back'),
                                semanticLabel: searching ? '退出搜索' : '返回',
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          width:
                              (GugaDock.height + (wide - GugaDock.height) * s)
                                  .clamp(GugaDock.height - 6, wide + 10),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              GlassBar(
                                alwaysAccent: true,
                                iconSize: 28,
                                contentOpacity:
                                    ((1 - s * 2.5).clamp(0.0, 1.0) * 20)
                                        .round() /
                                    20,
                                onTap: (_) => searching
                                    ? focus.requestFocus()
                                    : toggle(true),
                                items: const [
                                  GlassItem(
                                    Icons.search_rounded,
                                    '',
                                    key: ValueKey('guga-dock-action'),
                                    semanticLabel: '搜索学校或教务系统',
                                  ),
                                ],
                              ),
                              if (content > 0)
                                Opacity(
                                  opacity: content,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      GugaDock.height / 2,
                                    ),
                                    child: OverflowBox(
                                      alignment: Alignment.centerLeft,
                                      minWidth: wide,
                                      maxWidth: wide,
                                      child: IgnorePointer(
                                        ignoring: !searching,
                                        child: SchoolSearchField(query, focus),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 拉长后的圆钮里的搜索框：点进去才聚焦，有字时右侧给清除。底栏的导入标签也用它。
class SchoolSearchField extends StatelessWidget {
  const SchoolSearchField(this.controller, this.focus, {super.key});
  final TextEditingController controller;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: .45);
    return Row(
      children: [
        const SizedBox(width: 18),
        Icon(Icons.search_rounded, size: 22, color: muted),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            key: const ValueKey('guga-dock-search'),
            controller: controller,
            focusNode: focus,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 17, color: scheme.onSurface),
            decoration: InputDecoration.collapsed(
              hintText: '搜索学校或教务系统',
              hintStyle: TextStyle(fontSize: 17, color: muted),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: controller,
          builder: (_, _) => controller.text.isEmpty
              ? const SizedBox(width: 18)
              : IconButton(
                  tooltip: '清除',
                  onPressed: controller.clear,
                  icon: Icon(Icons.cancel_rounded, size: 20, color: muted),
                ),
        ),
      ],
    );
  }
}
