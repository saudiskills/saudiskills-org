-- =====================================================================
-- Saudi Skills portal (saudiskills.org) — database schema
-- Run once in a NEW Supabase project: SQL Editor → paste → Run.
-- Roles: admin · od (official delegate) · expert (per skill) · competitor
-- =====================================================================

-- ---------- Profiles (one row per login account) ----------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text not null unique,
  name        text,
  role        text not null check (role in ('admin','od','expert','competitor')),
  skills      text[] not null default '{}',
  cid         text,                       -- competitor document id (role = competitor)
  active      boolean not null default true,
  must_change boolean not null default true,
  temp_set_at timestamptz not null default now(),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ---------- Application documents (same shape the portal already uses) ----------
create table if not exists public.docs (
  col        text not null,
  id         text not null,
  data       jsonb not null default '{}'::jsonb,
  skill      text,     -- derived: which skill the document belongs to (null = shared)
  cid        text,     -- derived: which competitor the document belongs to
  updated_at timestamptz not null default now(),
  primary key (col, id)
);
create index if not exists docs_col_idx   on public.docs (col);
create index if not exists docs_skill_idx on public.docs (skill);
create index if not exists docs_cid_idx   on public.docs (cid);
create unique index if not exists docs_comp_email_uq
  on public.docs (lower(data->>'email')) where col = 'competitors' and coalesce(data->>'email','') <> '';

create table if not exists public.role_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  by_email text, target_email text, action text, detail jsonb
);

-- ---------- Helper functions (who is calling) ----------
create or replace function public.my_profile() returns public.profiles
language sql stable security definer set search_path = public as
$$ select * from public.profiles where id = auth.uid() $$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as
$$ select role from public.profiles where id = auth.uid() and active and not must_change $$;

create or replace function public.my_skills() returns text[]
language sql stable security definer set search_path = public as
$$ select coalesce(skills,'{}') from public.profiles where id = auth.uid() and active and not must_change $$;

create or replace function public.my_cid() returns text
language sql stable security definer set search_path = public as
$$ select cid from public.profiles where id = auth.uid() and active and not must_change $$;

-- ---------- Derive skill / competitor of each document ----------
create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role'];
  keep jsonb;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    seg := string_to_array(new.id, '__'); pre := seg[1];
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  r := public.my_role();
  -- competitors cannot change decision fields (stage, scores, approvals …)
  if r = 'competitor' then
    if tg_op = 'UPDATE' then
      select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
      new.data := (new.data - prot) || keep;
    else
      new.data := new.data - prot;
    end if;
  end if;
  -- public registration: never arrives activated
  if auth.uid() is null then
    new.data := new.data - array['activated','approved','approvedAt','role'];
  end if;
  return new;
end $$;

drop trigger if exists docs_derive_t on public.docs;
create trigger docs_derive_t before insert or update on public.docs
for each row execute function public.docs_derive();

-- ---------- Row Level Security ----------
alter table public.docs     enable row level security;
alter table public.profiles enable row level security;
alter table public.role_log enable row level security;

-- documents everyone (even visitors) may read: registration window and event dates
drop policy if exists docs_public_read on public.docs;
create policy docs_public_read on public.docs for select to anon, authenticated
  using (col = 'flow' and id in ('reg','events'));

-- public registration forms: insert only, never read or update
drop policy if exists docs_public_register on public.docs;
create policy docs_public_register on public.docs for insert to anon, authenticated
  with check (col in ('competitors','experts'));

-- administrator and official delegate: everything
drop policy if exists docs_staff_all on public.docs;
create policy docs_staff_all on public.docs for all to authenticated
  using (public.my_role() in ('admin','od'))
  with check (public.my_role() in ('admin','od'));

-- expert: shared documents and documents of his own skill(s) only
drop policy if exists docs_expert_rw on public.docs;
create policy docs_expert_rw on public.docs for all to authenticated
  using (public.my_role() = 'expert' and col <> 'audit' and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and id in ('roles')))
  with check (public.my_role() = 'expert' and (skill is null or skill = any(public.my_skills()))
         and col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq'));

drop policy if exists docs_expert_audit_read on public.docs;
create policy docs_expert_audit_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col = 'audit' and skill = any(public.my_skills()));

-- competitor: own record, own submissions, and shared material of his skill
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and (skill is null or skill = any(public.my_skills()))
           and split_part(id,'__',1) not in ('roles','part','team','exreq','xtasks','xtdone','jrexp','grade','cut','evskills','prt','prep'))));

drop policy if exists docs_comp_write on public.docs;
create policy docs_comp_write on public.docs for insert to authenticated
  with check (public.my_role() = 'competitor' and (
          (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and split_part(id,'__',1) = 'fread')));

drop policy if exists docs_comp_update on public.docs;
create policy docs_comp_update on public.docs for update to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and split_part(id,'__',1) = 'fread')))
  with check (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and split_part(id,'__',1) = 'fread')));

-- profiles: each user reads his own; administrator reads all (changes go through the server function)
drop policy if exists prof_self on public.profiles;
create policy prof_self on public.profiles for select to authenticated using (id = auth.uid());
drop policy if exists prof_admin on public.profiles;
create policy prof_admin on public.profiles for select to authenticated using (public.my_role() = 'admin');
drop policy if exists rlog_admin on public.role_log;
create policy rlog_admin on public.role_log for select to authenticated using (public.my_role() = 'admin');

-- ---------- Public "track my application" (email + last 4 digits of mobile) ----------
create or replace function public.track_lookup(p_email text, p_last4 text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', d.id) || (d.data - array['passport','nationalId','idNumber','notes'])
  from public.docs d
  where d.col = 'competitors'
    and lower(d.data->>'email') = lower(trim(p_email))
    and right(regexp_replace(coalesce(d.data->>'phone',''), '\D', '', 'g'), 4) = p_last4
    and p_last4 ~ '^\d{4}$'
  limit 1
$$;
grant execute on function public.track_lookup(text,text) to anon, authenticated;

-- ---------- Realtime ----------
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'docs') then
    alter publication supabase_realtime add table public.docs;
  end if;
end $$;

-- ---------- File storage (private bucket, signed links only) ----------
insert into storage.buckets (id, name, public) values ('files','files', false) on conflict (id) do nothing;

drop policy if exists files_upload on storage.objects;
create policy files_upload on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'files');
drop policy if exists files_read_staff on storage.objects;
create policy files_read_staff on storage.objects for select to authenticated
  using (bucket_id = 'files' and public.my_role() in ('admin','od','expert'));
drop policy if exists files_read_owner on storage.objects;
create policy files_read_owner on storage.objects for select to authenticated
  using (bucket_id = 'files' and owner = auth.uid());
drop policy if exists files_read_shared on storage.objects;
create policy files_read_shared on storage.objects for select to authenticated
  using (bucket_id = 'files' and public.my_role() = 'competitor' and (storage.foldername(name))[1] = 'shared');

-- ---------- API grants (Row Level Security above still decides every row) ----------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.docs to anon, authenticated;
grant select on public.profiles, public.role_log to authenticated;
revoke insert, update, delete on public.profiles, public.role_log from anon, authenticated;
grant execute on function public.my_role(), public.my_skills(), public.my_cid(), public.my_profile() to anon, authenticated;

-- ---------- Server role (Netlify functions use the secret key = service_role) ----------
-- New Supabase projects do not grant table privileges to service_role automatically.
grant usage on schema public to service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;
-- Self-service password change without the server key.
-- The signed-in user sets his own new password; the database enforces the rules.
create or replace function public.change_my_password(p_new text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare pr public.profiles; cur text; rec boolean;
begin
  if auth.uid() is null then return 'forbidden'; end if;
  select * into pr from public.profiles where id = auth.uid();
  if pr.id is null or not pr.active then return 'forbidden'; end if;
  if p_new is null or length(p_new) < 8 or p_new !~ '[A-Za-z]' or p_new !~ '[0-9]' or p_new !~ '[^A-Za-z0-9]' then return 'weak'; end if;
  select encrypted_password into cur from auth.users where id = auth.uid();
  if cur is not null and extensions.crypt(p_new, cur) = cur then return 'same_as_initial'; end if;
  rec := coalesce(auth.jwt()->'amr', '[]'::jsonb) @> '[{"method":"recovery"}]'::jsonb;
  if pr.must_change and now() - pr.temp_set_at > interval '72 hours' and not rec then return 'temp_expired'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_new, extensions.gen_salt('bf')), updated_at = now() where id = auth.uid();
  update public.profiles set must_change = false, updated_at = now() where id = auth.uid();
  insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_changed', jsonb_build_object('via', 'rpc', 'recovery', rec));
  return 'ok';
end $$;
revoke all on function public.change_my_password(text) from public, anon;
grant execute on function public.change_my_password(text) to authenticated;
-- Administrator account management inside the database (no server key needed).
-- Every function checks that the caller is an active administrator.
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.active and not p.must_change) $$;

create or replace function public.admin_list_users()
returns table (id uuid, email text, name text, role text, skills text[], cid text, active boolean,
               must_change boolean, temp_set_at timestamptz, created_at timestamptz, last_sign_in_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return query
    select p.id, p.email, p.name, p.role, p.skills, p.cid, p.active, p.must_change, p.temp_set_at, p.created_at, u.last_sign_in_at
    from public.profiles p left join auth.users u on u.id = p.id
    order by p.created_at desc;
end $$;

-- p_action: role | skills | enable | disable
create or replace function public.admin_bulk(p_ids uuid[], p_action text, p_role text default null, p_skills text[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles; done int := 0; skipped jsonb := '[]'::jsonb;
        sk text[]; c_id text; c_skill text; n_admin int;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  select * into me from public.profiles where id = auth.uid();
  if p_action not in ('role', 'skills', 'enable', 'disable') then return jsonb_build_object('error', 'action'); end if;
  if p_action = 'role' and coalesce(p_role, '') not in ('admin', 'od', 'expert', 'competitor') then return jsonb_build_object('error', 'role'); end if;
  if p_skills is not null then p_skills := array(select distinct trim(x) from unnest(p_skills) x where trim(x) <> ''); end if;

  for t in select * from public.profiles where id = any(p_ids) loop
    if t.id = me.id and (p_action = 'disable' or (p_action = 'role' and p_role <> 'admin')) then
      skipped := skipped || jsonb_build_object('email', t.email, 'why', 'self'); continue;
    end if;
    if t.role = 'admin' and (p_action = 'disable' or (p_action = 'role' and p_role <> 'admin')) then
      select count(*) into n_admin from public.profiles where role = 'admin' and active and id <> t.id;
      if n_admin < 1 then skipped := skipped || jsonb_build_object('email', t.email, 'why', 'last_admin'); continue; end if;
    end if;

    if p_action in ('enable', 'disable') then
      update public.profiles set active = (p_action = 'enable'), updated_at = now() where id = t.id;
    elsif p_action = 'skills' then
      update public.profiles set skills = coalesce(p_skills, '{}'), updated_at = now() where id = t.id;
    elsif p_role = 'expert' then
      sk := case when coalesce(array_length(p_skills, 1), 0) > 0 then p_skills end;
      if sk is null then
        select array_agg(distinct d.data->>'skill') into sk from public.docs d
        where d.col = 'experts' and lower(d.data->>'email') = lower(t.email) and coalesce(d.data->>'skill', '') <> '';
      end if;
      if sk is null and t.role = 'expert' then sk := t.skills; end if;
      if sk is null or coalesce(array_length(sk, 1), 0) = 0 then
        skipped := skipped || jsonb_build_object('email', t.email, 'why', 'no_skill'); continue;
      end if;
      update public.profiles set role = 'expert', skills = sk, cid = null, updated_at = now() where id = t.id;
    elsif p_role = 'competitor' then
      c_id := null; c_skill := null;
      select d.id, d.data->>'skill' into c_id, c_skill from public.docs d
      where d.col = 'competitors' and lower(d.data->>'email') = lower(t.email) limit 1;
      if c_id is null then
        skipped := skipped || jsonb_build_object('email', t.email, 'why', 'no_record'); continue;
      end if;
      update public.profiles set role = 'competitor', cid = c_id, skills = case when c_skill is null then '{}'::text[] else array[c_skill] end, updated_at = now() where id = t.id;
    else
      update public.profiles set role = p_role, cid = null, skills = '{}', updated_at = now() where id = t.id;
    end if;

    insert into public.role_log(by_email, target_email, action, detail)
    values (me.email, t.email, p_action, jsonb_strip_nulls(jsonb_build_object('role', p_role, 'skills', p_skills)));
    done := done + 1;
  end loop;
  return jsonb_build_object('done', done, 'skipped', skipped);
end $$;

-- Set a temporary password for one or more users; they must change it at next sign-in.
create or replace function public.admin_set_password(p_ids uuid[], p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles; t public.profiles; done int := 0; skipped jsonb := '[]'::jsonb;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  if p_password is null or length(p_password) < 8 or p_password !~ '[A-Za-z]' or p_password !~ '[0-9]' or p_password !~ '[^A-Za-z0-9]' then
    return jsonb_build_object('error', 'weak');
  end if;
  select * into me from public.profiles where id = auth.uid();
  for t in select * from public.profiles where id = any(p_ids) loop
    if t.id = me.id then skipped := skipped || jsonb_build_object('email', t.email, 'why', 'self'); continue; end if;
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now() where id = t.id;
    update public.profiles set must_change = true, temp_set_at = now(), updated_at = now() where id = t.id;
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'set_password', '{}'::jsonb);
    done := done + 1;
  end loop;
  return jsonb_build_object('done', done, 'skipped', skipped);
end $$;

revoke all on function public.is_admin(), public.admin_list_users(), public.admin_bulk(uuid[], text, text, text[]), public.admin_set_password(uuid[], text) from public, anon;
grant execute on function public.is_admin(), public.admin_list_users(), public.admin_bulk(uuid[], text, text, text[]), public.admin_set_password(uuid[], text) to authenticated;
-- =====================================================================
-- Security hardening (2026-11-30). Safe to re-run.
-- =====================================================================

-- ---------- 1+3. Derive trigger: public registrations cannot set decision fields;
--                 knowledge-test answer keys never live in the document competitors read ----------
create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role'];
  keep jsonb; api boolean;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    seg := string_to_array(new.id, '__'); pre := seg[1];
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
    end if;
    -- the answer key is stored only in ktk__<skill>; strip it from the test document
    if pre = 'kt' and jsonb_typeof(new.data->'questions') = 'array' then
      new.data := jsonb_set(new.data, '{questions}', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(new.data->'questions') q), '[]'::jsonb));
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  if r = 'competitor' and tg_op = 'UPDATE' then
    -- competitors cannot change decision fields (stage, scores, approvals …)
    select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
    new.data := (new.data - prot) || keep;
  elsif api and (r is null or r = 'competitor') then
    -- visitors, accounts without an active role, and competitors creating records:
    -- never arrive approved / activated / at a later stage
    if new.col in ('competitors', 'experts') then
      keep := case when new.data ? 'skill' then jsonb_build_object('skill', new.data->'skill') else '{}'::jsonb end;
      new.data := (new.data - prot) - array['exAt','exReason','exStage','res'] || keep;
      if new.col = 'competitors' then new.data := new.data || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif tg_op = 'INSERT' then
      new.data := new.data - prot;
    end if;
  end if;
  return new;
end $$;

-- competitors cannot read the answer key
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and (skill is null or skill = any(public.my_skills()))
           and split_part(id,'__',1) not in ('roles','part','team','exreq','xtasks','xtdone','jrexp','grade','cut','evskills','prt','prep','ktk'))));

-- ---------- 2. Track my application: few fields only + attempt limit ----------
create table if not exists public.track_tries (email text not null, at timestamptz not null default now());
create index if not exists track_tries_i on public.track_tries (email, at);
alter table public.track_tries enable row level security;
revoke all on public.track_tries from anon, authenticated;

create or replace function public.track_lookup(p_email text, p_last4 text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare e text := lower(trim(coalesce(p_email, ''))); d public.docs; n int;
begin
  if e = '' or coalesce(p_last4, '') !~ '^\d{4}$' then return null; end if;
  delete from public.track_tries where at < now() - interval '1 day';
  select count(*) into n from public.track_tries where email = e and at > now() - interval '15 minutes';
  if n >= 5 then return null; end if;                      -- locked for 15 minutes after 5 wrong attempts
  select * into d from public.docs x
  where x.col = 'competitors' and lower(x.data->>'email') = e
    and right(regexp_replace(coalesce(x.data->>'phone',''), '\D', '', 'g'), 4) = p_last4
  limit 1;
  if d.id is null then insert into public.track_tries(email) values (e); return null; end if;
  return jsonb_build_object('id', d.id) || coalesce((select jsonb_object_agg(k, d.data->k) from unnest(array[
    'nameAr','nameEn','skill','stage','status','activated','email','region','res','exAt','exReason','exStage']) k where d.data ? k), '{}'::jsonb);
end $$;
revoke all on function public.track_lookup(text,text) from public;
grant execute on function public.track_lookup(text,text) to anon, authenticated;

-- ---------- 4+5. Files: where each role may upload, and who may open what ----------
update storage.buckets set file_size_limit = 52428800 where id = 'files';

drop policy if exists files_upload on storage.objects;
drop policy if exists files_upload_public on storage.objects;
create policy files_upload_public on storage.objects for insert to anon
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = 'reg'
              and lower(storage.extension(name)) in ('pdf','jpg','jpeg','png','webp','doc','docx'));
drop policy if exists files_upload_user on storage.objects;
create policy files_upload_user on storage.objects for insert to authenticated
  with check (bucket_id = 'files'
              and lower(storage.extension(name)) not in ('html','htm','xhtml','svg','js','mjs','exe','bat','cmd','sh','php','msi','scr')
              and ( (public.my_role() in ('admin','od','expert') and (storage.foldername(name))[1] = 'shared')
                 or (public.my_role() = 'competitor' and (storage.foldername(name))[1] = 'c') ));

drop policy if exists files_read_staff on storage.objects;
create policy files_read_staff on storage.objects for select to authenticated
  using (bucket_id = 'files' and public.my_role() in ('admin','od'));
drop policy if exists files_read_shared on storage.objects;
drop policy if exists files_read_ref on storage.objects;
-- experts and competitors open a file only if a document THEY are allowed to read links to it
create policy files_read_ref on storage.objects for select to authenticated
  using (bucket_id = 'files' and public.my_role() in ('expert','competitor')
         and exists (select 1 from public.docs d where position(objects.name in d.data::text) > 0));

-- ---------- 6+9. Accounts: created inside the database with a random one-time password;
--                 setting a password or disabling an account ends its open sessions ----------
create or replace function public.gen_temp_password() returns text
language sql volatile security definer set search_path = public, extensions as
$$ select 'Ss' || encode(extensions.gen_random_bytes(5), 'hex') || '#' || (10 + floor(random() * 90))::int $$;
revoke all on function public.gen_temp_password() from public, anon, authenticated;

