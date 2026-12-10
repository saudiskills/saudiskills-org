-- =====================================================================
-- Round 37 (10 Dec 2026): one source for the expert rating and skill readiness — the academy.
--  * acad_skill: latest academy figures per skill (expert index and its parts, sessions, skill readiness),
--    saved by the academy page when staff open it.
--  * acad_skill_put(skill, p): skill staff only.  acad_skill_get(): TD / OD / administrative users all skills;
--    expert and additional expert their skills.
-- Safe to re-run.
-- =====================================================================
create table if not exists public.acad_skill (
  skill text primary key, exp_idx numeric, on_v numeric, fb_v numeric, ses_n int, ses_h numeric,
  skill_idx numeric, best numeric, at timestamptz not null default now());
alter table public.acad_skill enable row level security;
revoke all on public.acad_skill from public, anon, authenticated;

create or replace function public.acad_skill_put(p_skill text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; v numeric; vals numeric[] := '{}';
begin
  if not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p) <> 'object' then return jsonb_build_object('error', 'data'); end if;
  foreach f in array array['exp_idx', 'on', 'fb', 'skill_idx', 'best'] loop
    v := case when jsonb_typeof(p->f) = 'number' then (p->>f)::numeric end;
    if v is not null and (v < 0 or v > 100) then v := null; end if;
    vals := vals || v;
  end loop;
  insert into public.acad_skill(skill, exp_idx, on_v, fb_v, skill_idx, best, ses_n, ses_h, at)
  values (p_skill, vals[1], vals[2], vals[3], vals[4], vals[5],
    least(greatest(coalesce((p->>'ses_n')::int, 0), 0), 10000), least(greatest(coalesce((p->>'ses_h')::numeric, 0), 0), 100000), now())
  on conflict (skill) do update set exp_idx = excluded.exp_idx, on_v = excluded.on_v, fb_v = excluded.fb_v, skill_idx = excluded.skill_idx,
    best = excluded.best, ses_n = excluded.ses_n, ses_h = excluded.ses_h, at = now();
  return jsonb_build_object('ok', true);
exception when invalid_text_representation or numeric_value_out_of_range then return jsonb_build_object('error', 'data');
end $$;
revoke all on function public.acad_skill_put(text, jsonb) from public, anon;
grant execute on function public.acad_skill_put(text, jsonb) to authenticated;

create or replace function public.acad_skill_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role();
begin
  if ro in ('admin', 'od', 'viewer') then
    return coalesce((select jsonb_agg(to_jsonb(s)) from public.acad_skill s), '[]'::jsonb);
  elsif ro in ('expert', 'assoc') then
    return coalesce((select jsonb_agg(to_jsonb(s)) from public.acad_skill s where s.skill = any(public.my_skills())), '[]'::jsonb);
  end if;
  return '[]'::jsonb;
end $$;
revoke all on function public.acad_skill_get() from public, anon;
grant execute on function public.acad_skill_get() to authenticated;

select to_regclass('public.acad_skill') is not null as skill_table;
