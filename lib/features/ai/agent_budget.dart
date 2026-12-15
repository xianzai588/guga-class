import 'dart:async';

import '../../ai_endpoint.dart';

/// 每次发送创建一个预算。只在即将提交 HTTP 请求时记账，兼容重试和辅助请求共用计数。
class AgentBudget {
  AgentBudget({this.deadline = const Duration(minutes: 3)});

  static const maxModels = 9, maxSearches = 3, maxPages = 2;
  final Duration deadline;
  final _elapsed = Stopwatch()..start();
  int _models = 0, _searches = 0, _pages = 0;
  final _stopped = Completer<void>();
  bool get _cancelled => _stopped.isCompleted;
  bool get expired => _elapsed.elapsed >= deadline;
  Duration get remaining => expired ? Duration.zero : deadline - _elapsed.elapsed;
  bool get active => !_cancelled && !expired;
  void cancel() {
    if (!_cancelled) _stopped.complete();
  }

  /// 停止只终止本地等待。供应商仍可能处理已经发出的请求。
  Future<T> wait<T>(Future<T> work) => Future.any([
    work,
    _stopped.future.then<T>((_) => throw const AiEndpointException('已停止')),
  ]);

  void check({bool model = false, bool search = false, bool page = false}) {
    if (_cancelled) throw const AiEndpointException('已停止');
    if (expired) throw const AiEndpointException('已达到任务时限');
    if (model && _models >= maxModels) {
      throw const AiEndpointException('模型请求次数已达上限');
    }
    if (search && _searches >= maxSearches) {
      throw const AiEndpointException('搜索次数已达上限');
    }
    if (page && _pages >= maxPages) throw const AiEndpointException('读页次数已达上限');
  }

  void model() {
    check(model: true);
    _models++;
  }

  void search({required bool responses}) {
    // Responses 搜索本身也会调用模型。
    check(model: responses, search: true);
    _searches++;
    if (responses) _models++;
  }

  void page() {
    check(page: true);
    _pages++;
  }

  Map<String, int> get counts => {
    'modelRequests': _models,
    'searchRequests': _searches,
    'pageRequests': _pages,
  };
}
