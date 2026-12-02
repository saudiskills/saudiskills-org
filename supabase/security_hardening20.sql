-- =====================================================================
-- Round 20 (2 Dec 2026): the additional expert (role "assoc").
-- A skill keeps one approved expert with every screen. Any other accepted expert follows only the competitors
-- linked to him: their cards and their path, with their contact details, and nothing else: no files, no tests,
-- no training programme, no decisions. He has no row-level access; everything comes from one function.
-- His own attendance at workshops is recorded through the same check-in link.
-- Safe to re-run.
-- =====================================================================
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('admin', 'od', 'expert', 'competitor', 'viewer', 'assoc'));

do $$ declare s text; begin
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('''assoc''' in s) = 0 then
    s := replace(s, '''competitor'',''viewer'') then return jsonb_build_object(''error'', ''role''); end if;',
                    '''competitor'',''viewer'',''assoc'') then return jsonb_build_object(''error'', ''role''); end if;');
    if position('''assoc''' in s) = 0 then raise exception 'admin_create_user: patch point not found'; end if;
    execute s;
  end if;
  select pg_get_functiondef('public.admin_bulk(uuid[],text,text,text[])'::regprocedure) into s;
  if position('''assoc''' in s) = 0 then
    s := replace(s, '''competitor'', ''viewer'') then return jsonb_build_object(''error'', ''role''); end if;',
                    '''competitor'', ''viewer'', ''assoc'') then return jsonb_build_object(''error'', ''role''); end if;');
    if position('''assoc''' in s) = 0 then raise exception 'admin_bulk: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- the expert records of the signed-in additional expert: matched by the sign-in e-mail, never approved ones
create or replace function public.assoc_ids() returns table(xid text, n text, ref text)
language sql stable security definer set search_path = public as $$
  select d.id, d.data->>'skill', coalesce(d.data->>'ref', '')
  from public.docs d join public.profiles p on p.id = auth.uid() and p.active and not p.must_change and p.role = 'assoc'
  where d.col = 'experts' and lower(coalesce(d.data->>'email', '')) = lower(p.email) and coalesce(d.data->>'email', '') <> ''
    and coalesce(d.data->>'status', '') not in ('approved', 'rejected', 'withdrawn')
$$;
revoke all on function public.assoc_ids() from public, anon, authenticated;

-- a competitor belongs to an expert when the administration linked him (xid), or, with no decision recorded,
-- when he was registered with that expert's application
create or replace function public.assoc_owns(c jsonb, p_xid text, p_ref text) returns boolean
language sql immutable as $$
  select case when c ? 'xid' then c->>'xid' = p_xid else p_ref <> '' and c->>'nomExpRef' = p_ref end
$$;

create or replace function public.flow_reduced(p_id text, d jsonb) returns jsonb
language sql immutable as $$
  select case split_part(p_id, '__', 1)
    when 'kt' then jsonb_strip_nulls(jsonb_build_object('status', d->'status', 'from', d->'from', 'to', d->'to', 'minutes', d->'minutes', 'pass', d->'pass', 'questions', '[]'::jsonb))
    when 'prt' then jsonb_strip_nulls(jsonb_build_object('status', d->'status', 'from', d->'from', 'to', d->'to', 'minutes', d->'minutes', 'penPts', d->'penPts', 'penMin', d->'penMin', 'penMax', d->'penMax'))
    when 'prs' then jsonb_strip_nulls(jsonb_build_object('startedAt', d->'startedAt', 'at', d->'at', 'raw', d->'raw'))
    when 'trs' then jsonb_strip_nulls(jsonb_build_object('n', d->'n', 'cid', d->'cid', 'iid', d->'iid', 'score', d->'score', 'startedAt', d->'startedAt', 'at', d->'at',
           'gradedAt', d->'gradedAt', 'confirmed', d->'confirmed', 'joinedAt', d->'joinedAt',
           'file', case when d ? 'file' then 'true'::jsonb end,
           'ev', case when jsonb_typeof(d->'ev') = 'object' then (select jsonb_object_agg(k, true) from jsonb_object_keys(d->'ev') k) end))
    when 'ws' then d - 'link'
    else d end
$$;

create or replace function public.assoc_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sk text[];
begin
  if coalesce(public.my_role(), '') <> 'assoc' then return jsonb_build_object('ok', false); end if;
  select coalesce(array_agg(distinct a.n), '{}') into sk from public.assoc_ids() a where a.n is not null;
  return jsonb_build_object('ok', true,
    'me', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'skill', d.data->'skill', 'status', d.data->'status',
        'institution', d.data->'institution', 'phone', d.data->'phone', 'email', d.data->'email'))))
      from public.docs d join public.assoc_ids() a on a.xid = d.id where d.col = 'experts'), '[]'::jsonb),
    'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data',
        case when exists (select 1 from public.assoc_ids() a where a.n = d.data->>'skill' and public.assoc_owns(d.data, a.xid, a.ref))
          then jsonb_strip_nulls(jsonb_build_object(
            'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'institution', d.data->'institution', 'region', d.data->'region', 'birthYear', d.data->'birthYear',
            'phone', d.data->'phone', 'email', d.data->'email',
            'skill', d.data->'skill', 'stage', d.data->'stage', 'status', d.data->'status', 'activated', d.data->'activated', 'actAt', d.data->'actAt',
            'res', d.data->'res', 'exStage', d.data->'exStage', 'exReason', d.data->'exReason', 'exAt', d.data->'exAt', 'mine', true))
          -- the others of the skill: no name and no contact, kept only so the rank is computed on the whole skill
          else jsonb_strip_nulls(jsonb_build_object('skill', d.data->'skill', 'stage', d.data->'stage', 'status', d.data->'status',
            'activated', d.data->'activated', 'res', d.data->'res', 'exStage', d.data->'exStage')) end))
      from public.docs d where d.col = 'competitors' and d.data->>'skill' = any(sk)), '[]'::jsonb),
    'experts', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'skill', d.data->'skill', 'status', d.data->'status'))))
      from public.docs d where d.col = 'experts' and d.data->>'status' = 'approved' and d.data->>'skill' = any(sk)), '[]'::jsonb),
    'flow', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.flow_reduced(d.id, d.data)))
      from public.docs d where d.col = 'flow'
        and ((split_part(d.id, '__', 1) in ('ws', 'cut', 'kt', 'prt', 'prs', 'train', 'trs', 'grade', 'trlist') and split_part(d.id, '__', 2) = any(sk))
             or d.id in ('kpiset', 'reg', 'events', 'spset', 'trset', 'hosts'))), '[]'::jsonb));
