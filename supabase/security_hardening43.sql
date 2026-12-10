-- Round 43: participations — the skill expert reads his skill's share of each competition and assigns the main
-- competitor(s); the rest are reserves. The TD and OD still approve the team list. Safe to re-run.

-- 1) the expert's share of every participation document: only his skills (juniors key "NNJ" included)
create or replace function public.part_mine() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sk text[];
begin
  if coalesce(public.my_role(), '') <> 'expert' then return '[]'::jsonb; end if;
  sk := coalesce(public.my_skills(), '{}');
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_build_object(
      'td', d.data->'td', 'od', d.data->'od',
      'skills', coalesce((select jsonb_object_agg(e.key, e.value - 'manual') from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                          where regexp_replace(e.key, 'J$', '') = any(sk)), '{}'::jsonb))))
    from public.docs d where d.col = 'flow' and d.id like 'part\_\_%'), '[]'::jsonb);
end $$;
revoke all on function public.part_mine() from public, anon;
grant execute on function public.part_mine() to authenticated;

-- 2) the expert assigns or clears a main competitor of his skill; any change clears the TD / OD approvals
create or replace function public.part_pick(p_ev text, p_k text, p_cid text, p_on boolean, p_cap int, p_why text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; x jsonb; sel jsonb; base text := regexp_replace(coalesce(p_k, ''), 'J$', ''); cap int := greatest(1, least(coalesce(p_cap, 1), 2));
  w text := left(btrim(regexp_replace(coalesce(p_why, ''), '[<>]', '', 'g')), 500); claims text; did text := 'part__' || coalesce(p_ev, '');
begin
  if coalesce(public.my_role(), '') <> 'expert' or not (base = any(coalesce(public.my_skills(), '{}'))) then return 'forbidden'; end if;
  if coalesce(p_ev, '') !~ '^[A-Za-z0-9_-]{1,60}$' then return 'forbidden'; end if;
  select data into d from public.docs where col = 'flow' and id = did;
  if d is null then return 'none'; end if;
  x := d->'skills'->p_k;
  if x is null or coalesce((x->>'on')::boolean, false) is not true then return 'not_on'; end if;
  if jsonb_typeof(d->'td') = 'object' and jsonb_typeof(d->'od') = 'object' then return 'locked'; end if;
  if not exists (select 1 from public.docs c where c.col = 'competitors' and c.id = p_cid and c.data->>'skill' = base) then return 'forbidden'; end if;
  sel := coalesce((select jsonb_agg(v) from jsonb_array_elements_text(case when jsonb_typeof(x->'sel') = 'array' then x->'sel' else '[]'::jsonb end) v where v <> p_cid), '[]'::jsonb);
  if p_on then
    if jsonb_array_length(sel) + (select count(*) from jsonb_array_elements(case when jsonb_typeof(x->'manual') = 'array' then x->'manual' else '[]'::jsonb end) m where (m->>'sel')::boolean) >= cap then return 'cap'; end if;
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
end $$;
revoke all on function public.part_pick(text, text, text, boolean, int, text) from public, anon;
grant execute on function public.part_pick(text, text, text, boolean, int, text) to authenticated;

select (select count(*) from pg_proc where proname in ('part_mine', 'part_pick')) = 2 as part_rpcs;
