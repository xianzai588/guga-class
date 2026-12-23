// Run the device entry points with a simulated Zepp 1.0 clock and widget surface.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const test = require('node:test')
const read = name => fs.readFileSync(path.join(__dirname, '../assets/mi_band_7', name), 'utf8')

function start(data) {
  const app = { current: {} }
  const text = []
  const buttons = {}
  let tick
  const clock = {
    event: { MINUTEEND: 1 },
    addEventListener(event, handler) { assert.equal(event, 1); tick = handler },
    removeEventListener(event, handler) { assert.equal(handler, tick); tick = null }
  }
  const ui = {
    widget: { TEXT: 1, BUTTON: 2, FILL_RECT: 3 },
    align: {}, text_style: {}, prop: { TEXT: 1 },
    createWidget(type, p) {
      assert.ok(p.x >= 0 && p.x + p.w <= 192 && p.y >= 0 && p.y + p.h <= 480)
      if (type === 2) buttons[p.text] = p.click_func
      if (type === 1) {
        const index = text.length
        text.push('')
        return { setProperty(prop, value) { assert.equal(prop, 1); text[index] = value } }
      }
    }
  }
  const device = vm.createContext({
    __$$hmAppManager$$__: { currentApp: app },
    DeviceRuntimeCore: { App: x => x, Page: x => x },
    hmSensor: { id: { TIME: 1 }, createSensor: () => clock }, hmUI: ui
  })
  vm.runInContext(read('app.js'), device)
  vm.runInContext(read('index.js').replace('/* GUGA_DATA */null',
    () => JSON.stringify(JSON.stringify(data))), device)
  const page = app.current.module
  const at = iso => {
    clock.utc = Date.parse(iso + ':00+08:00')
    if (tick) tick()
    else page.build()
  }
  return { at, text, buttons, stop() { page.onDestroy(); assert.equal(tick, null) } }
}

test('开课、考试重叠、跨年、末课结束和手动浏览', () => {
  const day = Date.UTC(2026, 11, 31) / 86400000
  const { at, text, buttons, stop } = start({
    labels: [['数学', 'A101', false], ['英语', '', true], ['物理', 'B201', false]],
    events: [[day, 480, 530, 0], [day, 510, 540, 1], [day + 1, 540, 600, 2]]
  })
  at('2026-12-31T07:59')
  assert.deepEqual(text.slice(0, 4), ['07:59', '12/31 周四', '1 分钟后', '数学'])
  buttons['上一节']()
  at('2026-12-31T08:00')
  assert.equal(text[2], '还剩 50 分钟')
  buttons['下一节']()
  assert.equal(text[3], '英语')
  assert.equal(text[5], '地点待定')
  buttons['回到现在']()
  at('2026-12-31T08:50')
  assert.equal(text[2], '考试 还剩 10 分钟')
  at('2026-12-31T09:00')
  assert.equal(text[2], '明天')
  assert.equal(text[7], '09:00 - 10:00')
  at('2027-01-01T00:00')
  assert.equal(text[1], '1/1 周五')
  assert.equal(text[2], '540 分钟后')
  at('2027-01-01T10:00')
  assert.equal(text[2], '本表已结束')
  buttons['上一节']()
  assert.equal(text[3], '物理')
  buttons['下一节']()
  assert.equal(text[3], '物理')
  buttons['回到现在']()
  assert.equal(text[3], '暂无安排')
  stop()
})

test('长文本保留教室号，手动查看时不自动跳课', () => {
  const { at, text, buttons, stop } = start({
    labels: [['高级计算机网络原理与应用课程设计', '某某大学东校区第一教学大楼北侧A305', false]],
    events: [[0, 60, 120, 0], [1, 60, 120, 0]]
  })
  at('1970-01-01T01:30')
  buttons['下一节']()
  at('1970-01-01T01:31')
  assert.equal(text[1], '1/2 周五')
  assert.deepEqual(text.slice(3, 5), ['高级计算机网', '…用课程设计'])
  assert.match(text[6], /A305$/)
  stop()
})
