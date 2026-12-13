import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'memory_filter.dart';
import 'memory_model.dart';

const _memoryVault = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);
const _memoryKeyName = 'ai.memory.key';

/// 轻量长期记忆存储：
/// 固定落在 ApplicationSupportDirectory/ai_memory/memories.json，
/// 用保存在系统安全存储里的 256-bit 密钥做 AES-256-GCM 加密，不进课表备份和导出。
class MemoryStore {
  MemoryStore({this.root, this.keyProvider});

  final Directory? root;
  final Future<List<int>> Function()? keyProvider;
  final _cipher = AesGcm.with256bits();
  Future<void> _tail = Future.value();
  List<int>? _cachedKey;

  Future<File> file() async {
    final dir =
        root ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/ai_memory',
        );
    return File('${dir.path}/memories.json');
  }

  Future<SecretKey> _key() async {
    if (_cachedKey != null) return SecretKey(_cachedKey!);
    if (keyProvider != null) {
      _cachedKey = await keyProvider!();
      return SecretKey(_cachedKey!);
    }
    final existing = await _memoryVault.read(key: _memoryKeyName);
    if (existing != null && existing.isNotEmpty) {
      final bytes = base64Decode(existing);
      if (bytes.length == 32) {
        _cachedKey = bytes;
        return SecretKey(bytes);
      }
    }
    final rng = Random.secure();
    final fresh = List<int>.generate(32, (_) => rng.nextInt(256));
    await _memoryVault.write(key: _memoryKeyName, value: base64Encode(fresh));
    _cachedKey = fresh;
    return SecretKey(fresh);
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final task = _tail.then((_) => action());
    _tail = task.then((_) {}, onError: (_) {});
    return task;
  }

  Future<List<MemoryItem>> _readRaw({DateTime? now}) async {
    final f = await file();
    if (!await f.exists()) return [];
    try {
      final raw = jsonDecode(await f.readAsString());
      String plain;
      if (raw is Map && raw['enc'] == 'aes-256-gcm') {
        final key = await _key();
        final box = SecretBox(
          base64Decode(raw['ct'] as String),
          nonce: base64Decode(raw['nonce'] as String),
          mac: Mac(base64Decode(raw['mac'] as String)),
        );
        final bytes = await _cipher.decrypt(box, secretKey: key);
        plain = utf8.decode(bytes);
      } else if (raw is Map && raw['items'] is List) {
        plain = jsonEncode(raw);
      } else {
        return [];
      }
      final doc = jsonDecode(plain);
      final list = doc is Map && doc['items'] is List
          ? doc['items'] as List
          : const [];
      final clock = now ?? DateTime.now();
      return [
        for (final entry in list)
          if (entry is Map<String, dynamic>)
            () {
              final item = MemoryItem.fromJson(entry);
              return item.id.isNotEmpty &&
                      item.text.isNotEmpty &&
                      !item.isExpired(clock)
                  ? item
                  : null;
            }(),
      ].whereType<MemoryItem>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeRaw(List<MemoryItem> items, {DateTime? now}) async {
    final clock = now ?? DateTime.now();
    final active = [
      for (final item in items)
        if (!item.isExpired(clock)) item,
    ];
    final f = await file();
    await f.parent.create(recursive: true);
    final payload = utf8.encode(
      jsonEncode({
        'v': 1,
        'items': [for (final item in active) item.toJson()],
      }),
    );
    final key = await _key();
    final box = await _cipher.encrypt(
      payload,
      secretKey: key,
      nonce: _cipher.newNonce(),
    );
    final envelope = jsonEncode({
      'v': 1,
      'enc': 'aes-256-gcm',
      'nonce': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
    final pending = File('${f.path}.tmp');
    await pending.writeAsString(envelope, flush: true);
    await pending.rename(f.path);
  }

  Future<List<MemoryItem>> load({DateTime? now}) =>
      _serialize(() => _readRaw(now: now));

  Future<MemoryConsolidationResult> upsert(
    MemoryDraft draft, {
    String? sessionId,
    DateTime? now,
  }) => _serialize(() async {
    final current = await _readRaw(now: now);
    final result = consolidateMemory(
      current,
      draft,
      sessionId: sessionId,
      now: now,
    );
    if (!result.rejected) {
      await _writeRaw(result.items, now: now);
    }
    return result;
  });

  Future<void> update(MemoryItem item, {DateTime? now}) =>
      _serialize(() async {
        if (containsForbiddenMemory(item.text)) {
          throw const FormatException('记忆不能包含密码、密钥、学号、身份证、手机号或具体住址');
        }
        final current = await _readRaw(now: now);
        final idx = current.indexWhere((e) => e.id == item.id);
        final updated = item.copyWith(
          updated: (now ?? DateTime.now()).millisecondsSinceEpoch,
        );
        if (idx >= 0) {
          current[idx] = updated;
        } else {
          current.add(updated);
        }
        await _writeRaw(current, now: now);
      });

  Future<void> remove(String id, {DateTime? now}) => _serialize(() async {
    final current = await _readRaw(now: now);
    current.removeWhere((e) => e.id == id);
    await _writeRaw(current, now: now);
  });

  Future<void> restore(MemoryItem item, {DateTime? now}) =>
      _serialize(() async {
        final current = await _readRaw(now: now);
        final idx = current.indexWhere((e) => e.id == item.id);
        if (idx >= 0) {
          current[idx] = item;
        } else {
          current.add(item);
        }
        await _writeRaw(current, now: now);
      });
}
