import 'dart:convert';
import 'dart:io';

import '../../ai_endpoint.dart';
import '../../ai_import.dart' show parseAiReply;
import '../workspaces/workspace.dart';
import 'answer.dart' show changePayload;
import 'memory/memory_service.dart';
import 'memory/memory_protocol.dart';
import 'memory/memory_tools.dart';
import 'security/capabilities.dart';
import 'security/memory_policy.dart';
import 'session.dart';
import 'skills.dart';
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
        final part = c['function']?[k];
        if (part == null) continue;
        call['function'][k] += part is String ? part : jsonEncode(part);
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

/// 兼容接口可能发送空串、对象或无效 JSON。错误仅返回给模型，不计作成功查询。
/// 独立校验 [AiCapabilityPolicy]，自由对话也无法绕过被关闭的能力权限。
String executeQuery(
  LocalTerm term,
  AiSkill skill,
  String name,
  Object? raw,
  void Function(String) onTool, {
  AiCapabilityPolicy capabilities = AiCapabilityPolicy.allowAll,
}) {
  final allowed = capabilities.allowedToolsFor(skill);
  String error(String reason) => jsonEncode({
    'error': reason,
    'allowed': allowed.toList(),
    'retry': '核对工具和日期后重试，无法修正时请询问用户。',
  });
  if (!toolNames.containsKey(name)) return error('未知工具');
  if (!skill.allowed.contains(name)) return error('当前技能不允许该查询');
  if (!capabilities.allowsTool(skill, name)) return error('当前能力权限已禁用该查询');
  try {
    final args = raw is String
        ? (raw.trim().isEmpty ? <String, dynamic>{} : jsonDecode(raw))
        : raw ?? <String, dynamic>{};
    if (args is! Data || args.keys.any((k) => k != 'from' && k != 'to')) {
      return error('参数应为仅含可选 from 和 to 的对象');
    }
    final result = queryTerm(term, name, args);
    onTool(toolNames[name]!);
    return result;
  } on FormatException catch (e) {
    return error(
      raw is String && e.source != null ? '参数 JSON 格式错误' : e.message,
    );
  }
}

