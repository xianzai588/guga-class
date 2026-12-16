import '../decision_diagnostics.dart';
import 'expression.dart';
import 'protocol.dart';
import 'table_trace.dart';
import 'visual_evidence.dart';

export 'visual_evidence.dart' show TeachingFigure;

/// 只从本轮可见的公式、关系、结构或读数构造候选。
/// 不按题名选题，不生成缺失的实验数据，也不把模型举例标作本地验证的事实。
class TeachingEvidence {
  static final _series = RegExp(
    r'[\[【]\s*-?\d+(?:\.\d+)?(?:\s*[,，、]\s*-?\d+(?:\.\d+)?){1,31}\s*[\]】]',
  );
  static bool needsDataView(
    String task,
    String prose,
    Iterable<String?> labels,
  ) {
    if (hasStructure(task) || _series.hasMatch(task)) return true;
    if (!hasStructure(prose) && !_series.hasMatch(prose)) return false;
    // 检查全部可见标注，不能只检查给下一轮的截断摘要。
    return labels.whereType<String>().any(RegExp(r'\d').hasMatch);
  }

  static bool hasStructure(String text) =>
      text.length <= 12000 &&
      (VisualEvidence.hasStructure(text) ||
          RegExp(r'[a-zA-Z][\[(].{1,20}[\])]\s*=').hasMatch(text) ||
          (text.contains('_{') && _rule.hasMatch(_math(text))) ||
          RegExp(r'[:：=]\s*\d').allMatches(text).take(3).length == 3);
  static final _unsafe = RegExp(
    r'\x60{3}|https?://|@|(?:sk|pk)-|密码|密钥|学号|电话|邮箱|手机|<html|guga-|信息不足|缺少条件|无法确定|无法计算|不能判断|请先提供|数据不足|错误示例|反例|错误公式',
    caseSensitive: false,
  );

  static TeachingFigure? read(String task, String prose) {
    if (task.length > 12000 ||
        prose.length > 12000 ||
        _unsafe.hasMatch('$task\n$prose')) {
      return null;
    }
    final formula = _recurrence(task, prose);
    if (formula != null) {
      return (block: formula, kind: SupplementKind.localSteps);
    }
    if (_rule.hasMatch(_math(prose))) return null;
    final trace = TableTrace.read(task, prose);
    if (trace != null) return (block: trace, kind: SupplementKind.localSteps);
    final path = _transitions(task, prose);
    if (path != null) return (block: path, kind: SupplementKind.localRelation);
    if (VisualEvidence.hasStructure(task) ||
        VisualEvidence.hasStructure(prose)) {
      return VisualEvidence.read(task, prose);
    }
    final ordered = _orderedStages(task, prose);
    if (ordered != null) {
      return (block: ordered, kind: SupplementKind.localSteps);
    }
    final chart = _measurements(task, prose);
    return chart == null
        ? null
        : (block: chart, kind: SupplementKind.localChart);
  }

  static String _math(String text) => text
      .replaceAll(RegExp(r'\\[()[\]]|\s|\$'), '')
      .replaceAll(RegExp(r'\\times|\\cdot|×'), '*')
      .replaceAll('−', '-')
      .replaceAllMapped(
        RegExp(r'([A-Za-z]+)_\{([a-zA-Z0-9+-]+)\}'),
        (m) => '${m[1]}(${m[2]})',
      )
      .replaceAllMapped(
        RegExp(r'([A-Za-z]+)\[([a-zA-Z0-9+-]+)\]'),
        (m) => '${m[1]}(${m[2]})',
      );

  static final _rule = RegExp(
    r'(?<![a-zA-Z])([A-Za-z]{1,6})\(([a-zA-Z])\)=\1\(\2-(\d{1,2})\)([+*-])\1\(\2-(\d{1,2})\)(?![+\-*/^a-zA-Z0-9(])',
  );

  static final _indexed = RegExp(
    r'(?<![A-Za-z])([A-Za-z]{1,6}\(\d{1,4}\))=(-?\d{1,8}(?:\.\d{1,6})?)(?![\d.+*/^=-])',
  );

