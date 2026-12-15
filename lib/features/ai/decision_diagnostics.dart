import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'reply_review.dart';

enum FigureDecision { absent, invalid, rejected, unsupported, accepted }

enum FigureReason {
  syntax,
  schema,
  incomplete,
  capability,
  runtime,
  mismatch,
  action,
  declined,
}

enum SupplementKind {
  none,
  localLookup,
  localSteps,
  localChart,
  localRelation,
  localGraph,
  localMatrix,
  localCurve,
  concept,
  repair,
  upgrade,
}

enum SupplementReason {
  notNeeded,
  missingEvidence,
  inconsistent,
  privateInput,
  tools,
  declined,
  inactive,
  budget,
  rejected,
  unavailable,
}

/// 开发控制台只接收固定枚举、开关和长度。绝不保留消息、工具参数、错误原文或连接配置。
class DecisionDiagnostics {
  String skill = 'free';
  int? selectedHistory;
  String depth = 'adaptive';
  bool teaching = false, newTopic = false, delivered = false;
  FigureDecision figure = FigureDecision.absent;
  Delivery delivery = Delivery.direct;
  ReviewResult review = ReviewResult.unnecessary;
  final _failures = <FigureReason>{};
  SupplementKind supplement = SupplementKind.none;
  SupplementReason? skipped;
  int _system = 0, _messages = 0, _tools = 0, _repair = 0, _calls = 0;

  void request(List messages, List tools) {
    _calls++;
    _system = (messages.first['content'] as String).runes.length;
    _messages = jsonEncode(messages).runes.length;
    _tools = tools.isEmpty ? 0 : jsonEncode(tools).runes.length;
    if (kDebugMode) {
      debugPrint(
        '[GugaDecision] request #$_calls system=$_system messages=$_messages schemas=$_tools',
      );
    }
  }

  void repairRequest(String prompt) {
    _repair = prompt.runes.length;
  }

  void observed(FigureDecision result, [FigureReason? reason]) {
    // 已通过结构校验的文档仍可能被后来到达的正文证伪。
    if (figure != FigureDecision.accepted || reason == FigureReason.mismatch) {
      figure = result;
    }
    if (reason != null) _failures.add(reason);
  }

  Map<String, Object> get snapshot => {
    'skill': skill,
    'teaching': teaching,
    'newTopic': newTopic,
    'depth': depth,
    if (selectedHistory != null) 'selectedHistory': selectedHistory!,
    'systemChars': _system,
    'messagesChars': _messages,
    'schemasChars': _tools,
    'repairChars': _repair,
    'calls': _calls,
    'modelFigure': figure.name,
    'delivery': delivery.name,
    'review': review.name,
    'validation': [for (final r in _failures) r.name],
    'supplement': supplement.name,
    if (skipped != null) 'reason': skipped!.name,
    'deliveredFigure': delivered,
  };

  void finish({required bool failed, required bool stopped}) {
    if (kDebugMode) {
      debugPrint(
        '[GugaDecision] ${jsonEncode({...snapshot, 'status': stopped
            ? 'cancelled'
            : failed
            ? 'failed'
            : 'completed'})}',
      );
    }
  }
}
