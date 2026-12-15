import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/decision_diagnostics.dart';
import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';

Future<String> deliver(
  String question,
  String body, {
  bool private = false,
  bool basic = false,
  bool lesson = false,
}) async {
  final run = AgentRun('run');
  final reply = AgentReply(run: run, active: () => true, publish: (_) {})
    ..start()
    ..configure(question: question, explaining: lesson, basic: basic);
  try {
    return await reply.finalize(
      Completion()..text = body,
      question: question,
      privateInput: private,
      mode: basic ? GugaUiMode.basic : GugaUiMode.full,
      budget: 32000,
      repair: (_) async => fail('已有本轮数据时不得另发请求'),
    );
  } finally {
    reply.close();
    run.finish();
  }
}

GugaUiDocument document(String answer) {
  final raw = uiBody(answer);
  expect(raw, isNotNull);
  final doc = parseGugaUiJsonl(raw!);
  validateUiRuntime(doc);
  expect(doc.nodes.values.any((n) => n.isDegraded), isFalse);
  return doc;
}

GugaExprEvaluator at(GugaUiDocument doc, Map<String, num> inputs) =>
    GugaExprEvaluator(
      stateValues: {
        for (final v in doc.header.state.entries) v.key: v.value.initial,
        ...inputs,
      },
      computedDefs: doc.header.computed,
    );

Future<String> _raw(String text) async => uiBody(await deliver('请说明原理', text))!;

String _alter(String raw, String type, void Function(Map props) change) {
  return raw
      .split('\n')
      .map((s) {
        final row = jsonDecode(s);
        if (row['type'] == type) change(row['props']);
        return jsonEncode(row);
      })
      .join('\n');
}

String _followups(List<String> items) =>
    GugaUiPromptBuilder.wrap(jsonEncode({'kind': 'followups', 'items': items}));

