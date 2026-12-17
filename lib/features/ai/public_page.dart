import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' show Text;
import 'package:html/parser.dart' as html;

import '../../ai_endpoint.dart';
import 'web_search.dart';

const _unreadable = AiEndpointException('只能读取公开的 HTTPS 文字网页');
const _maxBytes = 512 * 1024;

/// 仅选择公网 IPv4，拒绝本地、保留、文档、组播以及过渡地址。
bool publicPageAddress(InternetAddress address) {
  if (address.type != InternetAddressType.IPv4) return false;
  final b = address.rawAddress;
  return switch (b[0]) {
    0 || 10 || 127 || >= 224 => false,
    100 when b[1] >= 64 && b[1] <= 127 => false,
    169 when b[1] == 254 => false,
    172 when b[1] >= 16 && b[1] <= 31 => false,
    192 when b[1] == 0 || b[1] == 168 || (b[1] == 88 && b[2] == 99) => false,
    198 when b[1] == 18 || b[1] == 19 || (b[1] == 51 && b[2] == 100) => false,
    203 when b[1] == 0 && b[2] == 113 => false,
    _ => true,
  };
}

String pageText(String input, {required bool isHtml}) {
  var text = input;
  if (isHtml) {
    final root = html.parse(input).body;
    if (root == null) throw _unreadable;
    for (final node in root.querySelectorAll(
      'script,style,iframe,object,embed,form,svg,template,noscript,nav,footer,[hidden],[inert],[aria-hidden=true]',
    )) {
      node.remove();
    }
    for (final node in root.querySelectorAll('[style]')) {
      final style = node.attributes['style']!.toLowerCase().replaceAll(
        RegExp(r'\s+'),
        '',
      );
      if (style.contains('display:none') ||
          style.contains('visibility:hidden')) {
        node.remove();
      }
    }
    // 单元格和段落不能直接相连，否则两个数字可能拼成一个错误日期。
    final article = root.querySelector('article,main') ?? root;
    for (final node in article.querySelectorAll(
      'p,div,li,tr,td,th,h1,h2,h3,h4,h5,h6,br,section',
    )) {
      node.append(Text(' '));
    }
    text = article.text;
  }
  final cleaned = text
      .replaceAll(RegExp(r'[\s\x00-\x1f\u202a-\u202e\u2066-\u2069]+'), ' ')
      .trim();
  if (cleaned.isEmpty) throw _unreadable;
  return String.fromCharCodes(cleaned.runes.take(32000));
}

/// 独立短连接。固定已检查的 IP，同时用原域名做 TLS 握手与证书校验。
/// 不走模型连接、不带凭据、不执行脚本。重定向一律先断开，重新检查目标地址、隐私和请求预算。
class PublicPageReader {
  HttpClient? _client;
  int _generation = 0;

  void close() {
    _generation++;
    _client?.close(force: true);
    _client = null;
  }

  Future<String> read(
    SearchSource source,
    bool Function() active, {
    void Function()? beforeSend,
    Future<bool> Function(SearchSource target)? approveRedirect,
    void Function(Uri)? onRead,
  }) async {
    final generation = ++_generation;
    bool live() => _generation == generation && active();
    var target = source;
    final seen = <Uri>{};
    try {
      while (live()) {
        final uri = target.uri.removeFragment();
        if (SearchSource.read(target.toJson()) == null || !seen.add(uri)) {
          throw _unreadable;
        }
        if (seen.length > 1 &&
            (seen.length > 2 ||
                approveRedirect == null ||
                !await approveRedirect(target) ||
                !live())) {
          throw _unreadable;
        }
        final result = await _readOne(
          uri,
          live,
          beforeSend,
        ).timeout(const Duration(seconds: 20));
        if (!live()) throw _unreadable;
        if (result.page case final String page) {
          onRead?.call(uri);
          return page;
        }
        target = SearchSource(source.title, result.redirect!);
      }
      throw _unreadable;
    } finally {
      if (_generation == generation) close();
    }
  }

  Future<({String? page, Uri? redirect})> _readOne(
    Uri uri,
    bool Function() active,
    void Function()? beforeSend,
  ) async {
    final addresses = await InternetAddress.lookup(
      uri.host,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 5));
    if (!active() || addresses.isEmpty || !addresses.every(publicPageAddress)) {
      throw _unreadable;
    }
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 8)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (url, proxy, port) async {
        if (!active() ||
            url.host != uri.host ||
            url.scheme != 'https' ||
            url.port != 443 ||
            proxy != null) {
          throw _unreadable;
        }
        final task = await Socket.startConnect(addresses.first, 443);
        Socket? raw;
        final secure = task.socket.then((socket) {
          raw = socket;
          if (!active()) {
            socket.destroy();
            throw _unreadable;
          }
          return SecureSocket.secure(socket, host: uri.host);
        });
        return ConnectionTask.fromSocket(secure, () {
          task.cancel();
          raw?.destroy();
        });
      };
    _client = client;
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'text/html, text/plain');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (!active()) throw _unreadable;
      beforeSend?.call();
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (!active()) throw _unreadable;
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null ||
            location.length > 2048 ||
            location.contains('\\')) {
          throw _unreadable;
        }
        return (page: null, redirect: uri.resolve(location).removeFragment());
      }
      final type = response.headers.contentType;
      final mime = type?.mimeType;
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      if (response.statusCode != 200 ||
          (encoding != null && encoding.toLowerCase() != 'identity') ||
          !const {
            null,
            'utf-8',
            'utf8',
            'us-ascii',
          }.contains(type?.charset?.toLowerCase()) ||
          response.contentLength > _maxBytes ||
          (mime != 'text/html' && mime != 'text/plain')) {
        throw _unreadable;
      }
      final bytes = <int>[];
      await for (final part in response.timeout(const Duration(seconds: 5))) {
        if (!active() || bytes.length + part.length > _maxBytes) {
          throw _unreadable;
        }
        bytes.addAll(part);
      }
      return (
        page: pageText(utf8.decode(bytes), isHtml: mime == 'text/html'),
        redirect: null,
      );
    } finally {
      client.close(force: true);
      if (_client == client) _client = null;
    }
  }
}
