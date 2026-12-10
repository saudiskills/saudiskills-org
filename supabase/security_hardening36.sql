-- =====================================================================
-- Round 36 (10 Dec 2026): the final evaluation is removed; the academy readiness index is the basis.
--  * acad_ready: the latest readiness index per competitor, saved by the academy page when staff open it.
--  * acad_ready_put(skill, rows): skill staff (expert of the skill, TD, OD) only; competitors of that skill only.
--  * acad_ready_get(): TD / OD all skills; expert his skills.
-- Safe to re-run.
-- =====================================================================
create table if not exists public.acad_ready (
  skill text not null, cid text not null, idx numeric, cov numeric, at timestamptz not null default now(),
  primary key (skill, cid));
alter table public.acad_ready enable row level security;
revoke all on public.acad_ready from public, anon, authenticated;

create or replace function public.acad_ready_put(p_skill text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0; v numeric; cv numeric;
begin
  if not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 60 then return jsonb_build_object('error', 'rows'); end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = r->>'cid' and d.skill = p_skill) then continue; end if;
    v := case when jsonb_typeof(r->'idx') = 'number' then (r->>'idx')::numeric end;
    cv := case when jsonb_typeof(r->'cov') = 'number' then (r->>'cov')::numeric end;
    if v is not null and (v < 0 or v > 100) then continue; end if;
    insert into public.acad_ready(skill, cid, idx, cov, at) values (p_skill, r->>'cid', v, cv, now())
      on conflict (skill, cid) do update set idx = excluded.idx, cov = excluded.cov, at = now()
      where public.acad_ready.idx is distinct from excluded.idx or public.acad_ready.cov is distinct from excluded.cov;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
end $$;
revoke all on function public.acad_ready_put(text, jsonb) from public, anon;
grant execute on function public.acad_ready_put(text, jsonb) to authenticated;

create or replace function public.acad_ready_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role();
begin
  if ro in ('admin', 'od') then
    return coalesce((select jsonb_agg(jsonb_build_object('skill', skill, 'cid', cid, 'idx', idx, 'cov', cov, 'at', at)) from public.acad_ready), '[]'::jsonb);
  elsif ro = 'expert' then
    return coalesce((select jsonb_agg(jsonb_build_object('skill', skill, 'cid', cid, 'idx', idx, 'cov', cov, 'at', at)) from public.acad_ready where skill = any(public.my_skills())), '[]'::jsonb);
  end if;
  return '[]'::jsonb;
end $$;
revoke all on function public.acad_ready_get() from public, anon;
grant execute on function public.acad_ready_get() to authenticated;

select to_regclass('public.acad_ready') is not null as ready_table;
