import 'dart:math' as math;

import '../workspaces/workspace.dart';
import 'answer.dart' show fences;
import 'generative_ui/replay.dart';
import 'components/availability_binding.dart';
import 'components/card_model.dart';
import 'components/card_state.dart';
import 'generative_ui/figure_context.dart';
import 'generative_ui/lang/guga_lang.dart' show GugaFigureSummary;
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/state.dart';
import 'research.dart' show SearchPrivacy;
import 'security/repair_privacy.dart';
import 'memory/memory_filter.dart' show containsForbiddenMemory;
import 'session.dart';
import 'turn_decision.dart';
import 'turn_shape.dart';

/// 对话、控件追问和记忆召回使用同一个历史起点。本轮只改请求副本。
class TurnHistory {
  TurnHistory._(this.messages, this.recent, this.lookup, bool hasFigures)
    : figurePrivacy = hasFigures
          ? FigureHistoryPrivacy(messages.take(messages.length - 1))
          : null;

  final List<Data> messages;
  final List<String> recent;
  final LookupAnchor? lookup;
  final FigureHistoryPrivacy? figurePrivacy;

  static TurnHistory prepare({
    required ChatSession session,
    required TurnDecision decision,
    required LocalTerm term,
    required String question,
    required Object content,
    required bool contextualInput,
    required GugaUiStateRegistry figures,
    required CardStateStore? Function() cards,
    required bool allowAvailability,
    bool Function(Data)? memoryAllowed,
    SearchPrivacy? privacy,
    Set<String> credentials = const {},
  }) {
    bool visible(int i) => session.inHistory(i, memoryAllowed: memoryAllowed);
    final continuation = TurnShape.refersBack(question);
    final lesson =
        decision.startsTopic ||
            decision.repeatedSubject ||
            continuation && !decision.story
        ? session.lessonStart(newTopic: decision.startsTopic)
        : null;
    final scene = decision.scene.from;
    final start = lesson == null ? scene : math.max(lesson, scene ?? 0);
    final from = math.max(start ?? session.compactedTo, session.compactedTo);
    final original = session.messages;
    final protected = privacy ?? SearchPrivacy();
    final recent = <String>[];
    final same = !decision.story && !contextualInput && term.id == session.term;
    final allow =
        same && !decision.noTools && !TurnShape.switchesTopic(question);
    final edit =
        allow && !decision.startsTopic && FigureEdit.requested(question);
    // 题名推断只截断普通历史。若有真实操作，沿原场景回找一帧并核对保护值，
    // 不放宽记忆召回、源码取回或其他历史的边界。
    final figureFrom = decision.startsTopic && allow && figures.hasControlFrames
        ? math.max(scene ?? 0, session.historyFrom)
        : from;
    for (var i = original.length - 1; i >= figureFrom; i--) {
      final m = original[i];
      if (m['role'] != 'user' || !ChatSession.inConversation(m)) continue;
      final body = m['content'];
      if (body is! String) continue;
      if (ChatSession.privateInput(m)) {
        protected.protectText(body);
        continue;
      }
      if (decision.memory &&
          i >= from &&
          recent.length < 4 &&
          continuation &&
          i < original.length - 1 &&
          visible(i)) {
        recent.add(body);
      }
    }
    final eligible = <({String text, List<HistoryFigure> figures})>[];
    ({HistoryFigure figure, GugaFigureSummary frame})? live;
    for (var i = original.length - 2; allow && i > figureFrom; i -= 2) {
      final a = original[i], q = original[i - 1];
      if (a['role'] != 'assistant' ||
          q['role'] != 'user' ||
          !visible(i) ||
          !visible(i - 1) ||
          ChatSession.privateInput(q) ||
          a['story'] == true ||
          a['status'] != null) {
        break;
      }
      final body = a['content'];
      if (body is! String) break;
      final blocks = HistoryFigure.inMessage(a);
      if (blocks.isNotEmpty) {
        if (eligible.isEmpty) {
          final scope = GugaUiStateRegistry.scopeKey(
            workspaceId: term.id,
            sessionId: session.id,
            messageId: a['runId'] as String? ?? 'm$i',
            cardId: 'guga',
          );
          final event = figures.latestFrame(scope, [
            for (final f in blocks) f.block.source,
          ]);
          if (event != null) {
            live = (figure: blocks[event.index], frame: event.frame);
          }
        }
        eligible.add((text: body, figures: blocks));
        // 新图即使未操作也会截断上一张图的读数。只有明确编辑才继续定位旧图。
        if (!edit) break;
      }
      if (a['startsTopic'] == true ||
          a['tools'] is List && (a['tools'] as List).isNotEmpty ||
          body.contains('```guga-ui') ||
          body.contains('```guga-card') ||
          body.contains('```guga-failure')) {
        break;
      }
    }
    final source = edit ? _target(question, eligible) : null;
    var hasFigures = false;
    bool permits(String value) {
      hasFigures = true;
      return same &&
          RepairPrivacy.permitsFigure(
            value,
            credentials: credentials,
            protected: protected,
          );
    }

    final rows = session.outbound(
      memoryAllowed: memoryAllowed,
      start: start != null && start >= from ? start : null,
      live: decision.startsTopic || source != null ? null : live,
      source: source,
      permits: permits,
    );
    if (decision.startsTopic && live != null) {
      final summary = live.figure.checkedSummary(
        current: live.frame,
        permits: permits,
      );
      if (summary != null) {
        rows.insert(0, {'role': 'assistant', 'content': summary});
      }
    }
    rows.last['content'] = content;
    if (!same) {
      return TurnHistory._(rows, recent, null, hasFigures);
    }

    // 旧 JSONL 和空档筛选继续沿用原来的追问条件。
    // 每跨过一轮先检查原始问答是否均被保留，故请求中的对应下标不会错位。
    final followControls = continuation && !decision.noTools;
    int cursor = rows.length - 2;
    for (
      int i = original.length - 2;
      i > from && cursor > 0;
      i -= 2, cursor -= 2
    ) {
      final a = original[i], q = original[i - 1];
      if (a['role'] != 'assistant' ||
          q['role'] != 'user' ||
          !visible(i) ||
          !visible(i - 1) ||
          ChatSession.privateInput(q) ||
          a['story'] == true ||
          a['status'] != null) {
        break;
      }
      final body = a['content'];
      if (body is! String) break;
      if (HistoryFigure.inMessage(a).isNotEmpty) break;
      if (body.contains('```guga-ui')) {
        if (!continuation || decision.noTools) break;
        final anchors = <LookupAnchor>[];
        String scope(int block) => GugaUiStateRegistry.scopeKey(
          workspaceId: term.id,
          sessionId: session.id,
          messageId: 'm$i',
          cardId: 'ui$block',
        );
        rows[cursor]['content'] = figureContext(
          body,
          figures: const [],
          onLookup: anchors.add,
          current: (block) => figures.currentNumbers(scope(block)),
          displayedMetric: (block, doc, id) =>
              figures.displayedMetric(scope(block), doc, id),
          vectorLabels: (block, doc, id) =>
              figures.vectorLabels(scope(block), doc, id),
        );
        final anchor = anchors.length == 1
            ? anchors.single.followUp(question)
            : null;
        return TurnHistory._(rows, recent, anchor, hasFigures);
      }
      if (i == original.length - 2 &&
          allowAvailability &&
          decision.schedule &&
          decision.readTools.contains('find_free_time') &&
          a['runId'] is String &&
          body.contains('```guga-card') &&
          _selection.hasMatch(question)) {
        final cleaned = rows[cursor]['content'] as String;
        rows[cursor]['content'] = cleaned.replaceAllMapped(fences, (m) {
          if (m[1]?.trim() != 'guga-card' ||
              availabilityRequest('guga-card', m[2]!) == null) {
            return m[0]!;
          }
          final spec = parseGugaCard(m[2]!, term);
          if (spec is! FreeTimeCardSpec) return m[0]!;
          final summary = cards()?.availabilitySummary(
            spec,
            workspaceId: term.id,
            sessionId: session.id,
            messageId: a['runId'] as String,
          );
          return summary == null ? m[0]! : '空档筛选状态（仅供参考，未授权写入）$summary';
        });
        break;
      }
      // 连续的纯文字追问即使没有「讲解」标记，也能衔接最近一张图。
      final tools = a['tools'];
      final plainFollowUp =
          followControls &&
          !isReadOnlyReplay(a) &&
          (tools == null || tools is List && tools.isEmpty) &&
          !body.contains('```') &&
          !body.contains('~~~');
      if ((tools is List && tools.isNotEmpty) ||
          (!plainFollowUp && a['explanation'] != true) ||
          a['startsTopic'] == true ||
          !continuation ||
          q['content'] is! String ||
          !TurnShape.refersBack(q['content'] as String)) {
        break;
      }
    }
    return TurnHistory._(rows, recent, null, hasFigures);
  }