create or replace function public.end_sessions(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  begin delete from auth.sessions where user_id = p_id; exception when others then null; end;
end $$;
revoke all on function public.end_sessions(uuid) from public, anon, authenticated;

create or replace function public.admin_create_user(p_email text, p_name text, p_role text, p_skills text[] default null, p_cid text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles; e text := lower(trim(coalesce(p_email, ''))); uid uuid := gen_random_uuid(); pw text; sk text[]; c_id text := p_cid; c_skill text;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  select * into me from public.profiles where id = auth.uid();
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('error', 'email'); end if;
  if coalesce(p_role, '') not in ('admin','od','expert','competitor') then return jsonb_build_object('error', 'role'); end if;
  if exists (select 1 from auth.users where lower(email) = e) then return jsonb_build_object('error', 'exists'); end if;
  sk := array(select distinct trim(x) from unnest(coalesce(p_skills, '{}')) x where trim(x) <> '');
  if p_role = 'expert' then
    if coalesce(array_length(sk, 1), 0) = 0 then
      select array_agg(distinct d.data->>'skill') into sk from public.docs d where d.col = 'experts' and lower(d.data->>'email') = e and coalesce(d.data->>'skill','') <> '';
    end if;
    if sk is null or coalesce(array_length(sk, 1), 0) = 0 then return jsonb_build_object('error', 'no_skill'); end if;
    c_id := null;
  elsif p_role = 'competitor' then
    if c_id is null then select d.id into c_id from public.docs d where d.col = 'competitors' and lower(d.data->>'email') = e limit 1; end if;
    select d.data->>'skill' into c_skill from public.docs d where d.col = 'competitors' and d.id = c_id;
    if c_id is null or not found then return jsonb_build_object('error', 'no_record'); end if;
    sk := case when c_skill is null then '{}'::text[] else array[c_skill] end;
  else sk := '{}'; c_id := null;
  end if;
  pw := public.gen_temp_password();
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                          created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', e, extensions.crypt(pw, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now(), '', '', '', '');
  insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true, 'phone_verified', false), 'email', uid::text, null, now(), now());
  insert into public.profiles (id, email, name, role, skills, cid, active, must_change, temp_set_at)
  values (uid, e, left(coalesce(p_name, ''), 120), p_role, sk, c_id, true, true, now());
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, e, 'create', jsonb_build_object('role', p_role, 'skills', sk));
  return jsonb_build_object('ok', true, 'id', uid, 'email', e, 'password', pw);
end $$;

-- p_password null => a random one-time password per user (returned once to the administrator)
drop function if exists public.admin_set_password(uuid[], text);
create or replace function public.admin_set_password(p_ids uuid[], p_password text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles; t public.profiles; done int := 0; skipped jsonb := '[]'::jsonb; given jsonb := '[]'::jsonb; pw text;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  if p_password is not null and (length(p_password) < 8 or p_password !~ '[A-Za-z]' or p_password !~ '[0-9]' or p_password !~ '[^A-Za-z0-9]') then
    return jsonb_build_object('error', 'weak');
  end if;
  select * into me from public.profiles where id = auth.uid();
  for t in select * from public.profiles where id = any(p_ids) loop
    if t.id = me.id then skipped := skipped || jsonb_build_object('email', t.email, 'why', 'self'); continue; end if;
    pw := coalesce(p_password, public.gen_temp_password());
    update auth.users set encrypted_password = extensions.crypt(pw, extensions.gen_salt('bf')), updated_at = now() where id = t.id;
    update public.profiles set must_change = true, temp_set_at = now(), updated_at = now() where id = t.id;
    perform public.end_sessions(t.id);
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'set_password', '{}'::jsonb);
    if p_password is null then given := given || jsonb_build_object('email', t.email, 'password', pw); end if;
    done := done + 1;
  end loop;
  return jsonb_build_object('done', done, 'skipped', skipped, 'passwords', given);
end $$;

create or replace function public.admin_sessions_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.active and not new.active then perform public.end_sessions(new.id); end if;
  return new;
end $$;
drop trigger if exists profiles_sessions_t on public.profiles;
create trigger profiles_sessions_t after update on public.profiles for each row execute function public.admin_sessions_guard();

revoke all on function public.admin_create_user(text, text, text, text[], text), public.admin_set_password(uuid[], text) from public, anon;
grant execute on function public.admin_create_user(text, text, text, text[], text), public.admin_set_password(uuid[], text) to authenticated;
-- =====================================================================
-- Security hardening, round 2 (2026-11-30). Safe to re-run.
-- =====================================================================
create table if not exists public.reg_tries (at timestamptz not null default now());
alter table public.reg_tries enable row level security;
revoke all on public.reg_tries from anon, authenticated;

create or replace function public.now_iso() returns text language sql stable as
$$ select to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') $$;
create or replace function public.now_riyadh() returns text language sql stable as
$$ select to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD"T"HH24:MI') $$;
-- is "now" inside a window whose ends are 'YYYY-MM-DD' or 'YYYY-MM-DDTHH:MM' (Riyadh time)?
create or replace function public.win_open(p_from text, p_to text) returns boolean language sql stable as
$$ select coalesce(p_from,'') <> '' and coalesce(p_to,'') <> ''
          and left(public.now_riyadh(), length(p_from)) >= p_from and left(public.now_riyadh(), length(p_to)) <= p_to $$;

create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role','raw'];
  keep jsonb; api boolean; untrusted boolean; n int; ex boolean := false; t jsonb; mins numeric; started timestamptz;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  seg := string_to_array(new.id, '__'); pre := seg[1];
  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  untrusted := api and (r is null or r = 'competitor');

  if untrusted then
    if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
    new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;      -- no markup from the public
  end if;

  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre = 'exreq' then
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
    end if;
    if pre = 'kt' and jsonb_typeof(new.data->'questions') = 'array' then
      new.data := jsonb_set(new.data, '{questions}', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(new.data->'questions') q), '[]'::jsonb));
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  -- public registration flood limit
  if api and r is null and tg_op = 'INSERT' and new.col in ('competitors','experts') then
    delete from public.reg_tries where at < now() - interval '1 hour';
    select count(*) into n from public.reg_tries where at > now() - interval '10 minutes';
    if n >= 60 then raise exception 'too many registrations, try later'; end if;
    insert into public.reg_tries default values;
  end if;

  -- an upsert first passes here as INSERT even when the row exists; the UPDATE pass then applies the rules
  if tg_op = 'INSERT' and r = 'competitor' and new.col = 'flow' and pre in ('kta','prs') then
    ex := exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id);
  end if;
  if ex then
    null;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'kta' then
    -- knowledge test attempt: server clock, one attempt, locked after submit or when time is up
    select d.data into t from public.docs d where d.col = 'flow' and d.id = 'kt__' || seg[2];
    mins := coalesce(nullif(t->>'minutes','')::numeric, 60);
    if tg_op = 'INSERT' then
      if t is null or t->>'status' <> 'published' or not public.win_open(t->>'from', t->>'to') then raise exception 'test not available'; end if;
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso(), 'choices', '{}'::jsonb, 'done', false);
    elsif coalesce((old.data->>'done')::boolean, false) then
      new.data := old.data;
    else
      started := (old.data->>'startedAt')::timestamptz;
      if now() > started + (mins * interval '1 minute') + interval '2 minutes' or t->>'status' <> 'published' then
        new.data := old.data || jsonb_build_object('done', true, 'at', public.now_iso());
      elsif coalesce((new.data->>'done')::boolean, false) then
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end, 'done', true, 'at', public.now_iso());
      else
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end);
      end if;
    end if;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'prs' then
    -- practical test submission: server clock for start and hand-in; nothing else is the competitor's to set
    if tg_op = 'INSERT' then
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso());
    else
      keep := old.data;
      if not (old.data ? 'startedAt') then keep := keep || jsonb_build_object('startedAt', public.now_iso()); end if;
      if new.data ? 'file' and (new.data->'file') is distinct from (old.data->'file') then
        keep := keep || jsonb_build_object('file', new.data->'file', 'at', public.now_iso());
      end if;
      new.data := keep;
    end if;
  elsif r = 'competitor' and tg_op = 'UPDATE' then
    select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
    new.data := (new.data - prot) || keep;
  elsif untrusted then
    if new.col in ('competitors', 'experts') then
      keep := case when new.data ? 'skill' then jsonb_build_object('skill', new.data->'skill') else '{}'::jsonb end;
      new.data := (new.data - prot) - array['exAt','exReason','exStage','res'] || keep;
      if new.col = 'competitors' then new.data := new.data || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif tg_op = 'INSERT' then
      new.data := new.data - prot;
    end if;
  end if;
  return new;
end $$;

-- ---------- expert: reads as before; writes only his skill's documents (no global settings) ----------
drop policy if exists docs_expert_rw on public.docs;
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col <> 'audit' and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and id in ('roles')));
create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;
drop policy if exists docs_expert_insert on public.docs;
create policy docs_expert_insert on public.docs for insert to authenticated with check (public.expert_may_write(col, id, skill));
drop policy if exists docs_expert_update on public.docs;
create policy docs_expert_update on public.docs for update to authenticated
  using (col <> 'audit' and public.expert_may_write(col, id, skill)) with check (public.expert_may_write(col, id, skill));
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col <> 'audit' and public.expert_may_write(col, id, skill));

-- ---------- competitor: tests are readable only while published and inside their window ----------
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and (skill is null or skill = any(public.my_skills()))
           and split_part(id,'__',1) not in ('roles','part','team','exreq','xtasks','xtdone','jrexp','grade','cut','evskills','prt','prep','ktk','kt'))
       or (col = 'flow' and split_part(id,'__',1) in ('kt','prt') and skill = any(public.my_skills())
           and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))));
-- =====================================================================
-- Security hardening, round 3 (2026-12-01). Safe to re-run.
-- =====================================================================
-- 6. table privileges: only what the policies need
revoke all on public.profiles, public.role_log from anon;
revoke truncate, references, trigger on public.docs, public.profiles, public.role_log from anon, authenticated;

-- 9. expert does not read assistant-expert contacts or delegation lists
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col <> 'audit' and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team')));

-- 5. visitors: limit on the number of uploaded files
create or replace function public.public_upload_ok() returns boolean
language sql volatile security definer set search_path = public as
$$ select (select count(*) from storage.objects o where o.bucket_id = 'files' and o.owner is null and o.created_at > now() - interval '10 minutes') < 120 $$;
revoke all on function public.public_upload_ok() from public;
grant execute on function public.public_upload_ok() to anon;
drop policy if exists files_upload_public on storage.objects;
create policy files_upload_public on storage.objects for insert to anon
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = 'reg'
              and lower(storage.extension(name)) in ('pdf','jpg','jpeg','png','webp','doc','docx')
              and public.public_upload_ok());

-- 4. competitor cannot change identity / eligibility fields once past the eligibility stage (email: never)
create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility' then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists docs_zcomp_lock_t on public.docs;
create trigger docs_zcomp_lock_t before update on public.docs for each row execute function public.comp_lock();

-- 1. backup: the administrator downloads everything as one file
create or replace function public.admin_export() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'exported_at', now(),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('col', col, 'id', id, 'data', data, 'updated_at', updated_at)) from public.docs), '[]'::jsonb),
    'profiles', coalesce((select jsonb_agg(to_jsonb(p)) from public.profiles p), '[]'::jsonb),
    'role_log', coalesce((select jsonb_agg(to_jsonb(l)) from public.role_log l), '[]'::jsonb),
    'files', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'created_at', created_at)) from storage.objects where bucket_id = 'files'), '[]'::jsonb));
end $$;
revoke all on function public.admin_export() from public, anon;
grant execute on function public.admin_export() to authenticated;
-- Management tasks (col = 'mtasks'): administrator and official delegate only.
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team')));

-- ===== Round 5 (security_hardening5.sql) =====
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

-- ===== Round 6 (security_hardening6.sql) =====
-- Round 6 (1 Dec 2026): narrower expert writes, storage size cap, visitor grants.

-- 1) Expert: competitor/expert records only inside his own skill(s) (never records without a skill).
create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;

--    Expert never deletes competitor/expert records.
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col not in ('audit','competitors','experts') and public.expert_may_write(col, id, skill));

-- 2) Expert guard (runs after docs_derive): an expert's registration outside his skill is treated as a
--    public registration; an expert cannot change the status of an expert record.
create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' or new.col not in ('competitors', 'experts') then return new; end if;
  if tg_op = 'INSERT' then
    if new.skill is null or not (new.skill = any(public.my_skills())) then
      if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
      new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;
      if new.col = 'competitors' then new.data := (new.data - 'status') || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif new.col = 'experts' then
      new.data := new.data || '{"status":"nominated"}'::jsonb;
    end if;
  elsif tg_op = 'UPDATE' and new.col = 'experts' then
    if old.data ? 'status' then new.data := jsonb_set(new.data, '{status}', old.data->'status');
    else new.data := new.data - 'status'; end if;
  end if;
  return new;
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;
drop trigger if exists docs_zexpert_guard_t on public.docs;
create trigger docs_zexpert_guard_t before insert or update on public.docs
  for each row execute function public.expert_guard();

-- 3) Storage: 25 MB per file (the bucket limit applies to everyone; visitors are further limited to
--    the registration folder and to pdf / image / Word by policy).
update storage.buckets set file_size_limit = 26214400 where id = 'files';

-- 4) Visitors need insert (registration) and select (public documents) only.
revoke update, delete, truncate on public.docs from anon;

-- ===== Round 7 (security_hardening7.sql) =====
-- Round 7 (1 Dec 2026): an expert reads only the competition plans that include one of his skills.
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));

-- ===== Round 8 (security_hardening8.sql) =====
-- Round 8 (1 Dec 2026): equipment template, bills of quantities and price list are open to an expert
-- only for his own skill and only while preparation is delegated to it (flow/prep__<skill>.open, from date).
create or replace function public.prep_open(p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'prep__' || p_skill
                 and coalesce((d.data->>'open')::boolean, false)
                 and (coalesce(d.data->>'from','') = '' or (d.data->>'from') <= to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD')))
$$;
revoke all on function public.prep_open(text) from public, anon;
grant execute on function public.prep_open(text) to authenticated;

create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq','natlist')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              when p_col in ('boq','natlist') then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col not in ('natlist','boq') or (skill is not null and public.prep_open(skill)))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));

create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text;
begin
  -- skill of equipment / quantity documents comes from their id (for every caller)
  if new.col = 'natlist' then new.skill := new.id;
  elsif new.col = 'boq' then new.skill := nullif(split_part(new.id, '__', 3), ''); end if;

  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' then return new; end if;

  if new.col in ('competitors', 'experts') then
    if tg_op = 'INSERT' then
      if new.skill is null or not (new.skill = any(public.my_skills())) then
        if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
        new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;
        if new.col = 'competitors' then new.data := (new.data - 'status') || '{"stage":"eligibility"}'::jsonb;
        else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
      elsif new.col = 'experts' then
        new.data := new.data || '{"status":"nominated"}'::jsonb;
      end if;
    elsif tg_op = 'UPDATE' and new.col = 'experts' then
      if old.data ? 'status' then new.data := jsonb_set(new.data, '{status}', old.data->'status');
      else new.data := new.data - 'status'; end if;
    end if;

  elsif new.col in ('natlist', 'boq') then
    -- the expert fills and submits; approval belongs to the administrator / delegate, and approved documents are locked
    if tg_op = 'UPDATE' and old.data->>'status' = 'approved' then raise exception 'locked'; end if;
    if new.data->>'status' = 'approved' then
      new.data := jsonb_set(new.data, '{status}', to_jsonb(case when tg_op = 'UPDATE' then coalesce(old.data->>'status', 'draft') else 'draft' end));
    end if;

  elsif new.col = 'flow' then
    pre := split_part(new.id, '__', 1);
    if pre = 'prep' then
      -- delegation (open / from) and approval are not the expert's to set
      if tg_op = 'UPDATE' then
        if old.data->>'status' = 'approved' then raise exception 'locked'; end if;
        new.data := (new.data - 'open' - 'from') || jsonb_strip_nulls(jsonb_build_object('open', old.data->'open', 'from', old.data->'from'));
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(old.data->>'status', 'draft'))); end if;
      else
        new.data := new.data || '{"open":false,"from":""}'::jsonb;
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', '"draft"'); end if;
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;

-- ===== Round 9 (security_hardening9.sql) =====
-- Round 9 (1 Dec 2026): files up to 50 MB stay in the site storage (larger ones go to Google Drive from the page);
-- the administrator and the official delegate may upload any file type.
update storage.buckets set file_size_limit = 52428800 where id = 'files';
drop policy if exists files_upload_user on storage.objects;
create policy files_upload_user on storage.objects for insert to authenticated
  with check (bucket_id = 'files'
              and ( (public.my_role() in ('admin','od') and (storage.foldername(name))[1] = 'shared')
                 or (lower(storage.extension(name)) not in ('html','htm','xhtml','svg','js','mjs','exe','bat','cmd','sh','php','msi','scr')
                     and ( (public.my_role() = 'expert' and (storage.foldername(name))[1] = 'shared')
                        or (public.my_role() = 'competitor' and (storage.foldername(name))[1] = 'c') )) ));
-- =====================================================================
-- Security hardening, round 10 (1 Dec 2026) — independent security review. Safe to re-run.
-- =====================================================================

-- ---------- 1. document ids can never carry quotes, markup or spaces ----------
alter table public.docs drop constraint if exists docs_id_fmt;
alter table public.docs add constraint docs_id_fmt check (id !~ '[''"<>&\\`[:space:]]' and length(id) between 1 and 200);

-- ---------- 5. registration limits per visitor address (hashed, kept one day) ----------
alter table public.reg_tries add column if not exists ip_hash text;
create index if not exists reg_tries_ip_i on public.reg_tries (ip_hash, at);
create or replace function public.req_ip() returns text
language plpgsql stable security definer set search_path = public as $$
declare h json; v text;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then h := null; end;
  if h is null then return null; end if;
  v := nullif(trim(split_part(coalesce(h->>'cf-connecting-ip', h->>'x-real-ip', ''), ',', 1)), '');
  if v is null then return null; end if;
  return md5('ss:' || v);
end $$;
revoke all on function public.req_ip() from public, anon, authenticated;

-- ---------- 1, 5, 7, 15, 17. derive trigger ----------
create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role','raw'];
  keep jsonb; who jsonb; ip text; api boolean; untrusted boolean; n int; ex boolean := false; t jsonb; mins numeric; started timestamptz;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  seg := string_to_array(new.id, '__'); pre := seg[1];
  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  untrusted := api and (r is null or r = 'competitor');

  -- round 10: document ids are plain tokens for every caller except the administrator / delegate (table constraint covers them)
  if api and coalesce(r, '') not in ('admin', 'od') and new.id !~ '^[A-Za-z0-9_.|:-]{1,160}$' then raise exception 'bad id'; end if;
  if api and new.col in ('competitors', 'experts') and coalesce(new.data->>'skill', '') !~ '^[A-Za-z0-9]{0,8}$' then raise exception 'bad skill'; end if;
  if untrusted then
    if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
    if length(new.data::text) > (case when r is null then 32768 else 262144 end) then raise exception 'too large'; end if;
    new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;      -- no markup from the public
    -- a CV link is only ever a file uploaded through the site
    if new.col = 'competitors' and new.data ? 'cvUrl' and coalesce(new.data->>'cvUrl', '') !~ '^#sbfile:[A-Za-z0-9_./-]{1,200}$' then
      new.data := new.data - 'cvUrl' - 'cvId' - 'cvName';
    end if;
  end if;

  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre = 'exreq' then
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
    end if;
    if pre = 'kt' and jsonb_typeof(new.data->'questions') = 'array' then
      new.data := jsonb_set(new.data, '{questions}', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(new.data->'questions') q), '[]'::jsonb));
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  -- public registration flood limit
  if api and r is null and tg_op = 'INSERT' and new.col in ('competitors','experts') then
    delete from public.reg_tries where at < now() - interval '1 day';
    ip := public.req_ip();
    if ip is not null then
      select count(*) into n from public.reg_tries where ip_hash = ip and at > now() - interval '10 minutes';
      if n >= 6 then raise exception 'too many registrations, try later'; end if;
      select count(*) into n from public.reg_tries where ip_hash = ip;
      if n >= 30 then raise exception 'too many registrations, try later'; end if;
    end if;
    select count(*) into n from public.reg_tries where at > now() - interval '10 minutes';
    if n >= (case when ip is null then 60 else 240 end) then raise exception 'too many registrations, try later'; end if;
    insert into public.reg_tries(ip_hash) values (ip);
  end if;

  -- an upsert first passes here as INSERT even when the row exists; the UPDATE pass then applies the rules
  if tg_op = 'INSERT' and r = 'competitor' and new.col = 'flow' and pre in ('kta','prs') then
    ex := exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id);
  end if;
  if ex then
    null;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'kta' then
    -- knowledge test attempt: server clock, one attempt, locked after submit or when time is up
    select d.data into t from public.docs d where d.col = 'flow' and d.id = 'kt__' || seg[2];
    mins := coalesce(nullif(t->>'minutes','')::numeric, 60);
    if tg_op = 'INSERT' then
      if t is null or t->>'status' <> 'published' or not public.win_open(t->>'from', t->>'to') then raise exception 'test not available'; end if;
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso(), 'choices', '{}'::jsonb, 'done', false);
    elsif coalesce((old.data->>'done')::boolean, false) then
      new.data := old.data;
    else
      started := (old.data->>'startedAt')::timestamptz;
      if now() > started + (mins * interval '1 minute') + interval '2 minutes' or t->>'status' <> 'published' then
        new.data := old.data || jsonb_build_object('done', true, 'at', public.now_iso());
      elsif coalesce((new.data->>'done')::boolean, false) then
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end, 'done', true, 'at', public.now_iso());
      else
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end);
      end if;
    end if;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'prs' then
    -- practical test submission: server clock for start and hand-in; nothing else is the competitor's to set
    if tg_op = 'INSERT' then
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso());
    else
      keep := old.data;
      if not (old.data ? 'startedAt') then keep := keep || jsonb_build_object('startedAt', public.now_iso()); end if;
      if new.data ? 'file' and (new.data->'file') is distinct from (old.data->'file') then
        keep := keep || jsonb_build_object('file', new.data->'file', 'at', public.now_iso());
      end if;
      new.data := keep;
    end if;
  elsif r = 'competitor' and tg_op = 'UPDATE' then
    select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
    new.data := (new.data - prot) || keep;
  elsif untrusted then
    if new.col in ('competitors', 'experts') then
      keep := case when new.data ? 'skill' then jsonb_build_object('skill', new.data->'skill') else '{}'::jsonb end;
      new.data := (new.data - prot) - array['exAt','exReason','exStage','res'] || keep;
      if new.col = 'competitors' then new.data := new.data || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif tg_op = 'INSERT' then
      new.data := new.data - prot;
    end if;
  end if;
  -- round 10: the skill column of a competitor record always follows the (protected) value inside the record
  if new.col = 'competitors' then new.skill := new.data->>'skill'; end if;
  -- round 10: read confirmations: an expert / competitor adds only his own mark and cannot remove anyone's
  if api and r in ('expert', 'competitor') and new.col = 'flow' and pre = 'fread' then
    select coalesce(x.data->'who', '{}'::jsonb) into who from public.docs x where x.col = 'flow' and x.id = new.id;
    who := coalesce(who, '{}'::jsonb);
    select who || coalesce(jsonb_object_agg(k.key, to_jsonb(public.now_iso())), '{}'::jsonb) into who
    from jsonb_each(case when jsonb_typeof(new.data->'who') = 'object' then new.data->'who' else '{}'::jsonb end) k
    where not (who ? k.key)
      and ( (r = 'competitor' and k.key = 'comp:' || public.my_cid())
         or (r = 'expert' and k.key in (select 'exp:' || s from unnest(public.my_skills()) s)) );
    new.data := jsonb_build_object('who', who);
  end if;
  -- round 10: making passport data available to a competitor is the expert's decision
  if api and r = 'competitor' and new.col = 'flow' and pre = 'cpp' then raise exception 'forbidden'; end if;
  return new;
