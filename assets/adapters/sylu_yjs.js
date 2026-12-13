// 沈阳理工大学研究生教务（南京南软 GMIS 5.0）。仅使用当前学校页面的本人会话。
const portal = 'https://yjsgl.sylu.edu.cn';
const bridge = window.shiguangBridgePromise;
const loginRequired = '请在沈阳理工大学研究生教务重新登录后再采集';

const text = value => typeof value === 'string' ? value.replace(/\u00a0/g, ' ').trim() : '';

function decodeHtml(raw) {
  return String(raw == null ? '' : raw)
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, "'")
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)));
}

function isLoginPage(doc, rawHtml, url) {
  if (url && /\/home\/(?:stu)?login(?:$|[?#])/i.test(url)) return true;
  if (doc?.querySelector?.('form input[type="password"]')) return true;
  if (rawHtml && /^\s*</.test(rawHtml) && /login_do|stulogin|研究生教育教学管理系统登录|type=["']password/i.test(rawHtml)) {
    return true;
  }
  return false;
}

if (location.origin !== portal || isLoginPage(document, '', location.href)) {
  throw Error(loginRequired);
}

async function requestJson(path, options = {}) {
  const response = await fetch(portal + path, {
    mode: 'same-origin',
    credentials: 'same-origin',
    ...options,
    headers: {
      'X-Requested-With': 'XMLHttpRequest',
      ...(options.headers || {}),
    },
  });
  const body = await response.text();
  if (response.status === 401 || response.status === 403 || isLoginPage(null, body, response.url)) {
    throw Error(loginRequired);
  }
  if (!response.ok) throw Error(`沈理研究生教务请求失败（HTTP ${response.status}），请重试`);
  try {
    return JSON.parse(body);
  } catch (_) {
    throw Error('沈理研究生教务未返回可识别的 JSON 数据，请确认登录后重试');
  }
}

async function choose(title, items, selected) {
  const index = await bridge.showSingleSelection(title, JSON.stringify(items), selected);
  if (index == null || !(index >= 0 && index < items.length)) throw Error('已取消采集');
  return index;
}

function parseWeeks(expression) {
  const raw = text(expression);
  if (!raw) return [];
  const weeks = new Set();
  const globalOdd = /(?:^|[\s（(])单周?(?:[\s）)]|$)/.test(raw);
  const globalEven = /(?:^|[\s（(])双周?(?:[\s）)]|$)/.test(raw);
  if (globalOdd && globalEven) return [];

  const cleaned = raw.replace(/^(?:连续周|单周|双周|间隔周|周次)[:：\s]*/g, '');
  for (const seg of cleaned.split(/[,，、;；]/)) {
    let part = seg.trim();
    if (!part) continue;
    let parity = null;
    for (;;) {
      const note = part.match(/^(.*?)\s*[（(]\s*([^（）()]*?)\s*[）)]\s*(周?)$/);
      if (!note) break;
      if (note[2] === '单' || note[2] === '双') {
        if (parity) return [];
        parity = note[2];
      }
      part = note[1] + note[3];
    }
    const match = part.match(/^第?\s*(\d+)\s*(?:[-~～至到—–]\s*(\d+))?\s*周?\s*([单双])?\s*周?$/);
    if (!match || (match[3] && parity)) return [];
    parity = parity ?? match[3] ?? (globalOdd ? '单' : (globalEven ? '双' : null));
    const start = Number(match[1]);
    const end = Number(match[2] ?? match[1]);
    if (start < 1 || end < start || end > 60) return [];
    for (let w = start; w <= end; w++) {
      if ((parity === '单' && w % 2 === 0) || (parity === '双' && w % 2 === 1)) continue;
      weeks.add(w);
    }
  }
  return [...weeks].sort((a, b) => a - b);
}

function rowHasCourse(row) {
  for (let day = 1; day <= 7; day++) {
    const val = row[`z${day}`] ?? row[`Z${day}`];
    if (text(String(val ?? '').replace(/<[^>]+>/g, ''))) return true;
  }
  return false;
}

function buildSectionMap(rows, maxSlots) {
  const validRows = rows.filter(r => r && typeof r === 'object');
  const ids = validRows.map(r => Number(r.jcid ?? r.JCID));

  // 如果 jcid 已经是 1..N 连续正整数，直接使用。
  if (ids.length && ids.every(id => Number.isInteger(id) && id >= 1 && id <= 48) && Math.max(...ids) <= Math.max(maxSlots, ids.length)) {
    const map = new Map();
    for (const r of validRows) {
      map.set(r, Number(r.jcid ?? r.JCID));
    }
    return map;
  }

  // 南软经典分段编码（如 11-15 上午, 21-25 下午, 31-35 晚上）：按 jcid 升序映射。
  // 若行数超出作息上限且存在全空的 jcid===15（上午第5节占位行），剔除该占位行以免后续节次偏移。
  let active = validRows.slice();
  if (active.length > maxSlots) {
    active = active.filter(r => !(Number(r.jcid ?? r.JCID) === 15 && !rowHasCourse(r)));
  }
  active.sort((a, b) => {
    const ai = Number(a.jcid ?? a.JCID);
    const bi = Number(b.jcid ?? b.JCID);
    if (Number.isFinite(ai) && Number.isFinite(bi)) return ai - bi;
    return 0;
  });
  const map = new Map();
  active.forEach((r, index) => map.set(r, index + 1));
  return map;
}

function parseCellPart(part) {
  const cleaned = text(decodeHtml(part.replace(/<[^>]+>/g, '')));
  if (!cleaned) return null;

  // 优先匹配含周次特征的中括号片段：课程名[连续周 1-12周]教师[地点]
  const withWeekBracket = cleaned.match(/^(.*?)\[([^\]]*?(?:\d+\s*(?:[-~～至到—–]\s*\d+)?\s*周|(?:连续|单|双)周)[^\]]*)\]\s*([^\[]*?)(?:\[([^\]]*)\])?\s*$/);
  if (withWeekBracket) {
    return {
      name: text(withWeekBracket[1]),
      weekRaw: text(withWeekBracket[2]),
      teacher: text(withWeekBracket[3]),
      position: text(withWeekBracket[4]),
    };
  }

  // 兜底匹配通用中括号格式：课程名[周次]教师[地点]
  const generic = cleaned.match(/^(.*?)\[([^\]]+)\]\s*([^\[]*?)(?:\[([^\]]*)\])?\s*$/);
  if (generic) {
    return {
      name: text(generic[1]),
      weekRaw: text(generic[2]),
      teacher: text(generic[3]),
      position: text(generic[4]),
    };
  }
  return { raw: cleaned };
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
    weeks: [...new Set(c.weeks)].sort((a, b) => a - b),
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

const termList = await requestJson('/default/bindterm', { method: 'GET' });
if (!Array.isArray(termList) || !termList.length) {
  throw Error('未能获取到沈理研究生学期列表，请重新登录后重试');
}

const terms = termList
  .map(item => ({
    code: String(item?.termcode ?? item?.TermCode ?? '').trim(),
    name: String(item?.termname ?? item?.TermName ?? '').trim(),
    selected: Boolean(item?.selected ?? item?.Selected),
  }))
  .filter(item => item.code);

if (!terms.length) throw Error('学期列表为空，请重新登录后重试');
const defaultIndex = Math.max(0, terms.findIndex(item => item.selected));
const selectedIndex = await choose(
  '导入哪个学期',
  terms.map(item => item.name || item.code),
  defaultIndex,
);
const chosenTerm = terms[selectedIndex];

window.shiguangBridge.showToast('正在读取沈理研究生课表…');
const payload = await requestJson('/student/pygl/py_kbcx_ew', {
  method: 'POST',
  headers: { 'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8' },
  body: new URLSearchParams({ kblx: 'xs', termcode: chosenTerm.code }),
});

const rows = Array.isArray(payload) ? payload : payload?.rows;
if (!Array.isArray(rows)) {
  throw Error('沈理研究生教务未返回课表列表，请确认登录后重试');
}

const slots = captureTools.presetTimeSlots;
const sectionMap = buildSectionMap(rows, slots.length);
const blocks = [];
const skipped = [];

for (const row of rows) {
  const section = sectionMap.get(row);
  if (!section) continue;
  for (let day = 1; day <= 7; day++) {
    const rawCell = row[`z${day}`] ?? row[`Z${day}`];
    if (!rawCell) continue;
    const parts = String(rawCell).split(/<br\s*\/?>|\r?\n/i);
    for (const part of parts) {
      const parsed = parseCellPart(part);
      if (!parsed) continue;
      if (parsed.raw) {
        skipped.push(`「${parsed.raw}」格式无法识别，未导入，可在课表里手动补上`);
        continue;
      }
      if (!parsed.name) {
        skipped.push(`星期${day}第${section}节缺少课程名，未导入，可在课表里手动补上`);
        continue;
      }
      if (section < 1 || section > slots.length) {
        skipped.push(`「${parsed.name}」节次第${section}节超出 ${slots.length} 节作息，未导入，可在课表里手动补上`);
        continue;
      }
      const weeks = parseWeeks(parsed.weekRaw);
      if (!weeks.length) {
        skipped.push(`「${parsed.name}」周次「${parsed.weekRaw || '空'}」无法识别，未导入，可在课表里手动补上`);
        continue;
      }
      blocks.push({
        name: parsed.name,
        teacher: parsed.teacher,
        position: parsed.position,
        day,
        startSection: section,
        endSection: section,
        weeks,
      });
    }
  }
}

const courses = mergeAndDistinctCourses(blocks);
const maxWeek = courses.reduce((max, c) => Math.max(max, ...c.weeks), 0);

await bridge.savePresetTimeSlots(JSON.stringify(slots));
await bridge.saveCourseConfig(JSON.stringify({
  sourceTerm: chosenTerm.name || chosenTerm.code,
  semesterTotalWeeks: maxWeek || 20,
  skippedRows: skipped.length,
  skippedCourses: skipped,
  semesterStartDate: null,
  confirmSemesterStart: true,
  firstDayOfWeek: 1,
}));
await bridge.saveImportedCourses(JSON.stringify(courses));
window.shiguangBridge.notifyTaskCompletion();
