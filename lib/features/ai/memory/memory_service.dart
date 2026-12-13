import '../security/memory_policy.dart';
import 'memory_filter.dart';
import 'memory_model.dart';
import 'memory_recall.dart';
import 'memory_store.dart';

class PendingMemoryConfirmation {
  const PendingMemoryConfirmation({
    required this.operation,
    required this.summary,
    required this.payload,
  });

  final String operation;
  final String summary;
  final Map<String, dynamic> payload;
}

class MemoryMutationOutcome {
  const MemoryMutationOutcome({
    required this.ok,
    required this.message,
    this.affectedIds = const [],
    this.requiresConfirmation = false,
    this.pendingConfirmation,
  });

  final bool ok;
  final String message;
  final List<String> affectedIds;
  final bool requiresConfirmation;
  final PendingMemoryConfirmation? pendingConfirmation;
}

/// 统一的本地记忆服务：所有模型工具、自动写入与管理操作均经由本服务 + [MemoryPolicy] 执行。
/// 模型绝不直接接触文件、加密密钥或权限配置。
class MemoryService {
  MemoryService({required this.store});

  final MemoryStore store;

  Future<List<MemoryItem>> search({
    required MemoryPolicy policy,
    required String query,
    String? pathPrefix,
    MemoryScope? scope,
    int limit = 8,
    DateTime? now,
  }) async {
    final decision = policy.evaluate(MemoryOperation.activeSearch);
    if (!decision.isAllowed) {
      throw MemoryStoreException(MemoryStoreStatus.ok, decision.reason);
    }
    final all = await store.load(now: now);
    return searchMemoriesWithOptionalEmbedding(
      all,
      query: query,
      policy: policy,
      pathPrefix: pathPrefix,
      scopeFilter: scope,
      limit: limit,
      now: now,
    );
  }

  Future<MemoryItem?> getById({
    required MemoryPolicy policy,
    required String id,
    DateTime? now,
  }) async {
    final decision = policy.evaluate(MemoryOperation.activeSearch);
    if (!decision.isAllowed) {
      throw MemoryStoreException(MemoryStoreStatus.ok, decision.reason);
    }
    final item = await store.getById(id, now: now);
    if (item == null) return null;
    if (!policy.canAccessScope(
      scope: item.scope.name,
      itemWorkspaceId: item.workspaceId,
      itemSessionId: item.sessionId,
    )) {
      return null;
    }
    return item;
  }

  Future<Map<String, int>> listPaths({
    required MemoryPolicy policy,
    MemoryScope? scope,
    DateTime? now,
  }) async {
    final decision = policy.evaluate(MemoryOperation.activeSearch);
    if (!decision.isAllowed) {
      throw MemoryStoreException(MemoryStoreStatus.ok, decision.reason);
    }
    final all = await store.load(now: now);
    final counts = <String, int>{};
    for (final m in all) {
      if (!policy.canAccessScope(
        scope: m.scope.name,
        itemWorkspaceId: m.workspaceId,
        itemSessionId: m.sessionId,
      )) {
        continue;
      }
      if (scope != null && m.scope != scope) continue;
      counts[m.path] = (counts[m.path] ?? 0) + 1;
    }
    return counts;
  }

  Future<List<MemoryItem>> readPath({
    required MemoryPolicy policy,
    required String path,
    MemoryScope? scope,
    DateTime? now,
  }) async {
    final decision = policy.evaluate(MemoryOperation.activeSearch);
    if (!decision.isAllowed) {
      throw MemoryStoreException(MemoryStoreStatus.ok, decision.reason);
    }
    final normalized = path.trim().toLowerCase();
    final all = await store.load(now: now);
    return [
      for (final m in all)
        if (policy.canAccessScope(
              scope: m.scope.name,
              itemWorkspaceId: m.workspaceId,
              itemSessionId: m.sessionId,
            ) &&
            (scope == null || m.scope == scope) &&
            (m.path == normalized || m.path.startsWith('$normalized/')))
          m,
    ];
  }

