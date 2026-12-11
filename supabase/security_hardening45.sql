-- =====================================================================
-- Round 45 (11 Dec 2026): the competitor path before final approval.
--  1. The pre-final level: a competitor who passed the knowledge test (the expert's result approval moves him to the
--     specialised workshops and the practical test) and is not yet on the approved training list gets the whole
--     programme of his skill's academy: all lessons open, auto exercises and «تحقق من فهمك» checked by the server.
--     Review exercises, phase tests, final tests and uploads are refused for him by the server.
--  2. Final approval (the approved training list, trlist__NN) keeps the academy exactly as before.
--  3. A competitor excluded at any stage keeps his login for 30 days (he sees only the exclusion message; after the
--     practical test with his practical score),
--     then the account behaves as if it does not exist: profiles.off_at is checked by my_role / my_cid / my_skills and
--     by the profile read policy, and a daily job bans the auth user and switches the profile off.
--     The competitor record itself is never deleted.
--  4. The overall result out of 100 (practical 60, academy 25, knowledge 10, attendance 5) computed by the server,
--     scoped by role: the competitor his own, the expert his skills, the administrator and the delegate all.
--  5. Competitors can no longer change their own stage results (res, exAt, exStage, exReason, actAt).
--  6. The administrator (TD) excludes, in one action, every active competitor of a skill left off its approved list.
--  7. After final approval the competitor's single number is the academy readiness index, one formula for all skills:
--     final tests 40, phase tests 30, review exercises 20, auto exercises 5 (by attempts), schedule adherence 5.
--  8. Academy files of accounts past their 30 days are deleted through the Storage API (pg_net + a Vault key).
-- The self-training data (sp__, sps__, spset) is kept as it is. Safe to re-run.
-- =====================================================================
begin;

-- ---------- 1. columns ----------
alter table public.profiles add column if not exists off_at timestamptz;
alter table public.profiles add column if not exists off_swept boolean not null default false;

-- ---------- 2. the competitor's level ----------
-- 'final' (approved training list) · 'pre' (knowledge passed, not yet on the list) · 'out' (excluded at any stage) · null
create or replace function public.comp_lvl(p_cid text) returns text
language plpgsql stable security definer set search_path = public as $$
declare d jsonb;
begin
  select data into d from public.docs where col = 'competitors' and id = p_cid;
  if d is null then return null; end if;
  if coalesce(nullif(d->>'status', ''), 'active') <> 'active' then
    return case when d->>'status' in ('excluded', 'ineligible') then 'out' else null end;
  end if;
  if exists (select 1 from public.docs f where f.col = 'flow' and f.id = 'trlist__' || (d->>'skill')
             and f.data->>'status' = 'approved' and jsonb_typeof(f.data->'ids') = 'array' and f.data->'ids' ? p_cid) then return 'final'; end if;
  if d->'res'->'knowledge'->>'r' = 'pass' and d->>'stage' in ('special', 'practical', 'qualified') then return 'pre'; end if;
  return null;
end $$;
revoke all on function public.comp_lvl(text) from public, anon, authenticated;
-- the caller's own level (used by the storage rule)
create or replace function public.my_lvl() returns text
language sql stable security definer set search_path = public as $$ select public.comp_lvl(public.my_cid()) $$;
revoke all on function public.my_lvl() from public, anon;
grant execute on function public.my_lvl() to authenticated;

-- the moment an excluded account stops existing: 30 days after the exclusion date (Riyadh)
create or replace function public.comp_off_calc(p_cid text) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; x date;
begin
  select data into d from public.docs where col = 'competitors' and id = p_cid;
  if d is null or coalesce(d->>'status', '') not in ('excluded', 'ineligible') then return null; end if;
  begin x := left(d->>'exAt', 10)::date; exception when others then x := null; end;
  x := coalesce(x, (now() at time zone 'Asia/Riyadh')::date);
  return (x + 30)::timestamp at time zone 'Asia/Riyadh';
end $$;
revoke all on function public.comp_off_calc(text) from public, anon, authenticated;

-- ---------- 3. identity: an account past off_at has no role, no record and no skills ----------
create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as
$$ select role from public.profiles where id = auth.uid() and active and not must_change and (off_at is null or off_at > now()) $$;
create or replace function public.my_cid() returns text
language sql stable security definer set search_path = public as
$$ select cid from public.profiles where id = auth.uid() and active and not must_change and (off_at is null or off_at > now()) $$;
create or replace function public.my_skills() returns text[]
language sql stable security definer set search_path = public as
$$ select coalesce(skills,'{}') from public.profiles where id = auth.uid() and active and not must_change and (off_at is null or off_at > now()) $$;
create or replace function public.my_profile() returns public.profiles
language sql stable security definer set search_path = public as
$$ select * from public.profiles where id = auth.uid() and (off_at is null or off_at > now()) $$;

