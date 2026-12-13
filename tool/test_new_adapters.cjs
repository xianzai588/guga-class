// 浙商大本科、浙商大研究生、沈理研究生适配脚本回归测试：node --test tool/test_new_adapters.cjs
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const AsyncFunction = (async () => {}).constructor;
const loadAdapter = file => new AsyncFunction(
  'window', 'document', 'location', 'fetch', 'DOMParser', 'captureTools',
  fs.readFileSync(path.join(__dirname, '../assets/adapters', file), 'utf8'),
);

const zjgsuAdapter = loadAdapter('zjgsu.js');
const zjgsuYjsAdapter = loadAdapter('zjgsu_yjs.js');
const syluYjsAdapter = loadAdapter('sylu_yjs.js');

const defaultSlots = Array.from({ length: 12 }, (_, i) => ({
  number: i + 1,
  startTime: `${String(8 + i).padStart(2, '0')}:00`,
  endTime: `${String(8 + i).padStart(2, '0')}:45`,
}));

function makeBridge(answers = []) {
  const saved = { sheets: [], toasts: [], done: false };
  const bridge = {
    showSingleSelection: async (title, items, selected) => {
      saved.sheets.push({ title, items: JSON.parse(items), selected });
      return answers.length ? answers.shift() : selected;
    },
    savePresetTimeSlots: async value => { saved.slots = JSON.parse(value); },
    saveCourseConfig: async value => { saved.config = JSON.parse(value); },
    saveImportedCourses: async value => { saved.courses = JSON.parse(value); },
  };
  const window = {
    shiguangBridgePromise: bridge,
    shiguangBridge: {
      showToast: msg => saved.toasts.push(msg),
      notifyTaskCompletion: () => { saved.done = true; },
    },
  };
  return { window, saved };
}

// 极简 DOMParser，用于解析测试 HTML 中的 select / table / tr / td / th / a / strong
class MiniElement {
  constructor(tag, attrs = {}, innerHTML = '', text = '') {
    this.tagName = tag.toUpperCase();
    this._attrs = attrs;
    this.innerHTML = innerHTML;
    this.textContent = text || innerHTML.replace(/<[^>]+>/g, '');
    this.children = [];
    this.id = attrs.id || '';
    this.value = attrs.value ?? '';
    this.selected = Object.prototype.hasOwnProperty.call(attrs, 'selected');
  }
  getAttribute(name) { return this._attrs[name.toLowerCase()] ?? null; }
  hasAttribute(name) { return Object.prototype.hasOwnProperty.call(this._attrs, name.toLowerCase()); }
  querySelectorAll(selector) {
    const parts = selector.split(',').map(s => s.trim());
    const out = [];
    const walk = node => {
      for (const child of node.children) {
        if (parts.some(p => matchSimple(child, p))) out.push(child);
        walk(child);
      }
    };
    walk(this);
    return out;
  }
  querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
}

function matchSimple(el, sel) {
  if (sel.startsWith('#')) return el.id === sel.slice(1);
  const tagClass = sel.match(/^([a-z0-9]+)\.([a-z0-9_-]+)$/i);
  if (tagClass) {
    return el.tagName === tagClass[1].toUpperCase()
      && (el._attrs.class || '').split(/\s+/).includes(tagClass[2]);
  }
  const tagAttr = sel.match(/^([a-z0-9]+)\[name=["']?([^"'\]]+)["']?\]$/i);
  if (tagAttr) return el.tagName === tagAttr[1].toUpperCase() && el._attrs.name === tagAttr[2];
  return el.tagName === sel.toUpperCase();
}

