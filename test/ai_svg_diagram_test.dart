import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/figure_context.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_diagram.dart';
import 'package:guga_schedule/features/ai/generative_ui/svg_view.dart';

const _sampleSvg = '''
<svg viewBox="0 0 420 260" xmlns="http://www.w3.org/2000/svg">
  <title>交互过程示意</title>
  <desc>双方通过确认信号完成状态同步。</desc>
  <defs>
    <marker id="arrowBlue" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto">
      <path d="M 0 0 L 10 5 L 0 10 Z" fill="#2563eb"/>
    </marker>
    <marker id="arrowGreen" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 0 0 L 10 5 L 0 10 Z" fill="context-stroke"/>
    </marker>
  </defs>
  <rect x="30" y="16" width="110" height="36" rx="10" fill="#f1f5f9" stroke="#94a3b8" stroke-width="1.5"/>
  <text x="85" y="34" text-anchor="middle" dominant-baseline="middle" font-size="14" font-weight="600" fill="#1e293b">发送方</text>
  <rect x="280" y="16" width="110" height="36" rx="10" fill="#eff6ff" stroke="#2563eb" stroke-width="1.5"/>
  <text x="335" y="34" text-anchor="middle" dominant-baseline="middle" font-size="14" font-weight="600" fill="#1d4ed8">接收方</text>
  <line x1="85" y1="52" x2="85" y2="230" stroke="#94a3b8" stroke-dasharray="6,4" stroke-width="1.5"/>
  <line x1="335" y1="52" x2="335" y2="230" stroke="#94a3b8" stroke-dasharray="6,4" stroke-width="1.5"/>
  <line x1="85" y1="95" x2="330" y2="120" stroke="#2563eb" stroke-width="2" marker-end="url(#arrowBlue)"/>
  <text x="210" y="96" text-anchor="middle" font-size="13" fill="#2563eb">① 请求信号</text>
  <path d="M 335 160 Q 210 175 90 190" fill="none" stroke="#16a34a" stroke-width="2" marker-end="url(#arrowGreen)"/>
  <text x="210" y="164" text-anchor="middle" font-size="13" fill="#16a34a">② 确认回执</text>
</svg>
''';

