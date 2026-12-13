(() => {
  'use strict';

  const input = document.getElementById('docs-search-input');
  const sections = Array.from(document.querySelectorAll('.doc-section'));
  const navLinks = Array.from(document.querySelectorAll('#docs-nav a'));
  const tagBtns = Array.from(document.querySelectorAll('[data-doc-tag]'));
  const statusBar = document.getElementById('docs-search-status');
  const statusText = document.getElementById('docs-search-status-text');
  const clearBtn = document.getElementById('docs-clear-btn');
  const emptyBox = document.getElementById('docs-empty');
  const progressEl = document.getElementById('scroll-progress');
  const toastEl = document.getElementById('site-toast');

  let toastTimer = null;
  function showToast(msg) {
    if (!toastEl) return;
    toastEl.textContent = msg;
    toastEl.classList.add('is-shown');
    window.clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => {
      toastEl.classList.remove('is-shown');
    }, 2000);
  }

  document.documentElement.classList.add('js-ready');

  /* 1. Top Scroll Progress Beam + Collapsible Header Orb + Navbar Cursor Sheen */
  const header = document.getElementById('site-header');
  const orbBtn = document.getElementById('header-orb-btn');
  let headerManuallyExpanded = false;
  let lastDocScrollY = window.scrollY || 0;

  function syncDocHeader() {
    if (!header || !orbBtn) return;
    const y = window.scrollY || 0;
    const shouldCollapse = y > 150 && !headerManuallyExpanded;
    header.classList.toggle('is-collapsed', shouldCollapse);
    orbBtn.classList.toggle('is-visible', shouldCollapse);
    orbBtn.setAttribute('aria-expanded', String(!shouldCollapse));
    if (y <= 110) headerManuallyExpanded = false;
  }

  if (orbBtn && header) {
    orbBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      headerManuallyExpanded = true;
      syncDocHeader();
    });
    document.addEventListener('click', (e) => {
      if (headerManuallyExpanded && !header.contains(e.target) && !orbBtn.contains(e.target)) {
        headerManuallyExpanded = false;
        syncDocHeader();
      }
    });
  }

  function updateProgress() {
    const y = window.scrollY || 0;
    if (headerManuallyExpanded && Math.abs(y - lastDocScrollY) > 70) {
      headerManuallyExpanded = false;
    }
    lastDocScrollY = y;
    syncDocHeader();
    if (!progressEl) return;
    const vh = window.innerHeight || 800;
    const maxScroll = Math.max(1, document.documentElement.scrollHeight - vh);
    const p = Math.max(0, Math.min(1, y / maxScroll));
    progressEl.style.transform = `scaleX(${p.toFixed(4)})`;
  }
  window.addEventListener('scroll', updateProgress, { passive: true });
  window.addEventListener('resize', updateProgress, { passive: true });
  updateProgress();

  const headerPill = document.querySelector('.header-pill');
  if (headerPill) {
    headerPill.addEventListener('pointermove', (e) => {
      const rect = headerPill.getBoundingClientRect();
      headerPill.style.setProperty('--gx', `${(e.clientX - rect.left).toFixed(1)}px`);
      headerPill.style.setProperty('--gy', `${(e.clientY - rect.top).toFixed(1)}px`);
    });
  }

  /* 2. Instant Search + Quick Topic Chips + "/" Keyboard Shortcut */
  function applyFilter(rawQuery) {
    const q = String(rawQuery || '').trim().toLowerCase();
    let visibleCount = 0;

    sections.forEach((sec) => {
      const match = !q || sec.textContent.toLowerCase().includes(q);
      sec.hidden = !match;
      if (match) visibleCount += 1;
    });

    tagBtns.forEach((btn) => {
      const active = q && btn.dataset.docTag.toLowerCase() === q;
      btn.setAttribute('aria-pressed', String(Boolean(active)));
    });

    if (statusBar && statusText) {
      statusBar.hidden = !q;
      statusText.textContent = `关键词「${rawQuery.trim()}」匹配到 ${visibleCount} 个相关章节`;
    }

    if (emptyBox) emptyBox.hidden = visibleCount > 0;
  }

  if (input) {
    input.addEventListener('input', () => applyFilter(input.value));
  }

  tagBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const tag = btn.dataset.docTag || '';
      const next = input && input.value.trim().toLowerCase() === tag.toLowerCase() ? '' : tag;
      if (input) input.value = next;
      applyFilter(next);
    });
  });

  if (clearBtn) {
    clearBtn.addEventListener('click', () => {
      if (input) {
        input.value = '';
        input.focus();
      }
      applyFilter('');
    });
  }

  document.addEventListener('keydown', (e) => {
    if (e.key === '/' && document.activeElement !== input && !/INPUT|TEXTAREA/.test(document.activeElement?.tagName || '')) {
      e.preventDefault();
      if (input) input.focus();
    } else if (e.key === 'Escape' && document.activeElement === input && input.value) {
      input.value = '';
      applyFilter('');
    }
  });

  /* 3. Copyable Command Buttons */
  document.querySelectorAll('[data-copy-target]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const target = document.getElementById(btn.dataset.copyTarget || '');
      const text = target?.textContent?.trim();
      if (!text) return;
      try {
        await navigator.clipboard.writeText(text);
        showToast('已复制命令到剪贴板');
      } catch (_) {
        window.prompt('复制以下命令：', text);
      }
    });
  });

  /* 4. Scroll-Synced Active TOC Link */
  if ('IntersectionObserver' in window && sections.length && navLinks.length) {
    const linkMap = new Map(
      navLinks.map((a) => [a.getAttribute('href')?.replace(/^#/, '') || '', a])
    );

    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries
          .filter((e) => e.isIntersecting)
          .sort((a, b) => a.boundingClientRect.top - b.boundingClientRect.top);
        if (!visible.length) return;
        const activeId = visible[0].target.id;
        navLinks.forEach((a) => a.removeAttribute('aria-current'));
        const activeLink = linkMap.get(activeId);
        if (activeLink) activeLink.setAttribute('aria-current', 'location');
      },
      { rootMargin: '-96px 0px -65% 0px', threshold: 0 }
    );

    sections.forEach((sec) => observer.observe(sec));
  }
})();
