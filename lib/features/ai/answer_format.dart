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
    return Container(
      width: display ? double.infinity : null,
      alignment: display ? Alignment.center : null,
      padding: display
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 14)
          : null,
      decoration: display
          ? BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .055),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: math,
      ),
    );
  }
}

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