  /// 执行批量 `update_memory` 工具操作（支持 add / replace / move / remove / merge）。
  /// 任何涉及锁定记忆、大批量修改（>3 条）或在自动记忆关闭且非明确用户请求时，
  /// 均返回待确认结果而不是静默落盘。
  Future<MemoryMutationOutcome> applyToolOperations({
    required MemoryPolicy policy,
    required List<Map<String, dynamic>> operations,
    required bool isExplicitUserRequest,
    String? sessionId,
    DateTime? now,
  }) async {
    if (operations.isEmpty) {
      return const MemoryMutationOutcome(ok: false, message: '缺少操作列表');
    }
    if (operations.length > 16) {
      return const MemoryMutationOutcome(ok: false, message: '单次记忆操作数量超限');
    }
    final load = await store.loadDetailed(now: now);
    if (load.readOnlyProtected) {
      return const MemoryMutationOutcome(
        ok: false,
        message: '记忆库当前处于只读保护态，已阻止写入',
      );
    }

    // 预检是否触及锁定记忆或大批量操作
    final byId = {for (final m in load.items) m.id: m};
    var touchesLocked = false;
    for (final op in operations) {
      final id = op['id'] is String ? op['id'] as String : null;
      if (id != null && byId[id]?.locked == true) {
        touchesLocked = true;
      }
      if (op['ids'] is List) {
        for (final rawId in op['ids'] as List) {
          if (rawId is String && byId[rawId]?.locked == true) {
            touchesLocked = true;
          }
        }
      }
    }

    final decision = policy.evaluate(
      MemoryOperation.toolUpdate,
      isExplicitUserRequest: isExplicitUserRequest,
      touchesLocked: touchesLocked,
      affectedCount: operations.length,
    );
    if (decision.isDenied) {
      return MemoryMutationOutcome(ok: false, message: decision.reason);
    }
    if (decision.requiresConfirmation) {
      return MemoryMutationOutcome(
        ok: false,
        message: decision.reason,
        requiresConfirmation: true,
        pendingConfirmation: PendingMemoryConfirmation(
          operation: 'update_memory',
          summary: '待确认 ${operations.length} 项记忆变更',
          payload: {'operations': operations},
        ),
      );
    }

    final affected = <String>[];
    for (final rawOp in operations) {
      final action = rawOp['op'] is String
          ? (rawOp['op'] as String).trim().toLowerCase()
          : '';
      switch (action) {
        case 'add':
          final text = rawOp['text'] is String
              ? (rawOp['text'] as String).trim()
              : '';
          final cat = MemoryCategory.byName(rawOp['category'] as String?);
          if (text.isEmpty || cat == null || containsForbiddenMemory(text)) {
            continue;
          }
          final scope =
              MemoryScope.byName(rawOp['scope'] as String?) ??
              MemoryScope.global;
          final res = await store.upsert(
            MemoryDraft(
              category: cat,
              type: MemoryType.byName(rawOp['type'] as String?),
              path: rawOp['path'] is String ? rawOp['path'] as String : null,
              scope: scope,
              workspaceId: scope == MemoryScope.workspace
                  ? policy.activeWorkspaceId
                  : null,
              text: text,
              subject: rawOp['subject'] is String
                  ? rawOp['subject'] as String
                  : null,
              semanticKey: rawOp['key'] is String
                  ? rawOp['key'] as String
                  : null,
              qualifier: rawOp['qualifier'] is String
                  ? rawOp['qualifier'] as String
                  : null,
              source: isExplicitUserRequest
                  ? MemorySource.explicit
                  : MemorySource.auto,
              days: rawOp['days'] is int ? rawOp['days'] as int : null,
              reason: rawOp['reason'] is String
                  ? rawOp['reason'] as String
                  : null,
            ),
            sessionId: sessionId,
            now: now,
          );
          if (res.saved != null) affected.add(res.saved!.id);

        case 'replace':
          final id = rawOp['id'] is String ? rawOp['id'] as String : '';
          final text = rawOp['text'] is String
              ? (rawOp['text'] as String).trim()
              : '';
          final existing = byId[id];
          if (existing == null ||
              text.isEmpty ||
              containsForbiddenMemory(text)) {
            continue;
          }
          if (!policy.canAccessScope(
            scope: existing.scope.name,
            itemWorkspaceId: existing.workspaceId,
            itemSessionId: existing.sessionId,
          )) {
            continue;
          }
          final updated = await store.updateItem(
            existing.copyWith(
              text: text,
              category:
                  MemoryCategory.byName(rawOp['category'] as String?) ??
                  existing.category,
              path: rawOp['path'] is String ? rawOp['path'] as String : null,
            ),
            now: now,
            allowOverwriteLocked: false,
            reason: rawOp['reason'] is String
                ? rawOp['reason'] as String
                : 'AI 更新记忆',
          );
          affected.add(updated.id);

        case 'move':
          final id = rawOp['id'] is String ? rawOp['id'] as String : '';
          final newPath = rawOp['path'] is String
              ? (rawOp['path'] as String).trim()
              : '';
          final existing = byId[id];
          if (existing == null || newPath.isEmpty) continue;
          if (!policy.canAccessScope(
            scope: existing.scope.name,
            itemWorkspaceId: existing.workspaceId,
            itemSessionId: existing.sessionId,
          )) {
            continue;
          }
          final nextScope =
              MemoryScope.byName(rawOp['scope'] as String?) ?? existing.scope;
          final moved = await store.updateItem(
            existing.copyWith(
              path: newPath,
              scope: nextScope,
              workspaceId: nextScope == MemoryScope.workspace
                  ? policy.activeWorkspaceId
                  : null,
            ),
            now: now,
            allowOverwriteLocked: false,
            reason: '整理记忆路径',
          );
          affected.add(moved.id);

        case 'remove':
          final id = rawOp['id'] is String ? rawOp['id'] as String : '';
          final existing = byId[id];
          if (existing == null || existing.locked) continue;
          if (!policy.canAccessScope(
            scope: existing.scope.name,
            itemWorkspaceId: existing.workspaceId,
            itemSessionId: existing.sessionId,
          )) {
            continue;
          }
          await store.remove(id, now: now);
          affected.add(id);

        case 'merge':
          final rawIds = rawOp['ids'] is List ? rawOp['ids'] as List : const [];
          final ids = [
            for (final e in rawIds)
              if (e is String && byId[e] != null && !byId[e]!.locked) e,
          ];
          final text = rawOp['text'] is String
              ? (rawOp['text'] as String).trim()
              : '';
          if (ids.length < 2 ||
              text.isEmpty ||
              containsForbiddenMemory(text)) {
            continue;
          }
          final primary = byId[ids.first]!;
          final updated = await store.updateItem(
            primary.copyWith(text: text),
            now: now,
            allowOverwriteLocked: false,
            reason: '合并多条记忆',
          );
          await store.removeBatch(ids.skip(1), now: now);
          affected.add(updated.id);

        default:
          continue;
      }
    }

    return MemoryMutationOutcome(
      ok: true,
      message: affected.isEmpty ? '没有可应用的合法记忆变更' : '已更新 ${affected.length} 条记忆',
      affectedIds: affected,
    );
  }

