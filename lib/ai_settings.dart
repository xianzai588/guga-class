import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_endpoint.dart';
import 'features/ai/generative_ui/prompt.dart';
import 'glass_dock.dart';
import 'ios.dart';

/// GitHub 完整版的 AI 接口由用户自己填：地址、模型、API Key 和思考强度
/// 都存在系统钥匙串（iOS Keychain、Android Keystore 加密的存储），不进课表文件、不随备份导出。
/// 只在 [aiBuiltinEnabled] 为真的分支里用到，应用商店版整段编不进去。
const _vault = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

const aiDefaultUrl = '';
const aiDefaultModel = '';

class AiProfiles {
  final List<Map<String, dynamic>> items;
  AiProfiles(this.items);
  static Future<AiProfiles> load() async {
    final values = await _vault.readAll();
    if (values['ai.profiles'] case final raw?) {
      return AiProfiles(List<Map<String, dynamic>>.from(jsonDecode(raw)));
    }
    return AiProfiles([
      if (values['ai.key'] != null)
        {
          'url': values['ai.url'] ?? aiDefaultUrl,
          'model': values['ai.model'] ?? aiDefaultModel,
          'key': values['ai.key'],
          'effort': values['ai.effort'] == 'off' ? 'auto' : 'low',
        },
    ]);
  }

  Map<String, dynamic> get active => items.firstOrNull ?? {};
  int get limit => active['limit'] ?? 32000;
  GugaUiMode get uiMode => GugaUiMode.parse(active['ui_mode'] as String?);
  AiEndpoint? get endpoint {
    if (active['url'] is! String ||
        active['model'] is! String ||
        active['key'] is! String) {
      return null;
    }
    final AiEndpoint e = (
      url: active['url'],
      model: active['model'],
      key: active['key'],
      effort: active['effort'],
    );
    final uri = Uri.tryParse(e.url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        e.model.trim().isEmpty ||
        e.key.trim().isEmpty) {
      return null;
    }
    return (
      url: e.url,
      model: e.model,
      key: e.key,
      effort: effortOptions(e).contains(e.effort) ? e.effort : null,
    );
  }

  Future<void> persist() async {
    await _vault.write(key: 'ai.profiles', value: jsonEncode(items));
    for (final k in ['ai.url', 'ai.model', 'ai.key', 'ai.effort']) {
      await _vault.delete(key: k);
    }
  }
}

Future<AiEndpoint?> loadAiEndpoint() async =>
    (await AiProfiles.load()).endpoint;

