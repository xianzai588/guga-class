import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../agent_budget.dart';
import '../session.dart' show Data;
import 'protocol.dart';
import 'schema.dart';
import 'transport.dart';

const mcpEnabledLimit = 48;

enum McpAccess { off, ask, trusted }

class McpService {
  McpService._(
    this.id,
    this.endpoint,
    this.modelHost,
    this._key,
    this.legacy,
    this.tools,
    this.unsupported,
    this.access,
  );

  final String id;
  final Uri endpoint;
  final String modelHost, _key;
  final bool legacy;
  final List<McpTool> tools;
  final int unsupported;
  final Map<String, McpAccess> access;
  bool get authenticated => _key.isNotEmpty;

  static Future<McpService> discover({
    required String url,
    required String modelHost,
    required String token,
    required bool legacy,
    required AgentBudget budget,
    McpWire? transport,
  }) async {
    final endpoint = mcpEndpoint(url.trim());
    final model = Uri.tryParse(modelHost);
    if (model == null ||
        model.scheme != 'https' ||
        model.host.isEmpty ||
        model.origin != modelHost) {
      throw const McpException('先在接口设置中填写 HTTPS 模型地址');
    }
    final client = McpClient(
      endpoint,
      token,
      legacy,
      budget,
      () => budget.active,
      transport: transport,
    );
    try {
      final catalog = await client.list();
      if (catalog.tools.isEmpty) throw const McpException('服务没有提供可用的工具定义');
      return McpService._(
        const Uuid().v4(),
        endpoint,
        modelHost,
        token,
        legacy,
        catalog.tools,
        catalog.unsupported,
        const {},
      );
    } finally {
      client.close();
    }
  }

  McpClient connect(
    AgentBudget budget,
    bool Function() active, {
    McpWire? transport,
  }) => McpClient(endpoint, _key, legacy, budget, active, transport: transport);

  McpService withAccess(McpTool tool, McpAccess next) {
    if (!tools.contains(tool) || next == McpAccess.trusted && !tool.canTrust) {
      throw const McpException('此工具需要逐次确认');
    }
    final grants = {...access, tool.name: next}
      ..removeWhere((_, v) => v == McpAccess.off);
    return McpService._(
      id,
      endpoint,
      modelHost,
      _key,
      legacy,
      tools,
      unsupported,
      grants,
    );
  }

  Data _encode() => {
    'id': id,
    'endpoint': endpoint.toString(),
    'modelHost': modelHost,
    'key': _key,
    'legacy': legacy,
    'tools': tools,
    'unsupported': unsupported,
    'access': access.map((k, v) => MapEntry(k, v.name)),
  };

  factory McpService._decode(Data raw) {
    final tools = (raw['tools'] as List).map(McpTool.parse).toList();
    final grants = (raw['access'] as Data).map(
      (k, v) => MapEntry(k, McpAccess.values.byName(v)),
    );
    return McpService._(
      raw['id'],
      mcpEndpoint(raw['endpoint']),
      raw['modelHost'],
      raw['key'],
      raw['legacy'],
      tools,
      raw['unsupported'],
      grants,
    );
  }
}

/// 单个加密条目原子更新配置、凭据和授权。移除或重新连接后，旧快照立即失效。
class McpCatalog {
  McpCatalog._(this.services, this._revision);
  static const _vault = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static const _name = 'ai.mcp.v1';
  static int _generation = 0;
  static bool _saving = false;
  final List<McpService> services;
  final int _revision;
  bool get current => _generation == _revision && !_saving;

  bool containsSecret(String text, Set<String> reserved) =>
      services.any((s) => s.authenticated && text.contains(s._key)) ||
      reserved.any((token) => token.length >= 4 && text.contains(token));

  bool credentialConflict(McpService service, Set<String> reserved) =>
      service.authenticated && reserved.contains(service._key);

  static Future<McpCatalog> load() async {
    if (_saving) throw const McpException('正在更新工具授权');
    final revision = _generation;
    final data = await _vault.read(key: _name);
    return McpCatalog._([
      if (data != null)
        for (final item in jsonDecode(data) as List) McpService._decode(item),
    ], revision);
  }

  Future<McpCatalog> save(McpService service, {bool remove = false}) async {
    if (!current) throw const McpException('配置已更改，请重新打开设置');
    final next = [...services];
    final index = next.indexWhere((s) => s.id == service.id);
    if (remove) {
      if (index != -1) next.removeAt(index);
    } else if (index == -1) {
      if (next.any(
        (s) =>
            s.endpoint == service.endpoint && s.modelHost == service.modelHost,
      )) {
        throw const McpException('此地址已连接，请先移除原有服务');
      }
      next.add(service);
    } else {
      next[index] = service;
    }
    final encoded = jsonEncode(next.map((s) => s._encode()).toList());
    if (!remove &&
        (next.length > 6 ||
            utf8.encode(encoded).length > 256 * 1024 ||
            next
                    .where((s) => s.modelHost == service.modelHost)
                    .fold<int>(0, (n, s) => n + s.access.length) >
                mcpEnabledLimit)) {
      throw const McpException(
        '最多保存 6 个服务和 256 KB 目录，每个模型接口可启用 $mcpEnabledLimit 个工具',
      );
    }
    _saving = true;
    _generation++;
    try {
      if (next.isEmpty) {
        await _vault.delete(key: _name);
      } else {
        await _vault.write(key: _name, value: encoded);
      }
      return McpCatalog._(next, _generation);
    } finally {
      _saving = false;
    }
  }
}
