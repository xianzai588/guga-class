// Run the real Zepp entry point with a strict text-only UI and a controllable clock.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const test = require('node:test')
const read = name => fs.readFileSync(path.join(__dirname, '../assets/mi_band_7', name), 'utf8')
const base = Date.UTC(2026, 11, 31) / 60000
const labels = [
  ['概率论', '教一-305', false],
  ['英语', '外语楼', true],
  ['物理', 'B201', false],
  ['高等数学', 'C102', false]
]
const courses = [[0, 480, 580, 2], [0, 890, 990, 0], [0, 1170, 1270, 1]]

function device(events = courses, gestures = true) {
  const enc = (n, w) => n.toString(36).padStart(w, '0')
  const rows = events.map(([day, from, to, id]) =>
    enc(base + day * 1440 + from, 6) + enc(to - from, 3) + enc(id, 2)
  ).sort().join('')
  const app = { current: {} }
  let tick, swipe, writes = 0, reads = 0
  const widgets = []
  const clock = {
    event: { MINUTEEND: 1 },
    addEventListener(event, fn) {
      assert.equal(event, 1)
      assert.equal(tick, undefined)
      tick = fn
    },
    removeEventListener(event, fn) {
      assert.equal(event, 1)
      assert.equal(fn, tick)
      tick = undefined
    }
  }
  const hmApp = {
    gesture: { UP: 1, DOWN: 2, LEFT: 3, RIGHT: 4 },
    registerGestureEvent(fn) {
      assert.equal(swipe, undefined)
      swipe = fn
    },
    unregisterGestureEvent() {
      assert.ok(swipe)
      swipe = undefined
    }
  }
  const hmUI = {
    widget: { TEXT: 1 }, prop: { TEXT: 1 }, align: {}, text_style: {},
    createWidget(type, p) {
      assert.equal(type, 1)
      assert.ok(p.w > 0 && p.h > 0 && p.x >= 0 && p.y >= 0 &&
        p.x + p.w <= 192 && p.y + p.h <= 480)
      assert.equal(p.click_func, undefined)
      assert.equal(typeof p.text, 'string')
      widgets.push(p)
      return {
        setProperty(prop, text) {
          assert.equal(prop, 1)
          assert.ok(widgets.includes(p), 'stale write after exit')
          assert.equal(typeof text, 'string')
          assert.notEqual(text, p.text)
          writes++
          p.text = text
        }
      }
    }
  }
  const context = vm.createContext({
    __$$hmAppManager$$__: { currentApp: app },
    DeviceRuntimeCore: { App: x => x, Page: x => x },
    hmSensor: { id: { TIME: 1 }, createSensor: () => clock },
    parseInt(s, radix) { reads++; return parseInt(s, radix) },
    hmUI, hmApp: gestures ? hmApp : undefined
  })
  vm.runInContext(read('app.js'), context)
  vm.runInContext(read('index.js').replace('/* GUGA_DATA */null',
    () => JSON.stringify([rows, labels])), context)
  const page = app.current.module
  return {
    at(hm, day = 0) {
      clock.utc = Date.parse('2026-12-31T' + hm + '+08:00') + day * 86400000
      if (tick) tick()
      else page.build()
    },
    up() { assert.equal(swipe(1), true) },
    down() { assert.equal(swipe(2), true) },
    has(...items) { return items.every(s => widgets.some(p => p.text === s)) },
    widgets, page, writes: () => writes, reads: () => reads,
    callbacks: () => ({ tick, swipe }),
    close() {
      page.onDestroy()
      widgets.length = 0 // Firmware owns and releases native widgets on page exit.
      assert.equal(tick, undefined)
      assert.equal(swipe, undefined)
    }
  }
}

test('课前、课中和考试只按分钟刷新，最后一分钟不创建秒表', () => {
  const d = device()
  d.at('14:49')
  assert.ok(d.has('概率论', '教一-305', '距上课', '1', '分钟'))
  const writes = d.writes()
  d.at('14:49:59')
  assert.equal(d.writes(), writes)
  d.at('14:50')
  assert.ok(d.has('距下课', '100', '14:50–16:30'))
  d.at('15:54')
  assert.ok(d.has('36'))
  const last = d.writes()
  d.at('15:55')
  assert.equal(d.writes() - last, 2)
  d.at('16:30')
  assert.ok(d.has('英语', '距开考', '180'))
  d.at('19:30')
  assert.ok(d.has('距结束', '100'))
  d.at('21:10')
  assert.ok(d.has('今日已下课', '暂无后续安排'))
  assert.ok(!d.has('英语'))
  d.close()
})

test('上滑每页两节，下滑回到最新倒计时，左右手势交给系统', () => {
  const d = device()
  d.at('14:49')
  d.down()
  assert.ok(d.has('距上课'))
  d.up()
  assert.ok(d.has('今日课程', '物理', '概率论', '1 / 2'))
  const writes = d.writes()
  d.at('14:50')
  assert.equal(d.writes(), writes)
  d.up()
  assert.ok(d.has('英语', '考 19:30–21:10', '2 / 2'))
  assert.ok(!d.has('概率论') && !d.has('物理') && !d.has('分钟'))
  const last = d.writes()
  d.up()
  assert.equal(d.callbacks().swipe(3), false)
  assert.equal(d.callbacks().swipe(4), false)
  assert.equal(d.writes(), last)
  d.down()
  assert.ok(d.has('1 / 2'))
  d.down()
  assert.ok(d.has('14:50', '距下课', '100'))
  d.close()
})

