import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

void main() {
  for (final width in [320.0, 400.0]) {
    testWidgets('宽度 $width 的 13 点折线图一屏内保留首尾及完整小数', (tester) async {
      const source = '''
<card><line_chart digits={1} points={Array.from({length:13},(_,i)=>({label:String(i*15),value:12-i*2}))}/></card>
''';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(width: width, child: const GugaLangView(source)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final labels = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data!)
          .toList();
      expect(labels.first, '0\n12.0');
      expect(labels.last, '180\n-12.0');
      expect(labels.length, inInclusiveRange(2, 12));
      final first = tester.getRect(find.text(labels.first));
      for (final label in labels) {
        final box = tester.getRect(find.text(label));
        expect(box.height, first.height);
        expect(box.right, lessThanOrEqualTo(width));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