drop policy if exists prof_self on public.profiles;
create policy prof_self on public.profiles for select to authenticated using (id = auth.uid() and (off_at is null or off_at > now()));

-- academy files of an account past its 30 days: deleted through the Storage API (Supabase refuses direct SQL deletes on
-- storage.objects). Needs pg_net and one Vault secret named 'storage_service_key' holding the project's secret (service_role) key;
-- the project URL is read from the Vault secret 'project_url' when present. Without the key, a direct delete is tried
-- (older projects allow it). Every request is logged; the daily job retries files that are still there.
create table if not exists public.comp_purge_log (id bigserial primary key, at timestamptz not null default now(), cid text, path text, how text);
alter table public.comp_purge_log enable row level security;
revoke all on public.comp_purge_log from anon, authenticated;
create or replace function public.comp_files_purge(p_cid text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare key text; url text := 'https://effqwcadqczxoruceymq.supabase.co'; o record; n int := 0;
begin
  if coalesce(p_cid, '') !~ '^[A-Za-z0-9_.-]{1,60}$' then return 0; end if;
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'storage_service_key' limit 1; exception when others then key := null; end;
  begin select coalesce(nullif(s.decrypted_secret, ''), url) into url from vault.decrypted_secrets s where s.name = 'project_url' limit 1; exception when others then null; end;
  url := coalesce(url, 'https://effqwcadqczxoruceymq.supabase.co');
  for o in select name from storage.objects where bucket_id = 'files' and name like 'c/' || p_cid || '/acad/%' loop
    if key is not null then
      begin
        perform net.http_delete(url := rtrim(url, '/') || '/storage/v1/object/files/' || o.name,
                                headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'apikey', key));
        insert into public.comp_purge_log (cid, path, how) values (p_cid, o.name, 'api'); n := n + 1;
      exception when others then insert into public.comp_purge_log (cid, path, how) values (p_cid, o.name, 'api-error');
      end;
    else
      begin
        delete from storage.objects where bucket_id = 'files' and name = o.name;
        insert into public.comp_purge_log (cid, path, how) values (p_cid, o.name, 'sql'); n := n + 1;
      exception when others then insert into public.comp_purge_log (cid, path, how) values (p_cid, o.name, 'no-key');
      end;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.comp_files_purge(text) from public, anon, authenticated;

-- the account is switched off and the sign-in refused (auth ban) — the record stays; academy files are removed where allowed
create or replace function public.comp_off_apply(p_uid uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare c text;
begin
  update public.profiles set active = false, off_swept = true, updated_at = now()
   where id = p_uid and role = 'competitor' and off_at is not null and off_at <= now() and not off_swept
   returning cid into c;
  if not found then return; end if;
  begin execute 'update auth.users set banned_until = now() + interval ''100 years'' where id = $1' using p_uid; exception when others then null; end;
  if c is not null then perform public.comp_files_purge(c); end if;
end $$;
revoke all on function public.comp_off_apply(uuid) from public, anon, authenticated;

create or replace function public.comp_off_sweep() returns int
language plpgsql volatile security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select id from public.profiles where role = 'competitor' and off_at is not null and off_at <= now() and not off_swept loop
    perform public.comp_off_apply(r.id); n := n + 1;
  end loop;
  -- files still present for accounts already switched off (the Storage API works asynchronously): try again
  for r in select distinct p.cid from public.profiles p where p.role = 'competitor' and p.off_swept and p.cid is not null
             and exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name like 'c/' || p.cid || '/acad/%') loop
    perform public.comp_files_purge(r.cid);
  end loop;
  return n;
end $$;
revoke all on function public.comp_off_sweep() from public, anon, authenticated;

-- called by the page when a signed-in user has no readable profile: true = the account no longer exists (the page signs out)
create or replace function public.my_gone() returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare g boolean;
begin
  select off_at is not null and off_at <= now() into g from public.profiles where id = auth.uid();
  if coalesce(g, false) then perform public.comp_off_apply(auth.uid()); end if;
  return coalesce(g, false);
end $$;
revoke all on function public.my_gone() from public, anon;
grant execute on function public.my_gone() to authenticated;

