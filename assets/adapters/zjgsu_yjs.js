// 浙江工商大学研究生教育综合管理系统（Allogene）。仅使用当前学校页面的本人会话。
const portal = 'https://yjszhgl.zjgsu.edu.cn';
const kbPath = '/py/page/student/grkcb.htm';
const fetchConcurrency = 3;
const bridge = window.shiguangBridgePromise;
const loginRequired = '请在浙江工商大学研究生教务重新登录后再采集';

// 浙江工商大学常规 12 节作息（页面正文未提供作息说明时的兜底）
const fallbackSlots = [
  ['08:05', '08:50'],
  ['08:55', '09:40'],
  ['09:50', '10:35'],
  ['10:40', '11:25'],
  ['11:30', '12:15'],
  ['13:40', '14:25'],
  ['14:35', '15:20'],
  ['15:30', '16:15'],
  ['16:25', '17:10'],
  ['18:30', '19:15'],
  ['19:25', '20:10'],
  ['20:20', '21:05'],
].map(([startTime, endTime], index) => ({ number: index + 1, startTime, endTime }));

const cnDigits = { 零: 0, 一: 1, 二: 2, 两: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9 };
const dayMap = { 一: 1, 二: 2, 三: 3, 四: 4, 五: 5, 六: 6, 日: 7, 天: 7 };

function normalizeText(value) {
  return String(value == null ? '' : value).replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
}

function cnToInt(raw) {
  const s = String(raw || '').replace(/\s/g, '');
  if (!s) return NaN;
  if (/^\d+$/.test(s)) return Number(s);
  if (s === '十') return 10;
  if (s.length === 1) return Object.prototype.hasOwnProperty.call(cnDigits, s) ? cnDigits[s] : NaN;
  const idx = s.indexOf('十');
  if (idx === -1) return NaN;
  const high = idx === 0 ? 1 : cnDigits[s[idx - 1]];
  const low = idx === s.length - 1 ? 0 : cnDigits[s[idx + 1]];
  return (high === undefined || low === undefined) ? NaN : high * 10 + low;
}

function formatTime(value) {
  const match = typeof value === 'string' ? value.match(/^(\d{1,2}):(\d{2})(?::\d{2})?$/) : null;
  if (!match) return null;
  const hour = Number(match[1]);
  const minute = Number(match[2]);
  if (hour > 23 || minute > 59) return null;
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
}

function timeToMinutes(value) {
  const t = formatTime(value);
  return t ? Number(t.slice(0, 2)) * 60 + Number(t.slice(3)) : -1;
}

function validSlots(list) {
  if (!Array.isArray(list) || !list.length || list.length > 48) return false;
  let lastEnd = '';
  for (let i = 0; i < list.length; i++) {
    const slot = list[i];
    if (!slot || Number(slot.number) !== i + 1) return false;
    if (!slot.startTime || !slot.endTime || slot.startTime >= slot.endTime || slot.startTime < lastEnd) {
      return false;
    }
    lastEnd = slot.endTime;
  }
  return true;
}

