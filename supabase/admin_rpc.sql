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
