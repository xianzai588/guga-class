import 'dart:async';

import '../../ai_endpoint.dart';
import 'agent_run.dart';
import 'completion.dart';
import 'components/availability_binding.dart';
import 'decision_diagnostics.dart';
import 'generative_ui/inline_reply.dart';
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/prompt.dart';
import 'generative_ui/repair.dart';
import 'generative_ui/teaching_evidence.dart';
import 'memory/memory_protocol.dart';
import 'reply_review.dart';
import 'session.dart' show estimateTokens;
import 'turn_shape.dart';

/// 一次请求的展示生命周期。流式正文、工具中间轮和最终校验共用同一个解析器。
/// 不依赖页面控件，不读取课表、历史、密钥或附件。
class AgentReply {
  AgentReply({required this.run, required this.active, required this.publish});

  final AgentRun run;
  final bool Function() active;
  final void Function(AgentRunView view) publish;
  bool Function()? withhold;
  String _stage = '正在准备';
  Timer? _ticker, _clock;
  Completion? _partial;
  bool _thinking = false;
  InlineUiReply? _inline;
  LookupAnchor? _computed;
  LookupAnchor? _previous;
  bool _ambiguous = false;
  bool deliveredLesson = false;
  bool get hasFigure => _inline?.hasFigure ?? false;