end $$;


-- ---------- 6. expert guard: approvals, activation, competitors' attempts ----------
create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text; cur text;
begin
  -- skill of equipment / quantity documents comes from their id (for every caller)
  if new.col = 'natlist' then new.skill := new.id;
  elsif new.col = 'boq' then new.skill := nullif(split_part(new.id, '__', 3), ''); end if;

  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' then return new; end if;

  -- round 10: account activation is decided by the administrator / delegate only
  if new.col = 'competitors' then
    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt') || jsonb_strip_nulls(jsonb_build_object('activated', old.data->'activated', 'actAt', old.data->'actAt'));
    else
      new.data := new.data - 'activated' - 'actAt';
    end if;
  end if;

  if new.col in ('competitors', 'experts') then
    if tg_op = 'INSERT' then
      if new.skill is null or not (new.skill = any(public.my_skills())) then
        if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
        new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;
        if new.col = 'competitors' then new.data := (new.data - 'status') || '{"stage":"eligibility"}'::jsonb;
        else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
      elsif new.col = 'experts' then
        new.data := new.data || '{"status":"nominated"}'::jsonb;
      end if;
    elsif tg_op = 'UPDATE' and new.col = 'experts' then
      if old.data ? 'status' then new.data := jsonb_set(new.data, '{status}', old.data->'status');
      else new.data := new.data - 'status'; end if;
    end if;

  elsif new.col in ('natlist', 'boq') then
    -- the expert fills and submits; approval belongs to the administrator / delegate, and approved documents are locked
    if tg_op = 'UPDATE' and old.data->>'status' = 'approved' then raise exception 'locked'; end if;
    if new.data->>'status' = 'approved' then
      new.data := jsonb_set(new.data, '{status}', to_jsonb(case when tg_op = 'UPDATE' then coalesce(old.data->>'status', 'draft') else 'draft' end));
    end if;

  elsif new.col = 'flow' then
    pre := split_part(new.id, '__', 1);
    if pre = 'prep' then
      -- delegation (open / from) and approval are not the expert's to set
      if tg_op = 'UPDATE' then
        if old.data->>'status' = 'approved' then raise exception 'locked'; end if;
        new.data := (new.data - 'open' - 'from') || jsonb_strip_nulls(jsonb_build_object('open', old.data->'open', 'from', old.data->'from'));
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(old.data->>'status', 'draft'))); end if;
      else
        new.data := new.data || '{"open":false,"from":""}'::jsonb;
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', '"draft"'); end if;
      end if;
    elsif pre in ('train', 'fin', 'act', 'exreq', 'ex') or (pre = 'cut' and split_part(new.id, '__', 3) <> 'knowledge') then
      -- round 10: the expert submits; approving or rejecting belongs to the administrator / delegate
      select d.data->>'status' into cur from public.docs d where d.col = 'flow' and d.id = new.id;
      if new.data->>'status' in ('approved', 'rejected') and new.data->>'status' is distinct from cur then
        new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(cur, case when pre in ('train', 'fin', 'cut') then 'draft' else 'pending' end)));
        new.data := new.data - 'approvedAt' - 'approvedBy' - 'decidedAt';
      end if;
    elsif pre = 'kta' then
      -- round 10: a competitor's test attempt is never the expert's to write
      if tg_op = 'UPDATE' then new.data := old.data;
      elsif not exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id) then raise exception 'forbidden'; end if;
    elsif pre = 'prs' and tg_op = 'UPDATE' then
      -- round 10: the expert grades; the submitted file and its times stay as the competitor left them
      new.data := (new.data - 'file' - 'at' - 'startedAt') || jsonb_strip_nulls(jsonb_build_object('file', old.data->'file', 'at', old.data->'at', 'startedAt', old.data->'startedAt'));
    end if;
  end if;
  return new;
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;

-- the expert does not delete competitors' attempts or submissions
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col not in ('audit','competitors','experts')
         and not (col = 'flow' and split_part(id,'__',1) in ('kta','prs'))
         and public.expert_may_write(col, id, skill));
revoke execute on function public.expert_may_write(text,text,text) from anon;

-- ---------- 3. published files: each role gets only the files shared with it ----------
create or replace function public.my_files() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(f), '[]'::jsonb)
  from public.docs d, jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) f
  where d.col = 'flow' and d.id = 'files'
    and case public.my_role()
          when 'admin' then true when 'od' then true
          when 'expert' then coalesce(f->'aud'->>'exp', '') = 'true'
          when 'competitor' then coalesce(f->'aud'->>'comp', '') = 'true'
          else false end
    and (public.my_role() in ('admin','od')
         or f->'skills' = '"all"'::jsonb
         or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(f->'skills') = 'array' then f->'skills' else '[]'::jsonb end) s
                    where s = any(public.my_skills())))
    and (public.my_role() in ('admin','od') or coalesce(f->>'exp','') = ''
         or f->>'exp' >= to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'))
$$;
revoke all on function public.my_files() from public, anon;
grant execute on function public.my_files() to authenticated;

-- ---------- 2. competitor: own slice of the final evaluation only ----------
create or replace function public.my_docs() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'data',
           jsonb_build_object('comp', d.data->'comp', 'from', d.data->'from', 'days', d.data->'days', 'hours', d.data->'hours', 'status', d.data->'status')
           || case when d.data->>'status' = 'approved'
                   then jsonb_build_object('scheme', coalesce(d.data->'scheme', '[]'::jsonb),
                                           'marks', jsonb_strip_nulls(jsonb_build_object(public.my_cid(), d.data->'marks'->public.my_cid())))
                   else '{}'::jsonb end)), '[]'::jsonb)
  from public.docs d
  where public.my_role() = 'competitor' and public.my_cid() is not null
    and d.col = 'flow' and split_part(d.id,'__',1) = 'fin' and d.skill = any(public.my_skills())
$$;
revoke all on function public.my_docs() from public, anon;
grant execute on function public.my_docs() to authenticated;

-- competitor reads a fixed list of shared documents (anything new is hidden until listed here)
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and skill is null and id in ('reg','events','hosts','trset','spset','tpl_cv'))
       or (col = 'flow' and cid is null and skill = any(public.my_skills()) and split_part(id,'__',1) in ('ann','train','sp','wsk','ws'))
       or (col = 'flow' and split_part(id,'__',1) = 'fread')
       or (col = 'flow' and split_part(id,'__',1) in ('kt','prt') and skill = any(public.my_skills())
           and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))));

-- expert: the files list itself is hidden (served filtered by my_files)
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col not in ('natlist','boq') or (skill is not null and public.prep_open(skill)))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));

-- ---------- 4, 20. storage: visitors upload to their own small bucket; files open by reference or by the filtered list ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('reg', 'reg', false, 10485760,
        array['application/pdf','image/jpeg','image/png','image/webp','application/msword',
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.public_upload_ok() returns boolean
language sql volatile security definer set search_path = public as
$$ select (select count(*) from storage.objects o where o.bucket_id in ('files','reg') and o.owner is null and o.created_at > now() - interval '10 minutes') < 120
      and (select count(*) from storage.objects o where o.bucket_id in ('files','reg') and o.owner is null and o.created_at > now() - interval '1 day') < 1500 $$;
revoke all on function public.public_upload_ok() from public;
grant execute on function public.public_upload_ok() to anon;

drop policy if exists files_upload_public on storage.objects;
create policy files_upload_public on storage.objects for insert to anon
  with check (bucket_id = 'reg' and (storage.foldername(name))[1] = 'reg'
              and lower(storage.extension(name)) in ('pdf','jpg','jpeg','png','webp','doc','docx')
              and public.public_upload_ok());

drop policy if exists files_read_staff on storage.objects;
create policy files_read_staff on storage.objects for select to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('admin','od'));

drop policy if exists files_read_ref on storage.objects;
create policy files_read_ref on storage.objects for select to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('expert','competitor')
         and (exists (select 1 from public.docs d where position(objects.name in d.data::text) > 0)
              or position(objects.name in public.my_files()::text) > 0));

drop policy if exists files_delete_staff on storage.objects;
create policy files_delete_staff on storage.objects for delete to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('admin','od'));

-- ---------- 12. change log written by the database itself ----------
create table if not exists public.docs_log (
  id bigserial primary key, at timestamptz not null default now(),
  uid uuid, role text, op text, col text, doc_id text, changed text[]);
create index if not exists docs_log_at_i on public.docs_log (at);
alter table public.docs_log enable row level security;
revoke all on public.docs_log from anon, authenticated;

create or replace function public.docs_log_f() returns trigger
language plpgsql security definer set search_path = public as $$
declare ch text[];
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return null; end if;   -- SQL editor / scheduled jobs
  if tg_op = 'UPDATE' then
    if new.data is not distinct from old.data then return null; end if;
    ch := array(select k from jsonb_object_keys(coalesce(old.data, '{}'::jsonb) || coalesce(new.data, '{}'::jsonb)) k
                where old.data->k is distinct from new.data->k limit 40);
  end if;
  insert into public.docs_log(uid, role, op, col, doc_id, changed)
  values (auth.uid(), coalesce(public.my_role(), 'anon'), tg_op,
          case when tg_op = 'DELETE' then old.col else new.col end,
          case when tg_op = 'DELETE' then old.id else new.id end, ch);
  return null;
end $$;
revoke all on function public.docs_log_f() from public, anon, authenticated;
drop trigger if exists docs_zz_log_t on public.docs;
create trigger docs_zz_log_t after insert or update or delete on public.docs
  for each row execute function public.docs_log_f();

create or replace function public.admin_log(p_limit int default 200, p_col text default null, p_doc text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
            select l.at, l.uid, p.email, l.role, l.op, l.col, l.doc_id, l.changed
            from public.docs_log l left join public.profiles p on p.id = l.uid
            where (p_col is null or l.col = p_col) and (p_doc is null or l.doc_id = p_doc)
            order by l.id desc limit least(greatest(coalesce(p_limit, 200), 1), 2000)) x);
end $$;
revoke all on function public.admin_log(int, text, text) from public, anon;
grant execute on function public.admin_log(int, text, text) to authenticated;

do $$ begin
  perform cron.unschedule('ss-log-trim');
exception when others then null; end $$;
select cron.schedule('ss-log-trim', '20 0 * * 0', $$delete from public.docs_log where at < now() - interval '12 months'$$);

-- ---------- 14. request tracking: at most 10 wrong attempts per e-mail per day ----------
do $$ declare s text; begin
  select pg_get_functiondef('public.track_lookup(text,text)'::regprocedure) into s;
  if position('interval ''1 day'' and' in s) = 0 and position('n >= 10' in s) = 0 then
    s := replace(s, 'if n >= 5 then return null; end if;',
                    'if n >= 5 then return null; end if;' || chr(10) ||
                    '  select count(*) into n from public.track_tries where email = e and at > now() - interval ''1 day'';' || chr(10) ||
                    '  if n >= 10 then return null; end if;');
    execute s;
  end if;
end $$;

-- ---------- 16. an expert account takes its skills only from APPROVED expert records ----------
do $$ declare s text; begin
  select pg_get_functiondef('public.admin_bulk(uuid[],text,text,text[])'::regprocedure) into s;
  if position('''approved''' in s) = 0 then
    s := replace(s, 'lower(d.data->>''email'') = lower(t.email) and coalesce(d.data->>''skill'', '''') <> '''';',
                    'lower(d.data->>''email'') = lower(t.email) and coalesce(d.data->>''skill'', '''') <> '''' and d.data->>''status'' = ''approved'';');
    execute s;
  end if;
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('d.data->>''status'' = ''approved''' in s) = 0 then
    s := replace(s, 'lower(d.data->>''email'') = e and coalesce(d.data->>''skill'','''') <> '''';',
                    'lower(d.data->>''email'') = e and coalesce(d.data->>''skill'','''') <> '''' and d.data->>''status'' = ''approved'';');
    execute s;
  end if;
end $$;

-- ---------- 19. leftovers of the removed agent channel (none expected) ----------
drop function if exists public.agent_push_tasks(text, jsonb);
drop function if exists public.admin_new_agent_token();
drop function if exists public.admin_agent_status();
drop function if exists public.admin_agent_revoke();
drop table if exists public.agent_channel;
-- =====================================================================
-- Round 11 (1 Dec 2026): a competitor's / expert's own profile updates the registration record
-- (name, mobile, institution). The e-mail is the sign-in identity and never changes this way. Safe to re-run.
-- =====================================================================
create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility'
       or (pg_trigger_depth() > 1 and current_setting('ss.sync', true) = '1') then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.comp_lock() from public, anon, authenticated;

create or replace function public.profile_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text; k text; v text; patch jsonb := '{}'::jsonb; tid text; em text; n int;
begin
  if new.col <> 'flow' then return null; end if;
  pre := split_part(new.id, '__', 1);
  if pre not in ('cprof', 'xprof') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  foreach k in array array['nameAr', 'nameEn', 'phone'] loop
    v := trim(coalesce(new.data->>k, ''));
    if v <> '' and v !~ '[<>]' and length(v) <= 120 and (k <> 'phone' or v ~ '^05[0-9]{8}$') then patch := patch || jsonb_build_object(k, v); end if;
  end loop;
  v := trim(coalesce(new.data->>(case when pre = 'cprof' then 'edu' else 'org' end), ''));
  if v <> '' and v !~ '[<>]' and length(v) <= 160 then patch := patch || jsonb_build_object('institution', v); end if;
  if patch = '{}'::jsonb then return null; end if;

  if pre = 'cprof' then
    tid := substr(new.id, 8);
  else
    select lower(p.email) into em from public.profiles p where p.id = auth.uid() and p.role = 'expert';
    select d.id into tid from public.docs d
      where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved' and em is not null and lower(d.data->>'email') = em limit 1;
    if tid is null then
      select count(*), min(d.id) into n, tid from public.docs d where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved';
      if n <> 1 then tid := null; end if;
    end if;
  end if;
  if tid is null then return null; end if;

  perform set_config('ss.sync', '1', true);
  update public.docs d set data = d.data || patch
    where d.col = (case when pre = 'cprof' then 'competitors' else 'experts' end) and d.id = tid and not (d.data @> patch);
  perform set_config('ss.sync', '', true);
  return null;
end $$;
revoke all on function public.profile_sync() from public, anon, authenticated;
drop trigger if exists docs_zy_sync_t on public.docs;
create trigger docs_zy_sync_t after insert or update on public.docs
  for each row execute function public.profile_sync();
-- =====================================================================
-- Round 12 (1 Dec 2026): account e-mails. When the administrator creates an account or sets a temporary
-- password, the database sends the sign-in details from noreply@saudiskills.org (Resend).
-- The sending key lives only in Supabase Vault under the name  resend_api_key ; without it nothing is sent.
-- Safe to re-run.
-- =====================================================================
create extension if not exists pg_net;

