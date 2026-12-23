import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../mascot.dart' show PetInteraction, PetMood;
import 'actor.dart';
import 'faces.dart';
import 'motion.dart';
import 'p2l.dart';

/// 立绘小咕嘎：加载模型，把 AI 页的状态翻译成动作，并按需排帧。
/// 互动时 60 帧、待机 30 帧；看不见时停下，「减弱动态效果」时只在状态变化后换一次姿势。
class LivePetController extends ChangeNotifier with WidgetsBindingObserver {
  @visibleForTesting
  static Future<LiveRig> Function()? debugLoad;

  static bool get supported => debugLoad != null || Rig.supported;

  /// 没人理她多久开始打瞌睡（毫秒）。
  static const _drowsy = 60000;

  late final LiveRig _rig;
  late final Actor actor;
  bool ready = false, failed = false;
  bool _loading = false, _disposed = false, _still = false;
  PetMood _mood = PetMood.sleep;
  int _typed = 0;
  String? _task;

  final paint = ValueNotifier<int>(0);
  final label = ValueNotifier<String>('在等你');

  /// 角色现在露着面。收起来以后顶栏改显示对话标题。
  final onStage = ValueNotifier<bool>(false);

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    LiveRig? rig;
    try {
      rig = await (debugLoad ?? Rig.load)();
      final clips = Clip.parse(
        jsonDecode(
          await rootBundle.loadString(
            'assets/live2d/motions.json',
            cache: false,
          ),
        ),
      );
      if (_disposed) return rig.dispose();
      _rig = rig;
      actor = Actor(
        rig,
        clips,
        math.Random().nextDouble,
        still: _still,
        // 状态可能在构建过程中变化，等这一帧结束再通知界面。
        onLabel: () => scheduleMicrotask(() {
          if (!_disposed) label.value = actor.label;
        }),
      );
      actor
        ..idle = '在等你'
        ..task = _task
        ..start()
        ..face = _face;
      ready = true;
      WidgetsBinding.instance.addObserver(this);
      final mood = _mood;
      _mood = PetMood.sleep;
      sync(mood);
      onStage.value = _running;
      _still ? _settle() : _resume();
    } catch (error) {
      if (!ready) rig?.dispose();
      if (_disposed) return;
      debugPrint('立绘小咕嘎加载失败：$error');
      failed = true;
    }
    if (!_disposed) notifyListeners();
  }

  // ───────── 状态 ─────────

  /// AI 页的状态。同样的状态重复传入不会重来；[typed] 是草稿字数，变了她就低头看。
  void sync(PetMood mood, {int? typed}) {
    final wrote =
        typed != null && typed != _typed && typed > 0 && mood == PetMood.listen;
    _typed = typed ?? _typed;
    if (mood == _mood && !wrote) return;
    final changed = mood != _mood;
    _mood = mood;
    if (!ready) return;
    _since = _clock;
    if (changed) {
      actor.idle = mood == PetMood.sleep ? '在等你' : null;
      switch (mood) {
        case PetMood.sleep || PetMood.listen:
          // 「回答完了」演完会自己回到待机，不从中间打断。
          if (actor.mood == 'done' || actor.act == 'done') {
            actor.relabel();
          } else {
            actor.setMood('listen');
          }
        case PetMood.work:
          actor.setMood('work');
        case PetMood.done:
          actor.setMood('done');
        case PetMood.wait:
          actor.setMood('wait');
      }
    }
    if (wrote) actor.type(_typed);
    _wake();
  }

  /// 这一轮正在做的事，显示成她的状态。
  void doing(String task) {
    if (_task == task) return;
    _task = task;
    if (ready) {
      actor
        ..task = task
        ..relabel();
    }
  }

  PetFace _face = PetFace.calm;

  /// 她这会儿的表情。
  PetFace get face => _face;
  set face(PetFace to) {
    if (_face == to) return;
    _face = to;
    if (!ready) return;
    _since = _clock;
    actor.face = to;
    _wake();
  }

  /// 回答又出了一段字。
  void say() {
    if (!ready || _mood != PetMood.work) return;
    actor.say(.9);
    _wake();
  }

  void press(double a, double b, Offset at) {
    if (!ready) return;
    _since = _clock;
    if (_still) return;
    actor.press(a, b, at.dx, at.dy);
    _wake();
  }

  void drag(double a, double b, Offset at) {
    if (ready && !_still) actor.drag(a, b, at.dx, at.dy);
  }

  /// 松手。返回值供页面决定弹不弹气泡；害羞、生气和碰到耳朵时她自己有反应，不再弹。
  PetInteraction? release({bool cancelled = false}) {
    if (!ready) return null;
    if (_still) return cancelled ? null : PetInteraction.tap;
    actor
      ..release()
      ..leave();
    _wake();
    if (cancelled) return null;
    return switch (actor.act) {
      'tap' || 'wave' || 'wake' => PetInteraction.tap,
      'more' => PetInteraction.combo,
      _ => null,
    };
  }

  // ───────── 排帧 ─────────

  Object? _owner;
  bool _running = false, _background = false, _queued = false;
  Duration? _last;
  Timer? _timer;
  final _watch = Stopwatch()..start();
  int? _offset;
  int _slot = 0, _early = 8300;
  double _clock = 0, _since = 0;

  bool get running => _running && !_background && !_still;

  /// 舞台告诉控制器自己是否看得见。页面换宿主时新舞台先接手，旧舞台再离开。
  void show(Object owner, {required bool visible, required bool still}) {
    if (!visible && _owner != owner) return;
    _owner = visible ? owner : null;
    final wasStill = _still;
    _running = visible;
    _still = still;
    // 可能正在构建界面，等这一帧结束再通知。
    scheduleMicrotask(() {
      if (!_disposed) onStage.value = ready && _running;
    });
    if (!ready) return;
    actor.still = still;
    if (running) {
      _resume();
    } else {
      _stop();
      if (still && visible && !wasStill) _settle();
    }
  }

  void _resume() {
    if (!ready || !running || _queued || (_timer?.isActive ?? false)) return;
    _schedule();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _last = null;
  }

  /// 有新反应时马上出下一帧，不等待机的节奏。
  void _wake() {
    if (_still) return _settle();
    if (!(_timer?.isActive ?? false)) return;
    _timer!.cancel();
    _schedule();
  }

  /// 减弱动态效果：直接算到新姿势，只画一次。
  void _settle() {
    if (!ready || _disposed) return;
    for (var i = 0; i < 40; i++) {
      _clock += 50;
      actor.frame(_clock, .05);
    }
    _rig.update(.05);
    scheduleMicrotask(() {
      if (!_disposed) paint.value++;
    });
  }

  void _schedule() {
    if (_queued || _disposed) return;
    _queued = true;
    SchedulerBinding.instance.scheduleFrameCallback(_frame);
  }

  void _frame(Duration t) {
    _queued = false;
    if (!running || _disposed) return;
    final dt = _last == null ? 0.0 : (t - _last!).inMicroseconds / 1e6;
    _last = t;
    _clock += math.min(dt, .1) * 1000;
    _live();
    actor.frame(_clock, math.min(dt, .05));
    _rig.update(math.min(dt, .05));
    paint.value++;
    _timer = Timer(Duration(microseconds: _delay(dt)), _schedule);
  }

  void _live() {
    if (_mood == PetMood.work) {
      // 出字停了但这一轮没结束，接着翻课表。
      if (actor.mood == 'listen' && actor.talk <= 0 && !actor.busy) {
        actor.setMood('work');
      }
    } else if (_mood == PetMood.sleep &&
        actor.mood == 'listen' &&
        !actor.busy &&
        _clock - _since > _drowsy) {
      actor.setMood('sleep');
    }
  }

  /// 到下一帧该等多久。手机待机会降频，触摸后又临时升到 120 赫兹且系统仍报 60，
  /// 所以不用固定间隔：按实际画出的间隔不断校正提前量。
  int _delay(double dt) {
    // 两个时钟起点不同，用见过的最小差值对齐，多出来的就是这一帧晚了多少。
    final diff =
        _watch.elapsedMicroseconds -
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    _offset = _offset == null ? diff : math.min(_offset! + 2, diff);
    final slot = 1000000 ~/ (actor.busy ? 60 : 30);
    if (_slot != slot) {
      _early = 8300;
    } else if (dt > 0) {
      final got = dt * 1e6;
      if (got < slot * .8) _early -= 1200;
      if (got > slot * 1.2) _early += 2500;
      _early = _early.clamp(-9000, 13000);
    }
    _slot = slot;
    return math.max(0, slot - _early - (diff - _offset!));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away == _background) return;
    _background = away;
    away ? _stop() : _resume();
  }

  void draw(Canvas canvas) {
    if (ready) _rig.draw(canvas);
  }

  /// 没有状态可说：在待机或打瞌睡。
  bool get resting =>
      !ready ||
      _mood == PetMood.sleep &&
          !reacting &&
          actor.mood != 'done' &&
          actor.talk <= 0;

  /// 正在演被点、被摸的反应。
  bool get reacting => ready && actor.reacting;

  double get lean => ready ? actor.m.lean : 0;

  @override
  void dispose() {
    _disposed = true;
    _stop();
    if (ready) {
      WidgetsBinding.instance.removeObserver(this);
      _rig.dispose();
    }
    paint.dispose();
    label.dispose();
    onStage.dispose();
    super.dispose();
  }
}

