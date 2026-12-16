// 本机只识别有明确主语和时态的变更。旧值只留在原话证据和修订历史中。
const schoolYear = r'(?:大[一二三四五]|研[一二三]|高[一二三]|初[一二三])(?!点)';
final _yearChange = RegExp(
  '^我(?:之前|以前|原来|曾经)(?:是|读)?$schoolYear(?:学生)?[，,]\\s*'
  '((?:我)?现在(?:我)?(?:已经|是|读|升到|上)*$schoolYear(?:了|学生)?)\$',
);
const _subject = r'[a-zA-Z0-9+#.\-\u4e00-\u9fff ]{1,32}?';
final _studyChange = RegExp(
  '^(?:我(?:之前|以前|原来|曾经)(?:一直)?在?学习?\\s*($_subject)\\s*[，,]\\s*'
  '((?:我)?现在(?:我)?(?:改学|改为学|转而学|在学)习?\\s*$_subject(?:了)?)|'
  'I used to (?:study|learn) ($_subject),\\s*(?:but )?'
  '(now I (?:study|learn|am studying|am learning) $_subject))\$',
  caseSensitive: false,
);
final _study = RegExp(
  '^(?:(?:我(?:一直|最近|目前|现在|正在|开始|还)?|现在我?)(?:在|有在|改|改为|转而)?学(?!校|院|生|弟|妹|长|姐|友)习?\\s*|'
  'I (?:am )?(?:now |currently |have been )?(?:study|learn)(?:ing)? |'
  'now I (?:am )?(?:study|learn)(?:ing)? )($_subject)(?:了)?\$',
  caseSensitive: false,
);

String _subjectKey(String name) =>
    name.trim().replaceFirst(RegExp(r'\s*语言$'), '').trim().toLowerCase();

String? studySubject(String text) {
  final subject = _study.firstMatch(text)?[1];
  return subject == null ? null : _subjectKey(subject);
}

({String? previousStudy, String current})? statedChange(String quote) {
  final year = _yearChange.firstMatch(quote);
  if (year != null) return (previousStudy: null, current: year[1]!);
  final match = _studyChange.firstMatch(quote);
  if (match == null) return null;
  return (
    previousStudy: _subjectKey(match[1] ?? match[3]!),
    current: match[2] ?? match[4]!,
  );
}

final _correctionIntro = RegExp(
  r'^(?:(?:更正|纠正|改正)(?:一下)?|说错了|算了|我改主意了|correction|actually)\s*[，,：:]\s*',
  caseSensitive: false,
);

String withoutCorrectionIntro(String text) =>
    text.replaceFirst(_correctionIntro, '');

final _background = RegExp(
  '^我(?:其实|现在|目前|今年|已经|已|在读|读|是|升到|升上)*$schoolYear(?:了|学生|在读|\$|[，,])|'
  r'^我的?(?:[\u4e00-\u9fff]{1,4}语|数学|物理|化学|编程)(?:基础|水平)?(?:一般|较弱|薄弱|很差|入门)(?:$|[，,])|'
  r"^i(?: am|['’]m| have been) (?:now |currently )?(?:studying|learning) \S",
  caseSensitive: false,
);
bool isPersonalBackground(String text) =>
    _background.hasMatch(text) || studySubject(text) != null;

bool switchesStudy(String text) =>
    RegExp(r'^我(?:现在|目前)?(?:改学|改为学|转而学)').hasMatch(text);

