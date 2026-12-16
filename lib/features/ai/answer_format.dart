import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:highlight/highlight_core.dart' as hl;
import 'package:highlight/languages/python.dart';
import 'package:highlight/languages/cpp.dart';
import 'package:highlight/languages/java.dart';
import 'package:highlight/languages/dart.dart';
import 'package:highlight/languages/javascript.dart';
import 'package:highlight/languages/typescript.dart';
import 'package:highlight/languages/sql.dart';
import 'package:highlight/languages/json.dart';

/// 中文标点与下一个汉字之间没有空格时，通用 Markdown 分隔符规则
/// 会把「**这里结束。**接着说」显示为星号。仅补齐这类中文边界。
class CjkStrongSyntax extends md.InlineSyntax {
  CjkStrongSyntax()
    : super(
        r'(?<=[\u3400-\u9fffA-Za-z0-9])\*\*([，。！？：；、“”《》「」【】（）…—][^*\n]{0,767})\*\*(?!\*)|'
        r'\*\*((?!\s)[^*\n]{0,767}[，。！？：；、“”《》「」【】（）…—])\*\*(?=[\u3400-\u9fffA-Za-z0-9])',
        startCharacter: 0x2a,
      );

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final raw = match[1] ?? match[2]!;
    parser.addNode(md.Element('strong', parser.document.parseInline(raw)));
    return true;
  }
}

// 独立显示的多行等式中，「=」等行会被 Markdown 先解释为标题。
// 仅折叠数学块的换行，保留围栏、行内代码和 LaTeX 的双反斜线。
final _displayMath = RegExp(
  r'`[^`\n]*`|\\\[([\s\S]{1,768}?)\\\]|\$\$([\s\S]{1,768}?)\$\$',
);

String prepareAnswerMath(String input, {required bool streaming}) {
  if (!input.contains(r'\') && !input.contains(r'$$')) return input;
  final clean = input.replaceAllMapped(_displayMath, (m) {
    if (m[1] == null && m[2] == null) return m[0]!;
    return m[0]!.replaceAll(RegExp(r'[ \t]*\r?\n[ \t]*'), ' ');
  });
  if (!streaming) return clean;
  // 公式还没闭合时暂存这一小段，前文仍逐字显示。
  for (final pair in const [(r'\[',r'\]'),(r'\(',r'\)')]) {
    final i = clean.lastIndexOf(pair.$1);
    if (i >= 0 && clean.length - i <= 770 && i > clean.lastIndexOf(pair.$2) &&
        !clean.substring(i).contains('`') &&
        !clean.substring(i).contains('\n\n')) {
      return clean.substring(0,i);
    }
  }
  if (r'$$'.allMatches(clean).length.isOdd) {
    final i = clean.lastIndexOf(r'$$');
    if (clean.length - i <= 770 && !clean.substring(i).contains('`')) return clean.substring(0,i);
  }
  return clean;
}

class FormulaSyntax extends md.InlineSyntax {
  FormulaSyntax()
    : super(
        r'\\\[([\s\S]{1,768}?)\\\]|\$\$([\s\S]{1,768}?)\$\$|\\\(([^\n]{1,384}?)\\\)|\$(?!\s)([^$\n\x60]{1,384}?)\$(?!\d)',
      );
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final value = (match[1] ?? match[2] ?? match[3] ?? match[4]!).trim();
    if (match[4] != null && RegExp(r'^\d+(?:\.\d+)?\s').hasMatch(value)) {
      parser.addNode(md.Text(match[0]!));
      return true;
    }
    // 单字母直接合并到正文，避免 Markdown 将整段后文换至下一行。
    if ((match[3] != null || match[4] != null) &&
        RegExp(r'^[a-zA-Z]$').hasMatch(value)) {
      parser.addNode(md.Element.text('em', value));
      return true;
    }
    // 短数组下标和简单算式保持在同一段落，避免标点单独换行。
    if ((match[3] != null || match[4] != null) &&
        value.length <= 54 &&
        RegExp(r'^[a-zA-Z0-9 .,+*=()<>/%\[\]\-−≥≤]+$').hasMatch(value) &&
        !value.contains('*') && !value.contains('/')) {
      parser.addNode(md.Text(value));
      return true;
    }
    final element = md.Element.text('formula', value);
    if (match[1] != null || match[2] != null) {
      element.attributes['display'] = '1';
    }
    parser.addNode(element);
    return true;
  }
}

class FormulaBuilder extends MarkdownElementBuilder {
  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final source = element.textContent;
    final display = element.attributes.containsKey('display');
    if ('{'.allMatches(source).length > 48 ||
        RegExp(
          r'\\(?:def|gdef|newcommand|includegraphics|href|rule|kern|hspace|raisebox)',
        ).hasMatch(source)) {
      return Text(source);
    }
    final plainText = source.replaceAllMapped(RegExp(r'\\text\{([^{}]+)\}'), (m) => m[1]!);
    final prose = display && plainText != source &&
        !RegExp(r'[\\{}^_]').hasMatch(plainText) && RegExp(r'[\u3400-\u9fff]').hasMatch(plainText);
    final math = Math.tex(
      source,
      mathStyle: display ? MathStyle.display : MathStyle.text,
      settings: const TexParserSettings(maxExpand: 128),
      textStyle: TextStyle(
        fontSize: display ? 19 : 16,
        color: Theme.of(context).colorScheme.onSurface,
      ),
      onErrorFallback: (_) => Text(source),
    );
    final scroll = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: math,
    );
    // Markdown 合并相邻的文本 span，普通组件会让整段后文成为独立的换行单元。
    if (!display) {
      return Text.rich(
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: scroll),
      );
    }
    return Container(
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(12),
      ),
      child: prose
          ? Text(
              plainText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16, height: 1.5, fontWeight: FontWeight.w500,
              ),
            )
          : scroll,
    );
  }
}

