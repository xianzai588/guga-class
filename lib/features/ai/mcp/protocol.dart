import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:uuid/uuid.dart';

import '../agent_budget.dart';
import '../session.dart' show Data;
import 'schema.dart';
import 'transport.dart';

const mcpCurrent = '2026-07-28', mcpLegacy = '2025-11-25';
const _client = {'name': 'guga', 'version': '1.0'};
const _problem = McpException('远程服务没有返回匹配协议的完整结果');
const _stopped = McpException('请求已停止或授权已撤销');

class McpClient {
  McpClient(
    this.endpoint,
    this._key,
    this.legacy,
    this.budget,
    this.active, {
    McpWire? transport,
  }) : _wire = transport ?? McpHttps() {
    mcpEndpoint(endpoint.toString());
    if (_key.isNotEmpty &&
        !RegExp(r'^[a-zA-Z0-9._~+/-]{1,2048}=*$').hasMatch(_key)) {
      throw const McpException('请填写此服务专用的 Bearer 令牌，或留空');
    }
    budget.whenCancelled.then((_) => _wire.close());
  }

  final Uri endpoint;
  final String _key;
  final bool legacy;
  final AgentBudget budget;
  final bool Function() active;
  final McpWire _wire;
  String? _session;
  String _version = mcpLegacy;
  bool sentCall = false;
  void close() => _wire.close();

  void _check() {
    if (!active() || !budget.active) throw _stopped;
  }

  Future<Data> _rpc(
    String method, [
    Data params = const {},
    Map<String, String> mirrors = const {},
  ]) async {
    _check();
    final notification = method == 'notifications/initialized';
    final id = const Uuid().v4();
    final body = {
      'jsonrpc': '2.0',
      if (!notification) 'id': id,
      'method': method,
      'params': {
        ...params,
        if (!legacy)
          '_meta': {
            'io.modelcontextprotocol/protocolVersion': mcpCurrent,
            'io.modelcontextprotocol/clientInfo': _client,
            'io.modelcontextprotocol/clientCapabilities':
                const <String, dynamic>{},
          },
      },
    };
    final headers = {
      if (_key.isNotEmpty) 'Authorization': 'Bearer $_key',
      if (_session != null) 'Mcp-Session-Id': _session!,
      if (method != 'initialize')
        'MCP-Protocol-Version': legacy ? _version : mcpCurrent,
      if (!legacy) ...{
        'Mcp-Method': method,
        if (method == 'tools/call') 'Mcp-Name': params['name'] as String,
        ...mirrors,
      },
    };
    final response = await budget
        .wait(
          _wire.post(endpoint, body, headers, () {
            _check();
            budget.mcp();
            if (method == 'tools/call') sentCall = true;
          }),
        )
        .timeout(
          Duration(milliseconds: min(20000, budget.remaining.inMilliseconds)),
          onTimeout: () {
            close();
            throw const McpException('远程工具调用超时');
          },
        );
    _check();
    if (notification) return {};
    final message = response.body;
    if (message['jsonrpc'] != '2.0' ||
        message['id'] != id ||
        message.containsKey('method')) {
      throw _problem;
    }
    if (message.containsKey('error')) {
      throw const McpException('MCP 服务拒绝请求，请核对权限和协议版本');
    }
    if (method == 'initialize' && response.session != null) {
      if (!RegExp(r'^[\x21-\x7E]{1,512}$').hasMatch(response.session!)) {
        throw _problem;
      }
      _session = response.session;
    }
    final result = message['result'];
    if (result is! Data || (!legacy && result['resultType'] != 'complete')) {
      throw _problem;
    }
    // 防止服务把认证头、会话令牌原样混入工具描述或结果，泄露给模型。
    final text = jsonEncode(result);
    if ([
      _key,
      _session,
    ].any((s) => s != null && s.isNotEmpty && text.contains(s))) {
      throw _problem;
    }
    return result;
  }

  Future<void> _init() async {
    final hello = legacy
        ? await _rpc('initialize', {
            'protocolVersion': mcpLegacy,
            'clientInfo': _client,
            'capabilities': const {},
          })
        : await _rpc('server/discover');
    if (hello['capabilities'] is! Data ||
        hello['capabilities']['tools'] is! Data) {
      throw const McpException('远程服务没有声明工具能力');
    }
    if (legacy) {
      if (!const {mcpLegacy, '2025-06-18'}.contains(hello['protocolVersion'])) {
        throw _problem;
      }
      _version = hello['protocolVersion'];
      await _rpc('notifications/initialized');
    } else if (hello['supportedVersions'] is! List ||
        !(hello['supportedVersions'] as List).contains(mcpCurrent)) {
      throw _problem;
    }
  }

  Future<({List<McpTool> tools, int unsupported})> list({
    bool connecting = true,
  }) async {
    if (connecting || legacy) await _init();
    String? cursor;
    final seen = <String>{}, names = <String>{};
    final tools = <McpTool>[];
    var unsupported = 0;
    do {
      final response = await _rpc('tools/list', {
        if (cursor != null) 'cursor': cursor,
      });
      final items = response['tools'];
      if (items is! List || items.length + tools.length + unsupported > 128) {
        throw const McpException('工具目录异常或超过 128 项');
      }
      for (final item in items) {
        McpTool tool;
        try {
          tool = McpTool.parse(item);
        } on McpException {
          unsupported++;
          continue;
        }
        if (!names.add(tool.name)) throw const McpException('远程服务返回了重名工具');
        tools.add(tool);
      }
      final next = response['nextCursor'];
      if (next == null) break;
      if (next is! String ||
          next.isEmpty ||
          next.length > 1024 ||
          !seen.add(next) ||
          seen.length >= 4) {
        throw const McpException('工具目录分页无效或超过四页');
      }
      cursor = next;
    } while (true);
    return (tools: tools, unsupported: unsupported);
  }

  Future<Data> invoke(McpTool approved, Data arguments) async {
    final headers = approved.headers(arguments);
    // 先核对同一凭据当前看到的定义，变更时必须重新发现并手动授权。
    final catalog = await list(connecting: false);
    final actual = catalog.tools
        .where((t) => t.name == approved.name)
        .firstOrNull;
    if (actual == null || jsonEncode(actual) != jsonEncode(approved)) {
      throw const McpException('远程工具定义已变更，请在设置里重新连接并授权');
    }
    return approved.result(
      await _rpc('tools/call', {
        'name': approved.name,
        'arguments': arguments,
      }, headers),
    );
  }
}
