// Zepp OS 1.0, 192 × 480. Rows are [calendar day, start minute, end minute, label].
(function () {
  const schedule = JSON.parse(/* GUGA_DATA */null)
  const rows = schedule.events
  const dayMs = 86400000
  let clock, fields
  let selected = -1 // Follow the current or next event until the user browses.
  let current = 0

  function two(n) {
    return (n < 10 ? '0' : '') + n
  }

  function time(n) {
    return two(Math.floor(n / 60)) + ':' + two(n % 60)
  }

  function date(day) {
    const d = new Date(day * dayMs)
    return (d.getUTCMonth() + 1) + '/' + d.getUTCDate() + ' 周' +
      '日一二三四五六'[d.getUTCDay()]
  }

  // Keep the end of a long location visible, since it often contains the room number.
  function lines(text, width) {
    const chars = Array.from(text)
    if (chars.length <= width) return [text, '']
    const last = chars.length > width * 2
      ? '…' + chars.slice(1 - width).join('')
      : chars.slice(width).join('')
    return [chars.slice(0, width).join(''), last]
  }

  function refresh() {
    // Match the phone's school clock (UTC+8), including when travelling.
    const now = clock.utc + 8 * 3600000
    const today = Math.floor(now / dayMs)
    const minute = Math.floor(now / 60000) % 1440
    let first = 0
    while (first < rows.length && (rows[first][0] < today ||
      (rows[first][0] === today && rows[first][2] <= minute))) first++
    current = selected < 0 ? first : selected
    const row = rows[current]
    let texts
    if (!row) {
      texts = [time(minute), date(today), '本表已结束', '暂无安排', '',
        '可查看上一节', '', '请及时更新课表']
    } else {
      const [day, start, end, id] = row
      const [name, room, exam] = schedule.labels[id]
      const diff = day - today
      const remaining = start - minute
      let status
      if (diff < 0 || (diff === 0 && minute >= end)) status = '已结束'
      else if (diff > 0) status = diff === 1 ? '明天' : diff + ' 天后'
      else if (remaining > 0) status = remaining + ' 分钟后'
      else status = '还剩 ' + (end - minute) + ' 分钟'
      const title = lines(name, 6)
      const where = lines(room || '地点待定', 8)
      texts = [time(minute), date(day), (exam ? '考试 ' : '') + status,
        title[0], title[1], where[0], where[1], time(start) + ' - ' + time(end)]
    }
    for (let i = 0; i < fields.length; i++) fields[i].setProperty(hmUI.prop.TEXT, texts[i])
  }

  function move(delta) {
    const target = current + delta
    if (target < 0 || target >= rows.length) return
    selected = target
    refresh()
  }

  function label(y, h, size, color, w) {
    return hmUI.createWidget(hmUI.widget.TEXT, {
      x: (192 - w) / 2, y, w, h, text: '', color, text_size: size,
      align_h: hmUI.align.CENTER_H, align_v: hmUI.align.CENTER_V,
      text_style: hmUI.text_style.ELLIPSIS
    })
  }

  function button(x, y, w, text, click, primary) {
    hmUI.createWidget(hmUI.widget.BUTTON, {
      x, y, w, h: 50, radius: 25, text, text_size: 20,
      color: primary ? 0x061d1c : 0xf4f7ff,
      normal_color: primary ? 0x65ebce : 0x212d40,
      press_color: primary ? 0x35bfa5 : 0x3a4c66,
      click_func: click
    })
  }

  __$$hmAppManager$$__.currentApp.current.module = DeviceRuntimeCore.Page({
    build() {
      clock = hmSensor.createSensor(hmSensor.id.TIME)
      hmUI.createWidget(hmUI.widget.FILL_RECT, {
        x: 8, y: 84, w: 176, h: 40, radius: 20, color: 0x103631
      })
      fields = [
        label(14, 36, 27, 0xffffff, 92),
        label(48, 31, 21, 0xb8c7df, 150),
        label(84, 40, 18, 0x65ebce, 170),
        label(136, 35, 27, 0xffffff, 180),
        label(171, 35, 27, 0xffffff, 180),
        label(215, 30, 21, 0x9acaff, 180),
        label(245, 30, 21, 0x9acaff, 180),
        label(283, 39, 24, 0xf4f7ff, 178)
      ]
      button(6, 337, 86, '上一节', () => move(-1), false)
      button(100, 337, 86, '下一节', () => move(1), false)
      button(34, 397, 124, '回到现在', () => { selected = -1; refresh() }, true)
      refresh()
      clock.addEventListener(clock.event.MINUTEEND, refresh)
    },
    onDestroy() {
      if (clock && clock.removeEventListener) clock.removeEventListener(clock.event.MINUTEEND, refresh)
    }
  })
})()
