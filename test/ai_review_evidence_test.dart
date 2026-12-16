import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/completion.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';

void main() {
  final calls = <String>[];
  Future<String> deliver(
    String task,
    String source, {
    String? revision,
    bool personal = false,
  }) async {
    calls.clear();
    final run = AgentRun('review');
    final reply = AgentReply(run: run, active: () => true, publish: (_) {})
      ..start()
      ..configure(question: task, explaining: true, basic: false);
    try {
      return await reply.finalize(
        Completion()..text = source,
        question: task,
        privateInput: personal,
        mode: GugaUiMode.auto,
        budget: 32000,
        repair: (prompt) async {
          calls.add(prompt);
          expect(prompt, isNot(contains(source)));
          expect(prompt, isNot(contains('原稿内容')));
          return revision ?? fail('不应追加请求');
        },
      );
    } finally {
      reply.close();
      run.finish();
    }
  }

  test('空标题和整段复读会触发一次正文补充，连词和篇幅本身不能算交付', () async {
    const task = '应力松弛';
    const replacement =
        '应力松弛描述变形保持不动时，材料内部的应力逐渐减小。橡胶条被拉长后固定两端，维持同样长度所需的拉力会慢慢下降。';
    for (final source in [
      '## 因为与例如\n\n### $task',
      List.filled(72, '$task就是$task。').join(),
    ]) {
      expect(
        await deliver(task, source, revision: replacement),
        endsWith(replacement),
      );
      expect(calls, hasLength(1));
      expect(await deliver(task, source, personal: true), source);
      expect(calls, isEmpty);
    }
    const first = '你希望了解哪个方面？';
    for (final bad in [
      '因为$task。所以$task。例如$task。',
      '## $task\n因为材料弯曲。例如材料弯曲。',
      '$task。因为风力上升。例如树木倒下。',
    ]) {
      expect(await deliver(task, first, revision: bad), first);
      expect(calls, hasLength(1));
    }
    expect(await deliver(task, replacement), replacement);
    expect(calls, isEmpty);
  });
  test('明确要求交互但模型漏掉整个面板时可修订，面板和正文要互相对应', () async {
    const task = '解释密度与体积的关系，让我拖动滑块观察。';
    const initial = '密度与体积共同决定质量。原稿内容请拖动滑块观察。';
    const fixed =
        '密度不变，增大体积会增加质量。\n\n```guga-ui\n{"kind":"compose","sliders":{"v":{"label":"体积","initial":2,"min":1,"max":8,"step":1}},"metrics":{"质量":{"op":"mul","args":[7,{"ref":"v"}]}}}\n```\n\n单位体积的质量恒定，体积翻倍时质量也翻倍。';
    final result = await deliver(task, initial, revision: fixed);
    expect(result, contains('"type":"slider"'));
    expect(result, isNot(contains(uiFallback)));
    expect(calls, hasLength(1));
    for (final mismatch in [
      fixed.replaceFirst('"质量"', '"压强"'),
      fixed.replaceFirst('"体积"', '"温度"'),
    ]) {
      final kept = await deliver(task, initial, revision: mismatch);
      expect(kept, contains('原稿内容'));
      expect(uiBody(kept), isNull);
      expect(calls, hasLength(1));
    }
    for (final constrained in ['密度 = 3。$initial', '原有体积为 7。$initial']) {
      expect(await deliver(task, constrained), contains(constrained));
      expect(calls, isEmpty);
    }
  });
  test('语法修订不能携带题面或文档中的敏感片段', () async {
    for (final field in [
      'Bearer protected-value',
      'contact@example.org',
      '学号 12345678',
      'https://private.example.org/a',
    ]) {
      for (final inside in [true, false]) {
        final input = GugaUiPromptBuilder.wrap(
          jsonEncode({'kind': 'start', 'broken': inside ? field : 'unknown'}),
        );
        final result = await normalizeUiAnswer(
          input,
          userIntent: inside ? '绘制关系' : '绘制关系 $field',
          repair: (_) async => fail('不能发送含敏感信息的修订请求'),
        );
        expect(result, uiFallback);
      }
    }
  });
  test('陌生两列表读取每行数值和精度，拒绝同名异值与单位冲突', () async {
    final random = Random(10489);
    for (final unit in ['μs', 'mg', 'kΩ', '%']) {
      final data = List.generate(
        4,
        (i) => (i + 1) + random.nextInt(1000) / 1000,
      );
      final table =
          '| 通道 | 读数 ($unit) |\n|:--|--:|\n${[for (final (i, v) in data.indexed) "| T$i | ${v.toStringAsFixed(3)} |"].join("\n")}';
      final source = '比较各工况下的读数。\n\n$table\n\n采用相同量程。';
      const task = '解释这些读数的差别';
      final result = await deliver(task, source);
      expect(result, contains(table));
      final node = parseGugaUiJsonl(
        uiBody(result)!,
      ).nodes.values.singleWhere((n) => n.type == 'bar_chart');
      expect(node.props['digits'], 3);
      expect(node.props['unit'], unit);
      expect([for (final row in node.props['series']) row['value']], data);
      for (final wrong in [
        uiBody(
          result,
        )!.replaceFirst('"unit":${jsonEncode(unit)}', '"unit":"other"'),
        uiBody(result)!.replaceFirst('"value":${data.last}', '"value":99'),
      ]) {
        final doc = parseGugaUiJsonl(wrong);
        expect(matchesFigureInput(task, doc, prose: source), isFalse);
      }
      for (final invalid in [
        table.replaceFirst('T1', 'T0'),
        table.replaceFirst(' ($unit)', ''),
        '$table\n\n$table',
        '$table\n\n其他读数为 99。',
      ]) {
        expect(uiBody(await deliver(task, invalid)), isNull);
      }
      expect(await deliver('只要文字，$task', source), source);
      expect(await deliver(task, source, personal: true), source);
      expect(calls, isEmpty);
    }
  });
}
