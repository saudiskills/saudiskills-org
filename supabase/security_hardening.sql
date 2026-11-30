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
