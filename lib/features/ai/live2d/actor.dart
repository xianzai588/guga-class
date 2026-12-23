// 小咕嘎立绘的状态、触摸和打字反应，和网页样片 v7 一致。时间单位：毫秒（now）、秒（dt）
import 'dart:math' as math;
import 'faces.dart';
import 'motion.dart';

const _moodInfo = {
  'sleep': ('在打瞌睡', 0.0),
  'listen': ('在听你输入', 1.0),
  'work': ('在翻课表', 0.0),
  'done': ('回答完了', .3),
  'wait': ('等你确认', .8),
};
const _gaze = {'tap': .5, 'wave': .4, 'wake': .2, 'more': .4};
const _enter = <String, Map<String, double>>{
  'sleep': {'ParamAngleY': -3, 'ParamCatEarL': -.4, 'ParamCatEarR': -.4},
  'listen': {
    'ParamAngleY': 4,
    'ParamBodyAngleY': 3,
    'ParamCatEarL': .6,
    'ParamCatEarR': .6,
    'ParamEyeLOpen': .2,
    'ParamEyeROpen': .2,
    'ParamBrowLY': .5,
    'ParamBrowRY': .5,
  },
  'work': {
    'ParamAngleY': -5,
    'ParamBodyAngleY': -2.5,
    'ParamCatEarL': .4,
    'ParamCatEarR': .4,
  },
  'wait': {
    'ParamAngleY': 4,
    'ParamBodyAngleY': 3,
    'ParamCatEarL': .6,
    'ParamCatEarR': .6,
    'ParamBrowLY': .5,
    'ParamBrowRY': .5,
  },
  'done': {'ParamCatEarL': .4, 'ParamCatEarR': .4},
};
const _little = <String, List<String>>{
  'sleep': ['sleep_a'],
  'listen': ['listen_a', 'listen_b'],
  'work': ['work_a', 'work_b'],
  'wait': ['wait_a', 'wait_b'],
  'done': [],
};
const _say = {
  'pat': '好舒服～',
  'tap': '哇！',
  'wave': '你好呀',
  'shy': '别、别一直戳啦',
  'huff': '哼！',
  'more': '还要～',
  'wake': '睡醒啦',
  'earL': '耳朵好痒～',
  'earR': '耳朵好痒～',
  'bell': '叮铃～',
  'tail': '尾巴不可以！',
};
bool _isLittle(String? a) => a != null && a.contains('_');

/// 说话：一个音节一个口型，几个音节一句，句间停一下。
class Voice {
  Voice(this.a);
  final Actor a;
  bool on = false;
  double t = 0, d = .2, amp = .8;
  String k = 'A';
  int left = 0;
  final out = {'A': 0.0, 'I': 0.0, 'U': 0.0, 'E': 0.0, 'O': 0.0};
  void step(double dt) {
    final r = a.rnd;
    if (on) {
      t += dt;
      if (t >= d) {
        t = 0;
        if (left <= 0 && k.isNotEmpty) {
          k = '';
          d = .22 + r() * .25;
          if (r() < .5) a.m.blink();
        } else {
          if (k.isEmpty) {
            left = 4 + (r() * 6).floor();
            a.kick(
              r() < .5
                  ? {
                      'ParamAngleY': -4.5,
                      'ParamBrowLY': .35,
                      'ParamBrowRY': .35,
                      'ParamBodyAngleY': -1.5,
                    }
                  : {
                      'ParamAngleZ': (r() < .5 ? -1 : 1) * 4,
                      'ParamAngleY': 2.5,
                      'ParamBrowLY': .3,
                      'ParamBrowRY': .3,
                    },
            );
          } else if (r() < .24) {
            a.kick({'ParamAngleY': -2.4, 'ParamBodyAngleY': -.8});
          }
          left--;
          final o = k.isEmpty ? 'AAIUEEOO' : 'AAIUEEOO'.replaceFirst(k, '');
          k = o[(r() * o.length).floor()];
          d = .13 + r() * .1;
          amp = .6 + r() * .4;
        }
      }
    }
    final e = on && k.isNotEmpty
            ? amp *
                  math.pow(
                    math.sin(math.pi * math.min(1.0, .18 + t / d * .82)),
                    .7,
                  )
            : 0.0,
        q = 1 - math.exp(-dt * 30);
    for (final v in out.keys) {
      out[v] = out[v]! + ((v == k ? e : 0) - out[v]!) * q;
    }
    a.m.vow = out;
  }
}

