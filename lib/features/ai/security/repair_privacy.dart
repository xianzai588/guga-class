import 'dart:convert';

import '../../../ai_endpoint.dart';
import '../model_adapter.dart';
import '../generative_ui/lang/handbook.dart' show gugaSyntax;
import '../memory/memory_filter.dart';
import '../memory/memory_model.dart';
import '../research.dart' show SearchPrivacy;
import 'memory_policy.dart';

/// 不能从混合来源的模型输出中可靠地反推某个字的出处。
enum RepairSource {
  story,
  attachment,
  context,
  search,
  remote,
  localTool,
  memoryProtocol,
}

class RepairDenied implements Exception {
  const RepairDenied();
}

/// 本轮只授权目标图的源码和本机诊断。接收端、用途及字段均封闭，
/// 即使扩展传输层也不能悄悄附带完整历史、附件或工具。
class RepairPrivacy {
  RepairPrivacy({
    required this.endpoint,
    this.adapter,
    required this.prompt,
    required this.workspace,
    required this.session,
    required this.current,
    this.sources = const {},
    this.recalled = const [],
    this.credentials = const {},
    this.protected,
    this.history = const [],
  });

  final AiEndpoint endpoint;
  final ModelAdapter? adapter;
  final String prompt, workspace, session;
  final MemoryPolicy? Function() current;
  final Set<RepairSource> sources;
  final List<MemoryItem> recalled;
  final Set<String> credentials;
  final SearchPrivacy? protected;
  final Iterable<String> history;

  bool permits(
    String serialized,
    AiEndpoint recipient,
    int maxTokens, {
    bool retry = false,
  }) {
    final policy = current();
    if (recipient != endpoint ||
        policy == null ||
        policy.providerUrl != endpoint.url ||
        policy.activeWorkspaceId != workspace ||
        policy.activeSessionId != session ||
        sources.isNotEmpty) {
      return false;
    }

    // 独立构造唯一授权的信封，按整个 JSON 对比，拒绝额外顶层字段、角色和嵌套数据。
    final expected = jsonEncode({
      'model': endpoint.model,
      'stream': true,
      if (!retry || adapter != null)
        for (final entry in effortFields(endpoint).entries)
          if (adapter?.offers(entry.key) ?? true) entry.key: entry.value,
      'max_tokens': maxTokens,
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
    });
    if (serialized != expected) return false;
    final body = jsonDecode(serialized) as Map;
    final content = body['messages'].single['content'] as String;
    if ({
          endpoint.key,
          ...credentials,
        }.any((s) => s.isNotEmpty && content.contains(s)) ||
        containsSensitiveMemory(content)) {
      return false;
    }

    // 固定手册与历史中出现相同语法词不会增加外发数据。完整载荷已经按上方逐字核对。
    var untrusted = content.replaceFirst(gugaSyntax, '');
    if (recalled.isNotEmpty) {
      if (!policy.evaluate(MemoryOperation.autoRecall).isAllowed) return false;
      for (final item in recalled) {
        if (!policy.canAccessScope(
          scope: item.scope.name,
          itemSessionId: item.sessionId,
          itemWorkspaceId: item.workspaceId,
        )) {
          return false;
        }
        // 已获同一接收方授权的值允许原样出现。没有授权给其他值或其他用途。
        untrusted = untrusted.replaceAll(item.text, '');
      }
    }
    final earlier = SearchPrivacy()..protectValues(history);
    return earlier.permits(untrusted) &&
        (protected?.permits(untrusted) ?? true);
  }
}
