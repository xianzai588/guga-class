// flutter test tool/lang_layout_fuzz_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

const _containers = [
  'card',
  'box',
  'row',
  'col',
  'grid',
  'grid-item',
  'list-item',
];
const _content = [
  '<spacer/>',
  '<box flex={1}><text>弹性</text></box>',
  '<button block>操作</button>',
  '<svg width="100%" viewBox="0 0 100 32"><circle cx={12} cy={12} r={8}/></svg>',
  '<svg width="76px" viewBox="0 0 76 24"><rect width={42} height={18}/></svg>',
  '<box width="74%" height={12}/>',
  '<box size="18px"/>',
  '<text>这是一段需要在有限宽度下自动换行的长文本 LongUnbrokenWordsToTestWrapping。</text>',
  r'<math block value="\frac{12}{34}+\theta"/>',
];

String _wrap(String tag, String child) {
  // 每层都有兄弟节点，覆盖共享宽度、固定图例以及多层网格的约束传播。
  if (tag == 'row') {
    return '<row gap={4}><box size={10}/>$child<caption>值</caption></row>';
  }
  if (tag == 'grid') {
    return '<grid columns={2} gap={6}>$child<box size={10}/></grid>';
  }
  return '<$tag>$child</$tag>';
}

void main() {
  testWidgets('全部有序二层和三层嵌套、九种内容、三档宽度', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var count = 0;
    for (final width in [320.0, 400.0, 600.0]) {
      t.view.physicalSize = Size(width, 50000);
      for (final outer in _containers) {
        for (final middle in _containers) {
          for (final inner in [null, ..._containers]) {
            final cases = [
              for (final body in _content)
                (
                  _wrap(
                    outer,
                    _wrap(middle, inner == null ? body : _wrap(inner, body)),
                  ),
                  GugaLangDiagnostics(),
                ),
            ];
            await t.pumpWidget(
              MaterialApp(
                home: Material(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (source, log) in cases)
                          GugaLangView(source, diagnostics: log),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await t.pump();
            final label = '$width $outer / $middle / $inner';
            expect(t.takeException(), isNull, reason: label);
            expect(find.text('图解暂时无法显示'), findsNothing, reason: label);
            for (final (source, log) in cases) {
              expect(log.current, isNotNull, reason: source);
              expect(log.renderErrors, isEmpty, reason: '$width $source');
              count++;
            }
          }
        }
      }
    }
    expect(count, 10584);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
