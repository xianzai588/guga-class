import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_boundary.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/reply_blocks.dart';

const bad = '<box height={2}><box height={40}/></box>';
const bars =
    '<box border padding={12}><row align="center" gap={10}><caption>甲</caption>'
    '<row gap={4}>{#each [1,1,0,0] as on}<box size="18px" radius="sm" background={on?"#3b82f6":"surface-secondary"}/>{/each}</row>'
    '<spacer/><caption>42</caption></row></box>';

class _Fault extends LeafRenderObjectWidget {
  const _Fault(this.layout);
  final bool layout;
  @override
  RenderObject createRenderObject(BuildContext context) => _Broken(layout);
}

class _Broken extends RenderBox {
  _Broken(this.failLayout);
  final bool failLayout;
  @override
  void performLayout() {
    if (failLayout) throw StateError('布局故障');
    size = constraints.constrain(const Size(20, 20));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      throw StateError('绘制故障');
}

void main() {
  final parser = GugaParser();
  Object? value(GugaTemplate t) => t.evaluate().allNodes.last.props['value'];
  test('两种引号属性逐字保留 TeX，实体只解码一次，前缀和无围栏一致', () {
    const tex = r'\frac \varphi \sin \theta \nabla \beta \times \text{中文}';
    for (final quote in ['"', "'"]) {
      final tag = '<math block value=$quote$tex &amp;gt; &quot;\\$quote/>';
      final raw = '<card>$tag</card>';
      final block = replyBlocks('正文\n$raw\n尾段').single;
      expect(block.source, raw);
      expect(block.raw, isTrue);
      for (final t in [
        parser.parse(block.source),
        parser.parsePrefix('<card>$tag'),
        parser.parse('```guga\n$tag\n```'),
      ]) {
        expect(value(t), '$tex &gt; "\\');
      }
      expect(
        parser
            .parsePrefix('<card><math value=$quote$tex')
            .evaluate()
            .allNodes
            .length,
        1,
      );
    }
    expect(value(parser.parse('<math value="x\ny"/>')), 'x\ny');
    expect(
      () => parser.parse('<math value="${'x' * 8001}"/>'),
      throwsA(isA<GugaLangException>()),
    );
  });
  test('JS 字符串与模板字符串继续支持转义', () {
    for (final attr in [r'"\frac"', r'{"\\frac"}', r'{`\\frac`}']) {
      expect(value(parser.parse('<math value=$attr/>')), r'\frac');
    }
    expect(value(parser.parse(r'<math value={"\n"}/>')), '\n');
  });
  testWidgets('嵌套色块行预留 84 像素，读数贴右', (t) async {
    final log = GugaLangDiagnostics();
    for (final width in [320.0, 400.0, 600.0]) {
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: GugaLangView(bars, diagnostics: log),
            ),
          ),
        ),
      );
      await t.pump();
      expect(log.renderErrors, isEmpty);
      final nodes = log.current!.allNodes.where(
        (n) => n.type == 'box' && n.props.containsKey('size'),
      );
      expect(nodes, hasLength(4));
      final rects = nodes
          .map(
            (n) => t.getRect(
              find.byWidgetPredicate(
                (w) => w is Builder && w.key == ValueKey(n.path),
              ),
            ),
          )
          .toList();
      for (final rect in rects) {
        expect(rect.size, const Size.square(18));
      }
      expect(rects.last.right - rects.first.left, 84);
      expect(
        t.getTopRight(find.text('42')).dx,
        closeTo(400 + width / 2 - 13, .01),
      );
    }
  });
  for (final layout in [true, false]) {
    testWidgets('图解内独立重绘边界的${layout ? "布局" : "绘制"}异常能归属到对应图解', (t) async {
      final errors = <String>[];
      final previous = FlutterError.onError;
      await t.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              GugaRenderBoundary(
                onError: errors.add,
                child: RepaintBoundary(child: _Fault(layout)),
              ),
              const Text('邻居'),
            ],
          ),
        ),
      );
      expect(errors.single, contains(layout ? '布局故障' : '绘制故障'));
      expect(t.takeException(), isNull);
      expect(find.text('邻居'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      expect(FlutterError.onError, previous);
    });
  }
  testWidgets('图解外的异常仍交给现有处理器', (t) async {
    final log = GugaLangDiagnostics();
    await t.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            GugaLangView('<text>独立图</text>', diagnostics: log),
            const _Fault(false),
          ],
        ),
      ),
    );
    expect(
      t.takeException(),
      isA<StateError>().having((e) => e.message, '原文', '绘制故障'),
    );
    expect(log.renderErrors, isEmpty);
    expect(find.text('独立图'), findsOneWidget);
  });

  testWidgets('共享状态的无围栏图各自隔离布局异常', (t) async {
    const group = '<box>{@state x=1}$bad</box>\n<card>正常图 {x}</card>';
    expect(replyBlocks(group).single.roots, 2);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: GugaLangView(group, unfenced: true)),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('图解暂时无法显示'), findsOneWidget);
    expect(find.text('正常图 1'), findsOneWidget);
  });

  testWidgets('只替换失败的图，保留首因和源码', (t) async {
    final log = GugaLangDiagnostics();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Text('前文'),
              GugaLangView(bad, diagnostics: log),
              const GugaLangView('<text>正常图</text>'),
              const Text('后文'),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(log.renderErrors.single, contains('RenderFlex overflowed'));
    expect(find.text('正常图'), findsOneWidget);
    expect(find.text('前文'), findsOneWidget);
    expect(find.text('后文'), findsOneWidget);
    await t.tap(find.text('图解暂时无法显示'));
    await t.pumpAndSettle();
    expect(find.textContaining('RenderFlex overflowed'), findsOneWidget);
    expect(find.text(bad), findsOneWidget);
  });
  testWidgets('离屏首帧按相同约束捕获原始异常，后续图正常', (t) async {
    final probe = GugaRenderProbe(
      view: t.view,
      width: 368,
      theme: ThemeData(),
      media: MediaQueryData.fromView(t.view),
    );
    expect(probe.check(bad), contains('RenderFlex overflowed'));
    expect(probe.check(bars), isNull);
    expect(probe.check(r'<math block value="\frac{dx}{dt}"/>'), isNull);
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