create or replace function public.send_account_mail(p_email text, p_name text, p_pw text, p_kind text default 'new') returns boolean
language plpgsql security definer set search_path = public as $$
declare key text; subj text; html text; nm text; pw text; lead text;
begin
  if coalesce(p_email, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or coalesce(p_pw, '') = '' then return false; end if;
  begin
    select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1;
  exception when others then key := null; end;
  if coalesce(key, '') = '' then return false; end if;
  nm := replace(replace(replace(coalesce(nullif(trim(p_name), ''), ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  pw := replace(replace(replace(p_pw, '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  if p_kind = 'reset' then
    subj := 'كلمة مرور مؤقتة جديدة – المهارات السعودية';
    lead := 'عُيّنت لحسابك في موقع المهارات السعودية كلمة مرور مؤقتة جديدة.';
  else
    subj := 'تم إنشاء حسابك – المهارات السعودية';
    lead := 'تم إنشاء حسابك في موقع المهارات السعودية.';
  end if;
  html := '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:560px;margin:0 auto;padding:24px">'
       || '<p>السلام عليكم ورحمة الله وبركاته' || case when nm <> '' then '، ' || nm else '' end || '</p>'
       || '<p>' || lead || '</p>'
       || '<table style="border-collapse:collapse;margin:12px 0" cellpadding="8">'
       || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">بريد الدخول</td><td style="border:1px solid #d9d6ea" dir="ltr">' || p_email || '</td></tr>'
       || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">كلمة المرور المؤقتة</td><td style="border:1px solid #d9d6ea;font-family:Consolas,monospace;font-size:16px" dir="ltr">' || pw || '</td></tr>'
       || '</table>'
       || '<p>للدخول: <a href="https://saudiskills.org/#login" style="color:#5b3fd6">https://saudiskills.org</a> ثم «الدخول».</p>'
       || '<p>يطلب منك الموقع تغيير كلمة المرور عند أول دخول. الكلمة المؤقتة صالحة 72 ساعة.</p>'
       || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها. إن لم تكن تتوقع هذه الرسالة فتجاهلها.</p>'
       || '</div>';
  perform net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(p_email), 'subject', subj, 'html', html),
    headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  return true;
exception when others then
  return false;
end $$;
revoke all on function public.send_account_mail(text, text, text, text) from public, anon, authenticated;

do $$ declare s text; begin
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('send_account_mail' in s) = 0 then
    s := replace(s, 'return jsonb_build_object(''ok'', true, ''id'', uid, ''email'', e, ''password'', pw);',
                    'return jsonb_build_object(''ok'', true, ''id'', uid, ''email'', e, ''password'', pw, ''mailed'', public.send_account_mail(e, p_name, pw, ''new''));');
    if position('send_account_mail' in s) = 0 then raise exception 'admin_create_user: patch point not found'; end if;
    execute s;
  end if;
  select pg_get_functiondef('public.admin_set_password(uuid[],text)'::regprocedure) into s;
  if position('send_account_mail' in s) = 0 then
    s := replace(s, 'if p_password is null then given := given',
                    'perform public.send_account_mail(t.email, t.name, pw, ''reset'');' || chr(10) || '    if p_password is null then given := given');
    if position('send_account_mail' in s) = 0 then raise exception 'admin_set_password: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- =====================================================================
-- Round 13 (1 Dec 2026): forgot password.
-- A visitor asks for a reset link by e-mail. The answer is always the same, whether the address is
-- registered, inactive, an administrator's, or over a limit. A link is mailed only to an active account that
-- is not an administrator. The link works once, for 30 minutes; the current password stays valid until the
-- new one is saved. Limits: 2 an hour and 4 a day per address, 5 an hour per visitor, 60 mails a day in all.
-- Only hashes of the link, the address and the visitor address are stored.
-- Needs round 12 (pg_net and the Vault secret resend_api_key). Safe to re-run.
-- =====================================================================
create table if not exists public.pw_reset (
  tok_hash text primary key,
  user_id  uuid not null references auth.users(id) on delete cascade,
  at       timestamptz not null default now(),
  used_at  timestamptz
);
create index if not exists pw_reset_user_i on public.pw_reset (user_id);
create table if not exists public.pw_reset_tries (
  kind    text not null,            -- ask | use
  em_hash text,
  ip_hash text,
  sent    boolean not null default false,
  at      timestamptz not null default now()
);
create index if not exists pw_reset_tries_i on public.pw_reset_tries (kind, at);
alter table public.pw_reset enable row level security;
alter table public.pw_reset_tries enable row level security;
revoke all on public.pw_reset, public.pw_reset_tries from public, anon, authenticated;

create or replace function public.send_reset_mail(p_email text, p_name text, p_kind text, p_link text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare key text; subj text; html text; nm text; body text;
begin
  if coalesce(p_email, '') !~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' then return false; end if;
  if p_kind = 'link' and coalesce(p_link, '') !~ '^https://saudiskills\.org/#reset-[0-9a-f]{64}$' then return false; end if;
  begin
    select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1;
  exception when others then key := null; end;
  if coalesce(key, '') = '' then return false; end if;
  nm := replace(replace(replace(coalesce(nullif(trim(p_name), ''), ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  if p_kind = 'link' then
    subj := 'تعيين كلمة مرور جديدة – المهارات السعودية';
    body := '<p>وصلنا طلب لتعيين كلمة مرور جديدة لحسابك في موقع المهارات السعودية.</p>'
         || '<p><a href="' || p_link || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">تعيين كلمة مرور جديدة</a></p>'
         || '<p>الرابط صالح 30 دقيقة ويُستخدم مرة واحدة. كلمة المرور الحالية تبقى كما هي حتى تحفظ الجديدة.</p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم يعمل الزر فانسخ هذا الرابط إلى المتصفح:<br><span dir="ltr" style="word-break:break-all">' || p_link || '</span></p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم تطلب ذلك فتجاهل هذه الرسالة، ولن يتغير شيء في حسابك.</p>';
  else
    subj := 'تم تغيير كلمة المرور – المهارات السعودية';
    body := '<p>تم تغيير كلمة المرور لحسابك في موقع المهارات السعودية، وأُغلقت الجلسات المفتوحة على الحساب.</p>'
         || '<p>للدخول: <a href="https://saudiskills.org/#login" style="color:#5b3fd6">https://saudiskills.org</a> ثم «الدخول».</p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم تكن أنت من غيّرها فتواصل مع الأمانة العامة: <span dir="ltr">info@saudiskills.org</span></p>';
  end if;
  html := '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:560px;margin:0 auto;padding:24px">'
       || '<p>السلام عليكم ورحمة الله وبركاته' || case when nm <> '' then '، ' || nm else '' end || '</p>'
       || body
       || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها.</p>'
       || '</div>';
  perform net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(p_email), 'subject', subj, 'html', html),
    headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  return true;
exception when others then
  return false;
end $$;
revoke all on function public.send_reset_mail(text, text, text, text) from public, anon, authenticated;

-- Always answers 'ok'.
create or replace function public.forgot_password(p_email text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare e text; eh text; ip text; n int; pr public.profiles; tok text; ok boolean := false;
begin
  e := lower(trim(coalesce(p_email, '')));
  if length(e) > 200 or e !~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' then return 'ok'; end if;
  delete from public.pw_reset_tries where at < now() - interval '1 day';
  delete from public.pw_reset where at < now() - interval '1 day';
  eh := md5('ss:e:' || e);
  ip := public.req_ip();
  if ip is not null then
    select count(*) into n from public.pw_reset_tries where kind = 'ask' and ip_hash = ip and at > now() - interval '1 hour';
    if n >= 5 then return 'ok'; end if;
  end if;
  select count(*) into n from public.pw_reset_tries where kind = 'ask' and at > now() - interval '10 minutes';
  if n >= 300 then return 'ok'; end if;                        -- flood guard on the table itself
  select count(*) into n from public.pw_reset_tries where kind = 'ask' and em_hash = eh and at > now() - interval '1 hour';
  if n < 2 then
    select count(*) into n from public.pw_reset_tries where kind = 'ask' and em_hash = eh;
    if n < 4 then
      select count(*) into n from public.pw_reset_tries where kind = 'ask' and sent;
      if n < 60 then
        select * into pr from public.profiles where lower(email) = e limit 1;
        if pr.id is not null and pr.active and pr.role <> 'admin' then
          tok := encode(gen_random_bytes(32), 'hex');
          delete from public.pw_reset where user_id = pr.id and used_at is null;
          insert into public.pw_reset(tok_hash, user_id) values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), pr.id);
          ok := public.send_reset_mail(pr.email, pr.name, 'link', 'https://saudiskills.org/#reset-' || tok);
          if not ok then delete from public.pw_reset where user_id = pr.id and used_at is null; end if;
        end if;
      end if;
    end if;
  end if;
  insert into public.pw_reset_tries(kind, em_hash, ip_hash, sent) values ('ask', eh, ip, ok);
  if ok then
    insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_reset_asked', '{}'::jsonb);
  end if;
  return 'ok';
exception when others then
  return 'ok';
end $$;
revoke all on function public.forgot_password(text) from public;
grant execute on function public.forgot_password(text) to anon, authenticated;

-- p_new null: only says whether the link is still good ('valid' / 'invalid').
-- Otherwise: 'ok' | 'weak' | 'invalid'.
create or replace function public.reset_password(p_token text, p_new text default null) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare ip text; n int; t public.pw_reset; pr public.profiles;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then return 'invalid'; end if;
  ip := public.req_ip();
  select count(*) into n from public.pw_reset_tries where kind = 'use' and at > now() - interval '1 hour' and (ip is null or ip_hash = ip);
  if n >= (case when ip is null then 200 else 20 end) then return 'invalid'; end if;
  insert into public.pw_reset_tries(kind, ip_hash) values ('use', ip);
  select * into t from public.pw_reset where tok_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if t.tok_hash is null or t.used_at is not null or t.at < now() - interval '30 minutes' then return 'invalid'; end if;
  select * into pr from public.profiles where id = t.user_id;
  if pr.id is null or not pr.active or pr.role = 'admin' then return 'invalid'; end if;
  if p_new is null then return 'valid'; end if;
  if length(p_new) < 8 or length(p_new) > 200 or p_new !~ '[A-Za-z]' or p_new !~ '[0-9]' or p_new !~ '[^A-Za-z0-9]' then return 'weak'; end if;
  update public.pw_reset set used_at = now() where tok_hash = t.tok_hash and used_at is null;
  if not found then return 'invalid'; end if;
  update auth.users set encrypted_password = crypt(p_new, gen_salt('bf')), updated_at = now() where id = pr.id;
  update public.profiles set must_change = false, updated_at = now() where id = pr.id;
  delete from public.pw_reset where user_id = pr.id and used_at is null;
  perform public.end_sessions(pr.id);
  insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_changed', jsonb_build_object('via', 'reset_link'));
  perform public.send_reset_mail(pr.email, pr.name, 'changed', null);
  return 'ok';
end $$;
revoke all on function public.reset_password(text, text) from public;
grant execute on function public.reset_password(text, text) to anon, authenticated;
-- =====================================================================
-- Round 14 (2 Dec 2026): the e-mail inside a profile document (xprof__<skill>, cprof__<cid>) is fixed for
-- everyone except the administrator. An expert or competitor saving "My details" keeps the stored value;
-- a value they send is ignored. Safe to re-run.
-- =====================================================================
create or replace function public.prof_mail_lock() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col = 'flow' and split_part(new.id, '__', 1) in ('xprof', 'cprof')
     and auth.uid() is not null and coalesce(public.my_role(), '') <> 'admin' then
    if tg_op = 'UPDATE' and old.data ? 'email' then new.data := jsonb_set(new.data, '{email}', old.data->'email');
    else new.data := new.data - 'email'; end if;
  end if;
  return new;
end $$;
revoke all on function public.prof_mail_lock() from public, anon, authenticated;
drop trigger if exists docs_zprof_mail_t on public.docs;
create trigger docs_zprof_mail_t before insert or update on public.docs
  for each row execute function public.prof_mail_lock();

-- =====================================================================
-- Round 15 (2 Dec 2026): workshop attendance by link.
-- The expert shows a link and a 4-digit code during the meeting. A competitor opens the link without an
-- account, enters e-mail, mobile and the code, and is marked present. The database accepts this only in the
-- last 15 minutes of the session (Riyadh time, server clock) plus 5 minutes after its end, only for an
-- active competitor of that skill at that stage, and only with the right code. Wrong details always get the
-- same answer. Attempts are limited per visitor. Safe to re-run.
-- =====================================================================
create table if not exists public.ws_codes (key text primary key, code text not null, at timestamptz not null default now());
create table if not exists public.ws_tries (ip_hash text, key text, at timestamptz not null default now());
create table if not exists public.ws_checkins (key text not null, cid text not null, at timestamptz not null default now(), primary key (key, cid));
create index if not exists ws_tries_i on public.ws_tries (at);
alter table public.ws_codes enable row level security;
alter table public.ws_tries enable row level security;
alter table public.ws_checkins enable row level security;
revoke all on public.ws_codes, public.ws_tries, public.ws_checkins from public, anon, authenticated;

-- the session behind a key  <skill>__<stage>__<session id>
drop function if exists public.ws_sess(text);
create or replace function public.ws_sess(p_key text, out n text, out st text, out sid text, out label text, out day text,
                                         out opens timestamptz, out closes timestamptz, out closed boolean, out hit boolean)
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; s jsonb;
begin
  hit := false;
  if coalesce(p_key, '') !~ '^[A-Za-z0-9_.-]{5,120}$' then return; end if;
  n := split_part(p_key, '__', 1); st := split_part(p_key, '__', 2); sid := split_part(p_key, '__', 3);
  if n = '' or st not in ('intro', 'special') or sid = '' then return; end if;
  select x.data into d from public.docs x where x.col = 'flow' and x.id = 'ws__' || n || '__' || st;
  if d is null or jsonb_typeof(d->'sessions') <> 'array' then return; end if;
  select e into s from jsonb_array_elements(d->'sessions') e where e->>'id' = sid limit 1;
  if s is null then return; end if;
  closed := coalesce((d->>'closed')::boolean, false);
  label := left(coalesce(s->>'label', ''), 120); day := s->>'date';
  if coalesce(s->>'date', '') ~ '^\d{4}-\d{2}-\d{2}$' and coalesce(s->>'t2', '') ~ '^\d{2}:\d{2}$' then
    closes := ((s->>'date') || ' ' || (s->>'t2'))::timestamp at time zone 'Asia/Riyadh';
    opens := closes - interval '15 minutes';
  end if;
  hit := true;
end $$;
revoke all on function public.ws_sess(text) from public, anon, authenticated;

-- what the public page may show: no personal data
create or replace function public.ws_info(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s record; stt text;
begin
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) or s.closed or s.opens is null then return jsonb_build_object('state', 'na'); end if;
  stt := case when now() < s.opens then 'before' when now() <= s.closes + interval '5 minutes' then 'open' else 'after' end;
  return jsonb_build_object('state', stt, 'skill', s.n, 'stage', s.st, 'label', s.label, 'date', s.day,
    'opens', to_char(s.opens at time zone 'Asia/Riyadh', 'HH24:MI'), 'closes', to_char(s.closes at time zone 'Asia/Riyadh', 'HH24:MI'));
end $$;
revoke all on function public.ws_info(text) from public;
grant execute on function public.ws_info(text) to anon, authenticated;

-- the expert of the skill (or the administration) reads the session code; it is created on first use
create or replace function public.ws_code(p_key text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare s record; r text; c text;
begin
  r := public.my_role();
  if r is null or r not in ('admin', 'od', 'expert') then return null; end if;
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) then return null; end if;
  if r = 'expert' and not (s.n = any(public.my_skills())) then return null; end if;
  select code into c from public.ws_codes where key = p_key;
  if c is null then
    c := lpad(((get_byte(gen_random_bytes(2), 0) * 256 + get_byte(gen_random_bytes(2), 1)) % 10000)::text, 4, '0');
    insert into public.ws_codes(key, code) values (p_key, c) on conflict (key) do nothing;
    select code into c from public.ws_codes where key = p_key;
  end if;
  return c;
end $$;
revoke all on function public.ws_code(text) from public, anon;
grant execute on function public.ws_code(text) to authenticated;

-- 'ok' | 'nomatch' | 'closed' | 'busy'
create or replace function public.ws_checkin(p_key text, p_email text, p_phone text, p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare s record; ip text; k int; e text; ph text; v_cid text; c text; claims text; doc text;
begin
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) or s.closed or s.opens is null then return 'closed'; end if;
  delete from public.ws_tries where at < now() - interval '1 day';
  ip := public.req_ip();
  select count(*) into k from public.ws_tries t where t.at > now() - interval '10 minutes' and (ip is null or t.ip_hash = ip);
  if k >= (case when ip is null then 300 else 12 end) then return 'busy'; end if;
  insert into public.ws_tries(ip_hash, key) values (ip, p_key);
  if now() < s.opens or now() > s.closes + interval '5 minutes' then return 'closed'; end if;
  e := lower(trim(coalesce(p_email, ''))); ph := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  if e = '' or length(e) > 200 or ph !~ '^05[0-9]{8}$' or coalesce(p_code, '') !~ '^[0-9]{4}$' then return 'nomatch'; end if;
  select code into c from public.ws_codes where key = p_key;
  if c is null or c <> p_code then return 'nomatch'; end if;
  select d.id into v_cid from public.docs d
    where d.col = 'competitors' and d.data->>'skill' = s.n and d.data->>'stage' = s.st
      and coalesce(d.data->>'status', 'active') = 'active'
      and lower(d.data->>'email') = e and regexp_replace(coalesce(d.data->>'phone', ''), '[^0-9]', '', 'g') = ph
    limit 1;
  if v_cid is null then return 'nomatch'; end if;
  doc := 'ws__' || s.n || '__' || s.st;
  -- written as the system, like the SQL editor: the visitor has no rights on this document
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs d set data = d.data || jsonb_build_object('att',
      coalesce(d.data->'att', '{}'::jsonb) || jsonb_build_object(v_cid, coalesce(d.data->'att'->v_cid, '{}'::jsonb) || jsonb_build_object(s.sid, 1)))
    where d.col = 'flow' and d.id = doc;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  insert into public.ws_checkins(key, cid) values (p_key, v_cid) on conflict (key, cid) do nothing;
  return 'ok';
end $$;
revoke all on function public.ws_checkin(text, text, text, text) from public;
grant execute on function public.ws_checkin(text, text, text, text) to anon, authenticated;

-- =====================================================================
-- Round 16 (2 Dec 2026): workshop schedule by e-mail and a reminder 30 minutes before each workshop.
-- The expert presses one button per workshop stage. The database decides who receives the message (active
-- competitors at that stage only), refuses to send while anything is missing (no published workshop, a draft
-- left, a workshop without times or without a meeting link), and stops before the daily e-mail allowance is
-- exceeded. The wording is fixed; nothing typed freely by the expert goes out. Needs round 12 (pg_net, Vault
-- secret resend_api_key) and round 15. Safe to re-run.
-- =====================================================================
create table if not exists public.mail_log (id bigserial primary key, kind text not null, n text, st text, ref text, cnt int not null default 1, at timestamptz not null default now());
create index if not exists mail_log_at_i on public.mail_log (at);
create table if not exists public.ws_invites (n text not null, st text not null, at timestamptz not null default now(), by_email text, cnt int not null, sig text, first_at timestamptz, primary key (n, st, at));
create table if not exists public.ws_reminded (key text primary key, cnt int, at timestamptz not null default now());
alter table public.mail_log enable row level security;
alter table public.ws_invites enable row level security;
alter table public.ws_reminded enable row level security;
revoke all on public.mail_log, public.ws_invites, public.ws_reminded from public, anon, authenticated;

create or replace function public.skill_name(p_n text) returns text
language sql immutable as $$
  select v.ar from (values
    ('05','التصميم الميكانيكي بالحاسب الآلي'),
    ('08','تطوير تطبيقات الأجهزة المحمولة'),
    ('09','تطوير التطبيقات البرمجية'),
    ('10','اللحام'),
    ('11','اختبار البرمجيات'),
    ('16','الإلكترونيات'),
    ('17','تقنيات الويب'),
    ('18','التمديدات الكهربائية'),
    ('23','الروبوتات المتنقلة ذاتية التشغيل'),
    ('29','تصفيف الشعر'),
    ('31','تقنية الأزياء'),
    ('34','الطهي'),
    ('38','التبريد والتكييف'),
    ('39','إدارة أنظمة شبكات تقنية المعلومات'),
    ('40','تقنية التصميم الجرافيكي'),
    ('53','الحوسبة السحابية'),
    ('54','الأمن السيبراني'),
    ('56','الاستقبال الفندقي'),
    ('58','البناء الرقمي'),
    ('59','تقنية التصميم الصناعي'),
    ('64','الأنظمة الجوية غير المأهولة')
  ) as v(n, ar) where v.n = p_n
$$;

-- e-mails still allowed today (Riyadh day). The allowance is  flow/mailset.daily  (default 90).
create or replace function public.mail_left() returns int
language plpgsql stable security definer set search_path = public as $$
declare cap int; used int;
begin
  begin select (d.data->>'daily')::int into cap from public.docs d where d.col = 'flow' and d.id = 'mailset'; exception when others then cap := null; end;
  cap := coalesce(cap, 90);
  select coalesce(sum(cnt), 0) into used from public.mail_log
    where at >= (date_trunc('day', now() at time zone 'Asia/Riyadh') at time zone 'Asia/Riyadh');
  return greatest(cap - used, 0);
end $$;
revoke all on function public.mail_left() from public, anon, authenticated;

create or replace function public.esc_html(t text) returns text language sql immutable as $$
  select replace(replace(replace(replace(coalesce(t, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;')
$$;

create or replace function public.mail_wrap(p_name text, p_body text) returns text language sql immutable as $$
  select '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:620px;margin:0 auto;padding:24px">'
      || '<p>السلام عليكم ورحمة الله وبركاته' || case when coalesce(trim(p_name), '') <> '' then '، ' || public.esc_html(trim(p_name)) else '' end || '</p>'
      || p_body
      || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها.</p></div>'
$$;

-- one row per workshop day of the published workshops of a stage, and what is missing
create or replace function public.ws_plan(p_n text, p_st text, out days jsonb, out issues text[], out sig text, out first_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare L jsonb; w jsonb; pub int := 0; nm text;
begin
  days := '[]'::jsonb; issues := array[]::text[];
  select d.data->'list' into L from public.docs d where d.col = 'flow' and d.id = 'wsk__' || p_n || '__' || p_st;
  if L is null or jsonb_typeof(L) <> 'array' then L := '[]'::jsonb; end if;
  for w in select e from jsonb_array_elements(L) e loop
    nm := left(coalesce(w->>'name', ''), 120);
    if coalesce(w->>'status', '') <> 'published' then issues := issues || ('draft:' || nm); continue; end if;
    pub := pub + 1;
    if nm = '' then issues := issues || 'noname:'::text; end if;
    if coalesce(w->>'from', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(w->>'t1', '') !~ '^\d{2}:\d{2}$' or coalesce(w->>'t2', '') !~ '^\d{2}:\d{2}$' then issues := issues || ('notime:' || nm); continue; end if;
    if length(coalesce(w->>'link', '')) not between 12 and 400 or (w->>'link') !~ '^https://[^\s<>"'']+$' then issues := issues || ('nolink:' || nm); continue; end if;
    days := days || coalesce((select jsonb_agg(jsonb_build_object('date', to_char(g, 'YYYY-MM-DD'), 't1', w->>'t1', 't2', w->>'t2', 'name', nm, 'link', w->>'link', 'wid', w->>'id'))
              from generate_series((w->>'from')::date, coalesce(nullif(w->>'to', ''), w->>'from')::date, interval '1 day') g), '[]'::jsonb);
  end loop;
  if pub = 0 then issues := issues || 'none'::text; end if;
  select coalesce(jsonb_agg(e order by e->>'date', e->>'t1'), '[]'::jsonb) into days from jsonb_array_elements(days) e;
  sig := md5(days::text);
  select min(((e->>'date') || ' ' || (e->>'t1'))::timestamp at time zone 'Asia/Riyadh') into first_at from jsonb_array_elements(days) e;
end $$;
revoke all on function public.ws_plan(text, text) from public, anon, authenticated;

create or replace function public.ws_rcpt(p_n text, p_st text) returns table (cid text, email text, name text)
language sql stable security definer set search_path = public as $$
  select d.id, lower(trim(d.data->>'email')), left(coalesce(d.data->>'nameAr', ''), 80) from public.docs d
   where d.col = 'competitors' and d.data->>'skill' = p_n and d.data->>'stage' = p_st and coalesce(d.data->>'status', 'active') = 'active'
     and lower(trim(coalesce(d.data->>'email', ''))) ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$'
$$;
revoke all on function public.ws_rcpt(text, text) from public, anon, authenticated;

create or replace function public.ws_may(p_n text, p_st text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_st in ('intro', 'special') and coalesce(p_n, '') ~ '^[A-Za-z0-9]{1,8}$'
     and (public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())))
$$;
revoke all on function public.ws_may(text, text) from public, anon, authenticated;

-- what the expert sees before sending
create or replace function public.ws_invite_info(p_n text, p_st text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p record; k int; last record;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false); end if;
  select * into p from public.ws_plan(p_n, p_st);
  select count(*) into k from public.ws_rcpt(p_n, p_st);
  select * into last from public.ws_invites i where i.n = p_n and i.st = p_st order by i.at desc limit 1;
  return jsonb_build_object('ok', true, 'count', k, 'issues', to_jsonb(p.issues), 'days', p.days, 'left', public.mail_left(),
    'sentAt', last.at, 'sentCnt', last.cnt, 'changed', (last.at is not null and last.sig is distinct from p.sig));
end $$;
revoke all on function public.ws_invite_info(text, text) from public, anon;
grant execute on function public.ws_invite_info(text, text) to authenticated;

create or replace function public.ws_dow(d date) returns text language sql immutable as $$
  select (array['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'])[extract(dow from d)::int + 1]
$$;

-- send the schedule: {ok, sent} or {ok:false, reason: incomplete | none | cap | mail | forbidden}
create or replace function public.ws_invite(p_n text, p_st text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p record; k int; key text; tbl text; body text; stn text; skn text; arr jsonb; me text;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into p from public.ws_plan(p_n, p_st);
  if array_length(p.issues, 1) is not null then return jsonb_build_object('ok', false, 'reason', 'incomplete', 'issues', to_jsonb(p.issues)); end if;
  select count(*) into k from public.ws_rcpt(p_n, p_st);
  if k = 0 then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if public.mail_left() < k then return jsonb_build_object('ok', false, 'reason', 'cap', 'left', public.mail_left(), 'count', k); end if;
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then key := null; end;
  if coalesce(key, '') = '' then return jsonb_build_object('ok', false, 'reason', 'mail'); end if;
  stn := case p_st when 'intro' then 'ورش العمل التعريفية' else 'ورش العمل التخصصية' end;
  skn := p_n || coalesce(' ' || public.skill_name(p_n), '');
  select string_agg('<tr><td style="border:1px solid #d9d6ea;padding:6px 10px">' || public.ws_dow((e->>'date')::date) || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || to_char((e->>'date')::date, 'DD/MM/YYYY') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || (e->>'t1') || ' – ' || (e->>'t2') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px">' || public.esc_html(e->>'name') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px"><a href="' || public.esc_html(e->>'link') || '" style="color:#5b3fd6">رابط الحضور</a></td></tr>', '' order by e->>'date', e->>'t1')
    into tbl from jsonb_array_elements(p.days) e;
  body := '<p>تأهلت لمرحلة ' || stn || ' في مهارة ' || public.esc_html(skn) || '. جدول الورش:</p>'
       || '<table style="border-collapse:collapse;margin:12px 0;font-size:14px"><tr style="background:#f5f4fb"><th style="border:1px solid #d9d6ea;padding:6px 10px">اليوم</th><th style="border:1px solid #d9d6ea;padding:6px 10px">التاريخ</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الوقت</th><th style="border:1px solid #d9d6ea;padding:6px 10px">عنوان الورشة</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الرابط</th></tr>' || tbl || '</table>'
       || '<p>الحضور شرط للاستمرار: الحد الأدنى 90% من الورش. يُسجَّل حضورك في آخر 15 دقيقة من كل ورشة برابط ورمز يعرضهما الخبير.</p>';
  for arr in
    select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
             'subject', 'جدول ' || stn || ' – المهارات السعودية', 'html', public.mail_wrap(q.name, body)))
      from (select r.*, (row_number() over (order by r.cid) - 1) / 100 as grp from public.ws_rcpt(p_n, p_st) r) q group by q.grp
  loop
    perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr,
      headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  end loop;
  select lower(pr.email) into me from public.profiles pr where pr.id = auth.uid();
  insert into public.ws_invites(n, st, by_email, cnt, sig, first_at) values (p_n, p_st, me, k, p.sig, p.first_at);
  insert into public.mail_log(kind, n, st, cnt) values ('ws_invite', p_n, p_st, k);
  return jsonb_build_object('ok', true, 'sent', k);
end $$;
revoke all on function public.ws_invite(text, text) from public, anon;
grant execute on function public.ws_invite(text, text) to authenticated;

-- every 5 minutes: remind 30 minutes before a workshop day starts (only stages whose schedule was sent)
create or replace function public.ws_remind() returns int
language plpgsql security definer set search_path = public as $$
declare x record; api_key text; k int; total int := 0; arr jsonb; body text; st_at timestamptz;
begin
  begin select s.decrypted_secret into api_key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then api_key := null; end;
  if coalesce(api_key, '') = '' then return 0; end if;
  for x in
    select i.n, i.st, e.value as d from (select distinct n, st from public.ws_invites) i
      cross join lateral (select * from public.ws_plan(i.n, i.st)) p
      cross join lateral jsonb_array_elements(p.days) e
      where array_length(p.issues, 1) is null
        and not coalesce((select (w.data->>'closed')::boolean from public.docs w where w.col = 'flow' and w.id = 'ws__' || i.n || '__' || i.st), false)
  loop
    st_at := ((x.d->>'date') || ' ' || (x.d->>'t1'))::timestamp at time zone 'Asia/Riyadh';
    if st_at - now() < interval '24 minutes' or st_at - now() > interval '36 minutes' then continue; end if;
    insert into public.ws_reminded(key) values (x.n || '__' || x.st || '__' || (x.d->>'wid') || '_' || (x.d->>'date')) on conflict (key) do nothing;
    if not found then continue; end if;
    select count(*) into k from public.ws_rcpt(x.n, x.st);
    if k = 0 or public.mail_left() < k then continue; end if;
    body := '<p>تبدأ ورشة «' || public.esc_html(x.d->>'name') || '» الساعة <span dir="ltr">' || (x.d->>'t1') || '</span>.</p>'
         || '<p><a href="' || public.esc_html(x.d->>'link') || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">رابط الحضور</a></p>';
    for arr in
      select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
               'subject', 'تذكير: ورشة ' || left(x.d->>'name', 60) || ' بعد نصف ساعة', 'html', public.mail_wrap(q.name, body)))
        from (select r.*, (row_number() over (order by r.cid) - 1) / 100 as grp from public.ws_rcpt(x.n, x.st) r) q group by q.grp
    loop
      perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr,
        headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
    end loop;
    update public.ws_reminded set cnt = k where key = x.n || '__' || x.st || '__' || (x.d->>'wid') || '_' || (x.d->>'date');
    insert into public.mail_log(kind, n, st, ref, cnt) values ('ws_remind', x.n, x.st, x.d->>'wid', k);
    total := total + k;
  end loop;
  return total;
end $$;
revoke all on function public.ws_remind() from public, anon, authenticated;

do $$ begin
  perform cron.unschedule('ss-ws-remind');
exception when others then null; end $$;
select cron.schedule('ss-ws-remind', '*/5 * * * *', 'select public.ws_remind()');

-- =====================================================================
-- Round 17 (2 Dec 2026): knowledge and practical tests through a personal link.
-- At these stages the competitor has no account. The expert presses "send the links"; every active
-- competitor at the stage receives a link of his own. The link opens a page with the instructions, the test
-- starts only when he presses start, and the database alone keeps the time, stores the answers and decides
-- what the link may do. Only a hash of the link is stored. Rules:
--   * not started before the window closes: nothing is recorded and the expert's close gives zero;
--   * knowledge: when the time is over the attempt is closed with the answers given so far;
--   * practical: the time starts on download; a late hand-in keeps the existing automatic deduction, and no
--     hand-in is accepted after the window closes.
-- Needs rounds 12, 15 and 16. Safe to re-run.
-- =====================================================================
create table if not exists public.exam_links (tok_hash text primary key, cid text not null, n text not null, kind text not null check (kind in ('kt', 'pr')), at timestamptz not null default now());
create unique index if not exists exam_links_one on public.exam_links (cid, kind);
create table if not exists public.exam_tries (ip_hash text, at timestamptz not null default now());
create index if not exists exam_tries_i on public.exam_tries (at);
create table if not exists public.exam_sends (n text not null, kind text not null, at timestamptz not null default now(), by_email text, cnt int not null, opens timestamptz, primary key (n, kind, at));
alter table public.exam_links enable row level security;
alter table public.exam_tries enable row level security;
alter table public.exam_sends enable row level security;
revoke all on public.exam_links, public.exam_tries, public.exam_sends from public, anon, authenticated;

-- 'YYYY-MM-DDTHH:MM' typed by the expert is Riyadh time
create or replace function public.riyadh_ts(t text) returns timestamptz language plpgsql immutable as $$
begin
  if coalesce(t, '') !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}' then return null; end if;
  return (replace(left(t, 16), 'T', ' '))::timestamp at time zone 'Asia/Riyadh';
exception when others then return null; end $$;

-- a document written by the system on behalf of a visitor who has no rights on it
create or replace function public.sys_put(p_id text, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare claims text;
begin
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  insert into public.docs(col, id, data) values ('flow', p_id, p_data) on conflict (col, id) do update set data = excluded.data;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
end $$;
revoke all on function public.sys_put(text, jsonb) from public, anon, authenticated;

-- everything about a link, for the functions below (never returned to the visitor as is)
create or replace function public.exam_ctx(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare h text; l record; c jsonb; d jsonb; a jsonb; f timestamptz; t timestamptz; mins numeric; started timestamptz; dl timestamptz; st text; fin boolean; aid text;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{48}$' then return jsonb_build_object('state', 'na'); end if;
  h := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  select * into l from public.exam_links x where x.tok_hash = h;
  if l.tok_hash is null then return jsonb_build_object('state', 'na'); end if;
  select x.data into c from public.docs x where x.col = 'competitors' and x.id = l.cid;
  select x.data into d from public.docs x where x.col = 'flow' and x.id = (case l.kind when 'kt' then 'kt__' else 'prt__' end) || l.n;
  aid := (case l.kind when 'kt' then 'kta__' else 'prs__' end) || l.n || '__' || l.cid;
  select x.data into a from public.docs x where x.col = 'flow' and x.id = aid;
  fin := case l.kind when 'kt' then coalesce((a->>'done')::boolean, false) else (a ? 'file' and coalesce(a->>'at', '') <> '') end;
  st := null;
  if fin then st := 'done';
  elsif c is null or coalesce(c->>'status', 'active') <> 'active' or c->>'skill' is distinct from l.n
        or c->>'stage' is distinct from (case l.kind when 'kt' then 'knowledge' else 'practical' end) then st := 'na';
  elsif d is null then st := 'na';
  end if;
  f := public.riyadh_ts(d->>'from'); t := public.riyadh_ts(d->>'to');
  begin mins := (d->>'minutes')::numeric; exception when others then mins := null; end;
  begin started := (a->>'startedAt')::timestamptz; exception when others then started := null; end;
  if st is null then
    if f is null or t is null or coalesce(mins, 0) <= 0 then st := 'na';
    elsif started is null then
      st := case when coalesce(d->>'status', '') <> 'published' then 'na' when now() < f then 'before' when now() > t then 'after' else 'ready' end;
    elsif l.kind = 'kt' then
      dl := least(started + make_interval(secs => mins * 60), t);
      st := case when now() > dl + interval '60 seconds' or coalesce(d->>'status', '') in ('closed', 'final') then 'over' else 'running' end;
    else
      dl := started + make_interval(secs => mins * 60);
      st := case when now() > t or coalesce(d->>'status', '') <> 'published' then 'after' else 'running' end;
    end if;
  end if;
  return jsonb_build_object('state', st, 'h', h, 'cid', l.cid, 'n', l.n, 'kind', l.kind, 'aid', aid, 'c', c, 'd', d, 'a', a,
    'from', f, 'to', t, 'mins', mins, 'dl', dl, 'left', case when dl is null then null else floor(extract(epoch from dl - now())) end);
end $$;
revoke all on function public.exam_ctx(text) from public, anon, authenticated;

-- what the page shows
create or replace function public.exam_view(x jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st text := x->>'state'; d jsonb := x->'d'; a jsonb := x->'a'; out jsonb; fmt text := 'YYYY-MM-DD HH24:MI';
begin
  if st = 'na' or st is null then return jsonb_build_object('state', 'na'); end if;
  if st = 'over' then st := 'done'; end if;
  out := jsonb_build_object('state', st, 'kind', x->>'kind', 'skill', x->>'n', 'skillName', public.skill_name(x->>'n'), 'name', left(coalesce(x->'c'->>'nameAr', ''), 80),
    'from', to_char((x->>'from')::timestamptz at time zone 'Asia/Riyadh', fmt), 'to', to_char((x->>'to')::timestamptz at time zone 'Asia/Riyadh', fmt), 'minutes', x->'mins');
  if x->>'kind' = 'kt' then
    out := out || jsonb_build_object('count', coalesce(jsonb_array_length(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end), 0));
    if st = 'running' then
      out := out || jsonb_build_object('left', x->'left', 'choices', coalesce(a->'choices', '{}'::jsonb),
        'questions', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(d->'questions') q), '[]'::jsonb));
    end if;
  else
    out := out || jsonb_build_object('penPts', d->'penPts', 'penMin', d->'penMin', 'penMax', d->'penMax');
    if st = 'running' then
      out := out || jsonb_build_object('left', x->'left', 'file', coalesce(d->'file'->>'path', substr(coalesce(d->'file'->>'url', ''), 9)), 'fileName', left(coalesce(d->'file'->>'name', ''), 120), 'h', x->>'h');
    end if;
  end if;
  return out;
end $$;
revoke all on function public.exam_view(jsonb) from public, anon, authenticated;

create or replace function public.exam_info(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; ip text; k int;
begin
  x := public.exam_ctx(p_token);
  if x->>'state' = 'na' then      -- only wrong or dead links count against the visitor
    delete from public.exam_tries where at < now() - interval '1 day';
    ip := public.req_ip();
    select count(*) into k from public.exam_tries t where t.at > now() - interval '10 minutes' and (ip is null or t.ip_hash = ip);
    if k < 400 then insert into public.exam_tries(ip_hash) values (ip); end if;
    if k >= (case when ip is null then 300 else 20 end) then perform pg_sleep(1); end if;
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_info(text) from public;
grant execute on function public.exam_info(text) to anon, authenticated;

create or replace function public.exam_start(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  x := public.exam_ctx(p_token);
  if x->>'state' = 'ready' then
    if x->>'kind' = 'kt' then
      perform public.sys_put(x->>'aid', jsonb_build_object('cid', x->>'cid', 'n', x->>'n', 'startedAt', now_iso, 'choices', '{}'::jsonb, 'done', false, 'via', 'link'));
    else
      perform public.sys_put(x->>'aid', (case when jsonb_typeof(x->'a') = 'object' then x->'a' else '{}'::jsonb end) || jsonb_build_object('cid', x->>'cid', 'n', x->>'n', 'startedAt', now_iso, 'via', 'link'));
    end if;
    x := public.exam_ctx(p_token);
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_start(text) from public;
grant execute on function public.exam_start(text) to anon, authenticated;

-- answers: only the test's own questions and the four options are kept
create or replace function public.exam_clean(d jsonb, p_choices jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(q->>'id', p_choices->>(q->>'id')), '{}'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end) q
   where jsonb_typeof(p_choices) = 'object' and p_choices->>(q->>'id') in ('a', 'b', 'c', 'd')
$$;

-- p_done false: save while answering. p_done true: hand in.
create or replace function public.exam_save(p_token text, p_choices jsonb, p_done boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; a jsonb; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  if length(coalesce(p_choices, '{}'::jsonb)::text) > 20000 then return jsonb_build_object('state', 'na'); end if;
  x := public.exam_ctx(p_token);
  if x->>'kind' = 'kt' and x->>'state' = 'running' then
    a := (x->'a') || jsonb_build_object('choices', public.exam_clean(x->'d', coalesce(p_choices, '{}'::jsonb)));
    if p_done then a := a || jsonb_build_object('done', true, 'at', now_iso); end if;
    perform public.sys_put(x->>'aid', a);
    x := public.exam_ctx(p_token);
  elsif x->>'kind' = 'kt' and x->>'state' = 'over' then
    perform public.sys_put(x->>'aid', (x->'a') || jsonb_build_object('done', true, 'auto', true,
      'at', to_char((x->>'dl')::timestamptz at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
    x := public.exam_ctx(p_token);
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_save(text, jsonb, boolean) from public;
grant execute on function public.exam_save(text, jsonb, boolean) to anon, authenticated;

-- practical: the solution was uploaded under exam/<link hash>/<file>; record it
create or replace function public.exam_handin(p_token text, p_file text, p_label text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; path text; sz bigint; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  x := public.exam_ctx(p_token);
  if x->>'kind' = 'pr' and x->>'state' = 'running' and coalesce(p_file, '') ~ '^[A-Za-z0-9._-]{1,80}\.(zip|rar|7z)$' then
    path := 'exam/' || (x->>'h') || '/' || p_file;
    select coalesce((o.metadata->>'size')::bigint, 0) into sz from storage.objects o where o.bucket_id = 'files' and o.name = path;
    if sz is not null then
      perform public.sys_put(x->>'aid', (x->'a') || jsonb_build_object('at', now_iso,
        'file', jsonb_build_object('name', left(regexp_replace(coalesce(nullif(trim(p_label), ''), p_file), '[<>"]', '', 'g'), 120), 'url', '#sbfile:' || path, 'path', path, 'size', sz)));
      x := public.exam_ctx(p_token);
    end if;
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_handin(text, text, text) from public;
grant execute on function public.exam_handin(text, text, text) to anon, authenticated;

-- storage: the test file is readable while its window is open; a solution may be uploaded only under a started link
create or replace function public.exam_file_ok(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'flow' and d.id like 'prt\_\_%' and d.data->>'status' = 'published'
     and coalesce(d.data->'file'->>'path', substr(coalesce(d.data->'file'->>'url', ''), 9)) = p_name
     and now() between public.riyadh_ts(d.data->>'from') and public.riyadh_ts(d.data->>'to'))
$$;
create or replace function public.exam_upload_ok(p_hash text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.exam_links l
     join public.docs s on s.col = 'flow' and s.id = 'prs__' || l.n || '__' || l.cid
     join public.docs t on t.col = 'flow' and t.id = 'prt__' || l.n
     join public.docs c on c.col = 'competitors' and c.id = l.cid
    where l.tok_hash = p_hash and l.kind = 'pr' and coalesce(s.data->>'startedAt', '') <> '' and t.data->>'status' = 'published'
      and coalesce(c.data->>'status', 'active') = 'active' and c.data->>'stage' = 'practical'
      and now() <= public.riyadh_ts(t.data->>'to'))
$$;
revoke all on function public.exam_file_ok(text) from public;
revoke all on function public.exam_upload_ok(text) from public;
grant execute on function public.exam_file_ok(text) to anon;
grant execute on function public.exam_upload_ok(text) to anon;
drop policy if exists files_exam_read on storage.objects;
create policy files_exam_read on storage.objects for select to anon
  using (bucket_id = 'files' and public.exam_file_ok(name));
drop policy if exists files_exam_upload on storage.objects;
create policy files_exam_upload on storage.objects for insert to anon
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = 'exam'
              and lower(storage.extension(name)) in ('zip', 'rar', '7z')
              and public.exam_upload_ok((storage.foldername(name))[2]));

-- every 5 minutes: close knowledge attempts whose time is over, with the answers given so far
create or replace function public.exam_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; k int := 0; dl timestamptz;
begin
  for r in
    select a.id, a.data as a, t.data as d from public.docs a
      join public.docs t on t.col = 'flow' and t.id = 'kt__' || split_part(a.id, '__', 2)
     where a.col = 'flow' and a.id like 'kta\_\_%' and not coalesce((a.data->>'done')::boolean, false) and coalesce(a.data->>'startedAt', '') <> ''
  loop
    begin
      dl := least((r.a->>'startedAt')::timestamptz + make_interval(secs => (r.d->>'minutes')::numeric * 60), coalesce(public.riyadh_ts(r.d->>'to'), 'infinity'::timestamptz));
      if now() > dl + interval '90 seconds' then
        update public.docs set data = data || jsonb_build_object('done', true, 'auto', true, 'at', to_char(dl at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))
          where col = 'flow' and id = r.id;
        k := k + 1;
      end if;
    exception when others then null; end;
  end loop;
  return k;
end $$;
revoke all on function public.exam_sweep() from public, anon, authenticated;
do $$ begin perform cron.unschedule('ss-exam-sweep'); exception when others then null; end $$;
select cron.schedule('ss-exam-sweep', '*/5 * * * *', 'select public.exam_sweep()');

-- ---------- sending the links ----------
create or replace function public.exam_may(p_n text, p_kind text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_kind in ('kt', 'pr') and coalesce(p_n, '') ~ '^[A-Za-z0-9]{1,8}$'
     and (public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())))
$$;
revoke all on function public.exam_may(text, text) from public, anon, authenticated;

create or replace function public.exam_plan(p_n text, p_kind text, out d jsonb, out issues text[])
language plpgsql stable security definer set search_path = public as $$
begin
  issues := array[]::text[];
  select x.data into d from public.docs x where x.col = 'flow' and x.id = (case p_kind when 'kt' then 'kt__' else 'prt__' end) || p_n;
  if d is null or coalesce(d->>'status', '') <> 'published' then issues := issues || 'unpublished'::text; return; end if;
  if public.riyadh_ts(d->>'from') is null or public.riyadh_ts(d->>'to') is null or public.riyadh_ts(d->>'to') <= public.riyadh_ts(d->>'from') then issues := issues || 'window'::text;
  elsif public.riyadh_ts(d->>'to') <= now() then issues := issues || 'past'::text; end if;
  if coalesce(d->>'minutes', '') !~ '^[0-9]+(\.[0-9]+)?$' or (d->>'minutes')::numeric <= 0 then issues := issues || 'minutes'::text; end if;
  if p_kind = 'kt' and coalesce(jsonb_array_length(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end), 0) = 0 then issues := issues || 'questions'::text; end if;
  if p_kind = 'pr' and coalesce(d->'file'->>'path', substr(coalesce(d->'file'->>'url', ''), 9), '') = '' then issues := issues || 'file'::text; end if;
end $$;
revoke all on function public.exam_plan(text, text) from public, anon, authenticated;

create or replace function public.exam_send_info(p_n text, p_kind text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p record; k int; last record; stg text := case p_kind when 'kt' then 'knowledge' else 'practical' end;
begin
  if not coalesce(public.exam_may(p_n, p_kind), false) then return jsonb_build_object('ok', false); end if;
  select * into p from public.exam_plan(p_n, p_kind);
  select count(*) into k from public.ws_rcpt(p_n, stg);
  select * into last from public.exam_sends s where s.n = p_n and s.kind = p_kind order by s.at desc limit 1;
  return jsonb_build_object('ok', true, 'count', k, 'issues', to_jsonb(p.issues), 'left', public.mail_left(), 'sentAt', last.at, 'sentCnt', last.cnt,
    'from', p.d->>'from', 'to', p.d->>'to', 'minutes', p.d->'minutes',
    'questions', coalesce(jsonb_array_length(case when jsonb_typeof(p.d->'questions') = 'array' then p.d->'questions' else '[]'::jsonb end), 0));
end $$;
revoke all on function public.exam_send_info(text, text) from public, anon;
grant execute on function public.exam_send_info(text, text) to authenticated;

create or replace function public.exam_send(p_n text, p_kind text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare p record; k int; api_key text; r record; tok text; arr jsonb := '[]'::jsonb; me text; stg text := case p_kind when 'kt' then 'knowledge' else 'practical' end;
  skn text; body text; subj text; f text; t text; n_q int;
begin
  if not coalesce(public.exam_may(p_n, p_kind), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into p from public.exam_plan(p_n, p_kind);
  if array_length(p.issues, 1) is not null then return jsonb_build_object('ok', false, 'reason', 'incomplete', 'issues', to_jsonb(p.issues)); end if;
  select count(*) into k from public.ws_rcpt(p_n, stg);
  if k = 0 then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if public.mail_left() < k then return jsonb_build_object('ok', false, 'reason', 'cap', 'left', public.mail_left(), 'count', k); end if;
  begin select s.decrypted_secret into api_key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then api_key := null; end;
  if coalesce(api_key, '') = '' then return jsonb_build_object('ok', false, 'reason', 'mail'); end if;
  skn := p_n || coalesce(' ' || public.skill_name(p_n), '');
  f := to_char(public.riyadh_ts(p.d->>'from') at time zone 'Asia/Riyadh', 'DD/MM/YYYY HH24:MI'); t := to_char(public.riyadh_ts(p.d->>'to') at time zone 'Asia/Riyadh', 'DD/MM/YYYY HH24:MI');
  n_q := coalesce(jsonb_array_length(case when jsonb_typeof(p.d->'questions') = 'array' then p.d->'questions' else '[]'::jsonb end), 0);
  subj := (case p_kind when 'kt' then 'الاختبار المعرفي' else 'الاختبار العملي' end) || ' – المهارات السعودية';
  for r in select * from public.ws_rcpt(p_n, stg) order by cid loop
    tok := encode(gen_random_bytes(24), 'hex');
    delete from public.exam_links where cid = r.cid and kind = p_kind;
    insert into public.exam_links(tok_hash, cid, n, kind) values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), r.cid, p_n, p_kind);
    body := '<p>موعد ' || (case p_kind when 'kt' then 'الاختبار المعرفي' else 'الاختبار العملي' end) || ' لمهارة ' || public.esc_html(skn) || ':</p>'
         || '<table style="border-collapse:collapse;margin:12px 0" cellpadding="8">'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">يفتح</td><td style="border:1px solid #d9d6ea" dir="ltr">' || f || '</td></tr>'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">يغلق</td><td style="border:1px solid #d9d6ea" dir="ltr">' || t || '</td></tr>'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">المدة</td><td style="border:1px solid #d9d6ea">' || (p.d->>'minutes') || ' دقيقة</td></tr>'
         || case when p_kind = 'kt' then '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">عدد الأسئلة</td><td style="border:1px solid #d9d6ea">' || n_q || '</td></tr>' else '' end
         || '</table>'
         || case when p_kind = 'kt' then '<p>يبدأ الوقت عند الضغط على «ابدأ» ولا يتوقف. من لم يؤدِّ الاختبار قبل الإغلاق تُسجَّل درجته صفراً.</p>'
                 else '<p>يبدأ الوقت عند تحميل ملف الاختبار ولا يتوقف، ويُرفع الحل من الرابط نفسه. التأخير عن المدة يُخصم من الدرجة، ومن لم يسلّم قبل الإغلاق تُسجَّل درجته صفراً.</p>' end
         || '<p><a href="https://saudiskills.org/#exam-' || tok || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">رابط الاختبار</a></p>'
         || '<p style="color:#6b6790;font-size:13px">هذا رابطك الشخصي، فلا تشاركه مع أحد.<br><span dir="ltr" style="word-break:break-all">https://saudiskills.org/#exam-' || tok || '</span></p>';
    arr := arr || jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(r.email), 'subject', subj, 'html', public.mail_wrap(r.name, body));
    if jsonb_array_length(arr) >= 100 then
      perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr, headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
      arr := '[]'::jsonb;
    end if;
  end loop;
  if jsonb_array_length(arr) > 0 then
    perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr, headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
  end if;
  select lower(pr.email) into me from public.profiles pr where pr.id = auth.uid();
  insert into public.exam_sends(n, kind, by_email, cnt, opens) values (p_n, p_kind, me, k, public.riyadh_ts(p.d->>'from'));
  insert into public.mail_log(kind, n, st, cnt) values ('exam_' || p_kind, p_n, stg, k);
  return jsonb_build_object('ok', true, 'sent', k);
end $$;
revoke all on function public.exam_send(text, text) from public, anon;
grant execute on function public.exam_send(text, text) to authenticated;

-- =====================================================================
-- Round 18 (2 Dec 2026): what the administration needs for the skill indicators: when each schedule and each
-- set of test links was sent, and how far ahead of the event. Administrator and Official Delegate only.
-- Safe to re-run.
-- =====================================================================
create or replace function public.send_log() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') not in ('admin', 'od') then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true,
    'ws', coalesce((select jsonb_agg(jsonb_build_object('n', i.n, 'st', i.st, 'at', i.at, 'cnt', i.cnt, 'first', i.first_at) order by i.at) from public.ws_invites i), '[]'::jsonb),
    'ex', coalesce((select jsonb_agg(jsonb_build_object('n', s.n, 'kind', s.kind, 'at', s.at, 'cnt', s.cnt, 'first', s.opens) order by s.at) from public.exam_sends s), '[]'::jsonb),
    'mailLeft', public.mail_left(),
    'mailToday', coalesce((select sum(cnt) from public.mail_log where at >= (date_trunc('day', now() at time zone 'Asia/Riyadh') at time zone 'Asia/Riyadh')), 0));
end $$;
revoke all on function public.send_log() from public, anon;
grant execute on function public.send_log() to authenticated;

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

-- =====================================================================
-- Round 22 (2 Dec 2026): large files of the approved experts go to the secretariat's own Google Drive.
-- The secretariat's Google account is connected once by the administrator. Its refresh token and the client
-- secret live only in Supabase Vault ( drive_refresh_token , google_client_secret ) and never reach a browser.
-- The database opens an upload session with Google and hands the browser the session address only; the file
-- itself travels from the browser straight to Google.
-- Needs the Vault secret  google_client_secret  (added by the administrator). Safe to re-run.
-- =====================================================================
create extension if not exists http with schema extensions;

create table if not exists public.drive_state (k text primary key, v text, at timestamptz not null default now());
alter table public.drive_state enable row level security;
revoke all on public.drive_state from anon, authenticated;
create table if not exists public.drive_log (id bigserial primary key, at timestamptz not null default now(), uid uuid, n text, op text, name text, size bigint, file_id text);
create index if not exists drive_log_at_i on public.drive_log (at);
alter table public.drive_log enable row level security;
revoke all on public.drive_log from anon, authenticated;

create or replace function public.drive_set(p_k text, p_v text) returns void
language sql security definer set search_path = public as
$$ insert into public.drive_state(k, v, at) values (p_k, p_v, now()) on conflict (k) do update set v = excluded.v, at = now() $$;
revoke all on function public.drive_set(text, text) from public, anon, authenticated;

create or replace function public.drive_connected() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from vault.decrypted_secrets s where s.name = 'drive_refresh_token')
      and exists (select 1 from vault.decrypted_secrets s where s.name = 'google_client_secret')
      and exists (select 1 from public.drive_state where k = 'cid') $$;
revoke all on function public.drive_connected() from public, anon, authenticated;

-- who may use the secretariat's Drive for a skill: administrator, delegate, or the approved expert of that skill
create or replace function public.drive_may(p_n text) returns boolean
language sql stable security definer set search_path = public as
$$ select coalesce(public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())), false) $$;
revoke all on function public.drive_may(text) from public, anon, authenticated;

create or replace function public.drive_status() returns jsonb
language sql stable security definer set search_path = public as
$$ select jsonb_build_object('connected', coalesce(public.my_role(), '') in ('admin', 'od', 'expert') and public.drive_connected(),
     'secret', case when public.my_role() = 'admin' then exists (select 1 from vault.decrypted_secrets s where s.name = 'google_client_secret') end,
     'at', case when public.my_role() in ('admin', 'od') then (select at from public.drive_state where k = 'cid') end) $$;
revoke all on function public.drive_status() from public, anon;
grant execute on function public.drive_status() to authenticated;

-- one-time connection by the administrator: the code Google returns is exchanged here, and the refresh token goes to Vault
create or replace function public.drive_connect(p_code text, p_cid text, p_redirect text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare sec text; st int; body jsonb; rt text; sid uuid;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return 'forbidden'; end if;
  if coalesce(p_code, '') = '' or coalesce(p_cid, '') !~ '^[0-9A-Za-z._-]{10,200}$' or coalesce(p_redirect, '') not in ('https://saudiskills.org/', 'https://www.saudiskills.org/') then return 'invalid'; end if;
  select s.decrypted_secret into sec from vault.decrypted_secrets s where s.name = 'google_client_secret' limit 1;
  if coalesce(sec, '') = '' then return 'nosecret'; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '20');
  select h.status, h.content::jsonb into st, body from extensions.http(('POST', 'https://oauth2.googleapis.com/token', null, 'application/x-www-form-urlencoded',
    'grant_type=authorization_code&code=' || extensions.urlencode(p_code) || '&client_id=' || extensions.urlencode(p_cid) || '&client_secret=' || extensions.urlencode(sec) || '&redirect_uri=' || extensions.urlencode(p_redirect))::extensions.http_request) h;
  if st <> 200 then return 'google:' || coalesce(body->>'error', st::text); end if;
  rt := body->>'refresh_token';
  if coalesce(rt, '') = '' then return 'norefresh'; end if;
  select s.id into sid from vault.secrets s where s.name = 'drive_refresh_token' limit 1;
  if sid is null then perform vault.create_secret(rt, 'drive_refresh_token', 'Google Drive of the secretariat (set by the site)');
  else perform vault.update_secret(sid, rt); end if;
  perform public.drive_set('cid', p_cid);
  perform public.drive_set('tok', body->>'access_token');
  perform public.drive_set('exp', (extract(epoch from now())::bigint + coalesce((body->>'expires_in')::int, 3000))::text);
  delete from public.drive_state where k = 'root' or k like 'f:%';
  return 'ok';
end $$;
revoke all on function public.drive_connect(text, text, text) from public, anon;
grant execute on function public.drive_connect(text, text, text) to authenticated;

create or replace function public.drive_token() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; ex bigint; sec text; rt text; cid text; st int; body jsonb;
begin
  select v into tok from public.drive_state where k = 'tok'; select v::bigint into ex from public.drive_state where k = 'exp';
  if tok is not null and ex is not null and ex - 120 > extract(epoch from now())::bigint then return tok; end if;
  select s.decrypted_secret into sec from vault.decrypted_secrets s where s.name = 'google_client_secret' limit 1;
  select s.decrypted_secret into rt from vault.decrypted_secrets s where s.name = 'drive_refresh_token' limit 1;
  select v into cid from public.drive_state where k = 'cid';
  if sec is null or rt is null or cid is null then return null; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '20');
  select h.status, h.content::jsonb into st, body from extensions.http(('POST', 'https://oauth2.googleapis.com/token', null, 'application/x-www-form-urlencoded',
    'grant_type=refresh_token&refresh_token=' || extensions.urlencode(rt) || '&client_id=' || extensions.urlencode(cid) || '&client_secret=' || extensions.urlencode(sec))::extensions.http_request) h;
  if st <> 200 or coalesce(body->>'access_token', '') = '' then perform public.drive_set('err', left(coalesce(body->>'error', st::text), 80)); return null; end if;
  perform public.drive_set('tok', body->>'access_token');
  perform public.drive_set('exp', (extract(epoch from now())::bigint + coalesce((body->>'expires_in')::int, 3000))::text);
  return body->>'access_token';
end $$;
revoke all on function public.drive_token() from public, anon, authenticated;

create or replace function public.drive_api(p_method text, p_path text, p_body jsonb default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare tok text := public.drive_token(); st int; c text;
begin
  if tok is null then return jsonb_build_object('_status', 0); end if;
  select h.status, h.content into st, c from extensions.http((p_method, 'https://www.googleapis.com/drive/v3/' || p_path,
    array[extensions.http_header('Authorization', 'Bearer ' || tok)], case when p_body is null then null else 'application/json' end, p_body::text)::extensions.http_request) h;
  return coalesce(case when coalesce(c, '') like '{%' then c::jsonb end, '{}'::jsonb) || jsonb_build_object('_status', st);
end $$;
revoke all on function public.drive_api(text, text, jsonb) from public, anon, authenticated;

create or replace function public.drive_folder(p_n text) returns text
language plpgsql security definer set search_path = public as $$
declare root text; f text; r jsonb;
begin
  select v into root from public.drive_state where k = 'root';
  if root is null then
    r := public.drive_api('POST', 'files?fields=id', jsonb_build_object('name', 'ملفات خبراء المهارات السعودية', 'mimeType', 'application/vnd.google-apps.folder'));
    root := r->>'id'; if root is null then return null; end if; perform public.drive_set('root', root);
  end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  if f is null then
    r := public.drive_api('POST', 'files?fields=id', jsonb_build_object('name', p_n || ' ' || coalesce(public.skill_name(p_n), ''), 'mimeType', 'application/vnd.google-apps.folder', 'parents', jsonb_build_array(root)));
    f := r->>'id'; if f is null then return null; end if; perform public.drive_set('f:' || p_n, f);
  end if;
  return f;
end $$;
revoke all on function public.drive_folder(text) from public, anon, authenticated;

-- open an upload session; the browser sends the bytes to the returned address
create or replace function public.drive_begin(p_n text, p_name text, p_size bigint, p_type text, p_origin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; f text; st int; loc text; nm text := left(regexp_replace(coalesce(p_name, ''), '[\x00-\x1f/\\]', '', 'g'), 200); k int;
begin
  if not public.drive_may(p_n) or coalesce(p_n, '') !~ '^[A-Za-z0-9]{1,8}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  if not public.drive_connected() then return jsonb_build_object('ok', false, 'reason', 'notconnected'); end if;
  if nm = '' or coalesce(p_size, 0) <= 0 or p_size > 5368709120 then return jsonb_build_object('ok', false, 'reason', 'size'); end if;
  if coalesce(p_origin, '') not in ('https://saudiskills.org', 'https://www.saudiskills.org') then return jsonb_build_object('ok', false, 'reason', 'origin'); end if;
  delete from public.drive_log where at < now() - interval '90 days';
  select count(*) into k from public.drive_log l where l.uid = auth.uid() and l.op = 'begin' and l.at > now() - interval '1 hour';
  if k >= 30 then return jsonb_build_object('ok', false, 'reason', 'busy'); end if;
  tok := public.drive_token(); if tok is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  f := public.drive_folder(p_n); if f is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  select h.status, (select x.value from unnest(h.headers) x where lower(x.field) = 'location' limit 1) into st, loc
    from extensions.http(('POST', 'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id',
      array[extensions.http_header('Authorization', 'Bearer ' || tok), extensions.http_header('X-Upload-Content-Type', coalesce(nullif(p_type, ''), 'application/octet-stream')),
            extensions.http_header('X-Upload-Content-Length', p_size::text), extensions.http_header('Origin', p_origin)],
      'application/json; charset=UTF-8', jsonb_build_object('name', nm, 'parents', jsonb_build_array(f))::text)::extensions.http_request) h;
  if st <> 200 or loc is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  insert into public.drive_log(uid, n, op, name, size) values (auth.uid(), p_n, 'begin', nm, p_size);
  return jsonb_build_object('ok', true, 'url', loc);
end $$;
revoke all on function public.drive_begin(text, text, bigint, text, text) from public, anon;
grant execute on function public.drive_begin(text, text, bigint, text, text) to authenticated;

-- after the upload: the file must sit in the folder of that skill; it is then shared by link
create or replace function public.drive_done(p_n text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,name,size,parents,trashed');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  perform public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone'));
  insert into public.drive_log(uid, n, op, name, size, file_id) values (auth.uid(), p_n, 'done', m->>'name', (m->>'size')::bigint, p_id);
  return jsonb_build_object('ok', true, 'id', p_id, 'name', m->>'name', 'size', (m->>'size')::bigint, 'url', 'https://drive.google.com/file/d/' || p_id || '/view');
end $$;
revoke all on function public.drive_done(text, text) from public, anon;
grant execute on function public.drive_done(text, text) to authenticated;

create or replace function public.drive_trash(p_n text, p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return 'forbidden'; end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,parents');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return 'forbidden'; end if;
  m := public.drive_api('PATCH', 'files/' || p_id, jsonb_build_object('trashed', true));
  insert into public.drive_log(uid, n, op, file_id) values (auth.uid(), p_n, 'trash', p_id);
  return case when (m->>'_status')::int = 200 then 'ok' else 'google' end;
end $$;
revoke all on function public.drive_trash(text, text) from public, anon;
grant execute on function public.drive_trash(text, text) to authenticated;

-- =====================================================================
-- Round 23 (2 Dec 2026): a large file the expert keeps to himself is not shared by link on Google Drive.
-- drive_done shares only when asked; drive_share turns the public link on or off when the expert shows or hides
-- the file. Only files inside the folder of that skill in the secretariat's Drive. Safe to re-run.
-- =====================================================================
drop function if exists public.drive_done(text, text);
create or replace function public.drive_done(p_n text, p_id text, p_share boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,name,size,parents,trashed');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  if coalesce(p_share, true) then perform public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone')); end if;
  insert into public.drive_log(uid, n, op, name, size, file_id) values (auth.uid(), p_n, case when coalesce(p_share, true) then 'done' else 'done-private' end, m->>'name', (m->>'size')::bigint, p_id);
  return jsonb_build_object('ok', true, 'id', p_id, 'name', m->>'name', 'size', (m->>'size')::bigint, 'shared', coalesce(p_share, true), 'url', 'https://drive.google.com/file/d/' || p_id || '/view');
end $$;
revoke all on function public.drive_done(text, text, boolean) from public, anon;
grant execute on function public.drive_done(text, text, boolean) to authenticated;

create or replace function public.drive_share(p_n text, p_id text, p_on boolean) returns text
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb; st int;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' or p_on is null then return 'forbidden'; end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,parents');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return 'forbidden'; end if;
  if p_on then m := public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone'));
  else m := public.drive_api('DELETE', 'files/' || p_id || '/permissions/anyoneWithLink'); end if;
  st := (m->>'_status')::int;
  insert into public.drive_log(uid, n, op, file_id) values (auth.uid(), p_n, case when p_on then 'share' else 'unshare' end, p_id);
  return case when st in (200, 204) or (not p_on and st = 404) then 'ok' else 'google' end;
end $$;
revoke all on function public.drive_share(text, text, boolean) from public, anon;
grant execute on function public.drive_share(text, text, boolean) to authenticated;

-- =====================================================================
-- Round 24 (2 Dec 2026): the workshop manager.
-- An administrative user (role "viewer") whose screens include "equip" sees only the bills of quantities
-- assigned to him (boq data: asgKind = 'w', asgId = his id), without the source, prices or the consumables amount.
-- He marks each item provided (ok = true) or not (ok = false). When the list was assigned to him directly
-- (no expert filled it: xFilled is not true) he may also add, edit and remove items; prices are kept by the database.
-- A list assigned to a workshop manager is closed to the expert. Safe to re-run.
-- =====================================================================
create or replace function public.scopes_ok(p text[]) returns text[]
language sql immutable as
$$ select coalesce(array_agg(distinct x), '{}') from unnest(coalesce(p, '{}')) x where x in ('kpi', 'comps', 'plan', 'files', 'equip') $$;

create or replace function public.equip_me() returns boolean
language sql stable security definer set search_path = public as
$$ select coalesce(public.my_role() = 'viewer' and 'equip' = any(public.my_scopes()), false) $$;
revoke all on function public.equip_me() from public, anon, authenticated;

create or replace function public.equip_item(x jsonb) returns jsonb
language sql immutable as
$$ select jsonb_strip_nulls(jsonb_build_object('k', x->'k', 'ch', x->'ch', 'ar', x->'ar', 'en', x->'en', 'spec', x->'spec', 'unit', x->'unit',
     'q', x->'q', 'note', x->'note', 'ok', x->'ok', 'okAt', x->'okAt')) $$;

create or replace function public.equip_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.equip_me() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'key', d.id, 'n', d.data->>'n', 'status', d.data->>'status',
      'direct', not coalesce((d.data->>'xFilled')::boolean, false),
      'city', (select c->>'name' from public.docs p, jsonb_array_elements(case when jsonb_typeof(p.data->'cities') = 'array' then p.data->'cities' else '[]'::jsonb end) c
               where p.col = 'plans' and p.id = d.data->>'plan' and c->>'id' = d.data->>'city' limit 1),
      'plan', (select p.data->>'name' from public.docs p where p.col = 'plans' and p.id = d.data->>'plan'),
      'items', coalesce((select jsonb_agg(public.equip_item(x)) from jsonb_array_elements(case when jsonb_typeof(d.data->'items') = 'array' then d.data->'items' else '[]'::jsonb end) x), '[]'::jsonb))
      order by d.data->>'n')
    from public.docs d where d.col = 'boq' and d.data->>'asgKind' = 'w' and d.data->>'asgId' = auth.uid()::text
      and coalesce(d.data->>'status', '') in ('open', 'submitted', 'approved')), '[]'::jsonb);
end $$;
revoke all on function public.equip_list() from public, anon;
grant execute on function public.equip_list() to authenticated;

-- write a bill of quantities as the system (the caller has no row access)
create or replace function public.equip_put(p_key text, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare claims text;
begin
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs set data = p_data where col = 'boq' and id = p_key;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
end $$;
revoke all on function public.equip_put(text, jsonb) from public, anon, authenticated;

create or replace function public.equip_mark(p_key text, p_k text, p_ok boolean) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; it jsonb := '[]'::jsonb; x jsonb; hit boolean := false; me text := auth.uid()::text;
begin
  if not public.equip_me() then return 'forbidden'; end if;
  select data into d from public.docs where col = 'boq' and id = p_key and data->>'asgKind' = 'w' and data->>'asgId' = me;
  if d is null then return 'forbidden'; end if;
  if coalesce(d->>'status', '') <> 'open' then return 'closed'; end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(d->'items') = 'array' then d->'items' else '[]'::jsonb end) loop
    if x->>'k' = p_k then
      hit := true;
      x := case when p_ok is null then x - 'ok' - 'okAt' - 'okBy' else x || jsonb_build_object('ok', p_ok, 'okAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI'), 'okBy', me) end;
    end if;
    it := it || jsonb_build_array(x);
  end loop;
  if not hit then return 'none'; end if;
  perform public.equip_put(p_key, d || jsonb_build_object('items', it));
  return 'ok';
end $$;
revoke all on function public.equip_mark(text, text, boolean) from public, anon;
grant execute on function public.equip_mark(text, text, boolean) to authenticated;

-- direct assignment only: replace the item list. Known items keep their source, price and suggested quantity.
create or replace function public.equip_save(p_key text, p_items jsonb, p_submit boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; it jsonb := '[]'::jsonb; x jsonb; o jsonb; me text := auth.uid()::text; nk text; n int := 0;
begin
  if not public.equip_me() then return 'forbidden'; end if;
  select data into d from public.docs where col = 'boq' and id = p_key and data->>'asgKind' = 'w' and data->>'asgId' = me;
  if d is null then return 'forbidden'; end if;
  if coalesce(d->>'status', '') <> 'open' then return 'closed'; end if;
  if coalesce((d->>'xFilled')::boolean, false) then return 'locked'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 400 then return 'invalid'; end if;
  for x in select * from jsonb_array_elements(p_items) loop
    n := n + 1;
    select e into o from jsonb_array_elements(case when jsonb_typeof(d->'items') = 'array' then d->'items' else '[]'::jsonb end) e where e->>'k' = x->>'k' limit 1;
    nk := case when o is not null then o->>'k' else 'w' || substr(md5(random()::text || clock_timestamp()::text), 1, 10) end;
    it := it || jsonb_build_array(coalesce(o, jsonb_build_object('so', 'buy', 'price', '', 'av', '', 'loc', '')) || jsonb_build_object(
      'k', nk,
      'ch', left(coalesce(nullif(x->>'ch', ''), o->>'ch', 'eq'), 10),
      'ar', left(coalesce(x->>'ar', ''), 200), 'en', left(coalesce(x->>'en', ''), 200),
      'spec', left(coalesce(x->>'spec', ''), 1000), 'unit', left(coalesce(x->>'unit', ''), 30),
      'q', case when coalesce(x->>'q', '') ~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' then (x->>'q')::numeric else 0 end,
      'note', left(coalesce(x->>'note', ''), 500)));
  end loop;
  d := d || jsonb_build_object('items', it);
  if p_submit then
    d := d || jsonb_build_object('status', 'submitted', 'hist', coalesce(d->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('s', 'submitted', 'at', now(), 'by', 'workshop', 'note', '')));
  end if;
  perform public.equip_put(p_key, d);
  return 'ok';
end $$;
revoke all on function public.equip_save(text, jsonb, boolean) from public, anon;
grant execute on function public.equip_save(text, jsonb, boolean) to authenticated;

-- an expert cannot change a list assigned to a workshop manager, nor the marks of one
create or replace function public.boq_expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col <> 'boq' or coalesce(public.my_role(), '') <> 'expert' then return new; end if;
  if tg_op = 'UPDATE' and coalesce(old.data->>'asgKind', '') = 'w' then raise exception 'assigned to the workshop'; end if;
  if coalesce(new.data->>'asgKind', '') = 'w' then raise exception 'assigned to the workshop'; end if;
  return new;
end $$;
drop trigger if exists docs_boq_expert_guard on public.docs;
create trigger docs_boq_expert_guard before insert or update on public.docs for each row execute function public.boq_expert_guard();

-- =====================================================================
-- Round 25 (2 Dec 2026): a bill of quantities opened to the skill expert is visible to him at once,
-- without delegating the whole preparation screen. He reads it while it is open, submitted or approved,
-- and saves it while it is open, as long as it is not assigned to a workshop manager. Safe to re-run.
-- =====================================================================
create or replace function public.boq_assigned(p_id text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'boq' and d.id = p_id
                 and coalesce(d.data->>'status', '') = 'open' and coalesce(d.data->>'asgKind', 'x') <> 'w')
$$;
revoke all on function public.boq_assigned(text) from public, anon;
grant execute on function public.boq_assigned(text) to authenticated;

create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq','natlist')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              when p_col = 'natlist' then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))
              when p_col = 'boq' then (p_skill = any(public.my_skills()) and (public.prep_open(p_skill) or public.boq_assigned(p_id)))
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;
revoke execute on function public.expert_may_write(text,text,text) from anon;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col <> 'natlist' or (skill is not null and public.prep_open(skill)))
         and (col <> 'boq' or (skill is not null and (public.prep_open(skill) or (coalesce(data->>'status', '') in ('open', 'submitted', 'approved') and coalesce(data->>'asgKind', 'x') <> 'w'))))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));


-- ===== Round 26: no money for experts =====
-- =====================================================================
-- Round 26 (3 Dec 2026)
--  A. No money reaches an expert. The plan, the price list, the bills of quantities and the national template are no
--     longer readable row by row by experts. expert_docs() returns their own share without prices; expert_doc_put()
--     saves a bill of quantities or a national template and keeps the prices already stored.
--  B. The workshop manager marks items provided while the list is open, submitted or approved; only editing the
--     items still needs an open list assigned to him directly.
-- Safe to re-run.
-- =====================================================================

-- ---------- A ----------
create or replace function public.money_items(x jsonb) returns jsonb
language sql immutable as
$$ select coalesce((select jsonb_agg(case when jsonb_typeof(e) = 'object' then e - 'price' else e end)
                    from jsonb_array_elements(case when jsonb_typeof(x) = 'array' then x else '[]'::jsonb end) e), '[]'::jsonb) $$;

create or replace function public.money_strip(p_col text, d jsonb) returns jsonb
language sql immutable as $$
  select case p_col
    when 'boq' then d || jsonb_build_object('items', public.money_items(d->'items'))
                      || case when jsonb_typeof(d->'cons') = 'object' then jsonb_build_object('cons', (d->'cons') - 'amount') else '{}'::jsonb end
    when 'natlist' then d || jsonb_build_object('items', public.money_items(d->'items'))
                      || case when jsonb_typeof(d->'cons') = 'object' then jsonb_build_object('cons', (d->'cons') - 'per' - 'amount') else '{}'::jsonb end
    when 'plans' then jsonb_strip_nulls(jsonb_build_object('v', d->'v', 'name', d->'name', 'level', d->'level', 'sat', d->'sat', 'hours', d->'hours', 'phases', d->'phases',
                      'appr', d->'appr', 'vat', 0, 'cont', 0, 'cats', '[]'::jsonb, 'ceremony', '{}'::jsonb, 'rates', '{}'::jsonb, 'central', '{}'::jsonb,
                      'cities', coalesce((select jsonb_agg(jsonb_build_object('id', c->'id', 'name', c->'name', 'host', c->'host', 'ws', c->'ws', 'nights', c->'nights',
                                   'staff', '[]'::jsonb, 'ops', '{}'::jsonb,
                                   'skills', coalesce((select jsonb_agg(jsonb_build_object('n', k->'n', 'c', k->'c', 'e', k->'e', 'hours', k->'hours', 'local', k->'local'))
                                                       from jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k), '[]'::jsonb)))
                                 from jsonb_array_elements(case when jsonb_typeof(d->'cities') = 'array' then d->'cities' else '[]'::jsonb end) c), '[]'::jsonb)))
    else d end
$$;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks','plans','prices','boq','natlist') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive'));

create or replace function public.expert_docs() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sk text[];
begin
  if coalesce(public.my_role(), '') <> 'expert' then return jsonb_build_object('ok', false); end if;
  sk := coalesce(public.my_skills(), '{}');
  return jsonb_build_object('ok', true,
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('plans', d.data))) from public.docs d
       where d.col = 'plans' and (
             exists (select 1 from jsonb_array_elements(case when jsonb_typeof(d.data->'cities') = 'array' then d.data->'cities' else '[]'::jsonb end) c,
                                   jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k where k->>'n' = any(sk))
          or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(d.data->'skills') = 'array' then d.data->'skills' else '[]'::jsonb end) n where n = any(sk)))), '[]'::jsonb),
    'boq', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('boq', d.data))) from public.docs d
       where d.col = 'boq' and d.skill = any(sk)
         and (public.prep_open(d.skill) or (coalesce(d.data->>'status', '') in ('open', 'submitted', 'approved') and coalesce(d.data->>'asgKind', 'x') <> 'w'))), '[]'::jsonb),
    'natlist', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('natlist', d.data))) from public.docs d
       where d.col = 'natlist' and d.skill = any(sk) and public.prep_open(d.skill)), '[]'::jsonb));
