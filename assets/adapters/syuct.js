// 沈阳化工大学本科正方教务（ASP.NET 经典版 xskbcx.aspx）。仅使用当前学校页面的本人会话。
const portal = 'https://jws.syuct.edu.cn';
const bridge = window.shiguangBridgePromise;
const loginRequired = '请在沈阳化工大学教务系统重新登录后再采集';
const dayMap = { '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '日': 7, '天': 7 };
const termNames = { '1': '第一学期', '2': '第二学期', '3': '第三学期（短学期）' };

function clean(s) {
  return String(s || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
}

function decodeHtml(s) {
  return String(s || '')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&#39;/g, "'")
    .replace(/&quot;/gi, '"')
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)));
}

function isLoginDoc(doc, rawHtml) {
  if (doc?.querySelector?.('form input[type="password"], #icode, img[src*="CheckCode.aspx"]')) {
    return true;
  }
  if (rawHtml && /CheckCode\.aspx|欢迎使用正方教务管理系统！请登录|type=["']password["']/i.test(rawHtml)) {
    return true;
  }
  return false;
}

if (location.origin !== portal || isLoginDoc(document)) {
  throw Error(loginRequired);
}

function collectDocs(root) {
  const docs = [];
  const seen = new Set();
  function walk(doc) {
    if (!doc || seen.has(doc)) return;
    seen.add(doc);
    docs.push(doc);
    const frames = doc.querySelectorAll ? doc.querySelectorAll('iframe, frame') : [];
    for (const frame of frames) {
      try {
        const inner = frame.contentDocument || (frame.contentWindow && frame.contentWindow.document);
        if (inner) walk(inner);
      } catch (_) { /* 跨域 iframe 忽略 */ }
    }
  }
  walk(root);
  return docs;
}

function findScheduleTable(doc) {
  if (!doc?.querySelector) return null;
  const byId = doc.querySelector('table#Table1');
  if (byId) return byId;
  const tables = doc.querySelectorAll ? doc.querySelectorAll('table') : [];
  for (const table of tables) {
    const txt = clean(table.textContent || '');
    if (/星期[一二三四五六日天]/.test(txt) && (/第1节/.test(txt) || txt.includes('上午'))) {
      return table;
    }
  }
  return null;
}

function findInTree(root) {
  for (const doc of collectDocs(root)) {
    const table = findScheduleTable(doc);
    if (table) return { doc, table, url: doc.URL || location.href };
  }
  return null;
}

function scheduleUrl(root) {
  const base = location.origin + location.pathname.replace(/[^/]*$/, '');
  for (const doc of collectDocs(root)) {
    const links = doc.querySelectorAll ? doc.querySelectorAll('a[href*="xskbcx.aspx"]') : [];
    for (const link of links) {
      const href = link.getAttribute ? link.getAttribute('href') : link.href;
      if (href) return new URL(href, base).toString();
    }
  }
  let xh = '';
  try {
    xh = new URLSearchParams(location.search).get('xh') || '';
  } catch (_) {}
  if (!xh) {
    for (const doc of collectDocs(root)) {
      const links = doc.querySelectorAll ? doc.querySelectorAll('a[href*="xh="]') : [];
      for (const link of links) {
        const href = link.getAttribute ? link.getAttribute('href') : (link.href || '');
        const m = href.match(/[?&]xh=([^&#]+)/i);
        if (m && m[1]) {
          xh = decodeURIComponent(m[1]);
          break;
        }
      }
      if (xh) break;
      const html = doc.documentElement?.innerHTML || '';
      const m = html.match(/[?&]xh=([0-9A-Za-z_-]{4,})/i);
      if (m) {
        xh = m[1];
        break;
      }
    }
  }
  return new URL(xh ? `xskbcx.aspx?xh=${encodeURIComponent(xh)}` : 'xskbcx.aspx', base).toString();
}

async function fetchHtmlDoc(url, init) {
  const response = await fetch(url, {
    credentials: 'include',
    ...init,
  });
  const html = await response.text();
  if (response.status === 401 || response.status === 403 || isLoginDoc(null, html)) {
    throw Error(loginRequired);
  }
  if (!response.ok) throw Error('沈阳化工大学教务请求失败，请重试');
  const doc = new DOMParser().parseFromString(html, 'text/html');
  if (isLoginDoc(doc, html)) throw Error(loginRequired);
  return doc;
}

function readTermOptions(doc) {
  const yearSel = doc.querySelector('select#xnd, select[name="xnd"]');
  const termSel = doc.querySelector('select#xqd, select[name="xqd"]');
  if (!yearSel || !termSel) return null;
  const years = [...yearSel.options].map(o => clean(o.value)).filter(Boolean);
  const terms = [...termSel.options].map(o => clean(o.value)).filter(Boolean);
  if (!years.length || !terms.length) return null;
  const combos = [];
  for (const year of years) {
    for (const term of terms) combos.push({ year, term });
  }
  const currentYear = clean(yearSel.value);
  const currentTerm = clean(termSel.value);
  const currentIndex = Math.max(
    0,
    combos.findIndex(c => c.year === currentYear && c.term === currentTerm),
  );
  return { combos, currentIndex, currentYear, currentTerm };
}

async function fetchTermDoc(url, doc, target, year, term) {
  const hidden = name => doc.querySelector(`input[name="${name}"]`)?.value ?? '';
  const body = new URLSearchParams();
  body.set('__EVENTTARGET', target);
  body.set('__EVENTARGUMENT', '');
  body.set('__LASTFOCUS', '');
  body.set('__VIEWSTATE', hidden('__VIEWSTATE'));
  const gen = hidden('__VIEWSTATEGENERATOR');
  if (gen) body.set('__VIEWSTATEGENERATOR', gen);
  const ev = hidden('__EVENTVALIDATION');
  if (ev) body.set('__EVENTVALIDATION', ev);
  body.set('xnd', year);
  body.set('xqd', term);
  return fetchHtmlDoc(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: body.toString(),
  });
}

function parseWeeks(text) {
  const weeks = new Set();
  const s = String(text || '');
  const globalOdd = /\|?\s*[（(]?单周?[）)]?/.test(s);
  const globalEven = /\|?\s*[（(]?双周?[）)]?/.test(s);
  const body = s
    .replace(/\|.*$/, '')
    .replace(/[（(]\s*[单双]周?\s*[）)]/g, '')
    .replace(/[单双]周/g, '');
  for (const raw of body.split(/[,，、;；]/)) {
    const part = raw.trim();
    const m = part.match(/第?\s*(\d+)\s*(?:[-~～至到—–]\s*(\d+))?\s*周?/);
    if (!m) continue;
    const start = Number(m[1]);
    const end = m[2] ? Number(m[2]) : start;
    if (start < 1 || end < start || end > 60) continue;
    for (let w = start; w <= end; w++) {
      if (globalOdd && w % 2 === 0) continue;
      if (globalEven && w % 2 === 1) continue;
      weeks.add(w);
    }
  }
  return [...weeks].sort((a, b) => a - b);
}

function parseTimeLine(line) {
  const m = clean(line).match(
    /^(?:周|星期)([一二三四五六日天])第(\d+(?:[,，\-~～]\d+)*)节(?:\{([^}]*)\})?$/,
  );
  if (m) {
    const day = dayMap[m[1]] || 0;
    const nums = m[2].match(/\d+/g)?.map(Number).filter(n => n >= 1 && n <= 20) || [];
    const startSection = nums.length ? Math.min(...nums) : 0;
    const endSection = nums.length ? Math.max(...nums) : 0;
    const weeks = parseWeeks(m[3] || '');
    return { day, startSection, endSection, weeks };
  }
  const brace = clean(line).match(/\{([^}]*第?\d+[^}]*周[^}]*)\}/);
  if (brace) {
    const dayM = clean(line).match(/(?:周|星期)([一二三四五六日天])/);
    const secM = clean(line).match(/第(\d+(?:[,，\-~～]\d+)*)节/);
    const nums = secM ? (secM[1].match(/\d+/g)?.map(Number) || []) : [];
    return {
      day: dayM ? (dayMap[dayM[1]] || 0) : 0,
      startSection: nums.length ? Math.min(...nums) : 0,
      endSection: nums.length ? Math.max(...nums) : 0,
      weeks: parseWeeks(brace[1]),
    };
  }
  return null;
}

