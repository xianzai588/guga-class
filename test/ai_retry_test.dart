import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import 'ai_loopback.dart';

void main() {
  late ModelLoopback server;
  late HttpClient client;
  late AgentRun run;
  late LocalTerm term;
  final tools = <String>[];
  final visible = <String>[];
  var current = true, allowed = true;

  AgentRun start([AgentBudget? budget]) {
    final task = AgentRun('retry', budget: budget)..start();
    addTearDown(task.finish);
    return task;
  }

  setUp(() async {
    server = await ModelLoopback.start();
    client = HttpOverrides.runWithHttpOverrides(HttpClient.new, LoopbackHttp());
    addTearDown(() => client.close(force: true));
    term = LocalTerm.create('新学期');
    current = allowed = true;
    tools.clear();
    visible.clear();
    run = start();
  });

  Future<Completion> send() => runAgent(
    client,
    server.endpoint,
    term,
    [
      {'role': 'user', 'content': '帮我核算五加九'},
    ],
    budget: 32000,
    run: run,
    onTool: tools.add,
    update: (v) {
      if (v.text.isNotEmpty) visible.add(v.text);
    },
    stillActive: () => current,
    memoryCurrent: () => allowed,
    memorySection: '只在授权有效时使用的测试内容',
  );

  void error(int status, {String text = 'overloaded', String? after = '0'}) {
    server.replies.add((response) {
      response.statusCode = status;
      if (after != null) response.headers.set('Retry-After', after);
      final body = jsonEncode({
        'error': {'message': text},
        'usage': {'prompt_tokens': 6, 'completion_tokens': 0},
      });
      response.write(status == 200 ? 'data: $body\n\n' : body);
    });
  }

  test('繁忙一次后成功，观测开关不改变首发或重试字节，预算逐次计量', () async {
    for (final observe in [true, false]) {
      if (!observe) run = start(AgentBudget(observeUsage: false));
      error(200, text: '系统繁忙');
      server.reply('十四', usage: {'prompt_tokens': 21, 'completion_tokens': 3});
      expect((await send()).text, '十四');
      expect(run.budget.counts['modelRequests'], 2);
      expect(run.budget.counts, isNot(contains('compatibilityRetries')));
      expect(run.budget.snapshot['output'], 4096 + 3);
      expect(run.diagnostics!.snapshot['calls'], 2);
      expect(run.diagnostics!.snapshot['transientRetries'], 1);
      expect(run.budget.snapshot, isNot(contains('transientRetries')));
      expect(run.metrics, isNot(contains('transientRetries')));
      expect(run.metrics['parameterRecords'], 2);
      if (observe) {
        expect(run.budget.requestUsage.map((r) => r['reportedInputTokens']), [
          6,
          21,
        ]);
      } else {
        expect(run.budget.requestUsage, isEmpty);
      }
    }
    expect(server.bytes, hasLength(4));
    for (final bytes in server.bytes.skip(1)) {
      expect(bytes, server.bytes.first);
    }
  });

  test('连续繁忙只重试两次，仍报原错误', () async {
    for (var i = 0; i < 3; i++) {
      error(529);
    }
    server.reply('不应送达');
    await expectLater(
      send(),
      throwsA(
        isA<AiEndpointException>()
            .having((e) => e.statusCode, '状态', 529)
            .having((e) => e.message, '原错误', '模型服务繁忙，请稍后重试'),
      ),
    );
    expect(server.bytes, hasLength(3));
    expect(run.budget.counts['modelRequests'], 3);
    expect(run.budget.usageCounts['reportedRequests'], 3);
  });

  test('网关失败按短 Retry-After 重试，兼容降级独立计数', () async {
    for (final code in [500, 502, 503, 504, 529]) {
      run = start();
      error(400, text: 'stream_options unsupported');
      error(code, text: 'gateway');
      server.reply('已完成');
      expect((await send()).text, '已完成');
      expect(server.bytes.last, server.bytes[server.bytes.length - 2]);
      expect(run.budget.counts['compatibilityRetries'], 1);
      expect(run.budget.counts['modelRequests'], 3);
    }
  });

  test('401 到 404 与 429 即使写着繁忙也不重试', () async {
    for (final code in [401, 402, 403, 404, 429]) {
      error(code);
      await expectLater(
        send(),
        throwsA(
          isA<AiEndpointException>().having((e) => e.statusCode, '状态', code),
        ),
      );
    }
    expect(server.bytes, hasLength(5));
  });

  test('首字节前断开可重试，输出正文后断连不重试', () async {
    server.replies.add((res) async {
      final socket = await res.detachSocket(writeHeaders: false);
      socket.destroy();
    });
    server.reply('重新连接');
    expect((await send()).text, '重新连接');
    expect(server.bytes, hasLength(2));
    expect(server.bytes.last, server.bytes.first);
    run = start();
    visible.clear();
    server.replies.add((res) async {
      final socket = await res.detachSocket(writeHeaders: false);
      socket.add(
        utf8.encode(
          'HTTP/1.1 200 OK\r\nContent-Length: 500\r\n\r\n'
          'data: {"choices":[{"delta":{"content":"一半"}}]}\n\n',
        ),
      );
      await socket.flush();
      await socket.close();
    });
    await expectLater(send(), throwsA(isA<IOException>()));
    expect(visible, ['一半']);
    expect(server.bytes, hasLength(3));
  });

  test('正文后 SSE 报繁忙不重试', () async {
    server.replies.add(
      (res) => res.write(
        'data: {"choices":[{"delta":{"content":"开头"}}]}\n\n'
        'data: {"error":{"message":"overloaded"}}\n\n',
      ),
    );
    await expectLater(send(), throwsA(isA<AiEndpointException>()));
    expect(visible, ['开头']);
    expect(server.bytes, hasLength(1));
  });

  test('首字节前空流或纯文本繁忙可恢复，正常正文提及繁忙不重发', () async {
    server.replies.add((res) => res.headers.set('Retry-After', '0'));
    server.replies.add((res) {
      res.headers.set('Retry-After', '0');
      res.write('服务繁忙');
    });
    server.reply('这里的 busy 指交通繁忙。');
    expect((await send()).text, '这里的 busy 指交通繁忙。');
    expect(server.bytes, hasLength(3));
  });

  test('预算已有工具执行记录时首轮也不能重试', () async {
    run.budget.tool('calculate', 1);
    error(503);
    await expectLater(send(), throwsA(isA<AiEndpointException>()));
    expect(server.bytes, hasLength(1));
  });

  test('工具已执行，后续繁忙不重试也不重放工具', () async {
    server.tool('calculate', {
      'expr': {
        'op': 'add',
        'args': [5, 9],
      },
    });
    error(503);
    await expectLater(send(), throwsA(isA<AiEndpointException>()));
    expect(tools, hasLength(1));
    expect(server.bytes, hasLength(2));
  });

  test('退避中取消立即停止', () async {
    error(503, after: '5');
    final outcome = expectLater(
      send(),
      throwsA(
        isA<AiEndpointException>().having((e) => e.message, '停止', '用户取消'),
      ),
    );
    while (server.bytes.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    run.budget.cancel(reason: '用户取消');
    await outcome.timeout(const Duration(seconds: 1));
    expect(server.bytes, hasLength(1));
  });

  test('退避中到达任务截止点不再发送', () async {
    run = start(AgentBudget(deadline: const Duration(milliseconds: 500)));
    error(503, after: '3');
    await expectLater(
      send(),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          '截止',
          contains('任务超时'),
        ),
      ),
    );
    expect(server.bytes, hasLength(1));
  });

  test('重试前重新检查授权和会话身份', () async {
    for (final revoke in [true, false]) {
      allowed = current = true;
      server.replies.add((res) {
        res.statusCode = 502;
        res.headers.set('Retry-After', '0');
        if (revoke) {
          allowed = false;
        } else {
          current = false;
        }
      });
      await expectLater(
        send(),
        throwsA(
          isA<AiEndpointException>().having(
            (e) => e.message,
            '拦截',
            contains(revoke ? '记忆授权' : '已停止'),
          ),
        ),
      );
    }
    expect(server.bytes, hasLength(2));
    expect(run.budget.requestUsage, hasLength(2));
  });

  test('相同请求超过剩余预算时不得缩减后重发', () async {
    run = start(AgentBudget(policy: const TaskLimits(output: 6500)));
    error(503);
    await expectLater(
      send(),
      throwsA(
        isA<AiEndpointException>().having(
          (e) => e.message,
          '预算',
          contains('预算不足'),
        ),
      ),
    );
    expect(server.bytes, hasLength(1));
    expect(run.budget.counts['modelRequests'], 1);
  });

  test('非流式模型请求重试也重新授权并逐次计量', () async {
    var checks = 0;
    error(503);
    server.reply('提炼完毕');
    final answer = await askAiEndpoint(
      client,
      server.endpoint,
      '整理田野笔记',
      budget: run.budget,
      beforeSend: () => checks++,
    );
    expect(answer, '提炼完毕');
    expect(checks, 2);
    expect(server.bytes, hasLength(2));
    expect(server.bytes.first, server.bytes.last);
    expect(run.budget.counts['modelRequests'], 2);
    expect(run.budget.requestUsage, hasLength(2));
  });
}
