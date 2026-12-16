import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

void main() {
  testWidgets('键盘动画时欢迎页只移动建议项，剩余空间不足仍可滚动', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 890);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = WorkspaceStore(File('unused'))..book = Workbook.initial();
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(home: AssistantPage(store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    final suggestion = find.text('复制课表提示词');
    final initialY = tester.getTopLeft(suggestion).dy;
    final text = tester.widget<Text>(suggestion);
    for (final height in [40.0, 80.0, 120.0, 160.0, 200.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<Text>(suggestion), same(text));
      expect(tester.getTopLeft(suggestion).dy, closeTo(initialY - height, .01));
    }

    tester.view.viewInsets = const FakeViewPadding(bottom: 640);
    await tester.pumpAndSettle();
    final position = Scrollable.of(tester.element(suggestion)).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.ensureVisible(find.text('粘贴外部 AI 的回复'));
    expect(position.pixels, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });
}
