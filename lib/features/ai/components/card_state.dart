import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 原生卡片的勾选状态本地持久化（study_plan、checklist），独立于课表备份。
class CardStateStore extends ChangeNotifier {
  CardStateStore({this.root});

  final Directory? root;
  final Map<String, bool> _checked = {};
  Future<void> _tail = Future.value();
  bool _loaded = false;

  bool isChecked(String cardKey, String itemId) =>
      _checked['$cardKey::$itemId'] == true;

  Future<File> _file() async {
    final dir =
        root ??
        Directory('${(await getApplicationSupportDirectory()).path}/ai_cards');
    return File('${dir.path}/state.json');
  }

  Future<void> load() async {
    if (_loaded) return;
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

  Future<void> setChecked(String cardKey, String itemId, bool value) {
    final fullKey = '$cardKey::$itemId';
    if (value) {
      _checked[fullKey] = true;
    } else {
      _checked.remove(fullKey);
    }
    notifyListeners();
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
}
