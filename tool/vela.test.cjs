const test = require('node:test')
const assert = require('node:assert/strict')
const vm = require('node:vm')
const fs = require('node:fs')
const path = require('node:path')
const source = fs.readFileSync(path.join(__dirname, '../assets/vela/index.ux'), 'utf8')
const base = Date.UTC(2026, 11, 31) / 60000

function device() {
  const labels = [['数学','A203',false,0x448aff],['英语','B112',true,0xff9800],['物理','C101',false,0x00c853]]
  const enc = (n, i) => n.toString(36).padStart(i, '0')
  const rows = [[480,100,0],[510,40,1],[920,60,2],[1440+480,90,0]].map(
    ([from,len,id]) => enc(base+from,6)+enc(len,3)+enc(id,2)
  ).join('')
  const script = source.split('<script>')[1].split('</script>')[0]
    .replace('"GUGA_SCHEDULE_V1"',JSON.stringify(JSON.stringify([rows,labels])))
    .replace('export default', 'api =')
  let now, timer
  const ctx = vm.createContext({
    Date: class extends Date { static now() { return now } },
    setTimeout(fn, delay) {
      assert.ok(!timer)
      assert.ok(delay >= 20 && delay <= 60020)
      timer = fn
      return 1
    },
    clearTimeout() { timer = null }
  })
  vm.runInContext(script, ctx)
  const api = Object.assign(ctx.api,ctx.api.private)
  return {
    api, timer:()=>timer,
    at(m) {
      now=(base+m-480)*60000
      if (timer) timer()
      else api.onShow()
    }
  }
}

test('Vela 课前环、上课进度与重叠考试优先级',()=>{
  const d=device(), a=d.api
  d.at(475)
  assert.equal(a.number,'5')
  assert.equal(a.frame,'/common/r16.png')
  d.at(480)
  assert.equal(a.percent,0)
  d.at(505)
  assert.equal(a.percent,25)
  assert.equal(a.frame,'/common/r6.png')
  d.at(525)
  assert.equal(a.name,'英语')
  assert.equal(a.caption,'距离交卷')
  d.at(550)
  assert.equal(a.name,'数学')
  assert.equal(a.percent,70)
  d.at(580)
  assert.equal(a.name,'物理')
})

test('Vela 上下翻页、横滑交给系统、跨天回首页',()=>{
  const d=device(), a=d.api
  d.at(470)
  a.slide({direction:'left'})
  assert.equal(a.page,0)
  a.slide({direction:'up'})
  assert.equal(a.items.length,2)
  assert.equal(a.items[1].name,'英语')
  a.slide({direction:'up'})
  assert.equal(a.items[0].name,'物理')
  a.slide({direction:'down'})
  assert.equal(a.page,1)
  d.at(1440)
  assert.equal(a.page,0)
  assert.equal(a.clock,'00:00')
  d.at(2880)
  assert.equal(a.name,'今天没课')
  assert.equal(a.number,'0')
})

test('Vela 频繁唤醒不叠加定时器，销毁后不再刷新',()=>{
  const d=device(), a=d.api
  d.at(481)
  for(let i=0;i<100;i++) {
    a.onShow()
    const stale=d.timer()
    a.onHide()
    stale()
    assert.equal(d.timer(),null)
  }
  d.at(530)
  assert.equal(a.number,'20')
  a.onDestroy()
  assert.equal(d.timer(),null)
})
