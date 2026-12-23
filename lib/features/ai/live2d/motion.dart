// 小咕嘎立绘的动作引擎，和网页样片 v7 逐帧一致：新动作立刻以全力开始，旧姿势和旧速度的差值按临界阻尼衰减
import 'dart:math' as math;

typedef Rnd = double Function();

/// 动作引擎只需要会“设参数”的对象，测试时可以换成记录器。
abstract class ParamSink {
  Map<String, int> get params;
  void set(int index, double value);
}

extension SinkById on ParamSink {
  void setId(String id, double v) {
    final i = params[id];
    if (i != null) set(i, v);
  }
}

const _head = ['ParamAngleX', 'ParamAngleY', 'ParamAngleZ'];
const _body = [
  'ParamBodyAngleX',
  'ParamBodyAngleY',
  'ParamBodyAngleZ',
  'ParamBodyLean',
];
const _lag = {
  'ParamBodyAngleX': .06,
  'ParamBodyAngleY': .03,
  'ParamBodyAngleZ': .07,
  'ParamTailWag': .09,
  'ParamBodyLean': .04,
  'ParamCheek': .05,
};
final _face = RegExp('^ParamEye|Brow|Mouth'),
    _eyeOpen = RegExp('Eye.Open'),
    _unit = RegExp('MouthOpenY|Cheek|Smile|Squint'),
    _sleepy = RegExp('^(sleep|wake)');

double _rate(String k) => _head.contains(k)
    ? 14
    : _body.contains(k)
    ? 11
    : _face.hasMatch(k)
    ? 26
    : k.contains('Ear')
    ? 20
    : 12;
(double, double) _range(String k) => _head.contains(k)
    ? (-30, 30)
    : _body.contains(k)
    ? (-10, 10)
    : _eyeOpen.hasMatch(k)
    ? (0, 1.4)
    : _unit.hasMatch(k)
    ? (0, 1)
    : (-1, 1);
double clampD(double v, double a, double b) => math.max(a, math.min(b, v));

class Clip {
  Clip(this.d, this.loop, this.c);
  final double d;
  final bool loop;
  final Map<String, List<List<double>>> c;
  static Map<String, Clip> parse(Map<String, dynamic> j) => {
    for (final e in j.entries)
      e.key: Clip(
        (e.value['d'] as num).toDouble(),
        e.value['loop'] == true || e.value['loop'] == 1,
        {
          for (final k in (e.value['c'] as Map<String, dynamic>).entries)
            k.key: [
              for (final q in k.value as List)
                [for (final v in q as List) (v as num).toDouble()],
            ],
        },
      ),
  };
}

/// 一串弹簧：根部跟着头和身体，后一节追前一节。
class Chain {
  Chain(this.p, List<String> ids, this.w, this.z, this.g, Rnd rnd)
    : i = [
        for (final k in ids)
          if (p.params[k] != null) p.params[k]!,
      ],
      x = [
        for (final _ in ids) [0.0, 0.0],
      ],
      ph = rnd() * 9;
  final ParamSink p;
  final List<int> i;
  final double w, z, ph;
  final List<double> g;
  final List<List<double>> x;
  bool first = true;

  void step(double h, double dt, double n, double hang, double air) {
    if (first) {
      for (final s in x) {
        s[0] = h;
      }
      first = false;
    }
    final d = dt / 4;
    for (var q = 0; q < 4; q++) {
      var up = h;
      for (var j = 0; j < x.length; j++) {
        final s = x[j], ww = w * (1 - .12 * j);
        s[1] += (ww * ww * (up - s[0]) - 2 * z * ww * s[1]) * d;
        s[0] += s[1] * d;
        up = s[0];
      }
    }
    var up = h;
    for (var j = 0; j < i.length; j++) {
      final s = x[j],
          v =
              -(s[0] - up) * g[j] +
              hang * (j + 1) * .09 +
              air *
                  (.05 + .09 * j) *
                  (math.sin(n * 1.05 + ph - j * .8) +
                      .5 * math.sin(n * 1.9 + ph * 2 - j));
      up = s[0];
      p.set(i[j], _tanh(v));
    }
  }
}

