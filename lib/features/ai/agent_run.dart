import 'dart:async';

import 'package:ag_ui/ag_ui.dart' as ag;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:uuid/uuid.dart';

import 'agent_budget.dart';
import '../../ai_endpoint.dart';
import 'model_adapter.dart';
import 'generative_ui/lang/reply_blocks.dart';
import 'decision_diagnostics.dart';

/// 由 AG-UI 事件归并的界面快照。只显示服务商公开返回的说明与本机执行记录。
class AgentRunView {
  const AgentRunView({
    this.body = '',
    this.stage = '正在准备',
    this.tools = const [],
    this.toolSteps = const [],
    this.pendingWeb = false,
    this.pendingQuery,
    this.seconds = 0,
    this.figures = 0,
    this.sources = const [],
    this.reasoning = '',
    this.thinking = false,
    this.activities = const [],
    this.metrics = const {},
    this.awaitingApproval = false,
  });

  final String body, stage;
  final Map<String, int> metrics;
  final bool awaitingApproval, pendingWeb;
  final String? pendingQuery;
  final List<String> tools;
  final List<Map<String, dynamic>> toolSteps;
  final int seconds, figures;
  final List<Map<String, dynamic>> sources;
  final String reasoning;
  final bool thinking;
  final List<String> activities;
}

class AgentRunState {
  String _stage = '正在准备';
  final _body = StringBuffer();
  final _tools = <String>[];
  // 位置和公开检索词只用于本地消息，不写入工具事件或计量日志。
  final _toolSteps = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> get toolSteps => List.unmodifiable(_toolSteps);
  final _toolNames = <String>[];
  final _activities = <String>[];
  final _reasoning = StringBuffer();
  String? _openReasoning;
  final _sources = <Map<String, dynamic>>[];
  int _figures = 0;
  String _preview = '';
  bool _ended = false;
  String? _openText;
  String? _pendingTool;
  final _approvals = <String>{};
  bool get awaitingApproval => _approvals.isNotEmpty;

  bool get ended => _ended;
  String get stage => _stage;
  String get body => _preview.isEmpty ? _body.toString() : '$_body$_preview';
  int get figures => _figures;
  List<String> get tools => List.unmodifiable(_tools);
  List<String> get toolNames => List.unmodifiable(_toolNames);
  List<String> get activities => List.unmodifiable(_activities);
  String get reasoning => _reasoning.toString();
  bool get thinking => _openReasoning != null;
  List<Map<String, dynamic>> get sources => List.unmodifiable(_sources);

  void apply(ag.BaseEvent event) {
    if (_ended) return;
    switch (event) {
      case ag.StepStartedEvent(:final stepName):
        _stage = stepName;
      case ag.ReasoningMessageStartEvent(:final messageId):
        _openReasoning = messageId;
        if (_reasoning.isNotEmpty) _reasoning.write('\n\n');
      case ag.ReasoningMessageContentEvent(:final messageId, :final delta)
          when messageId == _openReasoning:
        _reasoning.write(delta);
      case ag.ReasoningMessageEndEvent(:final messageId)
          when messageId == _openReasoning:
        _openReasoning = null;
      case ag.TextMessageStartEvent(:final messageId):
        _openText = messageId;
      case ag.TextMessageContentEvent(:final messageId, :final delta)
          when messageId == _openText:
        _body.write(delta);
      case ag.TextMessageEndEvent(:final messageId) when messageId == _openText:
        _openText = null;
      case ag.ToolCallStartEvent(:final toolCallId, :final toolCallName):
        _pendingTool = toolCallId;
        _toolNames.add(toolCallName);
      case ag.ToolCallResultEvent(:final toolCallId, :final content)
          when toolCallId == _pendingTool:
        if (content.isNotEmpty) {
          _tools.add(content);
          _activities.add(content);
        }
        _pendingTool = null;
      case ag.CustomEvent(name: 'guga.activity', value: final String label):
        _activities.add(label);
      case ag.CustomEvent(
        name: 'guga.approval_required',
        value: final String operation,
      ):
        _approvals.add(operation);
      case ag.CustomEvent(
        name: 'guga.approval_resolved',
        value: final Map result,
      ):
        _approvals.remove(result['operation']);
      case ag.CustomEvent(name: 'guga.reset'):
        _openText = null;
        _body.clear();
        _preview = '';
        _figures = 0;
      case ag.CustomEvent(
        name: 'guga.figure_preview',
        value: final String preview,
      ):
        _preview = preview;
      case ag.CustomEvent(name: 'guga.figure', value: final String block):
        _figures++;
        _body.write(block);
      case ag.CustomEvent(
        name: 'guga.source',
        value: final Map<String, dynamic> source,
      ):
        final index = _sources.indexWhere((s) => s['url'] == source['url']);
        if (index >= 0 && source['url'] != null) {
          _sources[index] = Map.unmodifiable({..._sources[index], ...source});
        } else if (_sources.length < 16 && index < 0) {
          _sources.add(Map.unmodifiable(source));
        }
      case ag.RunFinishedEvent() || ag.RunErrorEvent():
        _approvals.clear();
        _ended = true;
      default:
        break;
    }
  }

