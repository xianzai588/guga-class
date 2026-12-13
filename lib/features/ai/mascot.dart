import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 小咕嘎的状态：空闲打瞌睡、查询中翻课表、回复完成、等你确认变动。
enum PetMood { sleep, work, done, wait }

/// 小咕嘎：按 App 图标画的 22×22 像素猫耳女仆，坐在 AI 页输入框上沿，跟着回复换动作。
/// 系统打开「减弱动态效果」时只画静止的第一帧。点一下蹦一下，长按交给 [onHide]。
class GugaPet extends StatefulWidget {
  const GugaPet({super.key, required this.mood, this.size = 56, this.onHide});
  final PetMood mood;
  final double size;
  final VoidCallback? onHide;

  @override
  State<GugaPet> createState() => _GugaPetState();
}

class _GugaPetState extends State<GugaPet> with TickerProviderStateMixin {
  /// 像素小人每秒换 3～4 帧就够，用定时器而不是每帧都跑的动画，省电。
  Timer? clock;
  int frame = 0;
  late final hop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    // 从输入框后面弹出来，快落稳时再蹦一下。
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        hop.forward(from: 0);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      clock?.cancel();
      clock = null;
      frame = 0;
    } else {
      clock ??= Timer.periodic(const Duration(milliseconds: 300), (_) {
        if (mounted) setState(() => frame = (frame + 1) % 4);
      });
    }
  }

  @override
  void didUpdateWidget(GugaPet old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood &&
        widget.mood == PetMood.done &&
        !MediaQuery.disableAnimationsOf(context)) {
      hop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    clock?.cancel();
    hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '小咕嘎，${_moodLabels[widget.mood]}',
    image: true,
    child: GestureDetector(
      onTap: () {
        if (!MediaQuery.disableAnimationsOf(context)) hop.forward(from: 0);
      },
      onLongPress: widget.onHide,
      child: SizedBox(
        width: widget.size,
        height: widget.size * 26 / 28,
        child: AnimatedBuilder(
          animation: hop,
          builder: (_, _) {
            // 蹦一下：先快后慢地上去再落下，最高 2 个像素。
            final up = hop.isAnimating
                ? (1 - (hop.value * 2 - 1).abs()) * 2
                : 0.0;
            return CustomPaint(
              painter: _PetPainter(
                widget.mood,
                frame,
                up,
                MediaQuery.devicePixelRatioOf(context),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// 小咕嘎的进出场：收起时往右下缩小、下沉并淡出，钻回输入框后面；
/// 出现时从同一处带回弹弹出。占的高度跟着一起收放，旁边的东西不会跳。
/// 「减弱动态效果」时只淡入淡出。完全收起后移除子组件，计时器随之停掉。
class PetPresence extends StatefulWidget {
  const PetPresence({super.key, required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  State<PetPresence> createState() => _PetPresenceState();
}

class _PetPresenceState extends State<PetPresence>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 220),
    value: widget.visible ? 1 : 0,
  );
  late final shape = CurvedAnimation(
    parent: controller,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(PetPresence old) {
    super.didUpdateWidget(old);
    if (old.visible == widget.visible) return;
    if (widget.visible) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  @override
  void dispose() {
    shape.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        final t = controller.value;
        if (t == 0 && !widget.visible) return const SizedBox.shrink();
        final s = reduce ? 1.0 : shape.value;
        final height = (reduce ? t : Curves.easeOutCubic.transform(t))
            .clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: !widget.visible,
          child: Align(
            alignment: Alignment.bottomCenter,
            widthFactor: 1,
            heightFactor: height,
            child: Opacity(
              opacity: Curves.easeOut.transform(t.clamp(0.0, 1.0)),
              child: Transform.translate(
                offset: Offset(0, (1 - s) * 8),
                child: Transform.scale(
                  scale: .6 + .4 * s,
                  // 缩放中心在小咕嘎脚底，像钻回输入框后面。
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

const _moodLabels = {
  PetMood.sleep: '在打瞌睡',
  PetMood.work: '在翻课表',
  PetMood.done: '回答完了',
  PetMood.wait: '等你确认',
};

const _palette = {
  'K': Color(0xff4a3b45),
  'H': Color(0xfff3dedf),
  'h': Color(0xffd6b2bb),
  'E': Color(0xfff29bb2),
  'W': Color(0xffffffff),
  'B': Color(0xff2a2229),
  'S': Color(0xffffeee6),
  'P': Color(0xffc24d86),
  'w': Color(0xffffffff),
  'p': Color(0xfff8a9b9),
  'M': Color(0xffc0506a),
  'D': Color(0xff2d2830),
  'G': Color(0xfff2c14e),
  'Y': Color(0xffffcc33),
  'O': Color(0xffe08a00),
  'C': Color(0xff34c759),
  'U': Color(0xff5b8def),
  'u': Color(0xffcfe0ff),
  'k': Color(0xff8a8a8e),
};

/// 左半边，右半边镜像。
const _half = [
  '....KK.....',
  '...KEEK.KKK',
  '...KEEKKWWW',
  '..KHEHBBKWK',
  '..KHHHBBHHH',
  '.KHHHHHHHHH',
  '.KHHhHHHHHH',
  'KHHhHHHhHHH',
  'KHhHHSSHSSS',
  'KHhHSSSSSSS',
  'KHhSKKKSSSS',
  'KHhSPwPSSSS',
  'KHhSPPPSSSS',
  'KHhSppSSSSM',
  '.KHhSSSSSSS',
  '.KHHhKKSSSS',
  '..KHHKWWWWG',
  '..KHhKDDWWW',
  '..KHhKDDWWW',
  '...KHKDDWWW',
  '....KKDDDWW',
  '.....KKKKKK',
];

const _faces = {
  PetMood.sleep: {
    10: 'KHhSSSSSSSS',
    11: 'KHhSKKKSSSS',
    12: 'KHhSSSSSSSS',
    13: 'KHhSppSSSSS',
  },
  PetMood.work: {10: 'KHhSSSSSSSS', 11: 'KHhSKKKSSSS', 12: 'KHhSPPPSSSS'},
  PetMood.done: {
    10: 'KHhSSKSSSSS',
    11: 'KHhSKSKSSSS',
    12: 'KHhSSSSSSSS',
    13: 'KHhSppSSSMM',
  },
  PetMood.wait: <int, String>{},
};

typedef _Px = (int, int, String);

/// 主体左上角在画布里的位置；画布 28×26，四周留给道具。
const _ox = 3, _oy = 3;

List<_Px> _card() => [
  for (var x = 6; x < 16; x++)
    for (var y = 17; y < 21; y++) (x, y, 'w'),
  for (var x = 6; x < 16; x++) ...[(x, 16, 'K'), (x, 21, 'K')],
  for (var y = 17; y < 21; y++) ...[(5, y, 'K'), (16, y, 'K')],
  (7, 18, 'U'),
  (8, 18, 'U'),
  (11, 19, 'u'),
  (12, 19, 'u'),
  (7, 20, 'u'),
  (14, 18, 'U'),
  (14, 20, 'u'),
];

const _paw = <_Px>[
  (20, 11, 'K'),
  (21, 11, 'K'),
  (19, 12, 'K'),
  (20, 12, 'H'),
  (21, 12, 'H'),
  (22, 12, 'K'),
  (19, 13, 'K'),
  (20, 13, 'H'),
  (21, 13, 'H'),
  (22, 13, 'K'),
  (20, 14, 'K'),
  (21, 14, 'K'),
  (19, 15, 'K'),
  (20, 15, 'D'),
  (19, 16, 'D'),
];

class _PetPainter extends CustomPainter {
  const _PetPainter(this.mood, this.frame, this.up, this.dpr);
  final PetMood mood;
  final int frame;
  final double up;

  /// 设备像素比：每个像素块按整数个物理像素画，边缘才锐利不发糊。
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final u = math.max(1, (size.width * dpr / 28).floor()) / dpr;
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.none;
    double snap(double v) => (v * dpr).roundToDouble() / dpr;
    void px(num x, num y, String c) {
      paint.color = _palette[c]!;
      final l = snap(x * u), t = snap(y * u);
      canvas.drawRect(
        Rect.fromLTRB(l, t, snap((x + 1) * u), snap((y + 1) * u)),
        paint,
      );
    }

    // 翻课表时身体上下点一下；完成时蹦。
    final bob = mood == PetMood.work && frame.isOdd ? -.5 : 0.0;
    final dy = _oy - up + bob;
    final face = _faces[mood]!;
    for (var y = 0; y < _half.length; y++) {
      final left = face[y] ?? _half[y];
      final row = left + left.split('').reversed.join();
      for (var x = 0; x < row.length; x++) {
        if (row[x] != '.') px(x + _ox, y + dy, row[x]);
      }
    }
    switch (mood) {
      case PetMood.sleep:
        // 两个 z 轮流出现。
        if (frame < 2) {
          for (final (x, y) in [(23, 5), (24, 5), (24, 6), (23, 7), (24, 7)]) {
            px(x, y, 'k');
          }
        } else {
          for (final (x, y) in [
            (25, 1),
            (26, 1),
            (27, 1),
            (26, 2),
            (25, 3),
            (26, 3),
            (27, 3),
          ]) {
            px(x, y, 'k');
          }
        }
      case PetMood.work:
        for (final (x, y, c) in _card()) {
          px(x + _ox, y + dy, c);
        }
        for (var i = 0; i <= frame % 4 && i < 3; i++) {
          px(22 + i * 2, 3, 'k');
        }
      case PetMood.done:
        for (final (x, y) in [
          (22, 6),
          (23, 7),
          (24, 6),
          (25, 5),
          (26, 4),
          (27, 3),
        ]) {
          px(x, y - up, 'C');
        }
        if (frame.isEven) {
          for (final (x, y) in [(1, 2), (0, 3), (1, 3), (2, 3), (1, 4)]) {
            px(x, y, 'Y');
          }
        }
      case PetMood.wait:
        // 举起的手左右摆，感叹号闪。
        final lift = frame.isOdd ? -1 : 0;
        for (final (x, y, c) in _paw) {
          px(x + _ox + (frame.isOdd ? 1 : 0), y + _oy + lift, c);
        }
        if (frame != 3) {
          for (final (x, y) in [
            (25, 0),
            (26, 0),
            (25, 1),
            (26, 1),
            (25, 2),
            (26, 2),
            (25, 4),
            (26, 4),
          ]) {
            px(x, y, 'O');
          }
        }
    }
  }

  @override
  bool shouldRepaint(_PetPainter old) =>
      old.mood != mood || old.frame != frame || old.up != up;
}
