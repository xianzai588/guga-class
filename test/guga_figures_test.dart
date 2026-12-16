import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_diagram.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_view.dart';
import 'package:guga_schedule/features/ai/session.dart' show estimateTokens;

const _curves = '''
{@state a=0}
{@const reciprocal=x=>1/(x-a)}
<plot x={[-4,4]} y={[-3,3]} curves={[reciprocal,x=>Math.tan(x),{fn:x=>Math.sqrt(x),fill:true}]} marks={[[a,0,"P"]]} guides={{x:[a],y:[1]}}/>
<slider min={-1} max={1} step={0.25} bind:value={a}/>
''';

const _shape = '''
{@state h=3}
{@const pts={A:[0,0],B:[4,0],C:[4,h],D:[3.98,h]}}
<plane points={pts} segments={[["B","C"]]} polygons={[["A","B","C"]]}
 vectors={[["A","C"]]} circles={[["A",1]]} angles={[["A","B","C"]]} lengths={[["A","C"]]}/>
<slider min={2} max={6} step={1} bind:value={h}/>
''';

const _structures = '''
{@state k=0}
{@const data=[[1,2],[3,4]]}
<tiles values={data} highlight={[k]} pointer={k}/>
<tiles values={data} matrix highlight={[k]} pointer={k}/>
{@const names=["A","B","C","D"]}
<network tree nodes={names} edges={[[0,1],[0,2],[1,3]]} highlight={[k]} pointer={k}/>
<network directed nodes={names} edges={[[0,1],[1,2],[2,0],[1,3]]} highlight={[k]} pointer={k}/>
<stepper min={0} max={3} bind:value={k}/>
''';

GugaRenderProbe _probe(WidgetTester t, [double width = 320]) => GugaRenderProbe(
  view: t.view,
  width: width,
  theme: ThemeData.light(),
  media: MediaQueryData(size: Size(width, 800)),
);

Future<List<GugaFigurePainter>> _paint(
  WidgetTester t,
  String source,
  Map<String, Object?> state, {
  bool dark = false,
}) async {
  final log = GugaLangDiagnostics(checkBounds: true);
  await t.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 310,
            child: GugaLangView(
              source,
              key: UniqueKey(),
              initialControls: state,
              diagnostics: log,
            ),
          ),
        ),
      ),
    ),
  );
  expect(log.current, isNotNull);
  expect(log.renderErrors, isEmpty);
  expect(t.takeException(), isNull);
  final drawings = t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<GugaFigurePainter>()
      .toList();
  expect(drawings, isNotEmpty);
  for (final d in drawings) {
    final view = Offset.zero & d.viewBox;
    for (final (i, label) in d.labels.indexed) {
      expect(view.contains(label.bounds.topLeft), isTrue);
      expect(view.contains(label.bounds.bottomRight), isTrue);
      for (final previous in d.labels.take(i)) {
        expect(
          previous.bounds.overlaps(label.bounds),
          isFalse,
          reason: '${previous.text} / ${label.text}',
        );
      }
    }
  }
  return drawings;
}

