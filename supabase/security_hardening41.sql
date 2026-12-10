-- Round 41: workshop manager notes, the skill expert's contact card, and the expert's read-only view of the workshop's marks
-- 1) items returned to the workshop manager carry the workshop note
create or replace function public.equip_item(x jsonb) returns jsonb
language sql immutable set search_path = public, pg_temp as
$$ select jsonb_strip_nulls(jsonb_build_object('k', x->'k', 'ch', x->'ch', 'ar', x->'ar', 'en', x->'en', 'spec', x->'spec', 'unit', x->'unit',
     'q', x->'q', 'note', x->'note', 'ok', x->'ok', 'okAt', x->'okAt', 'wmNote', x->'wmNote', 'wmNoteAt', x->'wmNoteAt')) $$;

-- 2) the workshop manager's list also carries the approved expert(s) of the skill: name, phone and email only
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
      'exp', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', e.data->>'nameAr', 'phone', e.data->>'phone', 'email', e.data->>'email')))
               from public.docs e where e.col = 'experts' and e.data->>'skill' = d.data->>'n' and coalesce(e.data->>'status', '') = 'approved'), '[]'::jsonb),
      'items', coalesce((select jsonb_agg(public.equip_item(x)) from jsonb_array_elements(case when jsonb_typeof(d.data->'items') = 'array' then d.data->'items' else '[]'::jsonb end) x), '[]'::jsonb))
      order by d.data->>'n')
    from public.docs d where d.col = 'boq' and d.data->>'asgKind' = 'w' and d.data->>'asgId' = auth.uid()::text
      and coalesce(d.data->>'status', '') in ('open', 'submitted', 'approved')), '[]'::jsonb);
end $$;
revoke all on function public.equip_list() from public, anon;
grant execute on function public.equip_list() to authenticated;

-- 3) the workshop manager writes a note per item (modification, amount, anything); empty clears it
create or replace function public.equip_note(p_key text, p_k text, p_note text) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; it jsonb := '[]'::jsonb; x jsonb; hit boolean := false; me text := auth.uid()::text; nt text;
begin
  if not public.equip_me() then return 'forbidden'; end if;
  select data into d from public.docs where col = 'boq' and id = p_key and data->>'asgKind' = 'w' and data->>'asgId' = me;
  if d is null then return 'forbidden'; end if;
  if coalesce(d->>'status', '') not in ('open', 'submitted', 'approved') then return 'closed'; end if;
  nt := left(btrim(regexp_replace(coalesce(p_note, ''), '[<>]', '', 'g')), 500);
  for x in select * from jsonb_array_elements(case when jsonb_typeof(d->'items') = 'array' then d->'items' else '[]'::jsonb end) loop
    if x->>'k' = p_k then
      hit := true;
      x := case when nt = '' then x - 'wmNote' - 'wmNoteAt' else x || jsonb_build_object('wmNote', nt, 'wmNoteAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI')) end;
    end if;
    it := it || jsonb_build_array(x);
  end loop;
  if not hit then return 'none'; end if;
  perform public.equip_put(p_key, d || jsonb_build_object('items', it));
  return 'ok';
end $$;
revoke all on function public.equip_note(text, text, text) from public, anon;
grant execute on function public.equip_note(text, text, text) to authenticated;

-- 4) the expert also reads (never writes) his skill's lists once they are with the workshop, submitted or approved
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
         and (public.prep_open(d.skill)
              or (coalesce(d.data->>'status', '') in ('open', 'submitted', 'approved') and coalesce(d.data->>'asgKind', 'x') <> 'w')
              or (coalesce(d.data->>'status', '') in ('submitted', 'approved') and coalesce(d.data->>'asgKind', 'x') = 'w'))), '[]'::jsonb),
    'natlist', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', public.money_strip('natlist', d.data))) from public.docs d
       where d.col = 'natlist' and d.skill = any(sk) and public.prep_open(d.skill)), '[]'::jsonb));
end $$;
revoke all on function public.expert_docs() from public, anon;
grant execute on function public.expert_docs() to authenticated;

-- check
select (select count(*) from pg_proc where proname = 'equip_note') as equip_note_exists,
       public.equip_item('{"k":"a","wmNote":"x","price":5}'::jsonb) ? 'price' as price_leaks;
