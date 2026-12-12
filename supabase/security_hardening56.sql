-- Round 56 (12 Dec 2026): the participation team list (part__<ev>) is final once the TECHNICAL DELEGATE approves it.
-- The Official Delegate's approval is no longer needed. Recreates only the functions that computed «final» from td AND od:
--   part_elig (earlier approved list of the series), part_pick (expert edits locked), part_mine (competitor sees his approved list),
--   part_drop (approved lists are records). Everything else unchanged: list edits still clear td and od; part_sign_guard as is.
-- Idempotent. Last statement returns the self-checks (all true).

-- ============ part_elig ============
CREATE OR REPLACE FUNCTION public.part_elig(p_ev text, p_k text, p_cid text, p_birth text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare L jsonb := public.ev_list(); e jsonb; c jsonb; y int; b int; a int; base text; mx int; sr text; bs text;
begin
  select x into e from jsonb_array_elements(L) x where x->>'id' = p_ev limit 1;
  if e is null then return ''; end if;
  if p_cid is not null then select d.data into c from public.docs d where d.col = 'competitors' and d.id = p_cid; end if;
  -- age in the competition year
  y := coalesce(nullif(left(coalesce(e->>'start', ''), 4), '')::int, extract(year from now())::int);
  bs := coalesce(nullif(left(coalesce(c->>'birthDate', p_birth, ''), 4), ''), nullif(c->>'birthYear', ''));
  b := case when bs ~ '^[0-9]{4}$' then bs::int end;
  base := regexp_replace(coalesce(p_k, ''), 'J$', '');
  if b is not null and b > 0 then
    a := y - b;
    if p_k ~ '^E' then mx := 22;
    elsif base = any(public.ss_skills()) then
      if p_k ~ 'J$' then if a < 14 or a > 16 then return 'age'; end if; mx := null;
      else mx := case when base = any(public.ss_age25()) then 25 else 22 end; end if;
    end if;
    if mx is not null and a > mx then return 'age'; end if;
  end if;
  if p_cid is null or c is null then return ''; end if;
  -- no second participation in the same series: an earlier approved list of the series, or a past[] entry
  sr := public.ev_series(e);
  if exists (select 1 from jsonb_array_elements(L) o join public.docs pd on pd.col = 'flow' and pd.id = 'part__' || (o->>'id')
             where o->>'id' <> p_ev and public.ev_series(o) = sr and coalesce(o->>'start', '') < coalesce(e->>'start', '')
               and jsonb_typeof(pd.data->'td') = 'object'
               and exists (select 1 from jsonb_each(case when jsonb_typeof(pd.data->'skills') = 'object' then pd.data->'skills' else '{}'::jsonb end) s
                           where jsonb_typeof(s.value->'sel') = 'array' and s.value->'sel' ? p_cid)) then return 'series'; end if;
  if jsonb_typeof(c->'past') = 'array' and exists (select 1 from jsonb_array_elements(c->'past') p
       where jsonb_typeof(p) = 'object' and p->>'s' = sr and (p->>'ev') is distinct from p_ev) then return 'series'; end if;
  return '';
end $function$;

-- ============ part_pick ============
CREATE OR REPLACE FUNCTION public.part_pick(p_ev text, p_k text, p_cid text, p_on boolean, p_cap integer, p_why text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d jsonb; x jsonb; sel jsonb; base text := regexp_replace(coalesce(p_k, ''), 'J$', ''); cap int := greatest(1, least(coalesce(p_cap, 1), 2));
  w text := left(btrim(regexp_replace(coalesce(p_why, ''), '[<>]', '', 'g')), 500); claims text; did text := 'part__' || coalesce(p_ev, '');
begin
  if coalesce(public.my_role(), '') <> 'expert' or not (base = any(coalesce(public.my_skills(), '{}'))) then return 'forbidden'; end if;
  if coalesce(p_ev, '') !~ '^[A-Za-z0-9_-]{1,60}$' then return 'forbidden'; end if;
  select data into d from public.docs where col = 'flow' and id = did;
  if d is null then return 'none'; end if;
  x := d->'skills'->p_k;
  if x is null or coalesce((x->>'on')::boolean, false) is not true then return 'not_on'; end if;
  if jsonb_typeof(d->'td') = 'object' then return 'locked'; end if;
  if not exists (select 1 from public.docs c where c.col = 'competitors' and c.id = p_cid and c.data->>'skill' = base) then return 'forbidden'; end if;
  -- round 49: the participation and age rule
  if p_on and not public.ev_ended(p_ev) and public.part_elig(p_ev, p_k, p_cid) <> '' then return 'inelig'; end if;
  sel := coalesce((select jsonb_agg(v) from jsonb_array_elements_text(case when jsonb_typeof(x->'sel') = 'array' then x->'sel' else '[]'::jsonb end) v where v <> p_cid), '[]'::jsonb);
  if p_on then
    if (select count(*) from jsonb_array_elements_text(sel) v where public.ev_ended(p_ev) or exists (select 1 from public.docs c where c.col = 'competitors' and c.id = v and coalesce(c.data->>'status', '') not in ('excluded', 'ineligible')))   -- round 50
       + (select count(*) from jsonb_array_elements(case when jsonb_typeof(x->'manual') = 'array' then x->'manual' else '[]'::jsonb end) m where (m->>'sel')::boolean) >= cap then return 'cap'; end if;
    sel := sel || to_jsonb(p_cid);
    x := x || jsonb_build_object('by', coalesce(case when jsonb_typeof(x->'by') = 'object' then x->'by' end, '{}'::jsonb) || jsonb_build_object(p_cid, 'ex'));
    x := x || jsonb_build_object('why', (coalesce(case when jsonb_typeof(x->'why') = 'object' then x->'why' end, '{}'::jsonb) - p_cid) || case when w <> '' then jsonb_build_object(p_cid, w) else '{}'::jsonb end);
  else
    x := x || jsonb_build_object('by', coalesce(case when jsonb_typeof(x->'by') = 'object' then x->'by' end, '{}'::jsonb) - p_cid,
                                 'why', coalesce(case when jsonb_typeof(x->'why') = 'object' then x->'why' end, '{}'::jsonb) - p_cid);
  end if;
  x := x || jsonb_build_object('sel', sel);
  d := jsonb_set(d, array['skills', p_k], x) || jsonb_build_object('td', null, 'od', null, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs set data = d where col = 'flow' and id = did;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return 'ok';
end $function$;

-- ============ part_mine ============
CREATE OR REPLACE FUNCTION public.part_mine()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare sk text[]; c text;
begin
  if coalesce(public.my_role(), '') = 'competitor' then
    c := public.my_cid();
    if c is null or public.my_out() then return '[]'::jsonb; end if;
    -- only the lists approved by the technical delegate, only the skill keys where he is a main competitor, only his own id
    return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_build_object(
        'td', jsonb_build_object('at', d.data->'td'->'at'), 'od', jsonb_build_object('at', d.data->'od'->'at'),
        'skills', (select jsonb_object_agg(e.key, jsonb_build_object('sel', jsonb_build_array(c)))
                     from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                    where jsonb_typeof(e.value->'sel') = 'array' and e.value->'sel' ? c))))
      from public.docs d where d.col = 'flow' and d.id like 'part\_\_%'
        and jsonb_typeof(d.data->'td') = 'object' and jsonb_typeof(d.data->'skills') = 'object'
        and exists (select 1 from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                     where jsonb_typeof(e.value->'sel') = 'array' and e.value->'sel' ? c)), '[]'::jsonb);
  end if;
  if coalesce(public.my_role(), '') <> 'expert' then return '[]'::jsonb; end if;
  sk := coalesce(public.my_skills(), '{}');
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_build_object(
      'td', d.data->'td', 'od', d.data->'od',
      'skills', coalesce((select jsonb_object_agg(e.key, e.value - 'manual') from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                          where regexp_replace(e.key, 'J$', '') = any(sk)), '{}'::jsonb))))
    from public.docs d where d.col = 'flow' and d.id like 'part\_\_%'), '[]'::jsonb);
