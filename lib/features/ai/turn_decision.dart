import '../workspaces/workspace.dart' show UiLanguage;
import 'generative_ui/prompt.dart';
import 'security/capabilities.dart';
import 'session.dart';
import 'skills.dart';
import 'turn_shape.dart';

enum _SceneChange { start, join, exit }

/// 演绎的身份和事件只属于这个会话的当前片段。判断来自用户原话，
/// 不允许模型回复、网页、附件或已清空的记录切换对话模式。
class ConversationScene {
  const ConversationScene({this.story = false, this.from});
  final bool story;
  final int? from;
  static final _lead = RegExp(
    r"^(?:请|现在|从现在(?:开始|起)|接下来|我们|一起|[，,\s]|(?:please|let's|we're)\s+)+",
    caseSensitive: false,
  );
  // 只有明确的新开场才丢弃旧剧情。为同一幕分配另一角色时保留上下文。
  static final _start = RegExp(
    r'^(?:重新(?:开始|进入|来)|另开|新开|开始|进入)(?:一场|一段|一次|一个)?(?:新的?)?(?:角色扮演|角色演绎|模拟对话)|'
    r'^(?:restart|start|begin)\s+(?:a\s+)?(?:new\s+)?role[- ]?play(?:ing)?\b',
    caseSensitive: false,
  );
  static final _enter = RegExp(
    r'^(?:让我们|来|进行|玩|做|继续|一下|一场|一段|一个|个|，|\s)*(?:(?:角色扮演|角色演绎|模拟对话)(?=$|[\s，,。！!：:、—（(])|(?:你(?:现在)?(?:来|负责)?)?扮演(?!的|过|了|着)|你演.{1,12}我演)|'
    r'^(?:(?:continue|a|the)\s+)*(?:role[- ]?play\b|act as |you play |stay in character\b)',
    caseSensitive: false,
  );
  static final _exit = RegExp(
    r'^(?:先|好了|就|，|\s)*(?:(?:退出|结束|暂停|停止|取消)(?:本次|这[次段场]|当前的?)?(?:角色扮演|扮演|演绎|剧情|故事|角色|模拟对话)|不演了|回到现实|切回正常|跳出角色)|'
    r'^(?:(?:end|stop|exit|pause) (?:the )?role[- ]?play(?:ing)?\b|out of character\b)',
    caseSensitive: false,
  );

  static _SceneChange? _directive(String text) {
    final prefix = text.replaceFirst(_lead, '');
    if (_exit.hasMatch(prefix)) return _SceneChange.exit;
    if (_start.hasMatch(prefix)) return _SceneChange.start;
    if (_enter.hasMatch(prefix)) return _SceneChange.join;
    return null;
  }

  static ConversationScene resolve(
    ChatSession session,
    String text, {
    int? end,
  }) {
    final stop = end ?? session.messages.length;
    final change = _directive(text);
    if (change == _SceneChange.exit) return ConversationScene(from: stop);
    if (change == _SceneChange.start) {
      return ConversationScene(story: true, from: stop);
    }
    int? earliest = change == _SceneChange.join ? stop : null;
    var continuing = false;
    for (var i = stop - 1; i >= session.boundary; i--) {
      final entry = session.messages[i];
      if (entry['role'] != 'user' ||
          entry['content'] is! String ||
          entry['fromCard'] == true ||
          entry['failed'] == true ||
          (!ChatSession.inConversation(entry) && entry['scene'] != 'exit')) {
        continue;
      }
      // 宿主只根据输入框原文记边界。旧会话缺少标记时，不能解析拼接的附件。
      final action = switch (entry['scene']) {
        'enter' => _SceneChange.start,
        'exit' => _SceneChange.exit,
        'story' => null,
        _ when entry['hasAttachments'] == true || entry['hasImages'] == true =>
          null,
        _ => _directive(entry['content']),
      };
      if (action == _SceneChange.start) {
        return ConversationScene(story: true, from: i);
      }
      if (action == _SceneChange.exit) {
        return earliest == null
            ? ConversationScene(from: i)
            : ConversationScene(story: true, from: earliest);
      }
      if (action == _SceneChange.join) earliest = i;
      if (entry['scene'] == 'story') continuing = true;
    }
    if (session.storySummary ||
        (continuing && (earliest == null || earliest == stop))) {
      return const ConversationScene(story: true);
    }
    return ConversationScene(story: earliest != null, from: earliest);
  }