void main() {
  test('白名单解析静态 SVG，提取标题、图注、标注、路径和箭头定义', () {
    final doc = parseSafeSvg(_sampleSvg);
    expect(doc, isNotNull);
    expect(doc!.width, 420);
    expect(doc.height, 260);
    expect(doc.title, '交互过程示意');
    expect(doc.description, '双方通过确认信号完成状态同步。');
    expect(doc.markers.keys, containsAll(['arrowBlue', 'arrowGreen']));
    expect(doc.labels, containsAll(['发送方', '接收方', '① 请求信号', '② 确认回执']));
    expect(doc.semanticSummary, contains('交互过程示意'));
    expect(doc.semanticSummary, contains('发送方'));
  });

  test('自动剔除冗余外层灰白背景框，并紧贴实际内容裁去多余留白', () {
    const padded = '''
<svg viewBox="0 0 720 320" xmlns="http://www.w3.org/2000/svg">
  <rect x="0" y="0" width="720" height="320" rx="16" fill="#f8fafc" stroke="#e2e8f0"/>
  <rect x="180" y="70" width="120" height="44" rx="8" fill="#eff6ff" stroke="#2563eb"/>
  <text x="240" y="92" text-anchor="middle" dominant-baseline="middle" font-size="14" fill="#1d4ed8">起点</text>
  <rect x="420" y="180" width="120" height="44" rx="8" fill="#ecfdf5" stroke="#16a34a"/>
  <text x="480" y="202" text-anchor="middle" dominant-baseline="middle" font-size="14" fill="#15803d">终点</text>
  <line x1="300" y1="92" x2="420" y2="202" stroke="#2563eb" stroke-width="2"/>
</svg>
''';
    final doc = parseSafeSvg(padded);
    expect(doc, isNotNull);
    // 移除了最外层整幅背景矩形，避免卡片里再套一层灰框。
    expect(doc!.nodes.whereType<SafeSvgRect>().length, 2);
    // 自动裁去左右大片空白，显著放大移动端有效绘制面积。
    expect(doc.fitWidth, lessThan(420));
    expect(doc.fitHeight, lessThan(200));
    expect(doc.fitMinX, greaterThan(140));
    expect(doc.fitMinY, greaterThan(40));
  });

  test('严格拒绝脚本、事件、外链、图片、嵌入 HTML 和伪造本机验算声明', () {
    for (final unsafe in [
      '<svg viewBox="0 0 100 100"><script>alert(1)</script></svg>',
      '<svg viewBox="0 0 100 100"><rect width="50" height="50" onclick="x()"/></svg>',
      '<svg viewBox="0 0 100 100"><foreignObject width="50" height="50"><div>hi</div></foreignObject></svg>',
      '<svg viewBox="0 0 100 100"><image href="https://example.com/a.png"/></svg>',
      '<svg viewBox="0 0 100 100"><a href="javascript:alert(1)"><rect width="20" height="20"/></a></svg>',
      '<svg viewBox="0 0 100 100"><style>rect{fill:red}</style><rect width="20" height="20"/></svg>',
      '<svg viewBox="0 0 100 100"><text x="10" y="20">本机已验算正确</text></svg>',
      '<svg viewBox="0 0 10 10"><rect width="5" height="5"/></svg>',
      'not an svg at all',
    ]) {
      expect(parseSafeSvg(unsafe), isNull, reason: unsafe);
    }
  });

  test('流式阶段隐藏未闭合 SVG 源码，完成后保留合法图解并拦截禁图与恶意图', () {
    final inline = InlineUiReply(
      basic: false,
      allowFigures: true,
      explaining: true,
      question: '讲解状态同步',
    );
    const partial = '先看直觉。\n\n```svg\n<svg viewBox="0 0 300 180"><rect';
    final during = inline.present(partial, streaming: true);
    expect(during, '先看直觉。');
    expect(inline.composing, isTrue);

    const full = '先看直觉。\n\n```svg\n$_sampleSvg```\n\n再看原因。';
    final done = inline.present(full, streaming: false);
    expect(done, contains('```svg'));
    expect(inline.hasFigure, isTrue);

    final declined = InlineUiReply(
      basic: false,
      allowFigures: false,
      explaining: true,
      question: '只要纯文字',
    );
    final stripped = declined.present(full, streaming: false);
    expect(stripped, isNot(contains('<svg')));
    expect(stripped, contains('先看直觉'));

    final bad = inline.present(
      '正文。\n\n```svg\n<svg viewBox="0 0 100 100"><script>bad()</script></svg>\n```\n\n结语。',
      streaming: false,
    );
    expect(bad, isNot(contains('<script')));
    expect(bad, contains('正文'));
    expect(bad, contains('结语'));
  });

  test('figureContext 与 copyableReply 压缩 SVG 为可读摘要，不外泄源码', () {
    const reply = '先看图解：\n\n```svg\n$_sampleSvg```\n\n总结如上。';
    final summary = figureContext(reply);
    expect(summary, contains('〔示意图，仅作参考：'));
    expect(summary, contains('交互过程示意'));
    expect(summary, isNot(contains('<svg')));
    expect(summary, isNot(contains('marker-end')));

    final copied = copyableReply(reply);
    expect(copied, contains('[示意图]'));
    expect(copied, isNot(contains('<svg')));
  });

  testWidgets('Answer 原生渲染 SVG 卡片，支持明暗主题和点击缩放预览', (tester) async {
    const text = '先建立直觉。\n\n```svg\n$_sampleSvg```\n\n继续解释边界。';
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 340,
                child: Answer(text),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SvgDiagramCard), findsOneWidget);
      expect(find.byKey(const ValueKey('guga-svg-canvas')), findsOneWidget);
      expect(find.text('双方通过确认信号完成状态同步。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.byType(SvgDiagramCard));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('交互过程示意'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
  });

  testWidgets('窄屏下 Markdown 表格与 guga-ui 表格自动换行且不产生溢出', (tester) async {
    const mdTable = '''
| 对比 | TCP | UDP |
| --- | --- | --- |
| 交付保证 | 提供可靠、有序的字节流 | 本身不保证可靠性与顺序 |
| 使用特点 | 适合需要可靠有序传输的应用 | 适合由应用自行控制实时性的场景 |
''';
    const uiTable = '''
{"kind":"start","version":1,"root":"root","state":{},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{},"children":["t"]}
{"kind":"node","id":"t","type":"table","props":{"columns":["阶段","发送与接收情况","接收方输出"],"rows":[["首次发送","ABC 丢失，DEF 到达并暂存","暂无"],["重传缺失数据","ABC 到达，TCP 按序整理","ABCDEF"]]}}
{"kind":"end"}
''';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: 320,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Answer(mdTable),
                  const SizedBox(height: 16),
                  GugaUiRenderer(
                    raw: uiTable,
                    scopeKey: 'table-wrap-test',
                    fallback: (_) => const Text('fallback'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ABCDEF'), findsOneWidget);
    expect(find.text('接收方输出'), findsOneWidget);
    expect(find.text('本身不保证可靠性与顺序'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