end $$;
revoke all on function public.expert_docs() from public, anon;
grant execute on function public.expert_docs() to authenticated;

-- keep the stored prices of known items (by k); new items carry no price; consumables amounts are kept
create or replace function public.money_keep(p_col text, p_old jsonb, p_new jsonb) returns jsonb
language plpgsql immutable as $$
declare it jsonb := '[]'::jsonb; x jsonb; o jsonb; c jsonb;
begin
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p_new->'items') = 'array' then p_new->'items' else '[]'::jsonb end) loop
    if jsonb_typeof(x) <> 'object' then continue; end if;
    o := null;
    if coalesce(x->>'k', '') <> '' then
      select e into o from jsonb_array_elements(case when jsonb_typeof(p_old->'items') = 'array' then p_old->'items' else '[]'::jsonb end) e where e->>'k' = x->>'k' limit 1;
    end if;
    it := it || jsonb_build_array((x - 'price') || jsonb_build_object('price', coalesce(o->'price', '""'::jsonb)));
  end loop;
  c := case when jsonb_typeof(p_new->'cons') = 'object' then p_new->'cons' else '{}'::jsonb end;
  c := (c - 'amount' - 'per')
       || case when p_old->'cons' ? 'amount' then jsonb_build_object('amount', p_old->'cons'->'amount') else '{}'::jsonb end
       || case when p_col = 'natlist' and p_old->'cons' ? 'per' then jsonb_build_object('per', p_old->'cons'->'per') else '{}'::jsonb end;
  return p_new || jsonb_build_object('items', it, 'cons', c);
