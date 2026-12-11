/* مسار المتسابق قبل الاعتماد النهائي — الجولة 45 (11 ديسمبر 2026)
   - من اجتاز الاختبار المعرفي ولم يُعتمد نهائياً: «الرئيسية» و«بياناتي» وأكاديمية مهارته (إن وُجدت)، ونتيجته من 100.
   - من استُبعد في أي مرحلة: رسالة الشكر فقط (وبعد الاختبار العملي مع درجته فيه).
   - المعتمد نهائياً: حسابه كما هو، مع نتيجته من 100 وهي مؤشر الجاهزية في الأكاديمية.
   - مدير النظام: «استبعاد غير المعتمدين» في لوحة المهارة بعد اعتماد قائمة التدريب.
   - الخبير والممثلان: جدول نتائج متسابقي المرحلة في لوحة المهارة بشاشة «المتسابقون».
   الحساب كله في الخادم (comp_result و comp_scores)، والصلاحية يتحقق منها الخادم. */
(function () {
  if (typeof pageHome !== 'function' || typeof STG === 'undefined') return;
  const role = () => (typeof window.SS_ROLE === 'function' ? window.SS_ROLE() : null);
  const isComp = () => role() === 'competitor';
  const passedKt = c => !!(c && c.res && c.res.knowledge && c.res.knowledge.r === 'pass');
  const outC = c => !!c && (c.status === 'excluded' || c.status === 'ineligible');
  const preC = c => !!c && activeC(c) && passedKt(c) && ['special', 'practical', 'qualified'].includes(c.stage) && !c.activated;
  const f2 = v => v == null || v === '' || isNaN(+v) ? '—' : String(Math.round(+v * 100) / 100);

  /* ---------- نتيجة المتسابق من الخادم ---------- */
  const CR = { at: 0, busy: false, d: null };
  function crLoad() {
    if (!isComp() || CR.busy || typeof window.SS_RPC !== 'function' || (CR.at && Date.now() - CR.at < 60000)) return;
    CR.busy = true;
    window.SS_RPC('comp_result', {}).then(r => { CR.busy = false; CR.at = Date.now(); const d = r && !r.error ? r.data : null; const ch = JSON.stringify(d) !== JSON.stringify(CR.d); CR.d = d; if (ch) render(); }).catch(() => { CR.busy = false; CR.at = Date.now(); });
  }
  window.csResOpen = function () {
    const d = CR.d; if (!d) return;
    const row = (l, v, mx, na) => `<tr><td>${l}</td><td class="num"><b>${na ? tx('لم يُحتسب بعد', 'Not yet counted') : `${f2(v)} / ${mx}`}</b></td></tr>`;
    const rows = d.lvl === 'final' && 'sim' in d
      ? row(tx('الاختبارات النهائية على مشاريع المسابقات', 'Final tests on competition projects'), d.sim, 40) + row(tx('اختبارات المراحل', 'Phase tests'), d.pt, 30) + row(tx('تمارين المراجعة', 'Review exercises'), d.rv, 20) + row(tx('التمارين الآلية', 'Auto exercises'), d.au, 5) + row(tx('الالتزام بالجدول', 'Schedule adherence'), d.sc, 5)
      : row(tx('الاختبار العملي', 'Practical test'), d.pr, 60, !d.prDone) + row(tx('الأكاديمية', 'Academy'), d.ac, 25) + row(tx('الاختبار المعرفي', 'Knowledge test'), d.kt, 10) + row(tx('الحضور', 'Attendance'), d.at, 5);
    modal(tx('النتيجة', 'Result'), `<div class="tbl-wrap"><table class="bq-tbl" style="width:100%"><tbody>
      ${rows}
      <tr><td><b>${tx('المجموع', 'Total')}</b></td><td class="num"><b style="font-size:17px">${f2(d.total)} / 100</b></td></tr></tbody></table></div>`,
      `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  const resCard = () => { const d = CR.d; if (!d || !['pre', 'final'].includes(d.lvl) || d.total == null) return '';
    return `<div class="xk" style="margin-top:16px"><div class="card" role="button" tabindex="0" style="cursor:pointer" onclick="csResOpen()" onkeydown="if(event.key==='Enter')csResOpen()"><div class="stat">${f2(d.total)}</div><div class="stat-l">${tx('النتيجة من 100', 'Result out of 100')}</div></div></div>`; };

  /* ---------- شاشات المتسابق ---------- */
  /* اسم المرحلة في الرسالة: أسماء المراحل المعتمدة، ومرحلة المتأهلين باسمها في التصفيات «الترشيح» */
  const stN = k => k === 'qualified' ? tx('الترشيح', 'Nomination') : stgName(k || 'eligibility');
  function outScreen(c) {
    const pr = (c.exStage || '') === 'practical', d = CR.d;
    if (pr && (!d || d.lvl !== 'out')) return `<section class="blk"><div class="wrap" style="max-width:640px"></div></section>`;
    const s = skill(c.skill), nm = s ? skNameL(s) : c.skill, sc = pr && d.score != null;
    const msg = sc ? tx(`لم تجتز الاختبار العملي في مهارة ${nm} بدرجة ${f2(d.score)}. نشكر لك مشاركتك، ونتمنى لك التوفيق في المشاركات القادمة.`, `You did not pass the practical test in ${nm}, with a score of ${f2(d.score)}. Thank you for taking part; we wish you success in future competitions.`)
      : tx(`لم تجتز مرحلة ${stN(c.exStage)} في مهارة ${nm}. نشكر لك مشاركتك، ونتمنى لك التوفيق في المشاركات القادمة.`, `You did not pass the ${stN(c.exStage)} stage in ${nm}. Thank you for taking part; we wish you success in future competitions.`);
    return `<section class="blk"><div class="wrap" style="max-width:640px"><div class="card" style="text-align:center;padding:28px 24px"><p style="margin:0;font-size:17px;line-height:1.9">${esc(msg)}</p></div></div></section>`;
  }
  function preHome(c) {
    const out = !activeC(c);
    const path = STG.map(k => { const r = c.res && c.res[k]; const cl = out && c.exStage === k ? 'f' : r && r.r === 'pass' ? 'd' : c.stage === k && !out ? (k === 'qualified' ? 'd' : 'c') : ''; return `<span class="${cl}">${esc(stgName(k))}</span>`; }).join('');
    const ann = (annDoc(c.skill).list || []).slice(-4).reverse();
    return `<div class="card"><h3>${tx('مساري', 'My path')}</h3><div class="me-path">${path}</div></div>${resCard()}
      <div class="card" style="margin-top:16px"><h3>${tx('الإعلانات', 'Announcements')}</h3>${ann.length ? ann.map(a => `<div class="xl"><span style="white-space:pre-wrap">${esc(a.text)}</span><span class="stat-l">${fmtDate(a.at)}</span></div>`).join('') : `<p class="stat-l">${tx('لا توجد إعلانات.', 'No announcements.')}</p>`}</div>`;
  }
  /* القائمة قبل الاعتماد النهائي: الرئيسية، بياناتي، والأكاديمية لمهارة لها أكاديمية فقط */
  const preShell = (c, act, body) => meShell(c, act, body).replace(/<a href="#(me-train|acad-pick[^"]*)"[^>]*>[\s\S]*?<\/a>/, '').replace(/<a href="#me-files"[^>]*>[\s\S]*?<\/a>/, '');

  const _ph = pageHome;
  pageHome = function () {
    const r = route();
    if (isComp() && (r === 'me' || r.startsWith('me-'))) {
      const c = meComp(); crLoad();
      if (c && outC(c)) return outScreen(c);
      if (c && preC(c)) { const act = r === 'me-profile' ? 'me-profile' : 'me-home'; return preShell(c, act, act === 'me-profile' ? meProfile(c) : preHome(c)); }
      if (c && c.activated && (r === 'me' || r === 'me-home')) {
        const h = _ph(); const card = resCard(); if (!card) return h;
        return h.replace(/(<div class="card"><h3>[^<]*<\/h3><div class="me-path">[\s\S]*?<\/div><\/div>)/, `$1${card}`);
      }
    }
    return _ph();
  };
  /* المستبعد بعد الاختبار العملي لا يُطلب منه تحديث بياناته */
  if (typeof offGate === 'function') {
    const _og = offGate;
    offGate = function (ro, P) { if (ro === 'competitor' && P && P.cid && outC(Store.get('competitors', P.cid))) return ''; return _og(ro, P); };
  }

  /* ---------- جدول النتائج للخبير والممثلَين في لوحة المهارة ---------- */
  const SC = {};
  function scLoad(n) {
    const x = SC[n] = SC[n] || { at: 0, busy: false, rows: null };
    if (x.busy || typeof window.SS_RPC !== 'function' || (x.at && Date.now() - x.at < 60000)) return x;
    x.busy = true;
    window.SS_RPC('comp_scores', { p_skill: n }).then(r => { x.busy = false; x.at = Date.now(); const L = r && !r.error && Array.isArray(r.data) ? r.data : []; const ch = JSON.stringify(L) !== JSON.stringify(x.rows); x.rows = L; if (ch) render(); }).catch(() => { x.busy = false; x.at = Date.now(); });
    return x;
  }
  const lvl = v => v >= 80 ? ['ex-ok', tx('متميز', 'Distinguished')] : v >= 60 ? ['ex-new', tx('مقبول', 'Acceptable')] : ['ex-no', tx('دون الحد الأدنى', 'Below minimum')];
  /* مدير النظام: بعد اعتماد قائمة التدريب، استبعاد من بقي من المتسابقين المستمرين خارجها */
  window.csTdBar = function (n, A) {
    if (!(ROLE.admin && !ROLE.odOnly && !state.asOD && !state.asExpert) || typeof trListDoc !== 'function') return '';
    const TL = trListDoc(n); if (!TL) return ''; const rest = (A || []).filter(c => activeC(c) && !TL.ids.includes(c.id)); if (!rest.length) return '';
    return `<div style="display:flex;justify-content:flex-end"><button type="button" class="btn sm sec" style="color:var(--red)" onclick="csExRest('${n}')">${tx('استبعاد غير المعتمدين', 'Exclude those not approved')} (${rest.length})</button></div>`;
  };
  window.csExRest = async function (n) {
    const TL = trListDoc(n); if (!TL) return; const k = Store.list('competitors').filter(c => c.skill === n && activeC(c) && !TL.ids.includes(c.id)).length; if (!k) return;
    if (!(await confirmBox(tx(`استبعاد ${k} من المتسابقين المستمرين في المهارة ${n} غير المدرجين في قائمة التدريب المعتمدة؟`, `Exclude ${k} active competitors of skill ${n} who are not on the approved training list?`)))) return;
    const r = await window.SS_RPC('trlist_exclude_rest', { p_skill: n }); const d = r && !r.error ? r.data : null;
    if (!d || d.error) { toast(tx('تعذّر الاستبعاد', 'Could not exclude')); return; }
    (d.rows || []).forEach(x => { const L = Store.data.competitors || []; const i = L.findIndex(c => c.id === x.id); const rec = Object.assign({ id: x.id }, x.data); if (i >= 0) L[i] = rec; else L.push(rec); });
    if (Store.data.audit) Store.data.audit.push({ id: 'trx' + Date.now(), at: new Date().toISOString(), by: 'مدير النظام', n, t: `استبعاد غير المدرجين في قائمة التدريب النهائية: ${d.n}` });
    toast(tx(`استُبعد ${d.n}`, `${d.n} excluded`)); render();
  };
  window.csScoreCard = function (n) {
    const R = (scLoad(n).rows || []).filter(x => x.lvl === 'pre'); if (!R.length) return '';
    const g = 'grid-template-columns:minmax(0,1.6fr) minmax(0,1.3fr) repeat(4,minmax(0,.8fr))';
    const cell = (v, na) => `<span class="num">${na ? '—' : f2(v)}</span>`;
    return `<div class="cp-c"><b>${tx('النتيجة من 100', 'Result out of 100')} (${R.length})</b><div style="overflow-x:auto"><div class="cp-tbl" style="min-width:640px">
      <div class="cp-tr cp-th" style="${g}"><span>${tx('المتسابق', 'Competitor')}</span><span>${tx('النتيجة', 'Result')}</span><span>${tx('العملي (60)', 'Practical (60)')}</span><span>${tx('الأكاديمية (25)', 'Academy (25)')}</span><span>${tx('المعرفي (10)', 'Knowledge (10)')}</span><span>${tx('الحضور (5)', 'Attendance (5)')}</span></div>
      ${R.map(x => { const t = x.total == null ? null : +x.total, L2 = t == null ? null : lvl(t); return `<div class="cp-it"><div class="cp-tr" style="${g}"><b style="font-size:14px">${esc(x.name || '—')}</b>
        <span style="display:flex;align-items:center;gap:8px;flex-wrap:wrap"><b style="font-size:16px">${f2(t)}</b>${L2 ? `<span class="ex-chip ${L2[0]}">${L2[1]}</span>` : ''}</span>
        ${cell(x.pr, !x.prDone)}${cell(x.ac, x.ac == null)}${cell(x.kt, x.kt == null)}${cell(x.at, x.at == null)}</div></div>`; }).join('')}</div></div></div>`;
  };

  /* ---------- الجولة 46: تقييم واحد من الخادم ----------
     «تقييم المهارات»: جدول مختصر لكل المهارات (المهارة والخبير من 100) وزر يفتح الشاشة الرئيسية لأكاديمية المهارة.
     لا تُعرض أرقام تدريب الخبير أو المتسابق في موضع آخر من البوابة؛ وللخبير رقمه مرة واحدة في «الرئيسية». */
  const ACP = { '05': '/academy.html', '17': '/academy-17.html', '39': '/academy-39.html', '58': '/academy-58.html' };
  const EV = { at: 0, busy: false, m: null };
  function evLoad() {
    if (EV.busy || typeof window.SS_RPC !== 'function' || (EV.at && Date.now() - EV.at < 60000)) return; EV.busy = true;
    window.SS_RPC('acad_eval_all', {}).then(r => { EV.busy = false; EV.at = Date.now(); const m = {}; (r && !r.error && Array.isArray(r.data) ? r.data : []).forEach(x => { m[x.skill_no] = x; }); const ch = JSON.stringify(m) !== JSON.stringify(EV.m); EV.m = m; if (ch) render(); }).catch(() => { EV.busy = false; EV.at = Date.now(); EV.m = EV.m || {}; });
  }
  const numChip = v => v == null ? '<span class="stat-l">—</span>' : `<span style="display:inline-flex;align-items:center;gap:8px"><b>${f2(v)}</b><span class="ex-chip ${lvl(+v)[0]}">${lvl(+v)[1]}</span></span>`;
  window.csEvalTable = function () {
    const ro = role(); if (!['admin', 'od', 'viewer', 'assoc'].includes(ro) && !(ROLE.admin && !state.asUser)) return '';
    evLoad(); if (!EV.m) return '';
    if (!Object.keys(EV.m).length && !['admin', 'od'].includes(ro)) return '';
    const L = (window.grSkList ? grSkList() : allSk()).slice().sort((a, b) => a.n.localeCompare(b.n)), h = ['admin', 'od'].includes(ro) ? '#acad' : '#exec';
    return `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px">${tx('تقييم المهارات', 'Skill assessment')}</h3><div class="tbl-wrap"><table class="bq-tbl ev-tbl" style="width:100%"><thead><tr><th>${tx('المهارة', 'Skill')}</th><th>${tx('المهارة من 100', 'Skill /100')}</th><th>${tx('الخبير من 100', 'Expert /100')}</th><th></th></tr></thead><tbody>
      ${L.map(s => { const x = EV.m[s.n], a = ACP[s.n] && x; return `<tr><td><b>${s.n}</b> ${typeof skCell === 'function' ? skCell(s) : esc(skName(s))}</td><td class="num">${a ? numChip(x.skill) : '<span class="stat-l">—</span>'}</td><td class="num">${a ? numChip(x.expert) : '<span class="stat-l">—</span>'}</td><td>${a ? `<a class="btn sm sec" href="${ACP[s.n]}${h}">${tx('أكاديمية المهارة', 'Skill academy')}</a>` : ''}</td></tr>`; }).join('')}</tbody></table></div></div>`;
  };
  if (typeof skKpiPage === 'function') skKpiPage = function () { return window.csEvalTable() || ''; };
  if (typeof compMeasure === 'function') compMeasure = function () { return ''; };
  /* المشاركات: ترتيب المرشحين بمؤشر الجاهزية من الخادم (لا يُعرض الرقم في البوابة) */
  const RD = {};
  function rdLoad(n) {
    const x = RD[n] = RD[n] || { at: 0, busy: false, m: {} };
    if (x.busy || typeof window.SS_RPC !== 'function' || (x.at && Date.now() - x.at < 60000)) return x; x.busy = true;
    window.SS_RPC('comp_scores', { p_skill: n }).then(r => { x.busy = false; x.at = Date.now(); const m = {}; (r && !r.error && Array.isArray(r.data) ? r.data : []).forEach(o => { if (o.rd && o.rd.total != null) m[o.cid] = +o.rd.total; }); const ch = JSON.stringify(m) !== JSON.stringify(x.m); x.m = m; if (ch) render(); }).catch(() => { x.busy = false; x.at = Date.now(); });
    return x;
  }
  if (typeof candScores === 'function') candScores = function (n, cid) { const v = rdLoad(n).m[cid]; return { tr: null, fp: null, fin: v == null ? null : v, at: null }; };
  /* الخبير: رقمه من 100 مرة واحدة في «الرئيسية»، ومكوناته في نافذة */
  const XE = {};
  function xeLoad(n) {
    const x = XE[n] = XE[n] || { at: 0, busy: false, d: null };
    if (!ACP[n] || x.busy || typeof window.SS_RPC !== 'function' || (x.at && Date.now() - x.at < 60000)) return x; x.busy = true;
    window.SS_RPC('acad_eval', { p_skill: n }).then(r => { x.busy = false; x.at = Date.now(); const d = r && !r.error && r.data && r.data.ok ? r.data.expert : null; const ch = JSON.stringify(d) !== JSON.stringify(x.d); x.d = d; if (ch) render(); }).catch(() => { x.busy = false; x.at = Date.now(); });
    return x;
  }
  window.csExpOpen = function (n) {
    const d = (XE[n] || {}).d; if (!d) return;
    const row = (l, v, mx) => `<tr><td>${l}</td><td class="num"><b>${f2(v)} / ${mx}</b></td></tr>`;
    modal(tx('النتيجة', 'Result'), `<div class="tbl-wrap"><table class="bq-tbl" style="width:100%"><tbody>${row(tx('تقدم المتسابقين', 'Competitors’ progress'), d.prog, 40)}${row(tx('انضباط التصحيح', 'Marking discipline'), d.mark, 30)}${row(tx('الجلسات والمتابعة', 'Sessions and follow-up'), d.ses, 30)}
      <tr><td><b>${tx('المجموع', 'Total')}</b></td><td class="num"><b style="font-size:17px">${f2(d.total)} / 100</b></td></tr></tbody></table></div>`, `<button class="btn" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };
  if (typeof pXHome === 'function') {
    const _xh = pXHome;
    pXHome = function () {
      const h = _xh(); if (role() !== 'expert' && !(ROLE.admin && state.asExpert)) return h;
      const n = state.flowSkill; const d = n ? xeLoad(n).d : null; if (!d || d.total == null) return h;
      const card = `<div class="xk" style="margin-bottom:16px"><div class="card" role="button" tabindex="0" style="cursor:pointer" onclick="csExpOpen('${n}')" onkeydown="if(event.key==='Enter')csExpOpen('${n}')"><div class="stat">${f2(d.total)}</div><div class="stat-l">${tx('النتيجة من 100', 'Result out of 100')}</div></div></div>`;
      const k = h.indexOf('<div class="grid g2"'); return k >= 0 ? h.slice(0, k) + card + h.slice(k) : h + card;
    };
  }
  /* مجاميع التصفيات القديمة (80/20) وأرقام التدريب لا تُعرض في البوابة: الرقم الوحيد للتصفيات جدول «المتسابقون» */
  if (typeof xProfile === 'function') {
    const _xpf = xProfile;
    xProfile = function (c, ro) { return _xpf(c, ro).replace(/<div class="xc-kpi">[\s\S]*?(?=<div class="card" style="margin-top:16px"><h3>)/, '').replace(/<span class="badge b-amber">(?:الترتيب|Rank) [^<]*<\/span>/, ''); };
  }
  if (typeof xaCard === 'function') {
    const _xac = xaCard;
    xaCard = function (n, c, R, key) { return _xac(n, c, R, key).replace(/<div class="xl"><span>(?:المجموع|Score)<\/span><b>[^<]*<\/b><\/div>/, '').replace(/\s*<div class="xl"><span>(?:الترتيب|Rank)<\/span><b>[^<]*<\/b><\/div><div class="xl" style="border:0"><span>(?:إنجاز المهام|Tasks done)<\/span><b>[^<]*<\/b><\/div>/, ''); };
  }
  if (typeof xaStat === 'function') {
    const _xas = xaStat;
    xaStat = function (n, L, ids) { const r = _xas(n, L, ids); r.E = r.E.filter(x => x.t !== tx('متوسط مجموعهم', 'Their average score')); return r; };
  }
})();
