part of 'skill_manager.dart';

String _trust(bool external) =>
    '技能只提供做法，不会增加权限。使用时正文会发送给当前模型接口。${external ? "仅使用你信任的来源。" : ""}';

/// 列表和它打开的页面共用同一份已落盘的内容。写失败时保留原来的开关。
class _UserSkills extends ChangeNotifier {
  _UserSkills(this.store);
  final UserSkillStore store;
  List<UserSkill> items = const [];
  bool failed = false, busy = false;

  Future<void> load() async {
    busy = true;
    notifyListeners();
    try {
      items = await store.list();
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      if (hasListeners) notifyListeners();
    }
  }

  void put(UserSkill skill) {
    final index = items.indexWhere((s) => s.id == skill.id);
    items = [...items];
    if (index < 0) {
      items.add(skill);
    } else {
      items[index] = skill;
    }
    if (hasListeners) notifyListeners();
  }

  Future<void> remove(String id) async {
    await store.delete(id);
    items = items.where((s) => s.id != id).toList();
    if (hasListeners) notifyListeners();
  }

  Future<void> toggle(
    BuildContext context,
    String id, {
    bool? enabled,
    bool? auto,
  }) async {
    if (busy) return;
    busy = true;
    try {
      put(await store.update(id, enabled: enabled, auto: auto));
    } catch (e) {
      if (context.mounted) {
        showDockToast(context, e is FormatException ? e.message : '技能未能保存');
      }
    } finally {
      busy = false;
    }
  }

  Future<void> edit(
    BuildContext context, {
    UserSkill? skill,
    SkillImport? draft,
  }) async {
    final saved = await Navigator.push<UserSkill>(
      context,
      CupertinoPageRoute(builder: (_) => _SkillEditor(this, skill, draft)),
    );
    if (saved != null) put(saved);
  }
}

class _UserGroup extends StatelessWidget {
  const _UserGroup(this.users, this.visible, this.add, this.onTry);
  final _UserSkills users;
  final List<UserSkill> visible;
  final bool add;
  final ValueChanged<String>? onTry;

