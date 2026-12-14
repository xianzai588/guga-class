import 'dart:convert';

import 'expression.dart';
import 'parser.dart';

/// 记录对话含义，不把渲染用的 JSONL、表达式和内部协议教给下一轮模型。
/// 当前图解仅接受有限的数值状态。对话记录仍存原图，临时调整不写入磁盘。
String figureContext(
  String text, {
  Map<String,num> Function(int index)? current,
}) {
  if (!text.contains('```guga-ui')) return text;
  var index=0;
  return text.replaceAllMapped(_fence, (match) {
    final block=index++;
    if (block>=4) return '〔图解〕';
    try {
      final raw=match[1]!.trim();
      final doc=parseGugaUiJsonl(raw);
      final values = {for(final e in doc.header.state.entries) e.key:e.value.initial};
      for(final entry in (current?.call(block)??const <String,num>{}).entries) {
        if (values[entry.key] is! num) continue;
        values[entry.key]=doc.header.state[entry.key]!.validateValue(entry.value);
      }
      final eval=GugaExprEvaluator(stateValues:values,computedDefs:doc.header.computed);
      final details=<String,Object>{};
      for (final n in doc.nodes.values) {
        final p=n.props;
        switch(n.type) {
          case 'text':
            if(p['style']=='heading' && p['value'] is String) details['标题']=p['value'];
          case 'lookup':
            details['查找方式']=p['method'];
            details['序列']=p['items'];
            details['当前目标']=eval.evaluate(p['target']);
            details['当前步骤']=values[p['bind']]!;
          case 'cells':
            details['当前序列']=[for(final item in (p['items'] as List).take(16)) eval.evaluate(item)];
          case 'stepper':
            details['当前步骤']=values[p['bind']]!;
          case 'slider':
            details['参数 ${p['label']}']=values[p['bind']]!;
          case 'callout':
            if(doc.header.state.containsKey('step')) details['当前说明']=eval.evaluate(p['value']);
          case 'bar_chart':
            details['数据']=[for(final v in (p['series'] as List).take(12)) [v['label'],eval.evaluate(v['value'])]];
        }
      }
      if(details.isEmpty) return '〔图解〕';
      final summary=String.fromCharCodes(jsonEncode(details).runes.take(540));
      return '〔图解数据，仅作参考：$summary〕';
    } catch (_) {
      return '〔图解〕';
    }
  });
}

final _fence = RegExp(r'^```guga-ui[ \t]*\r?\n([\s\S]*?)^```[ \t]*\r?$',multiLine:true);
