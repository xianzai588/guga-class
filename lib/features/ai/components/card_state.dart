import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'card_model.dart' show AvailabilitySelection, FreeTimeCardSpec;

/// 构造按课表/会话/消息/卡片作用域隔离的卡片状态键，防止不同会话同名卡片串联。
String scopedCardStateKey({
  required String cardKey,
  String? workspaceId,
  String? sessionId,
  String? messageId,
}) {
  final parts = <String>[
    if (workspaceId != null && workspaceId.isNotEmpty) 'w:$workspaceId',
    if (sessionId != null && sessionId.isNotEmpty) 's:$sessionId',
    if (messageId != null && messageId.isNotEmpty) 'm:$messageId',
    cardKey,
  ];
  return parts.join('|');
}

/// 原生卡片的勾选状态本地持久化（study_plan、checklist），独立于课表备份。
/// 支持 [CardStateStore.ephemeral] 纯内存模式用于临时对话，绝不写入磁盘。
class CardStateStore extends ChangeNotifier {
  CardStateStore({this.root, this.ephemeral = false});

  factory CardStateStore.ephemeral() => CardStateStore(ephemeral: true);

  final Directory? root;
  final bool ephemeral;
  final Map<String, bool> _checked = {};
  // 筛选和选中值只在内存中接续流式与最终卡片，不进入勾选状态文件。
  final _filters = <String, AvailabilitySelection>{};
  AvailabilitySelection? filtersFor(String scope) => _filters[scope];
  void rememberFilters(String scope, AvailabilitySelection value) {
    _filters.remove(scope);
    _filters[scope] = value;
    if (_filters.length > 48) _filters.remove(_filters.keys.first);
  }

  String? availabilitySummary(
    FreeTimeCardSpec spec, {
    required String workspaceId,
    required String sessionId,
    required String messageId,
  }) {
    final filter = filtersFor(
      scopedCardStateKey(
        cardKey: spec.cardKey,
        workspaceId: workspaceId,
        sessionId: sessionId,
        messageId: messageId,
      ),
    );
    if (filter == null) return null;
    final slots = spec.matching(filter.minutes, filter.period);
    final selected = slots
        .where((s) => s.date == filter.date && s.start == filter.start)
        .firstOrNull;
    return jsonEncode({
      '查询日期': [spec.from, spec.to],
      '当前时段': filter.period.label,
      '最短分钟': filter.minutes,
      if (selected != null) ...{
        '选中日期': selected.date,
        '空档': '${selected.start}–${selected.end}',
      },
    });
  }

  Future<void> _tail = Future.value();
  bool _loaded = false;

  bool isChecked(String cardKey, String itemId) =>
      _checked['$cardKey::$itemId'] == true;

  bool isCheckedScoped(
    String cardKey,
    String itemId, {
    String? workspaceId,
    String? sessionId,
    String? messageId,
  }) {
    final scoped = scopedCardStateKey(
      cardKey: cardKey,
      workspaceId: workspaceId,
      sessionId: sessionId,
      messageId: messageId,
    );
    return isChecked(scoped, itemId);
  }

  Future<File> _file() async {
    final dir =
        root ??
        Directory('${(await getApplicationSupportDirectory()).path}/ai_cards');
    return File('${dir.path}/state.json');
  }

  Future<void> load() async {
    if (_loaded || ephemeral) {
      _loaded = true;
      return;
    }
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      if (data is Map) {
        for (final entry in data.entries) {
          if (entry.key is String && entry.value is bool) {
            _checked[entry.key as String] = entry.value as bool;
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> toggle(String cardKey, String itemId) =>
      setChecked(cardKey, itemId, !isChecked(cardKey, itemId));

  Future<void> toggleScoped(
    String cardKey,
    String itemId, {
    String? workspaceId,
    String? sessionId,
    String? messageId,
  }) {
    final scoped = scopedCardStateKey(
      cardKey: cardKey,
      workspaceId: workspaceId,
      sessionId: sessionId,
      messageId: messageId,
    );
    return toggle(scoped, itemId);
  }

  Future<void> setChecked(String cardKey, String itemId, bool value) {
    final fullKey = '$cardKey::$itemId';
    if (value) {
      _checked[fullKey] = true;
    } else {
      _checked.remove(fullKey);
    }
    notifyListeners();
    if (ephemeral) return Future.value();
    final snapshot = jsonEncode(_checked);
    final task = _tail.then((_) async {
      final f = await _file();
      await f.parent.create(recursive: true);
      final pending = File('${f.path}.tmp');
      await pending.writeAsString(snapshot, flush: true);
      await pending.rename(f.path);
    });
    _tail = task.catchError((_) {});
    return task;
  }

  /// 退出临时对话时清理全部内存状态。
  void clearEphemeral() {
    if (!ephemeral) return;
    _checked.clear();
    _filters.clear();
    notifyListeners();
  }
}
