import 'dart:math' as math;

import '../workspaces/workspace.dart';
import 'answer.dart' show fences;
import 'components/availability_binding.dart';
import 'components/card_model.dart';
import 'components/card_state.dart';
import 'generative_ui/figure_context.dart';
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/state.dart';
import 'research.dart' show SearchPrivacy;
import 'session.dart';
import 'turn_decision.dart';
import 'turn_shape.dart';

/// 对话、控件追问和记忆召回使用同一个历史起点。本轮只改请求副本。
class TurnHistory {
  TurnHistory._(this.messages, this.recent, this.lookup);

  final List<Data> messages;
  final List<String> recent;
  final LookupAnchor? lookup;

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
    SearchPrivacy? privacy,
  }) {
    final lesson = decision.teaching
        ? session.lessonStart(newTopic: decision.startsTopic)
        : null;
    final scene = decision.scene.from;
    final start = lesson == null ? scene : math.max(lesson, scene ?? 0);
    final from = math.max(start ?? session.boundary, session.boundary);
    final rows = session.contextFrom(
      start != null && start >= from ? start : null,
    );
    final original = session.messages;
    final recent = <String>[];
    for (var i = original.length - 1; i >= from; i--) {
      final m = original[i];
      if (m['role'] != 'user' || !ChatSession.inConversation(m)) continue;
      final body = m['content'];
      if (body is! String) continue;
      if (_private(m)) {
        privacy?.protectText(body);
        continue;
      }
      if (decision.memory && recent.length < 4) recent.add(body);
      if (privacy == null && (!decision.memory || recent.length >= 4)) break;
    }
    rows.last['content'] = content;
    if (decision.story || contextualInput || term.id != session.term) {
      return TurnHistory._(rows, recent, null);
    }

    // 只穿过连续的、同一话题的追问。遇到其他操作、不同来源或一张新图即停止。
    // 每跨过一轮先检查原始问答是否均被保留，故请求中的对应下标不会错位。
    int cursor = rows.length - 2;
    for (
      int i = original.length - 2;
      i > from && cursor > 0;
      i -= 2, cursor -= 2
    ) {
      final a = original[i], q = original[i - 1];
      if (a['role'] != 'assistant' ||
          q['role'] != 'user' ||
          !ChatSession.inConversation(a) ||
          !ChatSession.inConversation(q) ||
          _private(q) ||
          a['story'] == true ||
          a['status'] != null) {
        break;
      }
      final body = a['content'];
      if (body is! String) break;
      if (body.contains('```guga-ui')) {
        final anchors = <LookupAnchor>[];
        String scope(int block) => GugaUiStateRegistry.scopeKey(
          workspaceId: term.id,
          sessionId: session.id,
          messageId: 'm$i',
          cardId: 'ui$block',
        );
        rows[cursor]['content'] = figureContext(
          body,
          onLookup: anchors.add,
          current: (block) => figures.currentNumbers(scope(block)),
          vectorLabels: (block, doc, id) =>
              figures.vectorLabels(scope(block), doc, id),
        );
        final anchor = anchors.length == 1
            ? anchors.single.followUp(question)
            : null;
        return TurnHistory._(rows, recent, anchor);
      }
      if (i == original.length - 2 &&
          !decision.teaching &&
          allowAvailability &&
          a['runId'] is String &&
          body.contains('```guga-card') &&
          _selection.hasMatch(question)) {
        rows[cursor]['content'] = body.replaceAllMapped(fences, (m) {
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
      if (a['explanation'] != true ||
          a['startsTopic'] == true ||
          !TurnShape.refersBack(question) ||
          q['content'] is! String ||
          !TurnShape.refersBack(q['content'] as String)) {
        break;
      }
    }
    return TurnHistory._(rows, recent, null);
  }

  static bool _private(Data message) =>
      message['hasAttachments'] == true ||
      message['hasImages'] == true ||
      message['fromCard'] == true;
  static final _selection = RegExp('刚选|选中|所选|我选|筛选|[这那](一?[段天]|个时[间段])');
}
