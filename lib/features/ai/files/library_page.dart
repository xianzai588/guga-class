import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../ui.dart';
import '../ai_theme.dart';
import 'document.dart';
import 'library_store.dart';
import 'library_text.dart';
import 'picker.dart';

typedef LibraryPick = ({String name, SelectedDocument document});

/// 选文档并解析。[onStart] 在开始读取每个文件时给出文件名。
typedef LibraryPicker =
    Future<List<LibraryPick>> Function({
      required bool multiple,
      required void Function(String name) onStart,
      required void Function(String message) notice,
      required bool Function() active,
    });

Future<List<LibraryPick>> pickLibraryFiles({
  required bool multiple,
  required void Function(String name) onStart,
  required void Function(String message) notice,
  required bool Function() active,
}) async {
  final picked = <LibraryPick>[];
  await pickChatFiles(
    external: false,
    documentsOnly: true,
    remaining: multiple ? 10 : 1,
    active: active,
    onStart: onStart,
    onFile: (file) {
      if (file.content case final SelectedDocument document) {
        picked.add((name: file.name, document: document));
      }
    },
    notice: notice,
  );
  return picked;
}

String libraryDate(int stamp) {
  final date = DateTime.fromMillisecondsSinceEpoch(stamp);
  final day = '${date.month}月${date.day}日';
  return date.year == DateTime.now().year ? day : '${date.year}年$day';
}

/// 首次使用某个接口前问一次。关掉对话框等于还没回答，下次再问。
Future<bool?> askLibraryConsent(BuildContext context, String host) =>
    showIosDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('允许咕嘎查找资料库？'),
        content: Text('提问时会把资料库的文件名发给 $host，需要时再发送命中的片段。可在资料库里随时关闭。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('不允许'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('允许'),
          ),
        ],
      ),
    );