double _tanh(double v) => v > 18
    ? 1
    : v < -18
    ? -1
    : (math.exp(2 * v) - 1) / (math.exp(2 * v) + 1);

class Track {
  Track(this.w, this.range, this.lag);
  double o = 0, ov = 0, px = 0, pv = 0, b = 0, bv = 0;
  final double w, lag;
  final (double, double) range;
}

class Motion {
  Motion(this.p, this.clips, this.rnd) {
    final all = <String>{'ParamBow', for (final c in clips.values) ...c.c.keys};
    keys = [
      for (final k in all)
        if (p.params.containsKey(k)) k,
    ];
    s = {for (final k in keys) k: Track(_rate(k), _range(k), _lag[k] ?? 0)};
    nt = rnd() * 99;
    Chain g(String pre, int n, double w, double z, List<double> gain) =>
        Chain(p, [for (var i = 1; i <= n; i++) '$pre$i'], w, z, gain, rnd);
    const back = 'ParamBack_f569c6_', front = 'ParamFront_8d4cf0_';
    hair = [
      for (final (i, k) in 'LCR'.split('').indexed)
        g('$back$k', 3, 8.6 - .5 * i, .42, const [1.1, 1.15, 1.15]),
      for (final (i, k) in 'LCR'.split('').indexed)
        g('$front$k', 2, 11 + .7 * i, .36, const [1.6, 1.9]),
    ];
    ribbon = g('ParamRibbon_f9fca1_', 3, 12, .38, const [1.3, 1.5, 1.7]);
    tail = g('ParamAnimalTail_38313c_', 3, 11, .5, const [.5, .55, .6]);
    up = [
      for (final (i, k) in const [
        'ParamBack_f569c6_Y',
        'ParamFront_8d4cf0_Y',
        'ParamRibbon_f9fca1_Y',
        'ParamAnimalTail_38313c_Y',
      ].indexed)
        Chain(p, [k], 8 + .6 * i, .38, const [.75], rnd),
    ];
  }
  final ParamSink p;
  final Map<String, Clip> clips;
  final Rnd rnd;
  late final List<String> keys;
  late final Map<String, Track> s;
  late final List<Chain> hair, up;
  late final Chain ribbon, tail;
  late double nt;
  String? id;
  double t = 0, slow = 1, lean = 0, tilt = 0, bph = 0, brate = .27, air = 1;
  Map<String, double> live = const {};
  Map<String, double>? vow;
  bool quiet = false;
  final bow = [0.0, 0.0], tw = [0.0, 0.0];
  final ear = {
    'L': [0.0, 0.0],
    'R': [0.0, 0.0],
  };
  double bkT = 9, bkNext = 1.5, bkEx = 0;
  bool bkTwice = false;

  void blink() {
    if (bkT > .35) bkT = 0;
  }

  (double, double) at(String id, String k, double t) {
    final c = clips[id]!, q = c.c[k];
    if (q == null) return (_eyeOpen.hasMatch(k) ? 1 : 0, 0);
    if (c.loop) t = (t.remainder(c.d) + c.d).remainder(c.d);
    if (t <= q[0][0]) return (q[0][1], 0);
    final n = q.length - 1;
    if (t >= q[n][0]) return (q[n][1], 0);
    var a = 0, b = n;
    while (b - a > 1) {
      final m = (a + b) >> 1;
      if (q[m][0] <= t) {
        a = m;
      } else {
        b = m;
      }
    }
    final A = q[a],
        B = q[b],
        h = B[0] - A[0],
        u = (t - A[0]) / h,
        u2 = u * u,
        u3 = u2 * u;
    return (
      A[1] * (2 * u3 - 3 * u2 + 1) +
          h * A[2] * (u3 - 2 * u2 + u) +
          B[1] * (3 * u2 - 2 * u3) +
          h * B[2] * (u3 - u2),
      (A[1] * (6 * u2 - 6 * u) + B[1] * (6 * u - 6 * u2)) / h +
          A[2] * (3 * u2 - 4 * u + 1) +
          B[2] * (3 * u2 - 2 * u),
    );
  }

