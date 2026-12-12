/* ربط أكاديمية المهارات السعودية بقوائم البوابة (الجولة 30، وتعدد المهارات: 05 و17 و39 و58).
   - لكل مهارة صفحة أكاديمية مستقلة: 05 ← /academy.html (دون تغيير)، 17 ← /academy-17.html، 39 ← /academy-39.html، 58 ← /academy-58.html.
   - المتسابق: «التدريب» في حسابه يفتح أكاديمية مهارته.
   - الخبير: «التدريب» في قائمته يصبح «أكاديمية المهارات السعودية» لمهارته (وعند تعدد مهاراته يختار المهارة).
   - مدير النظام والممثل الرسمي: عنصر «أكاديمية المهارات السعودية» بعد «التدريب والتقييم»، يختار المهارة.
   - الإدارة التنفيذية: لوحة الإدارة العليا لكل مهارة لها أكاديمية أعلى صفحتها.
   لا تُغيَّر أي شاشة أخرى. الصلاحية الفعلية يتحقق منها الخادم في كل صفحة (acad_state). */
(function () {
  const LABEL_AR = 'أكاديمية المهارات السعودية';
  /* round 50: the labels follow the page language (EN mode) */
  const T = (ar, en) => (typeof tx === 'function' ? tx(ar, en) : ar);
  const LB = () => T(LABEL_AR, 'Saudi Skills Academy');
  /* المهارات التي لها أكاديمية في الموقع، وصفحة كل منها. تُضاف مهارة جديدة بسطر هنا وصفحتها. */
  const PAGES = { '05': '/academy.html', '08': '/academy-08.html', '17': '/academy-17.html', '39': '/academy-39.html', '58': '/academy-58.html' };
  const NAMES_AR = { '05': 'التصميم الميكانيكي بالحاسب الآلي', '08': 'تطوير تطبيقات الأجهزة المحمولة', '17': 'تقنيات الويب', '39': 'إدارة أنظمة شبكات تقنية المعلومات', '58': 'البناء الرقمي' };
  const NAMES_EN = { '05': 'Mechanical Engineering CAD', '08': 'Mobile Applications Development', '17': 'Web Technologies', '39': 'IT Network Systems Administration', '58': 'Digital Construction' };
  const NM = s => T(NAMES_AR[s] || '', NAMES_EN[s] || NAMES_AR[s] || '');
  const SK = Object.keys(PAGES).sort();   /* ترتيب نصي: «05» ثم «17» ثم «39» ثم «58» */
  const H = { me: '#program', exp: '#todo', staff: '#acad', exec: '#exec' };
  const esc = t => String(t == null ? '' : t).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const url = (sk, h, embed) => PAGES[sk] + (embed ? '?embed=1' : '') + h;

  /* مهارات المستخدم الحالي التي لها أكاديمية */
  const prof = () => (window.SS_AUTH && window.SS_AUTH.profile) || null;
  function compSkill(c) {
    if (c && c.skill) return c.skill;
    const p = prof(); if (!p || !p.cid) return null;
    try { const d = Store.get('competitors', p.cid); if (d && d.skill) return d.skill; } catch (e) {}
    return PROBED;
  }
  function mySkills(c) {
    const p = prof(); const ro = p && p.role;
    if (ro === 'competitor') { const s = compSkill(c); return s && PAGES[s] ? [s] : []; }
    if (ro === 'expert') return (p.skills || []).filter(s => PAGES[s]);
    if (ro === 'admin' || ro === 'od' || ro === 'viewer') return SK.slice();
    return [];
  }
  /* الرابط: مهارة واحدة ← صفحتها مباشرة؛ أكثر من مهارة ← اختيار المهارة */
  const link = (h, c) => { const L = mySkills(c); return L.length === 1 ? url(L[0], h) : '#acad-pick' + h.slice(1); };

  function picker(h) {
    const L = mySkills(); if (L.length === 1) { location.replace(url(L[0], h)); return; }
    let d = document.getElementById('acadPick'); if (d) d.remove();
    d = document.createElement('div'); d.id = 'acadPick';
    d.style.cssText = 'position:fixed;inset:0;background:rgba(26,17,71,.55);z-index:200;display:flex;align-items:center;justify-content:center;padding:16px';
    d.innerHTML = `<div style="background:#fff;border-radius:12px;max-width:420px;width:100%;padding:22px 22px 16px;font:15px/1.7 inherit">
      <h3 style="margin:0 0 6px">${LB()}</h3><p style="margin:0 0 12px;color:#5f5c72">${L.length ? T('اختر المهارة:', 'Choose the skill:') : T('لا تتوفر لك أكاديمية في مهارة حالياً.', 'No skill academy is available to you at the moment.')}</p>
      ${L.map(s => `<a class="btn pri" style="display:block;margin:0 0 8px;text-align:center" href="${esc(url(s, h))}">${T('المهارة', 'Skill')} ${esc(s)} · ${esc(NM(s))}</a>`).join('')}
      <button type="button" class="btn sec" style="width:100%" id="acadPickX">${T('إغلاق', 'Close')}</button></div>`;
    document.body.appendChild(d);
    const close = () => { d.remove(); if (/^#acad-pick/.test(location.hash)) history.back(); };
    d.querySelector('#acadPickX').onclick = close; d.onclick = e => { if (e.target === d) close(); };
  }

  /* المسارات القديمة داخل البوابة تُحوَّل إلى الأكاديمية */
  const ROUTES = { '#me-train': H.me, '#portal-xtrain': H.exp, '#portal-academy': H.staff };
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  /* ينتظر جاهزية الحساب؛ وللمتسابق ينتظر سجله (مهارته) قليلاً، ثم يسأل الخادم عن المهارة المتاحة له إن لم يصل السجل */
  const ready = async () => {
    if (window.SS_AUTH && window.SS_AUTH.whenReady) await window.SS_AUTH.whenReady;
    const p = prof(); if (!p || p.role !== 'competitor' || compSkill()) return;
    for (let i = 0; i < 20 && !compSkill(); i++) await sleep(200);
    if (compSkill() || !window.SB) return;
    for (const s of SK) { try { const { data } = await window.SB.rpc('acad_state', { p_skill: s }); if (data && data.ok) { PROBED = s; return; } } catch (e) {} }
  };
  let PROBED = null;
  /* round 50: an excluded competitor stays on the apology screen (no academy link is followed) */
  const isOut = () => { const p = prof(); if (!p || p.role !== 'competitor' || !p.cid) return false; try { const d = Store.get('competitors', p.cid); return !!(d && ['excluded', 'ineligible'].includes(d.status)); } catch (e) { return false; } };
  const go = () => {
    const h = location.hash;
    if (ROUTES[h]) { ready().then(() => { if (isOut()) { if (location.hash === h && h === '#me-train') location.replace('#me-home'); return; } const L = mySkills(); if (L.length === 1) location.replace(url(L[0], ROUTES[h])); else picker(ROUTES[h]); }); return true; }
    const m = /^#acad-pick(\w*)$/.exec(h); if (m) { ready().then(() => picker('#' + (m[1] || 'acad'))); return true; }
    return false;
  };
  window.addEventListener('hashchange', go, true);
  go();

  if (typeof meShell === 'function') {
    const _me = meShell;
    meShell = function (c, act, body) {
      return _me(c, act, body).replace(/<a([^>]*?)href="#me-train"([^>]*)>[\s\S]*?<\/a>/, (m, a, b) => `<a${a}href="${esc(link(H.me, c))}"${b}>${LB()}</a>`);
    };
  }
  if (typeof pagePortal === 'function') {
    const _pp = pagePortal;
    pagePortal = function (sub) {
      return _pp(sub)
        .replace(/<a href="#portal-xtrain"[^>]*>[\s\S]*?<\/a>/, `<a href="${esc(link(H.exp))}">${LB()}</a>`)
        .replace(/<a href="#portal-academy"[^>]*>[\s\S]*?<\/a>/, `<a href="${esc(link(H.staff))}">${LB()}</a>`);
    };
  }
  const frame = (sk, h, id) => `<iframe id="${id}" class="acad-frame" src="${esc(url(sk, h, true))}" title="${LB()} · ${T('المهارة', 'Skill')} ${esc(sk)}" style="width:100%;border:0;min-height:640px;display:block;margin:6px 0 18px"></iframe>`;
  /* الشاشة الممنوحة «أكاديمية المهارات السعودية»: لوحة الإدارة التنفيذية لكل مهارة في النطاق */
  window.acadFrames = L => { L = (L || SK).filter(sk => PAGES[sk]); const many = L.length > 1; return L.map(sk => (many ? `<h3 style="margin:14px 0 0">${LB()} · ${T('المهارة', 'Skill')} ${esc(sk)} · ${esc(NM(sk))}</h3>` : '') + frame(sk, H.exec, 'acadGr' + sk)).join('') || `<div class="card"><p class="stat-l">${T('لا توجد أكاديمية للمهارات الممنوحة.', 'No academy for the granted skills.')}</p></div>`; };
  /* مدير النظام والممثل الرسمي: عنصر «أكاديمية المهارات السعودية» بعد «التدريب والتقييم» يفتح الأكاديمية */
  if (typeof PORTAL !== 'undefined' && Array.isArray(PORTAL) && !PORTAL.some(x => x[0] === 'academy')) {
    const i = PORTAL.findIndex(x => x[0] === 'training'); PORTAL.splice(i < 0 ? PORTAL.length : i + 1, 0, ['academy', LABEL_AR, 'Saudi Skills Academy']);
  }
  /* الإدارة التنفيذية: لوحة كل مهارة لها أكاديمية */
  if (typeof vwPage === 'function') {
    const _vw = vwPage;
    vwPage = function () {
      /* مدير الورشة ومن لا يملك «الرئيسية» لا تظهر له لوحات الأكاديمية */
      if (typeof window.SS_SCOPE === 'function' && !window.SS_SCOPE('kpi')) return _vw();
      const L = mySkills().length ? mySkills() : SK; const many = L.length > 1;
      return L.map(sk => (many ? `<h3 style="margin:14px 0 0">${LB()} · ${T('المهارة', 'Skill')} ${esc(sk)} · ${esc(NM(sk))}</h3>` : '') + frame(sk, H.exec, 'acadExec' + sk)).join('') + _vw();
    };
  }
  window.addEventListener('message', e => {
    if (e.origin !== location.origin || !e.data || typeof e.data.acadH !== 'number') return;
    document.querySelectorAll('iframe.acad-frame').forEach(f => { if (f.contentWindow === e.source) f.style.height = Math.max(400, e.data.acadH + 8) + 'px'; });
  });
})();
