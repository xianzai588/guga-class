import 'dart:async';

import '../../ai_endpoint.dart';
import 'agent_run.dart';
import 'completion.dart';
import 'components/availability_binding.dart';
import 'reply_protocol.dart';
import 'turn_decision.dart';
import 'generative_ui/decision_marker.dart';
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/lang/repair.dart';
import 'memory/memory_protocol.dart';
import 'security/repair_privacy.dart';

/// 一次请求的展示生命周期。流式正文、工具中间轮和最终校验共用同一个解析器。
/// 不依赖页面控件，不读取课表、历史、密钥或附件。
class AgentReply {
  AgentReply({required this.run, required this.active, required this.publish});

  final AgentRun run;
  final bool Function() active;
  final void Function(AgentRunView view) publish;
  bool Function()? withhold;
  GugaFrameCheck? renderCheck;
  final _renderErrors = <String, String>{};
  void recordRenderError(String source, String message) {
    if (active()) _renderErrors[source] = message;
  }

  String _stage = '正在准备';
  Timer? _ticker, _clock;
  Completion? _partial;
  bool _thinking = false;
  ReplyProtocol? _protocol;
  bool get localFigures => _protocol?.decision?.localFigures == true;
  LookupAnchor? _computed;
  bool _ambiguous = false;
  bool get hasFigureAnchor => run.state.figures > 0;
  Set<RepairSource> get repairSources => {
    if (_protocol?.decision?.story == true) RepairSource.story,
    if (_ambiguous) RepairSource.localTool,
    if (_memoryProtocol) RepairSource.memoryProtocol,
    for (final name in run.state.toolNames)
      if (name.startsWith('mcp_'))
        RepairSource.remote
      else if (!const {
        'lookup_trace',
        'calculate',
        'describe_numbers',
      }.contains(name))
        RepairSource.localTool,
  };
  bool _memoryProtocol = false;

  void start() {
    run.start();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (run.state.body.isEmpty) refresh();
    });
  }

  void configure({
    required String question,
    TurnDecision? decision,
    AvailabilityBinding? availability,
  }) {
    _protocol = ReplyProtocol(
      question,
      decision: decision,
      availability: availability,
    );
  }

  void verifiedLookup(LookupAnchor anchor) {
    if (_computed != null && !_computed!.same(anchor)) _ambiguous = true;
    _computed = anchor;
  }

  String get visible {
    if (withhold?.call() == true) return '';
    final raw = beforeToolProtocol(_partial?.text ?? '');
    if (_partial?.calls.isNotEmpty == true ||
        RegExp(r'^\s*(?:\x60{3}(?:json)?\s*)?\{\s*"tool"\s*:').hasMatch(raw)) {
      return '';
    }
    final text = stripStreamingMemoryProtocol(
      stripGugaUiDecisionMarker(raw, streaming: true),
    );
    return _protocol?.present(text, streaming: true) ?? text;
  }

  void refresh() {
    if (!active() || run.state.ended) return;
    final body = visible;
    _thinking = run.state.thinking;
    run.stage(
      body.isNotEmpty
          ? '正在回复'
          : run.state.thinking
          ? '正在思考'
          : _stage,
    );
    run.present(body);
    publish(run.view);
  }

  void stage(String label) {
    _stage = label;
    refresh();
  }

  void nextRound() {
    _ticker?.cancel();
    _partial = null;
    refresh();
  }

  void update(Completion value) {
    _partial = value;
    if ((run.state.body.isEmpty && value.text.isNotEmpty) ||
        run.state.thinking != _thinking) {
      _ticker?.cancel();
      refresh();
    } else if (_ticker?.isActive != true) {
      _ticker = Timer(const Duration(milliseconds: 50), refresh);
    }
  }

  Future<String> finalize(
    Completion answer, {
    required String question,
    required int budget,
    GugaReplyAudit? audit,
    required Future<String> Function(String prompt) repair,
  }) async {
    _ticker?.cancel();
    _clock?.cancel();
    _partial = answer;
    refresh();
    final modelText = stripGugaUiDecisionMarker(answer.text);
    final stripped = withoutMemoryPayload(modelText);
    _memoryProtocol = stripped.trim() != modelText.trim();
    final protocol = _protocol ?? ReplyProtocol(question);
    final body = protocol.present(stripped, streaming: false);
    if (!active()) throw const AiEndpointException('已停止');
    run.present(body);
    final checked = await checkGugaReply(
      body,
      run: run,
      active: active,
      contextLimit: budget,
      audit: audit,
      renderCheck: (source, state) =>
          _renderErrors[source] ?? renderCheck?.call(source, state),
      plain: protocol.plain,
      request: (prompt) {
        run.stage('正在修复图解');
        publish(run.view);
        return repair(prompt);
      },
    );
    if (!active()) throw const AiEndpointException('已停止');
    run.present(checked);
    return checked;
  }

  void close() {
    _ticker?.cancel();
    _clock?.cancel();
  }
}
