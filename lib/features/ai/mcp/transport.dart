import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../public_page.dart' show publicPageAddress;
import '../session.dart' show Data;
import '../web_search.dart' show SearchSource;
import 'schema.dart';

const _badEndpoint = McpException('请使用公网 HTTPS 地址，不能含账号、查询参数或片段');
const _badResponse = McpException('MCP 响应格式错误、编号不符或超过限制');

Uri mcpEndpoint(String url) {
  final uri = SearchSource.read({'url': url})?.uri;
  if (uri == null ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port != 443 ||
      url.contains('@') ||
      url.contains('%') ||
      url.length > 512 ||
      !RegExp(
        r'^https://[a-zA-Z0-9.-]+(?::443)?(?:/[\w./~-]*)?$',
      ).hasMatch(url)) {
    throw _badEndpoint;
  }
  return uri;
}

typedef McpResponse = ({Data body, String? session});

abstract interface class McpWire {
  Future<McpResponse> post(
    Uri endpoint,
    Data body,
    Map<String, String> headers,
    void Function() beforeSend,
  );
  void close();
}

/// MCP 的通知只描述请求进度，不能当成调用结果，也不能发起新请求。
Future<Data> readMcpMessage(
  Stream<List<int>> bytes,
  String mime,
  Object id,
) async {
  var remaining = 256 * 1024;
  final text = bytes
      .map((chunk) {
        remaining -= chunk.length;
        if (remaining < 0) throw _badResponse;
        return chunk;
      })
      .transform(utf8.decoder);
  Data? parse(String line) {
    final message = jsonDecode(line);
    if (message is! Data || message['jsonrpc'] != '2.0') throw _badResponse;
    if (message['method'] is String && !message.containsKey('id')) return null;
    if (message['id'] != id || message.containsKey('method')) {
      throw _badResponse;
    }
    return message;
  }

  if (mime == 'application/json') {
    return parse(await text.join()) ?? (throw _badResponse);
  }
  if (mime != 'text/event-stream') throw _badResponse;
  final event = <String>[];
  await for (final line in text.transform(const LineSplitter())) {
    if (line.startsWith('data:')) {
      event.add(line.substring(5).trimLeft());
    } else if (line.isEmpty && event.isNotEmpty) {
      final raw = event.join('\n').trim();
      event.clear();
      if (raw.isNotEmpty) {
        final result = parse(raw);
        if (result != null) return result;
      }
    }
  }
  throw _badResponse;
}

/// 每个 POST 单独建立连接。固定通过检查的 IPv4，保留原主机名做 TLS
/// 验证，禁用重定向、代理和重试。无需长期连接或后台 HTTP 监听。
class McpHttps implements McpWire {
  HttpClient? _http;
  bool _closed = false;

  @override
  void close() {
    _closed = true;
    _http?.close(force: true);
  }

  @override
  Future<McpResponse> post(
    Uri endpoint,
    Data body,
    Map<String, String> headers,
    void Function() beforeSend,
  ) async {
    if (_closed || mcpEndpoint(endpoint.toString()) != endpoint) {
      throw _badEndpoint;
    }
    final addresses = await InternetAddress.lookup(
      endpoint.host,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 5));
    if (_closed || addresses.isEmpty || !addresses.every(publicPageAddress)) {
      throw _badEndpoint;
    }
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 8)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (uri, proxy, port) async {
        if (_closed || uri != endpoint || proxy != null) throw _badEndpoint;
        final task = await Socket.startConnect(addresses.first, 443);
        Socket? raw;
        final tls = task.socket.then((socket) {
          raw = socket;
          if (_closed) {
            socket.destroy();
            throw _badEndpoint;
          }
          return SecureSocket.secure(socket, host: endpoint.host);
        });
        return ConnectionTask.fromSocket(tls, () {
          task.cancel();
          raw?.destroy();
        });
      };
    _http = client;
    try {
      final req = await client.postUrl(endpoint);
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      req.headers.set(
        HttpHeaders.acceptHeader,
        'application/json, text/event-stream',
      );
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      headers.forEach(req.headers.set);
      if (_closed) throw _badEndpoint;
      beforeSend();
      req.add(utf8.encode(jsonEncode(body)));
      final response = await req.close();
      final code = response.statusCode;
      if (code == 202 && !body.containsKey('id')) {
        return (body: <String, dynamic>{}, session: null);
      }
      if (code != 200 || !body.containsKey('id')) {
        throw McpException('MCP 服务返回 HTTP $code，请核对凭据、协议与地址');
      }
      final message = await readMcpMessage(
        response.timeout(const Duration(seconds: 10)),
        response.headers.contentType?.mimeType ?? '',
        body['id'],
      );
      return (body: message, session: response.headers.value('mcp-session-id'));
    } finally {
      client.close(force: true);
      _http = null;
    }
  }
}