function isLoginPage(doc, rawHtml, url) {
  if (url && /\/cas\/login/i.test(url)) return true;
  if (doc?.querySelector?.('form input[type="password"]')) return true;
  if (rawHtml && /\/cas\/login|Kaptcha\.jpg|type=["']password/i.test(rawHtml)) return true;
  return false;
}

if (location.origin !== portal || isLoginPage(document, '', location.href)) {
  throw Error(loginRequired);
}

function readSelectOptions(selectEl) {
  if (!selectEl) return { options: [], selectedIndex: 0, name: '' };
  const options = [];
  let selectedIndex = 0;
  for (const option of selectEl.querySelectorAll('option')) {
    const value = normalizeText(option.value);
    if (!value) continue;
    const label = normalizeText(option.textContent || option.value);
    if (option.selected === true || option.hasAttribute?.('selected')) selectedIndex = options.length;
    options.push({ value, label });
  }
  return {
    options,
    selectedIndex,
    name: normalizeText(selectEl.getAttribute?.('name') || selectEl.id || ''),
  };
}

function looksLikeCoursePage(doc) {
  return !!(doc && (
    doc.querySelector('#kcbForm, #zc, select[name="zc"], #xn, select[name="xn"], table.table-course')
    || findTimetable(doc)
  ));
}

function findTimetable(doc) {
  if (!doc?.querySelector) return null;
  const direct = doc.querySelector('table.table-course');
  if (direct && /星期/.test(direct.textContent || '')) return direct;
  for (const table of doc.querySelectorAll('table')) {
    const txt = table.textContent || '';
    if (/星期一/.test(txt) && (/第\s*\d+\s*节/.test(txt) || /第[一二三四五六七八九十]+节/.test(txt))) {
      return table;
    }
  }
  return null;
}

function buildTableGrid(table) {
  const grid = [];
  const occupied = [];
  const rows = Array.from(table.querySelectorAll('tr'));
  rows.forEach((tr, rowIndex) => {
    let col = 0;
    for (const cell of Array.from(tr.children)) {
      const tag = (cell.tagName || '').toLowerCase();
      if (tag !== 'td' && tag !== 'th') continue;
      while (occupied[rowIndex] && occupied[rowIndex][col]) col++;
      const colspan = Math.max(parseInt(cell.getAttribute('colspan') || '1', 10) || 1, 1);
      const rowspan = Math.max(parseInt(cell.getAttribute('rowspan') || '1', 10) || 1, 1);
      for (let i = 0; i < rowspan; i++) {
        const r = rowIndex + i;
        grid[r] = grid[r] || [];
        occupied[r] = occupied[r] || [];
        for (let j = 0; j < colspan; j++) {
          if (!i && !j) grid[r][col] = { cell, rowspan };
          occupied[r][col + j] = true;
        }
      }
      col += colspan;
    }
  });
  return grid;
}

function findDayColumns(grid) {
  const map = {};
  for (let r = 0; r < Math.min(2, grid.length); r++) {
    (grid[r] || []).forEach((entry, col) => {
      if (!entry || !entry.cell) return;
      const match = normalizeText(entry.cell.textContent).replace(/\s/g, '').match(/^(?:星期|周)([一二三四五六日天])$/);
      if (match && dayMap[match[1]]) map[col] = dayMap[match[1]];
    });
    if (Object.keys(map).length) break;
  }
  return map;
}

function findRowSection(row) {
  for (let col = 0; col < Math.min(3, (row || []).length); col++) {
    const entry = row[col];
    if (!entry || !entry.cell) continue;
    const raw = normalizeText(entry.cell.textContent).replace(/\s/g, '');
    const m = raw.match(/^第?(\d+|[一二三四五六七八九十]+)节?$/);
    if (m) {
      const num = cnToInt(m[1]);
      if (num >= 1 && num <= 20) return num;
    }
  }
  return null;
}

function elementToLines(el) {
  const html = el.innerHTML != null ? String(el.innerHTML) : String(el.textContent || '');
  return html
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(?:p|div|li)>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, "'")
    .split('\n')
    .map(line => normalizeText(line))
    .filter(Boolean);
}

function parseWeeksText(raw) {
  const weeks = new Set();
  const s = normalizeText(raw);
  if (!s) return [];
  for (const seg of s.split(/[,，、;；]/)) {
    let part = seg.trim();
    if (!part) continue;
    let parity = null;
    if (/[（(]?\s*单\s*周?\s*[）)]?/.test(part)) parity = '单';
    if (/[（(]?\s*双\s*周?\s*[）)]?/.test(part)) {
      if (parity) return [];
      parity = '双';
    }
    part = part.replace(/[（(][^（）()]*[）)]/g, '').replace(/[单双]/g, '');
    const m = part.match(/第?\s*(\d+)\s*(?:[-~～至到—–]\s*(\d+))?\s*周?/);
    if (!m) continue;
    const start = Number(m[1]);
    const end = Number(m[2] ?? m[1]);
    if (start < 1 || end < start || end > 60) continue;
    for (let w = start; w <= end; w++) {
      if (parity === '单' && w % 2 === 0) continue;
      if (parity === '双' && w % 2 === 1) continue;
      weeks.add(w);
    }
  }
  return [...weeks].sort((a, b) => a - b);
}

function parseCourseBlock(lines, strongText, day, fallbackStart, fallbackEnd, fixedWeek) {
  let name = normalizeText(strongText) || normalizeText(lines[0] || '');
  name = name.replace(/^[|\s]+/, '');
  if (!name) return null;

  const sectionIdx = lines.findIndex(line => /第\s*\d+\s*节/.test(line));
  let startSection = fallbackStart;
  let endSection = fallbackEnd;
  if (sectionIdx >= 0) {
    const numbers = (lines[sectionIdx].match(/第\s*(\d+)\s*节/g) || [])
      .map(token => Number(token.replace(/\D/g, '')))
      .filter(num => num > 0);
    if (numbers.length) {
      startSection = Math.min(...numbers);
      endSection = Math.max(...numbers);
    }
  }
  if (!startSection || !endSection || endSection < startSection) return null;

  let weeks = fixedWeek ? [fixedWeek] : [];
  if (!weeks.length) {
    const weekLine = lines.find(line => /\d+\s*(?:[-~～至到—–]\s*\d+)?\s*周/.test(line));
    if (weekLine) weeks = parseWeeksText(weekLine);
  }
  if (!weeks.length) return null;

  const metaStart = sectionIdx >= 0 ? sectionIdx + 1 : 1;
  const tail = lines.slice(metaStart).filter(line => !/\d+\s*(?:[-~～至到—–]\s*\d+)?\s*周/.test(line));
  let teacher = normalizeText(tail[0] || '');
  let position = normalizeText(tail[1] || '');
  if (!position && /楼|室|馆|场地|校区|通知|待定|实验|机房|教室|中心|院/.test(teacher)) {
    position = teacher;
    teacher = '';
  }

  return {
    name,
    teacher,
    position,
    day,
    startSection,
    endSection,
    weeks,
  };
}

function parseTimetableDoc(doc, fixedWeek) {
  const table = findTimetable(doc);
  if (!table) return null;
  const grid = buildTableGrid(table);
  const dayColumns = findDayColumns(grid);
  const colKeys = Object.keys(dayColumns);
  if (!colKeys.length) return null;

  const courses = [];
  for (let row = 1; row < grid.length; row++) {
    const rowSection = findRowSection(grid[row]);
    for (const key of colKeys) {
      const entry = grid[row] ? grid[row][Number(key)] : null;
      if (!entry || !entry.cell) continue;
      const cell = entry.cell;
      const day = dayColumns[key];
      const fallbackStart = rowSection;
      const fallbackEnd = rowSection ? rowSection + (entry.rowspan || 1) - 1 : null;

      const anchors = Array.from(cell.querySelectorAll('a'))
        .filter(a => /第\s*\d+\s*节/.test(a.textContent || '') || normalizeText(a.textContent).length > 1);
      if (anchors.length) {
        for (const anchor of anchors) {
          const strong = anchor.querySelector('strong');
          const course = parseCourseBlock(
            elementToLines(anchor),
            strong ? strong.textContent : '',
            day,
            fallbackStart,
            fallbackEnd,
            fixedWeek,
          );
          if (course) courses.push(course);
        }
        continue;
      }

      const rawLines = elementToLines(cell);
      if (rawLines.length >= 2) {
        const strong = cell.querySelector('strong');
        const course = parseCourseBlock(
          rawLines,
          strong ? strong.textContent : '',
          day,
          fallbackStart,
          fallbackEnd,
          fixedWeek,
        );
        if (course) courses.push(course);
      }
    }
  }
  return courses;
}

function parseTimeSlotsFromDoc(doc) {
  const bodyText = doc?.body?.textContent || '';
  if (!bodyText) return null;
  const normalized = bodyText
    .replace(/[：]/g, ':')
    .replace(/[–—~～至]/g, '-')
    .replace(/\s+/g, ' ');
  const pattern = /第(\d+|[一二三四五六七八九十]+)节?:?\s*(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})/g;
  const collected = new Map();
  let match;
  while ((match = pattern.exec(normalized)) !== null) {
    const number = cnToInt(match[1]);
    const startTime = formatTime(match[2]);
    const endTime = formatTime(match[3]);
    if (!number || !startTime || !endTime) continue;
    if (timeToMinutes(startTime) >= timeToMinutes(endTime)) continue;
    collected.set(number, { number, startTime, endTime });
  }
  const slots = Array.from(collected.values()).sort((a, b) => a.number - b.number);
  return validSlots(slots) ? slots : null;
}

