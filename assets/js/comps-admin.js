/* شاشة «المتسابقون» الجديدة للممثل الفني والممثل الرسمي — 7 ديسمبر 2026
   - صفحة واحدة: بحث وإضافة متسابق، ثم المجالات ومهاراتها (اسم الخبير، عدد المسجلين، التوزيع حسب المنطقة)،
     والضغط على المهارة يفتح: مسار المهارة (المراحل الست، الحالية بالأخضر، وتواريخ كل مرحلة قابلة للتعديل)
     وجدول المتسابقين المستمرين بصف كامل لكل متسابق.
   - إدارة المراحل والنتائج عند الخبير. ما ينتظر اعتماد الإدارة يصل من «بانتظار اعتمادك» إلى شاشة الاعتماد
     (نفس شاشة المراحل السابقة، مخفية من القائمة) فلا يضيع أي إجراء.
   - تواريخ المراحل تُحفظ في flow/stgd__NN لتكون مصدراً لاحقاً لمهام الخبير وجدول الأعمال. */
(function () {
  if (typeof pCompetitors !== 'function' || typeof SKILLS === 'undefined') return;

  (function () {
    const st = document.createElement('style');
    st.textContent = `.cp-top{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px}
.cp-tools{display:flex;flex-wrap:wrap;gap:10px;flex:0 1 540px;justify-content:flex-end}
.cp-search{flex:1 1 260px;display:flex;align-items:center;gap:8px;background:#fff;border:1px solid var(--line);border-radius:10px;padding:0 12px;min-height:44px}
.cp-search input{border:0;outline:0;font:inherit;font-size:14px;flex:1;min-width:0;background:transparent}
.cp-row{all:unset;box-sizing:border-box;cursor:pointer;width:100%;display:grid;grid-template-columns:52px minmax(0,2fr) 70px minmax(0,2fr);gap:14px;align-items:center;padding:12px 20px;border-top:1px solid var(--line);background:#fff;text-align:start}
.cp-row:hover,.cp-row.on{background:#fbfaff}.cp-row:focus-visible,.cp-stg:focus-visible{outline:2px solid var(--green);outline-offset:2px}
.cp-rg{font-size:12px;border-radius:99px;padding:2px 9px;background:var(--off-l);color:var(--ink);white-space:nowrap}
.cp-pnl{padding:4px 20px 20px;display:flex;flex-direction:column;gap:12px;background:#fbfaff}
.cp-c{background:#fff;border:1px solid var(--line);border-radius:12px;padding:16px;display:flex;flex-direction:column;gap:12px}
.cp-c>b:first-child{font-size:14px;color:var(--muted)}
.cp-path{display:grid;grid-template-columns:repeat(6,minmax(110px,1fr));gap:8px}
.cp-stg{all:unset;box-sizing:border-box;cursor:pointer;border-radius:12px;padding:12px;display:flex;flex-direction:column;gap:4px;text-align:start;background:var(--off-l);color:var(--muted);border:1px solid var(--line)}
.cp-stg.cur{background:var(--ok-l);color:var(--ink);border-color:var(--ok)}.cp-stg.sel{box-shadow:inset 0 0 0 1px var(--green);border-color:var(--green)}.cp-stg.cur.sel{box-shadow:inset 0 0 0 1px var(--ok)}
.cp-stg small{font-size:12px;font-weight:600}.cp-stg.cur small{color:var(--ok)}.cp-stg span{font-size:13.5px;font-weight:700;line-height:1.45;min-height:38px}.cp-stg b{font-size:20px;line-height:1}
.cp-det{border-top:1px solid var(--line);padding-top:14px;display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:10px}
.cp-det>*{background:var(--bg);border-radius:10px;padding:10px 12px;display:flex;flex-direction:column;gap:4px;font-size:12px;color:var(--muted)}
.cp-det input{border:1px solid var(--line);border-radius:8px;min-height:38px;padding:0 8px;font:inherit;font-size:14px;font-weight:700;color:var(--ink);background:#fff}
.cp-tbl{min-width:740px;display:flex;flex-direction:column}
.cp-tr{display:grid;grid-template-columns:minmax(0,1.5fr) 104px minmax(0,1.4fr) minmax(0,1fr) minmax(0,1.3fr) 96px 44px;gap:10px;padding:10px 12px;align-items:center;font-size:13.5px}
.cp-th{background:var(--bg);border-radius:9px;font-size:12.5px;color:var(--muted);font-weight:600;padding:8px 12px}
.cp-it{border-bottom:1px solid #f0eff5}
.cp-dots{width:40px;height:40px;border-radius:9px;border:1px solid var(--line);background:#fff;cursor:pointer;font-size:18px;color:var(--muted)}
.cp-acts{display:flex;flex-wrap:wrap;gap:6px;padding:0 12px 12px}
@media (max-width:700px){.cp-row{grid-template-columns:48px minmax(0,1fr) 56px;padding:12px 14px}.cp-row .h1{display:none}}`;
    document.head.appendChild(st);
  })();

  const SECO = ['ict', 'mfg', 'con', 'svc', 'art', 'trn'];
  const skN = s => tx(s.ar, s.en);
  const secN = k => (SECTORS[k] ? tx(SECTORS[k].ar, SECTORS[k].en) : tx('أخرى', 'Other'));
  const regN = r => { const x = (typeof REGIONS !== 'undefined' ? REGIONS : []).find(y => y[0] === r); return x ? tx(x[1].replace('المنطقة ', ''), x[2].replace(' Region', '')) : ''; };
  const stIdx = c => Math.max(0, STG.indexOf(c.stage));
  const stName = i => tx(COMP_STAGES[i][1], COMP_STAGES[i][2]);
  const ageOf = c => +c.birthYear ? new Date().getFullYear() - (+c.birthYear) : null;
  const datesDoc = n => flowGet(`stgd__${n}`, null) || {};

  window.cpSel = function (n) { state.cpSel = state.cpSel === n ? null : n; state.cpOpt = null; state.cpStg = null; render(); };
  window.cpStg = function (i) { state.cpStg = state.cpStg === i ? null : i; render(); };
  window.cpOpt = function (id) { state.cpOpt = state.cpOpt === id ? null : id; render(); };
  /* تاريخ المرحلة: يُسأل الممثل هل يُطبَّق على هذه المهارة فقط أم على كل المهارات */
  async function putDate(n, k, which, v) { const d = Object.assign({}, datesDoc(n)); delete d.id; d.d = Object.assign({}, d.d || {}); d.d[k] = Object.assign({}, d.d[k] || {}, { [which]: v }); d.updatedAt = new Date().toISOString(); await Store.put('flow', `stgd__${n}`, d); }
  window.cpDate = function (n, k, which, v) {
    if (!isAdminView()) return; state.cpPend = { n, k, which, v };
    modal(tx('تطبيق التاريخ', 'Apply the date'), `<p style="margin:0">${tx(`${which === 'from' ? 'بداية' : 'نهاية'} مرحلة «${stName(STG.indexOf(k))}»: <b dir="ltr">${esc(v || '—')}</b>`, `${which === 'from' ? 'Start' : 'End'} of “${stName(STG.indexOf(k))}”: ${esc(v || '—')}`)}</p>`,
      `<button class="btn sec" onclick="closeModal();render()">${tx('إلغاء', 'Cancel')}</button><button class="btn sec" onclick="cpDateGo(false)">${tx('هذه المهارة فقط', 'This skill only')}</button><button class="btn" onclick="cpDateGo(true)">${tx('كل المهارات', 'All skills')}</button>`);
  };
  window.cpDateGo = async function (all) {
    const P = state.cpPend; if (!P || !isAdminView()) return; state.cpPend = null; try { closeModal(); } catch (e) {}
    const L = all ? allSk().map(s => s.n) : [P.n]; for (const n of L) await putDate(n, P.k, P.which, P.v);
    await auditLog(all ? '—' : P.n, `تاريخ ${P.which === 'from' ? 'بداية' : 'نهاية'} مرحلة «${stName(STG.indexOf(P.k))}»: ${P.v || '—'}${all ? ' (كل المهارات)' : ''}`);
    toast(all ? tx('طُبّق على كل المهارات', 'Applied to all skills') : tx('تم الحفظ', 'Saved')); render();
  };
  window.cpView = function (id) { const c = Store.get('competitors', id); if (!c) return; modal(esc(c.nameAr || dn(c)), `<div style="text-align:start">${xProfile(c).replace(/<button[^>]*state\.xc=null[^>]*>[\s\S]*?<\/button>/, '')}</div>`, `<button class="btn sec" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`); };

  function row(c) {
    const on = state.cpOpt === c.id, a = ageOf(c), cur = stIdx(c);
    const acts = isAdminView() ? [[tx('عرض الملف', 'Profile'), `cpView('${c.id}')`], [tx('ملاحظة', 'Note'), `noteAsk('${c.id}')`], [tx('تعديل', 'Edit'), `openCompetitor('${c.id}')`], [tx('استبعاد', 'Exclude'), `flowManualEx('${c.id}')`, 1], [tx('حذف', 'Delete'), `delPerson('competitors','${c.id}')`, 1]] : [[tx('عرض الملف', 'Profile'), `cpView('${c.id}')`]];
    return `<div class="cp-it"><div class="cp-tr"><span style="display:flex;flex-direction:column;gap:3px;min-width:0"><b style="font-size:14px">${esc(c.nameAr || dn(c))}</b><span class="ex-chip ex-ok" style="align-self:flex-start">${esc(stName(cur))}</span></span>
      <span dir="ltr" style="text-align:end">${esc(c.phone || '—')}</span><span dir="ltr" style="text-align:end;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(c.email || '—')}</span>
      <span>${esc([regN(c.region), c.city].filter(Boolean).join(' · ') || '—')}</span><span>${esc(c.institution || '—')}</span>
      <span>${+c.birthYear ? `${esc(c.birthYear)} <span class="stat-l">· ${a} ${tx('سنة', 'y')}</span>` : '—'}</span>
      <button type="button" class="cp-dots" aria-label="${tx('خيارات المتسابق', 'Competitor options')}" aria-expanded="${on}" onclick="cpOpt('${c.id}')">⋯</button></div>
      ${on ? `<div class="cp-acts">${acts.map(x => `<button type="button" class="btn sm sec"${x[2] ? ' style="color:var(--red)"' : ''} onclick="${x[1]}">${x[0]}</button>`).join('')}</div>` : ''}</div>`;
  }
  const tblHead = `<div class="cp-tr cp-th"><span>${tx('المتسابق', 'Competitor')}</span><span>${tx('الجوال', 'Mobile')}</span><span>${tx('البريد الإلكتروني', 'Email')}</span><span>${tx('المنطقة · المدينة', 'Region · city')}</span><span>${tx('الجهة التعليمية', 'Institution')}</span><span>${tx('سنة الميلاد · العمر', 'Birth year · age')}</span><span></span></div>`;
  const table = L => `<div style="overflow-x:auto"><div class="cp-tbl">${tblHead}${L.map(row).join('')}</div></div>`;

  /* البحث: يحدّث النتائج دون إعادة رسم الصفحة حتى لا يفقد الحقل تركيزه */
  window.cpFind = function (q) {
    state.cpQ = q; const box = document.getElementById('cp-res'); if (!box) return; const t = String(q || '').trim().toLowerCase();
    if (t.length < 2) { box.innerHTML = ''; return; }
    const L = Store.list('competitors').filter(c => [c.nameAr, c.nameEn, c.phone, c.email].some(v => String(v || '').toLowerCase().includes(t))).slice(0, 30);
    box.innerHTML = `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px">${tx('نتائج البحث', 'Search results')} (${L.length})</h3>${L.length ? table(L) : `<p class="stat-l">${tx('لا توجد نتائج.', 'No results.')}</p>`}</div>`;
  };

  function panel(n, A) {
    const D = datesDoc(n).d || {}, cnt = STG.map((k, i) => A.filter(c => stIdx(c) === i).length);
    let cur = 0; cnt.forEach((v, i) => { if (v > cnt[cur]) cur = i; });
    const sel = state.cpStg == null ? cur : state.cpStg, k = STG[sel], inSt = A.filter(c => stIdx(c) === sel), rg = {};
    inSt.forEach(c => { const r = regN(c.region) || tx('غير محددة', 'Unspecified'); rg[r] = (rg[r] || 0) + 1; });
    const ro = isAdminView() ? '' : ' disabled';
    return `<div class="cp-pnl" id="cp-det"><div class="cp-c"><b>${tx('مسار المهارة', 'Skill path')}</b><div style="overflow-x:auto"><div class="cp-path">${STG.map((x, i) => `<button type="button" class="cp-stg${i === cur ? ' cur' : ''}${i === sel ? ' sel' : ''}" aria-expanded="${i === sel}" onclick="cpStg(${i})"><small>${i === cur ? tx('الحالية', 'Current') + ' · ' + (i + 1) : tx('المرحلة', 'Stage') + ' ' + (i + 1)}</small><span>${esc(stName(i))}</span>${i === cur ? `<b>${cnt[i]}</b>` : ''}</button>`).join('')}</div></div>
      <div class="cp-det"><label>${tx('بداية المرحلة', 'Stage start')}<input type="date" value="${esc((D[k] || {}).from || '')}"${ro} onchange="cpDate('${n}','${k}','from',this.value)"></label><label>${tx('نهاية المرحلة', 'Stage end')}<input type="date" value="${esc((D[k] || {}).to || '')}"${ro} onchange="cpDate('${n}','${k}','to',this.value)"></label>
      <div><span>${tx('عدد المتسابقين في المرحلة', 'Competitors at this stage')}</span><b style="font-size:24px;line-height:1.2;color:var(--ink)">${inSt.length}</b></div>
      <div><span>${tx('حسب المنطقة', 'By region')}</span><div style="display:flex;flex-wrap:wrap;gap:6px">${Object.keys(rg).length ? Object.entries(rg).map(([r, v]) => `<span class="cp-rg" style="background:#fff;border:1px solid var(--line)">${esc(r)} <b>${v}</b></span>`).join('') : '—'}</div></div></div></div>
      <div class="cp-c"><b>${tx('المتسابقون', 'Competitors')} (${A.length})</b>${A.length ? table(A.slice().sort((a, b) => String(a.nameAr || '').localeCompare(String(b.nameAr || '')))) : `<p class="stat-l">${tx('لا يوجد متسابقون مستمرون.', 'No active competitors.')}</p>`}</div></div>`;
  }

  pCompetitors = function () {
    const C = Store.list('competitors');
    const D = allSk().slice().sort((a, b) => a.n.localeCompare(b.n)).map(s => { const L = C.filter(c => c.skill === s.n), A = L.filter(activeC), R = {}; A.forEach(c => { const r = regN(c.region); if (r) R[r] = (R[r] || 0) + 1; }); return { s, n: s.n, reg: L.length, A, R }; });
    const top = `<div class="cp-top"><h2 style="margin:0">${tx('المتسابقون', 'Competitors')}</h2><div class="cp-tools"><label class="cp-search"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true" style="color:var(--muted)"><circle cx="11" cy="11" r="7"></circle><path d="M20 20l-3.5-3.5"></path></svg><input type="search" placeholder="${tx('ابحث عن متسابق بالاسم أو الجوال', 'Search by name or mobile')}" aria-label="${tx('بحث عن متسابق', 'Search competitors')}" value="${esc(state.cpQ || '')}" oninput="cpFind(this.value)"></label>${isAdminView() ? `<button type="button" class="btn" onclick="openCompetitor()">+ ${tx('إضافة متسابق', 'Add competitor')}</button>` : ''}</div></div>`;
    const secs = SECO.concat([...new Set(D.map(d => d.s.sec))].filter(k => !SECO.includes(k))).map(k => { const L = D.filter(d => d.s.sec === k); if (!L.length) return '';
      return `<section class="ex-sec"><div class="ex-sh"><h3>${esc(secN(k))}</h3><span class="stat-l">${L.length} ${tx('مهارة', 'skills')} · ${L.reduce((a, d) => a + d.reg, 0)} ${tx('متسابق', 'competitors')}</span></div>${L.map(d => { const on = state.cpSel === d.n, X = curExpert(d.n).name;
        return `<div><button type="button" class="cp-row${on ? ' on' : ''}" aria-expanded="${on}" aria-controls="cp-det" onclick="cpSel('${d.n}')"><span class="ex-cd">${d.n}</span><span style="display:flex;flex-direction:column;gap:2px;min-width:0"><span style="font-size:15px;font-weight:600">${esc(skN(d.s))}</span>${X ? `<span class="stat-l" style="font-size:12.5px">${esc(X)}</span>` : `<span style="font-size:12px;font-weight:600;color:var(--red)">${tx('بلا خبير', 'No expert')}</span>`}</span><span style="font-size:20px;font-weight:700;text-align:center;line-height:1">${d.reg}<span class="stat-l" style="display:block;font-size:11.5px;margin-top:3px">${tx('مسجل', 'registered')}</span></span><span class="h1" style="display:flex;flex-wrap:wrap;gap:6px">${Object.entries(d.R).map(([r, v]) => `<span class="cp-rg">${esc(r)} <b>${v}</b></span>`).join('')}</span></button>${on ? panel(d.n, d.A) : ''}</div>`; }).join('')}</section>`; }).join('');
    const out = `<div class="ex">${top}<div id="cp-res"></div>${secs}</div>`;
    if ((state.cpQ || '').trim().length >= 2) setTimeout(() => cpFind(state.cpQ), 0);
    return out;
  };

  /* شاشة الاعتماد (المراحل السابقة) — مخفية من القائمة، تصلها بنود «بانتظار اعتمادك» */
  const _ppC = pagePortal;
  pagePortal = function (sub) {
    if (sub === 'flowadm' && ROLE.admin && !state.asExpert) { const cur = pCompetitors; pCompetitors = () => admHead(tx('اعتماد نتائج المراحل', 'Stage approvals'), '') + `<p style="margin:0 0 12px"><a href="#portal-competitors">${tx('العودة إلى المتسابقين', 'Back to competitors')}</a></p>` + pFlow(); try { return _ppC('competitors'); } finally { pCompetitors = cur; } }
    return _ppC(sub);
  };
  if (typeof admInbox === 'function') {
    const _ai2 = admInbox;
    admInbox = function () { return _ai2().map(x => (/comps:'stages'/.test(x.go || '') ? Object.assign({}, x, { go: String(x.go).replace("#portal-competitors", '#portal-flowadm') }) : x)); };
  }

  /* ---------- قرارات المراحل للخبير (الجولة 33): الاستثناء والاستبعاد وحد الاجتياز العملي يطبّقها الخبير مباشرة،
     والاستبعاد يلزم ذكر سببه. تفعيل الحساب (آخر مرحلة) يبقى للممثل. ---------- */
  if (typeof exAskGo === 'function') {
    exAsk = function (cid, st) {
      modal(tx('منح استثناء من شرط الحضور', 'Grant an attendance exception'), fld(tx('السبب', 'Reason'), '<textarea id="ex-n" placeholder="' + tx('مثال: عذر طبي موثق', 'e.g. documented medical excuse') + '"></textarea>', { req: 1, full: 1 }),
        `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="exAskGo('${cid}','${st}')">${tx('حفظ', 'Save')}</button>`);
    };
    exAskGo = async function (cid, st) { const nt = document.getElementById('ex-n').value.trim(); if (!nt) { toast(tx('اكتب السبب', 'Enter a reason')); return; } const c = Store.get('competitors', cid); closeModal(); await Store.put('flow', `ex__${cid}__${st}`, { cid, st, n: c.skill, note: nt, status: 'approved', at: today0(), decidedAt: todayISO() }); await auditLog(c.skill, `منح استثناء حضور لـ ${c.nameAr}: ${nt}`); render(); };
  }
  if (typeof exrGo === 'function') {
    exrAsk = function (id) { modal(tx('استبعاد متسابق', 'Exclude competitor'), fld(tx('سبب الاستبعاد (إلزامي، ويظهر للمتسابق)', 'Reason (required, shown to the competitor)'), '<textarea id="er-t"></textarea>', { req: 1, full: 1 }), `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn danger" onclick="exrGo('${id}')">${tx('استبعاد', 'Exclude')}</button>`); };
    exrGo = async function (id) {
      const el = document.getElementById('er-t'); const t = el && el.value.trim(); if (!t) { toast(tx('اكتب سبب الاستبعاد', 'Enter the reason')); return; }
      const c = Store.get('competitors', id); if (!c) return; try { closeModal(); } catch (e) {}
      await Store.put('flow', `exreq__${id}`, { cid: id, n: c.skill, note: t, status: 'approved', at: todayISO(), decidedAt: todayISO() });
      if (activeC(c)) await cExclude(c, c.stage, t); await auditLog(c.skill, `استبعاد ${c.nameAr}: ${t}`); toast(tx('تم الاستبعاد', 'Excluded')); render();
    };
  }
  if (typeof cutSubmit === 'function' && typeof cutApply === 'function') {
    const _cs = cutSubmit;
    cutSubmit = function (n, st) { if (ROLE.admin && !state.asExpert) return _cs(n, st); return cutApply(n, st); };
  }
})();
