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
