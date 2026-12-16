// 手动运行，不参与默认 CI。详见本目录 README.md。
// flutter test --no-pub --reporter expanded --dart-define=GUGA_EDITION=full test/benchmarks/agent_local_benchmark.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_diagram.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_view.dart';
import 'package:guga_schedule/features/ai/history_window.dart';
import 'package:guga_schedule/features/ai/memory/memory_model.dart';
import 'package:guga_schedule/features/ai/memory/memory_recall.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/skills.dart';

const _seed = int.fromEnvironment('GUGA_BENCH_SEED', defaultValue: 547193);

void _report(String name, Map<String, Object> values) {
  // 不依赖 debugPrint 的异步节流，逐项保存全部测次。
  // ignore: avoid_print
  print(
    jsonEncode({
      'case': name,
      'seed': _seed,
      ...values,
      'rssBytes': ProcessInfo.currentRss,
      'processPeakRssBytes': ProcessInfo.maxRss,
    }),
  );
}

class _Samples {
  final values = <int>[];

  Future<T> measure<T>(Future<T> Function() action) async {
    final timer = Stopwatch()..start();
    final value = await action();
    values.add(timer.elapsedMicroseconds);
    return value;
  }

  void report(String name, [Map<String, Object> extra = const {}]) {
    final sorted = [...values]..sort();
    int percentile(double p) => sorted[(values.length * p).ceil() - 1];
    _report(name, {
      ...extra,
      'us': values,
      'p50us': percentile(.5),
      'p95us': percentile(.95),
    });
  }
}

Future<void> _contextAndStorage() async {
  const count = 1200;
  const remaining = 4096;
  final random = Random(_seed);
  final session = ChatSession('synthetic');
  final key = 'ID${random.nextInt(900000) + 100000}X';
  final position = 50 + random.nextInt(count ~/ 2);
  const phrases = ['颜色样本', '设备读数', '雨季记录', 'offline', 'signal', '温度', '清晨'];
  String prose() => List.generate(
    24 + random.nextInt(20),
    (_) => phrases[random.nextInt(phrases.length)],
  ).join(' ');
  _report('beforeCorpus', {
    'os': Platform.operatingSystem,
    'dart': Platform.version,
  });
  for (var i = 0; i < count; i++) {
    session.record('user', '${i == position ? key : i} ${prose()}');
    session.record('assistant', prose());
  }
  final query = '查找编号 $key 的记录';
  session.record('user', query);
  final rows = session.context;
  _report('historyLoaded', {
    'messages': rows.length,
    'utf8Bytes': utf8.encode(jsonEncode(session.toJson())).length,
    'estimatedTokens': session.tokens,
  });
  final selection = _Samples();
  var retained = 0;
  for (var i = 0; i < 7; i++) {
    final selected = await selection.measure(
      () => HistoryWindow(
        query,
        rows.length - 1,
      ).select(rows, remaining: remaining),
    );
    expect(selected.last['content'], query);
    expect(selected, contains(rows[position * 2]));
    retained = selected.length - 1;
    expect(
      estimateTokens(jsonEncode(selected.take(retained).toList())),
      lessThanOrEqualTo(remaining),
    );
  }
  selection.report('selectHistory', {
    'retained': retained,
    'historyBudget': remaining,
  });
  final dir = await Directory.systemTemp.createTemp('guga-agent-bench-');
  final file = File('${dir.path}/${session.id}.json');
  final secure = Random.secure();
  final secret = List.generate(32, (_) => secure.nextInt(256));
  ChatStorage storage() =>
      ChatStorage(root: dir, keyProvider: () async => secret);
  final writes = _Samples(), reads = _Samples();
  try {
    for (var i = 0; i < 5; i++) {
      final sender = storage();
      await writes.measure(() => sender.save(session));
      final receiver = storage();
      final result = await reads.measure(() => receiver.list(session.term));
      expect(result.single.messages, session.messages);
    }
    final encrypted = await file.readAsString();
    expect(jsonDecode(encrypted)['enc'], 'aes-256-gcm');
    expect(encrypted, isNot(contains(key)));
    writes.report('sealAndFlush', {'bytesOnDisk': await file.length()});
    reads.report('readAndOpen');
  } finally {
    if (await file.exists()) await file.delete();
    final pending = File('${file.path}.tmp');
    if (await pending.exists()) await pending.delete();
    await dir.delete();
  }
}

Future<void> _memory() async {
  final random = Random(_seed);
  final now = DateTime.utc(2026, 5, 1);
  for (final count in [100, 1000, 5000]) {
    final marker = '波导色散曲线拟合${random.nextInt(10000)}';
    final selected = random.nextInt(count);
    final corpus = [
      for (var i = 0; i < count; i++)
        MemoryItem.create(
          category: MemoryCategory.topic,
          type: MemoryType.context,
          text: i == selected
              ? '$marker 需要保留原始采样'
              : '第 $i 项训练关注时间序列与变化幅度 ${random.nextInt(9999)}',
          source: MemorySource.manual,
          now: now.subtract(Duration(minutes: i)),
        ),
    ];
    final samples = _Samples();
    for (var i = 0; i < 7; i++) {
      final result = await samples.measure(
        () async => recallMemoriesHierarchical(
          corpus,
          skill: AiSkill.study,
          query: '帮我回顾 $marker',
          now: now,
        ),
      );
      expect(result.all.map((item) => item.id), contains(corpus[selected].id));
    }
    samples.report('hierarchicalRecall', {'items': count});
  }
}

