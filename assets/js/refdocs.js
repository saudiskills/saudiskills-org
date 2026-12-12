/* Round 55 (12 Dec 2026): «وثائق منظمة المهارات والاجتماعات» — the reference documents of the Technical Delegate (add, edit,
   delete, «عرض للخبراء») and the Official Delegate (view, download), and the «ملفات المشاركة» button on each participation card.
   A shared document tied to a participation event opens, view only, from «ملفات المشاركة» of that event for its experts and for
   the users granted the «المشاركات» screen; a shared document not tied to an event goes to the experts' «الملفات المهمة» (and to
   users granted that screen). Experts get a «وثيقة جديدة» item until the TD stops sharing. «الملفات المهمة» is closed to the OD.
   Files sit in the private bucket «refdocs» (up to 5 GB; above 6 MB by resumable upload). Every rule is enforced by the database
   (security_hardening55.sql). */
(function () {
  if (typeof PORTAL === 'undefined' || typeof pagePortal !== 'function') return;
  const sb = window.SB;
  const BK = 'refdocs', TTL = 120, MAXB = 5 * 1024 * 1024 * 1024, TUS_MIN = 6 * 1024 * 1024;
  const OKX = /\.(pdf|png|jpe?g|webp|gif|docx?|xlsx?|pptx?|csv|txt|eml|msg|zip)$/i, PRV = /\.(pdf|png|jpe?g|webp|gif)$/i;
  const CATS = [['corr', 'مراسلات ومخاطبات رسمية', 'Official correspondence'], ['inv', 'دعوات وطلبات استضافة', 'Invitations & RFPs'], ['rules', 'لوائح ووثائق المسابقات', 'Rules & competition documents'],
    ['mins', 'اجتماعات ومحاضر', 'Meetings & minutes'], ['lists', 'قوائم وترشيحات', 'Lists & nominations'], ['rep', 'تقارير المهمات', 'Mission reports'], ['fin', 'الشؤون المالية', 'Financial'], ['res', 'النتائج', 'Results']];
  const SRC = { upload: ['رفع مباشر', 'Upload'], email: ['بريد وارد', 'Email'], meeting: ['اجتماع', 'Meeting'], portal: ['بوابة WSI', 'WSI portal'] };
  const TL = { pdf: 'PDF', xls: 'XLS', doc: 'DOC', img: 'IMG', mail: 'EML', zip: 'ZIP' };
  const RD = { list: null, groups: [], busy: false, mine: null, mineAt: 0, mineBusy: false, S: { cat: 'all', ev: 'all', yr: 'all', src: 'all', q: '', view: 'ev', more: {} }, up: [], keep: [], edit: null };

  /* ---------- who ---------- */
  const role = () => (typeof window.SS_ROLE === 'function' ? window.SS_ROLE() : null);
  const pv = () => !!(state.asExpert || state.asComp || state.asUser || ROLE.grSub);
  const isTD = () => role() === 'admin' && !state.asOD && !pv();
  const isOD = () => (role() === 'od' || (role() === 'admin' && state.asOD)) && !pv();
  const rdOk = () => !!(sb && Store.mode === 'db' && (isTD() || isOD()));
  const audRole = () => role() === 'expert' || role() === 'viewer' || role() === 'assoc';   /* the real accounts (the TD's previews keep the role «admin») */
  const odNow = () => !ROLE.grSub && (role() === 'od' || (role() === 'admin' && !!state.asOD));

  /* ---------- style (the site's own tokens and patterns) ---------- */
  const st = document.createElement('style');
  st.textContent = `.rd{display:flex;flex-direction:column;gap:16px}.rd .cp-top h2{margin:0}
.rd-k{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px}.rd-k .card{display:flex;flex-direction:column;gap:6px;text-align:start;min-height:120px}
.rd-k .card small{font-size:12.5px;color:var(--muted)}.rd-k .card .stat small{font-size:15px;color:var(--muted);font-weight:600}
.rd-cats{display:flex;flex-wrap:wrap;gap:6px}.rd-cats .chip{cursor:pointer;display:inline-flex;gap:6px;align-items:center}
.rd-cats .chip i{font-style:normal;font-size:11.5px;font-weight:700;background:var(--off-l);color:var(--muted);border-radius:99px;padding:0 7px}.rd-cats .chip.on i{background:rgba(255,255,255,.22);color:#fff}
.rd-f{display:flex;flex-wrap:wrap;gap:10px;align-items:center}.rd-f select{border:1px solid var(--line);border-radius:10px;padding:0 12px;min-height:44px;background:#fff;font:inherit;font-size:14px;min-width:160px}
.rd-f .rd-vw{display:flex;gap:6px;margin:0 0 0 auto}.rd-vw .chip{cursor:pointer;min-height:44px;display:inline-flex;align-items:center}[dir=rtl] .rd-f .rd-vw{margin:0 auto 0 0}
.rd-sh{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:8px;padding:14px 20px;background:var(--green-l)}.rd-sh h3{margin:0;font-size:16px;color:var(--green-d)}
.rd-sh .m{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.rd-sh .m span{font-size:12.5px;color:var(--muted)}.rd-sh .m b{font-size:12px;font-weight:700;color:var(--green-d);background:#fff;border-radius:99px;padding:2px 10px}
.rd-row{display:grid;grid-template-columns:44px minmax(0,2.4fr) 104px minmax(0,1.15fr) auto;gap:14px;align-items:center;padding:12px 20px;border-top:1px solid var(--line);background:#fff}.rd-row:hover,.rd-row.on{background:#fbfaff}
.rd-ic{width:40px;height:46px;border-radius:8px;display:grid;place-items:center;font-size:10.5px;font-weight:700;letter-spacing:.3px;position:relative;color:#fff}
.rd-ic::after{content:'';position:absolute;top:0;inset-inline-end:0;width:11px;height:11px;background:rgba(255,255,255,.55);border-end-start-radius:6px}
.rd-ic.pdf{background:#b3392f}.rd-ic.xls{background:#1f7a4d}.rd-ic.doc{background:#2a5d8f}.rd-ic.img{background:#a86a12}.rd-ic.mail{background:var(--green)}.rd-ic.zip{background:#5d6763}
.rd-t{min-width:0;display:flex;flex-direction:column;gap:2px}.rd-t b{font-size:15px;font-weight:600;line-height:1.45}.rd-t span{font-size:12.5px;color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.rd-t .fl{display:flex;flex-wrap:wrap;gap:6px;margin-top:4px}.rd-d{font-size:13.5px;font-weight:600;color:var(--ink)}.rd-d small{display:block;font-size:12px;color:var(--muted);font-weight:500}
.rd-c{display:flex;flex-wrap:wrap;gap:6px;min-width:0}.rd-cat{font-size:12px;font-weight:600;border-radius:99px;padding:2px 10px;white-space:nowrap;background:var(--off-l);color:var(--ink)}
.rd-a{display:flex;gap:6px;justify-content:flex-end}.rd-a .btn{min-height:36px}.rd-new{font-size:11px;font-weight:700;color:var(--gold);background:var(--gold-l);border-radius:99px;padding:1px 8px}
.rd-more{all:unset;cursor:pointer;display:block;text-align:center;padding:12px;border-top:1px solid var(--line);color:var(--green);font-size:13.5px;font-weight:600;background:#fff}
.fv-p.rd-v{width:min(1020px,100%)}.rd-vb{flex:1;display:grid;grid-template-columns:minmax(0,1fr) 300px;min-height:0}.rd-vb .fv-b{display:flex}
.rd-vb .fv-b iframe,.rd-vb .fv-b img{width:100%;height:100%;border:0;object-fit:contain}
.rd-meta{border-inline-start:1px solid var(--line);padding:16px;overflow:auto;display:flex;flex-direction:column;gap:14px;background:#fff}
.rd-meta dl{margin:0;display:grid;grid-template-columns:92px 1fr;gap:8px 10px;font-size:13.5px}.rd-meta dt{color:var(--muted)}.rd-meta dd{margin:0;font-weight:600;min-width:0;overflow-wrap:anywhere}.rd-meta h4{margin:0;font-size:14px}
.rd-files{display:flex;flex-direction:column;gap:6px}.rd-files div{display:flex;gap:8px;align-items:center;padding:8px 10px;border-radius:9px;background:var(--bg);font-size:13px;cursor:pointer}
.rd-files div.on{box-shadow:inset 0 0 0 1px var(--green);background:#fbfaff}.rd-files .rd-ic{width:26px;height:30px;font-size:8px;border-radius:5px;flex:none}
.rd-log{font-size:12.5px;color:var(--muted);display:flex;flex-direction:column;gap:4px}
.rd-tb{display:flex;gap:8px;align-items:center;padding:8px 16px;border-bottom:1px solid var(--line);background:#fafafd;font-size:12.5px;color:var(--muted)}.rd-tb .sp{flex:1}
.rd-drop{border:1.5px dashed #c9c5e0;border-radius:12px;background:#fbfaff;padding:18px;text-align:center;display:flex;flex-direction:column;gap:4px;align-items:center;cursor:pointer}
.rd-drop b{color:var(--green-d)}.rd-drop span{font-size:12.5px;color:var(--muted)}
.rd-up{display:flex;flex-direction:column;gap:6px;margin-top:8px}.rd-up div{display:grid;grid-template-columns:28px minmax(0,1fr) auto auto;gap:10px;align-items:center;padding:8px 10px;border:1px solid var(--line);border-radius:9px;font-size:13px;background:#fff}
.rd-up .rd-ic{width:26px;height:30px;font-size:8px;border-radius:5px}.rd-up button{all:unset;cursor:pointer;color:var(--muted);padding:0 4px}
.rd-seg{display:flex;flex-wrap:wrap;gap:6px;padding-top:2px}.rd-seg .chip{cursor:pointer}
.rd-ck{display:flex;gap:18px;flex-wrap:wrap;padding-top:6px}.rd-ck label{display:inline-flex;gap:6px;align-items:center;font-size:13.5px;font-weight:500}.rd-ck input{width:18px;height:18px}
.rd-ck label.off{opacity:.5}.modal.rd-m{max-width:860px}
@media (max-width:900px){.rd-k{grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}.rd-k .card{min-height:0;padding:14px}.rd-k .stat{font-size:26px}
.rd-row{grid-template-columns:40px minmax(0,1fr) auto;gap:10px;padding:12px 14px}.rd-row .rd-d,.rd-row .rd-c{display:none}.rd-t .sub-m{display:flex!important}
.rd-a .btn:nth-child(2){display:none}.rd-f select{flex:1 1 140px;min-width:0}.rd-f .rd-vw{margin:0!important}
.rd-vb{grid-template-columns:1fr;overflow:auto}.rd-vb .fv-b{min-height:60vh}.rd-meta{border-inline-start:0;border-top:1px solid var(--line)}.rd-sh{padding:12px 14px}}
.rd-t .sub-m{display:none;gap:6px;flex-wrap:wrap;align-items:center;font-size:12px;color:var(--muted)}`;
  document.head.appendChild(st);

  /* ---------- helpers ---------- */
  const catN = k => { const c = CATS.find(x => x[0] === k); return c ? tx(c[1], c[2]) : k; };
  const evs = () => (typeof evList === 'function' ? evList() : []);
  const grp = id => { const e = evs().find(x => x.id === id); if (e) return { id, ar: e.ar, en: e.en, when: typeof evWhen === 'function' ? evWhen(e) : '', where: '', ev: e }; const g = RD.groups.find(x => x.id === id); return g ? { id, ar: g.ar, en: g.en || g.ar, when: g.whn || '', where: g.whr || '' } : { id: '', ar: 'عامة', en: 'General', when: '', where: '' }; };
  const grpN = id => { const g = grp(id); return tx(g.ar, g.en); };
  const ext = n => ((/\.([A-Za-z0-9]{1,5})$/.exec(n || '') || [])[1] || '').toLowerCase();
  const kind = n => { const e = ext(n); return e === 'pdf' ? 'pdf' : /^(xlsx?|csv)$/.test(e) ? 'xls' : /^(docx?|pptx?|txt)$/.test(e) ? 'doc' : /^(png|jpe?g|webp|gif)$/.test(e) ? 'img' : /^(eml|msg)$/.test(e) ? 'mail' : e === 'zip' ? 'zip' : 'doc'; };
  const dkind = r => (r.files || []).length ? kind(r.files[0].p) : r.src === 'email' ? 'mail' : 'doc';
  const ic = t => `<span class="rd-ic ${t}">${TL[t]}</span>`;
  const sz = b => !b ? '' : b >= 1048576 ? (b / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(b / 1024)) + ' KB';
  const tot = r => (r.files || []).reduce((a, f) => a + (+f.size || 0), 0);
  const ago = d => (new Date(todayISO()) - new Date(d)) / 864e5;
  const titleOf = r => tx(r.title_ar, r.title_en || r.title_ar);
  const aud = r => r.aud || {};
  async function rpc(n, a) { try { const r = await sb.rpc(n, a || {}); return r.error ? { ok: false, error: r.error.message } : r.data; } catch (e) { return { ok: false, error: 'net' }; } }
  const ERR = { personal: ['الوثيقة تحتوي بيانات شخصية ولا تُعرض.', 'This document contains personal data and cannot be shared.'], noevent: ['اختر فعالية من المشاركات لعرضها للخبراء.', 'Choose a participation event to share with experts.'],
    nopreview: ['لا يوجد مرفق PDF أو صورة يمكن عرضه.', 'No PDF or image attachment to show.'], files: ['تعذّر حذف المرفقات.', 'The attachments could not be removed.'], forbidden: ['غير مصرّح.', 'Not allowed.'] };
  const errT = e => ERR[e] ? tx(ERR[e][0], ERR[e][1]) : tx('تعذّر الحفظ. حاول مرة أخرى.', 'Could not save. Please try again.');

  /* ---------- data ---------- */
  function load(force) {
    if (!rdOk() || RD.busy || (RD.list && !force)) return; RD.busy = true;
    Promise.all([sb.from('refdocs').select('*'), sb.from('refdoc_groups').select('*')]).then(([a, g]) => {
      RD.list = a.error ? [] : (a.data || []); RD.groups = g.error ? [] : (g.data || []).sort((x, y) => (x.ord || 0) - (y.ord || 0)); RD.busy = false; scheduleRender();
    }).catch(() => { RD.busy = false; RD.list = RD.list || []; });
  }
  function loadMine(force) {
    if (!sb || !audRole() || RD.mineBusy || (!force && RD.mine && Date.now() - RD.mineAt < 30000)) return; RD.mineBusy = true;
    rpc('refdocs_mine').then(v => { RD.mine = Array.isArray(v) ? v : []; RD.mineAt = Date.now(); RD.mineBusy = false; scheduleRender(); });
  }
  if (window.SS_AUTH && window.SS_AUTH.whenReady) window.SS_AUTH.whenReady.then(() => { load(); loadMine(); });

  /* ---------- signed links (short-lived; inline for viewing, attachment for the delegates' download) ---------- */
  async function signed(p, dlName) { const r = await sb.storage.from(BK).createSignedUrl(p, TTL, dlName ? { download: dlName } : undefined); return r && r.data && r.data.signedUrl ? r.data.signedUrl : null; }
  async function openFile(r, f, dl) {
    const o = await rpc('refdoc_open', { p_id: r.id, p_path: f.p, p_dl: !!dl }); if (!o || !o.ok) return null;
    return signed(f.p, dl ? (f.name || f.p.split('/').pop()) : null);
  }

  /* ---------- the archive screen ---------- */
  const src = () => RD.list;
  function filtered() {
    const S = RD.S, q = S.q.trim().toLowerCase();
    return (src() || []).filter(r => (S.cat === 'all' || r.cat === S.cat) && (S.ev === 'all' || (r.ev || '') === S.ev) && (S.yr === 'all' || String(r.doc_date).slice(0, 4) === S.yr) && (S.src === 'all' || r.src === S.src)
      && (!q || [r.title_ar, r.title_en, r.notes, r.issuer, r.due].concat((r.files || []).map(f => f.name)).join(' ').toLowerCase().includes(q)));
  }
  function order() {
    const t = todayISO(), E = evs(), fut = E.filter(e => (e.end || e.start) >= t).sort((a, b) => (a.start || '').localeCompare(b.start || '')).map(e => e.id);
    const past = E.filter(e => (e.end || e.start) < t).sort((a, b) => (b.start || '').localeCompare(a.start || '')).map(e => e.id);
    const ids = fut.concat(RD.groups.map(g => g.id), past); (src() || []).forEach(r => { if (!ids.includes(r.ev || '')) ids.push(r.ev || ''); }); return ids;
  }
  const flagH = r => (r.personal ? `<span class="ex-chip ex-no">${tx('بيانات شخصية', 'Personal data')}</span>` : '') + (r.fin ? `<span class="ex-chip ex-new">${tx('مالي', 'Financial')}</span>` : '') + (r.act ? `<span class="ex-chip ex-ok">${tx('مطلوب إجراء', 'Action due')}</span>` : '')
    + (aud(r).exp ? `<span class="ex-chip ex-ok">${tx('معروضة للخبراء', 'Shown to experts')}</span>` : '');
  function row(r, tl) {
    const n = (r.files || []).length, nn = n > 1 ? ` · ${n} ${tx('مرفقات', 'attachments')}` : n === 1 ? ' · ' + tx('مرفق واحد', '1 attachment') : '';
    const fl = flagH(r);
    return `<div class="rd-row" data-id="${esc(r.id)}">${ic(dkind(r))}
      <div class="rd-t"><b><a href="javascript:void 0" onclick="rfdView('${esc(r.id)}')" style="color:inherit">${esc(r.title_ar)}</a> ${ago(r.doc_date) <= 7 ? `<span class="rd-new">${tx('جديد', 'New')}</span>` : ''}</b>${r.title_en ? `<span dir="auto">${esc(r.title_en)}</span>` : ''}
        <span class="sub-m">${fmtDate(r.doc_date)} · <span class="rd-cat">${catN(r.cat)}</span></span>
        ${fl || (r.act && r.due) ? `<span class="fl">${fl}${r.due ? `<span class="stat-l" style="font-size:12px">${esc(r.due)}</span>` : ''}</span>` : ''}</div>
      <div class="rd-d">${fmtDate(r.doc_date)}<small>${tx(...(SRC[r.src] || SRC.upload))}${nn}</small></div>
      <div class="rd-c"><span class="rd-cat">${catN(r.cat)}</span>${tl ? `<span class="rd-cat">${esc(grpN(r.ev || ''))}</span>` : ''}</div>
      <div class="rd-a"><button class="btn sec sm" onclick="rfdView('${esc(r.id)}')">${tx('عرض', 'View')}</button>${n ? `<button class="btn sec sm" onclick="rfdDl('${esc(r.id)}')">${tx('تحميل', 'Download')}</button>` : ''}</div></div>`;
  }
  function page() {
    load(); const S = RD.S, A = src() || [], L0 = filtered();
    if (!src()) return `<div class="rd"><div class="cp-top"><div><h2>${tx('وثائق منظمة المهارات والاجتماعات', 'Skills Organisation & Meetings Documents')}</h2></div></div><div class="card"><p class="stat-l">${tx('جارٍ التحميل…', 'Loading…')}</p></div></div>`;
    const cnt = k => A.filter(r => r.cat === k).length, wk = A.filter(r => ago(r.doc_date) <= 7).sort((a, b) => String(b.doc_date).localeCompare(String(a.doc_date)));
    const act = A.filter(r => r.act).sort((a, b) => String(b.doc_date).localeCompare(String(a.doc_date))), nG = new Set(A.map(r => r.ev || '')).size;
    const yrs = [...new Set(A.map(r => String(r.doc_date).slice(0, 4)))].sort().reverse(), ids = order();
    const filt = S.cat !== 'all' || S.ev !== 'all' || S.yr !== 'all' || S.src !== 'all' || S.q.trim();
    let body;
    if (S.view === 'tl') body = L0.length ? `<section class="ex-sec">${L0.slice().sort((a, b) => String(b.doc_date).localeCompare(String(a.doc_date))).map(r => row(r, 1)).join('')}</section>` : '';
    else body = ids.map(id => { const G = L0.filter(r => (r.ev || '') === id).sort((a, b) => String(b.doc_date).localeCompare(String(a.doc_date)) || String(b.id).localeCompare(String(a.id))); if (!G.length) return '';
      const g = grp(id), lim = filt || S.more[id] ? G.length : 5, show = G.slice(0, lim);
      return `<section class="ex-sec"><div class="rd-sh"><h3>${esc(tx(g.ar, g.en))}</h3><div class="m">${g.when ? `<b>${esc(g.when)}</b>` : ''}${g.where ? `<span>${esc(g.where)}</span>` : ''}<span>· ${G.length} ${tx('وثيقة', 'documents')}</span></div></div>
        ${show.map(r => row(r)).join('')}${G.length > show.length ? `<button class="rd-more" onclick="rfdMore('${esc(id)}')">${tx(`عرض ${G.length - show.length} وثائق أخرى`, `Show ${G.length - show.length} more`)}</button>` : ''}</section>`; }).join('');
    if (!body) body = emptyBox(tx('لا توجد وثائق', 'No documents'), '');
    const opt = (v, cur, t) => `<option value="${esc(v)}" ${cur === v ? 'selected' : ''}>${esc(t)}</option>`;
    return `<div class="rd">
    <div class="cp-top"><div><h2>${tx('وثائق منظمة المهارات والاجتماعات', 'Skills Organisation & Meetings Documents')}</h2></div>
      <div class="cp-tools"><label class="cp-search"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true" style="color:var(--muted)"><circle cx="11" cy="11" r="7"></circle><path d="M20 20l-3.5-3.5"></path></svg><input type="search" id="rd-q" value="${esc(S.q)}" placeholder="${tx('ابحث في العناوين والملاحظات والمرفقات', 'Search titles, notes and attachments')}" aria-label="${tx('بحث', 'Search')}" oninput="rfdQ(this.value)"></label>${isTD() ? `${!A.length ? `<label class="btn sec" style="cursor:pointer">${tx('استيراد', 'Import')}<input type="file" webkitdirectory multiple style="display:none" onchange="rfdImport(this)"></label>` : ''}<button type="button" class="btn" onclick="rfdEdit()">+ ${tx('إضافة وثيقة', 'Add document')}</button>` : ''}</div></div>
    <div class="rd-k">
      <div class="card"><span class="stat-l">${tx('إجمالي الوثائق', 'Documents')}</span><span class="stat">${A.length} <small>/ ${nG} ${tx('فعاليات', 'events')}</small></span><small>${A.reduce((a, r) => a + (r.files || []).length, 0)} ${tx('مرفقاً محفوظاً', 'attachments stored')}</small></div>
      <div class="card"><span class="stat-l">${tx('أُضيف خلال 7 أيام', 'Added in the last 7 days')}</span><span class="stat" style="color:var(--green)">${wk.length}</span><small>${wk.length ? tx('آخرها: ', 'Latest: ') + esc(titleOf(wk[0])) + ' — ' + esc(grpN(wk[0].ev || '')) : ''}</small></div>
      <div class="card"><span class="stat-l">${tx('مطلوب إجراء', 'Action due')}</span><span class="stat" style="color:var(--amber)">${act.length}</span><small>${act.length && act[0].due ? tx('أقربها: ', 'Next: ') + esc(act[0].due) : ''}</small></div>
      <div class="card"><span class="stat-l">${tx('الشؤون المالية', 'Financial')}</span><span class="stat" style="color:var(--ink)">${cnt('fin')}</span><small>${tx('فواتير وإيصالات وتسويات', 'Invoices, receipts and settlements')}</small></div>
    </div>
    <div class="rd-cats"><label class="chip ${S.cat === 'all' ? 'on' : ''}" onclick="rfdSet('cat','all')">${tx('الكل', 'All')} <i>${A.length}</i></label>${CATS.map(c => `<label class="chip ${S.cat === c[0] ? 'on' : ''}" onclick="rfdSet('cat','${c[0]}')">${tx(c[1], c[2])} <i>${cnt(c[0])}</i></label>`).join('')}</div>
    <div class="rd-f">
      <select aria-label="${tx('الفعالية', 'Event')}" onchange="rfdSet('ev',this.value)">${opt('all', S.ev, tx('كل الفعاليات', 'All events'))}${ids.filter(id => A.some(r => (r.ev || '') === id)).map(id => opt(id, S.ev, grpN(id))).join('')}</select>
      <select aria-label="${tx('السنة', 'Year')}" onchange="rfdSet('yr',this.value)">${opt('all', S.yr, tx('كل السنوات', 'All years'))}${yrs.map(y => opt(y, S.yr, y)).join('')}</select>
      <select aria-label="${tx('المصدر', 'Source')}" onchange="rfdSet('src',this.value)">${opt('all', S.src, tx('كل المصادر', 'All sources'))}${Object.keys(SRC).map(k => opt(k, S.src, tx(...SRC[k]))).join('')}</select>
      <span class="rd-vw"><label class="chip ${S.view === 'ev' ? 'on' : ''}" onclick="rfdSet('view','ev')">${tx('حسب الفعالية', 'By event')}</label><label class="chip ${S.view === 'tl' ? 'on' : ''}" onclick="rfdSet('view','tl')">${tx('خط زمني', 'Timeline')}</label></span>
    </div>
    ${body}</div>`;
  }
  window.rfdSet = function (k, v) { RD.S[k] = v; render(); };
  window.rfdMore = function (id) { RD.S.more[id] = 1; render(); };
  let qT = null;
  window.rfdQ = function (v) { RD.S.q = v; clearTimeout(qT); qT = setTimeout(() => { render(); const e = document.getElementById('rd-q'); if (e) { e.focus(); e.setSelectionRange(e.value.length, e.value.length); } }, 250); };

  /* ---------- viewer drawer (the site's file viewer, with a details column for the delegates) ---------- */
  const DV = { r: null, i: 0, staff: false };
  function frame(f) {
    if (!f) return `<div style="padding:30px;text-align:center;width:100%" class="stat-l">${tx('لا توجد مرفقات.', 'No attachments.')}</div>`;
    if (!PRV.test(f.p)) return `<div style="padding:30px;text-align:center;width:100%" class="stat-l">${tx('لا يمكن عرض هذا النوع من الملفات هنا. استخدم زر «تحميل».', 'Preview not available. Use Download.')}</div>`;
    return /\.pdf$/i.test(f.p) ? `<iframe title="${esc(f.name || '')}"></iframe>` : `<img alt="${esc(f.name || '')}">`;
  }
  async function fill() {
    const r = DV.r, f = (r.files || [])[DV.i]; const el = document.querySelector('#fv .fv-b iframe, #fv .fv-b img'); if (!el || !f) return;
    const u = await openFile(r, f, false); const e2 = document.querySelector('#fv .fv-b iframe, #fv .fv-b img'); if (!e2) return;
    if (u) e2.src = u; else e2.outerHTML = `<div style="padding:30px;text-align:center;width:100%" class="stat-l">${tx('تعذّر فتح الملف. قد لا تكون لديك صلاحية الاطلاع عليه.', 'Could not open the file.')}</div>`;
  }
  function logH(r) {
    const L2 = (Store.list('audit') || []).filter(a => a.rd === r.id).sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, 8);
    return L2.length ? `<div class="rd-log"><h4 style="color:var(--ink)">${tx('السجل', 'Log')}</h4>${L2.map(a => `<span>${esc(String(a.t || '').split(':')[0])} — ${esc(a.by || '')} — ${fmtDate(String(a.at).slice(0, 10))}</span>`).join('')}</div>` : '';
  }
  function drawer() {
    const r = DV.r, f = (r.files || [])[DV.i], staff = DV.staff, A = aud(r);
    const rel = (r.rel || []).map(id => (RD.list || []).find(x => x.id === id)).filter(Boolean);
    const head = `<div class="fv-h"><div><b>${esc(titleOf(r))}</b><div class="stat-l">${esc(grpN(r.ev || ''))} · ${fmtDate(r.doc_date)}</div></div><div style="display:flex;gap:6px">${staff && f ? `<button class="btn sm" onclick="rfdDl('${esc(r.id)}',${DV.i})">${tx('تحميل', 'Download')}</button>` : ''}${staff && isTD() ? `<button class="btn sec sm" onclick="rfdEdit('${esc(r.id)}')">${tx('تعديل', 'Edit')}</button>` : ''}<button class="btn sec sm" onclick="rfdClose()">×</button></div></div>`;
    const tb = f ? `<div class="rd-tb"><span dir="ltr">${esc(f.name || '')}</span>${f.size ? `<span>·</span><span dir="ltr">${sz(f.size)}</span>` : ''}<span class="sp"></span>${(r.files || []).length > 1 ? `<span>${DV.i + 1} / ${(r.files || []).length}</span>` : ''}</div>` : '';
    const files = (r.files || []).length > 1 || staff ? `<div><h4>${tx('المرفقات', 'Attachments')}</h4><div class="rd-files">${(r.files || []).map((x, i) => `<div class="${i === DV.i ? 'on' : ''}" onclick="rfdPick(${i})">${ic(kind(x.p))}<span style="flex:1;min-width:0;overflow-wrap:anywhere">${esc(x.name || '')}</span>${x.size ? `<span class="stat-l" dir="ltr">${sz(x.size)}</span>` : ''}</div>`).join('') || `<span class="stat-l">—</span>`}</div></div>` : '';
    if (!staff) return `<div class="fv-p">${head}${tb}<div class="fv-b">${frame(f)}</div>${(r.files || []).length > 1 ? `<div style="padding:10px 16px;border-top:1px solid var(--line)">${files}</div>` : ''}</div>`;
    const sh = A.exp ? tx('الخبراء', 'Experts') : tx('الممثلان فقط', 'Delegates only');
    return `<div class="fv-p rd-v">${head}${tb}<div class="rd-vb"><div class="fv-b">${frame(f)}</div><div class="rd-meta">
      <dl>${r.title_en ? `<dt>${tx('العنوان (EN)', 'Title (EN)')}</dt><dd dir="ltr" style="text-align:start">${esc(r.title_en)}</dd>` : ''}<dt>${tx('الفعالية', 'Event')}</dt><dd>${esc(grpN(r.ev || ''))}</dd><dt>${tx('التصنيف', 'Category')}</dt><dd><span class="rd-cat">${catN(r.cat)}</span></dd>
        <dt>${tx('تاريخ الوثيقة', 'Date')}</dt><dd>${fmtDate(r.doc_date)}</dd><dt>${tx('المصدر', 'Source')}</dt><dd>${tx(...(SRC[r.src] || SRC.upload))}</dd>${r.issuer ? `<dt>${tx('الجهة المُصدِرة', 'Issuer')}</dt><dd>${esc(r.issuer)}</dd>` : ''}<dt>${tx('المشاركة', 'Shared with')}</dt><dd>${sh}</dd></dl>
      ${flagH(r) ? `<div style="display:flex;gap:6px;flex-wrap:wrap">${flagH(r)}</div>` : ''}${files}
      ${r.notes || r.due ? `<div><h4>${tx('ملاحظات', 'Notes')}</h4><p class="stat-l" style="margin:4px 0 0;white-space:pre-wrap">${esc([r.due, r.notes].filter(Boolean).join('\n'))}</p></div>` : ''}
      ${rel.length ? `<div><h4>${tx('مرتبط بـ', 'Related')}</h4><div class="rd-files">${rel.map(x => `<div onclick="rfdView('${esc(x.id)}')">${ic(dkind(x))}<span style="flex:1">${esc(titleOf(x))}</span></div>`).join('')}</div></div>` : ''}
      ${logH(r)}</div></div></div>`;
  }
  function show(r, staff, i) {
    rfdClose(); DV.r = r; DV.i = i || 0; DV.staff = staff;
    const ov = document.createElement('div'); ov.className = 'fv-ov'; ov.id = 'fv'; ov.onclick = e => { if (e.target === ov) rfdClose(); };
    ov.innerHTML = drawer(); document.body.appendChild(ov); fill();
  }
  window.rfdClose = function () { const e = document.getElementById('fv'); if (e) e.remove(); };
  window.rfdPick = function (i) { if (!DV.r) return; DV.i = i; const ov = document.getElementById('fv'); if (ov) { ov.innerHTML = drawer(); fill(); } };
  window.rfdView = function (id) { const r = (RD.list || []).find(x => x.id === id); if (r && rdOk()) show(r, true, 0); };
  window.rfdDl = async function (id, i) {
    const r = (RD.list || []).find(x => x.id === id); if (!r || !rdOk()) return; const f = (r.files || [])[i || 0]; if (!f) return;
    const u = await openFile(r, f, true); if (!u) { toast(tx('تعذّر تنزيل الملف.', 'Download failed.')); return; }
    try { const x = await fetch(u); if (!x.ok) throw 0; await saveFile(f.name || f.p.split('/').pop(), await x.blob()); } catch (e) { window.open(u, '_blank', 'noopener'); }
  };

  /* ---------- add / edit (TD) ---------- */
  function form() {
    const r = RD.edit || {}, A = aud(r), personal = !!r.personal, isEv = evs().some(e => e.id === (r.ev || ''));
    const evOpts = `<option value="">${tx('عامة', 'General')}</option>` + evs().map(e => `<option value="${esc(e.id)}" ${r.ev === e.id ? 'selected' : ''}>${esc(tx(e.ar, e.en))}</option>`).join('') + RD.groups.map(g => `<option value="${esc(g.id)}" ${r.ev === g.id ? 'selected' : ''}>${esc(tx(g.ar, g.en || g.ar))}</option>`).join('');
    const ups = RD.keep.map((f, i) => `<div>${ic(kind(f.p))}<span>${esc(f.name || '')}</span><span class="stat-l" dir="ltr">${sz(f.size)}</span><button type="button" title="${tx('إزالة', 'Remove')}" onclick="rfdRmKeep(${i})">×</button></div>`).join('')
      + RD.up.map((f, i) => `<div>${ic(kind(f.name))}<span>${esc(f.name)}</span><span class="stat-l" dir="ltr">${sz(f.size)}</span><button type="button" title="${tx('إزالة', 'Remove')}" onclick="rfdRmUp(${i})">×</button></div>`).join('');
    return `<div class="form">
    <div class="fld full"><label>${tx('المرفقات', 'Attachments')}</label><div class="rd-drop" id="rd-drop" onclick="document.getElementById('rd-fi').click()"><b>${tx('اسحب الملفات هنا أو اخترها من الجهاز', 'Drop files here or choose them')}</b><span>${tx('PDF، صور، Word، Excel — حتى 5 جيجابايت للملف', 'PDF, images, Word, Excel — up to 5 GB a file')}</span></div><input type="file" id="rd-fi" multiple style="display:none" onchange="rfdAddFiles(this.files);this.value=''"><div class="rd-up" id="rd-up">${ups}</div></div>
    ${fld(tx('العنوان بالعربية', 'Title (Arabic)'), `<input id="rd-ta" value="${esc(r.title_ar || '')}">`, { req: 1 })}${fld(tx('العنوان بالإنجليزية', 'Title (English)'), `<input id="rd-te" dir="ltr" value="${esc(r.title_en || '')}">`)}
    ${fld(tx('الفعالية', 'Event'), `<select id="rd-ev" onchange="rfdAudSync()">${evOpts}</select>`, { req: 1 })}${fld(tx('تاريخ الوثيقة', 'Document date'), `<input id="rd-dt" type="date" value="${esc(r.doc_date || todayISO())}">`, { req: 1 })}
    <div class="fld full"><label>${tx('التصنيف', 'Category')} <span class="req">*</span></label><div class="rd-seg" id="rd-cat">${CATS.map(c => `<label class="chip ${(r.cat || '') === c[0] ? 'on' : ''}" data-c="${c[0]}" onclick="this.parentElement.querySelectorAll('.chip').forEach(x=>x.classList.remove('on'));this.classList.add('on')">${tx(c[1], c[2])}</label>`).join('')}</div></div>
    ${fld(tx('المصدر', 'Source'), `<select id="rd-src">${Object.keys(SRC).map(k => `<option value="${k}" ${(r.src || 'upload') === k ? 'selected' : ''}>${tx(...SRC[k])}</option>`).join('')}</select>`)}${fld(tx('الجهة المُصدِرة', 'Issuer'), `<input id="rd-is" value="${esc(r.issuer || '')}">`)}
    <div class="fld full"><label>${tx('تنبيهات', 'Flags')}</label><div class="rd-ck"><label><input type="checkbox" id="rd-pd" ${personal ? 'checked' : ''} onchange="rfdAudSync()"> ${tx('يحتوي بيانات شخصية', 'Contains personal data')}</label><label><input type="checkbox" id="rd-fn" ${r.fin ? 'checked' : ''}> ${tx('مالي', 'Financial')}</label><label><input type="checkbox" id="rd-ac" ${r.act ? 'checked' : ''}> ${tx('مطلوب إجراء', 'Action due')}</label></div></div>
    <div class="fld full"><label>${tx('العرض', 'Sharing')}</label><div class="rd-ck"><label id="rd-le"><input type="checkbox" id="rd-ae" ${A.exp ? 'checked' : ''}> ${tx('عرض للخبراء', 'Show to experts')}</label></div></div>
    ${fld(tx('الإجراء المطلوب', 'Action'), `<input id="rd-du" value="${esc(r.due || '')}">`, { full: 1 })}
    <div class="fld full"><label>${tx('ملاحظات', 'Notes')}</label><textarea id="rd-nt">${esc(r.notes || '')}</textarea></div></div>`;
  }
  window.rfdAudSync = function () {
    const pd = document.getElementById('rd-pd'), ev = document.getElementById('rd-ev'); if (!pd || !ev) return;
    [['rd-ae', 'rd-le', pd.checked]].forEach(([i, l, off]) => { const c = document.getElementById(i); c.disabled = off; if (off) c.checked = false; document.getElementById(l).classList.toggle('off', off); });
  };
  function upList() { const b = document.getElementById('rd-up'); if (!b) return; const s = document.createElement('div'); s.innerHTML = form(); const n = s.querySelector('#rd-up'); b.innerHTML = n ? n.innerHTML : ''; }
  window.rfdAddFiles = function (fs) {
    [...(fs || [])].forEach(f => { if (!OKX.test(f.name)) { toast(tx('نوع الملف غير مسموح: ', 'File type not allowed: ') + f.name); return; } if (f.size > MAXB) { toast(tx('حجم الملف يتجاوز الحد المسموح (5 جيجابايت): ', 'The file exceeds 5 GB: ') + f.name); return; } RD.up.push(f); });
    upList();
  };
  window.rfdRmUp = function (i) { RD.up.splice(i, 1); upList(); };
  window.rfdRmKeep = function (i) { RD.keep.splice(i, 1); upList(); };
  window.rfdEdit = function (id) {
    if (!isTD()) return; rfdClose();
    const r = id ? (RD.list || []).find(x => x.id === id) : null; RD.edit = r ? JSON.parse(JSON.stringify(r)) : null; RD.up = []; RD.keep = r ? (r.files || []).slice() : [];
    modal(r ? tx('تعديل وثيقة', 'Edit document') : tx('إضافة وثيقة', 'Add a document'), form(),
      `${r ? `<button class="btn danger" style="margin-inline-end:auto" onclick="rfdDel('${esc(r.id)}')">${tx('حذف', 'Delete')}</button>` : ''}<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" id="rd-go" onclick="rfdSave()">${tx('حفظ في الأرشيف', 'Save to the archive')}</button>`);
    const m = document.querySelector('#modal .modal'); if (m) m.classList.add('rd-m');
    const d = document.getElementById('rd-drop'); if (d) { d.ondragover = e => { e.preventDefault(); }; d.ondrop = e => { e.preventDefault(); rfdAddFiles(e.dataTransfer.files); }; }
    rfdAudSync();
  };
  const fid = () => rid().replace(/[^A-Za-z0-9]/g, '').padEnd(8, '0').slice(0, 16);
  const mb = b => b >= 1073741824 ? (b / 1073741824).toFixed(2) + ' GB' : Math.round(b / 1048576) + ' MB';
  /* resumable upload (TUS) to Supabase Storage: 6 MB chunks, resumes after a dropped connection */
  async function tusUp(p, f, prog) {
    const cfg = window.SS_CONFIG || {}, ss = (await sb.auth.getSession()).data.session; if (!ss) throw new Error('session');
    const ep = cfg.SUPABASE_URL.replace(/\/$/, '') + '/storage/v1/upload/resumable', b64 = x => btoa(unescape(encodeURIComponent(x)));
    const H = { authorization: 'Bearer ' + ss.access_token, apikey: cfg.SUPABASE_ANON_KEY, 'tus-resumable': '1.0.0' };
    let r = await fetch(ep, { method: 'POST', headers: Object.assign({}, H, { 'upload-length': String(f.size), 'x-upsert': 'false',
      'upload-metadata': [['bucketName', BK], ['objectName', p], ['contentType', f.type || 'application/octet-stream'], ['cacheControl', '3600']].map(x => x[0] + ' ' + b64(x[1])).join(',') }) });
    if (r.status !== 201 || !r.headers.get('location')) throw new Error('upload ' + r.status);
    const loc = new URL(r.headers.get('location'), ep).href; const CH = 6 * 1024 * 1024; let off = 0, fails = 0;
    while (off < f.size) {
      try {
        r = await fetch(loc, { method: 'PATCH', headers: Object.assign({}, H, { 'upload-offset': String(off), 'content-type': 'application/offset+octet-stream' }), body: f.slice(off, off + CH) });
        if (r.status === 204) { off = +r.headers.get('upload-offset'); fails = 0; prog(off); continue; }
        if (r.status >= 400 && r.status < 500 && r.status !== 409) throw new Error('upload ' + r.status);
      } catch (e) { if (/^upload 4/.test(e.message)) throw e; }
      if (++fails > 8) throw new Error(tx('انقطع الاتصال أثناء الرفع.', 'Connection lost during upload.'));
      await new Promise(z => setTimeout(z, 1500 * fails));
      try { const h = await fetch(loc, { method: 'HEAD', headers: H }); if (h.ok) off = +h.headers.get('upload-offset'); } catch (e) {}
    }
  }
  function progBox(f) {
    let b = document.getElementById('rd-pg'); const host = document.getElementById('rd-up') || document.querySelector('#modal .mb');
    if (!b && host) { b = document.createElement('div'); b.id = 'rd-pg'; host.after(b); }
    if (b) b.innerHTML = `<p style="margin:8px 0 4px"><b>${esc(f.name)}</b> · <span dir="ltr">${mb(f.size)}</span></p><progress id="dr-p" max="100" value="0" style="width:100%;height:18px"></progress><p class="stat-l" id="dr-t" dir="ltr">0%</p>`;
    return sent => { const p = document.getElementById('dr-p'), t = document.getElementById('dr-t'); const pc = Math.floor(sent / f.size * 100); if (p) p.value = pc; if (t) t.textContent = pc + '% · ' + mb(sent) + ' / ' + mb(f.size); };
  }
  async function upOne(id, f) {
    const p = `${id}/${fid()}.${ext(f.name)}`;
    if (f.size > TUS_MIN) { const pr = progBox(f); try { await tusUp(p, f, pr); } finally { const b = document.getElementById('rd-pg'); if (b) b.remove(); } }
    else { const r = await sb.storage.from(BK).upload(p, f, { contentType: f.type || 'application/octet-stream', upsert: false }); if (r.error) throw new Error(r.error.message || 'upload'); }
    return { p, name: f.name, size: f.size, type: f.type || '' };
  }
  async function saveRow(p, newF) {
    const v = await rpc('refdoc_save', { p });
    if (!v || !v.ok) { if (newF.length) try { await sb.storage.from(BK).remove(newF.map(f => f.p)); } catch (e) {} return v || { ok: false }; }
    return v;
  }
  window.rfdSave = async function () {
    if (!isTD()) return; const g = id => document.getElementById(id); const c = document.querySelector('#rd-cat .chip.on');
    const p = { id: (RD.edit && RD.edit.id) || ('rd' + fid()), title_ar: g('rd-ta').value.trim(), title_en: g('rd-te').value.trim(), ev: g('rd-ev').value, doc_date: g('rd-dt').value, cat: c ? c.dataset.c : '',
      src: g('rd-src').value, issuer: g('rd-is').value.trim(), personal: g('rd-pd').checked, fin: g('rd-fn').checked, act: g('rd-ac').checked, due: g('rd-du').value.trim(), notes: g('rd-nt').value, aud: { exp: g('rd-ae').checked } };
    if (!p.title_ar || !p.doc_date || !p.cat) { toast(tx('العنوان والتاريخ والتصنيف مطلوبة.', 'Title, date and category are required.')); return; }
    const b = g('rd-go'); b.disabled = true; const newF = [];
    try { for (const f of RD.up) newF.push(await upOne(p.id, f)); }
    catch (e) { b.disabled = false; if (newF.length) try { await sb.storage.from(BK).remove(newF.map(f => f.p)); } catch (e2) {} toast(tx('تعذّر رفع الملف.', 'Upload failed.')); return; }
    p.files = RD.keep.concat(newF);
    const v = await saveRow(p, newF); b.disabled = false;
    if (!v.ok) { toast(errT(v.error)); return; }
    const gone = ((RD.edit && RD.edit.files) || []).filter(f => !p.files.some(x => x.p === f.p)).map(f => f.p);
    if (gone.length) try { await sb.storage.from(BK).remove(gone); } catch (e) {}
    const L2 = (RD.list || []).filter(x => x.id !== v.row.id); L2.push(v.row); RD.list = L2; RD.edit = null; RD.up = []; RD.keep = [];
    closeModal(); toast(tx('حُفظت الوثيقة.', 'Saved.')); render();
  };
  window.rfdDel = async function (id) {
    if (!isTD()) return; const r = (RD.list || []).find(x => x.id === id); if (!r) return;
    if (!(await confirmBox(tx(`حذف «${r.title_ar}» ومرفقاتها من الموقع نهائياً؟`, `Delete «${r.title_en || r.title_ar}» and its attachments permanently?`)))) return;
    const ps = (r.files || []).map(f => f.p);
    if (ps.length) { const x = await sb.storage.from(BK).remove(ps); if (x.error) { toast(errT('files')); return; } }
    const v = await rpc('refdoc_del', { p_id: id }); if (!v || !v.ok) { toast(errT(v && v.error)); return; }
    RD.list = (RD.list || []).filter(x => x.id !== id); rfdClose(); toast(tx('حُذفت الوثيقة.', 'Deleted.')); render();
  };

  /* ---------- one-time import of a prepared folder (manifest.json + files), TD only, while the archive is empty ---------- */
  window.rfdImport = async function (inp) {
    if (!isTD()) return; const fs = [...(inp.files || [])]; inp.value = '';
    const mf = fs.find(f => /(^|\/)manifest\.json$/.test(f.webkitRelativePath || f.name)); if (!mf) { toast(tx('لم يُعثر على manifest.json في المجلد.', 'manifest.json not found in the folder.')); return; }
    let M; try { M = JSON.parse(await mf.text()); } catch (e) { toast(tx('ملف manifest.json غير صالح.', 'Invalid manifest.json.')); return; }
    const items = Array.isArray(M.items) ? M.items : []; const base = (mf.webkitRelativePath || '').replace(/manifest\.json$/, '');
    const byPath = {}; fs.forEach(f => { byPath[(f.webkitRelativePath || f.name).slice(base.length)] = f; });
    const miss = []; items.forEach(it => (it.files || []).forEach(x => { if (!byPath[x.file]) miss.push(x.file); }));
    if (miss.length) { toast(tx(`ملفات ناقصة في المجلد: ${miss.length}`, `Missing files: ${miss.length}`)); return; }
    if (!(await confirmBox(tx(`استيراد ${items.length} وثيقة؟`, `Import ${items.length} documents?`)))) return;
    modal(tx('استيراد', 'Import'), `<progress id="rd-ip" max="${items.length}" value="0" style="width:100%;height:18px"></progress><p class="stat-l" id="rd-it">0 / ${items.length}</p>`, '');
    let ok = 0; const bad = [];
    for (const it of items) {
      const have = (RD.list || []).some(x => x.id === it.id);
      if (!have) {
        const newF = [];
        try { for (const x of (it.files || [])) { const f = byPath[x.file]; if (f.size > MAXB || !OKX.test(f.name)) throw new Error('type'); const u = await upOne(it.id, f); u.name = x.name || f.name; newF.push(u); } }
        catch (e) { if (newF.length) try { await sb.storage.from(BK).remove(newF.map(f => f.p)); } catch (e2) {} bad.push(it.id); continue; }
        const v = await saveRow(Object.assign({}, it, { files: newF, aud: { exp: false } }), newF);
        if (v.ok) { RD.list = (RD.list || []).concat([v.row]); ok++; } else bad.push(it.id);
      } else ok++;
      const p = document.getElementById('rd-ip'), t = document.getElementById('rd-it'); if (p) p.value = ok + bad.length; if (t) t.textContent = `${ok + bad.length} / ${items.length}`;
    }
    closeModal(); toast(bad.length ? tx(`استُورد ${ok}، وتعذّر ${bad.length}`, `Imported ${ok}, failed ${bad.length}`) : tx(`استُورد ${ok}`, `Imported ${ok}`)); load(true); render();
  };

  /* ---------- «ملفات المشاركة» on the participation cards, and the experts' «الملفات المهمة» (documents not tied to an event) ---------- */
  const mineRows = () => (RD.mine || []).filter(r => (r.files || []).length);
  const evDocs = ev => rdOk() ? (RD.list || []).filter(r => (r.ev || '') === ev) : audRole() ? mineRows().filter(r => r.event && r.ev === ev) : [];
  function pfRow(r, staff) {
    const n = (r.files || []).length, go = staff ? `rfdView('${esc(r.id)}')` : `rfdXView('${esc(r.id)}')`;
    return `<div class="rd-row" id="rfd-p-${esc(r.id)}">${ic(dkind(r))}<div class="rd-t"><b><a href="javascript:void 0" onclick="${go}" style="color:inherit">${esc(r.title_ar)}</a>${!staff && !r.seen ? ` <span class="rd-new">${tx('جديد', 'New')}</span>` : ''}</b>${r.title_en ? `<span dir="auto">${esc(r.title_en)}</span>` : ''}<span class="sub-m">${fmtDate(r.doc_date)} · <span class="rd-cat">${catN(r.cat)}</span></span>${staff && flagH(r) ? `<span class="fl">${flagH(r)}</span>` : ''}</div>
      <div class="rd-d">${fmtDate(r.doc_date)}</div><div class="rd-c"><span class="rd-cat">${catN(r.cat)}</span></div>
      <div class="rd-a"><button class="btn sec sm" onclick="${go}">${tx('عرض', 'View')}</button>${staff && n ? `<button class="btn sec sm" onclick="rfdDl('${esc(r.id)}')">${tx('تحميل', 'Download')}</button>` : ''}</div></div>`;
  }
  window.rfdPart = function (ev, focus) {
    const E = evs().find(e => e.id === ev) || { ar: ev, en: ev }, staff = rdOk(), L2 = evDocs(ev).slice().sort((a, b) => String(b.doc_date).localeCompare(String(a.doc_date)));
    modal(esc(tx('ملفات المشاركة', 'Participation files') + ' — ' + tx(E.ar, E.en)), L2.length ? `<div class="ex-sec">${L2.map(r => pfRow(r, staff)).join('')}</div>` : emptyBox(tx('لا توجد ملفات', 'No files'), ''), `<button class="btn sec" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
    const m = document.querySelector('#modal .modal'); if (m) m.classList.add('rd-m');
    if (focus) { const el = document.getElementById('rfd-p-' + focus); if (el) { el.classList.add('on'); el.scrollIntoView({ block: 'nearest' }); } (staff ? rfdView : rfdXView)(focus); }
  };
  if (typeof ptCard === 'function') {
    const _ptCard = ptCard;
    ptCard = function (E) {
      const h = _ptCard(E); if (!h || !E) return h; const n = evDocs(E.id).length;
      if (!rdOk() && !n) return h;
      const btn = `<button class="btn sec sm" onclick="rfdPart('${esc(E.id)}')">${tx('ملفات المشاركة', 'Participation files')}${n ? ` (${n})` : ''}</button>`;
      const k = h.indexOf("onclick=\"partExport('" + E.id + "')\""); if (k >= 0) { const e = h.indexOf('</button>', k) + 9; return h.slice(0, e) + btn + h.slice(e); }
      const z = h.lastIndexOf('</div>'); return h.slice(0, z) + `<div class="pt-acts">${btn}</div>` + h.slice(z);
    };
  }
  function mineCards() {
    const L2 = mineRows().filter(r => !r.event); if (!L2.length) return '';
    return `<div class="card" style="margin-bottom:12px"><h3>${tx('وثائق مرجعية', 'Reference documents')}</h3>${L2.map(r => `<div class="task" id="rfd-x-${esc(r.id)}"><span><a href="javascript:void 0" onclick="rfdXView('${esc(r.id)}')"><b>${esc(titleOf(r))}</b></a> ${!r.seen ? `<span class="badge b-amber">${tx('جديد', 'New')}</span>` : ''}<div class="stat-l">${fmtDate(r.doc_date)}</div></span><button class="btn sec sm" onclick="rfdXView('${esc(r.id)}')">${tx('عرض', 'View')}</button></div>`).join('')}</div>`;
  }
  window.rfdXView = function (id) {
    const r = (RD.mine || []).find(x => x.id === id); if (!r || !audRole()) return; show(r, false, 0);
    if (!r.seen) { r.seen = true; }
  };
  /* the «وثيقة جديدة» item opens «ملفات المشاركة» of the event at that document (or «الملفات المهمة» for a document not tied to an event) */
  window.rfdGo = function (id) {
    const r = (RD.mine || []).find(x => x.id === id); if (!r) return; const to = r.event ? 'portal-xparts' : 'portal-xfiles';
    if (route() === to) { r.event ? rfdPart(r.ev, id) : rfdXView(id); return; } RD.focus = r; location.hash = '#' + to;
  };
  if (typeof xHomeActions === 'function') {
    const _xha = xHomeActions;
    xHomeActions = function (n) { const A = _xha(n); if (!audRole() || role() !== 'expert') return A; loadMine();
      return mineRows().map(r => ({ txt: tx(`وثيقة جديدة: ${r.title_ar} — اضغط للاطلاع`, `New document: ${r.title_en || r.title_ar} — open to view`), due: '', btn: `<button class="btn sm" onclick="rfdGo('${esc(r.id)}')">${tx('افتح', 'Open')}</button>` })).concat(A); };
  }
  function addImp(h) {   /* documents not tied to an event, in an existing «الملفات المهمة» list */
    const add = mineCards(); if (!add) return h;
    const eb = emptyBox(tx('لا توجد ملفات حالياً', 'No files yet'), ''), hd = `<h3 style="margin:18px 0 10px">${tx('ملفات الإدارة', 'Administration files')}</h3>`;
    if (h.includes(hd)) { const j = h.lastIndexOf(eb); if (j > h.indexOf(hd)) h = h.slice(0, j) + h.slice(j + eb.length); }
    const k = h.lastIndexOf('</main>'); return k >= 0 ? h.slice(0, k) + (h.includes(hd) ? '' : hd) + add + h.slice(k) : h;
  }

  /* ---------- menu and screens ---------- */
  const pi = PORTAL.findIndex(x => x[0] === 'parts');
  if (!PORTAL.some(x => x[0] === 'refdocs')) PORTAL.splice(pi < 0 ? PORTAL.length : pi + 1, 0, ['refdocs', 'وثائق منظمة المهارات والاجتماعات', 'Skills Organisation & Meetings Documents']);
  const LINK = /<a href="#portal-refdocs"[^>]*>[\s\S]*?<\/a>/, FLINK = /<a href="#portal-files"[^>]*>[\s\S]*?<\/a>/;
  const withCount = h => RD.list ? h.replace(/(<a href="#portal-refdocs"[^>]*>[^<]*)(<\/a>)/, `$1<span class="cnt">${RD.list.length}</span>$2`) : h;
  const _pp = pagePortal;
  pagePortal = function (sub) {
    /* «الملفات المهمة» is for the TD only: not in the OD's menu, and its address leads to the home screen */
    if (sub === 'files' && odNow()) { setTimeout(() => { if (route() === 'portal-files' && odNow()) location.hash = '#portal-overview'; }, 0); sub = 'overview'; }
    let h;
    if (sub !== 'refdocs') {
      h = _pp(sub);
      if (audRole() && role() === 'expert') {
        loadMine();
        if (sub === 'xfiles') h = addImp(h);
        if (RD.focus && (sub === 'xfiles' || sub === 'xparts')) { const r = RD.focus; RD.focus = null; setTimeout(() => r.event ? rfdPart(r.ev, r.id) : rfdXView(r.id), 80); }
      }
      h = rdOk() ? (load(), withCount(h)) : h.replace(LINK, '');
    } else if (!rdOk()) { const known = !!(window.SS_AUTH && window.SS_AUTH.ready && Store.mode === 'db'); if (known) setTimeout(() => { if (!rdOk() && route() === 'portal-refdocs') location.hash = '#portal-overview'; }, 0); h = _pp('overview').replace(LINK, ''); }
    else {
      h = _pp('parts'); const a = h.indexOf('<main>'), b = h.lastIndexOf('</main>'); if (a < 0 || b < 0) return h;
      h = h.slice(0, a + 6) + page() + h.slice(b);
      h = withCount(h.replace(/(<a href="#portal-parts") class="on"/, '$1 class=""').replace(/<a href="#portal-refdocs" class="[^"]*"/, '<a href="#portal-refdocs" class="on"'));
    }
    return odNow() ? h.replace(FLINK, '') : h;
  };
  /* administrative users / additional experts granted «المشاركات» or «الملفات المهمة» (existing grants): what is shared with them */
  const _render = render;
  render = function () {
    const out = _render.apply(this, arguments);
    try {
      if ((role() === 'viewer' || role() === 'assoc') && window.SS_AUTH && window.SS_AUTH.profile) {
        const g = window.SS_AUTH.profile.grants || {}; if (g.parts || g.files) loadMine();
        if (route() === 'portal-files' && g.files) { const m = document.querySelector('#app main'), add = mineCards(); if (m && add && !m.querySelector('#rfd-imp')) { const d = document.createElement('div'); d.id = 'rfd-imp'; d.innerHTML = add; m.appendChild(d); } }
      }
    } catch (e) {}
    return out;
  };
  if (typeof scheduleRender === 'function') scheduleRender();
})();
