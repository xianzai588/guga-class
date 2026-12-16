import 'dart:io';

import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';

/// 默认使用手册内置的四个示例，指定外部目录时只打开两份回归回复。
Map<String, String> handbookSources() {
  const dir = String.fromEnvironment('HANDBOOK_DIR');
  const examples = dir == '' ? {'handbook': 4} : {'m01': 4, 'a04': 5};
  final sources = <String, String>{};
  for (final entry in examples.entries) {
    final raw = dir.isEmpty
        ? gugaHandbook
        : File('$dir/${entry.key}-answer.md').readAsStringSync();
    final fences = RegExp(r'```guga\s*\n([\s\S]*?)\n```').allMatches(raw);
    if (fences.length != entry.value) throw StateError('围栏数量不符');
    for (final (index, match) in fences.indexed) {
      sources['${entry.key}-${index + 1}'] = match[1]!;
    }
  }
  return sources;
}
