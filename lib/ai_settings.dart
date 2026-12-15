import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_endpoint.dart';
import 'features/ai/completion.dart';
import 'features/ai/generative_ui/prompt.dart';
import 'features/ai/model_picker.dart';
import 'features/ai/web_search.dart';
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
const aiDefaultContextTokens = 258000;

int _contextTokens(Map<String, dynamic> profile) {
  final saved = profile['limit'];
  // 旧版保存接口时总会写入 32000。新版允许用户明确改回这个数。
  if (saved == null || (saved == 32000 && profile['customLimit'] != true)) {
    return aiDefaultContextTokens;
  }
  return saved as int;
}

String _windowLabel(int tokens) =>
    tokens % 1000 == 0 ? '${tokens ~/ 1000}K' : tokens.toString();

int? parseContextTokens(String text) {
  final value = text.trim();
  final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?\s*[kK]$').firstMatch(value);
  if (match == null) return int.tryParse(value, radix: 10);
  final fraction = (match[2] ?? '').padRight(3, '0');
  return int.tryParse('${match[1]}$fraction');
}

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
          'effort': values['ai.effort'] ?? 'low',
        },
    ]);
  }

  Map<String, dynamic> get active => items.firstOrNull ?? {};
  int get limit => _contextTokens(active);
  GugaUiMode get uiMode => GugaUiMode.parse(active['ui_mode'] as String?);
  WebSearchMode get webMode => WebSearchMode.parse(active['web_mode']);
  String get tavilyKey => (active['tavily_key'] as String? ?? '').trim();
  String searchHost({bool allowTavily = false}) =>
      !allowTavily || tavilyKey.isEmpty
      ? Uri.parse(endpoint!.url).host
      : 'api.tavily.com';
  SearchProvider searchProvider(
    HttpClient client, {
    bool allowTavily = false,
    void Function({required bool responses})? beforeSearch,
    void Function(String)? onSummary,
  }) => !allowTavily || tavilyKey.isEmpty
      ? ResponsesWebSearchProvider(
          client,
          endpoint!,
          onSummary: onSummary,
          beforeSend: () => beforeSearch?.call(responses: true),
        )
      : TavilySearchProvider(
          client,
          tavilyKey,
          beforeSend: () => beforeSearch?.call(responses: false),
        );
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
      effort: active['effort'] == 'auto' ? 'low' : active['effort'] ?? 'low',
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
    return (url: e.url, model: e.model, key: e.key, effort: selectedEffort(e));
  }

  Future<void> _writes = Future.value();

  Future<void> persist() {
    final snapshot = jsonEncode(items);
    final write = _writes.then((_) => _save(snapshot));
    // 快速拖动多次也要按松手次序保存，错误由相应的调用方处理。
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _save(String snapshot) async {
    await _vault.write(key: 'ai.profiles', value: snapshot);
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
  final tavily = TextEditingController();
  WebSearchMode webMode = WebSearchMode.auto;
  final label = TextEditingController(), window = TextEditingController();
  String effort = 'low';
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
  bool advanced = false, saving = false, loadFailed = false;
  bool get working => saving || fetching || detectingWindow || testing;
  late String _original;
  String get _snapshot => jsonEncode([
    label.text,
    url.text,
    key.text,
    model.text,
    window.text,
    effort,
    uiMode,
    webMode.name,
    tavily.text,
  ]);
  List<String> models = [];
  void select(int index) {
    selected = index;
    final Map<String, dynamic> m = index < 0 ? {} : profiles!.items[index];
    label.text = m['name'] ?? '';
    url.text = m['url'] ?? aiDefaultUrl;
    model.text = m['model'] ?? aiDefaultModel;
    key.text = m['key'] ?? '';
    tavily.text = m['tavily_key'] ?? '';
    webMode = WebSearchMode.parse(m['web_mode']);
    window.text = _windowLabel(_contextTokens(m));
    effort = m['effort'] == 'auto' ? 'low' : m['effort'] ?? 'low';
    uiMode = GugaUiMode.parse(m['ui_mode'] as String?).name;
    models = List<String>.from(m['models'] ?? []);
    hidden = true;
    advanced = false;
    tested = null;
    _original = _snapshot;
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final v = await AiProfiles.load();
      if (mounted) {
        setState(() {
          profiles = v;
          select(v.items.isEmpty ? -1 : 0);
        });
      }
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  @override
  void dispose() {
    http?.close(force: true);
    label.dispose();
    window.dispose();
    url.dispose();
    model.dispose();
    key.dispose();
    tavily.dispose();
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
    final limit = parseContextTokens(window.text);
    if (tavily.text.trim().isNotEmpty &&
        (!tavily.text.trim().startsWith('tvly-') ||
            tavily.text.trim() == e.key ||
            RegExp(r'\s').hasMatch(tavily.text.trim()))) {
      setState(() => advanced = true);
      return showDockToast(context, '请填写独立的 Tavily 搜索密钥，或留空使用模型接口');
    }
    if (limit == null || limit < 1024 || limit > 10000000) {
      setState(() => advanced = true);
      return showDockToast(context, '请输入 1024 至 10000000 个 Token，例如 258K');
    }
    final next = AiProfiles([...profiles!.items]);
    if (selected >= 0) next.items.removeAt(selected);
    next.items.insert(0, {
      'url': e.url,
      'key': e.key,
      'name': label.text.trim().isEmpty
          ? Uri.parse(e.url).host
          : label.text.trim(),
      'model': e.model,
      'models': models,
      'effort': selectedEffort(e),
      'ui_mode': uiMode,
      'web_mode': webMode.name,
      if (tavily.text.trim().isNotEmpty) 'tavily_key': tavily.text.trim(),
      'limit': limit,
      if (limit == 32000) 'customLimit': true,
    });
    if (await commit(next) && mounted) Navigator.pop(context);
  }

  Future<bool> commit(AiProfiles next) async {
    if (working) return false;
    setState(() => saving = true);
    try {
      await next.persist();
      if (mounted) {
        setState(() {
          profiles = next;
          select(next.items.isEmpty ? -1 : 0);
        });
      }
      return true;
    } catch (_) {
      if (mounted) showDockToast(context, '无法保存到系统钥匙串，请重试');
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> clear() async {
    if (selected < 0 || working) return;
    final action = await showIosActions(
      context,
      title: '删除此接口？',
      message: '将从这台设备移除接口和 API Key，已有对话会保留。',
      actions: ['删除接口'],
      destructive: {'删除接口'},
    );
    if (action == null || !mounted) return;
    final next = AiProfiles([...profiles!.items]..removeAt(selected));
    if (await commit(next) && mounted) showDockToast(context, '已移除接口');
  }

  Future<void> switchTo(int index) async {
    if (working || selected == index) return;
    FocusScope.of(context).unfocus();
    if (_snapshot != _original) {
      final discard = await showIosActions(
        context,
        title: '放弃未保存的修改？',
        actions: ['放弃修改'],
        destructive: {'放弃修改'},
      );
      if (discard == null || !mounted) return;
    }
    setState(() => select(index));
  }

  String nameOf(int index) {
    if (index < 0) return '新接口';
    final item = profiles!.items[index];
    final value = (item['name'] as String?)?.trim() ?? '';
    return value.isNotEmpty
        ? value
        : Uri.tryParse(item['url'] ?? '')?.host ?? '接口 ${index + 1}';
  }

  Future<void> chooseProvider() async {
    final names = [
      for (final i in profiles!.items.asMap().keys) '${i + 1}. ${nameOf(i)}',
    ];
    final v = await showIosActions(
      context,
      title: '选择接口',
      actions: names,
      selected: selected < 0 ? null : names[selected],
    );
    if (mounted && v != null) await switchTo(names.indexOf(v));
  }

  /// 用输入框里当前的值（不必先保存）发一句很短的话。
  Future<void> test() async {
    FocusScope.of(context).unfocus();
    if (problem case final p?) return showDockToast(context, p);
    setState(() => testing = true);
    try {
      final timing = await testAiConnection(
        http ??= HttpClient()..connectionTimeout = const Duration(seconds: 15),
        current,
      );
      if (!mounted) return;
      setState(() {
        final seconds = (timing.firstText.inMilliseconds / 1000)
            .toStringAsFixed(1);
        tested = timing.streamed ? '流式 · 首字 $seconds 秒' : '整段 · $seconds 秒';
        testedOk = true;
      });
    } on AiEndpointException catch (e) {
      http?.close(force: true);
      http = null;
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
      if (!models.any(isChatModel)) {
        showDockToast(context, '未找到对话模型，请手动填写');
        return;
      }
      setState(() {
        this.models = models;
        fetching = false;
      });
      final picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _ModelSheet(
          models: models.where(isChatModel).toList(),
          selected: model.text.trim(),
        ),
      );
      if (picked != null && mounted) {
        setState(() {
          model.text = picked;
          tested = null;
          effort = selectedEffort(current) ?? 'low';
        });
      }
    } on AiEndpointException catch (e) {
      if (mounted) showDockToast(context, e.message);
    } finally {
      if (mounted && fetching) setState(() => fetching = false);
    }
  }

  /// 通过当前模型自报窗口长度，结果仍需由用户核对。
  Future<void> detectContextWindow() async {
    FocusScope.of(context).unfocus();
    if (problem case final p?) return showDockToast(context, p);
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
        setState(() => window.text = _windowLabel(detected));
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
    required String hint,
    bool secret = false,
    TextInputType? type,
    Widget? suffix,
  }) {
    final ios = IosColors.of(context);
    return Padding(
      padding: EdgeInsets.only(left: 16, right: suffix == null ? 16 : 4),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .29,
            ),
            child: Text(label, style: const TextStyle(fontSize: 16.5)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: t,
              readOnly: working,
              textInputAction: TextInputAction.done,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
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
                if (t == url || t == key || t == model) tested = null;
                if (t == key) models = [];
                if (t == model && !effortOptions(current).contains(effort)) {
                  effort = 'low';
                }
                if (t == url || t == model || t == key) setState(() {});
              },
              obscureText: secret && (t == tavily || hidden),
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: type,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 15.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: ios.chevron),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }

  Future<void> pickEffort() async {
    final v = await showEffortPicker(context, current);
    if (v != null && mounted) {
      setState(() {
        effort = v;
        tested = null;
      });
    }
  }

  Future<void> pickWebMode() async {
    final choice = await showIosActions(
      context,
      title: '联网搜索',
      message: '当前仅使用模型接口的 Responses 搜索。每次检索前都需确认。停止后不再发出新请求，已经发送的请求可能计费。',
      actions: [for (final mode in WebSearchMode.values) mode.label],
      selected: webMode.label,
      subtitles: const {
        '自动判断': '模型按需提出检索，可结合课表与已授权记忆',
        '强制联网': '普通问题先查证公开资料，无有效来源则停止',
        '禁止联网': '关闭本接口的网页搜索与读取，仍可正常对话',
      },
    );
    if (mounted && choice != null) {
      setState(
        () =>
            webMode = WebSearchMode.values.firstWhere((m) => m.label == choice),
      );
    }
  }

  Future<void> pickUiMode() async {
    final v = await showIosActions(
      context,
      title: '回答中的图解',
      actions: [for (final m in GugaUiMode.values) m.label],
      selected: GugaUiMode.parse(uiMode).label,
      subtitles: const {
        '自动': '按问题选择合适的图解和交互',
        '基础': '让模型优先生成简单组件，适合轻量模型',
        '完整': '允许模型生成更复杂的联动演示',
      },
    );
    if (v != null && mounted) {
      setState(
        () => uiMode = GugaUiMode.values.firstWhere((m) => m.label == v).name,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final colors = Theme.of(context).colorScheme;
    final accent = colors.primary;
    final all = profiles?.items ?? const [];
    const spinner = SizedBox.square(
      dimension: 17,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    return Scaffold(
      backgroundColor: ios.page,
      appBar: IosSettingsBar(
        'AI 接口',
        busy: saving,
        actions: [
          TextButton(
            onPressed: working || profiles == null ? null : save,
            child: saving
                ? spinner
                : const Text(
                    '保存',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: profiles == null
            ? Center(
                child: loadFailed
                    ? TextButton(
                        onPressed: load,
                        child: const Text('无法读取系统钥匙串，点此重试'),
                      )
                    : const CircularProgressIndicator(),
              )
            : ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(36, 2, 18, 4),
                    child: Row(
                      children: [
                        if (all.length > 1 || (selected < 0 && all.isNotEmpty))
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: working ? null : chooseProvider,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        nameOf(selected),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const Icon(
                                      Icons.expand_more_rounded,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                bottom: 8,
                              ),
                              child: Text(
                                '连接',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ios.secondary,
                                ),
                              ),
                            ),
                          ),
                        if (selected >= 0)
                          TextButton.icon(
                            onPressed: working ? null : () => switchTo(-1),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('添加接口'),
                          ),
                      ],
                    ),
                  ),
                  IosGroup(
                    children: [
                      field(label, '名称', hint: '可选'),
                      field(
                        url,
                        '地址',
                        hint: 'https://…/v1',
                        type: TextInputType.url,
                      ),
                      field(
                        key,
                        'API Key',
                        hint: '输入密钥',
                        secret: true,
                        suffix: IconButton(
                          tooltip: hidden ? '显示密钥' : '隐藏密钥',
                          onPressed: () => setState(() => hidden = !hidden),
                          icon: Icon(
                            hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: ios.secondary,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  IosGroup(
                    header: '模型',
                    children: [
                      field(
                        model,
                        '默认模型',
                        hint: '填写或选取',
                        suffix: IconButton(
                          tooltip: '获取模型列表',
                          onPressed: working ? null : pickModel,
                          icon: fetching
                              ? spinner
                              : Icon(
                                  Icons.unfold_more_rounded,
                                  color: accent,
                                  size: 22,
                                ),
                        ),
                      ),
                      if (effortOptions(current).isNotEmpty)
                        IosRow(
                          title: '默认思考强度',
                          value: effortLabels[selectedEffort(current)],
                          onTap: working ? null : pickEffort,
                        ),
                      IosRow(
                        title: '测试连接',
                        titleColor: accent,
                        chevron: false,
                        onTap: working ? null : test,
                        trailing: testing
                            ? spinner
                            : tested == null
                            ? null
                            : Flexible(
                                child: Text(
                                  tested!,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: testedOk
                                        ? ios.secondary
                                        : colors.error,
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  IosGroup(
                    footer: '密钥仅存于本机钥匙串。对话、附件、摘要和按需查询的课表内容会发送至所选接口。',
                    children: [
                      IosRow(
                        title: '高级设置',
                        onTap: () => setState(() => advanced = !advanced),
                        trailing: Icon(
                          advanced
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: ios.secondary,
                          size: 22,
                        ),
                      ),
                      if (advanced) ...[
                        field(
                          window,
                          '上下文窗口',
                          hint: _windowLabel(aiDefaultContextTokens),
                          suffix: Padding(
                            padding: const EdgeInsets.only(left: 5, right: 12),
                            child: Text(
                              'Tokens',
                              style: TextStyle(
                                color: IosColors.of(context).secondary,
                              ),
                            ),
                          ),
                        ),
                        IosRow(
                          title: '询问模型窗口大小',
                          titleColor: accent,
                          subtitle: '额外请求一次，结果需核对',
                          chevron: false,
                          trailing: detectingWindow ? spinner : null,
                          onTap: working ? null : detectContextWindow,
                        ),
                        IosRow(
                          title: '回答中的图解',
                          value: GugaUiMode.parse(uiMode).label,
                          onTap: pickUiMode,
                        ),
                        IosRow(
                          title: '联网搜索',
                          value: webMode.label,
                          onTap: working ? null : pickWebMode,
                        ),
                      ],
                    ],
                  ),
                  if (selected >= 0 && advanced) ...[
                    const SizedBox(height: 18),
                    IosGroup(
                      children: [
                        IosRow(
                          title: '删除此接口',
                          titleColor: colors.error,
                          chevron: false,
                          onTap: working ? null : clear,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
