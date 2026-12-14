import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/assistant.dart';
import 'package:guga_schedule/features/ai/glass.dart';
import 'package:guga_schedule/features/ai/model_picker.dart';
import 'package:guga_schedule/ios.dart';

Future<({Uint8List bytes, int width})> pixels(
  WidgetTester tester,
  GlobalKey key,
) async {
  return (await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return (bytes: data!.buffer.asUint8List(), width: image.width);
    } finally {
      image.dispose();
    }
  }))!;
}

Color pixel(({Uint8List bytes, int width}) frame, int x, int y) {
  final i = (y * frame.width + x) * 4;
  return Color.fromARGB(
    frame.bytes[i + 3],
    frame.bytes[i],
    frame.bytes[i + 1],
    frame.bytes[i + 2],
  );
}

void main() {
  testWidgets('Ultra 粒子只在滑轨里移动，减弱动态效果或切回普通档会停止', (tester) async {
    final key = GlobalKey();
    Future<void> show(String level, {bool reduce = false}) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Material(
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 296,
                  child: EffortCard(
                    (
                      url: 'https://example.org',
                      key: 'local',
                      model: 'gpt-6.3-astra',
                      effort: level,
                    ),
                    onChanged: (_) {},
                    onConfig: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await show('max');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.bolt_outlined), findsNothing);
    expect(find.byIcon(Icons.all_inclusive_rounded), findsNothing);
    final track = tester.getRect(find.byType(Slider));
    final header = tester.getRect(find.byKey(const ValueKey('guga-ai-config')));
    expect(track.left, header.left);
    expect(track.right, header.right);
    final first = await pixels(tester, key);
    await tester.pump(const Duration(milliseconds: 500));
    final later = await pixels(tester, key);
    final center =
        tester.getCenter(find.byType(Slider)).dy -
        tester.getTopLeft(find.byKey(key)).dy;
    var changed = 0;
    for (var i = 0; i < first.bytes.length; i += 4) {
      if (first.bytes[i] == later.bytes[i]) continue;
      final y = i ~/ (first.width * 4);
      expect((y - center).abs(), lessThanOrEqualTo(15));
      changed++;
    }
    expect(changed, greaterThan(20));
    await show('max', reduce: true);
    await tester.pumpAndSettle();
    final still = await pixels(tester, key);
    await tester.pump(const Duration(milliseconds: 600));
    expect((await pixels(tester, key)).bytes, orderedEquals(still.bytes));
    await show('max');
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await show('xhigh');
    await tester.pumpAndSettle();
    expect(find.text('极高'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('侧栏圆角露出同色底面，弹层仍有黑色衬底：${brightness.name}', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dock = AiDock();
      addTearDown(dock.dispose);
      final key = GlobalKey();
      late Color paper;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (context) {
                paper = brightness == Brightness.dark
                    ? IosColors.of(context).page
                    : Colors.white;
                return AiBackdrop(
                  dock: dock,
                  child: ColoredBox(color: paper),
                );
              },
            ),
          ),
        ),
      );
      // 完整展开和跟手拖动时，主页面左上、左下的圆角外都不能露黑。
      for (final progress in [.5, 1.0]) {
        dock.push.value = progress;
        await tester.pump();
        final frame = await pixels(tester, key);
        final edge = (320 * progress).round() + 1;
        expect(pixel(frame, edge, 1), paper);
        expect(pixel(frame, edge, 798), paper);
        expect(pixel(frame, edge + 50, 400).a, 1);
      }
      dock.push.value = 0;
      dock.sink.value = 1;
      await tester.pump();
      expect(pixel(await pixels(tester, key), 1, 1), Colors.black);
    });

    testWidgets('更多菜单透出并模糊真实背景，点击后正常关闭：${brightness.name}', (tester) async {
      // 保留真实阴影的模糊与空心轮廓，不能用测试默认的实心阴影代替。
      final previousShadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = previousShadows);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      String? selected;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (context) => Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFFE0E0E0)),
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 220,
                      child: ColoredBox(color: Color(0xFF202020)),
                    ),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: TextButton(
                        onPressed: () async {
                          selected = await showAiMenu<String>(
                            context,
                            top: 100,
                            entries: [
                              for (var i = 0; i < 6; i++)
                                AiMenuEntry('$i', '菜单操作 $i', Icons.edit),
                            ],
                          );
                        },
                        child: const Text('打开菜单'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();
      final frame = await pixels(tester, key);
      debugDisableShadows = previousShadows;
      final upper = pixel(frame, 360, 145).r;
      final lower = pixel(frame, 360, 335).r;
      // 宽色块要透过玻璃；交界处应形成渐变，不能只降低底色透明度。
      expect(
        lower - upper,
        greaterThan(brightness == Brightness.dark ? .28 : .32),
      );
      final beforeEdge = pixel(frame, 360, 210).r;
      final afterEdge = pixel(frame, 360, 230).r;
      expect(beforeEdge, greaterThan(upper + .02));
      expect(afterEdge, lessThan(lower - .02));
      // 毛玻璃限制在菜单内部，页面其他位置保持原样。
      expect(pixel(frame, 40, 145), const Color(0xFF202020));
      expect(pixel(frame, 40, 335), const Color(0xFFE0E0E0));
      await tester.tap(find.text('菜单操作 2'));
      await tester.pumpAndSettle();
      expect(selected, '2');
      expect(find.text('菜单操作 2'), findsNothing);
    });
  }
}