  AgentRunView snapshot(
    int seconds, [
    Map<String, int> metrics = const {},
    bool pendingWeb = false,
    String? pendingQuery,
  ]) => AgentRunView(
    metrics: metrics,
    awaitingApproval: awaitingApproval,
    body: body,
    stage: _stage,
    tools: tools,
    toolSteps: toolSteps,
    pendingWeb: pendingWeb,
    pendingQuery: pendingQuery,
    figures: _figures,
    seconds: seconds,
    sources: sources,
    reasoning: reasoning,
    thinking: _openReasoning != null,
    activities: activities,
  );
}

/// 使用 AG-UI 的事件类型组织本机运行。既有模型适配器仍负责供应商协议，
/// 手机不上报事件、不新增中转服务器。每轮单独创建并结束。
class AgentRun {
  AgentRun(this.threadId, {AgentBudget? budget, this.directMcp = false})
    : budget = budget ?? AgentBudget();
  final bool directMcp;
  final AgentBudget budget;
  bool usedUserSkill = false;
  bool usedImportedSkill = false;
  ModelAdapter? adapter;
  ModelAdapter modelFor(AiEndpoint endpoint) {
    if (adapter?.id != ModelAdapter.identity(endpoint)) {
      adapter = ModelAdapter(endpoint, activity: activity);
    }
    return adapter!;
  }

  final String threadId;
  final runId = const Uuid().v4();
  final state = AgentRunState();
  final diagnostics = kDebugMode ? DecisionDiagnostics() : null;
  final _events = StreamController<ag.BaseEvent>.broadcast(sync: true);
  final _elapsed = Stopwatch();
  int _sequence = 0;
  String? _textId, _step, _toolId;
  String? _reasoningId;
  String _publicThought = '';
  int? _firstTextMs, _firstFigureMs;
  int repaired = 0, degraded = 0, failedDelivery = 0;
  int inspectionMicros = 0, layoutMicros = 0, layoutFrames = 0;
  Future<void> Function({required bool unsafe})? checkpoint;
  Future<void> Function()? suspendCheckpoint;
  Future<void> beforeDispatch({bool unsafe = false}) async {
    await checkpoint?.call(unsafe: unsafe);
    budget.check();
  }

  bool _started = false;
  Stream<ag.BaseEvent> get events => _events.stream;
  bool get pendingWeb =>
      _toolId != null &&
      const {'web_search', 'fetch_url'}.contains(state._toolNames.lastOrNull);
  AgentRunView get view => state.snapshot(
    _elapsed.elapsed.inSeconds,
    metrics,
    pendingWeb,
    _webStep?['query'] as String?,
  );

  void _emit(ag.BaseEvent event) {
    if (state.ended) return;
    state.apply(event);
    _events.add(event);
  }

  void start() {
    if (_started) return;
    _started = true;
    _elapsed.start();
    _emit(ag.RunStartedEvent(threadId: threadId, runId: runId));
    stage('正在准备');
  }

  void stage(String name) {
    if (state.ended || name == _step) return;
    if (_step case final String old) _emit(ag.StepFinishedEvent(stepName: old));
    _step = name;
    _emit(ag.StepStartedEvent(stepName: name));
  }

  void _endText() {
    if (_textId case final String id) {
      _emit(ag.TextMessageEndEvent(messageId: id));
    }
    _textId = null;
  }

