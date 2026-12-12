-- Round 50, batch D (academy part). Run after security_hardening49.sql and security_hardening50.sql. Idempotent.
-- A6.1  a phase-test result (ptr) must agree with the pass mark: passed <=> score >= thr (thr 0..100, default 80).
-- A6.2  marks and results (rvx, ptr, pth, ftr, mk, ftm) only for a competitor that exists and belongs to the skill.
-- A5/6  editing an existing mark keeps its first marking time: done by security_hardening50.sql (trigger acad_kv_mark_keep_t, C6); checked below.
-- A6.3  the view-only account (viewer) receives no academy records from acad_state (its screen shows acad_eval numbers only).
-- A6.4  marking discipline (expert_score) leaves out excluded and deleted competitors (round-50 C6 version, or the patch below).
-- A6.1/A6.2 are a row trigger on acad_kv, so they hold whatever acad_put looks like.
-- acad_state is patched in place (one line), so other changes to it are kept. expert_score: security_hardening50.sql (C6) already
-- leaves out excluded / ineligible / deleted competitors; this file patches it only if that round-50 version is not there.

create or replace function public.acad_kv_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text := split_part(new.k, '|', 1); c text := split_part(new.k, '|', 2);
  thr numeric; sc numeric;
begin
  if new.v is null then return new; end if;
  if new.k = 'thr' then
    sc := public.comp_num(new.v);
    if sc is null or sc < 0 or sc > 100 then raise exception 'acad_thr' using errcode = '22023'; end if;
    return new;
  end if;
  if pre not in ('rvx', 'ptr', 'pth', 'ftr', 'mk', 'ftm') then return new; end if;
  if c = '' or not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = c and d.data->>'skill' = new.skill) then
    raise exception 'acad_cid' using errcode = '22023'; end if;
  if pre = 'ptr' then
    sc := public.comp_num(new.v->'sc');
    thr := coalesce(public.comp_num((select v from public.acad_kv where skill = new.skill and k = 'thr')), 80);
    thr := least(100, greatest(0, thr));
    if sc is null or sc < 0 or jsonb_typeof(new.v->'pass') is distinct from 'boolean' or (new.v->>'pass')::boolean <> (sc >= thr) then
      raise exception 'acad_pass' using errcode = '22023'; end if;
  end if;
  return new;
end $$;
revoke all on function public.acad_kv_guard() from public, anon, authenticated;
drop trigger if exists acad_kv_guard on public.acad_kv;
create trigger acad_kv_guard before insert or update on public.acad_kv for each row execute function public.acad_kv_guard();

-- A6.3 / A6.4: patch acad_state and expert_score in place
do $$
declare d text; a text; b text;
begin
  d := pg_get_functiondef('public.acad_state(text)'::regprocedure);
  if position('r50acad' in d) = 0 then
    a := 'where skill = p_skill and (ro <> ''viewer'' or k not in (''edits'', ''elog''));';
    b := 'where skill = p_skill and ro <> ''viewer'';   -- r50acad: the view-only account gets no academy records (its screen reads acad_eval)';
    if position(a in d) = 0 then raise exception 'r50acad: acad_state changed since round 49, patch by hand'; end if;
    execute replace(d, a, b);
  end if;
  d := pg_get_functiondef('public.expert_score(text)'::regprocedure);
  if position('r50acad' in d) = 0 and position('round 50: only competitors still in the race' in d) = 0 then
    a := 'where skill = p_skill and split_part(k, ''|'', 1) in (''rvs'', ''pts'', ''fts'') and public.comp_num(v->''t'') is not null loop';
    b := 'where skill = p_skill and split_part(k, ''|'', 1) in (''rvs'', ''pts'', ''fts'') and public.comp_num(v->''t'') is not null'
      || E'\n              -- r50acad: only active competitors of the approved training list (excluded or deleted ones are not counted)'
      || E'\n              and exists (select 1 from public.docs d join public.docs f on f.col = ''flow'' and f.id = ''trlist__'' || p_skill and f.data->>''status'' = ''approved'''
      || E'\n                           where d.col = ''competitors'' and d.id = split_part(k, ''|'', 2) and d.data->>''skill'' = p_skill'
      || E'\n                             and coalesce(d.data->>''status'', '''') in ('''', ''active'') and f.data->''ids'' ? d.id) loop';
    if position(a in d) = 0 then raise exception 'r50acad: expert_score changed since round 49, patch by hand'; end if;
    execute replace(d, a, b);
  end if;
end $$;

select
  exists (select 1 from pg_trigger where tgname = 'acad_kv_guard' and tgrelid = 'public.acad_kv'::regclass and not tgisinternal) as guard_trigger,
  position('r50acad' in pg_get_functiondef('public.acad_state(text)'::regprocedure)) > 0 as viewer_no_records,
  (position('r50acad' in pg_get_functiondef('public.expert_score(text)'::regprocedure)) > 0
    or position('round 50: only competitors still in the race' in pg_get_functiondef('public.expert_score(text)'::regprocedure)) > 0) as discipline_active_only,
  exists (select 1 from pg_trigger where tgname = 'acad_kv_mark_keep_t' and tgrelid = 'public.acad_kv'::regclass and not tgisinternal) as mark_time_kept,
  not has_function_privilege('authenticated', 'public.acad_kv_guard()', 'execute') as guard_not_callable;
