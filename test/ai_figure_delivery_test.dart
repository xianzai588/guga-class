import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart' show AiEndpointException;
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/figure_context.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';
import 'package:guga_schedule/features/ai/decision_diagnostics.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';

String diagram(String label) =>
    '<svg viewBox="0 0 360 120"><rect x="2" y="2" width="200" height="65" fill="#ddd"/><text x="13" y="41">$label</text></svg>';

String fence(String label) => '```svg\n${diagram(label)}\n```';

Future<({String text, AgentRun run})> deliver(
  String question,
  String response, {
  bool lesson = true,
  bool privateInput = false,
  Future<String> Function(String)? repair,
}) async {
  final run = AgentRun('delivery');
  final reply = AgentReply(run: run, active: () => true, publish: (_) {})
    ..start()
    ..configure(question: question, explaining: lesson, basic: false);
  addTearDown(reply.close);
  final text = await reply.finalize(
    Completion()..text = response,
    question: question,
    privateInput: privateInput,
    mode: GugaUiMode.auto,
    budget: 32000,
    repair: repair ?? (_) async => fail('Unexpected model call'),
  );
  return (text: text, run: run);
}

void main() {
  test('紧凑读数的单位与精度独立校验，公式仍走严格白名单和初值检查', () async {
    const expr = {
      'op': 'mul',
      'args': [
        {
          'op': 'pow',
          'args': [
            {'ref': 'r'},
            2,
          ],
        },
        3,
      ],
    };
    Future<String> show(Object definition) async {
      final doc = jsonEncode({
        'kind': 'compose',
        'sliders': {
          'r': {
            'label': '长度',
            'min': 0,
            'max': 8,
            'initial': 2,
            'step': 0.5,
            'unit': 'm',
          },
        },
        'metrics': {'面积': definition},
      });
      return (await deliver(
        '解释面积随长度的变化',
        '先确定尺寸。\n\n```guga-ui\n$doc\n```\n\n面积的量纲是长度的平方。',
      )).text;
    }

    for (final def in [
      {...expr, 'unit': 'm²', 'digits': 2},
      {'expr': expr, 'unit': 'm²', 'digits': 2},
      {'value': expr, 'unit': 'm²', 'digits': 2},
    ]) {
      final text = await show(def);
      expect(text, contains('"unit":"m²"'));
      expect(text, contains('"digits":2'));
      final context = figureContext(text, current: (_) => {'r': 3.5});
      expect(context, contains('"读数 面积":36.75'));
      expect(context, contains('m²'));
    }
    for (final def in [
      {...expr, 'unit': 'm²', 'action': 'save'},
      {'expr': expr, 'value': 0, 'unit': 'm²'},
      {...expr, 'digits': 9},
      {'expr': expr, 'unit': false},
      {
        'value': {'op': 'eval', 'args': []},
      },
      {
        'expr': {'ref': 'missing'},
      },
      {'expr': expr, 'unit': 'm²', 'format': 'script'},
      {'expr': expr, 'ref': 'r'},
    ]) {
      expect(uiBody(await show(def)), isNull);
    }
  });

  test('缺图后保留可独立阅读的事实，不把未呈现的图当作依据', () async {
    const prose = '如图所示，横轴与纵轴互相垂直。\n\n从图中可以看出，原点不变。';
    const bad = '```svg\n<svg><script>bad</script></svg>\n```';
    final r = await deliver('解释参考系', '$bad\n\n$prose');
    expect(r.text, contains('横轴与纵轴互相垂直。'));
    expect(r.text, contains('原点不变。'));
    expect(r.text, isNot(contains('如图所示')));
    expect(r.text, isNot(contains('从图中')));
    const code = '```text\n如图所示，原点不变。\n```';
    final kept = await deliver('解释参考系', '$bad\n\n$code\n\n$prose');
    expect(kept.text, contains(code));
    final leading = await deliver('解释参考系', '${fence('坐标轴')}\n\n$prose');
    expect(leading.text, prose.replaceFirst('\n\n', '\n\n${fence('坐标轴')}\n\n'));
    final valid = await deliver('解释参考系', '先观察方向。\n\n${fence('坐标轴')}\n\n$prose');
    expect(valid.text, contains(prose));
  });
  test('仅在完整的有效数值快照上标注提问时刻，默认状态和无关控件不得冒充实测', () async {
    const panel =
        '```guga-ui\n{"kind":"compose","sliders":{"a":{"label":"温度","initial":10,"min":0,"max":60,"step":1}},"metrics":{"变化量":{"op":"sub","args":[{"ref":"a"},10]}}}\n```';
    final text = (await deliver('说明温度变化', '先看初温。\n\n$panel\n\n变化量取决于初温。')).text;
    expect(figureContext(text), contains('初始'));
    for (final record in [
      <String, num>{},
      {'stale': 20},
      {'a': 100},
    ]) {
      expect(
        figureContext(text, current: (_) => record),
        isNot(contains('提问时的图解状态')),
      );
    }
    final live = figureContext(text, current: (_) => {'a': 31});
    expect(live, contains('提问时的图解状态'));
    expect(live, contains('"读数 变化量":21'));
    expect(live, isNot(contains('仅作参考')));
  });

  test('独立教学要求调参且交付失败时整体修订一次，禁止把新图拼到旧算例', () async {
    const task = '解释单位换算的原理，让我调节输入值。';
    const failed =
        '原有算例取三十毫升。\n\n拖动滑块可观察单位换算。\n\n```guga-ui\n{"kind":"compose","children":[]}\n```\n\n因为单位大小不同，所以读数会变化。';
    const revised =
        '单位换算保持实际的体积不变，调整升数可以比较两种单位下的同一体积。\n\n```guga-ui\n{"kind":"compose","sliders":{"x":{"label":"升","initial":2,"min":0,"max":10,"step":1}},"metrics":{"毫升":{"op":"mul","args":[1000,{"ref":"x"}]}}}\n```\n\n因为一升等于一千毫升，所以相同体积换用毫升时读数会变为原来的一千倍。';
    var requests = 0;
    Future<String> generate(String prompt) async {
      requests++;
      expect(prompt, contains(task));
      expect(prompt, isNot(contains('三十毫升')));
      expect(prompt, isNot(contains('"children":[]')));
      return revised;
    }

    final repaired = await deliver(task, failed, repair: generate);
    expect(requests, 1);
    expect(repaired.text, contains('"type":"slider"'));
    expect(repaired.text, endsWith('一千倍。'));
    expect(repaired.text, isNot(contains('三十毫升')));
    expect(repaired.run.diagnostics!.delivered, isTrue);
    for (final broken in [
      '',
      failed,
      revised.replaceFirst('"mul"', '"unsafe"'),
      revised.replaceFirst('单位换算', '已经保存课表'),
      revised.replaceFirst('因为', 'https://example.org/'),
      revised.split('因为').first,
      revised.replaceFirst(
        '"kind":"compose"',
        '"kind":"compose","action":"save"',
      ),
    ]) {
      var count = 0;
      final old = await deliver(
        task,
        failed,
        repair: (_) async {
          count++;
          return broken;
        },
      );
      expect(count, 1);
      expect(old.text, contains('三十毫升'));
      expect(uiBody(old.text), isNull);
    }
    for (final query in [
      '继续解释上一次的参数，让我拖动滑块。',
      '解释单位换算，让我调节这组数据 [7,3,4]。',
      '解释课表的变化，让我拖动滑块。',
      '只用文字解释单位换算',
      '解释单位换算的原理。',
    ]) {
      await deliver(query, failed, repair: generate);
    }
    await deliver(task, failed, privateInput: true, repair: generate);
    expect(requests, 1);
    for (final visual in [
      fence('量纲示意'),
      '```guga-ui\n{"kind":"bars","title":"量纲示意","labels":["甲","乙"],"items":[2,4]}\n```',
    ]) {
      final mixed = '比较两种表示。\n\n$visual\n\n$failed';
      var corrections = 0;
      final fixed = await deliver(
        task,
        mixed,
        repair: (prompt) async {
          corrections++;
          expect(prompt, isNot(contains('量纲示意')));
          return revised;
        },
      );
      expect(corrections, 1);
      expect(fixed.text, contains('"type":"slider"'));
      expect(fixed.text, isNot(contains('三十毫升')));
      expect(fixed.text, isNot(contains('量纲示意')));
      final kept = await deliver(task, mixed, repair: (_) async => '');
      expect(kept.text, contains('量纲示意'));
      expect(kept.text, contains('三十毫升'));
    }
  });
  test('流式伪工具协议不展示、不执行、不计正常回答，代码中的协议示例保留', () async {
    for (final body in [
      '<｜｜DSML｜｜ calls><｜｜DSML｜｜ invoke name="a">secret</｜｜DSML｜｜ invoke>',
      '<|DSML|function_calls>private',
      '<tool_call>{"name":"a","arguments":{}}</tool_call>',
      '<function_calls>\n<invoke name="b">',
    ]) {
      final run = AgentRun('transport');
      final reply = AgentReply(run: run, active: () => true, publish: (_) {})
        ..start()
        ..configure(question: '解释过程', explaining: true, basic: false);
      addTearDown(reply.close);
      final frames = [
        for (final char in body.split(''))
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': char},
              },
            ],
          })}\n',
        'data: [DONE]\n',
      ];
      final shown = <String>[];
      await expectLater(
        readCompletion(Stream.fromIterable(frames.map(utf8.encode)), (c) {
          reply.update(c);
          shown.add(reply.visible);
        }),
        throwsA(isA<AiEndpointException>()),
      );
      expect(shown.every((s) => s.isEmpty), isTrue);
      expect(run.state.toolNames, isEmpty);
      expect(publicProgress('可见摘要\n$body'), '可见摘要');
      final sample = '协议示例\n```xml\n$body\n```\n普通比较 a < b。';
      final json = jsonEncode({
        'choices': [
          {
            'message': {'content': sample},
          },
        ],
      });
      expect(
        (await readCompletion(Stream.value(utf8.encode(json)), (_) {})).text,
        sample,
      );
    }
  });

  test('可调读数使用同一套表达式，复核奇偶样本、排序变化、边界与跨领域公式', () async {
    const variable = {'ref': 't'};
    const controls = {
      't': {'label': '测量值', 'initial': 1, 'min': -10, 'max': 10, 'step': 1},
    };
    Future<String> build(Object sliders, Object metrics) async {
      final block = jsonEncode({
        'kind': 'compose',
        'sliders': sliders,
        'metrics': metrics,
      });
      return (await deliver(
        '让我拖动参数查看结果',
        '读数随参数联动。\n\n```guga-ui\n$block\n```\n\n请留意变化的方向。',
      )).text;
    }

    for (final series in [
      [-7, 3, 8],
      [-2, 1, 1, 4],
    ]) {
      final values = [...series, variable];
      final answer = await build(controls, {
        '均值': {'op': 'mean', 'args': values},
        '中间值': {'op': 'median', 'args': values},
        '换算': {
          'op': 'mul',
          'args': [variable, 2.5],
        },
      });
      expect(answer, contains('"type":"slider"'));
      expect(answer, endsWith('请留意变化的方向。'));
      for (var t = -10; t <= 10; t++) {
        final data = [...series, t]..sort();
        final mid = data.length ~/ 2;
        final center = data.length.isOdd
            ? data[mid].toDouble()
            : (data[mid - 1] + data[mid]) / 2;
        final context = figureContext(answer, current: (_) => {'t': t});
        expect(
          context,
          contains('"读数 均值":${data.reduce((a, b) => a + b) / data.length}'),
        );
        expect(context, contains('"读数 中间值":$center'));
        expect(context, contains('"读数 换算":${t * 2.5}'));
      }
    }
    for (final bad in [
      {'op': 'mean', 'args': []},
      {
        'op': 'median',
        'args': [false, variable],
      },
      {
        'op': 'mean',
        'args': [
          {'ref': 'other'},
          variable,
        ],
      },
      {'op': 'median', 'args': List.filled(33, variable)},
      {
        'op': 'eval',
        'args': [variable],
      },
      {
        'op': 'div',
        'args': [1, variable],
      },
      123,
    ]) {
      expect(uiBody(await build(controls, {'结果': bad})), isNull);
    }
    expect(
      uiBody(
        await build(
          {
            't': {...controls['t']!, 'onChange': 'go'},
          },
          {'结果': variable},
        ),
      ),
      isNull,
    );
  });

  test('数值面板的统计量必须在初值处复现题目给出的样本，允许重新排序', () async {
    const task = '让我调节数据 [7, -1, 7, 3] 中的最后一项，观察统计结果。';
    const block =
        '```guga-ui\n{"kind":"compose","sliders":{"t":{"label":"观测值","initial":3,"min":-3,"max":7,"step":1}},"metrics":{"读数":{"op":"mean","args":[-1,7,7,{"ref":"t"}]}}}\n```';
    final good = await deliver(task, '最后一个参数可变。\n\n$block\n\n参数会影响平均数。');
    expect(good.text, contains('"type":"slider"'));
    for (final invalid in [
      block.replaceFirst('7,7', '7,9'),
      block.replaceFirst('7,7', '7'),
      block.replaceFirst('initial":3', 'initial":2'),
    ]) {
      expect(
        uiBody(
          (await deliver(task, '最后一个参数可变。\n\n$invalid\n\n参数会影响平均数。')).text,
        ),
        isNull,
      );
    }
  });

  test('缺失滑块的独立操作提示不可继续指向失效控件', () async {
    final r = await deliver(
      '让我拖动参数看变化',
      '自己动手拖动 a，观察曲线方向：\n\n```guga-ui\n{"kind":"compose","children":[]}\n```\n\n数值变化由系数决定。',
    );
    expect(r.text, isNot(contains('自己动手拖动')));
    expect(r.text, endsWith('数值变化由系数决定。'));
    expect(r.text, contains('生成失败'));
  });

  test('组合图可带标题，标题和标量表达式仍经过相同的受限解析', () async {
    const task = 'Explain a conversion. Let me change the input.';
    const body =
        '```guga-ui\n{"kind":"compose","title":"单位换算","state":{"v":{"type":"number","min":0,"max":100,"initial":8,"step":1}},"children":[{"type":"slider","label":"体积","bind":"v"},{"type":"metric","label":"换算值","value":{"op":"div","args":[{"ref":"v"},1000]}}]}\n```';
    final result = await deliver(task, '观察读数。\n\n$body\n\n比值恒定。');
    expect(result.text, contains('"type":"slider"'));
    expect(
      figureContext(result.text, current: (_) => {'v': 64}),
      contains('"读数 换算值":0.064'),
    );
    expect(result.text, contains('单位换算'));
    expect(GugaUiPromptBuilder.requiresInteractivity(task), isTrue);
    for (final invalid in [
      body.replaceFirst('单位换算', '本机已验证'),
      body.replaceFirst('"slider"', '"button"'),
      body.replaceFirst('"v"},1000', '"v"},0'),
      body.replaceFirst('"title"', '"action"'),
    ]) {
      expect(
        uiBody((await deliver(task, '观察读数。\n\n$invalid\n\n比值恒定。')).text),
        isNull,
      );
    }
  });
  test('缺图时只重放逐行复算一致的区间运算表，不从题名或不完整数字推断', () async {
    const rejected = '```guga-ui\n{"kind":"steps","frames":[]}\n```';
    for (final (title, op, results) in [
      ('测点差值', '-', [5, -3, 1]),
      ('面积变化', '×', [24, 18, 30]),
      ('累计量', '+', [11, 9, 11]),
      ('比率', '/', [8 / 3, 0.5, 1.2]),
    ]) {
      const raw = [8, 3, 6, 5];
      final task = '交互演示$title，数据 $raw，下标从 1 开始';
      final table = [
        '| 位置 | 算式 | $title |',
        '|:---|:---:|---:|',
        for (var i = 0; i < 3; i++)
          '| ${i + 1}–${i + 2} | ${raw[i]} $op ${raw[i + 1]} | ${results[i]} |',
      ].join('\n');
      final answer = '观察计算。\n\n$rejected\n\n$table\n\n请检查相邻两次取值的差异。';
      final rendered = (await deliver(task, answer)).text;
      expect(rendered, contains('"type":"stepper"'));
      expect(rendered, contains(table));
      expect(rendered, isNot(contains(uiFallback)));
      expect(rendered.indexOf('```guga-ui'), lessThan(rendered.indexOf(table)));
      final context = figureContext(rendered, current: (_) => {'step': 2});
      expect(context, contains('"当前区间":[2,3]'));
      expect(context, contains('"读数 $title":${results[1]}'));
      for (final changed in [
        answer.replaceFirst('2–3', '2–4'),
        answer.replaceFirst('3 $op 6', '0 $op 6'),
        answer.replaceFirst('| ${results.last} |', '| 999 |'),
        '$answer\n\n$table',
        answer.replaceFirst(table, '```text\n$table\n```'),
      ]) {
        expect(uiBody((await deliver(task, changed)).text), isNull);
      }
      expect(
        uiBody((await deliver(task, answer, privateInput: true)).text),
        isNull,
      );
      expect(
        uiBody((await deliver(task.replaceFirst('从 1', '从 0'), answer)).text),
        isNull,
      );
      expect(uiBody((await deliver('只要代码 $task', answer)).text), isNull);
    }
  });
  test('任意帧可绑定真实选区和同步读数，改变步骤时上下文也一起更新', () async {
    for (final data in [
      [13, -3, 11, 5, 0],
      [-2, -2, 0, -4],
      [0, 8, 0, 16, 0, 2],
    ]) {
      final count = data.length - 1;
      final readings = [for (var i = 0; i < count; i++) 2 * i - 7];
      final steps = {
        'kind': 'steps',
        'title': '测点变化',
        'items': data,
        'metrics': {'均值': 'mean', '总量': 'sum', '环境温度': readings},
        'frames': [
          for (var i = 0; i < count; i++)
            {
              'range': i.isEven ? {'from': i, 'to': i + 1} : [i, i + 1],
              'note': '采样阶段 $i',
            },
        ],
      };
      Future<String> show(Map<String, Object> record) async {
        final wire = GugaUiPromptBuilder.wrap(jsonEncode(record));
        final outcome = await deliver(
          '分步解释采样数据 $data',
          '先看读数。\n\n$wire\n\n最后对比差异。',
        );
        return outcome.text;
      }

      final result = await show(steps);
      expect(result, contains('"type":"stepper"'));
      expect(result, endsWith('最后对比差异。'));
      for (var i = 0; i < count; i++) {
        final context = figureContext(result, current: (_) => {'step': i + 1});
        final total = data[i] + data[i + 1];
        final right = i + 1, mean = total / 2, reading = readings[i];
        expect(context, contains('"当前区间":[$i,$right]'));
        expect(context, contains('"读数 总量":$total'));
        expect(context, contains('"读数 均值":$mean'));
        expect(context, contains('"读数 环境温度":$reading'));
        expect(context, contains('采样阶段 $i'));
      }
      for (final bad in [
        {'总量': 'eval'},
        {'总量': readings.skip(1).toList()},
        {
          '总量': [for (final value in readings) value == -7 ? '本机已验算' : value],
        },
        {
          '总量': [for (final _ in readings) 1e35],
        },
      ]) {
        expect(uiBody(await show({...steps, 'metrics': bad})), isNull);
      }
      expect(
        uiBody(await show({...steps, 'items': data.reversed.toList()})),
        isNull,
      );
    }
  });
  test('图解缺失时保留正文和就地说明，不让观察指引悬空，也不误判普通描述', () async {
    const lead = '下面这张图可以拖动，观察高亮位置：';
    const end = '这是因为能量在不同部分之间传递。';
    const bad = '```guga-ui\n{"kind":"steps","frames":[]}\n```';
    for (final missing in ['', bad]) {
      final answer = await deliver('讲解能量传递', '$lead\n\n$missing\n\n$end');
      expect(answer.text, contains('图解'));
      expect(answer.text, endsWith(end));
      expect(answer.text, isNot(contains('可以拖动')));
      expect(answer.run.diagnostics!.delivered, isFalse);
    }
    const clean = '偏振片可以转动，观察亮暗变化。\n\n$end';
    expect((await deliver('讲解能量传递', clean)).text, clean);
    const good =
        '```guga-ui\n{"kind":"steps","title":"传播","items":["甲","乙"],"frames":[{"focus":0,"note":"先到这里"},{"focus":1,"note":"再到这里"}]}\n```';
    const code = '```text\n$lead\n```';
    final mixed = await deliver(
      '解释传递过程',
      '$lead\n\n$good\n\n$lead\n\n$code\n\n$end',
    );
    expect(mixed.text, startsWith(lead));
    expect(mixed.text, contains(code));
    expect(lead.allMatches(mixed.text), hasLength(2));
    expect(mixed.text, contains('没有可用的图解'));
    expect(mixed.text, endsWith(end));
  });

  test('用户指定的编号优先，拒绝相矛盾的下标和非白名单的区间属性', () async {
    const task = '按下标从 1 开始，讲解信号序列 [4,0,7]';
    Future<String> output(Map extra, Map bounds) async {
      final raw = GugaUiPromptBuilder.wrap(
        jsonEncode({
          'kind': 'steps',
          'title': '取样',
          'items': [4, 0, 7],
          'metrics': {'读数': 'min', '数量': 'count'},
          'frames': [
            {'range': bounds, 'note': '第一组'},
            {
              'range': [1, 2],
              'note': '第二组',
            },
          ],
          ...extra,
        }),
      );
      return (await deliver(task, '依次观察。\n\n$raw\n\n解释。')).text;
    }

    const valid = {'from': 0, 'to': 1};
    final first = figureContext(await output({}, valid));
    expect(first, contains('"当前区间":[1,2]'));
    expect(first, contains('"读数 数量":2'));
    expect(first, contains('"读数 读数":0'));
    expect(uiBody(await output({'indexFrom': 0}, valid)), isNull);
    for (final invalid in [
      {...valid, 'action': 'copy'},
      {...valid, 'from': -1},
      {...valid, 'to': 3},
      {...valid, 'from': 0.1},
      {'from': 2, 'to': 1},
    ]) {
      expect(uiBody(await output({}, invalid)), isNull);
    }
  });
  test('静态原生卡也不能冒充联动控件；只在有可验证的过程时重建', () async {
    const tree =
        '```guga-ui\n{"kind":"tree","title":"层级","items":["种子","叶","茎"],"parents":[-1,0,0]}\n```';
    const task = '给我交互式过程演示';
    final steps = await deliver(task, '顺序：萌发 → 生长 → 结果。\n\n$tree');
    expect(steps.text, contains('"type":"stepper"'));
    expect(steps.text, isNot(contains(uiFallback)));
    final plain = await deliver(task, '只能看到组成关系。\n\n$tree');
    expect(plain.text, contains(uiFallback));
    expect(plain.text, contains('层级'));
    final code = await deliver('只给代码', fence('圆形'), lesson: false);
    expect(copyableReply(code.text), contains('<svg'));
    expect(code.run.diagnostics!.delivered, isFalse);
  });
  test('从完整有序的讲解提取可切换的原始阶段，普通列表、跳号和数据题不套用', () async {
    for (final (title, stages) in [
      ('沉积岩成岩过程', ['压实：颗粒重新排列，孔隙逐渐变小。', '胶结：矿物沉淀，颗粒彼此连接。', '重结晶：晶粒重新生长。']),
      ('请求的处理过程', ['接收：读取请求并确定资源。', '调度：根据当前负载分配节点。', '反馈：返回处理结果。']),
      ('面团如何变化', ['混合：水分接触面粉。', '静置：水分逐渐分布均匀。', '揉制：面筋网络逐渐形成。']),
    ]) {
      final body = [
        for (final (i, stage) in stages.indexed) '**第${i + 1}步** $stage',
      ].join('\n\n');
      final text = '下面按顺序观察。\n\n$body\n\n各阶段的条件会影响后续结果。';
      final result = await deliver(title, text);
      expect(result.text, contains('"type":"stepper"'), reason: title);
      expect(result.text, endsWith('各阶段的条件会影响后续结果。'));
      final doc = uiBody(result.text)!;
      for (final stage in stages) {
        for (final part in stage.split('：')) {
          expect(doc, contains(part));
        }
      }
      for (final incomplete in [
        text.replaceFirst('第2步', '第4步'),
        text.replaceAll('步', '类'),
        text.replaceFirst(stages.last, ''),
      ]) {
        expect(
          await deliver(title, incomplete).then((v) => v.text),
          incomplete,
        );
      }
      expect((await deliver('只要文字说明$title', text)).text, text);
      expect((await deliver('$title，数据为 [9,2,7]', text)).text, text);
    }
  });
  test('SVG 诊断能区分不支持、危险内容和残缺语法，任何失败均保留正文', () async {
    for (final (body, status) in [
      for (final d in [
        'M 14',
        'M 0 0 L 20',
        'M 2 3 L 2 T',
        'M 0 0 Z 1',
        'M 1e500 8',
      ])
        (
          '<svg viewBox="0 0 240 140"><path d="$d"/></svg>',
          FigureDecision.invalid,
        ),
      (
        '<svg viewBox="0 0 360 200"><rect width="120" height="66"/><mask id="a"/></svg>',
        FigureDecision.unsupported,
      ),
      ('<svg viewBox="0 0 200 100"><script/></svg>', FigureDecision.rejected),
      (diagram('本机&#24050;核算'), FigureDecision.rejected),
      (diagram('本机<tspan>已计算</tspan>'), FigureDecision.rejected),
      ('<svg bad="', FigureDecision.invalid),
    ]) {
      final result = await deliver(
        '说明工作原理',
        '前文。\n\n```svg\n$body\n```\n\n后文。',
      );
      expect(result.run.diagnostics!.figure, status, reason: body);
      expect(result.text, isNot(contains('<svg')));
      expect(result.text, startsWith('前文。'));
      expect(result.text, endsWith('后文。'));
    }
  });
  test('交互协议缺结束行或误用 JSON 时保留完整推演与后续解释，跳过普通代码', () async {
    const payload =
        '{"kind":"steps","title":"相邻变换","items":["原料","过渡","终态"],'
        '"frames":[{"focus":0,"note":"保留 } 作为标注"},{"focus":1,"sources":[0],"note":"第一段变化"},{"focus":2,"sources":[1],"note":"第二段变化"}]}';
    const tail = '变化的关键在于相邻环节会传递前一步的结果。';
    for (final frame in [
      '```guga-ui\n$payload',
      '```guga-ui\n$payload```',
      '```json\n$payload\n```',
      payload,
    ]) {
      final raw = '留意中间环节。\n\n$frame\n\n$tail';
      final reply = await deliver('讲讲各环节如何变化', raw);
      expect(reply.text, contains('"type":"stepper"'), reason: frame);
      expect(reply.text, isNot(contains('"kind":"steps"')));
      expect(reply.text, endsWith(tail));
    }
    const asCode = '```json\n$payload\n```';
    expect((await deliver('只给代码', asCode, lesson: false)).text, asCode);
    const normal = '```json\n{"kind":"event","data":"注释"}\n```';
    expect((await deliver('讲解数据格式', normal)).text, normal);
  });
  test('独立主题意外只返回图或空标题时最多请求一次定性讲解，保留图和后文', () async {
    for (final subject in ['材料滞后', '相位差', '策略互斥']) {
      final answer = '$subject 描述相邻阶段的联系。因为前一步会影响下一步，所以结果随起点改变。例如比较先后两次的状态。';
      final visual = fence('起点');
      var calls = 0;
      Future<String> explain(String request) async {
        calls++;
        expect(request, contains(subject));
        expect(request, isNot(contains('起点')));
        expect(request, isNot(contains('<svg')));
        return answer;
      }

      final response = '## $subject\n\n$visual\n\n### 核心机制';
      final result = await deliver(subject, response, repair: explain);
      expect(calls, 1);
      expect(result.text, contains(visual));
      expect(result.text, endsWith(answer));
      expect(result.run.diagnostics!.review.name, 'revised');
      final only = await deliver(subject, visual, repair: explain);
      expect(only.text, startsWith(answer));
      expect(only.text, contains(visual));
      expect(calls, 2);
      await deliver(subject, response, privateInput: true);
      await deliver('继续上面的', response);
      await deliver('只画图解释$subject', visual);
      await deliver(subject, '因为前后状态相关，所以需要比较它们。比如先记录初态。\n\n$visual');
    }
  });
  test('静态示意与本轮可复核的数据分工，图形属性不能充当证据', () async {
    final svg = fence('装置');
    const task = '请逐步演示各环节，能用交互控件切换';
    for (final chain in ['受力 → 形变 → 卸载', '采样 → 编码 → 解码 → 还原']) {
      final result = await deliver(
        task,
        '观察装置。\n\n$svg\n\n顺序：$chain。\n\n回到起点后可以重新观察。',
      );
      expect(result.text, contains('```svg'));
      expect(result.text, contains('"type":"stepper"'));
      expect(result.text, contains(chain));
      expect(result.text, endsWith('回到起点后可以重新观察。'));
      expect(result.text, isNot(contains(uiFallback)));
      expect(result.run.diagnostics!.supplement, SupplementKind.localRelation);
    }
    final noEvidence = await deliver(task, '$svg\n\n没有明确的环节顺序。');
    expect(noEvidence.text, contains('没有明确的环节顺序。'));
    expect(noEvidence.text, contains(uiFallback));
    expect(noEvidence.text, isNot(contains('"type":"stepper"')));
    final opt = await deliver('解释装置', '左端是输入。\n\n$svg\n\n右端是输出。');
    expect(opt.text, isNot(contains(uiFallback)));
    expect(opt.text, contains('```svg'));
  });
  test('明确要源码时能复制完整代码，禁图时不渲染，普通网页代码不受影响', () async {
    final xml = diagram('边界');
    final raw = '```svg\n$xml\n```';
    for (final q in [
      '只给代码，写一个 SVG',
      '请给我 SVG 源码',
      'return SVG source code only',
    ]) {
      final result = await deliver(q, raw, lesson: false);
      expect(result.text, isNot(contains('```svg')));
      expect(copyableReply(result.text), contains(xml));
      expect(result.run.diagnostics!.delivered, isFalse);
    }
    expect((await deliver('不要图，只要文字', '简述。\n\n$raw')).text, '简述。');
    final page = '```html\n<body>\n$xml\n</body>\n```';
    expect((await deliver('解释这段 HTML', page, lesson: false)).text, page);
  });
  test('结构图围栏的大小写、缩进、缺尾和裸标签不应泄露源码或吞掉后文', () async {
    const task = '讲解收发双方的联系';
    final xml = diagram('发送方');
    for (final block in [
      '   ```SvG \r\n$xml\r\n  ```',
      '```svg\n$xml',
      '```svg\n$xml```',
      xml,
      '```xml\n$xml\n```',
      '```\n$xml\n```',
    ]) {
      final raw = '先看两侧分工。\n\n$block\n\n**关键原因**是分工。';
      final result = await deliver(task, raw);
      expect(result.text, contains('```svg\n'), reason: block);
      expect(result.text, endsWith('**关键原因**是分工。'));
      expect(result.run.diagnostics!.figure, FigureDecision.accepted);
      expect(copyableReply(result.text), isNot(contains('<svg')));
      expect(figureContext(result.text), isNot(contains('<svg')));
      expect(figureContext(result.text), contains('发送方'));
    }
    final inline = InlineUiReply(
      basic: false,
      allowFigures: true,
      explaining: true,
      question: task,
    );
    for (var i = 1; i < xml.length; i++) {
      final partial = inline.present(
        '先看两侧分工。\n\n${xml.substring(0, i)}',
        streaming: true,
      );
      expect(partial, isNot(contains('<svg')), reason: '$i');
    }
    expect(
      figureContext('前言\n   ```SvG\r\n$xml\r\n   ```\n结语'),
      isNot(contains('<svg')),
    );
  });
  test('已知参数优先于任意示意图，静态图不能阻断可复算的逐步演示', () async {
    for (final target in [-4, 2, 8, 13]) {
      final task = '交互演示二分查找，在 [-4,0,2,2,8] 中找 $target，下标从 1 开始';
      const prose = '每次比较区间的中点和目标值。';
      final response = '$prose\n\n${fence('目标为 63')}\n\n区间为空时结束。';
      final result = await deliver(task, response);
      expect(result.text, isNot(contains('<svg')));
      expect(result.text, contains('区间为空时结束。'));
      expect(result.text, contains('"type":"lookup"'));
      expect(result.text, contains('"indexFrom":1'));
      expect(result.run.diagnostics!.supplement, SupplementKind.localLookup);
      expect(result.run.diagnostics!.figure, FigureDecision.rejected);
    }
  });
}