  // 图号在当前可见话题中按时间正序计数。标题、图号和指代必须指向同一块。
  static HistoryFigure? _target(
    String question,
    List<({String text, List<HistoryFigure> figures})> replies,
  ) {
    if (replies.isEmpty) return null;
    final all = replies.reversed.expand((r) => r.figures).toList();
    final matches = <HistoryFigure>{};
    for (final quote in FigureEdit.quote.allMatches(question)) {
      final line = quote[1]!.trim();
      if (line.length < 4) return null;
      final reply = replies.where((r) {
        final b = r.figures.first.block;
        return r.figures.length == 1 &&
            [
              r.text.substring(0, b.start),
              r.text.substring(b.end),
            ].any((s) => s.split('\n').any((l) => l.trim() == line));
      }).singleOrNull;
      if (reply == null) return null;
      matches.add(reply.figures.single);
    }
    for (final m in FigureEdit.number.allMatches(question)) {
      final n = FigureEdit.ordinal(m);
      if (n < 1 || n > all.length) return null;
      matches.add(all[n - 1]);
    }
    for (final f in all) {
      final title = f.initial?.title ?? '';
      if (title.length >= 2 &&
          !title.endsWith('…') &&
          question.contains(title)) {
        matches.add(f);
      }
    }
    if (FigureEdit.adjacent.hasMatch(question)) {
      if (replies.first.figures.length != 1) return null;
      matches.add(replies.first.figures.single);
    }
    return matches.singleOrNull;
  }