void main() {
  testWidgets('M2B S1 小数、非对称和大偏移范围的刻度不重叠且读数可区分', (t) async {
    for (final (a, b) in [
      (-3.7, 4.9),
      (0.000001, 0.000003),
      (-0.02, 0.01),
      (10000000.1, 10000000.8),
      (-1000000.0, -10.25),
    ]) {
      final source = '<plot x={[$a,$b]} y={[$a,$b]} curves={[t=>t]}/>';
      final d = (await _paint(t, source, {})).single;
      final labels = d.labels.where((l) => double.tryParse(l.text) != null);
      for (final horizontal in [true, false]) {
        final values = labels
            .where(
              (l) => (l.bounds.center.dy > d.plotArea!.bottom) == horizontal,
            )
            .map((l) => double.parse(l.text))
            .toList();
        expect(values.toSet(), hasLength(values.length));
        expect(values.length, greaterThanOrEqualTo(2));
        for (final value in values) {
          expect(value, inInclusiveRange(a - 1e-9, b + 1e-9));
        }
      }
    }
  });
  testWidgets('M2B S3 S8 同一围栏的真实滑块同时重绘 SVG、曲线、几何和数据结构', (t) async {
    const source = '''{@state n=1}
<slider min={0} max={2} bind:value={n}/>
<plot curves={[t=>n*t]}/>
<plane points={{A:[0,0],B:[n+1,1]}} lengths={[["A","B"]]}/>
<tiles values={[[0,1,2]]} pointer={n}/>
<network nodes={["A","B","C"]} edges={[[0,1],[0,2]]} tree highlight={[n]}/>
<svg viewBox="0 0 100 50"><circle cx={10+30*n} cy={25} r={3}/></svg>''';
    final before = await _paint(t, source, {});
    expect(before, hasLength(4));
    double cx() =>
        ((t
                            .widget<InlineSvgCanvas>(
                              find.byType(InlineSvgCanvas),
                            )
                            .doc
                            .nodes
                            .single
                        as SafeSvgGroup)
                    .children
                    .single
                as SafeSvgCircle)
            .cx;
    expect(cx(), 40);
    t.widget<Slider>(find.byType(Slider)).onChanged!(2);
    await t.pumpAndSettle();
    final after = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<GugaFigurePainter>()
        .toList();
    expect(
      after[0].strokes.last.points.last,
      isNot(before[0].strokes.last.points.last),
    );
    expect(after[1].labels.first.text, '3.16');
    expect(after[2].panels[2].pointer, isTrue);
    expect(after[3].panels[2].highlighted, isTrue);
    expect(after[3].panels[1].highlighted, isFalse);
    expect(cx(), 70);
    expect(t.takeException(), isNull);
  });
  testWidgets('M2B S4 高层图误放在 SVG 内不能静默计为可见', (t) async {
    const source = '<svg viewBox="0 0 200 200"><tiles values={[[1]]}/></svg>';
    expect(
      inspectGuga(source).failed || _probe(t).check(source) != null,
      isTrue,
    );
  });
  testWidgets('M2B 公开冻结回放，同预算、无重试，记录每对输出修复前 L1', (t) async {
    final source = File(
      'test/fixtures/m2b_public.md',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final cases = source.split('\n## ').skip(1);
    expect(cases, hasLength(8));
    final errors = [0, 0];
    final probe = _probe(t);
    for (final (index, pair) in cases.indexed) {
      final blocks = RegExp(r'```guga\n[\s\S]*?\n```').allMatches(pair);
      expect(blocks, hasLength(2));
      for (final (i, m) in blocks.indexed) {
        final run = AgentRun('public')..start();
        final audit = GugaReplyAudit();
        final block = m[0]!;
        expect(estimateTokens(block), lessThanOrEqualTo(512));
        expect(block.contains('<svg'), i == 0);
        await t.runAsync(
          () => checkGugaReply(
            block,
            run: run,
            audit: audit,
            renderCheck: probe.check,
            active: () => true,
            plain: false,
            contextLimit: 32000,
            request: (_) async => '',
          ),
        );
        final r = audit.before.single;
        expect(run.budget.repairRequests, 0);
        expect(r.limited, isFalse);
        if (r.failed) errors[i]++;
        stdout.writeln(
          '公开 ${index + 1} ${i == 0 ? "svg" : "native"} ${r.summary}',
        );
        run.finish();
      }
    }
    stdout.writeln(
      'M2B L1 SVG ${errors[0]}/${cases.length}, native ${errors[1]}/${cases.length}',
    );
    expect(errors[1], 0);
    expect(errors[0], inInclusiveRange(1, 7));
  });
  testWidgets('M2B 单帧离屏耗时包含解析、求值、布局、绘制', (t) async {
    final probe = _probe(t);
    for (final (label, source) in [
      (
        'svg',
        '<svg viewBox="0 0 320 200"><line x1={10} x2={310} y1={100} y2={100}/><line x1={160} x2={160} y1={10} y2={190}/><line x1={10} x2={310} y1={190} y2={10} stroke="#2563eb"/></svg>',
      ),
      ('plot', '<plot x={[-2,2]} y={[-2,2]} curves={[x=>x]}/>'),
      ('functions+slider', _curves),
      ('plane+slider', _shape),
      ('structures+stepper', _structures),
      (
        'six curves',
        '<plot x={[-4,4]} y={[-2,2]} curves={Array.from({length:6},(_,i)=>x=>Math.sin(5*x+i))}/>',
      ),
      (
        '128 cells',
        '<tiles matrix values={Array.from({length:16},(_,i)=>Array.from({length:8},(_,j)=>i*8+j))} pointer={127}/>',
      ),
    ]) {
      final samples = <int>[];
      for (var i = 0; i < 35; i++) {
        final sw = Stopwatch()..start();
        final error = probe.check(source);
        sw.stop();
        expect(error, isNull, reason: label);
        if (i >= 5) samples.add(sw.elapsedMicroseconds);
      }
      samples.sort();
      stdout.writeln(
        'M2B $label n=30 us p50=${samples[14]} p95=${samples[28]} max=${samples.last}',
      );
    }
  });
  testWidgets('M2B S1 刻度与坐标一致，跨界轨迹裁剪、不折返连接，填充限于绘图区', (t) async {
    const source =
        '''<plot x={[-2,2]} y={[-4,4]} curves={[{points:[[-3,-6],[3,6],[3,-6],[1,-2],null,[-1,2],[-2,3]],fill:true}]} marks={[[0,0,"O"]]}/>''';
    final d = (await _paint(t, source, {})).single;
    final r = d.plotArea!;
    final lines = d.strokes.where((s) => s.clipped && s.width > 2 && !s.fill);
    expect(lines, hasLength(3));
    expect(lines.first.points.first, r.bottomLeft);
    expect(lines.first.points.last, r.topRight);
    expect(lines.elementAt(1).points.first, r.bottomRight);
    expect(d.strokes.where((s) => s.clipped && s.fill), hasLength(3));
    for (final s in d.strokes.where((s) => s.clipped)) {
      expect(s.points.every(r.inflate(1e-6).contains), isTrue);
    }
    final ticks = d.labels.where((l) => double.tryParse(l.text) != null);
    expect(ticks.length, greaterThanOrEqualTo(6));
    for (final tick in ticks) {
      final center = tick.bounds.center;
      final v = double.parse(tick.text);
      if (center.dy > r.bottom) {
        expect(center.dx, closeTo(r.left + (v + 2) / 4 * r.width, .001));
      } else {
        expect(center.dy, closeTo(r.bottom - (v + 4) / 8 * r.height, .001));
      }
    }
  });
  test('M2B S1 非对齐极点、阶跃、非有限值均断开，陡直连续函数保留，常量闭包跟踪参数', () {
    const source = '''{@state k=0.137}{@const f=t=>1/(t-k)}
<plot curves={[f,t=>Math.tan(t),t=>t<k?-1:1,t=>Math.sqrt(t),t=>9000*t]} x={[-4,4]} y={[-5,5]}/>
<slider min={-1} max={1} step={0.01} bind:value={k}/>''';
    final first = GugaParser().parse(source).evaluate();
    expect(first.drivesOutput(first.nodes.last), isTrue);
    for (final k in [0.137, -1.0, 0.0, 0.21, 1.0]) {
      final result = first.nodes.last.events['onChange']!(k);
      final curves = result.nodes.first.props['curves'] as List;
      expect(() => jsonEncode(curves), returnsNormally);
      for (final (i, poles) in [
        [k],
        [-math.pi / 2, math.pi / 2],
        [k],
      ].indexed) {
        final paths = curves[i]['paths'] as List;
        expect(paths.length, greaterThanOrEqualTo(poles.length + 1));
        for (final path in paths) {
          for (final pole in poles) {
            expect(path.first[0] < pole && path.last[0] > pole, isFalse);
          }
        }
      }
      expect(curves[3]['paths'].first.first.first, greaterThanOrEqualTo(0));
      expect(curves[4]['paths'], hasLength(1));
      expect(curves[4]['paths'].first.first.last, -5);
      expect(curves[4]['paths'].first.last.last, 5);
    }
    expect(inspectGuga('<text value={x=>x}/>').failed, isTrue);
    expect(
      inspectGuga(
        '<plot curves={[x=>Array.from({length:3000},i=>x).length]}/>',
      ).summary,
      contains('步数'),
    );
  });
  testWidgets('M2B S2 实测字框互斥且不压线，长度随参数重算、角弧在指定顶点', (t) async {
    for (final h in [2.0, 3.0, 4.0, 6.0]) {
      final d = (await _paint(t, _shape, {'h': h}, dark: h > 3)).single;
      final texts = d.labels.map((l) => l.text);
      final length = double.parse(math.sqrt(16 + h * h).toStringAsFixed(2));
      expect(
        texts,
        containsAll(['A', 'B', 'C', 'D', '90°', length == 5 ? '5' : '$length']),
      );
      final center = d.circles.where((c) => c.fill).elementAt(1).center;
      final arc = d.strokes.singleWhere((s) => s.points.length > 10);
      for (final v in arc.points) {
        expect(
          (v - center).distance,
          closeTo((arc.points.first - center).distance, .001),
        );
        expect(v.dx, lessThanOrEqualTo(center.dx + .001));
        expect(v.dy, lessThanOrEqualTo(center.dy + .001));
      }
      for (final l in d.labels) {
        for (final s in d.strokes) {
          for (var i = 1; i < s.points.length; i++) {
            final a = s.points[i - 1], b = s.points[i];
            final box = l.bounds.inflate(s.width / 2);
            final count = (a - b).distance.ceil();
            for (var j = 0; j <= count; j++) {
              if (box.contains(Offset.lerp(a, b, j / count)!)) {
                fail('${l.text} 压线');
              }
            }
          }
        }
        for (final c in d.circles) {
          for (var i = 0; i < 360; i++) {
            if (l.bounds
                .inflate(1)
                .contains(
                  c.center + Offset.fromDirection(i * math.pi / 180, c.radius),
                )) {
              fail('${l.text} 压圆');
            }
          }
        }
      }
    }
  });
  testWidgets('M2B S3 实际节点互斥，矩阵括号、树层次、指针和高亮对应每步', (t) async {
    for (var k = 0; k <= 3; k++) {
      final plots = await _paint(t, _structures, {'k': k});
      expect(plots, hasLength(4));
      expect(plots[0].strokes, isEmpty);
      expect(plots[1].strokes, hasLength(2));
      final tree = plots[2].panels;
      expect(tree[0].rect.bottom, lessThan(tree[1].rect.top));
      expect(tree[1].rect.bottom, lessThan(tree[3].rect.top));
      expect(plots[3].strokes.where((s) => s.fill), hasLength(4));
      for (final d in plots) {
        expect(d.panels, hasLength(4));
        for (final (i, p) in d.panels.indexed) {
          expect(p.highlighted, i == k);
          expect(p.pointer, i == k);
          expect(p.rect.contains(d.labels[i].bounds.topLeft), isTrue);
          expect(p.rect.contains(d.labels[i].bounds.bottomRight), isTrue);
          expect(d.panels.take(i).any((a) => a.rect.overlaps(p.rect)), isFalse);
        }
      }
    }
  });
  for (final (name, source) in [
    ('S1 多函数、非有限值和滑块', _curves),
    ('S2 近邻点、圆、角和向量', _shape),
    ('S3 网格、矩阵、树、图同步步进', _structures),
  ]) {
    testWidgets('M2B $name 每个抽样态通过离屏检查', (t) async {
      final report = inspectGuga(source, frameLimit: 4);
      expect(report.failed, isFalse, reason: report.summary);
      expect(report.ignoredAttributes, isEmpty);
      expect(report.warnings, isEmpty);
      expect(report.frames, hasLength(3));
      for (final w in [240.0, 340.0]) {
        final probe = _probe(t, w);
        for (final state in [const <String, Object?>{}, ...report.frames]) {
          expect(probe.check(source, state), isNull, reason: '$state @ $w');
        }
      }
    });
  }

  test('M2B S4 空图、无效范围、非法拓扑和抽样态越界均进入 L1', () {
    for (final source in [
      '<plot curves={[]}/>',
      '<plot curves={[x=>0/0]}/>',
      '<plot curves={[x=>100]} y={[-1,1]}/>',
      '<plot x={[3,2]} curves={[x=>x]}/>',
      '<plane points={{}}/>',
      '<tiles values={[[1],[2,3]]}/>',
      '<network nodes={["A","B"]} edges={[[0,1],[1,0]]} tree/>',
    ]) {
      final r = inspectGuga(source);
      expect(r.failed, isTrue, reason: source);
      expect(r.stage, isNot('解析'), reason: r.summary);
    }
    final r = inspectGuga(
      '{@state k=0}<tiles values={[[1,2]]} pointer={k}/><slider max={2} bind:value={k}/>',
    );
    expect(
      r.sampleFailure || r.stage == '运行抽样' && r.failed,
      isTrue,
      reason: r.summary,
    );
    expect(r.initialFailure, isFalse);
  });

  testWidgets('M2B S4 离屏溢出经正式交付检查归入修订或安全降级', (t) async {
    final run = AgentRun('local')..start();
    addTearDown(run.finish);
    final audit = GugaReplyAudit();
    final probe = _probe(t);
    const source = '<plane points={{A:[0,0],B:[1,0]}} lengths={[["A","B"]]}/>';
    expect(probe.check(source), isNull);
    final output = await t.runAsync(
      () => checkGugaReply(
        '文字\n```guga\n<box height={6}>$source</box>\n```',
        run: run,
        audit: audit,
        renderCheck: probe.check,
        active: () => true,
        plain: false,
        contextLimit: 32000,
        request: (_) async => '',
      ),
    );
    expect(audit.before.single.renderError, isNotNull);
    expect(output, contains('guga-failure'));
    expect(output, contains('文字'));
  });

  test('M2B S6 S8 通用积木与 svg 同表，同档 L1 字节稳定', () {
    for (final key in ['plot', 'plane', 'tiles', 'network', 'svg']) {
      expect(handbookProperties, contains(key));
    }
    for (final level in HandbookLevel.values) {
      final prefix = level.compose('');
      for (final tail in ['随机状态', '另一轮授权']) {
        expect(
          utf8.encode(level.compose(tail)).take(utf8.encode(prefix).length),
          utf8.encode(prefix),
        );
      }
    }
    stdout.writeln(
      'L1 ${gugaHandbook.runes.length} chars ${estimateTokens(gugaHandbook)} tokens',
    );
    expect(gugaHandbook.runes.length, lessThanOrEqualTo(9020));
  });
}