-- off_at follows the competitor record (exclusion after the practical test, or restoration by the administrator)
create or replace function public.comp_off_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare t timestamptz; r record;
begin
  if new.col <> 'competitors' then return null; end if;
  t := public.comp_off_calc(new.id);
  for r in select id, off_at, off_swept from public.profiles where role = 'competitor' and cid = new.id loop
    if t is null and r.off_at is not null then
      update public.profiles set off_at = null, active = case when r.off_swept then true else active end, off_swept = false, updated_at = now() where id = r.id;
      if r.off_swept then begin execute 'update auth.users set banned_until = null where id = $1' using r.id; exception when others then null; end; end if;
    elsif t is not null and r.off_at is distinct from t and not r.off_swept then
      update public.profiles set off_at = t, updated_at = now() where id = r.id;
    end if;
  end loop;
  return null;
end $$;
drop trigger if exists docs_zy_off_t on public.docs;
create trigger docs_zy_off_t after insert or update on public.docs for each row execute function public.comp_off_sync();

create or replace function public.profiles_off_fill() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'competitor' and new.cid is not null and new.off_at is null and not new.off_swept then new.off_at := public.comp_off_calc(new.cid); end if;
  return new;
end $$;
drop trigger if exists profiles_off_fill_t on public.profiles;
create trigger profiles_off_fill_t before insert or update of cid, role on public.profiles for each row execute function public.profiles_off_fill();

-- accounts of competitors already excluded after the practical test
update public.profiles p set off_at = public.comp_off_calc(p.cid)
 where p.role = 'competitor' and p.cid is not null and p.off_at is null and not p.off_swept and public.comp_off_calc(p.cid) is not null;

-- ---------- 4. the competitor cannot change his own stage results ----------
create or replace function public.comp_res_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    foreach k in array array['res', 'exAt', 'exStage', 'exReason', 'actAt', 'status', 'stage', 'activated', 'skill'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists docs_zcomp_res_t on public.docs;
create trigger docs_zcomp_res_t before update on public.docs for each row execute function public.comp_res_lock();

-- ---------- 5. academy: who is connected (pre-final level added) ----------
create or replace function public.acad_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); c text := public.my_cid(); sk text; lv text; gs text[];
begin
  if ro = 'competitor' then
    select d.data->>'skill' into sk from public.docs d where d.col = 'competitors' and d.id = c;
    lv := public.comp_lvl(c);
    if sk is null or lv is null or lv not in ('final', 'pre') then return jsonb_build_object('role', null); end if;
    return jsonb_build_object('role', 'competitor', 'cid', c, 'skills', jsonb_build_array(sk), 'lvl', lv);
  elsif ro = 'expert' then
    return jsonb_build_object('role', 'expert', 'skills', to_jsonb(public.my_skills()));
  elsif ro in ('admin', 'od') then
    return jsonb_build_object('role', ro, 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct), '[]'::jsonb));
  elsif ro = 'viewer' or (ro = 'assoc' and public.my_grants() ? 'academy') then
    select coalesce(gskills, '{}') into gs from public.profiles where id = auth.uid();
    return jsonb_build_object('role', 'viewer', 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct
      where coalesce(array_length(gs, 1), 0) = 0 or skill = any(gs)), '[]'::jsonb));
  end if;
  return jsonb_build_object('role', null);
end $$;

