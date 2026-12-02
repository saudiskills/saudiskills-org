-- =====================================================================
-- Round 21 (2 Dec 2026):
--  A. Files uploaded by the approved expert of a skill: flow/xfl__<skill> holds the ones shown to the
--     competitors of that skill, flow/xfd__<skill> the ones kept to the expert and the administration.
--  B. Administrative users (role "viewer") get a job title, a mobile, an organisation and a list of what they
--     may look at (scopes: kpi, comps, plan, files). The administrator and the Official Delegate add them and
--     set their scopes; they fill in their own details at the first sign-in. Read-only in every case.
-- Safe to re-run.
-- =====================================================================

-- ---------- A. the competitor reads the shared list of his skill's expert ----------
-- both lists belong to the skill named in their id
do $$ declare s text; begin
  select pg_get_functiondef('public.docs_derive()'::regprocedure) into s;
  if position('''xfl''' in s) = 0 then
    s := replace(s, '''ws'',''wsk'',''cut'') then new.skill := seg[2];', '''ws'',''wsk'',''cut'',''xfl'',''xfd'') then new.skill := seg[2];');
    if position('''xfl''' in s) = 0 then raise exception 'docs_derive: patch point not found'; end if;
    execute s;
  end if;
end $$;
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and skill is null and id in ('reg','events','hosts','trset','spset','tpl_cv'))
       or (col = 'flow' and cid is null and skill = any(public.my_skills()) and split_part(id,'__',1) in ('ann','train','sp','wsk','ws','xfl'))
       or (col = 'flow' and split_part(id,'__',1) = 'fread')
       or (col = 'flow' and split_part(id,'__',1) in ('kt','prt') and skill = any(public.my_skills())
           and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))));

-- ---------- B. administrative users ----------
alter table public.profiles add column if not exists title text;
alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists org text;
alter table public.profiles add column if not exists scopes text[] not null default '{kpi,comps}';
alter table public.profiles add column if not exists info_done boolean not null default false;

create or replace function public.my_scopes() returns text[]
language sql stable security definer set search_path = public as
$$ select coalesce(scopes, '{}') from public.profiles where id = auth.uid() and active and not must_change and role = 'viewer' $$;

create or replace function public.scopes_ok(p text[]) returns text[]
language sql immutable as
$$ select coalesce(array_agg(distinct x), '{}') from unnest(coalesce(p, '{}')) x where x in ('kpi', 'comps', 'plan', 'files') $$;

-- add an administrative user: administrator or Official Delegate. Always role "viewer" (read-only).
create or replace function public.staff_create(p_email text, p_name text, p_phone text, p_title text, p_scopes text[] default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles; e text := lower(trim(coalesce(p_email, ''))); uid uuid := gen_random_uuid(); pw text;
  nm text := left(trim(coalesce(p_name, '')), 120); ph text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'); tt text := left(trim(coalesce(p_title, '')), 60); sc text[];
begin
  select * into me from public.profiles where id = auth.uid() and active and not must_change;
  if me.id is null or me.role not in ('admin', 'od') then return jsonb_build_object('error', 'forbidden'); end if;
  if nm = '' then return jsonb_build_object('error', 'name'); end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('error', 'email'); end if;
  if ph !~ '^05[0-9]{8}$' then return jsonb_build_object('error', 'phone'); end if;
  if tt = '' then return jsonb_build_object('error', 'title'); end if;
  if exists (select 1 from auth.users where lower(email) = e) then return jsonb_build_object('error', 'exists'); end if;
  sc := public.scopes_ok(p_scopes); if coalesce(array_length(sc, 1), 0) = 0 then sc := '{kpi,comps}'; end if;
  pw := public.gen_temp_password();
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                          created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', e, extensions.crypt(pw, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(), '', '', '', '');
  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true, 'phone_verified', false), 'email', uid::text, null, now(), now());
  insert into public.profiles (id, email, name, role, skills, cid, active, must_change, temp_set_at, title, phone, scopes, info_done)
  values (uid, e, nm, 'viewer', '{}', null, true, true, now(), tt, ph, sc, false);
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, e, 'create', jsonb_build_object('role', 'viewer', 'title', tt, 'scopes', sc));
  return jsonb_build_object('ok', true, 'id', uid, 'email', e, 'password', pw);
end $$;
revoke all on function public.staff_create(text, text, text, text, text[]) from public, anon;
grant execute on function public.staff_create(text, text, text, text, text[]) to authenticated;

create or replace function public.staff_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') not in ('admin', 'od') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'email', p.email, 'name', p.name, 'title', p.title, 'phone', p.phone, 'org', p.org,
      'scopes', to_jsonb(coalesce(p.scopes, '{}')), 'active', p.active, 'must_change', p.must_change, 'info_done', p.info_done, 'last', u.last_sign_in_at) order by p.name)
    from public.profiles p left join auth.users u on u.id = p.id where p.role = 'viewer'), '[]'::jsonb);
end $$;
revoke all on function public.staff_list() from public, anon;
grant execute on function public.staff_list() to authenticated;

