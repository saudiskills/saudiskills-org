-- =====================================================================
-- Round 19 (2 Dec 2026): the "executive management" role (viewer).
-- Created by the administrator only. It reads the indicators and the standing of experts and competitors,
-- and writes nothing. It has no row-level access at all: everything it sees comes from one function that
-- returns a reduced copy without mobiles, e-mails, passport details, files, notes or test content.
-- Safe to re-run.
-- =====================================================================
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'od', 'expert', 'competitor', 'viewer'));

do $$ declare s text; begin
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('''viewer''' in s) = 0 then
    s := replace(s, 'not in (''admin'',''od'',''expert'',''competitor'') then return jsonb_build_object(''error'', ''role''); end if;',
                    'not in (''admin'',''od'',''expert'',''competitor'',''viewer'') then return jsonb_build_object(''error'', ''role''); end if;');
    if position('''viewer''' in s) = 0 then raise exception 'admin_create_user: patch point not found'; end if;
    execute s;
  end if;
  select pg_get_functiondef('public.admin_bulk(uuid[],text,text,text[])'::regprocedure) into s;
  if position('''viewer''' in s) = 0 then
    s := replace(s, 'not in (''admin'', ''od'', ''expert'', ''competitor'') then return jsonb_build_object(''error'', ''role''); end if;',
                    'not in (''admin'', ''od'', ''expert'', ''competitor'', ''viewer'') then return jsonb_build_object(''error'', ''role''); end if;');
    if position('''viewer''' in s) = 0 then raise exception 'admin_bulk: patch point not found'; end if;
    execute s;
  end if;
end $$;

create or replace function public.viewer_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') <> 'viewer' then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true,
    'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'institution', d.data->'institution', 'region', d.data->'region', 'birthYear', d.data->'birthYear',
        'skill', d.data->'skill', 'stage', d.data->'stage', 'status', d.data->'status', 'activated', d.data->'activated', 'actAt', d.data->'actAt',
        'res', d.data->'res', 'exStage', d.data->'exStage', 'exReason', d.data->'exReason', 'exAt', d.data->'exAt'))))
      from public.docs d where d.col = 'competitors'), '[]'::jsonb),
    'experts', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'skill', d.data->'skill', 'status', d.data->'status', 'institution', d.data->'institution'))))
      from public.docs d where d.col = 'experts' and d.data->>'status' = 'approved'), '[]'::jsonb),
    'flow', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data',
        case split_part(d.id, '__', 1)
          when 'kt' then jsonb_strip_nulls(jsonb_build_object('status', d.data->'status', 'from', d.data->'from', 'to', d.data->'to', 'minutes', d.data->'minutes', 'pass', d.data->'pass', 'questions', '[]'::jsonb))
          when 'prt' then jsonb_strip_nulls(jsonb_build_object('status', d.data->'status', 'from', d.data->'from', 'to', d.data->'to', 'minutes', d.data->'minutes', 'penPts', d.data->'penPts', 'penMin', d.data->'penMin', 'penMax', d.data->'penMax'))
          when 'prs' then jsonb_strip_nulls(jsonb_build_object('startedAt', d.data->'startedAt', 'at', d.data->'at', 'raw', d.data->'raw'))
          when 'trs' then jsonb_strip_nulls(jsonb_build_object('n', d.data->'n', 'cid', d.data->'cid', 'iid', d.data->'iid', 'score', d.data->'score', 'startedAt', d.data->'startedAt', 'at', d.data->'at',
                 'gradedAt', d.data->'gradedAt', 'confirmed', d.data->'confirmed', 'joinedAt', d.data->'joinedAt',
                 'file', case when d.data ? 'file' then 'true'::jsonb end,
                 'ev', case when jsonb_typeof(d.data->'ev') = 'object' then (select jsonb_object_agg(k, true) from jsonb_object_keys(d.data->'ev') k) end))
          when 'xprof' then jsonb_strip_nulls(jsonb_build_object('nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'org', d.data->'org', 'ppExp', d.data->'ppExp',
                 'phone', case when coalesce(d.data->>'phone', '') <> '' then 'true'::jsonb end, 'cv', case when d.data ? 'cv' then 'true'::jsonb end))
          else d.data end))
      from public.docs d where d.col = 'flow'
        and (split_part(d.id, '__', 1) in ('ws', 'cut', 'kt', 'prt', 'prs', 'train', 'trs', 'grade', 'trlist', 'xtdone', 'xprof')
             or d.id in ('xtasks', 'kpiset', 'reg', 'events', 'spset', 'trset', 'hosts'))), '[]'::jsonb));
end $$;
revoke all on function public.viewer_data() from public, anon;
grant execute on function public.viewer_data() to authenticated;

-- the sending log is part of the indicators
do $$ declare s text; begin
  select pg_get_functiondef('public.send_log()'::regprocedure) into s;
  if position('''viewer''' in s) = 0 then
    s := replace(s, 'not in (''admin'', ''od'') then return jsonb_build_object(''ok'', false); end if;', 'not in (''admin'', ''od'', ''viewer'') then return jsonb_build_object(''ok'', false); end if;');
    if position('''viewer''' in s) = 0 then raise exception 'send_log: patch point not found'; end if;
    execute s;
  end if;
end $$;
