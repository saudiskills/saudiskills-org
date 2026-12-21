/* Saudi Skills — data/auth bridge.
   The portal talks to window.claude.use('db' | 'user' | 'assets' | 'downloads').
   This file provides the same interface on top of Supabase (Auth + Postgres + Storage),
   so the screens stay exactly as they are. Security is enforced by Row Level Security in the database. */
(function () {
  const C = window.SS_CONFIG || {};
  const ready = !!(C.SUPABASE_URL && C.SUPABASE_ANON_KEY && window.supabase);
  const sb = ready ? window.supabase.createClient(C.SUPABASE_URL, C.SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } }) : null;
  window.SB = sb;
  /* round 57: while the Official Delegate uses «معاينة مؤقتة» (window.SS_PVRO, set by sb-app.js) nothing is written from this page:
     inserts, updates, upserts and deletes, calls that change data, file uploads and removals are refused here; reads go through */
  const PV_READ = ['acad_eval', 'acad_state', 'account_list', 'admin_export', 'admin_snap_get', 'admin_snaps', 'assoc_data', 'viewer_data', 'granted_data', 'comp_result', 'comp_scores', 'editreq_list',
    'equip_list', 'expert_docs', 'my_docs', 'my_files', 'my_gone', 'my_out', 'part_mine', 'person_arch_list', 'refdoc_open', 'refdocs_mine', 'send_log', 'staff_list',
    'track_lookup', 'ws_info', 'ws_invite_info', 'drive_status'];
  const pvRO = () => typeof window.SS_PVRO === 'function' && !!window.SS_PVRO();
  const pvRes = () => { try { if (typeof toast === 'function') toast(typeof tx === 'function' ? tx('معاينة فقط', 'Preview only') : 'معاينة فقط'); } catch (e) {} return { data: null, error: { message: 'preview', code: 'preview' }, count: null, status: 403, statusText: 'preview' }; };
  const pvStub = () => { const r = pvRes(), P = Promise.resolve(r); const s = new Proxy(function () {}, { get: (t, k) => k === 'then' ? (a, b) => P.then(a, b) : k === 'catch' ? f => P.catch(f) : k === 'finally' ? f => P.finally(f) : () => s, apply: () => s }); return s; };
  if (sb) {
    const _from = sb.from.bind(sb), _rpc = sb.rpc.bind(sb), _sfrom = sb.storage.from.bind(sb.storage);
    sb.from = function (t) { const q = _from(t); return new Proxy(q, { get(o, k) { if (pvRO() && ['insert', 'update', 'upsert', 'delete'].includes(k)) return () => pvStub(); const v = o[k]; return typeof v === 'function' ? v.bind(o) : v; } }); };
    sb.rpc = function (n, a, o) { if (pvRO() && !PV_READ.includes(n)) return pvStub(); return _rpc(n, a, o); };
    sb.storage.from = function (b) { const s = _sfrom(b); return new Proxy(s, { get(o, k) { if (pvRO() && ['upload', 'update', 'remove', 'move', 'copy', 'uploadToSignedUrl', 'createSignedUploadUrl'].includes(k)) return async () => pvRes(); const v = o[k]; return typeof v === 'function' ? v.bind(o) : v; } }); };
  }
  const AUTH = window.SS_AUTH = { session: null, profile: null, ready: false, recovery: false, err: '' };

  async function loadProfile() {
    AUTH.profile = null;
    if (!AUTH.session) return;
    const { data, error } = await sb.from('profiles').select('*').eq('id', AUTH.session.user.id).maybeSingle();
    if (!error) AUTH.profile = data || null;
    /* an account that no longer exists (competitor 30 days after exclusion): sign out as after a failed sign-in */
    if (!AUTH.profile) {
      try { const g = await sb.rpc('my_gone'); if (g && g.data === true) { try { sessionStorage.setItem('ss_gone', '1'); } catch (e) {} AUTH.session = null; await sb.auth.signOut({ scope: 'local' }); } } catch (e) {}
    }
  }
  /* round 61: the sign-in ends when the browser is closed (a cookie with no expiry date marks the open browser; every tab shares it),
     and after a time without use (shared by all tabs): 30 minutes for the administrator, the Official Delegate and administrative users,
     two hours for experts and competitors. A minute before, a short notice; any use of the page extends it. */
  const SS_FRESH = /access_token|type=recovery|[?&]code=/.test(location.href);   /* a link from a sign-in or password e-mail opens a new sign-in */
  const ssAlive = () => /(?:^|;\s*)ss_alive=1/.test(document.cookie);
  const ssMark = () => { try { document.cookie = 'ss_alive=1; path=/; SameSite=Lax' + (location.protocol === 'https:' ? '; Secure' : ''); } catch (e) {} };
  const ssLim = () => { const r = AUTH.profile && AUTH.profile.role; if (r) return ['expert', 'assoc', 'competitor'].includes(r) ? 7200000 : 1800000; const v = +(localStorage.getItem('ss_lim') || 0); return v || 1800000; };
  const ssTouch = () => { try { localStorage.setItem('ss_last', String(Date.now())); } catch (e) {} };
  const ssLast = () => { try { return +(localStorage.getItem('ss_last') || 0); } catch (e) { return 0; } };
  const authReady = (async () => {
    if (!sb) { AUTH.ready = true; AUTH.err = 'config'; return; }
    try {
      const { data } = await sb.auth.getSession(); AUTH.session = data.session;
      if (AUTH.session && !SS_FRESH) {
        const closed = !ssAlive(), idle = ssLast() && Date.now() - ssLast() > ssLim();
        if (closed || idle) { try { if (idle && !closed) sessionStorage.setItem('ss_tmo', '1'); } catch (e) {} try { await sb.auth.signOut({ scope: 'local' }); } catch (e) {} AUTH.session = null; }
      }
      if (AUTH.session) { ssMark(); ssTouch(); }
      await loadProfile();
      if (AUTH.profile) { try { localStorage.setItem('ss_lim', String(ssLim())); } catch (e) {} }
    } catch (e) { AUTH.err = 'net'; }
    AUTH.ready = true;
    sb.auth.onAuthStateChange(async (ev, session) => {
      const prev = AUTH.session && AUTH.session.user.id; AUTH.session = session;
      if (session && (ev === 'SIGNED_IN' || ev === 'PASSWORD_RECOVERY')) { ssMark(); ssTouch(); }
      if (ev === 'PASSWORD_RECOVERY') AUTH.recovery = true;
      if (ev === 'SIGNED_OUT' || (session && session.user.id !== prev) || ev === 'USER_UPDATED') { await loadProfile(); location.reload(); }
    });
  })();
  AUTH.whenReady = authReady;
  { let tw = 0, warned = false;
    const act = () => { if (!AUTH.session) return; const t = Date.now(); if (warned) { const w = document.getElementById('ss-tmo-w'); if (w) w.remove(); } if (t - tw > 15000 || warned) { tw = t; ssTouch(); ssMark(); warned = false; } };
    ['pointerdown', 'keydown', 'scroll', 'touchstart', 'mousemove'].forEach(k => window.addEventListener(k, act, { passive: true, capture: true }));
    setInterval(async () => {
      if (!sb || !AUTH.session) return; const left = ssLim() - (Date.now() - ssLast());
      if (left <= 0) { try { sessionStorage.setItem('ss_tmo', '1'); } catch (e) {} try { await sb.auth.signOut({ scope: 'local' }); } catch (e) {} return; }
      if (left <= 60000 && !warned) { warned = true; try { const w = document.createElement('div'); w.id = 'ss-tmo-w'; w.className = 'toast'; w.setAttribute('role', 'status'); w.textContent = typeof tx === 'function' ? tx('ستنتهي جلستك خلال دقيقة لعدم الاستخدام. حرّك المؤشر أو اضغط أي مفتاح للاستمرار.', 'Your session ends in a minute. Move the pointer or press a key to stay signed in.') : 'ستنتهي جلستك خلال دقيقة لعدم الاستخدام.'; document.body.appendChild(w); } catch (e) {} }
    }, 15000);
  }
  AUTH.ok = () => !!(AUTH.profile && AUTH.profile.active && !AUTH.profile.must_change);
  AUTH.reloadProfile = loadProfile;

  /* round 61: what an expert, additional expert, administrative user or competitor sees follows the administrator's changes without reopening the site:
     on returning to the window and every minute, the account is checked (a change of role, skills or screens reloads the page; a disabled account
     shows the disabled screen) and the copies read through functions are read again. */
  const RF = { at: 0, busy: false };
  const prfSig = p => p ? JSON.stringify([p.role, p.active, p.must_change, (p.skills || []).slice().sort(), p.grants || {}, (p.gskills || []).slice().sort(), (p.scopes || []).slice().sort(), p.cid || null]) : '';
  async function liveRefresh(force) {
    if (!sb || !AUTH.session || !AUTH.profile || RF.busy || document.visibilityState === 'hidden') return;
    if (!['expert', 'assoc', 'viewer', 'competitor'].includes(AUTH.profile.role)) return;
    if (!force && Date.now() - RF.at < 50000) return; if (force && Date.now() - RF.at < 15000) return;
    RF.busy = true; RF.at = Date.now();
    try {
      const { data, error } = await sb.from('profiles').select('*').eq('id', AUTH.session.user.id).maybeSingle();
      if (error) return;
      if (!data || prfSig(data) !== prfSig(AUTH.profile)) { location.reload(); return; }
      EXP.p = null; VIEW.p = null; GRD.p = null;
      for (const c of Object.keys(LIVE)) { const L = LIVE[c]; if (L && L.extra) { try { await L.extra(); L.emit(); } catch (e) {} } }
    } catch (e) {} finally { RF.busy = false; }
  }
  setInterval(() => liveRefresh(false), 60000);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') liveRefresh(true); });
  window.addEventListener('focus', () => liveRefresh(true));

  /* ---------- db: collection(c).onSnapshot / doc(id).set / doc(id).delete ---------- */
  const KTK = {}, VIEW = {}, EXP = {}, GRD = {};
  /* round 50: the open collections (to update the local copy after a save and after a reconnect) and the version
     (updated_at) of each document as last read, for the shared documents saved with a version check */
  const LIVE = {}, VER = {}, SAVING = {};
  const vKey = (col, id) => col + '|' + id;
  const vNum = t => { const m = /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.(\d+))?(.*)$/.exec(String(t || '')); if (!m) return 0; let z = m[4] || 'Z'; if (/^[+-]\d{2}$/.test(z)) z += ':00'; return Date.parse(m[1] + 'T' + m[2] + z) * 1000 + +((m[3] || '') + '000000').slice(0, 6); };
  const setVer = (col, id, t) => { if (!t) return; const k = vKey(col, id); if (!VER[k] || vNum(t) >= vNum(VER[k])) VER[k] = t; };
  /* shared lists and settings edited by several people: saved only over the version this page read */
  const SHARED_IDS = ['files', 'hosts', 'roles__committees', 'events', 'roles', 'trset', 'kpiset', 'spset', 'evskills', 'xtasks', 'reg', 'tpl_cv'];
  const isShared = (col, id) => col === 'natlist' || col === 'boq' || (col === 'flow' && (/^(part|wsk|team)__/.test(id) || SHARED_IDS.includes(id)));
  const ID_OK = /^[^'"<>&\\`\s]{1,200}$/;   // a document id never carries quotes, markup or spaces
  // visitors' registration files live in their own bucket; older ones stay where they were
  const signed = async path => {
    const order = /^reg\//.test(path) ? ['reg', 'files'] : ['files'];
    for (const b of order) { const r = await sb.storage.from(b).createSignedUrl(path, 300); if (r.data && r.data.signedUrl) return r.data.signedUrl; }
    return null;
  };
  window.SS_SIGNED = signed;
  function makeDb() {
    return {
      collection(col) {
        return {
          onSnapshot(cb, onErr) {
            const map = new Map(), DIRECT = new Set(); let alive = true;
            /* round 61: the copies some roles get through a function (expert_docs, assoc_data, viewer_data, granted_data, part_mine, my_files, my_docs)
               are read again on refresh; a row the function no longer returns leaves the page (e.g. an assignment withdrawn) */
            const XTRA = new Set(); let XG = new Set();
            const xput = (id, v) => { map.set(id, v); XG.add(id); };
            const extra = async () => {
              XG = new Set();
                // executive management: no row access at all; one function returns a reduced, read-only copy
                if (AUTH.ok() && (AUTH.profile.role === 'viewer' || AUTH.profile.role === 'assoc') && ['competitors', 'experts', 'flow', 'plans', 'prices', 'natlist', 'boq'].includes(col)
                    && !(AUTH.profile.role === 'viewer' && !(AUTH.profile.scopes || ['kpi', 'comps']).some(x => x !== 'equip'))) {
                  try { VIEW.p = VIEW.p || sb.rpc(AUTH.profile.role === 'assoc' ? 'assoc_data' : 'viewer_data'); const v = await VIEW.p; if (!v.error && v.data && v.data.ok && Array.isArray(v.data.me)) VIEW.me = v.data.me.map(x => Object.assign({ id: x.id }, x.data)); if (!v.error && v.data && v.data.ok && col === 'flow' && Array.isArray(v.data.files)) xput('files', { id: 'files', data: { list: v.data.files } }); if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) xput(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // granted screens (round 35): a read-only copy of what the granted screens need, within the granted skills
                if (AUTH.ok() && (AUTH.profile.role === 'viewer' || AUTH.profile.role === 'assoc') && AUTH.profile.grants && Object.keys(AUTH.profile.grants).length && ['competitors', 'experts', 'flow', 'plans', 'prices', 'natlist', 'boq'].includes(col)) {
                  try { GRD.p = GRD.p || sb.rpc('granted_data'); const v = await GRD.p; if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) xput(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // experts: no money reaches them; plans, bills of quantities and the national template come stripped of prices
                if (AUTH.ok() && AUTH.profile.role === 'expert' && ['plans', 'boq', 'natlist'].includes(col)) {
                  try { EXP.p = EXP.p || sb.rpc('expert_docs'); const v = await EXP.p; if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) xput(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // participations: the expert's share of each competition (his skills only); round 50: a competitor gets only the approved lists he is selected in
                if (col === 'flow' && AUTH.ok() && (AUTH.profile.role === 'expert' || AUTH.profile.role === 'competitor')) {
                  try { const v = await sb.rpc('part_mine'); if (!v.error && Array.isArray(v.data)) v.data.forEach(x => { if (x && ID_OK.test(x.id)) xput(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // the files list and the final evaluation are hidden from experts / competitors; the database returns their own share
                if (col === 'flow' && AUTH.ok() && (AUTH.profile.role === 'expert' || AUTH.profile.role === 'competitor')) {
                  try { const f = await sb.rpc('my_files'); if (!f.error && Array.isArray(f.data)) xput('files', { id: 'files', data: { list: f.data } }); } catch (e) {}
                  if (AUTH.profile.role === 'competitor') {
                    try { const d = await sb.rpc('my_docs'); if (!d.error && Array.isArray(d.data)) d.data.forEach(x => { if (x && ID_OK.test(x.id)) xput(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                  }
                }
              [...XTRA].forEach(id => { if (!XG.has(id) && !DIRECT.has(id)) map.delete(id); }); XTRA.clear(); XG.forEach(id => XTRA.add(id));
            };
            // knowledge-test answer keys live in ktk__<skill> (staff only); merge them for staff, hide the key rows
            const view = r => {
              if (col !== 'flow' || !r.id.startsWith('kt__')) return r.data;
              const k = map.get('ktk__' + r.id.slice(4)); const ans = (k && k.data && k.data.ans) || KTK[r.id.slice(4)];
              if (!ans || !r.data || !Array.isArray(r.data.questions)) return r.data;
              return Object.assign({}, r.data, { questions: r.data.questions.map(q => Object.assign({}, q, { ans: ans[q.id] || '' })) });
            };
            const emit = () => cb({ docs: [...map.values()].filter(r => !(col === 'flow' && r.id.startsWith('ktk__'))).map(r => ({ id: r.id, data: () => view(r) })), metadata: { fromCache: false } });
            (async () => {
              try {
                let from = 0; const step = 1000;
                for (;;) {
                  const { data, error } = await sb.from('docs').select('id,data,updated_at').eq('col', col).range(from, from + step - 1);
                  if (error) throw error;
                  data.forEach(r => { if (ID_OK.test(r.id)) { map.set(r.id, { id: r.id, data: r.data }); setVer(col, r.id, r.updated_at); DIRECT.add(r.id); } });
                  if (data.length < step) break; from += step;
                }
                await extra();
                emit();
              } catch (e) { if (onErr) onErr({ code: e.code || 'error' }); return; }
              if (!alive) return;
              // round 50: one row read again (a change too large for the realtime message arrives without its data)
              const fetchOne = async id => {
                const { data, error } = await sb.from('docs').select('id,data,updated_at').eq('col', col).eq('id', id).maybeSingle();
                if (error) return;
                if (data) { map.set(id, { id, data: data.data }); setVer(col, id, data.updated_at); DIRECT.add(id); } else if (DIRECT.has(id)) { map.delete(id); DIRECT.delete(id); delete VER[vKey(col, id)]; }
                emit();
              };
              // round 50: after the realtime connection comes back, the collection is read again (changes made meanwhile are not lost)
              const refetch = async () => {
                const seen = new Set(); let from = 0; const step = 1000;
                for (;;) {
                  const { data, error } = await sb.from('docs').select('id,data,updated_at').eq('col', col).range(from, from + step - 1);
                  if (error) return;
                  data.forEach(r => { if (ID_OK.test(r.id)) { map.set(r.id, { id: r.id, data: r.data }); setVer(col, r.id, r.updated_at); DIRECT.add(r.id); seen.add(r.id); } });
                  if (data.length < step) break; from += step;
                }
                [...DIRECT].forEach(id => { if (!seen.has(id)) { map.delete(id); DIRECT.delete(id); } });
                emit();
              };
              LIVE[col] = { map, emit, fetchOne, DIRECT, extra };
              let joined = false;
              const ch = sb.channel('docs-' + col + '-' + Math.random().toString(36).slice(2))
                .on('postgres_changes', { event: '*', schema: 'public', table: 'docs', filter: 'col=eq.' + col }, p => {
                  if (p.eventType === 'DELETE') { if (p.old && p.old.id) { map.delete(p.old.id); DIRECT.delete(p.old.id); delete VER[vKey(col, p.old.id)]; } }
                  else if (p.new && ID_OK.test(p.new.id)) {
                    if (p.new.data === undefined || p.new.data === null) { fetchOne(p.new.id); return; }   // never replace a record with an empty {id}
                    map.set(p.new.id, { id: p.new.id, data: p.new.data }); setVer(col, p.new.id, p.new.updated_at); DIRECT.add(p.new.id);
                  }
                  emit();
                }).subscribe(st => { if (st === 'SUBSCRIBED') { if (joined && alive) refetch(); joined = true; } });
              ch.__ss = true;
            })();
            return () => { alive = false; if (LIVE[col] && LIVE[col].map === map) delete LIVE[col]; };
          },
          doc(id) {
            return {
              async set(body) {
                if (col === 'flow' && id.startsWith('kt__') && body && Array.isArray(body.questions) && AUTH.session) {
                  const ans = {}; body.questions.forEach(q => { if (q && q.id) ans[q.id] = q.ans || ''; });
                  KTK[id.slice(4)] = ans;
                  const k = await sb.from('docs').upsert({ col, id: 'ktk__' + id.slice(4), data: { ans } }, { onConflict: 'col,id' });
                  if (k.error) throw new Error('تعذّر حفظ مفتاح الإجابات.');
                  body = Object.assign({}, body, { questions: body.questions.map(q => { const c = Object.assign({}, q); delete c.ans; return c; }) });
                }
                if (AUTH.ok() && AUTH.profile.role === 'expert' && (col === 'boq' || col === 'natlist')) {
                  const r = await sb.rpc('expert_doc_put', { p_col: col, p_id: id, p_data: body });
                  if (r.error || r.data !== 'ok') throw new Error('لا تملك صلاحية حفظ هذا السجل.');
                  { const L0 = LIVE[col]; if (L0) { L0.map.set(id, { id, data: body }); L0.emit(); } }   /* round 61: the expert sees his save at once */
                  return;
                }
                const L = LIVE[col];
                // round 50: the decisions log is written by the server (its time and author); the page sends the decision only
                if (col === 'audit' && AUTH.session) {
                  const r = await sb.rpc('audit_add', { p_n: body.n == null ? null : String(body.n), p_t: body.t == null ? '' : String(body.t) });
                  if (r.error || !r.data || !r.data.ok) throw new Error('تعذّر الحفظ. حاول مرة أخرى.');
                  if (L) { L.map.set(r.data.id, { id: r.data.id, data: r.data.data }); L.emit(); }
                  return;
                }
                // round 50: a shared document is saved only over the version this page read; if someone else changed it, it is read again
                if (AUTH.session && isShared(col, id) && VER[vKey(col, id)] && L && L.map.has(id)) {
                  // saves of the same document from this page go one after the other (each over the version the previous one left)
                  const k = vKey(col, id), prev = SAVING[k] || Promise.resolve(); let done; SAVING[k] = new Promise(r => { done = r; });
                  try { await prev; } catch (e) {}
                  try {
                  const r = await sb.rpc('doc_save_v', { p_col: col, p_id: id, p_data: body, p_ver: VER[vKey(col, id)] });
                  if (r.error) { const e = new Error(r.error.code === '42501' ? 'لا تملك صلاحية حفظ هذا السجل.' : 'تعذّر الحفظ. حاول مرة أخرى.'); e.code = r.error.code === '42501' ? 'invalid_argument' : 'error'; throw e; }
                  if (!r.data || !r.data.ok) { await L.fetchOne(id); const e = new Error('تعذّر الحفظ. حاول مرة أخرى.'); e.code = 'conflict'; throw e; }
                  setVer(col, id, r.data.at); L.map.set(id, { id, data: body }); L.DIRECT.add(id); L.emit();
                  return;
                  } finally { done(); }
                }
                const row = { col, id, data: body };
                const anon = !AUTH.session;
                const q = anon ? sb.from('docs').insert(row) : sb.from('docs').upsert(row, { onConflict: 'col,id' });
                const { error } = await q;
                if (!error && L && !anon) { L.map.set(id, { id, data: body }); L.emit(); }   // round 50: the local copy follows a successful save
                if (error) { const e = new Error(error.code === '23505' ? 'يوجد طلب مسجل بنفس رقم الجوال أو البريد الإلكتروني.' : error.code === '42501' ? 'لا تملك صلاحية حفظ هذا السجل.' : /too many registrations/.test(error.message || '') ? 'عدد الطلبات كبير في هذه اللحظة. أعد المحاولة بعد دقائق.' : /(region|city) required/.test(error.message || '') ? 'أكمل المنطقة والمدينة.' : /name3 required/.test(error.message || '') ? 'اكتب الاسم الثلاثي بالعربية: الاسم واسم الأب واللقب.' : /registration closed/.test(error.message || '') ? 'التسجيل مغلق حالياً' : /not eligible to register/.test(error.message || '') ? 'أنت غير مؤهل للتسجيل.' : 'تعذّر الحفظ. حاول مرة أخرى.'); e.code = error.code === '42501' ? 'invalid_argument' : (error.code === '23505' ? 'duplicate' : /not eligible to register/.test(error.message || '') ? 'not_elig' : 'error'); throw e; }
              },
              async delete() { const { data, error } = await sb.from('docs').delete().eq('col', col).eq('id', id).select('id'); if (error) throw new Error(error.message); const n = Array.isArray(data) ? data.length : 0; const L = LIVE[col]; if (n && L) { L.map.delete(id); L.DIRECT.delete(id); delete VER[vKey(col, id)]; L.emit(); } return n; }   /* round 49: rows actually deleted (RLS refusals delete nothing); round 50: the local copy follows */   /* round 49: rows actually deleted (RLS refusals delete nothing) */
            };
          }
        };
      }
    };
  }

  /* ---------- user ---------- */
  function makeUser() {
    return {
      isOwner: () => !!(AUTH.ok() && AUTH.profile.role === 'admin'),
      me: async () => AUTH.session ? { id: AUTH.session.user.id, email: AUTH.session.user.email } : null,
      can: async () => !!AUTH.ok() || !AUTH.session
    };
  }

  /* ---------- assets: private bucket, link resolved to a signed URL on click ---------- */
  function makeAssets() {
    return {
      async upload(file) {
        if (pvRO()) { pvRes(); throw new Error(typeof tx === 'function' ? tx('معاينة فقط', 'Preview only') : 'معاينة فقط'); }
        const role = AUTH.ok() ? AUTH.profile.role : 'anon';
        if (role === 'anon' && file.size > 10 * 1024 * 1024) throw new Error('حجم الملف يتجاوز 10 ميجابايت.');
        if (role === 'anon' && !/\.(pdf|jpe?g|png|webp|docx?)$/i.test(file.name || '')) throw new Error('الملفات المسموحة: PDF أو صورة أو Word.');
        const dir = role === 'anon' ? 'reg' : role === 'competitor' ? 'c' : 'shared';
        const safe = String(file.name || 'file').replace(/[^\w.\-]+/g, '_').slice(-80);
        const path = `${dir}/${crypto.randomUUID()}/${safe}`;
        const { error } = await sb.storage.from(role === 'anon' ? 'reg' : 'files').upload(path, file, { contentType: file.type || 'application/octet-stream', upsert: false });
        if (error) throw new Error(error.message);
        return { url: '#sbfile:' + path, name: file.name, size: file.size, type: file.type, path };
      }
    };
  }
  document.addEventListener('click', async e => {
    const a = e.target.closest && e.target.closest('a[href^="#sbfile:"]'); if (!a) return;
    e.preventDefault(); e.stopPropagation();
    const path = decodeURIComponent(a.getAttribute('href').slice(8));
    const w = window.open('', '_blank');
    const url = await signed(path);
    if (!url) { if (w) w.close(); alert('تعذّر فتح الملف. قد لا تكون لديك صلاحية الاطلاع عليه.'); return; }
    if (w) w.location = url; else location.href = url;
  }, true);

  /* ---------- downloads ---------- */
  function makeDownloads() {
    return { async save({ filename, data }) { const b = data instanceof Blob ? data : new Blob([data]); const a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = filename; document.body.appendChild(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 800); return true; } };
  }

  window.claude = {
    async use(name) {
      if (!sb) return null;
      await authReady;
      if (name === 'db') return makeDb();
      if (name === 'user') return makeUser();
      if (name === 'assets') return makeAssets();
      if (name === 'downloads') return makeDownloads();
      return null;
    }
  };

  /* ---------- server calls ---------- */
  window.SS_ASSOC = () => VIEW.me || [];
  window.SS_RPC = async function (name, args) { if (!sb) return { error: { message: 'offline' } }; return sb.rpc(name, args); };
  /* a visitor with a started practical-test link uploads the solution; the storage rule checks the link */
  /* round 54: deleting a person goes through the server (reason required, archive); the TD's session removes the files
     (storage policy files_delete_staff); a restored record is read again */
  window.SS_RM = async function (bucket, paths) { if (!sb || !paths || !paths.length) return false; const r = await sb.storage.from(bucket).remove(paths); return !r.error; };
  window.SS_DEL_PERSON = async function (col, id, reason) { if (!sb) return null; const r = await sb.rpc('person_del', { p_col: col, p_id: id, p_reason: reason }); if (r.error || !r.data || !r.data.ok) return null; const L = LIVE[col]; if (L) { L.map.delete(id); L.DIRECT.delete(id); delete VER[vKey(col, id)]; L.emit(); } return r.data; };
  window.SS_FETCH = async function (col, id) { const L = LIVE[col]; if (L) await L.fetchOne(id); };
  window.SS_EXAM_UP = async function (path, file) { if (!sb) return false; const r = await sb.storage.from('files').upload(path, file, { contentType: 'application/octet-stream', upsert: false }); return !r.error; };
  window.SS_TRACK = async function (email, last4) {
    if (!sb) return null;
    const { data, error } = await sb.rpc('track_lookup', { p_email: email, p_last4: last4 });
    return error ? null : data;
  };
})();