end $$;

create or replace function public.expert_doc_put(p_col text, p_id text, p_data jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare sk text; old jsonb; claims text;
begin
  if coalesce(public.my_role(), '') <> 'expert' or p_col not in ('boq', 'natlist') or jsonb_typeof(p_data) <> 'object' then return 'forbidden'; end if;
  if coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{1,120}$' then return 'forbidden'; end if;
  sk := case when p_col = 'boq' then nullif(split_part(p_id, '__', 3), '') else p_id end;
  if sk is null or not public.expert_may_write(p_col, p_id, sk) then return 'forbidden'; end if;
  select data into old from public.docs where col = p_col and id = p_id;
  if p_col = 'boq' and coalesce(old->>'asgKind', 'x') = 'w' then return 'forbidden'; end if;
  if p_col = 'boq' then p_data := p_data || jsonb_build_object('asgKind', coalesce(old->>'asgKind', 'x'), 'asgId', coalesce(old->>'asgId', '')); end if;
  p_data := public.money_keep(p_col, coalesce(old, '{}'::jsonb), p_data);
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  insert into public.docs(col, id, data) values (p_col, p_id, p_data) on conflict (col, id) do update set data = excluded.data;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return 'ok';
end $$;
revoke all on function public.expert_doc_put(text, text, jsonb) from public, anon;
grant execute on function public.expert_doc_put(text, text, jsonb) to authenticated;

-- ---------- B ----------
create or replace function public.equip_mark(p_key text, p_k text, p_ok boolean) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; it jsonb := '[]'::jsonb; x jsonb; hit boolean := false; me text := auth.uid()::text;
begin
  if not public.equip_me() then return 'forbidden'; end if;
  select data into d from public.docs where col = 'boq' and id = p_key and data->>'asgKind' = 'w' and data->>'asgId' = me;
  if d is null then return 'forbidden'; end if;
  if coalesce(d->>'status', '') not in ('open', 'submitted', 'approved') then return 'closed'; end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(d->'items') = 'array' then d->'items' else '[]'::jsonb end) loop
    if x->>'k' = p_k then
      hit := true;
      x := case when p_ok is null then x - 'ok' - 'okAt' - 'okBy' else x || jsonb_build_object('ok', p_ok, 'okAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI'), 'okBy', me) end;
    end if;
    it := it || jsonb_build_array(x);
  end loop;
  if not hit then return 'none'; end if;
  perform public.equip_put(p_key, d || jsonb_build_object('items', it));
  return 'ok';
