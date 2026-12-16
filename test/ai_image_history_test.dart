import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';

import 'fake_photo_library.dart';

const _image = (
  id: '751c0682-3c1a-4614-ad1b-e8db3ad46ab2',
  width: 1,
  height: 1,
);

void main() {
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('guga-history-'),
  );
  tearDown(() => root.delete(recursive: true));

  ChatStorage open({int key = 8}) =>
      ChatStorage(root: root, keyProvider: () async => List.filled(32, key));

  ChatTurn sendPhoto(ChatSession target) {
    final turn = ChatTurn(
      target: target,
      budget: AgentBudget(),
      isCurrent: () => true,
      publish: (_) {},
      onTimeout: () => fail('unexpected timeout'),
    );
    addTearDown(turn.stop);
    TurnInput.prepare(
      session: target,
      input: '',
      profiles: AiProfiles([]),
      files: [
        (
          name: 'a.png',
          image: tinyPng,
          mime: 'png',
          content: null,
          view: _image,
        ),
      ],
      disabled: {},
      notice: fail,
    )!.recordQuestion(reviewOrigin: null);
    return turn;
  }

  test('首轮只发图片，后台中断后重开仍能读回加密的会话和原图', () async {
    final store = open();
    final session = ChatSession('term');
    final turn = sendPhoto(session);
    final imageWrite = store.saveImage(_image.id, tinyPng);
    session.record('assistant', '尚未确认的回复');
    await store.save(turn.interruptedCopy()!);
    await imageWrite;
    final raw = await File('${root.path}/${session.id}.json').readAsString();
    expect(raw, contains('"enc":"aes-256-gcm"'));
    expect(raw, isNot(contains(_image.id)));
    final reopened = open();
    final restored = (await reopened.list('term')).single;
    expect(restored.title, '图片');
    expect(restored.messages, hasLength(2));
    expect(restored.messages.every((m) => m['failed'] == true), isTrue);
    expect(restored.messages.last['content'], contains('重新发送'));
    expect(restored.context, isEmpty);
    expect(messageImages(restored.messages.first), [_image]);
    expect(await reopened.readImage(_image.id), tinyPng);
  });

  test('后台回复完成后覆盖中断快照，重开保留原有问答与图片且不重复', () async {
    final store = open();
    final session = ChatSession('term')
      ..record('user', '上一轮')
      ..record('assistant', '上一轮回答');
    await store.save(session);
    final turn = sendPhoto(session);
    await store.saveImage(_image.id, tinyPng);
    final backup = store.save(turn.interruptedCopy()!);
    session.record('assistant', '图片已收到');
    expect(turn.finish(success: true), isTrue);
    await Future.wait([backup, store.save(session)]);
    final restored = (await open().list(null)).single;
    expect(restored.messages, session.messages);
    expect(restored.context.map((m) => m['content']), [
      '上一轮',
      '上一轮回答',
      '[图片]',
      '图片已收到',
    ]);
    expect(messageImages(restored.messages[2]), [_image]);
  });

  test('有会话暂时无法解密时清理不得误删其中的历史图片', () async {
    final store = open();
    final session = ChatSession('term');
    final turn = sendPhoto(session);
    await store.saveImage(_image.id, tinyPng);
    await store.save(turn.interruptedCopy()!);
    await File(
      '${root.path}/media/${_image.id}.img',
    ).setLastModified(DateTime.now().subtract(const Duration(hours: 2)));

    final other = open(key: 9);
    final another = ChatSession('other')..record('user', '可正常读取');
    await other.save(another);
    expect((await other.list(null)).single.id, another.id);
    expect(await other.pruneImages(), 0);
    expect(await open().readImage(_image.id), tinyPng);
  });

  test('删除原对话仍能从编辑分支读图，最后一个引用删除后才清理', () async {
    final store = open();
    final session = ChatSession('term');
    final turn = sendPhoto(session);
    session.record('assistant', '已收到');
    expect(turn.finish(success: true), isTrue);
    await store.saveImage(_image.id, tinyPng);
    await store.save(session);
    final branch = session.forkBefore(2)..record('user', '继续分析');
    await store.save(branch);
    await File(
      '${root.path}/media/${_image.id}.img',
    ).setLastModified(DateTime.now().subtract(const Duration(hours: 2)));
    await store.save(session, delete: true);
    final reopened = open();
    expect(await reopened.pruneImages(), 0);
    final restored = (await reopened.list(null)).single;
    expect(restored.id, branch.id);
    final ref = messageImages(restored.messages.first).single;
    expect(await reopened.readImage(ref.id), tinyPng);
    await reopened.save(restored, delete: true);
    expect(await reopened.pruneImages(), 1);
    expect(await reopened.readImage(ref.id), isNull);
  });
}