function mergeAndDistinctCourses(courses) {
  if (!Array.isArray(courses) || courses.length <= 1) return courses || [];
  const list = courses.map(c => ({
    name: c.name || '',
    teacher: c.teacher || '',
    position: c.position || '',
    day: c.day,
    startSection: c.startSection,
    endSection: c.endSection,
    weeks: Array.isArray(c.weeks) ? [...new Set(c.weeks)].sort((a, b) => a - b) : [],
  }));

  list.sort((a, b) =>
    a.name.localeCompare(b.name)
    || a.teacher.localeCompare(b.teacher)
    || a.position.localeCompare(b.position)
    || a.day - b.day
    || a.weeks.join(',').localeCompare(b.weeks.join(','))
    || a.startSection - b.startSection);

  const withSections = [];
  let current = list[0];
  for (let i = 1; i < list.length; i++) {
    const next = list[i];
    const sameWeeks = current.name === next.name
      && current.teacher === next.teacher
      && current.position === next.position
      && current.day === next.day
      && current.weeks.join(',') === next.weeks.join(',');
    if (sameWeeks && current.endSection + 1 === next.startSection) {
      current.endSection = next.endSection;
    } else if (sameWeeks && current.startSection === next.startSection && current.endSection === next.endSection) {
      continue;
    } else {
      withSections.push(current);
      current = next;
    }
  }
  withSections.push(current);

  withSections.sort((a, b) =>
    a.name.localeCompare(b.name)
    || a.teacher.localeCompare(b.teacher)
    || a.position.localeCompare(b.position)
    || a.day - b.day
    || a.startSection - b.startSection
    || a.endSection - b.endSection);

  const merged = [];
  let head = withSections[0];
  for (let i = 1; i < withSections.length; i++) {
    const next = withSections[i];
    const sameSection = head.name === next.name
      && head.teacher === next.teacher
      && head.position === next.position
      && head.day === next.day
      && head.startSection === next.startSection
      && head.endSection === next.endSection;
    if (sameSection) {
      head.weeks = [...new Set([...head.weeks, ...next.weeks])].sort((a, b) => a - b);
    } else {
      merged.push(head);
      head = next;
    }
  }
  merged.push(head);
  return merged;
}

