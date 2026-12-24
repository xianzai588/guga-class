const test = require('node:test')
const assert = require('node:assert/strict')
const vm = require('node:vm')
const fs = require('node:fs')
const path = require('node:path')
const source = fs.readFileSync(path.join(__dirname, '../assets/vela/index.ux'), 'utf8')
const base = Date.UTC(2026, 11, 31) / 60000

function device(shape = [192,490,96], extra = []) {
  const labels = [['数学','A203',false,0x448aff],['英语','B112',true,0xff9800],['物理','C101',false,0x00c853]]
  const enc = (n, i) => n.toString(36).padStart(i, '0')
  const events = [[480,100,0],[510,40,1],[920,60,2],[1440+480,90,0],...extra]
  const rows = events.map(
    ([from,len,id]) => enc(base+from,6)+enc(len,3)+enc(id,2)
  ).join('')
  const script = source.split('<script>')[1].split('</script>')[0]
    .replace('"GUGA_SCHEDULE_V1"',JSON.stringify(JSON.stringify([rows,labels,events.flatMap((e,i)=>labels[e[2]][2]?[i]:[]),shape])))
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
  assert.equal(a.ne,100)
  assert.equal(a.east,100)
  assert.equal(a.se,100)
  assert.equal(a.sw,100)
  assert.ok(a.west > 0 && a.west < 100)
  d.at(480)
  assert.equal(a.percent,0)
  d.at(505)
  assert.equal(a.percent,25)
  assert.equal(a.ne,100)
  assert.equal(a.east,50)
  assert.equal(a.se,0)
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

test('真实触摸端点切换，点击、横滑、抖动、取消、多指、重复松手和隐藏后回调均不翻页',()=>{
  const d=device(), a=d.api
  d.at(468)
  const start=(x,y)=>a.touchStart({touches:[{clientX:x,clientY:y,identifier:0}]})
  const end=(x,y,id=0)=>a.touchEnd({changedTouches:[{clientX:x,clientY:y,identifier:id}]})
  start(104,265); end(104,265)
  start(150,265); end(10,231)
  start(104,265); end(104,236)
  start(104,265); a.touchCancel(); end(104,60)
  start(104,265); end(104,60,1)
  a.touchStart({touches:[{},{}]});end(104,60)
  assert.equal(a.page,0)
  start(110,390);end(98,100);end(98,100)
  assert.equal(a.page,1)
  const rows = a.items
  d.at(469)
  assert.equal(a.items,rows)
  start(110,390);end(98,100)
  assert.equal(a.page,2)
  start(92,50);end(90,350)
  assert.equal(a.page,1)
  start(92,50);a.onHide();end(90,350)
  assert.equal(a.page,1)
  a.onShow()
  start(92,50);end(90,350)
  assert.equal(a.page,0)
  assert.equal(a.number,'11')
})

test('三种尺寸的外环按实际周长线性前进，课表重新计算时归零',()=>{
  for(const shape of [[192,490,96],[192,471,96],[288,411,42]]){
    const d=device(shape), a=d.api
    const [w,h,r]=shape
    const arc=Math.PI*(r-7)/2, long=h-2*r, flat=w-2*r
    const full=4*arc+2*long+2*flat
    for(let i=0;i<15;i++){
      d.at(465+i)
      const value=(a.sw+a.se+a.ne+a.nw)*arc+(a.west+a.east)*long+
        (a.westTop/2+a.eastTop/2+a.south)*flat
      assert.ok(Math.abs(value/100/full-i/15) < 0.003)
    }
    d.at(480)
    for(const k of ['eastTop','ne','east','se','south','sw','west','nw','westTop']){
      assert.equal(a[k],0)
    }
  }
})

test('Vela 今日末页上滑看考试，最后一节课结束后直接显示，跨年和多页返回',()=>{
  const d=device([192,490,96],[[1440+900,90,1],[2880+480,60,1],[4320+480,60,1]])
  const a=d.api
  d.at(979)
  a.slide({direction:'up'})
  a.slide({direction:'up'})
  assert.equal(a.hint,'上滑看考试')
  a.slide({direction:'up'})
  assert.equal(a.listTitle,'考试日程 1/2')
  assert.equal(a.items[0].date,'1/1  周五')
  assert.equal(a.items[0].span,'15:00–16:30')
  a.slide({direction:'down'})
  d.at(980)
  assert.equal(a.listTitle,'考试日程 1/2')
  a.slide({direction:'up'})
  assert.equal(a.items.length,1)
  assert.equal(a.items[0].date,'1/3  周日')
  a.slide({direction:'down'})
  a.slide({direction:'down'})
  assert.equal(a.page,0)
  d.at(2880+490)
  a.slide({direction:'up'})
  assert.equal(a.items[0].date,'1/2  周六')
  d.at(2880+540)
  assert.equal(a.items[0].date,'1/3  周日')
})
