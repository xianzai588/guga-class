import 'dart:async';
import 'dart:io';

import '../../ai_endpoint.dart';
import 'agent_budget.dart';
import 'completion.dart' show IncompleteCompletion;

/// 从发出请求等到首个有效输出，包含等待响应头。推理、摘要、正文和工具增量都算进度。
class ModelExchange {
  ModelExchange(this.client, this.budget);
  static const connectLimit = Duration(seconds: 15);
  static const firstLimit = Duration(seconds: 150);
  static const idleLimit = Duration(seconds: 45);

  final HttpClient client;
  final AgentBudget budget;
  Timer? _timer;
  static const _backoff = [Duration(seconds: 1), Duration(seconds: 3)];
  int _retries = 0;

  static Duration? _retryAfter(HttpClientResponse? response) {
    try {
      final value = response?.headers
          .value(HttpHeaders.retryAfterHeader)
          ?.trim();
      if (value == null) return null;
      final seconds = int.tryParse(value);
      if (seconds != null) {
        return seconds >= 0 && seconds <= 5 ? Duration(seconds: seconds) : null;
      }
      final delay = HttpDate.parse(value).difference(DateTime.now().toUtc());
      if (delay.isNegative) return Duration.zero;
      return delay <= const Duration(seconds: 5) ? delay : null;
    } on HttpException {
      return null;
    }
  }

  /// 兼容降级可重建信封，但共享这次模型调用的两次传输重试额度。
  /// [connected] 表示本轮已经连通过，此后建立连接失败多半是网络抖动，也可以重试。
  /// 接收阶段允许服务错误、首字节前断连及工具增量中断。本地检查和写入失败直接上抛。
  Future<T?> send<T>(
    AiEndpoint endpoint, {
    required FutureOr<void> Function(HttpClientRequest, bool retry) write,
    required Future<T> Function(int status, Stream<List<int>> bytes) read,
    required bool Function() canRetry,
    bool Function()? hasPendingToolCall,
    bool Function()? replanRetry,
    bool connected = false,
  }) async {
    var retry = false;
    while (true) {
      final HttpClientRequest request;
      try {
        request = await connect(endpoint);
      } on IOException {
        // 还没有发出任何内容，重连不会重复计费或重复执行。
        if (!connected ||
            _retries >= _backoff.length ||
            !budget.active ||
            !canRetry()) {
          rethrow;
        }
        await _pause(_backoff[_retries++]);
        if (!canRetry()) throw const AiEndpointException('已停止');
        continue;
      }
      try {
        await write(request, retry);
      } catch (_) {
        request.abort();
        rethrow;
      }
      HttpClientResponse? response;
      var received = false;
      try {
        return await receive(request, (res) {
          response = res;
          return read(
            res.statusCode,
            res.map((chunk) {
              if (chunk.isNotEmpty) received = true;
              return chunk;
            }),
          );
        });
      } on Exception catch (error) {
        final status = response?.statusCode;
        final disconnected = error is SocketException || error is HttpException;
        final transient = switch (status) {
          401 || 402 || 403 || 404 || 429 => false,
          500 || 502 || 503 || 504 || 529 => true,
          200
              when hasPendingToolCall?.call() == true &&
                  (disconnected || error is IncompleteCompletion) =>
            true,
          // 部分网关直接结束空响应，客户端不会抛出连接异常。
          200 when !received && error is AiEndpointException => true,
          _ when error is AiEndpointException => error.busy,
          null || 200 => !received && disconnected,
          _ => false,
        };
        if (!transient ||
            _retries >= _backoff.length ||
            !budget.active ||
            !canRetry()) {
          rethrow;
        }
        budget.check(model: true);
        final delay = _retryAfter(response) ?? _backoff[_retries];
        _retries++;
        await _pause(delay);
        if (!canRetry()) throw const AiEndpointException('已停止');
        // 剩最后一次请求时，调用方可在同一重试额度内重建只交付答案的信封。
        if (replanRetry?.call() == true) return null;
        retry = true;
      }
    }
  }

  Future<void> _pause(Duration delay) async {
    final ready = Completer<void>();
    final timer = Timer(delay, ready.complete);
    try {
      await budget.wait(ready.future);
    } finally {
      timer.cancel();
    }
    budget.check(model: true);
  }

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