/// 按文件类型着色的方块，和 [IosTile] 一样宽 30。
class LibraryBadge extends StatelessWidget {
  const LibraryBadge(this.extension, {super.key, this.size = 30});
  final String extension;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (extension) {
      'pdf' => (const Color(0xffe5484d), 'PDF'),
      'docx' => (const Color(0xff2b6cd4), 'DOC'),
      'xlsx' => (const Color(0xff1f8f55), 'XLS'),
      'csv' || 'tsv' => (const Color(0xff1f8f55), extension.toUpperCase()),
      'markdown' => (const Color(0xff7a7a80), 'MD'),
      '' => (const Color(0xff7a7a80), '文件'),
      _ => (
        const Color(0xff7a7a80),
        extension.length > 4
            ? extension.substring(0, 4).toUpperCase()
            : extension.toUpperCase(),
      ),
    };
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .1),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * .27),
        ),
        child: FittedBox(
          child: Text(
            label,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// 资料库：按课表分组的文件列表。左滑删除不确认，底部给 5 秒撤销。
class AiLibraryPage extends StatefulWidget {
  const AiLibraryPage({
    super.key,
    required this.store,
    required this.workspaceId,
    required this.workspaceNames,
    required this.origin,
    this.onUse,
    this.pick = pickLibraryFiles,
  });

  final LibraryStore store;

  /// 当前课表。新文件默认归到这里。
  final String workspaceId;
  final Map<String, String> workspaceNames;

  /// 当前对话接口，没有设置接口时为 null。
  final String? origin;
  final ValueChanged<LibraryFile>? onUse;
  final LibraryPicker pick;

  @override
  State<AiLibraryPage> createState() => _AiLibraryPageState();
}

class _AiLibraryPageState extends State<AiLibraryPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _swipe = IosSwipeGroup();
  final _search = TextEditingController();
  late final _countdown =
      AnimationController(vsync: this, duration: const Duration(seconds: 5))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _commit();
        });
  LibraryFile? _pending;
  String _undoText = '';
  String? _restored;

  /// 正在读取的文件名。非空时不能再添加。详情页替换文件时也用它显示进度。
  final _progress = ValueNotifier<String?>(null);
  String? get _reading => _progress.value;

  LibraryStore get store => widget.store;
  String get _host => Uri.parse(widget.origin!).authority;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_pending case final file?) store.remove(file.id).ignore();
    _progress.dispose();
    _countdown.dispose();
    _swipe.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _commit();
  }

  void _notice(String text) {
    if (mounted) showDockToast(context, text);
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on LibraryException catch (e) {
      _notice(e.message);
    } catch (_) {
      _notice('未能保存，请重试');
    }
  }

  void _remove(LibraryFile file) {
    _commit();
    store.hide(file.id);
    setState(() {
      _pending = file;
      _undoText = '已删除「${file.name}」';
      _restored = null;
    });
    _countdown.forward(from: 0);
  }

  void _commit() {
    final file = _pending;
    if (file == null) return;
    _countdown.stop();
    if (mounted) setState(() => _pending = null);
    _guard(() => store.remove(file.id));
  }

  void _undo() {
    final file = _pending;
    if (file == null) return;
    _countdown.stop();
    setState(() {
      _pending = null;
      _restored = file.id;
    });
    store.unhide(file.id);
  }

  Future<List<LibraryPick>> _pick({required bool multiple}) async {
    try {
      return await widget.pick(
        multiple: multiple,
        onStart: (name) {
          if (mounted) _progress.value = name;
        },
        notice: _notice,
        active: () => mounted,
      );
    } catch (_) {
      _notice('无法读取文件，请检查文件和权限');
      return const [];
    } finally {
      if (mounted) _progress.value = null;
    }
  }

  Future<void> _add() async {
    if (_reading != null) return;
    final picked = await _pick(multiple: true);
    var added = 0;
    for (final file in picked) {
      if (!mounted) return;
      await _guard(() async {
        if (await store.duplicate(file.document) case final same?) {
          return _notice('内容相同的「${same.name}」已在资料库');
        }
        if (!mounted) return;
        final old = store.named(file.name, widget.workspaceId);
        if (old != null) {
          final choice = await showIosActions(
            context,
            title: '已有同名文件「${file.name}」',
            actions: const ['替换', '保留两份'],
            subtitles: const {'替换': '旧版本不再保留'},
          );
          if (choice == null || !mounted) return;
          if (choice == '替换') {
            await store.replace(old.id, file.name, file.document);
            added++;
            return;
          }
        }
        await store.add(
          file.name,
          file.document,
          workspaceId: widget.workspaceId,
        );
        added++;
      });
    }
    final origin = widget.origin;
    if (added == 0 || !mounted) return;
    if (origin != null && store.allows(origin) == null) {
      final allowed = await askLibraryConsent(context, _host);
      if (allowed != null) {
        await _guard(() => store.setAllowed(origin, allowed));
      }
    } else {
      _notice('已存入 $added 个文件');
    }
  }

  Future<void> _replace(LibraryFile file) async {
    if (_reading != null) return;
    final picked = await _pick(multiple: false);
    if (picked.isEmpty || !mounted) return;
    await _guard(() async {
      final next = picked.single;
      final same = await store.duplicate(next.document);
      if (same != null) {
        return _notice(
          same.id == file.id ? '内容没有变化' : '内容相同的「${same.name}」已在资料库',
        );
      }
      await store.replace(file.id, next.name, next.document);
      _notice('已替换为新版本');
    });
  }

  Future<void> _open(LibraryFile file) async {
    final delete = await Navigator.push<bool>(
      context,
      aiRoute(
        context,
        (_) => _FilePage(
          store: store,
          file: file,
          names: widget.workspaceNames,
          origin: widget.origin,
          progress: _progress,
          onReplace: _replace,
          onUse: widget.onUse,
          guard: _guard,
        ),
      ),
    );
    if (delete == true && mounted) _remove(file);
  }

  Future<void> _reset() async {
    final ok = await showIosDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('清空并重新开始？'),
        content: const Text('已保存的内容无法恢复，手机里的原文件不受影响。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) await _guard(store.reset);
  }

  Widget _row(LibraryFile file) => IosSwipeRow(
    key: ValueKey('library-${file.id}'),
    group: _swipe,
    appear: file.id == _restored,
    onDelete: () => _remove(file),
    child: IosRow(
      tile: LibraryBadge(file.extension),
      title: file.name,
      subtitle: [
        file.size,
        libraryDate(file.updated),
        if (!file.enabled) '不供查找',
      ].join(' · '),
      chevron: true,
      onTap: () => _open(file),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return IosGroupedPage(
      title: '资料库',
      actions: [
        ListenableBuilder(
          listenable: Listenable.merge([store, _progress]),
          builder: (_, _) => IosTextButton(
            '添加',
            onPressed: _reading != null || !store.loaded || store.failed
                ? null
                : _add,
          ),
        ),
      ],
      body: Stack(
        children: [
          NotificationListener<ScrollStartNotification>(
            onNotification: (_) {
              _swipe.close();
              return false;
            },
            child: ListenableBuilder(
              listenable: Listenable.merge([store, _search, _progress]),
              builder: (context, _) => ListView(
                padding: EdgeInsets.only(top: 8, bottom: bottom + 88),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: _content(context),
              ),
            ),
          ),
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
                  child: IosUndoBar(
                    text: _undoText,
                    countdown: _countdown,
                    onUndo: _undo,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final ios = IosColors.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    if (!store.loaded) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 48),
          child: CupertinoActivityIndicator(),
        ),
      ];
    }
    if (store.failed) {
      return [
        IosGroup(
          footer: '为避免覆盖原有内容，现在不能添加文件。先重试，仍打不开再清空。',
          children: [
            const IosInfoRow(
              Icons.key_rounded,
              Color(0xffff9f0a),
              '资料库暂时打不开',
              '系统密钥不可用，或保存的内容已损坏。',
            ),
            IosRow(
              title: '重试',
              titleColor: primary,
              chevron: false,
              onTap: store.load,
            ),
            IosRow(
              title: '清空并重新开始',
              titleColor: CupertinoColors.systemRed.resolveFrom(context),
              chevron: false,
              onTap: _reset,
            ),
          ],
        ),
      ];
    }
    final files = store.files;
    final reading = _reading == null
        ? null
        : IosRow(
            tile: const SizedBox.square(
              dimension: 30,
              child: CupertinoActivityIndicator(),
            ),
            title: '正在读取 $_reading',
            titleColor: ios.secondary,
          );
    if (files.isEmpty) {
      return [
        IosGroup(
          footer:
              '支持 PDF、DOCX、XLSX、CSV、Markdown 和文本，单个不超过 8 MB。'
              '扫描版 PDF 没有文字，读不出来。只保存文字内容，加密存在本机。',
          children: [
            const IosInfoRow(
              Icons.folder_open_rounded,
              Color(0xff7061cf),
              '还没有文件',
              '把课件、实验报告、复习提纲存进来，以后直接问就行，不用每次重新选文件。',
            ),
            reading ??
                IosRow(
                  key: const ValueKey('library-add'),
                  title: '添加文件',
                  titleColor: primary,
                  chevron: false,
                  onTap: _add,
                ),
          ],
        ),
      ];
    }
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final f in files)
        if (f.name.toLowerCase().contains(query)) f,
    ];
    final names = widget.workspaceNames;
    final current = widget.workspaceId;
    final groups = [
      (
        '当前课表 · ${names[current] ?? ''}',
        [
          for (final f in shown)
            if (f.workspaceId == current) f,
        ],
      ),
      (
        '所有课表',
        [
          for (final f in shown)
            if (f.workspaceId == null) f,
        ],
      ),
      for (final MapEntry(key: id, value: name) in names.entries)
        if (id != current)
          (
            name,
            [
              for (final f in shown)
                if (f.workspaceId == id) f,
            ],
          ),
      (
        '原课表已删除',
        [
          for (final f in shown)
            if (f.workspaceId != null && !names.containsKey(f.workspaceId)) f,
        ],
      ),
    ];
    final origin = widget.origin;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: CupertinoSearchTextField(
          controller: _search,
          placeholder: '搜索文件名',
          backgroundColor: ios.fill,
          borderRadius: BorderRadius.circular(12),
          style: TextStyle(
            fontSize: 16,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      if (query.isEmpty)
        IosGroup(
          footer: origin == null
              ? '先在 AI 设置里添加接口。'
              : '提问时会把文件名发给 $_host，需要时再发送命中的片段。',
          children: [
            IosRow(
              title: '允许咕嘎查找',
              enabled: origin != null,
              trailing: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: IosSwitch(
                  key: const ValueKey('library-allow'),
                  value: store.allows(origin) == true,
                  onChanged: origin == null
                      ? null
                      : (v) => _guard(() => store.setAllowed(origin, v)),
                ),
              ),
            ),
          ],
        ),
      if (reading != null) ...[
        const SizedBox(height: 16),
        IosGroup(children: [reading]),
      ],
      for (final (title, list) in groups)
        if (list.isNotEmpty)
          IosGroup(
            header: title,
            footer: title == '原课表已删除' ? '重新选择所属课表后，咕嘎才能查到。' : null,
            children: [for (final f in list) _row(f)],
          ),
      if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 16),
          child: IosGroup(children: [IosRow(title: '没有匹配的文件')]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(36, 10, 36, 0),
        child: Text(
          '${files.length} 个文件，最多 ${LibraryStore.maxFiles} 个。左滑可删除。'
          '只保存文字内容，加密存在本机，原文件不动。',
          style: TextStyle(fontSize: 12.5, color: ios.secondary, height: 1.45),
        ),
      ),
    ];
  }
}

