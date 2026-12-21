/* شاشة «الخبراء» الجديدة للممثل الفني والممثل الرسمي، وإزالة «التدريب والتقييم» — 7 ديسمبر 2026
   - صفحة واحدة: المؤشرات (المعتمدون، الطلبات الجديدة مع جدول قرار سريع، متوسط الأداء مع الأعلى والأقل)،
     ثم المجالات الستة ومهاراتها، والضغط على المهارة يفتح لوحتها.
   - تحل محل التبويبات السبعة القديمة (تقييم المهارات، الإضافيون، ملفات الخبراء، المعتمدون، طلبات جديدة، المهام، متابعة الأداء).
   - «التدريب والتقييم» تُزال من القائمة: إتاحة الجواز في بطاقة المتسابق.
   الدوال القديمة تبقى في الكود (لا حذف للبيانات)، وكل إجراء يمر بالمسارات الرسمية الموجودة. */
(function () {
  if (typeof pExperts !== 'function' || typeof SKILLS === 'undefined') return;

  (function () {
    const st = document.createElement('style');
    st.textContent = `.ex{display:flex;flex-direction:column;gap:16px}
.ex-k{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px}
.ex-k .card{display:flex;flex-direction:column;gap:6px;text-align:start;min-height:120px;box-sizing:border-box}
.ex-k .card.on{box-shadow:inset 0 0 0 2px var(--green)}.ex-k .card.on-a{box-shadow:inset 0 0 0 2px var(--amber)}
.ex-lnk{all:unset;cursor:pointer;color:var(--green);font-size:13px;font-weight:600;text-decoration:underline;padding:4px 0}
.ex-lnk:focus-visible,.ex-row:focus-visible,.ex-it:focus-visible{outline:2px solid var(--green);outline-offset:2px}
.ex-sec{background:#fff;border:1px solid var(--line);border-radius:12px;overflow:hidden}
.ex-sh{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:baseline;gap:8px;padding:14px 20px;background:var(--green-l)}
.ex-sh h3{margin:0;font-size:16px;color:var(--green-d)}
.ex-row{all:unset;box-sizing:border-box;cursor:pointer;width:100%;display:grid;grid-template-columns:52px minmax(0,2fr) minmax(0,1.4fr) 64px 84px minmax(0,.8fr);gap:12px;align-items:center;padding:12px 20px;border-top:1px solid var(--line);background:#fff;text-align:start}
.ex-row:hover,.ex-row.on{background:#fbfaff}
.ex-cd{font-size:13px;font-weight:700;color:var(--green);background:var(--green-l);border-radius:8px;padding:3px 8px;justify-self:start}
.ex-chip{font-size:12px;font-weight:600;border-radius:99px;padding:2px 9px;white-space:nowrap;justify-self:start}
.ex-no{background:var(--red-l);color:var(--red)}.ex-new{background:var(--amber-l);color:#7a4b0a}.ex-ok{background:var(--ok-l);color:var(--ok)}.ex-mut{background:var(--off-l);color:var(--muted)}
.ex-pnl{padding:4px 20px 20px;display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;background:#fbfaff}
.ex-c{background:#fff;border:1px solid var(--line);border-radius:12px;padding:16px;display:flex;flex-direction:column;gap:10px;min-height:200px;box-sizing:border-box;min-width:0}
.ex-c>b:first-child{font-size:14px;color:var(--muted)}
.ex-c.w2{grid-column:span 2}
.ex-it{all:unset;box-sizing:border-box;cursor:pointer;display:flex;justify-content:space-between;align-items:center;gap:8px;padding:8px 10px;border-radius:9px;background:var(--bg);font-size:14px}
.ex-acts{display:flex;flex-wrap:wrap;gap:6px}.ex-acts .btn{min-height:36px}
.ex-kp{display:grid;grid-template-columns:minmax(0,1fr) 70px 38px;gap:8px;align-items:center;font-size:12.5px}
.ex-kp i{display:block;height:7px;border-radius:99px;background:var(--off-l);overflow:hidden}.ex-kp i i{height:100%}
.ex-mt{display:grid;grid-template-columns:64px minmax(0,1fr) auto;gap:12px;align-items:center;padding:10px 12px;border-radius:10px;background:var(--bg)}
.ex-mt .d{text-align:center;background:#fff;border:1px solid var(--line);border-radius:10px;padding:6px 0}.ex-mt .d b{display:block;font-size:18px;line-height:1.1;color:var(--green-d)}
.ex-side{display:grid;grid-template-rows:repeat(2,minmax(0,1fr));gap:12px}
.ex-mini{background:#fff;border:1px solid var(--line);border-radius:12px;padding:14px 16px;display:flex;flex-direction:column;gap:2px;text-decoration:none;color:inherit}
.xf-hd{display:flex;justify-content:space-between;align-items:center;gap:14px;flex-wrap:wrap;padding-bottom:14px;border-bottom:1px solid var(--line)}
.xf-av{width:46px;height:46px;border-radius:50%;background:var(--green-l);color:var(--green-d);display:flex;align-items:center;justify-content:center;font-weight:700;flex:none}
.xf-nm{font-size:17px;font-weight:700}.xf-ct{font-size:13px;color:var(--muted);display:flex;gap:10px;flex-wrap:wrap}
.xf-h{font-size:14px;font-weight:700;color:var(--muted);margin:18px 0 8px;display:flex;justify-content:space-between;align-items:center;gap:8px}
.xf-t{width:100%;border-collapse:collapse;font-size:14px}.xf-t th{font-size:12.5px;color:var(--muted);font-weight:600;text-align:start;padding:8px 10px;border-bottom:1px solid var(--line);background:#fafbfa}
.xf-t td{padding:10px;border-bottom:1px solid var(--line);vertical-align:middle}
.xf-seg{display:inline-flex;border:1px solid var(--line);border-radius:9px;overflow:hidden}.xf-seg button{all:unset;cursor:pointer;padding:5px 12px;font-size:13px;color:var(--muted)}
.xf-seg button+button{border-inline-start:1px solid var(--line)}.xf-seg button.on{background:var(--green-l);color:var(--green-d);font-weight:700;cursor:default}
.xf-seg button:focus-visible{outline:2px solid var(--green);outline-offset:-2px}
.xf-pl{display:inline-block;font-size:12px;border-radius:99px;padding:2px 9px;background:var(--off-l);color:var(--muted);margin:2px}.xf-pl.ok{background:var(--ok-l);color:var(--ok)}.xf-pl.am{background:var(--amber-l);color:#7a4b0a}.xf-pl.rd{background:var(--red-l);color:var(--red)}
.xf-ic{all:unset;cursor:pointer;width:32px;height:32px;display:inline-flex;align-items:center;justify-content:center;border-radius:8px;color:var(--red);font-size:16px}.xf-ic:hover{background:var(--red-l)}
.xf-box{max-height:360px;overflow:auto;border:1px solid var(--line);border-radius:10px}
.xf-det>summary{cursor:pointer;font-size:14px;font-weight:700;color:var(--muted);margin-top:18px;list-style-position:inside}
.xf-fm{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px 16px;margin-top:12px}.xf-fd{display:flex;flex-direction:column;gap:5px;min-width:0}.xf-fd.full{grid-column:1/-1}
.xf-fd label{font-size:13px;color:var(--muted);font-weight:600}.xf-fd input{width:100%;box-sizing:border-box;height:40px;padding:0 12px;border:1px solid var(--line);border-radius:9px;font:inherit;font-size:14px;background:#fff}
.xf-fd input[readonly]{background:var(--bg);color:var(--muted)}.xf-fd input[dir=ltr]{text-align:left}
@media (max-width:640px){.xf-fm{grid-template-columns:1fr}}
.sm-tb{display:flex;gap:10px;flex-wrap:wrap;align-items:center;margin-bottom:10px}.sm-tb input{flex:1;min-width:200px}
@media (max-width:900px){.ex-pnl{grid-template-columns:1fr}.ex-c.w2{grid-column:auto}.ex-row{grid-template-columns:48px minmax(0,1fr) 56px auto;gap:8px;padding:12px 14px}.ex-row .h1{display:none}}`;
    document.head.appendChild(st);
  })();

  const NOM = ['nominated', 'review', 'pending', 'new'];
  const OLD = ['former', 'inactive', 'withdrawn', 'rejected'];
  const SECO = ['ict', 'mfg', 'con', 'svc', 'art', 'trn'];
  const ACAD_PAGES = { '05': '/academy.html', '08': '/academy-08.html', '17': '/academy-17.html', '39': '/academy-39.html', '58': '/academy-58.html' };
  const skN = s => skName(s);   /* round 59: Arabic — English */
  const secN = k => (SECTORS[k] ? tx(SECTORS[k].ar, SECTORS[k].en) : tx('أخرى', 'Other'));
  const col = v => v >= 85 ? 'var(--ok)' : v >= 70 ? 'var(--amber)' : 'var(--red)';
  const isApproved = n => !!curExpert(n).e;   /* round 47: the approved expert record only */
  const daysWord = d => d === 0 ? tx('اليوم', 'today') : d === 1 ? tx('منذ يوم', '1 day ago') : d === 2 ? tx('منذ يومين', '2 days ago') : tx(`منذ ${d} ${d <= 10 ? 'أيام' : 'يوماً'}`, `${d} days ago`);

  /* ---------- تقييم الخبير: خمسة مؤشرات بأوزان، ويُستبعد المؤشر الذي لا بيانات كافية له ---------- */
  /* الجولة 39: منظومة القياس المعتمدة. الخبير لا يرى تقييمه؛ يظهر للممثلين ومن تُمنح له شاشة الخبراء */
  /* الأكثر عقداً للقاءات: للمتابعة فقط، لا يدخل في الدرجة — الجولة 47: اللقاءات المنعقدة من بيانات الأكاديمية (acad_state) */
  function sesTop() {
    const now = Date.now();
    const L = (window.grSkList ? grSkList() : allSk()).filter(s => ACAD_PAGES[s.n]).map(s => { acadLoad(s.n); const k = ((ACD[s.n] || {}).S || []).filter(x => x.t <= now).length; return k > 0 ? [s.n, k] : null; }).filter(Boolean).sort((a, b) => b[1] - a[1]).slice(0, 3);
    if (!L.length) return '';
    return `<div class="stat-l" style="margin-top:6px">${tx('الأكثر عقداً للقاءات', 'Most sessions held')}: ${L.map(([n, c]) => { const e = typeof curExpert === 'function' ? curExpert(n) : null; return `<b>${esc(e && e.name ? String(e.name).split(' ').slice(0, 2).join(' ') : n)}</b> <span class="num">${c}</span>`; }).join(' · ')}</div>`;
  }
  /* الجولة 46ب: تقييم الخبير من الخادم (acad_eval) بالمعايير المعتمدة؛ الرقم يفتح تفاصيله في أكاديمية المهارة */
  const EXS = { at: 0, busy: false, m: {} };
  function exsLoad() {
    if (EXS.busy || typeof window.SS_RPC !== 'function' || (EXS.at && Date.now() - EXS.at < 60000)) return; EXS.busy = true;
    Promise.all(Object.keys(ACAD_PAGES).map(n => window.SS_RPC('acad_eval', { p_skill: n }).then(r => [n, r && !r.error && r.data && r.data.ok ? r.data.expert : null]).catch(() => [n, null])))
      .then(L => { EXS.busy = false; EXS.at = Date.now(); const m = {}; L.forEach(([n, x]) => { if (x) m[n] = x; }); const ch = JSON.stringify(m) !== JSON.stringify(EXS.m); EXS.m = m; if (ch) render(); });
  }
  const n2 = v => v == null || isNaN(+v) ? null : Math.round(+v * 100) / 100;
  function expScore(n) {
    if (!isApproved(n)) return null; exsLoad(); const x = EXS.m[n]; if (!x || x.total == null) return null;
    const I = [[tx('تقدم المتسابقين', 'Competitors’ progress'), x.prog, 40], [tx('انضباط التصحيح', 'Marking discipline'), x.mark, 30], [tx('اللقاءات والحضور', 'Sessions and attendance'), x.ses, 30]]
      .map(([t, v, mx]) => ({ t, v: v == null ? null : Math.round(+v / mx * 100), txt: v == null ? null : `${n2(v)}/${mx}` }));
    return { total: n2(x.total), I };
  }
  window.exEvalGo = (n, ev) => { if (ev) { ev.stopPropagation(); ev.preventDefault(); } if (ACAD_PAGES[n]) location.href = ACAD_PAGES[n] + '#eval-x'; };

  /* ---------- آخر دخول للخبراء (حسابات النظام) ---------- */
  const LOG = { at: 0, busy: false, by: {}, ac: {} };
  function loginLoad() {
    if (LOG.busy || Date.now() - LOG.at < 120000 || typeof window.SS_RPC !== 'function') return; LOG.busy = true;
    (async () => { try { const r = await window.SS_RPC('account_list', {}); const L = r && !r.error && Array.isArray(r.data) ? r.data : []; const by = {};
      const ac = {}; L.filter(u => u.role === 'expert').forEach(u => (u.skills || []).forEach(n => { ac[n] = true; if (u.last_sign_in_at && (!by[n] || by[n] < u.last_sign_in_at)) by[n] = u.last_sign_in_at; })); LOG.by = by; LOG.ac = ac; } catch (e) {}
      LOG.at = Date.now(); LOG.busy = false; render(); })();
  }
  /* ---------- لقاءات الأكاديمية وحضورها (تُسجَّل آلياً عند دخول المتسابق برابط التحضير) ---------- */
  const ACD = {};
  function acadLoad(n) {
    if (!ACAD_PAGES[n] || typeof window.SS_RPC !== 'function') return; const c = ACD[n]; if (c && (c.busy || Date.now() - c.at < 60000)) return;
    ACD[n] = Object.assign(c || {}, { busy: true });
    (async () => { let S = []; try { const r = await window.SS_RPC('acad_state', { p_skill: n }); const v = r && !r.error ? r.data : null;
      if (v && v.ok) { const kv = v.kv || {}, nm = {}; (v.comps || []).forEach(x => { nm[x.cid] = x.name; });
        S = Object.keys(kv).filter(k => k.startsWith('ses|')).map(k => { const s = kv[k] || {}, id = k.slice(4); return { id, t: +s.t, m: +s.m, onsite: s.k === 'o', link: /^https:\/\//.test(s.l || '') ? s.l : '', who: nm[s.cid] || '', att: !!kv['att|' + id] }; }).filter(x => x.t).sort((a, b) => a.t - b.t); } } catch (e) {}
      ACD[n] = { at: Date.now(), busy: false, S }; render(); })();
  }
  const dParts = t => { const d = new Date(t); return { day: d.toLocaleDateString('ar-SA-u-ca-gregory-nu-latn', { weekday: 'long', timeZone: 'Asia/Riyadh' }), dd: d.toLocaleDateString('en-GB', { day: '2-digit', timeZone: 'Asia/Riyadh' }), mo: d.toLocaleDateString('ar-SA-u-ca-gregory', { month: 'long', timeZone: 'Asia/Riyadh' }), date: d.toLocaleDateString('en-CA', { timeZone: 'Asia/Riyadh' }), time: d.toLocaleTimeString('ar-SA-u-nu-latn', { hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Riyadh' }) }; };
  window.exMeets = function (n) {
    const S = (ACD[n] || {}).S || [], now = Date.now();
    modal(tx('جدول اللقاءات', 'Meetings') + ` — ${n} ${esc(skN(skill(n)))}`, S.length ? `<div class="tbl-wrap"><table class="bq-tbl" style="width:100%;min-width:560px"><thead><tr><th>${tx('التاريخ', 'Date')}</th><th>${tx('الوقت', 'Time')}</th><th>${tx('المتسابق', 'Competitor')}</th><th>${tx('النوع', 'Type')}</th><th>${tx('الحضور', 'Attendance')}</th></tr></thead><tbody>${S.map(s => { const p = dParts(s.t), past = s.t + (s.m || 60) * 6e4 < now; return `<tr><td style="white-space:nowrap">${p.date} <span class="stat-l">${esc(p.day)}</span></td><td style="white-space:nowrap">${esc(p.time)}</td><td>${esc(s.who || '—')}</td><td>${s.onsite ? tx('حضوري', 'On site') : tx('عن بُعد', 'Remote')}</td><td>${s.att ? `<span class="ex-chip ex-ok">${tx('حضر', 'Attended')}</span>` : past ? `<span class="ex-chip ex-no">${tx('لم يحضر', 'Absent')}</span>` : `<span class="ex-chip ex-mut">${tx('قادم', 'Upcoming')}</span>`}</td></tr>`; }).join('')}</tbody></table></div><p class="stat-l" style="margin:10px 0 0">${tx('الحضور', 'Attendance')}: ${S.filter(s => s.att).length} / ${S.filter(s => s.att || s.t + (s.m || 60) * 6e4 < now).length}</p>` : `<p class="stat-l">${tx('لا توجد لقاءات مسجلة.', 'No meetings yet.')}</p>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>`);
  };

  /* ---------- قرارات الطلبات ---------- */
  window.exOpt = function (id) { state.exOpt = state.exOpt === id ? null : id; render(); };
  window.exSel = function (n) { state.exSel = state.exSel === n ? null : n; state.exOpt = null; state.exOld = false; render(); };
  window.exX = function (k) { state.exX = state.exX === k ? null : k; render(); };
  window.exReject = function (id) {
    const e = Store.get('experts', id); if (!e || !isAdminView()) return;
    modal(tx('رفض طلب الخبير', 'Reject expert request'), `<div class="xc-info" style="margin:0"><div><span>${tx('المتقدم', 'Applicant')}</span><b>${esc(e.nameAr || dn(e))}</b></div><div><span>${tx('المهارة', 'Skill')}</span><b>${esc(e.skill || '')} ${esc(e.skill ? skN(skill(e.skill)) : '')}</b></div></div><p class="stat-l">${tx('يبقى سجله وتتغير حالته إلى «منسحب»، ويمكن التراجع لاحقاً. لا يُرسل له شيء.', 'The record is kept as withdrawn and can be restored. Nothing is sent.')}</p>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn danger" id="ex-rj" onclick="exRejectGo('${id}')">${tx('تأكيد الرفض', 'Confirm')}</button>`);
  };
  window.exRejectGo = async function (id) {
    const e = Store.get('experts', id); if (!e || !isAdminView()) return; const b = document.getElementById('ex-rj'); if (b) b.disabled = true;
    const r = Object.assign({}, e, { status: 'withdrawn', rejectedAt: todayISO() }); delete r.id; await Store.put('experts', id, r);
    await auditLog(e.skill || '—', `رفض طلب خبير: ${e.nameAr || ''}`);
    const subj = 'طلب الانضمام خبيراً – المهارات السعودية', body = `السلام عليكم ورحمة الله وبركاته ${e.nameAr || ''}،\n\nنشكر لكم اهتمامكم بالتقدم خبيراً في المهارة ${e.skill || ''} (${e.skill ? skill(e.skill).ar : ''}). نعتذر عن عدم قبول الطلب في هذا الموسم، ونسعد بتواصلكم في المواسم القادمة.\n\nمع خالص التقدير،\nالأمانة العامة للمسابقات الوطنية للمهارات`;
    const mail = e.email ? `mailto:${encodeURIComponent(e.email)}?subject=${encodeURIComponent(subj)}&body=${encodeURIComponent(body)}` : '';
    modal(tx('تم رفض الطلب', 'Request rejected'), `<p style="margin:0">${tx('لم يُرسل للمتقدم أي إشعار.', 'No notice was sent to the applicant.')}</p>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إغلاق', 'Close')}</button>${mail ? `<a class="btn" href="${mail}" onclick="closeModal()">${tx('إرسال اعتذار من بريدي', 'Send an apology from my email')}</a>` : ''}`);
    state.exOpt = null; render();
  };
  window.exStop = function (id) {
    const e = Store.get('experts', id); if (!e || !isAdminView()) return;
    modal(tx('إيقاف الخبير الإضافي', 'Deactivate additional expert'), `<p style="margin:0">${esc(e.nameAr || dn(e))} — ${tx('تتغير حالته إلى «غير نشط».', 'Status becomes inactive.')}</p>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn danger" onclick="exStopGo('${id}')">${tx('إيقاف', 'Deactivate')}</button>`);
  };
  window.exStopGo = async function (id) { const e = Store.get('experts', id); if (!e || !isAdminView()) return; const r = Object.assign({}, e, { status: 'inactive' }); delete r.id; await Store.put('experts', id, r); await auditLog(e.skill || '—', `إيقاف خبير إضافي: ${e.nameAr || ''}`); closeModal(); state.exOpt = null; render(); };

  /* السيرة الذاتية: المرفوعة مع طلب التسجيل، أو في ملف الخبير المعتمد */
  function cvLink(e) {
    if (e && e.cvUrl) return `<a href="${esc(typeof safeUrl === 'function' ? safeUrl(e.cvUrl) : e.cvUrl)}" target="_blank" rel="noopener">${esc(e.cvName || tx('السيرة الذاتية', 'CV'))}</a>`;
    if (e && e.status === 'approved' && e.skill) { try { const d = xpDoc(e.skill); if (d && d.cv) return fileLink(d.cv); } catch (x) {} }
    return `<span class="stat-l">${tx('لا توجد', 'None')}</span>`;
  }
  window.exCv = cvLink;
  function actsFor(e) {
    if (!isAdminView()) { const g = (((window.SS_ME && window.SS_ME()) || {}).grants || {}).experts; return [[tx('عرض', 'View'), `openExpertProfile('${e.id}')`, 'sec']].concat(g === 'edit' ? [[tx('طلب تعديل', 'Request a change'), `grReqExp('${e.id}')`, 'sec']] : []); }
    if (NOM.includes(e.status || '')) return [[tx('ملف الخبير', 'Expert file'), `xfOpen('${e.id}')`, ''], [tx('اعتماد خبيراً رئيسياً', 'Set as main expert'), `xaPromote('${e.id}')`, 'sec'], [tx('قبول خبيراً إضافياً', 'Accept as additional expert'), `xaAccount('${e.id}')`, 'sec'], [tx('عرض الطلب', 'View request'), `openExpertProfile('${e.id}')`, 'sec'], [tx('رفض', 'Reject'), `exReject('${e.id}')`, 'sec red']];
    return [[tx('ربط المتسابقين', 'Link competitors'), `xaLink('${e.id}')`, 'sec'], [tx('ترقية إلى معتمد', 'Approve'), `xaPromote('${e.id}')`, 'sec'], [tx('عرض', 'View'), `openExpertProfile('${e.id}')`, 'sec'], [tx('إيقاف', 'Deactivate'), `exStop('${e.id}')`, 'sec red']];
  }
  const actBtns = e => `<div class="ex-acts">${actsFor(e).map(a => `<button type="button" class="btn sm ${a[2].replace('red', '')}"${a[2].includes('red') ? ' style="color:var(--red)"' : ''} onclick="${a[1]}">${a[0]}</button>`).join('')}</div>`;

  /* ---------- round 60: ملف الخبير — one window for the expert's details, his skills and class in each (رئيسي / ثانوي / إضافي),
     the equipment-filling right of a secondary expert, his sign-in account and an additional expert's granted screens.
     رئيسي = the approved record (one per skill); ثانوي = full; إضافي = the other accepted records (assoc account, screens granted by the administrator). */
  const XF_OUT = ['rejected', 'withdrawn'];
  function xfCls(e) { const st = e.status || ''; if (st === 'approved') return 'main'; if (XF_OUT.includes(st)) return 'out'; if (st === 'inactive' || st === 'former') return 'exc'; if (e.full) return 'sec'; if (NOM.includes(st)) return 'req'; return 'add'; }
  window.xfCls = xfCls;
  const XF_L = { main: ['رئيسي', 'Main'], sec: ['ثانوي', 'Secondary'], add: ['إضافي', 'Additional'], req: ['طلب جديد', 'New request'], exc: ['مستبعد', 'Excluded'], out: ['مرفوض / منسحب', 'Rejected / withdrawn'] };
  const xfLbl = c => tx(XF_L[c][0], XF_L[c][1]);
  const xfRecs = e => { const em = String(e.email || '').toLowerCase(); return em ? Store.list('experts').filter(x => x.skill && String(x.email || '').toLowerCase() === em) : [e]; };
  const xfNewId = n => { const b = 'EX-' + String(n).padStart(3, '0'); for (let k = 0; k < 26; k++) { const id = b + String.fromCharCode(65 + k); if (!Store.get('experts', id)) return id; } return b + '-' + Math.random().toString(36).slice(2, 8); };
  const xfPut = async (id, patch, drop) => { const e = Store.get('experts', id); if (!e) return; const r = Object.assign({}, e, patch || {}); delete r.id; (drop || []).forEach(k => delete r[k]); await Store.put('experts', id, r); };
  const xfSync = async L => { for (const n of [...new Set(L)]) { try { if (window.SS_RPC) await window.SS_RPC('assoc_sync', { p_n: n }); } catch (err) {} } };
  /* round 60: excluding an expert from a skill keeps the record (status inactive, with date, reason and his previous class); the account loses that skill,
     and is disabled when no other skill remains. «إعادة» brings back the previous class (and enables the account again). The main expert is replaced first. */
  window.xfExc = function (rid) {
    const x = Store.get('experts', rid); if (!x) return;
    if (xfCls(x) === 'main') { toast(tx('عيّن خبيراً رئيسياً آخر أولاً، ثم استبعد هذا الخبير.', 'Set another main expert first.')); return; }
    modal(tx('استبعاد من المهارة', 'Exclude from the skill') + ` ${x.skill}`, `<p>${esc(x.nameAr || dn(x))}</p><div class="form"><div class="field full"><label>${tx('سبب الاستبعاد', 'Reason')}</label><textarea id="xe-w" rows="3"></textarea></div></div><p class="stat-l">${tx('يبقى سجله كاملاً، ويمكن إعادته لاحقاً.', 'The record is kept and can be restored.')}</p>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn danger" id="xe-go" onclick="xfExcGo('${rid}')">${tx('استبعاد', 'Exclude')}</button>`);
  };
  const xfAccOf = async e => { if (window.ssLoadUsers) await window.ssLoadUsers(); const em = String(e.email || '').toLowerCase(); return em ? ((state.ssU && state.ssU.list) || []).find(u => String(u.email || '').toLowerCase() === em) : null; };
  window.xfExcGo = async function (rid) {
    const x = Store.get('experts', rid); if (!x || xfCls(x) === 'main') return; const w = ((document.getElementById('xe-w') || {}).value || '').trim();
    if (!w) { toast(tx('اكتب سبب الاستبعاد', 'Enter the reason')); return; } const b = document.getElementById('xe-go'); if (b) b.disabled = true;
    await xfPut(rid, { status: 'inactive', exclPrev: xfCls(x), exclAt: todayISO(), exclWhy: w.slice(0, 300) }, ['full', 'eq']);
    await xfSync([x.skill]);
    const left = xfRecs(x).filter(r => ['main', 'sec', 'add', 'req'].includes(xfCls(r))), acc = await xfAccOf(x);
    if (!left.length && acc && acc.active) await window.ssUeAct(acc.id, false);
    await auditLog(x.skill, `استبعاد ${x.nameAr || ''} من المهارة ${x.skill}: ${w}`); closeModal(); toast(tx('تم الاستبعاد', 'Excluded')); render();
  };
  window.xfRestore = async function (rid) {
    const x = Store.get('experts', rid); if (!x || xfCls(x) !== 'exc') return; const pv = x.exclPrev || 'add';
    if (!(await confirmBox(tx(`إعادة ${x.nameAr || ''} إلى المهارة ${x.skill} (${XF_L[pv === 'main' ? 'sec' : pv] ? XF_L[pv === 'main' ? 'sec' : pv][0] : 'إضافي'})؟`, 'Restore?')))) return;
    const st = pv === 'req' ? 'new' : 'reserve';
    await xfPut(rid, Object.assign({ status: st, restoredAt: todayISO() }, pv === 'sec' || pv === 'main' ? { full: true } : {}), ['exclPrev', 'exclAt', 'exclWhy']);
    await xfSync([x.skill]); const acc = await xfAccOf(x); if (acc && !acc.active) await window.ssUeAct(acc.id, true);
    await auditLog(x.skill, `إعادة ${x.nameAr || ''} إلى المهارة ${x.skill}`); toast(tx('تمت الإعادة', 'Restored')); if (state.xfId && document.querySelector('.modal')) xfOpen(state.xfId); else render();
  };
  const XF_GR = { overview: ['الرئيسية', 'Home'], experts: ['الخبراء', 'Experts'], competitors: ['المتسابقون', 'Competitors'], academy: ['الأكاديمية', 'Academy'], national: ['المسابقة الوطنية', 'National competition'], parts: ['المشاركات', 'Participations'], files: ['الملفات', 'Files'], equip: ['التجهيزات المسندة', 'Assigned equipment'] };
  const xfIni = s => String(s || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map(w => w[0]).join(' ');
  window.xfOpen = async function (id) {
    if (!isAdminView()) { openExpertProfile(id); return; }
    const e = Store.get('experts', id); if (!e) return; state.xfId = id;
    if (window.ssLoadUsers && !(state.ssU && state.ssU.list)) { modal(tx('ملف الخبير', 'Expert file'), `<p class="stat-l">…</p>`, ''); await window.ssLoadUsers(); }
    const R = xfRecs(e).filter(x => !['out', 'exc'].includes(xfCls(x))).sort((a, b) => String(a.skill).localeCompare(String(b.skill)));
    const em = String(e.email || '').toLowerCase(), acc = em ? ((state.ssU && state.ssU.list) || []).find(u => String(u.email || '').toLowerCase() === em) : null;
    const cls = R.map(xfCls), anyFull = cls.includes('main') || cls.includes('sec');
    const ast = acc ? (!acc.active ? ['rd', tx('الحساب معطّل', 'Account disabled')] : acc.must_change ? ['am', tx('بانتظار أول دخول', 'Awaiting first sign-in')] : ['ok', tx('الحساب فعّال', 'Account active')]) : ['am', tx('لا يوجد حساب', 'No account')];
    const accB = acc ? `<button class="btn sec sm" onclick="xfAcc('${id}','act')">${acc.active ? tx('تعطيل', 'Disable') : tx('تفعيل', 'Enable')}</button><button class="btn sec sm" onclick="xfAcc('${id}','pw')">${tx('كلمة مرور مؤقتة', 'Temporary password')}</button>`
      : e.email && R.length ? `<button class="btn sm" onclick="xfAcc('${id}','new')">${anyFull ? tx('إنشاء حساب', 'Create account') : tx('إنشاء حساب خبير إضافي', 'Create additional-expert account')}</button>` : '';
    const head = `<div class="xf-hd"><div style="display:flex;gap:12px;align-items:center;min-width:0"><div class="xf-av" aria-hidden="true">${esc(xfIni(e.nameAr || dn(e)))}</div><div style="min-width:0"><div class="xf-nm">${esc(e.nameAr || dn(e))}</div>
      <div class="xf-ct">${e.phone ? `<span dir="ltr">${esc(e.phone)}</span>` : ''}${e.email ? `<span dir="ltr">${esc(e.email)}</span>` : ''}${e.institution || e.org ? `<span>${esc(e.institution || e.org)}</span>` : ''}</div></div></div>
      <div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap"><span class="xf-pl ${ast[0]}">${ast[1]}</span>${accB}</div></div>`;
    const G = (acc && acc.grants) || {}, gk = Object.keys(G).filter(k => G[k] && G[k] !== 'none');
    const grH = gk.length ? gk.map(k => `<span class="xf-pl">${esc(tx((XF_GR[k] || [k])[0], (XF_GR[k] || [k, k])[1]))}: ${G[k] === 'edit' ? tx('تعديل', 'edit') : tx('اطلاع', 'view')}</span>`).join('') : `<span class="stat-l">${tx('لا شاشات ممنوحة', 'No screens granted')}</span>`;
    const seg = (x, c) => `<div class="xf-seg" role="group" aria-label="${tx('التصنيف', 'Class')}">${['main', 'sec', 'add'].map(k => `<button type="button" class="${k === c ? 'on' : ''}" aria-pressed="${k === c}" ${k === c ? '' : `onclick="xfSetCls('${x.id}','${k}')"`}>${xfLbl(k)}</button>`).join('')}</div>`;
    const rows = R.map(x => { const c = xfCls(x), sk = skill(x.skill);
      const cl = c === 'exc' ? `<span class="xf-pl rd">${xfLbl('exc')}</span>${x.exclWhy ? ` <span class="stat-l" style="font-size:12px">${esc(x.exclWhy)}</span>` : ''}` : (c === 'req' ? `<span class="xf-pl am">${xfLbl('req')}</span> ` : '') + seg(x, c);
      const pr = c === 'main' ? `<span class="stat-l">${tx('كل الشاشات وتعبئة التجهيزات', 'All screens and equipment filling')}</span>`
        : c === 'sec' ? `<label class="chk" style="gap:6px;align-items:center"><input type="checkbox" style="width:18px;height:18px;margin:0" ${x.eq ? 'checked' : ''} onchange="xfEq('${x.id}',this.checked)"> ${tx('تعبئة التجهيزات', 'Equipment filling')}</label>`
        : c === 'add' ? `${grH}${acc && acc.role === 'assoc' ? ` <button type="button" class="ex-lnk" onclick="xfAcc('${id}','grants')">${tx('تعديل', 'Edit')}</button>` : ''}` : '';
      const act = c === 'req' ? `<button type="button" class="xf-ic" title="${tx('رفض الطلب', 'Reject the request')}" aria-label="${tx('رفض الطلب', 'Reject the request')} ${x.skill}" onclick="exReject('${x.id}')">✕</button>` : c !== 'main' ? `<button type="button" class="xf-ic" title="${tx('استبعاد من المهارة', 'Exclude from the skill')}" aria-label="${tx('استبعاد من المهارة', 'Exclude from the skill')} ${x.skill}" onclick="xfExc('${x.id}')">✕</button>` : '';
      return `<tr><td><b>${x.skill}</b> ${esc(sk ? tx(sk.ar, sk.en) : '')}</td><td>${cl}</td><td>${pr}</td><td style="text-align:end">${act}</td></tr>`; }).join('');
    const have = R.map(x => x.skill), skOpts = allSk().filter(k => !have.includes(k.n)).map(k => `<option value="${k.n}">${k.n} ${esc(skName(k))}</option>`).join('');
    const addSk = skOpts && e.email ? `<details style="margin-top:8px"><summary class="ex-lnk" style="display:inline">+ ${tx('إضافة مهارة لهذا الخبير', 'Add a skill to this expert')}</summary><div class="toolbar" style="margin-top:8px;gap:8px;flex-wrap:wrap"><select id="xf-ns">${skOpts}</select><select id="xf-nc">${['sec', 'add', 'main'].map(k => `<option value="${k}">${xfLbl(k)}</option>`).join('')}</select><button class="btn sec sm" onclick="xfAddSkill('${id}')">${tx('إضافة', 'Add')}</button></div></details>` : '';
    const skills = `<div class="xf-h">${tx('المهارات والصلاحيات', 'Skills and access')}</div><div class="tbl-wrap"><table class="xf-t"><thead><tr><th style="width:30%">${tx('المهارة', 'Skill')}</th><th>${tx('التصنيف', 'Class')}</th><th>${tx('الصلاحيات', 'Access')}</th><th style="width:48px"></th></tr></thead><tbody>${rows}</tbody></table></div>${addSk}`;
    const mine = R.filter(x => ['main', 'sec', 'add'].includes(xfCls(x))).map(x => x.skill), CL = Store.list('competitors').filter(c => mine.includes(c.skill) && !c.skRm);
    const comps = `<div class="xf-h"><span>${tx('متسابقوه', 'His competitors')} <span class="stat-l" style="font-weight:400">(${CL.length})</span></span>${CL.length ? `<button type="button" class="btn sec sm" id="xf-cb" aria-expanded="false" onclick="xfComps('${id}')">${tx('عرض القائمة', 'Show the list')}</button>` : ''}</div><div id="xf-cl"></div>`;
    const f = (id2, l, v, o) => `<div class="xf-fd${o && o.full ? ' full' : ''}"><label for="${id2}">${l}</label><input id="${id2}" value="${esc(v || '')}"${o && o.ltr ? ' dir="ltr"' : ''}${o && o.ro ? ' readonly' : ''}></div>`;
    const info = `<details class="xf-det"><summary>${tx('البيانات', 'Details')}</summary><div class="xf-fm">${f('xf-ar', tx('الاسم بالعربية', 'Arabic name'), e.nameAr)}${f('xf-en', tx('الاسم بالإنجليزية', 'English name'), e.nameEn, { ltr: 1 })}${f('xf-ph', tx('الجوال', 'Mobile'), e.phone, { ltr: 1 })}${f('xf-em', tx('البريد الإلكتروني', 'Email'), e.email, { ltr: 1, ro: !!acc })}${f('xf-org', tx('الجهة', 'Organisation'), e.institution || e.org, { full: 1 })}</div>
      <div style="display:flex;justify-content:flex-end;margin-top:8px"><button class="btn sm" onclick="xfSave('${id}')">${tx('حفظ البيانات', 'Save details')}</button></div></details>`;
    modal(tx('ملف الخبير', 'Expert file'), head + skills + comps + info,
      `<button class="btn sec" onclick="openExpertProfile('${id}')">${tx('السجل', 'Record')}</button><button class="btn sec" onclick="closeModal();render()">${tx('إغلاق', 'Close')}</button>`);
  };
  window.xfComps = function (id) {
    const box = document.getElementById('xf-cl'), b = document.getElementById('xf-cb'); if (!box) return;
    if (box.innerHTML) { box.innerHTML = ''; if (b) { b.textContent = tx('عرض القائمة', 'Show the list'); b.setAttribute('aria-expanded', 'false'); } return; }
    const e = Store.get('experts', id); if (!e) return; const mine = xfRecs(e).filter(x => ['main', 'sec', 'add'].includes(xfCls(x))).map(x => x.skill);
    const CL = Store.list('competitors').filter(c => mine.includes(c.skill) && !c.skRm).sort((a, b) => String(a.skill).localeCompare(String(b.skill)) || String(a.nameAr || '').localeCompare(String(b.nameAr || ''), 'ar'));
    const Y = new Date().getFullYear(), stc = { active: 'ok', reserve: 'am', ineligible: 'rd', withdrawn: 'rd' };
    box.innerHTML = `<div class="xf-box"><table class="xf-t"><thead><tr><th>${tx('المتسابق', 'Competitor')}</th><th>${tx('المهارة', 'Skill')}</th><th>${tx('المرحلة', 'Stage')}</th><th>${tx('الحالة', 'Status')}</th><th>${tx('الميلاد · العمر', 'Born · age')}</th></tr></thead><tbody>${CL.map(c => { const by = +c.birthYear, a = by ? Y - by : null, lim = (skill(c.skill) || {}).age || 22, over = by && (isJrSk(c.skill) ? (jrAge(by) < 14 || jrAge(by) > 15) : (Y + 1) - by > lim);
      return `<tr><td>${esc(c.nameAr || dn(c))}</td><td>${esc(c.skill)}</td><td>${esc(stgName(c.stage))}</td><td><span class="xf-pl ${stc[c.status || 'active'] || ''}">${esc(lbl(COMP_STATUS, c.status || 'active'))}</span></td><td style="${over ? 'color:var(--red)' : ''}">${by ? `${by} · ${a}` : '—'}</td></tr>`; }).join('')}</tbody></table></div>`;
    if (b) { b.textContent = tx('إخفاء القائمة', 'Hide the list'); b.setAttribute('aria-expanded', 'true'); }
  };
  window.xfSave = async function (id) {
    const e = Store.get('experts', id); if (!e) return; const v = k => (document.getElementById(k).value || '').trim();
    const ar = v('xf-ar'), en = v('xf-en'), ph = v('xf-ph'), em = v('xf-em'), org = v('xf-org');
    if (!ar) { toast(tx('الاسم بالعربية مطلوب', 'Arabic name required')); return; } if (ph && !/^05\d{8}$/.test(ph)) { toast(tx('رقم الجوال: 10 أرقام يبدأ بـ 05.', 'Mobile: 10 digits starting with 05.')); return; }
    if (em && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(em)) { toast(tx('البريد الإلكتروني غير صحيح', 'Invalid email')); return; }
    for (const x of xfRecs(e)) await xfPut(x.id, { nameAr: ar, nameEn: en, phone: ph, institution: org, email: x.id === id ? em : x.email });
    await auditLog(e.skill, `تحديث بيانات الخبير: ${ar}`); toast(tx('تم الحفظ', 'Saved')); xfOpen(id);
  };
  window.xfSetCls = async function (rid, toArg) {
    const x = Store.get('experts', rid); if (!x) return; const to = toArg || (document.getElementById('xf-c-' + rid) || {}).value, from = xfCls(x); if (!to || to === from || to === 'req') return;
    const n = x.skill, back = state.xfId || rid;
    if (to === 'main') { const pv = curExpert(n); if (!(await confirmBox(tx(`جعل ${x.nameAr || ''} الخبير الرئيسي للمهارة ${n}؟${pv.name ? ' يصبح ' + pv.name + ' خبيراً ثانوياً.' : ''}`, 'Make main expert?')))) return; await xaPromoteGo(rid); xfOpen(back); return; }
    if (from === 'main' && !(await confirmBox(tx(`المهارة ${n} ستبقى بلا خبير رئيسي حتى تعيّن غيره. متابعة؟`, 'The skill will have no main expert. Continue?')))) return;
    if (to === 'sec') await xfPut(rid, { status: 'reserve', full: true });
    else await xfPut(rid, { status: 'reserve' }, ['full', 'eq']);
    await xfSync([n]); await auditLog(n, `تصنيف ${x.nameAr || ''}: ${XF_L[to][0]}`); toast(tx('تم التطبيق', 'Applied')); xfOpen(back);
  };
  window.xfEq = async function (rid, on) { const x = Store.get('experts', rid); if (!x) return; await xfPut(rid, on ? { eq: true } : {}, on ? [] : ['eq']); await auditLog(x.skill, `${on ? 'منح' : 'سحب'} تعبئة التجهيزات وجداول الكميات: ${x.nameAr || ''}`); toast(tx('تم الحفظ', 'Saved')); };
  window.xfAddSkill = async function (id) {
    const e = Store.get('experts', id); if (!e) return; const n = (document.getElementById('xf-ns') || {}).value, c = (document.getElementById('xf-nc') || {}).value || 'sec'; if (!n) return;
    const nid = xfNewId(n); await Store.put('experts', nid, { nameAr: e.nameAr || '', nameEn: e.nameEn || '', email: e.email || '', phone: e.phone || '', institution: e.institution || e.org || '', skill: n, status: 'reserve', source: 'admin', createdAt: new Date().toISOString(), ...(c === 'sec' ? { full: true } : {}) });
    if (c === 'main') await xaPromoteGo(nid); else await xfSync([n]);
    await auditLog(n, `إضافة ${e.nameAr || ''} للمهارة ${n}: ${XF_L[c][0]}`); toast(tx('أُضيفت المهارة', 'Skill added')); xfOpen(id);
  };
  window.xfAcc = async function (id, act) {
    const e = Store.get('experts', id); if (!e) return; const em = String(e.email || '').toLowerCase(), acc = ((state.ssU && state.ssU.list) || []).find(u => String(u.email || '').toLowerCase() === em);
    if (act === 'act' && acc) { await window.ssUeAct(acc.id, !acc.active); await window.ssLoadUsers(); xfOpen(id); return; }
    if (act === 'pw' && acc) { window.ssUePw(acc.id); return; }
    if (act === 'grants' && acc) { window.ssUserDlg(acc.id); return; }
    if (act === 'new') {
      const R = xfRecs(e).filter(x => ['main', 'sec'].includes(xfCls(x)));
      if (R.length) { const r0 = R.find(x => xfCls(x) === 'main') || R[0]; const ok = await window.ssCreateFrom('e', r0.id, false, xfCls(r0) === 'sec' ? 'co' : null); if (ok) await xfSync(xfRecs(e).map(x => x.skill)); }
      else { await xaAccount(id); }
      if (window.ssLoadUsers) await window.ssLoadUsers();
    }
  };
  /* round 61: deleting an expert's account from «الصلاحيات» excludes him from every skill (archived, restorable); a main expert leaves his skill without one */
  window.xfLiveOf = email => { const em = String(email || '').toLowerCase(); return em ? Store.list('experts').filter(x => String(x.email || '').toLowerCase() === em && ['main', 'sec', 'add', 'req'].includes(xfCls(x))).map(x => Object.assign({ clsL: xfLbl(xfCls(x)) }, x)) : []; };
  window.xfExcAll = async function (email, why) {
    const L = xfLiveOf(email), at = todayISO(); if (!L.length) return 0;
    for (const x of L) await xfPut(x.id, { status: 'inactive', exclPrev: xfCls(x), exclAt: at, exclWhy: why }, ['full', 'eq']);
    await xfSync([...new Set(L.map(x => x.skill))]);
    for (const x of L) await auditLog(x.skill, `استبعاد خبير (${why}): ${x.nameAr || ''}`);
    return L.length;
  };
  window.xfNew = function (n) {
    const f = (k, l, o) => `<div class="xf-fd${o && o.full ? ' full' : ''}"><label for="${k}">${l}</label><input id="${k}"${o && o.ltr ? ' dir="ltr"' : ''}></div>`;
    modal(tx('إضافة خبير للمهارة', 'Add an expert') + ` ${n}`, `<div class="xf-fd full"><label>${tx('اختر من الخبراء المسجلين', 'Choose a registered expert')}</label>${xpPicker('xn-p', n, { notIn: true })}</div>
      <details style="margin-top:10px"><summary class="ex-lnk" style="display:inline">${tx('خبير غير مسجل في الموقع', 'An expert not registered on the site')}</summary><div class="xf-fm">${f('xn-ar', tx('الاسم بالعربية', 'Arabic name'))}${f('xn-ph', tx('الجوال', 'Mobile'), { ltr: 1 })}${f('xn-em', tx('البريد الإلكتروني', 'Email'), { ltr: 1 })}${f('xn-org', tx('الجهة', 'Organisation'))}</div></details>
      <div class="xf-fd" style="margin-top:12px;max-width:240px"><label for="xn-c">${tx('التصنيف', 'Class')}</label><select id="xn-c">${['sec', 'add', 'main'].map(k => `<option value="${k}">${xfLbl(k)}</option>`).join('')}</select></div>`,
      `<button class="btn sec" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button><button class="btn" onclick="xfNewGo('${n}')">${tx('إضافة', 'Add')}</button>`);
  };
  window.xfNewGo = async function (n) {
    const v = k => ((document.getElementById(k) || {}).value || '').trim(); const ar = v('xn-ar'), ph = v('xn-ph'), em = v('xn-em').toLowerCase(), org = v('xn-org'), c = v('xn-c'), pick = v('xn-p');
    if (pick) {   /* round 61: a registered expert, from this or another skill */
      const s = Store.get('experts', pick); const nid = await xpCopyTo(pick, n, c === 'sec' ? { full: true } : {}); if (!nid) return;
      if (c === 'main') await xaPromoteGo(nid); else { if (c === 'sec') await xfPut(nid, { full: true }); await xfSync([n]); }
      await auditLog(n, `إضافة خبير للمهارة: ${(s && s.nameAr) || ''} (${XF_L[c][0]})`); closeModal(); xfOpen(nid); return;
    }
    if (!ar || !em) { toast(tx('الاسم والبريد مطلوبان', 'Name and email required')); return; } if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(em)) { toast(tx('البريد الإلكتروني غير صحيح', 'Invalid email')); return; }
    if (ph && !/^05\d{8}$/.test(ph)) { toast(tx('رقم الجوال: 10 أرقام يبدأ بـ 05.', 'Mobile: 10 digits starting with 05.')); return; }
    if (Store.list('experts').some(x => x.skill === n && String(x.email || '').toLowerCase() === em && !XF_OUT.includes(x.status || ''))) { toast(tx('هذا الخبير مسجل في المهارة', 'Already in this skill')); return; }
    const nid = xfNewId(n); await Store.put('experts', nid, { nameAr: ar, email: em, phone: ph, institution: org, skill: n, status: 'reserve', source: 'admin', createdAt: new Date().toISOString(), ...(c === 'sec' ? { full: true } : {}) });
    if (c === 'main') await xaPromoteGo(nid); else await xfSync([n]);
    await auditLog(n, `إضافة خبير للمهارة: ${ar} (${XF_L[c][0]})`); closeModal(); xfOpen(nid);
  };

  /* ---------- round 61: إدارة المهارات — the administrator adds a skill from the official WorldSkills list (it gets its cards for experts, competitors and
     preparation) or removes an added one: every expert of it is excluded and every competitor archived, their accounts lose the skill (disabled when nothing is left),
     and all the data stays. Adding it again brings the archived records back. The 21 approved target skills are fixed here. */
  const skmBase = n => SKILLS.some(s => s.n === n && !s.int);
  window.skMgr = function () {
    modal(tx('إدارة المهارات', 'Manage skills'), `<div class="sm-tb"><input id="sm-q" type="search" placeholder="${tx('بحث بالرقم أو الاسم', 'Search by number or name')}" oninput="skMgrList()" aria-label="${tx('بحث', 'Search')}">
      <div class="xf-seg" role="group">${[['all', 'الكل', 'All'], ['sr', 'كبار', 'Seniors'], ['jr', 'ناشئين', 'Juniors'], ['our', 'مهاراتنا', 'Ours']].map((f, i) => `<button type="button" data-f="${f[0]}" class="${i ? '' : 'on'}" aria-pressed="${!i}" onclick="skMgrF(this)">${tx(f[1], f[2])}</button>`).join('')}</div></div>
      <div class="xf-box" style="max-height:440px"><table class="xf-t"><thead><tr><th style="width:64px">${tx('الرقم', 'No.')}</th><th>${tx('المهارة', 'Skill')}</th><th style="width:130px">${tx('الحالة', 'Status')}</th><th style="width:90px"></th></tr></thead><tbody id="sm-b"></tbody></table></div>`,
      `<button class="btn sec" onclick="closeModal();render()">${tx('إغلاق', 'Close')}</button>`);
    state.smF = 'all'; skMgrList();
  };
  window.skMgrF = function (b) { state.smF = b.dataset.f; b.parentNode.querySelectorAll('button').forEach(x => { x.classList.toggle('on', x === b); x.setAttribute('aria-pressed', x === b); }); skMgrList(); };
  window.skMgrList = function () {
    const tb = document.getElementById('sm-b'); if (!tb) return; const q = ((document.getElementById('sm-q') || {}).value || '').trim().toLowerCase(), F = state.smF || 'all', S = skSetDoc();
    const L = wsCat().map(c => { const x = S.find(y => y.n === c.n), st = skmBase(c.n) ? 'base' : x && x.active !== false ? 'on' : x && x.removedAt ? 'rm' : 'off'; return Object.assign({ st }, c); })
      .filter(c => (F === 'all' || (F === 'jr' ? c.jr : F === 'sr' ? !c.jr : c.st === 'base' || c.st === 'on')) && (!q || [c.n, c.en, c.ar].join(' ').toLowerCase().includes(q)));
    const sl = { base: ['ok', tx('ضمن المهارات المعتمدة', 'Approved target skill')], on: ['ok', tx('مضافة', 'Added')], rm: ['rd', tx('أُزيلت · مؤرشفة', 'Removed · archived')], off: ['', tx('غير مضافة', 'Not added')] };
    tb.innerHTML = L.map(c => `<tr><td><b>${c.n}</b></td><td>${esc(c.ar)} <span class="stat-l" dir="ltr" style="font-size:12px">${esc(c.en)}</span></td><td><span class="xf-pl ${sl[c.st][0]}">${sl[c.st][1]}</span></td>
      <td style="text-align:end">${c.st === 'on' ? `<button class="btn sec sm" style="color:var(--red)" onclick="skMgrDel('${c.n}')">${tx('إزالة', 'Remove')}</button>` : c.st === 'base' ? '' : `<button class="btn sec sm" onclick="skMgrAdd('${c.n}')">${tx('إضافة', 'Add')}</button>`}</td></tr>`).join('') || `<tr><td colspan="4" class="empty">${tx('لا نتائج.', 'No results.')}</td></tr>`;
  };
  const skmAccs = async () => { if (window.ssLoadUsers) await window.ssLoadUsers(); return (state.ssU && state.ssU.list) || []; };
  window.skMgrAdd = async function (n) {
    const c = wsCat().find(x => x.n === n); if (!c || skmBase(n)) return; const S = skSetDoc(), i = S.findIndex(x => x.n === n);
    const XE = Store.list('experts').filter(x => x.skill === n && x.skRm), XC = Store.list('competitors').filter(x => x.skill === n && x.skRm);
    if (!(await confirmBox(tx(`إضافة المهارة ${n} ${c.ar}؟ تُفتح لها بطاقات الخبراء والمتسابقين والتجهيزات.${XE.length + XC.length ? ` ويُعاد أرشيفها: ${XE.length} خبير و${XC.length} متسابق.` : ''}`, `Add skill ${n}?`)))) return;
    const ent = Object.assign(i >= 0 ? S[i] : {}, { n, en: c.en, ar: c.ar, sec: c.sec, cat: c.jr ? 'jr' : 'sr', base: c.base || '', team: 1, active: true, addedAt: todayISO() }); delete ent.removedAt;
    if (i >= 0) S[i] = ent; else S.push(ent);
    await skSetSave(S, `إضافة مهارة: ${n} ${c.ar}`);
    for (const x of XE) { const pv = x.skRmPrev || 'add', main = pv === 'main' && !Store.list('experts').some(y => y.skill === n && y.status === 'approved');
      await xfPut(x.id, Object.assign({ status: main ? 'approved' : pv === 'req' ? 'new' : 'reserve' }, pv === 'sec' || (pv === 'main' && !main) ? { full: true } : {}), ['skRm', 'skRmPrev', 'exclPrev', 'exclAt', 'exclWhy']); }
    for (const x of XC) { const r = Object.assign({}, x, { status: x.skRmPrev || 'active' }); delete r.id; delete r.skRm; delete r.skRmPrev; delete r.skRmAt; await Store.put('competitors', x.id, r); }
    if (XE.length) await xfSync([n]);
    if (XE.length + XC.length) { const em = new Set(XE.concat(XC).map(x => String(x.email || '').toLowerCase()).filter(Boolean)); for (const u of await skmAccs()) if (!u.active && em.has(String(u.email || '').toLowerCase())) await window.ssUeAct(u.id, true); }
    toast(tx('أُضيفت المهارة', 'Skill added')); skMgrList();
  };
  window.skMgrDel = function (n) {
    const c = wsCat().find(x => x.n === n) || {}, XE = Store.list('experts').filter(x => x.skill === n && ['main', 'sec', 'add', 'req'].includes(xfCls(x))), XC = Store.list('competitors').filter(x => x.skill === n && !x.skRm);
    modal(tx('إزالة المهارة', 'Remove the skill') + ` ${n}`, `<p><b>${esc(c.ar || n)}</b></p><p>${tx(`يُستبعد خبراؤها (${XE.length}) ويُؤرشف متسابقوها (${XC.length})، وتُسحب صلاحياتهم على المهارة، ويُعطَّل حساب من لا تبقى له مهارة. تبقى كل البيانات في الأرشيف، وتعود عند إضافة المهارة مرة أخرى.`, 'Its experts are excluded and competitors archived; all data is kept.')}</p>
      <div class="form"><div class="field full"><label>${tx('السبب', 'Reason')}</label><textarea id="sm-w" rows="2"></textarea></div></div>`,
      `<button class="btn sec" onclick="skMgr()">${tx('رجوع', 'Back')}</button><button class="btn danger" id="sm-go" onclick="skMgrDelGo('${n}')">${tx('إزالة', 'Remove')}</button>`);
  };
  window.skMgrDelGo = async function (n) {
    const w = ((document.getElementById('sm-w') || {}).value || '').trim(); if (!w) { toast(tx('اكتب السبب', 'Enter the reason')); return; }
    const b = document.getElementById('sm-go'); if (b) b.disabled = true; const S = skSetDoc(), i = S.findIndex(x => x.n === n); if (i < 0 || skmBase(n)) return;
    const XE = Store.list('experts').filter(x => x.skill === n && ['main', 'sec', 'add', 'req'].includes(xfCls(x))), XC = Store.list('competitors').filter(x => x.skill === n && !x.skRm), why = 'إزالة المهارة: ' + w.slice(0, 280), at = todayISO();
    for (const x of XE) await xfPut(x.id, { status: 'inactive', skRm: true, skRmPrev: xfCls(x), exclPrev: xfCls(x), exclAt: at, exclWhy: why }, ['full', 'eq']);
    for (const x of XC) { const r = Object.assign({}, x, { status: 'withdrawn', skRm: true, skRmPrev: x.status || 'active', skRmAt: at }); delete r.id; await Store.put('competitors', x.id, r); }
    if (XE.length) await xfSync([n]);
    S[i] = Object.assign({}, S[i], { active: false, removedAt: at }); await skSetSave(S, `إزالة مهارة: ${n} — ${w}`);
    const live = new Set(Store.list('experts').filter(x => ['main', 'sec', 'add', 'req'].includes(xfCls(x))).map(x => String(x.email || '').toLowerCase()));
    const xem = new Set(XE.map(x => String(x.email || '').toLowerCase()).filter(Boolean)), cem = new Set(XC.map(x => String(x.email || '').toLowerCase()).filter(Boolean)), cid = new Set(XC.map(x => x.id));
    for (const u of await skmAccs()) { if (!u.active) continue; const m = String(u.email || '').toLowerCase();
      if ((u.role === 'expert' || u.role === 'assoc') && xem.has(m) && !live.has(m)) await window.ssUeAct(u.id, false);
      else if (u.role === 'competitor' && (cem.has(m) || cid.has(u.cid)) && !(u.skills || []).some(s => s !== n)) await window.ssUeAct(u.id, false); }
    toast(tx('أُزيلت المهارة وأُرشفت بياناتها', 'Skill removed; data archived')); skMgr();
  };

  /* round 61: «أرشيف البيانات ← المستبعدون من المهارات»: experts excluded from a skill and competitors archived with a removed skill, kept for reference only. */
  window.arcExclHtml = function () {
    const E = Store.list('experts').filter(x => xfCls(x) === 'exc').sort((a, b) => String(b.exclAt || '').localeCompare(String(a.exclAt || '')));
    const C = Store.list('competitors').filter(x => x.skRm).sort((a, b) => String(b.skRmAt || '').localeCompare(String(a.skRmAt || '')));
    const sk = n => { const k = skill(n); return `<b>${esc(n)}</b> ${esc(k ? tx(k.ar, k.en) : (((window.wsCat ? wsCat() : []).find(c => c.n === n) || {}).ar || ''))}`; };
    const pv = x => XF_L[x.exclPrev] ? xfLbl(x.exclPrev) : '—';
    const rE = E.map(x => `<tr><td><b>${esc(x.nameAr || dn(x))}</b></td><td>${sk(x.skill)}</td><td>${pv(x)}</td><td>${esc(x.exclWhy || '—')}</td><td style="white-space:nowrap">${esc(x.exclAt || '')}</td><td>${x.skRm ? `<span class="stat-l" style="font-size:12.5px">${tx('يعود بإضافة المهارة', 'Returns with the skill')}</span>` : `<button class="btn sec sm" onclick="xfRestore('${x.id}')">${tx('إعادة', 'Restore')}</button>`}</td></tr>`).join('');
    const rC = C.map(x => `<tr><td><b>${esc(x.nameAr || dn(x))}</b></td><td>${sk(x.skill)}</td><td>${esc(lbl(COMP_STATUS, x.skRmPrev))}</td><td>${tx('إزالة المهارة', 'Skill removed')}</td><td style="white-space:nowrap">${esc(x.skRmAt || '')}</td><td><span class="stat-l" style="font-size:12.5px">${tx('يعود بإضافة المهارة', 'Returns with the skill')}</span></td></tr>`).join('');
    const tb = (t, rows, h3) => `<div class="card" style="margin-top:12px"><h3 style="margin:0 0 10px">${t}</h3><div class="tbl-wrap"><table><thead><tr><th>${tx('الاسم', 'Name')}</th><th>${tx('المهارة', 'Skill')}</th><th>${h3}</th><th>${tx('السبب', 'Reason')}</th><th>${tx('التاريخ', 'Date')}</th><th></th></tr></thead><tbody>${rows || `<tr><td colspan="6" class="empty">—</td></tr>`}</tbody></table></div></div>`;
    return tb(tx('الخبراء المستبعدون', 'Excluded experts'), rE, tx('التصنيف قبل الاستبعاد', 'Class before')) + tb(tx('متسابقو المهارات المزالة', 'Competitors of removed skills'), rC, tx('الحالة قبل الأرشفة', 'Status before'));
  };

  function panel(d) {
    const n = d.n, X = curExpert(n), p = flowGet(`xprof__${n}`, null) || {}, org = p.org || (X.e && (X.e.institution || X.e.org)) || '';
    const E = Store.list('experts').filter(e => e.skill === n), cur = E.filter(e => NOM.includes(e.status || '') || e.status === 'reserve');
    /* round 60: three classes — رئيسي (approved), ثانوي (full), إضافي — and the new requests; every name opens the expert file */
    const secL = E.filter(e => xfCls(e) === 'sec'), addL = E.filter(e => xfCls(e) === 'add'), reqL = E.filter(e => xfCls(e) === 'req');
    const sc = d.score; if (ACAD_PAGES[n]) acadLoad(n);
    const A = ACD[n] || {}, now = Date.now(), up = (A.S || []).filter(s => s.t + (s.m || 60) * 6e4 >= now).slice(0, 3);
    const lastAt = LOG.by[n], away = lastAt ? Math.max(0, Math.floor((now - new Date(lastAt).getTime()) / 864e5)) : null;
    const ic = (path) => `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" style="color:var(--muted);flex:none">${path}</svg>`;
    const expCard = `<div class="ex-c"><b>${tx('الخبير الرئيسي', 'Main expert')}</b>${X.name ? `${X.e && isAdminView() ? `<button type="button" class="ex-it" style="font-size:16px;font-weight:700" onclick="xfOpen('${X.e.id}')"><span>${esc(X.name)}</span><span class="ex-chip ex-ok">${tx('ملف الخبير', 'Expert file')}</span></button>` : `<span style="font-size:16px;font-weight:700">${esc(X.name)}</span>`}
      <div style="display:flex;flex-direction:column;gap:6px;font-size:14px">${X.phone ? `<span style="display:flex;gap:8px;align-items:center">${ic('<path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2"></path>')}<span dir="ltr">${esc(X.phone)}</span></span>` : ''}${X.email ? `<span style="display:flex;gap:8px;align-items:center;min-width:0">${ic('<rect x="3" y="5" width="18" height="14" rx="2"></rect><path d="M3 7l9 6 9-6"></path>')}<span dir="ltr" style="overflow:hidden;text-overflow:ellipsis">${esc(X.email)}</span></span>` : ''}${org ? `<span style="display:flex;gap:8px;align-items:center">${ic('<path d="M4 21V7l8-4 8 4v14"></path><path d="M9 21v-6h6v6"></path>')}<span>${esc(org)}</span></span>` : ''}</div>`
      : `<span class="ex-chip ex-no">${tx('بلا خبير', 'No expert')}</span>`}
      ${isAdminView() ? `<div style="display:flex;gap:14px;margin-top:auto"><button type="button" class="ex-lnk" onclick="expChange('${n}')">${X.name ? tx('تغيير الخبير', 'Change expert') : tx('تعيين خبير', 'Assign expert')}</button>${X.e ? `<button type="button" class="ex-lnk" onclick="openExpertProfile('${X.e.id}')">${tx('السجل', 'Record')}</button>` : ''}</div>` : ''}</div>`;
    const xfItem = (e, chip, cls) => `<div style="display:flex;gap:6px;align-items:center"><button type="button" class="ex-it" style="flex:1" onclick="${isAdminView() ? `xfOpen('${e.id}')` : `openExpertProfile('${e.id}')`}"><span>${esc(e.nameAr || dn(e))}</span><span class="ex-chip ${cls}">${chip}</span></button>${isAdminView() ? `<button type="button" class="btn sec sm" title="${tx('استبعاد من المهارة', 'Exclude from the skill')}" aria-label="${tx('استبعاد من المهارة', 'Exclude from the skill')}" style="color:var(--red);padding:4px 10px" onclick="xfExc('${e.id}')">×</button>` : ''}</div>`;
    const xfGrp = (t, L, chip, cls) => `<div style="display:flex;flex-direction:column;gap:6px"><span class="stat-l" style="font-size:12.5px;font-weight:700">${t}</span>${L.length ? L.map(e => xfItem(e, typeof chip === 'function' ? chip(e) : chip, cls)).join('') : `<span class="stat-l" style="font-size:13px">${tx('لا يوجد', 'None')}</span>`}</div>`;
    const extraCard = `<div class="ex-c"><b>${tx('خبراء المهارة', 'Skill experts')}</b>
      ${xfGrp(tx('الخبراء الثانويون', 'Secondary experts'), secL, e => e.eq ? tx('ثانوي · التجهيزات', 'Secondary · equipment') : tx('ثانوي', 'Secondary'), 'ex-ok')}
      ${xfGrp(tx('الخبراء الإضافيون', 'Additional experts'), addL, tx('إضافي', 'Additional'), 'ex-mut')}
      ${reqL.length ? `<div style="display:flex;flex-direction:column;gap:6px"><span class="stat-l" style="font-size:12.5px;font-weight:700">${tx('طلبات جديدة', 'New requests')}</span>${reqL.map(e => { const on = state.exOpt === e.id; return `<div style="display:flex;flex-direction:column;gap:6px"><div style="display:flex;gap:6px;align-items:center"><button type="button" class="ex-it" style="flex:1" aria-expanded="${on}" onclick="exOpt('${e.id}')"><span>${esc(e.nameAr || dn(e))}</span><span class="ex-chip ex-new">${tx('طلب جديد', 'New request')}</span></button>${isAdminView() ? `<button type="button" class="btn sec sm" title="${tx('رفض الطلب', 'Reject the request')}" aria-label="${tx('رفض الطلب', 'Reject the request')}" style="color:var(--red);padding:4px 10px" onclick="exReject('${e.id}')">×</button>` : ''}</div>${on ? actBtns(e) : ''}</div>`; }).join('')}</div>` : ''}
      ${isAdminView() ? `<button type="button" class="ex-lnk" style="margin-top:auto;align-self:flex-start" onclick="xfNew('${n}')">${tx('إضافة خبير للمهارة', 'Add an expert to the skill')}</button>` : ''}</div>`;
    const kpiCard = `<div class="ex-c"><b>${tx('تقييم الخبير', 'Expert rating')}</b><span style="font-size:32px;font-weight:700;line-height:1.1;color:${sc && sc.total != null ? col(sc.total) : 'var(--muted)'}">${sc && sc.total != null ? `<a href="${ACAD_PAGES[n]}#eval-x" style="color:inherit;text-decoration:none">${sc.total}%</a>` : '—'}</span>
      ${sc ? `<div style="display:flex;flex-direction:column;gap:7px">${sc.I.map(k => `<div class="ex-kp"><span>${k.t}</span><i${k.raw != null ? ' style="visibility:hidden"' : ''}>${k.v != null ? `<i style="width:${k.v}%;background:${col(k.v)}"></i>` : ''}</i><b style="text-align:end">${k.txt != null ? `<bdi dir="ltr" style="white-space:nowrap">${k.txt}</bdi>` : k.raw != null ? esc(k.raw) : k.v != null ? k.v + '%' : '—'}</b></div>`).join('')}</div>` : ''}</div>`;
    const meetCard = `<div class="ex-c w2"><div style="display:flex;justify-content:space-between;align-items:baseline;gap:8px;flex-wrap:wrap"><b style="font-size:14px;color:var(--muted)">${tx('اللقاءات القادمة', 'Upcoming meetings')}</b><span style="display:flex;gap:14px">${ACAD_PAGES[n] ? `<button type="button" class="ex-lnk" onclick="exMeets('${n}')">${tx('جدول اللقاءات', 'Meetings')} (${(A.S || []).length})</button><a class="ex-lnk" href="${ACAD_PAGES[n]}#acad">${tx('أكاديمية المهارة', 'Skill academy')}</a>` : ''}</span></div>
      ${!ACAD_PAGES[n] ? `<span class="stat-l" style="font-size:14px">${tx('لا توجد لقاءات مجدولة', 'No meetings scheduled')}</span>` : A.busy && !A.S ? `<span class="stat-l">…</span>` : up.length ? up.map((s, i) => { const q = dParts(s.t); return `<div class="ex-mt"><div class="d"><b>${q.dd}</b><span class="stat-l" style="font-size:11px">${esc(q.mo)}</span></div><div style="display:flex;flex-direction:column;gap:2px;min-width:0"><span style="font-size:14px;font-weight:600">${s.onsite ? tx('لقاء حضوري', 'On-site meeting') : tx('لقاء عن بُعد', 'Remote meeting')}${s.who ? ' · ' + esc(s.who) : ''}</span><span class="stat-l" style="font-size:12.5px">${esc(q.day)} · ${esc(q.time)}</span></div>${s.link ? `<a class="btn sm${i ? ' sec' : ''}" href="${esc(s.link)}" target="_blank" rel="noopener">${i ? tx('الرابط', 'Link') : tx('دخول اللقاء', 'Join')}</a>` : '<span></span>'}</div>`; }).join('') : `<span class="stat-l" style="font-size:14px">${tx('لا توجد لقاءات مجدولة', 'No meetings scheduled')}</span>`}</div>`;
    const side = `<div class="ex-side"><a class="ex-mini" href="#portal-competitors" onclick="state.flowSkill='${n}';state.cpSel='${n}';state.cpStg=null"><b style="font-size:14px;color:var(--muted)">${tx('متسابقو الخبير المعتمدون', 'Approved competitors')}</b><span style="font-size:26px;font-weight:700;line-height:1.1">${d.appr}</span></a>
      <div class="ex-mini"><b style="font-size:14px;color:var(--muted)">${tx('آخر دخول', 'Last sign-in')}</b><span style="font-size:18px;font-weight:700">${lastAt ? new Date(lastAt).toLocaleDateString('en-CA', { timeZone: 'Asia/Riyadh' }) : '—'}</span>${!lastAt && X.name && LOG.at ? `<span style="font-size:13px;font-weight:600;color:var(--red)">${LOG.ac[n] ? tx('لم يدخل بعد', 'Never signed in') : tx('لا يوجد له حساب', 'No account')}</span>` : ''}${away != null ? `<span style="font-size:13px;font-weight:600;color:${away >= 14 ? 'var(--red)' : away >= 7 ? 'var(--amber)' : 'var(--muted)'}">${daysWord(away)}</span>` : ''}</div></div>`;
    return `<div class="ex-pnl" id="ex-det">${expCard}${extraCard}${kpiCard}${meetCard}${side}</div>`;
  }

  pExperts = function () {
    try { sendLogLoad(); } catch (e) {} loginLoad();
    const C = Store.list('competitors'), E = Store.list('experts');
    const D = (window.grSkList ? grSkList() : allSk()).slice().sort((a, b) => a.n.localeCompare(b.n)).map(s => { const L = C.filter(c => c.skill === s.n); let TL = null; try { TL = trListDoc(s.n); } catch (e) {} const appr = TL && Array.isArray(TL.ids) ? TL.ids.filter(id => { const c = Store.get('competitors', id); return c && activeC(c); }).length : L.filter(c => activeC(c) && c.stage === 'qualified').length; return { s, n: s.n, ok: isApproved(s.n), appr, active: L.filter(activeC).length, req: E.filter(e => e.skill === s.n && NOM.includes(e.status || '')).length, score: expScore(s.n) }; });
    const reqs = E.filter(e => NOM.includes(e.status || '')).sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
    const scored = D.filter(d => d.score && d.score.total != null).map(d => ({ n: d.n, s: d.s, v: d.score.total, name: curExpert(d.n).name })).sort((a, b) => b.v - a.v);
    const avg = scored.length ? Math.round(scored.reduce((a, x) => a + x.v, 0) / scored.length) : null;
    const okN = D.filter(d => d.ok).length, X = state.exX || null;
    const kpi = `<div class="ex-k">
      <div class="card"><span class="stat-l">${tx('مهارات لها خبير معتمد', 'Skills with an approved expert')}</span><span class="stat">${okN} <span class="stat-l" style="font-size:16px">/ ${D.length}</span></span></div>
      <div class="card${X === 'req' ? ' on-a' : ''}"><span class="stat-l">${tx('طلبات خبراء جديدة', 'New expert requests')}</span><span class="stat" style="color:var(--amber)">${reqs.length}</span>${reqs.length ? `<button type="button" class="ex-lnk" style="margin-top:auto;align-self:flex-start" aria-expanded="${X === 'req'}" onclick="exX('req')">${X === 'req' ? tx('إخفاء الطلبات', 'Hide requests') : tx('استعراض الطلبات', 'Review requests')}</button>` : ''}</div>
      <div class="card${X === 'top' || X === 'low' ? ' on' : ''}"><span class="stat-l">${tx('متوسط أداء الخبراء', 'Average expert rating')}</span><span class="stat" style="color:${avg != null ? col(avg) : 'var(--muted)'}">${avg != null ? avg + '%' : '—'}</span>${sesTop()}${scored.length ? `<div style="display:flex;gap:16px;margin-top:auto"><button type="button" class="ex-lnk" style="${X === 'top' ? 'color:var(--ok)' : ''}" aria-expanded="${X === 'top'}" onclick="exX('top')">${tx('الأعلى أداءً', 'Highest')}</button><button type="button" class="ex-lnk" style="${X === 'low' ? 'color:var(--red)' : ''}" aria-expanded="${X === 'low'}" onclick="exX('low')">${tx('الأقل أداءً', 'Lowest')}</button></div>` : ''}</div></div>`;
    let drop = '';
    if (X === 'req' && reqs.length) drop = `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px;color:var(--amber)">${tx('طلبات الخبراء الجديدة', 'New expert requests')}</h3><div class="tbl-wrap" style="overflow-x:auto"><table class="bq-tbl" style="width:100%;min-width:720px"><thead><tr><th>${tx('المهارة', 'Skill')}</th><th>${tx('الاسم', 'Name')}</th><th>${tx('المدينة', 'City')}</th><th>${tx('تاريخ الطلب', 'Date')}</th><th>${tx('السيرة الذاتية', 'CV')}</th><th>${tx('القرار', 'Decision')}</th></tr></thead><tbody>${reqs.map(e => `<tr><td>${esc(e.skill || '—')} ${e.skill ? skCell(skill(e.skill)) : ''}</td><td><b>${esc(e.nameAr || dn(e))}</b></td><td class="stat-l">${esc(e.city || '—')}</td><td class="stat-l" style="white-space:nowrap">${esc(String(e.createdAt || '').slice(0, 10) || '—')}</td><td>${cvLink(e)}</td><td>${actBtns(e)}</td></tr>`).join('')}</tbody></table></div></div>`;
    if ((X === 'top' || X === 'low') && scored.length) { const L = X === 'top' ? scored.slice(0, 5) : scored.slice(-5).reverse(); drop = `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px;color:${X === 'top' ? 'var(--ok)' : 'var(--red)'}">${X === 'top' ? tx('الأعلى أداءً', 'Highest rated') : tx('الأقل أداءً', 'Lowest rated')}</h3><div class="tbl-wrap"><table class="bq-tbl" style="width:100%"><thead><tr><th>${tx('الخبير', 'Expert')}</th><th>${tx('المهارة', 'Skill')}</th></tr></thead><tbody>${L.map(x => `<tr><td><b>${esc(x.name || '—')}</b></td><td>${x.n} ${skCell(x.s)}</td></tr>`).join('')}</tbody></table></div></div>`; }
    const secs = SECO.concat([...new Set(D.map(d => d.s.sec))].filter(k => !SECO.includes(k))).map(k => { const L = D.filter(d => (d.s.sec || '') === k || (k === 'other' && !d.s.sec)); if (!L.length) return '';
      return `<section class="ex-sec"><div class="ex-sh"><h3>${esc(secN(k))}</h3><span class="stat-l">${L.length} ${tx('مهارة', 'skills')} · ${tx('بخبير معتمد', 'with approved expert')} ${L.filter(d => d.ok).length}</span></div>${L.map(d => { const on = state.exSel === d.n, X2 = d.ok ? curExpert(d.n).name : ''; const t = d.score && d.score.total;
        return `<div><button type="button" class="ex-row${on ? ' on' : ''}" aria-expanded="${on}" aria-controls="ex-det" onclick="exSel('${d.n}')"><span class="ex-cd">${d.n}</span><span style="font-size:15px;font-weight:600">${skCell(d.s)}</span><span class="h1">${d.ok ? `<span style="font-size:14px">${esc(X2 || tx('خبير معتمد', 'Approved expert'))}</span>` : `<span class="ex-chip ex-no">${tx('بلا خبير', 'No expert')}</span>`}</span><span style="font-size:14px;font-weight:700;color:${t != null ? col(t) : 'var(--muted)'}${t != null ? ';cursor:pointer' : ''}"${t != null ? ` role="link" onclick="exEvalGo('${d.n}',event)"` : ''}>${t != null ? t + '%' : '—'}</span><span class="stat-l h1" style="font-size:14px">${d.active} ${tx('مستمر', 'active')}</span><span style="justify-self:end">${d.req ? `<span class="ex-chip ex-new">${tx('طلبات', 'Requests')} ${d.req}</span>` : ''}</span></button>${on ? panel(d) : ''}</div>`; }).join('')}</section>`; }).join('');
    return `<div class="ph"><div><h2>${tx('الخبراء', 'Experts')}</h2></div>${isAdminView() && ROLE.admin ? `<button class="btn sec" onclick="skMgr()">${tx('إدارة المهارات', 'Manage skills')}</button>` : ''}</div>` + `<div class="ex">${kpi}${drop}${secs}</div>`;
  };

  /* ---------- القائمة: إزالة «التدريب والتقييم»، وتحويل روابطها القديمة ---------- */
  if (typeof PORTAL !== 'undefined') { const i = PORTAL.findIndex(x => x[0] === 'training'); if (i >= 0) PORTAL.splice(i, 1); }
  const _ppEx = pagePortal; pagePortal = function (sub) { if (sub === 'training' && ROLE.admin && !state.asExpert) sub = 'experts'; return _ppEx(sub); };

  /* ---------- صندوق الاعتمادات: طلبات الخبراء بحالتها الفعلية («مرشح»)، ودون البرامج والتقييم النهائي ---------- */
  if (typeof admInbox === 'function') {
    const _ai = admInbox;
    admInbox = function () {
      const out = _ai().filter(x => !/training|experts:'req'/.test(x.go || ''));
      Store.list('experts').filter(e => NOM.includes(e.status || '')).forEach(e => out.push({ at: e.createdAt || e.updatedAt, n: e.skill || '', t: tx(`طلب خبير جديد: ${e.nameAr || ''}`, 'New expert request'), go: `state.exX='req';location.hash='#portal-experts'` }));
      return out.sort((a, b) => String(a.at || '9').localeCompare(String(b.at || '9')));
    };
  }

  /* ---------- نموذج تعديل الخبير: الاعتماد يتم من المسار الرسمي فقط (يُنزل السابق ويحدّث ملف المهارة) ---------- */
  openExpert = function (id) {
    const e = id ? Store.get('experts', id) : {}; const ST = EXP_STATUS.filter(s => (s[0] !== 'approved' || e.status === 'approved') && (!['inactive', 'former'].includes(s[0]) || e.status === s[0]));   /* round 61: exclusion goes through the expert file */
    modal(id ? tx('تعديل بيانات الخبير', 'Edit expert') : tx('إضافة خبير', 'Add expert'), `<form id="m-exp" onsubmit="return submitExp(event,false,${id ? `'${id}'` : 'null'})">${expFields(e)}
      ${id ? `<div class="form" style="margin-top:14px">${fld(tx('الحالة', 'Status'), `<select name="status">${opt(ST, e.status)}</select>`)}</div>` : ''}
      <div style="margin-top:16px;display:flex;gap:8px"><button class="btn" type="submit">${tx('حفظ', 'Save')}</button><button class="btn sec" type="button" onclick="closeModal()">${tx('إلغاء', 'Cancel')}</button></div></form>`);
  };

  /* ---------- نافذة بيانات الخبير: المدينة والسيرة الذاتية ---------- */
  if (typeof openExpertProfile === 'function') {
    const _oep = openExpertProfile;
    openExpertProfile = function (id) {
      _oep(id); const e = Store.get('experts', id); const L = document.querySelectorAll('dl.kv'); const dl = L[L.length - 1]; if (!e || !dl) return;
      dl.insertAdjacentHTML('beforeend', `${e.city ? `<dt>${tx('المدينة', 'City')}</dt><dd>${esc(e.city)}</dd>` : ''}<dt>${tx('السيرة الذاتية', 'CV')}</dt><dd>${cvLink(e)}</dd>`);
    };
  }

  /* ---------- إتاحة بيانات الجواز: في بطاقة المتسابق ---------- */
  if (typeof xProfile === 'function' && typeof cppToggle === 'function') {
    const _xp = xProfile;
    xProfile = function (c, ro) {
      const h = _xp(c, ro); if (!c || !isAdminView() || ro) return h; const on = cpPassOn(c.id);
      return h + `<div class="card" style="margin-top:16px;display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;text-align:start"><div><b>${tx('بيانات الجواز', 'Passport details')}</b><div class="stat-l">${on ? tx('متاحة للمتسابق في «بياناتي».', 'Enabled in the competitor’s details.') : tx('غير متاحة للمتسابق.', 'Not enabled.')}</div></div><button class="btn ${on ? 'sec' : ''}" onclick="cppToggle('${c.id}',${!on})">${on ? tx('إيقاف', 'Disable') : tx('إتاحة', 'Enable')}</button></div>`;
    };
  }

  /* ---------- الإعدادات: ربط Google Drive ---------- */
  if (typeof ADM_PAGES === 'object' && ADM_PAGES.settings) {
    const _set = ADM_PAGES.settings;
    ADM_PAGES.settings = function () {
      let h = _set(); const cur = (state.admTab || {}).settings || 'reg';
      if (cur === 'roles' && typeof window.ssDriveBar === 'function') h += `<div class="card" style="margin-top:16px;text-align:start"><h3>Google Drive</h3>${window.ssDriveBar()}</div>`;
      return h;
    };
  }
})();
