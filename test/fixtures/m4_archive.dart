import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

// 用早期文档字段和独立的信封写入，不能先通过当前模型重编码输入。
final archiveKey = List.generate(32, (i) => i);
const archiveDate = 1770000000000;
const archiveId = 'early-01';

Map<String, dynamic> earlyChat() {
  final drawings =
      jsonDecode(File('test/fixtures/replay_documents.json').readAsStringSync())
          as List;
  return {
    'term': 'term-01',
    'id': archiveId,
    'title': '早期会话 🌱',
    'summary': '公开摘要',
    'boundary': 0,
    'updated': archiveDate,
    'provider': 'https://example.invalid',
    'pinned': true,
    'reviewedMessages': 2,
    'messages': [
      {'role': 'user', 'content': '旧消息\n第二行'},
      {
        'role': 'assistant',
        'content': '文字回答。',
        'memories': [
          {'id': 'p1', 'category': '学习偏好', 'text': '旧引用正文'},
        ],
      },
      for (final (i, raw) in drawings.indexed) ...[
        {'role': 'user', 'content': '示例 $i'},
        {
          'role': 'assistant',
          'content': '```guga-ui\n$raw\n```',
          'uiLanguage': 'legacy',
        },
      ],
      {'role': 'user', 'content': '画一个圆'},
      {
        'role': 'assistant',
        'content':
            '```svg\n<svg viewBox="0 0 120 80"><circle cx="60" cy="40" r="30" fill="#228833"/></svg>\n```',
      },
      {'role': 'user', 'content': '准备物品'},
      {
        'role': 'assistant',
        'content':
            '```guga-card\n{"type":"checklist","data":{"id":"c1","title":"出门清单","items":[{"id":"1","text":"带水杯"}]}}\n```',
      },
    ],
  };
}

const oldPreference = {
  'id': 'p1',
  'category': 'preference',
  'text': '我喜欢看示意图',
  'source': 'manual',
  'created': archiveDate - 1000,
  'updated': archiveDate,
  'pinned': true,
};
const oldTombstone = {
  'id': 'deleted',
  'textHash':
      '4b4a8054b61d447a9085aaebbc23b661d25100f3788137bdd1a696d564e280b1',
  'deletedAt': archiveDate,
};
const earlyMemory = {
  'v': 1,
  'items': [oldPreference],
  'tombstones': [oldTombstone],
};

Future<void> writeArchive(
  File target,
  Map<String, dynamic> data, {
  bool chat = false,
}) async {
  final box = await AesGcm.with256bits().encrypt(
    utf8.encode(jsonEncode(data)),
    secretKey: SecretKey(archiveKey),
    aad: chat ? utf8.encode('guga-session-v2:$archiveId') : const [],
  );
  await target.parent.create(recursive: true);
  await target.writeAsString(
    jsonEncode({
      'v': chat ? 2 : 1,
      'enc': 'aes-256-gcm',
      if (chat) 'id': archiveId,
      'nonce': base64Encode(box.nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    }),
    flush: true,
  );
}
