import 'dart:convert';

import 'agent_runtime.dart';
import 'decision_diagnostics.dart';
import 'generative_ui/lang/handbook.dart';
import 'session.dart' show Data;

const hybridSkillsEnabled = bool.fromEnvironment('GUGA_HYBRID_SKILLS');

/// 单个 runAgent 的可选参考。目录只接受内置 ID，没有路径、脚本或权限字段。
class PromptSkills {
  PromptSkills(this.diagnostics);

  final DecisionDiagnostics? diagnostics;
  static const name = 'load_skills';
  static const label = '查阅图解参考';
  static const _ids = ['visual-detail', 'visual-examples'];
  static final _schema = toolSchema(name, '一次批量读取可选内置参考，不执行操作。', {
    'ids': {
      'type': 'array',
      'items': {'type': 'string', 'enum': _ids},
      'minItems': 1,
      'maxItems': _ids.length,
    },
  });

  AgentTool get tool => AgentTool(_schema, label, _load);

  String? _callId;
  String? _pending;
  List<String> _selected = const [];
  int _bytes = 0;

  String _failure(String reason) {
    diagnostics?.skillFallbackReason = reason;
    return jsonEncode({'error': reason, 'hint': '参考不可用，请用常驻语法直接回答。'});
  }

  // 同一响应的多个原生调用由执行器装入一个批次。每项仍须单独校验。
  String _load(Data batch) {
    if (_callId != null) return _failure('already_attempted');
    _callId = batch['id'] as String;
    final ids = <String>{};
    for (final raw in batch['calls'] as List) {
      if (raw is! String || raw.length > 512) {
        return _failure('invalid_arguments');
      }
      Object? args;
      try {
        args = jsonDecode(raw);
      } on FormatException {
        return _failure('invalid_arguments');
      }
      if (args is! Data || args.length != 1) {
        return _failure('invalid_arguments');
      }
      final list = args['ids'];
      if (list is! List || list.isEmpty || list.length > _ids.length) {
        return _failure('invalid_arguments');
      }
      for (final id in list) {
        if (id is! String || !_ids.contains(id)) return _failure('unknown_id');
        ids.add(id);
      }
    }
    _selected = _ids.where(ids.contains).toList();
    final loaded = [
      for (final id in _selected)
        {
          'id': id,
          'version': 1,
          'text': id == 'visual-detail' ? gugaVisualDetail : gugaVisualExamples,
        },
    ];
    _bytes = loaded.fold(
      0,
      (n, v) => n + utf8.encode(v['text'] as String).length,
    );
    return _pending = jsonEncode({'ok': true, 'loaded': loaded});
  }

  /// 同批工具结果齐全后才能估算开销。首个携带正文的请求也可能被接口缩窗拒绝。
  /// 一旦接口接受，后续请求保持这批工具历史不变。
  bool get pending => _pending != null;
  void decline(List<Data> prompt, String reason) {
    final row = prompt.lastWhere(
      (r) =>
          r['role'] == 'tool' &&
          r['tool_call_id'] == _callId &&
          r['content'] == _pending,
    );
    row['content'] = _failure(reason);
    _pending = null;
  }

  void sent() {
    if (_pending == null) return;
    diagnostics?.skillLoadedIds = _selected;
    diagnostics?.skillLoadedBytes = _bytes;
  }

  void accepted() => _pending = null;
}
