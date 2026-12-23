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
  const stats = { created: 0, deleted: 0, groups: 0, writes: 0 }
  let tick, pulse
  const timer = {
    createTimer(delay, interval, callback) {
      assert.ok(delay > 0 && delay <= 1000)
      assert.ok(interval === 500 || interval === 1000)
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
    widget: { TEXT: 1, BUTTON: 2, FILL_RECT: 3, IMG: 4, ARC: 5, GROUP: 6 },
    align: {}, text_style: {}, prop: { TEXT: 1, MORE: 2, VISIBLE: 3 }, event: { CLICK_UP: 1 },
    createWidget(type, p) {
      bounds(p)
      stats.created++
      if (type === 6) {
        stats.groups++
        const children = []
        return {
          children,
          createWidget(t, props) {
            const w = ui.createWidget(t, props)
            children.push(w)
            return w
          },
          setProperty(prop, show) {
            assert.equal(prop, 3)
            for (const w of children) {
              if (show) widgets.add(w)
              else widgets.delete(w)
            }
          }
        }
      }
      const w = {
        p, type,
        addEventListener(event, fn) { assert.equal(event, 1); this.click = fn },
        setProperty(prop, value) {
          stats.writes++
          if (prop === 1) p.text = value
          else { assert.equal(prop, 2); Object.assign(p, value); bounds(p) }
        }
      }
      widgets.add(w)
      return w
    },
    deleteWidget(w) {
      stats.deleted++
      if (w.children) {
        stats.groups--
        for (const child of w.children) widgets.delete(child)
      } else assert.ok(widgets.delete(w))
    }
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
  return { at, has, tap, widgets, stats, running: () => !!pulse, stop() {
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
  assert.ok(has('上课中') && !running())
  tap('倒计时')
  at('2026-12-31T16:29:37')
  assert.ok(has('23') && has('秒'))
  at('2026-12-31T16:30')
  assert.ok(has('今日已下课') && !running())
  stop()
})

test('倒计时跨天切换课程和考试，退出时停止秒级刷新', () => {
  const { at, has, tap, running, stop } = start([
    [thursday, 480, 580, 2], [thursday + 1, 5, 60, 1]
  ])
  at('2026-12-31T23:59')
  assert.ok(has('今日已下课') && has('英语'))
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
  assert.ok(has('下一节') && has('距上课 1 分钟'))
  assert.ok([...widgets].some(w => w.p.src === 'plane-' + pink + '.png'))
  assert.equal(bar(), undefined)
  at('2026-12-31T14:50')
  assert.ok(has('上课中') && has('距下课 100 分钟'))
  at('2026-12-31T15:54')
  assert.ok(has('距下课 36 分钟'))
  const fill = bar()
  assert.equal(fill.p.w, 102)
  at('2026-12-31T15:55')
  assert.equal(bar(), fill)
  assert.equal(fill.p.w, 104)
  at('2026-12-31T16:30')
  assert.ok(has('考试中') && has('距结束 30 分钟'))
  at('2026-12-31T17:00')
  assert.ok(has('今日已下课') && has('下次 1/1 08:00'))
  tap('物理')
  assert.ok(has('B201'))
  tap('上一节')
  assert.ok(has('考场') && has('地点待定'))
  tap('返回')
  at('2027-01-01T00:00')
  assert.ok(has('第 1 周') && has('1/1') && has('距上课 480 分钟'))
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
  assert.ok(has('08:10') && has('12/30') && has('12/31') && has('+'))
  assert.ok([...widgets].some(w => w.p.y === 92 + 6 * 33 && w.p.w === 69 && w.p.h === 64))
  tap('概率论')
  assert.ok(has('教一-305') && has('第7-8节'))
  tap('下一节')
  assert.ok(has('算法设计'))
  tap('返回')
  tap('>')
  tap('1-8节')
  assert.ok(has('算法') && has('设计') && has('9-12节'))
  tap('>')
  tap('>')
  assert.ok(has('第 2 周') && has('1/4'))
  tap('<')
  tap('<')
  tap('<')
  tap('9-12节')
  tap('+')
  assert.ok(has('其他课程') && has('物理') && has('英语'))
  tap('>')
  assert.ok(has('第 1 周') && has('1/1') && has('算法设计'))
  tap('1/1')
  assert.ok(has('12/31'))
  stop()
})

test('无课日、超长地点、手动浏览和返回不泄漏控件', () => {
  const { at, tap, has, stop, widgets } = start([[thursday, 480, 580, 0]], {
    labels: [['高级计算机网络原理与应用课程设计', '某某大学东校区第一教学大楼北侧A305', false, pink, 1, 2]]
  })
  at('2026-12-30T07:00')
  tap('今天')
  assert.ok(has('今天没课'))
  tap('>')
  assert.ok(has('12/31') && has('第一节'))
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

test('三个主页面预热后反复切换不重建控件，离开时停表，回来时同步进度', () => {
  const { at, tap, has, stats, running, stop, widgets } = start([[thursday, 890, 990, 0]])
  at('2026-12-31T14:34')
  assert.equal([...widgets][0].p.color, 0)
  tap('今天')
  tap('课表')
  at('2026-12-31T14:35')
  tap('倒计时')
  assert.ok(has('15') && running())
  tap('今天')
  tap('课表')
  tap('倒计时')
  const { created, deleted } = stats
  for (let i = 0; i < 20; i++) {
    tap('今天')
    assert.ok(has('下一节') && !running() && !has('距上课'))
    tap('课表')
    assert.ok(has('1-8节') && !has('下一节'))
    tap('倒计时')
    assert.ok(has('距上课') && !has('1-8节') && running())
  }
  assert.equal(stats.created, created)
  assert.equal(stats.deleted, deleted)
  assert.equal(stats.groups, 3)
  tap('课表')
  at('2026-12-31T14:49:37')
  tap('倒计时')
  assert.ok(has('23') && has('秒') && has('14:49'))
  tap('今天')
  at('2026-12-31T14:50')
  tap('倒计时')
  assert.ok(has('距下课') && has('100'))
  tap('课表')
  for (let i = 0; i < 15; i++) tap('>')
  assert.equal(stats.groups, 3)
  stop()
})

test('整圈每半秒采样，四处接缝均连续，重复时刻不重绘', () => {
  const { at, widgets, stats, stop } = start([[thursday, 890, 990, 0]])
  let prev
  const joints = new Set()
  for (let i = 0; i < 1800; i++) {
    const stamp = new Date(Date.UTC(2026, 11, 31, 14, 35) + i * 500).toISOString().slice(0, -1)
    at(stamp)
    const dot = [...widgets].find(w => w.p.w === 8 && w.p.color === 0xffffff).p
    const x = dot.x + 4, y = dot.y + 4
    if (prev) assert.ok(Math.hypot(x - prev.x, y - prev.y) <= 1.5)
    prev = { x, y }
    if ((x === 9 || x === 183) && (y === 96 || y === 384)) joints.add(x + ',' + y)
    const writes = stats.writes
    at(stamp)
    assert.equal(stats.writes, writes)
  }
  assert.equal(joints.size, 4)
  stop()
})

test('今天主卡课程不重复，其他课程分页可返回，结束后可回看全部课程', () => {
  const { at, tap, has, widgets, stop } = start([
    [thursday, 480, 580, 2], [thursday, 600, 660, 1],
    [thursday, 890, 990, 0], [thursday, 1170, 1265, 3]
  ], { labels: [...labels, ['算法设计', 'A103', false, pink, 11, 12]] })
  at('2026-12-31T15:00')
  tap('今天')
  assert.equal([...widgets].filter(w => w.p.text === '概率论').length, 1)
  assert.ok(has('算法设计') && has('2/2  ›'))
  tap('其他课程')
  assert.ok(has('物理') && has('英语') && has('1/2  ›'))
  tap('物理')
  tap('返回')
  assert.ok(has('1/2  ›'))
  at('2026-12-31T22:00')
  assert.ok(has('今日已下课') && has('概率论') && has('算法设计'))
  tap('2/2  ›')
  assert.ok(has('物理') && has('英语'))
  stop()
})
