part of 'assistant.dart';

extension _Panels on _AssistantState {
  Future<bool> confirm(String title, String body) async =>
      await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('继续'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: aiImportPrompt(term)));
    notice('已复制含课表和考试信息的提示词');
  }

  Future<void> settings() async {
    if (!aiBuiltinEnabled) return;
    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .91,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: const AiSettingsPage(),
        ),
      ),
    );
    if (mounted) await loadSettings();
  }

  void externalImport() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => AiImportPage(store)),
  );

  /// 毛玻璃底部面板，内容是一串 iOS 分组。
  Future<T?> frosted<T>(
    List<Widget> Function(BuildContext, StateSetter) build,
  ) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: .2),
    builder: (ctx) {
      final night = Theme.of(ctx).brightness == Brightness.dark;
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: ColoredBox(
            color: night ? const Color(0xEB1E2126) : const Color(0xEBF4F4F7),
            child: SafeArea(
              top: false,
              child: StatefulBuilder(
                builder: (c, update) => SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          width: 36,
                          height: 5,
                          decoration: BoxDecoration(
                            color: IosColors.of(
                              c,
                            ).secondary.withValues(alpha: .4),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      ...build(c, update),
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

  Widget sheetTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    ),
  );

  String profileName(Map<String, dynamic> p, int i) =>
      (p['name'] as String?)?.trim().isNotEmpty == true
      ? p['name']
      : Uri.tryParse('${p['url'] ?? ''}')?.host.isNotEmpty == true
      ? Uri.parse(p['url']).host
      : '接口 ${i + 1}';

  Future<void> savePet(String value) async {
    setState(() => pet = value);
    try {
      await storage.savePrefs({'pet': value});
    } catch (_) {}
  }

  void hidePet() {
    savePet('off');
    notice(aiBuiltinEnabled ? '已隐藏小咕嘎，可在「配置」里重新打开' : '已隐藏小咕嘎，可在右上角「···」里重新打开');
  }

  Future<void> choosePet(BuildContext ctx) async {
    final v = await showIosActions(
      ctx,
      title: '陪伴形象',
      message: '坐在输入框上，跟着回复换动作。只在 AI 页显示。',
      actions: const ['小咕嘎', '不显示'],
      selected: pet == 'off' ? '不显示' : '小咕嘎',
      subtitles: const {'小咕嘎': '咕嘎图标里的猫耳女仆'},
    );
    if (v != null) await savePet(v == '不显示' ? 'off' : 'guga');
  }

  /// 「配置」：接口、模型、强度、陪伴形象，管理接口与 API Key 的入口。
  Future<void> configSheet() async {
    if (!aiBuiltinEnabled) return;
    Future<void> change(StateSetter update, void Function() fn) async {
      fn();
      await profiles.persist();
      if (mounted) await loadSettings();
      update(() {});
    }

    var manage = false;
    await frosted<void>((ctx, update) {
      final e = endpoint;
      final ios = IosColors.of(ctx);
      return [
        sheetTitle('配置'),
        if (e != null)
          IosGroup(
            footer: '强度越高，想得越久，Token 用量也越多。',
            children: [
              IosRow(
                title: '接口',
                value: profileName(profiles.active, 0),
                onTap: () async {
                  final names = [
                    for (final (i, p) in profiles.items.indexed)
                      '${i + 1}. ${profileName(p, i)}',
                  ];
                  final v = await showIosActions(
                    ctx,
                    title: '接口',
                    actions: names,
                    selected: names.first,
                  );
                  final i = v == null ? -1 : names.indexOf(v);
                  if (i > 0) {
                    await change(update, () {
                      profiles.items.insert(0, profiles.items.removeAt(i));
                    });
                  }
                },
              ),
              IosRow(
                title: '模型',
                value: e.model,
                onTap: () async {
                  final models = {
                    e.model,
                    ...List<String>.from(profiles.active['models'] ?? []),
                  }.toList();
                  final v = await showIosActions(
                    ctx,
                    title: '模型',
                    actions: models,
                    selected: e.model,
                  );
                  if (v != null && v != e.model) {
                    await change(update, () => profiles.active['model'] = v);
                  }
                },
              ),
              IosRow(
                title: '强度',
                value: effortLabels[e.effort ?? 'auto'],
                onTap: () async {
                  final options = effortOptions(e);
                  final labels = {
                    for (final o in options) effortLabels[o] ?? o: o,
                  };
                  final v = await showIosActions(
                    ctx,
                    title: '思考强度',
                    actions: labels.keys.toList(),
                    selected: effortLabels[e.effort ?? 'auto'],
                    subtitles: {
                      for (final MapEntry(:key, :value) in labels.entries)
                        key: effortNotes[value] ?? '',
                    },
                  );
                  if (v != null) {
                    await change(
                      update,
                      () => profiles.active['effort'] = labels[v],
                    );
                  }
                },
              ),
            ],
          ),
        IosGroup(
          footer: '坐在输入框上，跟着回复换动作。只在 AI 页显示。',
          children: [
            IosRow(
              leading: const SizedBox(
                width: 38,
                child: Center(child: GugaPet(mood: PetMood.sleep, size: 30)),
              ),
              title: '陪伴形象',
              value: pet == 'off' ? '不显示' : '小咕嘎',
              onTap: () async {
                await choosePet(ctx);
                update(() {});
              },
            ),
          ],
        ),
        if (e != null)
          IosGroup(
            children: [
              IosRow(
                title: '重置为默认设置',
                titleColor: Theme.of(ctx).colorScheme.primary,
                chevron: false,
                onTap: () => change(update, () {
                  profiles.active['effort'] = 'auto';
                }),
              ),
            ],
          ),
        IosGroup(
          children: [
            IosRow(
              title: '管理接口与 API Key',
              onTap: () {
                manage = true;
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: SizedBox(
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.onSurface,
                foregroundColor: Theme.of(ctx).brightness == Brightness.dark
                    ? ios.page
                    : Colors.white,
                shape: const StadiumBorder(),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                '完成',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ];
    });
    if (manage && mounted) await settings();
  }

  String kilo(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';

  Future<void> contextPanel() async {
    final action = await frosted<String>((ctx, update) {
      final ios = IosColors.of(ctx);
      final scheme = Theme.of(ctx).colorScheme;
      final ratio = (tokens / profiles.limit).clamp(0.0, 1.0);
      return [
        sheetTitle('上下文'),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: kilo(tokens),
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.6,
                      ),
                    ),
                    TextSpan(
                      text: ' / ${kilo(profiles.limit)} Token',
                      style: TextStyle(fontSize: 15, color: ios.secondary),
                    ),
                  ],
                ),
              ),
              Text(
                usage == null ? '按文字估算' : '上次请求的实际用量',
                style: TextStyle(fontSize: 12, color: ios.secondary),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: ios.fill,
                  color: ratio > .75 ? Colors.orange : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
        IosGroup(
          children: [
            IosRow(title: '历史消息', value: '${session.messages.length} 条'),
            IosRow(title: '参与对话', value: '${session.context.length} 条（含摘要）'),
            if (session.summary.isNotEmpty)
              IosRow(
                title: '当前摘要',
                value: '${kilo(estimateTokens(session.summary))} Token',
                onTap: () => showCupertinoDialog<void>(
                  context: ctx,
                  barrierDismissible: true,
                  builder: (d) => CupertinoAlertDialog(
                    title: const Text('当前摘要'),
                    content: SingleChildScrollView(
                      child: Text(session.summary),
                    ),
                    actions: [
                      CupertinoDialogAction(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('好'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (!external) ...[
          IosGroup(
            footer: '超过 75% 后，在下次发送前压缩。压缩会额外调用当前接口，可能产生费用。保留最近两轮和本地历史。',
            children: [
              IosRow(
                title: '本次打开期间自动压缩',
                trailing: IosSwitch(
                  value: autoCompact,
                  onChanged: (v) => update(() => autoCompact = v),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: SizedBox(
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.onSurface,
                  foregroundColor: Theme.of(ctx).brightness == Brightness.dark
                      ? ios.page
                      : Colors.white,
                  disabledBackgroundColor: ios.fill,
                  shape: const StadiumBorder(),
                ),
                onPressed: session.split > session.boundary
                    ? () => Navigator.pop(ctx, 'compact')
                    : null,
                child: const Text(
                  '压缩上下文',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ],
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () => Navigator.pop(ctx, 'reset'),
          child: const Text('清空上下文，保留历史'),
        ),
      ];
    });
    if (!mounted) return;
    if (action == 'reset') {
      resetContext();
      await persist();
    } else if (action == 'compact') {
      await request(compress: true);
    }
  }

  Future<void> rename([ChatSession? target]) async {
    final s = target ?? session;
    final name = await showIosInput(
      context,
      title: '重命名对话',
      value: s.title,
      placeholder: '对话名称',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => s.title = name.trim());
    await storage.save(s);
  }

  Future<void> togglePin([ChatSession? target]) async {
    final s = target ?? session;
    setState(() => s.pinned = !s.pinned);
    await storage.save(s);
  }

  Future<void> remove([ChatSession? target]) async {
    final s = target ?? session;
    try {
      await storage.save(s, delete: true);
    } catch (_) {
      return notice('删除失败');
    }
    if (mounted && s.id == session.id) switchSession(ChatSession(termId));
    notice('已删除对话');
  }

  /// 右上角 ···：对话本身的操作和外部 AI 入口。
  Future<void> more() async {
    final has = session.messages.isNotEmpty;
    final v = await showGlassMenu<String>(
      context,
      top: MediaQuery.paddingOf(context).top + 56,
      right: 14,
      entries: [
        if (has) ...[
          const GlassMenuEntry('rename', '重命名', Icons.edit_outlined),
          GlassMenuEntry(
            'pin',
            session.pinned ? '取消置顶' : '置顶',
            Icons.push_pin_outlined,
          ),
        ],
        const GlassMenuEntry('context', '上下文', Icons.donut_large_rounded),
        if (aiBuiltinEnabled)
          const GlassMenuEntry('config', '配置', Icons.tune_rounded)
        else
          const GlassMenuEntry('pet', '陪伴形象', Icons.pets_rounded),
        null,
        const GlassMenuEntry('prompt', '复制课表提示词', Icons.copy_rounded),
        const GlassMenuEntry(
          'external',
          '外部 AI 导入',
          Icons.content_paste_go_rounded,
        ),
        if (has) ...[
          null,
          const GlassMenuEntry('delete', '删除对话', Icons.delete_outline_rounded),
        ],
      ],
    );
    if (!mounted) return;
    switch (v) {
      case 'rename':
        await rename();
      case 'pin':
        await togglePin();
      case 'context':
        await contextPanel();
      case 'config':
        await configSheet();
      case 'pet':
        await choosePet(context);
      case 'prompt':
        await copyPrompt();
      case 'external':
        externalImport();
      case 'delete':
        await remove();
    }
  }

  /// ☰ 侧栏：搜索、新对话、本课表的对话（置顶在前），底部是接口和外部 AI 入口。
  Future<void> sidebar() async {
    List<ChatSession> items;
    try {
      items = [
        for (final s in await storage.list(termId))
          s.id == session.id ? session : s,
      ];
    } catch (_) {
      items = [];
    }
    if (!mounted || busy) return;
    var query = '';
    VoidCallback? after;
    final next = await showGeneralDialog<ChatSession>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: Colors.black.withValues(alpha: .18),
      transitionDuration: const Duration(milliseconds: 280),
      transitionBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(-1, 0), end: Offset.zero).animate(
          CurvedAnimation(
            parent: a,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        ),
        child: child,
      ),
      pageBuilder: (ctx, _, _) {
        final ios = IosColors.of(ctx);
        final width = math.min(340.0, MediaQuery.sizeOf(ctx).width * .84);
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: Material(
              color: paper,
              elevation: 16,
              child: SafeArea(
                child: StatefulBuilder(
                  builder: (ctx, update) {
                    final q = query.trim().toLowerCase();
                    final rows =
                        items
                            .where(
                              (s) =>
                                  q.isEmpty ||
                                  s.title.toLowerCase().contains(q) ||
                                  s.messages.any(
                                    (m) => '${m['content']}'
                                        .toLowerCase()
                                        .contains(q),
                                  ),
                            )
                            .toList()
                          ..sort(
                            (a, b) => a.pinned == b.pinned
                                ? b.updated.compareTo(a.updated)
                                : a.pinned
                                ? -1
                                : 1,
                          );
                    Widget link(IconData icon, String label, VoidCallback go) =>
                        InkWell(
                          onTap: () {
                            after = go;
                            Navigator.pop(ctx);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Icon(icon, size: 21, color: ios.secondary),
                                const SizedBox(width: 12),
                                Text(
                                  label,
                                  style: const TextStyle(fontSize: 15),
                                ),
                              ],
                            ),
                          ),
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                          child: CupertinoSearchTextField(
                            placeholder: '搜索对话',
                            onChanged: (v) => update(() => query = v),
                          ),
                        ),
                        link(
                          Icons.edit_square,
                          '新对话',
                          () => switchSession(ChatSession(termId)),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                          child: Text(
                            term.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: ios.secondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: rows.isEmpty
                              ? Center(
                                  child: Text(
                                    q.isEmpty ? '还没有对话' : '没有找到',
                                    style: TextStyle(color: ios.secondary),
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  itemCount: rows.length,
                                  itemBuilder: (_, i) {
                                    final s = rows[i];
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => Navigator.pop(ctx, s),
                                      onLongPress: () async {
                                        final a = await showIosActions(
                                          ctx,
                                          title: s.title,
                                          actions: [
                                            s.pinned ? '取消置顶' : '置顶',
                                            '重命名',
                                            '删除',
                                          ],
                                          destructive: const {'删除'},
                                        );
                                        if (a == null || !mounted) return;
                                        if (a == '删除') {
                                          await remove(s);
                                          items.remove(s);
                                        } else if (a == '重命名') {
                                          await rename(s);
                                        } else {
                                          await togglePin(s);
                                        }
                                        if (ctx.mounted) update(() {});
                                      },
                                      child: Ink(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: s.id == session.id
                                              ? ios.fill
                                              : null,
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    s.title.isEmpty
                                                        ? '未命名对话'
                                                        : s.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${calendarDate(DateTime.fromMillisecondsSinceEpoch(s.updated))} · ${s.messages.length} 条',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: ios.secondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (s.pinned)
                                              Icon(
                                                Icons.push_pin_rounded,
                                                size: 15,
                                                color: ios.secondary,
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        Divider(height: 1, color: ios.separator),
                        if (aiBuiltinEnabled)
                          link(Icons.tune_rounded, 'AI 接口与模型', settings),
                        link(
                          Icons.content_paste_go_rounded,
                          '外部 AI 导入',
                          externalImport,
                        ),
                        link(Icons.copy_rounded, '复制课表提示词', copyPrompt),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (next != null && next.id != session.id) switchSession(next);
    after?.call();
  }
}