  /// 仅在用户批准单次历史回查后执行。不得跨会话、跨场景，不能进入摘要之前的原文。
  static List<String> recall(
    ChatSession session,
    String basis, {
    required int? sceneStart,
    void Function(String, bool Function())? onSource,
  }) {
    final key = basis.toLowerCase().trim();
    if (key.length < 2 || key.length > 80) return const [];
    final rows = session.messages;
    final found = <String>[];
    final from = math.max(session.historyFrom, sceneStart ?? 0);
    for (var i = rows.length - 2; i >= from && found.length < 3; i--) {
      final m = rows[i];
      if (m['role'] != 'user' ||
          !session.inHistory(i) ||
          !ChatSession.inConversation(m) ||
          ChatSession.privateInput(m) ||
          m['scene'] != null) {
        continue;
      }
      final text = m['content'];
      if (text is! String ||
          !text.toLowerCase().contains(key) ||
          containsForbiddenMemory(text) ||
          text.contains('```')) {
        continue;
      }
      if (!found.contains(text)) {
        found.add(text);
        onSource?.call(
          text,
          () =>
              i >= session.historyFrom &&
              identical(session.messages.elementAtOrNull(i), m) &&
              m['role'] == 'user' &&
              m['content'] == text &&
              !ChatSession.privateInput(m) &&
              m['scene'] == null &&
              session.inHistory(i),
        );
      }
    }
    return found.reversed.toList();
  }

  static final _selection = RegExp('刚选|选中|所选|我选|筛选|[这那](一?[段天]|个时[间段])');
}