/// 模型列表底部弹层：顶部搜索，点一项即选中返回；数量多时也好找。
class _ModelSheet extends StatefulWidget {
  const _ModelSheet({required this.models, required this.selected});
  final List<String> models;
  final String selected;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final shown = [
      for (final m in widget.models)
        if (m.toLowerCase().contains(query.trim().toLowerCase())) m,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  const Text(
                    '选择模型',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '共 ${widget.models.length} 个',
                    style: TextStyle(fontSize: 13, color: ios.secondary),
                  ),
                ],
              ),
            ),
            if (widget.models.length > 8)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (v) => setState(() => query = v),
                  decoration: InputDecoration(
                    hintText: '搜索模型',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: ios.cell,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        '没有匹配的模型',
                        style: TextStyle(color: ios.secondary),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final m = shown[i];
                        final on = m == widget.selected;
                        return Material(
                          color: ios.cell,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(i == 0 ? 14 : 0),
                            bottom: Radius.circular(
                              i == shown.length - 1 ? 14 : 0,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            dense: true,
                            title: Text(
                              m,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: on
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                            trailing: on
                                ? Icon(
                                    Icons.check_rounded,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  )
                                : null,
                            onTap: () => Navigator.pop(context, m),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 「AI 接口」设置页；返回后调用方用 [loadAiEndpoint] 重新读取。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  final url = TextEditingController(text: aiDefaultUrl);
  final model = TextEditingController(text: aiDefaultModel);
  final key = TextEditingController();
  final label = TextEditingController(), window = TextEditingController();
  String effort = 'auto';
  String uiMode = 'auto';
  bool hidden = true,
      testing = false,
      fetching = false,
      detectingWindow = false;

  /// 测试连接的结果，显示在「测试连接」那一行右边；改了地址或 Key 就清掉。
  String? tested;
  bool testedOk = false;
  HttpClient? http;
  AiProfiles? profiles;
  int selected = -1;
  List<String> models = [];
  void select(int index) {
    selected = index;
    final Map<String, dynamic> m = index < 0 ? {} : profiles!.items[index];
    label.text = m['name'] ?? '';
    url.text = m['url'] ?? aiDefaultUrl;
    model.text = m['model'] ?? aiDefaultModel;
    key.text = m['key'] ?? '';
    window.text = (m['limit'] ?? 32000).toString();
    effort = m['effort'] ?? 'auto';
    uiMode = GugaUiMode.parse(m['ui_mode'] as String?).name;
    models = List<String>.from(m['models'] ?? []);
    hidden = true;
    tested = null;
  }

  @override
  void initState() {
    super.initState();
    AiProfiles.load().then((v) {
      if (mounted) {
        setState(() {
          profiles = v;
          select(v.items.isEmpty ? -1 : 0);
        });
      }
    });
  }

  @override
  void dispose() {
    http?.close(force: true);
    label.dispose();
    window.dispose();
    url.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  AiEndpoint get current => (
    url: url.text.trim().isEmpty ? aiDefaultUrl : url.text.trim(),
    model: model.text.trim().isEmpty ? aiDefaultModel : model.text.trim(),
    key: key.text.trim(),
    effort: effort,
  );

  /// 地址要是 https，免得 API Key 明文过网。
  String? get problem =>
      connectionProblem ?? (current.model.isEmpty ? '请填写或选择模型' : null);

  String? get connectionProblem {
    final uri = Uri.tryParse(current.url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return '接口地址要以 https:// 开头';
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      return '请使用不含凭证和查询参数的接口地址';
    }
    if (current.key.isEmpty) return '请填入 API Key';
    return null;
  }

  Future<void> save() async {
    if (problem case final p?) return showDockToast(context, p);
    final e = current;
    final limit = int.tryParse(window.text);
    if (limit == null || limit < 1024) {
      return showDockToast(context, '上下文窗口至少为 1024');
    }
    final p = profiles!;
    if (selected >= 0) p.items.removeAt(selected);
    p.items.insert(0, {
      'url': e.url,
      'key': e.key,
      'name': label.text.trim().isEmpty
          ? Uri.parse(e.url).host
          : label.text.trim(),
      'model': e.model,
      'models': models,
      'effort': effort,
      'ui_mode': uiMode,
      'limit': limit,
    });
    selected = 0;
    await p.persist();
    if (mounted) Navigator.pop(context);
  }

  Future<void> clear() async {
    if (selected < 0) return;
    final p = profiles!;
    p.items.removeAt(selected);
    setState(() => select(p.items.isEmpty ? -1 : 0));
    await p.persist();
    if (mounted) showDockToast(context, '已移除接口');
  }

  /// 用输入框里当前的值（不必先保存）发一句很短的话。
  Future<void> test() async {
    FocusScope.of(context).unfocus();
    if (problem case final p?) return showDockToast(context, p);
    setState(() => testing = true);
    try {
      final timer = Stopwatch()..start();
      final reply = await askAiEndpoint(
        http ??= HttpClient()..connectionTimeout = const Duration(seconds: 15),
        current,
        '只回复两个字：收到',
      );
      if (!mounted) return;
      reply.trim();
      setState(() {
        tested = '连接正常 · ${timer.elapsedMilliseconds} ms';
        testedOk = true;
      });
    } on AiEndpointException catch (e) {
      if (mounted) {
        setState(() {
          tested = '连接失败';
          testedOk = false;
        });
        showDockToast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  /// 用当前地址和 API Key 拉模型列表，弹出可搜索的列表让用户点选。
  Future<void> pickModel() async {
    FocusScope.of(context).unfocus();
    if (connectionProblem case final p?) return showDockToast(context, p);
    setState(() => fetching = true);
    try {
      final models = await listAiModels(
        http ??= HttpClient()..connectionTimeout = const Duration(seconds: 15),
        current.url,
        current.key,
      );
      if (!mounted) return;
      setState(() {
        this.models = models;
        fetching = false;
      });
      final picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: IosColors.of(context).page,
        builder: (_) =>
            _ModelSheet(models: models, selected: model.text.trim()),
      );
      if (picked != null && mounted) setState(() => model.text = picked);
    } on AiEndpointException catch (e) {
      if (mounted) showDockToast(context, e.message);
    } finally {
      if (mounted && fetching) setState(() => fetching = false);
    }
  }

  /// 通过当前模型自报窗口长度，结果仍需由用户核对。
  Future<void> detectContextWindow() async {
    FocusScope.of(context).unfocus();
    if (connectionProblem case final p?) return showDockToast(context, p);
    setState(() => detectingWindow = true);
    try {
      final detected = await askAiContextWindow(
        http ??= HttpClient()..connectionTimeout = const Duration(seconds: 15),
        current,
      );
      if (!mounted) return;
      if (detected == null) {
        showDockToast(context, '模型无法可靠报告上下文长度，请手动填写');
      } else {
        setState(() => window.text = detected.toString());
        showDockToast(context, '模型报告 $detected Token，请核对后保存');
      }
    } on AiEndpointException catch (e) {
      if (mounted) showDockToast(context, e.message);
    } finally {
      if (mounted) setState(() => detectingWindow = false);
    }
  }

  Widget field(
    TextEditingController t,
    String label, {
    bool secret = false,
    TextInputType? type,
    Widget? suffix,
  }) {
    final ios = IosColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 4),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 16)),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              controller: t,
              onChanged: (v) {
                if (t == url) {
                  if (selected >= 0 &&
                      Uri.tryParse(v)?.authority !=
                          Uri.tryParse(
                            profiles!.items[selected]['url'],
                          )?.authority) {
                    key.clear();
                  }
                  models = [];
                }
                if (t == url || t == key) tested = null;
                if (t == url || t == model || t == key) setState(() {});
              },
              obscureText: secret && hidden,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: type,
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 15, color: ios.secondary),
              decoration: InputDecoration(
                hintText: '未填写',
                hintStyle: TextStyle(color: ios.chevron),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }

  /// 圆形玻璃钮，和 AI 页顶部的按钮一致。
  Widget glass({required Widget child, double? width}) => Container(
    height: 44,
    width: width,
    decoration: BoxDecoration(
      color: IosColors.of(context).cell,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(width: .5, color: const Color(0x0F000000)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12000000),
          blurRadius: 16,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );

  Widget header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 16, 32, 6),
    child: Text(
      text,
      style: TextStyle(fontSize: 12.5, color: IosColors.of(context).secondary),
    ),
  );

  /// 「默认模型」「默认思考强度」这类右侧取值 + 箭头的行。
  Widget valueRow(String title, String value, VoidCallback? onTap) {
    final ios = IosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, color: ios.secondary),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: ios.chevron),
          ],
        ),
      ),
    );
  }

  /// 顶部横排的服务商卡片：当前选中的描蓝边，最后一张是「＋ 新接口」。
  Widget providerCard(int i) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final on = selected == i;
    final Map<String, dynamic> p = i < 0 ? {} : profiles!.items[i];
    final host = Uri.tryParse('${p['url'] ?? ''}')?.host ?? '';
    final name = (p['name'] as String?)?.trim().isNotEmpty == true
        ? p['name'] as String
        : host.isNotEmpty
        ? host
        : '新接口';
    final count = (p['models'] as List?)?.length ?? 0;
    const tiles = [
      Color(0xff2f7cf6),
      Color(0xff5856d6),
      Color(0xff34c759),
      Color(0xffff9500),
    ];
    return GestureDetector(
      onTap: () => setState(() => select(i)),
      child: Container(
        constraints: const BoxConstraints(minWidth: 128),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: ios.cell,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            width: 1.5,
            color: on ? accent : Colors.transparent,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: tiles[(i < 0 ? 0 : i) % tiles.length],
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.dns_rounded,
                size: 17,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              i == 0
                  ? '当前使用'
                  : count > 0
                  ? '$count 个模型'
                  : i < 0
                  ? '未保存'
                  : '备用',
              style: TextStyle(fontSize: 11.5, color: ios.secondary),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> pickEffort() async {
    final options = effortOptions(current);
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: IosColors.of(context).page,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final k in options)
              ListTile(
                title: Text(effortLabels[k]!),
                trailing: k == effort ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.pop(ctx, k),
              ),
          ],
        ),
      ),
    );
    if (v != null && mounted) setState(() => effort = v);
  }

  Future<void> pickUiMode() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: IosColors.of(context).page,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in GugaUiMode.values)
              ListTile(
                title: Text(m.label),
                subtitle: Text(switch (m) {
                  GugaUiMode.auto => '按任务与上下文自动选择交互复杂度',
                  GugaUiMode.basic => '优先基础展示与简单滑块联动，适合轻量模型',
                  GugaUiMode.full => '启用全部 19 种组件与复杂计算可视化',
                }),
                trailing: m.name == uiMode
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(ctx, m.name),
              ),
          ],
        ),
      ),
    );
    if (v != null && mounted) setState(() => uiMode = v);
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    if (profiles == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: ios.page,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(top: top + 66, bottom: 32),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final i in [
                      ...List.generate(profiles!.items.length, (i) => i),
                      if (selected < 0) -1,
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: providerCard(i),
                      ),
                    if (selected >= 0)
                      GestureDetector(
                        onTap: () => setState(() => select(-1)),
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 92),
                          height: 92,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: ios.cell,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            '＋ 新接口',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              header('接口'),
              IosGroup(
                children: [
                  field(label, '名称'),
                  field(url, '地址', type: TextInputType.url),
                  field(
                    key,
                    'API Key',
                    secret: true,
                    suffix: IconButton(
                      tooltip: hidden ? '显示' : '隐藏',
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                        color: ios.secondary,
                      ),
                      onPressed: () => setState(() => hidden = !hidden),
                    ),
                  ),
                  InkWell(
                    onTap: testing ? null : test,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Row(
                        children: [
                          Text(
                            testing ? '测试中…' : '测试连接',
                            style: TextStyle(fontSize: 16, color: accent),
                          ),
                          const Spacer(),
                          if (tested != null)
                            Text(
                              tested!,
                              style: TextStyle(
                                fontSize: 14.5,
                                color: testedOk
                                    ? const Color(0xff22a06b)
                                    : const Color(0xffff3b30),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              header('模型'),
              IosGroup(
                children: [
                  valueRow(
                    '默认模型',
                    fetching
                        ? '正在获取…'
                        : model.text.trim().isEmpty
                        ? '选择模型'
                        : model.text.trim(),
                    fetching ? null : pickModel,
                  ),
                  field(
                    window,
                    '上下文窗口',
                    type: TextInputType.number,
                    suffix: IconButton(
                      tooltip: '询问模型',
                      onPressed: detectingWindow ? null : detectContextWindow,
                      icon: detectingWindow
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined, size: 19),
                    ),
                  ),
                  valueRow(
                    '默认思考强度',
                    effortLabels[effortOptions(current).contains(effort)
                            ? effort
                            : 'auto'] ??
                        '自动',
                    pickEffort,
                  ),
                  valueRow(
                    '生成式界面模式',
                    GugaUiMode.parse(uiMode).label,
                    pickUiMode,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 6, 32, 0),
                child: Text(
                  'API Key 只保存在这台设备的系统钥匙串里。对话、附件、摘要和按需查询的课表会发送到所选接口。'
                  '上下文窗口单位为 Token，可手动填写或询问模型（会额外发送一次请求，模型自报值需核对）。'
                  '思考选项按模型名推断，接口不支持时请选自动；轻量模型可将生成式界面设为「基础」。',
                  style: TextStyle(
                    fontSize: 11.8,
                    height: 1.45,
                    color: ios.secondary,
                  ),
                ),
              ),
              if (selected >= 0) ...[
                const SizedBox(height: 16),
                IosGroup(
                  children: [
                    InkWell(
                      onTap: clear,
                      child: const Padding(
                        padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Text(
                          '删除此接口',
                          style: TextStyle(
                            fontSize: 16,
                            color: Color(0xffff3b30),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          // 顶栏：返回圆钮、标题、保存。
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + 62,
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
          Positioned(
            top: top + 6,
            left: 14,
            right: 14,
            child: Row(
              children: [
                glass(
                  width: 44,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 19,
                    ),
                  ),
                ),
                const Expanded(
                  child: Text(
                    'AI 接口',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                glass(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: save,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Center(
                        child: Text(
                          '保存',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
