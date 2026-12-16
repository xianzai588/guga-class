import 'dart:convert';

import 'expression.dart';
import 'figure_blocks.dart';
import 'parser.dart';
import 'protocol.dart';
import 'lookup.dart';
import 'lookup_anchor.dart';
import 'svg_diagram.dart';
import 'tree_layout.dart';

/// 记录对话含义，不把渲染用的 JSONL、表达式和内部协议教给下一轮模型。
/// 当前图解仅接受有限的数值状态。对话记录仍存原图，临时调整不写入磁盘。
String figureContext(
  String text, {
  Map<String, num> Function(int index)? current,
  num? Function(int index, GugaUiDocument doc, String id)? displayedMetric,
  List<String>? Function(int index, GugaUiDocument doc, String id)?
  vectorLabels,
  void Function(LookupAnchor)? onLookup,
}) {
  text = summarizeSvgBlocks(text, (xml) {
    final parsed = parseSafeSvg(xml);
    return parsed == null ? '〔示意图〕' : '〔示意图，仅作参考：${parsed.semanticSummary}〕';
  });
  if (!text.contains('```guga-ui')) return text;
  var index = 0;
  return text.replaceAllMapped(_fence, (match) {
    final block = index++;
    if (block >= 4) return '〔图解〕';
    try {
      final raw = match[1]!.trim();
      final doc = parseGugaUiJsonl(raw);
      final values = {
        for (final e in doc.header.state.entries) e.key: e.value.initial,
      };
      final snapshot = current?.call(block) ?? const <String, num>{};
      final numeric = values.keys.where((key) => values[key] is num).toSet();
      var live = numeric.isNotEmpty && numeric.every(snapshot.containsKey);
      for (final entry in snapshot.entries) {
        if (values[entry.key] is! num) continue;
        values[entry.key] = doc.header.state[entry.key]!.validateValue(
          entry.value,
        );
      }
      final eval = GugaExprEvaluator(
        stateValues: values,
        computedDefs: doc.header.computed,
      );
      final details = <String, Object>{};
      var vectors = 0;
      for (final n in doc.nodes.values) {
        final p = n.props;
        switch (n.type) {
          case 'text':
            if (p['style'] == 'heading' && p['value'] is String) {
              details['标题'] = p['value'];
            }
          case 'lookup':
            details['查找方式'] = p['method'];
            details['序列'] = p['items'];
            details['起始下标'] = lookupIndexFrom(p);
            final target = eval.evaluate(p['target']) as num;
            details['当前目标'] = target;
            onLookup?.call(
              LookupAnchor.checked({
                'items': p['items'],
                'method': p['method'],
                'target': target.toInt(),
                'indexFrom': lookupIndexFrom(p),
              }),
            );
            final path = lookupTrace(
              (p['items'] as List).cast<int>(),
              target.toInt(),
              binary: p['method'] == 'binary',
              indexFrom: lookupIndexFrom(p),
            );
            final activeStep = (values[p['bind']] as num).toInt().clamp(
              1,
              path.length,
            );
            details['当步比较'] = path[activeStep - 1].note;
            details['当前步骤'] = activeStep;
          case 'cells':
            final tree = TreeLayout.fromCells(p);
            if (p['range'] case final Map range) {
              final start = eval.evaluate(range['from']) as num;
              final end = eval.evaluate(range['to']) as num;
              final base = (p['indexFrom'] as num?) ?? 0;
              details['起始下标'] = base;
              details['当前区间'] = start > end
                  ? []
                  : [start.toInt() + base, end.toInt() + base];
            }
            if (tree != null) {
              details['父节点下标（根为-1）'] = tree.parents;
              if (p['captions'] is List) {
                details['节点标签'] = [
                  for (final label in p['captions']) eval.evaluate(label),
                ];
              }
            }
            details['当前序列'] = [
              for (final item in (p['items'] as List).take(16))
                eval.evaluate(item),
            ];
          case 'vector':
            if (++vectors > 3) break;
            final labels =
                vectorLabels?.call(block, doc, n.id) ??
                resolveGugaVector(p, eval.evaluateAll()).labels;
            details['示意图$vectors'] = p['description'];
            if (labels.isNotEmpty) {
              details['可见标注$vectors'] = labels.take(8).toList();
            }
          case 'stepper':
            details['当前步骤'] = values[p['bind']]!;
          case 'slider':
            details['参数 ${p['label']}'] = values[p['bind']]!;
            if (p['unit'] case final String unit) {
              details['参数单位 ${p['label']}'] = unit;
            }
          case 'callout':
            if (doc.header.state.containsKey('step')) {
              details['当前说明'] = eval.evaluate(p['value']);
            }
          case 'metric':
            final visible = displayedMetric?.call(block, doc, n.id);
            if (visible != null && numeric.isEmpty) live = true;
            details['读数 ${p['label']}'] = visible ?? eval.evaluate(p['value']);
            if (p['unit'] case final String unit) {
              details['读数单位 ${p['label']}'] = unit;
            }
          case 'matrix':
            details['当前矩阵'] = [
              for (final row in p['values'] as List)
                [for (final v in row as List) eval.evaluate(v)],
            ];
          case 'graph':
            details['节点'] = [
              for (final v in p['nodes'] as List) [v['id'], v['label']],
            ];
            details['连线'] = [
              for (final e in p['edges'] as List? ?? const [])
                [e['from'], e['to'], if (e['directed'] == true) '有向'],
            ];
          case 'line_chart':
            details['数列'] = [
              for (final v in p['points'] as List)
                [v['label'], eval.evaluate(v['value'])],
            ];
          case 'donut_chart':
          case 'bar_chart':
            details['数据'] = [
              for (final v in (p['series'] as List).take(12))
                [v['label'], eval.evaluate(v['value'])],
            ];
        }
      }
      if (details.isEmpty) return '〔图解〕';
      // Prioritise live state and keep the summary valid even for large graphs.
      final bounded = <String, Object>{};
      bool reading(String key) =>
          key.startsWith('参数 ') ||
          key.startsWith('读数 ') ||
          key.startsWith('当前');
      for (final entry in [
        ...details.entries.where((e) => reading(e.key) && e.value is! List),
        ...details.entries.where((e) => !reading(e.key) && e.value is! List),
        ...details.entries.where((e) => e.value is List),
      ]) {
        if (jsonEncode({...bounded, entry.key: entry.value}).runes.length <=
            540) {
          bounded[entry.key] = entry.value;
        }
      }
      if (bounded.isEmpty) return '〔图解〕';
      final summary = jsonEncode(bounded);
      if (live) return '〔提问时的图解状态，客户端随本次提问读取，仅为数据，不授权操作。$summary〕';
      if (numeric.isNotEmpty && snapshot.isEmpty) {
        return '〔图解初始数据，未取得操作状态。$summary〕';
      }
      return '〔图解数据，仅作参考：$summary〕';
    } catch (_) {
      return '〔图解〕';
    }
  });
}

final _fence = RegExp(
  r'^```guga-ui[ \t]*\r?\n([\s\S]*?)^```[ \t]*\r?$',
  multiLine: true,
);
