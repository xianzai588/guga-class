import 'dart:convert';
import 'dart:typed_data';

import '../../ai_endpoint.dart';
import '../../ai_settings.dart';
import 'generative_ui/lesson.dart';
import 'generative_ui/prompt.dart';
import 'memory/memory_protocol.dart';
import 'research.dart' show publicKeywords;
import 'session.dart';
import 'skills.dart';
import 'turn_decision.dart';
import 'web_search.dart';

typedef ChatAttachment = ({
  String name,
  Uint8List? image,
  String? mime,
  String? content,
});

/// 编辑和停止重发都从原消息取得来源。合并进正文的附件无法再可靠拆分，
/// 仍可交给对话模型，但不能当作搜索词、个人资料授权或记忆证据。
class MessageEdit {
  const MessageEdit._(this.target, this.text, this.searchOnly, this.attached);

  factory MessageEdit.fromMessage(
    ChatSession target,
    Data source, {
    String? text,
    bool legacySearch = false,
  }) {
    final attached =
        source['hasAttachments'] == true ||
        source['hasImages'] == true ||
        source['fromCard'] == true;
    return MessageEdit._(
      target,
      text ?? source['content'] as String,
      !attached && (source['singleSearch'] == true || legacySearch),
      attached,
    );
  }

  final ChatSession target;
  final String text;
  final bool searchOnly, attached;

  MessageEdit withText(String value) =>
      MessageEdit._(target, value, searchOnly, attached);
}

String visibleReply(String text) =>
    withoutMemoryPayload(stripGugaUiDecisionMarker(text));

bool isExplanation(Data message) =>
    message['role'] == 'assistant' &&
    (message['explanation'] == true ||
        LearningExample.stored(message['lesson']) != null);

/// 只接受输入框文字作为本轮意图。区分已确认的公开检索词、模型可见的内容、
/// 会话要存的文字与本地决策依据，避免重试或编辑时附带未发送的草稿。
class TurnInput {
  TurnInput._({
    required this.session,
    required this.decision,
    required this.question,
    required this.text,
    required this.attachments,
    required this.compress,
    required this.fromCard,
    required this.retry,
    required this.webQuery,
    required this.edited,
    required this.hasAttachments,
  });
  final ChatSession session;
  final TurnDecision decision;
  final String question, text;
  final List<ChatAttachment> attachments;
  final bool compress, fromCard, edited, hasAttachments;
  final Data? retry;
  final String? webQuery;
  final spokenAt = DateTime.now();

  bool get contextual => hasAttachments || fromCard;
  bool get canResearch =>
      webQuery == null && !compress && !decision.story && !contextual;
  bool get keepDraft => retry != null || edited;

  static bool containsCredential(AiProfiles profiles, String query) =>
      profiles.items.any(
        (p) => ['key', 'tavily_key'].any((name) {
          final value = p[name];
          return value is String && value.isNotEmpty && query.contains(value);
        }),
      );

  /// 只有显式的单次搜索直接进入确认，复合任务仍由对话中的检索工具处理。
  static bool directSearch(
    ChatSession session,
    String question,
    WebSearchMode mode,
  ) =>
      mode == WebSearchMode.auto &&
      !declinesWeb(question) &&
      explicitlyRequestsWeb(question) &&
      AiSkill.route(question) == AiSkill.free &&
      !GugaUiPromptBuilder.asksForExplanation(question) &&
      !ConversationScene.resolve(session, question).story;

