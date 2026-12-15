import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/chat_timeline.dart';

void main() {
  testWidgets('长会话跳到末条只布局附近消息，向上连续可读，切换无残留', (tester) async {
    final controller = ScrollController(keepScrollOffset: false);
    addTearDown(controller.dispose);
    final seen = <int>{};
    Widget conversation(String key, int count) => MaterialApp(
      home: Scaffold(
        body: ChatTimeline(
          key: ValueKey(key),
          padding: const EdgeInsets.all(8),
          controller: controller,
          count: count,
          buildEntry: (_, i) {
            seen.add(i);
            return SizedBox(height: 65 + (i % 7) * 13, child: Text('$key-$i'));
          },
        ),
      ),
    );
    const n = 37123;
    await tester.pumpWidget(conversation('a', n));
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('a-${n - 1}'), findsOneWidget);
    expect(seen.length, lessThan(60));
    expect(seen, isNot(contains(0)));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 430));
    await tester.pumpAndSettle();
    expect(seen.any((i) => i < n - 7), isTrue);
    final visible =
        tester.widgetList<Text>(find.byType(Text)).map((t) => t.data!).toList()
          ..sort(
            (a, b) => tester
                .getTopLeft(find.text(a))
                .dy
                .compareTo(tester.getTopLeft(find.text(b)).dy),
          );
    final indices = visible.map((v) => int.parse(v.substring(2))).toList();
    for (var i = 1; i < indices.length; i++) {
      expect(indices[i], indices[i - 1] + 1);
    }
    await tester.pumpWidget(conversation('b', 2));
    await tester.pumpAndSettle();
    expect(find.text('b-0'), findsOneWidget);
    expect(find.text('b-1'), findsOneWidget);
    expect(find.textContaining('a-'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
