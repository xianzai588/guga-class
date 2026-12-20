final _commandSlashes = RegExp(r'(?<!\\)\\+(?=[A-Za-z])');

String _normalize(String source) {
  var doubled = false;
  for (final run in _commandSlashes.allMatches(source)) {
    final count = run.end - run.start;
    if (count.isOdd) return source;
    // 多转义一层时，四条反斜杠是矩阵换行。换行后可能直接跟字母，
    // 也可能再跟两条反斜杠引出的命令。
    if (count % 4 == 2) doubled = true;
  }
  return doubled ? source.replaceAll(r'\\', r'\') : source;
}

final _unsafe = RegExp(
  r'\\(?:def|gdef|newcommand|includegraphics|href|rule|kern|hspace|raisebox)',
);
final _legacyUnsafe = RegExp(
  r'\\(?:renewcommand|url|input|include|write|read)',
);

/// 仅供图解检查与排版。先限制原文长度，再检查归一后的模板，最后才代入变量。
String? prepareGugaTex(String source, {bool v2 = true}) {
  if (source.length > (v2 ? 2000 : 400)) return null;
  final tex = _normalize(source);
  if (_unsafe.hasMatch(tex)) return null;
  if (v2 ? '{'.allMatches(tex).length > 48 : _legacyUnsafe.hasMatch(tex)) {
    return null;
  }
  return tex;
}
