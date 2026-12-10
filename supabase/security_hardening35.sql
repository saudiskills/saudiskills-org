-- =====================================================================
-- Round 35 (10 Dec 2026): screens granted per user, edit requests, delete for the TD only.
--  * profiles.grants  = {"competitors": "view"|"edit", "experts": "view"|"edit"} for viewer / assoc accounts.
--    profiles.gskills = skills in scope (empty = all skills).
--  * account_grants(id, grants, gskills): TD (any viewer/assoc) or OD (viewer accounts), validated keys and values.
--  * granted_data(): the data a granted user needs for the granted screens, in scope, read-only.
--  * Edit requests: a granted user with "edit" never writes; he files a request the TD approves or rejects.
--    edit_requests table (no direct access), editreq_submit / editreq_list / editreq_mark.
--  * Deleting competitors and experts records: the administrator (TD) only.
-- Safe to re-run.
-- =====================================================================

alter table public.profiles add column if not exists grants jsonb not null default '{}'::jsonb;
alter table public.profiles add column if not exists gskills text[] not null default '{}';

-- grants are kept only for viewer / assoc accounts
create or replace function public.profiles_grants_reset() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role not in ('viewer', 'assoc') then new.grants := '{}'::jsonb; new.gskills := '{}'; end if;
  return new;
end $$;
revoke all on function public.profiles_grants_reset() from public, anon, authenticated;
drop trigger if exists profiles_grants_reset_t on public.profiles;
create trigger profiles_grants_reset_t before insert or update of role, grants, gskills on public.profiles
  for each row execute function public.profiles_grants_reset();

create or replace function public.my_grants() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select grants from public.profiles where id = auth.uid() and active and not must_change and role in ('viewer', 'assoc')), '{}'::jsonb)
$$;
create or replace function public.grant_skill_ok(p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p_skill is not null and (coalesce(array_length(gskills, 1), 0) = 0 or p_skill = any(gskills))
    from public.profiles where id = auth.uid() and active and not must_change and role in ('viewer', 'assoc')), false)
$$;
revoke all on function public.my_grants() from public, anon;
revoke all on function public.grant_skill_ok(text) from public, anon;
grant execute on function public.my_grants() to authenticated;
grant execute on function public.grant_skill_ok(text) to authenticated;

-- ---------- granting ----------
create or replace function public.account_grants(p_id uuid, p_grants jsonb, p_gskills jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); t public.profiles; g jsonb := '{}'::jsonb; k text; v text; sk text[];
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.role not in ('viewer', 'assoc') then return jsonb_build_object('error', 'grants_role'); end if;
  if me.role <> 'admin' and t.role <> 'viewer' then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(coalesce(p_grants, '{}'::jsonb)) <> 'object' then return jsonb_build_object('error', 'grants'); end if;
  for k, v in select key, value #>> '{}' from jsonb_each(coalesce(p_grants, '{}'::jsonb)) loop
    if k not in ('competitors', 'experts') then return jsonb_build_object('error', 'grants'); end if;
    if v in ('view', 'edit') then g := g || jsonb_build_object(k, v);
    elsif v is not null and v not in ('', 'none') then return jsonb_build_object('error', 'grants'); end if;
  end loop;
  sk := case when jsonb_typeof(p_gskills) = 'array' then array(select distinct trim(x) from jsonb_array_elements_text(p_gskills) x where trim(x) <> '') else '{}' end;
  if exists (select 1 from unnest(sk) x where x !~ '^[0-9]{2}$') or coalesce(array_length(sk, 1), 0) > 64 then return jsonb_build_object('error', 'gskills'); end if;
  if g is distinct from t.grants or sk is distinct from t.gskills then
    update public.profiles set grants = g, gskills = sk, updated_at = now() where id = t.id;
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'grants', jsonb_build_object('grants', g, 'gskills', to_jsonb(sk)));
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.account_grants(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.account_grants(uuid, jsonb, jsonb) to authenticated;

-- account_list: also return grants and gskills
create or replace function public.account_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := public.account_me();
begin
  if me.id is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'email', p.email, 'name', p.name, 'role', p.role, 'skills', to_jsonb(coalesce(p.skills, '{}')),
      'cid', p.cid, 'active', p.active, 'must_change', p.must_change, 'temp_set_at', p.temp_set_at, 'created_at', p.created_at,
      'last_sign_in_at', u.last_sign_in_at, 'phone', p.phone, 'title', p.title, 'org', p.org, 'scopes', to_jsonb(coalesce(p.scopes, '{}')),
      'grants', coalesce(p.grants, '{}'::jsonb), 'gskills', to_jsonb(coalesce(p.gskills, '{}'))) order by p.created_at desc)
    from public.profiles p left join auth.users u on u.id = p.id
    where me.role = 'admin' or p.role = 'viewer'), '[]'::jsonb);
