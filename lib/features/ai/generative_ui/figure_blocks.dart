/// 只处理展示层，不能扩展业务操作、记忆写入和工具的解析范围。
final replyBlocks = RegExp(
  r'^[ \t]{0,3}```([^\r\n\x60]*)\r?\n([\s\S]*?)(^[ \t]{0,3}```[ \t]*\r?$|(?![\s\S]))',
  multiLine: true,
);

final _xmlStart = RegExp(
  r'^\s*(?:<\?xml[^>]*>\s*)?<svg(?=[\s>])',
  caseSensitive: false,
);
final _xmlEnd = RegExp(r'</svg\s*>', caseSensitive: false);
const _kind =
    r'\{\s*"kind"\s*:\s*"(?:steps|bars|lookup|quiz|tree|compose|followups|start)"';
final _document = RegExp('^$_kind');
final _bare = RegExp(
  r'^[ \t]{0,3}(?:(<svg(?=[\s>]|$))|(?:guga[-_]ui\s*)?'
  '$_kind)',
  multiLine: true,
  caseSensitive: false,
);
final _jsonLines = RegExp(r'\{\s*"kind"\s*:\s*"start"');
final _lastRecord = RegExp(
  r'^[ \t]*\{[ \t]*"kind"[ \t]*:[ \t]*"end"[ \t]*\}',
  multiLine: true,
);
final _gluedClose = RegExp(r'^[ \t]*```[ \t]*(?:\r?\n|$)');

// 只找边界，不把 JSON 字符串内的右括号当成对象结束。内容仍走正式解析和校验。
int? _endOfDocument(String text, int start) {
  if (text.startsWith(_jsonLines, start)) {
    return _lastRecord.allMatches(text, start).firstOrNull?.end;
  }
  var depth = 0, quoted = false;
  for (var i = start; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (quoted && c == 92) {
      i++;
    } else if (c == 34) {
      quoted = !quoted;
    } else if (!quoted && c == 123) {
      depth++;
    } else if (!quoted && c == 125 && --depth == 0) {
      return i + 1;
    }
  }
  return null;
}

/// 只恢复完整的图解边界。代码示例和网页中的 SVG 仍是代码。
/// 缺失 Markdown 结束标记时，不能把后续讲解一起送进图解解析器。
String normalizeFigureBlocks(
  String text, {
  required bool source,
  required bool teaching,
  required bool streaming,
}) {
  if (!text.toLowerCase().contains('svg') &&
      (!teaching || !text.contains('"kind"'))) {
    return text;
  }
  final out = StringBuffer();
  void diagram(String body, {required bool svg, required bool closed}) {
    out.write(
      !svg
          ? '```guga-ui\n'
          : source
          ? '```xml\n'
          : '```svg\n',
    );
    out.write(body.trim());
    if (closed) out.write('\n```');
  }

  void prose(String chunk) {
    var cursor = 0;
    for (final start in _bare.allMatches(chunk)) {
      if (start.start < cursor) continue;
      final svg = start[1] != null;
      if (!svg && !teaching) continue;
      out.write(chunk.substring(cursor, start.start));
      final begin = svg ? start.start : chunk.indexOf('{', start.start);
      final end = svg
          ? _xmlEnd.allMatches(chunk, start.end).firstOrNull?.end
          : _endOfDocument(chunk, begin);
      if (end == null) {
        diagram(chunk.substring(begin), svg: svg, closed: false);
        return;
      }
      diagram(chunk.substring(begin, end), svg: svg, closed: true);
      cursor = end;
      if (cursor < chunk.length &&
          !chunk.startsWith('\n', cursor) &&
          !chunk.startsWith('\r', cursor)) {
        out.write('\n');
      }
    }
    out.write(chunk.substring(cursor));
  }

  var cursor = 0;
  for (final m in replyBlocks.allMatches(text)) {
    prose(text.substring(cursor, m.start));
    cursor = m.end;
    final lang = m[1]!.trim().toLowerCase();
    final body = m[2]!;
    final closed = m[3]!.isNotEmpty;
    final svg =
        lang == 'svg' ||
        (teaching &&
            !source &&
            const {'', 'xml', 'text', 'plaintext'}.contains(lang) &&
            _xmlStart.hasMatch(body));
    final native =
        teaching &&
        const {'', 'json', 'jsonl', 'guga-ui', 'guga_ui'}.contains(lang) &&
        _document.hasMatch(body.trimLeft());
    if (!svg && !native) {
      out.write(m[0]);
      continue;
    }
    if (closed || source) {
      diagram(body, svg: svg, closed: closed);
      continue;
    }
    final end = svg
        ? _xmlEnd.firstMatch(body)?.end
        : _endOfDocument(body, body.indexOf('{'));
    if (end == null) {
      diagram(body, svg: svg, closed: false);
      continue;
    }
    final tail = body.substring(end);
    final glued = _gluedClose.firstMatch(tail);
    final complete =
        !streaming ||
        glued != null ||
        tail.trim().isNotEmpty && !tail.trim().startsWith('\x60');
    diagram(body.substring(0, end), svg: svg, closed: complete);
    if (complete) {
      final after = tail.substring(glued?.end ?? 0).trimLeft();
      if (after.isNotEmpty) {
        out.write('\n\n');
        prose(after);
      }
    }
  }
  prose(text.substring(cursor));
  return out.toString();
}

String summarizeSvgBlocks(String text, String Function(String xml) replace) {
  if (!text.toLowerCase().contains('svg')) return text;
  return text.replaceAllMapped(
    replyBlocks,
    (m) => m[1]!.trim().toLowerCase() == 'svg' ? replace(m[2]!) : m[0]!,
  );
}