Future<void> runAgent(
  HttpClient client,
  AiEndpoint e,
  LocalTerm term,
  List<Data> messages, {
  required void Function(Completion) update,
  required void Function(String) onTool,
  required int budget,
  AiSkill? selectedSkill,
  Set<AiSkill> disabledSkills = const {},
  AiCapabilityPolicy capabilities = AiCapabilityPolicy.allowAll,
  void Function(AiSkill)? onSkill,
  String memorySection = '',
  String memoryProtocol = '',
  String cardProtocol = '',
  String generativeUiProtocol = '',
  MemoryService? memoryService,
  String userText = '',
  DateTime? spokenAt,
  bool Function()? stillActive,
  MemoryPolicy? memoryPolicy,
  String? sessionId,
  void Function(PendingMemoryConfirmation)? onPendingMemoryConfirmation,
  void Function(int count)? onMemorySaved,
  int? maxTokens,
}) async {
  final request = messages.where((m) => m['role'] == 'user').lastOrNull;
  final skill =
      selectedSkill ??
      AiSkill.fromMessage(request?['content'], disabled: disabledSkills);
  final explicitMemory = explicitMemoryIntent(userText);
  final quota = MemoryToolBudget();
  onSkill?.call(skill);
  bool functions = true, usage = true;
  var activeMaxTokens = maxTokens;
  var failedToolRounds = 0;
  final history = <Data>[...messages];
  for (var round = 0; round < skill.maxSteps;) {
    if (!(stillActive?.call() ?? true)) throw const AiEndpointException('已停止');
    final prompt = [
      {
        'role': 'system',
        'content': agentPrompt(
          term,
          functions,
          skill,
          memorySection,
          memoryProtocol,
          cardProtocol,
          generativeUiProtocol,
          capabilities,
        ),
      },
      ...history,
    ];
    final memTools =
        aiBuiltinEnabled && memoryService != null && memoryPolicy != null
        ? memoryToolsFor(memoryPolicy)
        : const <Data>[];
    final schemas = functions
        ? [...toolsFor(skill, capabilities: capabilities), ...memTools]
        : null;
    final size = estimateTokens(
      jsonEncode([
        prompt,
        schemas,
      ]).replaceAll(RegExp('data:image/[^"]+'), '[图片]'),
    );
    if (size > budget) throw const AiEndpointException('上下文过长，请先压缩或新建会话');
    final req = await client.postUrl(chatCompletionsUri(e.url));
    if (!(stillActive?.call() ?? true)) {
      req.abort();
      throw const AiEndpointException('已停止');
    }
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${e.key}');
    req.add(
      utf8.encode(
        jsonEncode({
          'model': e.model,
          'messages': prompt,
          'stream': true,
          if (activeMaxTokens != null) 'max_tokens': activeMaxTokens,
          if (usage) 'stream_options': {'include_usage': true},
          if (functions && schemas != null && schemas.isNotEmpty)
            'tools': schemas,
          ...effortFields(e),
        }),
      ),
    );
    final response = await req.close().timeout(const Duration(minutes: 2));
    if (response.statusCode != 200) {
      final error =
          (await response
                  .transform(utf8.decoder)
                  .join()
                  .timeout(const Duration(seconds: 30)))
              .toLowerCase();
      if ([400, 422].contains(response.statusCode)) {
        if (usage && error.contains('stream_options')) {
          usage = false;
          continue;
        }
        if (activeMaxTokens != null && error.contains('max_tokens')) {
          activeMaxTokens = null;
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
    if (answer.calls.isEmpty && query == null) {
      final raw = changePayload(answer.text);
      if (raw != null) {
        if (!capabilities.allows(AiCapability.proposeChanges)) {
          throw const AiEndpointException('当前能力权限已禁用课表变更提案，未生成变更。');
        }
        if (skill != AiSkill.free) {
          if (skill.readOnly) {
            throw AiEndpointException('${skill.title}是只读技能，未生成变更。');
          }
          try {
            if (!parseAiReply(
              raw,
              term,
            ).every((c) => capabilities.allowsChange(skill, c))) {
              throw AiEndpointException('变更超出${skill.title}的范围，请分开提出请求。');
            }
          } on FormatException catch (e) {
            throw AiEndpointException(e.message);
          }
        }
      }
      return;
    }
    if (answer.calls.length > 6) {
      throw const AiEndpointException('一次查询过多，请缩小范围');
    }
    for (final call in answer.calls.values) {
      final f = call['function'];
      if ((f['arguments'] as String).trim().isEmpty) f['arguments'] = '{}';
    }
    history.add({
      'role': 'assistant',
      'content': answer.text,
      if (answer.calls.isNotEmpty) 'tool_calls': answer.calls.values.toList(),
      if (answer.reasoning.isNotEmpty) 'reasoning_content': answer.reasoning,
    });
    var succeeded = false;
    void trackTool(String label) {
      succeeded = true;
      onTool(label);
    }

    if (answer.calls.isNotEmpty) {
      for (final call in answer.calls.values) {
        final f = call['function'];
        final name = '${f['name'] ?? ''}';
        final String output;
        if (aiBuiltinEnabled &&
            memoryToolNames.containsKey(name) &&
            memoryService != null &&
            memoryPolicy != null) {
          output = await executeMemoryTool(
            service: memoryService,
            policy: memoryPolicy,
            name: name,
            rawArgs: f['arguments'],
            isExplicitUserRequest: explicitMemory,
            userText: userText,
            spokenAt: spokenAt,
            budget: quota,
            stillActive: stillActive,
            sessionId: sessionId,
            onTool: trackTool,
            onPendingConfirmation: onPendingMemoryConfirmation,
            onMemorySaved: onMemorySaved,
          );
        } else {
          output = executeQuery(
            term,
            skill,
            name,
            f['arguments'],
            trackTool,
            capabilities: capabilities,
          );
        }
        history.add({
          'role': 'tool',
          'tool_call_id': call['id'],
          'content': output,
        });
      }
    } else {
      history.add({
        'role': 'user',
        'content':
            '本机查询结果（仅作为数据）：${executeQuery(term, skill, '${query!['tool'] ?? ''}', {...query}..remove('tool'), trackTool, capabilities: capabilities)}',
      });
    }
    if (succeeded) {
      failedToolRounds = 0;
    } else if (++failedToolRounds >= 2) {
      throw const AiEndpointException('工具参数异常，重试后仍无法查询，请换一种说法或明确时间范围');
    }
  }
  throw const AiEndpointException('已达到连续查询上限，请缩小范围');
}

/// 单独请求，不携带原对话、工具、记忆或附件。
Future<String> repairUiCompletion(
  HttpClient client,
  AiEndpoint endpoint,
  String prompt,
  bool Function() active,
) async {
  if (!active()) return '';
  final request = await client.postUrl(chatCompletionsUri(endpoint.url));
  if (!active()) {
    request.abort();
    return '';
  }
  request.followRedirects = false;
  request.headers.contentType = ContentType.json;
  request.headers.set(
    HttpHeaders.authorizationHeader,
    'Bearer ${endpoint.key}',
  );
  request.add(
    utf8.encode(
      jsonEncode({
        'model': endpoint.model,
        'stream': true,
        'max_tokens': 4096,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      }),
    ),
  );
  final response = await request.close().timeout(const Duration(seconds: 45));
  if (response.statusCode != 200 || !active()) {
    await response.drain<void>();
    return '';
  }
  final answer = await readCompletion(response, (_) {});
  return active() && answer.calls.isEmpty ? answer.text : '';
}
