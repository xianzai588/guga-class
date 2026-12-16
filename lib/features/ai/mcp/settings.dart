import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../agent_budget.dart';
import 'catalog.dart';
import 'mcp.dart' show McpRequest;
import 'protocol.dart';
import 'schema.dart';

Future<bool> askMcp(BuildContext context, McpRequest request) async {
  if (!context.mounted || !request.budget.active) return false;
  final navigator = Navigator.of(context);
  final route = DialogRoute<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(request.readOnly ? '允许本次远程调用？' : '确认可能产生变更的操作'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('接收方\n${request.endpoint}\n\n工具\n${request.name}'),
          const SizedBox(height: 12),
          Text(request.authenticated ? '附带此服务专用令牌，发送以下参数' : '发送以下参数'),
          const SizedBox(height: 6),
          SelectableText(
            request.arguments,
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 12),
          Text(
            '结果将发送给 ${request.modelHost} 用于回答。'
            '外部服务的声明无法独立验证，请核对参数和后果。已发出的请求无法撤回。',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('拒绝'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('仅允许本次'),
        ),
      ],
    ),
  );
  void dismiss() {
    if (navigator.mounted && route.isActive) navigator.removeRoute(route);
  }

  final timer = Timer(request.budget.remaining, dismiss);
  request.budget.whenCancelled.then((_) => dismiss());
  try {
    final answer = await navigator.push(route);
    return answer == true && request.budget.active;
  } finally {
    timer.cancel();
  }
}

class McpSettingsPage extends StatefulWidget {
  const McpSettingsPage({
    super.key,
    required this.modelHost,
    this.reservedTokens = const {},
  });
  final String modelHost;
  final Set<String> reservedTokens;

  @override
  State<McpSettingsPage> createState() => _McpSettingsPageState();
}

class _McpSettingsPageState extends State<McpSettingsPage> {
  final address = TextEditingController(), token = TextEditingController();
  McpCatalog? catalog;
  AgentBudget? connecting;
  String? error;
  bool legacy = false, busy = false;

  @override
  void initState() {
    super.initState();
    _work(McpCatalog.load);
  }

  Future<void> _work(Future<McpCatalog> Function() perform) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      catalog = await perform();
    } on McpException catch (e) {
      error = e.reason;
    } catch (_) {
      error = '连接或保存失败，请检查地址、网络和本机安全存储';
    } finally {
      connecting?.cancel();
      connecting = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    connecting?.cancel();
    address.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> _connect() => _work(() async {
    final secret = token.text.trim();
    if (secret.isNotEmpty &&
            (widget.reservedTokens.contains(secret) ||
                catalog!.containsSecret(secret, const {})) ||
        catalog!.containsSecret(address.text, widget.reservedTokens) ||
        secret.isNotEmpty && address.text.contains(secret)) {
      throw const McpException('请使用独立的服务令牌，不能复用其他密钥或在地址中放入令牌');
    }
    final budget = connecting = AgentBudget(
      deadline: const Duration(seconds: 45),
    );
    final entry = await McpService.discover(
      url: address.text,
      modelHost: widget.modelHost,
      token: secret,
      legacy: legacy,
      budget: budget,
    );
    if (!mounted || !budget.active) throw const McpException('已取消连接');
    final result = await catalog!.save(entry);
    if (mounted) {
      token.clear();
      address.clear();
    }
    return result;
  });

  Future<void> _configure(McpService service, McpTool tool) async {
    final current = service.access[tool.name] ?? McpAccess.off;
    final choice = await showDialog<McpAccess>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tool.name),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('服务提供的说明\n${tool.description}'),
            const SizedBox(height: 12),
            Text(
              '启用后，工具定义和调用结果将发送给 ${service.modelHost}。'
              '仅信任你核验过的服务，工具说明可能与实际行为不符。',
            ),
            if (tool.canTrust)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('只有你确认该操作只读、无参数且返回内容可公开时，才能允许免确认调用。'),
              ),
            ExpansionTile(
              title: const Text('查看数据格式'),
              tilePadding: EdgeInsets.zero,
              children: [
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(tool.toJson()),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (current != McpAccess.off)
            TextButton(
              onPressed: () => Navigator.pop(context, McpAccess.off),
              child: const Text('停用并撤销'),
            ),
          if (tool.canTrust && current != McpAccess.trusted)
            TextButton(
              onPressed: () => Navigator.pop(context, McpAccess.trusted),
              child: const Text('我已核验，持续允许'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          if (current != McpAccess.ask)
            FilledButton(
              onPressed: () => Navigator.pop(context, McpAccess.ask),
              child: const Text('每次确认'),
            ),
        ],
      ),
    );
    if (choice != null && mounted) {
      await _work(() => catalog!.save(service.withAccess(tool, choice)));
    }
  }

  Future<void> _remove(McpService service) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移除远程服务？'),
        content: Text('删除 ${service.endpoint} 的本机凭据和工具授权。远端令牌需要在服务方撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await _work(() => catalog!.save(service, remove: true));
    }
  }

  Widget _entry(McpService service) => Card(
    child: ExpansionTile(
      key: PageStorageKey(service.id),
      title: Text(service.endpoint.host),
      subtitle: Text(
        '已启用 ${service.access.length} / ${service.tools.length} 项 · ${service.legacy ? mcpLegacy : mcpCurrent}',
      ),
      children: [
        ListTile(
          title: Text('${service.endpoint}'),
          subtitle: Text(
            '仅供 ${service.modelHost} 使用'
            '${service.unsupported > 0 ? '\n${service.unsupported} 项定义暂不支持' : ''}',
          ),
        ),
        for (final tool in service.tools)
          ListTile(
            title: Text(tool.name),
            subtitle: Text(switch (service.access[tool.name]) {
              McpAccess.ask => '每次确认',
              McpAccess.trusted => '持续允许 · 仅限无参只读',
              _ => '已停用',
            }),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: busy ? null : () => _configure(service, tool),
          ),
        TextButton.icon(
          onPressed: busy ? null : () => _remove(service),
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('移除并撤销授权'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('MCP 远程工具')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text('当前模型接口', style: Theme.of(context).textTheme.labelLarge),
          Text(widget.modelHost.isEmpty ? '请先填写 HTTPS 模型地址' : widget.modelHost),
          const SizedBox(height: 14),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (catalog == null && !busy)
            TextButton(
              onPressed: () => _work(McpCatalog.load),
              child: const Text('重新读取'),
            ),
          if (busy) const LinearProgressIndicator(),
          for (final entry in catalog?.services ?? const <McpService>[])
            _entry(entry),
          const SizedBox(height: 18),
          Text('连接受信任的服务', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '连接会向下方地址发送专用令牌和协议请求以读取工具列表。工具默认停用。'
            '配置仅保存在本机安全存储，移除后可重新连接更新目录。',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: address,
            enabled: !busy,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'HTTPS 服务地址',
              hintText: 'https://…/mcp',
            ),
          ),
          TextField(
            controller: token,
            enabled: !busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: '专用 Bearer 令牌（可选）'),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('兼容旧版协议'),
            subtitle: Text(legacy ? '$mcpLegacy / 2025-06-18' : mcpCurrent),
            value: legacy,
            onChanged: busy ? null : (v) => setState(() => legacy = v),
          ),
          if (connecting != null)
            TextButton(
              onPressed: () => connecting?.cancel(),
              child: const Text('取消连接'),
            )
          else
            FilledButton(
              onPressed: busy || catalog == null || widget.modelHost.isEmpty
                  ? null
                  : _connect,
              child: const Text('连接并发现工具'),
            ),
        ],
      ),
    ),
  );
}
