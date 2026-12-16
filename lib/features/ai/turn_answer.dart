import '../../ai_endpoint.dart';
import '../../ai_settings.dart';
import '../workspaces/workspace.dart';
import 'agent.dart';
import 'agent_runtime.dart';
import 'chat_turn.dart';
import 'components/renderer.dart' show gugaCardProtocolPrompt;
import 'context_request.dart';
import 'generative_ui/prompt.dart';
import 'generative_ui/lang/repair.dart';
import 'lesson_topic.dart';
import 'memory/memory_model.dart';
import 'memory/memory_protocol.dart';
import 'memory/memory_recall.dart';
import 'memory/memory_service.dart';
import 'memory/periodic_review.dart';
import 'security/memory_policy.dart';
import 'session.dart';
import 'skills.dart';
import 'turn_decision.dart';
import 'turn_history.dart';
import 'turn_input.dart';
import 'web_search.dart';

/// 正式请求、兼容快照与离线渲染工具共用同一组协议选择。
({String cards, String figures, int? maxTokens}) replyProtocols(
  TurnDecision decision,
  String question, {
  required int budget,
  GugaUiMode mode = GugaUiMode.auto,
}) {
  if (decision.v2) return (cards: '', figures: '', maxTokens: null);
  return (
    cards: gugaCardProtocolPrompt,
    figures: GugaUiPromptBuilder.build(
      question,
      explaining: decision.teaching,
      compact: budget < 8000,
      mode: mode,
    ),
    maxTokens: !decision.teaching && GugaUiPromptBuilder.interactive(question)
        ? 4096
        : null,
  );
}

/// 一次正式回答。只消费本轮授权、历史副本和工具结果，页面只负责交互和展示。
/// 所有后续步骤均使用同一预算、会话与取消信号，不从界面重新取得会话。
class TurnAnswer {
  TurnAnswer({
    required this.approveContext,
    required this.turn,
    required this.endpoint,
    required this.settings,
    required this.term,
    required this.decision,
    required this.history,
    this.previousTopic,
    this.continuedLessonRunId,
    required this.question,
    required this.contextualInput,
    required this.spokenAt,
    required this.policy,
    required this.service,
    this.extraTools = const [],
    this.hasAttachments = false,
  });

  final ChatTurn turn;
  final ApproveContext? approveContext;
  final AiEndpoint endpoint;
  final AiProfiles settings;
  final LocalTerm term;
  final TurnDecision decision;
  final TurnHistory history;
  final LessonTopic? previousTopic;
  final String? continuedLessonRunId;
  final String question;
  final bool contextualInput;
  final DateTime spokenAt;
  final MemoryPolicy policy;
  final MemoryService service;
  final List<AgentTool> extraTools;
  final bool hasAttachments;
  bool get _remote =>
      turn.run.state.toolNames.any((name) => name.startsWith('mcp_'));
  final proposed = <PendingMemoryConfirmation>[];
  final cache = <String, MemoryItem>{};
  final saved = <({MemoryItem item, MemoryItem? previous, bool updated})>[];
  int? usage;
  bool reviewed = false;
  int _savedCount = 0;
  var _recalled = const <MemoryItem>[];
  bool _insufficient = false;

  ChatSession get _session => turn.target;
  bool get _attempted => turn.research?.attempted == true;
  bool get _researched => turn.research?.used == true;
  bool _allowed(MemoryOperation op) =>
      !hasAttachments &&
      !_remote &&
      decision.memory &&
      policy.evaluate(op).isAllowed;

  void _check() {
    if (!turn.active() ||
        term.id != _session.term ||
        policy.activeWorkspaceId != term.id ||
        policy.activeSessionId != _session.id ||
        policy.providerUrl != endpoint.url) {
      throw const AiEndpointException('本轮请求已失效');
    }
  }

  Future<void> _recall(void Function(String) notice) async {
    if (!_allowed(MemoryOperation.autoRecall)) return;
    turn.reply.stage('正在检索记忆');
    final loaded = await service.store.loadDetailed();
    _check();
    if (loaded.readOnlyProtected) notice('记忆库处于只读保护态，已暂停记忆写入');
    final result = recallMemoriesHierarchical(
      loaded.items,
      skill: decision.skill,
      query: question,
      recentContext: history.recent,
      requireRelevanceForUnpinnedUser: true,
      workspaceId: term.id,
      sessionId: _session.id,
    );
    _recalled = result.all;
    turn.run.activity('检索记忆 · ${_recalled.length} 条相关记录');
    for (final m in _recalled) {
      cache[m.id] = m;
    }
    turn.research?.privacy.protectValues(_recalled.map((m) => m.text));
  }