end $$;
revoke all on function public.equip_mark(text, text, boolean) from public, anon;
grant execute on function public.equip_mark(text, text, boolean) to authenticated;

-- experts write bills of quantities and the national template only through expert_doc_put
create or replace function public.boq_expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col not in ('boq', 'natlist') or coalesce(public.my_role(), '') <> 'expert' then return new; end if;
  raise exception 'experts save this document through expert_doc_put';
end $$;
drop trigger if exists docs_boq_expert_guard on public.docs;
create trigger docs_boq_expert_guard before insert or update on public.docs for each row execute function public.boq_expert_guard();


-- ===== Round 27: accounts screen =====
-- =====================================================================
-- Round 27 (3 Dec 2026): one simple accounts screen.
--  * account_list()            : admin = all accounts; Official Delegate = administrative (viewer) accounts only.
--  * account_create(p jsonb)   : one entry point for every role; "send" decides whether the sign-in e-mail goes out.
--  * account_update(id, p)     : name, mobile, role, skills, title, scopes, status, e-mail (admin only).
--  * account_password(id,send) : new temporary password, e-mailed only when asked.
--  * account_delete(id, email) : administrator only, typed e-mail confirmation, never self or the last administrator.
-- send_account_mail() stays silent when the transaction setting ss.nomail = '1'.
-- Safe to re-run.
-- =====================================================================

