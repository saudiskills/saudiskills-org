/* الرئيسية الجديدة للممثل الفني والممثل الرسمي والإدارة التنفيذية — 7 ديسمبر 2026
   الممثل الفني والرسمي: المؤشرات الأربعة، ومسار التصفيات، والتسجيل في المهارات، وصندوق الاعتمادات والتنبيهات.
   الإدارة التنفيذية (صلاحية «المؤشرات»): للاطلاع فقط، ثلاثة مؤشرات دون الطلبات والتنبيهات وأزرار الإجراءات. */
(function () {
  if (typeof pOverview !== 'function' || typeof SKILLS === 'undefined') return;

  (function () {
    const st = document.createElement('style');
    st.textContent = `:root{--ok:#1f7a4d;--ok-l:#e7f3ec;--off:#cfcdd9;--off-l:#f3f2f7}
.hm{display:flex;flex-direction:column;gap:16px}
.hm-k{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
.hm-k .card{display:flex;flex-direction:column;gap:8px;text-align:start;min-height:150px;box-sizing:border-box}
.hm-k .card.on{box-shadow:inset 0 0 0 2px var(--green)}.hm-k .card.on-r{box-shadow:inset 0 0 0 2px var(--red)}
.hm-k .stat-l b{color:var(--ink)}
.hm-lnk{all:unset;cursor:pointer;align-self:flex-start;color:var(--green);font-size:13px;font-weight:600;text-decoration:underline;padding:4px 0;margin-top:auto}
.hm-lnk:focus-visible,.hm-sk:focus-visible,.hm-more:focus-visible{outline:2px solid var(--green);outline-offset:2px}
.hm-bar{height:8px;border-radius:99px;background:var(--green-l);overflow:hidden}.hm-bar i{display:block;height:100%;border-radius:99px;background:var(--green)}
.hm-h{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:baseline;gap:8px}.hm-h h3{margin:0}
.hm-path{display:flex;height:14px;border-radius:99px;overflow:hidden;background:var(--off-l);gap:2px;margin:14px 0}
.hm-st{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:8px}.hm-st small{font-size:12px;font-weight:700}
.hm-st>div{border-radius:12px;padding:10px 12px;display:flex;flex-direction:column;gap:6px;background:var(--off-l);color:var(--muted);border:1px solid var(--line)}
.hm-st>div.cur{background:var(--ok-l);color:var(--ink);border-color:var(--ok)}
.hm-st span{font-size:12.5px;font-weight:600;line-height:1.5;min-height:38px}.hm-st .cur span{color:var(--ok)}.hm-st b{font-size:24px;line-height:1.1}
.hm-g{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:12px}
.hm-sk{all:unset;box-sizing:border-box;cursor:pointer;transition:box-shadow .15s,border-color .15s;background:#fff;border:1px solid var(--line);border-radius:14px;padding:12px;min-width:0;display:flex;flex-direction:column;gap:10px;text-align:start}
.hm-sk:hover{border-color:var(--green)}.hm-sk.on{border-color:var(--green);box-shadow:inset 0 0 0 1px var(--green),0 6px 18px rgba(43,30,110,.14)}
.hm-sk .ex{font-size:12.5px;color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;min-width:0}.hm-sk .cd{flex:none;font-size:13px;font-weight:700;color:var(--green);background:var(--green-l);border-radius:8px;padding:3px 8px}
.hm-sk .nm{font-size:15px;font-weight:600;line-height:1.45;min-height:44px;color:var(--ink)}
.hm-sk .ct{display:flex;align-items:baseline;gap:6px}.hm-sk .ct b{font-size:24px;line-height:1;color:var(--ink)}
.hm-sk .mb{display:flex;height:6px;border-radius:99px;overflow:hidden;background:var(--off-l);gap:1px}.hm-sk .mb i{display:block;height:100%}
.hm-chip{font-size:11.5px;font-weight:600;border-radius:10px;padding:3px 8px;line-height:1.5;text-align:center}
.hm-ok{background:var(--ok-l);color:var(--ok)}.hm-no{background:var(--red-l);color:var(--red)}
.hm-more{all:unset;cursor:pointer;align-self:center;display:flex;flex-direction:column;align-items:center;gap:2px;min-height:44px;padding:4px 16px;color:var(--green);font-size:13px;font-weight:600}
.hm-more svg{transition:transform .2s}.hm-more.up svg{transform:rotate(180deg)}
.hm-det{position:relative;border:2px solid var(--green);border-radius:12px;padding:20px;padding-inline-end:64px;display:flex;flex-wrap:wrap;gap:24px;align-items:flex-start;background:#fff}
.hm-det>div{min-width:0;display:flex;flex-direction:column;gap:10px}
.hm-x{position:absolute;top:12px;inset-inline-end:12px;width:40px;height:40px;border-radius:10px;border:1px solid var(--line);background:#fff;cursor:pointer;display:grid;place-items:center}
.hm-n3{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px;margin-bottom:4px}.hm-n3>div{background:var(--bg);border-radius:12px;padding:12px 8px;text-align:center}.hm-n3 b{display:block;font-size:24px}
.hm-row{display:grid;grid-template-columns:150px minmax(0,1fr) 28px;gap:10px;align-items:center;font-size:13px}
.hm-row .t{height:10px;border-radius:99px;background:var(--off-l);overflow:hidden}.hm-row .t i{display:block;height:100%;border-radius:99px}
.hm-det .btn{width:100%;justify-content:center;min-height:44px;box-sizing:border-box}
@media (max-width:700px){.hm-g{grid-template-columns:repeat(2,minmax(0,1fr))}.hm-k{grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}.hm-k .card{min-height:0;padding:14px}.hm-k .stat{font-size:28px}.hm-k .stat-l{font-size:12px!important}.hm-st{gap:4px}.hm-st>div{padding:6px 4px;border-radius:8px;text-align:center}.hm-st small .w{display:none}.hm-st span{font-size:10px;min-height:40px;line-height:1.35}.hm-st b{font-size:18px}.hm-det{padding:16px;padding-inline-end:56px}.hm-row{grid-template-columns:120px minmax(0,1fr) 24px}}`;
    document.head.appendChild(st);
  })();

    const stIdx = c => Math.max(0, STG.indexOf(c.stage));
  const hasExp = n => !!curExpert(n).e;   /* round 47: the approved expert record only */
  const skName = s => tx(s.ar, s.en);
  const secName = s => (SECTORS[s.sec] ? tx(SECTORS[s.sec].ar, SECTORS[s.sec].en) : '');
  const stName = i => tx(COMP_STAGES[i][1], COMP_STAGES[i][2]);
  const stLbl = i => tx(`المرحلة ${i + 1}: `, `Stage ${i + 1}: `) + stName(i);
  const chev = '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 9l6 6 6-6"></path></svg>';

  function skData() {
    const C = Store.list('competitors');
    return (window.grSkList ? grSkList() : allSk()).slice().sort((a, b) => a.n.localeCompare(b.n)).map(s => {
      const L = C.filter(c => c.skill === s.n), A = L.filter(activeC), st = STG.map(() => 0);
      A.forEach(c => { st[stIdx(c)]++; });
      let far = -1; st.forEach((v, i) => { if (v) far = i; });
      return { s, n: s.n, st, far, total: L.length, active: A.length, ex: L.length - A.length,
        exp: hasExp(s.n) };
    });
  }
  const noExp = () => `<span class="hm-chip hm-no">${tx('بلا خبير', 'No expert')}</span>`;

  const MQ = window.matchMedia ? matchMedia('(max-width:700px)') : null;
  const hmPer = () => (MQ && MQ.matches ? 2 : 5);
  if (MQ && MQ.addEventListener) MQ.addEventListener('change', () => { if (/^#portal(-overview)?$|^#portal-view$/.test(location.hash || '')) render(); });
  window.hmK = function (k) { state.hmK = state.hmK === k ? null : k; render(); };
  window.hmMore = function () { state.hmOpen = !state.hmOpen; if (!state.hmOpen && state.hmSel) { const D = skData(); if (D.findIndex(d => d.n === state.hmSel) >= (hmPer() === 2 ? 4 : 5)) state.hmSel = null; } render(); };
  window.hmSk = function (n) { state.hmSel = state.hmSel === n ? null : n; render(); };

  function detail(d, ro) {
    const mx = Math.max(1, d.active), X = curExpert(d.n);
    const rows = STG.map((k, i) => `<div class="hm-row"><span style="${d.st[i] ? 'color:var(--ink);font-weight:600' : 'color:var(--muted)'}">${esc(stName(i))}</span><div class="t"><i style="width:${d.st[i] / mx * 100}%;background:${i === d.far ? 'var(--ok)' : 'var(--off)'}"></i></div><b style="text-align:end">${d.st[i]}</b></div>`).join('');
    return `<div class="hm-det" id="hm-det" role="region" aria-label="${esc(tx('تفاصيل المهارة', 'Skill details') + ' ' + d.n)}">
      <div style="flex:1 1 240px">
        <div><div class="stat-l">${tx('المهارة', 'Skill')} ${d.n} · ${esc(secName(d.s))}</div><h3 style="margin:4px 0 0;font-size:18px;line-height:1.5">${esc(skName(d.s))}</h3></div>
        <button type="button" class="hm-x" aria-label="${tx('إغلاق تفاصيل المهارة', 'Close skill details')}" onclick="hmSk('${d.n}')"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"></path></svg></button>
        <div style="background:var(--bg);border-radius:12px;padding:12px 14px;display:flex;flex-direction:column;gap:4px"><span class="stat-l">${tx('خبير المهارة', 'Skill expert')}</span>${d.exp && X.name ? `<b style="font-size:15px">${esc(X.name)}</b>` : noExp().replace('class="hm-chip', 'style="align-self:flex-start" class="hm-chip')}</div>
      </div>
      <div style="flex:1 1 200px"><div class="hm-n3"><div><b>${d.total}</b><span class="stat-l">${tx('المسجلون', 'Registered')}</span></div><div><b>${d.active}</b><span class="stat-l">${tx('المستمرون', 'Active')}</span></div><div><b>${d.ex}</b><span class="stat-l">${tx('المستبعدون', 'Excluded')}</span></div></div>
        ${ro ? '' : `<a class="btn" href="#portal-competitors" onclick="state.flowSkill='${d.n}';state.cpSel='${d.n}';state.cpStg=null">${tx('قائمة المتسابقين', 'Competitor list')}</a>`}</div>
      <div style="flex:2 1 300px"><b style="font-size:15px">${tx('توزيع المتسابقين على المراحل', 'Competitors by stage')}</b>${rows}</div>
    </div>`;
  }

  function card(d) {
    const on = state.hmSel === d.n, tt = Math.max(1, d.total), X = d.exp ? curExpert(d.n).name : '';
    const segs = d.st.map(v => v ? `<i style="width:${v / tt * 100}%;background:var(--ok)"></i>` : '').join('') + (d.ex ? `<i style="width:${d.ex / tt * 100}%;background:var(--off)"></i>` : '');
    return `<button type="button" class="hm-sk${on ? ' on' : ''}" aria-expanded="${on}" aria-controls="hm-det" onclick="hmSk('${d.n}')">
      <span style="display:flex;align-items:center;gap:8px"><span class="cd">${d.n}</span>${d.exp ? `<span class="ex" title="${esc(X)}">${esc(X || tx('خبير معتمد', 'Approved expert'))}</span>` : noExp()}</span>
      <span class="nm">${esc(skName(d.s))}</span>
      <span class="ct"><b>${d.total}</b><span class="stat-l" style="font-size:12px">${tx('متسابق', 'competitors')}</span></span>
      <span class="mb">${segs}</span>
    </button>`;
  }

  function kTable(D, k) {
    const ok = k === 'exp', L = D.filter(d => ok ? d.exp : !d.exp);
    const head = ok ? [tx('الرمز', 'Code'), tx('المهارة', 'Skill'), tx('الخبير المعتمد', 'Approved expert'), tx('المتسابقون', 'Competitors')]
      : [tx('الرمز', 'Code'), tx('المهارة', 'Skill'), tx('المجال', 'Sector'), tx('المتسابقون', 'Competitors'), tx('المرحلة الحالية', 'Current stage')];
    const rows = L.map(d => `<tr><td><b style="color:var(--green)">${d.n}</b></td><td>${esc(skName(d.s))}</td>${ok ? `<td><b>${esc(curExpert(d.n).name || '—')}</b></td><td><b>${d.total}</b></td>`
      : `<td class="stat-l">${esc(secName(d.s))}</td><td><b>${d.total}</b></td><td class="stat-l">${d.far >= 0 ? esc(stLbl(d.far)) : '—'}</td>`}</tr>`).join('');
    return `<div class="card" id="hm-klist" style="text-align:start"><h3 style="margin:0 0 12px">${ok ? tx('المهارات التي لها خبير معتمد', 'Skills with an approved expert') : tx('المهارات التي ليس لها خبير معتمد', 'Skills without an approved expert')} <span style="color:${ok ? 'var(--green)' : 'var(--red)'}">(${L.length})</span></h3>
      <div class="tbl-wrap" style="overflow-x:auto"><table class="bq-tbl" style="width:100%;min-width:560px"><thead><tr>${head.map(h => `<th>${h}</th>`).join('')}</tr></thead><tbody>${rows || `<tr><td colspan="${head.length}" class="stat-l">—</td></tr>`}</tbody></table></div></div>`;
  }

  window.hmHome = function (ro) {
    const D = skData(), C0 = Store.list('competitors'), Ks = new Set(D.map(d => d.n)), C = D.length < allSk().length ? C0.filter(c => Ks.has(c.skill)) : C0, A = C.filter(activeC);
    const expOk = D.filter(d => d.exp).length, miss = D.filter(d => !d.exp), I = ro ? [] : admInbox(), AL = ro ? [] : admAlerts();
    const k = state.hmK || null;
    const kpi = `<div class="hm-k">
      <div class="card"><span class="stat-l" style="font-size:15px">${tx('المتسابقون المسجلون', 'Registered competitors')}</span><div style="display:flex;align-items:baseline;gap:10px"><span class="stat">${C.length}</span><span class="stat-l">${tx(`في ${D.filter(d => d.total).length} مهارة`, `in ${D.filter(d => d.total).length} skills`)}</span></div><div class="stat-l" style="display:flex;gap:14px"><span>${tx('مستمرون', 'Active')} <b>${A.length}</b></span><span>${tx('مستبعدون', 'Excluded')} <b>${C.length - A.length}</b></span></div></div>
      <div class="card${k === 'exp' ? ' on' : ''}"><span class="stat-l" style="font-size:15px">${tx('مهارات لها خبير معتمد', 'Skills with an approved expert')}</span><div style="display:flex;align-items:baseline;gap:6px"><span class="stat">${expOk}</span><span class="stat-l" style="font-size:18px">/ ${D.length}</span></div><div class="hm-bar"><i style="width:${expOk / Math.max(1, D.length) * 100}%"></i></div><button type="button" class="hm-lnk" aria-expanded="${k === 'exp'}" aria-controls="hm-klist" onclick="hmK('exp')">${k === 'exp' ? tx('إخفاء المهارات', 'Hide skills') : tx('عرض المهارات', 'Show skills')}</button></div>
      <div class="card${k === 'miss' ? ' on-r' : ''}"><span class="stat-l" style="font-size:15px">${tx('مهارات بلا خبير معتمد', 'Skills without an approved expert')}</span><span class="stat" style="color:var(--red)">${miss.length}</span><button type="button" class="hm-lnk" aria-expanded="${k === 'miss'}" aria-controls="hm-klist" onclick="hmK('miss')">${k === 'miss' ? tx('إخفاء المهارات', 'Hide skills') : tx('عرض المهارات', 'Show skills')}</button></div>
      ${ro ? '' : `<div class="card" style="background:var(--green);border-color:var(--green);color:#fff"><span style="font-size:15px;color:#d9d4f0">${tx('بانتظار اعتمادك', 'Awaiting your approval')}</span><div style="display:flex;align-items:baseline;gap:10px"><span class="stat" style="color:#fff">${I.length}</span><span style="font-size:13px;color:#d9d4f0">${tx('طلب', 'requests')}</span></div><a href="#hm-inbox" onclick="event.preventDefault();var e=document.getElementById('hm-inbox');if(e)e.scrollIntoView({behavior:'smooth'})" style="color:#fff;font-size:13px;font-weight:600;text-decoration:underline;margin-top:auto;align-self:flex-start">${tx('عرض الطلبات', 'View requests')}</a></div>`}
    </div>${k ? kTable(D, k) : ''}`;

    const stT = STG.map((x, i) => D.reduce((a, d) => a + d.st[i], 0));
    let cur = 0; stT.forEach((v, i) => { if (v > stT[cur]) cur = i; });
    const path = `<div class="card" style="text-align:start"><div class="hm-h"><h3>${tx('مسار التصفيات', 'Selection path')}</h3><span class="stat-l">${tx('المرحلة الحالية', 'Current stage')}: <b style="color:var(--ok)">${esc(stName(cur))}</b></span></div>
      <div class="hm-path">${stT.map((v, i) => v ? `<div title="${esc(stName(i))}" style="width:${v / Math.max(1, A.length) * 100}%;background:${i === cur ? 'var(--ok)' : 'var(--off)'}"></div>` : '').join('')}</div>
      <div class="hm-st">${stT.map((v, i) => `<div class="${i === cur ? 'cur' : ''}"><small><span class="w">${tx('المرحلة', 'Stage')} </span>${i + 1}</small><span>${esc(stName(i))}</span><b>${v}</b></div>`).join('')}</div></div>`;

    const open = !!state.hmOpen, rowsN = [];
    const per = hmPer();
    for (let i = 0; i < D.length; i += per) rowsN.push(D.slice(i, i + per));
    const vis = open ? rowsN : rowsN.slice(0, per === 2 ? 2 : 1);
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