end $$;
revoke all on function public.assoc_data() from public, anon;
grant execute on function public.assoc_data() to authenticated;

-- his own details: name, mobile and organisation. The e-mail is the sign-in identity and stays with the administrator.
create or replace function public.assoc_save(p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare claims text; nm text; ne text; ph text; org text; k int; ids text[];
begin
  if coalesce(public.my_role(), '') <> 'assoc' then return 'forbidden'; end if;
  nm := left(trim(coalesce(p->>'nameAr', '')), 120); ne := left(trim(coalesce(p->>'nameEn', '')), 120);
  ph := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g'); org := left(trim(coalesce(p->>'institution', '')), 160);
  if nm = '' or ph !~ '^05[0-9]{8}$' then return 'invalid'; end if;
  select coalesce(array_agg(a.xid), '{}') into ids from public.assoc_ids() a;
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs d set data = d.data || jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph, 'institution', org)
    where d.col = 'experts' and d.id = any(ids);
  get diagnostics k = row_count;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return case when k > 0 then 'ok' else 'none' end;
end $$;
revoke all on function public.assoc_save(jsonb) from public, anon;
grant execute on function public.assoc_save(jsonb) to authenticated;

-- workshop check-in: when no competitor matches, an additional expert of the skill is recorded (xatt)
do $$ declare s text; begin
  select pg_get_functiondef('public.ws_checkin(text,text,text,text)'::regprocedure) into s;
  if position('xatt' in s) = 0 then
    s := replace(s, 'if v_cid is null then return ''nomatch''; end if;',
      'if v_cid is null then
    select d.id into v_cid from public.docs d
      where d.col = ''experts'' and d.data->>''skill'' = s.n and coalesce(d.data->>''status'', '''') not in (''approved'', ''rejected'', ''withdrawn'')
        and lower(d.data->>''email'') = e and regexp_replace(coalesce(d.data->>''phone'', ''''), ''[^0-9]'', '''', ''g'') = ph
      limit 1;
    if v_cid is null then return ''nomatch''; end if;
    claims := current_setting(''request.jwt.claims'', true);
    perform set_config(''request.jwt.claims'', '''', true); perform set_config(''request.jwt.claim.role'', '''', true);
    update public.docs d set data = d.data || jsonb_build_object(''xatt'',
        coalesce(d.data->''xatt'', ''{}''::jsonb) || jsonb_build_object(v_cid, coalesce(d.data->''xatt''->v_cid, ''{}''::jsonb) || jsonb_build_object(s.sid, 1)))
      where d.col = ''flow'' and d.id = ''ws__'' || s.n || ''__'' || s.st;
    perform set_config(''request.jwt.claims'', coalesce(claims, ''''), true);
    return ''ok'';
  end if;');
    if position('xatt' in s) = 0 then raise exception 'ws_checkin: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- after the approved expert of a skill changes: the accounts follow the records.
-- The approved expert's account gets the skill; an account that no longer has an approved record loses it,
-- and becomes an additional expert when it has no skill left.
create or replace function public.assoc_sync(p_n text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare up int := 0; dn int := 0; k int;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return jsonb_build_object('ok', false); end if;
  update public.profiles p set role = 'expert', skills = (select array_agg(distinct x) from unnest(coalesce(p.skills, '{}') || array[p_n]) x)
    where p.role in ('expert', 'assoc') and not (p_n = any(coalesce(p.skills, '{}')) and p.role = 'expert')
      and exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and d.data->>'status' = 'approved' and lower(d.data->>'email') = lower(p.email));
  get diagnostics up = row_count;
  update public.profiles p set skills = array_remove(coalesce(p.skills, '{}'), p_n)
    where p.role = 'expert' and p_n = any(coalesce(p.skills, '{}'))
      -- only an account whose own record in this skill is no longer approved; an account with no record is left alone
      and exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and lower(d.data->>'email') = lower(p.email))
      and not exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and d.data->>'status' = 'approved' and lower(d.data->>'email') = lower(p.email));
  get diagnostics dn = row_count;
  update public.profiles p set role = 'assoc', skills = '{}'
    where p.role = 'expert' and coalesce(array_length(p.skills, 1), 0) = 0
      and exists (select 1 from public.docs d where d.col = 'experts' and lower(d.data->>'email') = lower(p.email) and coalesce(d.data->>'status', '') not in ('approved', 'rejected', 'withdrawn'));
  get diagnostics k = row_count;
  return jsonb_build_object('ok', true, 'up', up, 'down', dn, 'assoc', k);
end $$;
revoke all on function public.assoc_sync(text) from public, anon;
grant execute on function public.assoc_sync(text) to authenticated;