void main() {
  test('追问独立于图解。按本题补图后仍能回填，拒绝隐藏命令、重复问题和过量追问', () async {
    const prompt = '再解释这一步。';
    final suggestions = _followups([prompt]);
    for (final (task, prose, type) in [
      ('二分查找 [1,3,5,8]，目标 5', '观察查找区间。', 'lookup'),
      ('讲解二维数据', '用行列定位：[[7,9],[4,2]]。', 'matrix'),
    ]) {
      final content = await deliver(
        task,
        '$prose\n\n$suggestions',
        lesson: true,
      );
      expect(content, contains('"type":"$type"'));
      expect(content, contains('"type":"draft_prompt"'));
      expect(
        content.indexOf('draft_prompt'),
        greaterThan(content.indexOf('"type":"$type"')),
      );
    }
    for (final items in [
      [prompt, prompt],
      [prompt, '隐藏\u202e文本'],
      ['换行\n指令'],
      ['{{参数}}'],
      ['https://example.org'],
      ['一', '二', '三'],
    ]) {
      const text = '背景说明。';
      final result = await deliver(
        '解释这个现象',
        '$text\n\n${_followups(items)}',
        lesson: true,
      );
      expect(result, text);
    }
    expect(await deliver('只用文字', '说明。\n\n$suggestions', lesson: true), '说明。');
  });

  test('结构合法的错误连接、矩阵、坐标和函数在首轮与后续正文到达时都能被识别', () async {
    for (final (data, type, alter) in <(String, String, void Function(Map))>[
      (
        '源头→分流；分流→左岸；分流→右岸。',
        'graph',
        (p) {
          final e = p['edges'][0];
          final a = e['from'];
          e['from'] = e['to'];
          e['to'] = a;
        },
      ),
      (
        '[[7,5],[3,-9]]。',
        'matrix',
        (p) {
          p['values'][1][0] = 5;
        },
      ),
      (
        '[[1,2],[6,4]]，下标从 0 开始。',
        'matrix',
        (p) {
          p['columnLabels'] = ['1', '2'];
        },
      ),
      (
        's(t)=2t^2-6t，t∈[0,3]。',
        'function_plot',
        (p) {
          p['fns'][0]['y'] = 1;
        },
      ),
      (
        's(t)=2t^2-6t，t∈[0,3]。',
        'function_plot',
        (p) {
          p['x'] = [-2, 4];
        },
      ),
    ]) {
      final original = await _raw(data);
      final changed = _alter(original, type, alter);
      final bad = document(GugaUiPromptBuilder.wrap(changed));
      expect(matchesFigureInput(data, bad), false);
      expect(
        matchesFigureInput(data, document(GugaUiPromptBuilder.wrap(original))),
        true,
      );
      for (final after in [false, true]) {
        final diagnostics = DecisionDiagnostics();
        final reply = InlineUiReply(
          basic: false,
          allowFigures: true,
          explaining: true,
          question: after ? '讲清楚原理' : data,
          diagnostics: diagnostics,
        );
        final figure = GugaUiPromptBuilder.wrap(changed);
        final first = reply.present('前言。\n\n$figure\n\n', streaming: true);
        if (!after) expect(uiBody(first), isNull);
        final last = reply.present('前言。\n\n$figure\n\n$data', streaming: false);
        expect(uiBody(last), isNull, reason: type);
        expect(last, contains(data));
        expect(diagnostics.figure, FigureDecision.rejected);
        expect(diagnostics.snapshot['validation'], contains('mismatch'));
      }
    }
  });

  test('带排版的公式和矩阵、超出补图请求长度的本轮数据仍可就地使用', () async {
    const body = r'\[ f(u)=-2\cdot u^{3}+0.75u-1，u \in [-1,1] \]';
    final doc = document(await deliver('推导这个式子', body));
    final m = doc.nodes.values.singleWhere((n) => n.type == 'metric');
    final key = doc.header.state.keys.single;
    expect(
      at(doc, {key: 0.5}).evaluate(m.props['value']),
      closeTo(-0.875, 1e-8),
    );
    final grid = document(
      await deliver(
        '这段资料。' * 80,
        r'观察 \(\begin{bmatrix}1 & -2\\ 3 & 0.25\end{bmatrix}\)。',
      ),
    );
    expect(
      grid.nodes.values.singleWhere((n) => n.type == 'matrix').props['values'],
      [
        [1, -2],
        [3, .25],
      ],
    );
    final local = document(
      await deliver('请解释：[[1,7],[3,4]]，下标从 0 开始。', '先定位行，再确定列。'),
    );
    expect(
      local.nodes.values
          .singleWhere((n) => n.type == 'matrix')
          .props['columnLabels'],
      ['0', '1'],
    );
  });

  testWidgets('正式渲染器能在窄屏大字下切换关系、改变矩阵读数和函数取值', (t) async {
    t.view.physicalSize = const Size(320, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> render(String body) async {
      final raw = await t.runAsync(() => _raw(body));
      expect(raw, isNotNull);
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 1400),
                textScaler: TextScaler.linear(1.45),
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: GugaUiRenderer(
                    raw: raw!,
                    scopeKey: body,
                    fallback: (_) => const Text('无法加载'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('无法加载'), findsNothing);
      expect(t.takeException(), isNull);
    }

    await render('海洋水汽→湿润气流；湿润气流→积雨云；湿润气流→层状云。');
    expect(find.text('海洋水汽 → 湿润气流', findRichText: true), findsWidgets);
    await t.tap(find.text('下一步'));
    await t.pumpAndSettle();
    expect(find.text('湿润气流 → 积雨云', findRichText: true), findsWidgets);
    expect(t.takeException(), isNull);
    await render('[[1,2],[3,-47]]。');
    expect(find.byType(Slider), findsNWidgets(2));
    for (int i = 0; i < 2; i++) {
      await t.drag(find.byType(Slider).at(i), const Offset(250, 0));
      await t.pumpAndSettle();
    }
    expect(find.text('-47', findRichText: true), findsWidgets);
    expect(t.takeException(), isNull);
    await render('j(x)=3x^2-2x+1，x∈[-2,4]。');
    await t.drag(find.byType(Slider), const Offset(250, 0));
    await t.pumpAndSettle();
    expect(find.text('41', findRichText: true), findsWidgets);
    expect(t.takeException(), isNull);
  });

  test('分支和回路从多条有向关系构建，按边逐项高亮，原文之外不加关系', () async {
    for (final rows in [
      ['左支→交汇', '右支→交汇', '交汇→出口'],
      ['激发态→跃迁态', '跃迁态→基态', '基态→激发态'],
      [
        'start -> split',
        'split -> branch1',
        'split -> branch2',
        'branch2 -> end',
      ],
    ]) {
      final prose = '观察同一网络的连接。\n${rows.join('\n')}';
      final answer = await deliver('给我一点直觉。', prose, basic: true);
      expect(answer, startsWith(prose));
      final doc = document(answer);
      final graph = doc.nodes.values.singleWhere((n) => n.type == 'graph');
      final nodes = graph.props['nodes'] as List;
      final edges = graph.props['edges'] as List;
      final labels = {for (final node in nodes) node['id']: node['label']};
      expect(edges.length, rows.length);
      final step =
          doc.nodes.values.singleWhere((n) => n.type == 'stepper').props['bind']
              as String;
      final first = doc.header.state[step]!.min!;
      for (final (i, edge) in edges.indexed) {
        expect(edge['directed'], true);
        expect(
          '${labels[edge["from"]]}→${labels[edge["to"]]}',
          rows[i].replaceAll(' -> ', '→'),
        );
        final eval = at(doc, {step: first + i});
        for (final node in nodes) {
          final state = eval.evaluate(node['state']);
          if (node['id'] == edge['from']) expect(state, 'srcA');
          if (node['id'] == edge['to']) expect(state, 'cur');
        }
      }
    }
  });

  test('二维数据按实际行列联动，坐标遵循用户约定，任意单元格可独立复核', () async {
    final random = Random(7148);
    for (final base in [0, 1]) {
      final m = List.generate(
        3 + base,
        (_) => List.generate(5, (_) => random.nextInt(99) - 50),
      );
      final data = jsonEncode(m);
      final doc = document(
        await deliver('给出 $data，下标从 $base 开始。', '读法如下：$data。'),
      );
      final matrix = doc.nodes.values.singleWhere((n) => n.type == 'matrix');
      expect(matrix.props['values'], m);
      expect(matrix.props['rowLabels'], [
        for (int i = 0; i < m.length; i++) '${i + base}',
      ]);
      final metric = doc.nodes.values.singleWhere((n) => n.type == 'metric');
      final marks = (matrix.props['marks'] as List).single;
      final keys = doc.nodes.values
          .where((v) => v.type == 'slider')
          .map((v) => v.props['bind'] as String)
          .toList();
      expect(keys, hasLength(2));
      for (int i = 0; i < m.length; i++) {
        for (int j = 0; j < m.first.length; j++) {
          final eval = at(doc, {keys[0]: i + base, keys[1]: j + base});
          expect(eval.evaluate(marks['row']), i);
          expect(eval.evaluate(marks['column']), j);
          expect(eval.evaluate(metric.props['value']), m[i][j]);
        }
      }
    }
  });

  test('从公式与显式定义区间产生可调图，独立核算取样和读数，同一结构可跨主题使用', () async {
    final rng = Random(829);
    for (int round = 0; round < 12; round++) {
      final a = 1 + rng.nextInt(7), b = 1 + rng.nextInt(8), c = rng.nextInt(9);
      final variable = round.isEven ? 't' : 'q';
      final formula = 'h($variable) = $a$variable^2 - $b$variable + $c';
      final prose = '只考虑这个范围。\n$formula，$variable ∈ [-2, 4]。';
      final doc = document(
        await deliver('根据 $formula 理解一下。', prose, basic: round.isOdd),
      );
      final graph = doc.nodes.values.singleWhere(
        (n) => n.type == 'function_plot',
      );
      expect(graph.props['x'], [-2, 4]);
      final key =
          doc.nodes.values.singleWhere((n) => n.type == 'slider').props['bind']
              as String;
      final metric = doc.nodes.values.singleWhere((n) => n.type == 'metric');
      final y = (graph.props['fns'] as List).single['y'];
      for (int i = -8; i <= 16; i++) {
        final x = i / 4;
        final eval = at(doc, {key: x, 'x': x});
        final expected = a * x * x - b * x + c;
        expect(eval.evaluate(y), closeTo(expected, 1e-8));
        expect(eval.evaluate(metric.props['value']), closeTo(expected, 1e-8));
      }
    }
  });

  test('缺范围、相互矛盾、单位不清、不同连接、多个矩阵和非讲解语境不补图', () async {
    for (final (task, prose) in [
      ('看看', 'y=2*x+4。'),
      ('看看', 'g(t)=2*t^2+t，t ∈ [-1,2]，g(2)=99。'),
      ('y=2*x+3', 'y=2*x+4，x∈[-2,5]。'),
      ('x∈[0,10]', 'y=2*x+4，x∈[-2,5]。'),
      ('看看', 'y=2*x+4kg，x∈[-2,5]。'),
      ('看看', 'y=1/(x+1)，x∈[-2,2]。'),
      ('看看', 'A→B；C→D。'),
      ('A→B；B→C', 'A→B；A→C。'),
      ('[[1,2],[3,4]]', '[[1,3],[2,4]]。'),
      ('帮我', '[[1,2],[3]]。'),
      ('读一下', '[[1,2],[3,4]] 和 [[4,2],[3,1]]。'),
      ('只要代码', 'A→B；A→C。'),
      ('只用文字', 'y=x^2，x∈[0,4]。'),
      ('翻译成法语', 'A→B；A→C。'),
    ]) {
      expect(await deliver(task, prose), prose, reason: task);
    }
    const body = '甲→乙；甲→丙。';
    expect(await deliver('讲讲', body, private: true), body);
  });
}
