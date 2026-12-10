-- =====================================================================
-- Round 38 (10 Dec 2026): one place to grant screens. The old «صلاحيات الاطلاع» list is folded into the
-- granted screens: overview -> kpi, competitors -> comps, national -> plan, files -> files, equip -> equip
-- (viewer accounts only; scopes are now derived from the grants). Competitors / experts keep view | edit.
-- Safe to re-run.
-- =====================================================================
create or replace function public.account_grants(p_id uuid, p_grants jsonb, p_gskills jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.account_me(); t public.profiles; g jsonb := '{}'::jsonb; k text; v text; sk text[]; sc text[] := '{}';
begin
  if me.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  select * into t from public.profiles where id = p_id;
  if t.id is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.role not in ('viewer', 'assoc') then return jsonb_build_object('error', 'grants_role'); end if;
  if me.role <> 'admin' and t.role <> 'viewer' then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(coalesce(p_grants, '{}'::jsonb)) <> 'object' then return jsonb_build_object('error', 'grants'); end if;
  for k, v in select key, value #>> '{}' from jsonb_each(coalesce(p_grants, '{}'::jsonb)) loop
    if v is null or v in ('', 'none') then continue; end if;
    if k in ('competitors', 'experts') then
      if v not in ('view', 'edit') then return jsonb_build_object('error', 'grants'); end if;
      g := g || jsonb_build_object(k, v);
      if k = 'competitors' then sc := array_append(sc, 'comps'); end if;
    elsif k in ('overview', 'national', 'files', 'equip') and t.role = 'viewer' then
      if v <> 'view' then return jsonb_build_object('error', 'grants'); end if;
      sc := array_append(sc, case k when 'overview' then 'kpi' when 'national' then 'plan' else k end);
    else return jsonb_build_object('error', 'grants'); end if;
  end loop;
  sk := case when jsonb_typeof(p_gskills) = 'array' then array(select distinct trim(x) from jsonb_array_elements_text(p_gskills) x where trim(x) <> '') else '{}' end;
  if exists (select 1 from unnest(sk) x where x !~ '^[0-9]{2}$') or coalesce(array_length(sk, 1), 0) > 64 then return jsonb_build_object('error', 'gskills'); end if;
  if t.role <> 'viewer' then sc := t.scopes; else sc := public.scopes_ok(sc); end if;
  if g is distinct from t.grants or sk is distinct from t.gskills or sc is distinct from t.scopes then
    update public.profiles set grants = g, gskills = sk, scopes = sc, updated_at = now() where id = t.id;
    insert into public.role_log(by_email, target_email, action, detail) values (me.email, t.email, 'grants', jsonb_build_object('grants', g, 'gskills', to_jsonb(sk), 'scopes', to_jsonb(sc)));
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.account_grants(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.account_grants(uuid, jsonb, jsonb) to authenticated;

select position('scopes_ok(sc)' in pg_get_functiondef('public.account_grants(uuid,jsonb,jsonb)'::regprocedure)) > 0 as grants_v2;