function cellLines(cell) {
  const html = cell.innerHTML != null ? String(cell.innerHTML) : String(cell.textContent || '');
  return html
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(?:p|div|li)>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .split('\n')
    .map(line => clean(decodeHtml(line)));
}

function splitCellBlocks(lines) {
  const blocks = [];
  let current = [];
  for (const line of lines) {
    if (!line) {
      if (current.length) {
        blocks.push(current);
        current = [];
      }
    } else {
      current.push(line);
    }
  }
  if (current.length) blocks.push(current);

  const result = [];
  for (const block of blocks) {
    const timeIndexes = [];
    for (let i = 0; i < block.length; i++) {
      if (parseTimeLine(block[i])) timeIndexes.push(i);
    }
    if (timeIndexes.length <= 1) {
      result.push(block);
      continue;
    }
    for (let k = 0; k < timeIndexes.length; k++) {
      const start = Math.max(0, timeIndexes[k] - 1);
      const end = k + 1 < timeIndexes.length ? Math.max(start + 1, timeIndexes[k + 1] - 1) : block.length;
      result.push(block.slice(start, end));
    }
  }
  return result;
}

function isAuxiliaryLine(line) {
  return /^(?:调|停|补|考试时间|人数|学分|课程性质)[:：]?/.test(line)
    || /^\(\d{4}-\d{2}-\d{2}/.test(line)
    || /^(?:必修|选修|限选|任选|公选|通识)/.test(line);
}

function parseTable(table) {
  const rows = [...table.querySelectorAll('tr')];
  if (!rows.length) return [];

  // 用逻辑网格展开 rowSpan / colSpan，确保星期列和节次行准确对应。
  const grid = [];
  for (let r = 0; r < rows.length; r++) {
    grid[r] = grid[r] || [];
    let c = 0;
    for (const cell of rows[r].querySelectorAll('td, th')) {
      while (grid[r][c]) c++;
      const rs = Math.max(1, Number(cell.rowSpan) || 1);
      const cs = Math.max(1, Number(cell.colSpan) || 1);
      for (let dr = 0; dr < rs; dr++) {
        grid[r + dr] = grid[r + dr] || [];
        for (let dc = 0; dc < cs; dc++) {
          grid[r + dr][c + dc] = { cell, origin: dr === 0 && dc === 0, rowSpan: rs };
        }
      }
      c += cs;
    }
  }

  const colDay = new Map();
  for (let r = 0; r < Math.min(3, grid.length); r++) {
    for (let c = 0; c < grid[r].length; c++) {
      const slot = grid[r][c];
      if (!slot) continue;
      const m = clean(slot.cell.textContent || '').match(/^星期([一二三四五六日天])$/);
      if (m) colDay.set(c, dayMap[m[1]]);
    }
    if (colDay.size) break;
  }

  const courses = [];
  for (let r = 0; r < grid.length; r++) {
    let rowSection = 0;
    for (let c = 0; c < Math.min(3, grid[r].length); c++) {
      const m = clean(grid[r][c]?.cell.textContent || '').match(/^第(\d+)节$/);
      if (m) {
        rowSection = Number(m[1]);
        break;
      }
    }
    for (let c = 0; c < grid[r].length; c++) {
      const slot = grid[r][c];
      if (!slot || !slot.origin) continue;
      const fallbackDay = colDay.get(c) || 0;
      const blocks = splitCellBlocks(cellLines(slot.cell));
      for (const block of blocks) {
        const timeIdx = block.findIndex(line => parseTimeLine(line));
        if (timeIdx < 1) continue;
        const parsed = parseTimeLine(block[timeIdx]);
        const name = block[0];
        const day = parsed.day || fallbackDay;
        const startSection = parsed.startSection || rowSection;
        const endSection = parsed.endSection || (rowSection ? rowSection + slot.rowSpan - 1 : 0);
        if (!name || !day || !startSection || !endSection || !parsed.weeks.length) continue;
        const rest = block.slice(timeIdx + 1).filter(line => line && !isAuxiliaryLine(line));
        const teacher = rest[0] || '';
        const position = rest[1] || '';
        courses.push({
          name,
          teacher,
          position,
          day,
          startSection,
          endSection,
          weeks: parsed.weeks,
        });
      }
    }
  }
  return mergeCourses(courses);
}

function mergeCourses(list) {
  const bySlot = new Map();
  for (const item of list) {
    const key = [item.name, item.teacher, item.position, item.day, item.startSection, item.endSection].join('\0');
    const existing = bySlot.get(key);
    if (existing) {
      existing.weeks = [...new Set([...existing.weeks, ...item.weeks])].sort((a, b) => a - b);
    } else {
      bySlot.set(key, { ...item, weeks: [...item.weeks] });
    }
  }
  const sorted = [...bySlot.values()].sort((a, b) =>
    a.day - b.day ||
    a.startSection - b.startSection ||
    a.name.localeCompare(b.name) ||
    a.teacher.localeCompare(b.teacher) ||
    a.position.localeCompare(b.position),
  );
  const merged = [];
  for (const cur of sorted) {
    const prev = merged[merged.length - 1];
    if (
      prev &&
      prev.name === cur.name &&
      prev.teacher === cur.teacher &&
      prev.position === cur.position &&
      prev.day === cur.day &&
      prev.endSection + 1 === cur.startSection &&
      prev.weeks.length === cur.weeks.length &&
      prev.weeks.every((w, i) => w === cur.weeks[i])
    ) {
      prev.endSection = cur.endSection;
    } else {
      merged.push(cur);
    }
  }
  return merged;
}

let schedule = findInTree(document);
if (!schedule) {
  const url = scheduleUrl(document);
  const doc = await fetchHtmlDoc(url, { method: 'GET' });
  const table = findScheduleTable(doc);
  if (!table) {
    throw Error('未找到沈阳化工大学课表，请先登录并进入「学生个人课表」页面后再试');
  }
  schedule = { doc, table, url };
}

let termName = '';
const termInfo = readTermOptions(schedule.doc);
if (termInfo) {
  let chosen = termInfo.combos[termInfo.currentIndex];
  if (termInfo.combos.length > 1) {
    const labels = termInfo.combos.map(c => `${c.year} 学年 ${termNames[c.term] || `第${c.term}学期`}`);
    const picked = await bridge.showSingleSelection('导入哪个学期', JSON.stringify(labels), termInfo.currentIndex);
    if (picked == null || !(picked >= 0 && picked < termInfo.combos.length)) {
      throw Error('已取消采集');
    }
    chosen = termInfo.combos[picked];
  }
  termName = `${chosen.year} 学年 ${termNames[chosen.term] || `第${chosen.term}学期`}`;
  if (chosen.year !== termInfo.currentYear || chosen.term !== termInfo.currentTerm) {
    const target = chosen.year !== termInfo.currentYear ? 'xnd' : 'xqd';
    const nextDoc = await fetchTermDoc(schedule.url, schedule.doc, target, chosen.year, chosen.term);
    const nextTable = findScheduleTable(nextDoc);
    if (!nextTable) throw Error('切换学期后未获取到课表，请重试');
    schedule = { doc: nextDoc, table: nextTable, url: schedule.url };
  }
}

const courses = parseTable(schedule.table);
if (!courses.length) {
  throw Error('该学期课表为空，请确认所选学年学期是否有课');
}

const maxWeek = Math.max(20, ...courses.flatMap(c => c.weeks));
await bridge.saveImportedCourses(JSON.stringify(courses));
await bridge.saveCourseConfig(JSON.stringify({
  semesterTotalWeeks: maxWeek,
  ...(termName ? { termName } : {}),
}));
window.shiguangBridge.notifyTaskCompletion();