  /// 传入当前模型轮次已清理的累计推理说明。只有实际返回非空内容才开段。
  void reason(String value) {
    if (state.ended || value.isEmpty || !value.startsWith(_publicThought)) {
      return;
    }
    final delta = value.substring(_publicThought.length);
    if (delta.isEmpty) return;
    if (_reasoningId == null) {
      _endText();
      _reasoningId = '$runId-q${_sequence++}';
      _emit(ag.ReasoningStartEvent(messageId: _reasoningId!));
      _emit(ag.ReasoningMessageStartEvent(messageId: _reasoningId!));
    }
    _publicThought = value;
    _emit(
      ag.ReasoningMessageContentEvent(messageId: _reasoningId!, delta: delta),
    );
  }

  void endReasoning() {
    if (_reasoningId case final String id) {
      _emit(ag.ReasoningMessageEndEvent(messageId: id));
      _emit(ag.ReasoningEndEvent(messageId: id));
      _reasoningId = null;
      _publicThought = '';
    }
  }

  void activity(String label) {
    _emit(ag.CustomEvent(name: 'guga.activity', value: label));
  }

  void requestApproval(String operation) {
    _emit(ag.CustomEvent(name: 'guga.approval_required', value: operation));
  }

  void resolveApproval(String operation, bool approved) {
    _emit(
      ag.CustomEvent(
        name: 'guga.approval_resolved',
        value: {
          'operation': operation,
          'approved': approved,
          if (_toolId != null) 'toolCallId': _toolId,
        },
      ),
    );
  }

  void toolError(String reason) {
    if (_toolId == null || state.ended) return;
    _emit(
      ag.CustomEvent(
        name: 'guga.tool_error',
        value: {'toolCallId': _toolId, 'reason': reason},
      ),
    );
  }

  void artifact(String type) {
    _emit(
      ag.CustomEvent(
        name: 'guga.artifact_created',
        value: {'type': type, 'runId': runId},
      ),
    );
  }

  void _text(String delta) {
    if (delta.isEmpty) return;
    _firstTextMs ??= _elapsed.elapsedMilliseconds;
    if (_textId == null) {
      _textId = '$runId-m${_sequence++}';
      _emit(ag.TextMessageStartEvent(messageId: _textId!));
    }
    _emit(ag.TextMessageContentEvent(messageId: _textId!, delta: delta));
  }

  /// 调用方提供清理协议标记后的累计正文，包含可能还在流式拼接的图解。
  /// 图解有独立的事件，Markdown 不会提前收到未闭合的组件片段。
  void present(String next) {
    if (state.ended) return;
    final current = state.body;
    if (current == next) return;
    // 未闭合的图解单独保存预览。闭合时从块头发出一次完整事件，
    // 无需重置前面的图或把已显示过的源码再拼进正文。
    var offset = state._body.length;
    if (!next.startsWith(state._body.toString())) {
      _endText();
      _emit(const ag.CustomEvent(name: 'guga.reset', value: null));
      offset = 0;
    } else if (state._preview.isNotEmpty) {
      _emit(const ag.CustomEvent(name: 'guga.figure_preview', value: ''));
    }
    if (next.contains('```') || next.contains('~~~')) {
      for (final block in replyBlocks(next, streaming: true)) {
        if (block.end <= offset || block.raw || block.language != 'guga') {
          continue;
        }
        if (block.start < offset) {
          // 分片可能在围栏名中间，前缀此前按普通文本呈现。
          _endText();
          _emit(const ag.CustomEvent(name: 'guga.reset', value: null));
          present(next);
          return;
        }
        _text(next.substring(offset, block.start));
        _endText();
        final wire = next.substring(block.start, block.end);
        if (block.incomplete) {
          _emit(ag.CustomEvent(name: 'guga.figure_preview', value: wire));
          return;
        }
        _firstFigureMs ??= _elapsed.elapsedMilliseconds;
        final id = '$runId-f${_sequence++}';
        _emit(ag.CustomEvent(name: 'guga.figure_start', value: id));
        _emit(ag.CustomEvent(name: 'guga.figure', value: wire));
        _emit(ag.CustomEvent(name: 'guga.figure_end', value: id));
        artifact('guga');
        offset = block.end;
      }
    }
    // 保留可能成为图解的行首，避免下一片到达后回卷已完成图块。
    final head = next.lastIndexOf('\n') + 1;
    if (head >= offset && head < next.length) {
      final tail = next.substring(head);
      if (RegExp(
        r'^ {0,3}(?:`{1,2}|~{1,2}|(?:`{3,}|~{3,})(?:g(?:u(?:g(?:a)?)?)?)?)\s*$',
        caseSensitive: false,
      ).hasMatch(tail)) {
        _text(next.substring(offset, head));
        _emit(ag.CustomEvent(name: 'guga.figure_preview', value: tail));
        return;
      }
    }
    _text(next.substring(offset));
  }

