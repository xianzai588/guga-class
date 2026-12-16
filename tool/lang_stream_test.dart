// flutter test tool/lang_stream_test.dart --dart-define=HANDBOOK_DIR=... -r expanded
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/preview_examples.dart';
import 'handbook_sources.dart';
import 'lang_capture.dart';

List<Object?> signature(GugaResult r) => [
  r.state,
  for (final n in r.allNodes)
    [
      n.path,
      n.type,
      n.props,
      n.text,
      n.children.length,
      n.boundState,
      n.events.keys.toList(),
      n.eventTargets,
      n.dependencies,
    ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sources = {
    for (final (i, sample) in gugaPreviewExamples.indexed)
      'preview-${i + 1}': sample.source,
    ...handbookSources(),
  };
  final out = Directory('build/lang-stream')..createSync(recursive: true);
  final stats = StringBuffer(
    'sample,chars,nodes,step,chunks,attempts,peak_us,decreases\n',
  );
  setUpAll(loadFonts);
  tearDownAll(
    () => File('${out.path}/prefix.csv').writeAsStringSync(stats.toString()),
  );
  for (final entry in sources.entries) {
    final src = entry.value;
    final name = entry.key;
    testWidgets('$name 逐段生成', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 2000);
      addTearDown(t.view.reset);
      final target = GugaParser().parse(src).evaluate();
      for (final step in [1, 7, 31]) {
        final log = GugaLangDiagnostics();
        final feed = ValueNotifier<int>(0);
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: previewTheme(Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: key,
                  child: Material(
                    color: const Color(0xfff3f4f6),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ValueListenableBuilder<int>(
                        valueListenable: feed,
                        builder: (_, end, _) => GugaLangView(
                          src.substring(0, end),
                          key: ValueKey('$name-$step'),
                          diagnostics: log,
                          incomplete: end < src.length,
                          streaming: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        var count = 0, decreases = 0, ticks = 0;
        GugaResult? last;
        for (var end = 0; end < src.length;) {
          end = math.min(src.length, end + step);
          feed.value = end;
          // 高频输入和稀疏输入分别覆盖合并调度及每个边界都可用的场景。
          await t.pump(
            Duration(
              milliseconds: step == 1
                  ? 4
                  : step == 7
                  ? 32
                  : 120,
            ),
          );
          ticks++;
          expect(t.takeException(), isNull, reason: '$name $step @$end');
          if (identical(log.current, last) && end < src.length) continue;
          last = log.current;
          expect(find.text('图解暂时无法显示'), findsNothing);
          expect(find.text('组件数据不完整'), findsNothing);
          final n = last?.allNodes.length ?? 0;
          if (n < count) {
            decreases++;
            stdout.writeln('节点减少 $name $step : $end $count -> $n');
          }
          count = n;
        }
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(log.warnings, isEmpty);
        expect(find.text('图解暂时无法显示'), findsNothing);
        expect(signature(log.current!), equals(signature(target)));
        expect(log.evaluations, 1);
        expect(log.prefixEvaluations, greaterThan(0));
        expect(
          log.throttle.inMilliseconds,
          log.maxPrefixTime.inMicroseconds > 16000 ? 250 : 100,
        );
        stats.writeln(
          '$name,${src.length},$count,$step,$ticks,${log.prefixEvaluations},${log.maxPrefixTime.inMicroseconds},$decreases',
        );
        expect(decreases, 0, reason: '$name, 步长 $step');
        await t.pumpWidget(const SizedBox.shrink());
        feed.dispose();
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('最长样例近完整前缀解析与求值耗时', () {
    final longest = sources.entries.reduce(
      (a, b) => a.value.length > b.value.length ? a : b,
    );
    final prefix = longest.value.substring(0, longest.value.lastIndexOf('</'));
    final session = GugaPrefixSession();
    final times = <int>[];
    for (var i = 0; i < 110; i++) {
      final watch = Stopwatch()..start();
      final result = session.preview(prefix);
      watch.stop();
      expect(result!.nodes, isNotEmpty);
      if (i >= 10) times.add(watch.elapsedMicroseconds);
    }
    times.sort();
    final summary =
        '${longest.key} ${prefix.length} chars, n=100, median ${times[49]} us, p95 ${times[94]} us, max ${times.last} us';
    stdout.writeln(summary);
    File('${out.path}/timing.txt').writeAsStringSync(summary);
  });

  for (final entry in {
    'stack': 'preview-10',
    if (sources.containsKey('m01-4'))
      'quadratic': 'm01-4'
    else
      'position': 'handbook-2',
    'fcc-bcc': 'preview-13',
  }.entries) {
    testWidgets('截图 ${entry.key}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 2000);
      addTearDown(t.view.reset);
      final src = sources[entry.value]!;
      final log = GugaLangDiagnostics();
      final key = GlobalKey();
      for (final pct in [25, 50, 75, 100]) {
        final end = src.length * pct ~/ 100;
        await t.pumpWidget(
          MaterialApp(
            theme: previewTheme(Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: key,
                  child: Material(
                    color: const Color(0xfff3f4f6),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: GugaLangView(
                        src.substring(0, end),
                        incomplete: pct != 100,
                        streaming: true,
                        diagnostics: log,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('图解暂时无法显示'), findsNothing);
        final file = File('${out.path}/${entry.key}-$pct.png');
        await savePreview(t, key, file);
        expect(file.lengthSync(), greaterThan(1000));
      }
    });
  }
}
