import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 粘贴图片与「分享到咕嘎」的原生桥。原生端解码、摆正、按发送规则压缩成 JPEG。
class ImageImport {
  ImageImport._();

  static const _channel = MethodChannel('guga/images');

  /// 收到分享时加一。课表页据此切到 AI 页，AI 页据此取走待处理的图。
  static final shared = ValueNotifier(0);
  static List<String> _pending = const [];
  static bool get hasPending => _pending.isNotEmpty;
  static bool _listening = false;

  /// 应用启动时挂上；冷启动带进来的分享在这里取。
  static void listen() {
    if (_listening || defaultTargetPlatform != TargetPlatform.android) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _pull();
    });
    _pull();
  }

  static Future<void> _pull() async {
    try {
      final tokens = await _channel.invokeListMethod<String>('takeShared');
      if (tokens == null || tokens.isEmpty) return;
      _pending = List.unmodifiable([..._pending, ...tokens]);
      shared.value++;
    } catch (_) {}
  }

  /// 取走待处理的分享，一次分享只交出一次。
  static List<String> take() {
    final out = _pending;
    _pending = const [];
    return out;
  }

  static Future<bool> clipboardHasImage() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('clipboardHasImage') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 剪贴板里的图片登记成编号，之后剪贴板换了内容也还能按编号重试。
  static Future<String?> clipboardImage() async {
    try {
      return await _channel.invokeMethod<String>('clipboardImage');
    } catch (_) {
      return null;
    }
  }

  /// 按编号或原始字节读取一张图。读取失败返回 null。
  static Future<({Uint8List bytes, int width, int height})?> read({
    String? token,
    Uint8List? bytes,
    required bool original,
  }) async {
    try {
      final out = await _channel.invokeMapMethod<String, Object?>('read', {
        'token': ?token,
        'bytes': ?bytes,
        'original': original,
      });
      final data = out?['bytes'], w = out?['width'], h = out?['height'];
      if (data is! Uint8List || w is! int || h is! int) return null;
      return (bytes: data, width: w, height: h);
    } catch (_) {
      return null;
    }
  }
}