class _Down {
  _Down(this.k, this.x, this.y, this.h, this.px, this.t);
  final String k;
  double x, y, px, d = 0;
  final bool h;
  final double t;
}

class Actor {
  Actor(
    this.p,
    Map<String, Clip> clips,
    this.rnd, {
    this.still = false,
    this.onLabel,
  }) : m = Motion(p, clips, rnd) {
    voice = Voice(this);
  }
  final ParamSink p;
  final Motion m;
  final Rnd rnd;
  bool still;

  /// 待机时的状态文字；不给时用「在听你输入」。
  String? idle;

  /// 这一轮正在做的事；不给时用「在翻课表」。
  String? task;
  final void Function()? onLabel;
  late final Voice voice;
  double now = 0;
  String mood = 'listen', _lastLittle = '', label = '', _earSide = 'L';
  String? act;
  double next = 0,
      talk = 0,
      tx = 0,
      ty = 0,
      _g = 0,
      _nf = 2500,
      _patEnd = 0,
      _typing = 0,
      _think = 0,
      _caret = 0,
      _ex = 0,
      _ey = 0;
  int _typed = 0;
  bool _chain = false;
  _Down? _down;
  final _flick = {
    'L': [-9.0, 0.0],
    'R': [-9.0, 0.0],
  };
  final _x = [0.0, 0.0],
      _y = [0.0, 0.0],
      _b = [0.0, 0.0],
      _h = [0.0, 0.0],
      _ty = [0.0, 0.0];
  List<double> _taps = [];
  static const _hz = 9.0;

  /// 正在演反应、说话或被触摸：需要高帧率；否则可以降帧。
  bool get busy =>
      act != null && !_isLittle(act) ||
      talk > 0 ||
      _typing > 0 ||
      _down != null;

  bool get reacting => _say.containsKey(act);

  void start() {
    m.play('listen');
    for (final k in m.keys) {
      m.s[k]!.o = m.s[k]!.ov = 0;
    }
    rest(true);
  }

  void _relabel() {
    label =
        _say[act] ??
        (talk > 0
            ? '在回答你'
            : _typing > 0
            ? '在看你写'
            : mood == 'listen' && idle != null
            ? idle!
            : mood == 'work' && task != null
            ? task!
            : _moodInfo[mood]!.$1);
    onLabel?.call();
  }

  PetFace _face = PetFace.calm;
  PetFace get face => _face;
  final _mix = <String, double>{}, _pose = <String, double>{};
  static final _final = RegExp('Mouth|Brow|Eye.(Open|Form)');

  /// 换表情：平滑过去，摸头、碰耳朵这些反应优先。
  set face(PetFace to) {
    if (to == _face) return;
    _face = to;
    m.blink();
    kick({'ParamAngleY': -3});
  }

  /// 把表情叠到 [live] 上。没有表情时不改任何值。
  void _wear(Map<String, double> live, double dt) {
    if (_face == PetFace.calm && _mix.isEmpty) return;
    final q = 1 - math.exp(-dt * 9);
    final pose = act != null && !_isLittle(act)
        ? const <String, double>{}
        : _face.pose;
    var left = 0.0;
    for (final k in PetFace.params) {
      final base = m.s[k];
      if (base == null) continue;
      // 说话时嘴的开合交给口型。
      final to = k == 'ParamMouthOpenY' && talk > 0 ? null : pose[k];
      final before = _mix[k] ?? 0,
          mix = before + ((to == null ? 0 : 1) - before) * q;
      _mix[k] = mix;
      left = math.max(left, mix);
      if (_final.hasMatch(k)) {
        if (to != null) {
          _pose[k] = before < .05 ? to : _pose[k]! + (to - _pose[k]!) * q;
        }
        live[k] = (live[k] ?? 0) * (1 - mix) + ((_pose[k] ?? 0) - base.b) * mix;
      } else {
        final at = _pose[k] ?? 0;
        _pose[k] = at + ((to ?? 0) - at) * q;
        live[k] = (live[k] ?? 0) + _pose[k]!;
      }
    }
    if (_face == PetFace.calm && left < .002) {
      _mix.clear();
      _pose.clear();
    }
  }