end $$;
revoke all on function public.account_list() from public, anon;
grant execute on function public.account_list() to authenticated;

-- ---------- data for granted screens (read-only, in scope, allowlist) ----------
create or replace function public.granted_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g jsonb := public.my_grants(); gc boolean; ge boolean;
begin
  if g = '{}'::jsonb then return jsonb_build_object('ok', false); end if;
  gc := g ? 'competitors'; ge := g ? 'experts';
  return jsonb_build_object('ok', true, 'grants', g,
    'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data))
      from public.docs d where d.col = 'competitors' and public.grant_skill_ok(d.skill)), '[]'::jsonb),
    'experts', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', d.data))
      from public.docs d where d.col = 'experts' and public.grant_skill_ok(d.skill)
        and (ge or coalesce(d.data->>'status', '') = 'approved')), '[]'::jsonb),
    'flow', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data',
        case when split_part(d.id, '__', 1) = 'xprof'
             then (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(d.data) e(k, v) where k !~ '^pp' or k = 'ppExp')
             else public.flow_reduced(d.id, d.data) end))
      from public.docs d where d.col = 'flow'
        and ((public.grant_skill_ok(d.skill) and split_part(d.id, '__', 1) in
               ('stgd', 'trlist', 'exreq', 'act', 'ex', 'ws', 'cut', 'kt', 'prt', 'prs', 'train', 'trs', 'grade', 'xtdone', 'xprof', 'fin'))
             or d.id in ('reg', 'events', 'kpiset', 'spset', 'trset', 'hosts', 'xtasks'))), '[]'::jsonb));
end $$;
revoke all on function public.granted_data() from public, anon;
grant execute on function public.granted_data() to authenticated;

-- ---------- edit requests ----------
create table if not exists public.edit_requests (
  id bigserial primary key, at timestamptz not null default now(),
  by_uid uuid not null, by_email text, by_name text,
  screen text not null, kind text not null, target_col text not null, target_id text not null, skill text,
  patch jsonb not null, before jsonb, status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decided_at timestamptz, decided_by text);
alter table public.edit_requests enable row level security;
revoke all on public.edit_requests from public, anon, authenticated;
revoke all on sequence public.edit_requests_id_seq from public, anon, authenticated;
create index if not exists edit_requests_st_i on public.edit_requests (status, at);