String _vector(Random random) => [
  {
    'kind': 'start',
    'version': 1,
    'root': 'root',
    'state': {
      'phase': {'type': 'number', 'min': 0, 'max': 90, 'step': 1, 'initial': 0},
    },
    'computed': {},
  },
  {
    'kind': 'node',
    'id': 'root',
    'type': 'card',
    'props': {},
    'children': ['vector', 'slider'],
  },
  {
    'kind': 'node',
    'id': 'vector',
    'type': 'vector',
    'props': {
      'description': '角位移和散点',
      'shapes': [
        for (var i = 0; i < 30; i++)
          {
            'kind': 'circle',
            'points': [
              [86 + random.nextInt(148), 48 + random.nextInt(104)],
            ],
            'pivot': [160, 100],
            'angle': {'ref': 'phase'},
            'radius': 2 + random.nextInt(3),
            'color': 'blue',
            'fill': true,
          },
        {
          'kind': 'arrow',
          'points': [
            [160, 100],
            [237, 100],
          ],
          'pivot': [160, 100],
          'angle': {'ref': 'phase'},
          'color': 'red',
        },
        {
          'kind': 'label',
          'points': [
            [30, 22],
          ],
          'text': '<<phase>>°',
        },
      ],
    },
  },
  {
    'kind': 'node',
    'id': 'slider',
    'type': 'slider',
    'props': {'label': '转角', 'bind': 'phase'},
  },
  {'kind': 'end'},
].map(jsonEncode).join('\n');

Future<void> _render(WidgetTester tester) async {
  const font = String.fromEnvironment('GUGA_BENCH_FONT');
  if (font.isNotEmpty) {
    await tester.runAsync(() async {
      final loader = FontLoader('BenchFont')
        ..addFont(File(font).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    });
  }
  _report('renderSettings', {
    'customFont': font.isNotEmpty,
    'logicalWidth': 390,
  });
  final random = Random(_seed);
  final svg = [
    '<svg viewBox="0 0 320 200" xmlns="http://www.w3.org/2000/svg">',
    '<title>空间分布</title>',
    for (var i = 0; i < 48; i++)
      '<circle cx="${10 + random.nextInt(300)}" cy="${10 + random.nextInt(180)}" r="4" fill="#086bd1"/>',
    '</svg>',
  ].join();
  final vector = _vector(random);
  final svgParse = _Samples(), vectorParse = _Samples();
  for (var i = 0; i < 12; i++) {
    final doc = await svgParse.measure(() async => parseSafeSvg(svg));
    expect(doc!.nodes, hasLength(48));
    await vectorParse.measure(() async => parseGugaUiJsonl(vector));
  }
  svgParse.report('svgParse', {'shapes': 48});
  vectorParse.report('vectorParseValidate', {'shapes': 32});
  final boundary = GlobalKey();
  Future<void> mount(Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: font.isEmpty ? null : ThemeData(fontFamily: 'BenchFont'),
      home: Scaffold(
        body: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: RepaintBoundary(key: boundary, child: child),
          ),
        ),
      ),
    ),
  );
  Future<List<int>> pixels(String name) async {
    final node =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await node.toImage();
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = data!.buffer.asUint8List();
        final output = Directory(font.isEmpty ? 'build/ai4' : 'build/ai4/font');
        await output.create(recursive: true);
        await File('${output.path}/$name.png').writeAsBytes(bytes);
        return bytes;
      } finally {
        image.dispose();
      }
    }))!;
  }

  final svgMount = _Samples(), vectorMount = _Samples();
  final parsed = parseSafeSvg(svg)!;
  await svgMount.measure(() => mount(SvgDiagramCard(parsed)));
  svgMount.report('svgFirstPump');
  expect(find.byKey(const ValueKey('guga-svg-canvas')), findsOneWidget);
  await pixels('bench-svg');
  await vectorMount.measure(
    () => mount(
      GugaUiRenderer(
        raw: vector,
        scopeKey: 'sample',
        fallback: (_) => const Text('不可用'),
      ),
    ),
  );
  vectorMount.report('vectorFirstPump');
  expect(find.byKey(const ValueKey('guga-vector-vector')), findsOneWidget);
  final first = await pixels('bench-vector-start');
  final slider = find.byKey(const ValueKey('guga-slider-phase'));
  final updates = _Samples();
  for (var i = 1; i <= 90; i++) {
    final control = tester.widget<Slider>(slider);
    await updates.measure(() async {
      control.onChanged!(i.toDouble());
      await tester.pump(const Duration(milliseconds: 16));
    });
    expect(tester.widget<Slider>(slider).value, i.toDouble());
  }
  await tester.pumpAndSettle();
  final last = await pixels('bench-vector-end');
  expect(last, isNot(orderedEquals(first)));
  expect(tester.takeException(), isNull);
  updates.report('sliderChangedAndPump', {'updates': 90});
}

void main() {
  test('历史窗口与加密会话的主机基准', _contextAndStorage);
  test('分层记忆检索的主机基准', _memory);
  testWidgets('静态图与滑块联动的绘制基准', _render);
}
