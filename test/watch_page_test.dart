import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/platform/projection.dart';
import 'package:guga_schedule/watch_page.dart';

void main() {
  late Map<String, Object?> state;
  late List<MethodCall> calls;
  Object? syncError;
  late List<PlatformException?> pairAnswers;

  setUp(() {
    calls = [];
    syncError = null;
    pairAnswers = [null];
    state = {
      'supported': true,
      'name': null,
      'remind': true,
      'synced': 0,
      'error': null,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(schedulePlatform, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'watchState':
              return state;
            case 'watchPermission':
              return true;
            case 'watchFind':
              return 'OPPO Watch';
            case 'watchPair':
              final answer = pairAnswers.removeAt(0);
              if (answer != null) throw answer;
              state['name'] = 'OPPO Watch';
            case 'watchForget':
              state['name'] = null;
            case 'watchRemind':
              state['remind'] = call.arguments;
            case 'watchSync':
              if (syncError != null) {
                state['error'] = syncError;
                throw PlatformException(code: 'watch', message: '$syncError');
              }
              state['synced'] = DateTime.now().millisecondsSinceEpoch;
          }
          return null;
        });
  });

  Future<void> open(WidgetTester t, {ThemeData? theme}) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: theme, home: const WatchPage()));
    await t.pumpAndSettle();
  }

  final code = find.byKey(const ValueKey('guga-watch-code'));

  testWidgets('输对数字后立即同步，可关提醒，可停止同步', (t) async {
    // 第一次输错，手表换了数字，接着输。
    pairAnswers = [
      PlatformException(code: 'watch_code', message: '数字不对，请输入手表上新的数字'),
      null,
    ];
    await open(t);
    expect(find.text('立即同步'), findsNothing);
    await t.tap(find.byKey(const ValueKey('guga-watch-connect')));
    await t.pumpAndSettle();
    await t.enterText(code, '1234');
    await t.pumpAndSettle();
    expect(find.textContaining('数字不对'), findsOneWidget);
    await t.enterText(code, '0427');
    await t.pumpAndSettle();
    expect(
      calls.where((c) => c.method == 'watchPair').map((c) => c.arguments),
      ['1234', '0427'],
    );
    expect(calls.map((c) => c.method), contains('watchSync'));
    expect(calls.map((c) => c.method), isNot(contains('watchCancel')));
    expect(find.textContaining('上次同步 今天'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('guga-watch-ring')));
    await t.pumpAndSettle();
    expect(calls.map((c) => c.method), contains('watchRing'));
    // 送到不等于弹出来了，不替手表说已经震动。
    expect(find.text('已发到手表'), findsOneWidget);
    expect(find.textContaining('震动'), findsNothing);

    await t.tap(find.byKey(const ValueKey('guga-watch-remind')));
    await t.pumpAndSettle();
    expect(state['remind'], false);
    expect(find.text('测试手表提醒'), findsNothing);

    await t.tap(find.byKey(const ValueKey('guga-watch-forget')));
    await t.pumpAndSettle();
    expect(find.text('连接手表'), findsOneWidget);
    expect(find.text('停止同步'), findsNothing);
  });

  testWidgets('连不上时把原因留在页面上，窄屏深色不溢出', (t) async {
    syncError = '没有连上手表，请确认手表在附近，并打开过手表上的咕嘎';
    state['name'] = '一个名字特别特别长的手表 OPPO Watch 2 46mm';
    await open(t, theme: ThemeData.dark());
    await t.tap(find.byKey(const ValueKey('guga-watch-sync')));
    await t.pumpAndSettle();
    expect(find.textContaining('没有连上手表'), findsWidgets);
    expect(find.text('立即同步'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('取消或手表拒绝时断开，不会同步', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('guga-watch-connect')));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(calls.map((c) => c.method), contains('watchCancel'));

    calls.clear();
    pairAnswers = [PlatformException(code: 'watch', message: '和手表的连接断了')];
    await t.tap(find.byKey(const ValueKey('guga-watch-connect')));
    await t.pumpAndSettle();
    await t.enterText(code, '0427');
    await t.pumpAndSettle();
    expect(find.textContaining('连接断了'), findsOneWidget);
    expect(calls.map((c) => c.method), isNot(contains('watchSync')));
    expect(find.text('连接手表'), findsOneWidget);
  });

  testWidgets('系统太旧时说明原因，不能点', (t) async {
    state['supported'] = false;
    await open(t);
    expect(find.textContaining('Android 12'), findsOneWidget);
    await t.tap(
      find.byKey(const ValueKey('guga-watch-connect')),
      warnIfMissed: false,
    );
    await t.pumpAndSettle();
    expect(calls.map((c) => c.method), isNot(contains('watchFind')));
  });
}