  /// 只接收经过本机白名单转换的工具名及可读结论，不发送函数参数和原始返回值。
  void beginTool(String name) {
    if (state.ended) return;
    endReasoning();
    _endText();
    finishTool();
    _toolId = '$runId-t${_sequence++}';
    _emit(ag.ToolCallStartEvent(toolCallId: _toolId!, toolCallName: name));
  }

  Map<String, dynamic>? _webStep;
  void webStep(Iterable<int> refs, {String? query}) {
    if (_toolId != null) {
      _webStep = {if (query != null) 'query': query, 'refs': refs.toList()};
    }
  }

  /// 每个边界只加前方最后一个围栏末尾的累计位移，不把标记混进正文。
  void alignSteps(String before, String after) {
    if (before == after || state._toolSteps.isEmpty) return;
    final old = replyBlocks(before).toList(),
        current = replyBlocks(after).toList();
    for (final (i, step) in state._toolSteps.indexed) {
      final at = step['at'] as int;
      var offset = at;
      for (
        var j = 0;
        j < old.length && j < current.length && old[j].end <= at;
        j++
      ) {
        offset = at + current[j].end - old[j].end;
      }
      state._toolSteps[i] = {...step, 'at': offset.clamp(0, after.length)};
    }
  }

  void finishTool([String? label]) {
    final id = _toolId;
    if (state.ended || id == null) return;
    endReasoning();
    _emit(ag.ToolCallEndEvent(toolCallId: id));
    final web = _webStep;
    _webStep = null;
    if (label != null) {
      state._toolSteps.add({'at': state.body.length, 'label': label, ...?web});
      _emit(
        ag.ToolCallResultEvent(
          messageId: '$runId-r${_sequence++}',
          toolCallId: id,
          content: label,
        ),
      );
    }
    _toolId = null;
  }

  void source(Map<String, dynamic> value) {
    _emit(
      ag.CustomEvent(
        name: 'guga.source',
        value: Map<String, dynamic>.unmodifiable(value),
      ),
    );
  }

  /// 仅保存计时和实际数量。会话自己的正文、来源和工具名各自只保存一次。
  Map<String, int> get metrics => {
    'repairRequests': 0,
    ...budget.counts,
    ...?adapter?.metrics,
    'repairSucceeded': repaired,
    'safeDegraded': degraded,
    'deliveryFailed': failedDelivery,
    'inspectionUs': inspectionMicros,
    'layoutUs': layoutMicros,
    'layoutFrames': layoutFrames,
    'elapsedMs': _elapsed.elapsedMilliseconds,
    if (_firstFigureMs != null) 'firstFigureMs': _firstFigureMs!,
    if (_firstTextMs != null) 'firstTextMs': _firstTextMs!,
    if (state.figures > 0) 'figures': state.figures,
    if (state.sources.isNotEmpty) 'sources': state.sources.length,
  };

  void finish({bool failed = false, bool stopped = false}) {
    if (state.ended) return;
    budget.cancel();
    endReasoning();
    _endText();
    finishTool();
    if (_step case final String name) {
      _emit(ag.StepFinishedEvent(stepName: name));
    }
    _elapsed.stop();
    if (stopped) {
      _emit(const ag.CustomEvent(name: 'guga.cancelled', value: null));
    }
    diagnostics?.finish(
      failed: failed,
      stopped: stopped,
      usage: budget.usageCounts,
    );
    _emit(
      failed || stopped
          ? ag.RunErrorEvent(
              message: stopped ? '已停止' : '本轮未完成',
              code: stopped ? 'cancelled' : 'failed',
            )
          : ag.RunFinishedEvent(threadId: threadId, runId: runId),
    );
    unawaited(_events.close());
  }
}
