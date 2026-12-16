import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/files/photo_drawer.dart';
import 'package:guga_schedule/features/ai/files/photo_library.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';
import 'package:guga_schedule/features/ai/user_message.dart';

import 'fake_photo_library.dart';

const _id = '0f8fad5b-d9cb-469f-a165-70867728950e';

void main() {
  group('发送尺寸', () {
    test('普通照片长边压到 2048，不放大小图', () {
      expect(sendSize(4000, 3000, original: false), (
        width: 2048,
        height: 1536,
        quality: 85,
      ));
      expect(sendSize(800, 600, original: false), (
        width: 800,
        height: 600,
        quality: 85,
      ));
    });

    test('长截图按短边 1280 保住小字，极长时限制长边', () {
      expect(sendSize(1080, 6000, original: false), (
        width: 1080,
        height: 6000,
        quality: 85,
      ));
      final tall = sendSize(1440, 3200, original: false);
      expect(tall.width, 1280);
      expect(tall.height, 2844);
      final huge = sendSize(2000, 30000, original: false);
      expect(huge.height, 8192);
      expect(huge.width, lessThan(1280));
    });

    test('原图开关：长边 4096、质量 92', () {
      expect(sendSize(8000, 6000, original: true), (
        width: 4096,
        height: 3072,
        quality: 92,
      ));
    });

    test('导出超过 4 MB 时先降质量再缩尺寸，读取失败返回 null', () async {
      final library = _BigLibrary();
      final out = await exportPhoto(
        library,
        const PhotoItem('a', 4000, 3000),
        original: false,
      );
      expect(out, isNotNull);
      expect(library.calls.first.quality, 85);
      expect(library.calls.map((c) => c.quality), contains(72));
      expect(library.calls.last.width, lessThan(2048));
      final failing = FakePhotoLibrary(failing: {'p0'});
      expect(
        await exportPhoto(failing, failing.items.first, original: false),
        isNull,
      );
    });
  });

  group('图片落盘', () {
    late Directory root;
    Future<List<int>> key() async => List.generate(32, (i) => i);
    setUp(() async => root = await Directory.systemTemp.createTemp('guga-img-'));
    tearDown(() => root.delete(recursive: true));

    test('加密保存后可读回，文件里看不到原始字节，被改动则读不出', () async {
      final chat = ChatStorage(root: root, keyProvider: key);
      final bytes = Uint8List.fromList(List.generate(300, (i) => i % 251));
      await chat.saveImage(_id, bytes);
      expect(await chat.readImage(_id), bytes);
      final file = File('${root.path}/media/$_id.img');
      final raw = await file.readAsBytes();
      expect(_contains(raw, bytes.sublist(0, 32)), isFalse);
      raw[raw.length - 1] ^= 1;
      await file.writeAsBytes(raw);
      expect(await chat.readImage(_id), isNull);
      expect(await chat.readImage('../escape'), isNull);
      expect(chat.saveImage('../escape', bytes), throwsArgumentError);
    });

    test('清理只删没有会话引用、且超过一小时的图片', () async {
      final chat = ChatStorage(root: root, keyProvider: key);
      const kept = '1b4e28ba-2fa1-41d2-883f-0016d3cca427';
      const orphan = '6fa459ea-ee8a-4ca4-894e-db77e160355e';
      const fresh = 'e7d1a3c2-5b6f-4d1e-9a8b-0c1d2e3f4a5b';
      for (final id in [kept, orphan, fresh]) {
        await chat.saveImage(id, Uint8List.fromList([1, 2, 3]));
      }
      final s = ChatSession('t')
        ..title = '图片'
        ..messages = [
          {
            'role': 'user',
            'content': '',
            'hasImages': true,
            'images': [
              {'id': kept, 'w': 10, 'h': 10},
            ],
          },
        ];
      await chat.save(s);
      final old = DateTime.now().subtract(const Duration(hours: 2));
      for (final id in [kept, orphan]) {
        await File('${root.path}/media/$id.img').setLastModified(old);
      }
      expect(await chat.pruneImages(), 1);
      expect(await chat.readImage(kept), isNotNull);
      expect(await chat.readImage(orphan), isNull);
      expect(await chat.readImage(fresh), isNotNull);
    });
  });

  test('发图不再往正文里塞文件名，消息记下图片编号和比例', () {
    final s = ChatSession('t');
    final input = TurnInput.prepare(
      session: s,
      input: '',
      profiles: AiProfiles([]),
      files: [
        (
          name: 'IMG_1.jpg',
          image: tinyPng,
          mime: 'jpeg',
          content: null,
          view: (id: _id, width: 1080, height: 2400),
        ),
      ],
      disabled: {},
      notice: (_) {},
    )!;
    expect(input.text, isEmpty);
    input.recordQuestion(reviewOrigin: 'test');
    final m = s.messages.single;
    expect(m['content'], isEmpty);
    expect(m['hasImages'], isTrue);
    expect(messageImages(m), [(id: _id, width: 1080, height: 2400)]);
    expect(s.title, '图片');
    expect(input.content, isA<List>());
    expect(
      (input.content as List).where((p) => p is Map && p['type'] == 'image_url'),
      hasLength(1),
    );
  });

  group('选图抽屉', () {
    Future<_Host> mount(WidgetTester tester, FakePhotoLibrary library) async {
      tester.view.physicalSize = const Size(393, 852) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final host = _Host(library);
      await tester.pumpWidget(MaterialApp(home: host));
      await tester.pumpAndSettle();
      return host;
    }

    testWidgets('点图选中、再点取消，序号按选择顺序', (tester) async {
      final library = FakePhotoLibrary();
      await mount(tester, library);
      expect(find.byType(PhotoTile), findsWidgets);
      await tester.tap(find.byType(PhotoTile).at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PhotoTile).at(0));
      await tester.pumpAndSettle();
      final state = tester.state<_HostState>(find.byType(_Host));
      expect(state.selected, ['p2', 'p0']);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.byType(PhotoTile).at(2));
      await tester.pumpAndSettle();
      expect(state.selected, ['p0']);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('横向拖过一排连续选中，从已选的格子起拖则是取消', (tester) async {
      final library = FakePhotoLibrary();
      await mount(tester, library);
      final state = tester.state<_HostState>(find.byType(_Host));
      final first = tester.getCenter(find.byType(PhotoTile).at(0));
      final third = tester.getCenter(find.byType(PhotoTile).at(2));
      await tester.dragFrom(first, third - first);
      await tester.pumpAndSettle();
      expect(state.selected, ['p0', 'p1', 'p2']);
      final second = tester.getCenter(find.byType(PhotoTile).at(1));
      await tester.dragFrom(second, third - second + const Offset(4, 0));
      await tester.pumpAndSettle();
      expect(state.selected, ['p0']);
    });

    testWidgets('选满 10 张后在底边从右往左横扫，只取消这一行，不展开抽屉', (tester) async {
      await mount(tester, FakePhotoLibrary());
      final state = tester.state<_HostState>(find.byType(_Host));
      for (var i = 1; i <= 10; i++) {
        await tester.tap(find.byType(PhotoTile).at(i));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(state.selected, hasLength(10));
      final tiles = find.byType(PhotoTile);
      final start = tester.getBottomLeft(tiles.at(10)) + const Offset(48, -8);
      final end = tester.getBottomLeft(tiles.at(7)) + const Offset(48, -2);
      await tester.timedDragFrom(
        start,
        end - start,
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(state.selected, ['p1', 'p2', 'p3', 'p4', 'p5', 'p6']);
      expect(state.controller.size, .45);
      expect(find.textContaining('最多添加 10 个附件'), findsNothing);
    });

    testWidgets('反选拖回时恢复退出范围的照片，松手后保留最终选区', (tester) async {
      await mount(tester, FakePhotoLibrary());
      final state = tester.state<_HostState>(find.byType(_Host));
      Offset center(int index) =>
          tester.getCenter(find.byType(PhotoTile).at(index));
      await tester.dragFrom(center(3), center(6) - center(3));
      await tester.pumpAndSettle();
      expect(state.selected, ['p3', 'p4', 'p5', 'p6']);
      final gesture = await tester.startGesture(center(6));
      await gesture.moveTo(center(3));
      await tester.pump();
      for (var i = 3; i <= 6; i++) {
        expect(
          tester.widget<PhotoTile>(find.byType(PhotoTile).at(i)).order,
          -1,
        );
      }
      expect(state.selected, ['p3', 'p4', 'p5', 'p6']);
      await gesture.moveTo(center(5));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.selected, ['p3', 'p4']);
      expect(state.controller.size, .45);
    });

    testWidgets('先横扫再向下拖至边缘，仍能展开抽屉继续选择', (tester) async {
      await mount(tester, FakePhotoLibrary(count: 60));
      final state = tester.state<_HostState>(find.byType(_Host));
      final tiles = find.byType(PhotoTile);
      final gesture = await tester.startGesture(tester.getCenter(tiles.at(7)));
      await gesture.moveTo(tester.getCenter(tiles.at(8)));
      await tester.pump();
      expect(state.selected, ['p7', 'p8']);
      await gesture.moveTo(
        tester.getBottomLeft(tiles.at(8)) + const Offset(48, -2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.controller.size, 1);
    });

    testWidgets('从左到右反选后逐格拖回，未取消的照片保留原有发送顺序', (tester) async {
      await mount(tester, FakePhotoLibrary());
      final state = tester.state<_HostState>(find.byType(_Host));
      Offset center(int index) =>
          tester.getCenter(find.byType(PhotoTile).at(index));
      await tester.dragFrom(center(3), center(6) - center(3));
      await tester.pumpAndSettle();
      expect(state.selected, ['p3', 'p4', 'p5', 'p6']);
      final gesture = await tester.startGesture(center(3));
      await gesture.moveTo(center(6));
      await tester.pump();
      await gesture.moveTo(center(5));
      await tester.pump();
      await gesture.moveTo(center(4));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.selected, ['p5', 'p6']);
    });

    testWidgets('反选快速跨过起点再回拖，保留混排的文档、贴图和原图顺序', (tester) async {
      await mount(tester, FakePhotoLibrary());
      final state = tester.state<_HostState>(find.byType(_Host));
      state.selected.addAll(['p6', '文档', 'p4', 'p3', '贴图', 'p5']);
      state.setLimit(10);
      await tester.pump();
      final tiles = find.byType(PhotoTile);
      final gesture = await tester.startGesture(tester.getCenter(tiles.at(4)));
      await gesture.moveTo(tester.getCenter(tiles.at(6)));
      await gesture.moveTo(tester.getCenter(tiles.at(3)));
      await gesture.moveTo(tester.getCenter(tiles.at(4)));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.selected, ['p6', '文档', 'p3', '贴图', 'p5']);
      expect(tester.widget<PhotoTile>(tiles.at(6)).order, 0);
      expect(tester.widget<PhotoTile>(tiles.at(3)).order, 1);
      expect(tester.widget<PhotoTile>(tiles.at(5)).order, 2);
    });

    testWidgets('反选期间系统取消指针，恢复勾选且不移除原附件', (tester) async {
      await mount(tester, FakePhotoLibrary());
      final state = tester.state<_HostState>(find.byType(_Host));
      final tiles = find.byType(PhotoTile);
      final start = tester.getCenter(tiles.at(3));
      final end = tester.getCenter(tiles.at(6));
      await tester.dragFrom(start, end - start);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(end);
      await gesture.moveTo(start);
      await tester.pump();
      expect(tester.widget<PhotoTile>(tiles.at(6)).order, -1);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(state.selected, ['p3', 'p4', 'p5', 'p6']);
      expect(tester.widget<PhotoTile>(tiles.at(6)).order, 3);
    });

    testWidgets('长按打开预览，预览里勾选后点完成', (tester) async {
      final library = FakePhotoLibrary();
      await mount(tester, library);
      final state = tester.state<_HostState>(find.byType(_Host));
      await tester.longPress(find.byType(PhotoTile).at(1));
      await tester.pumpAndSettle();
      expect(find.text('2 / 24'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('选中'));
      await tester.pumpAndSettle();
      expect(state.selected, ['p1']);
      await tester.tap(find.text('完成 1'));
      await tester.pumpAndSettle();
      expect(state.done, 1);
    });

    testWidgets('满 10 张后不再选中，提示先移除', (tester) async {
      final library = FakePhotoLibrary();
      final host = await mount(tester, library);
      final state = tester.state<_HostState>(find.byType(_Host));
      state.setLimit(1);
      await tester.pump();
      await tester.tap(find.byType(PhotoTile).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PhotoTile).at(1));
      await tester.pump();
      expect(state.selected, ['p0']);
      expect(find.textContaining('最多添加 10 个附件'), findsOneWidget);
      expect(host.library, library);
    });

    testWidgets('没有相册权限：给出去设置和系统选择器两条路', (tester) async {
      final library = FakePhotoLibrary(state: PhotoAccess.denied);
      await mount(tester, library);
      final state = tester.state<_HostState>(find.byType(_Host));
      expect(find.text('允许咕嘎读取照片'), findsOneWidget);
      expect(find.text('去设置开启'), findsOneWidget);
      await tester.tap(find.text('去设置开启'));
      await tester.pumpAndSettle();
      expect(library.settingsOpened, 1);
      await tester.tap(find.text('改用系统选择器'));
      expect(state.systemPicker, 1);
    });

    testWidgets('原图开关切换', (tester) async {
      final library = FakePhotoLibrary();
      await mount(tester, library);
      final state = tester.state<_HostState>(find.byType(_Host));
      await tester.tap(find.text('原图'));
      await tester.pump();
      expect(state.original, isTrue);
    });
  });

  testWidgets('历史纯图片没有引用时显示缺图提示，不能复制空消息', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: UserMessage(text: '', sentAt: null, onEdit: null),
        ),
      ),
    );
    expect(find.text('图片不可用'), findsOneWidget);
    expect(find.byTooltip('复制消息'), findsNothing);
  });

  testWidgets('气泡：一张按比例，多张排格子，缺失的图显示占位', (tester) async {
    Future<Uint8List?> load(String id) async => id == 'gone' ? null : tinyPng;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              UserMessage(
                text: '',
                sentAt: null,
                onEdit: null,
                images: const [(id: 'a', width: 1000, height: 2000)],
                loadImage: load,
              ),
              UserMessage(
                text: '看看这两张',
                sentAt: null,
                onEdit: null,
                images: const [
                  (id: 'a', width: 10, height: 10),
                  (id: 'gone', width: 10, height: 10),
                ],
                loadImage: load,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tiles = find.byType(SentImages);
    expect(tiles, findsNWidgets(2));
    final single = tester.getSize(
      find.descendant(of: tiles.first, matching: find.byType(ClipRRect)),
    );
    expect(single, const Size(120, 240));
    expect(find.text('看看这两张'), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    await tester.tap(tiles.first);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsNothing);
  });
}

