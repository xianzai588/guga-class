(() => {
  'use strict';

  const CONFIG = {
    githubRepo: 'zhouwu97/guga-class',
    giteeRepo: 'chunhezi/guga-class',
    fallbackVersion: '1.0.0',
    timeoutMs: 10000,
    appTagPattern: /^[vV]?\d+\.\d+\.\d+$/,
  };

  const REDUCED_MOTION = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* --------------------------------------------------------------------------
   * 0. Toast Notification Helper
   * -------------------------------------------------------------------------- */
  let toastTimer = null;
  function showToast(message) {
    const el = document.getElementById('site-toast');
    if (!el) return;
    el.textContent = message;
    el.classList.add('is-shown');
    window.clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => {
      el.classList.remove('is-shown');
    }, 2200);
  }

  /* --------------------------------------------------------------------------
   * 1. Authentic Liquid Glass Jelly Spring Physics (Ported from lib/glass/dynamics.dart)
   * -------------------------------------------------------------------------- */
  class Spring {
    constructor(initial = 0) {
      this.value = initial;
      this.velocity = 0;
      this.target = initial;
    }

    get moving() {
      return Math.abs(this.velocity) > 0.025 || Math.abs(this.target - this.value) > 0.005;
    }

    step(dt, stiffness, damping) {
      this.velocity += ((this.target - this.value) * stiffness - this.velocity * damping) * dt;
      this.value += this.velocity * dt;
      if (!this.moving) this.snap(this.target);
    }

    snap(to) {
      this.value = to;
      this.target = to;
      this.velocity = 0;
    }
  }

  class LiquidGlassDynamics {
    constructor({ maxIndex = 3, index = 0, shapeElasticity = 1.35, onUpdate }) {
      this.maxIndex = maxIndex;
      this.shapeElasticity = shapeElasticity;
      this.onUpdate = onUpdate;
      this.itemWidth = 76;
      this.x = new Spring(index * this.itemWidth);
      this.y = new Spring(0);
      this.press = new Spring(0);
      this.stretch = new Spring(0);
      this.bendX = new Spring(0);
      this.held = false;
      this.tapActive = false;
      this.tapPosition = false;
      this.heldSeconds = 0;
      this.tapSeconds = 0;
      this.tapLift = 0;
      this.tapFrom = 0;
      this.tapTo = 0;
      this.rafId = null;
      this.lastTime = null;
    }

    get isMoving() {
      return (
        this.tapActive ||
        this.x.moving ||
        this.y.moving ||
        this.press.moving ||
        this.stretch.moving ||
        this.bendX.moving
      );
    }

    get speed() {
      return Math.hypot(this.x.velocity, this.y.velocity);
    }

    configure(itemWidth) {
      if (!itemWidth || Math.abs(this.itemWidth - itemWidth) < 0.25) return;
      const ratio = itemWidth / this.itemWidth;
      this.x.value *= ratio;
      this.x.target *= ratio;
      this.x.velocity *= ratio;
      this.tapFrom *= ratio;
      this.tapTo *= ratio;
      this.itemWidth = itemWidth;
      this.emit();
    }

    grab(pressure = 1) {
      this.heldSeconds = 0;
      this.held = true;
      this.tapActive = false;
      this.tapPosition = false;
      this.x.target = this.x.value;
      this.press.target = pressure;
      this.wake();
    }

    dragTo(index, pullY = 0, pressure = 1.05) {
      this.tapActive = false;
      this.tapPosition = false;
      this.held = true;
      const clamped = Math.max(0, Math.min(this.maxIndex, index));
      this.x.target = clamped * this.itemWidth;
      this.y.target = Math.max(-7, Math.min(7, pullY));
      this.press.target = pressure;
      this.wake();
    }

    releaseTo(index) {
      this.tapActive = false;
      this.tapPosition = false;
      this.held = false;
      const clamped = Math.max(0, Math.min(this.maxIndex, index));
      this.x.target = clamped * this.itemWidth;
      this.y.target = 0;
      this.press.target = 0;
      this.wake();
    }

    tapTo(index) {
      const clamped = Math.max(0, Math.min(this.maxIndex, index));
      if (REDUCED_MOTION) {
        this.snapTo(clamped);
        return;
      }
      this.held = false;
      this.tapFrom = this.x.value;
      this.tapTo = clamped * this.itemWidth;
      this.tapSeconds = 0;
      this.tapLift = 0.04;
      this.tapActive = true;
      this.tapPosition = true;
      this.x.target = this.tapFrom;
      this.y.target = 0;
      this.press.target = 1;
      this.wake();
    }

    snapTo(index) {
      this.tapActive = false;
      this.tapPosition = false;
      this.held = false;
      this.x.snap(index * this.itemWidth);
      this.y.snap(0);
      this.press.snap(0);
      this.stretch.snap(0);
      this.bendX.snap(0);
      this.stop();
      this.emit();
    }

    wake() {
      if (REDUCED_MOTION) {
        this.snapTo(this.x.target / this.itemWidth);
        return;
      }
      if (this.rafId == null) {
        this.lastTime = null;
        this.rafId = window.requestAnimationFrame((ts) => this.tick(ts));
      }
    }

    stop() {
      if (this.rafId != null) {
        window.cancelAnimationFrame(this.rafId);
        this.rafId = null;
      }
      this.lastTime = null;
    }

    tick(ts) {
      const dt = this.lastTime == null ? 1 / 60 : Math.min(0.08, (ts - this.lastTime) / 1000);
      this.lastTime = ts;
      this.advance(dt);
      this.emit();
      if (this.isMoving) {
        this.rafId = window.requestAnimationFrame((next) => this.tick(next));
      } else {
        this.rafId = null;
        this.lastTime = null;
      }
    }

    advance(dt) {
      let remaining = dt;
      while (remaining > 1e-6) {
        const realStep = Math.min(remaining, 1 / 180);
        const h = realStep * (this.tapPosition ? 1.15 : 1);
        if (this.held) this.heldSeconds += realStep;

        if (this.tapActive) {
          this.tapSeconds += h;
          const t = Math.max(0, Math.min(1, (this.tapSeconds - this.tapLift) / 0.26));
          this.x.target = this.tapFrom + (this.tapTo - this.tapFrom) * t * t * (3 - 2 * t);
          if (t === 1 && Math.abs(this.tapTo - this.x.value) < 0.6 && Math.abs(this.x.velocity) < 14) {
            this.tapActive = false;
            if (!this.held) this.press.target = 0;
          }
        }

        const damping = this.held ? 22 : 16.5;
        this.x.step(h, this.tapPosition ? 620 : 270, this.tapPosition ? 46 : damping);
        this.y.step(h, 260, damping);
        this.press.step(h, 310, this.tapPosition && !this.tapActive ? 22 : 17);

        const s = this.shapeElasticity;
        this.stretch.target = Math.min(this.speed / 1900, 0.28) * s;
        this.stretch.step(h, this.tapPosition ? 290 : 220 / s, this.tapPosition ? 22 : 14 / s);

        const rawBend = Math.max(-12, Math.min(12, (this.x.target - this.x.value) * 0.14)) * s;
        this.bendX.target = rawBend;
        this.bendX.step(h, this.tapPosition ? 290 : 190 / s, this.tapPosition ? 22 : 13.5 / s);

        remaining -= realStep;
      }
    }

    emit() {
      if (!this.onUpdate) return;
      const pressure = REDUCED_MOTION ? 0 : Math.max(0, Math.min(1.16, this.press.value));
      const stretch = REDUCED_MOTION ? 0 : Math.max(-0.2, Math.min(0.36, this.stretch.value));
      const bendX = REDUCED_MOTION ? 0 : this.bendX.value;
      this.onUpdate({
        x: this.x.value,
        y: REDUCED_MOTION ? 0 : this.y.value,
        pressure,
        stretch,
        bendX,
      });
    }
  }

  /* --------------------------------------------------------------------------
   * 2. Vertical Scroll Choreography (60fps rAF Scroll-Linked Motion)
   * -------------------------------------------------------------------------- */
  function initScrollChoreography() {
    const progressEl = document.getElementById('scroll-progress');
    const heroSection = document.querySelector('.hero');
    const heroTop = document.querySelector('.hero-top');
    const heroLeft = document.querySelector('.phone-card--left');
    const heroCenter = document.querySelector('.phone-card--center');
    const heroRight = document.querySelector('.phone-card--right');
    const theaterSection = document.getElementById('theater');
    const theaterCol = document.getElementById('theater-device-col');
    const theaterPanel = document.getElementById('theater-panel');
    const bentoLeft = document.querySelector('.bento-grid > .bento-card');
    const bentoRight = document.querySelector('.bento-stack');
    const downloadHub = document.querySelector('.download-hub');

    // Also attach progressive one-shot reveals for smaller elements
    const revealTargets = Array.from(document.querySelectorAll('[data-reveal]'));
    if (revealTargets.length && !REDUCED_MOTION && 'IntersectionObserver' in window) {
      document.documentElement.classList.add('js-ready');
      const observer = new IntersectionObserver(
        (entries) => {
          entries.forEach((entry) => {
            if (entry.isIntersecting) {
              entry.target.classList.add('is-visible');
              observer.unobserve(entry.target);
            }
          });
        },
        { rootMargin: '0px 0px -48px 0px', threshold: 0.05 }
      );
      revealTargets.forEach((el) => observer.observe(el));
    }

    if (REDUCED_MOTION) return;

    let ticking = false;
    const clamp01 = (v) => Math.max(0, Math.min(1, v));

    function updateOnScroll() {
      ticking = false;
      const vh = window.innerHeight || 800;
      const scrollY = window.scrollY || 0;
      const maxScroll = Math.max(1, document.documentElement.scrollHeight - vh);
      const docProgress = clamp01(scrollY / maxScroll);

      if (progressEl) {
        progressEl.style.transform = `scaleX(${docProgress.toFixed(4)})`;
      }

      const isDesktop = window.innerWidth > 900;

      // 1) Hero exit depth & 3-phone vertical spread
      if (heroSection && isDesktop) {
        const rect = heroSection.getBoundingClientRect();
        const p = clamp01(-rect.top / Math.max(360, rect.height * 0.72));
        if (heroTop) {
          heroTop.style.transform = `translate3d(0, ${(p * -34).toFixed(1)}px, 0) scale(${(1 - p * 0.06).toFixed(4)})`;
          heroTop.style.opacity = String((1 - p * 0.72).toFixed(3));
        }
        if (heroCenter && !heroFanHovered) {
          heroCenter.style.transform = `translate3d(0, ${(p * -28).toFixed(1)}px, 0)`;
        }
        if (heroLeft && !heroFanHovered) {
          heroLeft.style.transform = `translate3d(${(-p * 20).toFixed(1)}px, ${(p * 18).toFixed(1)}px, 0)`;
        }
        if (heroRight && !heroFanHovered) {
          heroRight.style.transform = `translate3d(${(p * 20).toFixed(1)}px, ${(p * 18).toFixed(1)}px, 0)`;
        }
      }

      // 2) Obsidian Theater scroll-in 3D perspective rise
      if (theaterSection && isDesktop) {
        const rect = theaterSection.getBoundingClientRect();
        const enter = clamp01((vh - rect.top) / (vh * 0.85));
        const inv = 1 - enter;
        if (theaterCol) {
          theaterCol.style.transform = `perspective(1200px) translate3d(0, ${(inv * 56).toFixed(1)}px, 0) rotateX(${(inv * 9).toFixed(2)}deg) scale(${(0.92 + enter * 0.08).toFixed(4)})`;
        }
        if (theaterPanel) {
          theaterPanel.style.transform = `translate3d(0, ${(inv * 38).toFixed(1)}px, 0)`;
        }
      }

      // 3) Bento differential depth parallax
      if (bentoLeft && bentoRight && isDesktop) {
        const rect = bentoLeft.getBoundingClientRect();
        const centerOffset = (rect.top + rect.height * 0.5 - vh * 0.5) / vh;
        const clamped = Math.max(-1, Math.min(1, centerOffset));
        bentoLeft.style.transform = `translate3d(0, ${(clamped * 14).toFixed(1)}px, 0)`;
        bentoRight.style.transform = `translate3d(0, ${(clamped * -16).toFixed(1)}px, 0)`;
      }

      // 4) Download Hub gentle settle-in
      if (downloadHub && isDesktop) {
        const rect = downloadHub.getBoundingClientRect();
        const enter = clamp01((vh - rect.top) / (vh * 0.65));
        const inv = 1 - enter;
        downloadHub.style.transform = `translate3d(0, ${(inv * 28).toFixed(1)}px, 0) scale(${(0.97 + enter * 0.03).toFixed(4)})`;
      }
    }

    function requestTick() {
      if (!ticking) {
        ticking = true;
        window.requestAnimationFrame(updateOnScroll);
      }
    }

    window.addEventListener('scroll', requestTick, { passive: true });
    window.addEventListener('resize', requestTick, { passive: true });
    updateOnScroll();
  }

  let heroFanHovered = false;

  function initPointerEffects() {
    if (REDUCED_MOTION) return;

    const icon = document.getElementById('hero-app-icon');
    if (icon) {
      icon.addEventListener('pointermove', (e) => {
        const rect = icon.getBoundingClientRect();
        const x = (e.clientX - rect.left) / rect.width - 0.5;
        const y = (e.clientY - rect.top) / rect.height - 0.5;
        icon.style.transform = `perspective(520px) rotateX(${(-y * 14).toFixed(2)}deg) rotateY(${(x * 14).toFixed(2)}deg) scale(1.04)`;
      });
      icon.addEventListener('pointerleave', () => {
        icon.style.transform = '';
      });
    }

    const headerPill = document.querySelector('.header-pill');
    if (headerPill) {
      headerPill.addEventListener('pointermove', (e) => {
        const rect = headerPill.getBoundingClientRect();
        headerPill.style.setProperty('--gx', `${(e.clientX - rect.left).toFixed(1)}px`);
        headerPill.style.setProperty('--gy', `${(e.clientY - rect.top).toFixed(1)}px`);
      });
    }

    const heroFan = document.getElementById('hero-fan');
    if (heroFan) {
      const left = heroFan.querySelector('.phone-card--left');
      const center = heroFan.querySelector('.phone-card--center');
      const right = heroFan.querySelector('.phone-card--right');
      heroFan.addEventListener('pointerenter', () => {
        heroFanHovered = true;
      });
      heroFan.addEventListener('pointermove', (e) => {
        const rect = heroFan.getBoundingClientRect();
        const x = (e.clientX - rect.left) / rect.width - 0.5;
        const y = (e.clientY - rect.top) / rect.height - 0.5;
        if (center) center.style.transform = `translate3d(${(x * 10).toFixed(1)}px, ${(y * 6).toFixed(1)}px, 0)`;
        if (left) left.style.transform = `translate3d(${(-x * 7).toFixed(1)}px, ${(y * 4).toFixed(1)}px, 0)`;
        if (right) right.style.transform = `translate3d(${(-x * 7).toFixed(1)}px, ${(y * 4).toFixed(1)}px, 0)`;
      });
      heroFan.addEventListener('pointerleave', () => {
        heroFanHovered = false;
        [left, center, right].forEach((el) => {
          if (el) el.style.transform = '';
        });
      });
    }

    const theaterPhone = document.getElementById('theater-phone');
    if (theaterPhone) {
      theaterPhone.addEventListener('pointermove', (e) => {
        if (e.target.closest('.inphone-dock') || e.target.closest('.phone-settings-view')) {
          theaterPhone.style.transform = '';
          return;
        }
        const rect = theaterPhone.getBoundingClientRect();
        const x = (e.clientX - rect.left) / rect.width - 0.5;
        const y = (e.clientY - rect.top) / rect.height - 0.5;
        theaterPhone.style.transform = `perspective(900px) rotateX(${(-y * 5).toFixed(2)}deg) rotateY(${(x * 6).toFixed(2)}deg)`;
        theaterPhone.style.setProperty('--px', `${((x + 0.5) * 100).toFixed(1)}%`);
        theaterPhone.style.setProperty('--py', `${((y + 0.5) * 100).toFixed(1)}%`);
      });
      theaterPhone.addEventListener('pointerleave', () => {
        theaterPhone.style.transform = '';
      });
    }

    document.querySelectorAll('.bento-card').forEach((card) => {
      card.addEventListener('pointermove', (e) => {
        const rect = card.getBoundingClientRect();
        card.style.setProperty('--mx', `${(e.clientX - rect.left).toFixed(1)}px`);
        card.style.setProperty('--my', `${(e.clientY - rect.top).toFixed(1)}px`);
      });
    });
  }

  /* --------------------------------------------------------------------------
   * 3. Interactive In-Phone Liquid Glass Dock & In-Phone Settings Screen
   * -------------------------------------------------------------------------- */
  const DOCK_SCREENS = ['today', 'week', 'import', 'settings'];

  const STORY_DATA = {
    today: {
      lightImg: './assets/screenshots/today.png',
      darkImg: './assets/screenshots/today-dark.png',
      alt: '咕嘎课程表今天视图预览',
      heading: '打开先看今天，不用翻整张大表',
      summary: '主卡直接显示正在上的课和剩余时间，课上完后自动转为当日小结；时间轴在当前时刻画红线，并标出半小时以上的空档。',
      points: [
        ['本周日期条', '一眼看清每天有几节课，左右滑动可跨周末与跨学期浏览。'],
        ['液态玻璃底栏', '按住手机里的底栏胶囊左右拖动，体验与 App 同源的果冻弹簧拉扯与回弹。'],
        ['深浅外观随手切', '切到底栏「设置」页拨动深色开关，再切回「今天」即可看到实机深色效果。'],
      ],
    },
    week: {
      lightImg: './assets/screenshots/week.png',
      darkImg: './assets/screenshots/week-dark.png',
      alt: '咕嘎课程表周课表视图预览',
      heading: '整周排课清晰排布，调课不改原值',
      summary: '点顶部星期栏就能跳到当天，右上角随时切换不同学期课表；停课、调课、换教室均独立记成调整，刷新教务也能保留。',
      points: [
        ['非破坏性调课', '支持按全部周次、当周或指定周次修改教师与教室，随时恢复教务原值。'],
        ['分季作息方案', '支持基础作息与按日期自动生效的夏季、冬季作息，增删节次自动同步。'],
        ['防误删保护', '左滑删除课表提供 5 秒撤销，删除的课程在回收列表里随时找回。'],
      ],
    },
    import: {
      lightImg: './assets/screenshots/import.png',
      darkImg: './assets/screenshots/import.png',
      alt: '咕嘎课程表学校导入界面',
      heading: '333 个高校教务入口，先预览再写入',
      summary: '内置正方、强智、青果、乘方、树维、URP 等常见教务适配；不在列表里的学校填教务登录网址同样可用。',
      points: [
        ['系统安全登录', '在系统 WebView 中完成教务认证，密码和 Cookie 由系统托管，应用不接触密码。'],
        ['多格式文件兼容', '支持完整备份、JSON、WakeUp 模板 CSV、HTML 表格与 ICS 日历。'],
        ['核对后再落盘', '所有导入都会先展示课程、作息与开学周次预览，确认无误再保存。'],
      ],
    },
    settings: {
      lightImg: null,
      darkImg: null,
      alt: '咕嘎课程表设置与外观偏好',
      heading: '在设置页里随手切深浅色，所有偏好只存本机',
      summary: '直接在左侧手机的「设置」界面里拨动「深色模式」液态玻璃开关，再点击底栏「今天」或「课表」即可实时对比实机浅色与深色画面。',
      points: [
        ['实时深浅切换', '支持跟随系统或手动切换浅色白瓷与 OLED 深色模式，底栏玻璃质感同步适配。'],
        ['外观高度自定义', '可自定义课表背景图、壁纸取色、遮罩模糊，以及课程块颜色、透明度和字号。'],
        ['零账号纯本机', '全部课表和偏好只保存在本机私有快照中，无账号、不上传任何数据。'],
      ],
    },
    detail: {
      lightImg: './assets/screenshots/course-detail.png',
      darkImg: './assets/screenshots/course-detail.png',
      alt: '咕嘎课程表课程详情与调课调整界面',
      heading: '临时调课或换教室，两步就能记好',
      summary: '点击任意课程弹出详情卡片，直接修改单周或指定周次的教室与老师，也可停课或临时补课，不影响教务原始排课。',
      points: [
        ['精准按周调整', '单周换教室或补课不影响其余周次排课，一目了然。'],
        ['随时还原原值', '教务调整有变时，一键即可把单门课恢复为教务原始排课。'],
        ['识图辅助调课', '完整版可直接把教务调课通知截图交给自定义接口识别并应用。'],
      ],
    },
    preview: {
      lightImg: './assets/screenshots/import-preview.png',
      darkImg: './assets/screenshots/import-preview.png',
      alt: '咕嘎课程表导入预览核对界面',
      heading: '导入预览：先核对课程、作息与开学日期',
      summary: '无论是教务直连、文件导入还是截图识图，写入前都会完整列出识别结果与开学第一周核对项，避免覆盖错课表。',
      points: [
        ['开学周次校对', '遇到不返回开学日期的教务时主动提示核对，导入后也可随时修改。'],
        ['写入方式任选', '可更新当前课表，也可单独存为一张全新的学期课表。'],
        ['解析透明可见', '所有课程与无法解析的条目逐项列出，所见即所得。'],
      ],
    },
  };

  let jumpToTheaterScreen = null;

  function initTheater() {
    const phone = document.getElementById('theater-phone');
    const dock = document.getElementById('glass-dock');
    const lens = document.getElementById('dock-lens');
    const dockTabs = Array.from(document.querySelectorAll('.dock-tab'));
    const img = document.getElementById('theater-img');
    const settingsView = document.getElementById('phone-settings-view');
    const darkSwitch = document.getElementById('ps-dark-switch');
    const darkThumb = document.getElementById('ps-dark-thumb');
    const darkStatus = document.getElementById('ps-dark-status');
    const segBtns = Array.from(document.querySelectorAll('[data-phone-mode]'));
    const peekBtns = Array.from(document.querySelectorAll('[data-peek-screen]'));
    const heading = document.getElementById('theater-heading');
    const summary = document.getElementById('theater-summary');
    const points = document.getElementById('theater-points');
    const extraActions = document.getElementById('story-extra-actions');
    const note = document.getElementById('theater-mode-note');
    const panel = document.getElementById('theater-panel');
    if (!phone || !dock || !lens || !dockTabs.length || !img) return;

    let activeTab = 'today';
    let peekScreen = null; // optional 'detail' or 'preview'
    let phoneTheme = 'light'; // 'light' | 'dark'

    // 1. Liquid Glass Jelly Physics for the In-Phone Dock
    const dockFluid = new LiquidGlassDynamics({
      maxIndex: DOCK_SCREENS.length - 1,
      index: 0,
      shapeElasticity: 1.4,
      onUpdate: ({ x, y, pressure, stretch, bendX }) => {
        const sx = 1 + stretch + pressure * 0.14;
        const sy = 1 - stretch * 0.44 + pressure * 0.1;
        const skew = -bendX * 1.1;
        lens.style.transform = `translate3d(${x.toFixed(2)}px, ${y.toFixed(2)}px, 0) scaleX(${sx.toFixed(4)}) scaleY(${sy.toFixed(4)}) skewX(${skew.toFixed(2)}deg)`;
      },
    });

    function measureDock() {
      const innerWidth = dock.clientWidth - 8; // 4px padding each side
      if (innerWidth > 0) {
        dockFluid.configure(innerWidth / DOCK_SCREENS.length);
      }
    }
    measureDock();
    window.addEventListener('resize', measureDock, { passive: true });

    // 2. Liquid Glass Jelly Physics for the Settings Dark-Mode Toggle Switch
    const switchFluid = new LiquidGlassDynamics({
      maxIndex: 1,
      index: 0,
      shapeElasticity: 1.25,
      onUpdate: ({ x, pressure, stretch }) => {
        if (!darkThumb) return;
        const sx = 1 + stretch * 1.2 + pressure * 0.12;
        const sy = 1 - stretch * 0.32 + pressure * 0.06;
        darkThumb.style.transform = `translate3d(${x.toFixed(2)}px, 0, 0) scaleX(${sx.toFixed(4)}) scaleY(${sy.toFixed(4)})`;
      },
    });
    switchFluid.configure(24); // 56px track - 8px pad - 24px thumb = 24px travel

    function setPhoneTheme(nextTheme, animateSwitch = true) {
      phoneTheme = nextTheme === 'dark' ? 'dark' : 'light';
      const isDark = phoneTheme === 'dark';
      phone.setAttribute('data-phone-theme', phoneTheme);
      if (darkSwitch) darkSwitch.setAttribute('aria-checked', String(isDark));
      if (darkStatus) {
        darkStatus.textContent = isDark
          ? '已切换深色，点底栏「今天 / 课表」查看深色实机'
          : '当前为浅色，切换后点「今天 / 课表」查看';
      }
      segBtns.forEach((btn) => {
        btn.setAttribute('aria-pressed', String(btn.dataset.phoneMode === phoneTheme));
      });
      if (animateSwitch) {
        switchFluid.tapTo(isDark ? 1 : 0);
      } else {
        switchFluid.snapTo(isDark ? 1 : 0);
      }
      renderTheaterContent();
    }

    function renderTheaterContent() {
      const displayKey = peekScreen || activeTab;
      const data = STORY_DATA[displayKey] || STORY_DATA.today;

      dockTabs.forEach((tab) => {
        const selected = tab.dataset.screen === activeTab;
        tab.setAttribute('aria-selected', String(selected));
        if (selected && panel) panel.setAttribute('aria-labelledby', tab.id);
      });

      const showSettings = activeTab === 'settings' && !peekScreen;
      if (settingsView) {
        settingsView.classList.toggle('is-active', showSettings);
        settingsView.setAttribute('aria-hidden', String(!showSettings));
      }

      if (showSettings) {
        img.classList.add('is-hidden');
      } else {
        img.classList.remove('is-hidden');
        const targetSrc = phoneTheme === 'dark' ? data.darkImg : data.lightImg;
        if (targetSrc && img.getAttribute('src') !== targetSrc) {
          img.classList.add('is-switching');
          window.setTimeout(() => {
            img.src = targetSrc;
            img.alt = data.alt;
            img.classList.remove('is-switching');
          }, 110);
        }
      }

      if (heading) heading.textContent = data.heading;
      if (summary) summary.textContent = data.summary;
      if (points) {
        points.innerHTML = '';
        data.points.forEach(([title, desc]) => {
          const li = document.createElement('li');
          const strong = document.createElement('strong');
          strong.textContent = title;
          const span = document.createElement('span');
          span.textContent = desc;
          li.append(strong, span);
          points.append(li);
        });
      }

      // Contextual quick pills on the right story panel
      if (extraActions) {
        extraActions.innerHTML = '';
        if (activeTab === 'week') {
          const btn = document.createElement('button');
          btn.type = 'button';
          btn.className = 'story-ghost-btn';
          btn.setAttribute('aria-pressed', String(peekScreen === 'detail'));
          btn.textContent = peekScreen === 'detail' ? '返回周课表' : '查看「课程详情与调课」弹窗';
          btn.addEventListener('click', () => {
            peekScreen = peekScreen === 'detail' ? null : 'detail';
            renderTheaterContent();
          });
          extraActions.append(btn);
        } else if (activeTab === 'import') {
          const btn = document.createElement('button');
          btn.type = 'button';
          btn.className = 'story-ghost-btn';
          btn.setAttribute('aria-pressed', String(peekScreen === 'preview'));
          btn.textContent = peekScreen === 'preview' ? '返回学校列表' : '查看「导入预览」核对页';
          btn.addEventListener('click', () => {
            peekScreen = peekScreen === 'preview' ? null : 'preview';
            renderTheaterContent();
          });
          extraActions.append(btn);
        } else if (activeTab === 'settings') {
          const goToday = document.createElement('button');
          goToday.type = 'button';
          goToday.className = 'story-ghost-btn';
          goToday.textContent = phoneTheme === 'dark' ? '去「今天」看深色效果' : '去「今天」看浅色效果';
          goToday.addEventListener('click', () => selectTab('today', true));

          const goWeek = document.createElement('button');
          goWeek.type = 'button';
          goWeek.className = 'story-ghost-btn';
          goWeek.textContent = phoneTheme === 'dark' ? '去「课表」看深色效果' : '去「课表」看浅色效果';
          goWeek.addEventListener('click', () => selectTab('week', true));

          extraActions.append(goToday, goWeek);
        }
      }

      if (note) {
        if (peekScreen) {
          note.textContent = '当前正在查看子页面演示图，点击底栏任意标签可切回主页面。';
        } else if (activeTab === 'settings') {
          note.textContent =
            phoneTheme === 'dark'
              ? '已开启深色模式，现在拖动或点击底栏「今天 / 课表」即可查看深色实机画面。'
              : '在左侧「设置」页拨动深色模式开关，即可切换手机的深浅外观。';
        } else {
          note.textContent =
            phoneTheme === 'dark'
              ? '当前为深色外观（可点底栏「设置」切回浅色）；按住底栏胶囊可左右拖动。'
              : '当前为浅色外观（点底栏「设置」可切深色）；按住底栏胶囊可左右拖动。';
        }
      }
    }

    function selectTab(tabKey, useTapSpring = true) {
      const idx = DOCK_SCREENS.indexOf(tabKey);
      if (idx < 0) return;
      activeTab = tabKey;
      peekScreen = null;
      measureDock();
      if (useTapSpring) {
        dockFluid.tapTo(idx);
      } else {
        dockFluid.releaseTo(idx);
      }
      renderTheaterContent();
    }

    // Pointer-driven Drag & Tap Interaction on the In-Phone Liquid Glass Dock
    let activePointerId = null;
    let startClientX = 0;
    let startClientY = 0;
    let isDragging = false;

    function indexFromClientX(clientX) {
      const rect = dock.getBoundingClientRect();
      const innerLeft = rect.left + 4;
      const innerWidth = Math.max(1, rect.width - 8);
      const itemW = innerWidth / DOCK_SCREENS.length;
      const raw = (clientX - innerLeft - itemW / 2) / itemW;
      return Math.max(0, Math.min(DOCK_SCREENS.length - 1, raw));
    }

    dock.addEventListener('pointerdown', (e) => {
      if (e.button !== 0 && e.pointerType === 'mouse') return;
      measureDock();
      activePointerId = e.pointerId;
      startClientX = e.clientX;
      startClientY = e.clientY;
      isDragging = false;
      dock.setPointerCapture(e.pointerId);
      dockFluid.grab(1);
    });

    dock.addEventListener('pointermove', (e) => {
      if (e.pointerId !== activePointerId) return;
      const dx = e.clientX - startClientX;
      const dy = e.clientY - startClientY;
      if (!isDragging && Math.hypot(dx, dy) > 6) {
        isDragging = true;
      }
      if (isDragging) {
        const floatIdx = indexFromClientX(e.clientX);
        dockFluid.dragTo(floatIdx, dy * 0.14, 1.08);
        const hoveredIdx = Math.round(floatIdx);
        const hoveredTab = DOCK_SCREENS[hoveredIdx];
        if (hoveredTab && hoveredTab !== activeTab) {
          activeTab = hoveredTab;
          peekScreen = null;
          renderTheaterContent();
        }
      }
    });

    function endDockPointer(e) {
      if (e.pointerId !== activePointerId) return;
      if (dock.hasPointerCapture(e.pointerId)) {
        dock.releasePointerCapture(e.pointerId);
      }
      const targetIdx = Math.round(indexFromClientX(e.clientX));
      const targetTab = DOCK_SCREENS[targetIdx] || activeTab;
      activePointerId = null;
      if (isDragging) {
        selectTab(targetTab, false);
      } else {
        selectTab(targetTab, true);
      }
      isDragging = false;
    }

    dock.addEventListener('pointerup', endDockPointer);
    dock.addEventListener('pointercancel', endDockPointer);

    // Keyboard accessibility for dock tabs
    dockTabs.forEach((tab, idx) => {
      tab.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          selectTab(tab.dataset.screen, true);
        } else if (e.key === 'ArrowRight') {
          e.preventDefault();
          const next = (idx + 1) % DOCK_SCREENS.length;
          dockTabs[next].focus();
          selectTab(DOCK_SCREENS[next], true);
        } else if (e.key === 'ArrowLeft') {
          e.preventDefault();
          const prev = (idx - 1 + DOCK_SCREENS.length) % DOCK_SCREENS.length;
          dockTabs[prev].focus();
          selectTab(DOCK_SCREENS[prev], true);
        }
      });
    });

    // Settings screen controls
    if (darkSwitch) {
      darkSwitch.addEventListener('pointerdown', () => {
        switchFluid.grab(1);
      });
      darkSwitch.addEventListener('click', () => {
        setPhoneTheme(phoneTheme === 'dark' ? 'light' : 'dark', true);
      });
    }

    segBtns.forEach((btn) => {
      btn.addEventListener('click', () => {
        setPhoneTheme(btn.dataset.phoneMode || 'light', true);
      });
    });

    peekBtns.forEach((btn) => {
      btn.addEventListener('click', () => {
        const key = btn.dataset.peekScreen;
        if (!key) return;
        peekScreen = key;
        renderTheaterContent();
      });
    });

    jumpToTheaterScreen = (screenKey) => {
      if (!DOCK_SCREENS.includes(screenKey)) return;
      selectTab(screenKey, true);
      const theaterEl = document.getElementById('theater');
      if (theaterEl) {
        theaterEl.scrollIntoView({ behavior: REDUCED_MOTION ? 'auto' : 'smooth' });
      }
    };

    document.querySelectorAll('[data-jump-screen]').forEach((card) => {
      card.addEventListener('click', () => {
        const key = card.dataset.jumpScreen;
        if (key && jumpToTheaterScreen) jumpToTheaterScreen(key);
      });
    });

    setPhoneTheme('light', false);
    dockFluid.snapTo(0);
    renderTheaterContent();
  }

  /* --------------------------------------------------------------------------
   * 4. Live 333-School Instant Search
   * -------------------------------------------------------------------------- */
  function initSchoolFinder() {
    const schools = Array.isArray(window.GUGA_SCHOOLS) ? window.GUGA_SCHOOLS : [];
    const input = document.getElementById('school-search-input');
    const filterBtns = Array.from(document.querySelectorAll('.filter-pill'));
    const listEl = document.getElementById('school-results');
    const hintEl = document.getElementById('school-count-hint');
    const statEl = document.getElementById('bento-school-count');
    if (!schools.length || !listEl) return;

    if (statEl) statEl.textContent = String(schools.length);

    let activeFamily = 'ALL';
    let query = '';

    function renderList() {
      const q = query.trim().toLowerCase();
      const matched = schools.filter((item) => {
        if (activeFamily !== 'ALL' && item.f !== activeFamily) return false;
        if (!q) return true;
        return (
          item.s.toLowerCase().includes(q) ||
          item.t.toLowerCase().includes(q) ||
          item.a.toLowerCase().includes(q) ||
          item.f.toLowerCase().includes(q)
        );
      });

      if (hintEl) {
        hintEl.textContent =
          q || activeFamily !== 'ALL'
            ? `找到 ${matched.length} 个匹配入口（共内置 ${schools.length} 个）`
            : `共内置 ${schools.length} 个学校教务入口`;
      }

      listEl.innerHTML = '';
      if (!matched.length) {
        const li = document.createElement('li');
        li.className = 'school-empty';
        li.textContent = `内置列表暂未收录「${query.trim()}」，别担心：在咕嘎里选择「用教务网址导入」，填入学校正方、强智、青果或乘方教务登录页同样可以直接导入。`;
        listEl.append(li);
        return;
      }

      const visible = matched.slice(0, 48);
      const frag = document.createDocumentFragment();
      visible.forEach((item) => {
        const li = document.createElement('li');
        li.className = 'school-item';

        const main = document.createElement('div');
        main.className = 'school-item-main';

        const name = document.createElement('span');
        name.className = 'school-item-name';
        name.textContent = item.s;

        const title = document.createElement('span');
        title.className = 'school-item-title';
        title.textContent = item.a ? `${item.t}（${item.a}）` : item.t;

        main.append(name, title);

        const tag = document.createElement('span');
        tag.className = 'school-family-tag';
        tag.textContent = item.f;

        li.append(main, tag);
        frag.append(li);
      });

      if (matched.length > visible.length) {
        const more = document.createElement('li');
        more.className = 'school-empty';
        more.textContent = `已展示前 ${visible.length} 项，输入更具体的学校名可快速定位。`;
        frag.append(more);
      }

      listEl.append(frag);
    }

    if (input) {
      input.addEventListener('input', () => {
        query = input.value;
        renderList();
      });
    }

    filterBtns.forEach((btn) => {
      btn.addEventListener('click', () => {
        activeFamily = btn.dataset.family || 'ALL';
        filterBtns.forEach((b) => b.setAttribute('aria-pressed', String(b === btn)));
        renderList();
      });
    });

    renderList();
  }

  /* --------------------------------------------------------------------------
   * 5. Auto-Fetch Latest Release & Split Download Button (Default Gitee + Dropdown)
   * -------------------------------------------------------------------------- */
  let currentMirror = 'https://ghfast.top/';
  let latestState = null;

  function parseVersion(v) {
    const plain = String(v || '').trim().replace(/^[vV]/, '').split('+')[0];
    return plain.split('.').map((n) => parseInt(n, 10) || 0);
  }

  function compareVersions(a, b) {
    const x = parseVersion(a);
    const y = parseVersion(b);
    const len = Math.max(x.length, y.length);
    for (let i = 0; i < len; i += 1) {
      const m = x[i] || 0;
      const n = y[i] || 0;
      if (m !== n) return m - n;
    }
    return 0;
  }

  function formatBytes(bytes) {
    if (typeof bytes !== 'number' || Number.isNaN(bytes) || bytes <= 0) return '';
    if (bytes < 1024) return `${bytes} B`;
    const kb = bytes / 1024;
    if (kb < 1024) return `${kb.toFixed(kb < 10 ? 1 : 0)} KB`;
    return `${(kb / 1024).toFixed(1)} MB`;
  }

  function formatDate(iso) {
    if (!iso) return '';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return '';
    const y = d.getFullYear();
    const m = String(d.getMonth() + 1).padStart(2, '0');
    const day = String(d.getDate()).padStart(2, '0');
    return `${y}-${m}-${day}`;
  }

  function normalizeMirrorPrefix(raw) {
    const trimmed = String(raw || '').trim();
    if (!trimmed) return '';
    return trimmed.endsWith('/') ? trimmed : `${trimmed}/`;
  }

  function mirrorDisplayName() {
    const clean = normalizeMirrorPrefix(currentMirror)
      .replace(/^https?:\/\//i, '')
      .replace(/\/$/, '');
    return clean || '自定义镜像';
  }

  function toMirrorUrl(githubUrl) {
    if (!githubUrl) return '';
    const prefix = normalizeMirrorPrefix(currentMirror);
    return prefix ? `${prefix}${githubUrl}` : githubUrl;
  }

  function extractAssets(assets) {
    const list = Array.isArray(assets) ? assets : [];
    const apks = list.filter((a) => typeof a?.name === 'string' && a.name.toLowerCase().endsWith('.apk'));
    const arm64 =
      apks.find((a) => a.name.toLowerCase().includes('-full-arm64')) ||
      apks.find((a) => a.name.toLowerCase().includes('arm64')) ||
      null;
    const universal =
      apks.find((a) => a !== arm64 && a.name.toLowerCase().includes('-full-')) ||
      apks.find((a) => a !== arm64) ||
      null;
    const ipa = list.find((a) => typeof a?.name === 'string' && a.name.toLowerCase().endsWith('.ipa')) || null;
    const sums = list.find((a) => a?.name === 'SHA256SUMS.txt') || null;
    return { arm64, universal, ipa, sums };
  }

  function pickLatestRelease(releases, source) {
    if (!Array.isArray(releases)) return null;
    let best = null;
    for (const r of releases) {
      if (!r || r.draft === true || r.prerelease === true) continue;
      const tag = r.tag_name;
      if (typeof tag !== 'string' || !CONFIG.appTagPattern.test(tag)) continue;
      if (!best || compareVersions(tag, best.tag_name) > 0) {
        best = r;
      }
    }
    if (!best) return null;
    const tag = best.tag_name;
    const pageUrl =
      source === 'GitHub'
        ? best.html_url || `https://github.com/${CONFIG.githubRepo}/releases/tag/${encodeURIComponent(tag)}`
        : `https://gitee.com/${CONFIG.giteeRepo}/releases/tag/${encodeURIComponent(tag)}`;

    return {
      source,
      tag: tag.startsWith('v') || tag.startsWith('V') ? tag : `v${tag}`,
      version: tag.replace(/^[vV]/, ''),
      date: formatDate(best.published_at || best.created_at),
      notes: String(best.body || '').trim(),
      pageUrl,
      assets: extractAssets(best.assets),
    };
  }

  async function fetchJsonWithTimeout(url, headers = {}) {
    const controller = new AbortController();
    const timer = window.setTimeout(() => controller.abort(), CONFIG.timeoutMs);
    try {
      const res = await fetch(url, { headers, signal: controller.signal });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return await res.json();
    } finally {
      window.clearTimeout(timer);
    }
  }

  function closeAllSplitMenus(exceptMenu = null) {
    document.querySelectorAll('.split-menu').forEach((menu) => {
      if (menu !== exceptMenu) {
        menu.hidden = true;
        const toggle = menu.parentElement?.querySelector('.split-toggle');
        if (toggle) toggle.setAttribute('aria-expanded', 'false');
      }
    });
  }

  async function copyUrlToClipboard(url, label) {
    try {
      await navigator.clipboard.writeText(url);
      showToast(`已复制${label}`);
    } catch (_) {
      window.prompt('复制以下下载地址：', url);
    }
  }

  function buildSplitDownloadButton({ isPrimary, mainLabel, mainHref, menuItems }) {
    const wrap = document.createElement('div');
    wrap.className = 'split-wrap';

    const group = document.createElement('div');
    group.className = `split-group ${isPrimary ? 'split-group--primary' : 'split-group--secondary'}`;

    const mainLink = document.createElement('a');
    mainLink.className = 'split-main';
    mainLink.href = mainHref;
    mainLink.target = '_blank';
    mainLink.rel = 'noopener noreferrer';
    mainLink.textContent = mainLabel;

    const toggle = document.createElement('button');
    toggle.type = 'button';
    toggle.className = 'split-toggle';
    toggle.setAttribute('aria-haspopup', 'menu');
    toggle.setAttribute('aria-expanded', 'false');
    toggle.setAttribute('aria-label', '展开其他下载渠道');
    toggle.innerHTML =
      '<svg class="split-chevron" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"></path></svg>';

    group.append(mainLink, toggle);

    const menu = document.createElement('div');
    menu.className = 'split-menu';
    menu.setAttribute('role', 'menu');
    menu.hidden = true;

    menuItems.forEach((item) => {
      if (item.divider) {
        const div = document.createElement('div');
        div.className = 'split-menu-divider';
        menu.append(div);
        return;
      }

      if (item.action === 'copy') {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'split-menu-item';
        btn.setAttribute('role', 'menuitem');
        btn.innerHTML = `<span class="split-menu-title">${item.title}</span><span class="split-menu-sub">${item.sub}</span>`;
        btn.addEventListener('click', () => {
          closeAllSplitMenus();
          copyUrlToClipboard(item.url, item.copyLabel || '下载链接');
        });
        menu.append(btn);
      } else {
        const a = document.createElement('a');
        a.className = 'split-menu-item';
        a.setAttribute('role', 'menuitem');
        a.href = item.href;
        a.target = '_blank';
        a.rel = 'noopener noreferrer';
        a.innerHTML = `<span class="split-menu-title">${item.title}</span><span class="split-menu-sub">${item.sub}</span>`;
        a.addEventListener('click', () => closeAllSplitMenus());
        menu.append(a);
      }
    });

    toggle.addEventListener('click', (e) => {
      e.stopPropagation();
      const willOpen = menu.hidden;
      closeAllSplitMenus(menu);
      menu.hidden = !willOpen;
      toggle.setAttribute('aria-expanded', String(willOpen));
    });

    wrap.append(group, menu);
    return wrap;
  }

  function renderDownloadState(state) {
    const heroVersion = document.getElementById('hero-version');
    const heroStatus = document.getElementById('hero-release-status');
    const heroLabel = document.getElementById('hero-download-label');
    const dlVersion = document.getElementById('dl-version');
    const dlDate = document.getElementById('dl-date');
    const dlSource = document.getElementById('dl-source');
    const notesBody = document.getElementById('release-notes-body');

    if (heroVersion) heroVersion.textContent = state.tag;
    if (heroLabel) heroLabel.textContent = `下载 ${state.tag} 安装包`;
    if (dlVersion) dlVersion.textContent = state.tag;
    if (dlDate) dlDate.textContent = state.date ? `发布于 ${state.date}` : '以仓库发布页为准';
    if (dlSource) dlSource.textContent = state.sourceText;
    if (heroStatus) heroStatus.textContent = state.heroStatus;
    if (notesBody) {
      notesBody.textContent =
        state.notes ||
        '当前版本尚未填写详细更新说明，可前往 GitHub 或 Gitee 发行版页面查看完整记录。';
    }

    const giteeTagUrl =
      state.giteePage ||
      `https://gitee.com/${CONFIG.giteeRepo}/releases/tag/${encodeURIComponent(state.tag)}`;
    const githubFallback = state.githubPage || `https://github.com/${CONFIG.githubRepo}/releases/latest`;
    const mirrorHost = mirrorDisplayName();

    const rows = [
      {
        fileEl: document.getElementById('file-arm64'),
        linksEl: document.getElementById('links-arm64'),
        defaultName: `guga-${state.version}-full-arm64.apk`,
        giteeAsset: state.gitee?.assets.arm64,
        githubAsset: state.github?.assets.arm64,
        isPrimary: true,
        defaultChannel: 'gitee',
      },
      {
        fileEl: document.getElementById('file-universal'),
        linksEl: document.getElementById('links-universal'),
        defaultName: `guga-${state.version}-full-universal.apk`,
        giteeAsset: state.gitee?.assets.universal,
        githubAsset: state.github?.assets.universal,
        isPrimary: false,
        defaultChannel: 'gitee',
      },
      {
        fileEl: document.getElementById('file-ios'),
        linksEl: document.getElementById('links-ios'),
        defaultName: `guga-${state.version}-ios-unsigned.ipa`,
        giteeAsset: state.gitee?.assets.ipa,
        githubAsset: state.github?.assets.ipa,
        isPrimary: false,
        defaultChannel: state.gitee?.assets.ipa ? 'gitee' : 'mirror',
      },
      {
        fileEl: document.getElementById('file-sums'),
        linksEl: document.getElementById('links-sums'),
        defaultName: 'SHA256SUMS.txt',
        giteeAsset: state.gitee?.assets.sums,
        githubAsset: state.github?.assets.sums,
        isPrimary: false,
        defaultChannel: 'gitee',
      },
    ];

    rows.forEach((row) => {
      if (row.fileEl) {
        const asset = row.githubAsset || row.giteeAsset;
        const name = asset?.name || row.defaultName;
        const sizeText = formatBytes(asset?.size);
        row.fileEl.textContent = sizeText ? `${name} (${sizeText})` : name;
      }

      if (!row.linksEl) return;
      row.linksEl.innerHTML = '';

      const giteeUrl = row.giteeAsset?.browser_download_url || giteeTagUrl;
      const ghDirect = row.githubAsset?.browser_download_url || '';
      const mirrorUrl = ghDirect ? toMirrorUrl(ghDirect) : githubFallback;
      const ghUrl = ghDirect || githubFallback;

      const useGiteeMain = row.defaultChannel === 'gitee';
      const mainLabel = useGiteeMain
        ? 'Gitee 下载'
        : ghDirect
          ? 'GitHub 镜像'
          : 'GitHub 下载';
      const mainHref = useGiteeMain ? giteeUrl : mirrorUrl;

      const menuItems = [
        {
          title: row.giteeAsset ? 'Gitee 国内高速直链' : 'Gitee 发行版页面',
          sub: row.giteeAsset ? '默认推荐，国内网络直连下载' : '前往 Gitee 对应版本页获取附件',
          href: giteeUrl,
        },
        {
          title: `GitHub 镜像（${mirrorHost}）`,
          sub: ghDirect ? '通过上方所选镜像节点直接下载' : '前往 GitHub 最新发行版页面',
          href: mirrorUrl,
        },
        {
          title: 'GitHub 官方原链',
          sub: ghDirect ? '直连 GitHub Releases 文件源' : '查看 GitHub 仓库发布页',
          href: ghUrl,
        },
      ];

      const copyTarget = row.giteeAsset?.browser_download_url || (ghDirect ? mirrorUrl : '');
      if (copyTarget) {
        menuItems.push(
          { divider: true },
          {
            action: 'copy',
            title: '复制下载直链',
            sub: ghDirect ? `复制当前镜像直链（${mirrorHost}）` : '复制 Gitee 文件直链',
            url: ghDirect ? mirrorUrl : copyTarget,
            copyLabel: ghDirect ? '镜像下载直链' : 'Gitee 直链',
          }
        );
      }

      row.linksEl.append(
        buildSplitDownloadButton({
          isPrimary: row.isPrimary,
          mainLabel,
          mainHref,
          menuItems,
        })
      );
    });
  }

  async function loadLatestReleases(isManual = false) {
    const refreshBtn = document.getElementById('refresh-release-btn');
    const dlSource = document.getElementById('dl-source');
    if (refreshBtn) refreshBtn.disabled = true;
    if (dlSource) dlSource.textContent = '数据源：正在并发查询 Gitee 与 GitHub';

    const giteeUrl = `https://gitee.com/api/v5/repos/${CONFIG.giteeRepo}/releases?page=1&per_page=30&direction=desc`;
    const githubUrl = `https://api.github.com/repos/${CONFIG.githubRepo}/releases?per_page=30`;

    const [giteeRes, githubRes] = await Promise.allSettled([
      fetchJsonWithTimeout(giteeUrl, { Accept: 'application/json' }),
      fetchJsonWithTimeout(githubUrl, { Accept: 'application/vnd.github+json' }),
    ]);

    const gitee = giteeRes.status === 'fulfilled' ? pickLatestRelease(giteeRes.value, 'Gitee') : null;
    const github = githubRes.status === 'fulfilled' ? pickLatestRelease(githubRes.value, 'GitHub') : null;

    let chosen = null;
    if (gitee && github) {
      chosen = compareVersions(github.version, gitee.version) >= 0 ? github : gitee;
    } else {
      chosen = gitee || github;
    }

    if (chosen) {
      const sources = [gitee ? 'Gitee' : null, github ? 'GitHub' : null].filter(Boolean).join(' 与 ');
      latestState = {
        tag: chosen.tag,
        version: chosen.version,
        date: chosen.date || gitee?.date || github?.date || '',
        notes: chosen.notes || github?.notes || gitee?.notes || '',
        sourceText: `数据源：已同步自 ${sources}`,
        heroStatus: `最新正式版已同步自 ${sources}`,
        giteePage: gitee?.pageUrl || `https://gitee.com/${CONFIG.giteeRepo}/releases/tag/${encodeURIComponent(chosen.tag)}`,
        githubPage: github?.pageUrl || `https://github.com/${CONFIG.githubRepo}/releases/latest`,
        gitee,
        github,
      };
      if (isManual) showToast(`已同步最新正式版 ${chosen.tag}`);
    } else {
      const apiReachable = giteeRes.status === 'fulfilled' || githubRes.status === 'fulfilled';
      latestState = {
        tag: `v${CONFIG.fallbackVersion}`,
        version: CONFIG.fallbackVersion,
        date: '',
        notes: apiReachable
          ? '仓库尚未发布正式版本号（vX.Y.Z）的 Release，已自动回退到仓库发行版入口。'
          : '当前网络暂时无法访问 Gitee 与 GitHub 接口，已保留直接前往两处仓库发布页的下载入口。',
        sourceText: apiReachable ? '尚未检测到正式 Release，已提供发布页直达' : '接口暂不可达，已切换发布页直达',
        heroStatus: apiReachable ? '仓库当前版本，发布正式标签后自动更新直链' : '支持 Gitee、GitHub 镜像与原链下载',
        giteePage: `https://gitee.com/${CONFIG.giteeRepo}/releases`,
        githubPage: `https://github.com/${CONFIG.githubRepo}/releases/latest`,
        gitee: null,
        github: null,
      };
      if (isManual) showToast('暂未获取到更新版本，已保留发布页入口');
    }

    renderDownloadState(latestState);
    if (refreshBtn) refreshBtn.disabled = false;
  }

  function initMirrorControls() {
    const chips = Array.from(document.querySelectorAll('.mirror-chip'));
    const customInput = document.getElementById('custom-mirror-input');
    const refreshBtn = document.getElementById('refresh-release-btn');

    chips.forEach((chip) => {
      chip.addEventListener('click', () => {
        currentMirror = chip.dataset.mirror || '';
        chips.forEach((c) => c.setAttribute('aria-pressed', String(c === chip)));
        if (customInput) customInput.value = '';
        if (latestState) renderDownloadState(latestState);
        showToast(`镜像已切换为 ${mirrorDisplayName()}`);
      });
    });

    if (customInput) {
      customInput.addEventListener('input', () => {
        const val = customInput.value.trim();
        if (val) {
          currentMirror = val;
          chips.forEach((c) => c.setAttribute('aria-pressed', 'false'));
        } else {
          const first = chips[0];
          currentMirror = first?.dataset.mirror || '';
          chips.forEach((c) => c.setAttribute('aria-pressed', String(c === first)));
        }
        if (latestState) renderDownloadState(latestState);
      });
    }

    if (refreshBtn) {
      refreshBtn.addEventListener('click', () => {
        loadLatestReleases(true);
      });
    }

    document.addEventListener('click', (e) => {
      if (!e.target.closest('.split-wrap')) {
        closeAllSplitMenus();
      }
    });

    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') {
        closeAllSplitMenus();
      }
    });
  }

  /* --------------------------------------------------------------------------
   * 2b. Living Fluid Ambient Color Orbs (Organic Orbit + Mouse Pointer Physics)
   * -------------------------------------------------------------------------- */
  function createOrbField(section, orbSpecs, cursorEl) {
    if (!section || REDUCED_MOTION) return;

    const orbs = orbSpecs
      .map((spec) => {
        const el = section.querySelector(`[data-orb="${spec.id}"]`);
        if (!el) return null;
        return {
          ...spec,
          el,
          ox: 0,
          oy: 0,
          vx: 0,
          vy: 0,
          scale: 1,
        };
      })
      .filter(Boolean);

    if (!orbs.length) return;

    let pointerActive = false;
    let pointerX = 0;
    let pointerY = 0;
    let cursorX = 0;
    let cursorY = 0;
    let cursorVx = 0;
    let cursorVy = 0;
    let pulse = 0;
    let isVisible = true;
    let rafId = null;
    let lastTs = null;
    let time = 0;

    section.addEventListener('pointerenter', (e) => {
      const rect = section.getBoundingClientRect();
      pointerX = e.clientX - rect.left;
      pointerY = e.clientY - rect.top;
      if (!pointerActive) {
        cursorX = pointerX;
        cursorY = pointerY;
      }
      pointerActive = true;
      if (cursorEl) cursorEl.classList.add('is-active');
    });

    section.addEventListener('pointermove', (e) => {
      const rect = section.getBoundingClientRect();
      pointerX = e.clientX - rect.left;
      pointerY = e.clientY - rect.top;
      pointerActive = true;
      if (cursorEl) cursorEl.classList.add('is-active');
    });

    section.addEventListener('pointerleave', () => {
      pointerActive = false;
      if (cursorEl) cursorEl.classList.remove('is-active');
    });

    section.addEventListener('pointerdown', () => {
      pulse = 1;
    });

    function tick(ts) {
      if (!isVisible) {
        rafId = null;
        lastTs = null;
        return;
      }
      const dt = lastTs == null ? 1 / 60 : Math.min(0.05, (ts - lastTs) / 1000);
      lastTs = ts;
      time += dt;
      pulse = Math.max(0, pulse - dt * 1.45);

      const rect = section.getBoundingClientRect();
      const w = Math.max(1, rect.width);
      const h = Math.max(1, rect.height);

      // Update floating pointer aura orb with fluid velocity stretch
      if (cursorEl) {
        const dx = pointerX - cursorX;
        const dy = pointerY - cursorY;
        const prevX = cursorX;
        const prevY = cursorY;
        const ease = 1 - Math.exp(-7.5 * dt);
        cursorX += dx * ease;
        cursorY += dy * ease;
        cursorVx = (cursorX - prevX) / Math.max(0.004, dt);
        cursorVy = (cursorY - prevY) / Math.max(0.004, dt);
        const speed = Math.hypot(cursorVx, cursorVy);
        const angle = Math.atan2(cursorVy, cursorVx);
        const stretch = Math.min(0.26, speed / 2600);
        const cw = cursorEl.offsetWidth || 340;
        const ch = cursorEl.offsetHeight || 340;
        const bloom = 1 + pulse * 0.22;
        cursorEl.style.transform = `translate3d(${(cursorX - cw / 2).toFixed(1)}px, ${(cursorY - ch / 2).toFixed(1)}px, 0) rotate(${angle.toFixed(3)}rad) scaleX(${((1 + stretch) * bloom).toFixed(3)}) scaleY(${((1 - stretch * 0.45) * bloom).toFixed(3)})`;
      }

      // Update each ambient color orb: Lissajous orbit + magnetic/repulsive pointer force
      orbs.forEach((orb) => {
        const driftX = Math.sin(time * orb.fx + orb.phase) * orb.ampX + Math.cos(time * orb.fx * 0.55) * (orb.ampX * 0.35);
        const driftY = Math.cos(time * orb.fy + orb.phase * 1.3) * orb.ampY + Math.sin(time * orb.fy * 0.6) * (orb.ampY * 0.3);

        let targetIx = 0;
        let targetIy = 0;

        if (pointerActive) {
          const baseCx = orb.el.offsetLeft + orb.el.offsetWidth / 2 + driftX;
          const baseCy = orb.el.offsetTop + orb.el.offsetHeight / 2 + driftY;
          const vx = pointerX - baseCx;
          const vy = pointerY - baseCy;
          const dist = Math.hypot(vx, vy) || 1;
          const influence = Math.max(0, 1 - dist / Math.max(w * 0.72, 540));

          if (orb.mode === 'attract') {
            targetIx = (vx / dist) * influence * orb.force;
            targetIy = (vy / dist) * influence * orb.force;
          } else {
            // Repel with subtle liquid swirl perpendicular component
            const nx = -vx / dist;
            const ny = -vy / dist;
            targetIx = (nx * 0.85 - ny * 0.35) * influence * orb.force;
            targetIy = (ny * 0.85 + nx * 0.35) * influence * orb.force;
          }
        }

        // Spring step for buttery fluid lag
        const stiffness = 22;
        const damping = 6.2;
        orb.vx += ((targetIx - orb.ox) * stiffness - orb.vx * damping) * dt;
        orb.vy += ((targetIy - orb.oy) * stiffness - orb.vy * damping) * dt;
        orb.ox += orb.vx * dt;
        orb.oy += orb.vy * dt;

        const breath = 1 + Math.sin(time * orb.bs + orb.phase) * 0.1 + pulse * 0.12;
        const totalX = driftX + orb.ox;
        const totalY = driftY + orb.oy;
        orb.el.style.transform = `translate3d(${totalX.toFixed(1)}px, ${totalY.toFixed(1)}px, 0) scale(${breath.toFixed(3)})`;
      });

      rafId = window.requestAnimationFrame(tick);
    }

    function start() {
      if (rafId == null && isVisible) {
        lastTs = null;
        rafId = window.requestAnimationFrame(tick);
      }
    }

    if ('IntersectionObserver' in window) {
      const io = new IntersectionObserver(
        (entries) => {
          isVisible = entries[0]?.isIntersecting ?? true;
          if (isVisible) start();
        },
        { rootMargin: '120px 0px' }
      );
      io.observe(section);
    }
    start();
  }

  function initAmbientOrbs() {
    createOrbField(
      document.getElementById('hero-section'),
      [
        { id: 'hero-rose', fx: 0.42, fy: 0.34, ampX: 78, ampY: 56, phase: 0.3, bs: 0.55, mode: 'attract', force: 72 },
        { id: 'hero-azure', fx: 0.36, fy: 0.44, ampX: 90, ampY: 64, phase: 2.1, bs: 0.48, mode: 'repel', force: 88 },
        { id: 'hero-peach', fx: 0.48, fy: 0.31, ampX: 74, ampY: 60, phase: 4.0, bs: 0.62, mode: 'repel', force: 78 },
        { id: 'hero-mint', fx: 0.39, fy: 0.47, ampX: 84, ampY: 54, phase: 5.2, bs: 0.52, mode: 'attract', force: 68 },
      ],
      document.querySelector('[data-cursor-orb="hero"]')
    );

    createOrbField(
      document.getElementById('theater'),
      [
        { id: 'dark-a', fx: 0.38, fy: 0.32, ampX: 88, ampY: 64, phase: 0.8, bs: 0.46, mode: 'attract', force: 82 },
        { id: 'dark-b', fx: 0.33, fy: 0.41, ampX: 82, ampY: 68, phase: 2.7, bs: 0.54, mode: 'repel', force: 92 },
        { id: 'dark-c', fx: 0.45, fy: 0.36, ampX: 76, ampY: 58, phase: 4.5, bs: 0.58, mode: 'attract', force: 74 },
      ],
      document.querySelector('[data-cursor-orb="theater"]')
    );
  }

  initScrollChoreography();
  initPointerEffects();
  initAmbientOrbs();
  initTheater();
  initSchoolFinder();
  initMirrorControls();
  loadLatestReleases(false);
})();
