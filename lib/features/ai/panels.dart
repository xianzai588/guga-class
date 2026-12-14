part of 'assistant.dart';

extension _Panels on _AssistantState {
  Future<ProviderConsentDecision> askMemoryProviderConsent(String host) async =>
      await showCupertinoDialog<ProviderConsentDecision>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('允许向此服务商发送长期记忆？'),
          content: Text(
            '即将把相关长期记忆（个人偏好、作息习惯、学习目标与情景记忆）发送给 $host。\n'
            '本次允许仅限本轮及工具调用。周期整理需始终允许。可在记忆管理中重置授权。',
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () =>
                  Navigator.pop(ctx, ProviderConsentDecision.allowOnce),
              child: const Text('本次允许'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () =>
                  Navigator.pop(ctx, ProviderConsentDecision.allowAlways),
              child: const Text('始终允许此服务商'),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(ctx, ProviderConsentDecision.deny),
              child: const Text('不允许，继续无记忆对话'),
            ),
          ],
        ),
      ) ??
      ProviderConsentDecision.deny;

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

  /// AI 接口是二级页（设计稿 11），从右边推进来，左上是返回键。
  Future<void> settings() async {
    _periodicReviewer?.cancel();
    if (!aiBuiltinEnabled) return;
    await Navigator.push(
      context,
      CupertinoPageRoute<void>(builder: (_) => const AiSettingsPage()),
    );
    if (mounted) await loadSettings();
  }

  void externalImport() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => AiImportPage(store)),
  );

  /// 毛玻璃底部面板，内容是一串 iOS 分组。
  /// 质感 v2 的弹层：曲线 (.32,.72,0,1) 500ms 上滑，背后整页压暗 18% 并缩到 0.97。
  Future<T?> aiSheet<T>(WidgetBuilder builder, {bool scroll = false}) async {
    final still = MediaQuery.disableAnimationsOf(context);
    Animation<double>? bound;
    void follow() => sink.value = bound!.value;
    try {
      return await showModalBottomSheet<T>(
        context: context,
        isScrollControlled: scroll,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: .18),
        sheetAnimationStyle: AnimationStyle(
          duration: Duration(milliseconds: still ? 0 : 500),
          reverseDuration: Duration(milliseconds: still ? 0 : 320),
          curve: const Cubic(.32, .72, 0, 1),
          reverseCurve: Curves.easeInCubic,
        ),
        builder: (ctx) {
          final a = ModalRoute.of(ctx)?.animation;
          if (a != null && bound == null && !still) {
            bound = a..addListener(follow);
          }
          return builder(ctx);
        },
      );
    } finally {
      bound?.removeListener(follow);
      sink.value = 0;
    }
  }

  Future<T?> frosted<T>(
    List<Widget> Function(BuildContext, StateSetter) build,
  ) => aiSheet<T>(scroll: true, (ctx) {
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
  });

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

  Future<void> savePrefs() async {
    try {
      await storage.savePrefs({
        'pet': pet,
        if (aiBuiltinEnabled && disabledSkills.isNotEmpty)
          'disabled_skills': [for (final s in disabledSkills) s.name],
        if (aiBuiltinEnabled && !memoryEnabled) 'memory_enabled': false,
        if (aiBuiltinEnabled && autoMemory) 'auto_memory': true,
        if (aiBuiltinEnabled && periodicReviewTurns > 0)
          'periodic_review_turns': periodicReviewTurns,
        if (aiBuiltinEnabled && capabilityPolicy.disabled.isNotEmpty)
          'disabled_capabilities': capabilityPolicy.serializeDisabled(),
        if (aiBuiltinEnabled) 'provider_consents': providerConsents.toJson(),
      });
    } catch (_) {}
  }

  Future<void> savePet(String value) async {
    setState(() => pet = value);
    await savePrefs();
  }

  Future<void> saveDisabledSkills(Set<AiSkill> value) async {
    setState(() => disabledSkills = value);
    await savePrefs();
  }

  Future<void> saveMemoryEnabled(bool value) async {
    _invalidateMemory();
    setState(() => memoryEnabled = value);
    await savePrefs();
  }

  Future<void> saveAutoMemory(bool value) async {
    _invalidateMemory();
    setState(() => autoMemory = value);
    await savePrefs();
  }

  Future<void> savePeriodicReviewTurns(int value) async {
    _invalidateMemory();
    setState(() => periodicReviewTurns = value);
    await savePrefs();
  }

  Future<void> saveCapabilityPolicy(AiCapabilityPolicy next) async {
    _invalidateMemory();
    setState(() => capabilityPolicy = next);
    await savePrefs();
  }

  Future<void> skillManager() async {
    if (!aiBuiltinEnabled) return;
    final here = ModalRoute.of(context);
    await Navigator.push(
      context,
      CupertinoPageRoute<void>(
        builder: (_) => SkillManagerPage(
          disabled: disabledSkills,
          onChanged: saveDisabledSkills,
          // 试用技能：回到对话，把示例问题填进输入框，等用户自己发送。
          onTry: (text) {
            Navigator.popUntil(context, (r) => r == here || r.isFirst);
            input.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            );
            beginTyping();
          },
        ),
      ),
    );
  }

  Future<void> memoryManager() async {
    _periodicReviewer?.cancel();
    if (!aiBuiltinEnabled) return;
    final workspaceNames = {for (final t in store.book.tables) t.id: t.name};
    await Navigator.push(
      context,
      CupertinoPageRoute<void>(
        builder: (_) => MemoryPage(
          store: memory!,
          memoryEnabled: memoryEnabled,
          onMemoryEnabledChanged: saveMemoryEnabled,
          autoMemory: autoMemory,
          onAutoMemoryChanged: saveAutoMemory,
          periodicReviewTurns: periodicReviewTurns,
          onPeriodicReviewChanged: savePeriodicReviewTurns,
          activeWorkspaceId: termId,
          workspaceNames: workspaceNames,
          consents: providerConsents,
          onConsentsChanged: () {
            _invalidateMemory();
            savePrefs();
          },
        ),
      ),
    );
    await _refreshMemoryCache();
  }

  Future<void> studyPlansManager() async {
    if (!aiBuiltinEnabled) return;
    await Navigator.push(
      context,
      CupertinoPageRoute<void>(
        builder: (_) => StudyPlansPage(
          store: studyPlans!,
          term: term,
          onAskReplan: (plan) {
            input.text = '请结合我的课表冲突，重新安排复习计划「${plan.title}」。';
            beginTyping();
          },
        ),
      ),
    );
  }

  Future<void> editSavedMemory(SavedMemoryNotice item) async {
    if (!aiBuiltinEnabled || item.undone) return;
    final edited = await showIosInput(
      context,
      title: '编辑记忆',
      value: item.item.text,
      placeholder: '记忆内容',
    );
    if (edited == null || edited.trim().isEmpty || !mounted) return;
    try {
      final next = item.item.copyWith(text: edited.trim());
      await memory!.update(next);
      if (!mounted) return;
      setState(() => item.item = next);
      notice('已更新记忆');
    } on FormatException catch (e) {
      notice(e.message);
    }
  }

  Future<void> undoSavedMemory(SavedMemoryNotice item) async {
    if (!aiBuiltinEnabled || item.undone) return;
    final ok = await memory!.undoChange(
      itemId: item.item.id,
      expectedRevision: item.item.revision,
      previous: item.previous,
    );
    if (!mounted) return;
    if (!ok) {
      notice('该记忆已被后续修改，无法撤销旧变更');
      return;
    }
    setState(() => item.undone = true);
    await _refreshMemoryCache();
    notice('已撤销记忆');
  }

  void toggleIncognito() {
    if (!aiBuiltinEnabled || busy) return;
    final next = !incognito;
    switchSession(ChatSession(termId), temporary: next);
    notice(next ? '已进入临时对话：不读记忆、不写记忆、不保存记录' : '已退出临时对话');
  }

  GugaCardActions _cardActions() => GugaCardActions(
    onPlanFreeSlot: (slot) {
      input.text = '请把 ${slot.date} ${slot.start}–${slot.end} 这段空闲时间加入我的复习计划。';
      beginTyping();
    },
    onOpenExam: (exam) async {
      if (widget.onOpenExam != null) {
        widget.onOpenExam!(exam);
        return;
      }
      final names = <String>{
        for (final b in term.blocks)
          if (b.name.trim().isNotEmpty) b.name.trim(),
      }.toList()..sort();
      await showExamSheet(
        context,
        exam: exam,
        courseNames: names,
        onSave: (saved) async {
          await store.change((b) => b.active.saveExam(saved));
        },
        onDelete: (id) async {
          await store.change((b) => b.active.removeExam(id));
        },
      );
    },
    onOpenSchedule: (date) {
      final parsed = DateTime.tryParse(date);
      if (widget.onOpenSchedule != null) {
        widget.onOpenSchedule!(parsed);
      } else {
        Navigator.maybePop(context);
      }
    },
    onSaveStudyPlan: (spec) async {
      final summary = [
        spec.title,
        for (final item in spec.items)
          '- ${[if (item.date != null) item.date!, if (item.start != null && item.end != null) '${item.start}–${item.end}', item.subject, if (item.task.isNotEmpty && item.task != item.subject) item.task].join(' ')}',
      ].join('\n');
      await Clipboard.setData(ClipboardData(text: summary));
      if (aiBuiltinEnabled) {
        final today = DateTime.now().toIso8601String().substring(0, 10);
        final dates = [
          for (final item in spec.items)
            if (item.date != null && item.date!.isNotEmpty) item.date!,
        ]..sort();
        final plan = StudyPlan.create(
          workspaceId: termId,
          title: spec.title,
          startDate: dates.isNotEmpty ? dates.first : today,
          endDate: dates.isNotEmpty ? dates.last : today,
          tasks: [
            for (final item in spec.items)
              StudyTask.create(
                subject: item.subject,
                title: item.task,
                date: item.date,
                start: item.start,
                end: item.end,
                plannedMinutes: item.minutes,
              ),
          ],
        );
        await studyPlans!.savePlan(plan);
      }
      notice('已保存到复习计划并复制到剪贴板');
    },
    onReplanStudyPlan: (spec) {
      input.text = '请重新安排「${spec.title}」，避开现有课程冲突并调整时间段。';
      beginTyping();
    },
  );

  GugaActionCallbacks _uiActionCallbacks() => GugaActionCallbacks(
    onStatus: notice,
    onSendPrompt: (promptText) async {
      if (busy ||
          _preparing ||
          external ||
          input.text.isNotEmpty ||
          files.isNotEmpty) {
        return false;
      }
      input.text = promptText;
      return request(fromCard: true);
    },
    onOpenSchedule: (date) async {
      final parsed = date == null ? null : DateTime.tryParse(date);
      if (widget.onOpenSchedule == null || (date != null && parsed == null)) {
        return false;
      }
      widget.onOpenSchedule!(parsed);
      return true;
    },
    onOpenExam: (examId) async {
      final target = term.exams
          .where((e) => examId == null || e.id == examId)
          .firstOrNull;
      if (target == null || widget.onOpenExam == null) return false;
      widget.onOpenExam!(target);
      return true;
    },
    onPreviewPlan: (draft) async {
      await showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(draft.title),
          content: Text(draft.preview),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    },
    onSavePlan: (draft) async {
      if (studyPlans == null || incognito || term.id != termId) return false;
      final epoch = _memoryEpoch;
      final ok = await confirm('保存复习计划', '${draft.title}\n${draft.preview}');
      if (!ok || !mounted || epoch != _memoryEpoch || term.id != termId) {
        return false;
      }
      final today = DateTime.now();
      final startDate = today.toIso8601String().substring(0, 10);
      final endDate = DateTime(
        today.year,
        today.month,
        today.day + draft.days - 1,
      ).toIso8601String().substring(0, 10);
      final tasks = [
        for (final task in draft.tasks)
          StudyTask.create(
            subject: task.subject,
            title: task.title,
            plannedMinutes: task.minutes,
          ),
      ];
      await studyPlans!.savePlan(
        StudyPlan.create(
          workspaceId: termId,
          title: draft.title,
          startDate: startDate,
          endDate: endDate,
          tasks: tasks,
        ),
      );
      if (mounted) notice('已保存到复习计划，可在侧栏「复习计划」查看');
      return true;
    },
  );

  void hidePet() {
    dismissPetSpeech();
    savePet('off');
    notice(aiBuiltinEnabled ? '已隐藏小咕嘎，可在「配置」里重新打开' : '已隐藏小咕嘎，可在右上角「···」里重新打开');
  }

  Future<void> petMenu() async {
    final moved = (petPos - .84).abs() > .08;
    final v = await showIosActions(
      context,
      title: '小咕嘎',
      message: '点我说话、连点摸头、左右拖动在对话框上散步。',
      actions: ['摸摸头', if (!external) '看看明天的课', if (moved) '回到右侧', '隐藏小咕嘎'],
      destructive: const {'隐藏小咕嘎'},
    );
    if (!mounted || v == null) return;
    switch (v) {
      case '摸摸头':
        petController.pet();
        onPetInteract(PetInteraction.combo);
      case '看看明天的课':
        askFromPet('明天有哪些课？几点开始，在哪个教室？');
      case '回到右侧':
        setState(() => petPos = .84);
        petController.hop();
      case '隐藏小咕嘎':
        hidePet();
    }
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
                value: shortModel(e.model),
                onTap: () async {
                  await chooseModel();
                  update(() {});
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
                child: Center(
                  child: GugaPet(
                    mood: PetMood.sleep,
                    size: 30,
                    interactive: false,
                  ),
                ),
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
        IosGroup(
          footer: memoryPrivacyNote,
          children: [
            IosRow(
              title: '启用长期记忆',
              trailing: IosSwitch(
                value: memoryEnabled,
                onChanged: (v) async {
                  await saveMemoryEnabled(v);
                  update(() {});
                },
              ),
            ),
            IosRow(
              title: '自动记忆',
              trailing: IosSwitch(
                value: autoMemory,
                onChanged: (v) async {
                  await saveAutoMemory(v);
                  update(() {});
                },
              ),
            ),
            IosRow(
              title: '周期对话整理',
              value: periodicReviewLabel(periodicReviewTurns),
              onTap: () async {
                final labels = [
                  for (final n in periodicReviewOptions) periodicReviewLabel(n),
                ];
                final chosen = await showIosActions(
                  ctx,
                  title: '周期性对话审查',
                  message: '仅在前台使用 AI 时按设定轮数异步整理，会额外调用当前接口。',
                  actions: labels,
                  selected: periodicReviewLabel(periodicReviewTurns),
                );
                if (chosen != null) {
                  final idx = labels.indexOf(chosen);
                  if (idx >= 0) {
                    await savePeriodicReviewTurns(periodicReviewOptions[idx]);
                    update(() {});
                  }
                }
              },
            ),
          ],
        ),
        IosGroup(
          header: '能力权限（自由对话同样受限）',
          children: [
            for (final cap in AiCapability.values)
              IosRow(
                title: cap.title,
                subtitle: cap.description,
                trailing: IosSwitch(
                  value: capabilityPolicy.allows(cap),
                  onChanged: (v) async {
                    final next = Set<AiCapability>.from(
                      capabilityPolicy.disabled,
                    );
                    if (v) {
                      next.remove(cap);
                    } else {
                      next.add(cap);
                    }
                    await saveCapabilityPolicy(
                      AiCapabilityPolicy(disabled: next),
                    );
                    update(() {});
                  },
                ),
              ),
          ],
        ),
        // 两个操作放进同一组，和上面的分组隔开，不再贴在一起。
        const SizedBox(height: 16),
        IosGroup(
          children: [
            IosRow(
              title: '管理接口与 API Key',
              onTap: () {
                manage = true;
                Navigator.pop(ctx);
              },
            ),
            if (e != null)
              IosRow(
                title: '思考强度恢复自动',
                titleColor: Theme.of(ctx).colorScheme.primary,
                chevron: false,
                onTap: () => change(update, () {
                  profiles.active['effort'] = 'auto';
                }),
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

  /// 选模型（学 Claude 的模型菜单）：每个系列只列最新的一个，其余收在「更多模型」里；
  /// 向量、语音、画图这类聊天用不了的模型不列。
  Future<void> chooseModel() async {
    final e = endpoint;
    if (e == null) return;
    final groups = groupModels([
      e.model,
      ...List<String>.from(profiles.active['models'] ?? []),
    ], current: e.model);
    var more = false;
    final v = await frosted<String>((ctx, update) {
      final ios = IosColors.of(ctx);
      Widget row(String m) => InkWell(
        onTap: () => Navigator.pop(ctx, m),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  shortModel(m),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: m == e.model ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (m == e.model)
                Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: Theme.of(ctx).colorScheme.primary,
                ),
            ],
          ),
        ),
      );
      return [
        sheetTitle('模型'),
        for (final m in groups.latest) row(m),
        if (groups.rest.isNotEmpty) ...[
          Divider(height: 12, indent: 22, endIndent: 22, color: ios.separator),
          InkWell(
            onTap: () => update(() => more = !more),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('更多模型', style: TextStyle(fontSize: 16)),
                  ),
                  Text(
                    '${groups.rest.length}',
                    style: TextStyle(fontSize: 14, color: ios.secondary),
                  ),
                  AnimatedRotation(
                    turns: more ? .25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: ios.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (more)
            for (final m in groups.rest) row(m),
        ],
      ];
    });
    if (v == null || v == e.model || !mounted) return;
    profiles.active['model'] = v;
    await profiles.persist();
    if (mounted) await loadSettings();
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
            footer: '达到设定比例后，在下次发送前压缩。压缩会额外调用当前接口，可能产生费用。保留最近两轮和本地历史。',
            children: [
              IosRow(
                title: '本次打开期间自动压缩',
                trailing: IosSwitch(
                  value: autoCompact,
                  onChanged: (v) => update(() => autoCompact = v),
                ),
              ),
              if (autoCompact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text('压缩时机', style: TextStyle(color: ios.secondary)),
                          const Spacer(),
                          Text('$autoCompactThreshold%'),
                        ],
                      ),
                      Slider(
                        value: autoCompactThreshold.toDouble(),
                        min: 25,
                        max: 95,
                        divisions: 14,
                        label: '$autoCompactThreshold%',
                        onChanged: (v) =>
                            update(() => autoCompactThreshold = v.round()),
                      ),
                    ],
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
    var deleteDerivedMemories = false;
    if (aiBuiltinEnabled && !incognito) {
      final allMems = await memory!.load();
      final derivedCount = allMems
          .where((m) => m.sessionId == s.id || m.evidence?.sessionId == s.id)
          .length;
      if (derivedCount > 0 && mounted) {
        final choice = await showIosActions(
          context,
          title: '删除对话',
          message: '此对话派生了 $derivedCount 条长期记忆。删除对话与删除记忆是独立操作。',
          actions: const ['仅删除对话（保留记忆）', '同时删除对话和派生记忆'],
          destructive: const {'同时删除对话和派生记忆'},
        );
        if (choice == null || !mounted) return;
        deleteDerivedMemories = choice == '同时删除对话和派生记忆';
      }
    }
    try {
      await storage.save(s, delete: true);
      if (deleteDerivedMemories) {
        await memory!.removeBySession(s.id);
        await _refreshMemoryCache();
      }
    } catch (_) {
      return notice('删除失败');
    }
    _uiRegistry.clearSession(s.id);
    if (mounted && s.id == session.id) switchSession(ChatSession(termId));
    notice(deleteDerivedMemories ? '已删除对话及派生记忆' : '已删除对话');
  }

  /// 右上角 ···（设计稿 7）：顶部写对话名，对话操作、上下文、外部 AI 各一组，删除标红放最后。
  Future<void> more() async {
    final has = session.messages.isNotEmpty;
    final pct = (tokens / profiles.limit * 100).clamp(0, 100);
    final v = await showAiMenu<String>(
      context,
      top: MediaQuery.paddingOf(context).top + 56,
      title: has
          ? (incognito
                ? '临时对话'
                : (session.title.isEmpty ? '未命名对话' : session.title))
          : (incognito ? '临时对话' : null),
      entries: [
        if (has && !incognito) ...[
          const AiMenuEntry('rename', '重命名', Icons.edit_outlined),
          AiMenuEntry(
            'pin',
            session.pinned ? '取消置顶' : '置顶',
            Icons.push_pin_outlined,
          ),
          null,
        ],
        ...[
          if (aiBuiltinEnabled)
            AiMenuEntry(
              'incognito',
              incognito ? '退出临时对话' : '临时对话',
              Icons.visibility_off_outlined,
              trailing: incognito ? '进行中' : null,
            ),
          AiMenuEntry(
            'context',
            '上下文',
            Icons.layers_outlined,
            trailing: '${pct.toStringAsFixed(pct < 10 ? 1 : 0)}%',
          ),
          if (has && !busy && !external)
            const AiMenuEntry(
              'compact',
              '压缩上下文',
              Icons.close_fullscreen_rounded,
            ),
          if (aiBuiltinEnabled)
            AiMenuEntry(
              'skills',
              '技能',
              Icons.auto_awesome_outlined,
              trailing: disabledSkills.isEmpty
                  ? '${AiSkill.values.length} 个'
                  : '${AiSkill.values.length - disabledSkills.length}/${AiSkill.values.length}',
            ),
        ],
        if (!aiBuiltinEnabled)
          const AiMenuEntry('pet', '陪伴形象', Icons.pets_outlined),
        null,
        const AiMenuEntry('prompt', '复制课表提示词', Icons.copy_rounded),
        const AiMenuEntry(
          'external',
          '外部 AI 导入',
          Icons.content_paste_go_rounded,
        ),
        if (has && !incognito) ...[
          null,
          const AiMenuEntry(
            'delete',
            '删除',
            Icons.delete_outline_rounded,
            red: true,
          ),
        ],
      ],
    );
    if (!mounted) return;
    switch (v) {
      case 'incognito':
        toggleIncognito();
      case 'rename':
        await rename();
      case 'pin':
        await togglePin();
      case 'context':
        await contextPanel();
      case 'compact':
        await request(compress: true);
      case 'skills':
        await skillManager();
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

  /// ☰ 侧栏（设计稿 8）：整屏抽屉，主界面被推到右边露出一条；大标题、入口、分隔线、
  /// 本课表的对话（置顶在前、当前项灰底），底部是配置圆钮和黑色「新对话」。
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
    var searching = false;
    VoidCallback? after;
    // 质感 v2：真实页面被推到右边并压暗（AiBackdrop 跟着 drawerC 走），
    // 抽屉从 -30% 视差滑入；曲线 (.32,.72,0,1) 420ms，可以跟手拖。
    const curve = Cubic(.32, .72, 0, 1);
    final still = MediaQuery.disableAnimationsOf(context);
    Duration span(int ms) => Duration(milliseconds: still ? 0 : ms);
    drawerC.value = 0;
    drawerC.animateTo(1, duration: span(420), curve: curve);
    var closing = false;
    final next = await showGeneralDialog<ChatSession>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (ctx, anim, _) {
        final ios = IosColors.of(ctx);
        final pad = MediaQuery.paddingOf(ctx);
        final drawer = AiBackdrop.drawerWidth(ctx);
        Future<void> close([ChatSession? result]) async {
          if (closing) return;
          closing = true;
          await drawerC.animateTo(0, duration: span(320), curve: curve);
          if (ctx.mounted) Navigator.pop(ctx, result);
        }

        void go(VoidCallback fn) {
          after = fn;
          close();
        }

        void drag(DragUpdateDetails d) {
          if (!closing) drawerC.value -= d.primaryDelta! / drawer;
        }

        void release(DragEndDetails d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -300 || (v <= 300 && drawerC.value < .5)) {
            close();
          } else {
            drawerC.animateTo(1, duration: span(260), curve: curve);
          }
        }

        Widget nav(AiIcons icon, String label, VoidCallback fn) => AiPressable(
          scale: .985,
          onTap: () => go(fn),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
            child: Row(
              children: [
                AiIcon(icon, size: 21, color: ink),
                const SizedBox(width: 14),
                Text(label, style: const TextStyle(fontSize: 16.5)),
              ],
            ),
          ),
        );

        return StatefulBuilder(
          builder: (ctx, update) {
            final q = query.trim().toLowerCase();
            final rows =
                items
                    .where(
                      (s) =>
                          q.isEmpty ||
                          s.title.toLowerCase().contains(q) ||
                          s.messages.any(
                            (m) => '${m['content']}'.toLowerCase().contains(q),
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
            final list = Material(
              color: paper,
              child: Padding(
                padding: EdgeInsets.only(top: pad.top),
                child: SizedBox(
                  width: drawer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 14, 8),
                        child: searching
                            ? Row(
                                children: [
                                  Expanded(
                                    child: CupertinoSearchTextField(
                                      autofocus: true,
                                      placeholder: '搜索对话',
                                      onChanged: (v) => update(() => query = v),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => update(() {
                                      searching = false;
                                      query = '';
                                    }),
                                    child: const Text('取消'),
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      '咕嘎 AI',
                                      style: TextStyle(
                                        fontSize: 30,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -.5,
                                      ),
                                    ),
                                  ),
                                  glassButton(
                                    AiIcons.search,
                                    '搜索对话',
                                    () => update(() => searching = true),
                                    dimension: 40,
                                  ),
                                ],
                              ),
                      ),
                      if (!searching) ...[
                        if (aiBuiltinEnabled) ...[
                          nav(AiIcons.server, 'AI 接口', settings),
                          nav(AiIcons.brain, '记忆', memoryManager),
                          nav(AiIcons.book, '复习计划', studyPlansManager),
                        ],
                        nav(AiIcons.import, '外部 AI 导入', externalImport),
                        Container(
                          height: .5,
                          margin: const EdgeInsets.fromLTRB(24, 8, 24, 6),
                          color: ios.separator,
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                        child: Text(
                          term.name,
                          style: TextStyle(fontSize: 13, color: ios.secondary),
                        ),
                      ),
                      Expanded(
                        child: rows.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  10,
                                  24,
                                  0,
                                ),
                                child: Text(
                                  q.isEmpty ? '还没有对话' : '没有找到',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: ios.secondary,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  0,
                                  10,
                                  96,
                                ),
                                itemCount: rows.length,
                                itemBuilder: (_, i) {
                                  final s = rows[i];
                                  final cur = s.id == session.id;
                                  return AiPressable(
                                    scale: .985,
                                    onTap: () => close(s),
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
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cur ? ios.fill : null,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              s.title.isEmpty
                                                  ? '未命名对话'
                                                  : s.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          if (s.pinned)
                                            Icon(
                                              Icons.push_pin_outlined,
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
                    ],
                  ),
                ),
              ),
            );
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (did, _) {
                if (!did) close();
              },
              child: GestureDetector(
                onHorizontalDragUpdate: drag,
                onHorizontalDragEnd: release,
                child: AnimatedBuilder(
                  animation: drawerC,
                  builder: (ctx, _) {
                    final v = drawerC.value;
                    return Material(
                      type: MaterialType.transparency,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: FractionalTranslation(
                              translation: Offset((v - 1) * .3, 0),
                              child: Opacity(
                                opacity: v.clamp(0.0, 1.0),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: list,
                                ),
                              ),
                            ),
                          ),
                          // 右边露出的是被推开的真实页面（画在下层），这里只接点按收起。
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: drawer * v,
                            right: 0,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: close,
                            ),
                          ),
                          // 底部：配置圆钮 + 黑色「新对话」。
                          Positioned(
                            left: 20,
                            width: drawer - 40,
                            bottom: pad.bottom + 24,
                            child: Opacity(
                              opacity: v.clamp(0.0, 1.0),
                              child: Row(
                                children: [
                                  glassButton(
                                    AiIcons.gear,
                                    aiBuiltinEnabled ? '配置' : '陪伴形象',
                                    () => go(
                                      aiBuiltinEnabled
                                          ? configSheet
                                          : () => choosePet(context),
                                    ),
                                  ),
                                  const Spacer(),
                                  AiPressable(
                                    scale: .96,
                                    onTap: () => go(
                                      () => switchSession(ChatSession(termId)),
                                    ),
                                    child: Container(
                                      height: 50,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 22,
                                      ),
                                      decoration: ShapeDecoration(
                                        color: ink,
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Row(
                                        children: [
                                          AiIcon(
                                            AiIcons.edit,
                                            size: 19,
                                            color: paper,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '新对话',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: paper,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
    drawerC.value = 0;
    if (!mounted) return;
    if (next != null && next.id != session.id) switchSession(next);
    after?.call();
  }
}
