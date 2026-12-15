import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';

const _drawing = ValueKey('guga-vector-drawing');
const _description = '观察标注和方向变化';

String _document(
  List<Map<String, Object>> shapes, {
  Map<String, Object> state = const {},
  Map<String, Object>? slider,
  Map<String, Object>? stepper,
}) => [
  {
    'kind': 'start',
    'version': 1,
    'root': 'root',
    'state': state,
    'computed': {},
  },
  {
    'kind': 'node',
    'id': 'root',
    'type': 'card',
    'props': {},
    'children': [
      'drawing',
      if (slider != null) 'slider',
      if (stepper != null) 'steps',
    ],
  },
  {
    'kind': 'node',
    'id': 'drawing',
    'type': 'vector',
    'props': {'description': _description, 'shapes': shapes},
  },
  if (slider != null)
    {'kind': 'node', 'id': 'slider', 'type': 'slider', 'props': slider},
  if (stepper != null)
    {'kind': 'node', 'id': 'steps', 'type': 'stepper', 'props': stepper},
  {'kind': 'end'},
].map(jsonEncode).join('\n');

Future<GlobalKey> _mount(
  WidgetTester tester,
  String raw, {
  bool dark = false,
  double width = 396,
  double textScale = 1,
  double? labelSpacing,
}) async {
  final boundary = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        textTheme: labelSpacing == null
            ? null
            : TextTheme(bodyMedium: TextStyle(letterSpacing: labelSpacing)),
      ),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: RepaintBoundary(
                key: boundary,
                child: GugaUiRenderer(
                  raw: raw,
                  scopeKey: 'scene',
                  fallback: (_) => const Text('组件不可用'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('组件不可用'), findsNothing);
  expect(tester.takeException(), isNull);
  return boundary;
}

// 从实际渲染器读取逻辑坐标附近的像素，以验证绘制方向和次序而非只检查节点树。
class _Frame {
  const _Frame(this.bytes, this.width, this.viewport);
  final Uint8List bytes;
  final int width;
  final Rect viewport;

  Color at(double x, double y) {
    // 上下各预留两个逻辑像素给视口边缘的描边，原点位于图框中心左上方。
    final scale = (viewport.height - 4) / 200;
    final dx = (viewport.center.dx + (x - 160) * scale).floor();
    final dy = (viewport.center.dy + (y - 100) * scale).floor();
    final i = (dy * width + dx) * 4;
    return Color.fromARGB(bytes[i + 3], bytes[i], bytes[i + 1], bytes[i + 2]);
  }

  bool blue(double x, double y) {
    for (int dy = -3; dy <= 3; dy++) {
      for (int dx = -3; dx <= 3; dx++) {
        final c = at(x + dx, y + dy);
        if (c.b - c.r > .25 && c.b > c.g) return true;
      }
    }
    return false;
  }
}

Future<_Frame> _capture(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final box = tester.renderObject<RenderBox>(find.byKey(_drawing));
  final rect = box.localToGlobal(Offset.zero, ancestor: boundary) & box.size;
  final frame = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return _Frame(data!.buffer.asUint8List(), image.width, rect);
    } finally {
      image.dispose();
    }
  });
  return frame!;
}

