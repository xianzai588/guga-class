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

bool switchesStudy(String text) =>
    RegExp(r'^我(?:现在|目前)?(?:改学|改为学|转而学)').hasMatch(text);

// 取条件里用户自己写的范围，不依赖学科词表或模型传来的 qualifier。
final _subjectScope = RegExp(
  r'(?:讲解|讲(?!解)|解释|介绍|分析|回答|(?:^|[，,\s])(?:我|每次|在)?(?:学习|学(?!习)))'
  r'\s*(?!的时候|时候|时|请)([^，,。:：？！!?\n]{1,24}?)(?:的时候|时候|时|请)|'
  r'\bwhen(?:ever)? (?:explaining|teaching|studying) (?:an? )?([^,，]{1,36})[,，]',
  caseSensitive: false,
);

String? replyTopic(String text) {
  final match = _subjectScope.firstMatch(text);
  final subject = (match?[1] ?? match?[2])?.trim().toLowerCase();
  if (subject == null || subject.isEmpty || subject == '东西') return null;
  return 'topic:$subject';
}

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
