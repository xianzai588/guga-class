import 'package:flutter/material.dart';

import '../../workspaces/workspace.dart';
import 'card_model.dart';
import 'card_state.dart';
import 'cards.dart';

/// 附在完整版系统提示中的原生卡片协议，指导模型输出 ```guga-card 代码块。
const String gugaCardProtocolPrompt =
    '原生卡片：展示空闲时段、考试倒计时、某日课程、复习计划、任务清单或课时统计时，可在回复中附一个 ```guga-card 代码块，内容为 {"type":"...","data":{...}}。'
    '支持 6 种 type：'
    'free_time（{"title":"","from":"YYYY-MM-DD","to":"YYYY-MM-DD","min_minutes":120}）、'
    'exam_countdown（{"title":"","from":"YYYY-MM-DD","to":"YYYY-MM-DD"}）、'
    'schedule（{"title":"","date":"YYYY-MM-DD"}）、'
    'study_plan（{"id":"","title":"","items":[{"id":"1","date":"YYYY-MM-DD","start":"14:00","end":"16:00","subject":"","task":""}]}）、'
    'checklist（{"id":"","title":"","items":[{"id":"1","text":"","note":""}]}）、'
    'chart（{"title":"","style":"bar"或"donut","from":"YYYY-MM-DD","to":"YYYY-MM-DD"}）。'
    '时间、倒计时、冲突和课时由本地重新计算，不要伪造数值；变动确认仍用 json 围栏块，网页预览仍用 html 围栏块。';

/// 解析并分发渲染 `guga-card` 代码块；解析失败时调用 [fallback] 退回 Markdown 原样显示。
class GugaCardRenderer extends StatelessWidget {
  const GugaCardRenderer({
    super.key,
    required this.raw,
    required this.term,
    required this.state,
    this.actions = const GugaCardActions(),
    required this.fallback,
    this.streaming = false,
    this.workspaceId,
    this.sessionId,
    this.messageId,
  });

  final String raw;
  final LocalTerm term;
  final CardStateStore state;
  final GugaCardActions actions;
  final WidgetBuilder fallback;
  final bool streaming;
  final String? workspaceId;
  final String? sessionId;
  final String? messageId;

  @override
  Widget build(BuildContext context) {
    final spec = parseGugaCard(raw, term);
    if (spec == null) return fallback(context);
    return switch (spec) {
      FreeTimeCardSpec s => FreeTimeCard(s, actions: actions),
      ExamCountdownCardSpec s => ExamCountdownCard(s, actions: actions),
      ScheduleCardSpec s => ScheduleCard(s, actions: actions),
      StudyPlanCardSpec s => StudyPlanCard(
        s,
        state: state,
        actions: actions,
        workspaceId: workspaceId,
        sessionId: sessionId,
        messageId: messageId,
      ),
      ChecklistCardSpec s => ChecklistCard(
        s,
        state: state,
        workspaceId: workspaceId,
        sessionId: sessionId,
        messageId: messageId,
      ),
      ChartCardSpec s => ChartCard(s),
    };
  }
}
