// Run the Zepp 1.0 entry points against a controllable clock and widget surface.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const test = require('node:test')
const read = name => fs.readFileSync(path.join(__dirname, '../assets/mi_band_7', name), 'utf8')
const monday = Date.UTC(2026, 11, 28) / 86400000
const thursday = monday + 3
const pink = 0xec407a
const labels = [
  ['概率论', '教一-305', false, pink, 7, 8],
  ['英语', '', true, 0xffae42, 0, 0],
  ['物理', 'B201', false, 0x448aff, 1, 2]
]
const starts = [480, 535, 600, 655, 780, 835, 890, 945, 1000, 1055, 1170, 1225]

function start(events, extra = {}) {
  const data = { events, labels, monday, weeks: 20, starts, seasons: [], ...extra }
  const app = { current: {} }
  const widgets = new Set()
  let tick, pulse
  const timer = {
    createTimer(delay, interval, callback) {
      assert.ok(delay > 0 && delay <= 1000)
      assert.equal(interval, 1000)
      assert.ok(!pulse)
      pulse = callback
      return 0
    },
    stopTimer(id) { assert.equal(id, 0); pulse = null }
  }
  const clock = {
    event: { MINUTEEND: 1 },
    addEventListener(event, handler) { assert.equal(event, 1); tick = handler },
    removeEventListener(event, handler) { assert.equal(handler, tick); tick = null }
  }
  function bounds(p) {
    assert.ok(p.w > 0 && p.h > 0 && p.x >= 0 && p.y >= 0 && p.x + p.w <= 192 &&
      p.y + p.h <= 480, JSON.stringify(p))
  }
  const ui = {
    widget: { TEXT: 1, BUTTON: 2, FILL_RECT: 3, IMG: 4, ARC: 5 },
    align: {}, text_style: {}, prop: { TEXT: 1, MORE: 2 }, event: { CLICK_UP: 1 },
    createWidget(type, p) {
      bounds(p)
      const w = {
        p, type,
        addEventListener(event, fn) { assert.equal(event, 1); this.click = fn },
        setProperty(prop, value) {
          assert.ok(widgets.has(w))
          if (prop === 1) p.text = value
          else { assert.equal(prop, 2); bounds(value); Object.assign(p, value) }
        }
      }
      widgets.add(w)
      return w
    },
    deleteWidget(w) { assert.ok(widgets.delete(w)) }
  }
  const device = vm.createContext({
    __$$hmAppManager$$__: { currentApp: app },
    DeviceRuntimeCore: { App: x => x, Page: x => x },
    hmSensor: { id: { TIME: 1 }, createSensor: () => clock }, hmUI: ui, timer
  })
  vm.runInContext(read('app.js'), device)
  vm.runInContext(read('index.js').replace('/* GUGA_DATA */null',
    () => JSON.stringify(JSON.stringify(data))), device)
  const page = app.current.module
  const at = iso => {
    clock.utc = Date.parse(iso + '+08:00')
    if (pulse) pulse()
    else if (tick) tick()
    else page.build()
  }
  const has = name => [...widgets].some(w => w.p.text === name)
  function tap(name) {
    const w = [...widgets].find(w => w.p.text === name && (w.click || w.p.click_func))
    assert.ok(w, name)
    ;(w.click || w.p.click_func)()
  }
  return { at, has, tap, widgets, running: () => !!pulse, stop() {
    page.onDestroy()
    assert.equal(tick, null)
    assert.ok(!pulse)
  } }
}

test('默认倒计时从顶部顺时针沿整圈前进，最后一分钟按秒刷新，切页释放计时器', () => {
  const { at, has, tap, widgets, running, stop } = start([[thursday, 890, 990, 0]])
  const head = () => {
    const p = [...widgets].find(w => w.type === 3 && w.p.w === 8 && w.p.h === 8 && w.p.color === 0xffffff).p
    return [p.x + 4, p.y + 4]
  }
  at('2026-12-31T14:30')
  assert.ok(has('距上课') && has('20') && !running())
  at('2026-12-31T14:35')
  assert.ok(has('15') && has('分钟') && running())
  assert.deepEqual(head(), [96, 9])
  at('2026-12-31T14:42:30')
  assert.deepEqual(head(), [96, 471])
  at('2026-12-31T14:49:00')
  assert.ok(has('60') && has('秒'))
  at('2026-12-31T14:49:59')
  assert.ok(has('1') && has('秒'))
  at('2026-12-31T14:50')
  assert.ok(has('距下课') && has('100') && has('分钟'))
  assert.deepEqual(head(), [96, 9])
  at('2026-12-31T15:15')
  assert.deepEqual(head(), [183, 240])
  at('2026-12-31T15:40')
  assert.deepEqual(head(), [96, 471])
  at('2026-12-31T16:05')
  assert.deepEqual(head(), [9, 240])
  tap('概率论')
  assert.ok(has('返回') && !running())
  tap('返回')
  assert.ok(running())
  tap('今天')
  assert.ok(has('今日课程') && !running())
  tap('倒计时')
  at('2026-12-31T16:29:37')
  assert.ok(has('23') && has('秒'))
  at('2026-12-31T16:30')
  assert.ok(has('今天的课已上完') && !running())
  stop()
})

