import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';

Rect word(WidgetTester t, String value) {
  for (final element in find.byType(EditableText).evaluate()) {
    final text = (element.widget as EditableText).controller.text;
    final index = text.indexOf(value);
    if (index < 0) continue;
    final render = (element as StatefulElement).state as EditableTextState;
    final box = render.renderEditable;
    final boxes = box.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + value.length),
    );
    expect(boxes, isNotEmpty);
    final first = boxes.first.toRect();
    for (final part in boxes.skip(1)) {
      expect(
        part.toRect().center.dy,
        closeTo(first.center.dy, 1),
        reason: '词内断行 $value $boxes',
      );
    }
    return boxes
        .map((b) => b.toRect())
        .reduce((a, b) => a.expandToInclude(b))
        .shift(box.localToGlobal(Offset.zero));
  }
  throw StateError('正文中没有 $value');
}

Future<void> showAnswer(WidgetTester t, String text, double width) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(width: width, child: Answer(text)),
      ),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  expect(find.byType(Math), findsOneWidget);
}

void main() {
  for (final (name, text, before, after) in [
    (
      '列表项',
      r'- $d_\perp$: perpendicular distance from the centre to the line of action of the force.',
      '',
      ':',
    ),
    (
      '英文单位',
      r'Heat $Q = 100\ \text{J}$ flows from the warmer body to the cooler one.',
      'Heat',
      'flows',
    ),
    ('中文', r'当温度 $T_1$ 升高时，分子热运动更剧烈，平均动能也会增加。', '当温度', '升高时'),
  ]) {
    testWidgets('M4 S8 $name 行内公式和相邻文字同行，余文正常折行', (t) async {
      await showAnswer(t, text, 400);
      final formula = t.getRect(find.byType(Math));
      final tail = word(t, after);
      expect(
        tail.center.dy,
        inInclusiveRange(formula.top, formula.bottom),
        reason: '公式 $formula 后文 $tail',
      );
      expect(tail.left, greaterThanOrEqualTo(formula.right - 1));
      if (before.isNotEmpty) {
        final head = word(t, before);
        expect(head.center.dy, closeTo(tail.center.dy, 1));
        expect(head.right, lessThanOrEqualTo(formula.left + 1));
      }
      if (after == ':') {
        expect(word(t, 'perpendicular').center.dy, closeTo(tail.center.dy, 1));
      }
      expect(
        word(t, text.substring(text.length - 2)).top,
        greaterThan(tail.top),
      );
    });
  }
  testWidgets('M4 S8 流式段落与公式共享行框', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: Answer(
              r'Heat $Q = 100\ \text{J}$ flows from a warmer object.',
              streaming: true,
            ),
          ),
        ),
      ),
    );
    await t.pump();
    final formula = t.getRect(find.byType(Math));
    final prose = t.renderObject<RenderParagraph>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('flows'),
      ),
    );
    final at = prose.text.toPlainText().indexOf('flows');
    final box = prose
        .getBoxesForSelection(
          TextSelection(baseOffset: at, extentOffset: at + 5),
        )
        .single
        .toRect();
    expect(
      prose.localToGlobal(box.center).dy,
      inInclusiveRange(formula.top, formula.bottom),
    );
  });
  testWidgets('M4 S8 块级公式保持独立居中', (t) async {
    await showAnswer(
      t,
      '上方\n\n'
      r'$$T_1$$'
      '\n\n下方',
      400,
    );
    final formula = t.getRect(find.byType(Math));
    expect(formula.center.dx, closeTo(200, 1));
    expect(word(t, '上方').bottom, lessThan(formula.top));
    expect(word(t, '下方').top, greaterThan(formula.bottom));
  });
}
