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
    const msg = (c.exStage || '') === 'program' ? tx('نعتذر عن عدم إمكانية استكمال برنامجك مع المهارات السعودية، ونتمنى لك التوفيق الدائم.', 'We regret that you cannot continue your programme with Saudi Skills, and we wish you every success.') : sc ? tx(`لم تجتز الاختبار العملي في مهارة ${nm} بدرجة ${f2(d.score)}. نشكر لك مشاركتك، ونتمنى لك التوفيق في المشاركات القادمة.`, `You did not pass the practical test in ${nm}, with a score of ${f2(d.score)}. Thank you for taking part; we wish you success in future competitions.`)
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
        <span style="display:flex;align-items:center;gap:8px;flex-wrap:wrap"><b style="font-size:16px">${t == null ? f2(t) : csEvalLink({ id: x.cid, skill: n }, 'p', f2(t))}</b>${L2 ? `<span class="ex-chip ${L2[0]}">${L2[1]}</span>` : ''}</span>
        ${cell(x.pr, !x.prDone)}${cell(x.ac, x.ac == null)}${cell(x.kt, x.kt == null)}${cell(x.at, x.at == null)}</div></div>`; }).join('')}</div></div></div>`;
  };

  /* ---------- الجولة 46ب: الأرقام في شاشات البوابة كما كانت، وقيمها من الخادم ----------
     المجموع في ملف المتسابق وبطاقات الخبير الإضافي = نتيجة التصفيات (comp_score)؛ «مؤشر المتسابق» ودرجة المرشح في
     المشاركات = مؤشر الجاهزية للمعتمد (comp_ready). الرقم يفتح تفاصيله في الشاشة الرئيسية لأكاديمية المهارة. */
  const ACP = { '05': '/academy.html', '08': '/academy-08.html', '17': '/academy-17.html', '39': '/academy-39.html', '58': '/academy-58.html' };
  const num = v => v == null || v === '' || isNaN(+v) ? null : Math.round(+v * 100) / 100;
  /* نتائج المتسابقين في نطاق المستخدم دفعة واحدة؛ وعند وصولها يُعاد رسم الشاشة وملف المتسابق المفتوح */
  const SV = { at: 0, busy: false, m: {} }; let CPV = null;
  function svLoad() {
    if (SV.busy || typeof window.SS_RPC !== 'function' || (SV.at && Date.now() - SV.at < 60000)) return SV; SV.busy = true;
    window.SS_RPC('comp_scores', {}).then(r => { SV.busy = false; SV.at = Date.now(); const m = {}; (r && !r.error && Array.isArray(r.data) ? r.data : []).forEach(o => { m[o.cid] = o; });
      const ch = JSON.stringify(m) !== JSON.stringify(SV.m); SV.m = m; if (!ch) return; render();
      if (CPV && _cpv && (document.getElementById('modal') || {}).innerHTML) _cpv(CPV); }).catch(() => { SV.busy = false; SV.at = Date.now(); });
    return SV;
  }
  const svRow = c => c && c.id ? (svLoad().m[c.id] || null) : null;
  const _cpv = typeof window.cpView === 'function' ? window.cpView : null;
  if (_cpv) window.cpView = function (id) { CPV = id; svLoad(); return _cpv(id); };
  if (typeof closeModal === 'function') { const _cm = closeModal; closeModal = function () { CPV = null; return _cm.apply(this, arguments); }; }
  const evOk = () => { const ro = role(), m = me(); return ['admin', 'od', 'expert'].includes(ro) || (ro === 'viewer' && (((m.scopes || []).includes('kpi')) || (m.grants || {}).academy)) || (ro === 'assoc' && (m.grants || {}).academy); };
  window.csEvalLink = (c, kind, html) => c && ACP[c.skill] && evOk() ? `<a href="${ACP[c.skill]}#eval-${kind}-${esc(c.id)}" style="color:inherit;text-decoration:none">${html}</a>` : html;
  const me = () => (window.SS_ME && window.SS_ME()) || {};
  window.csBrk = function (c) {
    const r = svRow(c); if (!r || r.total == null) return '';
    const b = (l, v, mx, na) => `${l} <bdi dir="ltr"><b style="color:var(--ink)">${na || v == null ? '—' : num(v)}</b>/${mx}</bdi>`;
    return `<div class="stat-l" style="margin-top:6px">${[b(tx('العملي', 'Practical'), r.pr, 60, !r.prDone), b(tx('الأكاديمية', 'Academy'), r.ac, 25), b(tx('المعرفي', 'Knowledge'), r.kt, 10), b(tx('الحضور', 'Attendance'), r.at, 5)].join(' · ')}</div>`;
  };
  if (typeof xScore === 'function') {
    const _xs = xScore;
    xScore = function (n, c) { const o = _xs(n, c), r = svRow(c); o.total = r ? num(r.total) : null; return o; };
  }
  if (typeof compMeasure === 'function') compMeasure = function (c) {
    if (me().role === 'competitor') return '';
    const r = svRow(c), d = r && r.rd; if (!d || d.total == null) return '';
    const clr = v => v == null ? 'var(--muted)' : v >= 80 ? 'var(--ok)' : v >= 60 ? '#b7791f' : 'var(--red)', pv = +d.cov < 60;
    const row = (t, v, mx) => `<div class="xl"><span>${t}</span><b class="num" style="color:${clr(v == null ? null : v / mx * 100)}">${v == null ? '—' : `<bdi dir="ltr">${num(v)} / ${mx}</bdi>`}</b></div>`;
    return `<div class="card"><h3>${tx('مؤشر المتسابق', 'Competitor score')}${pv ? ` <span class="badge b-amber">${tx('مبدئي', 'Provisional')}</span>` : ''}</h3>
      <div class="stat" style="color:${clr(+d.total)}">${csEvalLink(c, 'c', num(d.total) + '%')}</div>
      ${row(tx('الاختبارات النهائية على مشاريع المسابقات', 'Final tests on competition projects'), d.sim, 40)}${row(tx('اختبارات المراحل', 'Phase tests'), d.pt, 30)}${row(tx('تمارين المراجعة', 'Review exercises'), d.rv, 20)}${row(tx('التمارين الآلية', 'Auto exercises'), d.au, 5)}${row(tx('الالتزام بالجدول', 'Schedule adherence'), d.sc, 5)}</div>`;
  };
  if (typeof candScores === 'function') candScores = function (n, cid) {
    const h = typeof compHours === 'function' ? compHours(n, cid) : {}, d = (svLoad().m[cid] || {}).rd, v = d ? num(d.total) : null;
    return { tr: h.avg == null ? null : h.avg, fp: v, fin: v, at: null };
  };
})();
