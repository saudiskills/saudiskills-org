/* ربط أكاديمية المهارات السعودية بقوائم البوابة (الجولة 30).
   - المتسابق: «التدريب» في حسابه يفتح الأكاديمية.
   - الخبير: «التدريب» في قائمته يصبح «أكاديمية المهارات السعودية».
   - مدير النظام والممثل الرسمي: عنصر «أكاديمية المهارات السعودية» بعد «التدريب والتقييم».
   - الإدارة التنفيذية: لوحة الإدارة العليا للأكاديمية أعلى صفحتها.
   لا تُغيَّر أي شاشة أخرى. */
(function () {
  const LABEL = 'أكاديمية المهارات السعودية';
  const go = () => {
    const h = location.hash;
    if (h === '#me-train') { location.replace('/academy.html#program'); return true; }
    if (h === '#portal-xtrain') { location.replace('/academy.html#todo'); return true; }
    if (h === '#portal-academy') { location.replace('/academy.html#acad'); return true; }
    return false;
  };
  window.addEventListener('hashchange', go, true);
  if (go()) return;

  if (typeof meShell === 'function') {
    const _me = meShell;
    meShell = function (c, act, body) {
      return _me(c, act, body).replace(/<a([^>]*?)href="#me-train"([^>]*)>[\s\S]*?<\/a>/, (m, a, b) => `<a${a}href="/academy.html#program"${b}>${LABEL}</a>`);
    };
  }
  if (typeof pagePortal === 'function') {
    const _pp = pagePortal;
    pagePortal = function (sub) {
      return _pp(sub)
        .replace(/<a href="#portal-xtrain"[^>]*>[\s\S]*?<\/a>/, `<a href="/academy.html#todo">${LABEL}</a>`)
        .replace(/<a href="#portal-academy"[^>]*>[\s\S]*?<\/a>/, `<a href="/academy.html#acad">${LABEL}</a>`);
    };
  }
  const frame = (h, id) => `<iframe id="${id}" class="acad-frame" src="/academy.html?embed=1${h}" title="${LABEL}" style="width:100%;border:0;min-height:640px;display:block;margin:6px 0 18px"></iframe>`;
  /* مدير النظام والممثل الرسمي: عنصر «أكاديمية المهارات السعودية» بعد «التدريب والتقييم» يفتح الأكاديمية */
  if (typeof PORTAL !== 'undefined' && Array.isArray(PORTAL) && !PORTAL.some(x => x[0] === 'academy')) {
    const i = PORTAL.findIndex(x => x[0] === 'training'); PORTAL.splice(i < 0 ? PORTAL.length : i + 1, 0, ['academy', LABEL, 'Saudi Skills Academy']);
  }
  if (typeof vwPage === 'function') {
    const _vw = vwPage;
    vwPage = function () {
      return frame('#exec', 'acadExec') + _vw();
    };
  }
  window.addEventListener('message', e => {
    if (e.origin !== location.origin || !e.data || typeof e.data.acadH !== 'number') return;
    document.querySelectorAll('iframe.acad-frame').forEach(f => { if (f.contentWindow === e.source) f.style.height = Math.max(400, e.data.acadH + 8) + 'px'; });
  });
})();
