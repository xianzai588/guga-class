import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/files/document.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';
import 'package:guga_schedule/features/ai/web_search.dart';

void main() {
  test('用户明确拒绝所有工具覆盖任务路由、个人数据、记忆和单次搜索', () {
    for (final text in [
      '禁止使用工具，回忆我的偏好。',
      '不需要任何工具，结合我的课表。',
      '联网查新闻，但不要调用任何工具',
      '任何工具都不能用。',
      'Please do not use any tools.',
      'Explain this without calling tools.',
      'No tools, please.',
    ]) {
      final turn = TurnDecision.resolve(
        text: text,
        scene: const ConversationScene(),
        followingLesson: false,
        skill: AiSkill.free,
      );
      expect(turn.noTools, isTrue, reason: text);
      expect(turn.schedule || turn.memory, isFalse);
      expect(turn.avoidMemory && turn.avoidSchedule, isTrue);
      expect(turn.readTools, isEmpty);
      expect(turn.readScopes, isEmpty);
      expect(
        TurnInput.directSearch(ChatSession('w'), text, WebSearchMode.auto),
        isFalse,
      );
    }
    for (final text in [
      '禁止联网，可以用本地工具',
      '不使用任何搜索工具',
      '不要使用外部工具',
      '分别调用工具',
      '不要使用工具栏',
      'Do not use remote tools',
      '不用记忆，查询我的课程',
    ]) {
      expect(TurnDecision.declinesTools(text), isFalse, reason: text);
    }
    expect(
      TurnInput.directSearch(ChatSession('w'), '联网查新闻', WebSearchMode.auto),
      isTrue,
    );
  });

  test('工具拒绝覆盖强制联网和本轮文档读取，消息留在原会话但排除周期记忆整理', () {
    final session = ChatSession('scope');
    final settings = AiProfiles([
      {
        'url': 'https://example.org/v1',
        'web_mode': 'required',
        'model': 'example',
        'key': 'local',
      },
    ]);
    const request = '不用任何工具，直接推导一般公式';
    final turn = TurnInput.prepare(
      session: session,
      input: request,
      profiles: settings,
      files: [
        (
          name: 'notes.txt',
          image: null,
          mime: null,
          content: SelectedDocument.parse('txt', utf8.encode('私有文件正文')),
          view: null,
        ),
      ],
      disabled: const {},
      notice: fail,
    )!;
    expect(turn.canResearch, isFalse);
    expect(turn.fileTools(() => true), isEmpty);
    expect(turn.content, contains('一般公式'));
    expect(turn.content, isNot(contains('read_file')));
    expect(turn.content, isNot(contains('私有文件正文')));
    turn.recordQuestion(reviewOrigin: 'https://example.org');
    expect(session.messages.single['excludeFromReview'], isTrue);
    expect(session.messages.single, isNot(contains('reviewOrigin')));
  });
}
