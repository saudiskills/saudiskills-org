-- Round 5 (1 Dec 2026): atomic task saves, daily in-database snapshots,
-- inactive expert records hidden from experts, trigger functions not callable by visitors.

-- 1) Management tasks: field-level patch + atomic note append (administrator and official delegate only).
create or replace function public.mtask_save(p_id text, p_patch jsonb, p_note jsonb default null, p_seen jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; nt jsonb; sn jsonb;
begin
  if coalesce(public.my_role(), '') not in ('admin', 'od') then raise exception 'forbidden'; end if;
  if p_id is null or p_id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
  p_patch := coalesce(p_patch, '{}'::jsonb) - 'notes' - 'seen' - 'id';
  if jsonb_typeof(p_patch) <> 'object' then raise exception 'bad patch'; end if;
  nt := case when p_note is not null and jsonb_typeof(p_note) = 'object' then jsonb_build_array(p_note) else '[]'::jsonb end;
  sn := case when p_seen is not null and jsonb_typeof(p_seen) = 'object' then p_seen else '{}'::jsonb end;
  update public.docs set data = (data || p_patch) || jsonb_build_object(
      'notes', (case when jsonb_typeof(data->'notes') = 'array' then data->'notes' else '[]'::jsonb end) || nt,
      'seen',  (case when jsonb_typeof(data->'seen') = 'object' then data->'seen' else '{}'::jsonb end) || sn)
    where col = 'mtasks' and id = p_id returning data into r;
  if not found then
    insert into public.docs(col, id, data) values ('mtasks', p_id, p_patch || jsonb_build_object('notes', nt, 'seen', sn))
      returning data into r;
  end if;
  return r;
end $$;
revoke all on function public.mtask_save(text, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.mtask_save(text, jsonb, jsonb, jsonb) to authenticated;

-- 2) Daily snapshot kept inside the database for 14 days (protects against accidental edits/deletes;
--    it does not replace the downloaded backup, which protects against losing the project itself).
create table if not exists public.docs_snap (
  day date primary key,
  taken_at timestamptz not null default now(),
  n_docs int not null default 0,
  payload jsonb not null
);
alter table public.docs_snap enable row level security;
revoke all on public.docs_snap from anon, authenticated;

create or replace function public.snap_take() returns void
language plpgsql security definer set search_path = public as $$
declare d date := (now() at time zone 'Asia/Riyadh')::date;
begin
  insert into public.docs_snap(day, taken_at, n_docs, payload)
  values (d, now(), (select count(*) from public.docs), jsonb_build_object(
    'exported_at', now(),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('col', col, 'id', id, 'data', data, 'updated_at', updated_at)) from public.docs), '[]'::jsonb),
    'profiles', coalesce((select jsonb_agg(to_jsonb(p)) from public.profiles p), '[]'::jsonb),
    'role_log', coalesce((select jsonb_agg(to_jsonb(l)) from public.role_log l), '[]'::jsonb)))
  on conflict (day) do update set taken_at = excluded.taken_at, n_docs = excluded.n_docs, payload = excluded.payload;
  delete from public.docs_snap where day < d - 14;
end $$;
revoke all on function public.snap_take() from public, anon, authenticated;

create or replace function public.admin_snaps() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('day', day, 'taken_at', taken_at, 'n_docs', n_docs) order by day desc) from public.docs_snap), '[]'::jsonb);
end $$;
create or replace function public.admin_snap_get(p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return (select payload from public.docs_snap where day = p_day);
end $$;
revoke all on function public.admin_snaps() from public, anon;
revoke all on function public.admin_snap_get(date) from public, anon;
grant execute on function public.admin_snaps() to authenticated;
grant execute on function public.admin_snap_get(date) to authenticated;

create extension if not exists pg_cron;
select cron.unschedule(jobid) from cron.job where jobname = 'ss-daily-snap';
select cron.schedule('ss-daily-snap', '0 0 * * *', 'select public.snap_take()');  -- 03:00 Riyadh
select public.snap_take();

-- 4) Experts do not read inactive expert records.
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive'));

-- 5) Trigger-only functions are not callable through the API.
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prorettype in ('trigger'::regtype, 'event_trigger'::regtype) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;
