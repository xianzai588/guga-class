import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/actions.dart';
import 'package:guga_schedule/features/ai/generative_ui/expression.dart';
import 'package:guga_schedule/features/ai/generative_ui/parser.dart';
import 'package:guga_schedule/features/ai/generative_ui/examples.dart';
import 'package:guga_schedule/features/ai/generative_ui/prompt.dart';
import 'package:guga_schedule/features/ai/generative_ui/protocol.dart';
import 'package:guga_schedule/features/ai/generative_ui/registry.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';

void expectNear(Object actual, double expected, {double tol = 1e-8}) {
  expect(actual, isA<num>());
  expect(((actual as num).toDouble() - expected).abs(), lessThan(tol));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('相同节点数的文档也能刷新属性与表达式，保留滑块状态', () {
    final registry = GugaUiStateRegistry();
    addTearDown(registry.disposeAll);
    final c = registry.obtain(
      scopeKey: 'one',
      document: parseGugaUiJsonl(gugaUiExampleExamPriority),
    );
    c.set('totalBudget', 16.0);
    final updated = gugaUiExampleExamPriority
        .replaceAll('建议分配时长', '调整后时长')
        .replaceFirst('"mathHours":{"op":"mul"', '"mathHours":{"op":"add"');
    final next = registry.obtain(
      scopeKey: 'one',
      document: parseGugaUiJsonl(updated),
    );
    expect(identical(c, next), isTrue);
    expect(next.document.nodes['bars']!.props['title'], '调整后时长');
    expect(next.get('totalBudget'), 16.0);
    expectNear(next.get('mathHours'), 16 + 4 / 12);
  });

  testWidgets('滑块仅重建依赖节点', (tester) async {
    final c = GugaUiController(parseGugaUiJsonl(gugaUiExampleExamPriority));
    final counts = <String, int>{};
    final registry = GugaComponentRegistry([
      for (final type in ['card', 'slider', 'text', 'bar_chart', 'button'])
        GugaComponentSpec(
          type: type,
          isContainer: type == 'card',
          builder: (context, node, render) {
            counts[node.id] = (counts[node.id] ?? 0) + 1;
            return Column(
              children: [
                for (final id in node.children ?? <String>[])
                  render.renderChild(id),
              ],
            );
          },
        ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: GugaUiDocumentView(controller: c, registry: registry),
      ),
    );
    c.set('totalBudget', 15.0);
    await tester.pump();
    expect(counts['bars'], 2);
    expect(counts['b'], 2);
    for (final id in ['root', 'h', 's1', 's2', 's3']) {
      expect(counts[id], 1);
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  test('计划只接受结构化任务，取消和异常不得报告保存成功', () async {
    final c = GugaUiController(parseGugaUiJsonl(gugaUiExampleExamPriority));
    final action =
        c.document.nodes['save']!.props['action'] as Map<String, dynamic>;
    final seen = <StudyPlanDraft>[];
    final dispatcher = GugaActionDispatcher(
      callbacks: GugaActionCallbacks(
        onSavePlan: (draft) async {
          seen.add(draft);
          if (seen.length == 2) throw StateError('storage failed');
          return seen.length > 2;
        },
      ),
    );
    Future<bool> submit(Map<String, dynamic> a) async =>
        (await dispatcher.dispatch(context: null, controller: c, action: a)).ok;
    expect(
      await submit({
        'type': 'save_plan',
        'fields': ['totalBudget', 'mathHours'],
      }),
      isFalse,
    );
    expect(seen, isEmpty);
    expect(await submit(action), isFalse);
    expect(await submit(action), isFalse);
    expect(await submit(action), isTrue);
    expect(seen.first.tasks.map((t) => t.minutes), [400, 300, 500]);
    expect(seen.first.tasks.map((t) => t.subject), ['高等数学', '大学英语', '数据结构']);
  });

  group('阶段四：Guga UI Engine 1.0 协议、算例与安全边界', () {
    test('复习规划器严格验收算例（对齐 guga-ui-protocol.md 与 verify.cjs）', () {
      final doc = parseGugaUiJsonl(gugaUiExampleStudyPlanner);
      final c = GugaUiController(doc);

      // 初始 7 × 3.5 = 24.5h，休息 10% 后 22.05h（展示舍入 22.1），均衡 45/35/20%
      expectNear(c.get('total'), 24.5);
      expectNear(c.get('effective'), 22.05);
      expect(formatGugaNumber(c.get('effective') as double, digits: 1), '22.1');
      expectNear(c.get('majorHours'), 9.9225);
      expectNear(c.get('englishHours'), 7.7175);
      expectNear(c.get('otherHours'), 4.41);

      // 拖动每日时长到 4 h/天 -> 累计 28 h
      c.set('hours', 4.0);
      expectNear(c.get('total'), 28.0);

      // 切专业课优先且保留休息 -> 专业课 16.38 h
      c.set('strategy', 'major');
      expectNear(c.get('majorHours'), 16.38);

      // 取消休息 -> 有效 28 h
      c.set('rest', false);
      expectNear(c.get('effective'), 28.0);

      // 切英语优先 -> 英语 15.4 h，三项之和精确等于 28 h
      c.set('strategy', 'english');
      expectNear(c.get('englishHours'), 15.4);
      final sum =
          (c.get('majorHours') as double) +
          (c.get('englishHours') as double) +
          (c.get('otherHours') as double);
      expectNear(sum, 28.0);
    });

    test('同一套通用引擎运行绩点模拟器与其余 4 个首批交付场景', () {
      // 1. 绩点模拟器：初始 3.30，课程 A 绩点改 4.0 -> 3.60
      final gpaCtrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleGpa));
      expectNear(gpaCtrl.get('gpa'), 3.3);
      gpaCtrl.set('gradeA', 4.0);
      expectNear(gpaCtrl.get('gpa'), 3.6);

      // 2. 独立实例互不干扰
      final a = GugaUiController(parseGugaUiJsonl(gugaUiExampleStudyPlanner));
      final b = GugaUiController(parseGugaUiJsonl(gugaUiExampleStudyPlanner));
      a.set('days', 10.0);
      expectNear(b.get('days'), 7.0);

      // 3-6. 其余 4 个场景全部通过严格解析并支持实时联动计算
      for (final raw in [
        gugaUiExampleExamPriority,
        gugaUiExampleFreeTimeFilter,
        gugaUiExamplePlanComparison,
        gugaUiExampleTaskProgress,
      ]) {
        final doc = parseGugaUiJsonl(raw);
        expect(doc.isComplete, isTrue);
        final ctrl = GugaUiController(doc);
        expect(ctrl.snapshot, isNotEmpty);
      }
    });

    test('任意 SSE 随机分块、UTF-8 边界、渐进前缀与状态保留', () {
      final lines = gugaUiExampleStudyPlanner
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList();

      // 1. 每一个前缀 1..N-1 都可合法解析为 partial 文档，且流式合并保留用户已改状态
      GugaUiController? liveCtrl;
      for (var i = 1; i < lines.length; i++) {
        final partialDoc = parseGugaUiJsonl(
          lines.take(i).join('\n'),
          partial: true,
        );
        if (liveCtrl == null) {
          liveCtrl = GugaUiController(partialDoc);
          // 模拟用户在流尚未结束时提前修改了每日学习时长
          liveCtrl.set('hours', 5.0);
        } else {
          liveCtrl.mergeStreamingDocument(partialDoc);
          // 后续节点到达时用户已改状态不得被重置！
          expectNear(liveCtrl.get('hours'), 5.0);
        }
      }
      liveCtrl!.mergeStreamingDocument(
        parseGugaUiJsonl(gugaUiExampleStudyPlanner),
      );
      expect(liveCtrl.ended, isTrue);
      expectNear(liveCtrl.get('hours'), 5.0);
      expectNear(liveCtrl.get('total'), 35.0);

      // 2. 随机 1–7 字节分块（刻意切碎多字节中文 UTF-8）仍可完整还原
      final bytes = utf8.encode(gugaUiExampleStudyPlanner);
      final rng = Random(42);
      final streamParser = GugaUiStreamParser();
      var offset = 0;
      while (offset < bytes.length) {
        final step = 1 + rng.nextInt(7);
        final end = (offset + step).clamp(0, bytes.length);
        streamParser.addBytes(bytes.sublist(offset, end));
        offset = end;
      }
      streamParser.finishBytes();
      final doc = streamParser.build(partial: false);
      expect(doc.isComplete, isTrue);
      expect(doc.nodes.length, 15);
    });

    test('严格拒绝重复 JSON 键、非法状态、未知操作/引用、循环依赖、除零、树环与事务回滚', () {
      final base = gugaUiExampleStudyPlanner
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList();

      // 1. 重复 JSON 键必须拒绝
      expect(
        () => parseGugaUiJsonl(
          '{"kind":"start","kind":"start","version":1,"root":"r","state":{},"computed":{}}\n{"kind":"end"}',
        ),
        throwsA(isA<GugaUiProtocolException>()),
      );

      // 2. 非法状态值拒绝并保持原值
      final c = GugaUiController(parseGugaUiJsonl(gugaUiExampleStudyPlanner));
      for (final (k, v) in <(String, Object)>[
        ('days', 0.0),
        ('hours', 3.7),
        ('strategy', 'unknown'),
        ('rest', 1),
        ('effective', 5.0),
      ]) {
        expect(() => c.set(k, v), throwsA(isA<GugaUiProtocolException>()));
      }
      expectNear(c.get('total'), 24.5);

      // 3. 未知操作符、未知引用、保留标识符、表达式环、除零
      for (final expr in [
        {
          'op': 'eval',
          'args': [1],
        },
        {'ref': 'missing'},
        {'ref': 'constructor'},
        {'ref': 'total'},
        {
          'op': 'div',
          'args': [1, 0],
        },
      ]) {
        final start = Map<String, dynamic>.from(jsonDecode(base.first) as Map);
        final computed = Map<String, dynamic>.from(start['computed'] as Map);
        computed['total'] = expr;
        start['computed'] = computed;
        final bad = [jsonEncode(start), ...base.skip(1)].join('\n');
        expect(
          () => parseGugaUiJsonl(bad),
          throwsA(isA<GugaUiProtocolException>()),
        );
      }

      // 4. 重复节点 ID、树循环、缺失子节点、不完整文档、end 后尾随记录
      final dupNode = [
        ...base.take(base.length - 1),
        base[1],
        base.last,
      ].join('\n');
      expect(
        () => parseGugaUiJsonl(dupNode),
        throwsA(isA<GugaUiProtocolException>()),
      );

      final rootObj = Map<String, dynamic>.from(jsonDecode(base[1]) as Map);
      rootObj['children'] = [...(rootObj['children'] as List), 'root'];
      final cycleDoc = [
        base[0],
        jsonEncode(rootObj),
        ...base.skip(2),
      ].join('\n');
      expect(
        () => parseGugaUiJsonl(cycleDoc),
        throwsA(isA<GugaUiProtocolException>()),
      );

      expect(
        () => parseGugaUiJsonl(base.take(base.length - 1).join('\n')),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expect(
        () => parseGugaUiJsonl([...base, '{"kind":"end"}'].join('\n')),
        throwsA(isA<GugaUiProtocolException>()),
      );

      // 5. 派生值异常时原子事务回滚（days=1 导致 1/(days-1) 除零 -> 自动回滚回 days=7）
      final startObj = Map<String, dynamic>.from(jsonDecode(base.first) as Map);
      final comp = Map<String, dynamic>.from(startObj['computed'] as Map);
      comp['extra'] = {
        'op': 'div',
        'args': [
          1,
          {
            'op': 'sub',
            'args': [
              {'ref': 'days'},
              1,
            ],
          },
        ],
      };
      startObj['computed'] = comp;
      final rollbackCtrl = GugaUiController(
        parseGugaUiJsonl([jsonEncode(startObj), ...base.skip(1)].join('\n')),
      );
      expect(
        () => rollbackCtrl.set('days', 1.0),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expectNear(rollbackCtrl.get('days'), 7.0);
    });

    test('增量 UI 补丁编辑：保留状态、清理孤立节点、支持撤销并在非法补丁时保留原界面', () {
      final ctrl = GugaUiController(parseGugaUiJsonl(gugaUiExampleGpa));
      ctrl.set('gradeA', 4.0);
      expectNear(ctrl.get('gpa'), 3.6);

      // 合法补丁：新增一条 callout 节点并挂到 root
      final root = ctrl.document.nodes['root']!;
      ctrl.applyPatch(
        GugaUiPatchRecord(
          upsertNodes: [
            const GugaUiNodeRecord(
              id: 'tip',
              type: 'callout',
              props: {'title': '目标达成', 'value': '当前模拟绩点已达标', 'tone': 'success'},
            ),
            GugaUiNodeRecord(
              id: 'root',
              type: 'card',
              props: const {},
              children: [...root.children!, 'tip'],
            ),
          ],
        ),
      );
      expect(ctrl.document.nodes.containsKey('tip'), isTrue);
      expectNear(ctrl.get('gradeA'), 4.0);
      expect(ctrl.canUndoPatch, isTrue);

      // 非法补丁（引入环）必须失败且保持原界面完好
      expect(
        () => ctrl.applyPatch(
          const GugaUiPatchRecord(
            upsertNodes: [
              GugaUiNodeRecord(
                id: 'root',
                type: 'card',
                props: {},
                children: ['root'],
              ),
            ],
          ),
        ),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expect(ctrl.document.nodes.containsKey('tip'), isTrue);

      // 撤销补丁恢复原状
      expect(ctrl.undoLastPatch(), isTrue);
      expect(ctrl.document.nodes.containsKey('tip'), isFalse);
      expectNear(ctrl.get('gradeA'), 4.0);
    });

    test('动作白名单：拒绝未授权动作、拒绝非用户触发及未完成流副作用动作', () async {
      const dispatcher = GugaActionDispatcher();
      final partialCtrl = GugaUiController(
        parseGugaUiJsonl(
          gugaUiExampleStudyPlanner.split('\n').take(3).join('\n'),
          partial: true,
        ),
      );
      final blockedPartial = await dispatcher.dispatch(
        context: null,
        controller: partialCtrl,
        action: const {
          'type': 'copy',
          'fields': ['days'],
        },
        userTriggered: true,
      );
      expect(blockedPartial.ok, isFalse);

      final completeCtrl = GugaUiController(
        parseGugaUiJsonl(gugaUiExampleStudyPlanner),
      );
      final blockedAuto = await dispatcher.dispatch(
        context: null,
        controller: completeCtrl,
        action: const {
          'type': 'copy',
          'fields': ['days'],
        },
        userTriggered: false,
      );
      expect(blockedAuto.ok, isFalse);

      final blockedUnknown = await dispatcher.dispatch(
        context: null,
        controller: completeCtrl,
        action: const {'type': 'exec_shell'},
        userTriggered: true,
      );
      expect(blockedUnknown.ok, isFalse);
    });
  });

  group('阶段四：Flutter 原生渲染与交互联动 Widget 测试', () {
    testWidgets('复习规划器真实滑块、分段策略、复选框与复制按钮联动更新（浅/深色）', (tester) async {
      String? copiedJson;
      final registry = GugaUiStateRegistry();
      addTearDown(registry.disposeAll);

      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Answer(
                  '这是为您生成的交互式规划器：\n```guga-ui\n$gugaUiExampleStudyPlanner```',
                  uiBuilder: (body, idx, blockStreaming, fallback) =>
                      GugaUiRenderer(
                        raw: body,
                        scopeKey: 'test-${brightness.name}-$idx',
                        stateRegistry: registry,
                        actionCallbacks: GugaActionCallbacks(
                          onCopyOverride: (text) async => copiedJson = text,
                        ),
                        fallback: fallback,
                        streaming: blockStreaming,
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 初始数值验证
        expect(find.text('个性化复习规划器'), findsOneWidget);
        expect(find.textContaining('24.5'), findsOneWidget);
        expect(find.textContaining('22.1'), findsAtLeastNWidgets(1));

        if (brightness == Brightness.light) {
          // 切换到「专业课优先」
          await tester.tap(
            find.byKey(const ValueKey('guga-seg-strategy-major')),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('14.3 h'),
            findsOneWidget,
          ); // 22.05 * 0.65 = 14.3325 -> 14.3

          // 取消勾选「预留 10% 的休息时间」
          await tester.tap(find.byKey(const ValueKey('guga-checkbox-rest')));
          await tester.pumpAndSettle();
          expect(
            find.text('15.9 h'),
            findsOneWidget,
          ); // 24.5 * 0.65 = 15.925 -> 15.9

          // 点击复制按钮导出受控字段
          final copyBtn = find.byKey(const ValueKey('guga-button-copy'));
          await tester.ensureVisible(copyBtn);
          await tester.tap(copyBtn);
          await tester.pumpAndSettle();
          expect(copiedJson, isNotNull);
          final parsedCopy = jsonDecode(copiedJson!) as Map;
          expect(parsedCopy['strategy'], 'major');
          expect(parsedCopy['rest'], isFalse);
          expectNear(parsedCopy['effective'] as Object, 24.5);
        }
      }
    });

    testWidgets('流式渐进渲染与未知组件局部安全降级不崩溃', (tester) async {
      const streamingReply = '''正在为您生成规划器：
```guga-ui
{"kind":"start","version":1,"root":"root","state":{"days":{"type":"number","initial":7,"min":1,"max":30,"step":1}},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{},"children":["h","unknown1","pendingNode"]}
{"kind":"node","id":"h","type":"text","props":{"value":"流式测试卡片","style":"heading"}}
{"kind":"node","id":"unknown1","type":"magic_3d_widget","props":{}}''';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Answer(
                streamingReply,
                streaming: true,
                uiBuilder: (body, idx, blockStreaming, fallback) =>
                    GugaUiRenderer(
                      raw: body,
                      scopeKey: 'stream-test-$idx',
                      fallback: fallback,
                      streaming: blockStreaming,
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('流式测试卡片'), findsOneWidget);
      expect(find.textContaining('组件已降级'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('guga-placeholder-pendingNode')),
        findsOneWidget,
      );
    });
  });

  group('AI 3.0.2：统一 Schema、动态提示词、自动修复与柱状图固定量程', () {
    test('统一 Schema 与注册表、提示词规则保持同源一致', () {
      final registry = createDefaultGugaComponentRegistry();
      expect(gugaUiKnownTypes, gugaSchemas.keys.toSet());
      expect(gugaUiKnownTypes.length, 32);
      expect(gugaUiKnownTypes, contains('vector'));
      expect(gugaUiKnownTypes, contains('lookup'));
      for (final entry in gugaSchemas.entries) {
        final spec = registry.lookup(entry.key);
        expect(spec, isNotNull);
        expect(spec!.isContainer, entry.value.container);
        expect(spec.boundStateKind, entry.value.binding);
        expect(
          GugaUiPromptBuilder.rules,
          contains(entry.value.describe(entry.key)),
        );
      }
      expect(GugaUiPromptBuilder.rules, contains('绝非函数'));
      expect(GugaUiPromptBuilder.brief, contains('不可将它当作工具调用'));
    });

    test('GugaUiPromptBuilder 按场景动态注入，普通聊天不注入完整协议', () {
      final chatPrompt = GugaUiPromptBuilder.build('你好，今天终于放假了，陪我聊两句吧。');
      expect(chatPrompt, GugaUiPromptBuilder.brief);
      expect(chatPrompt, isNot(contains('"kind":"start"')));

      final gpaPrompt = GugaUiPromptBuilder.build('帮我做一个交互式绩点计算器');
      expect(gpaPrompt, contains(GugaUiPromptBuilder.rules));
      expect(gpaPrompt, isNot(contains('绩点模拟器')));
      expect(gpaPrompt, contains('slider{'));

      final reviewPrompt = GugaUiPromptBuilder.build('做一个可调滑块的复习规划器');
      expect(reviewPrompt, isNot(contains('个性化复习规划器')));
      expect(reviewPrompt, contains('slider{'));

      final unseenPrompt = GugaUiPromptBuilder.build('做复利交互可视化');
      expect(unseenPrompt, isNot(contains(gugaUiMinimal.trim())));
      expect(unseenPrompt, contains('参数探索'));
      final quadraticPrompt = GugaUiPromptBuilder.build('做二次函数交互可视化');
      expect(quadraticPrompt, isNot(contains(gugaUiExampleQuadratic.trim())));
      expect(quadraticPrompt,contains('function_plot{'));

      final compactPrompt = GugaUiPromptBuilder.build(
        '做一个交互式复习规划器',
        compact: true,
      );
      expect(compactPrompt, isNot(contains(gugaUiMinimal.trim())));
      expect(compactPrompt, contains(GugaUiPromptBuilder.basicRules));
      expect(compactPrompt, isNot(contains('个性化复习规划器')));
    });

    test('解析器提供结构化错误码与节点定位', () {
      const badRootProp = '''
{"kind":"start","version":1,"root":"root","state":{},"computed":{}}
{"kind":"node","id":"root","type":"card","props":{"title":"不该有标题"},"children":[]}
{"kind":"end"}
''';
      expect(
        () => parseGugaUiJsonl(badRootProp),
        throwsA(
          isA<GugaUiProtocolException>()
              .having((e) => e.code, 'code', 'unknown_prop')
              .having((e) => e.nodeId, 'nodeId', 'root')
              .having((e) => e.toJson()['node'], 'toJson.node', 'root'),
        ),
      );
    });

    test('normalizeUiAnswer 兼容无围栏严格 JSONL，支持单次安全修复与降级', () async {
      // 1. 合法但缺少围栏的原始 JSONL 自动包回围栏
      final wrapped = await normalizeUiAnswer(gugaUiMinimal);
      expect(wrapped, startsWith('```guga-ui\n'));
      expect(parseGugaUiJsonl(uiBody(wrapped)!).isComplete, isTrue);

      // 2. 非法属性触发单次修复并成功恢复
      const broken = '''下面是交互卡片：
```guga-ui
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"y":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"box","type":"card","props":{"title":"非法标题"},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"数量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"结果","value":{"ref":"y"}}}
{"kind":"end"}
```''';
      var calls = 0;
      final repaired = await normalizeUiAnswer(
        broken,
        repair: (prompt) async {
          calls++;
          expect(prompt, contains('unknown_prop'));
          return GugaUiPromptBuilder.wrap(gugaUiMinimal);
        },
      );
      expect(calls, 1);
      expect(repaired, contains('下面是交互卡片：'));
      expect(parseGugaUiJsonl(uiBody(repaired)!).isComplete, isTrue);

      // 3. 修复结果尝试注入非 copy 业务动作时拒绝并降级
      const unsafeActionDoc = '''
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{}}
{"kind":"node","id":"box","type":"card","props":{},"children":["btn"]}
{"kind":"node","id":"btn","type":"button","props":{"label":"发送","action":{"type":"send_prompt","template":"执行操作"}}}
{"kind":"end"}
''';
      final blockedAction = await normalizeUiAnswer(
        broken,
        repair: (_) async => GugaUiPromptBuilder.wrap(unsafeActionDoc),
      );
      expect(blockedAction, contains(uiFallback));
      expect(blockedAction, contains('下面是交互卡片：'));

      // 4. 请求已取消（active == false）或包含敏感协议字段时禁止发起修复
      var skippedCalls = 0;
      final cancelled = await normalizeUiAnswer(
        broken,
        active: () => false,
        repair: (_) async {
          skippedCalls++;
          return GugaUiPromptBuilder.wrap(gugaUiMinimal);
        },
      );
      expect(skippedCalls, 0);
      expect(cancelled, contains(uiFallback));

      const tainted = '''```guga-ui
{"kind":"start","version":1,"root":"box","state":{},"computed":{}}
{"kind":"node","id":"box","type":"card","props":{"memory_candidates":[]},"children":[]}
{"kind":"end"}
```''';
      final blockedTainted = await normalizeUiAnswer(
        tainted,
        repair: (_) async {
          skippedCalls++;
          return GugaUiPromptBuilder.wrap(gugaUiMinimal);
        },
      );
      expect(skippedCalls, 0);
      expect(blockedTainted, uiFallback);
    });

    testWidgets('bar_chart 固定量程柱长随滑块变化、相对量程保持比例并校验异常量程', (tester) async {
      const fixedDocJson = '''
{"kind":"start","version":1,"root":"root","state":{"hours":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"each":{"op":"mul","args":[{"ref":"hours"},30]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["s","bars"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"总复习时长","bind":"hours","unit":"小时"}}
{"kind":"node","id":"bars","type":"bar_chart","props":{"title":"学习投入分布","scale":"fixed","max":480,"unit":"分钟","digits":0,"series":[{"label":"数学","value":{"ref":"each"},"color":"blue"},{"label":"英语","value":{"ref":"each"},"color":"teal"}]}}
{"kind":"end"}
''';
      final doc = parseGugaUiJsonl(fixedDocJson);
      final ctrl = GugaUiController(doc);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GugaUiDocumentView(controller: ctrl)),
        ),
      );
      await tester.pumpAndSettle();

      List<double?> factors() => tester
          .widgetList<AnimatedFractionallySizedBox>(
            find.byType(AnimatedFractionallySizedBox),
          )
          .map((w) => w.widthFactor)
          .toList();

      // 2 小时 -> 各 60 分钟 -> 60 / 480 = 0.125
      expect(factors(), [0.125, 0.125]);
      expect(find.bySemanticsLabel(RegExp('数学 60 分钟，量程 480')), findsOneWidget);

      // 调整到 7 小时 -> 各 210 分钟 -> 210 / 480 = 0.4375
      ctrl.set('hours', 7.0);
      await tester.pumpAndSettle();
      expect(factors(), [210 / 480, 210 / 480]);

      // 相对量程保持两科等长（widthFactor == 1.0）
      final relativeDoc = parseGugaUiJsonl(
        fixedDocJson.replaceFirst(
          '"scale":"fixed","max":480,',
          '"scale":"relative",',
        ),
      );
      final relCtrl = GugaUiController(relativeDoc);
      addTearDown(relCtrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GugaUiDocumentView(controller: relCtrl)),
        ),
      );
      await tester.pumpAndSettle();
      expect(factors(), [1.0, 1.0]);

      // 非法量程组合与越界校验
      expect(
        () => parseGugaUiJsonl(fixedDocJson.replaceFirst('"max":480,', '')),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expect(
        () => parseGugaUiJsonl(
          fixedDocJson.replaceFirst('"scale":"fixed",', '"scale":"relative",'),
        ),
        throwsA(isA<GugaUiProtocolException>()),
      );
      expect(
        () => parseGugaUiJsonl(
          fixedDocJson.replaceFirst('"max":480', '"max":30'),
        ),
        throwsA(
          isA<GugaUiProtocolException>().having((e) => e.code, 'code', 'range'),
        ),
      );
      expect(
        () =>
            parseGugaUiJsonl(fixedDocJson.replaceFirst('"max":480', '"max":0')),
        throwsA(
          isA<GugaUiProtocolException>().having((e) => e.code, 'code', 'range'),
        ),
      );
    });
  });

  group('AI 3.0.3：语义与运行时防漂移验证、多围栏修复与能力分级', () {
    test('语义验证拦截修复结果退化为无关模板，且修复提示词不含最小示例锚定', () async {
      const brokenQuadratic = '''```guga-ui
{"kind":"start","version":1,"root":"root","state":{"a":{"type":"number","initial":1,"min":-5,"max":5,"step":1},"x":{"type":"number","initial":2,"min":0,"max":5,"step":1}},"computed":{"y":{"op":"add","args":[{"op":"mul","args":[{"ref":"a"},{"op":"mul","args":[{"ref":"x"},{"ref":"x"}]}]},1]}}}
{"kind":"node","id":"root","type":"card","props":{"title":"不合法标题"},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"自变量 x","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"二次函数值","value":{"ref":"y"}}}
{"kind":"end"}
```''';
      String? capturedPrompt;
      final drifted = await normalizeUiAnswer(
        brokenQuadratic,
        userIntent: '做二次函数 y=ax^2+1 交互可视化，滑块 x 范围 0 到 5',
        repair: (prompt) async {
          capturedPrompt = prompt;
          return GugaUiPromptBuilder.wrap(gugaUiMinimal);
        },
      );
      expect(capturedPrompt, isNotNull);
      expect(capturedPrompt, isNot(contains('"id":"box"')));
      expect(capturedPrompt, contains('二次函数'));
      expect(drifted, uiFallback);

      final validRepaired = await normalizeUiAnswer(
        brokenQuadratic,
        userIntent: '做二次函数 y=ax^2+1 交互可视化，滑块 x 范围 0 到 5',
        repair: (_) async =>
            brokenQuadratic.replaceFirst('{"title":"不合法标题"}', '{}'),
      );
      expect(validRepaired, isNot(contains(uiFallback)));
      expect(parseGugaUiJsonl(uiBody(validRepaired)!).isComplete, isTrue);
    });

    test('运行时验证拦截无联动死控件、边界除零与固定量程边界越界', () async {
      const deadSlider = '''```guga-ui
{"kind":"start","version":1,"root":"root","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1},"y":{"type":"number","initial":0,"min":0,"max":16,"step":1}},"computed":{"mul2x":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"自变量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"输出值","value":{"ref":"y"}}}
{"kind":"end"}
```''';
      expect(
        () => validateUiRuntime(parseGugaUiJsonl(uiBody(deadSlider)!)),
        throwsA(
          isA<GugaUiProtocolException>().having(
            (e) => e.code,
            'code',
            'runtime',
          ),
        ),
      );
      expect(await normalizeUiAnswer(deadSlider), uiFallback);

      const boundaryDivZero = '''```guga-ui
{"kind":"start","version":1,"root":"root","state":{"x":{"type":"number","initial":2,"min":0,"max":5,"step":1}},"computed":{"inv":{"op":"div","args":[10,{"ref":"x"}]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"除数","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"商","value":{"ref":"inv"}}}
{"kind":"end"}
```''';
      expect(
        () => validateUiRuntime(parseGugaUiJsonl(uiBody(boundaryDivZero)!)),
        throwsA(isA<GugaUiProtocolException>()),
      );

      const boundaryRangeOverflow = '''```guga-ui
{"kind":"start","version":1,"root":"root","state":{"hours":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"mins":{"op":"mul","args":[{"ref":"hours"},30]}}}
{"kind":"node","id":"root","type":"card","props":{},"children":["s","b"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"时长","bind":"hours"}}
{"kind":"node","id":"b","type":"bar_chart","props":{"scale":"fixed","max":100,"series":[{"label":"数学","value":{"ref":"mins"},"color":"blue"}]}}
{"kind":"end"}
```''';
      expect(
        () =>
            validateUiRuntime(parseGugaUiJsonl(uiBody(boundaryRangeOverflow)!)),
        throwsA(
          isA<GugaUiProtocolException>().having((e) => e.code, 'code', 'range'),
        ),
      );
    });

    test('确定性补全缺失 end 记录，多 UI 围栏逐块校验且整轮最多修复一次', () async {
      final missingEnd = gugaUiMinimal.trim().replaceFirst(
        '\n{"kind":"end"}',
        '',
      );
      var calls = 0;
      final recovered = await normalizeUiAnswer(
        '```guga-ui\n$missingEnd\n```',
        repair: (_) async {
          calls++;
          return '';
        },
      );
      expect(calls, 0);
      expect(parseGugaUiJsonl(uiBody(recovered)!).isComplete, isTrue);

      const twoBroken = '''第一块：
```guga-ui
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"y":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"box","type":"card","props":{"title":"错1"},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"数量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"结果","value":{"ref":"y"}}}
{"kind":"end"}
```
第二块：
```guga-ui
{"kind":"start","version":1,"root":"box","state":{"x":{"type":"number","initial":2,"min":1,"max":8,"step":1}},"computed":{"y":{"op":"mul","args":[{"ref":"x"},2]}}}
{"kind":"node","id":"box","type":"card","props":{"title":"错2"},"children":["s","m"]}
{"kind":"node","id":"s","type":"slider","props":{"label":"数量","bind":"x"}}
{"kind":"node","id":"m","type":"metric","props":{"label":"结果","value":{"ref":"y"}}}
{"kind":"end"}
```''';
      final multiOut = await normalizeUiAnswer(
        twoBroken,
        repair: (_) async {
          calls++;
          return GugaUiPromptBuilder.wrap(gugaUiMinimal);
        },
      );
      expect(calls, 1);
      expect(multiOut, contains('第一块：'));
      expect(multiOut, contains('```guga-ui'));
      expect(multiOut, contains('第二块：\n$uiFallback'));
    });

    test('GugaUiMode 自动/基础/完整分级与防示例锚定', () {
      for (final mode in GugaUiMode.values) {
        expect(
          GugaUiPromptBuilder.build('今天天气不错，聊两句', mode: mode),
          GugaUiPromptBuilder.brief,
        );
      }
      final basicComplex = GugaUiPromptBuilder.build(
        '做01背包算法交互演示',
        mode: GugaUiMode.basic,
      );
      expect(basicComplex, contains('基础交互模式'));
      expect(basicComplex, contains('优先用清晰文字'));
      expect(basicComplex, isNot(contains('donut_chart{')));

      final fullGpa = GugaUiPromptBuilder.build(
        '做交互式绩点计算器',
        mode: GugaUiMode.full,
      );
      expect(fullGpa, isNot(contains('gradeA')));
      expect(fullGpa, contains('donut_chart{'));
    });
  });
}
