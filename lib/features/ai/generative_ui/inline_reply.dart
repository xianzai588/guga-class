import 'dart:convert';

import 'inline_steps.dart';
import 'parser.dart';
import 'prompt.dart';
import 'repair.dart';

final _block = RegExp(
  r'^[ \t]{0,3}```([^\r\n`]*)\r?\n([\s\S]*?)(^[ \t]{0,3}```[ \t]*\r?$|(?![\s\S]))',
  multiLine: true,
);
final _partialHeader = RegExp(
  r'^[ \t]{0,3}(`{1,3}[^`\r\n]*)\r?$',
  multiLine: true,
);
final _newParagraph = RegExp(r'\r?\n[ \t]*\r?\n');
final _rawDocument = RegExp(
  r'^(?:guga[-_]ui\s*)?\{\s*"kind"\s*:\s*"(?:start|steps|bars|lookup|quiz)"',
  caseSensitive: false,
);

/// 一轮回答共用一个实例。只有输出到相应位置的图解才会出现，正文和图解
/// 位置来自同一条流。缓存已经验证的块，后续每个字都不必重新解析所有帧。
class InlineUiReply {
  InlineUiReply({
    required this.basic,
    required this.allowFigures,
    required this.explaining,
  });

  final bool basic, allowFigures, explaining;
  final _validated = <String, String?>{};
  final compiledBlocks = <String>{};
  bool composing = false;
  bool hasFigure = false;

  String? _validate(String raw) {
    try {
      var doc = raw;
      var compiled = false;
      if (raw.startsWith('{') && raw.length <= 16000) {
        try {
          final block = jsonDecode(raw);
          if (block is Map<String, dynamic> &&
              inlineFigureKinds.contains(block['kind'])) {
            doc = expandInlineFigure(block, basic: basic);
            compiled = true;
          }
        } on FormatException {
          // 多行 JSONL 交给标准解析器。
        }
      }
      doc = deterministicUiPreRepair(doc);
      final parsed = parseGugaUiJsonl(doc);
      validateUiRuntime(parsed);
      if (basic && parsed.nodes.values.any((n) => !gugaUiBasicTypes.contains(n.type))) return null;
      if (explaining &&
          parsed.nodes.values.any(
            (n) =>
                n.type == 'button' ||
                n.type == 'timeline' ||
                n.type == 'week_grid',
          )) {
        return null;
      }
      if (compiled) compiledBlocks.add(doc.trim());
      return GugaUiPromptBuilder.wrap(doc);
    } catch (_) {
      // 完整回复仍可走一次受控修复。流式阶段不显示未通过校验的内容。
      return null;
    }
  }

  String present(String input, {required bool streaming}) {
    composing = false;
    hasFigure = false;
    final text = streaming ? input : input.trimRight();
    if (text.isEmpty) return '';
    final out = StringBuffer();
    final leading=<String>[];
    void figure(String raw, bool closed) {
      if (!allowFigures) return;
      if (streaming && !closed) {
        composing = true;
        return;
      }
      final content = raw.trim();
      final valid = _validated.putIfAbsent(content, () => _validate(content));
      if (valid == null) {
        if (streaming) return;
        // 紧凑帧中的非法数据不能变成动作，普通 JSONL 仍走原有修复流程。
        if (explaining ||
            RegExp(r'"kind"\s*:\s*"(?:steps|bars|lookup|quiz)"').hasMatch(content)) {
          out.write(uiFallback);
        } else {
          out.write(GugaUiPromptBuilder.wrap(content));
        }
        return;
      }
      if (explaining && out.toString().trim().isEmpty) {
        leading.add(valid);
      } else {
        out.write(valid);
        hasFigure = true;
      }
    }

    if (_rawDocument.hasMatch(text.trimLeft())) {
      figure(text.trimLeft(), false);
    } else {
      var cursor = 0;
      for (final m in _block.allMatches(text)) {
        out.write(text.substring(cursor, m.start));
        final lang = m[1]!.trim().toLowerCase().replaceAll('_', '-');
        if (lang == 'guga-ui') {
          figure(m[2]!, m[3]!.isNotEmpty);
        } else if (lang != 'guga-card' || !explaining) {
          out.write(m[0]);
        }
        cursor = m.end;
      }
      var tail = text.substring(cursor);
      // 截掉尚未拼完整的协议头，保留普通代码和反引号。
      if (streaming) {
        final header = _partialHeader.allMatches(tail).lastOrNull;
        if (header != null && header.end == tail.length) {
          final pending = header[1]!
              .toLowerCase()
              .replaceAll('_', '-')
              .replaceFirst(RegExp(r'^```[ \t]*'), '```');
          if ('```guga-ui'.startsWith(pending) ||
              '```guga-card'.startsWith(pending)) {
            tail = tail.substring(0, header.start);
          }
        }
      }
      out.write(tail);
    }
    final reply = out.toString().trim();
    if (leading.isEmpty) return reply;
    final first = leading.join('\n\n');
    // 若模型把图写到了最前面，先等它自己的引入段，不按字数硬切句子。
    // 纯图回答只有在整轮完成后才作为独立图交付。
    final boundary = _newParagraph.firstMatch(reply);
    if (boundary == null && streaming) {
      composing = reply.isEmpty;
      return reply;
    }
    hasFigure = true;
    if (boundary == null) return reply.isEmpty ? first : '$reply\n\n$first';
    return '${reply.substring(0, boundary.start)}\n\n$first\n\n${reply.substring(boundary.end).trimLeft()}';
  }
}