  /// 不依赖协议写法与正文位置。只核对同名状态，不把任意相邻数字当成初值。
  static bool agreesWithDocument(
    GugaUiDocument doc,
    String task,
    String prose,
  ) {
    if (!VisualEvidence.agrees(doc, task, prose)) return false;
    final cells = doc.nodes.values.where(
      (n) =>
          n.type == 'cells' &&
          n.props['captions'] is List &&
          n.props['parents'] == null,
    );
    final charts = doc.nodes.values.where(
      (n) => const {'bar_chart', 'line_chart', 'donut_chart'}.contains(n.type),
    );
    if (cells.isEmpty && charts.isEmpty) return true;
    final state = {
      for (final e in doc.header.state.entries) e.key: e.value.initial,
    };
    GugaExprEvaluator evaluator([String? field, num? value]) =>
        GugaExprEvaluator(
          stateValues: {...state, if (field != null) field: value!},
          computedDefs: doc.header.computed,
        );
    final texts = [
      if (task.length <= 12000) task,
      if (prose.length <= 12000) prose,
    ];
    if (charts.isNotEmpty &&
        !_agreesWithMeasurements(texts, charts, evaluator())) {
      return false;
    }
    if (cells.isEmpty) return true;
    final expected = <String, num>{};
    for (final text in texts) {
      for (final item in _indexed.allMatches(_math(text))) {
        final key = item[1]!, value = num.parse(item[2]!);
        if (expected.containsKey(key) && expected[key] != value) return false;
        expected[key] = value;
      }
    }
    if (expected.isEmpty) return true;
    // 只对有完整初值、唯一规则、独立终值且重算一致的递推式展开中间项。
    if (task.length <= 12000 &&
        prose.length <= 12000 &&
        _rule.hasMatch(_math(prose))) {
      final sequence = _recurrence(task, prose);
      if (sequence != null) {
        final labels = sequence['labels'] as List;
        final finalState = (sequence['frames'] as List).last['items'] as List;
        for (final (i, key) in labels.indexed) {
          if (expected.containsKey(key) && expected[key] != finalState[i]) {
            return false;
          }
          expected[key as String] = finalState[i] as num;
        }
      }
    }
    bool agrees(GugaExprEvaluator eval) {
      for (final node in cells) {
        final labels = node.props['captions'] as List;
        final items = node.props['items'] as List;
        for (final (i, label) in labels.indexed) {
          final key = _math(eval.evaluate(label).toString());
          final given = expected[key];
          if (given == null) continue;
          if (i >= items.length) return false;
          final value = num.tryParse(eval.evaluate(items[i]).toString());
          if (value != null && value != given) return false;
        }
      }
      return true;
    }

    if (!agrees(evaluator())) return false;
    // 核对小型演示中的每帧。独立可调参数只比较初值，不把用户探索当成矛盾。
    var left = 32;
    for (final bind
        in doc.nodes.values
            .where((n) => n.type == 'stepper')
            .map((n) => n.props['bind'])
            .toSet()) {
      final def = doc.header.state[bind];
      if (def == null || def.kind != GugaStateKind.number) continue;
      final step = def.step ?? 1.0;
      final total = ((def.max! - def.min!) / step).round() + 1;
      if (total > left) return false;
      left -= total;
      for (var j = 0; j < total; j++) {
        if (!agrees(evaluator(bind, def.min! + step * j))) return false;
      }
    }
    return true;
  }

  /// 对应的标签必须仍是同一份读数。仅把边界清楚的名称与数字作为依据。
  static bool _agreesWithMeasurements(
    List<String> texts,
    Iterable<GugaUiNodeRecord> charts,
    GugaExprEvaluator eval,
  ) {
    final readings = <String, Set<num>>{};
    for (final text in texts) {
      for (final m in RegExp(
        r'([\u3400-\u9fffA-Za-z]{1,24})\s*[:：=]\s*(-?\d{1,8}(?:\.\d{1,6})?)(?![\d.+*/^=-])',
      ).allMatches(text)) {
        readings.putIfAbsent(m[1]!, () => {}).add(num.parse(m[2]!));
      }
    }
    if (readings.length < 2) return true;
    for (final node in charts) {
      final fields =
          node.props[node.type == 'line_chart' ? 'points' : 'series'];
      if (fields is! List) continue;
      for (final row in fields) {
        final label = row['label'];
        if (label is! String) continue;
        final expected = readings[label];
        if (expected != null &&
            (expected.length != 1 ||
                expected.single != eval.evaluate(row['value']))) {
          return false;
        }
      }
    }
    return true;
  }

