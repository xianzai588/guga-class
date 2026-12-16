import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

const _overflow = '<box height={2}><box height={40}/></box>';
const _steps =
    '''
{@state x=0}
<card><stepper bind:value={x} min={0} max={3}/><text>当前值{x}</text></card>
<box>{#if x===2}$_overflow{:else}<text>结果{x}</text>{/if}</box>
''';

Future<void> _show(WidgetTester tester, GugaLangView view) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: view)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  for (final unfenced in [false, true]) {
    testWidgets('${unfenced ? '无围栏' : '围栏'}图解交互后布局失败不记录坏读数，可恢复到上一步继续操作', (
      tester,
    ) async {
      // 表达式抽样通过，只在实际布局到第二步时溢出。
      expect(inspectGuga(_steps).failed, isFalse);
      final log = GugaLangDiagnostics();
      final saved = <num?>[];
      final repairs = <String>[];
      await _show(
        tester,
        GugaLangView(
          _steps,
          unfenced: unfenced,
          diagnostics: log,
          onControlsChanged: (values) => saved.add(values['x']),
          onRenderError: (_, message) => repairs.add(message),
        ),
      );
      final next = find.byKey(const ValueKey('guga-step-next-x'));
      await _tap(tester, next);
      expect(find.text('结果1'), findsOneWidget);
      final valid = log.current;
      await _tap(tester, next);
      expect(log.renderErrors.single, contains('RenderFlex overflowed'));
      expect(saved, [1]);
      expect(repairs, isEmpty);
      if (unfenced) expect(find.text('当前值2'), findsOneWidget);
      await _tap(tester, find.text('恢复上一步'));
      expect(log.current, same(valid));
      expect(log.evaluations, 3);
      expect(find.text('结果1'), findsOneWidget);
      expect(find.text('图解暂时无法显示'), findsNothing);
      await _tap(tester, find.byKey(const ValueKey('guga-step-prev-x')));
      expect(find.text('结果0'), findsOneWidget);
      expect(saved, [1, 0]);
    });
  }

  testWidgets('无围栏图解可用相邻控件离开错误分支，后续步骤继续保存', (tester) async {
    final saved = <num?>[];
    await _show(
      tester,
      GugaLangView(
        _steps,
        unfenced: true,
        initialControls: const {'x': 1},
        onControlsChanged: (values) => saved.add(values['x']),
      ),
    );
    final next = find.byKey(const ValueKey('guga-step-next-x'));
    await _tap(tester, next);
    expect(saved, isEmpty);
    expect(find.text('恢复上一步'), findsOneWidget);
    await _tap(tester, next);
    expect(saved, [3]);
    expect(find.text('结果3'), findsOneWidget);
    expect(find.text('图解暂时无法显示'), findsNothing);
  });

  testWidgets('失败读数不会写回，滑块一帧只求值和保存一次', (tester) async {
    final saved = <num?>[];
    final log = GugaLangDiagnostics();
    await _show(
      tester,
      GugaLangView(
        _steps.replaceFirst('<stepper ', '<slider '),
        diagnostics: log,
        onControlsChanged: (values) => saved.add(values['x']),
      ),
    );
    final changed = tester.widget<Slider>(find.byType(Slider)).onChanged!;
    changed(2);
    changed(3);
    expect(saved, isEmpty);
    await tester.pump();
    expect(log.evaluations, 2);
    expect(saved, [3]);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
    await tester.pumpAndSettle();
    expect(saved, [3]);
    await _tap(tester, find.text('恢复上一步'));
    expect(find.text('结果3'), findsOneWidget);
    expect(log.evaluations, 3);
  });

  testWidgets('事件求值异常保留错误详情，恢复后可以继续点击', (tester) async {
    const source = '''
{@state x=0}
<button onClick={()=>x=x+1}>增加</button>
<button onClick={()=>x=null.y}>触发异常</button>
<text>计数{x}</text>''';
    await _show(tester, const GugaLangView(source));
    await _tap(tester, find.text('增加'));
    await _tap(tester, find.text('触发异常'));
    await _tap(tester, find.text('图解暂时无法显示'));
    expect(find.text('复制源码'), findsOneWidget);
    await _tap(tester, find.text('恢复上一步'));
    expect(find.text('计数1'), findsOneWidget);
    await _tap(tester, find.text('增加'));
    expect(find.text('计数2'), findsOneWidget);
  });

  testWidgets('初始布局异常仍走首帧诊断，替换图解不会恢复旧会话状态', (tester) async {
    final reports = <String>[];
    await _show(tester, const GugaLangView(_steps));
    final next = find.byKey(const ValueKey('guga-step-next-x'));
    await _tap(tester, next);
    await _tap(tester, next);
    await _show(
      tester,
      GugaLangView(
        _overflow,
        onRenderError: (source, _) => reports.add(source),
      ),
    );
    expect(reports, [_overflow]);
    expect(find.text('恢复上一步'), findsNothing);
    expect(find.text('图解暂时无法显示'), findsOneWidget);
  });
}
