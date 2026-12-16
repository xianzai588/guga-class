import 'dart:async';
import 'dart:io';

import '../../ai_endpoint.dart';
import 'agent_budget.dart';

/// 从发出请求等到首个有效输出，包含等待响应头。推理、摘要、正文和工具增量都算进度。
class ModelExchange {
  ModelExchange(this.client, this.budget);
  static const connectLimit = Duration(seconds: 15);
  static const firstLimit = Duration(seconds: 150);
  static const idleLimit = Duration(seconds: 45);

  final HttpClient client;
  final AgentBudget budget;
  Timer? _timer;

  void _arm(Duration limit, String timeout) {
    _timer?.cancel();
    _timer = Timer(limit, () {
      if (!budget.active) return;
      budget.cancel(reason: '$timeout（${limit.inSeconds} 秒），已停止后续请求');
      client.close(force: true);
    });
  }

  Future<HttpClientRequest> connect(AiEndpoint e) async {
    budget.check(model: true);
    _arm(connectLimit, '模型连接超时');
    try {
      final req = await budget.wait(client.postUrl(chatCompletionsUri(e.url)));
      budget.check();
      return req;
    } on SocketException catch (error) {
      if (error.message.toLowerCase().contains('timed out')) {
        budget.cancel(reason: '模型连接超时，已停止后续请求');
        throw AiEndpointException(budget.stopReason!);
      }
      rethrow;
    } finally {
      _timer?.cancel();
    }
  }

  Future<T> receive<T>(
    HttpClientRequest request,
    Future<T> Function(HttpClientResponse) read,
  ) async {
    budget.check();
    _arm(firstLimit, '未收到任何输出，模型首字超时');
    try {
      final response = await budget.wait(request.close());
      budget.check();
      return await budget.wait(read(response));
    } finally {
      _timer?.cancel();
    }
  }

  void progress() {
    budget.check();
    _arm(idleLimit, '输出中途停滞，模型流式空闲超时');
  }
}