  void kick(Map<String, double> o) {
    if (!still) m.kick(o);
  }

  void run(String id, [double from = 0]) {
    if (id == 'bell') m.bow[1] += (rnd() < .5 ? -1 : 1) * 7;
    act = id;
    m.quiet = mood == 'sleep' && _isLittle(id);
    m.play(id, from);
    _relabel();
  }

  void rest([bool fresh = false]) {
    final was = _isLittle(act);
    act = null;
    final id = talk > 0 ? 'say' : mood;
    m.quiet = mood == 'sleep';
    m.air = mood == 'sleep' ? .6 : 1;
    m.play(id, fresh ? 0 : m.near(id), id == 'sleep' ? .6 : 1);
    next = now + (was ? 10000 : 7000) + rnd() * 7000;
    _relabel();
  }

  void _hush() {
    _chain = false;
    _think = _typing = 0;
    if (talk > 0) {
      talk = 0;
      voice.on = false;
    }
  }

  void setMood(String to) {
    final said = talk > 0;
    _hush();
    final woke =
            mood == 'sleep' &&
            act != 'wake' &&
            (to == 'listen' || to == 'wait'),
        same = to == mood && act == null && !said;
    mood = to;
    kick(_enter[to]!);
    if (to == 'done') {
      run('done');
    } else if (woke && !still) {
      run('wake');
    } else if (act == 'wake' && to == 'listen') {
      return;
    } else if (!same) {
      rest(true);
    }
  }

  void _speak(double n) {
    talk = n;
    voice
      ..k = ''
      ..t = 0
      ..d = .05
      ..left = 0
      ..on = true;
    rest(true);
  }

  void speak() {
    mood = 'listen';
    kick(_enter['listen']!);
    if (talk > 0) {
      talk = 8;
    } else {
      _hush();
      _speak(8);
    }
  }

  /// 正文正在出字：嘴跟着动，停止出字后自己合上。正在演的触摸反应不打断。
  void say(double seconds) {
    if (talk > 0) {
      talk = math.max(talk, seconds);
      voice.on = true;
    } else if (act == null || _isLittle(act)) {
      _hush();
      mood = 'listen';
      _speak(seconds);
    }
  }

  /// 刷新状态文字。
  void relabel() => _relabel();

  void react(String id) {
    _hush();
    if (mood == 'sleep' && id != 'pat') {
      mood = 'listen';
      _taps = [];
      return run('wake');
    }
    if (id == 'tap') {
      _taps = [
        for (final t in _taps)
          if (now - t < 6000) t,
        now,
      ];
      if (_taps.length >= 4 && act != 'huff') {
        id = 'huff';
        _taps = [];
      } else if (act == 'huff') {
        return;
      } else if (_taps.length >= 2) {
        id = 'shy';
      }
    }
    if (act == id && m.t < .8) return;
    run(id);
  }

  /// 按钮触发的动作；摸头自动结束。
  void button(String a) {
    react(a);
    _patEnd = a == 'pat' ? now + 3200 : 0;
  }

  double _follow(List<double> s, double to, double w, double dt) {
    final o = s[0] - to, j = s[1] + w * o, e = math.exp(-w * dt);
    s[0] = to + (o + j * dt) * e;
    s[1] = (s[1] - w * j * dt) * e;
    return s[0];
  }