end $function$;

-- ============ part_drop ============
CREATE OR REPLACE FUNCTION public.part_drop(p_cid text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; d jsonb; s record; x jsonb; ch boolean; n int := 0; claims text;
begin
  if coalesce(p_cid, '') = '' then return 0; end if;
  for r in select id, data from public.docs where col = 'flow' and id like 'part\_\_%' and position(p_cid in data::text) > 0 loop
    if jsonb_typeof(r.data->'td') = 'object' then continue; end if;   -- approved lists are records
    if public.ev_ended(substr(r.id, 7)) then continue; end if;                                                   -- past competitions are records
    d := r.data; ch := false;
    for s in select key, value from jsonb_each(case when jsonb_typeof(d->'skills') = 'object' then d->'skills' else '{}'::jsonb end) loop
      x := s.value;
      if jsonb_typeof(x->'sel') = 'array' and x->'sel' ? p_cid then
        x := x || jsonb_build_object('sel', coalesce((select jsonb_agg(v) from jsonb_array_elements(x->'sel') v where v <> to_jsonb(p_cid)), '[]'::jsonb));
        if jsonb_typeof(x->'by') = 'object' then x := jsonb_set(x, '{by}', (x->'by') - p_cid); end if;
        if jsonb_typeof(x->'why') = 'object' then x := jsonb_set(x, '{why}', (x->'why') - p_cid); end if;
        ch := true;
      end if;
      if jsonb_typeof(x->'manual') = 'array' and exists (select 1 from jsonb_array_elements(x->'manual') m where m->>'cid' = p_cid and coalesce((m->>'sel')::boolean, false)) then
        x := jsonb_set(x, '{manual}', (select jsonb_agg(case when m->>'cid' = p_cid then m || '{"sel":false}'::jsonb else m end order by o) from jsonb_array_elements(x->'manual') with ordinality t(m, o)));
        ch := true;
      end if;
      d := jsonb_set(d, array['skills', s.key], x);
    end loop;
    if ch then
      -- the list changed: a partial approval is cleared, as part_pick does
      d := d || jsonb_build_object('td', null, 'od', null, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
      claims := current_setting('request.jwt.claims', true);
      perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
      update public.docs set data = d where col = 'flow' and id = r.id;
      perform set_config('request.jwt.claims', coalesce(claims, ''), true);
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$;
revoke all on function public.part_elig(text, text, text, text) from public, anon, authenticated;
revoke all on function public.part_drop(text) from public, anon, authenticated;
revoke all on function public.part_pick(text, text, text, boolean, integer, text) from public, anon;
grant execute on function public.part_pick(text, text, text, boolean, integer, text) to authenticated;
revoke all on function public.part_mine() from public, anon;
grant execute on function public.part_mine() to authenticated;

-- ============ proof ============
select
  not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('part_elig', 'part_pick', 'part_mine', 'part_drop')
              and prosrc ~ '''od''\) = ''object''') as r56_no_od_in_final,
  (select prosrc like '%jsonb_typeof(d->''td'') = ''object'' then return ''locked''%' from pg_proc where proname = 'part_pick')
    and (select prosrc like '%''td'', null, ''od'', null%' from pg_proc where proname = 'part_pick') as r56_pick_locked_td_keeps_reset,
  (select prosrc like '%pd.data->''td'') = ''object''%' from pg_proc where proname = 'part_elig') as r56_series_td,
  (select prosrc like '%r.data->''td'') = ''object'' then continue%' and prosrc like '%''td'', null, ''od'', null%' from pg_proc where proname = 'part_drop') as r56_drop_td,
  (select prosrc like '%d.data->''td'') = ''object'' and jsonb_typeof(d.data->''skills'')%' from pg_proc where proname = 'part_mine') as r56_mine_td,
  has_function_privilege('authenticated', 'public.part_pick(text,text,text,boolean,integer,text)', 'execute')
    and has_function_privilege('authenticated', 'public.part_mine()', 'execute')
    and not has_function_privilege('anon', 'public.part_pick(text,text,text,boolean,integer,text)', 'execute')
    and not has_function_privilege('anon', 'public.part_mine()', 'execute')
    and not has_function_privilege('authenticated', 'public.part_elig(text,text,text,text)', 'execute')
    and not has_function_privilege('authenticated', 'public.part_drop(text)', 'execute') as r56_grants,
  exists (select 1 from pg_trigger where tgname = 'docs_zpart_sign_t' and not tgisinternal) as r56_sign_guard_kept;