-- pre-final: every lesson open, no phase test; final: conditional opening exactly as before
create or replace function public.acad_open(p_skill text, p_cid text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r record; prev record; o boolean; opened text[] := '{}'; done text[] := '{}'; tests int[] := '{}';
  tph int; all_done boolean; prev_t int; prev_ok boolean; first boolean := true; prev_open boolean := false;
begin
  if public.comp_lvl(p_cid) = 'pre' then
    for r in select * from public.acad_struct where skill = p_skill order by ord loop
      opened := opened || r.code;
      if public.acad_done(p_skill, p_cid, r.code) then done := done || r.code; end if;
    end loop;
    return jsonb_build_object('lessons', to_jsonb(opened), 'done', to_jsonb(done), 'tests', '[]'::jsonb);
  end if;
  for r in select * from public.acad_struct where skill = p_skill order by ord loop
    if first then o := true; first := false;
    elsif prev.ph = r.ph then o := prev_open and prev.code = any(done);
    elsif exists (select 1 from public.acad_tests t where t.skill = p_skill and t.ph = prev.ph) then
      o := exists (select 1 from public.acad_kv kv where kv.skill = p_skill and kv.k = 'pts|' || p_cid || '|' || prev.ph);
    else o := prev_open and prev.code = any(done); end if;
    if o then opened := opened || r.code; end if;
    if public.acad_done(p_skill, p_cid, r.code) then done := done || r.code; end if;
    prev := r; prev_open := o;
  end loop;
  for tph in select t.ph from public.acad_tests t where t.skill = p_skill order by t.ph loop
    select bool_and(s.code = any(done)) into all_done from public.acad_struct s where s.skill = p_skill and s.ph = tph;
    select max(t.ph) into prev_t from public.acad_tests t where t.skill = p_skill and t.ph < tph;
    prev_ok := prev_t is null or exists (select 1 from public.acad_kv kv where kv.skill = p_skill
                                         and kv.k = 'ptr|' || p_cid || '|' || prev_t and (kv.v->>'pass')::boolean);
    if coalesce(all_done, false) and prev_ok then tests := tests || tph; end if;
  end loop;
  return jsonb_build_object('lessons', to_jsonb(opened), 'done', to_jsonb(done), 'tests', to_jsonb(tests));
end $$;

-- the page learns the level ('lvl') to hide what the pre-final level does not include
create or replace function public.acad_state(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; c text := m->>'cid'; ids jsonb; rows jsonb; comps jsonb;
begin
  if not public.acad_can(p_skill, 'read') then return jsonb_build_object('ok', false); end if;
  select coalesce(f.data->'ids', '[]'::jsonb) into ids from public.docs f where f.col = 'flow' and f.id = 'trlist__' || p_skill and f.data->>'status' = 'approved';
  ids := coalesce(ids, '[]'::jsonb);
  if ro = 'competitor' then
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into rows from public.acad_kv
     where skill = p_skill and (k like '%|' || c || '|%' or k = 'thr' or (k like 'ses|%' and v->>'cid' = c));
    rows := rows || jsonb_build_object('edits', (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
      from public.acad_kv kv, jsonb_each(kv.v) e, lateral (select public.acad_open(p_skill, c) op) o
      where kv.skill = p_skill and kv.k = 'edits' and e.key not like 'key|%' and o.op->'lessons' ? split_part(e.key, '|', 1)));
    select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    comps := jsonb_build_array(jsonb_build_object('cid', c, 'name', (select coalesce(d.data->>'nameAr', '') from public.docs d where d.col = 'competitors' and d.id = c)));
  else
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into rows from public.acad_kv
     where skill = p_skill and (ro <> 'viewer' or k not in ('edits', 'elog'));
    if ro = 'viewer' then
      select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' - 'l' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('cid', d.id, 'name', coalesce(d.data->>'nameAr', '')) order by d.data->>'nameAr'), '[]'::jsonb)
      into comps from public.docs d where d.col = 'competitors' and ids ? d.id;
  end if;
  return jsonb_build_object('ok', true, 'role', ro, 'cid', c, 'lvl', m->>'lvl', 'now', now(), 'kv', rows, 'comps', comps, 'skills', m->'skills',
    'tl_at', (select f.data->>'at' from public.docs f where f.col = 'flow' and f.id = 'trlist__' || p_skill and f.data->>'status' = 'approved'),
    'expert', (select coalesce(d.data->>'nameAr', '') from public.docs d where d.col = 'experts' and d.data->>'skill' = p_skill and coalesce(d.data->>'status', '') = 'approved' limit 1),
    'open', case when ro = 'competitor' then public.acad_open(p_skill, c) else null end,
    'struct', (select coalesce(jsonb_agg(jsonb_build_object('code', code, 'ph', ph, 'auto', auto, 'rev', rev) order by ord), '[]'::jsonb) from public.acad_struct where skill = p_skill),
    'tests', (select coalesce(jsonb_agg(ph order by ph), '[]'::jsonb) from public.acad_tests where skill = p_skill));
end $$;

-- writes: the pre-final competitor submits nothing (no review exercise, phase test or final test)
create or replace function public.acad_put(p_skill text, p_k text, p_v jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; c text := m->>'cid'; seg text[] := string_to_array(p_k, '|');
  pre text := seg[1]; old jsonb; op jsonb; em text := (select email from public.profiles where id = auth.uid()); code text; r jsonb;
begin
  if not public.acad_can(p_skill, 'read') or ro = 'viewer' then return jsonb_build_object('error', 'role'); end if;
  if ro = 'competitor' and coalesce(m->>'lvl', '') <> 'final' then return jsonb_build_object('error', 'role'); end if;
  if length(p_k) > 120 or p_k !~ '^[A-Za-z0-9_.|-]+$' then return jsonb_build_object('error', 'key'); end if;
  if pg_column_size(p_v) > 2000000 then return jsonb_build_object('error', 'size'); end if;
  select v into old from public.acad_kv where skill = p_skill and k = p_k;
  if ro = 'competitor' then
    if array_length(seg, 1) <> 3 or seg[2] <> c then return jsonb_build_object('error', 'key'); end if;
    op := public.acad_open(p_skill, c);
    if pre in ('rvs', 'pts', 'fts') then
      if jsonb_typeof(coalesce(p_v->'f', '[]'::jsonb)) <> 'array' or exists (select 1 from jsonb_array_elements_text(coalesce(p_v->'f', '[]'::jsonb)) x
           where x not like 'c/' || c || '/acad/%' or not exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name = x and o.owner = auth.uid())) then
        return jsonb_build_object('error', 'files'); end if;
    end if;
    if pre = 'rvs' then
      select s.code into code from public.acad_struct s where s.skill = p_skill and seg[3] = any(s.rev);
      if code is null or not (op->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
      if exists (select 1 from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ok') then
        return jsonb_build_object('error', 'done'); end if;
      delete from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ret';
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    elsif pre = 'pts' then
      if not (op->'tests' @> to_jsonb(seg[3]::int)) then return jsonb_build_object('error', 'locked'); end if;
      select v into r from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      if coalesce((r->>'pass')::boolean, false) then return jsonb_build_object('error', 'done'); end if;
      if r is not null then
        insert into public.acad_kv (skill, k, v, by_email) values (p_skill, 'pth|' || c || '|' || seg[3],
          coalesce((select v from public.acad_kv where skill = p_skill and k = 'pth|' || c || '|' || seg[3]), '[]'::jsonb) || jsonb_build_array(jsonb_build_object('s', old, 'r', r)), em)
          on conflict (skill, k) do update set v = excluded.v, at = now();
        delete from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + case when r is not null then 1 else case when old is null then 1 else 0 end end, 't', extract(epoch from now()) * 1000);
    elsif pre = 'fts' then
      if not exists (select 1 from public.acad_kv where skill = p_skill and (v->>'pass')::boolean
                      and k = 'ptr|' || c || '|' || (select max(ph) from public.acad_tests where skill = p_skill)) then
        return jsonb_build_object('error', 'locked'); end if;
      if not exists (select 1 from public.acad_files where skill = p_skill and name = 'PUB'
                      and (body::jsonb->'FT') @> jsonb_build_array(jsonb_build_object('id', seg[3]))) then return jsonb_build_object('error', 'key'); end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    else return jsonb_build_object('error', 'key'); end if;
  else
    if pre not in ('rvx', 'ptr', 'pth', 'ftr', 'ses', 'edits', 'elog', 'thr', 'exprev', 'mk', 'ftm') then return jsonb_build_object('error', 'key'); end if;
    if pre = 'ses' then
      if p_v is not null then
        if coalesce(p_v->>'cid', '') = '' or not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = p_v->>'cid' and d.data->>'skill' = p_skill) then
          return jsonb_build_object('error', 'cid'); end if;
        if p_v->>'k' = 'r' and coalesce(p_v->>'l', '') !~ '^https://[^\s"''<>]+$' then return jsonb_build_object('error', 'link'); end if;
        p_v := p_v || jsonb_build_object('code', coalesce(old->>'code', lpad(((('x' || encode(extensions.gen_random_bytes(2), 'hex'))::bit(16)::int % 9000) + 1000)::text, 4, '0')));
      end if;
    end if;
    if pre in ('rvx', 'ptr', 'ftr') and p_v is not null then p_v := p_v || jsonb_build_object('t', extract(epoch from now()) * 1000, 'by', em); end if;
  end if;
  if p_v is null then delete from public.acad_kv where skill = p_skill and k = p_k;
  else insert into public.acad_kv (skill, k, v, by_email) values (p_skill, p_k, p_v, em)
         on conflict (skill, k) do update set v = excluded.v, by_email = excluded.by_email, at = now(); end if;
  insert into public.acad_log (skill, k, by_email, role, before, after) values (p_skill, p_k, em, ro,
    case when pre in ('edits', 'elog') then null else old end, case when pre in ('edits', 'elog') then null else p_v end);
  return jsonb_build_object('ok', true, 'v', p_v);
end $$;

-- uploads into the academy folder: the finally approved competitor only (own folder)
drop policy if exists files_upload_acad_own on storage.objects;
create policy files_upload_acad_own on storage.objects as restrictive for insert to authenticated
  with check (not (bucket_id = 'files' and (storage.foldername(name))[1] = 'c' and (storage.foldername(name))[3] = 'acad')
              or (public.my_role() = 'competitor' and (storage.foldername(name))[2] = public.my_cid() and public.my_lvl() = 'final'));

-- ---------- 6. the overall result out of 100 ----------
create or replace function public.comp_num(x jsonb) returns numeric
language sql immutable as $$
  select case when jsonb_typeof(x) = 'number' then (x #>> '{}')::numeric
              when jsonb_typeof(x) = 'string' and (x #>> '{}') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then trim(x #>> '{}')::numeric end
$$;

-- one competitor: points of each component (null = not available yet) and the total rescaled to 100 over what is available
create or replace function public.comp_score(p_cid text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; n text; lv text; pr numeric; kt numeric; tot int; got numeric; held int := 0; att int := 0; w jsonb; s jsonb; st text;
  td date := (now() at time zone 'Asia/Riyadh')::date; prp numeric; ktp numeric; acp numeric; atp numeric; pts numeric := 0; wt numeric := 0;
begin
  select data into d from public.docs where col = 'competitors' and id = p_cid;
  if d is null then return null; end if;
  n := d->>'skill'; lv := public.comp_lvl(p_cid);
  pr := public.comp_num((select f.data->'scores'->p_cid from public.docs f where f.col = 'flow' and f.id = 'cut__' || n || '__practical'));
  kt := public.comp_num((select f.data->'scores'->p_cid from public.docs f where f.col = 'flow' and f.id = 'cut__' || n || '__knowledge'));
  -- academy: every auto exercise of the programme; 1 / 0.75 / 0.5 / 0.25 by the attempt that solved it, 0 if not solved
  select count(*), coalesce(sum(case when kv.v->>'ok' = 'true' then
           case when coalesce(case when kv.v->>'n' ~ '^[0-9]+$' then (kv.v->>'n')::int end, 1) <= 1 then 1
                when (kv.v->>'n')::int = 2 then 0.75 when (kv.v->>'n')::int = 3 then 0.5 else 0.25 end
         else 0 end), 0)
    into tot, got
    from (select unnest(auto) k from public.acad_struct where skill = n) a
    left join public.acad_kv kv on kv.skill = n and kv.k = 'ex|' || p_cid || '|' || a.k;
  -- attendance: the expert's workshop sessions of the skill held up to today
  foreach st in array array['intro', 'special'] loop
    select data into w from public.docs where col = 'flow' and id = 'ws__' || n || '__' || st;
    if w is null or jsonb_typeof(w->'sessions') <> 'array' then continue; end if;
    for s in select * from jsonb_array_elements(w->'sessions') loop
      if coalesce(s->>'date', '') !~ '^\d{4}-\d{2}-\d{2}' or left(s->>'date', 10)::date > td then continue; end if;
      held := held + 1;
      if coalesce(w->'att'->p_cid->>(s->>'id'), '') in ('1', 'true') then att := att + 1; end if;
    end loop;
  end loop;
  prp := case when pr is not null then round(least(greatest(pr, 0), 100) * 0.6, 2) end;
  ktp := case when kt is not null then round(least(greatest(kt, 0), 100) * 0.1, 2) end;
  acp := case when tot > 0 then round(got / tot * 25, 2) end;
  atp := case when held > 0 then round(att::numeric / held * 5, 2) end;
  if prp is not null then pts := pts + prp; wt := wt + 60; end if;
  if acp is not null then pts := pts + acp; wt := wt + 25; end if;
  if ktp is not null then pts := pts + ktp; wt := wt + 10; end if;
  if atp is not null then pts := pts + atp; wt := wt + 5; end if;
  return jsonb_build_object('cid', p_cid, 'name', coalesce(d->>'nameAr', ''), 'skill', n, 'lvl', lv,
    'pr', prp, 'ac', acp, 'kt', ktp, 'at', atp, 'prDone', pr is not null,
    'total', case when wt > 0 then round(pts / wt * 100, 2) end);
end $$;
revoke all on function public.comp_score(text) from public, anon, authenticated;

-- the academy readiness index of one competitor (the same formula as compData in the academy pages):
-- final tests 40 (average of final-test marks) · phase tests 30 (average) · review exercises 20 (average of marked ones) ·
-- auto exercises 5 (over every auto exercise of the programme: 1 / 0.75 / 0.5 / 0.25 by the solving attempt, 0 if not solved;
-- counted once the competitor has tried one) · schedule adherence 5 (lessons completed against 84 days from the approved list,
-- from day 7). Rescaled over the components that have results. Component points (x/40 …) and the total out of 100.
create or replace function public.comp_ready(p_cid text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n text; sim numeric; pt numeric; rv numeric; au numeric; sc numeric; tot int; got numeric; tried int; tl text; t0 timestamptz;
  days numeric; nd int; nl int; expd numeric; tw numeric := 0; tv numeric := 0;
begin
  select data->>'skill' into n from public.docs where col = 'competitors' and id = p_cid;
  if n is null or not exists (select 1 from public.acad_struct where skill = n) then return null; end if;
  select avg(public.comp_num(v->'sc')) into sim from public.acad_kv where skill = n and k like 'ftr|' || p_cid || '|%' and public.comp_num(v->'sc') is not null;
  select avg(public.comp_num(kv.v->'sc')) into pt from public.acad_tests t join public.acad_kv kv on kv.skill = n and kv.k = 'ptr|' || p_cid || '|' || t.ph
   where t.skill = n and public.comp_num(kv.v->'sc') is not null;
  select avg(public.comp_num(v->'sc')) into rv from public.acad_kv where skill = n and k like 'rvx|' || p_cid || '|%' and public.comp_num(v->'sc') is not null;
  select count(*), coalesce(sum(case when kv.v->>'ok' = 'true' then
           case when coalesce(case when kv.v->>'n' ~ '^[0-9]+$' then (kv.v->>'n')::int end, 1) <= 1 then 1
                when (kv.v->>'n')::int = 2 then 0.75 when (kv.v->>'n')::int = 3 then 0.5 else 0.25 end else 0 end), 0),
         count(kv.k)
    into tot, got, tried
    from (select unnest(auto) k from public.acad_struct where skill = n) a
    left join public.acad_kv kv on kv.skill = n and kv.k = 'ex|' || p_cid || '|' || a.k;
  au := case when tried > 0 and tot > 0 then got / tot * 100 end;
  select f.data->>'at' into tl from public.docs f where f.col = 'flow' and f.id = 'trlist__' || n and f.data->>'status' = 'approved';
  begin t0 := left(tl, 10)::date::timestamp at time zone 'Asia/Riyadh'; exception when others then t0 := null; end;
  if t0 is not null then
    days := extract(epoch from (now() - t0)) / 86400;
    if days >= 7 then
      select count(*), count(*) filter (where public.acad_done(n, p_cid, s.code)) into nl, nd from public.acad_struct s where s.skill = n;
      expd := nl * least(1, days / 84);
      if expd > 0 then sc := least(100, nd / expd * 100); end if;
    end if;
  end if;
  if sim is not null then tw := tw + 40; tv := tv + 40 * sim; end if;
  if pt is not null then tw := tw + 30; tv := tv + 30 * pt; end if;
  if rv is not null then tw := tw + 20; tv := tv + 20 * rv; end if;
  if au is not null then tw := tw + 5; tv := tv + 5 * au; end if;
  if sc is not null then tw := tw + 5; tv := tv + 5 * sc; end if;
  return jsonb_build_object('sim', round(sim * 0.4, 2), 'pt', round(pt * 0.3, 2), 'rv', round(rv * 0.2, 2), 'au', round(au * 0.05, 2), 'sc', round(sc * 0.05, 2),
    'total', case when tw > 0 then round(tv / tw, 2) end, 'cov', tw);
end $$;
revoke all on function public.comp_ready(text) from public, anon, authenticated;

-- the administrator (TD) excludes every active competitor of a skill who is not on its approved list (exStage = his stage);
-- the exclusion message and the 30-day rule follow. Logged in the decision log.
create or replace function public.trlist_exclude_rest(p_skill text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare ids jsonb; r record; out jsonb := '[]'::jsonb; td text := to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD');
  why text := 'لم يُدرج في قائمة التدريب النهائية للمهارة.'; d jsonb; n int := 0;
begin
  if public.my_role() is distinct from 'admin' then return jsonb_build_object('error', 'role'); end if;
  if coalesce(p_skill, '') !~ '^[0-9]{2}[A-Za-z]?$' then return jsonb_build_object('error', 'skill'); end if;
  select f.data->'ids' into ids from public.docs f where f.col = 'flow' and f.id = 'trlist__' || p_skill and f.data->>'status' = 'approved' and jsonb_typeof(f.data->'ids') = 'array';
  if ids is null then return jsonb_build_object('error', 'list'); end if;
  for r in select id, data from public.docs where col = 'competitors' and data->>'skill' = p_skill
             and coalesce(nullif(data->>'status', ''), 'active') = 'active' and not (ids ? id) order by id loop
    d := r.data || jsonb_build_object('status', 'excluded', 'exAt', td, 'exStage', coalesce(nullif(r.data->>'stage', ''), 'eligibility'), 'exReason', why,
      'res', coalesce(case when jsonb_typeof(r.data->'res') = 'object' then r.data->'res' end, '{}'::jsonb)
             || jsonb_build_object(coalesce(nullif(r.data->>'stage', ''), 'eligibility'), jsonb_build_object('r', 'fail', 'v', why, 'at', td)));
    update public.docs set data = d where col = 'competitors' and id = r.id;
    out := out || jsonb_build_array(jsonb_build_object('id', r.id, 'data', d)); n := n + 1;
  end loop;
  if n > 0 then
    insert into public.docs (col, id, data) values ('audit', 'trx' || replace(gen_random_uuid()::text, '-', ''),
      jsonb_build_object('at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'by', 'مدير النظام', 'n', p_skill,
                         't', 'استبعاد غير المدرجين في قائمة التدريب النهائية: ' || n));
  end if;
  return jsonb_build_object('ok', true, 'n', n, 'rows', out);
end $$;
revoke all on function public.trlist_exclude_rest(text) from public, anon;
grant execute on function public.trlist_exclude_rest(text) to authenticated;

-- the competitor: his own result; after an exclusion, the stage (and the practical score when excluded after the practical test)
create or replace function public.comp_result() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c text := public.my_cid(); lv text; d jsonb; r jsonb;
begin
  if public.my_role() is distinct from 'competitor' or c is null then return jsonb_build_object('lvl', null); end if;
  lv := public.comp_lvl(c);
  if lv = 'out' then
    select data into d from public.docs where col = 'competitors' and id = c;
    return jsonb_build_object('lvl', 'out', 'skill', d->>'skill', 'stage', d->>'exStage',
      'score', case when d->>'exStage' = 'practical' then public.comp_num((select f.data->'scores'->c from public.docs f where f.col = 'flow' and f.id = 'cut__' || (d->>'skill') || '__practical')) end);
  end if;
  if lv not in ('pre', 'final') then return jsonb_build_object('lvl', lv); end if;
  if lv = 'final' then
    r := public.comp_ready(c);
    if r is not null then return jsonb_build_object('lvl', 'final', 'sim', r->'sim', 'pt', r->'pt', 'rv', r->'rv', 'au', r->'au', 'sc', r->'sc', 'total', r->'total'); end if;
  end if;
  r := public.comp_score(c);
  return jsonb_build_object('lvl', lv, 'total', r->'total', 'pr', r->'pr', 'ac', r->'ac', 'kt', r->'kt', 'at', r->'at', 'prDone', r->'prDone');
end $$;
revoke all on function public.comp_result() from public, anon;
grant execute on function public.comp_result() to authenticated;

-- staff: the expert his skills, the administrator and the delegate every skill; pre-final and approved competitors
create or replace function public.comp_scores(p_skill text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); sk text[];
begin
  if ro in ('admin', 'od') then sk := null;
  elsif ro = 'expert' then sk := coalesce(public.my_skills(), '{}');
  else return '[]'::jsonb; end if;
  if p_skill is not null and sk is not null and not (p_skill = any(sk)) then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by (x->>'total')::numeric desc nulls last, x->>'name')
    from (select public.comp_score(d.id) || case when public.comp_lvl(d.id) = 'final' then jsonb_build_object('rd', public.comp_ready(d.id)) else '{}'::jsonb end x from public.docs d
           where d.col = 'competitors' and (sk is null or d.data->>'skill' = any(sk)) and (p_skill is null or d.data->>'skill' = p_skill)
             and public.comp_lvl(d.id) in ('pre', 'final')) q), '[]'::jsonb);
end $$;
revoke all on function public.comp_scores(text) from public, anon;
grant execute on function public.comp_scores(text) to authenticated;

do $$ declare f text; begin
  foreach f in array array['acad_me()', 'acad_open(text,text)', 'acad_state(text)', 'acad_put(text,text,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
commit;

-- ---------- 7. daily job (03:10 Riyadh): accounts past their 30 days are banned and switched off ----------
do $$ begin
  begin perform cron.unschedule('ss-comp-off'); exception when others then null; end;
  begin perform cron.schedule('ss-comp-off', '10 0 * * *', 'select public.comp_off_sweep()'); exception when others then raise notice 'pg_cron not available: run select public.comp_off_sweep() daily'; end;
end $$;

select (select count(*) from pg_proc where proname in ('comp_lvl', 'comp_score', 'comp_result', 'comp_scores', 'my_gone', 'comp_off_sweep', 'comp_ready', 'trlist_exclude_rest', 'comp_files_purge')) = 9 as functions,
       exists (select 1 from pg_trigger where tgname = 'docs_zy_off_t') as off_trigger,
       exists (select 1 from pg_trigger where tgname = 'docs_zcomp_res_t') as res_lock,
       position('off_at' in pg_get_functiondef('public.my_role()'::regprocedure)) > 0 as my_role_off;
