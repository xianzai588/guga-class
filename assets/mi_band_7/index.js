// Zepp OS 1.0, 192 × 480 safe area. The phone resolves the timetable.
// Each record is 11 base-36 digits: start minute (UTC+8, 6), duration (3), label (2).
(function () {
  const data = /* GUGA_DATA */null
  const compact = /* GUGA_AMAZFIT */false
  const rows = data[0], labels = data[1]
  const count = rows.length / 11
  const white = 0xf6f7ff, soft = 0xadaeb6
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

  // Use the phone's dark SkyCard colors and the same tint as its status badge.
  const cell = 0x1e2126, gray = 0x666a76, violet = 0xa69bfa, lead = 15
  function mix(a, b, t) {
    let c = 0
    for (let shift = 0; shift < 24; shift += 8) {
      c |= Math.round(((a >> shift) & 255) * (1 - t) + ((b >> shift) & 255) * t) << shift
    }
    return c
  }

  const examRows = data[2]
  // Keep today's existing timeline until the last class ends. Then open
  // directly on unexpired exams. The phone supplies sorted exam indices.
  function listPlan(now, begin, limit) {
    let last = 0
    for (let i = begin; i < limit; i++) {
      if (!label(i)[2]) last = Math.max(last, end(i))
    }
    const today = now < last
    let change = today ? last : Infinity
    const upcoming = []
    for (let j = 0; j < examRows.length; j++) {
      const i = examRows[j]
      if (i < begin) continue
      if (i < limit) {
        if (today || end(i) <= now) continue
        change = Math.min(change, end(i))
      }
      upcoming.push(i)
    }
    const lessons = today || !upcoming.length ? Math.max(1, Math.ceil((limit - begin) / 2)) : 0
    const exams = Math.ceil(upcoming.length / 2)
    return { change, upcoming, lessons, exams }
  }
  function examDate(i) {
    const date = new Date(start(i) * 60000)
    return (date.getUTCMonth() + 1) + '/' + date.getUTCDate() + '  周' + '日一二三四五六'[date.getUTCDay()]
  }

  function build() {
    if (screen) return
    const clock = hmSensor.createSensor(hmSensor.id.TIME)
    const widgets = {}, hidden = {}, values = []
    let drawing = false, datesShown = false
    let page = 0, midnight = -1, begin, limit, plan, previous = -1
    let nextChange = 0, target = 0, duration = 0, active = false
    let accent, planeColor, lastWidth, lastDistance
    const swipes = typeof hmApp !== 'undefined' && hmApp.gesture &&
      typeof hmApp.registerGestureEvent === 'function' &&
      typeof hmApp.unregisterGestureEvent === 'function'

    // Each key owns a single native widget for the entire session. No widget
    // groups, click listeners, timers, animations or deletions during swipes.
    function draw(key, type, props) {
      // Amazfit Band 7 is 194 × 368. Keep arcs circular and reduce the
      // vertical gaps and font heights in the two shared content layouts.
      if (compact) {
        props.x++
        if (key === 'outer' || key === 'inner') props.h -= 112
        else if (key !== 'tip' && String(key).slice(0, 3) !== 'arc') {
          props.y = Math.round(props.y * 368 / 480)
          if (key !== 'plane') props.h = Math.max(1, Math.round(props.h * 368 / 480))
          if (props.text_size) props.text_size = Math.min(props.text_size, props.h - 1)
        }
      }
      if (type === hmUI.widget.FILL_RECT) {
        // Native rounded rectangles must fit even on a one-pixel progress
        // bar and after scaling the shorter Amazfit layout.
        props.radius = Math.min(props.radius, props.w >> 1, props.h >> 1)
      }
      if (widgets[key]) widgets[key].setProperty(hmUI.prop.MORE, props)
      else widgets[key] = hmUI.createWidget(type, props)
    }
    function show(key, visible) {
      if (Boolean(hidden[key]) === !visible) return
      widgets[key].setProperty(hmUI.prop.VISIBLE, visible)
      hidden[key] = !visible
    }
    function box(key, x, y, w, h, radius, color) {
      draw(key, hmUI.widget.FILL_RECT, { x, y, w, h, radius, color })
    }
    // Shared text slots: 0 heading, 1–3 first lesson, 4 caption/second time,
    // 5 number, 6–7 second lesson, 8 unit/page, 9 swipe hint, 10 badge.
    function text(key, value, x, y, w, h, size, color, left) {
      values[key] = value || ' '
      draw(key, hmUI.widget.TEXT, {
        x, y, w, h, text: values[key], text_size: size, color,
        align_h: left ? hmUI.align.LEFT : hmUI.align.CENTER_H,
        align_v: hmUI.align.CENTER_V, text_style: hmUI.text_style.ELLIPSIS
      })
    }
    function put(key, value) {
      value = value || ' '
      if (value === values[key]) return
      values[key] = value
      if (widgets[key]) widgets[key].setProperty(hmUI.prop.TEXT, value)
    }

    // Stretch NextClassService.ring over the capsule. The two straight strokes
    // overlap the curved ends by 2 px. Only a changed segment gets a native write.
    const radius = 89, side = compact ? 176 : 288, quarter = Math.PI * radius / 2
    const lengths = [quarter, side, 2 * quarter, side, quarter]
    const amounts = []
    function perimeter(fraction) {
      let distance = Math.round((4 * quarter + 2 * side) * fraction)
      if (distance === lastDistance) return
      lastDistance = distance
      let x = 96, y = 7
      for (let i = 0; i < 5; i++) {
        const t = Math.min(1, Math.max(0, distance / lengths[i]))
        if (amounts[i] !== t) {
          amounts[i] = t
          const color = t ? violet : gray
          if (i % 2) {
            const h = Math.round(t * side) + (t === 1 ? 4 : 2)
            box('arc' + i, i === 1 ? 182 : 4, i === 1 ? 94 : 98 + side - h, 6, h, 0, color)
          } else {
            const angle = i === 0 ? -90 : i === 2 ? 0 : 180
            draw('arc' + i, hmUI.widget.ARC, {
              x: 4, y: i === 2 ? side + 4 : 4, w: 184, h: 184, radius,
              start_angle: angle, end_angle: angle + Math.max(1, Math.round(t * (i === 2 ? 180 : 90))),
              line_width: 6, color
            })
          }
        }
        if (distance >= 0 && distance <= lengths[i]) {
          if (i % 2) {
            x = i === 1 ? 185 : 7
            y = i === 1 ? 96 + distance : 96 + side - distance
          } else {
            const angle = (i === 0 ? -Math.PI / 2 : i === 2 ? 0 : Math.PI) + distance / radius
            x = 96 + Math.cos(angle) * radius
            y = (i === 2 ? 96 + side : 96) + Math.sin(angle) * radius
          }
        }
        distance -= lengths[i]
      }
      box('tip', Math.round(x) - 4, Math.round(y) - 4, 8, 8, 4, fraction ? 0xe4e0ff : gray)
    }

    function lesson(i, y, slot, exam) {
      const info = i === undefined ? null : label(i)
      const color = info ? info[3] : soft
      const title = info ? info[0] : begin === limit && slot === 1 ? '今天没课' : ''
      const room = info ? info[1] : ''
      box(slot === 1 ? 'chip' : 'dot', 19, y + 9, 12, 12, 6, info ? color : cell)
      const name = slot === 1 ? 2 : 6
      if (exam && info) {
        // Reuse the hidden number and badge slots for the two exam dates.
        datesShown = true
        const tint = mix(color, white, 0.4)
        text(slot === 1 ? 5 : 10, examDate(i), 40, y - 3, 142, 26, 17, tint, true)
        text(slot, span(i), 40, y + 23, 142, 25, 19, tint, true)
        text(name, title, 40, y + 48, 142, 32, title.length > 6 ? 19 : 22, white, true)
        text(name + 1, room, 40, y + 80, 142, 26, 17, soft, true)
        return
      }
      text(slot, info ? (info[2] ? '考 ' : '') + span(i) : '', 40, y, 142, 30,
        info && info[2] ? 17 : 20, mix(color, white, 0.4), true)
      text(name, title, 40, y + 33, 142, 34, title.length > 6 ? 19 : title.length > 5 ? 22 : 25, white, true)
      text(name + 1, room, 40, y + 71, 142, 28, room.length > 7 ? 17 : 19, soft, true)
    }

    function today() {
      const exam = page > plan.lessons
      const index = exam ? page - plan.lessons : page
      const pages = exam ? plan.exams : plan.lessons
      const offset = (index - 1) * 2
      const i = exam ? plan.upcoming[offset] : begin + offset
      const second = exam ? plan.upcoming[offset + 1] : i + 1 < limit ? i + 1 : undefined
      const pair = second !== undefined
      show('mask', true)
      show('plane', false)
      show('bar', false)
      show('track', false)
      box('card', 6, 73, 180, pair ? 260 : 132, 21, cell)
      box('rail', 24, 104, 2, pair ? 128 : 1, 1, pair ? 0x494b52 : cell)
      text(0, exam ? '考试日程' : '今日课程', 29, 23, 134, 38, 25, white)
      put(5, '')
      put(10, '')
      lesson(!exam && i >= limit ? undefined : i, 89, 1, exam)
      lesson(second, 217, 4, exam)
      put(8, pages > 1 ? index + ' / ' + pages : '')
      put(9, index < pages ? '上滑看更多' : !exam && plan.exams ? '上滑看考试' : '下滑返回')
    }

    function progress(now) {
      const fraction = target ? Math.max(0, 1 - (target - now) / duration) : 0
      perimeter(fraction)
      if (!target) return
      const width = Math.round(136 * fraction)
      if (width === lastWidth) return
      lastWidth = width
      if (width) box('bar', 28, 199, width, 8, Math.min(4, width >> 1), accent)
      show('bar', width > 0)
    }

    function card(info, badge, when) {
      if (!widgets.mask) {
        // A single opaque layer hides the whole ring on the timeline.
        box('mask', 0, 0, 192, 480, 0, 0)
      }
      show('mask', false)
      box('card', 15, 65, 162, 153, 20, cell)
      box('rail', 15, 83, 4, 117, 2, accent)
      box('chip', 27, 75, 79, 26, 13, mix(cell, accent, 0.22))
      box('dot', 36, 85, 7, 7, 3, accent)
      if (planeColor !== accent) {
        draw('plane', hmUI.widget.IMG, { x: 120, y: 66, w: 52, h: 42, src: 'plane-' + accent + '.png' })
        planeColor = accent
      }
      show('plane', true)
      text(10, badge, 45, 75, 57, 26, 16, mix(accent, 0xffffff, 0.4))
      text(2, info[0], 28, 106, 143, 35, info[0].length > 6 ? 19 : info[0].length > 5 ? 22 : 26, white, true)
      text(3, info[1], 28, 141, 143, 28, info[1].length > 7 ? 17 : 19, soft, true)
      text(1, when, 28, 169, 143, 27, 18, white, true)
      box('track', 28, 199, 136, 8, 4, mix(cell, accent, 0.18))
      if (!widgets.bar) box('bar', 28, 199, 1, 8, 0, 0)
      show('track', target > 0)
      if (!target) show('bar', false)
      lastWidth = -1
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
      progress(now)
    }

    function countdown(now) {
      let i = begin
      while (i < limit && end(i) <= now) i++
      if (i < limit && !label(i)[2]) {
        for (let j = i + 1; j < limit && start(j) <= now; j++) {
          if (end(j) > now && label(j)[2]) { i = j; break }
        }
      }
      nextChange = midnight + 1440
      const has = i < count
      const info = has ? label(i) : [begin < limit ? '今日已下课' : '今天没课', '暂无后续安排', false, label(0)[3]]
      accent = info[3]
      const from = has ? start(i) : 0
      active = has && now >= from
      target = active ? end(i) : from
      duration = active ? target - from : lead
      const days = Math.floor((from - midnight) / 1440)
      const exam = info[2]
      let when = '', caption = '今日安排', badge = '已结束'
      if (has) {
        badge = exam ? (active ? '考试中' : '待考试') : (active ? '上课中' : '下一节')
        caption = exam ? (active ? '距结束' : '距开考') : (active ? '距下课' : '距上课')
        if (days) {
          const date = new Date(from * 60000)
          const stamp = days === 1 ? '明天' : (date.getUTCMonth() + 1) + '/' + date.getUTCDate()
          when = stamp + ' ' + time(from)
        } else when = span(i)
        nextChange = Math.min(nextChange, target)
        if (active) {
          const next = first(now + 1)
          if (next < limit) nextChange = Math.min(nextChange, start(next))
        }
      }
      if (from - now >= 2880) {
        nextChange = Math.min(nextChange, from - 2879)
        caption = exam ? '下次考试' : '下次上课'
        target = 0
      }
      if (!widgets.outer) {
        box('outer', 4, 4, 184, 472, 92, gray)
        box('inner', 10, 10, 172, 460, 86, 0)
        perimeter(target ? Math.max(0, 1 - (target - now) / duration) : 0)
      }
      card(info, badge, when)
      text(0, time(now), 35, 20, 122, 39, 27, white)
      text(4, caption, 21, 226, 150, 34, 22, 0xd6d1ff)
      if (!widgets[5] || datesShown) {
        text(5, '', 13, 256, 166, 94, 83, 0xffffff)
        datesShown = false
      }
      if (!widgets[6]) {
        text(6, '', 40, 250, 142, 34, 25, white, true)
        text(7, '', 40, 288, 142, 28, 19, soft, true)
        text(8, '', 16, 350, 160, 34, 21, 0xdcdee5)
        text(9, '', 30, 399, 132, 30, 17, soft)
      }
      put(6, '')
      put(7, '')
      put(9, swipes ? '上滑看今天' : '')
      if (target) updateTime(now)
      else {
        perimeter(0)
        put(5, has ? (days <= 999 ? String(days) : '') : String(limit - begin))
        put(8, has ? (days <= 999 ? '天后' : new Date(from * 60000).getUTCFullYear() + ' 年') : '项')
      }
    }

    function refresh() {
      const now = Math.floor(clock.utc / 60000) + 480
      if (previous === now) return
      if (now < previous) { nextChange = 0; plan = null }
      previous = now
      const day = now - now % 1440
      if (day !== midnight) {
        midnight = day
        begin = first(day)
        limit = first(day + 1440)
        plan = null
        page = 0
      }
      if (page) {
        if (!plan || now >= plan.change) {
          plan = listPlan(now, begin, limit)
          page = 1
          today()
        }
        return
      }
      if (now >= nextChange) countdown(now)
      else updateTime(now)
    }

    function tick() {
      if (screen !== session || drawing) return
      drawing = true
      try { refresh() } finally { drawing = false }
    }

    function swipe(direction) {
      if (screen !== session) return false
      const up = direction === hmApp.gesture.UP
      if (!up && direction !== hmApp.gesture.DOWN) return false
      // Re-read wall time if a sleeping device skipped a minute event.
      if (drawing) return true
      drawing = true
      try {
        refresh()
        if (!plan || previous >= plan.change) plan = listPlan(previous, begin, limit)
        const next = page + (up ? 1 : -1)
        if (next >= 0 && next <= plan.lessons + plan.exams) {
          page = next
          if (page) today()
          else countdown(previous)
        }
      } finally {
        drawing = false
      }
      return true
    }

    const session = { clock, tick, swipes }
    screen = session
    tick()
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