  void _openDetail(BuildContext context, UserSkill skill) {
    var current = skill;
    Navigator.push(
      context,
      CupertinoPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: users,
          builder: (_, _) {
            // 删除后列表立即更新，退出动画仍使用最后一次显示的内容。
            current = users.items.firstWhere(
              (item) => item.id == skill.id,
              orElse: () => current,
            );
            return _UserDetail(users, current, onTry);
          },
        ),
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final action = await showIosActions(
      context,
      title: '添加技能',
      actions: const ['新建', '从文件导入', '粘贴导入'],
    );
    if (action == null || !context.mounted) return;
    if (action == '新建') return users.edit(context);
    try {
      final draft = await (action == '从文件导入'
          ? _pickSkill()
          : Navigator.push<SkillImport>(
              context,
              CupertinoPageRoute(builder: (_) => const _PasteSkill()),
            ));
      if (context.mounted && draft != null) {
        await users.edit(context, draft: draft);
      }
    } on FormatException catch (e) {
      if (context.mounted) showDockToast(context, e.message);
    } catch (_) {
      if (context.mounted) showDockToast(context, '无法读取技能文件，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IosGroup(
      header: '我的技能',
      footer: !add || users.failed || users.busy
          ? null
          : visible.isEmpty
          ? '写下常用的做法，对话时用「/名称」调用。'
          : '在对话里输入「/名称 问题」使用。',
      children: [
        if (users.failed)
          IosRow(
            title: '自定义技能读取失败',
            trailing: IosTextButton(
              '重试',
              onPressed: users.busy ? null : users.load,
            ),
          )
        else if (users.busy && users.items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: CupertinoActivityIndicator(),
          )
        else ...[
          for (final s in visible)
            IosRow(
              key: ValueKey(s.id),
              icon: s.external
                  ? Icons.file_download_outlined
                  : Icons.edit_note_rounded,
              tint: s.external ? AiSkill.agenda.color : AiSkill.scan.color,
              title: s.name,
              subtitle: s.description,
              onTap: () => _openDetail(context, s),
              trailing: Semantics(
                label: '${s.name}开关',
                child: IosSwitch(
                  key: ValueKey('skill-switch-${s.id}'),
                  value: s.enabled,
                  onChanged: (v) => users.toggle(context, s.id, enabled: v),
                ),
              ),
            ),
          if (add)
            IosRow(
              leading: Icon(
                Icons.add_circle_outline_rounded,
                color: scheme.primary,
              ),
              title: '添加技能',
              titleColor: scheme.primary,
              chevron: false,
              onTap: () => _add(context),
            ),
        ],
      ],
    );
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String action, {
  String cancel = '取消',
}) async =>
    await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class _UserDetail extends StatelessWidget {
  const _UserDetail(this.users, this.skill, this.onTry);
  final _UserSkills users;
  final UserSkill skill;
  final ValueChanged<String>? onTry;

  Future<void> _delete(BuildContext context) async {
    if (!await _confirm(context, '删除「${skill.name}」？', '删除') ||
        !context.mounted) {
      return;
    }
    try {
      await users.remove(skill.id);
      if (context.mounted) Navigator.pop(context);
    } catch (_) {
      if (context.mounted) showDockToast(context, '技能未能删除，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = skill;
    final scheme = Theme.of(context).colorScheme;
    final date = DateTime.fromMillisecondsSinceEpoch(s.updatedAt);
    final stamp = date.toString().substring(0, 16);
    return IosGroupedPage(
      title: '技能详情',
      actions: [
        IosTextButton('编辑', onPressed: () => users.edit(context, skill: s)),
      ],
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          IosGroup(
            children: [
              IosInfoRow(
                s.external
                    ? Icons.file_download_outlined
                    : Icons.edit_note_rounded,
                s.external ? AiSkill.agenda.color : AiSkill.scan.color,
                s.name,
                s.description,
              ),
              IosRow(title: '来源', value: s.external ? '外部导入' : '自写'),
              IosRow(
                title: '更新时间',
                // IosRow.value 只显示一行，时间在窄屏、大字号下需要换行。
                trailing: Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      stamp,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 16,
                        color: IosColors.of(context).secondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          IosGroup(
            footer: '自动选用会占用上下文，咕嘎选用时可能多等一次回复。',
            children: [
              IosRow(
                title: '启用',
                trailing: IosSwitch(
                  key: const ValueKey('skill-enabled'),
                  value: s.enabled,
                  onChanged: (v) => users.toggle(context, s.id, enabled: v),
                ),
              ),
              IosRow(
                title: '允许咕嘎自动选用',
                trailing: IosSwitch(
                  key: const ValueKey('skill-auto'),
                  value: s.auto,
                  onChanged: (v) => users.toggle(context, s.id, auto: v),
                ),
              ),
              if (onTry != null)
                IosRow(
                  title: '在对话中使用',
                  titleColor: scheme.primary,
                  enabled: s.enabled,
                  trailing: Icon(
                    Icons.north_east_rounded,
                    size: 18,
                    color: s.enabled
                        ? scheme.primary
                        : IosColors.of(context).secondary,
                  ),
                  onTap: () => onTry!('/${s.name} '),
                ),
            ],
          ),
          IosGroup(
            header: '正文',
            footer: _trust(s.external),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                    s.body,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          IosGroup(
            children: [
              IosRow(
                title: '删除技能',
                titleColor: scheme.error,
                chevron: false,
                onTap: () => _delete(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<SkillImport?> _pickSkill() async {
  const types = ['md', 'txt'];
  final selection = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: types,
  );
  final file = selection?.files.firstOrNull;
  if (file == null) return null;
  if (!types.contains(file.extension?.toLowerCase())) {
    throw const FormatException('仅支持 .md 和 .txt 文件');
  }
  final path = file.path;
  if (path == null) throw const FormatException('无法读取技能文件，请重新选择');
  const limit = 64 * 1024;
  final bytes = BytesBuilder(copy: false);
  // 选择器给出的大小可能过期。最多多读一个字节，区分恰好到达上限和超限。
  await for (final chunk in File(path).openRead(0, limit + 1)) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('技能文件不能超过 64 KB');
    }
    bytes.add(chunk);
  }
  final String raw;
  try {
    raw = utf8.decode(bytes.takeBytes());
  } on FormatException {
    throw const FormatException('文件不是 UTF-8 编码，请转换后再导入');
  }
  return SkillImport.parse(raw);
}

class _PasteSkill extends StatefulWidget {
  const _PasteSkill();
  @override
  State<_PasteSkill> createState() => _PasteSkillState();
}

class _PasteSkillState extends State<_PasteSkill> {
  String text = '';
  String? error;

  void _next() {
    try {
      Navigator.pop(context, SkillImport.parse(text));
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => IosGroupedPage(
    title: '粘贴导入',
    actions: [
      IosTextButton(
        '继续',
        bold: true,
        onPressed: text.trim().isEmpty ? null : _next,
      ),
    ],
    body: SingleChildScrollView(
      child: IosGroup(
        header: '技能内容',
        footer: '可以粘贴 SKILL.md 全文或普通文本。下一步可核对内容。',
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              key: const ValueKey('skill-paste'),
              autofocus: true,
              minLines: 8,
              maxLines: null,
              style: TextStyle(
                fontSize: 16,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                hintText: '在这里粘贴',
                errorText: error,
                errorMaxLines: 4,
              ),
              onChanged: (v) => setState(() {
                text = v;
                error = null;
              }),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SkillEditor extends StatefulWidget {
  const _SkillEditor(this.users, this.skill, this.draft);
  final _UserSkills users;
  final UserSkill? skill;
  final SkillImport? draft;
  @override
  State<_SkillEditor> createState() => _SkillEditorState();
}

class _SkillEditorState extends State<_SkillEditor> {
  late final name = TextEditingController(
    text: widget.skill?.name ?? widget.draft?.name.trim(),
  );
  late final description = TextEditingController(
    text: widget.skill?.description ?? widget.draft?.description,
  );
  late final body = TextEditingController(
    text: widget.skill?.body ?? widget.draft?.body,
  );
  final _firstError = GlobalKey();
  String? invalidField;
  bool saving = false;
  String get trimmedName => name.text.trim();
  bool get dirty =>
      widget.draft != null ||
      trimmedName != (widget.skill?.name ?? '') ||
      description.text != (widget.skill?.description ?? '') ||
      body.text != (widget.skill?.body ?? '');
  bool get external => widget.draft != null || widget.skill?.external == true;
  ({String? name, String? description, String? body}) get errors =>
      UserSkillStore.fieldErrors(
        name: trimmedName,
        description: description.text,
        body: body.text,
        otherNames: widget.users.items
            .where((s) => s.id != widget.skill?.id)
            .map((s) => s.name),
      );

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (!saving &&
        await _confirm(context, '放弃未保存的更改？', '放弃更改', cancel: '继续编辑') &&
        mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _save() async {
    if (saving) return;
    final e = errors;
    if (e.name != null || e.description != null || e.body != null) {
      FocusScope.of(context).unfocus();
      setState(() {
        invalidField = e.name != null
            ? 'name'
            : e.description != null
            ? 'description'
            : 'body';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _firstError.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(target, alignment: .5);
        }
      });
      return;
    }
    setState(() => saving = true);
    final store = widget.users.store;
    final existing = widget.skill;
    try {
      final result = existing == null
          ? await store.create(
              name: trimmedName,
              description: description.text,
              body: body.text,
              source: external
                  ? UserSkillSource.external
                  : UserSkillSource.user,
            )
          : await store.update(
              existing.id,
              name: trimmedName,
              description: description.text,
              body: body.text,
            );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() => saving = false);
      showDockToast(context, e is FormatException ? e.message : '未能保存技能，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = invalidField == null ? null : errors;
    final warnings =
        widget.draft?.warnings ??
        (external ? review(widget.skill!.body) : const <String>[]);
    return PopScope<UserSkill>(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: IosGroupedPage(
        title: widget.skill != null
            ? '编辑技能'
            : widget.draft != null
            ? '导入技能'
            : '新建技能',
        busy: saving,
        actions: [
          IosTextButton('保存', bold: true, onPressed: saving ? null : _save),
        ],
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 32),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (warnings.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: IosGroup(
                    children: [
                      IosInfoRow(
                        Icons.info_outline_rounded,
                        AiSkill.adjust.color,
                        '请核对',
                        warnings.join('\n'),
                      ),
                    ],
                  ),
                ),
              _field(
                name,
                'name',
                '名称',
                '例如，课堂提纲',
                limit: UserSkillStore.nameLimit,
                error: e?.name,
              ),
              _field(
                description,
                'description',
                '说明',
                '简短说明什么时候用它',
                limit: UserSkillStore.descriptionLimit,
                error: e?.description,
                lines: 2,
              ),
              _field(
                body,
                'body',
                '正文',
                '写下希望咕嘎遵循的步骤和回答格式',
                error: e?.body,
                lines: 8,
                footer: _trust(external),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String id,
    String label,
    String hint, {
    int? limit,
    String? error,
    int lines = 1,
    String? footer,
  }) {
    final ios = IosColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = controller == name ? trimmedName : controller.text;
    final remaining = (limit ?? 0) - text.runes.length;
    final counter = limit == null
        ? '${(utf8.encode(text).length / 1024).toStringAsFixed(2)} KB / 12 KB'
        : remaining >= 0
        ? '剩余 $remaining 字'
        : '超出 ${-remaining} 字';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 7),
          child: DefaultTextStyle(
            style: Theme.of(
              context,
            ).textTheme.bodySmall!.copyWith(color: ios.secondary, fontSize: 13),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [Text(label), Text(counter)],
            ),
          ),
        ),
        IosGroup(
          footer: footer,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: ValueKey('skill-$id'),
                    controller: controller,
                    readOnly: saving,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.45,
                      color: scheme.onSurface,
                    ),
                    minLines: lines,
                    maxLines: lines == 1 ? 1 : null,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      hintText: hint,
                      hintStyle: TextStyle(color: ios.secondary),
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        error,
                        key: invalidField == id ? _firstError : null,
                        style: TextStyle(fontSize: 13, color: scheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
