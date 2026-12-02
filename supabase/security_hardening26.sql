-- =====================================================================
-- Round 26 (3 Dec 2026)
--  A. No money reaches an expert. The plan, the price list, the bills of quantities and the national template are no
--     longer readable row by row by experts. expert_docs() returns their own share without prices; expert_doc_put()
--     saves a bill of quantities or a national template and keeps the prices already stored.
--  B. The workshop manager marks items provided while the list is open, submitted or approved; only editing the
--     items still needs an open list assigned to him directly.
-- Safe to re-run.
-- =====================================================================

-- ---------- A ----------
create or replace function public.money_items(x jsonb) returns jsonb
language sql immutable as
$$ select coalesce((select jsonb_agg(case when jsonb_typeof(e) = 'object' then e - 'price' else e end)
                    from jsonb_array_elements(case when jsonb_typeof(x) = 'array' then x else '[]'::jsonb end) e), '[]'::jsonb) $$;

create or replace function public.money_strip(p_col text, d jsonb) returns jsonb
language sql immutable as $$
  select case p_col
    when 'boq' then d || jsonb_build_object('items', public.money_items(d->'items'))
                      || case when jsonb_typeof(d->'cons') = 'object' then jsonb_build_object('cons', (d->'cons') - 'amount') else '{}'::jsonb end
    when 'natlist' then d || jsonb_build_object('items', public.money_items(d->'items'))
                      || case when jsonb_typeof(d->'cons') = 'object' then jsonb_build_object('cons', (d->'cons') - 'per' - 'amount') else '{}'::jsonb end
    when 'plans' then jsonb_strip_nulls(jsonb_build_object('v', d->'v', 'name', d->'name', 'level', d->'level', 'sat', d->'sat', 'hours', d->'hours', 'phases', d->'phases',
                      'appr', d->'appr', 'vat', 0, 'cont', 0, 'cats', '[]'::jsonb, 'ceremony', '{}'::jsonb, 'rates', '{}'::jsonb, 'central', '{}'::jsonb,
                      'cities', coalesce((select jsonb_agg(jsonb_build_object('id', c->'id', 'name', c->'name', 'host', c->'host', 'ws', c->'ws', 'nights', c->'nights',
                                   'staff', '[]'::jsonb, 'ops', '{}'::jsonb,
                                   'skills', coalesce((select jsonb_agg(jsonb_build_object('n', k->'n', 'c', k->'c', 'e', k->'e', 'hours', k->'hours', 'local', k->'local'))
                                                       from jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k), '[]'::jsonb)))
                                 from jsonb_array_elements(case when jsonb_typeof(d->'cities') = 'array' then d->'cities' else '[]'::jsonb end) c), '[]'::jsonb)))
    else d end
$$;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks','plans','prices','boq','natlist') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive'));

create or replace function public.expert_docs() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sk text[];
begin
  if coalesce(public.my_role(), '') <> 'expert' then return jsonb_build_object('ok', false); end if;
  sk := coalesce(public.my_skills(), '{}');
  return jsonb_build_object('ok', true,
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('plans', d.data))) from public.docs d
       where d.col = 'plans' and (
             exists (select 1 from jsonb_array_elements(case when jsonb_typeof(d.data->'cities') = 'array' then d.data->'cities' else '[]'::jsonb end) c,
                                   jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k where k->>'n' = any(sk))
          or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(d.data->'skills') = 'array' then d.data->'skills' else '[]'::jsonb end) n where n = any(sk)))), '[]'::jsonb),
    'boq', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('boq', d.data))) from public.docs d
       where d.col = 'boq' and d.skill = any(sk)
         and (public.prep_open(d.skill) or (coalesce(d.data->>'status', '') in ('open', 'submitted', 'approved') and coalesce(d.data->>'asgKind', 'x') <> 'w'))), '[]'::jsonb),
    'natlist', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('natlist', d.data))) from public.docs d
       where d.col = 'natlist' and d.skill = any(sk) and public.prep_open(d.skill)), '[]'::jsonb));
