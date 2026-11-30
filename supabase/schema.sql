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