  void play(String id, [double t = 0, double slow = 1]) {
    this.id = id;
    this.t = t;
    this.slow = slow;
    for (final k in keys) {
      final q = s[k]!;
      final (x, v) = at(id, k, t - q.lag);

      q.o = q.b - x;
      q.ov = q.bv - v;
    }
  }

  static const _near = {
    'ParamAngleX': 1.0,
    'ParamAngleY': 1.0,
    'ParamAngleZ': 1.2,
    'ParamBodyAngleX': 1.0,
    'ParamBodyAngleY': 1.0,
    'ParamBodyAngleZ': 1.4,
    'ParamEyeBallX': 6.0,
    'ParamEyeBallY': 6.0,
    'ParamBrowForm': 4.0,
    'ParamMouthForm': 4.0,
  };

  /// 找循环里和现在的姿势、去势最像的一刻接上。
  double near(String id) {
    final c = clips[id]!;
    var best = 0.0, m = 1e9;
    for (var t = 0.0; t < c.d; t += .1) {
      if (at(id, 'ParamMouthOpenY', t).$1 > .05 ||
          id != 'sleep' && at(id, 'ParamEyeLOpen', t).$1 < .6) {
        continue;
      }
      var e = 0.0;
      for (final w in _near.entries) {
        final q = s[w.key]!;
        final (x, v) = at(id, w.key, t - q.lag);
        final a = w.value * (x - q.b), b = w.value * .12 * (v - q.bv);
        e += a * a + b * b;
      }
      if (e < m) {
        m = e;
        best = t;
      }
    }
    return best;
  }

  void kick(Map<String, double> o) =>
      o.forEach((k, v) => s[k]?.pv += v * 15 / .546);

  /// 身体歪一格，头跟着转多少弧度。
  static const headRoll = .0105;

  // 镜头和裙摆共用胯的位移，歪头不会拖动整幅画。
  static double hipShift(double x, double z) => .35 * x + .8 * z;