end $$;
revoke all on function public.expert_docs() from public, anon;
grant execute on function public.expert_docs() to authenticated;

-- keep the stored prices of known items (by k); new items carry no price; consumables amounts are kept
create or replace function public.money_keep(p_col text, p_old jsonb, p_new jsonb) returns jsonb
language plpgsql immutable as $$
declare it jsonb := '[]'::jsonb; x jsonb; o jsonb; c jsonb;
begin
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p_new->'items') = 'array' then p_new->'items' else '[]'::jsonb end) loop
    if jsonb_typeof(x) <> 'object' then continue; end if;
    o := null;
    if coalesce(x->>'k', '') <> '' then
      select e into o from jsonb_array_elements(case when jsonb_typeof(p_old->'items') = 'array' then p_old->'items' else '[]'::jsonb end) e where e->>'k' = x->>'k' limit 1;
    end if;
    it := it || jsonb_build_array((x - 'price') || jsonb_build_object('price', coalesce(o->'price', '""'::jsonb)));
  end loop;
  c := case when jsonb_typeof(p_new->'cons') = 'object' then p_new->'cons' else '{}'::jsonb end;
  c := (c - 'amount' - 'per')
       || case when p_old->'cons' ? 'amount' then jsonb_build_object('amount', p_old->'cons'->'amount') else '{}'::jsonb end
       || case when p_col = 'natlist' and p_old->'cons' ? 'per' then jsonb_build_object('per', p_old->'cons'->'per') else '{}'::jsonb end;
  return p_new || jsonb_build_object('items', it, 'cons', c);
end $$;

create or replace function public.expert_doc_put(p_col text, p_id text, p_data jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare sk text; old jsonb; claims text;
begin
  if coalesce(public.my_role(), '') <> 'expert' or p_col not in ('boq', 'natlist') or jsonb_typeof(p_data) <> 'object' then return 'forbidden'; end if;
  if coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{1,120}$' then return 'forbidden'; end if;
  sk := case when p_col = 'boq' then nullif(split_part(p_id, '__', 3), '') else p_id end;
  if sk is null or not public.expert_may_write(p_col, p_id, sk) then return 'forbidden'; end if;
  select data into old from public.docs where col = p_col and id = p_id;
  if p_col = 'boq' and coalesce(old->>'asgKind', 'x') = 'w' then return 'forbidden'; end if;
  if p_col = 'boq' then p_data := p_data || jsonb_build_object('asgKind', coalesce(old->>'asgKind', 'x'), 'asgId', coalesce(old->>'asgId', '')); end if;
  p_data := public.money_keep(p_col, coalesce(old, '{}'::jsonb), p_data);
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  insert into public.docs(col, id, data) values (p_col, p_id, p_data) on conflict (col, id) do update set data = excluded.data;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return 'ok';
end $$;
revoke all on function public.expert_doc_put(text, text, jsonb) from public, anon;
grant execute on function public.expert_doc_put(text, text, jsonb) to authenticated;

-- ---------- B ----------
create or replace function public.equip_mark(p_key text, p_k text, p_ok boolean) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; it jsonb := '[]'::jsonb; x jsonb; hit boolean := false; me text := auth.uid()::text;
begin
  if not public.equip_me() then return 'forbidden'; end if;
  select data into d from public.docs where col = 'boq' and id = p_key and data->>'asgKind' = 'w' and data->>'asgId' = me;
  if d is null then return 'forbidden'; end if;
  if coalesce(d->>'status', '') not in ('open', 'submitted', 'approved') then return 'closed'; end if;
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

-- experts write bills of quantities and the national template only through expert_doc_put
create or replace function public.boq_expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col not in ('boq', 'natlist') or coalesce(public.my_role(), '') <> 'expert' then return new; end if;
  raise exception 'experts save this document through expert_doc_put';
end $$;
drop trigger if exists docs_boq_expert_guard on public.docs;
create trigger docs_boq_expert_guard before insert or update on public.docs for each row execute function public.boq_expert_guard();