  Future<Completion> _complete() {
    final reply = turn.reply;
    final protocols = replyProtocols(
      decision,
      question,
      budget: settings.effectiveWindow,
      mode: settings.uiMode,
    );
    return turn.run.budget.wait(
      runAgent(
        turn.client,
        endpoint,
        term,
        history.messages,
        budget: settings.effectiveWindow,
        extraTools: extraTools,
        priorMessages: contextualInput || decision.story
            ? null
            : (basis) =>
                  TurnHistory.recall(
                        _session,
                        basis,
                        sceneStart: decision.scene.from,
                      )
                      .where((s) => !TurnInput.containsCredential(settings, s))
                      .toList(),
        hasAttachments: hasAttachments,
        selectedSkill: decision.skill,
        approveContext: approveContext,
        capabilities: policy.capabilities,
        memorySection: _recalled.isEmpty ? '' : formatMemorySection(_recalled),
        memoryProtocol: !decision.v2 && _allowed(MemoryOperation.explicitWrite)
            ? memoryProtocolPrompt(
                autoMemory: _allowed(MemoryOperation.autoWrite),
                nativeMemoryTools: true,
              )
            : '',
        cardProtocol: protocols.cards,
        decision: decision,
        run: turn.run,
        research: turn.research,
        onStage: reply.stage,
        generativeUiProtocol: protocols.figures,
        memoryService: service,
        userText: question,
        spokenAt: spokenAt,
        stillActive: turn.active,
        memoryPolicy: policy,
        sessionId: _session.id,
        onPendingMemoryConfirmation: proposed.add,
        onMemorySaved: (n) => _savedCount += n,
        maxTokens: protocols.maxTokens,
        onTool: (_) {},
        onToolRound: reply.nextRound,
        onLookup: reply.verifiedLookup,
        previousLookup: history.lookup,
        previousTopic: previousTopic,
        onFreeTime: turn.availability.observe,
        update: reply.update,
      ),
    );
  }

  void _checkEvidence(Completion answer) {
    final review = turn.review;
    final refs = turn.research?.sources ?? const <SearchSource>[];
    final badCitation =
        _researched && !WebSearchResult(answer.text, refs).referencesMatch();
    _insufficient =
        review.missing || (_attempted && !_researched) || badCitation;
    if (!_insufficient && !review.needsReview) return;
    // 证据不足时保留本轮实际查询的本机结果。接收外部文本不产生执行权。
    answer.text = [
      if (badCitation)
        '这段回答的引用与本轮检索结果不符，已保留实际取得的来源供核对。'
      else if (review.needsReview)
        review.summary(refs)
      else
        '本轮未取得联网证据，不能据此给出联网结论。',
      if (decision.skill == AiSkill.study || decision.skill == AiSkill.freeTime)
        if (_insufficient || decision.skill != AiSkill.study)
          turn.availability.localReport
        else
          turn.availability.preview(answer.text),
    ].join('\n\n');
  }

  Data _record(String content) {
    final run = turn.run;
    final state = run.state;
    if (_attempted || _remote) {
      final user = _session.messages.last;
      if (_attempted) user['webQuery'] = true;
      if (_remote) user['externalTool'] = true;
      user['excludeFromReview'] = true;
    }
    final message = <String, dynamic>{
      'role': 'assistant',
      'content': content,
      'uiLanguage': decision.uiLanguage.name,
      'runId': run.runId,
      if (_insufficient) 'insufficientEvidence': true,
      if (_attempted || _remote || hasAttachments) 'excludeFromReview': true,
      if (_remote) 'externalTool': true,
      if (_researched) ...{
        'agentSearch': true,
        'webSources': turn.research!.records(content),
        if (_insufficient || turn.review.needsReview)
          'planSources': [
            if (!_insufficient)
              for (final source in turn.research!.sources)
                if (turn.review.accepts(source.uri)) source.uri.toString(),
          ],
      } else if (_attempted)
        'webQuery': true,
      if (decision.teaching ||
          (turn.reply.deliveredLesson &&
              !decision.story &&
              !contextualInput &&
              !_attempted &&
              state.toolNames.isEmpty &&
              decision.skill == AiSkill.free))
        'explanation': true,
      if (decision.story) ...{'story': true, 'excludeFromReview': true},
      if (decision.startsTopic) 'startsTopic': true,
      'tools': state.tools,
      if (state.activities.isNotEmpty) 'activities': state.activities,
      'runMetrics': run.metrics,
      'skill': decision.skill.name,
      if (state.reasoning.isNotEmpty)
        'reasoning': withoutMemoryPayload(
          stripGugaUiDecisionMarker(state.reasoning),
        ),
      if (_recalled.isNotEmpty)
        'memories': [
          for (final item in _recalled)
            {
              'id': item.id,
              'category': item.category.title,
              'type': item.type.name,
              'scope': item.scope.name,
            },
        ],
    };
    _session.messages.add(message);
    return message;
  }

