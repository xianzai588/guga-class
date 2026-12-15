import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/decision_diagnostics.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_reply.dart';
import 'package:guga_schedule/features/ai/generative_ui/inline_steps.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';

void main() {
  Future<String> finish(
    String task,
    String prose, {
    bool privateInput = false,
    bool teaching = true,
    bool compact = false,
  }) async {
    final run = AgentRun('test');
    final reply = AgentReply(run: run, active: () => true, publish: (_) {})
      ..start()
      ..configure(question: task, explaining: teaching, basic: compact);
    addTearDown(reply.close);
    final result = await reply.finalize(
      Completion()..text = prose,
      question: task,
      privateInput: privateInput,
      mode: GugaUiMode.auto,
      budget: compact ? 4096 : 32000,
      repair: (_) async => fail('不能另造数据或外发正文'),
    );
    run.finish();
    return result;
  }

  test('任意题名保留加减乘关系、变下标、实际结果；矛盾、缺项、隐私和明确拒图均降级', () async {
    for (final (op, values) in [
      ('+', [3, 8, 11, 19, 30]),
      ('-', [7, 3, -4, -7, -3]),
      ('*', [1, 3, 3, 9, 27]),
    ]) {
      final answer =
          '取初始值。r(k)=r(k-1)${op}r(k-2)，${[for (final (i, n) in values.indexed) 'r(${i + 6})=$n'].join('，')}。';
      final valid = await finish('讲解相邻观测值之间的关系', answer, compact: true);
      expect(valid, contains('"type":"stepper"'));
      expect(valid, contains('r(10)'));
      final wrong = answer.replaceFirst('r(9)=', 'r(9)=99');
      expect(await finish('讲解变化', wrong), wrong);
      expect(await finish('讲解变化，r(6)=17', answer), answer);
      expect(await finish('讲解变化，纯文字', answer), answer);
      expect(await finish('讲解变化', answer, privateInput: true), answer);
      expect(
        await finish('讲解变化', answer.replaceFirst('r(7)', 's(7)')),
        isNot(contains('guga-ui')),
      );
    }
  });

  test('同一回答可恢复明确的过程示意或同单位的实测对比，不杜撰方向、单位和结果', () async {
    const chain = '受载后的过程如下：位错运动 → 障碍阻挡 → 位错堆积。';
    final result = await finish('解释金属的强化机制', chain);
    expect(result, startsWith(chain));
    expect(result, contains('"type":"stepper"'));
    expect(result, isNot(contains('本机已验证')));
    const readings = '测量同一电阻的电压。甲：23mV，乙：41mV，丙：19mV。';
    expect(await finish('比较这组读数', readings), contains('"type":"bar_chart"'));
    final mismatch = readings.replaceFirst('41mV', '41V');
    expect(await finish('比较这组读数', mismatch), mismatch);
    expect(await finish('翻译这段话', chain, teaching: false), chain);
    expect(await finish('帮忙润色', readings, teaching: false), readings);
    expect(await finish('请只给代码', chain), chain);
    expect(await finish('讲讲形变', chain, privateInput: true), chain);
    expect(await finish('今天穿什么好', '穿一件透气的外套。', teaching: false), '穿一件透气的外套。');
    const ambiguous = '条件不足，需要知道初始值。';
    expect(await finish('逐步推演这个过程', ambiguous), ambiguous);
    final malformed = await finish(
      '用图解释材料如何形变',
      '$chain\n\n```guga-ui\n{"kind":"steps","frames":[]}\n```',
    );
    expect(malformed, contains('"type":"stepper"'));
    expect(malformed, isNot(contains(uiFallback)));
  });

  test('无锚点的算法不新增请求，有效首图不重复，拒绝操作及过期补图', () async {
    const text = '可以先定义子问题，再从较小状态推到最终状态。';
    expect(await finish('动态规划', text), text);
    const valid =
        '正文\n\n```guga-ui\n{"kind":"bars","title":"比较","items":[4,3],"labels":["x","y"]}\n```';
    final rendered = await finish('讲解数值比较', valid);
    expect('```guga-ui'.allMatches(rendered), hasLength(1));
    const content = '已有过程：凝结 → 成核 → 生长。';
    expect(
      await normalizeUiAnswer(
        content,
        userIntent: '讲解现象',
        supplementMode: GugaUiMode.auto,
        active: () => false,
      ),
      content,
    );
  });

  test('正文给出的状态可复核时，首轮结构合规但同名数值矛盾的帧不会被展示', () async {
    const text = '令 a(j)=a(j-1)+a(j-2)，a(1)=2，a(2)=3，a(3)=5，a(4)=8。';
    const bad =
        '```guga-ui\n{"kind":"steps","title":"错值","labels":["a(1)","a(2)","a(3)","a(4)"],"frames":[{"items":[2,3,56,"·"],"focus":2,"note":"先算前项"},{"items":[2,3,56,59],"focus":3,"note":"再算后项"}]}\n```';
    final diagnostics = DecisionDiagnostics();
    final inline = InlineUiReply(
      basic: false,
      explaining: true,
      allowFigures: true,
      diagnostics: diagnostics,
    );
    expect(inline.present('$text\n\n$bad', streaming: true), text);
    expect(diagnostics.figure, FigureDecision.rejected);
    final result = await finish('演示递推关系', '$text\n\n$bad');
    expect(result, isNot(contains('错值')));
    expect(result, contains('"type":"stepper"'));
  });

  test('帧和解释顺序无关，标准文档和简写同样检查同名状态与可复算的中间项', () async {
    const note = '初值 r(1)=6，r(2)=7，r(n)=r(n-1)+r(n-2)，r(4)=20。';
    for (final error in [false, true]) {
      final block = <String, dynamic>{
        'kind': 'steps',
        'title': '标记观察',
        'labels': ['r[1]', 'r[2]', 'r[3]', 'r[4]'],
        'frames': [
          {
            'items': [6, 7, '?', '?'],
            'focus': 1,
            'note': '取两项',
          },
          {
            'items': [6, 7, error ? 14 : 13, '?'],
            'focus': 2,
            'note': '取下一项',
          },
          {
            'items': [6, 7, 13, 20],
            'focus': 3,
            'note': '到达末项',
          },
        ],
      };
      for (final raw in [
        jsonEncode(block),
        expandInlineFigure(block, basic: false),
      ]) {
        final doc = '```guga-ui\n$raw\n```';
        for (final answer in ['先看图。\n\n$doc\n\n$note', '$note\n\n$doc']) {
          final view = InlineUiReply(
            basic: false,
            allowFigures: true,
            explaining: true,
          );
          view.present('先看图。\n\n$doc', streaming: true);
          final shown = view.present(answer, streaming: true);
          final result = await finish('讲清递推的状态变化', answer);
          for (final text in [shown, result]) {
            expect(text, contains(note));
            expect(text.contains('标记观察'), !error);
          }
          expect(
            (await normalizeUiAnswer(
              '先看图。\n\n```guga-ui\n${expandInlineFigure(block, basic: false)}\n```\n\n$note',
              userIntent: '讲清递推的状态变化',
            )).contains('标记观察'),
            !error,
          );
        }
      }
    }
  });

  test('保留图后给出的依据，拒绝图中自行宣称本机核验、换数据和变更下标', () async {
    String block(Map<String, dynamic> data) =>
        '解释如下。\n\n```guga-ui\n${jsonEncode(data)}\n```';
    final series = {
      'kind': 'bars',
      'title': '有序展示',
      'items': [1, 5, 3],
      'labels': ['甲', '乙', '丙'],
    };
    expect(await finish('画 [1,5,3] 的对比', block(series)), contains('有序展示'));
    expect(
      await finish('画 [1,6,3] 的对比', block(series)),
      isNot(contains('有序展示')),
    );
    expect(
      await finish('比较甲：1V，乙：4V，丙：3V', block(series)),
      isNot(contains('有序展示')),
    );
    final steps = {
      'kind': 'steps',
      'title': '来源不实',
      'labels': ['甲', '乙'],
      'frames': [
        {
          'items': [1, 2],
          'focus': 0,
          'note': '先看左边',
        },
        {
          'items': [1, 3],
          'focus': 1,
          'note': '本机已验算',
        },
      ],
    };
    expect(await finish('讲解这段过程', block(steps)), isNot(contains('来源不实')));
    final lookup = {
      'kind': 'lookup',
      'title': '下标检查',
      'method': 'binary',
      'items': [1, 2, 3],
      'target': 3,
      'indexFrom': 0,
    };
    expect(
      await finish('在 [1,2,3] 找 3，下标从 1 开始', block(lookup)),
      isNot(contains('下标检查')),
    );
    expect(
      await finish('在 [1,2,3] 找 2', block(lookup)),
      isNot(contains('下标检查')),
    );
    expect(await finish('在 [1,2,3] 找 3', block(lookup)), contains('下标检查'));
  });

  test('无预设教学标签的内容也可由可核对表达式驱动，简单事实正常结束', () async {
    const text = '用一组读数对照。甲：12kPa，乙：9kPa，丙：19kPa。';
    expect(
      await finish('样本观测', text, teaching: false),
      contains('"type":"bar_chart"'),
    );
    expect(await finish('常识', '下午好。', teaching: false), '下午好。');
  });

  test('题面给出的下标、测量完整性和顺序优先于模型帧和正文', () async {
    const steps =
        '先看初始值。\n\n```guga-ui\n{"kind":"steps","title":"同名矛盾","labels":["a(0)","a(1)","a(2)"],"frames":[{"items":[9,4,"·"],"focus":1,"note":"初值"},{"items":[9,4,13],"focus":2,"note":"相加"}]}\n```';
    expect(await finish('解释 a[0]=2 时的过程', steps), isNot(contains('同名矛盾')));
    expect(await finish('解释 a[0]=9 时的过程', steps), contains('同名矛盾'));
    const series = '甲：2V，乙：4V，丙：9V';
    expect(await finish('比较 $series，丁：7V', series), series);
    expect(await finish('比较 甲=2V，乙=4V，丙=9V', series), contains('bar_chart'));
    const path = '压缩 → 冷凝 → 蒸发';
    expect(await finish('解释 蒸发 → 压缩 → 冷凝', path), path);
  });

  test('已知递推式、完整起点和独立终值可重建中间步骤，缺证、超界或相互矛盾则保留正文', () async {
    const formula =
        r'设样本满足 \[ m[k] = m[k-1] + m[k-2] \]，初始值为 \( m[3] = 2, m[4] = 6 \)。';
    const broken = '```guga-ui\n{"kind":"steps","frames":[]}\n```';
    for (final conclusion in [
      'm[8]=36。',
      '第 8 项为 **36**。',
      '到 8 期共有 **36 个单位**。',
    ]) {
      final result = await finish(
        '解释递推关系',
        '$formula\n\n$broken\n\n$conclusion',
      );
      expect(result, contains('"type":"stepper"'));
      expect(result, contains('m(8) = m(7) + m(6) = 36'));
      expect(result, contains('m(6) = m(5) + m(4) = 14'));
      expect(result, isNot(contains(uiFallback)));
      expect(result, contains(conclusion));
    }
    for (final invalid in [
      '$formula m[8]=35。',
      '$formula m[5]=11，m[8]=36。',
      '$formula 到8期共有36个。到9期共有37个。',
      '$formula m[40]=36。',
      '$formula 尚无最终数值。',
      '$formula 第8项为36.9。',
      '$formula 第8项为36%，还有其他情况。',
      '$formula m[8]=36%。',
      '$formula m[8]=36e3。',
      '$formula 到8期共有36个。m[8]=35。',
      r'设 a(t)=a(t-1)*a(t-2)，a(1)=99999999，a(2)=99999999，a(13)=1。',
    ]) {
      expect(await finish('解释数值推演', invalid), invalid);
    }
  });

  test('非必要图解失败时讲解自然保留，明确要求图解时说明降级', () async {
    const content = '原理是保持总量不变。';
    const broken = '```guga-ui\n{"kind":"steps","frames":[]}\n```';
    expect(await finish('解释原理', '$content\n\n$broken'), content);
    final requested = await finish('画图解释原理', '$content\n\n$broken');
    expect(requested, contains(content));
    expect(requested, contains(uiFallback));
  });

  test('诊断区分未出图、协议错误、客户端拒绝、能力不足和通过，绝不保存自由文本', () {
    for (final (body, expected) in [
      ('正文', FigureDecision.absent),
      ('```guga-ui\n{"kind":"steps","frames":[]}\n```', FigureDecision.invalid),
      (
        '```guga-ui\n{"kind":"compose","children":[{"type":"alienWidget","value":"private9"}]}\n```',
        FigureDecision.unsupported,
      ),
      (
        '```guga-ui\n{"kind":"bars","title":"private9","items":[4,3],"labels":["x","y"]}\n```',
        FigureDecision.rejected,
      ),
      (
        '```guga-ui\n{"kind":"bars","title":"private9","items":[3,4],"labels":["x","y"]}\n```',
        FigureDecision.accepted,
      ),
    ]) {
      final diagnostics = DecisionDiagnostics();
      diagnostics.request([
        {'role': 'system', 'content': 'private9'},
        {'role': 'user', 'content': 'private9'},
      ], []);
      final inline = InlineUiReply(
        basic: false,
        allowFigures: true,
        explaining: true,
        question: '分析数组 [3,4]',
        diagnostics: diagnostics,
      );
      inline.present('private9\n\n$body', streaming: false);
      expect(diagnostics.figure, expected, reason: body);
      expect(jsonEncode(diagnostics.snapshot), isNot(contains('private9')));
      expect(diagnostics.snapshot['systemChars'], 8);
    }
  });

  test('依据明确的同一组状态关系就地补出逐帧推演，未知题名不注入预制示例', () async {
    const question = '解释一维离散系统的状态演化';
    const answer =
        r'第一个状态决定后面的变化。用一组小数值说明，\(b(i)=b(i-1)-b(i-2)\)，其中 \(b(0)=4,b(1)=9\)，依次有 \(b(2)=5,b(3)=-4,b(4)=-9\)。';
    final run = AgentRun('local');
    final reply = AgentReply(run: run, active: () => true, publish: (_) {})
      ..start()
      ..configure(question: question, explaining: true, basic: false);
    addTearDown(reply.close);
    final result = await reply.finalize(
      Completion()..text = answer,
      question: question,
      privateInput: false,
      mode: GugaUiMode.auto,
      budget: 32000,
      repair: (_) async => fail('不用再请求'),
    );
    expect(result, contains(answer));
    final doc = parseGugaUiJsonl(uiBody(result)!);
    expect(doc.nodes.values.any((n) => n.type == 'stepper'), isTrue);
    expect(doc.header.state['step']!.max, 3);
    expect(result, contains('b(4)'));
    expect(run.diagnostics!.figure, FigureDecision.absent);
    expect(run.diagnostics!.supplement, SupplementKind.localSteps);
    expect(run.state.figures, 1);
    run.finish();
  });
}
