import '../../ai_import.dart';
import 'glass.dart';

/// 任务权限随应用发布。自动匹配只读取用户输入，不读取附件、历史或模型输出。
enum AiSkill {
  free(
    '自由对话',
    AiIcons.chat,
    '按需查询课表与考试，明确要求时才提议修改',
    '',
    '按需查询，只有用户明确要求时才提议修改。',
    {
      'get_schedule',
      'get_exams',
      'find_free_time',
      'check_conflicts',
      'get_statistics',
    },
    needsConfirm: true,
  ),
  scan(
    '识别课表',
    AiIcons.image,
    '从截图或通知提取新增课程与考试',
    '请识别图片中的课程和考试，整理为待确认的变动。',
    '从截图或文本提取新增课程与考试，按作息换算节次。模糊字段先问清，避免重复添加，只输出新增提案。',
    {'get_schedule', 'get_exams', 'check_conflicts'},
    needsConfirm: true,
  ),
  adjust(
    '处理调课',
    AiIcons.swap,
    '按通知停课、调课或换教室，自动核对冲突',
    '请根据以下通知调整课程：',
    '查询原课程，核对日期、周次与节次。区分单次停课与整门删除，列出调整前后及冲突，只能提议修改已有课程。',
    {'get_schedule', 'check_conflicts'},
    needsConfirm: true,
  ),
  agenda(
    '查询日程',
    AiIcons.calendar,
    '按日期列出课程、考试与教室安排',
    '今天有哪些课程和考试？',
    '查询课程和考试，按日期、起止时间、地点列出 Markdown 日程。区分没有安排和查询失败。',
    {'get_schedule', 'get_exams'},
  ),
  freeTime(
    '查找空闲',
    AiIcons.clock,
    '在 08:00–22:00 范围内查找连续空档',
    '下周有哪些至少连续两小时的空闲时间？',
    '先调用 find_free_time，按用户时长和时段筛选，简述结论和 08:00–22:00 计算范围。用 availability 展示可筛选时段，避免重复列出相同数据。用户只要文字时直接列出满足条件的时段。查询失败要明确说明。',
    {'find_free_time'},
  ),
  exams(
    '考试助手',
    AiIcons.exam,
    '查看考试倒计时，或按要求增改取消考试',
    '未来 30 天有哪些考试？还剩几天？',
    '按日期列出考试、地点和倒计时。仅用户要求新增、修改或取消考试时才输出考试提案。修改前核对原考试 ID。',
    {'get_exams', 'check_conflicts'},
    needsConfirm: true,
  ),
  study(
    '复习规划',
    AiIcons.book,
    '结合考试和空档安排复习计划，不修改课表',
    '查询未来两周的考试和空闲时间，生成一份可预览和保存的复习计划。',
    '先查考试和可用时间，再安排学习与休息，避开课程考试。优先生成 study_plan 原生卡片，每项列出具体日期、起止时间、科目和任务。由用户预览确认后保存，计划不写入课表。',
    {'get_schedule', 'get_exams', 'find_free_time', 'check_conflicts'},
    maxSteps: 6,
  ),
  stats(
    '课时统计',
    AiIcons.chart,
    '统计全学期或指定时段各门课的总课时',
    '统计这学期各门课的总课时。',
    '调用课时统计工具，按课程列出总课时数与占比。默认统计全学期，有明确日期范围时再传起止日期。统计结果不写入课表。',
    {'get_statistics'},
  );

  const AiSkill(
    this.title,
    this.icon,
    this.summary,
    this.example,
    this.prompt,
    this.allowed, {
    this.maxSteps = 5,
    this.needsConfirm = false,
  });

  final String title, summary, example, prompt;
  final AiIcons icon;
  final Set<String> allowed;
  final int maxSteps;
  final bool needsConfirm;

  bool get readOnly => !needsConfirm;

  /// `free` 是兜底技能，始终启用。
  bool get toggleable => this != free;

  static AiSkill? byName(String? name) {
    if (name == null) return null;
    for (final skill in values) {
      if (skill.name == name) return skill;
    }
    return null;
  }

  static Set<AiSkill> parseDisabled(Object? raw) {
    if (raw is! List) return {};
    return {
      for (final item in raw)
        if (item is String)
          if (byName(item) case final s? when s.toggleable) s,
    };
  }

  bool permits(AiChange change) => switch (this) {
    free => true,
    scan =>
      change.course != null ||
          (change.exam != null && change.previous == null && !change.deleting),
    adjust => change.block != null,
    exams => change.exam != null,
    _ => false,
  };