function parseAttrs(raw) {
  const attrs = {};
  const re = /([a-zA-Z0-9_-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
  let m;
  while ((m = re.exec(raw)) !== null) {
    attrs[m[1].toLowerCase()] = m[2] ?? m[3] ?? m[4] ?? '';
  }
  return attrs;
}

class MiniDOMParser {
  parseFromString(html) {
    const root = new MiniElement('document', {}, html, '');
    const body = new MiniElement('body', {}, html, html.replace(/<[^>]+>/g, ' '));
    root.body = body;
    root.children.push(body);
    const stack = [body];
    const tokenRe = /<(\/?)([a-zA-Z0-9]+)([^>]*)>|([^<]+)/g;
    const voidTags = new Set(['br', 'hr', 'img', 'input', 'meta', 'link']);
    let m;
    while ((m = tokenRe.exec(html)) !== null) {
      if (m[4]) {
        const top = stack[stack.length - 1];
        top.textContent += m[4];
        top.innerHTML += m[4];
        continue;
      }
      const closing = Boolean(m[1]);
      const tag = m[2].toLowerCase();
      const attrRaw = m[3] || '';
      const selfClosing = /\/\s*$/.test(attrRaw) || voidTags.has(tag);
      if (closing) {
        for (let i = stack.length - 1; i >= 1; i--) {
          if (stack[i].tagName === tag.toUpperCase()) {
            const finished = stack.splice(i)[0];
            if (stack.length) {
              stack[stack.length - 1].innerHTML += `<${tag}>${finished.innerHTML}</${tag}>`;
              stack[stack.length - 1].textContent += finished.textContent;
            }
            break;
          }
        }
      } else {
        const el = new MiniElement(tag, parseAttrs(attrRaw), '', '');
        stack[stack.length - 1].children.push(el);
        if (selfClosing) {
          stack[stack.length - 1].innerHTML += `<${tag}/>`;
        } else {
          stack.push(el);
        }
      }
    }
    return root;
  }
}

/* ==================== 浙江工商大学本科教务 ==================== */

test('浙商大本科：从索引页读取学年学期、解析主接口课表与作息、去重并记录跳过项', async () => {
  const { window, saved } = makeBridge([0, 0]);
  const document = { querySelector: () => null };
  const location = { origin: 'https://jwxt.zjgsu.edu.cn', pathname: '/jwglxt/xtgl/index_initMenu.html', href: 'https://jwxt.zjgsu.edu.cn/jwglxt/xtgl/index_initMenu.html' };
  const fetch = async (url) => {
    if (url.includes('xskbcx_cxXskbcxIndex.html')) {
      const html = `
        <select id="xnm" name="xnm"><option value="2026" selected>2026-2027</option><option value="2025">2025-2026</option></select>
        <select id="xqm" name="xqm"><option value="3" selected>1</option><option value="12">2</option></select>
      `;
      return { status: 200, ok: true, url, text: async () => html };
    }
    if (url.includes('xskbcx_cxXsgrkb.html')) {
      const payload = {
        xqksrq: '2026-09-07',
        kbList: [
          { kcmc: '计量经济学', xqj: '2', jcs: '1-2', zcd: '1-16周', xm: '张教授', cdmc: 'B201', kch: 'EC101', jxb_id: 'J1' },
          { kcmc: '计量经济学', xqj: '2', jcs: '1-2', zcd: '1-16周', xm: '张教授', cdmc: 'B201', kch: 'EC101', jxb_id: 'J1' },
          { kcmc: '金融工程', xqj: '4', jc: '6-7节', zcd: '2-10(双)周,第15周', xm: '李老师', cdmc: 'C305' },
          { kcmc: '异常实验', xqj: '5', jc: '1-2', zcd: '未排定', xm: '王老师', cdmc: 'D101' },
        ],
      };
      return { status: 200, ok: true, url, text: async () => JSON.stringify(payload) };
    }
    if (url.includes('xskbcx_cxRjc.html')) {
      return { status: 404, ok: false, url, text: async () => 'Not Found' };
    }
    return { status: 200, ok: true, url, text: async () => '[]' };
  };

  await zjgsuAdapter(window, document, location, fetch, MiniDOMParser, { presetTimeSlots: defaultSlots });
  assert.equal(saved.done, true);
  assert.equal(saved.courses.length, 2);
  assert.deepEqual(saved.courses[0].weeks, [...Array(16)].map((_, i) => i + 1));
  assert.deepEqual(saved.courses[1].weeks, [2, 4, 6, 8, 10, 15]);
  assert.equal(saved.slots.length, 12);
  assert.equal(saved.slots[0].startTime, '08:05');
  assert.equal(saved.config.semesterStartDate, '2026-09-07');
  assert.equal(saved.config.confirmSemesterStart, false);
  assert.equal(saved.config.skippedRows, 1);
  assert.match(saved.config.skippedCourses[0], /异常实验.*周次/);
});

test('浙商大本科：主课表接口 404 时自动回退到 xskbcx_cxXsKb.html', async () => {
  const { window, saved } = makeBridge([0]);
  const document = { querySelector: () => null };
  const location = { origin: 'https://jwxt.zjgsu.edu.cn', pathname: '/jwglxt/index.html', href: 'https://jwxt.zjgsu.edu.cn/jwglxt/index.html' };
  const fetch = async (url) => {
    if (url.includes('xskbcx_cxXskbcxIndex.html')) return { status: 404, ok: false, url, text: async () => '' };
    if (url.includes('xskbcx_cxXsgrkb.html')) return { status: 404, ok: false, url, text: async () => '' };
    if (url.includes('xskbcx_cxXsKb.html')) {
      return {
        status: 200, ok: true, url,
        text: async () => JSON.stringify({ kbList: [{ kcmc: '管理学', xqj: '1', jc: '3-4节', zcd: '1-8周', xm: '赵老师', cdmc: 'A101' }] }),
      };
    }
    return { status: 404, ok: false, url, text: async () => '' };
  };

  await zjgsuAdapter(window, document, location, fetch, MiniDOMParser, { presetTimeSlots: defaultSlots });
  assert.equal(saved.done, true);
  assert.equal(saved.courses.length, 1);
  assert.equal(saved.courses[0].name, '管理学');
  assert.equal(saved.config.confirmSemesterStart, true);
});

test('浙商大本科：未登录页直接拦截', async () => {
  const { window } = makeBridge();
  const document = { querySelector: () => ({}) };
  const location = { origin: 'https://jwxt.zjgsu.edu.cn', pathname: '/jwglxt/xtgl/login_slogin.html', href: 'https://jwxt.zjgsu.edu.cn/jwglxt/xtgl/login_slogin.html' };
  await assert.rejects(
    zjgsuAdapter(window, document, location, async () => {}, MiniDOMParser, { presetTimeSlots: defaultSlots }),
    /重新登录/,
  );
});

/* ==================== 浙江工商大学研究生教务 ==================== */

test('浙商大研究生：逐周抓取 Allogene 课表并自动合并周次与作息', async () => {
  const { window, saved } = makeBridge([0, 0]);
  const document = { querySelector: () => null };
  const location = { origin: 'https://yjszhgl.zjgsu.edu.cn', pathname: '/allogene/page/home.htm', href: 'https://yjszhgl.zjgsu.edu.cn/allogene/page/home.htm' };

  const makeWeekHtml = week => `
    <form id="kcbForm">
      <select id="xn" name="xn"><option value="2026" selected>2026-2027</option><option value="2025">2025-2026</option></select>
      <select id="xj" name="xj"><option value="11" selected>第一学期</option><option value="12">第二学期</option></select>
      <select id="zc" name="zc"><option value="1">1</option><option value="2">2</option><option value="3">3</option></select>
    </form>
    <table class="table-course">
      <tr><th colspan="2">时间</th><th>星期一</th><th>星期二</th></tr>
      <tr>
        <td>上午</td><td>第1节</td>
        <td rowspan="2">${week <= 2 ? '<a><strong>高级微观经济学</strong><br/>1-2周<br/>第1节 -- 第2节<br/>陈教授<br/>综合楼402</a>' : ''}</td>
        <td>${week === 1 || week === 3 ? '<a><strong>学术写作</strong><br/>单周<br/>第1节 -- 第1节<br/>教工路108室</a>' : ''}</td>
      </tr>
      <tr><td>上午</td><td>第2节</td><td></td></tr>
    </table>
    <p>上午：第一节 8:05-8:50 第二节 8:55-9:40 第三节 9:50-10:35</p>
  `;

  const fetch = async url => {
    const m = url.match(/[?&]zc=(\d+)/);
    const week = m ? Number(m[1]) : 1;
    return { status: 200, ok: true, url, text: async () => makeWeekHtml(week) };
  };

  await zjgsuYjsAdapter(window, document, location, fetch, MiniDOMParser, { presetTimeSlots: defaultSlots });
  assert.equal(saved.done, true);
  assert.equal(saved.courses.length, 2);
  const econ = saved.courses.find(c => c.name === '高级微观经济学');
  assert.deepEqual(econ.weeks, [1, 2]);
  assert.equal(econ.startSection, 1);
  assert.equal(econ.endSection, 2);
  assert.equal(econ.teacher, '陈教授');
  assert.equal(econ.position, '综合楼402');

  const writing = saved.courses.find(c => c.name === '学术写作');
  assert.deepEqual(writing.weeks, [1, 3]);
  assert.equal(writing.teacher, '');
  assert.equal(writing.position, '教工路108室');

  assert.equal(saved.slots.length, 3);
  assert.equal(saved.slots[0].startTime, '08:05');
  assert.equal(saved.config.sourceTerm, '2026-2027 第一学期');
  assert.equal(saved.config.confirmSemesterStart, true);
});

/* ==================== 沈阳理工大学研究生教务 ==================== */

test('沈理研究生：解析南京南软 GMIS 5.0 学期、分段 jcid（含空 jcid=15 占位行）、多课同格与连堂合并', async () => {
  const { window, saved } = makeBridge([1]);
  const document = { querySelector: () => null };
  const location = { origin: 'https://yjsgl.sylu.edu.cn', pathname: '/student/default/index', href: 'https://yjsgl.sylu.edu.cn/student/default/index' };

  const fetch = async (url, opts) => {
    if (url.includes('/default/bindterm')) {
      return {
        status: 200, ok: true, url,
        text: async () => JSON.stringify([
          { termcode: '20252', termname: '2025-2026学年第二学期', selected: false },
          { termcode: '20261', termname: '2026-2027学年第一学期', selected: true },
        ]),
      };
    }
    if (url.includes('/student/pygl/py_kbcx_ew')) {
      assert.equal(opts.body.get('termcode'), '20261');
      // 13 行：上午 11-15（其中 15 全空）、下午 21-24、晚上 31-34 -> 剔除空 15 后精确对齐 12 节
      const rows = [
        { jcid: 11, z1: '矩阵分析[连续周 1-12周]王教授[综合楼201]<br/>学术规范[单周 1-5周]刘老师[教A102]', z3: '损坏文本无中括号' },
        { jcid: 12, z1: '矩阵分析[连续周 1-12周]王教授[综合楼201]' },
        { jcid: 13 },
        { jcid: 14 },
        { jcid: 15 }, // 空占位行
        { jcid: 21, z2: '自然辩证法概论(A)[双周 2-10周]孙老师[主楼305]' },
        { jcid: 22, z2: '自然辩证法概论(A)[双周 2-10周]孙老师[主楼305]' },
        { jcid: 23 },
        { jcid: 24 },
        { jcid: 31 },
        { jcid: 32 },
        { jcid: 33 },
        { jcid: 34, z5: '专题研讨[第16周]周教授[实验楼501]' },
      ];
      return { status: 200, ok: true, url, text: async () => JSON.stringify({ rows }) };
    }
    throw Error('unexpected url ' + url);
  };

  await syluYjsAdapter(window, document, location, fetch, MiniDOMParser, { presetTimeSlots: defaultSlots });
  assert.equal(saved.done, true);
  assert.equal(saved.config.sourceTerm, '2026-2027学年第一学期');
  assert.equal(saved.config.skippedRows, 1);
  assert.match(saved.config.skippedCourses[0], /损坏文本无中括号/);

  const matrix = saved.courses.find(c => c.name === '矩阵分析');
  assert.equal(matrix.day, 1);
  assert.equal(matrix.startSection, 1);
  assert.equal(matrix.endSection, 2);
  assert.deepEqual(matrix.weeks, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
  assert.equal(matrix.teacher, '王教授');
  assert.equal(matrix.position, '综合楼201');

  const ethics = saved.courses.find(c => c.name === '学术规范');
  assert.deepEqual(ethics.weeks, [1, 3, 5]);
  assert.equal(ethics.startSection, 1);
  assert.equal(ethics.endSection, 1);

  const dialectics = saved.courses.find(c => c.name === '自然辩证法概论(A)');
  assert.equal(dialectics.day, 2);
  assert.equal(dialectics.startSection, 5);
  assert.equal(dialectics.endSection, 6);
  assert.deepEqual(dialectics.weeks, [2, 4, 6, 8, 10]);

  const seminar = saved.courses.find(c => c.name === '专题研讨');
  assert.equal(seminar.day, 5);
  assert.equal(seminar.startSection, 12);
  assert.equal(seminar.endSection, 12);
  assert.deepEqual(seminar.weeks, [16]);
});

test('沈理研究生：重定向到 /home/stulogin 时提示重新登录', async () => {
  const { window } = makeBridge();
  const document = { querySelector: () => null };
  const location = { origin: 'https://yjsgl.sylu.edu.cn', pathname: '/student/default/index', href: 'https://yjsgl.sylu.edu.cn/student/default/index' };
  const fetch = async () => ({
    status: 200,
    ok: true,
    url: 'https://yjsgl.sylu.edu.cn/home/stulogin',
    text: async () => '<html><title>研究生教育教学管理系统登录</title></html>',
  });
  await assert.rejects(
    syluYjsAdapter(window, document, location, fetch, MiniDOMParser, { presetTimeSlots: defaultSlots }),
    /重新登录/,
  );
});