void main() {
  testWidgets('画布标注继承正文排版，主题字距变化实际影响绘制', (tester) async {
    final doc = _document([
      {
        'kind': 'label',
        'points': [
          [160, 100],
        ],
        'text': 'ABCD',
        'color': 'blue',
      },
    ]);
    Future<int> inkWidth(double spacing) async {
      final frame = await _capture(
        tester,
        await _mount(tester, doc, labelSpacing: spacing),
      );
      final columns = [
        for (var x = 20; x < 300; x++)
          if (frame.blue(x.toDouble(), 100)) x,
      ];
      expect(columns, isNotEmpty);
      return columns.last - columns.first;
    }

    final normal = await inkWidth(0);
    expect(await inkWidth(6), greaterThan(normal + 6));
  });

  testWidgets('矢量原语按声明顺序绘制，填充、轮廓和两种曲线不串位', (tester) async {
    final doc = _document([
      {
        'kind': 'rect',
        'points': [
          [20, 20],
          [100, 90],
        ],
        'fill': true,
        'color': 'red',
      },
      {
        'kind': 'circle',
        'points': [
          [60, 55],
        ],
        'radius': 20,
        'fill': true,
        'color': 'blue',
      },
      {
        'kind': 'ellipse',
        'points': [
          [120, 20],
          [220, 90],
        ],
        'fill': false,
        'color': 'blue',
      },
      {
        'kind': 'polygon',
        'points': [
          [235, 90],
          [270, 20],
          [305, 90],
        ],
        'fill': true,
        'color': 'blue',
      },
      {
        'kind': 'curve',
        'points': [
          [20, 160],
          [70, 80],
          [120, 160],
        ],
        'color': 'blue',
      },
      {
        'kind': 'curve',
        'points': [
          [140, 160],
          [160, 120],
          [200, 120],
          [220, 160],
        ],
        'color': 'blue',
      },
      {
        'kind': 'polyline',
        'points': [
          [240, 170],
          [270, 125],
          [300, 170],
        ],
        'color': 'blue',
      },
      {
        'kind': 'line',
        'points': [
          [20, 188],
          [300, 188],
        ],
        'dashed': true,
        'color': 'blue',
      },
    ]);
    final key = await _mount(tester, doc);
    expect(find.text('模型示意'), findsOneWidget);
    final frame = await _capture(tester, key);
    expect(frame.viewport.width / frame.viewport.height, closeTo(1.6, .01));
    final back = frame.at(30, 55), front = frame.at(60, 55);
    expect(back.r, greaterThan(back.b));
    expect(front.b, greaterThan(front.r));
    for (final p in [
      (80.0, 55.0),
      (120.0, 55.0),
      (270.0, 90.0),
      (70.0, 120.0),
      (180.0, 130.0),
      (270.0, 125.0),
    ]) {
      expect(frame.blue(p.$1, p.$2), isTrue, reason: '坐标 $p 未找到对应描边');
    }
    expect(frame.blue(170, 55), false);
    final row = [for (var i = 30; i < 285; i++) frame.at(i.toDouble(), 188)];
    final ink = row.where((c) => c.b - c.r > .25).length;
    expect(ink, inInclusiveRange(50, 220));
  });

  testWidgets('步进控件可逆切换，绕边缘转出视口时不强行吸附或遗留旧帧', (tester) async {
    const rotation = {
      'op': 'mul',
      'args': [
        90,
        {'ref': 'step'},
      ],
    };
    final doc = _document(
      [
        {
          'kind': 'line',
          'points': [
            [0, 100],
            [320, 100],
          ],
          'color': 'gray',
        },
        {
          'kind': 'circle',
          'points': [
            [226, 90],
          ],
          'radius': 5,
          'fill': true,
          'pivot': [0, 0],
          'angle': rotation,
          'color': 'blue',
        },
        {
          'kind': 'label',
          'points': [
            [226, 52],
          ],
          'text': '跟随标注',
          'angle': rotation,
          'pivot': [0, 0],
        },
      ],
      state: {
        'step': {'type': 'number', 'min': 0, 'max': 2, 'step': 1, 'initial': 0},
      },
      stepper: {'label': '阶段', 'bind': 'step'},
    );
    final key = await _mount(tester, doc, textScale: 1.5);
    expect(find.text('跟随标注'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('$_description.*跟随标注')),
      findsOneWidget,
    );
    expect((await _capture(tester, key)).blue(226, 90), true);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    final moved = await _capture(tester, key);
    expect(moved.blue(226, 90), false);
    expect(moved.blue(4, 196), false);
    expect(find.text('跟随标注'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('$_description.*跟随标注')), findsNothing);
    await tester.tap(find.text('上一步'));
    await tester.pumpAndSettle();
    expect((await _capture(tester, key)).blue(226, 90), true);
    expect(find.text('跟随标注'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('滑块联动顺时针旋转和标注，明暗主题均能实际重绘', (tester) async {
    final doc = _document(
      [
        {
          'kind': 'arrow',
          'points': [
            [160, 100],
            [232, 100],
          ],
          'pivot': [160, 100],
          'angle': {'ref': 'turn'},
          'color': 'blue',
        },
        {
          'kind': 'label',
          'points': [
            [90, 40],
          ],
          'text': '转角 <<turn>>°',
        },
      ],
      state: {
        'turn': {
          'type': 'number',
          'min': 0,
          'max': 90,
          'step': 1,
          'initial': 0,
        },
      },
      slider: {'label': '角度', 'bind': 'turn'},
    );
    for (final dark in [false, true]) {
      final key = await _mount(tester, doc, dark: dark);
      final before = await _capture(tester, key);
      expect(before.blue(202, 100), true);
      expect(before.blue(160, 142), false);
      expect(
        find.bySemanticsLabel(RegExp('$_description.*转角 0°')),
        findsOneWidget,
      );
      await tester.drag(find.byType(Slider), const Offset(360, 0));
      await tester.pumpAndSettle();
      final after = await _capture(tester, key);
      expect(after.blue(202, 100), false);
      expect(after.blue(160, 142), true);
      expect(
        find.bySemanticsLabel(RegExp('$_description.*转角 90°')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('窄屏大字完整提供边缘标签，空帧可通过同一张卡的参数恢复', (tester) async {
    const visible = {
      'op': 'gt',
      'args': [
        {'ref': 'level'},
        0,
      ],
    };
    const label = '边界上的说明文字';
    final doc = _document(
      [
        {
          'kind': 'circle',
          'points': [
            [130, 130],
          ],
          'radius': {
            'op': 'add',
            'args': [
              10,
              {'ref': 'level'},
            ],
          },
          'visible': visible,
          'color': 'teal',
        },
        {
          'kind': 'label',
          'points': [
            [318, 2],
          ],
          'visible': visible,
          'angle': 30,
          'pivot': [318, 2],
          'text': label,
        },
      ],
      state: {
        'level': {
          'type': 'number',
          'min': 0,
          'max': 30,
          'step': 1,
          'initial': 0,
        },
      },
      slider: {'label': '范围', 'bind': 'level'},
    );
    await _mount(tester, doc, dark: true, width: 244, textScale: 1.9);
    expect(find.text('当前状态没有可见图形'), findsOneWidget);
    expect(find.byKey(_drawing), findsNothing);
    expect(find.text(label), findsNothing);
    await tester.drag(find.byType(Slider), const Offset(220, 0));
    await tester.pumpAndSettle();
    expect(find.text(label), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('$_description.*$label')),
      findsOneWidget,
    );
    expect(find.byKey(_drawing), findsOneWidget);
    await tester.drag(find.byType(Slider), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(find.text('当前状态没有可见图形'), findsOneWidget);
    expect(find.byKey(_drawing), findsNothing);
    expect(find.text(label), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('$_description.*$label')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