  void step(double dt, bool still) {
    t += dt;
    nt += dt;
    final n = nt, z = quiet ? .5 : 1.0, sin = math.sin;
    final noise = still
        ? const <String, double>{}
        : {
            'ParamAngleX': 1.1 * sin(n * 1.13) + .6 * sin(n * 2.07),
            'ParamAngleY': .8 * sin(n * 1.37 + 1) + .4 * sin(n * 2.6),
            'ParamAngleZ': .9 * sin(n * .83 + 2) + .5 * sin(n * 1.71),
            'ParamBodyAngleX': .6 * sin(n * .71 + 3),
            'ParamBodyAngleZ': .6 * sin(n * .93 + .6),
          };
    final f = <String, double>{}, h = dt / 4;
    for (final k in keys) {
      if (k == 'ParamBow') continue;
      final q = s[k]!;
      final (x, v) = at(id!, k, t - q.lag);
      final w = q.w * slow, e = math.exp(-w * dt), j = q.ov + w * q.o;
      q.o = (q.o + j * dt) * e;
      q.ov = (q.ov - w * j * dt) * e;
      q.b = x + q.o;
      q.bv = v + q.ov;
      for (var i = 0; i < 4; i++) {
        q.pv += (-225 * q.px - 15 * q.pv) * h;
        q.px += q.pv * h;
      }
      f[k] = clampD(
        q.b + q.px + (noise[k] ?? 0) * z + (live[k] ?? 0),
        q.range.$1,
        q.range.$2,
      );
    }
    double g(String k) => f[k]!;
    void add(String k, double v) => f[k] = f[k]! + v;
    final to =
        g('ParamBodyAngleX') * .09 +
        g('ParamBodyAngleZ') * .10 +
        g('ParamBodyAngleY') * .05 +
        g('ParamAngleX') * .012;
    for (var i = 0; i < 4; i++) {
      bow[1] += ((to - bow[0]) * 95 - bow[1] * 5.2) * h;
      bow[0] += bow[1] * h;
    }
    f['ParamBow'] = clampD((bow[0] - to) * 1.5, -1, 1);
    lean = hipShift(g('ParamBodyAngleX'), g('ParamBodyAngleZ'));
    tilt = g('ParamAngleZ') * math.pi / 180 + headRoll * g('ParamBodyAngleZ');
    add(
      'ParamAngleY',
      -math.min(3.0, s['ParamAngleX']!.bv.abs() * .03),
    ); // 转头走弧线
    if (g('ParamEyeLOpen') > .6 && !_sleepy.hasMatch(id!)) {
      final o = math.max(0.0, -g('ParamEyeBallY')) * .42; // 往下看时撑开眼皮
      add('ParamEyeLOpen', o);
      add('ParamEyeROpen', o);
    }
    final cl = clips[id]!,
        eyes = cl.loop || t > 1 && at(id!, 'ParamEyeLOpen', t).$1 > .9
            ? math.min(
                at(id!, 'ParamEyeLOpen', t).$1,
                at(id!, 'ParamEyeROpen', t).$1,
              )
            : 0.0;
    bkT += dt;
    bkNext -= dt;
    final ex = g('ParamEyeBallX');
    if ((ex - bkEx).abs() > .45) {
      bkEx = ex;
      if (rnd() < .6 && bkT > 1) blink();
    }
    bkEx += (ex - bkEx) * math.min(1.0, dt * 6);
    if (bkNext < 0 && !still) {
      if (eyes > .6) blink();
      bkTwice = !bkTwice && rnd() < .18;
      bkNext = bkTwice ? .32 : 1.8 + rnd() * 3.6;
    }
    final bt = bkT,
        c = bt < .07
            ? bt / .07
            : bt < .1
            ? 1.0
            : bt < .28
            ? 1 - (bt - .1) / .18
            : 0.0;
    if (c > 0 && eyes > .6) {
      final q = 1 - c * c * (3 - 2 * c);
      f['ParamEyeLOpen'] = g('ParamEyeLOpen') * q;
      f['ParamEyeROpen'] = g('ParamEyeROpen') * q;
      add('ParamBrowLY', -.12 * c);
      add('ParamBrowRY', -.12 * c);
      add('ParamAngleY', -.9 * c);
    }
    for (final k in const ['L', 'R']) {
      final e = ear[k]!, to = g('ParamCatEar$k');
      for (var i = 0; i < 4; i++) {
        e[1] += ((to - e[0]) * 900 - e[1] * 24) * h;
        e[0] += e[1] * h;
      }
      f['ParamCatEar$k'] = clampD(e[0], -1, 1);
    }
    for (var i = 0; i < 4; i++) {
      tw[1] += ((g('ParamTailWag') - tw[0]) * 260 - tw[1] * 17) * h;
      tw[0] += tw[1] * h;
    }
    f['ParamTailWag'] = clampD(tw[0], -1, 1);
    bph += dt * brate * 6.283;
    p.setId('ParamBreath', .5 - .5 * math.cos(bph));
    final sway =
            g('ParamAngleX') * .028 +
            g('ParamAngleZ') * .045 +
            g('ParamBodyAngleZ') * .07 +
            g('ParamBodyAngleX') * .03,
        hang = -g('ParamAngleZ') / 10,
        wind = still ? 0.0 : air;
    for (final c in hair) {
      c.step(sway, dt, n, hang, wind);
    }
    ribbon.step(sway * .8, dt, n, hang * .6, wind * .6);
    tail.step(
      g('ParamTailWag') * .9 + g('ParamBodyAngleZ') * .08,
      dt,
      n,
      0,
      wind * .5,
    );
    final vy =
        g('ParamAngleY') * .045 +
        g('ParamBodyAngleY') * .09 -
        g('ParamBodyLean') * .05;
    for (final c in up) {
      c.step(vy, dt, n, 0, 0);
    }
    vow?.forEach((k, v) => p.setId('Param$k', v));
    final m = g('ParamMouthOpenY');
    f['ParamMouthOpenY'] = m < .06
        ? 0
        : m < .26
        ? .2 + (m - .06) * .3
        : m; // 刚张开一点点时嘴线会断，跳过
    f.forEach(p.setId);
  }
}