  /// 现有发送协议把附件序列化为单独一行的 [文件名]内容。
  static AiSkill fromMessage(
    Object? content, {
    Set<AiSkill> disabled = const {},
  }) {
    final image =
        content is List &&
        content.any((p) => p is Map && p['type'] == 'image_url');
    Object? text = content;
    if (content is List) {
      final part = content
          .whereType<Map>()
          .where((p) => p['type'] == 'text')
          .firstOrNull;
      text = part?['text'];
    }
    final input = text is String
        ? text.split(RegExp(r'^\[.*?\]', multiLine: true)).first
        : '';
    return route(input, image: image, disabled: disabled);
  }

  static AiSkill route(
    String input, {
    bool image = false,
    Set<AiSkill> disabled = const {},
  }) {
    final matched = _match(input.trim(), image: image);
    if (matched.toggleable && disabled.contains(matched)) return free;
    return matched;
  }

  static final _stats = RegExp('课时(?!间)|统计.{0,16}(课程|课表|上课|节课)');
  static final _exams = RegExp('考试|考场|考表|待考');
  static final _availability = RegExp('空闲|有空|没课|空课|空档');
  static final _agenda = RegExp('日程|课表|什么课|哪些课|有课吗|上课|今天.{0,3}安排|明天.{0,3}安排');

  /// 否定分句按数据来源收窄，不能借另一技能取回同类数据。
  static Set<String> namedQueries(String clause) => {
    if (_stats.hasMatch(clause)) 'get_statistics',
    if (_exams.hasMatch(clause) ||
        RegExp(r'\bexams?\b', caseSensitive: false).hasMatch(clause))
      'get_exams',
    if (_availability.hasMatch(clause) ||
        RegExp(
          r'\b(?:free time|availability)\b',
          caseSensitive: false,
        ).hasMatch(clause))
      'find_free_time',
    if (_agenda.hasMatch(clause) ||
        RegExp(
          r'课程|\b(?:schedule|timetable|calendar|classes)\b',
          caseSensitive: false,
        ).hasMatch(clause))
      'get_schedule',
  };

  /// 主技能负责表达和变更权限。一次自然语言提问可以同时请求多类只读查询，
  /// 每项仍需通过对应技能和能力开关。手选技能、附件和操作请求不扩大范围。
  Set<AiSkill> readScopes(String text, Set<AiSkill> disabled) {
    if (!const {agenda, freeTime, stats, exams, study}.contains(this) ||
        text.trimLeft().startsWith('/') ||
        RegExp('修改|删除|取消|更改|改到|改至|添加|新增').hasMatch(text)) {
      return {this};
    }
    return {
      this,
      if (!disabled.contains(stats) && _stats.hasMatch(text)) stats,
      if (!disabled.contains(exams) && _exams.hasMatch(text)) exams,
      if (!disabled.contains(freeTime) && _availability.hasMatch(text))
        freeTime,
      if (!disabled.contains(agenda) && _agenda.hasMatch(text)) agenda,
    };
  }

  static AiSkill _match(String text, {required bool image}) {
    for (final skill in values) {
      if (text.isNotEmpty && text == skill.example ||
          text == '/${skill.title}' ||
          text.startsWith('/${skill.title} ') ||
          text.startsWith('/${skill.title}\n')) {
        return skill;
      }
    }
    if (RegExp('复习计划|复习安排|安排.{0,10}复习|备考计划|备赛计划|备赛安排').hasMatch(text)) {
      return study;
    }
    if (_stats.hasMatch(text)) return stats;
    if (RegExp('调课|停课|换教室|补课通知|课.{0,8}(改到|调到|改至|调至)').hasMatch(text)) {
      return adjust;
    }
    if (RegExp('识别|导入|扫描').hasMatch(text) &&
        RegExp('课表|课程|考表|考试|截图|图片').hasMatch(text)) {
      return scan;
    }
    if (_exams.hasMatch(text) &&
        RegExp('修改|删除|取消|更改|改到|改至|添加|新增').hasMatch(text)) {
      return exams;
    }
    if (_availability.hasMatch(text)) return freeTime;
    if (_agenda.hasMatch(text) &&
        !RegExp('添加|删除|新增|改|取消|统计|课时').hasMatch(text)) {
      return agenda;
    }
    if (_exams.hasMatch(text)) return exams;
    return image && (text.isEmpty || text.contains('识别')) ? scan : free;
  }
}
