/* Saudi Skills — accounts layer on top of the existing portal screens.
   Login, forced password change, role routing, and the administrator's "Users & roles" page.
   Loaded after the portal script; it only overrides global functions. */
(function () {
  const A = window.SS_AUTH, sb = window.SB;
  const P = () => A.profile;
  const role = () => (A.ok() ? P().role : null);
  const PVU = () => (A.ok() && P().role === 'admin' && state.asUser) ? state.asUser : null;
  const PRF = () => PVU() || P();
  /* round 49: the OD, expert and competitor previews of «معاينة مؤقتة» are read-only like the other previews */
  const PVX = () => !!(A.ok() && P().role === 'admin' && (state.asOD || state.asExpert || state.asComp));
  /* round 57: the Official Delegate's «معاينة مؤقتة» (the TD's bar): while a preview is on, the page reads his profile as the TD's
     (A.profile with role admin) so every screen shows as for the TD; nothing is written (here and in sb-shim.js); the server keeps his own permissions */
  const ODP = { on: false, real: null };
  window.SS_PVRO = () => ODP.on;
  const odReal = () => !!(A.ok() && (ODP.on ? ODP.real : P()).role === 'od');
  const ROLE_L = { admin: ['مدير النظام', 'Administrator'], od: ['الممثل الرسمي', 'Official Delegate'], expert: ['خبير', 'Expert'], competitor: ['متسابق', 'Competitor'], viewer: ['الإدارة التنفيذية', 'Executive management'], assoc: ['خبير إضافي', 'Additional expert'] };
  window.SS_ROLE = () => (A.ok() ? P().role : null);
  window.SS_SCOPE = sc => !A.ok() || P().role !== 'viewer' || (P().scopes || ['kpi', 'comps']).includes(sc);
  window.SS_MYSCOPES = () => (A.ok() && P().role === 'viewer' ? (P().scopes || ['kpi', 'comps']) : []);
  const rl = r => (ROLE_L[r] ? tx(ROLE_L[r][0], ROLE_L[r][1]) : r);
  const TEMP_H = 72;
  const tempExpired = () => P() && P().must_change && (Date.now() - new Date(P().temp_set_at).getTime()) / 36e5 > TEMP_H;
  let recovery = false; try { recovery = sessionStorage.getItem('ss_recovery') === '1'; } catch (e) {}
  if (/type=recovery/.test(location.hash)) { recovery = true; try { sessionStorage.setItem('ss_recovery', '1'); } catch (e) {} }

  /* former / not-approved experts kept for the record */
  if (Array.isArray(EXP_STATUS) && !EXP_STATUS.some(x => x[0] === 'inactive')) EXP_STATUS.push(['inactive', 'غير نشط', 'Inactive', 'b-red']);

  /* file viewer: files stored in the private bucket are opened through a short-lived signed link */
  const sbPath = u => (typeof u === 'string' && u.indexOf('#sbfile:') === 0) ? decodeURIComponent(u.slice(8)) : null;
  async function sbSigned(u) { return window.SS_SIGNED(sbPath(u)); }
  const _fileView = fileView;
  fileView = function (fid, key) {
    _fileView(fid, key);
    const f = filesList().find(x => x.id === fid); const u = f && f.file && f.file.url; if (!sbPath(u)) return;
    const el = document.querySelector('#fv iframe, #fv .fv-b img'); if (el) el.removeAttribute('src');
    sbSigned(u).then(s => { const e2 = document.querySelector('#fv iframe, #fv .fv-b img'); if (!e2) return; if (s) e2.src = s; else e2.outerHTML = '<div style="padding:30px;text-align:center" class="stat-l">' + tx('تعذّر فتح الملف. قد لا تكون لديك صلاحية الاطلاع عليه.', 'Could not open the file.') + '</div>'; });
  };
  const _fileDl = fileDl;
  fileDl = async function (fid) {
    const f = filesList().find(x => x.id === fid); const u = f && f.file && f.file.url; if (!sbPath(u)) return _fileDl(fid);
    const s = await sbSigned(u); if (!s) { toast(tx('تعذّر تنزيل الملف.', 'Download failed.')); return; }
    try { const r = await fetch(s); await saveFile(f.file.name || f.title, await r.blob()); } catch (e) { window.open(s, '_blank'); }
  };

  /* ---------- identity mapping for existing screens ---------- */
  ROLE.admin = false;
  A.whenReady.then(() => { try { if (sessionStorage.getItem('ss_gone')) { sessionStorage.removeItem('ss_gone'); setTimeout(() => toast(tx('البريد أو الرقم السري غير صحيح.', 'Incorrect email or password.')), 300); } } catch (e) {} });
  A.whenReady.then(() => { ROLE.known = true; if (A.session) ROLE.email = A.session.user.email; ROLE.admin = role() === 'admin' || role() === 'od'; if (role() === 'od') ROLE.odOnly = true; scheduleRender(); });

  const _viewerSkills = viewerSkills;
  viewerSkills = function () { if (role() === 'expert') return (P().skills || []).slice(); if (role() === 'admin' || role() === 'od') return _viewerSkills(); return []; };
  isODUser = function () { return role() === 'od'; };
  if (typeof meComp === 'function') meComp = function () { if (role() === 'competitor') { const c = Store.get('competitors', P().cid) || null; return c && c.status === 'past' ? null : c; }   /* round 47: a past participant has no competition screens */ if (ROLE.admin && state.asComp) return Store.get('competitors', state.asComp); const q = state.track || {}; return q.done ? trackFind(q.email, q.last4) : null; };

  /* public "track my application" goes through a database function (visitors cannot list competitors) */
  const TC = {};
  trackFind = function (email, last4) {
    email = (email || '').trim().toLowerCase(); last4 = (last4 || '').trim(); if (!email || !/^\d{4}$/.test(last4)) return null;
    const k = email + '|' + last4; if (k in TC) return TC[k];
    TC[k] = null; window.SS_TRACK(email, last4).then(r => { TC[k] = r && r.status !== 'past' ? r : null; scheduleRender(); });
    return null;
  };

  /* ---------- screens ---------- */
  const box = inner => `<section class="blk"><div class="wrap" style="max-width:460px"><div class="card" style="padding:28px 26px">${inner}</div></div></section>`;
  function loginScreen() {
    return box(`<h2 class="t" style="margin:0 0 6px">${tx('الدخول', 'Sign in')}</h2><p class="stat-l" style="margin:0 0 16px">${tx('للخبراء والمتسابقين المعتمدين وفريق الأمانة العامة.', 'For approved experts, competitors and the secretariat team.')}</p>
      <form onsubmit="return ssLogin(event)" class="form" style="grid-template-columns:1fr">
        ${fld(tx('البريد الإلكتروني', 'Email'), '<input id="ss-em" type="email" dir="ltr" autocomplete="username" required>', { full: 1 })}
        ${fld(tx('الرقم السري', 'Password'), '<input id="ss-pw" type="password" dir="ltr" autocomplete="current-password" required>', { full: 1 })}
        <button class="btn" id="ss-go" type="submit" style="width:100%">${tx('دخول', 'Sign in')}</button>
      </form>
      <p style="margin:14px 0 0;text-align:center"><a href="#" onclick="return ssForgot()">${tx('نسيت كلمة المرور؟', 'Forgot your password?')}</a></p>
      <p class="stat-l" style="margin:14px 0 0;text-align:center">${tx('للمتقدمين قبل تفعيل الحساب:', 'Applicants before activation:')} <a href="#track">${tx('متابعة الطلب', 'Track an application')}</a></p>`);
  }
  function changeScreen() {
    if (tempExpired() && !recovery) return box(`<h2 class="t" style="margin:0 0 8px">${tx('انتهت صلاحية الرقم السري الأولي', 'Your initial password has expired')}</h2><p>${tx('تواصل مع مدير النظام لإعادة تعيينه، أو استخدم «نسيت كلمة المرور؟» في صفحة الدخول.', 'Ask the administrator to reset it, or use "Forgot your password?".')}</p><div class="toolbar" style="margin-top:12px"><button class="btn sec" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button></div>`);
    return box(`<h2 class="t" style="margin:0 0 6px">${tx('غيّر رقمك السري', 'Change your password')}</h2><p class="stat-l" style="margin:0 0 16px">${tx('مطلوب قبل استخدام البوابة. 8 أحرف على الأقل، وفيه حرف ورقم ورمز.', 'Required before using the portal. At least 8 characters with a letter, a number and a symbol.')}</p>
      <form onsubmit="return ssChange(event)" class="form" style="grid-template-columns:1fr">
        ${fld(tx('الرقم السري الجديد', 'New password'), '<input id="ss-n1" type="password" dir="ltr" autocomplete="new-password" required>', { full: 1 })}
        ${fld(tx('تأكيد الرقم السري', 'Confirm password'), '<input id="ss-n2" type="password" dir="ltr" autocomplete="new-password" required>', { full: 1 })}
        <button class="btn" id="ss-cg" type="submit" style="width:100%">${tx('حفظ ومتابعة', 'Save and continue')}</button>
      </form><p style="margin:12px 0 0;text-align:center"><a href="#" onclick="ssLogout();return false">${tx('خروج', 'Sign out')}</a></p>`);
  }
  const disabledScreen = () => box(`<h2 class="t" style="margin:0 0 8px">${tx('الحساب غير مفعّل', 'Account disabled')}</h2><p>${tx('تواصل مع مدير النظام.', 'Please contact the administrator.')}</p><button class="btn sec" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button>`);
  const noProfileScreen = () => box(`<h2 class="t" style="margin:0 0 8px">${tx('لا توجد صلاحية لهذا الحساب', 'No access for this account')}</h2><p>${tx('لم يُسند لهذا البريد دور في البوابة. تواصل مع مدير النظام.', 'No role is assigned to this email. Please contact the administrator.')}</p><button class="btn sec" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button>`);
  const loadingScreen = () => box(`<p style="text-align:center;margin:0">${tx('جارٍ التحقق…', 'Checking…')}</p>`);

  window.ssLogin = async function (ev) {
    ev.preventDefault(); const b = document.getElementById('ss-go'); b.disabled = true;
    const email = document.getElementById('ss-em').value.trim(), pw = document.getElementById('ss-pw').value;
    const { error } = await sb.auth.signInWithPassword({ email, password: pw });
    b.disabled = false;
    if (error) { toast(/rate|too many/i.test(error.message) ? tx('محاولات كثيرة. انتظر قليلاً ثم حاول.', 'Too many attempts. Please wait and try again.') : tx('البريد أو الرقم السري غير صحيح.', 'Incorrect email or password.')); return false; }
    return false; /* page reloads on sign-in */
  };
  window.ssForgot = function () {
    modal(tx('نسيت كلمة المرور', 'Forgot your password'), fld(tx('البريد الإلكتروني', 'Email'), '<input id="ss-fe" type="email" dir="ltr" autocomplete="username">', { full: 1 }), `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" id="ss-fg" onclick="ssForgotGo()">${tx('إرسال الرابط', 'Send link')}</button>`);
    return false;
  };
  /* The answer is the same whatever the address is, so the page never tells who has an account. */
  window.ssForgotGo = async function () {
    const em = (document.getElementById('ss-fe').value || '').trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(em)) { toast(tx('اكتب بريداً إلكترونياً صحيحاً.', 'Enter a valid email address.')); return; }
    const b = document.getElementById('ss-fg'); if (b) b.disabled = true;
    try { await sb.rpc('forgot_password', { p_email: em }); } catch (e) {}
    modal(tx('نسيت كلمة المرور', 'Forgot your password'), `<p style="margin:0">${tx('إن كان هذا البريد مسجلاً ومفعّلاً، ستصلك رسالة فيها رابط لتعيين كلمة مرور جديدة.', 'If this email is registered and active, you will receive a message with a link to set a new password.')}</p>`, `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  /* ---------- set a new password from the e-mailed link (#reset-<token>) ---------- */
  const RST = { tok: '', st: 'none' };
  function resetScreen() {
    const back = `<p style="margin:14px 0 0;text-align:center"><a href="#login">${tx('صفحة الدخول', 'Sign-in page')}</a></p>`;
    if (RST.st === 'checking') return loadingScreen();
    if (RST.st === 'done') return box(`<h2 class="t" style="margin:0 0 8px">${tx('تم تغيير كلمة المرور', 'Password changed')}</h2><p style="margin:0 0 14px">${tx('ادخل الآن بكلمة المرور الجديدة.', 'Sign in now with the new password.')}</p><a class="btn" href="#login" style="width:100%;text-align:center">${tx('الدخول', 'Sign in')}</a>`);
    if (RST.st !== 'valid') return box(`<h2 class="t" style="margin:0 0 8px">${tx('الرابط غير صالح', 'This link is not valid')}</h2><p style="margin:0">${tx('انتهت صلاحية الرابط أو سبق استخدامه. اطلب رابطاً جديداً من «نسيت كلمة المرور؟» في صفحة الدخول.', 'The link has expired or has already been used. Request a new one via "Forgot your password?" on the sign-in page.')}</p>${back}`);
    return box(`<h2 class="t" style="margin:0 0 6px">${tx('تعيين كلمة مرور جديدة', 'Set a new password')}</h2><p class="stat-l" style="margin:0 0 16px">${tx('8 أحرف على الأقل، وفيها حرف ورقم ورمز.', 'At least 8 characters with a letter, a number and a symbol.')}</p>
      <form onsubmit="return ssReset(event)" class="form" style="grid-template-columns:1fr">
        ${fld(tx('كلمة المرور الجديدة', 'New password'), '<input id="ss-r1" type="password" dir="ltr" autocomplete="new-password" required>', { full: 1 })}
        ${fld(tx('تأكيد كلمة المرور', 'Confirm password'), '<input id="ss-r2" type="password" dir="ltr" autocomplete="new-password" required>', { full: 1 })}
        <button class="btn" id="ss-rg" type="submit" style="width:100%">${tx('حفظ', 'Save')}</button>
      </form>${back}`);
  }
  function resetRoute(r) {
    const tok = r.slice(6);
    try { if (sessionStorage.getItem('ss_rst_done')) { sessionStorage.removeItem('ss_rst_done'); RST.st = 'done'; } } catch (e) {}
    if (/^[0-9a-f]{64}$/.test(tok) && tok !== RST.tok) {
      RST.tok = tok; RST.st = 'checking';
      try { history.replaceState(null, '', location.pathname + location.search + '#reset'); } catch (e) {}   /* keep the link out of the address bar and history */
      (async () => { let v = 'invalid'; try { const q = await sb.rpc('reset_password', { p_token: tok }); if (!q.error) v = q.data; } catch (e) {} RST.st = v === 'valid' ? 'valid' : 'invalid'; if (route().startsWith('reset')) render(); })();
    } else if (tok && tok !== RST.tok) { RST.tok = ''; RST.st = 'invalid'; }
    else if (!RST.tok && RST.st !== 'done') RST.st = 'invalid';
    return shell(resetScreen());
  }
  window.ssReset = async function (ev) {
    ev.preventDefault(); const n1 = document.getElementById('ss-r1').value, n2 = document.getElementById('ss-r2').value;
    if (n1 !== n2) { toast(tx('الكلمتان غير متطابقتين.', 'Passwords do not match.')); return false; }
    if (!(n1.length >= 8 && /[A-Za-z]/.test(n1) && /\d/.test(n1) && /[^A-Za-z0-9]/.test(n1))) { toast(tx('8 أحرف على الأقل، وفيها حرف ورقم ورمز.', 'At least 8 characters with a letter, a number and a symbol.')); return false; }
    const b = document.getElementById('ss-rg'); b.disabled = true;
    let v = 'error'; try { const q = await sb.rpc('reset_password', { p_token: RST.tok, p_new: n1 }); if (!q.error) v = q.data; } catch (e) {}
    b.disabled = false;
    if (v === 'weak') { toast(tx('كلمة المرور ضعيفة.', 'Weak password.')); return false; }
    if (v === 'error') { toast(tx('تعذّر الحفظ. حاول مرة أخرى.', 'Could not save. Please try again.')); return false; }
    RST.tok = '';
    if (v !== 'ok') { RST.st = 'invalid'; render(); return false; }
    RST.st = 'done';
    if (A.session) {   /* another account was open in this browser: close it, then show the result */
      try { sessionStorage.setItem('ss_rst_done', '1'); } catch (e) {}
      try { await sb.auth.signOut({ scope: 'local' }); } catch (e) {}
      location.reload(); return false;
    }
    render(); return false;
  };
  window.ssChange = async function (ev) {
    ev.preventDefault(); const n1 = document.getElementById('ss-n1').value, n2 = document.getElementById('ss-n2').value;
    if (n1 !== n2) { toast(tx('الرقمان غير متطابقين.', 'Passwords do not match.')); return false; }
    if (!(n1.length >= 8 && /[A-Za-z]/.test(n1) && /\d/.test(n1) && /[^A-Za-z0-9]/.test(n1))) { toast(tx('8 أحرف على الأقل، وفيه حرف ورقم ورمز.', 'At least 8 characters with a letter, a number and a symbol.')); return false; }
    const b = document.getElementById('ss-cg'); b.disabled = true;
    const rr = await sb.rpc('change_my_password', { p_new: n1 }); b.disabled = false;
    const code = rr.error ? (rr.error.message || 'rpc') : rr.data;
    const r = { ok: code === 'ok', status: 0, body: { error: code } };
    if (!r.ok) { const m = { weak: tx('الرقم ضعيف.', 'Weak password.'), same_as_initial: tx('اختر رقماً مختلفاً عن الرقم الأولي.', 'Choose a password different from the initial one.'), temp_expired: tx('انتهت صلاحية الرقم الأولي.', 'The initial password has expired.') }[r.body.error]; toast(m || (tx('تعذّر الحفظ', 'Could not save') + ' (' + (r.body.error || r.status) + (r.body.step ? '/' + r.body.step : '') + (r.body.status ? '/' + r.body.status : '') + ')')); return false; }
    try { sessionStorage.removeItem('ss_recovery'); } catch (e) {}
    location.hash = '#portal'; location.reload(); return false;
  };
  window.ssLogout = async function () { try { sessionStorage.removeItem('ss_recovery'); } catch (e) {} await sb.auth.signOut(); location.hash = '#home'; location.reload(); };

  /* ---------- route guard ---------- */
  const guarded = r => r === 'login' || r.startsWith('portal') || r === 'me' || r.startsWith('me-');
  /* ---------- stand-alone pages for the poster QR codes: ?p=register and ?p=skills ----------
     Only the registration form, or only the skills, with no header, footer or links into the site. */
  const KIOSK = (() => { const p = new URLSearchParams(location.search).get('p'); return p === 'register' ? 'reg' : p === 'skills' ? 'skills' : null; })();
  const kioskOk = r => KIOSK === 'reg' ? r === 'register' : (r === 'skills' || r.startsWith('skill-') || r === 'register');
  function kioskClean() {
    document.body.classList.add('ss-kiosk');
    $('#hdr').innerHTML = ''; $('#ftr').innerHTML = '';
    document.querySelectorAll('#app a[href^="#"]').forEach(a => {
      const t = (a.getAttribute('href') || '').slice(1);
      if (t && kioskOk(t)) return;
      const blk = a.closest('p,li') ; if (blk && blk.querySelectorAll('a').length === 1 && blk.textContent.trim().length < 140) blk.remove(); else a.remove();
    });
    if (KIOSK === 'skills' && route() === 'register' && !document.getElementById('ss-kback')) {
      const b = document.createElement('p'); b.id = 'ss-kback'; b.style.cssText = 'max-width:1100px;margin:14px auto 0;padding:0 18px';
      b.innerHTML = '<a href="#skills" class="btn sec sm">' + tx('→ استعراض المهارات', '← Browse the skills') + '</a>'; $('#app').prepend(b);
    }
  }
  if (KIOSK) { const st = document.createElement('style'); st.textContent = 'body.ss-kiosk #hdr,body.ss-kiosk #ftr,body.ss-kiosk .pvbar{display:none!important}body.ss-kiosk #app{padding-top:8px}'; document.head.appendChild(st); }

  /* The "current expert per skill" table used by the equipment template and the bills of quantities was a fixed
     list in the page; it now follows the approved experts in the database (profile name first), on every render. */
  function syncCurExperts() {
    try {
      if (typeof CUR_EXPERTS !== 'object' || !Store.loaded || !Store.loaded.experts) return;
      const ap = Store.list('experts').filter(x => x.status === 'approved' && x.skill); if (!ap.length && role() !== 'admin' && role() !== 'od') return;
      Object.keys(CUR_EXPERTS).forEach(k => { delete CUR_EXPERTS[k]; });
      ap.forEach(e => { const pr = Store.get('flow', 'xprof__' + e.skill); const nm = (pr && pr.nameAr) || e.nameAr || e.nameEn || ''; if (nm && !CUR_EXPERTS[e.skill]) CUR_EXPERTS[e.skill] = nm; });
    } catch (e) {}
  }
  const _render = render;
  render = function () {
    syncCurExperts();
    if (KIOSK) {
      const r0 = route();
      if (!kioskOk(r0)) { location.replace(location.pathname + location.search + (KIOSK === 'reg' ? '#register' : '#skills')); return; }
      _render(); kioskClean(); return;
    }
    let r = route();
    if (/access_token|type=recovery/.test(r)) { r = 'login'; }
    if (r === 'reset' || r.startsWith('reset-')) return resetRoute(r);
    if (!guarded(r)) return _render();
    if (!A.ready) return shell(loadingScreen());
    if (!A.session) return shell(loginScreen());
    if (!P()) return shell(noProfileScreen());
    if (!P().active) return shell(disabledScreen());
    if (P().must_change || recovery) return shell(changeScreen());
    const ro = PVU() ? PVU().role : P().role;
    if ((ro === 'expert' || ro === 'assoc' || ro === 'competitor') && typeof offGate === 'function') { const g = offGate(ro, P()); if (g) return shell(g); }
    /* executive management: one read-only page (skill assessment, the skill view and the competitor card) */
    const gSub = r.startsWith('portal-') ? r.slice(7) : '';
    if (ro === 'viewer' || ro === 'assoc') {
      const home = ro === 'viewer' ? 'view' : 'assoc';
      if (r !== 'portal-' + home && !grSubs().includes(gSub)) { location.hash = '#portal-' + home; return; }
      if (ro === 'viewer' && !PRF().info_done) { grElevate(''); return shell(`<section class="blk"><div class="wrap" style="max-width:640px"><div class="ph"><div><h2>${tx('أكمل بياناتك', 'Complete your details')}</h2></div></div><div class="card"><div class="form">
        ${fld(tx('الاسم', 'Name'), `<input id="mi-n" value="${esc(P().name || '')}">`, { req: 1, full: 1 })}${fld(tx('رقم الجوال', 'Mobile'), `<input id="mi-p" dir="ltr" placeholder="05XXXXXXXX" value="${esc(P().phone || '')}">`, { req: 1 })}${fld(tx('الجهة', 'Organisation'), `<input id="mi-o" value="${esc(P().org || '')}">`, { req: 1 })}
        ${fld(tx('البريد الإلكتروني', 'Email'), `<input dir="ltr" disabled value="${esc(P().email || '')}">`, { full: 1 })}</div><button class="btn" id="mi-go" style="margin-top:12px" onclick="ssMyInfo()">${tx('حفظ', 'Save')}</button></div></div></section>`); }
      return grRoute(ro, home, gSub);
    }
    if (r === 'login') { location.hash = ro === 'competitor' ? '#me-home' : '#portal'; return; }
    if (ro === 'competitor' && r.startsWith('portal')) { location.hash = '#me-home'; return; }
    if (ro !== 'competitor' && (r === 'me' || r.startsWith('me-')) && !(ROLE.admin && state.asComp)) { location.hash = '#portal'; return; }
    if (ro === 'expert' && r.startsWith('portal')) { const sub = r.split('-')[1] || ''; /* equipment template and bills of quantities open to the expert only while preparation is delegated for his skill */
      const prepOk = (sub === 'req' || sub === 'equipment') && typeof prepVisible === 'function' && (() => { try { const sk = viewerSkills(); const n = state.flowSkill && sk.includes(state.flowSkill) ? state.flowSkill : sk[0]; return !!n && prepVisible(n); } catch (e) { return false; } })();
      if (!X_PAGES.includes(sub) && !prepOk) { location.hash = '#portal-xhome'; return; } }
    return _render();
  };
  /* round 35 / 42: screens granted to the administrative user and the additional expert — the TD's own screens,
     «بدون صلاحية» to view, «بصلاحية مثلي» with the TD's buttons where every change becomes a request the TD approves */
  const GR_SCREENS = [['overview', 'الرئيسية', 'Home'], ['experts', 'الخبراء', 'Experts'], ['competitors', 'المتسابقون', 'Competitors'], ['academy', 'أكاديمية المهارات السعودية', 'Saudi Skills Academy'],
    ['national', 'المسابقة الوطنية', 'National competition'], ['parts', 'المشاركات', 'Participations'], ['files', 'الملفات المهمة', 'Important files'], ['equip', 'التجهيزات المسندة', 'Assigned equipment']];
  const GR_GEN = ['overview', 'national', 'parts', 'files'];
  const grG = () => (PRF() && PRF().grants) || {};
  function grSubs() { const g = grG(); return GR_SCREENS.map(x => x[0]).filter(k => g[k] === 'view' || g[k] === 'edit'); }
  window.grSkList = function () { if (typeof isAdminView === 'function' && isAdminView() && !ROLE.grSub) return allSk(); const p = PRF() || {}; if (p.role === 'expert') return allSk().filter(s => (p.skills || []).includes(s.n)); const g = p.gskills || []; return g.length ? allSk().filter(s => g.includes(s.n)) : allSk(); };
  /* the TD's screens render as the Official Delegate sees them (no deletions); writes are caught below */
  function grElevate(sub) {
    if (GR_GEN.includes(sub)) { ROLE.admin = true; ROLE.odOnly = true; ROLE.grSub = sub; ROLE.grEdit = grG()[sub] === 'edit'; state.asExpert = false; state.asOD = false; }
    else { const was = ROLE.grSub; ROLE.grSub = null; ROLE.grEdit = false; if (PVU()) { ROLE.admin = false; ROLE.odOnly = false; } else if (was) { ROLE.admin = role() === 'admin' || role() === 'od'; ROLE.odOnly = role() === 'od'; } }
  }
  const grBody = sub => { const f = { overview: () => typeof hmHome === 'function' ? admHead(tx('الرئيسية', 'Home'), tx('مرحباً، ', 'Welcome, ') + esc(PRF().name || '') + '.') + hmHome(true) : '', competitors: () => typeof pCompetitors === 'function' ? pCompetitors() : '', experts: () => typeof pExperts === 'function' ? pExperts() : '',
    academy: () => typeof window.acadFrames === 'function' ? `<div class="ph"><div><h2>${tx('أكاديمية المهارات السعودية', 'Saudi Skills Academy')}</h2></div></div>` + window.acadFrames((PRF().gskills || []).length ? PRF().gskills : null) : '',
    national: () => typeof ADM_PAGES === 'object' && ADM_PAGES.national ? ADM_PAGES.national() : '', parts: () => typeof ADM_PAGES === 'object' && ADM_PAGES.parts ? ADM_PAGES.parts() : '', files: () => typeof ADM_PAGES === 'object' && ADM_PAGES.files ? ADM_PAGES.files() : '', equip: () => typeof eqPage === 'function' ? `<div class="ph"><div><h2>${tx('التجهيزات المسندة', 'Assigned equipment')}</h2></div></div>` + eqPage() : '' }[sub]; try { return f ? f() : ''; } catch (e) { return `<div class="card"><p class="stat-l">${tx('تعذّر عرض الشاشة.', 'The screen could not be shown.')}</p></div>`; } };
  function grRoute(ro, home, gSub) {
    const subs = grSubs(), eq = ro === 'viewer' && (PRF().scopes || []).includes('equip');
    /* home: the administrative user's «الرئيسية» when granted, else his assigned equipment; the additional expert keeps his own page */
    const homeKind = ro === 'assoc' ? 'assoc' : subs.includes('overview') ? 'overview' : eq ? 'equip' : '';
    if (gSub === home && !homeKind) { if (subs.length) { location.hash = '#portal-' + subs[0]; return; } grElevate(''); return shell(`<section class="blk"><div class="wrap"><div class="card"><p class="stat-l">${tx('لم تُمنح أي شاشة بعد.', 'No screen has been granted yet.')}</p></div></div></section>`); }
    if (gSub === home && homeKind === 'overview') gSub = 'overview';
    grElevate(gSub === home ? '' : gSub);
    const homeLabel = homeKind === 'assoc' ? tx('صفحتي', 'My page') : homeKind === 'equip' ? tx('التجهيزات المسندة', 'Assigned equipment') : tx('الرئيسية', 'Home');
    const items = (homeKind ? [[home, homeLabel, gSub === home || (homeKind === 'overview' && gSub === 'overview')]] : [])
      .concat(GR_SCREENS.filter(x => subs.includes(x[0]) && !(homeKind === 'overview' && x[0] === 'overview') && !(homeKind === 'equip' && x[0] === 'equip')).map(x => [x[0], tx(x[1], x[2]), gSub === x[0]]));
    let body;
    if (gSub === home) body = homeKind === 'assoc' ? (typeof assocPage === 'function' ? assocPage() : '') : (typeof eqPage === 'function' ? `<div class="ph"><div><h2>${tx('التجهيزات المسندة', 'Assigned equipment')}</h2></div></div>` + eqPage() : '');
    else body = grBody(gSub);
    const lvl = grG()[gSub], gen = GR_GEN.includes(gSub);
    const note = '';
    shell(`<div class="wrap portal"><aside class="side">${items.map(x => `<a href="#portal-${x[0]}" class="${x[2] ? 'on' : ''}">${esc(x[1])}</a>`).join('')}</aside><main class="${gen && lvl !== 'edit' ? 'gr-ro' : ''}">${note}${grBar()}${body}</main></div>`);
    if (gen && lvl !== 'edit') grRO();
  }
  /* «بدون صلاحية»: the TD's screen without its action buttons and inputs */
  const RO_RE = /حفظ|اعتماد|اعتمد|حذف|إضافة|أضف|\+|إرسال|أرسل|رفع|تعديل|إسناد|سحب|استبعاد|توقيع|إنشاء|استيراد|فتح التعبئة|إلغاء|إعادة|نسخ|تصدير|تحديث|نشر|×|✓|✗/;
  function grRO() {
    const m = document.querySelector('main.gr-ro'); if (!m) return;
    m.querySelectorAll('button, .btn').forEach(b => { if (b.closest('.xs-tabs, .tabs')) return; if (RO_RE.test((b.textContent || '').trim() || b.title || '')) b.style.display = 'none'; });
    m.querySelectorAll('input, textarea, select').forEach(x => { if (x.closest('.xs-tabs, .tabs') || (x.tagName === 'SELECT' && x.closest('.toolbar')) || /^(search)$/.test(x.type) || /(^|-)q$|search|flt|filter/i.test(x.id || '')) return; if (x.tagName === 'SELECT' && /render\(\)/.test(x.getAttribute('onchange') || '') && !/Set|put|save/i.test(x.getAttribute('onchange') || '')) return; x.disabled = true; });
  }
  /* «بصلاحية مثلي»: writes from the granted screen are collected here and sent as requests; nothing reaches the database */
  const GQ = new Map();
  function grBar() {
    if (!GQ.size) return '';
    return `<div class="card" style="border:2px solid var(--gold,#c9a227);margin-bottom:12px;display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap"><span><b>${tx('تعديلات بانتظار الإرسال للاعتماد', 'Changes waiting to be sent for approval')}: ${GQ.size}</b></span><span style="display:flex;gap:8px"><button class="btn sec" onclick="grDiscard()">${tx('تجاهل', 'Discard')}</button><button class="btn" id="gq-go" onclick="grSend()">${tx('إرسال للاعتماد', 'Send for approval')}</button></span></div>`;
  }
  const _sPut = Store.put.bind(Store), _sDel = Store.del.bind(Store);
  Store.put = async function (c, id, obj) {
    if (PVU() || PVX() || ODP.on) { if (c === 'audit') return id; toast(tx('معاينة فقط', 'Preview only')); throw new Error('preview'); }
    if (!ROLE.grSub) return _sPut(c, id, obj);
    if (c === 'audit') return id; /* the TD's approval writes the audit line */
    if (!ROLE.grEdit) { toast(tx('صلاحيتك للاطلاع فقط.', 'You have view-only access.')); throw new Error('view_only'); }
    const body = Object.assign({}, obj); delete body.id; body.updatedAt = new Date().toISOString(); if (!body.createdAt) body.createdAt = body.updatedAt;
    const L = Store.data[c] = Store.data[c] || []; const i = L.findIndex(x => x.id === id); const rec = Object.assign({ id }, body); if (i >= 0) L[i] = rec; else L.push(rec);
    GQ.set(c + '|' + id, { screen: ROLE.grSub, col: c, id, data: body }); scheduleRender(); return id;
  };
  Store.del = async function (c, id) {
    if (PVU() || PVX() || ODP.on) { toast(tx('معاينة فقط', 'Preview only')); throw new Error('preview'); }
    if (!ROLE.grSub) return _sDel(c, id);
    toast(tx('الحذف لمدير النظام فقط.', 'Deletion is for the administrator only.')); throw new Error('forbidden');
  };
  /* round 49: calls that write are refused in the previews too (reads go through) */
  const PV_WRITE_RPC = ['assoc_save', 'assoc_sync', 'editreq_mark', 'editreq_submit', 'equip_mark', 'equip_note', 'equip_save', 'part_pick', 'part_rm', 'trlist_exclude_rest', 'ws_checkin', 'ws_code', 'ws_invite'];
  if (typeof window.SS_RPC === 'function') { const _rpcPv = window.SS_RPC; window.SS_RPC = async function (name, args) { if ((PVU() || PVX()) && PV_WRITE_RPC.includes(name)) { toast(tx('معاينة فقط', 'Preview only')); return { error: { message: 'preview' } }; } return _rpcPv(name, args); }; }
  window.grDiscard = function () { GQ.clear(); location.reload(); };
  window.grSend = async function () {
    const b = document.getElementById('gq-go'); if (b) b.disabled = true; let ok = 0; const bad = [];
    for (const q of GQ.values()) {
      const r = await sb.rpc('editreq_doc', { p: { screen: q.screen, col: q.col, id: q.id, data: q.data } }); const e = r.error ? 'error' : (r.data || {}).error;
      if (e && e !== 'no_change') bad.push(e); else ok++;
    }
    GQ.clear();
    const msg = { target: tx('بعض التعديلات لا تُرسل بطلب', 'Some changes cannot be requested'), too_many: tx('لديك طلبات كثيرة بانتظار الاعتماد', 'Too many pending requests'), forbidden: tx('غير مصرّح', 'Not allowed'), patch: tx('التعديل كبير جداً', 'Change too large') };
    try { sessionStorage.setItem('ss_grmsg', bad.length ? (msg[bad[0]] || tx('تعذّر إرسال بعض التعديلات', 'Some changes could not be sent')) + ` (${bad.length})` : tx('أُرسلت التعديلات إلى الممثل الفني لاعتمادها', 'Sent to the Technical Delegate for approval')); } catch (e) {}
    location.reload();
  };
  try { const m = sessionStorage.getItem('ss_grmsg'); if (m) { sessionStorage.removeItem('ss_grmsg'); setTimeout(() => toast(m), 1500); } } catch (e) {}

  /* ===== معاينة كل الأدوار (مدير النظام فقط): قراءة فقط، دون حسابات تجريبية ===== */
  const PVA = { list: null, busy: false };
  const pvAccounts = () => { if (!PVA.list && !PVA.busy && role() === 'admin') { PVA.busy = true; sb.rpc('account_list').then(r => { PVA.busy = false; PVA.list = Array.isArray(r.data) ? r.data : []; scheduleRender(); }); } return PVA.list || []; };
  const ALLG = v => ({ overview: v, experts: v, competitors: v, academy: 'view', national: v, parts: v, files: v });
  const pvOpts = m => { const L = pvAccounts().filter(u => m === 'assoc' ? u.role === 'assoc' : m === 'wm' ? u.role === 'viewer' && (u.scopes || []).includes('equip') : u.role === 'viewer' && !((u.scopes || []).length === 1 && (u.scopes || [])[0] === 'equip'));
    const wmIds = [...new Set(Store.list('boq').filter(d => d.asgKind === 'w' && d.asgId).map(d => d.asgId))];
    const sample = m === 'assoc' ? [{ id: 'pv-assoc', role: 'assoc', name: tx('خبير إضافي — كل الشاشات', 'Additional expert — all screens'), grants: ALLG('view'), gskills: [], scopes: [] }]
      : m === 'wm' ? (L.length ? [] : wmIds.slice(0, 1).map(id => ({ id, role: 'viewer', name: tx('مدير الورشة', 'Workshop Manager'), title: 'مدير الورشة', grants: { equip: 'view' }, scopes: ['equip'], gskills: [] })))
      : [{ id: 'pv-viewer', role: 'viewer', name: tx('مستخدم إداري — كل الشاشات', 'Administrative user — all screens'), title: tx('مستخدم إداري', 'Administrative user'), grants: ALLG('view'), gskills: [], scopes: ['kpi', 'comps', 'plan', 'files'] }];
    return L.map(u => ({ id: u.id, role: u.role, name: u.name || u.email, title: u.title || '', grants: u.grants || {}, gskills: u.gskills || [], scopes: u.scopes || [], email: u.email })).concat(sample); };
  const _pvBarRoles = pvBar;
  pvBar = function () {
    if (role() !== 'admin') return '';
    const u = PVU(), m = u ? u.pvm : '';
    const keep = ROLE.admin, keepOd = ROLE.odOnly; ROLE.admin = true; ROLE.odOnly = false; let h; try { h = _pvBarRoles(); } finally { ROLE.admin = keep; ROLE.odOnly = keepOd; }
    if (u) h = h.replace(/<button class="on" onclick="pvSet\('adm'\)">/, `<button class="" onclick="pvSet('adm')">`).replace(/<select onchange="pvSet\('(exp|comp)',this\.value\)">[\s\S]*?<\/select>/g, '');
    const comps = Store.list('competitors').filter(c => c.activated && (typeof activeC !== 'function' || activeC(c))).sort((a, b) => (a.skill || '').localeCompare(b.skill || ''));
    h = h.replace(/<select onchange="pvSet\('comp',this\.value\)">[\s\S]*?<\/select>|<span>[^<]*<\/span>(?=\s*<\/div><\/div>$)/, state.asComp ? (comps.length ? `<select onchange="pvSet('comp',this.value)">${comps.map(c => `<option value="${c.id}" ${state.asComp === c.id ? 'selected' : ''}>${esc(c.skill || '')} · ${esc(c.nameAr || c.id)}</option>`).join('')}</select>` : '') : '');
    const btn = (k, t) => `<button class="${m === k ? 'on' : ''}" onclick="pvSet('${k}')">${t}</button>` + (m === k ? `<select onchange="pvSet('${k}',this.value)">${pvOpts(k).map(o => `<option value="${o.id}" ${u && u.id === o.id ? 'selected' : ''}>${esc(o.name)}</option>`).join('')}</select>` : '');
    return h.replace(/<\/div><\/div>$/, btn('assoc', tx('خبير إضافي', 'Additional expert')) + btn('viewer', tx('مستخدم إداري', 'Administrative user')) + btn('wm', tx('مدير الورشة', 'Workshop Manager')) + '</div></div>');
  };
  const _pvSetRoles = pvSet;
  pvSet = function (m, v) {
    if (['assoc', 'viewer', 'wm'].includes(m)) {
      const L = pvOpts(m); const o = L.find(x => x.id === v) || (state.asUser && state.asUser.pvm === m && L.find(x => x.id === state.asUser.id)) || L[0];
      if (!o) { toast(tx('لا يوجد حساب بهذا الدور', 'No account with this role')); return; }
      state.asExpert = null; state.asComp = null; state.asOD = false; state.asUser = Object.assign({ info_done: true, active: true }, o, { pvm: m });
      if (typeof EQ === 'object') { EQ.list = null; EQ.open = null; EQ.draft = null; }
      location.hash = m === 'assoc' ? '#portal-assoc' : '#portal-view'; render(); return;
    }
    if (state.asUser) { state.asUser = null; ROLE.admin = true; ROLE.odOnly = false; ROLE.grSub = null; ROLE.grEdit = false; }
    if (m === 'comp') { const cs = Store.list('competitors').filter(c => c.activated && (typeof activeC !== 'function' || activeC(c))).sort((a, b) => (a.skill || '').localeCompare(b.skill || ''));
      state.asExpert = null; state.asOD = false; state.asComp = v || (cs.find(c => c.id === state.asComp) || cs[0] || {}).id || null;
      if (!state.asComp) { toast(tx('لا يوجد متسابق معتمد', 'No approved competitor')); return; } location.hash = '#me-home'; render(); return; }
    _pvSetRoles(m, v);
  };
  /* معاينة مدير الورشة: قوائمه المسندة من البيانات المحملة */
  if (typeof eqLoad === 'function') { const _eqLoadPv = eqLoad; eqLoad = async function () { const u = PVU(); if (!u) return _eqLoadPv();
    EQ.list = Store.list('boq').filter(d => d.asgKind === 'w' && d.asgId === u.id && ['open', 'submitted', 'approved'].includes(d.status || '')).map(d => { const pl = Store.get('plans', d.plan) || {}; const ct = (pl.cities || []).find(c => c.id === d.city) || {};
      return { key: d.id, n: d.n, status: d.status, direct: !d.xFilled, city: ct.name || '', plan: pl.name || '', exp: Store.list('experts').filter(e => e.skill === d.n && e.status === 'approved').map(e => ({ name: e.nameAr, phone: e.phone, email: e.email })), items: (d.items || []).map(x => { const y = Object.assign({}, x); delete y.price; return y; }) }; }); render(); }; }
  if (typeof window.SS_ASSOC === 'function') { const _saPv = window.SS_ASSOC; window.SS_ASSOC = () => { const u = PVU(); if (!u || u.role !== 'assoc') return _saPv(); return Store.list('experts').filter(e => u.email && (e.email || '').toLowerCase() === u.email.toLowerCase()); }; }
  function shell(inner) {
    document.documentElement.lang = L(); document.documentElement.dir = L() === 'ar' ? 'rtl' : 'ltr';
    $('#hdr').innerHTML = header(route()); $('#app').innerHTML = inner; $('#ftr').innerHTML = footer();
  }

  /* ---------- header: sign in / account / sign out ---------- */
  const _header = header;
  header = function (r) {
    let h = _header(r);
    const ro = role();
    // the management link is shown only to staff; competitors get "My account", visitors get "Sign in"
    h = h.replace(/<a([^>]*)href="#portal"([^>]*)>([^<]*)<\/a>/, (m, a1, a2) => ro === 'admin' || ro === 'od' || ro === 'expert' || ro === 'viewer' || ro === 'assoc' ? m : ro === 'competitor' ? `<a${a1}href="#me-home"${a2}>${tx('حسابي', 'My account')}</a>` : A.session ? '' : `<a${a1}href="#login"${a2}>${tx('الدخول', 'Sign in')}</a>`);   /* round 50: no «Sign in» beside «Sign out» */
    if (A.session) h = h.replace(/(<button class="menu-btn")/, `<span class="ss-user" style="display:flex;gap:8px;align-items:center;font-size:12.5px;color:#fff;margin-inline-start:12px;white-space:nowrap"><span style="color:#fff;opacity:.85" title="${esc(A.session.user.email)}">${ro ? esc(ro === 'viewer' && P().title ? P().title : rl(ro)) : ''}</span><button class="btn sec sm" type="button" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button></span>$1`);
    return h;
  };

  /* ---------- Permissions (administrator only) ---------- */
  state.ssU = { list: null, log: null, loading: false, sel: {}, q: '', fr: '', fs: '' };
  window.ssLoadUsers = () => loadUsers();   /* round 60: the expert file reads the accounts */
  async function loadUsers() {
    state.ssU.loading = true;
    const [u, l] = await Promise.all([sb.rpc('account_list'), role() === 'admin' ? sb.from('role_log').select('*').order('at', { ascending: false }).limit(80) : Promise.resolve({ data: [] })]);
    if (u.error) toast(tx('تعذّر تحميل المستخدمين', 'Could not load users') + ' (' + u.error.message + ')');
    state.ssU.list = Array.isArray(u.data) ? u.data : []; state.ssU.err = !!u.error; state.ssU.log = l.data || []; state.ssU.loading = false; scheduleRender();
  }
  const skOpts = (sel, multi, name) => `<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:6px 14px;max-height:240px;overflow:auto">${allSk().map(s => `<label style="display:flex!important;flex-direction:row!important;align-items:center;gap:8px;font-weight:400;font-size:13.5px;margin:0"><input style="width:16px;height:16px;flex:none" type="${multi ? 'checkbox' : 'radio'}" name="${name || 'ssk'}" value="${s.n}" ${sel.includes(s.n) ? 'checked' : ''}><span>${s.n} ${esc(skName(s))}</span></label>`).join('')}</div>`;
  const uStatus = u => !u.active ? 'off' : u.must_change ? ((Date.now() - new Date(u.temp_set_at).getTime()) / 36e5 > TEMP_H ? 'exp' : 'wait') : 'on';
  const ST_L = { on: ['نشط', 'Active', 'b-green'], wait: ['بانتظار تغيير كلمة المرور', 'Must change password', 'b-amber'], exp: ['انتهت الكلمة المؤقتة', 'Temporary password expired', 'b-red'], off: ['معطّل', 'Disabled', 'b-red'] };
  const stBadge = u => { const s = ST_L[uStatus(u)]; return `<span class="badge ${s[2]}">${tx(s[0], s[1])}</span>`; };
  const fmtDT = d => d ? esc(String(d).slice(0, 16).replace('T', ' ')) : '—';
  const WHY = { self: ['حسابك', 'your own account'], last_admin: ['آخر مدير نظام', 'last administrator'], no_skill: ['لا توجد مهارة', 'no skill'], no_record: ['لا يوجد طلب تسجيل بالبريد نفسه', 'no registration with this email'] };
  const filtered = () => {
    const S = state.ssU, q = (S.q || '').trim().toLowerCase();
    return (S.list || []).filter(u => (!S.fr || u.role === S.fr) &&
      (!q || (u.email || '').toLowerCase().includes(q) || (u.name || '').toLowerCase().includes(q) || (u.title || '').toLowerCase().includes(q) || (u.skills || []).join(',').includes(q)));
  };

  function usersPage() {
    const od = role() === 'od';
    if (!od && role() !== 'admin') return emptyBox(tx('لمدير النظام فقط', 'Administrator only'), '');
    if (!state.ssU.list && !state.ssU.loading) loadUsers();
    const S = state.ssU, U = S.list || [], F = filtered();
    const byEmail = new Set(U.map(u => (u.email || '').toLowerCase()));
    const ready = !!S.list && !S.loading && !S.err;
    const sugE = od || !ready ? [] : Store.list('experts').filter(e => e.status === 'approved' && e.email && !byEmail.has(e.email.toLowerCase()));
    const sugC = od || !ready ? [] : Store.list('competitors').filter(c => needsAcc(c) && !byEmail.has(c.email.toLowerCase()));
    const myId = A.session && A.session.user.id;
    const roleCell = u => u.role === 'viewer' ? esc(u.title || uRoleL('viewer')) : rl(u.role);
    const skCell = u => u.role === 'expert' || u.role === 'assoc' || u.role === 'competitor' ? esc((u.skills || []).join('، ') || (u.role === 'competitor' ? ((Store.get('competitors', u.cid) || {}).skill || '') : '')) || '—' : '—';
    return admHead(tx('الصلاحيات', 'Permissions'), '') +
    `<div class="card"><div class="wk-h" style="flex-wrap:wrap;gap:8px">
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">
        <input id="ss-q" class="sel-status" style="min-width:220px" placeholder="${tx('بحث بالاسم أو البريد أو المهارة', 'Search name, email or skill')}" value="${esc(S.q)}" oninput="state.ssU.q=this.value;clearTimeout(window.__ssq);window.__ssq=setTimeout(()=>{render();const e=document.getElementById('ss-q');if(e){e.focus();e.setSelectionRange(e.value.length,e.value.length)}},250)">
        ${od ? '' : `<select class="sel-status" onchange="state.ssU.fr=this.value;render()"><option value="">${tx('كل الأدوار', 'All roles')} (${U.length})</option>${UROLES.map(r => `<option value="${r}" ${S.fr === r ? 'selected' : ''}>${uRoleL(r)} (${U.filter(u => u.role === r).length})</option>`).join('')}</select>`}
      </div>
      <button class="btn" onclick="ssUserDlg()">+ ${tx('إضافة مستخدم', 'Add user')}</button></div>
    ${S.loading && !U.length ? `<p class="stat-l">${tx('جارٍ التحميل…', 'Loading…')}</p>` : `<div class="tbl-wrap" style="margin-top:12px"><table class="bq-tbl"><thead><tr>
      <th>${tx('الاسم', 'Name')}</th><th>${tx('البريد', 'Email')}</th><th>${tx('الدور', 'Role')}</th><th>${tx('المهارة', 'Skill')}</th><th>${tx('الحالة', 'Status')}</th><th>${tx('آخر دخول', 'Last sign-in')}</th><th></th></tr></thead><tbody>
      ${F.map(u => `<tr><td>${esc(u.name || '')}${u.id === myId ? ` <span class="badge">${tx('أنت', 'You')}</span>` : ''}${['expert', 'assoc', 'competitor'].includes(u.role) && typeof arParts === 'function' && arParts(u.name) < 3 ? ` <span class="badge b-amber">${tx('الاسم غير ثلاثي', 'Not a full name')}</span>` : ''}</td><td dir="ltr">${esc(u.email)}</td><td>${roleCell(u)}</td><td>${skCell(u)}</td>
        <td>${stBadge(u)}</td><td class="num">${fmtDT(u.last_sign_in_at)}</td>
        <td><button class="btn sec sm" onclick="ssUserDlg('${u.id}')">${tx('تعديل', 'Edit')}</button></td></tr>`).join('') || `<tr><td colspan="7" class="stat-l">${tx('لا توجد نتائج', 'No results')}</td></tr>`}
      </tbody></table></div>`}</div>
    ${sugE.length || sugC.length ? `<div class="card" style="margin-top:16px"><div class="wk-h" style="flex-wrap:wrap;gap:8px"><h3 style="margin:0">${tx('حسابات جاهزة للإنشاء', 'Ready to create')} (${sugE.length + sugC.length})</h3>
      <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap"><label style="display:inline-flex;gap:6px;align-items:center"><input type="checkbox" id="sg-send" ${state.ssSend === false ? '' : 'checked'} onchange="state.ssSend=this.checked"> ${tx('إرسال بيانات الدخول بالبريد', 'Email sign-in details')}</label>${sugE.length + sugC.length > 1 ? `<button class="btn sec sm" onclick="ssCreateAll()">${tx('إنشاء الكل', 'Create all')}</button>` : ''}</div></div>
      <div class="tbl-wrap" style="margin-top:10px"><table class="bq-tbl"><tbody>${sugE.map(e => `<tr><td>${rl('expert')}</td><td>${esc(e.nameAr || '')}</td><td dir="ltr">${esc(e.email)}</td><td>${esc(e.skill || '')}</td><td><button class="btn sec sm" onclick="ssCreateFrom('e','${e.id}')">${tx('إنشاء', 'Create')}</button></td></tr>`).join('')}${sugC.map(c => `<tr><td>${rl('competitor')}</td><td>${esc(c.nameAr || '')}</td><td dir="ltr">${esc(c.email)}</td><td>${esc(c.skill || '')}</td><td><button class="btn sec sm" onclick="ssCreateFrom('c','${c.id}')">${tx('إنشاء', 'Create')}</button></td></tr>`).join('')}</tbody></table></div></div>` : ''}
    ${cqCard(od)}
    ${od ? '' : `<p style="margin-top:12px"><a href="javascript:void 0" onclick="ssLogDlg()">${tx('سجل الصلاحيات', 'Access log')}</a></p>`}`;
  }
  /* round 59: competitors added by an expert (flow/creq__): view, approve (the account is opened at once, as «إنشاء»), reject with a reason — the TD only */
  const cqList = () => Store.list('flow').filter(x => /^creq__/.test(x.id) && x.st === 'pending').sort((a, b) => String(a.at || '').localeCompare(String(b.at || '')));
  function cqCard(od) {
    const L = od || role() !== 'admin' ? [] : cqList(); if (!L.length) return '';
    return `<div class="card" style="margin-top:16px"><div class="wk-h" style="flex-wrap:wrap;gap:8px"><h3 style="margin:0">${tx('طلبات إضافة متسابقين', 'Competitor requests')} (${L.length})</h3>
      <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap"><label style="display:inline-flex;gap:6px;align-items:center"><input type="checkbox" ${state.ssSend === false ? '' : 'checked'} onchange="state.ssSend=this.checked"> ${tx('إرسال بيانات الدخول بالبريد', 'Email sign-in details')}</label></div></div>
      <div class="tbl-wrap" style="margin-top:10px"><table class="bq-tbl"><tbody>${L.map(q => { const x = q.data || {}; return `<tr><td>${rl('competitor')}</td><td>${esc(x.nameAr || '')}</td><td dir="ltr">${esc(x.email || '')}</td><td>${esc(q.skill || '')}</td><td>${esc(q.byName || '')}</td><td style="white-space:nowrap"><button class="btn sec sm" onclick="ssCqView('${esc(q.id)}')">${tx('عرض', 'View')}</button> <button class="btn sec sm" onclick="ssCqOk('${esc(q.id)}')">${tx('اعتماد', 'Approve')}</button> <button class="btn sec sm" style="color:var(--red)" onclick="ssCqNo('${esc(q.id)}')">${tx('رفض', 'Reject')}</button></td></tr>`; }).join('')}</tbody></table></div></div>`;
  }
  const cqErr = e => ({ forbidden: tx('غير مصرّح', 'Not allowed'), not_found: tx('الطلب غير موجود', 'Request not found'), state: tx('سبق البت في الطلب', 'The request was already decided'), reason: tx('اكتب السبب', 'Enter the reason'),
    not_eligible: typeof NOT_ELIG === 'function' ? NOT_ELIG() : '', duplicate: tx('يوجد طلب مسجل بنفس رقم الجوال أو البريد الإلكتروني.', 'An application with this mobile or email already exists.') }[e] || errMsg(e));
  window.ssCqView = function (id) {
    const q = Store.get('flow', id); if (!q) return; const x = q.data || {}, s = skill(q.skill), rg = (REGIONS.find(r => r[0] === x.region) || [])[1];
    const F = [[tx('الاسم', 'Name'), x.nameAr], [tx('الاسم بالإنجليزية', 'Name in English'), x.nameEn], [tx('المهارة', 'Skill'), s ? s.n + ' ' + skName(s) : q.skill], [tx('سنة الميلاد', 'Year of birth'), x.birthYear],
      [tx('الجنس', 'Gender'), x.gender === 'm' ? tx('ذكر', 'Male') : x.gender === 'f' ? tx('أنثى', 'Female') : ''], [tx('المنطقة', 'Region'), rg ? tx(rg, (REGIONS.find(r => r[0] === x.region) || [])[2]) : ''], [tx('المدينة', 'City'), x.city],
      [tx('الجهة', 'Institution'), x.institution], [tx('رقم الجوال', 'Mobile'), x.phone], [tx('البريد الإلكتروني', 'Email'), x.email], [tx('زميل الفريق', 'Teammate'), [x.teamWith, x.teamBirthYear, x.teamPhone].filter(Boolean).join(' · ')],
      [tx('السيرة الذاتية', 'CV'), x.cvName], [tx('الخبير', 'Expert'), q.byName], [tx('تاريخ الطلب', 'Requested on'), String(q.at || '').slice(0, 10)]].filter(r => r[1]);
    modal(tx('طلب إضافة متسابق', 'Competitor request'), `<div class="tbl-wrap"><table><tbody>${F.map(r => `<tr><td>${r[0]}</td><td${/@|^[0-9+ ·-]+$/.test(r[1]) ? ' dir="ltr"' : ''}>${esc(r[1])}</td></tr>`).join('')}</tbody></table></div>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إغلاق', 'Close')}</button><button class="btn sec" style="color:var(--red)" onclick="ssCqNo('${esc(id)}')">${tx('رفض', 'Reject')}</button><button class="btn" onclick="ssCqOk('${esc(id)}')">${tx('اعتماد', 'Approve')}</button>`);
  };
  window.ssCqOk = async function (id) {
    const q = Store.get('flow', id); if (!q || role() !== 'admin') return; const x = q.data || {};
    if (!(await confirmBox(tx(`اعتماد ${x.nameAr || ''} وفتح حسابه متسابقاً في المهارة ${q.skill}؟`, `Approve ${x.nameEn || x.nameAr || ''} and open the competitor account?`)))) return;
    const r = await sb.rpc('comp_req_decide', { p_id: id, p_ok: true, p_why: null, p_send: state.ssSend !== false }); const d = r.data || {}; const err = r.error ? r.error.message : d.error;
    if (window.SS_FETCH) { await window.SS_FETCH('flow', id); if (d.cid) await window.SS_FETCH('competitors', d.cid); }
    if (err) { toast(cqErr(err)); render(); return; }
    try { await auditLog(q.skill, `اعتماد طلب إضافة متسابق من ${q.byName || 'الخبير'}: ${x.nameAr || ''} وفتح حسابه`); } catch (e) {}
    afterAcc(); showPw([{ email: d.email, password: d.password, mailed: d.mailed, name: d.name || x.nameAr || '' }], tx('أُنشئ الحساب', 'Account created'));
  };
  window.ssCqNo = async function (id) {
    const q = Store.get('flow', id); if (!q || role() !== 'admin') return; const x = q.data || {};
    const why = await confirmBox(tx(`رفض طلب إضافة ${x.nameAr || ''}؟`, `Reject the request for ${x.nameEn || x.nameAr || ''}?`), 1); if (typeof why !== 'string' || !why) return;
    const r = await sb.rpc('comp_req_decide', { p_id: id, p_ok: false, p_why: why, p_send: false }); const d = r.data || {}; const err = r.error ? r.error.message : d.error;
    if (window.SS_FETCH) await window.SS_FETCH('flow', id);
    if (err) { toast(cqErr(err)); render(); return; }
    try { await auditLog(q.skill, `رفض طلب إضافة متسابق من ${q.byName || 'الخبير'}: ${x.nameAr || ''} — السبب: ${why}`); } catch (e) {}
    closeModal(); toast(tx('رُفض الطلب', 'Rejected')); render();
  };
  const UROLES = ['admin', 'od', 'expert', 'assoc', 'competitor', 'viewer'];
  const uRoleL = r => r === 'viewer' ? tx('مستخدم إداري', 'Administrative user') : rl(r);
  const ueVal = id => ((document.getElementById(id) || {}).value || '').trim();
  function ueExtra(r, u) {
    if (r === 'expert') return fld(tx('المهارة', 'Skill'), skOpts(u && u.role === 'expert' ? (u.skills || []) : [], true, 'uek'), { full: 1 });
    if (r === 'competitor' && !u) return fld(tx('سجل المتسابق', 'Competitor record'), `<select id="ue-c"><option value="">—</option>${Store.list('competitors').slice().sort((a, b) => (a.skill || '').localeCompare(b.skill || '')).map(c => `<option value="${c.id}">${esc(c.skill || '')} · ${esc(c.nameAr || c.email || c.id)}</option>`).join('')}</select>`, { full: 1 });
    if (r === 'viewer') {
      const t = u && u.role === 'viewer' ? (u.title || '') : '', other = t && !TITLES.includes(t), sc = u && u.role === 'viewer' ? (u.scopes || []) : ['kpi', 'comps'];
      return fld(tx('المسمى', 'Title'), `<select id="ue-t" onchange="document.getElementById('ue-to').style.display=this.value==='__o'?'':'none';if(this.value==='مدير الورشة')document.querySelectorAll('.ug-sel').forEach(c=>{c.value=c.id==='ug-equip'?'view':''})"><option value="">—</option>${TITLES.map(x => `<option ${t === x ? 'selected' : ''}>${x}</option>`).join('')}<option value="__o" ${other ? 'selected' : ''}>${tx('مسمى آخر', 'Other')}</option></select><input id="ue-to" placeholder="${tx('المسمى', 'Title')}" value="${other ? esc(t) : ''}" style="margin-top:6px;${other ? '' : 'display:none'}">`)
        + grFields(u && u.role === 'viewer' ? u : null, 'viewer');
    }
    if (r === 'assoc') return grFields(u && u.role === 'assoc' ? u : null, 'assoc');
    return '';
  }
  /* round 35: granted screens and skill scope for viewer / assoc accounts */
  /* one list of granted screens (round 38): the old «صلاحيات الاطلاع» list is folded in */
  /* [key, label ar, label en, editable as «بصلاحية مثلي», viewer-only, old scope] — round 42 */
  const GR_ALL = [['overview', 'الرئيسية', 'Home', 1, 0, 'kpi'], ['experts', 'الخبراء', 'Experts', 1, 0, ''], ['competitors', 'المتسابقون', 'Competitors', 1, 0, 'comps'],
    ['academy', 'أكاديمية المهارات السعودية', 'Saudi Skills Academy', 0, 0, ''], ['national', 'المسابقة الوطنية', 'National competition', 1, 0, 'plan'], ['parts', 'المشاركات', 'Participations', 1, 0, ''],
    ['files', 'الملفات المهمة', 'Important files', 1, 0, 'files'], ['equip', 'التجهيزات المسندة (مدير الورشة)', 'Assigned equipment (Workshop Manager)', 0, 1, 'equip']];
  function grFields(u, r) {
    const g = (u && u.grants) || {}, gs = (u && u.gskills) || [], sc = u ? (u.scopes || []) : ['kpi', 'comps'];
    const rows = GR_ALL.filter(x => r === 'viewer' || !x[4]);
    const cur = x => g[x[0]] || (r === 'viewer' && x[5] && sc.includes(x[5]) ? 'view' : '');
    const sel = x => `<select id="ug-${x[0]}" class="ug-sel">${[['', 'غير ممنوحة', 'Not granted'], ['view', 'بدون صلاحية (اطلاع)', 'View only']].concat(x[3] ? [['edit', 'بصلاحية مثلي (بطلب اعتماد)', 'Like me (changes need approval)']] : []).map(o => `<option value="${o[0]}" ${cur(x) === o[0] ? 'selected' : ''}>${tx(o[1], o[2])}</option>`).join('')}</select>`;
    return `<div style="grid-column:1/-1;border-top:1px solid #eee;padding-top:12px;font-weight:700">${tx('الشاشات الممنوحة', 'Granted screens')} </div>`
      + rows.map(x => fld(tx(x[1], x[2]), sel(x))).join('')
      + fld(tx('نطاق المهارات', 'Skill scope'), `<select id="ug-all" onchange="document.getElementById('ug-sk').style.display=this.value==='some'?'':'none'"><option value="all" ${gs.length ? '' : 'selected'}>${tx('كل المهارات', 'All skills')}</option><option value="some" ${gs.length ? 'selected' : ''}>${tx('مهارات محددة', 'Selected skills')}</option></select><div id="ug-sk" style="margin-top:8px;${gs.length ? '' : 'display:none'}">${skOpts(gs, true, 'ugk')}</div>`, { full: 1 });
  }
  function grRead() {
    if (!document.getElementById('ug-all')) return null; const g = {};
    GR_ALL.forEach(x => { const v = ueVal('ug-' + x[0]); if (v) g[x[0]] = v; });
    const some = ueVal('ug-all') === 'some', sk = some ? [...document.querySelectorAll('input[name=ugk]:checked')].map(x => x.value) : [];
    return { g, sk, bad: some && !sk.length };
  }
  async function grSave(id, G) { if (!G || !id) return null; const r = await sb.rpc('account_grants', { p_id: id, p_grants: G.g, p_gskills: G.sk }); return r.error ? r.error.message : (r.data || {}).error || null; }
  window.ssUeRole = function (r) { const u = (state.ssU.list || []).find(x => x.id === state.ssUeId); const b = document.getElementById('ue-x'); if (b) b.innerHTML = ueExtra(r, u && u.role === r ? u : null); };
  window.ssUserDlg = function (id) {
    const od = role() === 'od', u = id ? (state.ssU.list || []).find(x => x.id === id) : null; if (id && !u) return;
    const me = u && A.session && u.id === A.session.user.id; state.ssUeId = id || null;
    const r0 = u ? u.role : od ? 'viewer' : 'expert';
    const links = u && !me ? `<div style="display:flex;gap:18px;flex-wrap:wrap;margin-top:14px;padding-top:12px;border-top:1px solid #eee">
        <a href="javascript:void 0" onclick="ssUePw('${u.id}')">${tx('إعادة تعيين كلمة المرور', 'Reset password')}</a>
        <a href="javascript:void 0" onclick="ssUeAct('${u.id}',${!u.active})">${u.active ? tx('تعطيل الحساب', 'Disable account') : tx('تفعيل الحساب', 'Enable account')}</a>
        ${od ? '' : `<a href="javascript:void 0" style="color:#c0392b" onclick="ssUeDel('${u.id}')">${tx('حذف الحساب', 'Delete account')}</a>`}${(() => { if (!['expert', 'assoc'].includes(u.role) || typeof window.xfOpen !== 'function') return ''; const r = Store.list('experts').find(x => String(x.email || '').toLowerCase() === String(u.email || '').toLowerCase() && !['rejected', 'withdrawn'].includes(x.status || '')); return r ? `<a href="javascript:void 0" onclick="closeModal();xfOpen('${r.id}')">${tx('ملف الخبير: المهارات والتصنيف والصلاحيات', 'Expert file')}</a>` : ''; })()}</div>` : '';   /* round 60 */
    modal(u ? esc(u.name || u.email) : tx('إضافة مستخدم', 'Add user'), `<div class="form">
      ${fld(tx('الاسم', 'Name'), `<input id="ue-n" value="${esc(u ? u.name || '' : '')}">`, { req: 1 })}
      ${fld(tx('البريد الإلكتروني', 'Email'), `<input id="ue-e" type="email" dir="ltr" value="${esc(u ? u.email : '')}" ${u && (od || me) ? 'disabled' : ''}>`, { req: 1 })}
      ${fld(tx('رقم الجوال', 'Mobile'), `<input id="ue-p" dir="ltr" inputmode="numeric" placeholder="05XXXXXXXX" value="${esc(u ? u.phone || '' : '')}">`)}
      ${od ? '' : fld(tx('الدور', 'Role'), `<select id="ue-r" ${me ? 'disabled' : ''} onchange="ssUeRole(this.value)">${UROLES.map(r => `<option value="${r}" ${r0 === r ? 'selected' : ''}>${uRoleL(r)}</option>`).join('')}</select>`)}
      <div id="ue-x" style="grid-column:1/-1;display:contents">${ueExtra(r0, u)}</div>
      ${u ? '' : `<label style="grid-column:1/-1;display:inline-flex;gap:8px;align-items:center"><input type="checkbox" id="ue-send" checked> ${tx('إرسال بيانات الدخول بالبريد', 'Email sign-in details')}</label>`}
    </div>${links}`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" id="ue-go" onclick="ssUeSave(${u ? `'${u.id}'` : ''})">${u ? tx('حفظ', 'Save') : tx('إنشاء الحساب', 'Create account')}</button>`);
  };
  window.ssUeSave = async function (id) {
    const od = role() === 'od', u = id ? (state.ssU.list || []).find(x => x.id === id) : null;
    const r = od ? 'viewer' : (u && A.session && u.id === A.session.user.id ? u.role : ueVal('ue-r'));
    const name = ueVal('ue-n'), email = ueVal('ue-e').toLowerCase(), phone = ueVal('ue-p');
    if (!name) { toast(errMsg('name')); return; }
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { toast(errMsg('email')); return; }
    if ((phone || r === 'viewer') && !/^05\d{8}$/.test(phone)) { toast(errMsg('phone')); return; }
    const p = { name, phone, role: r };
    if (r === 'expert') { p.skills = [...document.querySelectorAll('input[name=uek]:checked')].map(x => x.value); if (!p.skills.length) { toast(errMsg('no_skill')); return; } }
    if (r === 'viewer') { const t0 = ueVal('ue-t'); p.title = t0 === '__o' ? ueVal('ue-to') : t0; if (!p.title) { toast(errMsg('title')); return; } }
    const G = (r === 'viewer' || r === 'assoc') ? grRead() : null;
    if (G && G.bad) { toast(tx('اختر مهارة واحدة على الأقل، أو «كل المهارات».', 'Choose at least one skill, or all skills.')); return; }
    if (r === 'viewer' && G && !Object.keys(G.g).length) { toast(tx('اختر شاشة واحدة على الأقل.', 'Choose at least one screen.')); return; }
    const b = document.getElementById('ue-go');
    if (!u) {
      if (r === 'competitor') { p.cid = ueVal('ue-c'); if (!p.cid) { toast(tx('اختر سجل المتسابق.', 'Choose the competitor record.')); return; } }
      p.email = email; p.send = !!(document.getElementById('ue-send') || {}).checked;
      if (b) b.disabled = true; const res = await sb.rpc('account_create', { p }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
      if (err === 'expert_exists') { if (b) b.disabled = false; xConflict({ p, G }, d.conflicts || []); return; }
      if (err) { toast(errMsg(err)); if (b) b.disabled = false; return; }
      const ge = await grSave(d.id, G); if (ge) toast(errMsg(ge));
      await xFinish(d.xrec); closeModal(); afterAcc(); showPw([{ email: d.email, password: d.password, mailed: d.mailed, name }], tx('أُنشئ الحساب', 'Account created')); return;
    }
    if (!od && email !== (u.email || '').toLowerCase()) {
      if (!(await confirmBox(tx(`تغيير بريد الدخول إلى ${email}؟ يدخل صاحبه بالبريد الجديد من الآن.`, `Change the sign-in email to ${email}?`)))) return;
      p.email = email;
    }
    if (b) b.disabled = true; const res = await sb.rpc('account_update', { p_id: id, p }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    if (err === 'expert_exists') { if (b) b.disabled = false; xConflict({ p, G, id }, d.conflicts || []); return; }
    if (err) { toast(errMsg(err)); if (b) b.disabled = false; return; }
    const ge = await grSave(id, G); if (ge) { toast(errMsg(ge)); if (b) b.disabled = false; return; }
    await xFinish(d.xrec); closeModal(); afterAcc(); toast(tx('تم الحفظ', 'Saved'));
  };
  /* round 47: an expert account brings its expert record (made by account_create / account_update).
     A skill that already has an approved expert asks the administrator: replace him, or add the person as an additional expert;
     the existing flows then finish it (xaPromoteGo = «تعيين خبير معتمد», xaReserve = acceptance as additional expert). */
  function xMerge(x) {
    if (!x) return; const put = (c, id, data) => { const a = Store.data[c] || (Store.data[c] = []); const i = a.findIndex(y => y.id === id); const v = Object.assign({ id }, data); if (i >= 0) a[i] = v; else a.push(v); };
    (x.approved || []).forEach(r => { put('experts', r.id, r.data); if (r.xprof) put('flow', 'xprof__' + r.skill, r.xprof); });
    (x.pending || []).forEach(r => put('experts', r.id, r.data));
  }
  async function xFinish(x) {
    xMerge(x);
    for (const r of (x && x.pending) || []) { if (r.mode === 'replace' && typeof xaPromoteGo === 'function') await xaPromoteGo(r.id); else if (r.mode === 'extra' && typeof xaReserve === 'function') await xaReserve(r.id); }
  }
  function xConflict(ctx, C) {
    state.ssXc = Object.assign({ C }, ctx);
    modal(tx('للمهارة خبير رئيس', 'This skill has a main expert'), `<div class="xc-info" style="margin:0">${C.map(c => `<div><span>${tx('المهارة', 'Skill')}</span><b>${esc(c.skill)} ${esc(skName(skill(c.skill)) || '')}</b></div><div><span>${tx('الخبير الرئيس الحالي', 'Current main expert')}</span><b>${esc(c.name || c.email || '—')}</b></div>`).join('')}<div><span>${tx('الحساب الجديد', 'New account')}</span><b>${esc(ctx.p.name || '')}</b></div></div>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn sec" id="xc-x" onclick="ssXcGo('extra')">${tx('خبير إضافي (صلاحيات محدودة)', 'Additional expert (limited)')}</button><button class="btn sec" id="xc-r" onclick="ssXcGo('replace')">${tx('يحل محله خبيراً رئيساً', 'Becomes the main expert')}</button><button class="btn" id="xc-c" onclick="ssXcGo('co')">${tx('خبير بصلاحيات كاملة', 'Expert with full screens')}</button>`);   /* round 60: «co» keeps the main expert and adds the person with full screens */
  }
  window.ssXcGo = async function (mode) {
    const X = state.ssXc; if (!X) return; const dis = v => ['xc-x', 'xc-r', 'xc-c'].forEach(i => { const b = document.getElementById(i); if (b) b.disabled = v; }); dis(true);
    const cs = X.C.map(c => c.skill), p = Object.assign({}, X.p, { xmode: mode });
    if (mode === 'extra') { const rest = (p.skills || []).filter(n => !cs.includes(n)); p.xskills = cs; if (rest.length) p.skills = rest; else { p.role = 'assoc'; delete p.skills; } }
    const res = X.id ? await sb.rpc('account_update', { p_id: X.id, p }) : await sb.rpc('account_create', { p }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    if (err) { toast(errMsg(err)); dis(false); return; }
    state.ssXc = null; await xFinish(d.xrec); closeModal(); afterAcc();
    if (X.id) toast(tx('تم الحفظ', 'Saved')); else showPw([{ email: d.email, password: d.password, mailed: d.mailed, name: p.name }], tx('أُنشئ الحساب', 'Account created'));
  };
  function afterAcc() { state.ssU.list = null; if (typeof loadStaff === 'function') loadStaff(); render(); }
  window.ssUePw = function (id) {
    const u = (state.ssU.list || []).find(x => x.id === id); if (!u) return;
    modal(tx('إعادة تعيين كلمة المرور', 'Reset password') + ' — ' + esc(u.name || u.email), `<label style="display:inline-flex;gap:8px;align-items:center"><input type="checkbox" id="pw-send" checked> ${tx('إرسال الكلمة المؤقتة بالبريد', 'Email the temporary password')}</label>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="ssUePwGo('${id}')">${tx('تنفيذ', 'Apply')}</button>`);
  };
  window.ssUePwGo = async function (id) {
    const u = (state.ssU.list || []).find(x => x.id === id); const send = !!(document.getElementById('pw-send') || {}).checked; closeModal();
    const res = await sb.rpc('account_password', { p_id: id, p_send: send }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    if (err) { toast(errMsg(err)); return; } afterAcc(); showPw([{ email: d.email, password: d.password, mailed: d.mailed, name: u && u.name, reset: true }], tx('كلمة مرور مؤقتة جديدة', 'New temporary password'));
  };
  window.ssUeAct = async function (id, on) {
    if (!on && !(await confirmBox(tx('تعطيل الحساب؟ لن يتمكن صاحبه من الدخول.', 'Disable this account?')))) return;
    const res = await sb.rpc('account_update', { p_id: id, p: { active: on } }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    if (err) { toast(errMsg(err)); return; } closeModal(); afterAcc(); toast(on ? tx('فُعّل الحساب', 'Enabled') : tx('عُطّل الحساب', 'Disabled'));
  };
  window.ssUeDel = function (id) {
    const u = (state.ssU.list || []).find(x => x.id === id); if (!u) return;
    modal(tx('حذف الحساب', 'Delete account') + ' — ' + esc(u.name || u.email), `<p>${tx('يُحذف حساب الدخول نهائياً، وتبقى بيانات الخبير أو المتسابق. للتأكيد اكتب البريد:', 'The sign-in account will be permanently deleted. Type the email to confirm:')} <b dir="ltr">${esc(u.email)}</b></p><input id="del-e" dir="ltr" autocomplete="off" style="width:100%">`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" style="background:#c0392b;border-color:#c0392b" onclick="ssUeDelGo('${id}')">${tx('حذف نهائي', 'Delete permanently')}</button>`);
  };
  window.ssUeDelGo = async function (id) {
    const v = ueVal('del-e'); const res = await sb.rpc('account_delete', { p_id: id, p_confirm: v }); const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    if (err) { toast(errMsg(err)); return; } closeModal(); afterAcc(); toast(tx('حُذف الحساب', 'Account deleted'));
  };
  window.ssLogDlg = function () {
    const S = state.ssU;
    modal(tx('سجل الصلاحيات', 'Access log'), `<div class="tbl-wrap" style="max-height:60vh;overflow:auto"><table class="bq-tbl"><tbody>${(S.log || []).map(x => `<tr><td class="num">${fmtDT(x.at)}</td><td dir="ltr">${esc(x.by_email || '')}</td><td>${esc(LOG_L[x.action] ? tx(LOG_L[x.action][0], LOG_L[x.action][1]) : x.action || '')}${x.detail && x.detail.role ? ' · ' + rl(x.detail.role) : ''}</td><td dir="ltr">${esc(x.target_email || '')}</td></tr>`).join('') || `<tr><td>${tx('لا توجد عمليات بعد', 'No activity yet')}</td></tr>`}</tbody></table></div>`,
      `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  /* a competitor is offered an account once he passes the knowledge test; for a qualified competitor creating it is the activation */
  const needsAcc = c => !!c.email && (c.activated || ((!c.status || c.status === 'active') && (c.stage === 'qualified' || (['special', 'practical'].includes(c.stage) && c.res && c.res.knowledge && c.res.knowledge.r === 'pass'))));
  const LOG_L = { create: ['إنشاء حساب', 'Account created'], role: ['تغيير الدور', 'Role changed'], skills: ['تغيير المهارات', 'Skills changed'], enable: ['تفعيل', 'Enabled'], disable: ['تعطيل', 'Disabled'], set_password: ['تعيين كلمة مرور مؤقتة', 'Temporary password set'], password_changed: ['غيّر كلمة المرور', 'Changed own password'], reset_password: ['إعادة الكلمة الأولية', 'Reset to initial'], update: ['تعديل بيانات', 'Details updated'], delete: ['حذف حساب', 'Account deleted'], email: ['تغيير البريد', 'Email changed'], staff: ['تعديل صلاحيات الاطلاع', 'Access updated'] };
  const errMsg = e => ({ grants_role: tx('الشاشات تُمنح للمستخدمين الإداريين والخبراء الإضافيين فقط.', 'Screens can be granted to administrative users and additional experts only.'), grants: tx('قيمة صلاحية غير صحيحة.', 'Invalid access value.'), gskills: tx('نطاق المهارات غير صحيح.', 'Invalid skill scope.'), exists: tx('يوجد حساب بهذا البريد.', 'An account with this email already exists.'), email: tx('البريد غير صحيح.', 'Invalid email.'), forbidden: tx('لا تملك الصلاحية.', 'Not allowed.'), weak: tx('كلمة المرور ضعيفة: 8 أحرف على الأقل وفيها حرف ورقم ورمز.', 'Weak password: at least 8 characters with a letter, a number and a symbol.'), no_skill: tx('حدّد مهارة الخبير.', 'Choose the expert\'s skill.'), no_record: tx('لا يوجد طلب تسجيل بهذا البريد.', 'No registration found for this email.'), server_not_configured: tx('الخادم غير مهيأ بعد.', 'Server not configured.'), self: tx('لا يمكن تنفيذ ذلك على حسابك.', 'You cannot do this to your own account.'), last_admin: tx('لا يمكن: آخر مدير نظام.', 'Not allowed: this is the last administrator account.'), confirm: tx('البريد المكتوب لا يطابق.', 'The typed email does not match.'), phone: tx('رقم الجوال: 10 أرقام يبدأ بـ 05.', 'Mobile: 10 digits starting with 05.'), name: tx('أدخل الاسم.', 'Enter the name.'), title: tx('اختر المسمى.', 'Choose the title.'), scopes: tx('اختر صلاحية اطلاع واحدة على الأقل.', 'Choose at least one access area.'), not_found: tx('الحساب غير موجود.', 'Account not found.') }[e] || tx('تعذّر تنفيذ العملية', 'The operation failed') + ' (' + e + ')');

  window.ssBackup = async function () {
    toast(tx('جارٍ تجهيز النسخة…', 'Preparing backup…'));
    const r = await sb.rpc('admin_export'); if (r.error) { toast(errMsg(r.error.message)); return; }
    const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(r.data)], { type: 'application/json' }));
    a.download = 'saudiskills-backup-' + new Date().toISOString().slice(0, 10) + '.json'; document.body.appendChild(a); a.click(); a.remove();
    toast(tx(`نُزّلت النسخة: ${(r.data.docs || []).length} مستند. احفظها في مكان آمن؛ فيها بيانات شخصية.`, `Backup downloaded: ${(r.data.docs || []).length} documents. Keep it safe.`));
  };
  /* daily snapshots kept inside the database for 14 days (taken automatically at 03:00 Riyadh) */
  window.ssSnaps = async function () {
    const r = await sb.rpc('admin_snaps'); if (r.error) { toast(errMsg(r.error.message)); return; }
    modal(tx('النسخ اليومية التلقائية', 'Automatic daily snapshots'), `<p class="stat-l">${tx('تُحفظ نسخة كل يوم الساعة 3:00 فجراً داخل قاعدة البيانات وتبقى 14 يوماً. تحمي من الحذف أو التعديل الخاطئ، ولا تغني عن تنزيل نسخة خارجية دورياً.', 'A snapshot is saved daily at 03:00 in the database and kept for 14 days. It protects against accidental edits, but you should still download an external copy regularly.')}</p>` +
      ((r.data || []).map(x => `<div class="task" style="gap:8px"><span><b>${esc(x.day)}</b><span class="stat-l" style="display:block">${tx(`${x.n_docs} مستند`, `${x.n_docs} documents`)}</span></span><button class="btn sec sm" onclick="ssSnapGet('${esc(x.day)}')">${tx('تنزيل', 'Download')}</button></div>`).join('') || `<p class="stat-l">—</p>`),
      `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  window.ssSnapGet = async function (day) {
    const r = await sb.rpc('admin_snap_get', { p_day: day }); if (r.error || !r.data) { toast(errMsg((r.error || {}).message || 'not found')); return; }
    const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([JSON.stringify(r.data)], { type: 'application/json' }));
    a.download = 'saudiskills-snapshot-' + day + '.json'; document.body.appendChild(a); a.click(); a.remove();
  };
  function showPw(list, title) {
    if (!list || !list.length) return;
    const msg = x => `السلام عليكم${x.name ? ' ' + x.name : ''}\n${x.reset ? 'عُيّنت لحسابك في موقع المهارات السعودية كلمة مرور مؤقتة جديدة.' : 'تم إنشاء حسابك في موقع المهارات السعودية.'}\nالرابط: https://saudiskills.org\nبريد الدخول: ${x.email}\nكلمة المرور المؤقتة: ${x.password}\nيُطلب تغييرها عند أول دخول، وهي صالحة 72 ساعة.`;
    window.__pwTxt = list.map(x => x.email + '\t' + x.password).join('\n'); window.__waTxt = list.map(msg).join('\n\n');
    modal(title || tx('كلمات المرور المؤقتة', 'Temporary passwords'), `<div class="tbl-wrap"><table class="bq-tbl"><tbody>${list.map(x => `<tr><td dir="ltr">${esc(x.email)}</td><td dir="ltr" style="font-family:monospace;font-size:15px;user-select:all">${esc(x.password)}</td>${x.mailed === undefined ? '' : `<td>${x.mailed ? `<span class="badge b-green">${tx('أُرسلت بالبريد', 'Emailed')}</span>` : `<span class="badge">${tx('لم تُرسل بالبريد', 'Not emailed')}</span>`}</td>`}</tr>`).join('')}</tbody></table></div>`,
      `<button class="btn sec" onclick="navigator.clipboard.writeText(window.__waTxt).then(()=>toast('${tx('نُسخت الرسالة', 'Message copied')}'))">${tx('نسخ للواتساب', 'Copy for WhatsApp')}</button><button class="btn sec" onclick="navigator.clipboard.writeText(window.__pwTxt).then(()=>toast('${tx('نُسخت', 'Copied')}'))">${tx('نسخ', 'Copy')}</button><button class="btn" onclick="window.__pwTxt='';window.__waTxt='';closeModal()">${tx('تم', 'Done')}</button>`);
  }
  async function createUser(a) {
    const res = await sb.rpc('account_create', { p: Object.assign({ email: a.email, name: a.name || '', role: a.role, skills: a.skills || null, cid: a.cid || null, send: a.send !== false }, a.xmode ? { xmode: a.xmode } : {}) });   /* round 60: xmode «co» for a secondary expert */
    const d = res.data || {}; const err = res.error ? res.error.message : d.error;
    return err ? { ok: false, error: err } : { ok: true, email: d.email, password: d.password, mailed: d.mailed, name: a.name || '' };
  }
  window.ssCreateFrom = async function (k, id, quiet, xmode) {
    const x = Store.get(k === 'e' ? 'experts' : 'competitors', id); if (!x) return null;
    const res = await createUser({ email: x.email, name: x.nameAr || '', role: k === 'e' ? 'expert' : 'competitor', skills: [x.skill], cid: k === 'c' ? x.id : null, send: state.ssSend !== false, xmode: k === 'e' ? xmode : null });
    if (res.ok && k === 'c' && !x.activated && x.stage === 'qualified') {
      try {
        const rec = Object.assign({}, x, { activated: true, actAt: todayISO() }); delete rec.id; await Store.put('competitors', id, rec);
        const r0 = Store.get('flow', `act__${id}`);
        await Store.put('flow', `act__${id}`, { cid: id, n: x.skill, status: 'approved', at: (r0 && r0.at) || todayISO(), decidedAt: todayISO() });
        await auditLog(x.skill, `تفعيل حساب ${x.nameAr}`);
      } catch (e) {}
    }
    if (!quiet) { if (!res.ok) toast(errMsg(res.error)); else { afterAcc(); showPw([res], tx('أُنشئ الحساب', 'Account created')); } }
    return res.ok ? res : null;
  };
  window.ssMyInfo = async function () {
    const v = id => (document.getElementById(id).value || '').trim(); const n = v('mi-n'), ph = v('mi-p'), o = v('mi-o');
    if (!n || !o) { toast(tx('أكمل كل الخانات', 'Complete all fields')); return; } if (!/^05\d{8}$/.test(ph)) { toast(tx('رقم الجوال: 10 أرقام يبدأ بـ 05.', 'Mobile: 10 digits starting with 05.')); return; }
    const b = document.getElementById('mi-go'); if (b) b.disabled = true; const r = await sb.rpc('my_info_save', { p_name: n, p_phone: ph, p_org: o });
    if (r.error || r.data !== 'ok') { toast(tx('تعذّر الحفظ', 'Could not save')); if (b) b.disabled = false; return; }
    Object.assign(P(), { name: n, phone: ph, org: o, info_done: true }); render();
  };
  /* ---------- administrative users: added by the administrator or the Official Delegate; read-only, with scopes ---------- */
  const SCOPES = [['kpi', 'المؤشرات', 'Indicators'], ['comps', 'بيانات المتسابقين', 'Competitor data'], ['plan', 'الخطة والميزانية', 'Plan and budget'], ['files', 'الملفات', 'Files'], ['equip', 'التجهيزات', 'Equipment']];
  const TITLES = ['الإدارة التنفيذية', 'المتابعة', 'المالية', 'مدير الورشة'];
  window.SS_ME = () => PRF();
  window.SS_STAFF = () => { const S = state.ssStaff; if (S && !S.list && !S.loading && (role() === 'admin' || role() === 'od')) loadStaff(); return (S && S.list) || []; };
  state.ssStaff = state.ssStaff || { list: null, loading: false };
  async function loadStaff() { state.ssStaff.loading = true; const r = await sb.rpc('staff_list'); state.ssStaff.loading = false; state.ssStaff.list = r.error || !Array.isArray(r.data) ? [] : r.data; render(); }
  const staffErr = e => ({ forbidden: tx('غير مصرّح', 'Not allowed'), name: tx('أدخل الاسم', 'Enter the name'), email: tx('البريد الإلكتروني غير صحيح', 'Invalid email'), phone: tx('رقم الجوال: 10 أرقام يبدأ بـ 05.', 'Mobile: 10 digits starting with 05.'), title: tx('اختر المسمى', 'Choose the title'), exists: tx('يوجد حساب بهذا البريد', 'An account with this email already exists'), scopes: tx('اختر صلاحية واحدة على الأقل', 'Choose at least one') }[e] || e);
  const DRV = { st: null, busy: false };
  window.ssDriveBar = function () {
    if (role() !== 'admin' && role() !== 'od') return '';
    if (!DRV.st && !DRV.busy) { DRV.busy = true; sb.rpc('drive_status').then(r => { DRV.busy = false; DRV.st = (r && r.data) || {}; render(); }); }
    const on = DRV.st && DRV.st.connected;
    return `<div class="card" style="margin-bottom:16px"><div class="wk-h" style="flex-wrap:wrap;gap:8px"><div><b>${tx('Google Drive الأمانة', 'Secretariat Google Drive')}</b> ${!DRV.st ? '' : on ? `<span class="badge b-green">${tx('مربوط', 'Connected')}</span>` : `<span class="badge b-red">${tx('غير مربوط', 'Not connected')}</span>`}</div>${role() === 'admin' && DRV.st ? `<button class="btn ${on ? 'sec' : ''}" onclick="ssDriveConnect()">${on ? tx('إعادة الربط', 'Reconnect') : tx('ربط الحساب', 'Connect')}</button>` : ''}</div></div>`;
  };
  window.ssDriveConnect = function () {
    if (!gCid()) { toast(tx('لم يُضبط ربط Google Drive بعد.', 'Google Drive is not connected yet.')); return; }
    if (DRV.st && DRV.st.secret === false) { toast(tx('أضف السر google_client_secret في Supabase Vault أولاً.', 'Add google_client_secret to Supabase Vault first.')); return; }
    /* round 49: a random state kept in this tab and compared on return (OAuth CSRF) */
    const red = location.origin + '/'; const rnd = new Uint8Array(16); crypto.getRandomValues(rnd); const stt = 'ssdrive.' + Array.from(rnd, b => b.toString(16).padStart(2, '0')).join('');
    try { sessionStorage.setItem('ss_drive', stt); } catch (e) { toast(tx('لم يكتمل الربط مع Google.', 'The Google connection was not completed.')); return; }
    location.href = 'https://accounts.google.com/o/oauth2/v2/auth?response_type=code&access_type=offline&prompt=consent&include_granted_scopes=false&state=' + encodeURIComponent(stt) + '&scope=' + encodeURIComponent('https://www.googleapis.com/auth/drive.file') + '&client_id=' + encodeURIComponent(gCid()) + '&redirect_uri=' + encodeURIComponent(red);
  };
  (function () { let q; try { q = new URLSearchParams(location.search); } catch (e) { return; } const stq = q.get('state') || ''; if (!/^ssdrive(\.|$)/.test(stq)) return; const code = q.get('code'), gerr = q.get('error');
    let mine = ''; try { mine = sessionStorage.getItem('ss_drive') || ''; sessionStorage.removeItem('ss_drive'); } catch (e) {}
    const stOk = !!mine && mine.length > 20 && mine === stq;
    try { history.replaceState(null, '', location.pathname + '#portal-settings'); } catch (e) {}
    A.whenReady.then(async () => { state.admTab = state.admTab || {}; state.admTab.settings = 'roles';
      if (gerr || !code || !stOk) { toast(tx('لم يكتمل الربط مع Google.', 'The Google connection was not completed.')); return; } if (role() !== 'admin') return;
      const r = await sb.rpc('drive_connect', { p_code: code, p_cid: gCid(), p_redirect: location.origin + '/' }); const v = r.error ? r.error.message : r.data; DRV.st = null;
      toast(v === 'ok' ? tx('تم ربط Google Drive الأمانة.', 'Secretariat Google Drive connected.') : v === 'nosecret' ? tx('أضف السر google_client_secret في Supabase Vault أولاً.', 'Add google_client_secret to Supabase Vault first.') : v === 'norefresh' ? tx('لم يمنح Google إذناً دائماً. أعد الربط.', 'Google did not grant persistent access. Please reconnect.') : tx('تعذّر الربط: ', 'Could not connect: ') + v); render(); });
  })();
  window.ssDriveShare = async function (id, sec, on) { try { const r = await sb.rpc('drive_share', { p_n: sec, p_id: id, p_on: !!on }); return r.data === 'ok'; } catch (e) { return false; } };
  window.ssDriveTrash = async function (id, sec) { if (sec) { try { const r = await sb.rpc('drive_trash', { p_n: sec, p_id: id }); if (r.data === 'ok') return; } catch (e) {} toast(tx('حُذف من الموقع، وتعذّر حذفه من Google Drive.', 'Removed here, but it could not be removed from Google Drive.')); return; } try { await gApi('files/' + encodeURIComponent(id), { method: 'PATCH', body: JSON.stringify({ trashed: true }) }); } catch (e) { toast(tx('حُذف من الموقع، وتعذّر حذفه من Google Drive. احذفه من Drive يدوياً.', 'Removed here; delete it from Google Drive manually.')); } };
  window.ssCreateAssoc = async function (id) {
    const x = Store.get('experts', id); if (!x) return false;
    const res = await createUser({ email: x.email, name: x.nameAr || '', role: 'assoc' });
    if (!res.ok) { toast(errMsg(res.error)); return false; }
    showPw([res], tx('أُنشئ الحساب', 'Account created')); return true;
  };
  window.ssCreateAll = async function () {
    const U = new Set((state.ssU.list || []).map(u => u.email.toLowerCase())); const made = [];
    const n = Store.list('experts').filter(e => e.status === 'approved' && e.email && !U.has(e.email.toLowerCase())).length + Store.list('competitors').filter(c => needsAcc(c) && !U.has(c.email.toLowerCase())).length;
    if (!(await confirmBox(state.ssSend === false ? tx(`إنشاء ${n} حساب دون إرسال بريد؟`, `Create ${n} accounts without email?`) : tx(`إنشاء ${n} حساب وإرسال ${n} رسالة بريد؟`, `Create ${n} accounts and send ${n} emails?`)))) return;
    for (const e of Store.list('experts').filter(e => e.status === 'approved' && e.email && !U.has(e.email.toLowerCase()))) { const r = await ssCreateFrom('e', e.id, true); if (r) made.push(r); }
    for (const c of Store.list('competitors').filter(c => needsAcc(c) && !U.has(c.email.toLowerCase()))) { const r = await ssCreateFrom('c', c.id, true); if (r) made.push(r); }
    afterAcc(); if (made.length) showPw(made, tx(`أُنشئ ${made.length} حساباً`, `${made.length} accounts created`)); else toast(tx('لم يُنشأ أي حساب', 'No accounts created'));
  };

  /* ---------- Management tasks & correspondence (administrator + official delegate only) ----------
     Stored in docs(col='mtasks'); experts and competitors cannot read this collection. */
  const MT = { list: null, loading: false, at: 0, arch: false };
  const mtStaff = () => ['admin', 'od'].includes(role());
  const mtMe = () => role();
  const mtName = () => (P() && (P().name || P().email)) || '';
  const RL2 = { admin: ['الممثل الفني', 'Technical Delegate'], od: ['الممثل الرسمي', 'Official Delegate'], agent: ['وكيل المراسلات', 'Correspondence agent'] };
  const rl2 = r => tx((RL2[r] || [r, r])[0], (RL2[r] || [r, r])[1]);
  const PR = { urgent: ['عاجل', 'Urgent', 0], important: ['مهم', 'Important', 1], info: ['للعلم', 'For information', 2] };
  const DEC = { approve: ['موافقة', 'Approve'], reject: ['رفض', 'Reject'], defer: ['تأجيل', 'Defer'], assign: ['تكليف', 'Assign'] };
  async function mtLoad(force) {
    if (!mtStaff() || MT.loading) return; if (!force && MT.list && Date.now() - MT.at < 30000) return;
    MT.loading = true; const r = await sb.from('docs').select('id,data,updated_at').eq('col', 'mtasks');
    MT.loading = false; MT.at = Date.now(); if (r.error) { if (!MT.list) MT.list = []; return; }
    MT.list = (r.data || []).map(x => Object.assign({ id: x.id }, x.data)); scheduleRender();
  }
  let mtChan = null;
  function mtWatch() { if (mtChan || !mtStaff()) return; mtChan = sb.channel('mtasks-' + Math.random().toString(36).slice(2)).on('postgres_changes', { event: '*', schema: 'public', table: 'docs', filter: 'col=eq.mtasks' }, () => mtLoad(true)).subscribe(); }
  /* Saved as a field-level patch inside the database (mtask_save): notes are appended and "seen" stamps merged
     atomically, so the administrator and the official delegate never overwrite each other's edits. */
  async function mtPut(id, data) {
    const d = Object.assign({}, data); delete d.id;
    const cur = (MT.list || []).find(x => x.id === id); const patch = {}; let note = null; const seen = {};
    const J = v => JSON.stringify(v === undefined ? null : v);
    new Set(Object.keys(d).concat(cur ? Object.keys(cur) : [])).forEach(k => {
      if (k === 'id' || k === 'notes' || k === 'seen') return;
      if (!cur || J(d[k]) !== J(cur[k])) patch[k] = d[k] === undefined ? null : d[k];
    });
    const cn = cur ? (cur.notes || []).length : 0, dn = d.notes || []; if (dn.length > cn) note = dn[dn.length - 1];
    const cs = cur ? (cur.seen || {}) : {}; Object.keys(d.seen || {}).forEach(k => { if (d.seen[k] !== cs[k]) seen[k] = d.seen[k]; });
    const r = await sb.rpc('mtask_save', { p_id: id, p_patch: patch, p_note: note, p_seen: seen });
    if (r.error) { toast(tx('تعذّر الحفظ', 'Could not save') + ' (' + r.error.message + ')'); return false; }
    const i = (MT.list || []).findIndex(x => x.id === id); const row = Object.assign({ id }, r.data || d);
    if (i >= 0) MT.list[i] = row; else (MT.list = MT.list || []).push(row); return true;
  }
  const mtGet = id => (MT.list || []).find(x => x.id === id);
  const mtDays = t => t.due ? Math.round((new Date(t.due) - new Date(todayISO())) / 864e5) : null;
  const mtColor = t => { if (t.status === 'done') return '#1f8a4c'; const d = mtDays(t); return (t.prio === 'urgent' || (d != null && d <= 3)) ? 'var(--red)' : '#c77700'; };
  const mtNew = t => (t.notes || []).some(n => n.role !== mtMe() && String(n.at) > String((t.seen || {})[mtMe()] || ''));
  const mtDue = t => { const d = mtDays(t); if (d == null) return ''; return fmtDate(t.due) + ' — ' + (d < 0 ? tx(`متأخرة ${-d} يوماً`, `${-d}d overdue`) : d === 0 ? tx('اليوم', 'today') : tx(`بعد ${d} ${d === 1 ? 'يوم' : d === 2 ? 'يومين' : d <= 10 ? 'أيام' : 'يوماً'}`, `in ${d}d`)); };
  const mtSort = (a, b) => ((a.status === 'done') - (b.status === 'done')) || ((PR[a.prio] || PR.info)[2] - (PR[b.prio] || PR.info)[2]) || String(a.due || '9999').localeCompare(String(b.due || '9999')) || String(a.createdAt || '').localeCompare(String(b.createdAt || ''));
  const mtOld = t => t.status === 'done' && t.doneAt && (Date.now() - new Date(t.doneAt).getTime()) > 7 * 864e5;

  function mtCard(sysAlerts) {
    if (!MT.list) { mtLoad(); return `<div class="card"><h3>${tx('المهام والتنبيهات', 'Tasks and alerts')}</h3><p class="stat-l">${tx('جارٍ التحميل…', 'Loading…')}</p></div>`; }
    mtLoad(); mtWatch();
    const all = MT.list, prop = all.filter(t => t.proposed && !t.deleted);
    const act = all.filter(t => !t.proposed && !t.deleted && !mtOld(t)).sort(mtSort);
    const arch = all.filter(t => !t.proposed && (t.deleted || mtOld(t)));
    const open = act.filter(t => t.status !== 'done').length, fresh = act.filter(mtNew).length;
    const row = t => `<div class="task" style="cursor:pointer;gap:10px" onclick="mtOpen('${t.id}')"><span style="display:flex;align-items:flex-start;gap:8px;color:${mtColor(t)};min-width:0"><span class="dot" style="background:${mtColor(t)};margin-top:8px;flex:none"></span><span style="min-width:0"><b style="${t.status === 'done' ? 'text-decoration:line-through;font-weight:500' : ''}">${esc(t.title || '')}</b>${mtNew(t) ? ` <span class="badge b-amber">${tx('ملاحظة جديدة', 'New note')}</span>` : ''}${t.fromAgent && !(t.seen || {})[mtMe()] ? ` <span class="badge b-blue">${tx('جديد من الوكيل', 'New from agent')}</span>` : ''}${t.decision && t.decision.type ? ` <span class="badge">${tx(DEC[t.decision.type][0], DEC[t.decision.type][1])}</span>` : ''}<span class="stat-l" style="display:block;color:var(--muted)">${[tx((PR[t.prio] || PR.info)[0], (PR[t.prio] || PR.info)[1]), esc(t.src || ''), t.status === 'done' ? tx('مكتملة', 'Done') : mtDue(t), (t.notes || []).length ? tx(`${t.notes.length} ملاحظة`, `${t.notes.length} notes`) : ''].filter(Boolean).join(' · ')}</span></span></span></div>`;
    return `<div class="card"><div class="wk-h" style="gap:8px;flex-wrap:wrap"><h3 style="margin:0">${tx('المهام والتنبيهات', 'Tasks and alerts')} ${open ? `<span class="badge b-amber">${open}</span>` : ''}${fresh ? ` <span class="badge b-red">${tx(`${fresh} ملاحظة جديدة`, `${fresh} new`)}</span>` : ''}</h3><div style="display:flex;gap:6px;flex-wrap:wrap"><button class="btn sm" onclick="mtEdit()">${tx('مهمة جديدة', 'New task')}</button><button class="btn sec sm" onclick="mtImport()">${tx('استيراد مقترحات', 'Import proposals')}</button></div></div>
      ${prop.length ? `<div style="background:#f4f1fb;border:1px solid #ddd5f3;border-radius:12px;padding:10px 12px;margin:10px 0"><div class="wk-h" style="gap:8px"><b>${tx('مقترحات وكيل المراسلات', 'Proposed by the correspondence agent')} (${prop.length})</b><button class="btn sec sm" onclick="mtAcceptAll()">${tx('قبول الكل', 'Accept all')}</button></div>${prop.sort(mtSort).map(t => `<div class="task" style="gap:8px"><span style="min-width:0"><b>${esc(t.title || '')}</b><span class="stat-l" style="display:block">${[tx((PR[t.prio] || PR.info)[0], (PR[t.prio] || PR.info)[1]), esc(t.src || ''), mtDue(t)].filter(Boolean).join(' · ')}${t.need ? ' — ' + esc(t.need) : ''}</span></span><span style="white-space:nowrap"><button class="btn sm" onclick="mtAccept('${t.id}')">${tx('قبول', 'Accept')}</button> <button class="btn sec sm" onclick="mtReject('${t.id}')">${tx('رفض', 'Reject')}</button></span></div>`).join('')}</div>` : ''}
      ${act.length ? act.map(row).join('') : `<p class="stat-l">${tx('لا توجد مهام.', 'No tasks.')}</p>`}
      ${sysAlerts.length ? `<div style="margin-top:12px;border-top:1px solid var(--line);padding-top:8px"><div class="stat-l" style="margin-bottom:4px">${tx('تنبيهات النظام', 'System alerts')}</div>${sysAlerts.map(a => `<div class="task"><span style="display:flex;align-items:center;color:var(--red)"><span class="dot" style="background:var(--red)"></span>${esc(a)}</span></div>`).join('')}</div>` : ''}
      ${arch.length ? `<p style="margin:10px 0 0"><a href="javascript:void 0" onclick="mtArch()">${tx('الأرشيف', 'Archive')} (${arch.length})</a></p>` : ''}</div>`;
  }
  window.mtArch = function () {
    const arch = (MT.list || []).filter(t => !t.proposed && (t.deleted || mtOld(t)));
    modal(tx('أرشيف المهام', 'Task archive'), arch.map(t => `<div class="task" style="gap:8px"><span><b>${esc(t.title || '')}</b><span class="stat-l" style="display:block">${t.deleted ? tx('محذوفة', 'Deleted') + ' · ' + esc(t.deletedBy || '') + ' · ' + fmtDate(t.deletedAt) : tx('مكتملة', 'Done') + ' · ' + fmtDate(t.doneAt)}</span></span><button class="btn sec sm" onclick="mtRestore('${t.id}')">${tx('استرجاع', 'Restore')}</button></div>`).join('') || `<p class="stat-l">—</p>`, `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  window.mtRestore = async function (id) { const t = mtGet(id); if (!t) return; const n = Object.assign({}, t, { deleted: false, status: t.deleted ? t.status : 'progress', doneAt: t.deleted ? t.doneAt : null }); if (await mtPut(id, n)) { closeModal(); render(); } };
  window.mtEdit = function (id) {
    const t = id ? mtGet(id) : { prio: 'important' };
    modal(id ? tx('تعديل المهمة', 'Edit task') : tx('مهمة جديدة', 'New task'), `<div class="form">
      ${fld(tx('العنوان', 'Title'), `<input id="mt-t" value="${esc(t.title || '')}">`, { req: 1, full: 1 })}
      ${fld(tx('المطلوب', 'What is needed'), `<textarea id="mt-n" rows="3">${esc(t.need || '')}</textarea>`, { full: 1 })}
      ${fld(tx('المصدر (الجهة / المرسل)', 'Source'), `<input id="mt-s" value="${esc(t.src || '')}">`)}
      ${fld(tx('الموعد النهائي', 'Deadline'), `<input id="mt-d" type="date" value="${esc(t.due || '')}">`)}
      ${fld(tx('الأولوية', 'Priority'), `<select id="mt-p">${Object.keys(PR).map(k => `<option value="${k}" ${t.prio === k ? 'selected' : ''}>${tx(PR[k][0], PR[k][1])}</option>`).join('')}</select>`)}</div>`,
      `<button class="btn sec" onclick="${id ? `mtOpen('${id}')` : 'closeModal()'}">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="mtSave('${id || ''}')">${tx('حفظ', 'Save')}</button>`);
  };
  window.mtSave = async function (id) {
    const title = document.getElementById('mt-t').value.trim(); if (!title) { toast(tx('العنوان مطلوب', 'Title is required')); return; }
    const base = id ? mtGet(id) : { status: 'new', notes: [], createdAt: new Date().toISOString(), createdBy: mtName(), createdRole: mtMe(), seen: {} };
    const t = Object.assign({}, base, { title, need: document.getElementById('mt-n').value.trim(), src: document.getElementById('mt-s').value.trim(), due: document.getElementById('mt-d').value, prio: document.getElementById('mt-p').value });
    const nid = id || ('mt' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6));
    if (await mtPut(nid, t)) { if (id) mtOpen(id); else { closeModal(); render(); } }
  };
  window.mtOpen = async function (id) {
    const t = mtGet(id); if (!t) return;
    if (mtNew(t) || !(t.seen || {})[mtMe()]) { const s = Object.assign({}, t.seen || {}); s[mtMe()] = new Date().toISOString(); mtPut(id, Object.assign({}, t, { seen: s })).then(() => scheduleRender()); }
    const d = t.decision || {}; const done = t.status === 'done';
    modal(esc(t.title || ''), `<p class="stat-l">${[tx((PR[t.prio] || PR.info)[0], (PR[t.prio] || PR.info)[1]), esc(t.src || ''), mtDue(t), done ? tx('مكتملة', 'Done') + ' ' + fmtDate(t.doneAt) : ''].filter(Boolean).join(' · ')}</p>
      ${t.need ? `<p style="white-space:pre-wrap">${esc(t.need)}</p>` : ''}
      ${t.review ? `<p class="stat-l">${tx('مراجعة الوكلاء:', 'Agents\' review:')} ${esc(t.review)}</p>` : ''}
      <div class="form" style="margin-top:8px">${fld(tx('القرار', 'Decision'), `<select id="mt-dt"><option value="">—</option>${Object.keys(DEC).map(k => `<option value="${k}" ${d.type === k ? 'selected' : ''}>${tx(DEC[k][0], DEC[k][1])}</option>`).join('')}</select>`)}${fld(tx('المكلّف', 'Assignee'), `<input id="mt-da" value="${esc(d.assignee || '')}">`)}${fld(tx('موعد التنفيذ', 'Due'), `<input id="mt-dd" type="date" value="${esc(d.due || '')}">`)}</div>
      <div style="display:flex;justify-content:flex-end;margin-top:6px"><button class="btn sec sm" onclick="mtDecide('${id}')">${tx('حفظ القرار', 'Save decision')}</button></div>${d.by ? `<p class="stat-l">${tx('آخر قرار:', 'Last decision:')} ${esc(d.by)} · ${fmtDate(d.at)}</p>` : ''}
      <h4 style="margin:14px 0 6px">${tx('الملاحظات والتوصيات', 'Notes and recommendations')}</h4>
      <div style="max-height:240px;overflow:auto">${(t.notes || []).map(n => `<div style="border:1px solid var(--line);border-radius:10px;padding:8px 10px;margin-bottom:6px;background:${n.role === mtMe() ? '#f7f5fd' : '#fff'}"><div class="stat-l">${esc(n.by || '')} — ${rl2(n.role)} · ${esc(String(n.at || '').slice(0, 16).replace('T', ' '))}</div><div style="white-space:pre-wrap">${esc(n.text || '')}</div></div>`).join('') || `<p class="stat-l">${tx('لا توجد ملاحظات بعد.', 'No notes yet.')}</p>`}</div>
      <textarea id="mt-x" rows="3" style="width:100%;margin-top:6px" placeholder="${tx('اكتب ملاحظتك أو توصيتك…', 'Write your note or recommendation…')}"></textarea>`,
      `<button class="btn sec" onclick="mtDel('${id}')" style="color:var(--red)">${tx('حذف', 'Delete')}</button><button class="btn sec" onclick="mtEdit('${id}')">${tx('تعديل', 'Edit')}</button><button class="btn sec" onclick="mtDone('${id}')">${done ? tx('إعادة فتح', 'Reopen') : tx('مكتملة', 'Mark as done')}</button><button class="btn" onclick="mtSend('${id}')">${tx('إرسال', 'Send')}</button>`);
  };
  window.mtSend = async function (id) {
    const t = mtGet(id), v = document.getElementById('mt-x').value.trim(); if (!t) return; if (!v) { toast(tx('اكتب الملاحظة أولاً', 'Write a note first')); return; }
    const now = new Date().toISOString(); const s = Object.assign({}, t.seen || {}); s[mtMe()] = now;
    const n = Object.assign({}, t, { notes: (t.notes || []).concat([{ by: mtName(), role: mtMe(), at: now, text: v }]), seen: s, status: t.status === 'new' ? 'progress' : t.status });
    if (await mtPut(id, n)) { toast(tx('أُرسلت الملاحظة', 'Note sent')); mtOpen(id); scheduleRender(); }
  };
  window.mtDecide = async function (id) {
    const t = mtGet(id); if (!t) return; const type = document.getElementById('mt-dt').value;
    const n = Object.assign({}, t, { decision: type ? { type, assignee: document.getElementById('mt-da').value.trim(), due: document.getElementById('mt-dd').value, by: mtName() + ' — ' + rl2(mtMe()), at: new Date().toISOString() } : null, status: t.status === 'new' ? 'progress' : t.status });
    if (await mtPut(id, n)) { toast(tx('حُفظ القرار', 'Decision saved')); mtOpen(id); scheduleRender(); }
  };
  window.mtDone = async function (id) {
    const t = mtGet(id); if (!t) return; const done = t.status === 'done';
    if (await mtPut(id, Object.assign({}, t, { status: done ? 'progress' : 'done', doneAt: done ? null : new Date().toISOString(), doneBy: done ? null : mtName() }))) { closeModal(); render(); }
  };
  window.mtDel = async function (id) {
    const t = mtGet(id); if (!t) return; if (!(await confirmBox(tx('حذف المهمة؟ تنتقل إلى الأرشيف ويمكن استرجاعها.', 'Delete the task? It will be moved to the archive.')))) { mtOpen(id); return; }
    if (await mtPut(id, Object.assign({}, t, { deleted: true, deletedBy: mtName(), deletedAt: new Date().toISOString() }))) { closeModal(); render(); }
  };
  window.mtAccept = async function (id, quiet) { const t = mtGet(id); if (!t) return; const n = Object.assign({}, t, { proposed: false, acceptedBy: mtName(), acceptedAt: new Date().toISOString() }); if (await mtPut(id, n) && !quiet) render(); };
  window.mtAcceptAll = async function () { for (const t of (MT.list || []).filter(x => x.proposed && !x.deleted)) await mtAccept(t.id, true); render(); };
  window.mtReject = async function (id) { const t = mtGet(id); if (!t) return; if (await mtPut(id, Object.assign({}, t, { deleted: true, deletedBy: mtName(), deletedAt: new Date().toISOString() }))) render(); };
  /* proposals prepared by the daily correspondence review: one task per line, fields separated by TAB or "|":
     title | what is needed | source | deadline YYYY-MM-DD | priority (عاجل/مهم/للعلم) */
  window.mtImport = function () {
    modal(tx('استيراد مقترحات وكيل المراسلات', 'Import agent proposals'), `<p class="stat-l">${tx('الصق الصفوف من تبويب «مهام الموقع» في سجل الاجتماعات والمراسلات. كل سطر مهمة، والحقول: العنوان | المطلوب | المصدر | الموعد | الأولوية. تدخل كمقترحات تقبلها أو ترفضها.', 'Paste rows from the “site tasks” tab. One task per line: title | needed | source | deadline | priority.')}</p><textarea id="mt-imp" rows="9" style="width:100%" dir="auto"></textarea>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="mtImportGo()">${tx('استيراد', 'Import')}</button>`);
  };
  window.mtImportGo = async function () {
    const lines = document.getElementById('mt-imp').value.split(/\r?\n/).map(l => l.trim()).filter(Boolean); let n = 0, dup = 0;
    const have = new Set((MT.list || []).map(t => (t.title || '').trim()));
    for (const l of lines) {
      const f = l.split(/\t|\s*\|\s*/).map(x => x.trim()); const title = f[0]; if (!title || /^(العنوان|title)$/i.test(title)) continue;
      if (have.has(title)) { dup++; continue; }
      const pr = /عاجل|urgent/i.test(f[4] || '') ? 'urgent' : /علم|info/i.test(f[4] || '') ? 'info' : 'important';
      const due = /^\d{4}-\d{2}-\d{2}/.test(f[3] || '') ? f[3].slice(0, 10) : '';
      const ok = await mtPut('mt' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6), { title, need: f[1] || '', src: f[2] || '', due, prio: pr, status: 'new', proposed: true, notes: [], seen: {}, createdAt: new Date().toISOString(), createdBy: tx('وكيل المراسلات', 'Correspondence agent'), createdRole: 'agent' });
      if (ok) { n++; have.add(title); }
    }
    closeModal(); toast(tx(`أُضيف ${n} مقترحاً${dup ? '، وتُجوهل ' + dup + ' مكرراً' : ''}`, `${n} proposals added`)); render();
  };
  const _pOverview = pOverview;
  pOverview = function () {
    if (!mtStaff()) return _pOverview();
    const _aa = admAlerts; const sys = _aa(); let html;
    admAlerts = () => []; try { html = _pOverview(); } finally { admAlerts = _aa; }
    const empty = `<div class="card"><h3>${tx('التنبيهات', 'Alerts')}</h3><p class="stat-l">${tx('لا توجد تنبيهات.', 'No alerts.')}</p></div>`;
    return html.includes(empty) ? html.replace(empty, mtCard(sys)) : html + mtCard(sys);
  };

  /* add the page to the administrator menu */
  if (Array.isArray(PORTAL) && !PORTAL.some(p => p[0] === 'users')) { const i = PORTAL.findIndex(p => p[0] === 'settings'); PORTAL.splice(i < 0 ? PORTAL.length : i, 0, ['users', 'الصلاحيات', 'Permissions']); }
  /* ---------- Hosting venues of the local competition (flow/hosts): set by the administrator or the delegate,
     shown to the skill expert and to the competitor on their home page ---------- */
  const hostDoc = () => flowGet('hosts', { map: {} });
  const hostOf = n => ((hostDoc().map || {})[n] || {});
  window.hostSet = async function (n, k, v) {
    const d = JSON.parse(JSON.stringify(hostDoc())); delete d.id; d.map = d.map || {}; d.map[n] = Object.assign({}, d.map[n] || {}, { [k]: String(v || '').trim() });
    if (!d.map[n].host && !d.map[n].region) delete d.map[n];
    await Store.put('flow', 'hosts', d); render();
  };
  function admHostPart() {
    const m = hostDoc().map || {}; const names = [...new Set(Object.values(m).map(x => x.host).filter(Boolean))];
    const by = {}; Object.keys(m).forEach(n => { if (m[n].host) (by[m[n].host] = by[m[n].host] || []).push(n); });
    return `<div class="card">
      ${Object.keys(by).length ? `<div class="toolbar" style="flex-wrap:wrap">${Object.keys(by).map(h => `<span class="badge b-blue" style="font-size:13px;padding:5px 10px">${esc(h)}: ${by[h].sort().join('، ')}</span>`).join('')}</div>` : ''}
      <datalist id="host-dl">${names.map(h => `<option value="${esc(h)}">`).join('')}</datalist>
      <div class="tbl-wrap"><table class="bq-tbl"><thead><tr><th>${tx('المهارة', 'Skill')}</th><th>${tx('مقر الاستضافة', 'Hosting venue')}</th><th>${tx('المنطقة', 'Region')}</th></tr></thead><tbody>${allSk().map(s => { const x = m[s.n] || {}; return `<tr><td>${s.n} ${skCell(s)}</td><td><input list="host-dl" value="${esc(x.host || '')}" style="min-width:220px" placeholder="${tx('مثال: الكلية التقنية بـ…', 'e.g. Technical College of …')}" onchange="hostSet('${s.n}','host',this.value)"></td><td><select onchange="hostSet('${s.n}','region',this.value)"><option value="">—</option>${REGIONS.map(r => `<option value="${r[0]}" ${x.region === r[0] ? 'selected' : ''}>${tx(r[1], r[2])}</option>`).join('')}</select></td></tr>`; }).join('')}</tbody></table></div></div>`;
  }
  /* ---------- Committees (flow/roles__committees): one national formation for all plans; administrator and
     official delegate only (the "roles" prefix is not readable by experts or competitors). Names live in the
     database only; this file carries roles and duties, never names. ---------- */
  const CMT_DEF = [
    { k: 'main', ar: 'اللجنة الرئيسية', en: 'Main committee', roles: ['رئيساً', 'عضو', 'عضو'], tasks: `# التخطيط والاعتماد
إقرار الخطة الزمنية لأعمال المسابقة ومراحلها المختلفة.
اعتماد أنظمة المسابقة ومعايير التقييم والخطط الخاصة بها.
اعتماد مشروع ميزانية المسابقة وبنود الصرف المالية.
# تشكيل اللجان والإشراف
الموافقة على اللجان الفرعية ومهامها ورؤسائها.
تشكيل اللجان وفرق العمل واعتماد مهامها والإشراف على كافة أعمال المسابقة.
اعتماد الضوابط المؤهلة للترشيح ومعايير تقييم الطلبات.
# النتائج والجوائز
اعتماد النتائج النهائية للمسابقة والفائزين.
إصدار قرارات منح الجوائز وإقرار مجالات منحها.
# اتخاذ القرارات وحل الطوارئ
اتخاذ القرارات اللازمة لحل المواقف الطارئة التي قد تطرأ أثناء التنفيذ.
دراسة مقترحات تطوير المسابقة واعتماد برنامج الحفل الختامي.
اعتماد الخطط الإعلامية والتعريف بالمسابقة على المستوى المحلي.` },
    { k: 'tech', ar: 'اللجنة الفنية', en: 'Technical committee', roles: ['رئيس اللجنة'], tasks: `# وضع المعايير وإعداد الاختبارات
إعداد الاختبارات الفنية للمسابقات المحلية، والتأكد من مواءمتها مع معايير المسابقات العالمية.
تحديد الاختبارات التخصصية والمهارات المطلوبة لكل مجال من مجالات المسابقة.
وضع آلية فرز المتقدمين.
# الإشراف على التحكيم واعتماد النتائج
الإشراف على لجان التحكيم لضمان تطبيق المعايير الدولية وضمان أفضل تقييم للمتسابقين.
إعلان النتائج النهائية وأسماء الفائزين.
# الإشراف الفني على التجهيزات
الإشراف على تجهيز الورش ومقرات المنافسة والتأكد من مطابقتها للاشتراطات الفنية المطلوبة.
متابعة تحديث قوائم البنية التحتية والاحتياجات الفنية اللازمة للمشاركة في المسابقات.
# التنسيق مع الخبراء والجهات الدولية
الارتباط بالمسؤولين الفنيين والخبراء المحليين والدوليين لضمان جودة التنظيم الفني.
تأهيل الخبراء والمحكمين وتنمية قدراتهم للمنافسة وفق المعايير العالمية.` },
    { k: 'org', ar: 'اللجنة التنظيمية', en: 'Organising committee', roles: ['رئيس اللجنة', 'عضو', 'المسؤول المالي', 'المسؤول الإداري', 'مسؤول المشتريات', 'مسؤول إعلامي'], tasks: `# التجهيزات والبيئة التنافسية
التأكد من تجهيز مقرات المنافسة (الورش والقاعات) وفق الاشتراطات والمعايير المطلوبة، وتهيئة البيئة المناسبة لإجراء الفعاليات.
# الجداول والترتيبات اللوجستية
تنظيم جداول المنافسات، وتأمين المسارات المخططة للفعاليات وفق البرنامج المعتمد، وتنسيق أماكن إقامة المسابقة والأجهزة والأدوات والخامات اللازمة.
تنظيم الحفل الختامي.
# المشاركون والوفود
استقبال المتسابقين والمحكمين والوفود، وتنظيم عملية تسجيلهم وتوزيعهم على فروع المسابقة، ومتابعة احتياجاتهم خلال فترة المنافسة.
تنظيم الأنشطة الجانبية والجلسات التعريفية وورش العمل المصاحبة للمسابقة، والتنسيق مع الجهات المشاركة والراعية.
# انسيابية التنفيذ الميداني
متابعة سير العمل اليومي في مواقع المنافسة، وحل أي عقبات لوجستية طارئة، والتنسيق مع اللجان الأخرى لضمان تكامل الأدوار.
# الإعلام والترويج
الإشراف على المركز الإعلامي للمسابقة وتزويد وسائل الإعلام بالأخبار والتغطيات.
التعاون مع إدارات العلاقات العامة والإعلام لتغطية المسابقات المحلية والترويج لها، وتغطية مشاركات المتسابقين في المسابقات الإقليمية والعالمية.
تطبيق الخطط الإعلامية المعتمدة للتعريف بالمسابقة وإبراز أهدافها، وإبراز دور التدريب التقني والمهني في المجتمع.
# الشؤون المالية والميزانية
وضع الميزانية التقديرية للمسابقة والمراقبة المالية لخطة سير العمل.
توفير كافة الاحتياجات الخاصة بالمسابقة وفق أوجه الصرف المعتمدة، والرفع بعد الانتهاء من المسابقة بالمصروفات ومستندات إثبات السداد.` }
  ];
  const cmtStaff = () => role() === 'admin' || role() === 'od';
  const cmtSaved = () => { const d = flowGet('roles__committees', null) || {}; return { c: d.c || {}, sk: d.sk || {}, safety: d.safety || {} }; };
  /* edits are kept as a draft on this screen until «حفظ التعديلات» is pressed */
  const cmtDoc = () => state.cmtDraft ? state.cmtDraft : JSON.parse(JSON.stringify(cmtSaved()));
  const cmtC = (d, k) => { const def = CMT_DEF.find(x => x.k === k); const c = d.c[k] || {}; return { members: c.members || def.roles.map(r => ({ name: '', role: r, note: '' })), tasks: c.tasks != null ? c.tasks : def.tasks }; };
  const cmtSkills = () => { const set = new Set(); Store.list('plans').forEach(raw => { const p = upgradePlan(raw); (p.cities || []).forEach(c => (c.skills || []).forEach(k => set.add(k.n))); }); const all = allSk(); return set.size ? all.filter(s => set.has(s.n)) : all; };
  const cmtHosts = () => [...new Set(Object.values(hostDoc().map || {}).map(x => x.host).filter(Boolean))];
  const cmtChief = (d, n) => { const o = (d.sk[n] || {}).chief; return o != null && o !== '' ? o : (curExpert(n).name || ''); };
  async function cmtSave(d) { state.cmtDraft = d; render(); }
  window.cmtCommit = async function () { const d = state.cmtDraft; if (!d) return; document.querySelectorAll('[id^="cmt-t-"]').forEach(el => { const k = el.id.slice(6); const c = cmtC(d, k); c.tasks = el.value.replace(/[<>]/g, ''); d.c[k] = c; });
    try { await Store.put('flow', 'roles__committees', { v: 1, c: d.c, sk: d.sk, safety: d.safety }); state.cmtDraft = null; toast(tx('حُفظت التعديلات', 'Changes saved')); render(); } catch (e) {} };
  window.cmtCancel = function () { state.cmtDraft = null; render(); };
  window.cmtM = async function (k, i, f, v) { const d = cmtDoc(); const c = cmtC(d, k); c.members = c.members.map(x => Object.assign({}, x)); if (!c.members[i]) return; c.members[i][f] = String(v || '').trim(); d.c[k] = c; await cmtSave(d); };
  window.cmtAdd = async function (k) { const d = cmtDoc(); const c = cmtC(d, k); c.members = c.members.concat([{ name: '', role: 'عضو', note: '' }]); d.c[k] = c; await cmtSave(d); };
  window.cmtDel = async function (k, i) { if (!(await confirmBox(tx('حذف هذا العضو من اللجنة؟', 'Remove this member?')))) return; const d = cmtDoc(); const c = cmtC(d, k); c.members = c.members.filter((x, j) => j !== i); d.c[k] = c; await cmtSave(d); };
  window.cmtTasks = async function (k) { const el = document.getElementById('cmt-t-' + k); if (!el) return; const d = cmtDoc(); const c = cmtC(d, k); c.tasks = el.value.replace(/[<>]/g, ''); d.c[k] = c; await cmtSave(d); };
  window.cmtSk = async function (n, f, v) { const d = cmtDoc(); d.sk[n] = Object.assign({}, d.sk[n] || {}, { [f]: String(v || '').trim() }); await cmtSave(d); };
  window.cmtSafe = async function (i, v) { const h = cmtHosts()[i]; if (!h) return; const d = cmtDoc(); d.safety[h] = String(v || '').trim(); await cmtSave(d); };
  const cmtTasksHTML = txt => { let h = '', open = false; String(txt || '').split('\n').map(x => x.trim()).filter(Boolean).forEach(l => { if (l[0] === '#') { if (open) h += '</ul>'; h += `<b>${esc(l.slice(1).trim())}</b>`; open = false; } else { if (!open) { h += '<ul style="margin:2px 0 8px;padding-inline-start:18px">'; open = true; } h += `<li>${esc(l)}</li>`; } }); return h + (open ? '</ul>' : ''); };
  function admCmtPart() {
    const d = cmtDoc(); const inp = (v, on, ph, w) => `<input value="${esc(v || '')}" placeholder="${esc(ph || '')}" style="min-width:${w || 150}px" onchange="${on}">`;
    const card = def => { const c = cmtC(d, def.k);
      return `<div class="card" style="margin-top:16px"><div class="wk-h"><h3 style="margin:0">${esc(tx(def.ar, def.en))}</h3><button class="btn sec sm" onclick="cmtAdd('${def.k}')">+ ${tx('عضو', 'Member')}</button></div>
        <div class="tbl-wrap" style="margin-top:8px"><table class="bq-tbl"><thead><tr><th>${tx('الاسم', 'Name')}</th><th>${tx('الصفة', 'Role')}</th><th>${tx('ملاحظات', 'Notes')}</th><th></th></tr></thead><tbody>${c.members.map((m, i) => `<tr><td>${inp(m.name, `cmtM('${def.k}',${i},'name',this.value)`, tx('الاسم', 'Name'), 200)}</td><td>${inp(m.role, `cmtM('${def.k}',${i},'role',this.value)`, '', 130)}</td><td>${inp(m.note, `cmtM('${def.k}',${i},'note',this.value)`, '', 200)}</td><td><button class="btn sec sm" onclick="cmtDel('${def.k}',${i})">×</button></td></tr>`).join('')}</tbody></table></div>
        ${def.k === 'tech' ? `<h4 style="margin:16px 0 6px">${tx('أعضاء اللجنة الفنية حسب المهارة', 'Technical members per skill')}</h4>
        <div class="tbl-wrap"><table class="bq-tbl"><thead><tr><th>${tx('المهارة', 'Skill')}</th><th>${tx('كبير الخبراء', 'Chief Expert')}</th><th>${tx('نائب كبير الخبراء', 'Deputy Chief Expert')}</th><th>${tx('مدير الورشة', 'Workshop Manager')}</th><th>${tx('عضو فني من الجهة المستضيفة', 'Host technical member')}</th></tr></thead><tbody>${cmtSkills().map(s => { const x = d.sk[s.n] || {}; return `<tr><td>${s.n} ${skCell(s)}</td><td>${inp(x.chief, `cmtSk('${s.n}','chief',this.value)`, curExpert(s.n).name || tx('لا يوجد خبير معتمد', 'No approved expert'), 170)}</td><td>${inp(x.deputy, `cmtSk('${s.n}','deputy',this.value)`, '', 150)}</td><td>${inp(x.wm, `cmtSk('${s.n}','wm',this.value)`, '', 150)}</td><td>${inp(x.host, `cmtSk('${s.n}','host',this.value)`, '', 150)}</td></tr>`; }).join('')}</tbody></table></div>` : ''}
        <details style="margin-top:12px"><summary style="cursor:pointer;font-weight:600">${tx('مهام اللجنة', 'Duties')}</summary><div style="margin-top:8px;font-size:13.5px">${cmtTasksHTML(c.tasks)}</div>
          <textarea id="cmt-t-${def.k}" rows="8" style="width:100%" onchange="cmtTasks('${def.k}')">${esc(c.tasks)}</textarea></details></div>`; };
    const hosts = cmtHosts();
    const dirty = !!state.cmtDraft; const bar = `<div style="display:flex;gap:8px;justify-content:flex-end;align-items:center;margin-top:12px">${dirty ? `<span class="badge b-amber">${tx('تعديلات غير محفوظة', 'Unsaved changes')}</span><button class="btn sec" onclick="cmtCancel()">${tx('تراجع', 'Discard')}</button>` : ''}<button class="btn" ${dirty ? '' : 'disabled'} onclick="cmtCommit()">${dirty ? tx('حفظ التعديلات', 'Save changes') : tx('محفوظة', 'Saved')}</button></div>`;
    return `${bar}
      ${CMT_DEF.map(card).join('')}
      <div class="card" style="margin-top:16px"><h3>${tx('مسؤول السلامة في كل مقر', 'Safety officer per venue')}</h3>${hosts.length ? `<div class="tbl-wrap"><table class="bq-tbl"><thead><tr><th>${tx('المقر', 'Venue')}</th><th>${tx('مسؤول السلامة', 'Safety officer')}</th></tr></thead><tbody>${hosts.map((h, i) => `<tr><td>${esc(h)}</td><td>${inp(d.safety[h], `cmtSafe(${i},this.value)`, tx('الاسم', 'Name'), 220)}</td></tr>`).join('')}</tbody></table></div>` : `<p class="stat-l">—</p>`}</div>${bar}`;
  }
  /* printed inside the existing "Governance and roles" section of the plan report, with the report's own table style */
  window.cmtReportHTML = function (t, p) {
    try {
      if (!cmtStaff()) return ''; const d = cmtSaved(); const e = v => esc(v || '—'); let h = '';
      const planSk = new Set(); ((p && p.cities) || []).forEach(c => (c.skills || []).forEach(k => planSk.add(k.n)));
      const planHosts = new Set(((p && p.cities) || []).map(c => c.host).filter(Boolean));
      CMT_DEF.forEach(def => { const c = cmtC(d, def.k);
        h += `<table><thead><tr><th colspan="3">${t(def.ar, def.en)}</th></tr><tr><th>${t('الاسم', 'Name')}</th><th>${t('الصفة', 'Role')}</th><th>${t('ملاحظات', 'Notes')}</th></tr></thead><tbody>${c.members.map(m => `<tr><td>${e(m.name)}</td><td>${e(m.role)}</td><td>${esc(m.note || '')}</td></tr>`).join('')}</tbody></table>`;
        if (def.k === 'tech') { const sk = cmtSkills().filter(s => !planSk.size || planSk.has(s.n));
          h += `<table><thead><tr><th>${t('المهارة', 'Skill')}</th><th>${t('كبير الخبراء', 'Chief Expert')}</th><th>${t('نائب كبير الخبراء', 'Deputy Chief Expert')}</th><th>${t('مدير الورشة', 'Workshop Manager')}</th><th>${t('عضو فني من الجهة المستضيفة', 'Host technical member')}</th></tr></thead><tbody>${sk.map(s => { const x = d.sk[s.n] || {}; return `<tr><td>${s.n} ${skCell(s)}</td><td>${e(cmtChief(d, s.n))}</td><td>${e(x.deputy)}</td><td>${e(x.wm)}</td><td>${e(x.host)}</td></tr>`; }).join('')}</tbody></table>`; } });
      const hosts = cmtHosts().filter(x => !planHosts.size || planHosts.has(x));
      if (hosts.length) h += `<table><thead><tr><th>${t('المقر', 'Venue')}</th><th>${t('مسؤول السلامة', 'Safety officer')}</th></tr></thead><tbody>${hosts.map(x => `<tr><td>${esc(x)}</td><td>${e(d.safety[x])}</td></tr>`).join('')}</tbody></table>`;
      h += `<table><thead><tr><th>${t('اللجنة', 'Committee')}</th><th>${t('المهام', 'Duties')}</th></tr></thead><tbody>${CMT_DEF.map(def => `<tr><td>${t(def.ar, def.en)}</td><td>${cmtTasksHTML(cmtC(d, def.k).tasks)}</td></tr>`).join('')}</tbody></table>`;
      return h;
    } catch (err) { return ''; }
  };
  admNational = function () {
    const T = admTabs('national', [['plan', 'منشئ خطة المسابقة', 'Plan builder'], ['host', 'مقرات الاستضافة', 'Hosting venues'], ['cmt', 'اللجان', 'Committees'], ['tpl', 'القالب الوطني للتجهيزات', 'National template'], ['boq', 'جداول الكميات', 'Bills of quantities'], ['prep', 'إسناد الاستعداد', 'Preparation delegation']]);
    /* the plan page keeps its own header: it carries «خطة جديدة», the back link and the save buttons */
    const body = T.cur === 'plan' ? pPlans() : T.cur === 'host' ? admHostPart() : T.cur === 'cmt' ? admCmtPart() : T.cur === 'tpl' ? stripPh(pEquipment()) : T.cur === 'boq' ? stripPh(pReq()) : admPrepPart();
    return admHead(tx('المسابقة الوطنية', 'National competition'), tx('خطة المسابقة، ومقرات الاستضافة، والتجهيزات، وجداول الكميات، وإسناد متطلبات الاستعداد للخبراء.', 'Plan, venues, equipment, quantities and delegation.')) + T.html + body;
  };
  if (typeof ADM_PAGES === 'object' && ADM_PAGES) ADM_PAGES.national = admNational;
  if (typeof ADM_PAGES === 'object' && ADM_PAGES && ADM_PAGES.settings) {
    const _admSet = ADM_PAGES.settings;
    ADM_PAGES.settings = function () { const h = _admSet.apply(this, arguments); return role() === 'admin' && h.includes('id="od-e"') ? h + `<div class="card" style="margin-top:16px"><h3>${tx('النسخ الاحتياطية', 'Backups')}</h3><div class="toolbar"><button class="btn sec" onclick="ssBackup()">${tx('تنزيل نسخة احتياطية', 'Download backup')}</button><button class="btn sec" onclick="ssSnaps()">${tx('النسخ اليومية', 'Daily snapshots')}</button></div></div>` : h; };
  }
  const hostNote = n => { const x = hostOf(n); return x.host ? `<div class="conn b-blue" style="margin-bottom:12px">${tx('مقر استضافة المسابقة المحلية للمهارة', 'Local competition venue for skill')} ${esc(n)}: <b>${esc(x.host)}</b></div>` : ''; };
  const afterMain = (h, add) => { if (!add) return h; const i = h.indexOf('<main>'); return i >= 0 ? h.slice(0, i + 6) + add + h.slice(i + 6) : add + h; };

  /* ---------- Large files (> 50 MB) go to Google Drive: administrator / delegate only, resumable upload, one folder per skill,
     shared by link. The site asks Google only for the files it creates itself (drive.file). Folder ids are kept in
     flow/roles__drive (administrator and delegate only). ---------- */
  const DRIVE_MIN = 50 * 1024 * 1024; const G = { tok: null, exp: 0, js: null };
  const gCid = () => (window.SS_CONFIG || {}).GOOGLE_CLIENT_ID || '';
  const gLoad = () => G.js || (G.js = new Promise((res, rej) => { const sc = document.createElement('script'); sc.src = 'https://accounts.google.com/gsi/client'; sc.onload = res; sc.onerror = () => { G.js = null; rej(new Error(tx('تعذّر الاتصال بخدمة Google.', 'Could not reach Google.'))); }; document.head.appendChild(sc); }));
  async function gToken() {
    if (G.tok && Date.now() < G.exp - 60000) return G.tok;
    if (!gCid()) throw new Error(tx('لم يُضبط ربط Google Drive بعد.', 'Google Drive is not connected yet.'));
    await gLoad();
    return new Promise((res, rej) => {
      const tc = google.accounts.oauth2.initTokenClient({ client_id: gCid(), scope: 'https://www.googleapis.com/auth/drive.file',
        callback: r => { if (r && r.access_token) { G.tok = r.access_token; G.exp = Date.now() + (+r.expires_in || 3600) * 1000; res(G.tok); } else rej(new Error(tx('لم يكتمل الدخول إلى Google.', 'Google sign-in was not completed.'))); },
        error_callback: () => rej(new Error(tx('لم يكتمل الدخول إلى Google (قد تكون النافذة المنبثقة محجوبة).', 'Google sign-in was not completed (the pop-up may have been blocked).'))) });
      tc.requestAccessToken();
    });
  }
  async function gApi(path, opt) {
    const t = await gToken(); const o = opt || {};
    const r = await fetch('https://www.googleapis.com/drive/v3/' + path, Object.assign({}, o, { headers: Object.assign({ Authorization: 'Bearer ' + t, 'Content-Type': 'application/json' }, o.headers || {}) }));
    if (!r.ok) throw new Error('Google Drive ' + r.status); return r.status === 204 ? {} : r.json();
  }
  const gFolder = async (name, parent) => (await gApi('files?fields=id', { method: 'POST', body: JSON.stringify(Object.assign({ name, mimeType: 'application/vnd.google-apps.folder' }, parent ? { parents: [parent] } : {})) })).id;
  const gAlive = async id => { try { const r = await gApi('files/' + encodeURIComponent(id) + '?fields=id,trashed'); return !r.trashed; } catch (e) { return false; } };
  async function driveFolderFor(key, label) {
    if (role() === 'expert') { const nm = 'المهارات السعودية — ' + label; const q = encodeURIComponent(`name = '${nm.replace(/'/g, "\\'")}' and mimeType = 'application/vnd.google-apps.folder' and trashed = false`);
      const r = await gApi('files?fields=files(id)&q=' + q); return (r.files && r.files[0] && r.files[0].id) || gFolder(nm); }
    const d = JSON.parse(JSON.stringify(flowGet('roles__drive', null) || {})); delete d.id; d.f = d.f || {}; let ch = false;
    if (!d.root || !(await gAlive(d.root))) { d.root = await gFolder('ملفات موقع المهارات السعودية'); d.f = {}; ch = true; }
    if (!d.f[key] || !(await gAlive(d.f[key]))) { d.f[key] = await gFolder(label, d.root); ch = true; }
    if (ch) await Store.put('flow', 'roles__drive', { root: d.root, f: d.f }); return d.f[key];
  }
  function driveTarget() {
    let n = null; if (route() === 'portal-files') { const ss = state.flSk; if (Array.isArray(ss) && ss.length === 1) n = ss[0]; } else if (state.flowSkill) n = state.flowSkill;
    const s = n && SKILLS.find(x => x.n === n); return s ? { key: s.n, label: `${s.n} ${s.ar} — ${s.en}` } : { key: 'shared', label: 'مشترك' };
  }
  const mb = b => b >= 1073741824 ? (b / 1073741824).toFixed(2) + ' GB' : Math.round(b / 1048576) + ' MB';
  const DSRV = { v: null };
  async function driveSrv() { if (DSRV.v == null) { try { const r = await sb.rpc('drive_status'); DSRV.v = !!(r.data && r.data.connected); } catch (e) { DSRV.v = false; } } return DSRV.v; }
  async function driveUpload(f) {
    const srv = role() === 'expert' && await driveSrv(); let tg = driveTarget(); if (role() === 'expert' && tg.key === 'shared') { const n = (viewerSkills() || [])[0]; if (n) tg = { key: n, label: n }; }
    if (!srv) await gToken();
    modal(tx('رفع إلى Google Drive', 'Uploading to Google Drive'), `<p><b>${esc(f.name)}</b> · <span dir="ltr">${mb(f.size)}</span></p><progress id="dr-p" max="100" value="0" style="width:100%;height:18px"></progress><p class="stat-l" id="dr-t" dir="ltr">0%</p>`, '');
    const prog = sent => { const p = document.getElementById('dr-p'), t = document.getElementById('dr-t'); const pc = Math.floor(sent / f.size * 100); if (p) p.value = pc; if (t) t.textContent = pc + '% · ' + mb(sent) + ' / ' + mb(f.size); };
    try {
      let loc;
      if (srv) { const b = await sb.rpc('drive_begin', { p_n: tg.key, p_name: f.name, p_size: f.size, p_type: f.type || 'application/octet-stream', p_origin: location.origin }); loc = b.data && b.data.ok && b.data.url; if (!loc) throw new Error(tx('تعذّر فتح الرفع إلى Google Drive.', 'Could not start the upload to Google Drive.')); }
      else { const folder = await driveFolderFor(tg.key, tg.label); const tok = await gToken();
        const init = await fetch('https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id', { method: 'POST', headers: { Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': f.type || 'application/octet-stream', 'X-Upload-Content-Length': String(f.size) }, body: JSON.stringify({ name: f.name, parents: [folder] }) });
        loc = init.ok && init.headers.get('Location'); if (!loc) throw new Error('Google Drive ' + init.status); }
      const CH = 16 * 1024 * 1024; let off = 0, id = null, fails = 0;
      const next = r => { const m = /bytes=0-(\d+)/.exec(r.headers.get('Range') || ''); return m ? +m[1] + 1 : null; };
      while (!id) {
        const end = Math.min(off + CH, f.size); let r;
        try { r = await fetch(loc, { method: 'PUT', headers: { 'Content-Range': `bytes ${off}-${end - 1}/${f.size}` }, body: f.slice(off, end) }); }
        catch (e) {
          if (++fails > 8) throw new Error(tx('انقطع الاتصال أثناء الرفع.', 'Connection lost during upload.'));
          await new Promise(z => setTimeout(z, 2000 * fails));
          try { const q = await fetch(loc, { method: 'PUT', headers: { 'Content-Range': `bytes */${f.size}` } }); if (q.status === 200 || q.status === 201) { id = (await q.json()).id; break; } if (q.status === 308) { const n = next(q); if (n != null) off = n; } } catch (e2) {}
          continue;
        }
        if (r.status === 200 || r.status === 201) { id = (await r.json()).id; break; }
        if (r.status === 308) { const n = next(r); off = n != null ? n : end; fails = 0; prog(off); continue; }
        if (r.status >= 500 && ++fails <= 8) { await new Promise(z => setTimeout(z, 2000 * fails)); continue; }
        throw new Error('Google Drive ' + r.status);
      }
      prog(f.size);
      if (srv) { const shr = window.SS_DRIVE_SHARE !== false; const d = await sb.rpc('drive_done', { p_n: tg.key, p_id: id, p_share: shr }); if (!(d.data && d.data.ok)) throw new Error(tx('رُفع الملف ولم تكتمل مشاركته.', 'Uploaded, but sharing was not completed.')); closeModal(); return { name: f.name, size: f.size, at: todayISO(), url: d.data.url, drive: id, sec: tg.key, priv: !shr }; }
      await gApi('files/' + encodeURIComponent(id) + '/permissions', { method: 'POST', body: JSON.stringify({ role: 'reader', type: 'anyone' }) });
      closeModal();
      return { name: f.name, size: f.size, at: todayISO(), url: 'https://drive.google.com/file/d/' + id + '/view', drive: id };
    } catch (e) { closeModal(); throw e; }
  }
  const upReason = e => { const m = String((e && e.message) || ''); return /maximum allowed size|too large|413/i.test(m) ? tx('حجم الملف يتجاوز الحد المسموح (50 م.ب).', 'The file exceeds the size limit (50 MB).') : /row-level security|mime|not allowed|403/i.test(m) ? tx('نوع الملف غير مسموح لهذا الحساب.', 'This file type is not allowed for this account.') : m; };
  const _upAsset = upAsset;
  upAsset = async function (f) {
    try {
      if (f && f.size > DRIVE_MIN) {
        if (role() !== 'admin' && role() !== 'od' && role() !== 'expert') throw new Error(tx('حجم الملف يتجاوز الحد المسموح (50 م.ب).', 'The file exceeds the size limit (50 MB).'));
        return await driveUpload(f);
      }
      return await _upAsset(f);
    } catch (e) { const why = upReason(e); if (why) setTimeout(() => toast(tx('تعذّر رفع الملف: ', 'Upload failed: ') + why), 80); throw e; }
  };
  /* files on Drive open in a new tab; types the browser cannot preview download directly */
  const _fileView2 = fileView;
  fileView = function (fid, key) {
    const f = filesList().find(x => x.id === fid); const fl = (f && f.file) || {}; const nm = fl.name || '';
    if (f && fl.drive) { if (key) fileMarkRead(fid, key); window.open(fl.url, '_blank', 'noopener'); setTimeout(render, 300); return; }
    if (f && fl.url && !/\.(pdf|png|jpe?g|gif|webp)$/i.test(nm)) { if (key) fileMarkRead(fid, key); fileDl(fid); setTimeout(render, 300); return; }
    return _fileView2(fid, key);
  };
  const _fileDl2 = fileDl;
  fileDl = async function (fid) {
    const f = filesList().find(x => x.id === fid); const fl = (f && f.file) || {};
    if (fl.drive) { window.open('https://drive.google.com/uc?export=download&id=' + encodeURIComponent(fl.drive), '_blank', 'noopener'); return; }
    return _fileDl2(fid);
  };
  const _fileDel2 = fileDel;
  fileDel = async function (fid) {
    const f = filesList().find(x => x.id === fid); const dr = f && f.file && f.file.drive; await _fileDel2(fid);
    // a deleted file must not stay open by link on Google Drive: move it to the Drive bin (asks for the Google account if needed)
    if (dr && !filesList().find(x => x.id === fid)) { try { await gApi('files/' + encodeURIComponent(dr), { method: 'PATCH', body: JSON.stringify({ trashed: true }) }); } catch (e) { toast(tx('حُذف من الموقع، وتعذّر حذفه من Google Drive. احذفه من Drive يدوياً.', 'Removed here; delete it from Google Drive manually.')); } }
  };
  /* link sharing on Google Drive follows the sharing chosen in the site: no audience = no public link */
  async function driveLink(id, on) {
    if (on) await gApi('files/' + encodeURIComponent(id) + '/permissions', { method: 'POST', body: JSON.stringify({ role: 'reader', type: 'anyone' }) });
    else { try { await gApi('files/' + encodeURIComponent(id) + '/permissions/anyoneWithLink', { method: 'DELETE' }); } catch (e) { if (!/404/.test(String(e && e.message))) throw e; } }
  }
  A.whenReady.then(() => { if ((role() === 'admin' || role() === 'od') && gCid()) gLoad().catch(() => {}); });

  /* ---------- Edit a published file's details (title, category, version, audience, skills, expiry, read confirmation) ---------- */
  const feChips = () => { const v = state.feSk || 'all'; return `<label class="chip ${v === 'all' ? 'on' : ''}" style="cursor:pointer" onclick="feSkT('all')">${tx('كل المهارات', 'All skills')}</label>` + allSk().map(s => `<label class="chip ${v !== 'all' && v.includes(s.n) ? 'on' : ''}" style="cursor:pointer" title="${esc(skName(s))}" onclick="feSkT('${s.n}')">${s.n}</label>`).join(''); };
  window.feSkT = function (n) { let v = state.feSk || 'all'; if (n === 'all') v = 'all'; else { v = v === 'all' ? [] : v.slice(); v = v.includes(n) ? v.filter(x => x !== n) : v.concat([n]); if (!v.length) v = 'all'; } state.feSk = v; const b = document.getElementById('fe-sk'); if (b) b.innerHTML = feChips(); };
  window.fileShareHTML = f => { const a = f.aud || {}; const b = []; if (a.exp) b.push(`<span class="badge b-green">${tx('الخبراء', 'Experts')}</span>`); if (a.comp) b.push(`<span class="badge b-blue">${tx('المتسابقون', 'Competitors')}</span>`); return b.length ? b.join(' ') : `<span class="badge b-red">${tx('غير مشارك', 'Not shared')}</span>`; };
  window.fileEdit = function (fid) {
    const f = filesList().find(x => x.id === fid); if (!f) return; state.feSk = f.skills === 'all' ? 'all' : (f.skills || []).slice();
    const chk = 'style="width:18px;height:18px"';
    modal(tx('تعديل بيانات الملف', 'Edit file details'), `<div class="form">
      ${fld(tx('العنوان', 'Title'), `<input id="fe-t" value="${esc(f.title || '')}">`, { req: 1, full: 1 })}
      ${fld(tx('التصنيف', 'Category'), `<select id="fe-c">${FILE_CATS.map(c => `<option value="${c[0]}" ${f.cat === c[0] ? 'selected' : ''}>${tx(c[1], c[2])}</option>`).join('')}</select>`)}${fld(tx('رقم الإصدار', 'Version'), `<input id="fe-v" value="${esc(f.ver || '')}">`)}
      ${fld(tx('المشاركة مع', 'Shared with'), `<div style="display:flex;gap:18px;flex-wrap:wrap;padding-top:6px"><label style="display:inline-flex;gap:6px;align-items:center;white-space:nowrap"><input type="checkbox" id="fe-ae" ${f.aud && f.aud.exp ? 'checked' : ''} ${chk}> ${tx('الخبراء', 'Experts')}</label><label style="display:inline-flex;gap:6px;align-items:center;white-space:nowrap"><input type="checkbox" id="fe-ac" ${f.aud && f.aud.comp ? 'checked' : ''} ${chk}> ${tx('المتسابقون المفعّلون', 'Activated competitors')}</label></div>`, { full: 1 })}
      ${fld(tx('المهارات', 'Skills'), `<div class="toolbar" id="fe-sk" style="flex-wrap:wrap;gap:6px">${feChips()}</div>`, { full: 1 })}
      ${fld(tx('تاريخ الانتهاء (اختياري)', 'Expiry (optional)'), `<input id="fe-x" type="date" value="${esc(f.exp || '')}">`)}${fld(tx('يتطلب تأكيد الاطلاع', 'Requires read confirmation'), `<label style="display:inline-flex;gap:6px;align-items:center;padding-top:6px"><input type="checkbox" id="fe-k" ${f.ack ? 'checked' : ''} ${chk}> ${tx('نعم', 'Yes')}</label>`)}</div>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="fileEditSave('${fid}')">${tx('حفظ التعديل', 'Save changes')}</button>`);
  };
  window.fileEditSave = async function (fid) {
    const g = id => document.getElementById(id); const t = g('fe-t').value.trim(); if (!t) { toast(tx('العنوان مطلوب', 'Title is required')); return; }
    const ae = g('fe-ae').checked, ac = g('fe-ac').checked;
    // read the whole form now: the confirmation below replaces the dialog
    const fv = { cat: g('fe-c').value, ver: g('fe-v').value.trim(), exp: g('fe-x').value, ack: g('fe-k').checked };
    const old = filesList().find(x => x.id === fid); if (!old) return;
    if (ac && !(old.aud && old.aud.comp) && !(await confirmBox(tx('سيظهر الملف للمتسابقين. تأكد أنه لا يحتوي مشروع اختبار غير معلن. متابعة؟', 'Visible to competitors. Make sure it does not contain an unpublished Test Project. Continue?')))) return;
    const ss = state.feSk || 'all'; const skills = ss === 'all' || !ss.length ? 'all' : ss.slice().sort();
    const L2 = filesList().map(f => f.id === fid ? Object.assign({}, f, { title: t, cat: fv.cat, ver: fv.ver, aud: { exp: ae, comp: ac }, skills, exp: fv.exp, ack: fv.ack }) : f);
    const dr = old.file && old.file.drive, was = !!(old.aud && (old.aud.exp || old.aud.comp)), now = ae || ac;
    if (dr && was !== now) { try { await driveLink(dr, now); } catch (e) { toast(tx('تعذّر تحديث مشاركة الملف في Google Drive، فلم يُحفظ التعديل.', 'Could not update sharing on Google Drive; nothing was saved.')); return; } }
    await filesSave(L2); await auditLog('—', `تعديل بيانات ملف: ${t}`); closeModal(); toast(tx('حُفظ التعديل', 'Changes saved')); render();
  };

  const _pp = pagePortal;
  pagePortal = function (sub) {
    if (sub !== 'users') { const h0 = _pp(sub); return role() === 'admin' || role() === 'od' ? h0 : h0.replace(/<a href="#portal-users"[^>]*>[\s\S]*?<\/a>/, ''); }
    if (role() !== 'admin' && role() !== 'od') { setTimeout(() => { location.hash = '#portal-overview'; }, 0); return _pp('overview').replace(/<a href="#portal-users"[^>]*>[\s\S]*?<\/a>/, ''); }
    let h = _pp('settings'); const a = h.indexOf('<main>'), b = h.lastIndexOf('</main>');
    if (a < 0 || b < 0) return h;
    h = h.slice(0, a + 6) + usersPage() + h.slice(b);
    return h.replace(/(<a href="#portal-settings") class="on"/, '$1 class=""').replace(/<a href="#portal-users" class="[^"]*"/, '<a href="#portal-users" class="on"');
  };
  // preview bar: administrator only (database role), never the official delegate, expert or competitor
  const _pvBarAll = pvBar;
  pvBar = function () { return role() === 'admin' ? _pvBarAll() : ''; };
  // preview/admin state cannot leak to other roles
  A.whenReady.then(() => { if (role() !== 'admin') { state.asComp = null; state.asExpert = null; state.asOD = false; state.asUser = null; } });

  /* round 57: the Official Delegate gets the TD's preview bar; «الممثل الرسمي» is his own view, every other button a view-only preview */
  const odMask = on => {
    if (on && !ODP.on) { ODP.real = A.profile; A.profile = Object.assign({}, ODP.real, { role: 'admin' }); ODP.on = true; ROLE.admin = true; ROLE.odOnly = false; }
    else if (!on && ODP.on) { A.profile = ODP.real; ODP.real = null; ODP.on = false; state.asUser = null; state.asExpert = null; state.asComp = null; state.asOD = false;
      ROLE.admin = true; ROLE.odOnly = true; ROLE.grSub = null; ROLE.grEdit = false; if (typeof EQ === 'object') { EQ.list = null; EQ.open = null; EQ.draft = null; } }
  };
  const _pvBarOdp = pvBar;
  pvBar = function () {
    if (role() === 'admin') return _pvBarOdp();
    if (!odReal()) return '';
    const p0 = A.profile, o0 = ROLE.odOnly, k0 = state.asOD; A.profile = Object.assign({}, p0, { role: 'admin' }); ROLE.odOnly = false; state.asOD = true;
    try { return _pvBarOdp(); } finally { A.profile = p0; ROLE.odOnly = o0; state.asOD = k0; }
  };
  const _pvSetOdp = pvSet;
  pvSet = function (m, v) {
    if (!odReal()) return _pvSetOdp(m, v);
    if (m === 'od') { odMask(false); location.hash = '#portal-overview'; render(); return; }
    odMask(true); return _pvSetOdp(m, v);
  };
  const _headerOdp = header;
  header = function (r) { const h = _headerOdp(r); return ODP.on ? h.replace(/(<span class="ss-user"[^>]*><span[^>]*>)[^<]*(<\/span>)/, (x, a, b) => a + esc(rl('od')) + b) : h; };
  /* deleting / restoring a person is refused in every preview (the TD's previews included) */
  ['delPerson', 'ptHistDel', 'arcRestore'].forEach(n => { const f = window[n]; if (typeof f !== 'function') return; window[n] = function () { if (PVU() || PVX() || ODP.on) { toast(tx('معاينة فقط', 'Preview only')); return; } return f.apply(this, arguments); }; });

  A.whenReady.then(() => { if (route() === 'portal' && role() === 'expert') location.hash = '#portal-xhome'; render(); });
})();
