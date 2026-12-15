import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';

void main() {
  const subject = '熔点降低';
  const stalled = '你想了解熔点降低的哪一部分？';
  const answer =
      '熔点降低是混合物开始凝固的温度比纯物质更低。因为溶质影响液相的稳定性，形成晶体需要进一步降温。例如盐水在纯水已经结冰时仍可能保持液态。';
  var calls = 0;
  late Map<String, Object> diagnostics;
  var enabled = true;
  Future<String> finish(
    String question,
    String first, {
    bool private = false,
    bool explaining = true,
    int budget = 32000,
    String revision = answer,
    bool cancel = false,
    bool offline = false,
  }) async {
    calls = 0;
    enabled = true;
    final run = AgentRun('check');
    final reply = AgentReply(run: run, active: () => enabled, publish: (_) {})
      ..start()
      ..configure(question: question, explaining: explaining, basic: false);
    try {
      return await reply.finalize(
        Completion()..text = first,
        question: question,
        privateInput: private,
        mode: GugaUiMode.auto,
        budget: budget,
        repair: (prompt) async {
          calls++;
          expect(prompt, isNot(contains(first)));
          expect(prompt, isNot(contains('内部测试正文')));
          expect(prompt, isNot(contains('周期表格私有记录')));
          if (cancel) enabled = false;
          if (offline) throw Exception('offline');
          return revision;
        },
      );
    } finally {
      diagnostics = run.diagnostics!.snapshot;
      reply.close();
      run.finish();
    }
  }

  test('独立学习目标只收到反问或同义反复，同一轮至多修正一次，调试仅输出枚举', () async {
    for (final first in [stalled, '熔点降低就是熔点降低。', '熔点降低是一个常见现象。你更想了解定义还是应用？']) {
      expect(await finish('请解释$subject', first), answer);
      expect(calls, 1);
      expect(diagnostics['review'], 'revised');
      expect(diagnostics['delivery'], 'lesson');
      expect(jsonEncode(diagnostics), isNot(contains(subject)));
    }
  });
  test('不重发简单事实、缺条件、隐私、追问和用户已指定的简洁文体', () async {
    for (final (task, first) in [
      ('简单说说$subject', stalled),
      ('一句话介绍$subject', stalled),
      ('只要公式', stalled),
      ('继续解释一下', stalled),
      ('我的熔点降低实验', stalled),
      ('请解释$subject，学号 13579357', stalled),
      ('解释一下$subject', answer),
      (subject, '不同条件下含义有差异，需要提供物质和压强才能计算。'),
      (subject, '这是一个不能协助的请求。'),
      ('日常聊天', '你好！'),
      (subject, '先讨论起点，再检查适用范围。'),
      (subject, '你指的是哪一种材料？存在多种可能的定义。'),
    ]) {
      expect(await finish(task, first), first, reason: task);
      expect(calls, 0, reason: task);
    }
    expect(await finish(subject, stalled, private: true), stalled);
    expect(calls, 0);
    expect(await finish(subject, stalled, budget: 200), stalled);
    expect(calls, 0);
  });
  test('丢弃偏题、失效、引入行为和不完整的修订，保留原回复，取消时不交付', () async {
    for (final bad in [
      '',
      stalled,
      '这是一段无关的讲解。因为温度不同，结果也不同。例如空气。',
      '$answer\n已为你保存。',
      '$answer\nhttps://example.org',
      '$answer\n```guga-ui\n{}\n```',
      '$answer\n结果是 928。',
    ]) {
      expect(await finish(subject, stalled, revision: bad), stalled);
      expect(calls, 1);
      expect(diagnostics['review'], 'kept');
    }
    expect(await finish(subject, stalled, offline: true), stalled);
    expect(calls, 1);
    await expectLater(
      finish(subject, stalled, cancel: true),
      throwsA(anything),
    );
    expect(calls, 1);
  });
  test('未预判为教学时也根据实际讲解结构评估交付，不发生额外请求', () async {
    expect(await finish('这事儿怎么想才对', answer, explaining: false), answer);
    expect(diagnostics['delivery'], 'lesson');
    expect(calls, 0);
    expect(await finish('昨晚休息得好吗', '还不错。', explaining: false), '还不错。');
    expect(diagnostics['delivery'], 'direct');
    expect(calls, 0);
  });
}