  /// 执行 `forget_memory` 工具操作。删除全部记忆或锁定记忆一律要求确认。
  Future<MemoryMutationOutcome> forget({
    required MemoryPolicy policy,
    String? id,
    String? query,
    bool deleteAll = false,
    required bool isExplicitUserRequest,
    DateTime? now,
  }) async {
    if (deleteAll) {
      return const MemoryMutationOutcome(
        ok: false,
        message: '清空全部记忆需要用户明确确认',
        requiresConfirmation: true,
        pendingConfirmation: PendingMemoryConfirmation(
          operation: 'forget_all',
          summary: '清空全部长期记忆',
          payload: {'deleteAll': true},
        ),
      );
    }

    final load = await store.loadDetailed(now: now);
    if (load.readOnlyProtected) {
      return const MemoryMutationOutcome(
        ok: false,
        message: '记忆库当前处于只读保护态',
      );
    }

    final targets = <MemoryItem>[];
    if (id != null && id.trim().isNotEmpty) {
      for (final m in load.items) {
        if (m.id == id.trim() &&
            policy.canAccessScope(
              scope: m.scope.name,
              itemWorkspaceId: m.workspaceId,
              itemSessionId: m.sessionId,
            )) {
          targets.add(m);
        }
      }
    } else if (query != null && query.trim().isNotEmpty) {
      final matched = await searchMemoriesWithOptionalEmbedding(
        load.items,
        query: query,
        policy: policy,
        limit: 5,
        minScore: 0.8,
        now: now,
      );
      targets.addAll(matched);
    }

    if (targets.isEmpty) {
      return const MemoryMutationOutcome(ok: true, message: '未找到匹配的记忆');
    }

    final touchesLocked = targets.any((m) => m.locked);
    final decision = policy.evaluate(
      MemoryOperation.toolForget,
      isExplicitUserRequest: isExplicitUserRequest,
      touchesLocked: touchesLocked,
      affectedCount: targets.length,
    );
    if (decision.isDenied) {
      return MemoryMutationOutcome(ok: false, message: decision.reason);
    }
    if (decision.requiresConfirmation) {
      return MemoryMutationOutcome(
        ok: false,
        message: decision.reason,
        requiresConfirmation: true,
        pendingConfirmation: PendingMemoryConfirmation(
          operation: 'forget_memory',
          summary: '待确认遗忘 ${targets.length} 条记忆',
          payload: {
            'ids': [for (final m in targets) m.id],
          },
        ),
      );
    }

    final ids = [for (final m in targets) m.id];
    await store.removeBatch(ids, now: now);
    return MemoryMutationOutcome(
      ok: true,
      message: '已遗忘 ${ids.length} 条记忆',
      affectedIds: ids,
    );
  }
}
