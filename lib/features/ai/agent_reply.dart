import 'dart:async';

import '../../ai_endpoint.dart';
import '../workspaces/workspace.dart' show UiLanguage;
import 'agent_run.dart';
import 'completion.dart';
import 'components/availability_binding.dart';
import 'decision_diagnostics.dart';
import 'generative_ui/figure_blocks.dart';
import 'generative_ui/inline_reply.dart';
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/lang/repair.dart';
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
  String? Function(String source)? renderCheck;
  final _renderErrors = <String, String>{};
  void recordRenderError(String source, String message) {
    if (_v2 && active()) _renderErrors[source] = message;
  }

  String _stage = '正在准备';
  Timer? _ticker, _clock;
  Completion? _partial;
  bool _thinking = false;
  InlineUiReply? _inline;
  bool _v2 = false;
  UiLanguage get uiLanguage => _v2 ? UiLanguage.v2 : UiLanguage.legacy;
  LookupAnchor? _computed;
  LookupAnchor? _previous;
  bool _ambiguous = false;
  bool deliveredLesson = false;
  bool get hasFigure => _inline?.hasFigure ?? false;
  // 只有原生组件挂有操作区的定位锚点，静态插图随正文滚动。
  bool get hasFigureAnchor => _inline?.hasNativeFigure ?? false;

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
    bool v2 = false,
  }) {
    _v2 = v2;
    if (v2) {
      _inline = null;
      return;
    }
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
    final raw = beforeToolProtocol(_partial?.text ?? '');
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
    GugaReplyAudit? audit,
    required Future<String> Function(String prompt) repair,
  }) async {
    _ticker?.cancel();
    _clock?.cancel();
    _partial = answer;
    refresh();
    final modelText = stripGugaUiDecisionMarker(answer.text);
    final stripped = withoutMemoryPayload(modelText);
    final isolated =
        !privateInput &&
        stripped.trim() == modelText.trim() &&
        !_ambiguous &&
        run.state.toolNames.every(
          const {'lookup_trace', 'calculate', 'describe_numbers'}.contains,
        );
    if (_v2) {
      if (!active()) throw const AiEndpointException('已停止');
      run.present(stripped);
      final checked = await checkGugaReply(
        stripped,
        run: run,
        active: active,
        contextLimit: budget,
        audit: audit,
        renderCheck: (source) =>
            _renderErrors[source] ?? renderCheck?.call(source),
        allowRepair: isolated,
        request: (prompt) {
          run.diagnostics?.repairRequest(prompt);
          run.stage('正在修复图解');
          publish(run.view);
          return repair(prompt);
        },
      );
      if (!active()) throw const AiEndpointException('已停止');
      run.present(checked);
      return checked;
    }
    final inline = _inline!;
    var assembled = inline.present(
      stripped,
      streaming: false,
      separateDrafts: true,
    );
    var followups = inline.followups;
    final candidate = hasGugaUiDecisionMarker(answer.text);
    final verified = _ambiguous ? null : _computed;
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
          (stripped.trim() == assembled.trim() || inline.hasFigure) &&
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
          if (review.extend) {
            final first = assembled.trimLeft().startsWith('```');
            assembled = first
                ? '$proposed\n\n$assembled'
                : '$assembled\n\n$proposed';
          } else {
            assembled = inline.present(proposed, streaming: false);
          }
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
    final missingControl =
        inline.allowFigures &&
        inline.explaining &&
        !inline.hasInteraction &&
        GugaUiPromptBuilder.requiresInteractivity(question);
    final replaceStatic =
        supplement && missingControl && inline.hasNativeFigure;
    final canSupplement =
        supplement && (!inline.hasNativeFigure || replaceStatic);
    // 仅从正文重建，失败保留已核对的静态视图并明确说明缺少联动。
    final input = replaceStatic
        ? assembled.replaceAllMapped(
            replyBlocks,
            (m) => m[1]!.trim().toLowerCase() == 'guga-ui' ? uiFallback : m[0]!,
          )
        : assembled;
    run.diagnostics?.skipped = !inline.allowFigures
        ? SupplementReason.declined
        : privateInput
        ? SupplementReason.privateInput
        : !isolated
        ? SupplementReason.tools
        : !canSupplement
        ? SupplementReason.notNeeded
        : SupplementReason.missingEvidence;
    var cleaned = await normalizeUiAnswer(
      input,
      diagnostics: run.diagnostics,
      candidate: candidate,
      stableBlocks: inline.compiledBlocks,
      mode: mode,
      userIntent: question,
      supplementMode: canSupplement ? mode : null,
      verifiedLookup: verified ?? _previous,
      compact: budget < 8000,
      active: active,
      repair:
          attempted ||
              replaceStatic ||
              request != null ||
              !isolated ||
              run.state.toolNames.any((t) => t != 'lookup_trace')
          ? null
          : revise,
    );
    if (!active()) throw const AiEndpointException('已停止');
    final rebuilt = canSupplement && uiBody(cleaned) != null;
    if (replaceStatic && !rebuilt) cleaned = assembled;
    if (!attempted &&
        !rebuilt &&
        missingControl &&
        (cleaned.contains(uiFallback) || !inline.hasFigure) &&
        isolated &&
        run.state.toolNames.isEmpty &&
        !inline.allowBusinessCards &&
        inline.lookup == null &&
        _previous == null &&
        (standalone ?? TurnShape.startsTopic(question))) {
      // 静态配图无法满足用户明确要求的调参操作。只用正文就地核对主题，
      // 不对外发送旧图。修订若不合格，cleaned 中的有效图和原文仍然保留。
      final original = cleaned
          .replaceAllMapped(
            replyBlocks,
            (m) => const {'guga-ui', 'svg'}.contains(m[1]!.trim().toLowerCase())
                ? '\n'
                : m[0]!,
          )
          .replaceAll(uiFallback, '')
          .trim();
      final retry = ReplyReview.parameterRevision(question, original);
      if (retry != null) {
        run.diagnostics?.supplement = SupplementKind.repair;
        run.diagnostics?.review = ReviewResult.kept;
        try {
          final replacement = (await revise(retry, lesson: true)).trim();
          if (active() && ReplyReview.acceptsPanel(replacement, original)) {
            final reviewed = InlineUiReply(
              basic: inline.basic,
              allowFigures: true,
              explaining: true,
              question: question,
            );
            final result = reviewed.present(replacement, streaming: false);
            if (reviewed.hasInteraction &&
                reviewed.hasNativeFigure &&
                !result.contains(uiFallback) &&
                uiBody(result) != null) {
              cleaned = result;
              _inline = reviewed;
              followups = null;
              deliveredLesson = true;
              run.diagnostics?.delivery = Delivery.lesson;
              run.diagnostics?.review = ReviewResult.revised;
              run.diagnostics?.skipped = null;
            }
          }
        } on Exception {
          // 语法、协议、网络失败均保留首轮讲解。
        }
        if (!active() || !run.budget.active) {
          throw const AiEndpointException('已停止');
        }
      }
    }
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
    final native = uiBody(cleaned) != null;
    final rejectedDiagram =
        inline.attemptedSvg &&
        !inline.hasFigure &&
        inline.allowFigures &&
        GugaUiPromptBuilder.explicitlyVisual(question);
    if ((missingControl && !(_inline?.hasInteraction ?? false) ||
            rejectedDiagram) &&
        !rebuilt &&
        !cleaned.contains(uiFallback)) {
      cleaned = '$cleaned\n\n$uiFallback';
    }
    if (inline.explaining && inline.allowFigures) {
      cleaned = resolveMissingFigureLeads(
        cleaned,
        discarded:
            !privateInput &&
            !native &&
            !inline.hasStaticDiagram &&
            (inline.attemptedSvg || assembled.contains(uiFallback)),
      );
    }
    if (inline.explaining && cleaned.isEmpty) {
      throw const AiEndpointException('模型没有返回有效讲解，请重试');
    }
    final hasVisual = native || inline.hasStaticDiagram;
    run.diagnostics?.delivered = hasVisual;
    if (hasVisual && isolated && !inline.allowBusinessCards) {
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
