/* شاشة «الخبراء» الجديدة للممثل الفني والممثل الرسمي، وإزالة «التدريب والتقييم» — 7 ديسمبر 2026
   - صفحة واحدة: المؤشرات (المعتمدون، الطلبات الجديدة مع جدول قرار سريع، متوسط الأداء مع الأعلى والأقل)،
     ثم المجالات الستة ومهاراتها، والضغط على المهارة يفتح لوحتها.
   - تحل محل التبويبات السبعة القديمة (تقييم المهارات، الإضافيون، ملفات الخبراء، المعتمدون، طلبات جديدة، المهام، متابعة الأداء).
   - «التدريب والتقييم» تُزال من القائمة: إتاحة الجواز في بطاقة المتسابق، ومواعيد التدريب الذاتي في الإعدادات › إعدادات التدريب.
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
@media (max-width:900px){.ex-pnl{grid-template-columns:1fr}.ex-c.w2{grid-column:auto}.ex-row{grid-template-columns:48px minmax(0,1fr) 56px auto;gap:8px;padding:12px 14px}.ex-row .h1{display:none}}`;
    document.head.appendChild(st);
  })();

  const NOM = ['nominated', 'review', 'pending', 'new'];
  const OLD = ['former', 'inactive', 'withdrawn', 'rejected'];
  const SECO = ['ict', 'mfg', 'con', 'svc', 'art', 'trn'];
  const ACAD_PAGES = { '05': '/academy.html', '17': '/academy-17.html', '39': '/academy-39.html', '58': '/academy-58.html' };
  const skN = s => tx(s.ar, s.en);
  const secN = k => (SECTORS[k] ? tx(SECTORS[k].ar, SECTORS[k].en) : tx('أخرى', 'Other'));
  const col = v => v >= 85 ? 'var(--ok)' : v >= 70 ? 'var(--amber)' : 'var(--red)';
  const isApproved = n => Store.list('experts').some(e => e.skill === n && e.status === 'approved') || !!flowGet(`xprof__${n}`, null);
  const daysWord = d => d === 0 ? tx('اليوم', 'today') : d === 1 ? tx('منذ يوم', '1 day ago') : d === 2 ? tx('منذ يومين', '2 days ago') : tx(`منذ ${d} ${d <= 10 ? 'أيام' : 'يوماً'}`, `${d} days ago`);

  /* ---------- تقييم الخبير: خمسة مؤشرات بأوزان، ويُستبعد المؤشر الذي لا بيانات كافية له ---------- */
  const frac = v => { const m = String(v || '').match(/(\d+)\s*\/\s*(\d+)/); return m ? [+m[1], +m[2]] : null; };
  /* الجولة 37: تقييم الخبير من الأكاديمية (مصدر واحد)، ومرحلة التصفيات أرقام للمتابعة لا تدخل في التقييم */
  const ASK = { at: 0, busy: false, m: {} };
  function askLoad() {
    if (ASK.busy || Date.now() - ASK.at < 60000 || typeof window.SS_RPC !== 'function') return; ASK.busy = true;
    window.SS_RPC('acad_skill_get', {}).then(r => { ASK.busy = false; ASK.at = Date.now(); const m = {}; (r && !r.error && Array.isArray(r.data) ? r.data : []).forEach(x => { m[x.skill] = x; }); const ch = JSON.stringify(m) !== JSON.stringify(ASK.m); ASK.m = m; if (ch) render(); }).catch(() => { ASK.busy = false; });
  }
  window.acadSkillOf = n => { askLoad(); return ASK.m[n] || null; };
  const pc0 = v => v == null ? null : Math.round(+v);
  /* الجولة 39: منظومة القياس المعتمدة. الخبير لا يرى تقييمه؛ يظهر للممثلين ومن تُمنح له شاشة الخبراء */
  const fracN = str => { const m = String(str || '').match(/(\d+)\s*\/\s*(\d+)/); return m && +m[2] ? { v: +m[1] / +m[2] * 100, raw: `${m[1]}/${m[2]}` } : null; };
  function tasksOnTime(n) {
    if (typeof xtForSkill !== 'function') return null;
    const due = xtForSkill(n).filter(t => t.due && t.due <= todayISO()); if (!due.length) return null;
    const d = Store.get('flow', `xtdone__${n}`) || {};
    const ok = due.filter(t => t.auto ? xtAutoDone(n, t.auto) : (d[t.id] && String(d[t.id]).slice(0, 10) <= t.due)).length;
    return { v: ok / due.length * 100, raw: `${ok}/${due.length}` };
  }
  function filesOnTime(n) {
    if (typeof filesList !== 'function') return null; const now = Date.now(), W = 7 * 864e5; let tot = 0, ok = 0;
    filesList().filter(f => f.date && fileAud(f, 'exp', n)).forEach(f => { const sent = new Date(f.date).getTime(); if (!sent) return; const r = fileReads(f.id)['exp:' + n], rt = r ? new Date(r).getTime() : null;
      if (rt != null) { tot++; if (rt - sent <= W) ok++; } else if (now - sent > W) tot++; });
    return tot ? { v: ok / tot * 100, raw: `${ok}/${tot}` } : null;
  }
  /* الأكثر عقداً للقاءات: للمتابعة فقط، لا يدخل في الدرجة */
  function sesTop() {
    const L = allSk().map(s => { const S = window.acadSkillOf(s.n); return S && +S.ses_n > 0 ? [s.n, +S.ses_n] : null; }).filter(Boolean).sort((a, b) => b[1] - a[1]).slice(0, 3);
    if (!L.length) return '';
    return `<div class="stat-l" style="margin-top:6px">${tx('الأكثر عقداً للقاءات', 'Most sessions held')}: ${L.map(([n, c]) => { const e = typeof curExpert === 'function' ? curExpert(n) : null; return `<b>${esc(e && e.nameAr ? String(e.nameAr).split(' ').slice(0, 2).join(' ') : n)}</b> <span class="num">${c}</span>`; }).join(' · ')}</div>`;
  }
  function expScore(n) {
    if (!isApproved(n)) return null;
    const S = window.acadSkillOf(n), I = [], T = tasksOnTime(n), F = filesOnTime(n);
    if (S && S.exp_idx != null) {
      I.push({ t: tx('التصحيح خلال 5 أيام', 'Marked within 5 days'), w: 30, v: pc0(S.on_v) });
      I.push({ t: tx('جودة التغذية الراجعة', 'Feedback quality'), w: 20, v: pc0(S.fb_v) });
      I.push({ t: tx('لقاءات المراجعة', 'Review sessions') + (S.ses_req ? ` (${S.ses_n || 0}/${S.ses_req})` : ''), w: 20, v: pc0(S.rv_v) });
    } else {
      let k = null; try { k = skKpi(n); } catch (e) {}
      const g = key => k ? (k.E.find(x => x.k === key) || {}) : {};
      const L = fracN(g('lead').v), H = fracN(g('held').v), gd = String(g('grade').v || '').match(/(\d+)/);
      const gv = gd ? (+gd[1] <= 3 ? 100 : +gd[1] <= 7 ? 70 : 40) : null;
      I.push({ t: tx('إرسال الدعوات في موعدها', 'Invitations on time') + (L ? ` (${L.raw})` : ''), w: 30, v: L ? pc0(L.v) : null });
      I.push({ t: tx('ورش التصفيات المنعقدة', 'Selection workshops held') + (H ? ` (${H.raw})` : ''), w: 20, v: H ? pc0(H.v) : null });
      I.push({ t: tx('سرعة رصد الدرجات', 'Scoring speed') + (gd ? ` (${gd[1]} ${tx('يوم', 'd')})` : ''), w: 20, v: gv });
    }
    I.push({ t: tx('المهام في موعدها', 'Tasks on time') + (T ? ` (${T.raw})` : ''), w: 20, v: T ? pc0(T.v) : null });
    I.push({ t: tx('الاطلاع على الملفات خلال 7 أيام', 'Files read within 7 days') + (F ? ` (${F.raw})` : ''), w: 10, v: F ? pc0(F.v) : null });
    const has = I.filter(x => x.v != null), tw = has.reduce((a, x) => a + x.w, 0);
    let total = tw >= 50 ? Math.round(has.reduce((a, x) => a + x.w * x.v, 0) / tw) : null;
    if (S && +S.overdue > 0) { I.push({ t: tx('تسليمات تنتظر التصحيح أكثر من 7 أيام', 'Submissions waiting over 7 days'), raw: String(S.overdue) }); if (total != null) total = Math.min(total, 79); }
    return { total, I };
  }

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
    if (NOM.includes(e.status || '')) return [[tx('اعتماد خبيراً رئيسياً', 'Set as main expert'), `xaPromote('${e.id}')`, ''], [tx('قبول خبيراً إضافياً', 'Accept as additional expert'), `xaAccount('${e.id}')`, 'sec'], [tx('عرض الطلب', 'View request'), `openExpertProfile('${e.id}')`, 'sec'], [tx('رفض', 'Reject'), `exReject('${e.id}')`, 'sec red']];
    return [[tx('ربط المتسابقين', 'Link competitors'), `xaLink('${e.id}')`, 'sec'], [tx('ترقية إلى معتمد', 'Approve'), `xaPromote('${e.id}')`, 'sec'], [tx('عرض', 'View'), `openExpertProfile('${e.id}')`, 'sec'], [tx('إيقاف', 'Deactivate'), `exStop('${e.id}')`, 'sec red']];
  }
  const actBtns = e => `<div class="ex-acts">${actsFor(e).map(a => `<button type="button" class="btn sm ${a[2].replace('red', '')}"${a[2].includes('red') ? ' style="color:var(--red)"' : ''} onclick="${a[1]}">${a[0]}</button>`).join('')}</div>`;

  function panel(d) {
    const n = d.n, X = curExpert(n), p = flowGet(`xprof__${n}`, null) || {}, org = p.org || (X.e && (X.e.institution || X.e.org)) || '';
    const E = Store.list('experts').filter(e => e.skill === n), cur = E.filter(e => NOM.includes(e.status || '') || e.status === 'reserve');
    const sc = d.score; if (ACAD_PAGES[n]) acadLoad(n);
    const A = ACD[n] || {}, now = Date.now(), up = (A.S || []).filter(s => s.t + (s.m || 60) * 6e4 >= now).slice(0, 3);
    const lastAt = LOG.by[n], away = lastAt ? Math.max(0, Math.floor((now - new Date(lastAt).getTime()) / 864e5)) : null;
    const ic = (path) => `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" style="color:var(--muted);flex:none">${path}</svg>`;
    const expCard = `<div class="ex-c"><b>${tx('الخبير المعتمد', 'Approved expert')}</b>${X.name ? `<span style="font-size:16px;font-weight:700">${esc(X.name)}</span>
      <div style="display:flex;flex-direction:column;gap:6px;font-size:14px">${X.phone ? `<span style="display:flex;gap:8px;align-items:center">${ic('<path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2"></path>')}<span dir="ltr">${esc(X.phone)}</span></span>` : ''}${X.email ? `<span style="display:flex;gap:8px;align-items:center;min-width:0">${ic('<rect x="3" y="5" width="18" height="14" rx="2"></rect><path d="M3 7l9 6 9-6"></path>')}<span dir="ltr" style="overflow:hidden;text-overflow:ellipsis">${esc(X.email)}</span></span>` : ''}${org ? `<span style="display:flex;gap:8px;align-items:center">${ic('<path d="M4 21V7l8-4 8 4v14"></path><path d="M9 21v-6h6v6"></path>')}<span>${esc(org)}</span></span>` : ''}</div>`
      : `<span class="ex-chip ex-no">${tx('بلا خبير', 'No expert')}</span>`}
      ${isAdminView() ? `<div style="display:flex;gap:14px;margin-top:auto"><button type="button" class="ex-lnk" onclick="expChange('${n}')">${X.name ? tx('تغيير الخبير', 'Change expert') : tx('تعيين خبير', 'Assign expert')}</button>${X.e ? `<button type="button" class="ex-lnk" onclick="openExpertProfile('${X.e.id}')">${tx('السجل', 'Record')}</button>` : ''}</div>` : ''}</div>`;
    const extraCard = `<div class="ex-c"><b>${tx('الخبراء الإضافيون والمرشحون', 'Additional experts and nominees')}</b>${cur.length ? cur.map(e => { const on = state.exOpt === e.id; return `<div style="display:flex;flex-direction:column;gap:6px"><button type="button" class="ex-it" aria-expanded="${on}" onclick="exOpt('${e.id}')"><span>${esc(e.nameAr || dn(e))}</span><span class="ex-chip ${NOM.includes(e.status || '') ? 'ex-new' : 'ex-ok'}">${NOM.includes(e.status || '') ? tx('طلب جديد', 'New request') : tx('خبير إضافي', 'Additional')}</span></button>${on ? actBtns(e) : ''}</div>`; }).join('') : `<span class="stat-l" style="font-size:14px">${tx('لا يوجد', 'None')}</span>`}
</div>`;
    const kpiCard = `<div class="ex-c"><b>${tx('تقييم الخبير', 'Expert rating')}</b><span style="font-size:32px;font-weight:700;line-height:1.1;color:${sc && sc.total != null ? col(sc.total) : 'var(--muted)'}">${sc && sc.total != null ? sc.total + '%' : '—'}</span>
      ${sc ? `<div style="display:flex;flex-direction:column;gap:7px">${sc.I.map(k => `<div class="ex-kp"><span>${k.t}</span><i${k.raw != null ? ' style="visibility:hidden"' : ''}>${k.v != null ? `<i style="width:${k.v}%;background:${col(k.v)}"></i>` : ''}</i><b style="text-align:end">${k.raw != null ? esc(k.raw) : k.v != null ? k.v + '%' : '—'}</b></div>`).join('')}</div>` : ''}</div>`;
    const meetCard = `<div class="ex-c w2"><div style="display:flex;justify-content:space-between;align-items:baseline;gap:8px;flex-wrap:wrap"><b style="font-size:14px;color:var(--muted)">${tx('اللقاءات القادمة', 'Upcoming meetings')}</b><span style="display:flex;gap:14px">${ACAD_PAGES[n] ? `<button type="button" class="ex-lnk" onclick="exMeets('${n}')">${tx('جدول اللقاءات', 'Meetings')} (${(A.S || []).length})</button><a class="ex-lnk" href="${ACAD_PAGES[n]}#acad">${tx('أكاديمية المهارة', 'Skill academy')}</a>` : ''}</span></div>
      ${!ACAD_PAGES[n] ? `<span class="stat-l" style="font-size:14px">${tx('لا توجد أكاديمية لهذه المهارة بعد.', 'No academy for this skill yet.')}</span>` : A.busy && !A.S ? `<span class="stat-l">…</span>` : up.length ? up.map((s, i) => { const q = dParts(s.t); return `<div class="ex-mt"><div class="d"><b>${q.dd}</b><span class="stat-l" style="font-size:11px">${esc(q.mo)}</span></div><div style="display:flex;flex-direction:column;gap:2px;min-width:0"><span style="font-size:14px;font-weight:600">${s.onsite ? tx('لقاء حضوري', 'On-site meeting') : tx('لقاء عن بُعد', 'Remote meeting')}${s.who ? ' · ' + esc(s.who) : ''}</span><span class="stat-l" style="font-size:12.5px">${esc(q.day)} · ${esc(q.time)}</span></div>${s.link ? `<a class="btn sm${i ? ' sec' : ''}" href="${esc(s.link)}" target="_blank" rel="noopener">${i ? tx('الرابط', 'Link') : tx('دخول اللقاء', 'Join')}</a>` : '<span></span>'}</div>`; }).join('') : `<span class="stat-l" style="font-size:14px">${tx('لا توجد لقاءات مجدولة', 'No meetings scheduled')}</span>`}</div>`;
    const side = `<div class="ex-side"><a class="ex-mini" href="#portal-competitors" onclick="state.flowSkill='${n}';state.cpSel='${n}';state.cpStg=null"><b style="font-size:14px;color:var(--muted)">${tx('متسابقو الخبير المعتمدون', 'Approved competitors')}</b><span style="font-size:26px;font-weight:700;line-height:1.1">${d.appr}</span></a>
      <div class="ex-mini"><b style="font-size:14px;color:var(--muted)">${tx('آخر دخول', 'Last sign-in')}</b><span style="font-size:18px;font-weight:700">${lastAt ? new Date(lastAt).toLocaleDateString('en-CA', { timeZone: 'Asia/Riyadh' }) : '—'}</span>${!lastAt && X.name && LOG.at ? `<span style="font-size:13px;font-weight:600;color:var(--red)">${LOG.ac[n] ? tx('لم يدخل بعد', 'Never signed in') : tx('لا يوجد له حساب', 'No account')}</span>` : ''}${away != null ? `<span style="font-size:13px;font-weight:600;color:${away >= 14 ? 'var(--red)' : away >= 7 ? 'var(--amber)' : 'var(--muted)'}">${daysWord(away)}</span>` : ''}</div></div>`;
    return `<div class="ex-pnl" id="ex-det">${expCard}${extraCard}${kpiCard}${meetCard}${side}</div>`;
  }

  pExperts = function () {
    try { sendLogLoad(); } catch (e) {} loginLoad();
    const C = Store.list('competitors'), E = Store.list('experts');
    const D = (window.grSkList ? grSkList() : allSk()).slice().sort((a, b) => a.n.localeCompare(b.n)).map(s => { const L = C.filter(c => c.skill === s.n); let TL = null; try { TL = trListDoc(s.n); } catch (e) {} const appr = TL && Array.isArray(TL.ids) ? TL.ids.length : L.filter(c => activeC(c) && c.stage === 'qualified').length; return { s, n: s.n, ok: isApproved(s.n), appr, active: L.filter(activeC).length, req: E.filter(e => e.skill === s.n && NOM.includes(e.status || '')).length, score: expScore(s.n) }; });
    const reqs = E.filter(e => NOM.includes(e.status || '')).sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
    const scored = D.filter(d => d.score && d.score.total != null).map(d => ({ n: d.n, s: d.s, v: d.score.total, name: curExpert(d.n).name })).sort((a, b) => b.v - a.v);
    const avg = scored.length ? Math.round(scored.reduce((a, x) => a + x.v, 0) / scored.length) : null;
    const okN = D.filter(d => d.ok).length, X = state.exX || null;
    const kpi = `<div class="ex-k">
      <div class="card"><span class="stat-l">${tx('مهارات لها خبير معتمد', 'Skills with an approved expert')}</span><span class="stat">${okN} <span class="stat-l" style="font-size:16px">/ ${D.length}</span></span></div>
      <div class="card${X === 'req' ? ' on-a' : ''}"><span class="stat-l">${tx('طلبات خبراء جديدة', 'New expert requests')}</span><span class="stat" style="color:var(--amber)">${reqs.length}</span>${reqs.length ? `<button type="button" class="ex-lnk" style="margin-top:auto;align-self:flex-start" aria-expanded="${X === 'req'}" onclick="exX('req')">${X === 'req' ? tx('إخفاء الطلبات', 'Hide requests') : tx('استعراض الطلبات', 'Review requests')}</button>` : ''}</div>
      <div class="card${X === 'top' || X === 'low' ? ' on' : ''}"><span class="stat-l">${tx('متوسط أداء الخبراء', 'Average expert rating')}</span><span class="stat" style="color:${avg != null ? col(avg) : 'var(--muted)'}">${avg != null ? avg + '%' : '—'}</span>${sesTop()}${scored.length ? `<div style="display:flex;gap:16px;margin-top:auto"><button type="button" class="ex-lnk" style="${X === 'top' ? 'color:var(--ok)' : ''}" aria-expanded="${X === 'top'}" onclick="exX('top')">${tx('الأعلى أداءً', 'Highest')}</button><button type="button" class="ex-lnk" style="${X === 'low' ? 'color:var(--red)' : ''}" aria-expanded="${X === 'low'}" onclick="exX('low')">${tx('الأقل أداءً', 'Lowest')}</button></div>` : ''}</div></div>`;
    let drop = '';
    if (X === 'req' && reqs.length) drop = `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px;color:var(--amber)">${tx('طلبات الخبراء الجديدة', 'New expert requests')}</h3><div class="tbl-wrap" style="overflow-x:auto"><table class="bq-tbl" style="width:100%;min-width:720px"><thead><tr><th>${tx('المهارة', 'Skill')}</th><th>${tx('الاسم', 'Name')}</th><th>${tx('المدينة', 'City')}</th><th>${tx('تاريخ الطلب', 'Date')}</th><th>${tx('السيرة الذاتية', 'CV')}</th><th>${tx('القرار', 'Decision')}</th></tr></thead><tbody>${reqs.map(e => `<tr><td>${esc(e.skill || '—')} ${e.skill ? esc(skN(skill(e.skill))) : ''}</td><td><b>${esc(e.nameAr || dn(e))}</b></td><td class="stat-l">${esc(e.city || '—')}</td><td class="stat-l" style="white-space:nowrap">${esc(String(e.createdAt || '').slice(0, 10) || '—')}</td><td>${cvLink(e)}</td><td>${actBtns(e)}</td></tr>`).join('')}</tbody></table></div></div>`;
    if ((X === 'top' || X === 'low') && scored.length) { const L = X === 'top' ? scored.slice(0, 5) : scored.slice(-5).reverse(); drop = `<div class="card" style="text-align:start"><h3 style="margin:0 0 10px;color:${X === 'top' ? 'var(--ok)' : 'var(--red)'}">${X === 'top' ? tx('الأعلى أداءً', 'Highest rated') : tx('الأقل أداءً', 'Lowest rated')}</h3><div class="tbl-wrap"><table class="bq-tbl" style="width:100%"><thead><tr><th>${tx('الخبير', 'Expert')}</th><th>${tx('المهارة', 'Skill')}</th></tr></thead><tbody>${L.map(x => `<tr><td><b>${esc(x.name || '—')}</b></td><td>${x.n} ${esc(skN(x.s))}</td></tr>`).join('')}</tbody></table></div></div>`; }
    const secs = SECO.concat([...new Set(D.map(d => d.s.sec))].filter(k => !SECO.includes(k))).map(k => { const L = D.filter(d => (d.s.sec || '') === k || (k === 'other' && !d.s.sec)); if (!L.length) return '';
      return `<section class="ex-sec"><div class="ex-sh"><h3>${esc(secN(k))}</h3><span class="stat-l">${L.length} ${tx('مهارة', 'skills')} · ${tx('بخبير معتمد', 'with approved expert')} ${L.filter(d => d.ok).length}</span></div>${L.map(d => { const on = state.exSel === d.n, X2 = d.ok ? curExpert(d.n).name : ''; const t = d.score && d.score.total;
        return `<div><button type="button" class="ex-row${on ? ' on' : ''}" aria-expanded="${on}" aria-controls="ex-det" onclick="exSel('${d.n}')"><span class="ex-cd">${d.n}</span><span style="font-size:15px;font-weight:600">${esc(skN(d.s))}</span><span class="h1">${d.ok ? `<span style="font-size:14px">${esc(X2 || tx('خبير معتمد', 'Approved expert'))}</span>` : `<span class="ex-chip ex-no">${tx('بلا خبير', 'No expert')}</span>`}</span><span style="font-size:14px;font-weight:700;color:${t != null ? col(t) : 'var(--muted)'}">${t != null ? t + '%' : '—'}</span><span class="stat-l h1" style="font-size:14px">${d.active} ${tx('متسابق', 'competitors')}</span><span style="justify-self:end">${d.req ? `<span class="ex-chip ex-new">${tx('طلبات', 'Requests')} ${d.req}</span>` : ''}</span></button>${on ? panel(d) : ''}</div>`; }).join('')}</section>`; }).join('');
    return admHead(tx('الخبراء', 'Experts'), '') + `<div class="ex">${kpi}${drop}${secs}</div>`;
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
    const e = id ? Store.get('experts', id) : {}; const ST = EXP_STATUS.filter(s => s[0] !== 'approved' || e.status === 'approved');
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

  /* ---------- الإعدادات: مواعيد التدريب الذاتي، وربط Google Drive ---------- */
  if (typeof ADM_PAGES === 'object' && ADM_PAGES.settings) {
    const _set = ADM_PAGES.settings;
    ADM_PAGES.settings = function () {
      let h = _set(); const cur = (state.admTab || {}).settings || 'reg';
      if (cur === 'train' && typeof spAdmin === 'function') { try { const s = spAdmin(), end = '</tbody></table></div></div>', i = s.indexOf(end); if (i > 0) h += `<div style="margin-top:16px">${s.slice(0, i + end.length)}</div>`; } catch (e) {} }
      if (cur === 'roles' && typeof window.ssDriveBar === 'function') h += `<div class="card" style="margin-top:16px;text-align:start"><h3>Google Drive</h3>${window.ssDriveBar()}</div>`;
      return h;
    };
  }
})();
