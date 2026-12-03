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
