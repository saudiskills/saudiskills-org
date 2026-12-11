-- =====================================================================
-- Round 46 (11 Dec 2026): one evaluation, computed by the server.
--  · Competitor: comp_result / comp_ready unchanged (pre-final 60/25/10/5; approved 40/30/20/5/5).
--  · Expert /100: competitors' progress 40 (average readiness of his approved competitors; with none approved yet,
--    the average filtering result of his pre-final competitors) · marking discipline 30 (expert-marked submissions —
--    review exercises, phase tests, final tests — marked within 5 days; pending ones older than 5 days count as late) ·
--    sessions and follow-up 30 (regularity 15: weeks with at least one session or workshop over the last 8 weeks, or
--    since the first session if shorter; attendance 15: his competitors' attendance at his sessions and workshops).
--    Rescaled over the components that have data.
--  · Skill /100: best competitor readiness 70 + expert 30, never above the best competitor readiness.
--  · acad_eval(skill): the academy main screen of a skill; acad_eval_all(): the portal overview across skills.
--    Scope: the expert his skills; the administrator and the delegate every skill; the executive viewer (kpi scope or
--    the academy grant) within his granted skills. Competitors: no access.
-- The page snapshots (acad_ready / acad_skill) are no longer read by the site. Safe to re-run.
-- =====================================================================
begin;

-- ---------- 1. who may read the evaluation of a skill ----------
create or replace function public.eval_can(p_skill text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); gs text[];
begin
  if ro in ('admin', 'od') then return true; end if;
  if ro = 'expert' then return p_skill = any(coalesce(public.my_skills(), '{}')); end if;
  if (ro = 'viewer' and ('kpi' = any(public.my_scopes()) or public.my_grants() ? 'academy')) or (ro = 'assoc' and public.my_grants() ? 'academy') then
    select coalesce(gskills, '{}') into gs from public.profiles where id = auth.uid();
    return coalesce(array_length(gs, 1), 0) = 0 or p_skill = any(gs);
  end if;
  return false;
end $$;
revoke all on function public.eval_can(text) from public, anon, authenticated;

-- ---------- 2. the expert ----------
create or replace function public.expert_score(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare prog numeric; mark numeric; reg numeric; att numeric; sesv numeric; now_ms numeric := extract(epoch from now()) * 1000; day_ms numeric := 86400000;
  td date := (now() at time zone 'Asia/Riyadh')::date; r record; s jsonb; w jsonb; st text;
  ok int := 0; cnt int := 0; mt numeric; held_dates date[] := '{}'; d0 date; nweeks int; nw int; exp_n int := 0; att_n int := 0;
  tw numeric := 0; tv numeric := 0; ft jsonb;
begin
  if not exists (select 1 from public.acad_struct where skill = p_skill) then return null; end if;
  if not exists (select 1 from public.docs x where x.col = 'experts' and x.data->>'skill' = p_skill and x.data->>'status' = 'approved') then return null; end if;
  -- progress: approved competitors' readiness; with none approved, the pre-final filtering results
  if exists (select 1 from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final') then
    select avg((public.comp_ready(d.id)->>'total')::numeric) into prog from public.docs d
     where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final' and public.comp_ready(d.id)->>'total' is not null;
  else
    select avg((public.comp_score(d.id)->>'total')::numeric) into prog from public.docs d
     where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'pre' and public.comp_score(d.id)->>'total' is not null;
  end if;
  -- marking discipline: every submission with its marking record
  select body::jsonb->'FT' into ft from public.acad_files where skill = p_skill and name = 'PUB';
  for r in select k, v, split_part(k, '|', 1) pre, split_part(k, '|', 2) c, split_part(k, '|', 3) x from public.acad_kv
            where skill = p_skill and split_part(k, '|', 1) in ('rvs', 'pts', 'fts') and public.comp_num(v->'t') is not null loop
    select public.comp_num(m.v->'t') into mt from public.acad_kv m where m.skill = p_skill and m.k =
      case r.pre when 'rvs' then 'rvx|' || r.c || '|' || r.x when 'pts' then 'ptr|' || r.c || '|' || r.x
        else 'ftr|' || r.c || '|' || coalesce((select (o.i - 1)::text from jsonb_array_elements(coalesce(ft, '[]'::jsonb)) with ordinality o(e, i) where o.e->>'id' = r.x), '-') end;
    if mt is not null and mt >= public.comp_num(r.v->'t') then
      cnt := cnt + 1; if mt - public.comp_num(r.v->'t') <= 5 * day_ms then ok := ok + 1; end if;
    elsif now_ms - public.comp_num(r.v->'t') > 5 * day_ms then cnt := cnt + 1;
    end if;
    mt := null;
  end loop;
  if cnt > 0 then mark := ok::numeric / cnt * 100; end if;
  -- sessions held (academy sessions ended; workshop days up to today) and attendance at them
  for r in select k, v from public.acad_kv where skill = p_skill and k like 'ses|%' loop
    if public.comp_num(r.v->'t') is null or public.comp_num(r.v->'t') + coalesce(public.comp_num(r.v->'m'), 60) * 60000 > now_ms then continue; end if;
    held_dates := held_dates || (to_timestamp(public.comp_num(r.v->'t') / 1000) at time zone 'Asia/Riyadh')::date;
    exp_n := exp_n + 1;
    if exists (select 1 from public.acad_kv a where a.skill = p_skill and a.k = 'att|' || substr(r.k, 5)) then att_n := att_n + 1; end if;
  end loop;
  foreach st in array array['intro', 'special'] loop
    select data into w from public.docs where col = 'flow' and id = 'ws__' || p_skill || '__' || st;
    if w is null or jsonb_typeof(w->'sessions') <> 'array' then continue; end if;
    for s in select * from jsonb_array_elements(w->'sessions') loop
      if coalesce(s->>'date', '') !~ '^\d{4}-\d{2}-\d{2}' or left(s->>'date', 10)::date > td then continue; end if;
      held_dates := held_dates || left(s->>'date', 10)::date;
      for r in select d.id, d.data from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill
                 and (w->'att' ? d.id or d.data->'res' ? st or d.data->>'stage' = st) loop
        exp_n := exp_n + 1;
        if coalesce(w->'att'->r.id->>(s->>'id'), '') in ('1', 'true') then att_n := att_n + 1; end if;
      end loop;
    end loop;
  end loop;
  if array_length(held_dates, 1) > 0 then
    select greatest(td - 55, min(x)) into d0 from unnest(held_dates) x;
    nweeks := ceil((td - d0 + 1) / 7.0);
    select count(distinct (x - d0) / 7) into nw from unnest(held_dates) x where x >= d0 and x <= td;
    if nweeks > 0 then reg := least(100, nw::numeric / nweeks * 100); end if;
  end if;
  if exp_n > 0 then att := att_n::numeric / exp_n * 100; end if;
  if reg is not null or att is not null then sesv := (coalesce(reg, 0) * (reg is not null)::int * 15 + coalesce(att, 0) * (att is not null)::int * 15)
    / (15 * (reg is not null)::int + 15 * (att is not null)::int); end if;
  if prog is not null then tw := tw + 40; tv := tv + 40 * prog; end if;
  if mark is not null then tw := tw + 30; tv := tv + 30 * mark; end if;
  if sesv is not null then tw := tw + 30; tv := tv + 30 * sesv; end if;
  return jsonb_build_object('prog', round(prog * 0.4, 2), 'mark', round(mark * 0.3, 2), 'ses', round(sesv * 0.3, 2),
    'reg', round(reg, 2), 'att', round(att, 2), 'total', case when tw > 0 then round(tv / tw, 2) end);
end $$;
revoke all on function public.expert_score(text) from public, anon, authenticated;

-- ---------- 3. the skill ----------
create or replace function public.skill_score(p_skill text, p_exp jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare best numeric; e numeric; t numeric;
begin
  if not exists (select 1 from public.acad_struct where skill = p_skill) then return null; end if;
  select max((public.comp_ready(d.id)->>'total')::numeric) into best from public.docs d
   where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final';
  e := (coalesce(p_exp, public.expert_score(p_skill))->>'total')::numeric;
  if best is not null then t := least(best, case when e is null then best else 0.7 * best + 0.3 * e end); end if;
  return jsonb_build_object('best', round(best * 0.7, 2), 'exp', round(e * 0.3, 2), 'total', round(t, 2));
end $$;
revoke all on function public.skill_score(text, jsonb) from public, anon, authenticated;

-- ---------- 4. the academy main screen of one skill ----------
create or replace function public.acad_eval(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e jsonb;
begin
  if coalesce(p_skill, '') !~ '^[0-9]{2}[A-Za-z]?$' or not public.eval_can(p_skill) or not exists (select 1 from public.acad_struct where skill = p_skill) then
    return jsonb_build_object('ok', false); end if;
  e := public.expert_score(p_skill);
  return jsonb_build_object('ok', true, 'skill_no', p_skill, 'expert', e, 'skill', public.skill_score(p_skill, e),
    'comps', coalesce((select jsonb_agg(x order by (x->>'total')::numeric desc nulls last, x->>'name') from (
       select public.comp_ready(d.id) || jsonb_build_object('cid', d.id, 'name', coalesce(d.data->>'nameAr', '')) x
         from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final') q), '[]'::jsonb));
end $$;
revoke all on function public.acad_eval(text) from public, anon;
grant execute on function public.acad_eval(text) to authenticated;

-- ---------- 5. the portal overview: skill and expert per skill in scope ----------
create or replace function public.acad_eval_all() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r record; e jsonb; out jsonb := '[]'::jsonb;
begin
  for r in select distinct skill from public.acad_struct order by skill loop
    if not public.eval_can(r.skill) then continue; end if;
    e := public.expert_score(r.skill);
    out := out || jsonb_build_array(jsonb_build_object('skill_no', r.skill, 'expert', e->'total', 'skill', public.skill_score(r.skill, e)->'total'));
  end loop;
  return out;
end $$;
revoke all on function public.acad_eval_all() from public, anon;
grant execute on function public.acad_eval_all() to authenticated;
commit;

select (select count(*) from pg_proc where proname in ('eval_can', 'expert_score', 'skill_score', 'acad_eval', 'acad_eval_all')) = 5 as functions;
