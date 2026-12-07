/* الرئيسية الجديدة للممثل الفني والممثل الرسمي والإدارة التنفيذية — 7 ديسمبر 2026
   الممثل الفني والرسمي: المؤشرات الأربعة، ومسار التصفيات، والتسجيل في المهارات، وصندوق الاعتمادات والتنبيهات.
   الإدارة التنفيذية (صلاحية «الرئيسية»): للاطلاع فقط، ثلاثة مؤشرات دون الطلبات والتنبيهات وأزرار الإجراءات. */
(function () {
  if (typeof pOverview !== 'function' || typeof SKILLS === 'undefined') return;

  (function () {
    const st = document.createElement('style');
    st.textContent = `:root{--ok:#1f7a4d;--ok-l:#e7f3ec;--off:#cfcdd9;--off-l:#f3f2f7}
.hm{display:flex;flex-direction:column;gap:16px}
.hm-k{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
.hm-k .card{display:flex;flex-direction:column;gap:8px;text-align:start}
.hm-k .card.on{border:2px solid var(--green)}.hm-k .card.on-r{border:2px solid var(--red)}
.hm-k .stat-l b{color:var(--ink)}
.hm-lnk{all:unset;cursor:pointer;align-self:flex-start;color:var(--green);font-size:13px;font-weight:600;text-decoration:underline;padding:4px 0}
.hm-lnk:focus-visible,.hm-sk:focus-visible,.hm-more:focus-visible{outline:2px solid var(--green);outline-offset:2px}
.hm-bar{height:8px;border-radius:99px;background:var(--green-l);overflow:hidden}.hm-bar i{display:block;height:100%;border-radius:99px;background:var(--green)}
.hm-h{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:baseline;gap:8px}.hm-h h3{margin:0}
.hm-path{display:flex;height:14px;border-radius:99px;overflow:hidden;background:var(--off-l);gap:2px;margin:14px 0}
.hm-st{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px}
.hm-st>div{border-radius:12px;padding:12px 14px;display:flex;flex-direction:column;gap:6px;background:var(--off-l);color:var(--muted);border:1px solid var(--line)}
.hm-st>div.cur{background:var(--ok-l);color:var(--ink);border-color:var(--ok)}
.hm-st span{font-size:13px;font-weight:600;line-height:1.5}.hm-st .cur span{color:var(--ok)}.hm-st b{font-size:24px;line-height:1.1}
.hm-g{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:10px}
.hm-sk{all:unset;box-sizing:border-box;cursor:pointer;background:#fff;border:1px solid var(--line);border-radius:14px;padding:12px;min-width:0;display:flex;flex-direction:column;gap:10px;min-height:196px;text-align:start}
.hm-sk.on{border:2px solid var(--green);box-shadow:0 6px 18px rgba(43,30,110,.14)}
.hm-sk .cd{font-size:13px;font-weight:700;color:var(--green);background:var(--green-l);border-radius:8px;padding:3px 8px}
.hm-sk .nm{font-size:15px;font-weight:600;line-height:1.45;min-height:44px;color:var(--ink)}
.hm-sk .ct{display:flex;align-items:baseline;gap:6px}.hm-sk .ct b{font-size:24px;line-height:1;color:var(--ink)}
.hm-sk .mb{display:flex;height:6px;border-radius:99px;overflow:hidden;background:var(--off-l);gap:1px}.hm-sk .mb i{display:block;height:100%}
.hm-chip{font-size:11.5px;font-weight:600;border-radius:10px;padding:3px 8px;line-height:1.5;text-align:center}
.hm-ok{background:var(--ok-l);color:var(--ok)}.hm-no{background:var(--red-l);color:var(--red)}.hm-nw{background:var(--amber-l);color:#7a4b0a}
.hm-more{all:unset;cursor:pointer;align-self:center;display:flex;flex-direction:column;align-items:center;gap:2px;min-height:44px;padding:4px 16px;color:var(--green);font-size:13px;font-weight:600}
.hm-more svg{transition:transform .2s}.hm-more.up svg{transform:rotate(180deg)}
.hm-det{border:2px solid var(--green);border-radius:12px;padding:20px;display:flex;flex-wrap:wrap;gap:24px;align-items:flex-start;background:#fff}
.hm-det>div{min-width:0;display:flex;flex-direction:column;gap:10px}
.hm-x{width:44px;height:44px;flex:none;border-radius:10px;border:1px solid var(--line);background:#fff;cursor:pointer;display:grid;place-items:center}
.hm-n3{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px}.hm-n3>div{background:var(--bg);border-radius:12px;padding:12px 8px;text-align:center}.hm-n3 b{display:block;font-size:24px}
.hm-row{display:grid;grid-template-columns:150px minmax(0,1fr) 28px;gap:10px;align-items:center;font-size:13px}
.hm-row .t{height:10px;border-radius:99px;background:var(--off-l);overflow:hidden}.hm-row .t i{display:block;height:100%;border-radius:99px}
.hm-note{background:var(--amber-l);color:#7a4b0a;border-radius:10px;padding:10px 12px;font-size:13px;line-height:1.6}
.hm-det .btn{justify-content:center;min-height:44px;box-sizing:border-box}
@media (max-width:1000px){.hm-g{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media (max-width:600px){.hm-g{grid-template-columns:repeat(2,minmax(0,1fr))}.hm-row{grid-template-columns:120px minmax(0,1fr) 24px}}`;
    document.head.appendChild(st);
  })();

  const NOM = ['nominated', 'review', 'pending', 'new'];
  const stIdx = c => Math.max(0, STG.indexOf(c.stage));
  const hasExp = n => Store.list('experts').some(e => e.skill === n && e.status === 'approved') || !!flowGet(`xprof__${n}`, null);
  const skName = s => tx(s.ar, s.en);
  const secName = s => (SECTORS[s.sec] ? tx(SECTORS[s.sec].ar, SECTORS[s.sec].en) : '');
  const stName = i => tx(COMP_STAGES[i][1], COMP_STAGES[i][2]);
  const stLbl = i => tx(`المرحلة ${i + 1}: `, `Stage ${i + 1}: `) + stName(i);
  const chev = '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 9l6 6 6-6"></path></svg>';

  function skData() {
    const C = Store.list('competitors'), E = Store.list('experts');
    return allSk().slice().sort((a, b) => a.n.localeCompare(b.n)).map(s => {
      const L = C.filter(c => c.skill === s.n), A = L.filter(activeC), st = STG.map(() => 0);
      A.forEach(c => { st[stIdx(c)]++; });
      let far = -1; st.forEach((v, i) => { if (v) far = i; });
      return { s, n: s.n, st, far, total: L.length, active: A.length, ex: L.length - A.length, act: L.filter(c => c.activated).length,
        exp: hasExp(s.n), nom: E.filter(e => e.skill === s.n && NOM.includes(e.status)).length };
    });
  }
  const chipOf = d => d.exp ? (d.nom ? ['hm-nw', tx('خبير معتمد · ترشيح جديد', 'Approved expert · new nomination')] : ['hm-ok', tx('خبير معتمد', 'Approved expert')]) : ['hm-no', tx('بلا خبير معتمد', 'No approved expert')];

  window.hmK = function (k) { state.hmK = state.hmK === k ? null : k; render(); };
  window.hmMore = function () { state.hmOpen = !state.hmOpen; if (!state.hmOpen && state.hmSel) { const D = skData(); if (D.findIndex(d => d.n === state.hmSel) >= 6) state.hmSel = null; } render(); };
  window.hmSk = function (n) { state.hmSel = state.hmSel === n ? null : n; render(); };

  function detail(d, ro) {
    const mx = Math.max(1, d.active), X = curExpert(d.n);
    const [cc, ct] = chipOf(d);
    const rows = STG.map((k, i) => `<div class="hm-row"><span style="${d.st[i] ? 'color:var(--ink);font-weight:600' : 'color:var(--muted)'}">${esc(stName(i))}</span><div class="t"><i style="width:${d.st[i] / mx * 100}%;background:${i === d.far ? 'var(--ok)' : 'var(--off)'}"></i></div><b style="text-align:end">${d.st[i]}</b></div>`).join('');
    const btns = ro ? '' : `<a class="btn" href="#portal-competitors" onclick="state.flowSkill='${d.n}';state.admTab=Object.assign(state.admTab||{},{comps:'stages'})">${tx('قائمة المتسابقين', 'Competitor list')}</a>
      <a class="btn sec" style="border:1px solid var(--line)" href="#portal-experts" onclick="state.kpiSel='${d.n}';state.kpiComp=null;state.admTab=Object.assign(state.admTab||{},{experts:'kpi'})">${tx('ملف المهارة', 'Skill file')}</a>`;
    return `<div class="hm-det" id="hm-det" role="region" aria-label="${esc(tx('تفاصيل المهارة', 'Skill details') + ' ' + d.n)}">
      <div style="flex:1 1 230px">
        <div style="display:flex;justify-content:space-between;align-items:flex-start;gap:10px"><div><div class="stat-l">${tx('المهارة', 'Skill')} ${d.n} · ${esc(secName(d.s))}</div><h3 style="margin:4px 0 0;font-size:18px;line-height:1.5">${esc(skName(d.s))}</h3></div>
        <button type="button" class="hm-x" aria-label="${tx('إغلاق تفاصيل المهارة', 'Close skill details')}" onclick="hmSk('${d.n}')"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"></path></svg></button></div>
        <div style="border:1px solid var(--line);border-radius:12px;padding:14px;display:flex;flex-direction:column;gap:4px"><span class="stat-l">${tx('خبير المهارة', 'Skill expert')}</span><b style="font-size:15px">${X.name ? esc(X.name) : tx('لم يُعتمد خبير', 'No approved expert')}</b><span class="hm-chip ${cc}" style="align-self:flex-start">${ct}</span></div>
      </div>
      <div style="flex:1 1 190px"><div class="hm-n3"><div><b>${d.total}</b><span class="stat-l">${tx('المسجلون', 'Registered')}</span></div><div><b>${d.active}</b><span class="stat-l">${tx('المستمرون', 'Active')}</span></div><div><b>${d.ex}</b><span class="stat-l">${tx('المستبعدون', 'Excluded')}</span></div></div>
        <span class="stat-l">${tx('حسابات التدريب المفعّلة', 'Activated training accounts')}: <b style="color:var(--ink)">${d.act}</b></span></div>
      <div style="flex:2 1 280px"><b style="font-size:15px">${tx('توزيع المتسابقين على المراحل', 'Competitors by stage')}</b>${rows}</div>
      <div style="flex:1 1 170px">${!ro && d.nom ? `<div class="hm-note">${tx('ترشيحات خبراء بانتظار الاعتماد', 'Expert nominations awaiting approval')}: ${d.nom}</div>` : ''}${btns}</div>
    </div>`;
  }

  function card(d) {
    const [cc, ct] = chipOf(d), on = state.hmSel === d.n, tt = Math.max(1, d.total);
    const parts = []; d.st.forEach((v, i) => { if (v) parts.push(stName(i) + ' ' + v); }); if (d.ex) parts.push(tx('مستبعد', 'Excluded') + ' ' + d.ex);
    const segs = d.st.map(v => v ? `<i style="width:${v / tt * 100}%;background:var(--ok)"></i>` : '').join('') + (d.ex ? `<i style="width:${d.ex / tt * 100}%;background:var(--off)"></i>` : '');
    return `<button type="button" class="hm-sk${on ? ' on' : ''}" aria-expanded="${on}" aria-controls="hm-det" onclick="hmSk('${d.n}')">
      <span style="display:flex;justify-content:space-between;align-items:center;gap:8px"><span class="cd">${d.n}</span><span class="hm-chip ${cc}">${ct}</span></span>
      <span class="nm">${esc(skName(d.s))}</span>
      <span class="ct"><b>${d.total}</b><span class="stat-l" style="font-size:12px">${tx('متسابق', 'competitors')}</span></span>
      <span class="mb">${segs}</span>
      <span class="stat-l" style="font-size:12px">${esc(parts.join(' · ') || tx('لا يوجد متسابقون', 'No competitors'))}</span>
    </button>`;
  }

  function kTable(D, k) {
    const ok = k === 'exp', L = D.filter(d => ok ? d.exp : !d.exp);
    const head = ok ? [tx('الرمز', 'Code'), tx('المهارة', 'Skill'), tx('الخبير المعتمد', 'Approved expert'), tx('المتسابقون', 'Competitors')]
      : [tx('الرمز', 'Code'), tx('المهارة', 'Skill'), tx('المجال', 'Sector'), tx('المتسابقون', 'Competitors'), tx('المرحلة الحالية', 'Current stage')];
    const rows = L.map(d => `<tr><td><b style="color:var(--green)">${d.n}</b></td><td>${esc(skName(d.s))}</td>${ok ? `<td><b>${esc(curExpert(d.n).name || '—')}</b></td><td><b>${d.total}</b></td>`
      : `<td class="stat-l">${esc(secName(d.s))}</td><td><b>${d.total}</b></td><td class="stat-l">${d.far >= 0 ? esc(stLbl(d.far)) : '—'}</td>`}</tr>`).join('');
    return `<div class="card" id="hm-klist" style="border:2px solid ${ok ? 'var(--green)' : 'var(--red)'};text-align:start"><h3 style="margin:0 0 12px">${ok ? tx('المهارات التي لها خبير معتمد', 'Skills with an approved expert') : tx('المهارات التي ليس لها خبير معتمد', 'Skills without an approved expert')} (${L.length})</h3>
      <div class="tbl-wrap" style="overflow-x:auto"><table class="bq-tbl" style="width:100%;min-width:560px"><thead><tr>${head.map(h => `<th>${h}</th>`).join('')}</tr></thead><tbody>${rows || `<tr><td colspan="${head.length}" class="stat-l">—</td></tr>`}</tbody></table></div></div>`;
  }

  window.hmHome = function (ro) {
    const D = skData(), C = Store.list('competitors'), A = C.filter(activeC);
    const expOk = D.filter(d => d.exp).length, miss = D.filter(d => !d.exp), I = ro ? [] : admInbox(), AL = ro ? [] : admAlerts();
    const k = state.hmK || null;
    const kpi = `<div class="hm-k">
      <div class="card"><span class="stat-l" style="font-size:15px">${tx('المتسابقون المسجلون', 'Registered competitors')}</span><div style="display:flex;align-items:baseline;gap:10px"><span class="stat">${C.length}</span><span class="stat-l">${tx(`في ${D.filter(d => d.total).length} مهارة`, `in ${D.filter(d => d.total).length} skills`)}</span></div><div class="stat-l" style="display:flex;gap:14px"><span>${tx('مستمرون', 'Active')} <b>${A.length}</b></span><span>${tx('مستبعدون', 'Excluded')} <b>${C.length - A.length}</b></span></div></div>
      <div class="card${k === 'exp' ? ' on' : ''}"><span class="stat-l" style="font-size:15px">${tx('مهارات لها خبير معتمد', 'Skills with an approved expert')}</span><div style="display:flex;align-items:baseline;gap:6px"><span class="stat">${expOk}</span><span class="stat-l" style="font-size:18px">/ ${D.length}</span></div><div class="hm-bar"><i style="width:${expOk / Math.max(1, D.length) * 100}%"></i></div><button type="button" class="hm-lnk" aria-expanded="${k === 'exp'}" aria-controls="hm-klist" onclick="hmK('exp')">${k === 'exp' ? tx('إخفاء المهارات', 'Hide skills') : tx('عرض المهارات', 'Show skills')}</button></div>
      <div class="card${k === 'miss' ? ' on-r' : ''}"><span class="stat-l" style="font-size:15px">${tx('مهارات بلا خبير معتمد', 'Skills without an approved expert')}</span><span class="stat" style="color:var(--red)">${miss.length}</span><span class="stat-l">${miss.map(d => d.n).join('، ') || '—'}</span><button type="button" class="hm-lnk" aria-expanded="${k === 'miss'}" aria-controls="hm-klist" onclick="hmK('miss')">${k === 'miss' ? tx('إخفاء المهارات', 'Hide skills') : tx('عرض المهارات', 'Show skills')}</button></div>
      ${ro ? '' : `<div class="card" style="background:var(--green);border-color:var(--green);color:#fff"><span style="font-size:15px;color:#d9d4f0">${tx('بانتظار اعتمادك', 'Awaiting your approval')}</span><div style="display:flex;align-items:baseline;gap:10px"><span class="stat" style="color:#fff">${I.length}</span><span style="font-size:13px;color:#d9d4f0">${tx('طلب', 'requests')}</span></div><a href="#hm-inbox" onclick="event.preventDefault();var e=document.getElementById('hm-inbox');if(e)e.scrollIntoView({behavior:'smooth'})" style="color:#fff;font-size:13px;font-weight:600;text-decoration:underline">${tx('عرض الطلبات', 'View requests')}</a></div>`}
    </div>${k ? kTable(D, k) : ''}`;

    const stT = STG.map((x, i) => D.reduce((a, d) => a + d.st[i], 0));
    let cur = 0; stT.forEach((v, i) => { if (v > stT[cur]) cur = i; });
    const path = `<div class="card" style="text-align:start"><div class="hm-h"><h3>${tx('مسار التصفيات', 'Selection path')}</h3><span class="stat-l">${tx('المرحلة الحالية', 'Current stage')}: <b style="color:var(--ok)">${esc(stName(cur))}</b> · ${tx('المتسابقون المستمرون', 'Active competitors')}: <b style="color:var(--ink)">${A.length}</b></span></div>
      <div class="hm-path">${stT.map((v, i) => v ? `<div title="${esc(stName(i))}" style="width:${v / Math.max(1, A.length) * 100}%;background:${i === cur ? 'var(--ok)' : 'var(--off)'}"></div>` : '').join('')}</div>
      <div class="hm-st">${stT.map((v, i) => `<div class="${i === cur ? 'cur' : ''}"><span>${esc(stLbl(i))}</span><b>${v}</b></div>`).join('')}</div>
      <p class="stat-l" style="margin:14px 0 0">${tx('مؤشرات ما بعد التأهل', 'After qualification')}: ${tx('حسابات التدريب المفعّلة', 'Activated training accounts')} <b style="color:var(--ink)">${C.filter(c => c.activated && activeC(c)).length}</b> · ${tx('التقييم النهائي', 'Final evaluation')} <b style="color:var(--ink)">${C.filter(c => c.activated && typeof finDoc === 'function' && finDoc(c.skill).status === 'approved').length}</b>${typeof nextEv === 'function' && typeof partDoc === 'function' && typeof partSelCount === 'function' ? (() => { const ev = (nextEv() || evList()[0] || {}).id; return ` · ${tx('المشاركات', 'Participations')} <b style="color:var(--ink)">${ev ? partSelCount(partDoc(ev)) : 0}</b>`; })() : ''}</p></div>`;

    const open = !!state.hmOpen, rowsN = [];
    for (let i = 0; i < D.length; i += 6) rowsN.push(D.slice(i, i + 6));
    const vis = open ? rowsN : rowsN.slice(0, 1);
    const sel = D.find(d => d.n === state.hmSel);
    const skills = `<div class="card" style="text-align:start;display:flex;flex-direction:column;gap:14px;padding-bottom:8px"><div><h3 style="margin:0">${tx('التسجيل في المهارات المستهدفة', 'Registration by target skill')}</h3><div class="stat-l" style="margin-top:4px">${tx('عدد المهارات', 'Skills')}: <b style="color:var(--ink)">${D.length}</b> · ${tx('المسجلون', 'Registered')}: <b style="color:var(--ink)">${C.length}</b> · ${tx('مهارات بخبير معتمد', 'With an approved expert')}: <b style="color:var(--ink)">${expOk}</b></div></div>
      <div id="hm-grid" style="display:flex;flex-direction:column;gap:12px">${vis.map(r => `<div class="hm-g">${r.map(card).join('')}</div>${sel && r.includes(sel) ? detail(sel, ro) : ''}`).join('')}</div>
      ${rowsN.length > 1 ? `<button type="button" class="hm-more${open ? ' up' : ''}" aria-expanded="${open}" aria-controls="hm-grid" onclick="hmMore()"><span>${open ? tx('إخفاء', 'Hide') : tx('اضغط للمزيد', 'Show more')}</span>${chev}</button>` : ''}</div>`;

    const boxes = ro ? '' : `<div class="grid g2" id="hm-inbox" style="align-items:start"><div class="card" style="text-align:start"><h3>${tx('بانتظار اعتمادك', 'Awaiting your approval')} ${I.length ? `<span class="badge b-amber">${I.length}</span>` : ''}</h3>${I.length ? I.map(x => `<div class="task"><span><b>${esc(x.n)}</b> ${esc(x.t)} ${ageLbl(x.at)}</span><button class="btn sm" onclick="${x.go}">${tx('افتح', 'Open')}</button></div>`).join('') : `<p class="stat-l">${tx('لا يوجد ما ينتظر اعتمادك.', 'Nothing awaiting you.')}</p>`}</div>
      <div class="card" style="text-align:start"><h3>${tx('التنبيهات', 'Alerts')}</h3>${AL.length ? AL.map(a => `<div class="task"><span style="display:flex;align-items:center;color:var(--red)"><span class="dot" style="background:var(--red)"></span>${esc(a)}</span></div>`).join('') : `<p class="stat-l">${tx('لا توجد تنبيهات.', 'No alerts.')}</p>`}</div></div>`;

    return `<div class="hm">${kpi}${path}${skills}${boxes}</div>`;
  };

  pOverview = function () {
    return admHead(tx('الرئيسية', 'Home'), tx(`مرحباً، ${approverName()}.`, `Welcome, ${approverName() === 'الممثل الرسمي' ? 'Official Delegate' : 'Technical Delegate'}.`)) + hmHome(false);
  };
})();