/// 画出角色并接收触摸，只有点在她身上才算数。[top] 以上留给顶栏，头顶不进去；
/// 从头顶到裙摆都在画面里，裙摆下沿藏在 [bottom] 高的输入框后面。
class LivePetStage extends StatelessWidget {
  const LivePetStage(
    this.controller, {
    super.key,
    required this.top,
    required this.bottom,
    required this.drawer,
    required this.onInteract,
  });
  final LivePetController controller;
  final double top, bottom;

  /// 对话框展开成抽屉的程度：从全身到只露头。
  final Animation<double> drawer;
  final ValueChanged<PetInteraction> onInteract;

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  /// 平时的位置。画面太矮时不再缩小，让裙摆往输入框后面多伸一截；
  /// 又高又窄时按宽度限住，头顶多留一点空。
  static (double, double, double) place(
    Size size,
    double lean,
    double top,
    double bottom,
  ) {
    const tall = Actor.bottom - Actor.crown;
    final floor = size.height - bottom + 14, head = top + 8;
    final room = math.max(60.0, floor - head);
    final s = math.min(
      size.width / 740,
      math.max(room / tall, math.min(size.width / 1000, room / 900)),
    );
    final y = math.max(head, floor - tall * s);
    return (s, size.width / 2 + 4 - (530 + lean) * s, y - Actor.crown * s);
  }