  void frame(double t, double dt) {
    now = t;
    _caret +=
        ((math.min(1.0, _typed / 18) * 2 - 1) * .45 - _caret) *
        (1 - math.exp(-dt * 14));
    _g +=
        ((_typing > 0
                ? 0
                : act != null && act != 'done' && !_isLittle(act)
                ? _gaze[act] ?? 0
                : _moodInfo[mood]!.$2) -
            _g) *
        (1 - math.exp(-dt * 9));
    final gx = tx * _g, gy = ty * _g, ke = 1 - math.exp(-dt * 30);
    _ex += (gx - _ex) * ke;
    _ey += (gy - _ey) * ke;
    final hx = _follow(_x, gx, 12, dt),
        hy = _follow(_y, gy, 12, dt),
        bx = _follow(_b, gx, 7, dt),
        h = _follow(_h, act == 'pat' && _down != null ? _down!.px : 0, 13, dt),
        w = _ty[0];
    m.live = {
      'ParamBodyLean': w * 4,
      'ParamEyeLOpen': w * .14,
      'ParamEyeROpen': w * .14,
      'ParamMouthForm': -w * 1.1,
      'ParamMouthPuckerWiden': -w * .6,
      'ParamBrowLY': w * .25,
      'ParamBrowRY': w * .25,
      'ParamEyeBallX': _ex + w * _caret,
      'ParamEyeBallY': _ey - w * .75,
      'ParamAngleX': hx * 16.5 + h * 9 + w * _caret * 9,
      'ParamAngleY': hy * 14 - w * 7,
      'ParamAngleZ': h * _hz,
      'ParamBodyAngleX': bx * 5 + h * 3,
      'ParamBodyAngleZ': h * 2.5,
    };
    _wear(m.live, dt);
    if (talk > 0) {
      talk -= dt;
      if (talk <= .2) voice.on = false;
      if (talk <= 0) {
        talk = 0;
        if (_chain) {
          _chain = false;
          setMood('done');
        } else {
          rest();
        }
      }
    }
    voice.step(dt);
    if (_think > 0 && t > _think) {
      _think = 0;
      if (mood == 'work') {
        mood = 'listen';
        _speak(5.5);
        _chain = true;
      }
    }
    if (_typing > 0 && t - _typing > 1300) {
      _typing = 0;
      kick({
        'ParamAngleY': 5,
        'ParamBodyAngleY': 2,
        'ParamBrowLY': .6,
        'ParamBrowRY': .6,
        'ParamCatEarL': .5,
        'ParamCatEarR': .5,
      });
      _relabel();
    }
    _follow(_ty, _typing > 0 ? 1 : 0, 11, dt);
    final br = switch (mood) {
      'sleep' => .17,
      'work' => .24,
      _ => .27,
    };
    m.brate +=
        ((act != null && !_isLittle(act) || talk > 0 ? .42 : br) - m.brate) *
        (1 - math.exp(-dt * 1.5));
    if (_down != null && _down!.h && act != 'pat' && t - _down!.t > 280) {
      react('pat');
    }
    if (act == 'pat') {
      if (_patEnd > 0 && t > _patEnd) {
        _patEnd = 0;
        run('more');
      }
    } else if (act != null && m.t >= m.clips[act]!.d - .12) {
      if (mood == 'done' && act == 'done') mood = 'listen';
      rest();
    }
    if (act == null && !still && talk <= 0 && t > next) {
      var l = _little[mood]!;
      if (l.length > 1) {
        l = [
          for (final a in l)
            if (a != _lastLittle) a,
        ];
      }
      if (l.isNotEmpty) {
        run(_lastLittle = l[(rnd() * l.length).floor()]);
      } else {
        next = t + 8000;
      }
    }
    if (!still && t > _nf) {
      final s = rnd() < .5 ? 'L' : 'R';
      _flick[s] = [t, rnd() < .4 ? 2 : 1];
      _nf = t + 2600 + rnd() * 4800;
    }
    for (final s in const ['L', 'R']) {
      final u = (t - _flick[s]![0]) / 210;
      p.setId(
        'ParamEarFlick$s',
        u < _flick[s]![1] ? math.sin(u.remainder(1) * math.pi) : 0,
      );
    }
    if (still && act == null) m.t = 0;
    m.step(dt, still);
  }

