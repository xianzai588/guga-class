// Zepp OS 1.0 / 192 × 480. All times are school time (UTC+8).
(function () {
  const book = JSON.parse(/* GUGA_DATA */null)
  const rows = book.events // [day, start minute, end minute, label index]
  const labels = book.labels // [name, room, isExam, rgb, first section, last section]
  const DAY = 86400000
  const ink = 0xf3f5fa, soft = 0xb4bac6, card = 0x202328, blue = 0x79b1ff
  const widgets = []
  let clock, today, minute, selected, gridStart, detail, live
  let grid = false, section = 0, pair = -1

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
    const widget = hmUI.createWidget(type, p)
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
      x, y, w, h: 38, radius: 19, text: title, text_size: 17,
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
    selected = day === today ? null : day
    detail = null
    grid = false
    pair = -1
    draw()
  }

  function strip(day) {
    const monday = day - weekday(day)
    for (let i = 0; i < 7; i++) {
      const d = monday + i, x = 12 + i * 24
      const start = widgets.length
      text(x, 63, 24, 19, '一二三四五六日'[i], 14, d === day ? blue : soft)
      if (d === day) box(x, 82, 24, 24, 12, blue)
      text(x, 82, 24, 24, String(date(d).getUTCDate()), 15, d === day ? 0x101c32 : ink)
      const j = first(d), count = Math.min(3, first(d + 1) - j)
      for (let k = 0; k < count; k++) {
        box(x + 13 - count * 3 + k * 6, 109, 4, 4, 2, labels[rows[j + k][3]][3])
      }
      tapSince(start, () => dayView(d))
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
    const accent = mix(color, 0xffffff, 0.38)
    box(5, y, 182, 154, 19, card)
    box(5, y + 16, 4, 122, 2, color)
    box(15, y + 10, 113, 23, 11, mix(card, color, 0.22))
    box(21, y + 19, 6, 6, 3, color)
    const tag = status + ' · ' + sectionLabel(labels[id])
    text(29, y + 9, 97, 25, tag, tag.length > 11 ? 11 : 12, accent)
    add(hmUI.widget.IMG, { x: 128, y: y + 2, w: 58, h: 47, src: 'plane-' + color + '.png' })
    text(16, y + 37, 164, 30, short(name, 8), name.length > 6 ? 19 : 23, ink, true)
    text(16, y + 66, 162, 24, short(room || '地点待定', 9, true), 17, soft, true)
    text(16, y + 90, 162, 22, time(from) + ' – ' + time(to), 16, ink, true)
    if (playing) box(16, y + 115, 160, 5, 2, mix(card, color, 0.2))
    if (day === today && !ended) {
      const verb = exam ? (playing ? '距结束' : '距开考') : (playing ? '距下课' : '距上课')
      text(16, y + 121, 51, 29, verb, 16, ink, true)
      const value = text(67, y + 120, 65, 31, '', 22, accent)
      text(132, y + 121, 44, 29, '分钟', 16, ink)
      const bar = playing ? box(16, y + 115, 1, 5, 2, color) : null
      live.update = () => {
        value.setProperty(hmUI.prop.TEXT, String((playing ? to : from) - minute))
        if (bar) bar.setProperty(hmUI.prop.MORE, {
          x: 16, y: y + 115, w: Math.max(1, Math.round(160 * (minute - from) / (to - from))),
          h: 5, radius: 2, color
        })
      }
      live.update()
    } else {
      text(16, y + 119, 162, 29, '共 ' + (to - from) + ' 分钟', 17, accent, true)
    }
    tapSince(start, () => open(index))
  }

  function timeline(day, begin, end, focus) {
    const count = end - begin
    const pages = Math.ceil(count / 2)
    const page = pair < 0 ? Math.floor((Math.min(focus, end - 1) - begin) / 2) : pair
    const start = widgets.length
    text(10, 276, 104, 26, day === today ? '今日课程' : '当日课程', 18, ink, true)
    text(111, 276, 74, 26, pages > 1 ? (page + 1) + '/' + pages + '  ›' : '共 ' + count + ' 门', 15, soft)
    if (pages > 1) tapSince(start, () => { pair = (page + 1) % pages; draw() })
    const base = begin + page * 2
    if (base + 1 < end) box(58, 319, 2, 45, 1, 0x41444a)
    for (let i = base; i < Math.min(base + 2, end); i++) {
      const [, from, to, id] = rows[i]
      const [name, room, exam, color] = labels[id]
      const y = 304 + (i - base) * 45
      const start = widgets.length
      const active = day === today && from <= minute && minute < to
      text(4, y, 48, 22, time(from), 15, active ? blue : ink)
      text(4, y + 21, 48, 18, time(to), 13, soft)
      if (active) box(50, y + 3, 18, 18, 9, 0x243f65)
      box(54, y + 7, 10, 10, 5, active ? blue : color)
      text(71, y, 115, 22, short(name, 7), 16, active ? blue : ink, true)
      text(71, y + 21, 115, 19, short((exam ? '考试 ' : '') + (room || '地点待定'), 8, true), 14, soft, true)
      tapSince(start, () => open(i))
    }
  }
  function daily(day) {
    live.clock = text(40, 13, 112, 28, time(minute), 23, ink)
    text(15, 40, 162, 23, week(day) + ' · ' + stamp(day), 16, blue)
    strip(day)
    const begin = first(day), end = first(day + 1)
    let focus = day < today ? end : begin
    while (focus < end && day === today && rows[focus][2] <= minute) focus++
    if (focus < end || (day < today && begin < end)) {
      hero(focus < end ? focus : begin, 119)
    } else {
      const next = rows[end]
      const start = widgets.length
      box(5, 119, 182, 154, 19, card)
      box(5, 136, 4, 120, 2, blue)
      text(16, 130, 160, 33, begin < end ? '今天的课已上完' :
        day === today ? '今天没课' : '这天没课', 20, ink, true)
      if (next) {
        const [name, room, exam] = labels[next[3]]
        text(16, 170, 160, 25, (exam ? '考试 ' : '下次 ') + stamp(next[0]) + ' ' + time(next[1]), 15, blue, true)
        text(16, 196, 160, 33, short(name, 7), 21, ink, true)
        text(16, 230, 160, 26, short(room || '地点待定', 9, true), 16, soft, true)
        tapSince(start, () => open(end))
      } else text(16, 174, 160, 31, '暂无后续安排', 17, soft, true)
    }
    if (begin < end) timeline(day, begin, end, focus)
    else if (end) button(32, 316, 128, '查看上一节', () => open(end - 1))
  }

  function bells(day) {
    for (const season of book.seasons) {
      if (day >= season[0] && day <= season[1]) return season[2]
    }
    return book.starts
  }

  // Three adjacent days per screen, with the phone's section rows and merged cells.
  function weekGrid() {
    const starts = bells(gridStart)
    text(31, 15, 130, 32, week(gridStart), 21, ink)
    for (let r = 0; r < 8 && section + r < starts.length; r++) {
      const y = 92 + 33 * r
      text(0, y, 36, 16, String(section + r + 1), 13, ink)
      text(0, y + 15, 36, 16, time(starts[section + r]), 12, soft)
      box(37, y + 31, 153, 1, 0, 0x25282d)
    }
    for (let c = 0; c < 3; c++) {
      const d = gridStart + c, x = 37 + 51 * c
      const header = widgets.length
      if (d === today) box(x, 48, 48, 41, 9, 0x21314a)
      text(x, 48, 48, 20, '一二三四五六日'[weekday(d)], 16, d === today ? blue : ink)
      text(x, 69, 48, 19, stamp(d), 13, d === today ? blue : soft)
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
          box(x + 28, y, 20, 20, 8, 0x724522)
          text(x + 28, y, 20, 20, '+', 16, 0xffdb9c)
          tapSince(start, () => dayView(d))
          continue
        }
        filled |= mask
        const h = 33 * (last - r) - 2
        box(x, y, 48, h, 6, mix(0x101318, color, 0.58))
        const chars = Array.from(name)
        const limit = Math.floor((h - 1) / 15)
        const width = chars.length === 4 ? 2 : 3
        const badge = exam && limit > 1 ? 1 : 0
        const n = Math.min(limit - badge - (room && limit > 2 ? 1 : 0), Math.ceil(chars.length / width))
        if (badge) text(x + 3, y + 1, 43, 16, '考试', 13, 0xffdf99, true)
        const step = Math.min(19, Math.floor((h - 2) / (n + badge + (room && n + badge < limit ? 1 : 0))))
        for (let j = 0; j < n; j++) {
          const line = chars.slice(j * width, (j + 1) * width).join('')
          text(x + 3, y + 2 + step * (j + badge), 44, step, line, width === 2 && step > 16 ? 16 : 14, 0xffffff, true)
        }
        if (room && n + badge < limit) {
          const suffix = room.split('-').pop()
          text(x + 3, y + 2 + step * (n + badge), 44, step, short(suffix, 4, true), 13, 0xe0e6ee, true)
        }
        tapSince(start, () => open(i))
      }
    }
    // Mon–Wed, Wed–Fri and Fri–Sun keep the week number unambiguous.
    const offset = weekday(gridStart)
    button(9, 361, 43, '<', () => { gridStart -= offset === 0 ? 3 : 2; draw() })
    button(55, 361, 82, (section + 1) + '-' + Math.min(section + 8, starts.length) + '节', () => {
      section = section + 8 < starts.length ? section + 8 : 0
      draw()
    })
    button(140, 361, 43, '>', () => { gridStart += offset === 4 ? 3 : 2; draw() })
  }

  function details() {
    const [day, from, to, id] = rows[detail]
    const [name, room, exam, color] = labels[id]
    text(28, 19, 136, 30, stamp(day) + ' 周' + '一二三四五六日'[weekday(day)], 19, blue)
    box(5, 61, 182, 277, 19, card)
    box(74, 70, 44, 4, 2, 0x464951)
    box(14, 90, 4, 48, 2, color)
    const title = Array.from(name), place = Array.from(room || '地点待定')
    text(25, 86, 153, 29, title.slice(0, 7).join(''), 20, ink, true)
    if (title.length > 7) {
      text(25, 115, 153, 27, short(title.slice(7).join(''), 8), 18, ink, true)
    } else {
      box(25, 119, 72, 23, 8, mix(card, color, 0.22))
      text(25, 119, 72, 23, exam ? '考试安排' : '教学课表', 14, mix(color, 0xffffff, 0.45))
    }
    text(16, 159, 150, 23, exam ? '考场' : '教室', 15, soft, true)
    text(16, 183, 161, 23, place.slice(0, 9).join(''), 17, ink, true)
    text(16, 206, 161, 23, short(place.slice(9).join(''), 9, true), 17, ink, true)
    text(16, 237, 41, 24, '时间', 15, soft, true)
    text(59, 237, 122, 24, time(from) + '–' + time(to), 17, ink, true)
    text(16, 267, 41, 24, '节次', 15, soft, true)
    text(59, 267, 122, 24, sectionLabel(labels[id]), 17, ink, true)
    text(16, 297, 41, 24, '周次', 15, soft, true)
    text(59, 297, 122, 24, week(day), 17, ink, true)
    button(9, 351, 84, '上一节', () => open(detail - 1))
    button(99, 351, 84, '下一节', () => open(detail + 1))
    button(39, 402, 114, '返回', () => { detail = null; draw() }, true)
  }

  function draw() {
    while (widgets.length) hmUI.deleteWidget(widgets.pop())
    live = {}
    if (detail != null) return details()
    const day = selected == null ? today : selected
    if (grid) weekGrid()
    else daily(day)
    button(21, 407, 73, '今天', () => dayView(today), !grid && day === today)
    button(98, 407, 73, '课表', () => {
      grid = true
      const dayIndex = weekday(day)
      gridStart = day - dayIndex + (dayIndex < 2 ? 0 : dayIndex < 5 ? 2 : 4)
      section = 0
      draw()
    }, grid)
  }

  function tick() {
    const now = clock.utc + 8 * 3600000
    const day = Math.floor(now / DAY), previous = minute
    minute = Math.floor(now / 60000) % 1440
    if (day !== today || minute < previous) {
      today = day
      pair = -1
      return draw()
    }
    for (let i = first(day); i < rows.length && rows[i][0] === day; i++) {
      const [, start, end] = rows[i]
      if ((previous < start && minute >= start) || (previous < end && minute >= end)) {
        pair = -1
        return draw()
      }
    }
    if (live.clock) live.clock.setProperty(hmUI.prop.TEXT, time(minute))
    if (live.update) live.update()
  }

  __$$hmAppManager$$__.currentApp.current.module = DeviceRuntimeCore.Page({
    build() {
      clock = hmSensor.createSensor(hmSensor.id.TIME)
      tick()
      clock.addEventListener(clock.event.MINUTEEND, tick)
    },
    onDestroy() {
      if (clock && clock.removeEventListener) clock.removeEventListener(clock.event.MINUTEEND, tick)
    }
  })
})()
