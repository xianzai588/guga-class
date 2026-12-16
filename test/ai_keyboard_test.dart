import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/files/composer_attachments.dart';
import 'package:guga_schedule/features/ai/files/image_import.dart';
import 'package:guga_schedule/features/ai/files/photo_drawer.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';
import 'package:guga_schedule/schedule_page.dart';
import 'package:guga_schedule/today_page.dart';

import 'fake_photo_library.dart';

void main() {
  testWidgets('输入卡连续收回底栏，中途点开能反向，草稿与焦点保留', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 890);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = WorkspaceStore(File('unused'))..book = Workbook.initial();
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(home: SchedulePage(store)));
    await tester.pumpAndSettle();
    for (final key in ['guga-dock-ai', 'guga-dock-action', 'guga-ai-input']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
    final card = find.byKey(const ValueKey('guga-composer-region'));
    final field = find.byType(TextField);
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    await tester.enterText(field, '多行草稿\n下周考试');
    await tester.pumpAndSettle();
    final open = tester.getRect(card);
    tester.view.resetViewInsets();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(card, findsOneWidget);
    final middle = tester.getRect(card);
    expect(middle.width, inExclusiveRange(296, open.width));
    expect(middle.height, inExclusiveRange(64, open.height));
    expect(middle.right, closeTo(open.right, .5));
    expect(tester.getTopLeft(field).dx, greaterThan(middle.left));
    await tester.tapAt(middle.center);
    await tester.pump();
    expect(tester.getRect(card).width, closeTo(middle.width, .5));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(field).controller!.text, '多行草稿\n下周考试');
    await tester.tapAt(const Offset(200, 200));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('多行草稿 下周考试'), findsOneWidget);
  });

  testWidgets('完整版冷启动分享先于首页就绪时也能进入 AI，附件只接收一次并能预览', (tester) async {
    if (!aiBuiltinEnabled) return;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 890);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({
      'ai.profiles': jsonEncode([
        {
          'url': 'https://example.org/v1',
          'key': 'local',
          'model': 'gpt-6.1-sol',
        },
      ]),
    });
    const channel = MethodChannel('guga/images');
    final messenger = tester.binding.defaultBinaryMessenger;
    final reads = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takeShared') return ['share-1', 'share-2'];
      if (call.method == 'read') {
        reads.add(call.arguments['token']);
        return {'bytes': tinyPng, 'width': 1, 'height': 1};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    ImageImport.listen();
    await tester.pump();
    expect(ImageImport.hasPending, isTrue);
    addTearDown(ImageImport.take);
    final store = WorkspaceStore(File('unused'))..book = Workbook.initial();
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(home: SchedulePage(store)));
    await tester.pumpAndSettle();
    expect(ImageImport.hasPending, isFalse);
    expect(reads, ['share-1', 'share-2']);
    expect(find.text('2/10'), findsOneWidget);
    expect(ImageImport.take(), isEmpty);
    await tester.tap(
      find
          .descendant(
            of: find.byType(ComposerAttachments),
            matching: find.byType(Image),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ImageViewer>(find.byType(ImageViewer)).start, 1);
    await tester.pumpWidget(const SizedBox());

    // 首屏尚未建立时收到分享，导入模式也应打开独立的 AI 页。
    Future<void> share() async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('shared')),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    store.book.dockEntry = 'import';
    reads.clear();
    await share();
    expect(ImageImport.hasPending, isTrue);
    await tester.pumpWidget(MaterialApp(home: SchedulePage(store)));
    await tester.pumpAndSettle();
    expect(reads, ['share-1', 'share-2']);
    expect(find.text('2/10'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    // 独立页打开时再次分享，继续用原草稿，不叠第二个路由。
    await share();
    expect(find.text('4/10'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(TodayPage), findsOneWidget);
    expect(find.byKey(const ValueKey('guga-dock-import')), findsOneWidget);
    expect(ImageImport.take(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('AI 底栏带附件时点文字上方也能重新唤起键盘，动画不重建其他标签或附件', (tester) async {
    if (!aiBuiltinEnabled) return;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 890);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({
      'ai.profiles': jsonEncode([
        {
          'url': 'https://example.org/v1',
          'key': 'local',
          'model': 'gpt-6.1-sol',
        },
      ]),
    });
    const channel = MethodChannel('guga/images');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      return {'bytes': tinyPng, 'width': 1, 'height': 1};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = WorkspaceStore(File('unused'))..book = Workbook.initial();
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(home: SchedulePage(store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guga-dock-ai')));
    await tester.pumpAndSettle();
    final compact = find.byKey(const ValueKey('guga-ai-input'));
    expect(compact, findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byKey(const ValueKey('guga-dock-action')));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.tap(compact);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    final insert = tester
        .widget<TextField>(field)
        .contentInsertionConfiguration!;
    for (var i = 0; i < 6; i++) {
      insert.onContentInserted(
        KeyboardInsertedContent(
          mimeType: 'image/png',
          uri: 'test://$i',
          data: tinyPng,
        ),
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('6/10'), findsOneWidget);
    final attachments = find.byType(ComposerAttachments);
    final strip = find.descendant(
      of: attachments,
      matching: find.byType(Scrollable),
    );
    await tester.drag(attachments, const Offset(-150, 0));
    await tester.pumpAndSettle();
    final offset = tester.state<ScrollableState>(strip).position.pixels;
    expect(offset, greaterThan(0));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(field, findsNothing);

    await tester.tapAt(tester.getCenter(compact) - const Offset(0, 20));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('6/10'), findsOneWidget);
    expect(tester.state<ScrollableState>(strip).position.pixels, offset);
    final today = find.byType(TodayPage, skipOffstage: false);
    final composer = find.byKey(const ValueKey('guga-composer-region'));
    final oldToday = tester.widget(today);
    final oldAttachments = tester.widget(attachments);
    final restingBottom = tester.getBottomLeft(composer).dy;
    for (final h in [14.0, 48.0, 80.0, 190.0, 330.0, 48.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: h);
      await tester.pump(const Duration(milliseconds: 16));
      // 刚露出键盘、即将收起时，输入框都不能先往底栏下方跳。
      expect(
        tester.getBottomLeft(composer).dy,
        (890 - h - 8).clamp(0, restingBottom),
      );
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(tester.widget(today), same(oldToday));
      expect(tester.widget(attachments), same(oldAttachments));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
