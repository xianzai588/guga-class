import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/mascot.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

class _TestChat extends ChatStorage {
  @override
  Future<Map<String, dynamic>> prefs() async => const {'pet': 'guga'};
  @override
  Future<void> save(
    ChatSession s, {
    bool delete = false,
    String Function(String)? stripInternalProtocol,
  }) async {}
}

class _TestStore extends WorkspaceStore {
  _TestStore() : super(File('unused')) {
    book = Workbook.initial();
  }
}

void main() {
  testWidgets('小咕嘎轻点触发互动，三连点触发摸头彩蛋', (tester) async {
    final events = <PetInteraction>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GugaPet(
              mood: PetMood.sleep,
              bottomAnchored: true,
              onInteract: events.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byType(GugaPet));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(GugaPet));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(GugaPet));
    await tester.pump(const Duration(milliseconds: 100));

    expect(events, [
      PetInteraction.tap,
      PetInteraction.tap,
      PetInteraction.combo,
    ]);

    // 等待内部计时器收尾，避免 widget test 残留 pending timer。
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('小咕嘎轨道支持沿对话框上沿左右拖动和点击气泡动作', (tester) async {
    var pos = .84;
    var bubbleTapped = false;
    final events = <PetInteraction>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: 300,
                child: GugaPetRail(
                  visible: true,
                  mood: PetMood.sleep,
                  position: pos,
                  onPositionChanged: (v) => setState(() => pos = v),
                  onInteract: events.add,
                  speech: PetSpeech(
                    '下节 高等数学，要看看安排吗？',
                    onTap: () => setState(() => bubbleTapped = true),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // 向左拖动小咕嘎
    await tester.drag(find.byType(GugaPet), const Offset(-120, 0));
    await tester.pumpAndSettle();

    expect(pos, lessThan(.5));
    expect(events, contains(PetInteraction.dragEnd));

    // 点击气泡执行动作
    await tester.tap(find.text('下节 高等数学，要看看安排吗？'));
    await tester.pump();
    expect(bubbleTapped, isTrue);

    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('进入输入态后点空白收回输入卡，点小咕嘎不误收', (tester) async {
    final store = _TestStore();
    final dock = AiDock();
    addTearDown(() {
      dock.dispose();
      store.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            AssistantPage(
              store,
              storage: _TestChat(),
              dock: dock,
              bottomInset: 80,
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              height: 64,
              child: ListenableBuilder(
                listenable: dock,
                builder: (context, _) => dock.typing
                    ? const SizedBox.shrink()
                    : dock.bar(context),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // 点底栏输入框进入输入态
    await tester.tap(find.byKey(const ValueKey('guga-ai-input')));
    await tester.pumpAndSettle();
    expect(dock.typing, isTrue);
    expect(find.byType(TextField), findsOneWidget);

    // 点小咕嘎互动：不应误收输入卡
    await tester.tap(find.byType(GugaPet));
    await tester.pump(const Duration(milliseconds: 100));
    expect(dock.typing, isTrue);

    // 点页面上方空白处：立即收回输入卡、取消输入态
    await tester.tapAt(const Offset(200, 140));
    await tester.pumpAndSettle();
    expect(dock.typing, isFalse);
    expect(find.byType(TextField), findsNothing);

    await tester.pump(const Duration(seconds: 4));
  });
}
