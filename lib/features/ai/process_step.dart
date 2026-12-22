import '../workspaces/workspace.dart' show schoolToday;
import 'memory/memory_filter.dart' show containsSensitiveMemory;
import 'session.dart' show Data, contextRequestLabel;

enum StepStatus { running, done, waiting, failed }

/// 本机界面投影。只保存白名单字段，思考段引用清理后的公开说明，不复制原文。
class ProcessStep {
  const ProcessStep(
    this.name,
    this.verb, {
    this.summary = '',
    this.status = StepStatus.done,
    this.count = '',
    this.reason = '',
    this.refs = const [],
    this.start,
    this.end,
  });

  final String name, verb, summary, count, reason;
  final StepStatus status;
  final List<int> refs;
  final int? start, end;
  bool get thought => start != null;
  bool get waitingMemory =>
      status == StepStatus.waiting &&
      (name == 'update_memory' || name == 'forget_memory');
  ProcessStep get cancelled =>
      withResult(status: StepStatus.failed, reason: '已取消');

  factory ProcessStep.blocked(String name) {
    final verb = _verb(name);
    final safe = _short(name);
    return ProcessStep(
      safe,
      verb,
      summary: verb == '工具' ? safe : '',
      status: StepStatus.failed,
      reason: '已拦截',
    );
  }

  String thoughtText(String text) {
    final from = (start ?? 0).clamp(0, text.length);
    return text
        .substring(from, (end ?? text.length).clamp(from, text.length))
        .trim()
        .replaceAll('**', '');
  }

  ProcessStep withResult({
    StepStatus? status,
    String? summary,
    String? count,
    String? reason,
    List<int>? refs,
    int? end,
  }) => ProcessStep(
    name,
    verb,
    summary: summary ?? this.summary,
    status: status ?? this.status,
    count: count ?? this.count,
    reason: reason ?? this.reason,
    refs: refs ?? this.refs,
    start: start,
    end: end ?? this.end,
  );

  Data toJson() => {
    'name': name,
    'verb': verb,
    'status': status.name,
    if (summary.isNotEmpty) 'summary': summary,
    if (count.isNotEmpty) 'count': count,
    if (reason.isNotEmpty) 'reason': reason,
    if (refs.isNotEmpty) 'refs': refs,
    if (start != null) 'start': start,
    if (end != null) 'end': end,
  };

  static List<ProcessStep> read(Data message) {
    final steps = <ProcessStep>[];
    if (message['processSteps'] case final List saved) {
      for (final row in saved) {
        if (row case {'name': final String name, 'verb': final String verb}) {
          final status = StepStatus.values
              .where((s) => s.name == row['status'])
              .firstOrNull;
          if (status == null || verb.isEmpty) continue;
          steps.add(
            ProcessStep(
              name,
              verb,
              status: status,
              summary: _string(row['summary']),
              count: _string(row['count']),
              reason: _string(row['reason']),
              refs: [
                if (row['refs'] case final List ids)
                  for (final n in ids.whereType<int>())
                    if (n > 0 && n <= 16) n,
              ],
              start: row['start'] is int ? row['start'] : null,
              end: row['end'] is int ? row['end'] : null,
            ),
          );
        }
      }
      if (steps.isNotEmpty) return steps;
    }
    if (_string(message['reasoning']).isNotEmpty) {
      steps.add(const ProcessStep('thinking', '思考', start: 0));
    }
    final tools = message['tools'];
    final names = message['toolNames'];
    final old = message['toolSteps'];
    final labels = tools is List && tools.isNotEmpty
        ? tools
        : [
            if (old is List)
              for (final row in old)
                if (row is Map) row['label'],
          ];
    if (names is List && names.isNotEmpty) {
      // AG-3a 保留实际派发名。只有成功记录一一对应时才能借活动名判断记忆范围。
      for (final (i, name) in names.indexed) {
        if (name is! String) continue;
        final memoryOnly =
            name == 'search_context' &&
            labels.length == names.length &&
            labels[i] == '查找记忆';
        steps.add(ProcessStep(name, memoryOnly ? '查记忆' : _verb(name)));
      }
      return steps;
    }
    for (final raw in labels.whereType<String>()) {
      final label = raw.replaceFirst(RegExp(r'^✓\s*'), '');
      final name = label.startsWith('远程调用 ') ? 'mcp_' : _legacy[label] ?? label;
      steps.add(ProcessStep(name, _verb(name)));
    }
    return steps;
  }