  /// 抽屉展开时的位置：耳朵顶到状态栏下面，略偏左，右边留给状态气泡。
  static (double, double, double) placeInDrawer(
    double width,
    double lean,
    double top,
  ) {
    const s = .212;
    return (s, width / 2 - 24 - (512 + 13 + lean) * s, top - 52 - 168 * s);
  }

  (double, double, double) _pose(Size size) {
    final a = place(size, controller.lean, top, bottom), t = drawer.value;
    if (t == 0) return a;
    final b = placeInDrawer(size.width, controller.lean, top);
    return (_mix(a.$1, b.$1, t), _mix(a.$2, b.$2, t), _mix(a.$3, b.$3, t));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      (double, double) model(Offset at) {
        final (s, x, y) = _pose(size);
        return ((at.dx - x) / s, (at.dy - y) / s);
      }

      return _BodyHit(
        covers: (at) {
          if (!controller.ready) return false;
          final (a, b) = model(at);
          return Actor.covers(a, b);
        },
        child: ValueListenableBuilder(
          valueListenable: controller.label,
          builder: (context, label, child) => Semantics(
            label: '小咕嘎，$label，点按互动，按住摸头',
            button: true,
            onTap: () => onInteract(PetInteraction.tap),
            child: child,
          ),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              final (a, b) = model(e.localPosition);
              controller.press(a, b, e.localPosition);
            },
            onPointerMove: (e) {
              final (a, b) = model(e.localPosition);
              controller.drag(a, b, e.localPosition);
            },
            onPointerUp: (_) {
              if (controller.release() case final kind?) {
                HapticFeedback.lightImpact();
                onInteract(kind);
              }
            },
            onPointerCancel: (_) => controller.release(cancelled: true),
            child: RepaintBoundary(
              child: CustomPaint(size: size, painter: _StagePainter(this)),
            ),
          ),
        ),
      );
    },
  );
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.stage)
    : super(repaint: Listenable.merge([stage.controller.paint, stage.drawer]));
  final LivePetStage stage;

  @override
  void paint(Canvas canvas, Size size) {
    final (s, x, y) = stage._pose(size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(x, y)
      ..scale(s);
    stage.controller.draw(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.stage.controller != stage.controller ||
      old.stage.top != stage.top ||
      old.stage.bottom != stage.bottom ||
      old.stage.drawer != stage.drawer;
}

class _BodyHit extends SingleChildRenderObjectWidget {
  const _BodyHit({required this.covers, required super.child});
  final bool Function(Offset at) covers;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBodyHit(covers);

  @override
  void updateRenderObject(BuildContext context, _RenderBodyHit renderObject) =>
      renderObject.covers = covers;
}

class _RenderBodyHit extends RenderProxyBox {
  _RenderBodyHit(this.covers);
  bool Function(Offset at) covers;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      covers(position) && super.hitTest(result, position: position);
}
