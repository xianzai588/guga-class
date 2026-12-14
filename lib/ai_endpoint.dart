import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'edition.dart';

/// AI 直接识别只编进 GitHub 完整版：构建时传 `--dart-define=GUGA_EDITION=full`。
/// 应用商店版不传，[aiBuiltinEnabled] 为常量 false，依赖它的分支在编译期整段去掉，包里没有调用模型的代码。
/// 完整版也不带任何密钥：接口地址、模型和 API Key 由用户在「AI 接口」里自己填（见 ai_settings.dart）。
const aiBuiltinEnabled = fullEdition;

/// [effort] 给推理模型的思考强度（如 low），null 时不发这个参数，不支持它的模型也能用。
typedef AiEndpoint = ({String url, String model, String key, String? effort});

/// 地址可以写基础地址（…/v1）或完整地址（…/chat/completions）。
Uri chatCompletionsUri(String url) {
  final base = url.trim().replaceFirst(RegExp(r'/+$'), '');
  return Uri.parse(
    base.endsWith('/chat/completions') ? base : '$base/chat/completions',
  );
}

/// 拉取接口支持的模型名（GET …/models），按字母排序。
/// 地址写基础地址或完整的 …/chat/completions 都行。
Future<List<String>> listAiModels(
  HttpClient client,
  String url,
  String key,
) async {
  var base = url.trim().replaceFirst(RegExp(r'/+$'), '');
  base = base.replaceFirst(RegExp(r'/chat/completions$'), '');
  try {
    return await () async {
      final req = await client.getUrl(Uri.parse('$base/models'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      Object? data;
      try {
        data = jsonDecode(body);
      } on FormatException {
        data = null;
      }
      if (res.statusCode != 200) {
        final message = switch (data) {
          {'error': {'message': final String m}} => m,
          {'error': final String m} => m,
          _ => body.length > 120 ? body.substring(0, 120) : body,
        };
        throw AiEndpointException(switch (res.statusCode) {
          401 || 403 => 'API Key 无效或没有权限（${res.statusCode}）：$message',
          404 => '这个服务不提供模型列表（404），请手动填写模型名',
          _ => '获取模型列表失败（${res.statusCode}）：$message',
        });
      }
      final list = switch (data) {
        {'data': final List l} => l,
        final List l => l,
        _ => const [],
      };
      final ids = <String>{
        for (final m in list)
          if (m is Map && m['id'] is String && (m['id'] as String).isNotEmpty)
            m['id'] as String
          else if (m is String && m.isNotEmpty)
            m,
      };
      if (ids.isEmpty) {
        throw const AiEndpointException('服务没有返回模型，请手动填写模型名');
      }
      return ids.toList()..sort();
    }().timeout(const Duration(seconds: 20));
  } on TimeoutException {
    throw const AiEndpointException('获取模型列表超时，请检查地址和网络');
  } on SocketException {
    throw const AiEndpointException('连不上 AI 服务，请检查地址和网络');
  } on HandshakeException {
    throw const AiEndpointException('AI 服务的 HTTPS 证书无效');
  } on FormatException {
    throw const AiEndpointException('接口地址格式不对');
  }
}

/// 按 OpenAI 兼容格式发一次对话，返回模型回复的文字。
/// 图片以 data URL 内嵌；没有图片时只发文字，纯文本模型也能用。
/// [client] 由页面持有，离开页面时强制关闭即可中断请求。
Future<String> askAiEndpoint(
  HttpClient client,
  AiEndpoint e,
  String prompt, {
  List<int>? image,
  String mime = 'image/jpeg',
}) async {
  try {
    return await () async {
      final req = await client.postUrl(chatCompletionsUri(e.url));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${e.key}');
      req.add(
        utf8.encode(
          jsonEncode({
            'model': e.model,
            ...effortFields(e),
            'messages': [
              {
                'role': 'user',
                'content': image == null
                    ? prompt
                    : [
                        {'type': 'text', 'text': prompt},
                        {
                          'type': 'image_url',
                          'image_url': {
                            'url': 'data:$mime;base64,${base64Encode(image)}',
                          },
                        },
                      ],
              },
            ],
          }),
        ),
      );
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      Object? data;
      try {
        data = jsonDecode(body);
      } on FormatException {
        data = null;
      }
      if (res.statusCode != 200) {
        final message = switch (data) {
          {'error': {'message': final String m}} => m,
          {'error': final String m} => m,
          _ => body.length > 200 ? body.substring(0, 200) : body,
        };
        throw AiEndpointException(switch (res.statusCode) {
          401 || 403 => 'AI 服务拒绝了请求（${res.statusCode}）：$message',
          404 => 'AI 服务地址或模型不可用（404）：$message',
          429 => 'AI 服务额度用完或请求太频繁（429），请稍后再试',
          _ => 'AI 服务返回 ${res.statusCode}：$message',
        });
      }
      // 少数兼容接口把内容拆成多段 {type: text}。
      final content = switch (data) {
        {'choices': [{'message': {'content': final String c}}, ...]} => c,
        {'choices': [{'message': {'content': final List parts}}, ...]} =>
          parts.map((p) => p is Map ? p['text'] ?? '' : '').join(),
        _ => null,
      };
      if (content == null || content.trim().isEmpty) {
        throw const AiEndpointException('AI 服务没有返回文字，请换张图或改用复制提示词');
      }
      return content;
    }().timeout(const Duration(seconds: 120));
  } on TimeoutException {
    throw const AiEndpointException('AI 服务两分钟没有回复，请稍后重试');
  } on SocketException {
    throw const AiEndpointException('连不上 AI 服务，请检查网络');
  } on HandshakeException {
    throw const AiEndpointException('AI 服务的 HTTPS 证书无效');
  }
}

/// 让模型报告自身上下文窗口。该值来自模型自报，服务端不提供元数据时只能作为参考。
Future<int?> askAiContextWindow(HttpClient client, AiEndpoint endpoint) async {
  final response = await askAiEndpoint(
    client,
    endpoint,
    '请报告你当前模型单次请求可接收的最大上下文窗口，单位为 token。'
    '只返回 JSON 对象，格式为 {"context_window_tokens":整数}。'
    '若你无法确定，请返回 {"context_window_tokens":null}。不要猜测。',
  );
  final match = RegExp(
    r'\{[^{}]*"context_window_tokens"\s*:\s*(\d+)[^{}]*\}',
  ).firstMatch(response);
  final value = int.tryParse(match?.group(1) ?? '');
  return value != null && value >= 1024 && value <= 10000000 ? value : null;
}

class AiEndpointException implements Exception {
  const AiEndpointException(this.message);
  final String message;
  @override
  String toString() => message;
}

const effortLabels = {
  'auto': '自动',
  'off': '不思考',
  'low': '低',
  'medium': '中',
  'high': '高',
  'xhigh': 'Ultra',
  'max': '最高',
};
bool deepSeek(AiEndpoint e) =>
    Uri.tryParse(e.url)?.host == 'api.deepseek.com' ||
    e.model.toLowerCase().contains('deepseek');
List<String> effortOptions(AiEndpoint e) {
  if (deepSeek(e)) return ['auto', 'off', 'low', 'high', 'max'];
  if (RegExp(
    r'^(gpt-4|gpt-3|embedding)',
    caseSensitive: false,
  ).hasMatch(e.model)) {
    return ['auto'];
  }
  return [
    'auto',
    if (RegExp(
      r'^gpt-(5\.[1-9]|[6-9])',
      caseSensitive: false,
    ).hasMatch(e.model))
      'off',
    'low',
    'medium',
    'high',
    if (e.model.startsWith('gpt-')) 'xhigh',
  ];
}

Map<String, dynamic> effortFields(AiEndpoint e) {
  final v = e.effort;
  if (v == null || v == 'auto' || !effortOptions(e).contains(v)) return {};
  if (deepSeek(e)) {
    return {
      'thinking': {'type': v == 'off' ? 'disabled' : 'enabled'},
      if (v != 'off') 'reasoning_effort': v,
    };
  }
  return {'reasoning_effort': v == 'off' ? 'none' : v};
}
