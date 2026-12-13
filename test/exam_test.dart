import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_import.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

void main() {
  test('LocalExam 持久化与 45 天窗口、已结束过滤', () {
    final term = LocalTerm.create('测试课表');
    final now = DateTime.utc(2026, 12, 13, 2, 0); // 北京时间 10:00
    term.saveExam(
      LocalExam(
        id: 'past',
        name: '已考完科目',
        date: '2026-12-09',
        start: '09:00',
        end: '11:00',
        location: 'A-101',
      ),
    );
    term.saveExam(
      LocalExam(
        id: 'near',
        name: '数字图像处理',
        date: '2026-12-19',
        start: '09:00',
        end: '11:00',
        location: 'XX-430',
        seat: '24号',
      ),
    );
    term.saveExam(
      LocalExam(
        id: 'far',
        name: '太远的考试',
        date: '2027-02-20',
        start: '09:00',
        end: '11:00',
      ),
    );

    final restored = LocalTerm.read(term.toJson());
    expect(restored.exams.length, 3);
    final upcoming = restored.upcomingExams(now);
    expect(upcoming.map((e) => e.name).toList(), ['数字图像处理']);
    final finished = restored.finishedExams(now);
    expect(finished.map((e) => e.name).toList(), ['已考完科目']);
  });

  test('AI 识别支持纯考试 JSON 与缺省结束时间补全', () {
    final term = LocalTerm.create('测试课表');
    const reply = '''
```json
{
  "courses": [],
  "exams": [
    {"name": "数字图像处理", "date": "2026-12-19", "start": "9:00", "end": "11:00", "location": "XX-430", "seat": "24号"},
    {"name": "无线通信系统", "date": "2026/12/22", "start": "14:00", "end": ""}
  ]
}
```
''';
    final changes = parseAiReply(reply, term);
    expect(changes.length, 2);
    expect(changes.every((c) => c.exam != null), isTrue);
    for (final c in changes) {
      c.applyTo(term);
    }
    expect(term.exams.length, 2);
    expect(term.exams.first.start, '09:00');
    expect(term.exams.first.seat, '24号');
    expect(term.exams.last.date, '2026-12-22');
    expect(term.exams.last.end, '16:00');
  });
}