test('高频滑动仅复用十个文字控件，不注册点击、不创建定时器或控件组', () => {
  const d = device()
  d.at('15:54')
  assert.equal(d.widgets.length, 10)
  const initial = d.widgets.slice()
  for (let i = 0; i < 2500; i++) {
    d.up()
    d.up()
    d.down()
    d.down()
  }
  assert.equal(d.widgets.length, 10)
  assert.ok(initial.every((w, i) => d.widgets[i] === w))
  assert.ok(d.has('距下课', '36'))
  d.close()
})

test('重入、退出和重复打开不叠加监听，旧分钟和滑动回调不会访问新页面', () => {
  const d = device()
  let old
  for (let i = 0; i < 500; i++) {
    d.at('15:54')
    d.page.build()
    assert.equal(d.widgets.length, 10)
    if (old) {
      old.tick()
      assert.equal(old.swipe(1), false)
    }
    assert.ok(d.has('36'))
    d.up()
    old = d.callbacks()
    d.close()
    d.close()
    old.tick()
    assert.equal(old.swipe(2), false)
  }
})

test('空课日、跨年、零点和重设时间均重算日期与课次', () => {
  const d = device([[1, 5, 60, 1], [1, 1390, 1440, 3], [5, 480, 580, 0]])
  d.at('19:20')
  assert.ok(d.has('明天 00:05', '英语', '4', '小时 45 分钟'))
  d.up()
  assert.ok(d.has('今日课程', '今天没课'))
  d.at('00:00', 1)
  assert.ok(d.has('距开考', '5'))
  d.up()
  assert.ok(d.has('23:10–24:00', '高等数学'))
  d.at('00:00', 2)
  assert.ok(d.has('1/5 08:00', '3', '天后'))
  d.at('23:59', 1)
  assert.ok(d.has('距下课', '1'))
  d.close()
})

test('同一时间的考试优先，结束后继续显示未结束的课', () => {
  const d = device([[0, 480, 590, 2], [0, 490, 540, 1]])
  d.at('08:00')
  assert.ok(d.has('物理'))
  d.at('08:10')
  assert.ok(d.has('英语', '距结束'))
  d.at('09:00')
  assert.ok(d.has('物理', '50'))
  d.close()
})

test('手势接口不可用时仍可看倒计时，不显示无效的滑动提示', () => {
  const d = device(courses, false)
  d.at('15:54')
  assert.ok(d.has('36') && !d.has('上滑看今天'))
  d.at('16:00')
  assert.ok(d.has('30'))
  d.close()
})

test('接近导出预算的课表可直接定位学期末一节', () => {
  const all = Array.from({ length: 1000 }, (_, i) => {
    const start = 480 + (i % 5) * 120
    return [Math.floor(i / 5), start, start + 100, i % 4]
  })
  const d = device(all)
  d.at('16:01', 199)
  assert.ok(d.has('高等数学', '99', '距下课'))
  d.up()
  d.up()
  d.up()
  assert.ok(d.has('3 / 3', '高等数学'))
  d.close()
})

test('节电：一小时内每分钟只写时钟和余量，今日页面不重绘，两者都不重新解码记录', () => {
  const d = device()
  d.at('14:50')
  assert.equal(d.writes(), 0)
  const initial = d.reads()
  for (let i = 1; i <= 60; i++) {
    const m = 890 + i
    const stamp = Math.floor(m / 60) + ':' + String(m % 60).padStart(2, '0')
    d.at(stamp)
    d.at(stamp + ':59')
  }
  assert.equal(d.writes(), 120)
  assert.equal(d.reads(), initial)
  assert.ok(d.has('15:50', '40'))
  d.up()
  const before = [d.writes(), d.reads()]
  for (let i = 1; i <= 60; i++) {
    const m = 950 + i
    d.at(Math.floor(m / 60) + ':' + String(m % 60).padStart(2, '0'))
  }
  assert.deepEqual([d.writes(), d.reads()], before)
  d.down()
  assert.ok(d.has('16:50', '英语', '距开考', '160'))
  const stale = d.callbacks()
  d.close()
  const closed = [d.writes(), d.reads()]
  for (let i = 0; i < 60; i++) stale.tick()
  assert.deepEqual([d.writes(), d.reads()], closed)
})

test('跨越 48 小时显示边界和同日校时，缓存失效后重新计算', () => {
  const d = device([[2, 480, 580, 2]])
  d.at('08:00')
  assert.ok(d.has('2', '天后'))
  d.at('08:01')
  assert.ok(d.has('47', '小时 59 分钟'))
  d.at('08:15', 2)
  assert.ok(d.has('距下课', '85'))
  d.at('07:59', 2)
  assert.ok(d.has('距上课', '1'))
  d.close()
})
