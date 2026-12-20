import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/security/capabilities.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import 'ai_loopback.dart';

void main() {
  late ModelLoopback model;
  late HttpClient client;
  late AgentRun run;
  final term = LocalTerm.create('测试学期');
  const load = 'load_skills';
  const detail = 'visual-detail', examples = 'visual-examples';
  const both = {
    'ids': [examples, detail],
  };
  void start({int spent = 0, TaskLimits policy = const TaskLimits()}) {
    final b = AgentBudget(policy: policy);
    for (var i = 0; i < spent; i++) {
      b.model();
    }
    run = AgentRun('test', budget: b)..start();
    addTearDown(run.finish);
  }

  setUp(() async {
    model = await ModelLoopback.start();
    client = HttpOverrides.runWithHttpOverrides(HttpClient.new, LoopbackHttp());
    addTearDown(() => client.close(force: true));
    start();
  });

  Future<Completion> ask({
    String q = '说明一下',
    int window = 32000,
    AiSkill? skill,
    bool hybrid = true,
    AiCapabilityPolicy caps = AiCapabilityPolicy.allowAll,
  }) => runAgent(
    client,
    model.endpoint,
    term,
    [
      {'role': 'user', 'content': q},
    ],
    hybridSkills: hybrid,
    run: run,
    budget: window,
    selectedSkill: skill,
    capabilities: caps,
    update: (_) {},
    onTool: (_) {},
  );

  List<Data> messages(int index) =>
      (model.bodies[index]['messages'] as List).cast<Data>();
  String system(int index) => messages(index).first['content'];
  Iterable<String> tools(int index) =>
      (model.bodies[index]['tools'] as List? ?? []).map(
        (s) => s['function']['name'] as String,
      );
  void reject(int status, String message) => model.replies.add((r) {
    r.statusCode = status;
    r.headers.set('Retry-After', '0');
    r.write(message);
  });

  test('M4-01 A 仅按计划轮次调度，余一次请求仍沿用旧声明', () async {
    start(spent: 8);
    model.reply('完成');
    await ask(hybrid: false);
    expect(system(0), startsWith(gugaHandbook));
    expect(tools(0), isNotEmpty);
    expect(tools(0), isNot(contains(load)));
    expect(jsonEncode(messages(0)), isNot(contains('只交付最终回答')));
  });
  test('M4-02 A 传输重试即使耗至最后一次仍重发原包', () async {
    start(spent: 7);
    reject(503, '暂不可用');
    model.reply('好');
    await ask(hybrid: false);
    expect(tools(0), isNotEmpty);
    expect(model.bytes.last, orderedEquals(model.bytes.first));
    expect(run.budget.counts['modelRequests'], 9);
  });
  test('M4-05 B 零加载不按题目选包，前缀与声明稳定', () async {
    for (final q in ['你好', '请生成交互函数图', '请分析我的期末报告']) {
      model.reply('完成');
      await ask(q: q);
      start();
    }
    expect(model.bytes, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(tools(i).last, load);
      expect(
        system(i).split(gugaAnswerStrategy).first,
        system(0).split(gugaAnswerStrategy).first,
      );
      expect(system(i), isNot(contains('## 已注册组件')));
      expect(system(i), isNot(contains('## 结构示例')));
      for (final tag in ['plot', 'plane', 'tiles', 'network', 'sequence']) {
        expect(system(i), contains('<$tag '));
      }
    }
  });
  test('M4-06 恢复沿用已尝试次数，断点不含手册正文', () async {
    model.tool(load, both);
    model.reply('完成');
    await ask();
    final raw = run.budget.snapshot;
    expect(jsonEncode(raw), isNot(contains('## 已注册组件')));
    run = AgentRun('test', budget: AgentBudget.restore(raw, const TaskLimits()))
      ..start();
    addTearDown(run.finish);
    model.reply('完成');
    await ask();
    expect(tools(2), isNot(contains(load)));
    expect(jsonEncode(messages(2)), isNot(contains('## 已注册组件')));
  });
  test('M4-08 批量结果只追加一次，重试保留原调用，末轮不再装载', () async {
    model.tool(load, both);
    reject(400, 'stream_options unsupported');
    model.reply('好');
    expect((await ask()).text, '好');
    expect(run.budget.counts['toolAttempts'], 1);
    expect(run.budget.counts['modelRequests'], 3);
    expect(messages(1).take(2), messages(0));
    expect(messages(2), messages(1));
    expect(tools(1), isNot(contains(load)));
    final result = messages(1).last;
    expect(result['role'], 'tool');
    expect(result['tool_call_id'], 'call-1');
    final data = jsonDecode(result['content']);
    expect(data['loaded'].map((v) => v['id']), [detail, examples]);
    expect(data['loaded'][0]['text'], contains('## 已注册组件'));
    expect(data['loaded'][1]['text'], contains('### 同量程比较'));
    expect(run.state.toolNames, [load]);
  });
  test('M4-09 同一批和跨轮重复 ID 不重发正文，调用一一配对', () async {
    for (var i = 0; i < AgentBudget.maxTools - 1; i++) {
      run.budget.tool('test', AgentBudget.maxTools);
    }
    model.replies.add(
      (r) => r.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'tool_calls': [
                  for (final (id, pack) in [('a', detail), ('b', examples)])
                    {
                      'id': id,
                      'type': 'function',
                      'function': {
                        'name': load,
                        'arguments': jsonEncode({
                          'ids': [pack, pack],
                        }),
                      },
                    },
                ],
              },
            },
          ],
        }),
      ),
    );
    model.tool(load, both);
    model.reply('完成');
    await ask();
    expect(
      messages(
        1,
      ).where((m) => m['role'] == 'tool').map((m) => m['tool_call_id']),
      ['a', 'b'],
    );
    expect(jsonEncode(messages(1)), contains('## 结构示例'));
    expect(tools(1), isNot(contains(load)));
    final last = jsonEncode(messages(2));
    expect('## 结构示例'.allMatches(last), hasLength(1));
    expect('## 已注册组件'.allMatches(last), hasLength(1));
    expect(run.budget.counts['toolAttempts'], AgentBudget.maxTools);
    expect(tools(2), isEmpty);
  });
  for (final invalid in [
    <String, dynamic>{
      'ids': ['bad'],
    },
    {'ids': []},
    {
      'ids': [examples],
      'related_tools': ['update_memory'],
    },
  ]) {
    test('M4-11 首次计算失败后参考失败仍保留 L1 回答 $invalid', () async {
      model.tool('calculate', {});
      model.tool(load, invalid);
      model.reply('继续回答');
      expect((await ask()).text, '继续回答');
      // 编造的参考名也必须如实报失败，不能返回空的成功结果。
      expect(jsonEncode(messages(2)), contains('参考不可用'));
      expect(run.diagnostics!.skillFallbackReason, isNotNull);
      expect(tools(2), isEmpty);
      expect(system(2), contains('<plane '));
      expect(jsonEncode(messages(2)), isNot(contains('## 结构示例')));
    });
  }
  test('M4-11 文本误调参考被拒绝，上一轮失败也能继续', () async {
    model.tool('calculate', {});
    model.reply('{"tool":"load_skills","ids":["visual-detail"]}');
    model.reply('已答');
    expect((await ask()).text, '已答');
    expect(run.diagnostics!.skillLoadedIds, isEmpty);
    expect(jsonEncode(messages(2)), isNot(contains('## 已注册组件')));
  });
  test('M4-12 剩一次请求时禁用所有工具含文本查询', () async {
    start(spent: 8);
    model.reply('答复');
    await ask();
    expect(tools(0), isEmpty);
    expect(run.diagnostics!.skillFallbackReason, 'budget');
    expect(jsonEncode(messages(0)), contains('只交付最终回答'));
    expect(run.budget.counts['modelRequests'], 9);
  });
  test('M4-12 最后一次收到文本查询也不执行', () async {
    start(spent: 8);
    model.reply('{"tool":"get_exams"}');
    await expectLater(ask(), throwsA(isA<AiEndpointException>()));
    expect(run.budget.hasToolAttempts, isFalse);
    expect(model.bytes, hasLength(1));
  });
  test('M4-12 费用或输出无法覆盖下次请求时不开放参考', () async {
    for (final policy in const [
      TaskLimits(output: 4096),
      TaskLimits(input: 9000),
      TaskLimits(cost: 0.012, inputPrice: 1, outputPrice: 1),
    ]) {
      start(policy: policy);
      model.reply('回答');
      await ask();
      expect(tools(model.bodies.length - 1), isNot(contains(load)));
      expect(run.diagnostics!.skillFallbackReason, 'budget');
    }
  });
  test('M4-13 剩两次请求可批量读取，最后一次只能回答', () async {
    start(spent: 7);
    model.tool(load, both);
    model.reply('好');
    await ask();
    expect(tools(0), contains(load));
    expect(tools(1), isEmpty);
    expect(messages(1).last['content'], contains('只交付最终回答'));
    expect(run.budget.counts['modelRequests'], 9);
  });
  test('M4-13 B 检索子请求也不能耗尽最后一次主回答机会', () async {
    start(spent: 7);
    model.reply('好');
    await ask();
    expect(
      () => run.budget.search(responses: true),
      throwsA(isA<AiEndpointException>()),
    );
    expect(run.budget.remainingModels, 1);
  });
  for (final status in [400, 503]) {
    test('M4-14 重试耗至最后一次必须重建无工具请求 $status', () async {
      start(spent: 7);
      reject(status, 'stream_options unsupported');
      model.reply('好');
      await ask();
      expect(tools(0), contains(load));
      expect(tools(1), isEmpty);
      expect(jsonEncode(messages(1)), contains('只交付最终回答'));
      if (status == 503) {
        expect(run.diagnostics!.snapshot['transientRetries'], 1);
      }
    });
  }
  test('M4-15 窗口装不下参考时继续交付', () async {
    model.tool(load, both);
    model.reply('仍然能回答');
    expect((await ask(window: 6400)).text, '仍然能回答');
    expect(run.diagnostics!.skillFallbackReason, 'window');
    expect(run.diagnostics!.skillLoadedIds, isEmpty);
    expect(system(1), contains('<plot '));
    expect(jsonEncode(messages(1)), isNot(contains('## 结构示例')));
  });
  test('M4-15 首次携带正文被服务端缩窗拒绝，保留配对并用 L1 重试', () async {
    model.tool(load, both);
    reject(400, 'maximum context length is 5200 tokens');
    model.reply('仍然能回答');
    expect((await ask()).text, '仍然能回答');
    expect(jsonEncode(messages(1)), contains('## 结构示例'));
    expect(jsonEncode(messages(2)), isNot(contains('## 结构示例')));
    expect(system(2), contains('<plot '));
    final result = messages(2).singleWhere((m) => m['role'] == 'tool');
    expect(result['tool_call_id'], 'call-1');
    expect(jsonDecode(result['content'])['error'], 'window');
    expect(run.budget.counts['toolAttempts'], 1);
  });
  test('M4-16 不支持原生工具时恢复完整说明，课表仍可文本查询', () async {
    reject(422, 'tools unsupported');
    model.reply('{"tool":"get_exams"}');
    model.reply('无考试');
    await ask();
    expect(tools(0), contains(load));
    for (final i in [1, 2]) {
      expect(tools(i), isEmpty);
      expect(system(i), startsWith(gugaHandbook));
      expect(system(i), isNot(contains(load)));
    }
    expect(messages(2).last['content'], contains('本机查询结果'));
    expect(run.state.toolNames, ['get_exams']);
  });
  test('M4-17 禁止工具不出现目录与声明', () async {
    model.reply('好');
    await ask(q: '不要使用任何工具，解释一下函数');
    expect(tools(0), isEmpty);
    expect(system(0), startsWith(gugaHandbook));
    expect(system(0), isNot(contains(load)));
  });
  test('M4-18 加载参考不改变读取权限，不允许提案', () async {
    model.tool(load, both);
    model.reply(
      '```json\n{"courses":[{"op":"add","name":"高数","weekday":1,"weeks":[1],"start_section":1,"end_section":2}]}\n```',
    );
    await expectLater(
      ask(
        skill: AiSkill.agenda,
        caps: const AiCapabilityPolicy(disabled: {AiCapability.readSchedule}),
      ),
      throwsA(isA<AiEndpointException>()),
    );
    expect(tools(0), contains(load));
    expect(tools(1), isNot(contains('get_schedule')));
    expect(tools(1), isNot(contains('update_memory')));
    expect(system(1), contains('只读任务'));
  });
  test('M4-19 八种 AiSkill 的工具集合在加载前后与 A 一致', () async {
    for (final skill in AiSkill.values) {
      final index = model.bodies.length;
      start();
      model.reply('完成');
      await ask(skill: skill, hybrid: false);
      start();
      model.tool(load, both);
      model.reply('完成');
      await ask(skill: skill);
      expect(tools(index + 1), [...tools(index), load], reason: skill.name);
      expect(tools(index + 2), tools(index), reason: skill.name);
    }
  });
  test('M4-20 混入课表查询仍阻止外发修图', () async {
    model.tool(load, both);
    model.tool('get_exams', {});
    model.reply('好');
    await ask();
    final reply = AgentReply(run: run, active: () => true, publish: (_) {});
    expect(reply.repairSources, isNotEmpty);
    expect(tools(2), isEmpty);
  });
  test('M4-22 加载后传输重试只剩最后一包，原调用与结果均保留一次', () async {
    start(spent: 6);
    model.tool(load, both);
    reject(503, '请重试');
    model.reply('好');
    await ask();
    expect(tools(1), isNotEmpty);
    expect(tools(2), isEmpty);
    expect(messages(2).take(messages(1).length), messages(1));
    expect(messages(2).last['content'], contains('只交付最终回答'));
    expect(run.budget.counts['toolAttempts'], 1);
    expect(run.budget.counts['modelRequests'], 9);
    expect(run.diagnostics!.skillLoadedBytes, 6880);
  });
}