  void start() {
    run.start();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (run.state.body.isEmpty) refresh();
    });
  }

  void configure({
    required String question,
    required bool explaining,
    required bool basic,
    AvailabilityBinding? availability,
    bool allowBusinessCards = false,
    bool narrative = false,
  }) {
    _inline = InlineUiReply(
      basic: basic,
      availability: availability,
      diagnostics: run.diagnostics,
      question: question,
      allowBusinessCards: allowBusinessCards,
      allowFigures: !narrative && !GugaUiPromptBuilder.declined(question),
      explaining: explaining,
      lookup: LookupAnchor.fromTask(question),
    );
  }

  void verifiedLookup(LookupAnchor anchor) {
    if (_computed != null && !_computed!.same(anchor)) _ambiguous = true;
    _computed = anchor;
    if (!_ambiguous) _inline?.lookup ??= anchor;
  }

  void followUp(LookupAnchor? anchor) {
    if (anchor == null || _inline?.lookup != null) return;
    _previous = anchor;
    _inline?.lookup = anchor;
  }

  String get visible {
    if (withhold?.call() == true) return '';
    final raw = _partial?.text ?? '';
    if (_partial?.calls.isNotEmpty == true ||
        RegExp(r'^\s*(?:\x60{3}(?:json)?\s*)?\{\s*"tool"\s*:').hasMatch(raw)) {
      return '';
    }
    final text = stripStreamingMemoryProtocol(
      stripGugaUiDecisionMarker(raw, streaming: true),
    );
    return _inline?.present(text, streaming: true) ?? text;
  }

  void refresh() {
    if (!active() || run.state.ended) return;
    final body = visible;
    _thinking = run.state.thinking;
    run.stage(
      _inline?.composing == true
          ? '正在绘制图解'
          : body.isNotEmpty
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
    required bool privateInput,
    required GugaUiMode mode,
    required int budget,
    bool? standalone,
    required Future<String> Function(String prompt) repair,
  }) async {
    _ticker?.cancel();
    _clock?.cancel();
    _partial = answer;
    refresh();
    final inline = _inline!;
    final modelText = stripGugaUiDecisionMarker(answer.text);
    final stripped = withoutMemoryPayload(modelText);
    var assembled = inline.present(
      stripped,
      streaming: false,
      separateDrafts: true,
    );
    final followups = inline.followups;
    final candidate = hasGugaUiDecisionMarker(answer.text);
    final verified = _ambiguous ? null : _computed;
    final isolated =
        !privateInput &&
        stripped.trim() == modelText.trim() &&
        !_ambiguous &&
        run.state.toolNames.every(
          const {'lookup_trace', 'calculate', 'describe_numbers'}.contains,
        );
    // 讲解修订和图解修复共享一次机会。取消、预算、隐私与工具边界共用同一判断。
    var attempted = false;
    Future<String> revise(String prompt, {bool lesson = false}) async {
      if (attempted ||
          !active() ||
          !run.budget.active ||
          estimateTokens(prompt) + 512 > budget) {
        run.diagnostics?.skipped = active() && run.budget.active
            ? SupplementReason.budget
            : SupplementReason.inactive;
        return '';
      }
      attempted = true;
      run.diagnostics?.repairRequest(prompt);
      run.stage(lesson ? '正在补充讲解' : '正在核对图解');
      run.activity(lesson ? '请求补充讲解' : '请求图解校验与修复');
      publish(run.view);
      return repair(prompt);
    }

    final review = ReplyReview.assess(
      question: question,
      answer: assembled,
      lesson: inline.explaining,
      standalone: standalone ?? TurnShape.startsTopic(question),
      isolated:
          isolated &&
          inline.allowFigures &&
          run.state.toolNames.isEmpty &&
          !candidate &&
          stripped.trim() == assembled.trim() &&
          inline.lookup == null,
      hasFigure: inline.hasFigure,
    );
    var delivery = review.delivery;
    final request = review.revisionRequest;
    if (request != null) {
      run.diagnostics?.review = ReviewResult.kept;
      try {
        final proposed = (await revise(request, lesson: true)).trim();
        if (!attempted) run.diagnostics?.review = ReviewResult.limited;
        if (active() && review.accepts(proposed)) {
          assembled = inline.present(proposed, streaming: false);
          delivery = Delivery.lesson;
          run.diagnostics?.review = ReviewResult.revised;
        }
      } on Exception {
        // 保留首轮原文。停止或切换会话后，下面的检查阻止继续执行。
      }
      if (!active() || !run.budget.active) {
        throw const AiEndpointException('已停止');
      }
    }
    deliveredLesson =
        delivery == Delivery.lesson ||
        (inline.explaining && delivery != Delivery.clarification);
    run.diagnostics?.delivery = delivery;
    // 教学也能使用本轮可验证的关系。是否能补由证据和用户限制决定，不能只按题名生成。
    final supplement =
        isolated &&
        inline.allowFigures &&
        (inline.explaining ||
            GugaUiPromptBuilder.explicitlyVisual(question) ||
            inline.lookup != null ||
            candidate ||
            verified != null ||
            GugaUiPromptBuilder.isVisualAnswer(stripped) ||
            TeachingEvidence.hasStructure(question) ||
            TeachingEvidence.hasStructure(assembled));
    run.diagnostics?.skipped = !inline.allowFigures
        ? SupplementReason.declined
        : privateInput
        ? SupplementReason.privateInput
        : !isolated
        ? SupplementReason.tools
        : !supplement || inline.hasFigure
        ? SupplementReason.notNeeded
        : SupplementReason.missingEvidence;
    var cleaned = await normalizeUiAnswer(
      assembled,
      diagnostics: run.diagnostics,
      candidate: candidate,
      stableBlocks: inline.compiledBlocks,
      mode: mode,
      userIntent: question,
      supplementMode: supplement ? mode : null,
      verifiedLookup: verified ?? _previous,
      compact: budget < 8000,
      active: active,
      repair:
          attempted ||
              request != null ||
              !isolated ||
              run.state.toolNames.any((t) => t != 'lookup_trace')
          ? null
          : revise,
    );
    if (!active()) throw const AiEndpointException('已停止');
    // 可选插图失败不打断本来完整的讲解。明确要图或没有正文时仍告知失败。
    if (inline.explaining &&
        cleaned.contains(uiFallback) &&
        !GugaUiPromptBuilder.explicitlyVisual(question) &&
        !GugaUiPromptBuilder.requiresInteractivity(question) &&
        uiBody(cleaned) == null) {
      final prose = cleaned
          .replaceAll(uiFallback, '')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim();
      if (prose.isNotEmpty) cleaned = prose;
    }
    if (inline.explaining && cleaned.isEmpty) {
      throw const AiEndpointException('模型没有返回有效讲解，请重试');
    }
    run.diagnostics?.delivered = uiBody(cleaned) != null;
    if (uiBody(cleaned) != null && isolated && !inline.allowBusinessCards) {
      deliveredLesson = true;
    }
    if (followups != null &&
        cleaned.trim().isNotEmpty &&
        cleaned.trim() != uiFallback) {
      cleaned = '${cleaned.trimRight()}\n\n$followups';
    }
    run.present(cleaned);
    return cleaned;
  }

  void close() {
    _ticker?.cancel();
    _clock?.cancel();
  }
}
