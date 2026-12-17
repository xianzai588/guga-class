import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('M4 S1 退役的旧提示、补图判据和旧接口加载入口不再定义或调用', () {
    final retired = RegExp(
      r'\b(memoryProtocolPrompt|supportedByUser|mentionsLookup|consistentWith|loadAiEndpoint|GugaUiMode|ReplyDepth)\b',
    );
    final hits = <String>[];
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true, followLinks: false).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final hit in retired.allMatches(file.readAsStringSync())) {
        hits.add('${file.path} ${hit[0]}');
      }
    }
    expect(hits, isEmpty);
  });
  test('M4 S5 应用不引用评测入口、变量或工具模块', () {
    final eval = RegExp(
      r'GUGA_EVAL_|(?:import|export|part)\s+[^;\n]*/tool/|eval_(?:csv|session|run|worker_test)\.dart',
    );
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true, followLinks: false).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      expect(
        eval.firstMatch(file.readAsStringSync())?.group(0),
        isNull,
        reason: file.path,
      );
    }
  });
  test('M4 S6 索引、文档相对链接和十维记录栏完整，独立验收栏目预留', () {
    final record = File(
      'docs/archive/ai-4.1-acceptance-record.md',
    ).readAsStringSync();
    final plan = File(
      'docs/archive/ai-4.1-plan.md',
    ).readAsStringSync().split('## 4. 正式验收标准').last.split('### 强制发布阻断条件').first;
    final dimensions = RegExp(
      r'^\| ([^| ]+) \|',
      multiLine: true,
    ).allMatches(plan).skip(1).map((m) => m[1]!);
    expect(dimensions, hasLength(10));
    for (final dim in dimensions) {
      expect(
        record
            .split('\n')
            .where((s) => s.startsWith('| $dim |'))
            .single
            .split('|'),
        hasLength(7),
      );
    }
    expect(record, contains('P0'));
    final index = File('docs/README.md').readAsStringSync();
    for (final name in [
      'README',
      'ai-architecture',
      'ai-acceptance',
      'ai-user-guide',
      'ai-evaluation',
      'ai-next-plan',
      'ai-next-references',
      'archive/README',
      'archive/ai-4.1-acceptance-record',
    ]) {
      if (name != 'README') expect(index, contains('($name.md)'));
      final file = File('docs/$name.md');
      for (final m in RegExp(
        r'\]\(([^)#]+)',
      ).allMatches(file.readAsStringSync())) {
        final target = file.absolute.uri.resolve(m[1]!);
        if (target.scheme == 'file') {
          expect(
            FileSystemEntity.typeSync(target.toFilePath()),
            isNot(FileSystemEntityType.notFound),
            reason: '$name → $target',
          );
        }
      }
    }
  });
}
