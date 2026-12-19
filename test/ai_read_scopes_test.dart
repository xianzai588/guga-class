import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/security/capabilities.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';

TurnDecision decide(
  String text, {
  Set<AiSkill> disabled = const {},
  bool attachment = false,
}) => TurnDecision.resolve(
  text: text,
  scene: const ConversationScene(),
  contextualInput: attachment,
  disabled: disabled,
);

void main() {
  const policy = AiCapabilityPolicy.allowAll;
  test('分别和特别没有拒绝含义，主技能为统计也允许实际空档卡片', () {
    final turn = decide('分别统计本周课时、考试和空档，特别关注考试时间。');
    expect(turn.skill, AiSkill.stats);
    expect(turn.explicitSkill, isNull);
    expect(turn.guidance, contains(AiSkill.freeTime));
    expect(turn.readTools, AiSkill.free.allowed);
    for (final name in ['find_free_time', 'get_statistics', 'get_exams']) {
      expect(turn.allowsQuery(name, policy), true);
    }
    expect(turn.allowsQuery('get_schedule', policy), true);
    final explicit = decide('/课时统计 分别统计本周课时、考试和空档');
    expect(explicit.readTools, {'get_statistics'});
    expect(explicit.changeKinds, isEmpty);
    expect(
      turn.allowsQuery(
        'find_free_time',
        const AiCapabilityPolicy(disabled: {AiCapability.readExams}),
      ),
      false,
    );
    expect(
      turn.allowsQuery(
        'find_free_time',
        const AiCapabilityPolicy(disabled: {AiCapability.readSchedule}),
      ),
      false,
    );
  });

  test('按明确拒绝收窄查询，不通过重叠技能或组合查询绕过', () {
    for (final (text, allowed) in <(String, Set<String>)>[
      ('不要统计课时，只查考试', {'get_exams'}),
      ('只看考试，不要读取课表', {'get_exams'}),
      ('只查课表，别看考场', {'get_schedule'}),
      ('统计课时，不用看空闲', {'get_statistics'}),
      ('别查考试，只看空档', {}),
      ('不要查询课时、考试和空闲', {}),
      ('不要看我的个人资料，只列课时', {}),
    ]) {
      final turn = decide(text);
      expect(turn.readTools, allowed, reason: text);
      expect(turn.schedule, allowed.isNotEmpty, reason: text);
      expect(turn.avoidSchedule, allowed.isEmpty, reason: text);
      for (final tool in AiSkill.free.allowed) {
        expect(
          turn.allowsQuery(tool, policy),
          allowed.contains(tool),
          reason: text,
        );
      }
    }
  });

  test('手选技能和附件不扩大查询，禁用工作流不撤销独立查询权限', () {
    const text = '统计课时和空闲';
    for (final turn in [
      decide('/课时统计 $text'),
      decide(text, attachment: true),
    ]) {
      expect(turn.readTools, {'get_statistics'});
      expect(turn.allowsQuery('find_free_time', policy), false);
    }
    final disabled = decide(text, disabled: {AiSkill.freeTime});
    expect(disabled.guidance, isNot(contains(AiSkill.freeTime)));
    expect(disabled.allowsQuery('find_free_time', policy), isTrue);
  });
}
