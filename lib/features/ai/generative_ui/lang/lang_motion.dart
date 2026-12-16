part of 'lang_view.dart';

const _entryTime = Duration(milliseconds: 180);

/// 一批新内容共用一个进度。画布只监听本图涉及的批次，已结束的
/// 批次不再发通知，不为每个图元创建 Widget 或动画控制器。
class _Arrival extends ValueNotifier<double> {
  _Arrival(this.start) : super(0);
  final Duration start;

  void advance(Duration now) {
    final t = (now - start).inMicroseconds / _entryTime.inMicroseconds;
    value = Curves.easeOut.transform(t.clamp(0.0, 1.0));
  }
}

class _StreamMotion {
  _StreamMotion(this.vsync);

  final TickerProvider vsync;
  Ticker? _ticker;

  void _tick(Duration elapsed) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    for (final batch in running) {
      batch.advance(now);
    }
    running.removeWhere((batch) => batch.value == 1);
    if (running.isEmpty) _ticker!.stop();
  }

  void dispose() => _ticker?.dispose();

  final running = <_Arrival>[];
  final seen = <String>{};
  final arrivals = <String, _Arrival>{};

  void update(List<GugaNode> roots, {required bool animate}) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final batches = <int, _Arrival>{};
    var shape = 0;
    void visit(GugaNode n, {bool parentNew = false, bool svg = false}) {
      // 单独收到 <title> 时还没有文字，等内容可见时再开始计时。
      if (const {'title', 'caption', 'text', 'label'}.contains(n.type) &&
          n.text.isEmpty &&
          n.children.isEmpty &&
          n.props['value'] == null &&
          n.props['text'] == null) {
        return;
      }
      final fresh = seen.add(n.path);
      final primitive = svg && !const {'g', 'marker', 'defs'}.contains(n.type);
      if (fresh &&
          animate &&
          (primitive || !svg && !parentNew && n.type != 'svg')) {
        final delay = primitive ? (shape++ * 8).clamp(0, 64) : 0;
        arrivals[n.path] = batches.putIfAbsent(
          delay,
          () => _Arrival(now + Duration(milliseconds: delay)),
        );
      }
      for (final child in n.children) {
        visit(child, parentNew: fresh, svg: svg || n.type == 'svg');
      }
    }

    for (final root in roots) {
      visit(root);
    }
    running.addAll(batches.values);
    if (running.isNotEmpty) {
      final ticker = _ticker ??= vsync.createTicker(_tick);
      if (!ticker.isActive) ticker.start();
    }
  }

  void finish() {
    _ticker?.stop();
    for (final batch in running) {
      batch.value = 1;
    }
    running.clear();
  }
}

Widget _reveal(String path, _Arrival batch, Widget child) =>
    ValueListenableBuilder<double>(
      key: ValueKey(path),
      valueListenable: batch,
      child: child,
      builder: (context, progress, content) {
        if (MediaQuery.disableAnimationsOf(context)) progress = 1;
        return Opacity(
          key: ValueKey('guga-entry-$path'),
          opacity: progress,
          child: Transform.translate(
            offset: Offset(0, 4 * (1 - progress)),
            child: content,
          ),
        );
      },
    );
