import '../security/memory_policy.dart';
import 'memory_filter.dart';
import 'memory_protocol.dart';
import 'memory_model.dart';
import 'memory_recall.dart';
import 'memory_store.dart';

class PendingMemoryConfirmation {
  PendingMemoryConfirmation._(
    this._store,
    this._policy,
    this._revisions,
    this._reviewAfter,
    this._changes,
    this.summary,
    DateTime now,
  ) : expires = now.add(const Duration(minutes: 5));
  final MemoryStore _store;
  final MemoryPolicy _policy;
  final Map<String, int> _revisions;
  final int _reviewAfter;
  final Map<String, MemoryItem?> _changes;
  final String summary;
  final DateTime expires;
  bool _used = false;
  void reject() => _used = true;
}

class MemoryMutationOutcome {
  const MemoryMutationOutcome({
    required this.ok,
    required this.message,
    this.affectedIds = const [],
    this.savedCount = 0,
    this.requiresConfirmation = false,
    this.pendingConfirmation,
  });

  final bool ok;
  final String message;
  final List<String> affectedIds;
  final int savedCount;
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

  static const invalid = MemoryMutationOutcome(
    ok: false,
    message: '操作无效、已过期或超出记忆权限',
  );

  Future<MemoryMutationOutcome> confirm(
    PendingMemoryConfirmation pending, {
    required MemoryPolicy policy,
    DateTime? now,
    bool Function()? stillActive,
  }) async {
    if (pending._used || pending._store != store) return invalid;
    pending._used = true;
    final original = pending._policy;
    bool valid() =>
        (stillActive?.call() ?? true) &&
        (now ?? DateTime.now()).isBefore(pending.expires) &&
        original.activeSessionId == policy.activeSessionId &&
        original.activeWorkspaceId == policy.activeWorkspaceId &&
        original.providerUrl == policy.providerUrl &&
        policy.evaluate(MemoryOperation.explicitWrite).isAllowed;
    if (!valid()) return invalid;
    final ok = await store.commitPreview(
      revisions: pending._revisions,
      reviewAfter: pending._reviewAfter,
      changes: pending._changes,
      canCommit: valid,
      now: now,
    );
    if (!ok) return invalid;
    final saved = pending._changes.values.where((v) => v != null).length;
    return MemoryMutationOutcome(
      ok: true,
      message: '已更新 ${pending._changes.length} 条记忆',
      affectedIds: pending._changes.keys.toList(),
      savedCount: saved,
    );
  }

