/* Saudi Skills — accounts layer on top of the existing portal screens.
   Login, forced password change, role routing, and the administrator's "Users & roles" page.
   Loaded after the portal script; it only overrides global functions. */
(function () {
  const A = window.SS_AUTH, sb = window.SB;
  const P = () => A.profile;
  const role = () => (A.ok() ? P().role : null);
  const ROLE_L = { admin: ['مدير النظام', 'Administrator'], od: ['المندوب الرسمي', 'Official Delegate'], expert: ['خبير', 'Expert'], competitor: ['متسابق', 'Competitor'] };
  const rl = r => (ROLE_L[r] ? tx(ROLE_L[r][0], ROLE_L[r][1]) : r);
  const TEMP_H = 72;
  const tempExpired = () => P() && P().must_change && (Date.now() - new Date(P().temp_set_at).getTime()) / 36e5 > TEMP_H;
  let recovery = false; try { recovery = sessionStorage.getItem('ss_recovery') === '1'; } catch (e) {}
  if (/type=recovery/.test(location.hash)) { recovery = true; try { sessionStorage.setItem('ss_recovery', '1'); } catch (e) {} }

  /* ---------- identity mapping for existing screens ---------- */
  ROLE.admin = false;
  A.whenReady.then(() => { ROLE.known = true; if (A.session) ROLE.email = A.session.user.email; ROLE.admin = role() === 'admin' || role() === 'od'; if (role() === 'od') ROLE.odOnly = true; scheduleRender(); });

  const _viewerSkills = viewerSkills;
  viewerSkills = function () { if (role() === 'expert') return (P().skills || []).slice(); if (role() === 'admin' || role() === 'od') return _viewerSkills(); return []; };
  isODUser = function () { return role() === 'od'; };
  if (typeof meComp === 'function') meComp = function () { if (role() === 'competitor') return Store.get('competitors', P().cid) || null; if (ROLE.admin && state.asComp) return Store.get('competitors', state.asComp); const q = state.track || {}; return q.done ? trackFind(q.email, q.last4) : null; };

  /* public "track my application" goes through a database function (visitors cannot list competitors) */
  const TC = {};
  trackFind = function (email, last4) {
    email = (email || '').trim().toLowerCase(); last4 = (last4 || '').trim(); if (!email || !/^\d{4}$/.test(last4)) return null;
    const k = email + '|' + last4; if (k in TC) return TC[k];
    TC[k] = null; window.SS_TRACK(email, last4).then(r => { TC[k] = r || null; scheduleRender(); });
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
      <p style="margin:14px 0 0;text-align:center"><a href="#" onclick="return ssForgot()">${tx('نسيت الرقم السري؟', 'Forgot your password?')}</a></p>
      <p class="stat-l" style="margin:14px 0 0;text-align:center">${tx('للمتقدمين قبل تفعيل الحساب:', 'Applicants before activation:')} <a href="#track">${tx('متابعة الطلب', 'Track an application')}</a></p>`);
  }
  function changeScreen() {
    if (tempExpired() && !recovery) return box(`<h2 class="t" style="margin:0 0 8px">${tx('انتهت صلاحية الرقم السري الأولي', 'Your initial password has expired')}</h2><p>${tx('تواصل مع مدير النظام لإعادة تعيينه، أو استخدم «نسيت الرقم السري».', 'Ask the administrator to reset it, or use "Forgot your password".')}</p><div class="toolbar" style="margin-top:12px"><button class="btn sec" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button></div>`);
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
    if (error) { toast(/rate|too many/i.test(error.message) ? tx('محاولات كثيرة. انتظر قليلاً ثم حاول.', 'Too many attempts. Please wait and retry.') : tx('البريد أو الرقم السري غير صحيح.', 'Incorrect email or password.')); return false; }
    return false; /* page reloads on sign-in */
  };
  window.ssForgot = function () {
    modal(tx('استعادة الرقم السري', 'Reset password'), fld(tx('البريد الإلكتروني', 'Email'), '<input id="ss-fe" type="email" dir="ltr">', { full: 1 }), `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="ssForgotGo()">${tx('إرسال الرابط', 'Send link')}</button>`);
    return false;
  };
  window.ssForgotGo = async function () {
    const em = (document.getElementById('ss-fe').value || '').trim(); if (!em) return;
    await sb.auth.resetPasswordForEmail(em, { redirectTo: location.origin + '/#login' });
    closeModal(); toast(tx('إن كان البريد مسجلاً فسيصلك رابط الاستعادة خلال دقائق.', 'If the email is registered, a reset link will arrive shortly.'));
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
  const _render = render;
  render = function () {
    let r = route();
    if (/access_token|type=recovery/.test(r)) { r = 'login'; }
    if (!guarded(r)) return _render();
    if (!A.ready) return shell(loadingScreen());
    if (!A.session) return shell(loginScreen());
    if (!P()) return shell(noProfileScreen());
    if (!P().active) return shell(disabledScreen());
    if (P().must_change || recovery) return shell(changeScreen());
    const ro = P().role;
    if (r === 'login') { location.hash = ro === 'competitor' ? '#me-home' : '#portal'; return; }
    if (ro === 'competitor' && r.startsWith('portal')) { location.hash = '#me-home'; return; }
    if (ro !== 'competitor' && (r === 'me' || r.startsWith('me-')) && !(ROLE.admin && state.asComp)) { location.hash = '#portal'; return; }
    if (ro === 'expert' && r.startsWith('portal')) { const sub = r.split('-')[1] || ''; if (!X_PAGES.includes(sub)) { location.hash = '#portal-xhome'; return; } }
    return _render();
  };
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
    h = h.replace(/<a([^>]*)href="#portal"([^>]*)>([^<]*)<\/a>/, (m, a1, a2) => ro === 'admin' || ro === 'od' || ro === 'expert' ? m : ro === 'competitor' ? `<a${a1}href="#me-home"${a2}>${tx('حسابي', 'My account')}</a>` : `<a${a1}href="#login"${a2}>${tx('الدخول', 'Sign in')}</a>`);
    if (A.session) h = h.replace(/(<button class="menu-btn")/, `<span class="ss-user" style="display:flex;gap:8px;align-items:center;font-size:12.5px;color:#fff;margin-inline-start:12px;white-space:nowrap"><span style="color:#fff;opacity:.85" title="${esc(A.session.user.email)}">${ro ? rl(ro) : ''}</span><button class="btn sec sm" type="button" onclick="ssLogout()">${tx('خروج', 'Sign out')}</button></span>$1`);
    return h;
  };

  /* ---------- Users & roles (administrator) ---------- */
  state.ssU = { list: null, log: null, loading: false };
  async function loadUsers() {
    state.ssU.loading = true;
    const [u, l] = await Promise.all([sb.from('profiles').select('*').order('created_at', { ascending: false }), sb.from('role_log').select('*').order('at', { ascending: false }).limit(60)]);
    state.ssU.list = u.data || []; state.ssU.log = l.data || []; state.ssU.loading = false; scheduleRender();
  }
  const skOpts = (sel, multi) => `<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:6px 14px">${allSk().map(s => `<label style="display:flex!important;flex-direction:row!important;align-items:center;gap:8px;font-weight:400;font-size:13.5px;margin:0"><input style="width:16px;height:16px;flex:none" type="${multi ? 'checkbox' : 'radio'}" name="ssk" value="${s.n}" ${sel.includes(s.n) ? 'checked' : ''}><span>${s.n} ${esc(skName(s))}</span></label>`).join('')}</div>`;
  function usersPage() {
    if (role() !== 'admin') return emptyBox(tx('لمدير النظام فقط', 'Administrator only'), '');
    if (!state.ssU.list && !state.ssU.loading) loadUsers();
    const U = state.ssU.list || [];
    const byEmail = new Set(U.map(u => (u.email || '').toLowerCase()));
    const sugE = Store.list('experts').filter(e => e.status === 'approved' && e.email && !byEmail.has(e.email.toLowerCase()));
    const sugC = Store.list('competitors').filter(c => c.activated && c.email && !byEmail.has(c.email.toLowerCase()));
    const st = u => !u.active ? `<span class="badge b-red">${tx('معطّل', 'Disabled')}</span>` : u.must_change ? ((Date.now() - new Date(u.temp_set_at).getTime()) / 36e5 > TEMP_H ? `<span class="badge b-red">${tx('انتهى الرقم الأولي', 'Initial password expired')}</span>` : `<span class="badge b-amber">${tx('لم يغيّر الرقم الأولي', 'Initial password not changed')}</span>`) : `<span class="badge b-green">${tx('فعّال', 'Active')}</span>`;
    return admHead(tx('المستخدمون والصلاحيات', 'Users & roles'), tx('إضافة الحسابات وتحديد أدوارها. يدخل المستخدم بالرقم السري الأولي ويُطلب منه تغييره قبل أي شاشة.', 'Create accounts and assign roles. New users sign in with the initial password and must change it first.')) +
    `<div class="card"><h3>${tx('إضافة مستخدم', 'Add a user')}</h3><div class="form">
      ${fld(tx('الاسم', 'Name'), '<input id="su-n">')}
      ${fld(tx('البريد الإلكتروني', 'Email'), '<input id="su-e" type="email" dir="ltr">')}
      ${fld(tx('الدور', 'Role'), `<select id="su-r" onchange="state.ssRole=this.value;render()">${['expert', 'competitor', 'od', 'admin'].map(r => `<option value="${r}" ${(state.ssRole || 'expert') === r ? 'selected' : ''}>${rl(r)}</option>`).join('')}</select>`)}
      ${(state.ssRole || 'expert') === 'competitor' ? fld(tx('سجل المتسابق', 'Competitor record'), `<select id="su-c"><option value="">—</option>${Store.list('competitors').slice().sort((a, b) => (a.skill || '').localeCompare(b.skill || '')).map(c => `<option value="${c.id}">${esc(c.skill || '')} · ${esc(c.nameAr || '')} · ${esc(c.email || '')}</option>`).join('')}</select>`) : '<div></div>'}
      ${(state.ssRole || 'expert') === 'expert' ? fld(tx('المهارة/المهارات', 'Skill(s)'), skOpts([], true), { full: 1 }) : ''}
    </div><div class="toolbar" style="margin-top:10px"><button class="btn" id="su-go" onclick="ssCreate()">${tx('إنشاء الحساب', 'Create account')}</button><span class="stat-l">${tx('الرقم السري الأولي يُبلَّغ للمستخدم بقناة منفصلة، ويجب تغييره خلال 72 ساعة.', 'Share the initial password separately; it must be changed within 72 hours.')}</span></div></div>
    ${sugE.length || sugC.length ? `<div class="card" style="margin-top:16px"><div class="wk-h"><h3 style="margin:0">${tx('حسابات مقترحة', 'Suggested accounts')}</h3><button class="btn sec" onclick="ssCreateAll()">${tx('إنشاء الكل', 'Create all')} (${sugE.length + sugC.length})</button></div><p class="stat-l">${tx('خبراء معتمدون ومتسابقون مفعّلون ليس لهم حساب بعد.', 'Approved experts and activated competitors without an account.')}</p><div class="tbl-wrap"><table class="bq-tbl"><tbody>${sugE.map(e => `<tr><td>${esc(e.nameAr || '')}</td><td dir="ltr">${esc(e.email)}</td><td>${rl('expert')} ${esc(e.skill || '')}</td><td><button class="btn sm" onclick="ssCreateFrom('e','${e.id}')">${tx('إنشاء', 'Create')}</button></td></tr>`).join('')}${sugC.map(c => `<tr><td>${esc(c.nameAr || '')}</td><td dir="ltr">${esc(c.email)}</td><td>${rl('competitor')} ${esc(c.skill || '')}</td><td><button class="btn sm" onclick="ssCreateFrom('c','${c.id}')">${tx('إنشاء', 'Create')}</button></td></tr>`).join('')}</tbody></table></div></div>` : ''}
    <div class="card" style="margin-top:16px"><div class="wk-h"><h3 style="margin:0">${tx('الحسابات', 'Accounts')} (${U.length})</h3><button class="btn sec sm" onclick="state.ssU.list=null;render()">${tx('تحديث', 'Refresh')}</button></div>
    ${state.ssU.loading && !U.length ? `<p class="stat-l">${tx('جارٍ التحميل…', 'Loading…')}</p>` : `<div class="tbl-wrap"><table class="bq-tbl"><thead><tr><th>${tx('الاسم', 'Name')}</th><th>${tx('البريد', 'Email')}</th><th>${tx('الدور', 'Role')}</th><th>${tx('المهارات', 'Skills')}</th><th>${tx('الحالة', 'Status')}</th><th></th></tr></thead><tbody>${U.map(u => `<tr><td>${esc(u.name || '')}</td><td dir="ltr">${esc(u.email)}</td><td><select class="sel-status" onchange="ssUpd('${u.id}',{role:this.value})">${['admin', 'od', 'expert', 'competitor'].map(r => `<option value="${r}" ${u.role === r ? 'selected' : ''}>${rl(r)}</option>`).join('')}</select></td><td>${u.role === 'expert' ? `<input class="sel-status" style="width:120px" dir="ltr" value="${esc((u.skills || []).join(','))}" title="${tx('أرقام المهارات مفصولة بفواصل', 'Comma-separated skill numbers')}" onchange="ssUpd('${u.id}',{skills:this.value.split(',').map(x=>x.trim()).filter(Boolean)})">` : u.role === 'competitor' ? esc((Store.get('competitors', u.cid) || {}).skill || '—') : '—'}</td><td>${st(u)}</td><td style="white-space:nowrap"><button class="btn sec sm" onclick="ssAct('${u.id}','reset')">${tx('إعادة الرقم الأولي', 'Reset password')}</button> <button class="btn sec sm" onclick="ssAct('${u.id}','${u.active ? 'disable' : 'enable'}')">${u.active ? tx('تعطيل', 'Disable') : tx('تفعيل', 'Enable')}</button></td></tr>`).join('')}</tbody></table></div>`}</div>
    <div class="card" style="margin-top:16px"><h3>${tx('سجل الصلاحيات', 'Access log')}</h3><div class="tbl-wrap"><table class="bq-tbl"><tbody>${(state.ssU.log || []).map(x => `<tr><td class="num">${esc(String(x.at).slice(0, 16).replace('T', ' '))}</td><td dir="ltr">${esc(x.by_email || '')}</td><td>${esc({ create: 'إنشاء حساب', reset_password: 'إعادة الرقم الأولي', update: 'تعديل', disable: 'تعطيل', enable: 'تفعيل', password_changed: 'تغيير الرقم السري' }[x.action] || x.action)}</td><td dir="ltr">${esc(x.target_email || '')}</td><td class="stat-l" dir="ltr">${esc(x.detail ? JSON.stringify(x.detail) : '')}</td></tr>`).join('') || `<tr><td class="stat-l">${tx('لا توجد عمليات.', 'No entries.')}</td></tr>`}</tbody></table></div></div>`;
  }
  const errMsg = e => ({ exists: tx('يوجد حساب بهذا البريد.', 'An account with this email exists.'), email: tx('البريد غير صحيح.', 'Invalid email.'), forbidden: tx('لا تملك الصلاحية.', 'Not allowed.'), self: tx('لا يمكنك تعطيل حسابك أو إزالة صلاحيتك.', 'You cannot disable or demote yourself.'), server_not_configured: tx('الخادم غير مهيأ بعد.', 'Server not configured.') }[e] || tx('تعذّر تنفيذ العملية.', 'The operation failed.'));
  window.ssCreate = async function () {
    const r = document.getElementById('su-r').value, email = document.getElementById('su-e').value.trim(), name = document.getElementById('su-n').value.trim();
    const skills = [...document.querySelectorAll('input[name=ssk]:checked')].map(x => x.value); const cid = r === 'competitor' ? (document.getElementById('su-c') || {}).value : null;
    if (r === 'expert' && !skills.length) { toast(tx('اختر مهارة الخبير.', 'Choose the expert\'s skill.')); return; }
    if (r === 'competitor' && !cid) { toast(tx('اختر سجل المتسابق.', 'Choose the competitor record.')); return; }
    const c = cid ? Store.get('competitors', cid) : null;
    const res = await window.SS_API('users', { action: 'create', email, name, role: r, skills: c ? [c.skill] : skills, cid });
    if (!res.ok) { toast(errMsg(res.body.error)); return; } toast(tx('أُنشئ الحساب', 'Account created')); state.ssU.list = null; render();
  };
  window.ssCreateFrom = async function (k, id, quiet) {
    const x = Store.get(k === 'e' ? 'experts' : 'competitors', id); if (!x) return false;
    const res = await window.SS_API('users', { action: 'create', email: x.email, name: x.nameAr || '', role: k === 'e' ? 'expert' : 'competitor', skills: [x.skill], cid: k === 'c' ? x.id : null });
    if (!quiet) { if (!res.ok) toast(errMsg(res.body.error)); else toast(tx('أُنشئ الحساب', 'Account created')); state.ssU.list = null; render(); }
    return res.ok;
  };
  window.ssCreateAll = async function () {
    if (!(await confirmBox(tx('إنشاء حسابات لكل الخبراء المعتمدين والمتسابقين المفعّلين؟', 'Create accounts for all suggested users?')))) return;
    const U = new Set((state.ssU.list || []).map(u => u.email.toLowerCase())); let n = 0;
    for (const e of Store.list('experts').filter(e => e.status === 'approved' && e.email && !U.has(e.email.toLowerCase()))) if (await ssCreateFrom('e', e.id, true)) n++;
    for (const c of Store.list('competitors').filter(c => c.activated && c.email && !U.has(c.email.toLowerCase()))) if (await ssCreateFrom('c', c.id, true)) n++;
    toast(tx(`أُنشئ ${n} حساباً`, `${n} accounts created`)); state.ssU.list = null; render();
  };
  window.ssUpd = async function (id, patch) { const r = await window.SS_API('users', Object.assign({ action: 'update', id }, patch)); if (!r.ok) toast(errMsg(r.body.error)); else toast(tx('حُفظ', 'Saved')); state.ssU.list = null; render(); };
  window.ssAct = async function (id, action) {
    if (action === 'reset' && !(await confirmBox(tx('إعادة الرقم السري إلى الرقم الأولي؟ سيُطلب من المستخدم تغييره عند الدخول.', 'Reset to the initial password?')))) return;
    const r = await window.SS_API('users', { action, id }); if (!r.ok) toast(errMsg(r.body.error)); else toast(tx('تم', 'Done')); state.ssU.list = null; render();
  };

  /* add the page to the administrator menu */
  if (Array.isArray(PORTAL) && !PORTAL.some(p => p[0] === 'users')) { const i = PORTAL.findIndex(p => p[0] === 'settings'); PORTAL.splice(i < 0 ? PORTAL.length : i, 0, ['users', 'المستخدمون والصلاحيات', 'Users & roles']); }
  const _pp = pagePortal;
  pagePortal = function (sub) {
    if (sub !== 'users') { const h0 = _pp(sub); return role() === 'admin' ? h0 : h0.replace(/<a href="#portal-users"[^>]*>[\s\S]*?<\/a>/, ''); }
    if (role() !== 'admin') return _pp('overview');
    let h = _pp('settings'); const a = h.indexOf('<main>'), b = h.lastIndexOf('</main>');
    if (a < 0 || b < 0) return h;
    h = h.slice(0, a + 6) + usersPage() + h.slice(b);
    return h.replace(/(<a href="#portal-settings") class="on"/, '$1 class=""').replace(/<a href="#portal-users" class="[^"]*"/, '<a href="#portal-users" class="on"');
  };
  // the official delegate does not manage accounts
  const _pvBar = typeof pvBar === 'function' ? pvBar : null;

  A.whenReady.then(() => { if (route() === 'portal' && role() === 'expert') location.hash = '#portal-xhome'; render(); });
})();
