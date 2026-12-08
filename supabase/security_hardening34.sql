-- Round 34 (2026-12-08): server-side duplicate check for public registration.
-- The browser cannot read the experts/competitors lists (RLS), so the client-side
-- duplicate check never fired for visitors. Reject a public insert whose email or
-- mobile (last 9 digits) already exists in the same collection.
create or replace function public.docs_reg_require() returns trigger
language plpgsql security definer set search_path = public as $$
declare em text; ph text;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and public.my_role() is null
     and new.col in ('competitors', 'experts') then
    if coalesce(new.data->>'region', '') not in ('west', 'central', 'east', 'north', 'south') then
      raise exception 'region required';
    end if;
    if char_length(btrim(coalesce(new.data->>'city', ''))) not between 2 and 60 then
      raise exception 'city required';
    end if;
    em := lower(btrim(coalesce(new.data->>'email', '')));
    ph := right(regexp_replace(coalesce(new.data->>'phone', ''), '\D', '', 'g'), 9);
    if exists (select 1 from public.docs d where d.col = new.col and d.id <> new.id and (
         (em <> '' and lower(btrim(coalesce(d.data->>'email', ''))) = em) or
         (char_length(ph) = 9 and right(regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g'), 9) = ph))) then
      raise exception 'duplicate registration' using errcode = '23505';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.docs_reg_require() from public, anon, authenticated;

select position('duplicate registration' in pg_get_functiondef('public.docs_reg_require()'::regprocedure)) > 0 as dup_check_v34,
       exists(select 1 from pg_trigger where tgname = 'docs_reg_require_t') as reg_trigger;
