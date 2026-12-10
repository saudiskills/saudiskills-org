-- =====================================================================
-- Round 42 (10 Dec 2026): granted administrator screens for the administrative user and the additional expert.
-- Screens: overview, experts, competitors, academy, national, parts, files (+ equip for the workshop manager).
-- Each granted as 'view' (بدون صلاحية) or 'edit' (بصلاحية مثلي: every change becomes a request the TD approves).
-- academy and equip are view only. Viewer scopes still follow the grants (overview->kpi, competitors->comps,
-- national->plan, files->files, equip->equip). Safe to re-run.
-- =====================================================================

-- 1) granting
create or replace function public.account_grants(p_id uuid, p_grants jsonb, p_gskills jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); t public.profiles; g jsonb := '{}'::jsonb; k text; v text; sk text[]; sc text[] := '{}';
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.role not in ('viewer', 'assoc') then return jsonb_build_object('error', 'grants_role'); end if;
  if jsonb_typeof(coalesce(p_grants, '{}'::jsonb)) <> 'object' then return jsonb_build_object('error', 'grants'); end if;
  for k, v in select key, value #>> '{}' from jsonb_each(coalesce(p_grants, '{}'::jsonb)) loop
    if v is null or v in ('', 'none') then continue; end if;
    if k in ('overview', 'competitors', 'experts', 'national', 'parts', 'files') then
      if v not in ('view', 'edit') then return jsonb_build_object('error', 'grants'); end if;
    elsif k = 'academy' then
      if v <> 'view' then return jsonb_build_object('error', 'grants'); end if;
    elsif k = 'equip' and t.role = 'viewer' then
      if v <> 'view' then return jsonb_build_object('error', 'grants'); end if;
    else return jsonb_build_object('error', 'grants'); end if;
    g := g || jsonb_build_object(k, v);
    if k in ('overview', 'competitors', 'national', 'files', 'equip') then
      sc := array_append(sc, case k when 'overview' then 'kpi' when 'competitors' then 'comps' when 'national' then 'plan' else k end);
    end if;
  end loop;
  sk := case when jsonb_typeof(p_gskills) = 'array' then array(select distinct trim(x) from jsonb_array_elements_text(p_gskills) x where trim(x) <> '') else '{}' end;
  if exists (select 1 from unnest(sk) x where x !~ '^[0-9]{2}$') or coalesce(array_length(sk, 1), 0) > 64 then return jsonb_build_object('error', 'gskills'); end if;
  if t.role <> 'viewer' then sc := t.scopes; else sc := public.scopes_ok(sc); end if;
  if g is distinct from t.grants or sk is distinct from t.gskills or sc is distinct from t.scopes then
    update public.profiles set grants = g, gskills = sk, scopes = sc, updated_at = now() where id = t.id;
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'grants', jsonb_build_object('grants', g, 'gskills', to_jsonb(sk), 'scopes', to_jsonb(sc)));
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.account_grants(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.account_grants(uuid, jsonb, jsonb) to authenticated;

-- 2) existing administrative users: the screens they already see through scopes become explicit view grants
update public.profiles set grants = grants
    || case when 'kpi' = any(scopes) and not grants ? 'overview' then '{"overview":"view"}'::jsonb else '{}'::jsonb end
    || case when 'plan' = any(scopes) and not grants ? 'national' then '{"national":"view"}'::jsonb else '{}'::jsonb end
    || case when 'files' = any(scopes) and not grants ? 'files' then '{"files":"view"}'::jsonb else '{}'::jsonb end
    || case when 'equip' = any(scopes) and not grants ? 'equip' then '{"equip":"view"}'::jsonb else '{}'::jsonb end
  where role = 'viewer' and (('kpi' = any(scopes) and not grants ? 'overview') or ('plan' = any(scopes) and not grants ? 'national')
                          or ('files' = any(scopes) and not grants ? 'files') or ('equip' = any(scopes) and not grants ? 'equip'));

-- 3) the data the granted screens need, within the granted skills
create or replace function public.granted_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g jsonb := public.my_grants(); ge boolean; gn boolean; gp boolean; gf boolean;
begin
  if g = '{}'::jsonb then return jsonb_build_object('ok', false); end if;
  ge := g ? 'experts'; gn := g ? 'national'; gp := g ? 'parts'; gf := g ? 'files';
  return jsonb_build_object('ok', true, 'grants', g,
    'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data))
      from public.docs d where d.col = 'competitors' and public.grant_skill_ok(d.skill)), '[]'::jsonb),
    'experts', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data))
      from public.docs d where d.col = 'experts' and public.grant_skill_ok(d.skill)
        and (ge or coalesce(d.data->>'status', '') = 'approved')), '[]'::jsonb),
    'flow', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data',
        case when split_part(d.id, '__', 1) = 'xprof'
             then (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(d.data) e(k, v) where k !~ '^pp' or k = 'ppExp')
             when split_part(d.id, '__', 1) in ('part', 'prep') or d.id = 'files' then d.data
             else public.flow_reduced(d.id, d.data) end))
      from public.docs d where d.col = 'flow'
        and ((public.grant_skill_ok(d.skill) and split_part(d.id, '__', 1) in
               ('stgd', 'trlist', 'exreq', 'act', 'ex', 'ws', 'cut', 'kt', 'prt', 'prs', 'train', 'trs', 'grade', 'xtdone', 'xprof', 'fin'))
             or d.id in ('reg', 'events', 'kpiset', 'spset', 'trset', 'hosts', 'xtasks')
             or (gp and split_part(d.id, '__', 1) = 'part')
             or (gn and split_part(d.id, '__', 1) = 'prep')
             or (gf and d.id = 'files'))), '[]'::jsonb),
    'plans', case when gn then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'plans'), '[]'::jsonb) else '[]'::jsonb end,
    'prices', case when gn then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'prices'), '[]'::jsonb) else '[]'::jsonb end,
    'natlist', case when gn then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'natlist'), '[]'::jsonb) else '[]'::jsonb end,
    'boq', case when gn then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'boq'), '[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function public.granted_data() from public, anon;