  /// 用完整初值和唯一的二元递推式计算中间项。终值必须由正文独立给出并吻合。
  static Map<String, dynamic>? _recurrence(String task, String prose) {
    final source = _math(prose);
    final rules = _rule.allMatches(source).toList();
    if (rules.length != 1) return null;
    final m = rules.single;
    final name = m[1]!,
        a = int.parse(m[3]!),
        b = int.parse(m[5]!),
        symbol = m[4]!;
    if (a == 0 || b == 0 || a == b) return null;
    final assignments = RegExp(
      '(?<![A-Za-z])$name'
      r'\((\d{1,4})\)=(-?\d{1,8})(?![\w.%％+*/^=-])',
    );
    // 未解析的同名赋值可能是另一种表达式或不同的初值，不能当作缺项补算。
    if (RegExp(
      '$name'
      r'\(\d+\)=',
    ).hasMatch(source.replaceAll(assignments, ''))) {
      return null;
    }
    final terms = <int, int>{};
    for (final match in assignments.allMatches(source)) {
      final index = int.parse(match[1]!), value = int.parse(match[2]!);
      if (terms.containsKey(index) && terms[index] != value) return null;
      terms[index] = value;
    }
    final offset = a > b ? a : b;
    if (terms.length < offset || terms.length > 16) return null;
    // 除显式等式外，只接受一处带序号和结论的陈述，不从散落的数字猜测终点。
    final conclusions =
        RegExp(
              r'(?:第|到)(\d{1,4})[\u3400-\u9fff]{0,3}?(?:共有|一共有|有|为|是|等于)(-?\d{1,8})(?![\w.%％+*/^=-])',
            )
            .allMatches(
              source.replaceAllMapped(
                RegExp(r'\*\*(-?\d{1,8}[\u3400-\u9fff]{0,12})\*\*'),
                (m) => m[1]!,
              ),
            )
            .take(2)
            .toList();
    if (conclusions.length > 1) return null;
    if (conclusions.isNotEmpty) {
      final end = int.parse(conclusions.single[1]!);
      final value = int.parse(conclusions.single[2]!);
      if (terms.keys.any((i) => i > end) ||
          (terms.containsKey(end) && terms[end] != value)) {
        return null;
      }
      terms[end] = value;
    }
    final indices = terms.keys.toList()..sort();
    final count = indices.last - indices.first + 1;
    if (count < offset + 2 || count > 16) return null;
    final keys = List.generate(count, (i) => indices.first + i);
    if (!keys.take(offset).every(terms.containsKey)) return null;
    final problem = _math(task);
    for (final rule in _rule.allMatches(problem)) {
      if (rule[0] != m[0]) return null;
    }
    for (final given in assignments.allMatches(problem)) {
      if (terms[int.parse(given[1]!)] != int.parse(given[2]!)) return null;
    }
    // 无法对应到本式或题给状态的额外数字、数组、下标约定都不猜。
    final other = problem.replaceAll(_rule, '').replaceAll(assignments, '');
    if (RegExp(r'\d|下标|索引|数组|从零|从一').hasMatch(other)) return null;
    final frames = <Map<String, dynamic>>[];
    for (var j = offset; j < keys.length; j++) {
      final i = keys[j], x = terms[i - a]!, y = terms[i - b]!;
      final result = switch (symbol) {
        '+' => x + y,
        '-' => x - y,
        _ => x * y,
      };
      if (result.abs() > 99999999 ||
          (terms.containsKey(i) && result != terms[i])) {
        return null;
      }
      terms[i] = result;
      frames.add({
        'items': [
          for (final k in keys)
            if (k <= i) terms[k]! else '·',
        ],
        'sources': [j - a, j - b],
        'focus': j,
        'note': '$name($i) = $name(${i - a}) $symbol $name(${i - b}) = $result',
      });
    }
    return {
      'kind': 'steps',
      'title': '逐项推演',
      'labels': [for (final i in keys) '$name($i)'],
      'operation': switch (symbol) {
        '+' => 'add',
        '-' => 'sub',
        _ => 'mul',
      },
      'frames': frames,
    };
  }