do $$ declare s text; begin
  select pg_get_functiondef('public.send_account_mail(text,text,text,text)'::regprocedure) into s;
  if position('ss.nomail' in s) = 0 then
    s := regexp_replace(s, E'\nbegin\n', E'\nbegin\n  if coalesce(current_setting(''ss.nomail'', true), '''') = ''1'' then return false; end if;\n');
    if position('ss.nomail' in s) = 0 then raise exception 'send_account_mail: patch point not found'; end if;
    execute s;
  end if;
end $$;

create or replace function public.account_me() returns public.profiles
language sql stable security definer set search_path = public as $$
  select * from public.profiles where id = auth.uid() and active and not must_change and role in ('admin', 'od');
$$;
revoke all on function public.account_me() from public, anon, authenticated;

create or replace function public.account_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := public.account_me();
begin
  if me.id is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'email', p.email, 'name', p.name, 'role', p.role, 'skills', to_jsonb(coalesce(p.skills, '{}')),
      'cid', p.cid, 'active', p.active, 'must_change', p.must_change, 'temp_set_at', p.temp_set_at, 'created_at', p.created_at,
      'last_sign_in_at', u.last_sign_in_at, 'phone', p.phone, 'title', p.title, 'org', p.org, 'scopes', to_jsonb(coalesce(p.scopes, '{}'))) order by p.created_at desc)
    from public.profiles p left join auth.users u on u.id = p.id
    where me.role = 'admin' or p.role = 'viewer'), '[]'::jsonb);
end $$;
revoke all on function public.account_list() from public, anon;
grant execute on function public.account_list() to authenticated;

create or replace function public.account_create(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); r jsonb; snd boolean := coalesce((p->>'send')::boolean, true);
  ph text := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g'); sk text[]; sc text[];
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  sk := case when jsonb_typeof(p->'skills') = 'array' then array(select jsonb_array_elements_text(p->'skills')) end;
  sc := case when jsonb_typeof(p->'scopes') = 'array' then array(select jsonb_array_elements_text(p->'scopes')) end;
  if ph <> '' and ph !~ '^05[0-9]{8}$' then return jsonb_build_object('error', 'phone'); end if;
  if not snd then perform set_config('ss.nomail', '1', true); end if;
  if coalesce(p->>'role', '') = 'viewer' then
    r := public.staff_create(p->>'email', p->>'name', ph, p->>'title', sc);
    if snd and (r->>'ok') = 'true' then r := r || jsonb_build_object('mailed', public.send_account_mail(r->>'email', p->>'name', r->>'password', 'new')); end if;
  else
    if me.role <> 'admin' then perform set_config('ss.nomail', '', true); return jsonb_build_object('error', 'forbidden'); end if;
    r := public.admin_create_user(p->>'email', p->>'name', p->>'role', sk, nullif(p->>'cid', ''));
    if (r->>'ok') = 'true' and ph <> '' then update public.profiles set phone = ph where id = (r->>'id')::uuid; end if;
  end if;
  perform set_config('ss.nomail', '', true);
  if (r->>'ok') = 'true' and not snd then r := r || jsonb_build_object('mailed', false); end if;
  return r;
end $$;
revoke all on function public.account_create(jsonb) from public, anon;
grant execute on function public.account_create(jsonb) to authenticated;

create or replace function public.account_password(p_id uuid, p_send boolean default true) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare me public.profiles := public.account_me(); t public.profiles; pw text;
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.id = me.id then return jsonb_build_object('error', 'self'); end if;
  if me.role <> 'admin' and t.role <> 'viewer' then return jsonb_build_object('error', 'forbidden'); end if;
  pw := public.gen_temp_password();
  update auth.users set encrypted_password = extensions.crypt(pw, extensions.gen_salt('bf')), updated_at = now() where id = t.id;
  update public.profiles set must_change = true, temp_set_at = now(), updated_at = now() where id = t.id;
  perform public.end_sessions(t.id);
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'set_password', jsonb_build_object('mailed', coalesce(p_send, true)));
  return jsonb_build_object('ok', true, 'email', t.email, 'password', pw,
    'mailed', case when coalesce(p_send, true) then public.send_account_mail(t.email, t.name, pw, 'reset') else false end);
end $$;
revoke all on function public.account_password(uuid, boolean) from public, anon;
grant execute on function public.account_password(uuid, boolean) to authenticated;

create or replace function public.account_update(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); t public.profiles; r jsonb; nm text; ph text; e text; rl text; sk text[]; sc text[]; act boolean; tt text;
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if me.role <> 'admin' and t.role <> 'viewer' then return jsonb_build_object('error', 'forbidden'); end if;
  nm := left(trim(coalesce(p->>'name', t.name, '')), 120);
  ph := regexp_replace(coalesce(p->>'phone', t.phone, ''), '[^0-9]', '', 'g');
  if ph <> '' and ph !~ '^05[0-9]{8}$' then return jsonb_build_object('error', 'phone'); end if;
  rl := coalesce(nullif(p->>'role', ''), t.role);
  sk := case when jsonb_typeof(p->'skills') = 'array' then array(select distinct trim(x) from jsonb_array_elements_text(p->'skills') x where trim(x) <> '') end;
  sc := case when jsonb_typeof(p->'scopes') = 'array' then array(select jsonb_array_elements_text(p->'scopes')) end;
  act := case when p ? 'active' then (p->>'active')::boolean end;
  tt := left(trim(coalesce(p->>'title', '')), 60);
  e := lower(trim(coalesce(p->>'email', t.email)));
  if me.role <> 'admin' and (rl <> t.role or e <> lower(t.email) or sk is not null) then return jsonb_build_object('error', 'forbidden'); end if;
  if rl = 'expert' and sk is not null and coalesce(array_length(sk, 1), 0) = 0 then return jsonb_build_object('error', 'no_skill'); end if;
  if rl = 'viewer' and sc is not null and coalesce(array_length(public.scopes_ok(sc), 1), 0) = 0 then return jsonb_build_object('error', 'scopes'); end if;

  -- role / skills / status through admin_bulk (keeps the self and last-administrator guards)
  if rl <> t.role then
    r := public.admin_bulk(array[t.id], 'role', rl, sk);
    if r ? 'error' then return r; end if;
    if jsonb_array_length(coalesce(r->'skipped', '[]')) > 0 then return jsonb_build_object('error', r->'skipped'->0->>'why'); end if;
  elsif rl = 'expert' and sk is not null and sk is distinct from t.skills then
    r := public.admin_bulk(array[t.id], 'skills', null, sk);
    if r ? 'error' then return r; end if;
  end if;
  if act is not null and act is distinct from t.active then
    if me.role = 'admin' then
      r := public.admin_bulk(array[t.id], case when act then 'enable' else 'disable' end, null, null);
      if r ? 'error' then return r; end if;
      if jsonb_array_length(coalesce(r->'skipped', '[]')) > 0 then return jsonb_build_object('error', r->'skipped'->0->>'why'); end if;
    else
      update public.profiles set active = act, updated_at = now() where id = t.id;
      insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, case when act then 'enable' else 'disable' end, '{}'::jsonb);
    end if;
    if not act then perform public.end_sessions(t.id); end if;
  end if;

  update public.profiles set name = nm, phone = nullif(ph, ''),
    title = case when rl = 'viewer' and tt <> '' then tt else title end,
    scopes = case when rl = 'viewer' and sc is not null then public.scopes_ok(sc) else scopes end,
    updated_at = now() where id = t.id;
  if nm is distinct from coalesce(t.name, '') or nullif(ph, '') is distinct from t.phone or (rl = 'viewer' and (tt <> coalesce(t.title, '') and tt <> '' or (sc is not null and public.scopes_ok(sc) is distinct from t.scopes))) then
    insert into public.role_log(by_email, target_email, action, detail)
    values (me.email, t.email, 'update', jsonb_strip_nulls(jsonb_build_object('name', nm, 'title', nullif(tt, ''), 'scopes', case when sc is not null then public.scopes_ok(sc) end)));
  end if;

  -- e-mail (sign-in identity): administrator only
  if e <> lower(t.email) then
    if t.id = me.id then return jsonb_build_object('error', 'self'); end if;
    if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('error', 'email'); end if;
    if exists (select 1 from auth.users where lower(email) = e and id <> t.id) then return jsonb_build_object('error', 'exists'); end if;
    update auth.users set email = e, updated_at = now() where id = t.id;
    update auth.identities set identity_data = identity_data || jsonb_build_object('email', e) where user_id = t.id and provider = 'email';
    update public.profiles set email = e, updated_at = now() where id = t.id;
    update public.docs set data = jsonb_set(data, '{email}', to_jsonb(e)) where col in ('experts', 'competitors') and lower(data->>'email') = lower(t.email);
    perform public.end_sessions(t.id);
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, e, 'email', jsonb_build_object('from', t.email));
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.account_update(uuid, jsonb) from public, anon;
grant execute on function public.account_update(uuid, jsonb) to authenticated;

create or replace function public.account_delete(p_id uuid, p_confirm text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); t public.profiles; n int;
begin
  if me.id is null or me.role <> 'admin' then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.id = me.id then return jsonb_build_object('error', 'self'); end if;
  if lower(trim(coalesce(p_confirm, ''))) <> lower(t.email) then return jsonb_build_object('error', 'confirm'); end if;
  if t.role = 'admin' then
    select count(*) into n from public.profiles where role = 'admin' and active and id <> t.id;
    if n < 1 then return jsonb_build_object('error', 'last_admin'); end if;
  end if;
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'delete', jsonb_build_object('role', t.role, 'name', t.name));
  delete from auth.users where id = t.id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.account_delete(uuid, text) from public, anon;
grant execute on function public.account_delete(uuid, text) to authenticated;


-- ===== Round 28: one source for name and mobile =====
-- =====================================================================
-- Round 28 (3 Dec 2026): one source for a person's name and mobile.
-- The expert / competitor record (docs experts / competitors) is the reference.
--  * Any change to the record is mirrored to the account (profiles.name, profiles.phone)
--    and to the profile page copy (flow xprof__<skill> / cprof__<cid>).
--  * The profile pages already copy into the record (profile_sync, round 9), so every path meets in the record.
--  * account_update() writes name / mobile of an expert, additional expert or competitor into the record.
--  * One-time backfill of the accounts from their records.
-- Safe to re-run.
-- =====================================================================

create or replace function public.phone05(p text) returns text
language sql immutable as $$
  select case when d ~ '^05[0-9]{8}$' then d when d ~ '^9665[0-9]{8}$' then '0' || substr(d, 4) when d ~ '^009665[0-9]{8}$' then '0' || substr(d, 6) when d ~ '^5[0-9]{8}$' then '0' || d end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') d) x;
$$;

-- profile pages -> record: skip while the record itself is pushing its values out (prevents ping-pong)
do $$ declare s text; begin
  select pg_get_functiondef('public.profile_sync()'::regprocedure) into s;
  if position('ss.mirror' in s) = 0 then
    s := replace(s, E'  if new.col <> ''flow'' then return null; end if;',
                    E'  if new.col <> ''flow'' then return null; end if;\n  if coalesce(current_setting(''ss.mirror'', true), '''') = ''1'' then return null; end if;');
    if position('ss.mirror' in s) = 0 then raise exception 'profile_sync: patch point not found'; end if;
    execute s;
  end if;
end $$;

create or replace function public.record_mirror() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm text; ne text; ph text; em text; fid text; f jsonb; patch jsonb; staff boolean;
begin
  if new.col not in ('experts', 'competitors') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  -- only the administrator / delegate (or the server), or an edit that keeps the record's e-mail, may reach an account
  staff := coalesce(auth.role(), '') not in ('anon', 'authenticated') or coalesce(public.my_role(), '') in ('admin', 'od');
  if not staff and not (tg_op = 'UPDATE' and lower(coalesce(old.data->>'email', '')) = lower(coalesce(new.data->>'email', ''))) then return null; end if;
  nm := nullif(left(trim(coalesce(new.data->>'nameAr', '')), 120), '');
  ne := nullif(left(trim(coalesce(new.data->>'nameEn', '')), 120), '');
  ph := public.phone05(new.data->>'phone');
  em := lower(trim(coalesce(new.data->>'email', '')));
  -- account
  if new.col = 'competitors' then
    update public.profiles p set name = coalesce(nm, p.name), phone = coalesce(ph, p.phone), updated_at = now()
      where p.role = 'competitor' and (p.cid = new.id or (staff and p.cid is null and em <> '' and lower(p.email) = em))
        and (p.name is distinct from coalesce(nm, p.name) or p.phone is distinct from coalesce(ph, p.phone));
  elsif em <> '' and (new.data->>'status' = 'approved'
        or not exists (select 1 from public.docs d where d.col = 'experts' and d.id <> new.id and lower(d.data->>'email') = em and d.data->>'status' = 'approved')) then
    update public.profiles p set name = coalesce(nm, p.name), phone = coalesce(ph, p.phone), updated_at = now()
      where p.role in ('expert', 'assoc') and lower(p.email) = em
        and (p.name is distinct from coalesce(nm, p.name) or p.phone is distinct from coalesce(ph, p.phone));
  end if;
  -- profile page copy (only when it exists; the record stays the reference)
  fid := case when new.col = 'competitors' then 'cprof__' || new.id
              when new.data->>'status' = 'approved' and coalesce(new.skill, new.data->>'skill', '') <> '' then 'xprof__' || coalesce(new.skill, new.data->>'skill') end;
  if fid is not null then
    select d.data into f from public.docs d where d.col = 'flow' and d.id = fid;
    if f is not null then
      patch := jsonb_strip_nulls(jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph));
      if patch <> '{}'::jsonb and not (f @> patch) then
        perform set_config('ss.mirror', '1', true);
        update public.docs d set data = d.data || patch where d.col = 'flow' and d.id = fid;
        perform set_config('ss.mirror', '', true);
      end if;
    end if;
  end if;
  return null;
end $$;
revoke all on function public.record_mirror() from public, anon, authenticated;
drop trigger if exists docs_zy_mirror_t on public.docs;
create trigger docs_zy_mirror_t after insert or update on public.docs
  for each row execute function public.record_mirror();

-- account_update: name / mobile of a person with a record go to the record
do $$ declare s text; begin
  select pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure) into s;
  if position('rec_id' in s) = 0 then
    s := replace(s, 'declare me public.profiles := public.account_me();', 'declare rec_id text; rec_col text; me public.profiles := public.account_me();');
    s := replace(s, E'  -- e-mail (sign-in identity): administrator only',
E'  -- the person''s record is the reference for name and mobile
  if rl in (''expert'', ''assoc'', ''competitor'') and (p ? ''name'' or p ? ''phone'') then
    if rl = ''competitor'' then
      rec_col := ''competitors'';
      if t.cid is not null then select d.id into rec_id from public.docs d where d.col = ''competitors'' and d.id = t.cid;
      elsif (select count(*) from public.docs d where d.col = ''competitors'' and lower(d.data->>''email'') = lower(t.email)) = 1 then
        select d.id into rec_id from public.docs d where d.col = ''competitors'' and lower(d.data->>''email'') = lower(t.email);
      end if;
    else
      rec_col := ''experts''; rec_id := ''*'';
    end if;
    if rec_id is not null then
      update public.docs d set data = d.data || jsonb_strip_nulls(jsonb_build_object(''nameAr'', case when p ? ''name'' then nullif(nm, '''') end, ''phone'', case when p ? ''phone'' then nullif(ph, '''') end))
        where d.col = rec_col and (d.id = rec_id or (rec_id = ''*'' and lower(d.data->>''email'') = lower(t.email)))
          and (d.data->>''nameAr'' is distinct from coalesce(nullif(nm, ''''), d.data->>''nameAr'') or public.phone05(d.data->>''phone'') is distinct from coalesce(nullif(ph, ''''), public.phone05(d.data->>''phone'')));
    end if;
  end if;

  -- e-mail (sign-in identity): administrator only');
    if position('rec_id' in s) = 0 or position('the person''s record' in s) = 0 then raise exception 'account_update: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- one-time backfill: accounts take name and mobile from their record (only an unambiguous record, only when different)
create table if not exists public.profiles_bak28 as select id, email, name, phone, now() as at from public.profiles;
revoke all on public.profiles_bak28 from public, anon, authenticated;
alter table public.profiles_bak28 enable row level security;
update public.profiles p set name = coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name), phone = coalesce(public.phone05(d.data->>'phone'), p.phone), updated_at = now()
  from public.docs d
  where p.role = 'competitor' and d.col = 'competitors' and d.id = p.cid
    and (p.name is distinct from coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name) or p.phone is distinct from coalesce(public.phone05(d.data->>'phone'), p.phone));
update public.profiles p set name = coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name), phone = coalesce(public.phone05(d.data->>'phone'), p.phone), updated_at = now()
  from public.docs d
  where p.role in ('expert', 'assoc') and d.col = 'experts' and lower(d.data->>'email') = lower(p.email)
    and d.id = (select x.id from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email)
                order by (x.data->>'status' = 'approved') desc, x.id limit 1)
    and ((select count(*) from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email) and x.data->>'status' = 'approved') = 1
         or (select count(*) from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email)) = 1)
    and (p.name is distinct from coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name) or p.phone is distinct from coalesce(public.phone05(d.data->>'phone'), p.phone));


-- ===== Round 29: official names =====
-- =====================================================================
-- Round 29 (3 Dec 2026): official names. The additional expert's save keeps the
-- «my passport name has two parts» answer (name2) on his record.
-- Safe to re-run.
-- =====================================================================
do $$ declare s text; begin
  select pg_get_functiondef('public.assoc_save(jsonb)'::regprocedure) into s;
  if position('name2' in s) = 0 then
    s := replace(s, $q$jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph, 'institution', org)$q$,
                    $q$jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph, 'institution', org, 'name2', coalesce((p->>'name2')::boolean, false))$q$);
    if position('name2' in s) = 0 then raise exception 'assoc_save: patch point not found'; end if;
    execute s;
  end if;
end $$;
