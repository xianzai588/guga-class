import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

void main() {
  test('shrink 20 to 16 after moving week 9 to 18', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final store = WorkspaceStore(File('${dir.path}/book.json'));
    await store.load();
    await store.change((b) {
      final t = b.active
        ..start = DateTime(2026, 1, 5)
        ..weeks = 20;
      parseAiReply(
        '{"courses":[{"name":"A","weekday":1,"start_section":1,"end_section":2,"weeks":[9]}]}',
        t,
      ).single.applyTo(t);
      parseAiReply(
        '{"courses":[{"op":"move","name":"A","weekday":1,"start_section":1,"weeks":[9],"to_date":"2026-05-04"}]}',
        t,
      ).single.applyTo(t);
    });
    expect(store.book.active.blocks.single.weeks, contains(18));
    final before = await store.file.readAsString();
    final revision = store.revision;
    final invalid = throwsA(
      isA<FormatException>().having(
        (e) => e.message,
        '目标周次',
        contains('第 18 周'),
      ),
    );
    expect(
      () => LocalTerm.read({...store.book.active.toJson(), 'weeks': 16}),
      invalid,
    );
    await expectLater(
      store.change((b) {
        b.active.weeks = 16;
      }),
      invalid,
    );
    expect(store.revision, revision);
    expect(store.book.active.weeks, 20);
    expect(await store.file.readAsString(), before);
    final after = WorkspaceStore(store.file);
    await after.load();
    expect(after.book.active.weeks, 20);
    expect(after.book.active.blocks.single.weeks, contains(18));
  });
}