  /// 只取 AG-3a 已签发候选的日期和标题。不缓存片段、原文或读回的 data。
  static Map<String, String> contextTitles(Object? result) {
    if (result case {'candidates': final List items}) {
      return {
        for (final row in items)
          if (row case {
            'id': final String id,
            'date': final String date,
            'title': final String title,
          })
            id: _short(
              [
                _date(date),
                title.trim(),
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
      };
    }
    return const {};
  }

  static ProcessStep? figure(String activity) {
    if (!activity.startsWith('图解') &&
        !activity.contains('修复') &&
        !activity.contains('其余图解') &&
        !activity.contains('对应图解')) {
      return null;
    }
    final text = activity
        .replaceFirst(RegExp(r'^图解\s*\d*\s*(修复后)?\s*·?\s*'), '')
        .replaceFirst('原图对照 · ', '修改原图：')
        .replaceFirst('修复成功', '已修复');
    final failed = RegExp('失败|未通过|未发起修复|安全降级|无可见节点').hasMatch(text);
    return ProcessStep(
      'figure',
      '图解',
      summary: _short(text),
      status: failed ? StepStatus.failed : StepStatus.done,
      reason: failed ? (text.contains('降级') ? '已降级' : '未通过') : '',
    );
  }

  factory ProcessStep.tool(
    String name,
    Data args, {
    String? label,
    List sources = const [],
    bool memoryOnly = false,
  }) {
    final verb = _verb(name, args, memoryOnly);
    final source = args['source'];
    final ref = source is int && source > 0 && source <= sources.length
        ? source
        : null;
    final course = _string(
      args['course'] ?? args['name'] ?? args['courseName'],
    );
    final summary =
        label ??
        switch (name) {
          'get_schedule' || 'find_free_time' => _range(args),
          'get_exams' ||
          'open_exam' => course.isNotEmpty ? course : _range(args),
          'calculate' => _expression(args['expr'] ?? args['expression']),
          'describe_numbers' => _numbers(args['values']),
          'lookup_trace' => [
            _numbers(args['items']),
            if (args['target'] is num) '查找 ${args["target"]}',
          ].join(' · '),
          // web_search 只接受 AgentResearch 完成隐私检查后由 webStep 提供的词。
          'search_sources' ||
          'search_context' ||
          'search_memories' ||
          'discover_tools' => _string(args['query']),
          'fetch_url' || 'find_in_page' =>
            Uri.tryParse(
                  _string(
                    ref != null && sources[ref - 1] is Map
                        ? sources[ref - 1]['url']
                        : args['url'],
                  ),
                )?.host ??
                '',
          'update_memory' => _memory(args),
          'forget_memory' =>
            args['all'] == true || args['delete_all'] == true
                ? '全部记忆'
                : _string(
                    args['query'] ??
                        args['title'] ??
                        (args['id'] != null ? '指定的记忆' : ''),
                  ),
          'request_context' =>
            const {
                  'courses': '课程安排',
                  'exams': '考试安排',
                  'availability': '空闲时段',
                  'memories': '相关长期记忆',
                  'history': '本会话历史',
                  'figure': '本会话图解',
                }[source] ??
                _string(source),
          'load_skills' =>
            args['ids'] is List
                ? (args['ids'] as List).whereType<String>().take(10).join('、')
                : '',
          _ => verb == '工具' ? name : '',
        };
    return ProcessStep(
      name,
      verb,
      summary: _short(summary),
      status: StepStatus.running,
      refs: [if (ref != null && verb == '读网页') ref],
    );
  }

  ProcessStep completed(Object? value, {String? label}) {
    final data = value is Map ? value : const {};
    if (name == 'search_context') {
      final candidates = data['candidates'];
      if (candidates is! List) {
        return withResult(status: StepStatus.failed, reason: '结果无效');
      }
      return withResult(
        status: StepStatus.done,
        count: [
          candidates.isEmpty ? '没有找到' : '${candidates.length} 条',
          if (data['partial'] == true) '部分结果',
        ].join(' · '),
      );
    }
    if (name == 'read_context') {
      return withResult(
        status: StepStatus.done,
        summary: summary.isNotEmpty && data.containsKey('note')
            ? '$summary · 仅用户原话'
            : summary,
      );
    }
    final ids = data['sources'];
    final records = value is List
        ? value
        : data['results'] ?? data['items'] ?? data['hits'];
    final numbers = refs.isNotEmpty || verb != '搜索' || ids is! List
        ? refs
        : <int>[
            for (final item in ids)
              if (item case {'id': final int id} when id > 0 && id <= 16) id,
          ];
    final total = switch (name) {
      'get_schedule' when value is List => '${value.length} 节课',
      'find_free_time' =>
        '${data.values.whereType<List>().fold<int>(0, (n, v) => n + v.length)} 段',
      'calculate' when data['value'] is num => '${data["value"]}',
      'describe_numbers' when data['mean'] is num => '均值 ${data["mean"]}',
      'lookup_trace' when data['index'] is int =>
        data['index'] == -1 ? '未找到' : '下标 ${data["index"]}',
      'web_search' || 'search_sources' => '${numbers.length} 个来源',
      'search_memories' when records is List => '${records.length} 条',
      _ => count,
    };
    return withResult(
      status: StepStatus.done,
      count: total,
      refs: numbers,
      summary: label != null && label.isNotEmpty ? _short(label) : summary,
    );
  }
}

String _string(Object? value) => value is String ? value : '';
String _short(String text) {
  final compact = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (containsSensitiveMemory(compact)) return '已隐藏敏感详情';
  return String.fromCharCodes(compact.runes.take(240));
}

String _memory(Data args) {
  final ops = args['operations'];
  if (ops is! List) return _string(args['text']);
  return [
    for (final op in ops.whereType<Map>().take(3))
      _string(
        op['text'] ??
            op['subject'] ??
            op['key'] ??
            const {'move': '移动记忆', 'remove': '移除记忆', 'merge': '合并记忆'}[op['op']],
      ),
  ].where((s) => s.isNotEmpty).join('、');
}

String _date(Object? value) {
  final date = value is DateTime ? value : DateTime.tryParse(_string(value));
  return date == null ? '' : '${date.month}月${date.day}日';
}

String _range(Data args) {
  DateTime? day(Object? value) {
    final raw = _string(value);
    return raw.length == 10 ? DateTime.tryParse(raw) : null;
  }

  final from = day(args['from']) ?? schoolToday();
  final to = day(args['to']) ?? from.add(const Duration(days: 6));
  final min = args['minMinutes'] ?? args['min_minutes'] ?? args['minDuration'];
  return [
    if (_date(from) == _date(to))
      _date(from)
    else
      '${_date(from)}–${_date(to)}',
    if (min is num) '至少 $min 分钟',
  ].join(' · ');
}

String _numbers(Object? raw) =>
    raw is List ? raw.whereType<num>().take(16).join('、') : '';

String _expression(Object? value) {
  var remaining = 64;
  String part(Object? v, int depth) {
    if (--remaining < 0 || depth > 8) return '…';
    if (v is num) return '$v';
    if (v case {'op': final String op, 'args': final List args}) {
      final items = args.take(16).map((a) => part(a, depth + 1));
      final symbol = const {
        'add': ' + ',
        'sub': ' − ',
        'mul': ' × ',
        'div': ' ÷ ',
        'pow': ' ^ ',
        'mod': ' % ',
      }[op];
      if (symbol == null) return '$op(${items.join(", ")})';
      final body = items.join(symbol);
      return depth == 0 ? body : '($body)';
    }
    return _string(v);
  }

  return part(value, 0);
}

String _verb(String name, [Data args = const {}, bool memoryOnly = false]) =>
    switch (name) {
      'get_schedule' => '查课表',
      'get_exams' || 'open_exam' => '查考试',
      'find_free_time' => '找空闲',
      'check_conflicts' => '查冲突',
      'get_statistics' => '统计',
      'calculate' || 'describe_numbers' || 'lookup_trace' => '计算',
      'web_search' || 'search_sources' => '搜索',
      'fetch_url' || 'find_in_page' => '读网页',
      'search_context' => switch (args['sources']) {
        ['memory'] => '查记忆',
        null when memoryOnly => '查记忆',
        _ => '查对话',
      },
      'read_context' => '读取',
      'search_memories' ||
      'get_memory' ||
      'list_memory_paths' ||
      'read_memory_path' => '查记忆',
      'update_memory' => '记住',
      'forget_memory' => '忘记',
      'read_file' || 'search_file' || 'file_stats' => '读文件',
      'request_context' => '申请资料',
      'load_skills' => '载入技能',
      'discover_tools' => '查找远程工具',
      _ when name.startsWith('mcp_') => '远程工具',
      _ => '工具',
    };

const _legacy = {
  '查询课程': 'get_schedule',
  '查询考试': 'get_exams',
  '计算空闲时间（08:00–22:00）': 'find_free_time',
  '计算空闲时间': 'find_free_time',
  '检查日程冲突': 'check_conflicts',
  '统计课时': 'get_statistics',
  '计算表达式': 'calculate',
  '本机计算': 'calculate',
  '统计数值': 'describe_numbers',
  '验证查找步骤': 'lookup_trace',
  '联网搜索': 'web_search',
  '核对来源': 'search_sources',
  '读取网页': 'fetch_url',
  '页内查找': 'find_in_page',
  '查找以前的对话': 'search_context',
  '读取以前的对话': 'read_context',
  '读取以前的图解': 'read_context',
  '查找记忆': 'search_memories',
  '检索长期记忆': 'search_memories',
  '读取单条记忆': 'get_memory',
  '查看记忆分类路径': 'list_memory_paths',
  '读取路径下的记忆': 'read_memory_path',
  '更新长期记忆': 'update_memory',
  '遗忘长期记忆': 'forget_memory',
  '读取所选文件': 'read_file',
  '查找所选文件': 'search_file',
  '统计所选文件': 'file_stats',
  contextRequestLabel: 'request_context',
  '查阅技能': 'load_skills',
  '查阅图解参考': 'load_skills',
  '查找远程工具': 'discover_tools',
};
