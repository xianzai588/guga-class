import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';

void main() {
  testWidgets('M2B S5 M0 全部旧消息在 320 宽逐图回放并记录像素摘要', (t) async {
    final documents =
        jsonDecode(
              File('test/fixtures/replay_documents.json').readAsStringSync(),
            )
            as List;
    expect(documents, hasLength(23));
    final key = GlobalKey();
    for (final (i, raw) in documents.indexed) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 320,
                  child: GugaUiRenderer(
                    key: ValueKey(i),
                    raw: raw,
                    scopeKey: 'replay/$i',
                    fallback: (_) => const Text('无法加载'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('无法加载'), findsNothing);
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final hash = await t.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData())!.buffer.asUint8List();
          expect(bytes.any((v) => v != 0), isTrue);
          return base64.encode(const DartSha256().hashSync(bytes).bytes);
        } finally {
          image.dispose();
        }
      });
      expect(hash, isNotNull);
      stdout.writeln('M0 [$i] ${boundary.size} SHA256 $hash');
    }
  });
}
