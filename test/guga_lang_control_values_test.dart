import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

const _source = '''
{@state x=95}
<slider label="滑动" min={80} max={100} step={2} unit="%" bind:value={x}/>
<stepper label="步进" min={80} max={100} step={2} unit="%" bind:value={x}/>
<text>结果{x*2}</text>
<button onClick={()=>x=93}>设为93</button>
''';

Future<void> _show(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: GugaLangView(_source))),
  );
  await tester.pumpAndSettle();
}

void _expectValue(WidgetTester tester, int value) {
  expect(find.text('$value %'), findsOneWidget);
  expect(find.text('步进 $value %'), findsOneWidget);
  expect(find.text('结果${value * 2}'), findsOneWidget);
  final slider = tester.widget<Slider>(find.byType(Slider));
  expect(slider.value, value);
  expect(slider.divisions, value.isOdd ? isNull : 10);
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('初值在两档间时滑块、步进器、公式读数一致，拖到相邻档能生效', (tester) async {
    await _show(tester);
    _expectValue(tester, 95);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(96);
    await tester.pumpAndSettle();
    _expectValue(tester, 96);
    await tester.tap(find.text('设为93'));
    await tester.pumpAndSettle();
    _expectValue(tester, 93);
  });

  for (final next in [true, false]) {
    testWidgets('步进器从两个刻度之间向${next ? '后' : '前'}移动到最近的刻度', (tester) async {
      await _show(tester);
      final key = ValueKey('guga-step-${next ? 'next' : 'prev'}-x');
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      _expectValue(tester, next ? 96 : 94);
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      _expectValue(tester, next ? 98 : 92);
    });
  }
}