  Future<MemoryMutationOutcome> applyToolOperations({
    required MemoryPolicy policy,
    required List<Map<String, dynamic>> operations,
    String userText = '',
    DateTime? spokenAt,
    bool Function()? stillActive,
    bool deleteAll = false,
    bool requireConfirmation = false,
    required bool isExplicitUserRequest,
    String? sessionId,
    DateTime? now,
  }) async {
    if (operations.length > 16 ||
        !policy.evaluate(MemoryOperation.explicitWrite).isAllowed) {
      return invalid;
    }
    final load = await store.loadDetailed(now: now);
    if (load.readOnlyProtected) return invalid;
    final clock = now ?? DateTime.now();
    bool visible(MemoryItem m) => policy.canAccessScope(
      scope: m.scope.name,
      itemWorkspaceId: m.workspaceId,
      itemSessionId: m.sessionId,
    );
    final before = {
      for (final m in load.items)
        if (visible(m)) m.id: m,
    };
    final next = {...before};
    final sid = policy.activeSessionId ?? sessionId;
    bool ask = requireConfirmation || deleteAll;
    if (deleteAll) next.clear();
    for (final op in operations) {
      final action = op['op'];
      final text = op['text'] is String ? (op['text'] as String).trim() : '';
      final path = op['path'] as String?;
      if (path != null &&
          (path.trim().isEmpty ||
              path.length > 80 ||
              containsForbiddenMemory(path))) {
        return invalid;
      }
      if (action != 'move' &&
          action != 'remove' &&
          (text.isEmpty || containsForbiddenMemory(text))) {
        return invalid;
      }
      if (action == 'add') {
        final category = MemoryCategory.byName(op['category'] as String?);
        final scope = MemoryScope.byName((op['scope'] ?? 'global') as String);
        if (category == null ||
            scope == null ||
            !policy.canAccessScope(
              scope: scope.name,
              itemWorkspaceId: policy.activeWorkspaceId,
              itemSessionId: sid,
            )) {
          return invalid;
        }
        final quote =
            !isExplicitUserRequest &&
                policy.evaluate(MemoryOperation.autoWrite).isAllowed
            ? evidenceQuote(text, userText, spokenAt: spokenAt ?? clock)
            : null;
        final auto = quote != null;
        if (!auto && !isExplicitUserRequest) ask = true;
        if (userText.isNotEmpty) {
          final withinScope = withinMemoryRequest(
            scope,
            userText,
            days: op['days'] as int?,
          );
          final manualMatch =
              !isExplicitUserRequest ||
              (explicitMemoryText(
                        text,
                        userText,
                        spokenAt: spokenAt ?? clock,
                      ) ==
                      text &&
                  (path == null || userText.contains(path)));
          if (!withinScope || !manualMatch) ask = true;
        }
        final draft = MemoryDraft(
          category: category,
          type: MemoryType.byName(op['type'] as String?),
          scope: scope,
          workspaceId: scope == MemoryScope.workspace
              ? policy.activeWorkspaceId
              : null,
          text: text,
          path: path,
          days: op['days'] as int?,
          evidence: auto
              ? MemoryEvidence(
                  sessionId: sid,
                  quote: quote,
                  timestamp: (spokenAt ?? clock).millisecondsSinceEpoch,
                )
              : null,
          source: auto ? MemorySource.auto : MemorySource.explicit,
        );
        final result = consolidateMemory(
          next.values.toList(),
          draft,
          sessionId: sid,
          now: clock,
          tombstones: load.tombstones,
          reviewAfter: load.reviewAfter,
          allowOverwriteLocked: true,
        );
        final saved = result.saved;
        if (saved == null || !visible(saved)) return invalid;
        if (result.previous?.locked == true) ask = true;
        next[saved.id] = saved;
        continue;
      }
      // 对已有条目的直接编辑、删除与合并必须展示实际差异。
      ask = true;
      final ids = action == 'merge' ? op['ids'] : [op['id']];
      if (ids is! List ||
          ids.isEmpty ||
          ids.length > 16 ||
          ids.toSet().length != ids.length ||
          ids.any((id) => !next.containsKey(id))) {
        return invalid;
      }
      final item = next[ids.first]!;
      switch (action) {
        case 'remove':
          next.remove(item.id);
        case 'move':
          if (path == null) return invalid;
          final scope = MemoryScope.byName(
            (op['scope'] ?? item.scope.name) as String,
          );
          if (scope == null) return invalid;
          final moved = item.copyWith(
            path: path,
            scope: scope,
            workspaceId: scope == MemoryScope.workspace
                ? policy.activeWorkspaceId
                : null,
            sessionId: sid,
            revision: item.revision + 1,
            updated: clock.millisecondsSinceEpoch,
          );
          if (!visible(moved)) return invalid;
          next[item.id] = moved;
        case 'merge':
        case 'replace':
          if (action == 'merge') {
            if (ids.length < 2 ||
                ids.any((id) => next[id]!.scope != item.scope)) {
              return invalid;
            }
            for (final id in ids.skip(1)) {
              next.remove(id);
            }
          }
          next[item.id] = item.withNextRevision(
            text: text,
            path: path,
            category: MemoryCategory.byName(op['category'] as String?),
            source: MemorySource.explicit,
            evidence: MemoryEvidence(
              sessionId: sid,
              timestamp: clock.millisecondsSinceEpoch,
            ),
            updatedAt: clock.millisecondsSinceEpoch,
          );
        default:
          return invalid;
      }
    }
    final changes = <String, MemoryItem?>{
      for (final id in {...before.keys, ...next.keys})
        if (before[id] != next[id]) id: next[id],
    };
    if (changes.isEmpty) return invalid;
    final summary = [
      if (deleteAll) '清空当前可访问的全部记忆（含全局）',
      for (final id in changes.keys)
        [
          if (before[id] != null)
            '原内容 [${before[id]!.scope.name}/${before[id]!.path}] ${before[id]!.text}',
          if (next[id] != null)
            '保存 [${next[id]!.scope.name}/${next[id]!.path}] ${next[id]!.text}'
          else
            '删除',
        ].join(' → '),
    ].join('\n');
    final pending = PendingMemoryConfirmation._(
      store,
      policy,
      {for (final m in load.items) m.id: m.revision},
      load.reviewAfter,
      changes,
      summary,
      clock,
    );
    if (ask || operations.length > 3 || changes.length > 3) {
      return MemoryMutationOutcome(
        ok: false,
        message: '等待用户确认',
        requiresConfirmation: true,
        pendingConfirmation: pending,
      );
    }
    return confirm(pending, policy: policy, now: now, stillActive: stillActive);
  }

  Future<MemoryMutationOutcome> forget({
    required MemoryPolicy policy,
    String? id,
    String? query,
    bool deleteAll = false,
    bool requireConfirmation = false,
    required bool isExplicitUserRequest,
    DateTime? now,
    bool Function()? stillActive,
  }) async {
    if (!policy.evaluate(MemoryOperation.activeSearch).isAllowed) {
      return invalid;
    }
    final ids = <String>[];
    if (!deleteAll) {
      if (id != null && id.trim().isNotEmpty) {
        ids.add(id.trim());
      } else if (query != null && query.trim().isNotEmpty) {
        final matches = await search(
          policy: policy,
          query: query,
          limit: 5,
          now: now,
        );
        ids.addAll(matches.map((m) => m.id));
      }
    }
    return applyToolOperations(
      policy: policy,
      operations: [
        for (final id in ids) {'op': 'remove', 'id': id},
      ],
      deleteAll: deleteAll,
      requireConfirmation: requireConfirmation,
      isExplicitUserRequest: isExplicitUserRequest,
      now: now,
      stillActive: stillActive,
    );
  }
}