  /// 只复述正文明确给出的有向顺序，不推断因果、补节点或合并不同的链条。
  // 只重放已经写明的连续阶段。普通编号列表没有时序含义，不能推断为步骤。
  static final _stage = RegExp(
    r'^(?:第\s*([一二三四五六七八九十\d]+)\s*(步|阶段)|'
    r'(步骤|阶段|step|stage|phase)\s*(\d+)\b)\s*[:：.、\-—]?\s*(.*)$',
    caseSensitive: false,
  );
  static Map<String, dynamic>? _orderedStages(String task, String prose) {
    if (RegExp(r'[\d\[\]{}=]').hasMatch(task)) return null;
    final labels = <String>[], frames = <Map<String, Object>>[];
    String? series;
    for (final raw in prose.split('\n')) {
      final line = raw
          .trim()
          .replaceFirst(RegExp(r'^(?:#{1,6}|[-*+])\s+'), '')
          .replaceAll('**', '')
          .replaceAll('__', '');
      final match = _stage.firstMatch(line);
      if (match == null) continue;
      final kind = (match[2] ?? match[3]!).toLowerCase();
      series ??= kind;
      final id = match[1] ?? match[4]!;
      final ordinal =
          int.tryParse(id) ?? (id.length == 1 ? '〇一二三四五六七八九十'.indexOf(id) : -1);
      if (series != kind || ordinal != frames.length + 1 || ordinal > 10) {
        return null;
      }
      final parts = RegExp(
        r'^([^:：—]{1,24}?)\s*(?:[:：—]| - )\s*(.{3,180})$',
      ).firstMatch(match[5]!);
      if (parts == null || RegExp(r'[\d\[\]{}=<>\\$]').hasMatch(match[5]!)) {
        return null;
      }
      final label = parts[1]!.trim(), note = parts[2]!.trim();
      if (label.isEmpty || note.isEmpty || labels.contains(label)) return null;
      frames.add({'focus': labels.length, 'note': note});
      labels.add(label);
    }
    if (frames.length < 2) return null;
    return {
      'kind': 'steps',
      'title': '分步观察',
      'items': labels,
      'frames': frames,
    };
  }

  static Map<String, dynamic>? _transitions(String task, String prose) {
    if (RegExp(r'\d|[\[\]]').hasMatch(task)) return null;
    final chains = prose
        .split(RegExp(r'[\n。；：:！]'))
        .where((s) => s.contains('→') || s.contains('->'))
        .toList();
    if (chains.length != 1) return null;
    final labels = chains.single
        .split(RegExp(r'→|->'))
        .map((e) => e.trim())
        .toList();
    if (labels.length < 3 ||
        labels.length > 10 ||
        labels.toSet().length != labels.length ||
        labels.any(
          (e) => !RegExp(r'^[\u3400-\u9fffA-Za-z ]{1,14}$').hasMatch(e),
        )) {
      return null;
    }
    final given = task.replaceAll('->', '→').replaceAll(RegExp(r'\s'), '');
    if (given.contains('→') &&
        (given.split('→').length != labels.length ||
            !given.contains(labels.join('→').replaceAll(' ', '')))) {
      return null;
    }
    return {
      'kind': 'steps',
      'title': '过程示意',
      'items': labels,
      'frames': [
        for (var i = 1; i < labels.length; i++)
          {
            'focus': i,
            'sources': [i - 1],
            'note': '${labels[i - 1]} → ${labels[i]}',
          },
      ],
    };
  }

  static Map<String, dynamic>? _measurements(String task, String prose) {
    final series = RegExp(
      r'^([\u3400-\u9fffA-Za-z]{1,12})\s*[:：=]\s*(\d{1,7}(?:\.\d{1,4})?)\s*([A-Za-z%℃°\u3400-\u9fff]{1,6})$',
    );
    final labels = <String>[], values = <num>[];
    String? unit;
    for (final part in prose.split(RegExp(r'[,，、；;。\n]'))) {
      final item = series.firstMatch(part.trim());
      if (item == null) {
        if (RegExp(r'\d').hasMatch(part)) return null;
        continue;
      }
      unit ??= item[3]!;
      if (item[3] != unit || labels.contains(item[1])) return null;
      labels.add(item[1]!);
      values.add(num.parse(item[2]!));
    }
    if (values.length < 3 || values.length > 12 || values.toSet().length < 2) {
      return null;
    }
    if (RegExp(r'\d').hasMatch(task)) {
      var rest = task
          .replaceAll(RegExp(r'\s'), '')
          .replaceAll(RegExp('[:：]'), '=');
      for (final (i, label) in labels.indexed) {
        final data = '$label=${values[i]}$unit';
        if (!rest.contains(data)) return null;
        rest = rest.replaceFirst(data, '');
      }
      if (RegExp(r'\d').hasMatch(rest)) return null;
    }
    return {
      'kind': 'bars',
      'title': '读数对比',
      'items': values,
      'labels': labels,
      'unit': unit,
    };
  }
}