final _recurring = RegExp(
  r'以后|今后|往后|从今|从现在起|每次|每当|总是|一向|习惯|默认|一直|通常|平时|长期|'
  r'(?:讲|解释|介绍|回答|回复|推导|解答|分析)[^，,]{0,16}?(?:的?时候|时)|'
  r'\b(?:from now on|going forward|by default|always|every time|whenever|when (?:explaining|answering|teaching))\b',
  caseSensitive: false,
);
final _requestStart = RegExp(
  r'^(?:请|麻烦你|希望你|以后的?|今后|往后|从今|从现在起|每次|每当|默认|总是|'
  r'讲|解释|介绍|回答|回复|推导|解答|分析|代码块|表格|列表|'
  r'别用|不要用|别再|不要再|停止|(?:please|always|whenever|when|from now on|going forward|by default|stop)\b)',
  caseSensitive: false,
);
final _styleAction = RegExp(
  r'请|希望|务必|尽量|记得|麻烦|别|不要|少用|多用|多举|先给|加上|附上|写出|用|保持|控制在|简短|简洁|不超过|'
  r'\b(?:please|keep|include|give|use|show|add|explain|avoid|stop|skip)\b',
  caseSensitive: false,
);

final _replyStyle = RegExp(
  r'回答|回复|讲解|讲东西|解释|说明|例子|举例|示例|类比|通俗|简洁|简短|步骤|图解|小结|先.{1,8}再|用.{1,5}语|'
  r'结论|跳步|省略|推导|每一步|字数|句话|要点|(?:讲|介绍).{1,16}?时|术语.{0,8}请|'
  r'\b(?:explanations?|explain\w*|answers?|replies|responses?|examples?|analogies|plain language|step.by.step|steps|bullet points?|tables?|code blocks?|summar\w*)\b',
  caseSensitive: false,
);

// “用表格记账”是用户习惯，不能覆盖“用表格回答”。
final _formatOnly = RegExp(
  r'^(?:(?:我)?(?:偏好|喜欢|习惯|希望你)|(?:以后|今后|每次|往后)(?:都)?|请|别|不要|再|多|少|尽量)*'
  r'(?:使?用|给|写|列出)(?:代码块|表格|列表|项目符号)(?:对比|比较|了)?$',
);

bool isReplyStyle(String text) =>
    _replyStyle.hasMatch(text) ||
    _formatOnly.hasMatch(text) ||
    RegExp(r'(?:每次|以后|今后|别再|不要再|请).{0,10}用(?:表格|代码块|列表|中文|英文)').hasMatch(text);

final _withdrawal = RegExp(
  r'别再|不要再|^(?:请)?(?:别|不要)用.+了$|\bstop (?:using|giving|including)\b',
  caseSensitive: false,
);
final _temporaryFirst = RegExp(r'(?:^|[，,]\s*|请|希望你)先');
final _otherActor = RegExp(
  r'同学|同事|室友|朋友|同桌|老师|家人|别人|他|她|转告|听说|据说|让我说|课表|请问|怎么|如何|'
  r'\b(?:friend|teacher|tutor|roommate|colleague|classmate|schedule)\b',
  caseSensitive: false,
);

/// 请求语气本身不证明长期性。需要持续/重复条件，或同句本人背景明确说明讲解需要。
bool isStandingReplyRequest(String text, {required bool self}) {
  if ((!self && !_requestStart.hasMatch(text)) ||
      _otherActor.hasMatch(text) ||
      !isReplyStyle(text) ||
      !_styleAction.hasMatch(text)) {
    return false;
  }
  return _recurring.hasMatch(text) ||
      _withdrawal.hasMatch(text) ||
      self &&
          RegExp(
            r'[，,].*(?:请|\bplease\b)',
            caseSensitive: false,
          ).hasMatch(text);
}

bool temporaryFirstRequest(String text) =>
    _temporaryFirst.hasMatch(text) &&
    !_recurring.hasMatch(text) &&
    !text.contains('喜欢');

/// 仅限已经判定为长期讲解要求的原句。保留其余否定词交给事实否定检查。
final _negativeInstruction = RegExp(
  r'不(?=超过)|(?:别|不要)(?:再)?(?=跳步|省略|省去|超过|跳过|用|使用|给出|给我|写成|列出|展开)|'
  r"\b(?:do not|don['’]t|never) (?=skip|omit|use|include|exceed)\b",
  caseSensitive: false,
);

String withoutStyleNegation(String text) =>
    RegExp(r'^i\b', caseSensitive: false).hasMatch(text)
    ? text
    : text.replaceAll(_negativeInstruction, '');
