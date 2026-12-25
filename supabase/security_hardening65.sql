-- Round 65 (25 Dec 2026, owner decision): juniors are placed automatically.
-- A competitor who registers in a skill that has an active juniors skill (flow «skset», cat jr, code = skill + J)
-- and is 14–16 in 2027 (born 2011–2013) is saved in the juniors skill. A skill with no juniors skill keeps him
-- with the adults. Nothing is shown to the competitor. The year is fixed at 2027 (WorldSkills Asia, India).
-- One-off: the competitors already registered in 16 / 23 who are born 2011–2013 move to 16J / 23J
-- (all are at the eligibility stage, with no workshop, test or participation records).

create or replace function public.comp_jr_route() returns trigger
language plpgsql security definer set search_path = public as $$
declare sk text := coalesce(new.data->>'skill', ''); byr int;
begin
  if tg_op <> 'INSERT' or new.col <> 'competitors' or sk = '' or sk like '%J' then return new; end if;
  if coalesce(new.data->>'birthYear', '') !~ '^\d{4}$' then return new; end if;
  byr := (new.data->>'birthYear')::int;
  if byr between 2011 and 2013 and exists (
       select 1 from public.docs d cross join lateral jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) x
        where d.col = 'flow' and d.id = 'skset' and x->>'n' = sk || 'J' and x->>'cat' = 'jr' and coalesce(x->>'active', 'true') <> 'false') then
    new.data := jsonb_set(new.data, '{skill}', to_jsonb(sk || 'J'));
  end if;
  return new;
end $$;
revoke all on function public.comp_jr_route() from public, anon, authenticated;
drop trigger if exists docs_ajr_route_t on public.docs;
create trigger docs_ajr_route_t before insert on public.docs for each row execute function public.comp_jr_route();

-- one-off move of the ten already registered
update public.docs c set data = jsonb_set(c.data, '{skill}', to_jsonb((c.data->>'skill') || 'J'))
 where c.col = 'competitors' and c.data->>'skill' in ('16', '23')
   and coalesce(c.data->>'birthYear', '') ~ '^\d{4}$' and (c.data->>'birthYear')::int between 2011 and 2013
   and coalesce(c.data->>'stage', 'eligibility') = 'eligibility'
   and exists (select 1 from public.docs d cross join lateral jsonb_array_elements(d.data->'list') x
                where d.col = 'flow' and d.id = 'skset' and x->>'n' = (c.data->>'skill') || 'J' and x->>'cat' = 'jr');

-- checks (last row: all true)
select
  exists (select 1 from pg_trigger where tgname = 'docs_ajr_route_t' and not tgisinternal) as r65_trigger,
  (select count(*) = 0 from public.docs c where c.col = 'competitors' and c.data->>'skill' in ('16', '23')
     and coalesce(c.data->>'birthYear', '') ~ '^\d{4}$' and (c.data->>'birthYear')::int between 2011 and 2013) as r65_moved,
  (select count(*) from public.docs c where c.col = 'competitors' and c.data->>'skill' in ('16J', '23J')) = 10 as r65_ten_in_juniors,
  (select count(*) = 0 from public.docs c where c.col = 'competitors' and c.data->>'skill' in ('16J', '23J') and c.skill is distinct from c.data->>'skill') as r65_column_synced;