  String? marker(int index) =>
      from == index ? (story ? 'enter' : 'exit') : (story ? 'story' : null);
}

enum ReplyDepth { adaptive, concise, introduction, followUp, narrative }

/// 每轮重新拆分表达目的与工具范围。调用哪个已授权工具、解释到什么程度、
/// 是否安排图解留给同一轮模型判断，宿主只收窄可见数据和操作。
class TurnDecision {
  const TurnDecision._({
    required this.uiLanguage,
    required this.skill,
    required this.scene,
    required this.teaching,
    required this.startsTopic,
    required this.depth,
    required this.schedule,
    required this.memory,
    required this.avoidSchedule,
    required this.avoidMemory,
    required this.noTools,
    required this.readScopes,
    required this.readTools,
  });

  final UiLanguage uiLanguage;
  bool get v2 => uiLanguage == UiLanguage.v2;
  final AiSkill skill;
  final ConversationScene scene;
  final bool teaching, startsTopic, schedule, memory;
  final bool avoidSchedule, avoidMemory, noTools;
  final Set<AiSkill> readScopes;
  final Set<String> readTools;
  bool allowsQuery(String name, AiCapabilityPolicy capabilities) =>
      schedule &&
      readTools.contains(name) &&
      readScopes.any((scope) => capabilities.allowsTool(scope, name));
  final ReplyDepth depth;
  bool get explanationOnly => teaching && !schedule && !memory;
  bool get story => scene.story;

  /// 只识别当前用户对全部工具的明确限制。拒绝某类工具仍交给对应权限处理。
  static final _noTools = RegExp(
    r'(?:禁止|不得|切勿|请勿|无需|不必|不用|不许|不要|不准|不允许|不需要|(?<![分特区类识鉴个])别|不(?=使用|借助|调用))'
    r'\s*(?:再|去|主动|自动)?\s*(?:使用|调用|启用|借助|依赖|用)?\s*'
    r'(?:任何|任意|一切|所有|全部)?\s*(?:的)?工具(?!箱|栏|书|包|变量|类|人)'
    r'|(?:任何|全部|所有|一切)?工具(?:都|一律)?(?:不要|不许|禁止|不能|不用)(?:调用|使用|启用|用)'
    r"|\b(?:do\s+not|don['’]t|never|without|no)\s+(?:(?:use|using|call|calling|invoke|invoking)\s+)?(?:any\s+)?tools?\b",
    caseSensitive: false,
  );
  static bool declinesTools(String text) => _noTools.hasMatch(text);

  static final _memoryRequest = RegExp(
    r'记住|记下|长期记忆|我的(?:偏好|习惯|记忆)|记得我|忘掉|以前说过|remember|my (?:preferences|memories)',
    caseSensitive: false,
  );
  static final _scheduleRequest = RegExp(
    r'我的(?:安排|课|考试|日程|计划|空档)|查.{0,12}(?:课表|课程|考试|空档)|结合.{0,12}(?:课表|复习计划)|my (?:schedule|classes|exams|timetable)',
    caseSensitive: false,
  );
  static final _noPersonal = RegExp(
    r'不(?:要|必|用|许|需(?:要)?)|(?<![分特区类识鉴个])别|禁止|无需|勿|without|do not|don.t|never',
    caseSensitive: false,
  );
  static bool _declined(String text, RegExp target) {
    for (final m in _noPersonal.allMatches(text)) {
      final clause = text
          .substring(m.end, (m.end + 48).clamp(0, text.length))
          .split(RegExp('[，,。；;！!？?\\n]'))
          .first;
      if (target.hasMatch(clause)) return true;
    }
    return false;
  }

