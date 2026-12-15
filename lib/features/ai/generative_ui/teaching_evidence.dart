import '../decision_diagnostics.dart';

/// 只从本轮可见的等式、显式状态迁移或同单位读数构造候选。
/// 不按题名选题，不生成缺失的实验数据，也不把模型举例标作本地验证的事实。
typedef TeachingFigure = ({Map<String, dynamic> block, SupplementKind kind});

class TeachingEvidence {
  static bool hasStructure(String text) =>
      text.length <= 12000 &&
      (text.contains('→') ||
          text.contains('->') ||
          RegExp(r'[a-zA-Z][\[(].{1,20}[\])]\s*=').hasMatch(text) ||
          (text.contains('_{') && _rule.hasMatch(_math(text))) ||
          RegExp(r'[:：=]\s*\d').allMatches(text).take(3).length == 3);
  static final _unsafe = RegExp(
    r'\x60{3}|https?://|@|(?:sk|pk)-|密码|密钥|学号|电话|邮箱|手机|<html|guga-|信息不足|缺少条件|无法确定|无法计算|不能判断|请先提供|数据不足|错误示例|反例|错误公式',
    caseSensitive: false,
  );

  static TeachingFigure? read(String task, String prose) {
    if (prose.length > 12000 || _unsafe.hasMatch('$task\n$prose')) return null;
    final formula = _recurrence(task, prose);
    if (formula != null) {
      return (block: formula, kind: SupplementKind.localSteps);
    }
    if (_rule.hasMatch(_math(prose))) return null;
    final path = _transitions(task, prose);
    if (path != null) return (block: path, kind: SupplementKind.localRelation);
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

  /// 仅当模型的帧使用同一组明确下标时才核对。缺失项可留空，已填的值不能改变。
  static bool agreesWithSteps(String task, String prose, Map block) {
    final labels = block['labels'], frames = block['frames'];
    if (labels is! List || frames is! List) return true;
    final expected = <String, num>{};
    final indexed = RegExp(
      r'(?<![A-Za-z])([A-Za-z]{1,6}\(\d{1,4}\))=(-?\d{1,8}(?:\.\d{1,6})?)(?![\d.+*/^=-])',
    );
    for (final text in [task, if (prose.length <= 12000) prose]) {
      for (final item in indexed.allMatches(_math(text))) {
        final key = item[1]!, value = num.parse(item[2]!);
        if (expected.containsKey(key) && expected[key] != value) return false;
        expected[key] = value;
      }
    }
    if (expected.isEmpty) return true;
    for (final (i, label) in labels.indexed) {
      if (label is! String) continue;
      final given = expected[_math(label)];
      if (given == null) continue;
      for (final frame in frames) {
        if (frame is! Map) return false;
        final row = frame['items'] ?? block['items'];
        if (row is! List || i >= row.length) return false;
        final value = num.tryParse(row[i].toString());
        if (value != null && value != given) return false;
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
