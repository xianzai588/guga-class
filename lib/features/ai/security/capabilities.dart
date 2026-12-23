import '../../../ai_import.dart';

/// 独立于技能开关的能力权限。
/// 技能开关只决定某项专用工作流是否自动启用；
/// 能力权限决定模型在任何技能（含自由对话）下能否执行对应数据访问或提案。
enum AiCapability {
  readSchedule('读取课程', '允许 AI 查询课表与冲突'),
  readExams('读取考试', '允许 AI 查询考试安排与倒计时'),
  findFreeTime('查询空闲时间', '允许 AI 计算 08:00–22:00 的空档'),
  proposeChanges('生成课表变更提案', '允许 AI 输出待确认的课程/考试变动'),
  readMemory('读取长期记忆', '允许 AI 召回或检索已保存的长期记忆'),
  writeMemory('生成记忆操作', '允许 AI 提出新增、更新或遗忘记忆');

  const AiCapability(this.title, this.description);

  final String title;
  final String description;

  static AiCapability? byName(String? raw) {
    if (raw == null) return null;
    for (final cap in values) {
      if (cap.name == raw) return cap;
    }
    return null;
  }

  static Set<AiCapability> parseDisabled(Object? raw) {
    if (raw is! List) return const {};
    return {
      for (final item in raw)
        if (item is String)
          if (byName(item) case final cap?) cap,
    };
  }
}

enum ChangeKind {
  addCourse,
  adjustCourse,
  addExam,
  editExam;

  static ChangeKind of(AiChange change) {
    if (change.course != null) return addCourse;
    if (change.block != null || change.rule != null) return adjustCourse;
    return change.previous == null && !change.deleting ? addExam : editExam;
  }
}

/// 显式工作流和附件可进一步限制宿主范围。这里的集合本身不授予能力。
enum OperationScope {
  open(
    {
      'get_schedule',
      'get_exams',
      'find_free_time',
      'check_conflicts',
      'get_statistics',
    },
    {
      ChangeKind.addCourse,
      ChangeKind.adjustCourse,
      ChangeKind.addExam,
      ChangeKind.editExam,
    },
  ),
  additions(
    {'get_schedule', 'get_exams', 'check_conflicts'},
    {ChangeKind.addCourse, ChangeKind.addExam},
  ),
  adjustments({'get_schedule', 'check_conflicts'}, {ChangeKind.adjustCourse}),
  agenda({'get_schedule', 'get_exams'}),
  availability({'find_free_time'}),
  exams(
    {'get_exams', 'check_conflicts'},
    {ChangeKind.addExam, ChangeKind.editExam},
  ),
  study({'get_schedule', 'get_exams', 'find_free_time', 'check_conflicts'}),
  statistics({'get_statistics'});

  const OperationScope(this.tools, [this.changes = const {}]);
  final Set<String> tools;
  final Set<ChangeKind> changes;
}

/// 宿主统一检查原始和派生数据的读取依赖。
class AiCapabilityPolicy {
  const AiCapabilityPolicy({this.disabled = const {}});

  static const allowAll = AiCapabilityPolicy();

  final Set<AiCapability> disabled;

  bool allows(AiCapability capability) => !disabled.contains(capability);

  bool allowsTool(String toolName) {
    return switch (toolName) {
      'get_schedule' || 'get_statistics' => allows(AiCapability.readSchedule),
      'get_exams' => allows(AiCapability.readExams),
      'find_free_time' =>
        allows(AiCapability.findFreeTime) &&
            allows(AiCapability.readSchedule) &&
            allows(AiCapability.readExams),
      'check_conflicts' =>
        allows(AiCapability.readSchedule) && allows(AiCapability.readExams),
      _ => false,
    };
  }

  Set<String> allowedTools(OperationScope scope, Set<String>? queries) => {
    for (final name in scope.tools)
      if ((queries == null || queries.contains(name)) && allowsTool(name)) name,
  };

  /// 检查某个记忆工具是否被能力策略允许。
  bool allowsMemoryTool(String toolName) => switch (toolName) {
    'search_context' ||
    'read_context' ||
    'get_memory' ||
    'list_memory_paths' ||
    'read_memory_path' => allows(AiCapability.readMemory),
    'update_memory' || 'forget_memory' => allows(AiCapability.writeMemory),
    _ => false,
  };

  bool allowsKind(ChangeKind kind) =>
      allows(AiCapability.proposeChanges) &&
      switch (kind) {
        ChangeKind.addCourse ||
        ChangeKind.adjustCourse => allows(AiCapability.readSchedule),
        ChangeKind.addExam ||
        ChangeKind.editExam => allows(AiCapability.readExams),
      };

  bool allowsChange(AiChange change, Set<ChangeKind> scope) {
    final kind = ChangeKind.of(change);
    return scope.contains(kind) && allowsKind(kind);
  }

  List<String> serializeDisabled() => [for (final c in disabled) c.name];

  AiCapabilityPolicy copyWith({Set<AiCapability>? disabled}) =>
      AiCapabilityPolicy(disabled: disabled ?? this.disabled);
}
