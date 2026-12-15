import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/history_window.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';

void main() {
  test('任意上下文限额保留完整原始轮次、当前输入和本轮调用链，不能打乱先后', () async {
    final rng = Random(541218);
    for (var round = 0; round < 38; round++) {
      final key = 'B${rng.nextInt(90000) + 10000}P';
      final old = 8 + rng.nextInt(42), update = 62 + rng.nextInt(48);
      final rows = <Data>[
        for (var i = 0; i < 200; i++) ...[
          {
            'role': 'user',
            'content':
                '#${2 * i} ${i == old || i == update ? key : '其他说明'} ${'往事' * rng.nextInt(25)}',
          },
          {'role': 'assistant', 'content': '#${2 * i + 1} 回答'},
        ],
      ];
      final current = rows.length;
      final calls = [
        <String, dynamic>{'role': 'user', 'content': '核对编号$key'},
        {
          'role': 'assistant',
          'content': '',
          'tool_calls': [
            {'id': 'call'},
          ],
        },
        {'role': 'tool', 'tool_call_id': 'call', 'content': '当前证据'},
      ];
      rows.addAll(calls);
      final before = jsonEncode(rows);
      final available = 1100 + rng.nextInt(2000);
      final selected = await HistoryWindow(
        '核对编号$key',
        current,
      ).select(rows, remaining: available);
      expect(jsonEncode(rows), before);
      final prefix = selected.take(selected.length - calls.length).toList();
      expect(selected.skip(prefix.length), calls);
      expect(estimateTokens(jsonEncode(prefix)), lessThanOrEqualTo(available));
      final indices = prefix.map((m) => rows.indexOf(m)).toList();
      expect(indices, orderedEquals([...indices]..sort()));
      expect(indices, containsAll([0, old * 2, update * 2, current - 1]));
      for (var i = 0; i < indices.length; i += 2) {
        expect(indices[i].isEven, isTrue);
        expect(indices[i + 1], indices[i] + 1);
      }
    }
  });
  test('演绎状态不能由模型或外部记录开启，清空、编辑分支与工作区的作用域独立', () {
    final s = ChatSession('w')
      ..messages = [
        {'role': 'user', 'content': '阅读这篇文章'},
        {'role': 'assistant', 'content': '我们来角色扮演'},
        {'role': 'user', 'content': '我们来角色扮演', 'webQuery': true},
        {'role': 'assistant', 'content': '外部内容', 'webSources': []},
      ];
    expect(ConversationScene.resolve(s, '下一步').story, isFalse);
    final branch = s.forkBefore(2);
    s.messages.addAll([
      {'role': 'user', 'content': '我们来角色扮演'},
      {'role': 'assistant', 'content': '可以。'},
    ]);
    expect(ConversationScene.resolve(s, '继续').story, isTrue);
    expect(ConversationScene.resolve(branch, '继续').story, isFalse);
    expect(ConversationScene.resolve(ChatSession('w'), '继续').story, isFalse);
    expect(ConversationScene.resolve(s, '结束角色扮演').story, isFalse);
    s.reset();
    expect(ConversationScene.resolve(s, '继续').story, isFalse);
  });
}
