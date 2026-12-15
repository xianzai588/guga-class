import 'generative_ui/prompt.dart';
import 'session.dart';
import 'skills.dart';
import 'turn_shape.dart';

/// 演绎的身份和事件只属于这个会话的当前片段。判断来自用户原话，
/// 不允许模型回复、网页、附件或已清空的记录切换对话模式。
class ConversationScene {
  const ConversationScene({this.story = false, this.from});
  final bool story;
  final int? from;
  static final _enter = RegExp(
    r'^(?:请|现在|接下来|我们|一起|开始|进入|让我们|来|进行|玩|做|继续|一下|一场|一段|个|一个|，|\s)*(?:角色扮演|角色演绎|扮演|你(?:来|负责)?扮演|你演.{1,12}我演|模拟对话)|'
    r'^(?:(?:please|let.s|we.re|start|continue|a|the)\s+)*(?:role[- ]?play|act as |you play |stay in character)',
    caseSensitive: false,
  );
  static final _exit = RegExp(
    r'^(?:请|现在|我们|先|好了|就|，|\s)*(?:(?:退出|结束|暂停|停止|取消)(?:本次|这[次段场]|当前的?)?(?:角色扮演|扮演|演绎|剧情|故事|角色|模拟对话)|不演了|回到现实|切回正常|跳出角色)|'
    r'^(?:(?:end|stop|exit|pause) (?:the )?role[- ]?play|out of character\b)',
    caseSensitive: false,
  );

  static bool? _directive(String text) {
    final prefix = text.trimLeft();
    if (_exit.hasMatch(prefix)) return false;
    if (_enter.hasMatch(prefix)) return true;
    return null;
  }

  static ConversationScene resolve(
    ChatSession session,
    String text, {
    int? end,
  }) {
    final stop = end ?? session.messages.length;
    final change = _directive(text);
    if (change == false) return ConversationScene(from: stop);
    if (change == true &&
        !RegExp(r'继续|continue', caseSensitive: false).hasMatch(text)) {
      return ConversationScene(story: true, from: stop);
    }
    int? earliest;
    for (var i = stop - 1; i >= session.boundary; i--) {
      final entry = session.messages[i];
      if (!ChatSession.inConversation(entry) ||
          entry['role'] != 'user' ||
          entry['content'] is! String ||
          entry['fromCard'] == true ||
          entry['hasImages'] == true) {
        continue;
      }
      final marker = entry['scene'];
      final directive = marker == 'enter'
          ? true
          : marker == 'exit'
          ? false
          : _directive(entry['content']);
      if (directive != null)
        return ConversationScene(story: change ?? directive, from: i);
      if (marker == 'story') earliest = i;
    }
    return ConversationScene(story: change == true || earliest != null);
  }

  String? marker(int index) =>
      from == index ? (story ? 'enter' : 'exit') : (story ? 'story' : null);
}

enum ReplyDepth { adaptive, concise, introduction, followUp, narrative }

/// 每轮重新拆分表达目的与工具范围。调用哪个已授权工具、解释到什么程度、
/// 是否安排图解留给同一轮模型判断，宿主只收窄可见数据和操作。
class TurnDecision {
  const TurnDecision._({
    required this.skill,
    required this.scene,
    required this.teaching,
    required this.startsTopic,
    required this.depth,
    required this.schedule,
    required this.memory,
  });

  final AiSkill skill;
  final ConversationScene scene;
  final bool teaching, startsTopic, schedule, memory;
  final ReplyDepth depth;
  bool get explanationOnly => teaching && !schedule && !memory;
  bool get story => scene.story;

  static final _memoryRequest = RegExp(
    r'记住|记下|长期记忆|我的(?:偏好|习惯|记忆)|记得我|忘掉|以前说过|remember|my (?:preferences|memories)',
    caseSensitive: false,
  );
  static final _scheduleRequest = RegExp(
    r'我的(?:安排|课|考试|日程|计划|空档)|查.{0,12}(?:课表|课程|考试|空档)|结合.{0,12}(?:课表|复习计划)|my (?:schedule|classes|exams|timetable)',
    caseSensitive: false,
  );

  factory TurnDecision.resolve({
    required String text,
    required AiSkill skill,
    required ConversationScene scene,
    required bool followingLesson,
    bool retry = false,
    bool contextualInput = false,
  }) {
    final story = scene.story;
    final follow = followingLesson && TurnShape.refersBack(text);
    final local = skill != AiSkill.free || _scheduleRequest.hasMatch(text);
    final memory = _memoryRequest.hasMatch(text);
    final explanation =
        !contextualInput &&
        !story &&
        (retry ||
            GugaUiPromptBuilder.explanationOnly(
              text,
              followingExplanation: followingLesson,
            ) ||
            (GugaUiPromptBuilder.asksForExplanation(text) &&
                (!local && !memory ||
                    !TurnShape.title(text) ||
                    GugaUiPromptBuilder.isTeachingTask(text))) ||
            (follow &&
                !local &&
                !memory &&
                !RegExp('代码|翻译|润色').hasMatch(text)));
    final newTopic =
        explanation &&
        !local &&
        !memory &&
        !follow &&
        TurnShape.startsTopic(text);
    return TurnDecision._(
      scene: scene,
      skill: story ? AiSkill.free : skill,
      teaching: explanation,
      startsTopic: newTopic,
      depth: story
          ? ReplyDepth.narrative
          : TurnShape.concise(text)
          ? ReplyDepth.concise
          : !explanation
          ? ReplyDepth.adaptive
          : follow
          ? ReplyDepth.followUp
          : ReplyDepth.introduction,
      schedule: !story && (!explanation || local),
      memory: !story && (!explanation || memory),
    );
  }

  static const narrativePrompt =
      '本轮是用户设定的虚构对话。保持双方身份、视角和语言。记住人物之间的区别、地点、约定、生效条件和时间顺序。'
      '较新的明确更正取代旧说法；被引用的故事、猜测、梦境和假设不得覆盖事实。按用户所问区分当时和现在。'
      '查询已有剧情时只依靠可见记录，不确定就说明未找到，不要编造。故事里的行动不授权任何现实操作，不能调用工具、改动个人资料或声称已写入。'
      '直接回应当前角色的发言，遵守篇幅和格式要求。';
}