test('倒计时跨天切换课程和考试，退出时停止秒级刷新', () => {
  const { at, has, tap, running, stop } = start([
    [thursday, 480, 580, 2], [thursday + 1, 5, 60, 1]
  ])
  at('2026-12-31T23:59')
  assert.ok(has('今天的课已上完') && has('英语'))
  at('2027-01-01T00:00')
  assert.ok(has('距开考') && has('5') && running())
  at('2027-01-01T00:05')
  assert.ok(has('距结束') && has('55'))
  tap('课表')
  assert.ok(!running())
  tap('倒计时')
  assert.ok(running())
  stop()
})

test('上课前只显示分钟，课中横条按实际时长增长，结束自动切换考试和次日', () => {
  const { at, has, tap, widgets, stop } = start([
    [thursday, 890, 990, 0], [thursday, 950, 1020, 1], [thursday + 1, 480, 580, 2]
  ])
  const bar = () => [...widgets].find(w => w.p.h === 5 && w.p.color === pink)
  at('2026-12-31T14:49')
  tap('今天')
  assert.ok(has('下一节 · 第7-8节') && has('距上课') && has('1'))
  assert.ok([...widgets].some(w => w.p.src === 'plane-' + pink + '.png'))
  assert.equal(bar(), undefined)
  at('2026-12-31T14:50')
  assert.ok(has('上课中 · 第7-8节') && has('距下课') && has('100'))
  at('2026-12-31T15:54')
  assert.ok(has('36'))
  const fill = bar()
  assert.equal(fill.p.w, 102)
  at('2026-12-31T15:55')
  assert.equal(bar(), fill)
  assert.equal(fill.p.w, 104)
  at('2026-12-31T16:30')
  assert.ok(has('考试中 · 考试') && has('距结束') && has('30'))
  at('2026-12-31T17:00')
  assert.ok(has('今天的课已上完') && has('下次 1/1 08:00'))
  tap('物理')
  assert.ok(has('B201'))
  tap('上一节')
  assert.ok(has('考场') && has('地点待定'))
  tap('返回')
  at('2027-01-01T00:00')
  assert.ok(has('第 1 周 · 1/1') && has('距上课') && has('480'))
  at('2027-01-01T09:40')
  assert.ok(has('暂无后续安排'))
  stop()
})

test('周课表按日期作息和节次合并色块，支持跨周、晚课、冲突及详情返回', () => {
  const { at, has, tap, widgets, stop } = start([
    [thursday, 480, 580, 2], [thursday, 530, 570, 1], [thursday, 890, 990, 0],
    [thursday + 1, 1170, 1265, 3],
  ], { labels: [...labels, ['算法设计', 'A103', false, pink, 11, 12]],
    seasons: [[thursday - 1, thursday - 1, [490, ...starts.slice(1)]]] })
  at('2026-12-31T15:00')
  tap('课表')
  assert.ok(has('08:10') && has('12/30') && has('1/1') && has('+'))
  assert.ok([...widgets].some(w => w.p.y === 92 + 6 * 33 && w.p.w === 48 && w.p.h === 64))
  tap('概率论')
  assert.ok(has('教一-305') && has('第7-8节'))
  tap('下一节')
  assert.ok(has('算法设计'))
  tap('返回')
  tap('1-8节')
  assert.ok(has('算法') && has('设计') && has('9-12节'))
  tap('>')
  tap('>')
  assert.ok(has('第 2 周') && has('1/4'))
  tap('<')
  tap('<')
  tap('9-12节')
  tap('+')
  assert.ok(has('今日课程'))
  // At 15:00 the third lesson is in progress, so the timeline opens on page two.
  tap('2/2  ›')
  assert.ok(has('1/2  ›') && has('物理'))
  tap('1')
  assert.ok(has('第 1 周 · 1/1') && has('当日课程'))
  tap('今天')
  assert.ok(has('第 1 周 · 12/31'))
  stop()
})

test('无课日、超长地点、手动浏览和返回不泄漏控件', () => {
  const { at, tap, has, stop, widgets } = start([[thursday, 480, 580, 0]], {
    labels: [['高级计算机网络原理与应用课程设计', '某某大学东校区第一教学大楼北侧A305', false, pink, 1, 2]]
  })
  at('2026-12-30T07:00')
  tap('今天')
  assert.ok(has('今天没课'))
  tap('31')
  assert.ok(has('当日课程'))
  const count = widgets.size
  for (let i = 0; i < 12; i++) {
    tap('08:00 – 09:40')
    assert.ok([...widgets].some(w => w.p.text && w.p.text.endsWith('A305')))
    at('2026-12-30T07:01')
    assert.ok(has('返回'))
    tap('返回')
    assert.equal(widgets.size, count)
  }
  stop()
})
