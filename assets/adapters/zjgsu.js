// 浙江工商大学本科正方教务（jwglxt）。仅使用当前学校页面的本人会话。
const portal = 'https://jwxt.zjgsu.edu.cn';
const prefix = /^\/jwglxt(?:\/|$)/.test(location.pathname) ? '/jwglxt' : '/jwglxt';
const base = portal + prefix;
const loginPath = '/xtgl/login_slogin.html';
const bridge = window.shiguangBridgePromise;
const loginRequired = '请在浙江工商大学本科教务重新登录后再采集';
const text = value => typeof value === 'string' ? value.trim() : '';

// 浙江工商大学常规 12 节作息（教务节次接口不可用时的兜底）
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

function isLoginPage(doc, rawHtml, url) {
  if (url && (url.includes(loginPath) || /uia\.zjgsu\.edu\.cn\/cas\/login/i.test(url))) return true;
  if (doc?.querySelector?.('form input[type="password"]')) return true;
  if (rawHtml && /^\s*</.test(rawHtml) && /login_slogin|统一身份认证|用户登录|type=["']password/i.test(rawHtml)) {
    return true;
  }
  return false;
}

if (location.origin !== portal || isLoginPage(document, '', location.href)) {
  throw Error(loginRequired);
}

const yearValue = value => /^(?:20\d{2}|2100)$/.test(value);
const termLabels = { '3': '第一学期', '12': '第二学期', '16': '第三学期（短学期）' };
const termShortNames = { '3': '上学期', '12': '下学期', '16': '小学期' };

function formatTime(value) {
  const match = text(value).match(/^(\d{1,2}):(\d{2})(?::\d{2})?$/);
  if (!match) return null;
  const hour = Number(match[1]);
  const minute = Number(match[2]);
  if (hour > 23 || minute > 59) return null;
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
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

function parseSelectOptions(selectEl) {
  if (!selectEl) return { options: [], selectedIndex: 0 };
  const options = [];
  let selectedIndex = 0;
  for (const opt of selectEl.querySelectorAll('option')) {
    const value = text(opt.value);
    if (!value) continue;
    const label = text(opt.textContent) || value;
    if (opt.selected || opt.hasAttribute?.('selected')) selectedIndex = options.length;
    options.push({ value, label });
  }
  return { options, selectedIndex };
}

async function fetchIndexOptions() {
  const pageYearEl = document.querySelector('#xnm, select[name="xnm"]');
  const pageTermEl = document.querySelector('#xqm, select[name="xqm"]');
  if (pageYearEl && pageTermEl) {
    const years = parseSelectOptions(pageYearEl);
    const terms = parseSelectOptions(pageTermEl);
    if (years.options.length && terms.options.length) return { years, terms };
  }
  try {
    const response = await fetch(`${base}/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default`, {
      method: 'GET',
      mode: 'same-origin',
      credentials: 'same-origin',
    });
    const html = await response.text();
    if (response.status === 401 || response.status === 403 || isLoginPage(null, html, response.url)) {
      throw Error(loginRequired);
    }
    if (!response.ok) return null;
    const doc = new DOMParser().parseFromString(html, 'text/html');
    if (isLoginPage(doc, html, response.url)) throw Error(loginRequired);
    const years = parseSelectOptions(doc.querySelector('#xnm, select[name="xnm"]'));
    const terms = parseSelectOptions(doc.querySelector('#xqm, select[name="xqm"]'));
    if (years.options.length && terms.options.length) return { years, terms };
  } catch (error) {
    if (error && error.message === loginRequired) throw error;
  }
  return null;
}

async function choose(title, items, selected) {
  const index = await bridge.showSingleSelection(title, JSON.stringify(items), selected);
  if (index == null || !(index >= 0 && index < items.length)) throw Error('已取消采集');
  return index;
}

async function resolveTerm() {
  const fromIndex = await fetchIndexOptions();
  if (fromIndex) {
    const { years, terms } = fromIndex;
    const yearIdx = await choose('选择学年', years.options.map(item => item.label), years.selectedIndex);
    const termIdx = await choose('选择学期', terms.options.map(item => item.label), terms.selectedIndex);
    const year = years.options[yearIdx];
    const term = terms.options[termIdx];
    const termText = termLabels[term.value] || term.label;
    return {
      xnm: year.value,
      xqm: term.value,
      sourceTerm: `${year.label} ${termText}`,
    };
  }

  // 兜底：当索引页未返回下拉框时，按当前日期推算最近学期列表。
  const label = ([y, t]) => `${y}–${Number(y) + 1} ${termShortNames[t]}`;
  const order = ([y, t]) => Number(y) * 2 + (t === '3' ? 0 : 1);
  const now = new Date();
  let anchor = [
    String(now.getFullYear() - (now.getMonth() + 1 <= 7 ? 1 : 0)),
    now.getMonth() + 1 >= 2 && now.getMonth() + 1 <= 7 ? '12' : '3',
  ];
  const pageYear = document.querySelector('#xnm,[name=xnm]')?.value;
  const pageTerm = document.querySelector('#xqm,[name=xqm]')?.value;
  const pageChoice = yearValue(pageYear) && (pageTerm === '3' || pageTerm === '12') ? [pageYear, pageTerm] : null;
  if (pageChoice && order(pageChoice) > order(anchor)) anchor = pageChoice;

  const regular = [];
  for (let [y, t] = [Number(anchor[0]), anchor[1]]; regular.length < 13;) {
    regular.push([String(y), t]);
    if (t === '12') t = '3'; else { t = '12'; y--; }
  }
  const recent = regular.slice(0, 5);
  const earlier = [0, 1, 2].map(k => [String(Number(anchor[0]) - k), '16']).concat(regular.slice(5));
  const same = ([y, t]) => pageChoice && y === pageChoice[0] && t === pageChoice[1];
  const first = await choose(
    '导入哪个学期',
    [...recent.map((s, i) => label(s) + (i === 0 ? '（本学期）' : '')), '更早的学期 / 小学期…'],
    Math.max(0, recent.findIndex(same)),
  );
  const [xnm, xqm] = first < recent.length
    ? recent[first]
    : earlier[await choose('更早的学期', earlier.map(label), 0)];
  return {
    xnm,
    xqm,
    sourceTerm: `${xnm}-${Number(xnm) + 1} ${termLabels[xqm] || xqm}`,
  };
}

async function requestJson(path, fields, signal) {
  const response = await fetch(base + path, {
    method: 'POST',
    mode: 'same-origin',
    credentials: 'same-origin',
    headers: {
      'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
      'X-Requested-With': 'XMLHttpRequest',
    },
    body: new URLSearchParams(fields),
    signal,
  });
  const body = await response.text();
  if (response.status === 401 || response.status === 403 || isLoginPage(null, body, response.url)) {
    throw Error(loginRequired);
  }
  if (response.status === 404) return { notFound: true };
  if (!response.ok) throw Error(`浙商大教务请求失败（HTTP ${response.status}），请重试`);
  try {
    return { data: JSON.parse(body) };
  } catch (_) {
    throw Error('浙商大教务未返回可识别的课表数据');
  }
}

function weeksFor(expression) {
  const weeks = new Set();
  for (const raw of text(expression).split(/[,，、;；]/)) {
    let part = raw.trim();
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
    parity = parity ?? match[3];
    const start = Number(match[1]);
    const end = Number(match[2] ?? match[1]);
    if (start < 1 || end < start || end > 60) return [];
    for (let week = start; week <= end; week++) {
      if ((parity === '单' && week % 2 === 0) || (parity === '双' && week % 2 === 1)) continue;
      weeks.add(week);
    }
  }
  return [...weeks].sort((a, b) => a - b);
}

function dateOnly(value) {
  const match = text(value).match(/^(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})(?=$|[ T日/至])/);
  if (!match) return null;
  const iso = [match[1], match[2].padStart(2, '0'), match[3].padStart(2, '0')].join('-');
  const date = new Date(iso + 'T00:00:00Z');
  return Number.isFinite(date.valueOf()) && date.toISOString().slice(0, 10) === iso ? iso : null;
}

async function fetchTimetablePayload(xnm, xqm) {
  const primary = await requestJson('/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151', {
    xnm, xqm, kzlx: 'ck', xsdm: '', kclbdm: '', kclxdm: '',
  });
  if (!primary.notFound && Array.isArray(primary.data?.kbList)) return primary.data;

  const secondary = await requestJson('/kbcx/xskbcx_cxXsKb.html', { xnm, xqm, kblx: '1' });
  if (!secondary.notFound && Array.isArray(secondary.data?.kbList)) return secondary.data;

  throw Error('浙商大教务未返回课表列表，请确认登录后重试');
}

async function fetchTimeSlots(xnm, xqm) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 5000);
  try {
    const result = await requestJson('/kbcx/xskbcx_cxRjc.html?gnmkdm=N2151', { xnm, xqm }, controller.signal);
    if (result.notFound || !Array.isArray(result.data)) return null;
    const mapped = result.data
      .map(item => ({
        number: Number(item?.jcdm ?? item?.jcmc),
        startTime: formatTime(item?.qssj),
        endTime: formatTime(item?.jssj),
      }))
      .filter(item => Number.isInteger(item.number) && item.number > 0 && item.startTime && item.endTime)
      .sort((a, b) => a.number - b.number);
    return validSlots(mapped) ? mapped : null;
  } catch (_) {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function semesterStart(payload, xnm, xqm) {
  const reported = dateOnly(payload.xqksrq);
  if (reported) return reported;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 5000);
  try {
    const result = await requestJson('/kbcx/xskbcxZccx_cxZcByXnxq.html?gnmkdm=N2154', { xnm, xqm }, controller.signal);
    const calendar = result.data;
    const first = Array.isArray(calendar)
      ? calendar.find(week => /^(?:第)?1(?:周)?$/.test(String(week?.zs ?? week?.zsmc ?? '').trim()))
      : null;
    return dateOnly(first?.rq ?? first?.zcrq ?? first?.ksrq);
  } catch (_) {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

const term = await resolveTerm();
window.shiguangBridge.showToast('正在读取浙商大本科课表…');

const payload = await fetchTimetablePayload(term.xnm, term.xqm);
const fetchedSlots = await fetchTimeSlots(term.xnm, term.xqm);
const slots = fetchedSlots || fallbackSlots;

const courses = [];
const deduped = new Set();
const skipped = [];
const skip = (row, reason) => skipped.push(
  `「${text(row?.kcmc) || '未命名课程'}」${reason}，未导入，可在课表里手动补上`,
);

for (const row of payload.kbList) {
  const name = text(row?.kcmc);
  const day = Number(row?.xqj);
  const secRaw = String(row?.jcs ?? row?.jc ?? '').trim();
  const sections = secRaw.match(/^(\d+)\s*(?:[-~～至到—–]\s*(\d+))?\s*节?$/);
  if (!name) { skip(row, '缺少课程名'); continue; }
  if (!Number.isInteger(day) || day < 1 || day > 7) { skip(row, '没有上课星期'); continue; }
  if (!sections) { skip(row, `节次「${secRaw || '空'}」无法识别`); continue; }
  const startSection = Number(sections[1]);
  const endSection = Number(sections[2] ?? sections[1]);
  const weeks = weeksFor(row?.zcd);
  if (startSection < 1 || endSection < startSection || endSection > slots.length) {
    skip(row, `节次「${secRaw}」超出 ${slots.length} 节作息`); continue;
  }
  if (!weeks.length) { skip(row, `周次「${text(row?.zcd) || '空'}」无法识别`); continue; }

  const item = {
    name,
    day,
    startSection,
    endSection,
    weeks,
    teacher: text(row?.xm),
    position: text(row?.cdmc || row?.cdbh),
    courseCode: text(row?.kch_id ?? row?.kch),
    teachingClassId: text(row?.jxb_id ?? row?.jxbmc),
  };
  const key = JSON.stringify([item.name, item.day, item.startSection, item.endSection, item.weeks, item.teacher, item.position]);
  if (deduped.has(key)) continue;
  deduped.add(key);
  courses.push(item);
}

if (payload.kbList.length && !courses.length && !skipped.length) {
  throw Error('课表结构已变化，本次没有可用排课');
}

const start = await semesterStart(payload, term.xnm, term.xqm);
const maxWeek = courses.reduce((max, c) => Math.max(max, ...c.weeks), 0);

await bridge.savePresetTimeSlots(JSON.stringify(slots));
await bridge.saveCourseConfig(JSON.stringify({
  sourceTerm: term.sourceTerm,
  semesterTotalWeeks: maxWeek || 20,
  skippedRows: skipped.length,
  skippedCourses: skipped,
  semesterStartDate: start,
  confirmSemesterStart: start == null,
  firstDayOfWeek: 1,
}));
await bridge.saveImportedCourses(JSON.stringify(courses));
window.shiguangBridge.notifyTaskCompletion();
