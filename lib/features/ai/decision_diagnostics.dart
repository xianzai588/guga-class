import 'dart:convert';

import 'package:flutter/foundation.dart';

enum ReplanReason {
  userCorrection,
  sourceInvalidated,
  authorizationChanged,
  toolSetChanged,
  externalPolicyChanged,
  capacityExceeded,
  providerWindowReduced,
  toolProtocolFallback,
  parameterFallback,
  modelChanged,
}

/// 开发控制台只接收固定枚举、开关和计量。绝不保留消息、工具参数、错误原文或连接配置。
class DecisionDiagnostics {
  String skill = 'free';
  int? selectedHistory;
  int? historyUs, firstDispatchMs;
  int? handbookBytes, systemBytes;
  bool skillOffered = false;
  int mcpEnabled = 0;
  int? mcpSchemaBytes;
  List<int> mcpDiscovered = const []; // 只记本轮目录序号，不记录服务内容。
  List<String> skillLoadedIds = const [];
  int skillLoadedBytes = 0, skillOmitted = 0;
  String? skillFallbackReason;
  bool newTopic = false;
  int _system = 0, _messages = 0, _tools = 0, _repair = 0, _calls = 0;

  int _transientRetries = 0;
  final _replans = <String, int>{};

  void replan(ReplanReason reason) =>
      _replans.update(reason.name, (n) => n + 1, ifAbsent: () => 1);

  void request(List messages, List tools, {bool transientRetry = false}) {
    _calls++;
    if (transientRetry) _transientRetries++;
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

  Map<String, Object> get snapshot => {
    'skill': skill,
    'newTopic': newTopic,
    if (historyUs != null) 'historyUs': historyUs!,
    if (firstDispatchMs != null) 'firstDispatchMs': firstDispatchMs!,
    if (selectedHistory != null) 'selectedHistory': selectedHistory!,
    'systemChars': _system,
    'messagesChars': _messages,
    'schemasChars': _tools,
    'repairChars': _repair,
    'calls': _calls,
    if (skillOmitted > 0) 'skillOmitted': skillOmitted,
    if (_transientRetries > 0) 'transientRetries': _transientRetries,
    if (_replans.isNotEmpty) 'replans': Map<String, int>.unmodifiable(_replans),
  };

  void finish({
    required bool failed,
    required bool stopped,
    Map<String, int> usage = const {},
  }) {
    if (kDebugMode) {
      debugPrint(
        '[GugaDecision] ${jsonEncode({...snapshot, ...usage, 'status': stopped
            ? 'cancelled'
            : failed
            ? 'failed'
            : 'completed'})}',
      );
    }
  }
}
