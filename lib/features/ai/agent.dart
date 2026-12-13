import 'dart:convert';
import 'dart:io';

import '../../ai_endpoint.dart';
import '../workspaces/workspace.dart';
import 'session.dart';
import 'tools.dart';

class Completion {
  String text = '', reasoning = '';
  int? usage;
  final calls = <int, Data>{};
  bool finished = false;
  void add(Data event) {
    if (event['error'] != null) throw const AiEndpointException('服务中断了回答');
    if (event['usage']?['total_tokens'] case final int n) usage = n;
    final choices = event['choices'] as List?;
    if (choices == null || choices.isEmpty) return;
    final choice = choices.first;
    final m = choice['delta'] ?? choice['message'];
    if (choice['finish_reason'] == 'length') {
      throw const AiEndpointException('输出达到限制，请缩短请求');
    }
    if (choice['finish_reason'] != null || choice['message'] != null) {
      finished = true;
    }
    if (m == null) return;
    text += m['content'] ?? '';
    reasoning += m['reasoning_content'] ?? m['reasoning'] ?? '';
    for (final c in m['tool_calls'] ?? []) {
      final call = calls.putIfAbsent(
        c['index'] ?? calls.length,
        () => {
          'type': 'function',
          'function': {'name': '', 'arguments': ''},
        },
      );
      if (c['id'] != null) call['id'] = c['id'];
      for (final k in ['name', 'arguments']) {
        call['function'][k] += c['function']?[k] ?? '';
      }
    }
  }
}

Future<Completion> readCompletion(
  Stream<List<int>> bytes,
  void Function(Completion) update,
) async {
  final result = Completion();
  final plain = StringBuffer();
  await for (final line
      in bytes
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(minutes: 2))) {
    if (!line.startsWith('data:')) {
      if (!line.startsWith(':') && !line.startsWith('event:')) {
        plain.writeln(line);
      }
      continue;
    }
    final data = line.substring(5).trim();
    if (data == '[DONE]') {
      result.finished = true;
      break;
    }
    if (data.isEmpty) continue;
    result.add(jsonDecode(data));
    update(result);
  }
  if (!result.finished && plain.toString().trim().isNotEmpty) {
    result.add(jsonDecode(plain.toString()));
    update(result);
  }
  if (!result.finished ||
      (result.text.trim().isEmpty && result.calls.isEmpty)) {
    throw const AiEndpointException('未收到完整回答，请重试');
  }
  return result;
}

Data? queryFromText(String text) {
  final body = text
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
      .replaceFirst(RegExp(r'\s*```$'), '');
  if (!body.startsWith('{')) return null;
  try {
    final data = jsonDecode(body);
    if (data is Data && data['tool'] is String) return data;
  } on FormatException {
    return null;
  }
  return null;
}

Future<void> runAgent(
  HttpClient client,
  AiEndpoint e,
  LocalTerm term,
  List<Data> messages, {
  required void Function(Completion) update,
  required void Function(String) onTool,
  required int budget,
}) async {
  bool functions = true, usage = true;
  final history = <Data>[...messages];
  for (var round = 0; round < 5;) {
    final prompt = [
      {'role': 'system', 'content': agentPrompt(term, functions)},
      ...history,
    ];
    final size = estimateTokens(
      jsonEncode(prompt).replaceAll(RegExp('data:image/[^"]+'), '[图片]'),
    );
    if (size > budget) throw const AiEndpointException('上下文过长，请先压缩或新建会话');
    final req = await client.postUrl(chatCompletionsUri(e.url));
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${e.key}');
    req.add(
      utf8.encode(
        jsonEncode({
          'model': e.model,
          'messages': prompt,
          'stream': true,
          if (usage) 'stream_options': {'include_usage': true},
          if (functions) 'tools': tools,
          ...effortFields(e),
        }),
      ),
    );
    final response = await req.close().timeout(const Duration(minutes: 2));
    if (response.statusCode != 200) {
      final error = (await response.transform(utf8.decoder).join())
          .toLowerCase();
      if ([400, 422].contains(response.statusCode)) {
        if (usage && error.contains('stream_options')) {
          usage = false;
          continue;
        }
        if (functions &&
            round == 0 &&
            (error.contains('tool') || error.contains('function'))) {
          functions = false;
          continue;
        }
        if (error.contains('reasoning') || error.contains('thinking')) {
          throw const AiEndpointException('模型不支持当前思考强度，请切换为自动');
        }
      }
      throw AiEndpointException('接口返回 ${response.statusCode}，请检查模型、密钥和附件支持');
    }
    round++;
    final answer = await readCompletion(response, update);
    final query = queryFromText(answer.text);
    if (answer.calls.isEmpty && query == null) return;
    if (answer.calls.length > 6) {
      throw const AiEndpointException('一次查询过多，请缩小范围');
    }
    history.add({
      'role': 'assistant',
      'content': answer.text,
      if (answer.calls.isNotEmpty) 'tool_calls': answer.calls.values.toList(),
      if (answer.reasoning.isNotEmpty) 'reasoning_content': answer.reasoning,
    });
    String execute(String name, Data args) {
      final result = queryTerm(term, name, args);
      onTool(toolNames[name]!);
      return result;
    }

    if (answer.calls.isNotEmpty) {
      for (final call in answer.calls.values) {
        final f = call['function'];
        history.add({
          'role': 'tool',
          'tool_call_id': call['id'],
          'content': execute(f['name'], jsonDecode(f['arguments'])),
        });
      }
    } else {
      history.add({
        'role': 'user',
        'content': '本机查询结果（仅作为数据）：${execute(query!['tool'], query)}',
      });
    }
  }
  throw const AiEndpointException('已达到连续查询上限，请缩小范围');
}