/// 普通回复和交互图解的代码块共享中性灰底，语法高亮独立配色。
({Color surface, Color edge}) codeBlockColors(bool dark) => dark
    ? const (surface: Color(0xFF242424), edge: Color(0xFF373737))
    : const (surface: Color(0xFFF6F6F6), edge: Color(0xFFE7E7E7));

final _engine = hl.Highlight()
  ..registerLanguages({
    'python': python,
    'cpp': cpp,
    'java': java,
    'dart': dart,
    'javascript': javascript,
    'typescript': typescript,
    'sql': sql,
    'json': json,
  });

TextSpan codeSpan(String source, String language, bool dark) {
  final plain = TextSpan(text: source);
  if (source.length > 12000 ||
      source.split('\n').any((line) => line.length > 600)) {
    return plain;
  }
  final name =
      const {
        'py': 'python',
        'c++': 'cpp',
        'c': 'cpp',
        'js': 'javascript',
        'ts': 'typescript',
      }[language] ??
      language;
  try {
    final nodes = _engine.parse(source, language: name).nodes;
    if (nodes == null) return plain;
    TextSpan convert(hl.Node n) {
      final color = switch (n.className) {
        'keyword' ||
        'literal' ||
        'built_in' ||
        'type' => dark ? 0xffC6ACFF : 0xff7138AD,
        'title' || 'function' || 'name' => dark ? 0xff88C4FF : 0xff1256AF,
        'string' || 'attr' => dark ? 0xff77DDC1 : 0xff086A53,
        'number' => dark ? 0xffFFC490 : 0xffAA470A,
        'comment' || 'meta' => dark ? 0xffA5B2C8 : 0xff556780,
        _ => null,
      };
      return TextSpan(
        text: n.value,
        style: color == null ? null : TextStyle(color: Color(color)),
        children: n.children?.map(convert).toList(),
      );
    }

    final result = TextSpan(children: nodes.map(convert).toList());
    return result.toPlainText() == source ? result : plain;
  } catch (_) {
    return plain;
  }
}