async function fetchCourseDoc(url) {
  const response = await fetch(portal + url, {
    method: 'GET',
    mode: 'same-origin',
    credentials: 'same-origin',
  });
  const html = await response.text();
  if (response.status === 401 || response.status === 403 || isLoginPage(null, html, response.url)) {
    throw Error(loginRequired);
  }
  if (!response.ok) throw Error(`浙商大研究生教务请求失败（HTTP ${response.status}）`);
  const doc = new DOMParser().parseFromString(html, 'text/html');
  if (isLoginPage(doc, html, response.url)) throw Error(loginRequired);
  return doc;
}

async function runWithConcurrency(tasks, limit) {
  const results = new Array(tasks.length);
  let cursor = 0;
  const worker = async () => {
    while (cursor < tasks.length) {
      const index = cursor++;
      results[index] = await tasks[index]();
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, tasks.length) }, worker));
  return results;
}

async function choose(title, items, selected) {
  const index = await bridge.showSingleSelection(title, JSON.stringify(items), selected);
  if (index == null || !(index >= 0 && index < items.length)) throw Error('已取消采集');
  return index;
}

const initialDoc = await fetchCourseDoc(kbPath);
const xnInfo = readSelectOptions(initialDoc.querySelector('#xn, select[name="xn"]'));
const xjInfo = readSelectOptions(initialDoc.querySelector('#xj, select[name="xj"], #xq, select[name="xq"]'));
const zcInfo = readSelectOptions(initialDoc.querySelector('#zc, select[name="zc"]'));

