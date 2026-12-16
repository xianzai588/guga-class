import 'dart:convert';
import 'dart:math' as math;

import '../workspaces/workspace.dart';
import 'answer.dart' show fences;
import 'generative_ui/replay.dart';
import 'components/availability_binding.dart';
import 'components/card_model.dart';
import 'components/card_state.dart';
import 'generative_ui/figure_context.dart';
import 'generative_ui/lang/reply_blocks.dart';
import 'generative_ui/lookup_anchor.dart';
import 'generative_ui/state.dart';
import 'research.dart' show SearchPrivacy;
import 'memory/memory_filter.dart' show containsForbiddenMemory;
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
    final lesson =
        decision.startsTopic ||
            TurnShape.refersBack(question) && !decision.story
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
    final continuation = TurnShape.refersBack(question);
    for (var i = original.length - 1; i >= from; i--) {
      final m = original[i];
      if (m['role'] != 'user' || !ChatSession.inConversation(m)) continue;
      final body = m['content'];
      if (body is! String) continue;
      if (_private(m)) {
        privacy?.protectText(body);
        continue;
      }
      if (decision.memory &&
          recent.length < 4 &&
          continuation &&
          i < original.length - 1) {
        recent.add(body);
      }
      if (privacy == null &&
          (!continuation || !decision.memory || recent.length >= 4)) {
        break;
      }
    }
    rows.last['content'] = content;
    if (decision.story || contextualInput || term.id != session.term) {
      return TurnHistory._(rows, recent, null);
    }

    // 只穿过连续的、同一话题的追问。遇到其他操作、不同来源或一张新图即停止。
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
          !ChatSession.inConversation(a) ||
          !ChatSession.inConversation(q) ||
          _private(q) ||
          a['story'] == true ||
          a['status'] != null) {
        break;
      }
      final body = a['content'];
      if (body is! String) break;
      final language = savedUiLanguage(a['uiLanguage']);
      if (followControls && !decodeJsonFences(language)) {
        final scope = GugaUiStateRegistry.scopeKey(
          workspaceId: term.id,
          sessionId: session.id,
          messageId: a['runId'] as String? ?? 'm$i',
          cardId: 'guga',
        );
        final readings = <String, Map<String, num>>{};
        var index = 0;
        for (final block in replyBlocks(body)) {
          if (!isGugaFigure(block, language)) continue;
          final values = figures.controlValues('$scope/$index', block.source);
          index++;
          if (values.isNotEmpty) readings['图$index'] = values;
          if (readings.length == 4) break;
        }
        if (readings.isNotEmpty) {
          // 只给已清理的历史副本补读数，不能恢复同条回复里的旧协议或 SVG 源码。
          final previous = rows[cursor]['content'];
          rows[cursor]['content'] =
              '$previous\n当前图解控件读数（仅供参考）：${jsonEncode(readings)}';
        }
        // 新图即使尚未操作，也不能继续向前借用另一张图的读数。
        if (index > 0) break;
      }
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
        return TurnHistory._(rows, recent, anchor);
      }
      if (i == original.length - 2 &&
          allowAvailability &&
          decision.schedule &&
          decision.readTools.contains('find_free_time') &&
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
    return TurnHistory._(rows, recent, null);
  }

  /// 仅在用户批准单次历史回查后执行。不得跨会话、跨场景，不能进入摘要之前的原文。
  static List<String> recall(
    ChatSession session,
    String basis, {
    required int? sceneStart,
  }) {
    final key = basis.toLowerCase().trim();
    if (key.length < 2 || key.length > 80) return const [];
    final rows = session.messages;
    final found = <String>[];
    final from = math.max(session.boundary, sceneStart ?? 0);
    for (var i = rows.length - 2; i >= from && found.length < 3; i--) {
      final m = rows[i];
      if (m['role'] != 'user' ||
          !ChatSession.inConversation(m) ||
          _private(m) ||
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
      if (!found.contains(text)) found.add(text);
    }
    return found.reversed.toList();
  }

  static bool _private(Data message) =>
      message['hasAttachments'] == true ||
      message['hasImages'] == true ||
      message['fromCard'] == true;
  static final _selection = RegExp('刚选|选中|所选|我选|筛选|[这那](一?[段天]|个时[间段])');
}
