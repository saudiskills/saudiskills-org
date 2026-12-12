/* Saudi Skills — data/auth bridge.
   The portal talks to window.claude.use('db' | 'user' | 'assets' | 'downloads').
   This file provides the same interface on top of Supabase (Auth + Postgres + Storage),
   so the screens stay exactly as they are. Security is enforced by Row Level Security in the database. */
(function () {
  const C = window.SS_CONFIG || {};
  const ready = !!(C.SUPABASE_URL && C.SUPABASE_ANON_KEY && window.supabase);
  const sb = ready ? window.supabase.createClient(C.SUPABASE_URL, C.SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } }) : null;
  window.SB = sb;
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
  const authReady = (async () => {
    if (!sb) { AUTH.ready = true; AUTH.err = 'config'; return; }
    try { const { data } = await sb.auth.getSession(); AUTH.session = data.session; await loadProfile(); } catch (e) { AUTH.err = 'net'; }
    AUTH.ready = true;
    sb.auth.onAuthStateChange(async (ev, session) => {
      const prev = AUTH.session && AUTH.session.user.id; AUTH.session = session;
      if (ev === 'PASSWORD_RECOVERY') AUTH.recovery = true;
      if (ev === 'SIGNED_OUT' || (session && session.user.id !== prev) || ev === 'USER_UPDATED') { await loadProfile(); location.reload(); }
    });
  })();
  AUTH.whenReady = authReady;
  AUTH.ok = () => !!(AUTH.profile && AUTH.profile.active && !AUTH.profile.must_change);
  AUTH.reloadProfile = loadProfile;

  /* ---------- db: collection(c).onSnapshot / doc(id).set / doc(id).delete ---------- */
  const KTK = {}, VIEW = {}, EXP = {}, GRD = {};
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
            const map = new Map(); let alive = true;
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
                  const { data, error } = await sb.from('docs').select('id,data').eq('col', col).range(from, from + step - 1);
                  if (error) throw error;
                  data.forEach(r => { if (ID_OK.test(r.id)) map.set(r.id, r); });
                  if (data.length < step) break; from += step;
                }
                // executive management: no row access at all; one function returns a reduced, read-only copy
                if (AUTH.ok() && (AUTH.profile.role === 'viewer' || AUTH.profile.role === 'assoc') && ['competitors', 'experts', 'flow', 'plans', 'prices', 'natlist', 'boq'].includes(col)
                    && !(AUTH.profile.role === 'viewer' && !(AUTH.profile.scopes || ['kpi', 'comps']).some(x => x !== 'equip'))) {
                  try { VIEW.p = VIEW.p || sb.rpc(AUTH.profile.role === 'assoc' ? 'assoc_data' : 'viewer_data'); const v = await VIEW.p; if (!v.error && v.data && v.data.ok && Array.isArray(v.data.me)) VIEW.me = v.data.me.map(x => Object.assign({ id: x.id }, x.data)); if (!v.error && v.data && v.data.ok && col === 'flow' && Array.isArray(v.data.files)) map.set('files', { id: 'files', data: { list: v.data.files } }); if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) map.set(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // granted screens (round 35): a read-only copy of what the granted screens need, within the granted skills
                if (AUTH.ok() && (AUTH.profile.role === 'viewer' || AUTH.profile.role === 'assoc') && AUTH.profile.grants && Object.keys(AUTH.profile.grants).length && ['competitors', 'experts', 'flow', 'plans', 'prices', 'natlist', 'boq'].includes(col)) {
                  try { GRD.p = GRD.p || sb.rpc('granted_data'); const v = await GRD.p; if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) map.set(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // experts: no money reaches them; plans, bills of quantities and the national template come stripped of prices
                if (AUTH.ok() && AUTH.profile.role === 'expert' && ['plans', 'boq', 'natlist'].includes(col)) {
                  try { EXP.p = EXP.p || sb.rpc('expert_docs'); const v = await EXP.p; if (!v.error && v.data && v.data.ok) (v.data[col] || []).forEach(x => { if (x && ID_OK.test(x.id)) map.set(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // participations: the expert's share of each competition (his skills only)
                if (col === 'flow' && AUTH.ok() && AUTH.profile.role === 'expert') {
                  try { const v = await sb.rpc('part_mine'); if (!v.error && Array.isArray(v.data)) v.data.forEach(x => { if (x && ID_OK.test(x.id)) map.set(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                }
                // the files list and the final evaluation are hidden from experts / competitors; the database returns their own share
                if (col === 'flow' && AUTH.ok() && (AUTH.profile.role === 'expert' || AUTH.profile.role === 'competitor')) {
                  try { const f = await sb.rpc('my_files'); if (!f.error && Array.isArray(f.data)) map.set('files', { id: 'files', data: { list: f.data } }); } catch (e) {}
                  if (AUTH.profile.role === 'competitor') {
                    try { const d = await sb.rpc('my_docs'); if (!d.error && Array.isArray(d.data)) d.data.forEach(x => { if (x && ID_OK.test(x.id)) map.set(x.id, { id: x.id, data: x.data }); }); } catch (e) {}
                  }
                }
                emit();
              } catch (e) { if (onErr) onErr({ code: e.code || 'error' }); return; }
              if (!alive) return;
              sb.channel('docs-' + col + '-' + Math.random().toString(36).slice(2))
                .on('postgres_changes', { event: '*', schema: 'public', table: 'docs', filter: 'col=eq.' + col }, p => {
                  if (p.eventType === 'DELETE') { if (p.old && p.old.id) map.delete(p.old.id); }
                  else if (p.new && ID_OK.test(p.new.id)) map.set(p.new.id, { id: p.new.id, data: p.new.data });
                  emit();
                }).subscribe();
            })();
            return () => { alive = false; };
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
                  return;
                }
                const row = { col, id, data: body };
                const anon = !AUTH.session;
                const q = anon ? sb.from('docs').insert(row) : sb.from('docs').upsert(row, { onConflict: 'col,id' });
                const { error } = await q;
                if (error) { const e = new Error(error.code === '23505' ? 'يوجد طلب مسجل بنفس رقم الجوال أو البريد الإلكتروني.' : error.code === '42501' ? 'لا تملك صلاحية حفظ هذا السجل.' : /too many registrations/.test(error.message || '') ? 'عدد الطلبات كبير في هذه اللحظة. أعد المحاولة بعد دقائق.' : /(region|city) required/.test(error.message || '') ? 'أكمل المنطقة والمدينة.' : /name3 required/.test(error.message || '') ? 'اكتب الاسم الثلاثي بالعربية: الاسم واسم الأب واللقب.' : /registration closed/.test(error.message || '') ? 'التسجيل مغلق حالياً' : 'تعذّر الحفظ. حاول مرة أخرى.'); e.code = error.code === '42501' ? 'invalid_argument' : (error.code === '23505' ? 'duplicate' : 'error'); throw e; }
              },
              async delete() { const { data, error } = await sb.from('docs').delete().eq('col', col).eq('id', id).select('id'); if (error) throw new Error(error.message); return Array.isArray(data) ? data.length : 0; }   /* round 49: rows actually deleted (RLS refusals delete nothing) */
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
  window.SS_API = async function (path, body) {
    const tok = AUTH.session && AUTH.session.access_token;
    const r = await fetch('/api/' + path, { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + (tok || '') }, body: JSON.stringify(body || {}) });
    let j = null; try { j = await r.json(); } catch (e) {}
    return { ok: r.ok, status: r.status, body: j || {} };
  };
  window.SS_ASSOC = () => VIEW.me || [];
  window.SS_RPC = async function (name, args) { if (!sb) return { error: { message: 'offline' } }; return sb.rpc(name, args); };
  /* a visitor with a started practical-test link uploads the solution; the storage rule checks the link */
  window.SS_EXAM_UP = async function (path, file) { if (!sb) return false; const r = await sb.storage.from('files').upload(path, file, { contentType: 'application/octet-stream', upsert: false }); return !r.error; };
  window.SS_TRACK = async function (email, last4) {
    if (!sb) return null;
    const { data, error } = await sb.rpc('track_lookup', { p_email: email, p_last4: last4 });
    return error ? null : data;
  };
})();
