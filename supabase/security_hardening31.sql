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
