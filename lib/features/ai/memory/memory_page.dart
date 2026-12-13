import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../glass_dock.dart';
import '../../../ios.dart';
import '../glass.dart';
import 'memory_filter.dart';
import 'memory_model.dart';
import 'memory_store.dart';

const memoryPrivacyNote =
    '默认关闭。开启后会在回答时由本机筛选保存稳定偏好与作息，不额外请求接口；密码、密钥、学号、身份证、手机号与具体住址自动丢弃，课表与考试不写入记忆，数据加密存于本机且不进课表备份。';

typedef _PendingDelete = ({
  MemoryItem item,
  Future<void> Function() commit,
});

/// 记忆管理页（入口在侧栏「记忆」，仅完整版编入）。
/// 按类别分组展示，支持搜索、新增、编辑、置顶，左滑删除并提供 5 秒撤销。
class MemoryPage extends StatefulWidget {
  const MemoryPage({
    super.key,
    required this.store,
    required this.autoMemory,
    required this.onAutoMemoryChanged,
  });

  final MemoryStore store;
  final bool autoMemory;
  final ValueChanged<bool> onAutoMemoryChanged;

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _swipe = IosSwipeGroup();
  late final AnimationController _countdown =
      AnimationController(vsync: this, duration: const Duration(seconds: 5))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _commitDelete();
        });

  List<MemoryItem> _items = const [];
  bool _loading = true;
  late bool _autoMemory = widget.autoMemory;
  String _query = '';
  _PendingDelete? _pending;
  String _undoLabel = '';
  String? _restoredId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pending?.commit();
    _countdown.dispose();
    _swipe.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _commitDelete();
  }

  Future<void> _reload() async {
    final loaded = await widget.store.load();
    if (!mounted) return;
    setState(() {
      _items = loaded;
      _loading = false;
    });
  }

  void _scheduleDelete(MemoryItem item) {
    _commitDelete();
    setState(() {
      _pending = (
        item: item,
        commit: () => widget.store.remove(item.id),
      );
      _undoLabel = item.text;
      _restoredId = null;
    });
    _countdown.forward(from: 0);
  }

  void _commitDelete() {
    final p = _pending;
    if (p == null) return;
    _countdown.stop();
    if (mounted) {
      setState(() {
        _items = [
          for (final item in _items)
            if (item.id != p.item.id) item,
        ];
        _pending = null;
      });
    }
    p.commit();
  }

  void _undoDelete() {
    final p = _pending;
    if (p == null) return;
    _countdown.stop();
    setState(() {
      _restoredId = p.item.id;
      _pending = null;
    });
  }

  Future<void> _editSheet([MemoryItem? existing]) async {
    _commitDelete();
    final ctrl = TextEditingController(text: existing?.text ?? '');
    var category = existing?.category ?? MemoryCategory.preference;
    var pinned = existing?.pinned ?? false;
    String? error;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final ios = IosColors.of(ctx);
        final ink = Theme.of(ctx).colorScheme.onSurface;
        final night = Theme.of(ctx).brightness == Brightness.dark;
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: StatefulBuilder(
            builder: (c, update) => ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: ColoredBox(
                color: night
                    ? const Color(0xF51E2126)
                    : const Color(0xF5F4F4F7),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 5,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: ios.secondary.withValues(alpha: .4),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        Text(
                          existing == null ? '新建记忆' : '编辑记忆',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: ios.cell,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: TextField(
                            controller: ctrl,
                            autofocus: existing == null,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 200,
                            style: TextStyle(fontSize: 15.5, color: ink),
                            decoration: InputDecoration(
                              isCollapsed: true,
                              border: InputBorder.none,
                              counterText: '',
                              hintText: '例如：不喜欢早上 8 点前复习，回答尽量简短',
                              hintStyle: TextStyle(color: ios.secondary),
                            ),
                          ),
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8, left: 4),
                            child: Text(
                              error!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Theme.of(c).colorScheme.error,
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final cat in MemoryCategory.values)
                              ChoiceChip(
                                label: Text(cat.title),
                                selected: category == cat,
                                onSelected: (_) =>
                                    update(() => category = cat),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: ios.cell,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: IosRow(
                            title: '置顶记忆',
                            subtitle: '对话时优先召回',
                            trailing: IosSwitch(
                              value: pinned,
                              onChanged: (v) => update(() => pinned = v),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: ink,
                              foregroundColor: night ? ios.page : Colors.white,
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () async {
                              final text = ctrl.text.trim();
                              if (text.isEmpty) {
                                update(() => error = '请输入记忆内容');
                                return;
                              }
                              if (containsForbiddenMemory(text)) {
                                update(
                                  () => error =
                                      '不能保存密码、密钥、学号、身份证、手机号或具体住址',
                                );
                                return;
                              }
                              if (existing == null) {
                                final res = await widget.store.upsert(
                                  MemoryDraft(
                                    category: category,
                                    text: text,
                                    source: MemorySource.manual,
                                  ),
                                );
                                if (pinned && res.saved != null) {
                                  await widget.store.update(
                                    res.saved!.copyWith(pinned: true),
                                  );
                                }
                              } else {
                                await widget.store.update(
                                  existing.copyWith(
                                    category: category,
                                    text: text,
                                    pinned: pinned,
                                    expires: category == MemoryCategory.task
                                        ? existing.expires ??
                                              DateTime.now()
                                                  .add(const Duration(days: 7))
                                                  .millisecondsSinceEpoch
                                        : null,
                                  ),
                                );
                              }
                              if (ctx.mounted) Navigator.pop(ctx, true);
                            },
                            child: const Text(
                              '保存',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    ctrl.dispose();
    if (saved == true && mounted) {
      await _reload();
      if (mounted) showDockToast(context, existing == null ? '已添加记忆' : '已更新记忆');
    }
  }

  String _subtitle(MemoryItem item) {
    final parts = <String>[item.source.label];
    if (item.pinned) parts.add('置顶');
    if (item.expires != null) {
      final days = DateTime.fromMillisecondsSinceEpoch(
        item.expires!,
      ).difference(DateTime.now()).inDays;
      parts.add(days <= 0 ? '即将过期' : '$days 天后过期');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final q = _query.trim().toLowerCase();

    final visible = [
      for (final item in _items)
        if (_pending?.item.id != item.id &&
            (q.isEmpty ||
                item.text.toLowerCase().contains(q) ||
                item.category.title.contains(q)))
          item,
    ];

    final grouped = <MemoryCategory, List<MemoryItem>>{};
    for (final cat in MemoryCategory.values) {
      final list = visible.where((m) => m.category == cat).toList()
        ..sort((a, b) {
          if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
          return b.updated.compareTo(a.updated);
        });
      if (list.isNotEmpty) grouped[cat] = list;
    }

    return Scaffold(
      backgroundColor: ios.page,
      body: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _swipe.close,
            child: ListView(
              padding: EdgeInsets.only(top: top + 62, bottom: bottom + 88),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: CupertinoSearchTextField(
                    placeholder: '搜索记忆',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 19,
                      color: ios.secondary,
                    ),
                    suffixIcon: const Icon(Icons.cancel_rounded, size: 18),
                    style: TextStyle(fontSize: 15, color: ink),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                IosGroup(
                  footer: memoryPrivacyNote,
                  children: [
                    IosRow(
                      title: '自动记忆',
                      trailing: IosSwitch(
                        key: const ValueKey('memory-auto-switch'),
                        value: _autoMemory,
                        onChanged: (v) {
                          setState(() => _autoMemory = v);
                          widget.onAutoMemoryChanged(v);
                        },
                      ),
                    ),
                  ],
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: Center(child: CupertinoActivityIndicator()),
                  )
                else if (grouped.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 42,
                    ),
                    child: Column(
                      children: [
                        Text(
                          q.isEmpty ? '还没有长期记忆' : '没有找到匹配的记忆',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                            color: ios.secondary,
                          ),
                        ),
                        if (q.isEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            '对话里说「记住…」「以后…」会自动记下，也可以点右上角手动添加',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: ios.secondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  for (final MapEntry(key: cat, value: list)
                      in grouped.entries)
                    IosGroup(
                      header: '${cat.title}（${list.length}）',
                      children: [
                        for (final item in list)
                          IosSwipeRow(
                            key: ValueKey('memory-row-${item.id}'),
                            group: _swipe,
                            appear: _restoredId == item.id,
                            onDelete: () => _scheduleDelete(item),
                            child: IosRow(
                              title: item.text,
                              subtitle: _subtitle(item),
                              onTap: () => _editSheet(item),
                            ),
                          ),
                      ],
                    ),
              ],
            ),
          ),
          // 顶部渐隐
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + 60,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [ios.page, ios.page.withValues(alpha: 0)],
                    stops: const [.6, 1],
                  ),
                ),
              ),
            ),
          ),
          // 悬浮顶栏
          Positioned(
            top: top + 6,
            left: 14,
            right: 14,
            child: Row(
              children: [
                AiPressable(
                  tooltip: '返回',
                  onTap: () => Navigator.maybePop(context),
                  child: const SizedBox.square(
                    dimension: 44,
                    child: AiGlass(
                      radius: 22,
                      child: Center(
                        child: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 19,
                        ),
                      ),
                    ),
                  ),
                ),
                const Expanded(
                  child: Text(
                    '记忆',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                AiPressable(
                  tooltip: '新建记忆',
                  onTap: () => _editSheet(),
                  child: SizedBox.square(
                    dimension: 44,
                    child: AiGlass(
                      radius: 22,
                      child: Center(child: AiIcon(AiIcons.plus, color: ink)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 底部 5 秒撤销条（与「课表与存档」保持一致）
          Positioned(
            left: 16,
            right: 16,
            bottom: bottom + 16,
            child: IgnorePointer(
              ignoring: _pending == null,
              child: AnimatedSlide(
                offset: _pending == null ? const Offset(0, 1.4) : Offset.zero,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _pending == null ? 0 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: _MemoryUndoBar(
                    label: _undoLabel,
                    countdown: _countdown,
                    onUndo: _undoDelete,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryUndoBar extends StatelessWidget {
  const _MemoryUndoBar({
    required this.label,
    required this.countdown,
    required this.onUndo,
  });

  final String label;
  final AnimationController countdown;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: ColoredBox(
      color: const Color(0xEB22242A),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '已删除「$label」',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14.5),
                  ),
                ),
                TextButton(
                  onPressed: onUndo,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF6EA8FF),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('撤销'),
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 5,
            height: 2,
            child: AnimatedBuilder(
              animation: countdown,
              builder: (context, _) => ClipRRect(
                borderRadius: BorderRadius.circular(1),
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0x2EFFFFFF)),
                    ),
                    FractionallySizedBox(
                      widthFactor: 1 - countdown.value,
                      heightFactor: 1,
                      child: const ColoredBox(color: Color(0x8CFFFFFF)),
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
