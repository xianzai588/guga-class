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
  testWidgets('思考强度连续跟手，松手吸附到最近档位，取消拖动不保存', (tester) async {
    final saved = <String>[];
    var level = 'low';
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 296,
              height: 120,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 200),
                child: StatefulBuilder(
                  builder: (context, update) => EffortCard(
                    (
                      url: 'https://example.org',
                      key: 'local',
                      model: 'gpt-6.1-sol',
                      effort: level,
                    ),
                    onChanged: (value) {
                      saved.add(value);
                      update(() => level = value);
                    },
                    onConfig: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    Offset at(double level) =>
        rect.centerLeft + Offset(14 + (rect.width - 28) * level / 4, 0);
    double position() => tester.widget<Slider>(slider).value;

    final drag = await tester.startGesture(at(0));
    for (final step in [.08, 1.2, 2.2, 1.64]) {
      await drag.moveTo(at(step));
      await tester.pump();
      expect(position(), closeTo(step, .001));
    }
    expect(find.text('高'), findsOneWidget);
    expect(saved, isEmpty);
    await drag.up();
    await tester.pump();
    expect(saved, ['high']);
    expect(position(), closeTo(1.64, .001));
    await tester.pump(const Duration(milliseconds: 50));
    expect(position(), inExclusiveRange(1.64, 2));
    await tester.pumpAndSettle();
    expect(position(), 2);

    final cancel = await tester.startGesture(at(2));
    await cancel.moveTo(at(3.7));
    await tester.pump();
    expect(find.text('Ultra'), findsOneWidget);
    await cancel.cancel();
    await tester.pumpAndSettle();
    expect(position(), 2);
    expect(saved, ['high']);

    final back = await tester.startGesture(at(2));
    await back.moveTo(at(1.36));
    await back.up();
    await tester.pumpAndSettle();
    expect(position(), 1);
    expect(saved, ['high', 'medium']);

    // 点在滑块边缘拖动，滑块按手指移动的距离前进，重新抓住时打断吸附。
    final edge = await tester.startGesture(at(1) + const Offset(12, 0));
    await edge.moveBy(at(1.3) - at(1));
    await tester.pump();
    expect(position(), closeTo(1.3, .001));
    await edge.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final start = position();
    final again = await tester.startGesture(at(start));
    await again.moveTo(at(.75));
    await tester.pump(const Duration(milliseconds: 200));
    expect(position(), closeTo(.75, .001));
    await again.up();
    await tester.pumpAndSettle();
    expect(position(), 1);
    expect(saved, ['high', 'medium']);

    await tester.dragFrom(at(3), const Offset(0, -50));
    await tester.pumpAndSettle();
    expect(tester.getRect(slider).top, lessThan(rect.top));
    expect(position(), 1);
    expect(saved, ['high', 'medium']);
  });

  testWidgets('减弱动态效果时直接落档，读屏逐档调节且遵循模型上限', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Material(
            child: Center(
              child: EffortCard(
                (
                  url: 'https://example.org',
                  key: 'local',
                  model: 'gpt-5.4',
                  effort: 'low',
                ),
                onChanged: saved.add,
                onConfig: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 2);
    final node = tester.getSemantics(slider);
    expect(node.value, '高');
    expect(node.increasedValue, '极高');
    node.owner!.performAction(node.id, ui.SemanticsAction.increase);
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 3);
    expect(find.text('极高'), findsOneWidget);
    expect(saved, ['high', 'xhigh']);
    node.owner!.performAction(node.id, ui.SemanticsAction.decrease);
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 2);
    expect(saved, ['high', 'xhigh', 'high']);
  });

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
      // 交界线 y=220 两侧的亮度差：越小说明越糊。开合途中也要一直糊着、
      // 平滑过渡，不能等动画结束才突然变糊。
      Future<double> edge() async {
        final f = await pixels(tester, key);
        return pixel(f, 360, 223).r - pixel(f, 360, 216).r;
      }

      final sharp = await edge();
      await tester.tap(find.text('打开菜单'));
      await tester.pump();
      final opening = <double>[];
      for (var i = 0; i < 11; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        opening.add(await edge());
      }
      await tester.pumpAndSettle();
      final settled = await edge();
      expect(opening[4], lessThan(sharp * .35));
      expect((opening.last - settled).abs(), lessThan(.03));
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(await edge(), lessThan(sharp * .35));
      await tester.pumpAndSettle();
      expect(selected, '2');
      expect(find.text('菜单操作 2'), findsNothing);
    });
  }
}