bool _contains(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

class _BigLibrary extends FakePhotoLibrary {
  final calls = <({int width, int height, int quality})>[];
  @override
  Future<Uint8List?> encode(
    PhotoItem item,
    int width,
    int height,
    int quality,
  ) async {
    calls.add((width: width, height: height, quality: quality));
    final small = width < 2048;
    return Uint8List(small ? 1000 : maxImageBytes + 1);
  }
}

class _Host extends StatefulWidget {
  const _Host(this.library);
  final FakePhotoLibrary library;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final selected = <String>[];
  final controller = DraggableScrollableController();
  late final thumbs = PhotoThumbs(widget.library);
  int limit = 10, done = 0, systemPicker = 0;
  bool original = false;

  void setLimit(int value) => setState(() => limit = value);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PhotoDrawer(
      library: widget.library,
      thumbs: thumbs,
      controller: controller,
      half: .45,
      instant: true,
      selected: selected.where((id) => id.startsWith('p')).toList(),
      remaining: limit - selected.length,
      original: original,
      onOriginal: (v) => setState(() => original = v),
      onToggle: (item, _, _) {
        setState(() {
          if (!selected.remove(item.id)) selected.add(item.id);
        });
        return true;
      },
      onClose: () {},
      onDone: () => done++,
      onCamera: () {},
      onSystemPicker: () => systemPicker++,
    ),
  );
}