create or replace function public.editreq_submit(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; k text := coalesce(p->>'kind', ''); scr text; tc text; d public.docs; allow text[]; pt jsonb := '{}'::jsonb; bf jsonb := '{}'::jsonb;
  key text; val text; n int;
begin
  select * into me from public.profiles where id = auth.uid() and active and not must_change and role in ('viewer', 'assoc');
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  if k in ('comp_edit', 'comp_exclude') then scr := 'competitors'; tc := 'competitors';
  elsif k = 'exp_edit' then scr := 'experts'; tc := 'experts';
  else return jsonb_build_object('error', 'kind'); end if;
  if coalesce(me.grants->>scr, '') <> 'edit' then return jsonb_build_object('error', 'forbidden'); end if;
  select * into d from public.docs where col = tc and id = coalesce(p->>'id', '');
  if d.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if not public.grant_skill_ok(d.skill) then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p->'patch') <> 'object' or length((p->'patch')::text) > 8000 then return jsonb_build_object('error', 'patch'); end if;
  select count(*) into n from public.edit_requests where by_uid = me.id and status = 'pending';
  if n >= 30 then return jsonb_build_object('error', 'too_many'); end if;
  if k = 'comp_exclude' then
    if coalesce(d.data->>'status', 'active') <> 'active' then return jsonb_build_object('error', 'state'); end if;
    val := left(btrim(regexp_replace(coalesce(p->'patch'->>'reason', ''), '[<>]', '', 'g')), 500);
    if char_length(val) < 3 then return jsonb_build_object('error', 'reason'); end if;
    pt := jsonb_build_object('reason', val);
  else
    allow := case when k = 'comp_edit'
      then array['nameAr', 'nameEn', 'birthDate', 'birthYear', 'institution', 'specialization', 'region', 'city', 'gender', 'level']
      else array['nameAr', 'nameEn', 'institution', 'organization', 'region', 'city', 'role', 'wsCount', 'years', 'specialization'] end;
    for key, val in select e.key, e.value #>> '{}' from jsonb_each(p->'patch') e loop
      if key = any(allow) and jsonb_typeof(p->'patch'->key) in ('string', 'number') then
        val := left(btrim(regexp_replace(coalesce(val, ''), '[<>]', '', 'g')), 200);
        if val is distinct from coalesce(d.data->>key, '') then pt := pt || jsonb_build_object(key, val); bf := bf || jsonb_build_object(key, coalesce(d.data->>key, '')); end if;
      end if;
    end loop;
    if pt = '{}'::jsonb then return jsonb_build_object('error', 'no_change'); end if;
  end if;
  insert into public.edit_requests(by_uid, by_email, by_name, screen, kind, target_col, target_id, skill, patch, before)
  values (me.id, me.email, me.name, scr, k, tc, d.id, d.skill, pt, bf);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.editreq_submit(jsonb) from public, anon;
grant execute on function public.editreq_submit(jsonb) to authenticated;

create or replace function public.editreq_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and active and not must_change and role = 'admin') then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(to_jsonb(r) order by r.at desc) from (
      (select * from public.edit_requests where status = 'pending')
      union all (select * from public.edit_requests where status <> 'pending' order by decided_at desc limit 30)) r), '[]'::jsonb);
end $$;
revoke all on function public.editreq_list() from public, anon;
grant execute on function public.editreq_list() to authenticated;

-- the TD marks a request after applying it through the normal administrator path (or rejects it)
create or replace function public.editreq_mark(p_id bigint, p_status text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; r public.edit_requests;
begin
  select * into me from public.profiles where id = auth.uid() and active and not must_change and role = 'admin';
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  if p_status not in ('approved', 'rejected') then return jsonb_build_object('error', 'status'); end if;
  select * into r from public.edit_requests where id = p_id for update;
  if r.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if r.status <> 'pending' then return jsonb_build_object('error', 'state'); end if;
  update public.edit_requests set status = p_status, decided_at = now(), decided_by = me.email where id = p_id;
  insert into public.role_log(by_email, target_email, action, detail)
  values (me.email, r.by_email, 'editreq_' || p_status, jsonb_build_object('kind', r.kind, 'target', r.target_id, 'patch', r.patch, 'before', r.before));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.editreq_mark(bigint, text) from public, anon;
grant execute on function public.editreq_mark(bigint, text) to authenticated;

-- ---------- delete competitors / experts records: TD only ----------
drop policy if exists docs_staff_all on public.docs;
drop policy if exists docs_staff_sel on public.docs;
drop policy if exists docs_staff_ins on public.docs;
drop policy if exists docs_staff_upd on public.docs;
drop policy if exists docs_staff_del on public.docs;
create policy docs_staff_sel on public.docs for select using (public.my_role() in ('admin', 'od'));
create policy docs_staff_ins on public.docs for insert with check (public.my_role() in ('admin', 'od'));
create policy docs_staff_upd on public.docs for update using (public.my_role() in ('admin', 'od')) with check (public.my_role() in ('admin', 'od'));
create policy docs_staff_del on public.docs for delete using (public.my_role() = 'admin' or (public.my_role() = 'od' and col not in ('competitors', 'experts')));

select (select count(*) from pg_policies where tablename = 'docs' and policyname like 'docs_staff_%') = 4 as staff_policies,
  exists (select 1 from information_schema.columns where table_name = 'profiles' and column_name = 'grants') as grants_col,
  to_regclass('public.edit_requests') is not null as requests_table;