  Future<void> _remember(String text, void Function(String) notice) async {
    if (decision.teaching ||
        _attempted ||
        policy.incognito ||
        !decision.memory) {
      return;
    }
    final explicit = _allowed(MemoryOperation.explicitWrite);
    final auto = _allowed(MemoryOperation.autoWrite);
    if (!explicit && !auto) return;
    final drafts = authorizedMemoryPayloads(
      text,
      userText: question,
      allowAuto: auto,
      workspaceId: term.id,
      spokenAt: spokenAt,
    );
    Future<void> write(MemoryDraft draft, {required bool manual}) async {
      _check();
      final result = await service.store.upsertWithOptions(
        draft,
        sessionId: _session.id,
        canCommit: turn.active,
      );
      _check();
      final item = result.saved;
      if (item == null) return;
      cache[item.id] = item;
      _savedCount++;
      if (manual) {
        saved.add((
          item: item,
          previous: result.previous,
          updated: result.updatedExisting,
        ));
      }
    }

    try {
      if (explicit) {
        for (final d in drafts.manual) {
          await write(d, manual: true);
        }
      }
      if (auto) {
        for (final d in drafts.auto) {
          await write(
            groundedDraft(
              d,
              _session.id,
              quote: evidenceQuote(d.text, question, spokenAt: spokenAt),
              now: spokenAt,
            ),
            manual: false,
          );
        }
      }
    } on Exception {
      _check();
      notice('记忆未能完整保存，已保留回答');
    } on StateError {
      _check();
      notice('记忆库不可写，已保留回答');
    }
  }

  Future<Data> finish({
    required void Function(String) notice,
    required PeriodicMemoryReviewer Function() reviewer,
    required MemoryPolicy? Function() currentPolicy,
  }) async {
    _check();
    await _recall(notice);
    _check();
    final answer = await _complete();
    _check();
    usage = answer.usage;
    _checkEvidence(answer);
    // 正文交付后可能进入记忆提交或辅助请求，先撤销可继续状态。
    if (turn.run.checkpoint != null) {
      await turn.run.beforeDispatch(unsafe: true);
    }
    _check();
    final modelText = stripGugaUiDecisionMarker(answer.text);
    final hadMemory =
        withoutMemoryPayload(modelText).trim() != modelText.trim();
    final budget = turn.run.budget;
    final privateInput =
        decision.story ||
        contextualInput ||
        _remote ||
        _recalled.isNotEmpty ||
        _attempted ||
        turn.review.needsReview ||
        hadMemory;
    final content = await budget.wait(
      turn.reply.finalize(
        answer,
        question: question,
        standalone: decision.startsTopic,
        privateInput: privateInput,
        mode: settings.uiMode,
        budget: settings.effectiveWindow,
        repair: (prompt) => repairUiCompletion(
          turn.client,
          endpoint,
          prompt,
          turn.active,
          budget: budget,
          singleRequest: decision.v2,
          maxTokens: decision.v2
              ? repairOutputLimit(prompt, settings.effectiveWindow)
              : 4096,
        ),
      ),
    );
    _check();
    // v2 只接受走过工具权限和确认队列的写入，不让兼容 JSON 直接落库。
    if (hadMemory && !decision.v2) await _remember(modelText, notice);
    _check();
    final message = _record(
      content.trim().isNotEmpty
          ? content
          : emptyReplyFallback(
              savedCount: _savedCount,
              pendingConfirmations: proposed.length,
              hadMemoryPayload: hadMemory,
            ),
    );
    if (!_attempted &&
        _allowed(MemoryOperation.periodicReview) &&
        reviewer().shouldTrigger(_session, policy)) {
      turn.reply.stage('正在整理记忆');
      final result = await budget.wait(
        reviewer().runIfDue(
          session: _session,
          endpoint: endpoint,
          policy: policy,
          beforeSend: budget.model,
          maxOutput: budget.policy.capped ? 4096 : null,
          currentPolicy: () => turn.active() ? currentPolicy() : null,
        ),
      );
      _check();
      reviewed = result.executed;
      message['runMetrics'] = turn.run.metrics;
    }
    if (_recalled.isNotEmpty && !policy.incognito) {
      try {
        await service.store.recordUsage([
          for (final item in _recalled) item.id,
        ], canCommit: turn.active);
      } on Exception {
        // 使用统计不影响回复或记忆本身。
      } on StateError {
        _check();
      }
    }
    _check();
    if (decision.explanationOnly &&
        !privateInput &&
        !_insufficient &&
        turn.run.state.toolNames.isEmpty &&
        turn.reply.deliveredLesson) {
      _session.lastLessonRunId = decision.startsTopic
          ? turn.run.runId
          : continuedLessonRunId;
    }
    return message;
  }
}
