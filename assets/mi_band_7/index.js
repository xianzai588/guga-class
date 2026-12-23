// Zepp OS 1.0, 192 × 480 safe area. The phone resolves the timetable.
// Each record is 11 base-36 digits: start minute (UTC+8, 6), duration (3), label (2).
(function () {
  const data = /* GUGA_DATA */null
  const rows = data[0], labels = data[1]
  const count = rows.length / 11
  const white = 0xf6f7ff, purple = 0xb9afff, soft = 0xbac0cf
  let screen

  function field(i, offset, width) {
    const p = i * 11 + offset
    return parseInt(rows.slice(p, p + width), 36)
  }
  function start(i) { return field(i, 0, 6) }
  function end(i) { return start(i) + field(i, 6, 3) }
  function label(i) { return labels[field(i, 9, 2)] }
  function first(minute) {
    let lo = 0, hi = count
    while (lo < hi) {
      const mid = (lo + hi) >> 1
      if (start(mid) < minute) lo = mid + 1
      else hi = mid
    }
    return lo
  }
  function pad(n) { return n < 10 ? '0' + n : String(n) }
  function time(m) { return pad(Math.floor(m / 60) % 24) + ':' + pad(m % 60) }
  function span(i) {
    const to = end(i)
    return time(start(i)) + '–' + (to % 1440 ? time(to) : '24:00')
  }

  // Allocate only plain text, once. No UI callbacks, timers, native groups or deletions.
  function line(text, x, y, h, size, color) {
    return hmUI.createWidget(hmUI.widget.TEXT, {
      x, y, w: 192 - 2 * x, h, text, text_size: size, color,
      align_h: hmUI.align.CENTER_H, align_v: hmUI.align.CENTER_V,
      text_style: hmUI.text_style.ELLIPSIS
    })
  }

  function build() {
    if (screen) return
    const clock = hmSensor.createSensor(hmSensor.id.TIME)
    let fields
    const values = []
    let page = 0, midnight = -1, begin, limit, pages, previous = -1
    let nextChange = 0, target = 0
    const swipes = typeof hmApp !== 'undefined' && hmApp.gesture &&
      typeof hmApp.registerGestureEvent === 'function' &&
      typeof hmApp.unregisterGestureEvent === 'function'

    function put(i, text) {
      const value = text || ' '
      if (value === values[i]) return
      if (fields) fields[i].setProperty(hmUI.prop.TEXT, value)
      values[i] = value
    }

    function lesson(slot, title, i) {
      const info = i < limit ? label(i) : null
      put(slot, info ? (info[2] ? '考 ' : '') + span(i) : '')
      put(title, info ? info[0] : '')
      put(title + 1, info ? info[1] : '')
    }

    function today() {
      const i = begin + (page - 1) * 2
      put(0, '今日课程')
      put(5, '')
      lesson(1, 2, i)
      lesson(4, 6, i + 1)
      if (begin === limit) put(2, '今天没课')
      put(8, pages > 1 ? page + ' / ' + pages : '')
      put(9, page < pages ? '上滑看更多' : '下滑返回')
    }

    // Between schedule changes a minute tick needs no row reads or date objects.
    function updateTime(now) {
      put(0, time(now))
      if (!target) return
      const left = target - now
      if (left <= 180) {
        put(5, String(left))
        put(8, '分钟')
      } else {
        put(5, String(Math.floor(left / 60)))
        put(8, left % 60 ? '小时 ' + left % 60 + ' 分钟' : '小时')
      }
    }

    function countdown(now) {
      let i = begin
      while (i < limit && end(i) <= now) i++
      // An active exam takes priority over an overlapping class.
      if (i < limit && !label(i)[2]) {
        for (let j = i + 1; j < limit && start(j) <= now; j++) {
          if (end(j) > now && label(j)[2]) { i = j; break }
        }
      }
      nextChange = midnight + 1440
      target = 0
      put(6, '')
      put(7, '')
      put(9, swipes ? '上滑看今天' : '')
      if (i === count) {
        updateTime(now)
        put(1, '')
        put(2, begin < limit ? '今日已下课' : '今天没课')
        put(3, '')
        put(4, '暂无后续安排')
        put(5, '')
        put(8, '')
        return
      }
      const from = start(i), to = end(i), info = label(i)
      const active = now >= from
      const left = (active ? to : from) - now
      const days = Math.floor((from - midnight) / 1440)
      if (days) {
        const date = new Date(from * 60000)
        const stamp = days === 1 ? '明天' : (date.getUTCMonth() + 1) + '/' + date.getUTCDate()
        put(1, stamp + ' ' + time(from))
      } else put(1, span(i))
      put(2, info[0])
      put(3, info[1])
      if (left >= 2880) {
        nextChange = Math.min(nextChange, from - 2879)
        updateTime(now)
        put(4, info[2] ? '下次考试' : '下次上课')
        put(5, days <= 99 ? String(days) : '')
        put(8, days <= 99 ? '天后' : new Date(from * 60000).getUTCFullYear() + ' 年')
        return
      }
      put(4, info[2] ? (active ? '距结束' : '距开考') : (active ? '距下课' : '距上课'))
      target = active ? to : from
      nextChange = Math.min(nextChange, target)
      if (active) {
        const next = first(now + 1)
        if (next < limit) nextChange = Math.min(nextChange, start(next))
      }
      updateTime(now)
    }

    function tick() {
      if (screen !== session) return
      const now = Math.floor(clock.utc / 60000) + 480
      if (previous === now) return
      if (now < previous) nextChange = 0
      previous = now
      const day = now - now % 1440
      if (day !== midnight) {
        midnight = day
        begin = first(day)
        limit = first(day + 1440)
        pages = Math.max(1, Math.ceil((limit - begin) / 2))
        page = 0
      }
      if (page) return
      if (now >= nextChange) countdown(now)
      else updateTime(now)
    }

    function swipe(direction) {
      if (screen !== session) return false
      const up = direction === hmApp.gesture.UP
      if (!up && direction !== hmApp.gesture.DOWN) return false
      // Re-read wall time if a sleeping device skipped a minute event.
      tick()
      const next = page + (up ? 1 : -1)
      if (next >= 0 && next <= pages) {
        page = next
        if (page) today()
        else countdown(previous)
      }
      return true
    }

    const session = { clock, tick, swipes }
    screen = session
    tick()
    fields = [
      line(values[0], 28, 22, 42, 27, white),   // clock / heading
      line(values[1], 6, 78, 33, 21, purple),   // time
      line(values[2], 6, 113, 40, 25, white),   // course
      line(values[3], 6, 155, 32, 21, soft),    // room
      line(values[4], 6, 209, 36, 23, purple),  // countdown caption / second time
      line(values[5], 6, 244, 107, 92, white),  // countdown
      line(values[6], 6, 250, 40, 25, white),   // second course
      line(values[7], 6, 292, 32, 21, soft),    // second room
      line(values[8], 12, 350, 36, 22, purple), // unit / page
      line(values[9], 32, 401, 32, 18, soft)    // swipe hint
    ]
    clock.addEventListener(clock.event.MINUTEEND, tick)
    if (swipes) hmApp.registerGestureEvent(swipe)
  }

  __$$hmAppManager$$__.currentApp.current.module = DeviceRuntimeCore.Page({
    build,
    onDestroy() {
      const old = screen
      if (!old) return
      screen = null
      if (old.swipes) hmApp.unregisterGestureEvent()
      const clock = old.clock
      if (clock.removeEventListener) clock.removeEventListener(clock.event.MINUTEEND, old.tick)
    }
  })
})()
