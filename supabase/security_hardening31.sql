-- =====================================================================
-- Round 31 (6 Dec 2026): public registration must carry the region and the city.
-- Applies to inserts from the public form (no role): competitors, experts, and the competitors an expert
-- adds from his form. Staff inserts and existing records are not affected. Safe to re-run.
-- =====================================================================
create or replace function public.docs_reg_require() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and public.my_role() is null
     and new.col in ('competitors', 'experts') then
    if coalesce(new.data->>'region', '') not in ('west', 'central', 'east', 'north', 'south') then
      raise exception 'region required';
    end if;
    if char_length(btrim(coalesce(new.data->>'city', ''))) not between 2 and 60 then
      raise exception 'city required';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.docs_reg_require() from public, anon, authenticated;

drop trigger if exists docs_reg_require_t on public.docs;
create trigger docs_reg_require_t before insert on public.docs
  for each row execute function public.docs_reg_require();

-- Launch-day limits for public registration (raised from 6 / 30 per address and 240 overall):
-- many applicants share one address (college networks, mobile carriers).
-- per address: 15 in 10 minutes and 80 in a day; overall: 1500 in 10 minutes.
do $$ declare s text; t text; begin
  select pg_get_functiondef('public.docs_derive()'::regprocedure) into s; t := s;
  t := replace(t, 'if n >= 6 then raise exception ''too many registrations', 'if n >= 15 then raise exception ''too many registrations');
  t := replace(t, 'if n >= 30 then raise exception ''too many registrations', 'if n >= 80 then raise exception ''too many registrations');
  t := replace(t, 'case when ip is null then 60 else 240 end', 'case when ip is null then 300 else 1500 end');
  if position('n >= 15 then' in t) = 0 or position('n >= 80 then' in t) = 0 or position('then 300 else 1500' in t) = 0 then
    raise notice 'LIMITS NOT CHANGED: patch points not found'; return;
  end if;
  if t <> s then execute t; end if;
  raise notice 'limits ok';
end $$;
