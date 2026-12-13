(() => {
  'use strict';

  const input = document.getElementById('docs-search-input');
  const sections = Array.from(document.querySelectorAll('.doc-section'));
  const navLinks = Array.from(document.querySelectorAll('#docs-nav a'));
  const emptyBox = document.getElementById('docs-empty');

  /* In-page instant documentation filter */
  if (input && sections.length) {
    input.addEventListener('input', () => {
      const q = input.value.trim().toLowerCase();
      let visibleCount = 0;

      sections.forEach((sec) => {
        const match = !q || sec.textContent.toLowerCase().includes(q);
        sec.hidden = !match;
        if (match) visibleCount += 1;
      });

      if (emptyBox) emptyBox.hidden = visibleCount > 0;
    });
  }

  /* Scroll-synced active TOC link */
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
