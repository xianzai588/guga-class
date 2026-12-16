import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';

void main() {
  final source = File('test/fixtures/guga_examples.md').readAsStringSync();
  final examples = RegExp(
    r'^```guga\r?\n[\s\S]*?^```\r?$',
    multiLine: true,
  ).allMatches(source).map((m) => m[0]!).toList();

  List<GugaNode> nodes(GugaResult result, String type) =>
      result.allNodes.where((node) => node.type == type).toList();

  GugaResult change(GugaResult tree, String name, num value) => tree.allNodes
      .singleWhere((n) => n.boundState == name)
      .events['onChange']!(value);

  void verifyControls(GugaResult result, Set<String> names) {
    final controls = [...nodes(result, 'slider'), ...nodes(result, 'stepper')];
    expect(controls.map((n) => n.boundState), unorderedEquals(names));
    for (final control in controls) {
      expect(result.drivesOutput(control), isTrue, reason: control.boundState);
      expect(
        result
            .affectedOutputs(control.boundState!)
            .any((n) => const {'rect', 'text', 'arrow'}.contains(n.type)),
        isTrue,
      );
    }
  }

  test('§3.1 示例 1 原文，嵌套循环、条件、索引与联动重置', () {
    final first = GugaParser().parse(examples[0]).evaluate();
    verifyControls(first, {'m', 'n', 'k'});
    expect(nodes(first, 'rect'), hasLength(16));
    expect(nodes(first, 'rect').first.props['fill'], 'green');
    expect(nodes(first, 'text')[5].text, '?');
    expect(nodes(first, 'math').single.props['value'], 'dp[0][0] = 1');

    final next = change(first, 'k', 5);
    expect(nodes(next, 'text')[5].text, '2');
    expect(nodes(next, 'rect')[5].props, containsPair('fill', 'green'));
    expect(nodes(next, 'rect')[1].props['fill'], 'blue');
    expect(nodes(next, 'rect')[4].props['opacity'], 0.25);
    expect(
      nodes(next, 'math').single.props['value'],
      'dp[1][1] = dp[0][1] + dp[1][0] = 1 + 1 = 2',
    );

    final resized = change(change(next, 'n', 3), 'm', 5);
    expect(resized.state, {'m': 5, 'n': 3, 'k': 0});
    expect(nodes(resized, 'rect'), hasLength(15));
    expect(nodes(resized, 'rect')[5].props['x'], 172);
    expect(nodes(resized, 'rect').last.props['y'], 234);
    expect(nodes(resized, 'stepper').single.props['max'], 14);
    final last = change(resized, 'k', 14);
    expect(nodes(last, 'text').last.text, '15');
    verifyControls(last, {'m', 'n', 'k'});
  });

  test('§3.1 示例 2 原文，坐标数组、模板字符串、派生数值和逐属性依赖', () {
    final first = GugaParser().parse(examples[1]).evaluate();
    verifyControls(first, {'F1', 'L1', 'L2'});
    final arrows = nodes(first, 'arrow');
    expect(arrows.first.props['from'], [110, 25]);
    expect(arrows.last.props['to'], [260, 76]);
    expect(arrows.last.props['label'], '13.3 N');
    expect(arrows.last.propDependencies['label'], {'F1', 'L1', 'L2'});
    expect(arrows.last.propDependencies['from'], {'L2'});
    expect(arrows.first.propDependencies['from'], {'L1'});
    expect(arrows.first.propDependencies['color'], isEmpty);
    final next = change(change(change(first, 'F1', 30), 'L1', 3.5), 'L2', 2.5);
    final updated = nodes(next, 'arrow');
    expect(updated.first.props['to'], [65, 76]);
    expect(updated.last.props['from'], [245, 25]);
    expect(updated.last.props['label'], '42.0 N');
    expect(nodes(next, 'metric').map((n) => n.props['value']), [105, 42]);
    expect(
      nodes(next, 'math').single.props['value'],
      r'F_2 = \frac{F_1 L_1}{L_2} = \frac{30 \times 3.5}{2.5}',
    );
    verifyControls(next, {'F1', 'L1', 'L2'});
  });
}
