-- =====================================================================
-- Round 39 (10 Dec 2026): the approved measurement system for experts, competitors and skills.
--  * acad_ready gets the competitor's session attendance (att).
--  * acad_skill gets review sessions (rv, required sessions), overdue marking, phase pass rate, programme progress.
--  * The expert does not see his own rating: acad_skill_get returns nothing to experts; additional experts only
--    with a granted experts screen. TD / OD / administrative users see all skills.
-- Safe to re-run.
-- =====================================================================
alter table public.acad_ready add column if not exists att numeric;
alter table public.acad_skill add column if not exists rv_v numeric;
alter table public.acad_skill add column if not exists ses_req int;
alter table public.acad_skill add column if not exists overdue int;
alter table public.acad_skill add column if not exists pass_v numeric;
alter table public.acad_skill add column if not exists prog_v numeric;

create or replace function public.acad_ready_put(p_skill text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0; v numeric; cv numeric; av numeric;
begin
  if not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 60 then return jsonb_build_object('error', 'rows'); end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = r->>'cid' and d.skill = p_skill) then continue; end if;
    v := case when jsonb_typeof(r->'idx') = 'number' then (r->>'idx')::numeric end;
    cv := case when jsonb_typeof(r->'cov') = 'number' then (r->>'cov')::numeric end;
    av := case when jsonb_typeof(r->'att') = 'number' then (r->>'att')::numeric end;
    if (v is not null and (v < 0 or v > 100)) or (av is not null and (av < 0 or av > 100)) then continue; end if;
    insert into public.acad_ready(skill, cid, idx, cov, att, at) values (p_skill, r->>'cid', v, cv, av, now())
      on conflict (skill, cid) do update set idx = excluded.idx, cov = excluded.cov, att = excluded.att, at = now()
      where public.acad_ready.idx is distinct from excluded.idx or public.acad_ready.cov is distinct from excluded.cov or public.acad_ready.att is distinct from excluded.att;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
end $$;

create or replace function public.acad_ready_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role();
begin
  if ro in ('admin', 'od') then
    return coalesce((select jsonb_agg(jsonb_build_object('skill', skill, 'cid', cid, 'idx', idx, 'cov', cov, 'att', att, 'at', at)) from public.acad_ready), '[]'::jsonb);
  elsif ro = 'expert' then
    return coalesce((select jsonb_agg(jsonb_build_object('skill', skill, 'cid', cid, 'idx', idx, 'cov', cov, 'att', att, 'at', at)) from public.acad_ready where skill = any(public.my_skills())), '[]'::jsonb);
  end if;
  return '[]'::jsonb;
end $$;

create or replace function public.acad_skill_put(p_skill text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; v numeric; vals numeric[] := '{}';
begin
  if not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p) <> 'object' then return jsonb_build_object('error', 'data'); end if;
  foreach f in array array['exp_idx', 'on', 'fb', 'skill_idx', 'best', 'rv', 'pass', 'prog'] loop
    v := case when jsonb_typeof(p->f) = 'number' then (p->>f)::numeric end;
    if v is not null and (v < 0 or v > 100) then v := null; end if;
    vals := vals || v;
  end loop;
  insert into public.acad_skill(skill, exp_idx, on_v, fb_v, skill_idx, best, rv_v, pass_v, prog_v, ses_n, ses_req, ses_h, overdue, at)
  values (p_skill, vals[1], vals[2], vals[3], vals[4], vals[5], vals[6], vals[7], vals[8],
    least(greatest(coalesce((p->>'ses_n')::int, 0), 0), 10000), least(greatest(coalesce((p->>'ses_req')::int, 0), 0), 10000),
    least(greatest(coalesce((p->>'ses_h')::numeric, 0), 0), 100000), least(greatest(coalesce((p->>'overdue')::int, 0), 0), 10000), now())
  on conflict (skill) do update set exp_idx = excluded.exp_idx, on_v = excluded.on_v, fb_v = excluded.fb_v, skill_idx = excluded.skill_idx,
    best = excluded.best, rv_v = excluded.rv_v, pass_v = excluded.pass_v, prog_v = excluded.prog_v, ses_n = excluded.ses_n,
    ses_req = excluded.ses_req, ses_h = excluded.ses_h, overdue = excluded.overdue, at = now();
  return jsonb_build_object('ok', true);
exception when invalid_text_representation or numeric_value_out_of_range then return jsonb_build_object('error', 'data');
end $$;

create or replace function public.acad_skill_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role();
begin
  if ro in ('admin', 'od', 'viewer') then
    return coalesce((select jsonb_agg(to_jsonb(s)) from public.acad_skill s), '[]'::jsonb);
  elsif ro = 'assoc' and public.my_grants() ? 'experts' then
    return coalesce((select jsonb_agg(to_jsonb(s)) from public.acad_skill s where public.grant_skill_ok(s.skill)), '[]'::jsonb);
  end if;
  return '[]'::jsonb;   -- experts do not see their own rating
end $$;

select exists (select 1 from information_schema.columns where table_name = 'acad_skill' and column_name = 'rv_v') as measures_v1;
