import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/calculation_tools.dart';
import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_steps.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';

Map<String, dynamic> op(String name, List args) => {'op': name, 'args': args};
void main() {
  final calc = calculationTools.singleWhere((t) => t.name == 'calculate');
  final eval = GugaExprEvaluator(stateValues: const {}, computedDefs: const {});
  test('计算工具与图解数学操作遵循相同弧度、自然对数和参数契约', () async {
    final pi = op('pi', []);
    for (final (expr, expected) in [
      (pi, math.pi),
      (
        op('sin', [
          op('div', [pi, 2]),
        ]),
        1,
      ),
      (op('cos', [pi]), -1),
      (
        op('tan', [
          op('div', [pi, 4]),
        ]),
        1,
      ),
      (op('exp', [0]), 1),
      (op('log', [math.e]), 1),
      (
        op('log', [
          op('exp', [-2.5]),
        ]),
        -2.5,
      ),
    ]) {
      validateGugaExpr(expr, knownIdentifiers: {});
      expect(eval.evaluate(expr), closeTo(expected, 1e-12));
      expect(
        jsonDecode(await calc.execute({'expr': expr}))['value'],
        closeTo(expected, 1e-12),
      );
    }
    for (final expr in [
      op('pi', [1]),
      op('log', [0]),
      op('log', [-1]),
      op('exp', [1000]),
      op('tan', [
        op('div', [pi, 2]),
      ]),
      op('cos', []),
      op('sin', [1, 2]),
    ]) {
      expect(
        () => eval.evaluate(expr),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expect(jsonDecode(await calc.execute({'expr': expr})), contains('error'));
    }
    expect(
      () => validateGugaExpr(
        op('if', [false, op('log', []), 1]),
        knownIdentifiers: {},
      ),
      throwsA(isA<GugaUiProtocolException>()),
    );
  });

  test('大指数保留纯计算结果，曲线与读数超出可显示范围时安全降级', () async {
    final expr = op('exp', [700]);
    final value = math.exp(700);
    expect(eval.evaluate(expr), value);
    expect(jsonDecode(await calc.execute({'expr': expr}))['value'], value);
    expect(formatGugaNumber(value, digits: 6), value.toStringAsExponential(6));
    for (final node in <Map<String, dynamic>>[
      {
        'type': 'function_plot',
        'x': [-1, 1],
        'fns': [
          {'y': expr},
        ],
      },
      {'type': 'metric', 'label': '数值', 'value': expr, 'digits': 6},
    ]) {
      final raw = expandInlineFigure({
        'kind': 'compose',
        'children': [node],
      }, basic: true);
      final doc = parseGugaUiJsonl(raw);
      expect(
        () => validateUiRuntime(doc),
        throwsA(isA<GugaUiProtocolException>()),
      );
    }
  });

  test('主曲线与标明的辅助线可共存，单条线命中个别取样点不能掩盖错误主曲线', () {
    const x = {'ref': 'x'};
    final main = {
      'label': 'h(t)',
      'y': op('pow', [x, 2]),
    };
    final helper = {'label': '对照线', 'y': x};
    const task = 'h(t)=t^2，t∈[-2,2]';
    bool matches(
      List fns, {
      String question = task,
      String prose = '',
      List? points,
    }) {
      final raw = expandInlineFigure({
        'kind': 'compose',
        'children': [
          {
            'type': 'function_plot',
            'x': [-2, 2],
            'fns': fns,
            if (points != null) 'points': points,
          },
        ],
      }, basic: true);
      final doc = parseGugaUiJsonl(raw);
      validateUiRuntime(doc);
      return matchesFigureInput(question, doc, prose: prose);
    }

    expect(matches([main, helper]), true);
    expect(matches([helper, main]), true);
    final line = {'label': 'g(t)', 'y': x};
    expect(matches([main, line], prose: '再比较 g(t)=t。'), true);
    expect(matches([main, helper], prose: '再比较 g(t)=t。'), true);
    expect(matches([main, line], question: '$task，g(t)=t。'), true);
    expect(matches([main, line], question: '$task，g(t)=2t。'), false);
    expect(matches([main, line], prose: 'h(t)=2t，g(t)=t。'), false);
    expect(
      matches(
        [main, helper],
        points: [
          {'x': 2},
        ],
      ),
      true,
    );
    expect(
      matches(
        [helper, main],
        points: [
          {'x': 2},
        ],
      ),
      false,
    );
    expect(
      matches(
        [helper, main],
        points: [
          {'x': 2, 'y': 4},
        ],
      ),
      true,
    );
    expect(
      matches([
        helper,
        {'label': 'h(t)', 'y': 0},
      ]),
      false,
    );
    expect(
      matches([
        main,
        {'label': 'h(t)', 'y': 0},
      ]),
      false,
    );
    expect(
      matches([
        main,
        {'y': 0},
      ]),
      false,
    );
    expect(
      matches([
        {
          'label': 'h(t)',
          'y': op('max', [
            x,
            op('pow', [x, 2]),
          ]),
        },
        helper,
      ]),
      false,
    );
    expect(
      matches([
        {'label': 'h(t)', 'y': x},
        {
          'label': '对照线',
          'y': op('pow', [x, 2]),
        },
      ]),
      false,
    );
  });
}
