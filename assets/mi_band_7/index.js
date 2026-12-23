// Zepp OS 1.0 / 192 × 480. All times are school time (UTC+8).
(function () {
  let book, rows, labels
  const DAY = 86400000
  const LEAD = 15
  const ink = 0xf3f5fa, soft = 0xb4bac6, card = 0x202328, blue = 0x79b1ff
  const pages = {}
  let widgets, revision = 0
  let clock, today, minute, selected, gridStart, detail, live
  let island = true, grid = false, section = 0, pair = -1
  let pulse = null

  function time(m) {
    const h = Math.floor(m / 60)
    return (h < 10 ? '0' : '') + h + ':' + (m % 60 < 10 ? '0' : '') + m % 60
  }

  function weekday(day) { return (day + 3) % 7 }
  function date(day) { return new Date(day * DAY) }
  function stamp(day) {
    const d = date(day)
    return (d.getUTCMonth() + 1) + '/' + d.getUTCDate()
  }
  function week(day) {
    const n = Math.floor((day - book.monday) / 7) + 1
    return n > 0 && n <= book.weeks ? '第 ' + n + ' 周' : '学期外'
  }

  // Binary search keeps drawing a day independent of the size of the semester.
  function first(day) {
    let a = 0, b = rows.length
    while (a < b) {
      const mid = (a + b) >> 1
      if (rows[mid][0] < day) a = mid + 1
      else b = mid
    }
    return a
  }

  function mix(a, b, t) {
    let color = 0
    for (let shift = 0; shift < 24; shift += 8) {
      color |= Math.round(((a >> shift) & 255) * (1 - t) + ((b >> shift) & 255) * t) << shift
    }
    return color
  }

  function short(s, n, tail) {
    const chars = Array.from(s)
    if (chars.length <= n) return s
    return tail ? '…' + chars.slice(1 - n).join('') : chars.slice(0, n - 1).join('') + '…'
  }

  function add(type, p) {
    const widget = live.root.createWidget(type, p)
    widgets.push(widget)
    return widget
  }
  function box(x, y, w, h, radius, color) {
    return add(hmUI.widget.FILL_RECT, { x, y, w, h, radius, color })
  }
  function text(x, y, w, h, value, size, color, left) {
    return add(hmUI.widget.TEXT, {
      x, y, w, h, text: value, text_size: size, color,
      align_h: left ? hmUI.align.LEFT : hmUI.align.CENTER_H,
      align_v: hmUI.align.CENTER_V, text_style: hmUI.text_style.ELLIPSIS
    })
  }
  function tapSince(start, fn) {
    for (let i = start; i < widgets.length; i++) {
      widgets[i].addEventListener(hmUI.event.CLICK_UP, fn)
    }
  }
  function button(x, y, w, title, fn, active) {
    add(hmUI.widget.BUTTON, {
      x, y, w, h: 41, radius: 20, text: title, text_size: 19,
      normal_color: active ? 0x293c58 : card, press_color: 0x354867,
      color: active ? blue : ink, click_func: fn
    })
  }

  function open(index) {
    if (index < 0 || index >= rows.length) return
    detail = index
    draw()
  }
  function dayView(day) {
    island = false
    selected = day === today ? null : day
    detail = null
    grid = false
    pair = -1
    draw()
  }

  function showGrid() {
    const day = selected == null ? today : selected
    const dayIndex = weekday(day)
    island = false
    grid = true
    gridStart = day - dayIndex + Math.min(5, dayIndex - dayIndex % 2)
    section = 0
    draw()
  }

  // Stretch NextClassService.ring around the capsule. Measure by path length
  // so progress travels at the same speed on the arcs and on the straight sides.
  function perimeter() {
    const track = 0x424453, purple = 0xa69bfa
    const r = 87, side = 288, quarter = Math.PI * r / 2
    const lengths = [quarter, side, 2 * quarter, side, quarter]
    const total = 4 * quarter + 2 * side
    // One unbroken track. Extend straight strokes two pixels under each arc
    // to cover differences in how firmware rounds the ends of native arcs.
    box(5, 5, 182, 470, 91, track)
    box(13, 13, 166, 454, 83, 0)
    const parts = [], amounts = []
    function shape(i, t) {
      const color = t > 0 ? purple : track
      if (i === 1 || i === 3) {
        const h = Math.round(side * t) + 2 + (t === 1 ? 2 : 0)
        return { x: i === 1 ? 179 : 5, y: i === 1 ? 94 : 386 - h, w: 8, h, radius: 0, color }
      }
      const start = i === 0 ? -90 : i === 2 ? 0 : 180
      return {
        x: 5, y: i === 2 ? 293 : 5, w: 182, h: 182,
        start_angle: start, end_angle: start + Math.max(1, Math.round(t * (i === 2 ? 180 : 90))),
        line_width: 8, color
      }
    }
    let cap, dot, last = -1
    return fraction => {
      let distance = Math.round(total * Math.max(0, Math.min(1, fraction)))
      if (distance === last) return
      last = distance
      let x = 96, y = 9
      for (let i = 0; i < lengths.length; i++) {
        const t = Math.max(0, Math.min(1, distance / lengths[i]))
        if (amounts[i] !== t) {
          const props = shape(i, t)
          if (parts[i]) parts[i].setProperty(hmUI.prop.MORE, props)
          else parts[i] = add(i % 2 ? hmUI.widget.FILL_RECT : hmUI.widget.ARC, props)
          amounts[i] = t
        }
        if (distance >= 0 && distance <= lengths[i]) {
          if (i % 2) {
            x = i === 1 ? 183 : 9
            y = i === 1 ? 96 + distance : 384 - distance
          } else {
            const angle = (i === 0 ? -Math.PI / 2 : i === 2 ? 0 : Math.PI) + distance / r
            x = 96 + Math.cos(angle) * r
            y = (i === 2 ? 384 : 96) + Math.sin(angle) * r
          }
        }
        distance -= lengths[i]
      }
      x = Math.round(x)
      y = Math.round(y)
      if (!cap) {
        cap = box(x - 6, y - 6, 12, 12, 6, purple)
        dot = box(x - 4, y - 4, 8, 8, 4, 0xffffff)
      } else {
        cap.setProperty(hmUI.prop.MORE, { x: x - 6, y: y - 6 })
        dot.setProperty(hmUI.prop.MORE, { x: x - 4, y: y - 4 })
      }
    }
  }

  function countdown() {
    const begin = first(today), end = first(today + 1)
    let index = begin
    while (index < end && rows[index][2] <= minute) index++
    const setProgress = index < end ? perimeter() : null
    live.clock = text(38, 28, 116, 40, time(minute), 28, ink)
    if (index < end) {
      const [, from, to, id] = rows[index]
      const [name, room, exam] = labels[id]
      const playing = minute >= from
      const target = playing ? to : from
      const duration = (playing ? to - from : LEAD) * 60000
      const timed = typeof timer !== 'undefined' && typeof timer.createTimer === 'function'
      const caption = exam ? (playing ? '距结束' : '距开考') : (playing ? '距下课' : '距上课')
      const start = widgets.length
      text(18, 79, 156, 40, short(name, 7), name.length > 6 ? 21 : name.length > 5 ? 24 : 29, ink)
      text(18, 120, 156, 33, short(room || '地点待定', 7, true), 22, soft)
      box(46, 172, 100, 36, 18, 0x2d2946)
      text(46, 172, 100, 36, caption, 22, 0xccc4ff)
      const number = text(16, 207, 160, 113, '', 100, 0xffffff)
      const unit = text(27, 318, 138, 36, '', 24, 0xbab2ff)
      tapSince(start, () => open(index))
      let lastValue, lastUnit, lastSize = 100
      live.update = () => {
        const left = target * 60000 - (clock.utc + 8 * 3600000) % DAY
        const seconds = left <= 60000 && timed
        const value = Math.ceil(left / (seconds ? 1000 : 60000))
        const suffix = seconds ? '秒' : '分钟'
        if (lastValue !== value) {
          const size = value >= 1000 ? 56 : value >= 100 ? 76 : 100
          if (size !== lastSize) {
            number.setProperty(hmUI.prop.MORE, { text_size: size })
            lastSize = size
          }
          number.setProperty(hmUI.prop.TEXT, String(value))
          lastValue = value
        }
        if (lastUnit !== suffix) {
          unit.setProperty(hmUI.prop.TEXT, suffix)
          lastUnit = suffix
        }
        setProgress(1 - left / duration)
      }
      // A full lap is about 1123 pixels. Only fast laps need sub-second ticks.
      if (timed && (playing || target - minute <= LEAD)) {
        live.interval = duration < 1123000 ? 500 : 1000
      }
      live.update()
    } else {
      const start = widgets.length
      text(12, 94, 168, 44, begin < end ? '今日已下课' : '今天没课', 28, ink)
      if (rows[end]) {
        const [day, from, , id] = rows[end]
        const [name, room, exam, color] = labels[id]
        add(hmUI.widget.IMG, { x: 67, y: 155, w: 58, h: 47, src: 'plane-' + color + '.png' })
        text(10, 213, 172, 32, (exam ? '考试 ' : '下次 ') + stamp(day) + ' ' + time(from), 19, 0xbab2ff)
        text(10, 259, 172, 42, short(name, 7), name.length > 5 ? 23 : 29, ink)
        text(10, 303, 172, 34, short(room || '地点待定', 8, true), 21, soft)
        tapSince(start, () => open(end))
      } else text(10, 210, 172, 36, '暂无后续安排', 23, soft)
    }
    button(23, 379, 70, '今天', () => dayView(today))
    button(99, 379, 70, '课表', showGrid)
  }

  function stopPulse() {
    if (pulse != null) {
      timer.stopTimer(pulse)
      pulse = null
    }
  }

  function sectionLabel(label) {
    if (label[2]) return '考试'
    return '第' + label[4] + (label[4] === label[5] ? '' : '-' + label[5]) + '节'
  }

  // Like TodayPage._Hero, the bar measures elapsed class time, never break time.
  function hero(index, y) {
    const [day, from, to, id] = rows[index]
    const [name, room, exam, color] = labels[id]
    const start = widgets.length
    const ended = day < today || (day === today && minute >= to)
    const playing = day === today && !ended && minute >= from
    const status = ended ? '已结束' : playing ? (exam ? '考试中' : '上课中') :
      day === today ? (exam ? '待考试' : '下一节') : '第一节'
    const accent = mix(color, 0xffffff, 0.4)
    box(5, y, 182, 173, 20, card)
    box(5, y + 18, 4, 137, 2, color)
    text(17, y + 5, 110, 31, status, 19, accent, true)
    add(hmUI.widget.IMG, { x: 128, y: y + 1, w: 58, h: 47, src: 'plane-' + color + '.png' })
    text(16, y + 36, 164, 38, short(name, 7), name.length > 5 ? 22 : 27, ink, true)
    text(16, y + 74, 162, 30, short(room || '地点待定', 8, true), 20, soft, true)
    text(16, y + 103, 162, 28, time(from) + ' – ' + time(to), 19, ink, true)
    if (day === today && !ended) {
      if (playing) box(16, y + 132, 160, 5, 2, mix(card, color, 0.2))
      const bar = playing ? box(16, y + 132, 1, 5, 2, color) : null
      const value = text(13, y + 138, 166, 32, '', 19, accent)
      const verb = exam ? (playing ? '距结束' : '距开考') : (playing ? '距下课' : '距上课')
      live.update = () => {
        value.setProperty(hmUI.prop.TEXT, verb + ' ' + ((playing ? to : from) - minute) + ' 分钟')
        if (bar) bar.setProperty(hmUI.prop.MORE, {
          w: Math.max(1, Math.round(160 * (minute - from) / (to - from)))
        })
      }
      live.update()
    } else text(16, y + 135, 162, 32, sectionLabel(labels[id]), 19, accent, true)
    tapSince(start, () => open(index))
  }

  function timeline(begin, end, featured) {
    const count = end - begin - (featured < end ? 1 : 0)
    if (!count) return
    const pages = Math.ceil(count / 2)
    const page = pair < 0 ? Math.min(pages - 1, Math.floor((featured - begin) / 2)) : pair
    const start = widgets.length
    text(10, 267, 103, 29, featured < end ? '其他课程' : '已结束', 19, ink, true)
    if (pages > 1) {
      text(111, 265, 74, 33, (page + 1) + '/' + pages + '  ›', 19, blue)
      tapSince(start, () => { pair = (page + 1) % pages; draw() })
    }
    if (page * 2 + 1 < count) box(63, 311, 2, 49, 1, 0x41444a)
    for (let j = 0; j < 2 && page * 2 + j < count; j++) {
      const pos = begin + page * 2 + j
      const i = pos >= featured ? pos + 1 : pos
      const [, from, , id] = rows[i]
      const [name, room, exam, color] = labels[id]
      const y = 296 + j * 49
      const start = widgets.length
      text(3, y, 52, 29, time(from), 17, ink)
      box(59, y + 9, 10, 10, 5, color)
      text(76, y, 112, 26, short(name, 6), 18, ink, true)
      text(76, y + 25, 112, 23, exam ? '考试' : short(room || '地点待定', 7, true), 16, soft, true)
      tapSince(start, () => open(i))
    }
  }

  function daily(day) {
    text(35, 12, 122, 31, week(day), 21, blue)
    button(15, 45, 40, '<', () => dayView(day - 1))
    button(137, 45, 40, '>', () => dayView(day + 1))
    const header = widgets.length
    text(55, 40, 82, 27, stamp(day), 21, ink)
    text(55, 66, 82, 23, '周' + '一二三四五六日'[weekday(day)], 17, soft)
    tapSince(header, () => dayView(today))
    const begin = first(day), end = first(day + 1)
    let focus = begin
    while (focus < end && day === today && rows[focus][2] <= minute) focus++
    if (focus < end) {
      hero(focus, 91)
    } else {
      const next = rows[end]
      const start = widgets.length
      box(5, 91, 182, 173, 19, card)
      text(12, 102, 168, 37, begin < end ? '今日已下课' :
        day === today ? '今天没课' : '这天没课', 24, ink)
      if (next) {
        const [name, room, exam] = labels[next[3]]
        text(11, 147, 170, 30, (exam ? '考试 ' : '下次 ') + stamp(next[0]) + ' ' + time(next[1]), 18, blue)
        text(12, 180, 168, 39, short(name, 7), name.length > 6 ? 22 : 26, ink)
        text(12, 220, 168, 30, short(room || '地点待定', 8, true), 20, soft)
        tapSince(start, () => open(end))
      } else text(12, 174, 168, 35, '暂无后续安排', 21, soft)
    }
    if (begin < end) timeline(begin, end, focus)
    else if (end) button(32, 310, 128, '查看上一节', () => open(end - 1))
  }

  function bells(day) {
    for (const season of book.seasons) {
      if (day >= season[0] && day <= season[1]) return season[2]
    }
    return book.starts
  }

  // Two adjacent days per screen, with the phone's section rows and merged cells.
  function weekGrid() {
    const starts = bells(gridStart)
    text(31, 15, 130, 32, week(gridStart), 21, ink)
    for (let r = 0; r < 8 && section + r < starts.length; r++) {
      const y = 92 + 33 * r
      text(0, y, 46, 30, time(starts[section + r]), 15, soft)
    }
    for (let c = 0; c < 2; c++) {
      const d = gridStart + c, x = 47 + 72 * c
      const header = widgets.length
      if (d === today) box(x, 46, 69, 44, 11, 0x21314a)
      text(x, 45, 69, 24, '周' + '一二三四五六日'[weekday(d)], 18, d === today ? blue : ink)
      text(x, 69, 69, 21, stamp(d), 16, d === today ? blue : soft)
      tapSince(header, () => dayView(d))
      const times = bells(d)
      let filled = 0, marked = 0
      for (let i = first(d); i < rows.length && rows[i][0] === d; i++) {
        const [, from, to, id] = rows[i]
        const [name, room, exam, color, a, b] = labels[id]
        let top = a - 1, bottom = b
        if (exam) {
          top = 0
          while (top + 1 < times.length && times[top + 1] <= from) top++
          bottom = top + 1
          while (bottom < times.length && times[bottom] < to) bottom++
        }
        const r = Math.max(0, top - section)
        const last = Math.min(8, bottom - section)
        if (last <= r) continue
        const mask = (1 << last) - (1 << r)
        const start = widgets.length
        const y = 92 + r * 33
        if (mask & filled) {
          // Overlapping appointments remain accessible in the day's timeline.
          if (marked & (1 << r)) continue
          marked |= 1 << r
          box(x + 49, y, 20, 20, 8, 0x724522)
          text(x + 49, y, 20, 20, '+', 16, 0xffdb9c)
          tapSince(start, () => dayView(d))
          continue
        }
        filled |= mask
        const h = 33 * (last - r) - 2
        box(x, y, 69, h, 9, mix(0x101318, color, 0.58))
        const limit = Math.floor(h / 21)
        const width = name.length === 4 && limit > 1 ? 2 : 3
        const lines = []
        if (exam && limit > 1) lines.push('考试')
        const chars = Array.from(short(name, (limit - lines.length) * width))
        for (let j = 0; j < chars.length; j += width) lines.push(chars.slice(j, j + width).join(''))
        const showRoom = room && lines.length < limit
        if (showRoom) lines.push(short(room.split('-').pop(), 4, true))
        const topY = y + Math.floor((h - lines.length * 21) / 2)
        for (let j = 0; j < lines.length; j++) {
          const hint = showRoom && j === lines.length - 1
          text(x, topY + j * 21, 69, 21, lines[j], hint ? 16 : 19, hint ? 0xe0e6ee : 0xffffff)
        }
        tapSince(start, () => open(i))
      }
    }
    // Mon/Tue, Wed/Thu, Fri/Sat, Sat/Sun keep both columns in the same week.
    const offset = weekday(gridStart)
    button(9, 357, 43, '<', () => { gridStart -= offset === 5 ? 1 : 2; draw() })
    button(55, 357, 82, (section + 1) + '-' + Math.min(section + 8, starts.length) + '节', () => {
      section = section + 8 < starts.length ? section + 8 : 0
      draw()
    })
    button(140, 357, 43, '>', () => { gridStart += offset === 4 ? 1 : 2; draw() })
  }

  function details() {
    const [day, from, to, id] = rows[detail]
    const [name, room, exam, color] = labels[id]
    text(28, 19, 136, 30, stamp(day) + ' 周' + '一二三四五六日'[weekday(day)], 19, blue)
    box(5, 65, 182, 269, 20, card)
    box(5, 85, 5, 229, 2, color)
    const title = Array.from(name), place = Array.from(room || '地点待定')
    const lines = Math.min(3, Math.ceil(title.length / 7))
    for (let i = 0; i < lines; i++) {
      const row = title.slice(i * 7)
      text(14, 134 - 16 * (lines - 1) + i * 32, 164, 34,
        i === 2 ? short(row.join(''), 7) : row.slice(0, 7).join(''), title.length > 6 ? 22 : 26, ink)
    }
    text(14, 76, 164, 27, sectionLabel(labels[id]), 19, mix(color, 0xffffff, 0.45))
    text(14, 199, 164, 33, time(from) + ' – ' + time(to), 22, ink)
    text(14, 242, 164, 24, exam ? '考场' : '教室', 17, soft)
    text(14, 267, 164, 30, place.slice(0, 8).join(''), place.length > 7 ? 20 : 22, ink)
    if (place.length > 8) text(14, 296, 164, 29, short(place.slice(8).join(''), 8, true), 20, ink)
    button(9, 351, 84, '上一节', () => open(detail - 1))
    button(99, 351, 84, '下一节', () => open(detail + 1))
    button(39, 402, 114, '返回', () => { detail = null; draw() }, true)
  }

  // Keep one native group per tab. Rebuild only for a different date, section,
  // timeline page or schedule phase. Details are transient.
  function draw() {
    const mode = detail != null ? 'details' : island ? 'island' : grid ? 'grid' : 'daily'
    if (mode === 'grid' && section >= bells(gridStart).length) section = 0
    const key = mode === 'grid' ? today + '/' + gridStart + '/' + section :
      mode === 'daily' ? revision + '/' + selected + '/' + pair :
      mode === 'details' ? detail : revision
    let page = pages[mode]
    if (page && page === live && page.key === key) return
    stopPulse()
    if (live) {
      if (live === pages.details) {
        hmUI.deleteWidget(live.root)
        pages.details = null
        page = pages[mode]
      } else live.root.setProperty(hmUI.prop.VISIBLE, false)
    }
    if (page && page.key === key) {
      live = page
      if (live.clock) live.clock.setProperty(hmUI.prop.TEXT, time(minute))
      if (live.update) live.update()
      live.root.setProperty(hmUI.prop.VISIBLE, true)
    } else {
      if (page) hmUI.deleteWidget(page.root)
      live = pages[mode] = {
        key, root: hmUI.createWidget(hmUI.widget.GROUP, { x: 0, y: 0, w: 192, h: 480 })
      }
      widgets = []
      render()
      widgets = null
    }
    if (live.interval) pulse = timer.createTimer(live.interval - clock.utc % live.interval, live.interval, tick, {})
  }

  function render() {
    if (detail != null) return details()
    if (island) return countdown()
    const day = selected == null ? today : selected
    if (grid) weekGrid()
    else daily(day)
    button(23, 403, 74, '倒计时', () => {
      island = true
      selected = null
      draw()
    }, true)
    if (grid) button(102, 403, 66, '今天', () => dayView(today))
    else button(102, 403, 66, '课表', showGrid)
  }

  function tick() {
    const now = clock.utc + 8 * 3600000
    const day = Math.floor(now / DAY), previous = minute
    minute = Math.floor(now / 60000) % 1440
    if (day !== today || minute < previous) {
      today = day
      revision++
      pair = -1
      return draw()
    }
    if (minute === previous) {
      if (live.update) live.update()
      return
    }
    for (let i = first(day); i < rows.length && rows[i][0] === day; i++) {
      const [, start, end] = rows[i]
      if ((previous < start && minute >= start) || (previous < end && minute >= end) ||
        (previous < start - LEAD && minute >= start - LEAD)) {
        revision++
        pair = -1
        return draw()
      }
    }
    if (live.clock) live.clock.setProperty(hmUI.prop.TEXT, time(minute))
    if (live.update) live.update()
  }

  __$$hmAppManager$$__.currentApp.current.module = DeviceRuntimeCore.Page({
    build() {
      hmUI.createWidget(hmUI.widget.FILL_RECT, { x: 0, y: 0, w: 192, h: 480, radius: 0, color: 0 })
      book = JSON.parse(/* GUGA_DATA */null)
      rows = book.events // [day, start minute, end minute, label index]
      labels = book.labels // [name, room, isExam, rgb, first section, last section]
      clock = hmSensor.createSensor(hmSensor.id.TIME)
      tick()
      clock.addEventListener(clock.event.MINUTEEND, tick)
    },
    onDestroy() {
      stopPulse()
      if (clock && clock.removeEventListener) clock.removeEventListener(clock.event.MINUTEEND, tick)
    }
  })
})()