  /// 模型坐标 (a, b) 是否落在角色身上，落空的触摸交给页面。
  static bool covers(double a, double b) =>
      b < bottom &&
      (a > 170 && a < 880 && b > 140 || a >= 880 && a < 1080 && b > 690);

  /// 头顶和裙摆下沿在模型里的位置。
  static const crown = 145.0, bottom = 1530.0;

  // 触摸：a、b 是模型坐标，x、y 是屏幕坐标
  void _aim(double a, double b) {
    tx = clampD((a - 525) / 560, -1, 1);
    ty = clampD((500 - b) / 520, -1, 1);
  }

  static bool _head(double a, double b) =>
      a > 190 && a < 860 && b > 150 && b < 720;
  static double _side(double a) => clampD((a - 525) / 300, -1, 1);
  String _part(double a, double b) {
    // 耳朵跟着头歪，把落点绕脖子转回正着的样子再比。
    final u = a - m.lean - 535,
        v = b - 659,
        c = math.cos(m.tilt),
        s = math.sin(m.tilt),
        x = c * u + s * v,
        y = c * v - s * u + 659;
    if (y < 340 && y > 150 && x.abs() > 140 && x.abs() < 340) {
      return x > 0 ? 'earL' : 'earR';
    }
    if ((a - 530 - m.lean * .3).abs() < 75 && b > 765 && b < 880) return 'bell';
    if (a > 845 && a < 1080 && b > 690 && b < 1130) return 'tail';
    return _head(a, b) ? 'tap' : 'wave';
  }

  void press(double a, double b, double x, double y) {
    _aim(a, b);
    final h = _head(a, b),
        s = _side(a),
        d = _down = _Down(_part(a, b), x, y, h, s, now);
    kick(
      d.k == 'bell'
          ? {'ParamAngleY': -4}
          : d.k == 'tail'
          ? {
              'ParamTailWag': 1.6,
              'ParamCatEarL': .8,
              'ParamCatEarR': .8,
              'ParamBodyAngleY': 3,
            }
          : h
          ? {
              'ParamAngleY': -7,
              'ParamAngleX': -5 * s,
              'ParamBodyAngleY': -3.5,
              'ParamCatEarL': -.7,
              'ParamCatEarR': -.7,
              'ParamEyeLOpen': -.45,
              'ParamEyeROpen': -.45,
              'ParamTailWag': .8,
            }
          : {
              'ParamBodyAngleX': -4 * s,
              'ParamBodyAngleY': 3.5,
              'ParamAngleY': 5,
              'ParamCatEarL': .7,
              'ParamCatEarR': .7,
              'ParamEyeLOpen': .25,
              'ParamEyeROpen': .25,
              'ParamTailWag': .8,
            },
    );
  }

  void drag(double a, double b, double x, double y) {
    _aim(a, b);
    final d = _down;
    if (d == null) return;
    d.d += (x - d.x).abs() + (y - d.y).abs();
    d.x = x;
    d.y = y;
    d.px = _side(a);
    if (d.h && d.d > 14 && act != 'pat') {
      _patEnd = 0;
      react('pat');
    }
  }

  void release() {
    final q = _down;
    if (q == null) return;
    _down = null;
    if (act == 'pat') {
      if (mood == 'sleep') mood = 'listen';
      run('more');
    } else if (q.d <= 14) {
      react(q.k);
    }
  }

  void leave() => tx = ty = 0;

  // 打字：每敲一下耳朵轻抖、眼睛跟着字走；停下来抬头看你
  void type(int length) {
    final was = _typing > 0;
    if (mood != 'listen' || act != null && act != 'wake' || talk > 0) {
      setMood('listen');
    }
    _typing = now;
    _typed = length;
    next = now + 9000;
    if (!was) _relabel();
    _earSide = _earSide == 'L' ? 'R' : 'L';
    kick({
      'ParamCatEar$_earSide': -.45,
      'ParamAngleY': -.7,
      'ParamTailWag': .15,
    });
  }

  void send() {
    _typed = 0;
    setMood('work');
    _think = now + 2400;
    _relabel();
  }
}
