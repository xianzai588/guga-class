// 仅在回环接口上测量，显式运行本文件。对照 M0 的唯一签名差异见 M4 证据。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import '../fixtures/m4_archive.dart';

class _Loopback extends HttpOverrides {}

void main() {
  testWidgets('M4 公开样本 请求、首字、交付检查与旧库读取', (t) async {
    const question = '用滑块演示长方形面积怎样随宽度变化。';
    const response =
        '长固定为 4，面积等于长乘宽。\n```guga\n'
        '{@state w=2}<slider label="宽" bind:value={w} min={1} max={5} step={1}/>'
        '<text>面积 {4*w}</text>\n```';
    final view = t.view;
    final media = MediaQueryData.fromView(view);
    final probe = GugaRenderProbe(
      view: view,
      width: 320,
      media: media,
      theme: ThemeData.light(),
    );
    final ok = await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('m4-benchmark-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final samples = <String, List<int>>{};
      final archives = Directory('${dir.path}/ai_sessions');
      final term = LocalTerm.create('空白学期');
      final requests = <Data>[];
      server.listen((req) async {
        requests.add(jsonDecode(await utf8.decoder.bind(req).join()));
        final event = jsonEncode({
          'choices': [
            {
              'delta': {'content': response},
            },
          ],
        });
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        req.response.write('data: $event\n\ndata: [DONE]\n\n');
        await req.response.close();
      });
      try {
        await writeArchive(
          File('${archives.path}/$archiveId.json'),
          earlyChat(),
          chat: true,
        );
        for (var i = -3; i < 15; i++) {
          final load = Stopwatch()..start();
          final chats = await ChatStorage(
            root: archives,
            keyProvider: () async => archiveKey,
          ).list('term-01');
          load.stop();
          expect(chats.single.messages, hasLength(52));
          final client = HttpOverrides.runWithHttpOverrides(
            HttpClient.new,
            _Loopback(),
          );
          final run = AgentRun('local');
          final clock = Stopwatch();
          int? first;
          final reply =
              AgentReply(
                  run: run,
                  active: () => run.budget.active,
                  publish: (state) {
                    if (state.body.isNotEmpty) {
                      first ??= clock.elapsedMicroseconds;
                    }
                  },
                )
                ..configure(question: question)
                ..renderCheck = probe.check;
          try {
            clock.start();
            reply.start();
            final answer = await runAgent(
              client,
              (
                url: 'http://127.0.0.1:${server.port}/v1',
                model: 'mock',
                key: 'public-only',
                effort: 'low',
              ),
              term,
              [
                {'role': 'user', 'content': question},
              ],
              userText: question,
              update: reply.update,
              onTool: (_) {},
              budget: 32000,
              run: run,
            );
            final local = Stopwatch()..start();
            final delivered = await reply.finalize(
              answer,
              question: question,
              budget: 32000,
              repair: (_) => throw StateError('不应送修'),
            );
            local.stop();
            clock.stop();
            expect(delivered, response);
            expect(run.metrics['modelRequests'], 1);
            expect(requests, hasLength(1));
            final request = requests.removeLast();
            final system = request['messages'].first['content'] as String;
            final prefix = '$gugaHandbook\n$gugaAnswerStrategy\n';
            expect(system.startsWith(prefix), isTrue);
            if (i == 0) {
              final layers = {
                'L1': gugaHandbook,
                'L2': gugaAnswerStrategy,
                'L3': system.substring(prefix.length),
                'system': system,
              };
              for (final e in layers.entries) {
                stdout.writeln(
                  '${e.key} chars=${e.value.length} bytes=${utf8.encode(e.value).length} estimate=${estimateTokens(e.value)}',
                );
              }
              final payload = jsonEncode({
                'messages': request['messages'],
                if (request.containsKey('tools')) 'tools': request['tools'],
              });
              stdout.writeln(
                'input estimate=${estimateTokens(payload)} reserved=${run.budget.snapshot["input"]} requests=${run.metrics["modelRequests"]}',
              );
            }
            if (i >= 0) {
              for (final e in {
                'first': first!,
                'check': local.elapsedMicroseconds,
                'total': clock.elapsedMicroseconds,
                'load': load.elapsedMicroseconds,
              }.entries) {
                (samples[e.key] ??= []).add(e.value);
              }
            }
          } finally {
            reply.close();
            run.finish();
            client.close(force: true);
          }
        }
        for (final e in samples.entries) {
          final sorted = [...e.value]..sort();
          stdout.writeln('${e.key} medianUs=${sorted[7]} samplesUs=${e.value}');
        }
        return true;
      } finally {
        await server.close(force: true);
        await dir.delete(recursive: true);
      }
    });
    expect(ok, isTrue);
  });
}
