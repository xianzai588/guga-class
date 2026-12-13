import '../../../ai_import.dart';
import '../skills.dart';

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

/// 统一能力策略：即使在自由对话技能下，也不能绕过被关闭的能力。
class AiCapabilityPolicy {
  const AiCapabilityPolicy({this.disabled = const {}});

  static const allowAll = AiCapabilityPolicy();

  final Set<AiCapability> disabled;

  bool allows(AiCapability capability) => !disabled.contains(capability);

  /// 检查某个本地课表/考试工具是否被技能与能力策略同时允许。
  bool allowsTool(AiSkill skill, String toolName) {
    if (!skill.allowed.contains(toolName)) return false;
    return switch (toolName) {
      'get_schedule' || 'get_statistics' => allows(AiCapability.readSchedule),
      'get_exams' => allows(AiCapability.readExams),
      'find_free_time' =>
        allows(AiCapability.findFreeTime) &&
            allows(AiCapability.readSchedule) &&
            allows(AiCapability.readExams),
      'check_conflicts' =>
        allows(AiCapability.readSchedule) || allows(AiCapability.readExams),
      _ => false,
    };
  }

  /// 检查某个记忆工具是否被能力策略允许。
  bool allowsMemoryTool(String toolName) => switch (toolName) {
    'search_memories' ||
    'get_memory' ||
    'list_memory_paths' ||
    'read_memory_path' => allows(AiCapability.readMemory),
    'update_memory' || 'forget_memory' => allows(AiCapability.writeMemory),
    _ => false,
  };

  /// 检查模型生成的课表/考试变更提案是否被技能与能力策略同时允许。
  /// 自由对话也必须遵守 `proposeChanges` 能力开关。
  bool allowsChange(AiSkill skill, AiChange change) {
    if (!allows(AiCapability.proposeChanges)) return false;
    return skill.permits(change);
  }

  Set<String> allowedToolsFor(AiSkill skill) => {
    for (final name in skill.allowed)
      if (allowsTool(skill, name)) name,
  };

  List<String> serializeDisabled() => [for (final c in disabled) c.name];

  AiCapabilityPolicy copyWith({Set<AiCapability>? disabled}) =>
      AiCapabilityPolicy(disabled: disabled ?? this.disabled);
}