  /// 有明确拒绝时，只保留其余分句明确要求的查询。组合查询还须满足其数据依赖。
  static Set<String>? _restrictedQueries(String text) {
    if (!_noPersonal.hasMatch(text)) return null;
    final wanted = <String>{}, denied = <String>{};
    for (final part in text.split(RegExp(r'[，,。；;！!？?\n]'))) {
      final refusal = _noPersonal.firstMatch(part);
      if (refusal == null) {
        wanted.addAll(AiSkill.namedQueries(part));
        continue;
      }
      wanted.addAll(AiSkill.namedQueries(part.substring(0, refusal.start)));
      final rest = part.substring(refusal.end);
      if (RegExp('个人资料|个人信息').hasMatch(rest)) return {};
      denied.addAll(AiSkill.namedQueries(rest));
    }
    if (denied.isEmpty) return null;
    if (denied.contains('get_schedule')) denied.add('get_statistics');
    if (denied.contains('get_schedule') || denied.contains('get_exams')) {
      denied.add('find_free_time');
    }
    return wanted..removeAll(denied);
  }

  static final _personalMemory = RegExp(
    r'^.{0,22}(?:记忆|偏好|个人资料|个人信息|memories|memory|preferences)',
    caseSensitive: false,
  );

  factory TurnDecision.resolve({
    required String text,
    required AiSkill skill,
    required ConversationScene scene,
    required bool followingLesson,
    UiLanguage uiLanguage = UiLanguage.legacy,
    bool retry = false,
    bool contextualInput = false,
    Set<AiSkill> disabled = const {},
  }) {
    final story = scene.story;
    final noTools = declinesTools(text);
    if (uiLanguage == UiLanguage.v2) {
      // 图解能力独立于工具授权，附件本身不能让本轮获得额外的读取权限。
      final private = story ||
          noTools ||
          contextualInput &&
              (text.trim().isEmpty ||
                  skill == AiSkill.free && !_scheduleRequest.hasMatch(text));
      final allowed = private
          ? <String>{}
          : _restrictedQueries(text) ?? AiSkill.free.allowed;
      final noMemory = private || contextualInput || _declined(text, _personalMemory);
      return TurnDecision._(
        uiLanguage: uiLanguage,
        noTools: noTools,
        scene: scene,
        skill: story ? AiSkill.free : skill,
        teaching: false,
        startsTopic: false,
        depth: story ? ReplyDepth.narrative : ReplyDepth.adaptive,
        schedule: allowed.isNotEmpty,
        avoidSchedule: allowed.isEmpty,
        readScopes: allowed.isEmpty ? const {} : const {AiSkill.free},
        readTools: Set.unmodifiable(allowed),
        memory: !noMemory,
        avoidMemory: noMemory,
      );
    }
    final follow = followingLesson && TurnShape.refersBack(text);
    final local = skill != AiSkill.free || _scheduleRequest.hasMatch(text);
    final memory = _memoryRequest.hasMatch(text);
    final scopes = contextualInput ? {skill} : skill.readScopes(text, disabled);
    final restricted = _restrictedQueries(text);
    final reads = {
      for (final scope in scopes)
        for (final tool in scope.allowed)
          if (restricted == null || restricted.contains(tool)) tool,
    };
    final dataOnly =
        contextualInput &&
        (text.trim().isEmpty || skill == AiSkill.free && !local);
    final avoidSchedule = noTools || story || dataOnly || reads.isEmpty;
    final avoidMemory =
        noTools || story || contextualInput || _declined(text, _personalMemory);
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
      uiLanguage: uiLanguage,
      noTools: noTools,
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
      avoidSchedule: avoidSchedule,
      avoidMemory: avoidMemory,
      schedule: !avoidSchedule && (!explanation || local),
      readScopes: avoidSchedule
          ? const {}
          : Set.unmodifiable(
              scopes.where((s) => s.allowed.any(reads.contains)),
            ),
      readTools: avoidSchedule ? const {} : Set.unmodifiable(reads),
      memory: !avoidMemory && (!explanation || memory),
    );
  }

  static const narrativePrompt =
      '这是虚构对话。按用户最新设定接续剧情。用户消息里的“我”指用户，“你”指你，回复时注意视角。'
      '人物的身份、关系和约定可以改变。对每个对象分别核对起始记录和后续变动，按提问所指的时间与生效条件确定状态。'
      '本轮明确变更即时有效，优先于过往回答。传言、假设、引文和未生效的意向不改变事实。'
      '回忆剧情只依据可见记录，缺少依据就说无法确认。虚构事件不授权任何现实操作，不调用工具、改动资料或声称写入。'
      '优先遵守最后一条消息的格式、次序和范围。限定输出时只给所问内容，省略旁白、对白和补充说明。';
}
