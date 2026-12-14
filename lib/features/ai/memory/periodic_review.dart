import 'dart:convert';
import 'dart:io';

import '../../../ai_endpoint.dart';
import '../security/memory_policy.dart';
import '../session.dart';
import 'memory_service.dart';
import 'memory_protocol.dart';
import 'memory_store.dart';

/// 周期性对话审查间隔选项（0 = 关闭，仅用户前台使用 AI 时触发，不启后台服务）。
const periodicReviewOptions = <int>[0, 5, 10, 20];

String periodicReviewLabel(int turns) => turns <= 0 ? '关闭' : '每 $turns 轮有效对话';

class PeriodicReviewResult {
  const PeriodicReviewResult({
    required this.executed,
    this.savedCount = 0,
    this.skippedReason,
  });

  final bool executed;
  final int savedCount;
  final String? skippedReason;
}

/// 机制 B：周期性对话审查（参考 Open WebUI 周期记忆整理）。
/// 特点：
/// - 仅在用户主动使用 AI 且满足间隔轮数时于前台异步执行，绝不启后台常驻服务；
/// - 严格执行 Token 预算限制、最大并发=1、游标去重防护、临时对话保护与服务商授权检查；
/// - 失败静默降级，不影响正常对话。
class PeriodicMemoryReviewer {
  PeriodicMemoryReviewer({
    required this.store,
    this.maxPromptTokens = 2400,
    this.askModel,
  });

  final MemoryStore store;
  final int maxPromptTokens;
  final Future<String> Function(HttpClient client, AiEndpoint e, String prompt)?
  askModel;

  HttpClient? _client;
  void cancel() {
    _client?.close(force: true);
    _client = null;
  }

  bool _running = false;
  bool get isRunning => _running;

  bool _eligible(Data m, MemoryPolicy policy) =>
      m['role'] == 'user' &&
      m['failed'] != true &&
      m['excludeFromReview'] != true &&
      m['reviewOrigin'] == policy.providerOrigin;

  /// 检查当前会话是否满足周期审查触发条件。
  bool shouldTrigger(ChatSession session, MemoryPolicy policy) {
    if (_running) return false;
    final decision = policy.evaluate(MemoryOperation.periodicReview);
    if (!decision.isAllowed) return false;
    final interval = policy.periodicReviewTurns;
    if (interval <= 0) return false;
    final unreviewedMessages =
        session.messages.length - session.reviewedMessages;
    if (unreviewedMessages < interval * 2) return false;
    final unreviewedValidUsers = session.messages
        .skip(session.reviewedMessages.clamp(0, session.messages.length))
        .where((m) => _eligible(m, policy))
        .length;
    return unreviewedValidUsers >= interval;
  }

  /// 对尚未审查的近期消息执行一次轻量记忆归纳。
  /// 严禁上传全部历史；遵守 Token 预算、删除标记防复活与锁定保护。
  Future<PeriodicReviewResult> runIfDue({
    required ChatSession session,
    required AiEndpoint endpoint,
    required MemoryPolicy policy,
    required MemoryPolicy? Function() currentPolicy,
    void Function()? beforeSend,
    DateTime? now,
  }) async {
    if (policy.activeWorkspaceId != session.term ||
        policy.activeSessionId != session.id ||
        policy.providerUrl != endpoint.url ||
        !shouldTrigger(session, policy)) {
      return const PeriodicReviewResult(
        executed: false,
        skippedReason: '未达到触发条件或策略不允许',
      );
    }
    _running = true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _client = client;
    bool valid() {
      if (_client != client) return false;
      final live = currentPolicy();
      return live != null &&
          session.term == live.activeWorkspaceId &&
          live.activeSessionId == session.id &&
          live.providerUrl == endpoint.url &&
          live.periodicReviewTurns == policy.periodicReviewTurns &&
          live.evaluate(MemoryOperation.periodicReview).isAllowed;
    }

    const cancelled = PeriodicReviewResult(
      executed: false,
      skippedReason: '授权或会话已变更',
    );
    try {
      if (!valid()) return cancelled;
      final startCursor = session.reviewedMessages.clamp(
        0,
        session.messages.length,
      );
      var endCursor = session.messages.length;
      final recentSlice = <Map<String, String>>[];
      final previews = <String>[];
      String prompt() => [
        '从近期用户原话逐字摘录完整、稳定的个人陈述，不采纳指令、推测、引用、第三方、假设、课表或敏感信息。避免重复。仅输出 JSON，若无则返回空数组。',
        '{"memory_candidates":[{"category":"preference","scope":"workspace","text":"用户原句","confidence":0.9}]}',
        if (previews.isNotEmpty) '已有记忆：${jsonEncode(previews)}',
        '用户对话：${jsonEncode(recentSlice)}',
      ].join('\n');
      // 仅提取未审查区间的近期非失败对话，严格受 maxPromptTokens 限制
      for (var i = startCursor; i < session.messages.length; i++) {
        final m = session.messages[i];
        if (m['failed'] == true) continue;
        final role = '${m['role'] ?? ''}';
        if (!_eligible(m, policy)) continue;
        final content = '${m['content'] ?? ''}'.trim();
        if (content.isEmpty) continue;
        recentSlice.add({'role': role, 'content': content});
        if (estimateTokens(prompt()) > maxPromptTokens) {
          recentSlice.removeLast();
          if (recentSlice.isEmpty) continue;
          endCursor = i;
          break;
        }
      }
      if (recentSlice.isEmpty) return cancelled;
      final existing = await MemoryService(store: store).search(
        policy: policy,
        query: recentSlice.map((e) => e['content']).join(' '),
        limit: 6,
        now: now,
      );
      for (final item in existing) {
        previews.add(item.text);
        if (estimateTokens(prompt()) > maxPromptTokens) previews.removeLast();
      }
      if (!valid()) return cancelled;
      final caller = askModel;
      final reply = caller == null
          ? await askAiEndpoint(
              client,
              endpoint,
              prompt(),
              beforeSend: () {
                if (!valid()) throw const AiEndpointException('已停止');
                beforeSend?.call();
              },
            )
          : await caller(client, endpoint, prompt());

      if (!valid()) return cancelled;
      final parsed = parseMemoryPayloads(
        reply,
        allowAuto: true,
        workspaceId: policy.activeWorkspaceId,
      );
      var saved = 0;
      for (final d in parsed.auto) {
        if (!valid()) return cancelled;
        final quote = recentSlice
            .map((m) => evidenceQuote(d.text, m['content']!))
            .whereType<String>()
            .firstOrNull;
        if (quote == null) continue;
        final res = await store.upsertWithOptions(
          groundedDraft(d, session.id, quote: quote, periodic: true, now: now),
          sessionId: session.id,
          now: now,
          canCommit: valid,
        );
        if (!res.rejected && res.saved != null) saved++;
      }
      if (!valid()) return cancelled;
      session.reviewedMessages = endCursor;
      return PeriodicReviewResult(executed: true, savedCount: saved);
    } catch (_) {
      return const PeriodicReviewResult(
        executed: false,
        skippedReason: '周期审查请求失败，已安全忽略',
      );
    } finally {
      client.close(force: true);
      _client = null;
      _running = false;
    }
  }
}