grant execute on function public.granted_data() to authenticated;

-- 4) «بصلاحية مثلي» on the other screens: a whole-document change request; nothing is written until the TD approves
create or replace function public.editreq_doc(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; scr text := coalesce(p->>'screen', ''); tc text := coalesce(p->>'col', ''); tid text := coalesce(p->>'id', '');
  d public.docs; ok boolean := false; sk text; n int; body jsonb := p->'data';
begin
  select * into me from public.profiles where id = auth.uid() and active and not must_change and role in ('viewer', 'assoc');
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  if coalesce(me.grants->>scr, '') <> 'edit' then return jsonb_build_object('error', 'forbidden'); end if;
  if tid !~ '^[A-Za-z0-9_-]{1,120}$' then return jsonb_build_object('error', 'forbidden'); end if;
  ok := case scr
    when 'national' then tc in ('plans', 'prices', 'natlist', 'boq') or (tc = 'flow' and split_part(tid, '__', 1) = 'prep')
    when 'parts' then tc = 'flow' and split_part(tid, '__', 1) = 'part'
    when 'files' then tc = 'flow' and tid = 'files'
    when 'overview' then tc = 'tasks' or (tc = 'flow' and tid in ('xtasks', 'events', 'kpiset'))
    else false end;
  if not ok then return jsonb_build_object('error', 'target'); end if;
  if jsonb_typeof(body) <> 'object' or length(body::text) > 400000 then return jsonb_build_object('error', 'patch'); end if;
  select * into d from public.docs where col = tc and id = tid;
  sk := coalesce(d.skill, case when tc = 'boq' then nullif(split_part(tid, '__', 3), '') when tc = 'natlist' then tid end);
  if sk is not null and not public.grant_skill_ok(sk) then return jsonb_build_object('error', 'forbidden'); end if;
  if d.id is not null and d.data = body then return jsonb_build_object('error', 'no_change'); end if;
  select count(*) into n from public.edit_requests where by_uid = me.id and status = 'pending';
  if n >= 30 then return jsonb_build_object('error', 'too_many'); end if;
  delete from public.edit_requests where by_uid = me.id and status = 'pending' and kind = 'doc_put' and target_col = tc and target_id = tid;
  insert into public.edit_requests(by_uid, by_email, by_name, screen, kind, target_col, target_id, skill, patch, before)
  values (me.id, me.email, me.name, scr, 'doc_put', tc, tid, sk, jsonb_build_object('data', body), jsonb_build_object('data', d.data));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.editreq_doc(jsonb) from public, anon;
grant execute on function public.editreq_doc(jsonb) to authenticated;

-- 5) the additional expert granted the academy reads it as the executive view; skill scope applies to both
create or replace function public.acad_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); c text := public.my_cid(); sk text; ok boolean; gs text[];
begin
  if ro = 'competitor' then
    select d.data->>'skill' into sk from public.docs d where d.col = 'competitors' and d.id = c;
    select exists (select 1 from public.docs f where f.col = 'flow' and f.id = 'trlist__' || sk
                   and f.data->>'status' = 'approved' and f.data->'ids' ? c) into ok;
    if not coalesce(ok, false) then return jsonb_build_object('role', null); end if;
    return jsonb_build_object('role', 'competitor', 'cid', c, 'skills', jsonb_build_array(sk));
  elsif ro = 'expert' then
    return jsonb_build_object('role', 'expert', 'skills', to_jsonb(public.my_skills()));
  elsif ro in ('admin', 'od') then
    return jsonb_build_object('role', ro, 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct), '[]'::jsonb));
  elsif ro = 'viewer' or (ro = 'assoc' and public.my_grants() ? 'academy') then
    select coalesce(gskills, '{}') into gs from public.profiles where id = auth.uid();
    return jsonb_build_object('role', 'viewer', 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct
      where coalesce(array_length(gs, 1), 0) = 0 or skill = any(gs)), '[]'::jsonb));
  end if;
  return jsonb_build_object('role', null);
end $$;

select position('editreq_doc' in 'editreq_doc') > 0 as ok,
       (select count(*) from pg_proc where proname = 'editreq_doc') = 1 as editreq_doc,
       position('''parts''' in pg_get_functiondef('public.account_grants(uuid,jsonb,jsonb)'::regprocedure)) > 0 as grants_v3;
