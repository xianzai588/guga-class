import 'guga_lang.dart';
import 'reply_blocks.dart';

/// 不含可执行源码的最终占位。复制、存档和重开都能保留原因。
String failedFigure({String? alternative}) =>
    '```guga-failure\n图解暂时无法显示\n${alternative ?? "请参考正文的文字说明，或请助手改用文字分步说明。"}\n```';

/// 只在普通正文中检查结构化引用和少量明确指向本轮图解的引导。
/// 用原始序号定位，不能因为前图失败而把后一张移到它的位置。
class FigureReferences {
  FigureReferences(this.figures);
  final Map<int, GugaInspection> figures;
  int missing = 0;
  final missingActions = <int?>{};

  static final _target = RegExp(
    r'(?<figure>(?:图(?:解)?\s*|Figure\s+)(?<index>[1-9]\d*))'
    r'|(?:(?:调整|修改|调节)\s*)?@state\s+(?<state>[\p{L}_$][\p{L}\p{N}_$]*)'
    r'|(?<action>拖动|调节|点击|选择)(?:[“「"](?<label>[^”」"\n]+)[”」"])?(?<control>滑块|滑杆|按钮|控件)'
    r'|(?<guide>下面的图(?:解)?|下图|the diagram below)'
    r'|(?<adjust>\b(?:adjust|drag) (?:the )?[\w -]+ below\b)',
    caseSensitive: false,
    unicode: true,
  );

  String check(String text) {
    if (text.isEmpty) return text;
    return text.replaceAllMapped(RegExp(r'`[^`\n]*`|[^`\n。！？.!?]+'), (segment) {
      final line = segment[0]!;
      if (line.startsWith('`')) return line;
      int? figure;
      return line.replaceAllMapped(_target, (m) {
        final r = m as RegExpMatch;
        final index = r.namedGroup('index');
        final state = r.namedGroup('state');
        final control = r.namedGroup('control');
        final label = r.namedGroup('label');
        if (index != null) figure = int.tryParse(index);
        final available = figure == null
            ? figures.values
            : [if (figures[figure] case final f?) f];
        final found = switch ((index, state, control)) {
          (final String i, _, _) => figures.containsKey(int.tryParse(i)),
          (_, final String s, _) => available.any((f) => f.states.contains(s)),
          (_, _, final String c) => available.any(
            (f) => f.controls.any(
              (kind) =>
                  (label == null || f.labels.contains('$kind:$label')) &&
                  switch (c) {
                    '按钮' => kind == 'button',
                    '滑杆' || '滑块' => kind == 'slider',
                    _ => true,
                  },
            ),
          ),
          _ =>
            r.namedGroup('adjust') != null
                ? available.any((f) => f.controls.isNotEmpty)
                : available.isNotEmpty,
        };
        if (found) return m[0]!;
        missing++;
        if (control != null || r.namedGroup('adjust') != null) {
          missingActions.add(figure);
        }
        if (r.namedGroup('adjust') != null) {
          return 'Use the written explanation';
        }
        return index != null || r.namedGroup('guide') != null
            ? '（所指图解不可用）'
            : '（此操作不可用）';
      });
    });
  }
}

/// 中断时不恢复工具或执行新请求。正文、已完成的围栏和未闭合的图解分开处理。
({String text, bool figure}) interruptedReply(String body) {
  final blocks = replyBlocks(body, streaming: true).toList();
  final last = blocks.lastOrNull;
  if (last == null ||
      !last.incomplete ||
      !(last.language == 'guga' ||
          (last.source.isEmpty && 'guga'.startsWith(last.language)))) {
    return (text: body, figure: false);
  }
  final out = StringBuffer();
  final refs = FigureReferences({
    for (final (i, b)
        in blocks.where((b) => !b.incomplete && b.language == 'guga').indexed)
      i + 1: inspectGuga(b.source, limit: 0),
  });
  var start = 0;
  for (final block in blocks) {
    out.write(refs.check(body.substring(start, block.start)));
    out.write(
      block.incomplete
          ? failedFigure()
          : body.substring(block.start, block.end),
    );
    start = block.end;
  }
  return (text: out.toString(), figure: true);
}