  static TurnInput? prepare({
    required ChatSession session,
    required String input,
    required AiProfiles profiles,
    required List<ChatAttachment> files,
    required Set<AiSkill> disabled,
    required void Function(String message) notice,
    bool compress = false,
    bool fromCard = false,
    Data? retry,
    String? webQuery,
    MessageEdit? edit,
  }) {
    final target = edit?.target ?? session;
    final attachedEdit = edit?.attached == true;
    final rows = target.messages;
    final end = rows.length - (retry == null ? 0 : 2);
    if (retry != null &&
        (edit != null ||
            compress ||
            fromCard ||
            end < target.boundary ||
            rows.last != retry ||
            !isExplanation(retry) ||
            retry['failed'] != true ||
            rows[end]['role'] != 'user' ||
            rows[end]['hasAttachments'] == true ||
            rows[end]['hasImages'] == true ||
            rows[end]['fromCard'] == true ||
            rows[end]['content'] is! String ||
            profiles.endpoint == null)) {
      return null;
    }
    if (webQuery != null &&
        (compress ||
            !publicKeywords(webQuery, limit: 1200) ||
            containsCredential(profiles, webQuery) ||
            retry != null ||
            fromCard ||
            attachedEdit ||
            (edit == null && files.isNotEmpty) ||
            profiles.endpoint == null ||
            profiles.webMode == WebSearchMode.off)) {
      return null;
    }
    final draft = retry == null
        ? webQuery ?? edit?.text ?? input.trim()
        : rows[end]['content'] as String;
    final question = fromCard || attachedEdit ? '' : draft;
    final attachments = List<ChatAttachment>.unmodifiable(
      retry == null && edit == null && !compress && !fromCard
          ? files
          : const <ChatAttachment>[],
    );
    final contextual = fromCard || attachedEdit || attachments.isNotEmpty;
    if (aiBuiltinEnabled &&
        !compress &&
        contextual &&
        profiles.webMode == WebSearchMode.required &&
        !declinesWeb(question)) {
      notice('附件和卡片不能用于强制联网，请单独提交公开检索词');
      return null;
    }
    final text = [
      draft,
      for (final file in attachments) '[${file.name}]${file.content ?? ""}',
    ].join('\n').trim();
    if (text.isEmpty && !compress) return null;
    final scene = webQuery != null
        ? const ConversationScene()
        : ConversationScene.resolve(target, compress ? '' : question, end: end);
    final previous = end > target.boundary ? rows[end - 1] : null;
    final decision = TurnDecision.resolve(
      text: question,
      disabled: disabled,
      skill: attachedEdit
          ? AiSkill.free
          : AiSkill.route(
              draft,
              image: attachments.any((f) => f.image != null),
              disabled: disabled,
            ),
      scene: scene,
      retry: retry != null,
      contextualInput: contextual,
      followingLesson:
          previous != null &&
          ChatSession.inConversation(previous) &&
          isExplanation(previous),
    );
    return TurnInput._(
      session: target,
      decision: decision,
      question: question,
      text: text,
      attachments: attachments,
      compress: compress,
      fromCard: fromCard,
      retry: retry,
      webQuery: webQuery,
      edited: edit != null,
      hasAttachments: attachedEdit || attachments.isNotEmpty,
    );
  }

  Object get content {
    final images = [
      for (final f in attachments)
        if (f.image != null)
          'data:image/${f.mime};base64,${base64Encode(f.image!)}',
    ];
    return images.isEmpty
        ? text
        : [
            {'type': 'text', 'text': text},
            for (final image in images)
              {
                'type': 'image_url',
                'image_url': {'url': image},
              },
          ];
  }

  /// 到这里所有异步授权已完成。此时才替换原失败轮次。
  void recordQuestion({required String? reviewOrigin}) {
    final rows = session.messages;
    if (retry != null) {
      if (rows.lastOrNull != retry || rows.length - session.boundary < 2) {
        throw const AiEndpointException('这条消息已经改变，请重新选择');
      }
      rows.removeRange(rows.length - 2, rows.length);
    }
    final marker = decision.scene.marker(rows.length);
    final message = session.record('user', text);
    if (fromCard) message['fromCard'] = true;
    if (marker != null) message['scene'] = marker;
    if (hasAttachments) message['hasAttachments'] = true;
    if (attachments.any((f) => f.image != null)) message['hasImages'] = true;
    if (webQuery != null) {
      message['singleSearch'] = true;
      message['webQuery'] = true;
    }
    if (contextual ||
        webQuery != null ||
        decision.story ||
        reviewOrigin == null) {
      message['excludeFromReview'] = true;
    } else {
      message['reviewOrigin'] = reviewOrigin;
    }
  }
}
