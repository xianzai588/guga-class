import 'dart:math' as math;
import 'dart:typed_data';

import 'motion.dart';

double _smooth(double lo, double hi, double v) {
  final t = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

// 每根骨只允许旋转、平移和等比缩放。
class _Bone {
  double c = 1, s = 0, dx = 0, dy = 0;
  double x(double x, double y) => c * x - s * y + dx;
  double y(double x, double y) => s * x + c * y + dy;

  void place(double x, double y, double u, double v, double cos, double sin) {
    c = cos;
    s = sin;
    dx = u - c * x + s * y;
    dy = v - s * x - c * y;
  }

  void align(
    double x,
    double y,
    double u,
    double v,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final d = ax * ax + ay * ay;
    place(x, y, u, v, (ax * bx + ay * by) / d, (ax * by - ay * bx) / d);
  }
}

class _Arm {
  _Arm(this.side);
  final double side;
  final upper = _Bone(), fore = _Bone();
  late final sx = 517 - side * 187, ex = 517 - side * 262, wx = 517 - side * 92;
  static const sy = 850.0, ey = 1130.0, wy = 1330.0;
  late final upper2 = (sx - ex) * (sx - ex) + (sy - ey) * (sy - ey),
      fore2 = (wx - ex) * (wx - ex) + (wy - ey) * (wy - ey);

  void solve(_Bone chest, _Bone hip) {
    final x = chest.x(sx, sy),
        y = chest.y(sx, sy),
        u = hip.x(wx, wy),
        v = hip.y(wx, wy),
        dx = u - x,
        dy = v - y,
        d = dx * dx + dy * dy;
    // 两个定长圆的外侧交点。手腕固定，肘始终朝外。
    final scale2 = hip.c * hip.c,
        a = upper2 * scale2,
        b = fore2 * scale2,
        t = .5 + (a - b) / (2 * d),
        h = side * math.sqrt(math.max(0, a / d - t * t)),
        elbowX = x + t * dx - h * dy,
        elbowY = y + t * dy + h * dx;
    upper.align(sx, sy, x, y, ex - sx, ey - sy, elbowX - x, elbowY - y);
    fore.align(wx, wy, u, v, ex - wx, ey - wy, elbowX - u, elbowY - v);
  }
}

class _Skin {
  _Skin(this.bone, Float32List rest, {this.hip, this.arm})
    : points = Float32List(rest.length) {
    if (hip == null) return;
    final a = arm;
    if (a == null) {
      weights = Float32List(rest.length ~/ 2);
      for (var i = 0; i < rest.length; i += 2) {
        weights[i ~/ 2] = _smooth(1005, 1215, rest[i + 1]);
      }
      return;
    }
    // 原生 ArmL 会把手带离裙面，叠手的三片袖子统一从静姿解算。
    sleeve = Float32List.fromList(rest);
    weights = Float32List(rest.length * 2);
    for (var i = 0; i < rest.length; i += 2) {
      final x = rest[i],
          y = rest[i + 1],
          shoulder = _smooth(700, 1020, y),
          elbow = _smooth(930, 1300, y),
          wrist = _smooth(-220, 50, y - _Arm.wy + 1.2 * a.side * (x - a.wx));
      final k = i * 2;
      weights[k] = (1 - shoulder) * (1 - elbow) * (1 - wrist);
      weights[k + 1] = shoulder * (1 - elbow) * (1 - wrist);
      weights[k + 2] = elbow * (1 - wrist);
      weights[k + 3] = wrist;
    }
  }

  final _Bone bone;
  final _Bone? hip;
  final _Arm? arm;
  final Float32List points;
  late final Float32List sleeve, weights;

  void apply(Float32List p) {
    final b = bone, h = hip, a = arm, q = points;
    if (h == null) {
      for (var i = 0; i < q.length; i += 2) {
        final x = p[i], y = p[i + 1];
        q[i] = b.x(x, y);
        q[i + 1] = b.y(x, y);
      }
    } else if (a == null) {
      final w = weights;
      for (var i = 0; i < q.length; i += 2) {
        final x = p[i], y = p[i + 1], t = w[i ~/ 2];
        q[i] = (1 - t) * b.x(x, y) + t * h.x(x, y);
        q[i + 1] = (1 - t) * b.y(x, y) + t * h.y(x, y);
      }
    } else {
      final w = weights, r = sleeve, u = a.upper, f = a.fore;
      for (var i = 0; i < q.length; i += 2) {
        final x = r[i], y = r[i + 1], k = i * 2;
        q[i] =
            w[k] * b.x(x, y) +
            w[k + 1] * u.x(x, y) +
            w[k + 2] * f.x(x, y) +
            w[k + 3] * h.x(x, y);
        q[i + 1] =
            w[k] * b.y(x, y) +
            w[k + 1] * u.y(x, y) +
            w[k + 2] * f.y(x, y) +
            w[k + 3] * h.y(x, y);
      }
    }
  }
}

class Body {
  Body(Map<String, int> params, List<String> ids, this._raw) {
    for (final (i, name) in controls.indexed) {
      final k = params[name];
      if (k != null) _index[k] = i;
    }
    for (final (i, id) in ids.indexed) {
      final p = _raw(i);
      _skins.add(switch (id) {
        'ArtMeshTail' => _Skin(_hip, p),
        'ArtMeshTopwear3' || 'ArtMeshTopwear2' => _Skin(_chest, p, hip: _hip),
        'ArtMeshTopwear' => _Skin(_bow, p),
        'ArtMeshHandwearR3' ||
        'ArtMeshHandwearR4' => _Skin(_chest, p, hip: _hip, arm: _right),
        'ArtMeshHandwearL' => _Skin(_chest, p, hip: _hip, arm: _left),
        'ArtMeshNeck' ||
        'ArtMeshHandwearR' ||
        'ArtMeshHandwearR2' => _Skin(_chest, p),
        'ArtMeshBackHair' => _Skin(_back, p),
        _ => _Skin(_head, p),
      });
      _skins.last.points.setAll(0, p);
    }
  }

  static const controls = [
    'ParamBodyAngleX',
    'ParamBodyAngleY',
    'ParamBodyAngleZ',
    'ParamBodyLean',
    'ParamBreath',
  ];
  final _index = <int, int>{};
  final _target = Float64List(controls.length),
      _pose = Float64List(controls.length);
  final Float32List Function(int) _raw;
  final _skins = <_Skin>[];
  final _hip = _Bone(),
      _chest = _Bone(),
      _head = _Bone(),
      _bow = _Bone(),
      _back = _Bone();
  final _left = _Arm(-1), _right = _Arm(1);
  bool _first = true;
  double _tilt = 0, _reach = 0;

  Float32List points(int i) => _skins[i].points;

  bool set(int index, double value) {
    final i = _index[index];
    if (i == null) return false;
    _target[i] = i == 4 ? value.clamp(0.0, 1.0) : value.clamp(-10.0, 10.0);
    return true;
  }

  void update(double dt) {
    // 胯先到，胸、头逐级跟进。首帧和直接摆姿势时不用追赶上一帧。
    final snap = _first || dt <= 0,
        k = snap ? 1.0 : 1 - math.exp(-dt / .045),
        lag = snap ? 1.0 : 1 - math.exp(-dt / .065);
    _first = false;
    for (var i = 0; i < _pose.length; i++) {
      _pose[i] += (_target[i] - _pose[i]) * k;
    }
    final x = _pose[0],
        y = _pose[1],
        z = _pose[2],
        lean = _pose[3],
        breath = _pose[4];
    _tilt += (z - _tilt) * lag;
    _reach += (lean - _reach) * lag;
    final shift = Motion.hipShift(_target[0], _target[2]),
        scale = 1 + .0007 * lean;
    _hip.place(525, 1180, 525 + shift, 1180, scale, 0);

    // 腰带是转轴，接近活动极限时逐渐减速，避免俯身与侧弯叠加扯开腰线。
    final bend = .14 * z,
        angle = .0075 * z / math.sqrt(1 + bend * bend),
        pitch = .4 * lean - .36 * y,
        c = math.cos(angle),
        s = math.sin(angle),
        size = scale * (1 + .009 * breath + .0004 * lean),
        cx = _hip.x(525, 1110) + .6 * x + 180 * s * scale,
        cy =
            _hip.y(525, 1110) -
            180 * c * scale -
            2.5 * breath +
            pitch / math.sqrt(1 + pitch * pitch / 16);
    _chest.place(525, 930, cx, cy, size * c, size * s);
    _bow.place(525, 930, cx + .32 * x, cy, size * c, size * s);
    _right.solve(_chest, _hip);
    _left.solve(_chest, _hip);

    // 额外偏转绕颈根，避免头滞后时拉开领口。
    final hx = _chest.x(530, 700),
        hy = _chest.y(530, 700) + 1.9 * breath + .7 * _reach,
        headSize = scale * (1 + .0019 * _reach),
        hc = headSize * math.cos(Motion.headRoll * _tilt),
        hs = headSize * math.sin(Motion.headRoll * _tilt);
    _head.place(530, 700, hx, hy, hc, hs);
    _back.place(530, 700, hx - .32 * x, hy, hc, hs);
    for (var i = 0; i < _skins.length; i++) {
      _skins[i].apply(_raw(i));
    }
  }
}