class _FilePage extends StatelessWidget {
  const _FilePage({
    required this.store,
    required this.file,
    required this.names,
    required this.origin,
    required this.progress,
    required this.onReplace,
    required this.onUse,
    required this.guard,
  });

  final LibraryStore store;
  final LibraryFile file;
  final Map<String, String> names;
  final String? origin;
  final ValueNotifier<String?> progress;
  final Future<void> Function(LibraryFile) onReplace;
  final ValueChanged<LibraryFile>? onUse;
  final Future<void> Function(Future<void> Function()) guard;

  static const _shared = '所有课表';

  Future<void> _move(BuildContext context, LibraryFile f) async {
    // 课表可能重名，按位置取回编号。
    final ids = <String?>[null, ...names.keys];
    final labels = [_shared, ...names.values];
    for (var i = 0; i < labels.length; i++) {
      if (labels.indexOf(labels[i]) != i) labels[i] = '${labels[i]}（$i）';
    }
    final at = ids.indexOf(f.workspaceId);
    final choice = await showIosActions(
      context,
      title: '所属课表',
      message: '咕嘎只查当前课表和「$_shared」里的文件。',
      actions: labels,
      selected: at < 0 ? null : labels[at],
    );
    final to = choice == null ? -1 : labels.indexOf(choice);
    if (to >= 0 && to != at) {
      await guard(() => store.update(f.id, workspace: (id: ids[to])));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    var last = file;
    return IosGroupedPage(
      title: '文件详情',
      body: ListenableBuilder(
        listenable: Listenable.merge([store, progress]),
        builder: (context, _) {
          // 删除后退出动画仍显示最后一次的内容。
          final f = last = store.byId(file.id) ?? last;
          final chars = f.chars < 10000
              ? '${f.chars} 字'
              : '约 ${(f.chars / 10000).toStringAsFixed(1)} 万字';
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              IosGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        LibraryBadge(f.extension, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                f.name,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  f.size,
                                  chars,
                                  f.version > 1
                                      ? '${libraryDate(f.updated)}更新'
                                      : '${libraryDate(f.added)}加入',
                                ].join(' · '),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ios.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IosRow(
                    title: '查看内容',
                    onTap: () => Navigator.push<void>(
                      context,
                      aiRoute(
                        context,
                        (_) => LibraryContentPage(store: store, file: f),
                      ),
                    ),
                  ),
                ],
              ),
              IosGroup(
                header: '使用',
                footer: [
                  if (origin != null && store.allows(origin) != true)
                    '资料库的「允许咕嘎查找」现在是关闭的，打开后这里才生效。',
                  if (onUse != null) '「在新对话中使用」会把整份文件带进对话，适合总结全文。',
                ].join(),
                children: [
                  IosRow(
                    title: '允许咕嘎查找',
                    trailing: IosSwitch(
                      key: const ValueKey('library-file-enabled'),
                      value: f.enabled,
                      onChanged: (v) =>
                          guard(() => store.update(f.id, enabled: v)),
                    ),
                  ),
                  IosRow(
                    title: '所属课表',
                    value: f.workspaceId == null
                        ? _shared
                        : names[f.workspaceId] ?? '原课表已删除',
                    onTap: () => _move(context, f),
                  ),
                  if (onUse != null)
                    IosRow(
                      title: '在新对话中使用',
                      titleColor: primary,
                      chevron: false,
                      onTap: () => onUse!(f),
                    ),
                ],
              ),
              IosGroup(
                header: '管理',
                footer: '替换或删除后，旧内容立即查不到，引用过它的回答也不再发给模型。',
                children: [
                  if (progress.value case final name?)
                    IosRow(
                      tile: const SizedBox.square(
                        dimension: 30,
                        child: CupertinoActivityIndicator(),
                      ),
                      title: '正在读取 $name',
                      titleColor: ios.secondary,
                    )
                  else
                    IosRow(
                      title: '替换为新版本',
                      titleColor: primary,
                      chevron: false,
                      onTap: () => onReplace(f),
                    ),
                  IosRow(
                    title: '删除文件',
                    titleColor: CupertinoColors.systemRed.resolveFrom(context),
                    chevron: false,
                    onTap: () => Navigator.pop(context, true),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 咕嘎实际能读到的文字，按页或按行分段。从回答的来源进来时停在 [at] 所在的一段。
class LibraryContentPage extends StatefulWidget {
  const LibraryContentPage({
    super.key,
    required this.store,
    required this.file,
    this.at,
  });

  final LibraryStore store;
  final LibraryFile file;
  final int? at;

  @override
  State<LibraryContentPage> createState() => _LibraryContentPageState();
}

class _LibraryContentPageState extends State<LibraryContentPage> {
  late final Future<LibraryText> _text = widget.store.open(widget.file);
  static const _center = ValueKey('library-content-center');

  Widget _section(BuildContext context, LibraryText text, int i, bool hit) {
    final s = text.sections[i];
    final scheme = Theme.of(context).colorScheme;
    final ios = IosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              text.location(s.start, s.end),
              style: TextStyle(fontSize: 12.5, color: ios.secondary),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: ios.cell,
              borderRadius: BorderRadius.circular(12),
              border: hit
                  ? Border.all(
                      color: scheme.primary.withValues(alpha: .55),
                      width: 2,
                    )
                  : null,
            ),
            child: SelectableText(
              text.text.substring(s.start, s.end).trim(),
              style: TextStyle(
                fontSize: 15,
                height: 1.55,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => IosGroupedPage(
    title: widget.file.name,
    body: FutureBuilder(
      future: _text,
      builder: (context, snap) {
        if (snap.hasError) {
          final error = snap.error;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                error is LibraryException ? error.message : '这个文件读不出来',
                textAlign: TextAlign.center,
                style: TextStyle(color: IosColors.of(context).secondary),
              ),
            ),
          );
        }
        final text = snap.data;
        if (text == null) {
          return const Center(child: CupertinoActivityIndicator());
        }
        final at = widget.at;
        final found = at == null
            ? -1
            : text.sections.lastIndexWhere((s) => s.start <= at);
        final first = found < 0 ? 0 : found;
        // 从目标段向两边排，长文件不用先算前面所有段落的高度。
        return CustomScrollView(
          center: _center,
          // 前面还有内容时露出一截，看得出可以往上翻。
          anchor: first > 0 ? .16 : 0,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.only(top: 12),
              sliver: SliverList.builder(
                itemCount: first,
                itemBuilder: (context, i) =>
                    _section(context, text, first - 1 - i, false),
              ),
            ),
            SliverPadding(
              key: _center,
              padding: EdgeInsets.only(
                top: 12,
                bottom: MediaQuery.paddingOf(context).bottom + 24,
              ),
              sliver: SliverList.builder(
                itemCount: text.sections.length - first + 1,
                itemBuilder: (context, i) => i == text.sections.length - first
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                        child: Text(
                          '咕嘎读到的就是以上文字，图片和版式不在内。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: IosColors.of(context).secondary,
                          ),
                        ),
                      )
                    : _section(context, text, first + i, i == 0 && found >= 0),
              ),
            ),
          ],
        );
      },
    ),
  );
}
