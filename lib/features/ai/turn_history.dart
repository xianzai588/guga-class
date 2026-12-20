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
import 'history_lookup.dart';
import 'research.dart' show SearchPrivacy;
import 'security/repair_privacy.dart';
import 'session.dart';
import 'turn_decision.dart';
import 'turn_shape.dart';

/// 对话、控件追问和记忆召回使用同一个历史起点。本轮只改请求副本。
class TurnHistory {
  TurnHistory._(
    this.messages,
    this.recent,
    this.lookup,
    bool hasFigures, [
    this.edit,
  ]) : figurePrivacy = hasFigures
           ? FigureHistoryPrivacy(messages.take(messages.length - 1))
           : null;

  final List<Data> messages;
  final List<String> recent;
  final LookupAnchor? lookup;
  final FigureHistoryPrivacy? figurePrivacy;
  final FigureEditTarget? edit;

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
            decision.followsFigure ||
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
    final hasFrames = allow && figures.hasControlFrames;
    final figureFrom = decision.startsTopic && hasFrames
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
    final eligible = <_FigureReply>[];
    String scope(int i) => GugaUiStateRegistry.scopeKey(
      workspaceId: term.id,
      sessionId: session.id,
      messageId: original[i]['runId'] as String? ?? 'm$i',
      cardId: 'guga',
    );
    ({HistoryFigure figure, GugaFigureSummary frame})? live;
    // 无交互的普通对话只在 outbound 中投影摘要，不再倒查原件或构建帧索引。
    final locate = edit || allow && decision.followsFigure || hasFrames;
    for (var i = original.length - 2; locate && i > figureFrom; i -= 2) {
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
        eligible.add((
          index: i,
          text: body,
          date: edit ? historyDate(q['sentAt']) : null,
          figures: blocks,
        ));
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
    final immediate = eligible.firstOrNull;
    final only = immediate?.figures.singleOrNull;
    final explicit = edit
        ? _target(
            question,
            eligible,
            historyDate(original.last['sentAt']) ?? schoolToday(),
          )
        : null;
    final source =
        explicit ??
        (decision.followsFigure &&
                immediate?.index == original.length - 2 &&
                only?.initial != null
            ? only
            : null);
    final reply = source == null
        ? null
        : eligible.firstWhere((r) => r.figures.contains(source));
    if (hasFrames && source != null && reply != null) {
      final frame = figures.controlFrame(
        '${scope(reply.index)}/${source.index}',
        source.block.source,
      );
      if (frame != null) live = (figure: source, frame: frame);
    } else if (hasFrames && immediate != null) {
      // 普通追问（含未定位到原件的提问）保持原来的最近操作帧投影。
      final event = figures.latestFrame(scope(immediate.index), [
        for (final f in immediate.figures) f.block.source,
      ]);
      if (event != null) {
        live = (figure: immediate.figures[event.index], frame: event.frame);
      }
    }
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
      live: decision.startsTopic ? null : live,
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
    FigureEditTarget? target;
    if (source != null && reply != null && source.initial != null) {
      final i = reply.index;
      final q = original[i - 1], a = original[i];
      final stamp = q['sentAt'],
          input = q['content'],
          run = a['runId'],
          version = a['uiLanguage'];
      // 从目标到当前问题的问答已逐项通过 visible，出站过滤不会改变这段的相对下标。
      final row = rows[rows.length - (original.length - i)]['content'];
      final b = source.block;
      if (row is String && row.contains(reply.text.substring(b.start, b.end))) {
        target = FigureEditTarget(
          b.source,
          () =>
              identical(session.messages.elementAtOrNull(i - 1), q) &&
              identical(session.messages.elementAtOrNull(i), a) &&
              q['sentAt'] == stamp &&
              q['content'] == input &&
              a['content'] == reply.text &&
              a['runId'] == run &&
              a['uiLanguage'] == version &&
              visible(i - 1) &&
              visible(i),
          historyContent: row,
        );
      }
    }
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
    return TurnHistory._(rows, recent, null, hasFigures, target);
  }

  // 图号在当前可见话题中按时间正序计数。标题、图号和指代必须指向同一块。
  static HistoryFigure? _target(
    String question,
    List<_FigureReply> replies,
    DateTime today,
  ) {
    if (replies.isEmpty) return null;
    final all = replies.reversed.expand((r) => r.figures).toList();
    final range = figureDates(question, today);
    final candidates = replies
        .where((r) => withinDates(r.date, range))
        .expand((r) => r.figures)
        .toSet();
    var specified = range != null;
    for (final quote in FigureEdit.quote.allMatches(question)) {
      final line = quote[1]!.trim();
      if (line.length < 4) return null;
      final matches = replies.where((r) {
        final b = r.figures.first.block;
        return r.figures.length == 1 &&
            [
              r.text.substring(0, b.start),
              r.text.substring(b.end),
            ].any((s) => s.split('\n').any((l) => l.trim() == line));
      });
      candidates.retainAll(matches.map((r) => r.figures.single));
      specified = true;
    }
    for (final m in FigureEdit.number.allMatches(question)) {
      final n = FigureEdit.ordinal(m);
      if (n < 1 || n > all.length) return null;
      candidates.retainAll([all[n - 1]]);
      specified = true;
    }
    final titles = all.map((f) => f.initial?.title ?? '').toSet();
    for (final title in titles) {
      if (title.length < 2 ||
          title.endsWith('…') ||
          !question.contains(title)) {
        continue;
      }
      candidates.retainWhere((f) => f.initial?.title == title);
      specified = true;
    }
    if (specified) return candidates.singleOrNull;
    return FigureEdit.adjacent.hasMatch(question)
        ? replies.first.figures.singleOrNull
        : null;
  }

  static final _selection = RegExp('刚选|选中|所选|我选|筛选|[这那](一?[段天]|个时[间段])');
}

typedef _FigureReply = ({
  int index,
  String text,
  DateTime? date,
  List<HistoryFigure> figures,
});