if (!looksLikeCoursePage(initialDoc)) {
  throw Error('未获取到浙商大研究生课表页，请重新登录后重试');
}

let chosenXn = xnInfo.options[xnInfo.selectedIndex] || null;
let chosenXj = xjInfo.options[xjInfo.selectedIndex] || null;
if (xnInfo.options.length > 1) {
  const idx = await choose('选择学年', xnInfo.options.map(o => o.label), xnInfo.selectedIndex);
  chosenXn = xnInfo.options[idx];
}
if (xjInfo.options.length > 1) {
  const idx = await choose('选择学期', xjInfo.options.map(o => o.label), xjInfo.selectedIndex);
  chosenXj = xjInfo.options[idx];
}

const weeksList = zcInfo.options.map(o => Number(o.value)).filter(v => Number.isInteger(v) && v > 0);
const xnParam = xnInfo.name || 'xn';
const xjParam = xjInfo.name || 'xj';
const zcParam = zcInfo.name || 'zc';

window.shiguangBridge.showToast('正在读取浙商大研究生课表…');

let rawCourses = [];
if (weeksList.length && chosenXn && chosenXj) {
  const tasks = weeksList.map(week => async () => {
    const query = `${kbPath}?${encodeURIComponent(xnParam)}=${encodeURIComponent(chosenXn.value)}`
      + `&${encodeURIComponent(xjParam)}=${encodeURIComponent(chosenXj.value)}`
      + `&${encodeURIComponent(zcParam)}=${encodeURIComponent(week)}`;
    const doc = await fetchCourseDoc(query);
    const list = parseTimetableDoc(doc, week);
    if (list) return { ok: true, list };
    return looksLikeCoursePage(doc) ? { ok: true, list: [] } : { ok: false, list: [] };
  });
  const results = await runWithConcurrency(tasks, fetchConcurrency);
  const okWeeks = results.filter(r => r && r.ok).length;
  if (!okWeeks) throw Error('未能读取研究生课表数据，请重新登录后重试');
  for (const r of results) {
    if (r && r.list.length) rawCourses.push(...r.list);
  }
} else {
  // 无周次下拉框时，直接解析当前学期总表。
  const targetDoc = (chosenXn && chosenXj && (
    chosenXn.value !== xnInfo.options[xnInfo.selectedIndex]?.value
    || chosenXj.value !== xjInfo.options[xjInfo.selectedIndex]?.value
  ))
    ? await fetchCourseDoc(
      `${kbPath}?${encodeURIComponent(xnParam)}=${encodeURIComponent(chosenXn.value)}`
      + `&${encodeURIComponent(xjParam)}=${encodeURIComponent(chosenXj.value)}`,
    )
    : initialDoc;
  const list = parseTimetableDoc(targetDoc, null);
  if (!list) throw Error('未能解析浙商大研究生课表表格，请确认登录后重试');
  rawCourses = list;
}

const merged = mergeAndDistinctCourses(rawCourses);
const slots = parseTimeSlotsFromDoc(initialDoc) || fallbackSlots;
const skipped = [];
const courses = [];
for (const c of merged) {
  if (c.startSection < 1 || c.endSection < c.startSection || c.endSection > slots.length) {
    skipped.push(`「${c.name}」节次 ${c.startSection}-${c.endSection} 超出 ${slots.length} 节作息，未导入，可在课表里手动补上`);
    continue;
  }
  courses.push(c);
}

const sourceTerm = [chosenXn?.label, chosenXj?.label].filter(Boolean).join(' ') || undefined;
const maxWeek = courses.reduce((max, c) => Math.max(max, ...c.weeks), 0);

await bridge.savePresetTimeSlots(JSON.stringify(slots));
await bridge.saveCourseConfig(JSON.stringify({
  sourceTerm,
  semesterTotalWeeks: maxWeek || 20,
  skippedRows: skipped.length,
  skippedCourses: skipped,
  semesterStartDate: null,
  confirmSemesterStart: true,
  firstDayOfWeek: 1,
}));
await bridge.saveImportedCourses(JSON.stringify(courses));
window.shiguangBridge.notifyTaskCompletion();