-- change the title, the scopes or the active state of an administrative user; nothing else, and no other role
create or replace function public.staff_set(p_id uuid, p_title text default null, p_scopes text[] default null, p_active boolean default null) returns text
language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles; tt text := left(trim(coalesce(p_title, '')), 60); sc text[];
begin
  select * into me from public.profiles where id = auth.uid() and active and not must_change;
  if me.id is null or me.role not in ('admin', 'od') then return 'forbidden'; end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null or t.role <> 'viewer' then return 'forbidden'; end if;
  if p_scopes is not null then sc := public.scopes_ok(p_scopes); if coalesce(array_length(sc, 1), 0) = 0 then return 'scopes'; end if; end if;
  update public.profiles set title = case when tt <> '' then tt else title end, scopes = coalesce(sc, scopes), active = coalesce(p_active, active) where id = p_id;
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'staff', jsonb_strip_nulls(jsonb_build_object('title', nullif(tt, ''), 'scopes', sc, 'active', p_active)));
  return 'ok';
end $$;
revoke all on function public.staff_set(uuid, text, text[], boolean) from public, anon;
grant execute on function public.staff_set(uuid, text, text[], boolean) to authenticated;

-- the administrative user completes his own details at the first sign-in
create or replace function public.my_info_save(p_name text, p_phone text, p_org text) returns text
language plpgsql security definer set search_path = public as $$
declare nm text := left(trim(coalesce(p_name, '')), 120); ph text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'); og text := left(trim(coalesce(p_org, '')), 160);
begin
  if coalesce(public.my_role(), '') <> 'viewer' then return 'forbidden'; end if;
  if nm = '' or og = '' or ph !~ '^05[0-9]{8}$' then return 'invalid'; end if;
  update public.profiles set name = nm, phone = ph, org = og, info_done = true where id = auth.uid();
  return 'ok';
end $$;
revoke all on function public.my_info_save(text, text, text) from public, anon;
grant execute on function public.my_info_save(text, text, text) to authenticated;

-- the published files as an administrative user with the "files" scope sees them
create or replace function public.viewer_files() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f->'id', 'title', f->'title', 'cat', f->'cat', 'ver', f->'ver', 'date', f->'date', 'file', f->'file', 'skills', f->'skills')), '[]'::jsonb)
  from public.docs d, jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) f
  where d.col = 'flow' and d.id = 'files' and 'files' = any(public.my_scopes())
    and (coalesce(f->'aud'->>'exp', '') = 'true' or coalesce(f->'aud'->>'comp', '') = 'true')
    and (coalesce(f->>'exp', '') = '' or f->>'exp' >= to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'))
$$;
revoke all on function public.viewer_files() from public, anon;
grant execute on function public.viewer_files() to authenticated;

drop policy if exists files_read_viewer on storage.objects;
create policy files_read_viewer on storage.objects for select to authenticated
  using (bucket_id = 'files' and public.my_role() = 'viewer' and position(objects.name in public.viewer_files()::text) > 0);

-- the reduced copy now follows the scopes: names of competitors only with "comps", the plan and its prices only
-- with "plan", the published files only with "files". Mobiles, e-mails, passports, notes and test content: never.
create or replace function public.viewer_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc text[]; nm boolean;
begin
  if coalesce(public.my_role(), '') <> 'viewer' then return jsonb_build_object('ok', false); end if;
  sc := public.my_scopes(); nm := 'comps' = any(sc);
  return jsonb_build_object('ok', true, 'scopes', to_jsonb(sc),
    'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', case when nm then d.data->'nameAr' end, 'nameEn', case when nm then d.data->'nameEn' end,
        'institution', case when nm then d.data->'institution' end, 'region', d.data->'region', 'birthYear', d.data->'birthYear',
        'skill', d.data->'skill', 'stage', d.data->'stage', 'status', d.data->'status', 'activated', d.data->'activated', 'actAt', d.data->'actAt',
        'res', d.data->'res', 'exStage', d.data->'exStage', 'exReason', case when nm then d.data->'exReason' end, 'exAt', d.data->'exAt'))))
      from public.docs d where d.col = 'competitors'), '[]'::jsonb),
    'experts', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_strip_nulls(jsonb_build_object(
        'nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'skill', d.data->'skill', 'status', d.data->'status', 'institution', d.data->'institution'))))
      from public.docs d where d.col = 'experts' and d.data->>'status' = 'approved'), '[]'::jsonb),
    'flow', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data',
        case when split_part(d.id, '__', 1) = 'xprof' then jsonb_strip_nulls(jsonb_build_object('nameAr', d.data->'nameAr', 'nameEn', d.data->'nameEn', 'org', d.data->'org', 'ppExp', d.data->'ppExp',
                 'phone', case when coalesce(d.data->>'phone', '') <> '' then 'true'::jsonb end, 'cv', case when d.data ? 'cv' then 'true'::jsonb end))
             else public.flow_reduced(d.id, d.data) end))
      from public.docs d where d.col = 'flow'
        and (split_part(d.id, '__', 1) in ('ws', 'cut', 'kt', 'prt', 'prs', 'train', 'trs', 'grade', 'trlist', 'xtdone', 'xprof')
             or d.id in ('xtasks', 'kpiset', 'reg', 'events', 'spset', 'trset', 'hosts'))), '[]'::jsonb),
    'files', case when 'files' = any(sc) then public.viewer_files() else '[]'::jsonb end,
    'plans', case when 'plan' = any(sc) then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'plans'), '[]'::jsonb) else '[]'::jsonb end,
    'prices', case when 'plan' = any(sc) then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'prices'), '[]'::jsonb) else '[]'::jsonb end,
    'natlist', case when 'plan' = any(sc) then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'natlist'), '[]'::jsonb) else '[]'::jsonb end,
    'boq', case when 'plan' = any(sc) then coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data)) from public.docs d where d.col = 'boq'), '[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function public.viewer_data() from public, anon;
grant execute on function public.viewer_data() to authenticated;
