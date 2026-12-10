-- =====================================================================
-- Round 40 (10 Dec 2026): public registration requires the three-part Arabic name (name, father, family).
-- Safe to re-run.
-- =====================================================================
create or replace function public.docs_reg_require() returns trigger
language plpgsql security definer set search_path to 'public' as $function$
declare em text; ph text; nm text;
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and public.my_role() is null and new.col in ('competitors', 'experts') then
    nm := btrim(regexp_replace(coalesce(new.data->>'nameAr', ''), '\s+', ' ', 'g'));
    if nm !~ '^[؀-ۿ]{2,}( [؀-ۿ]{2,}){2,}$' then raise exception 'name3 required'; end if;
    if coalesce(new.data->>'region', '') not in ('west', 'central', 'east', 'north', 'south') then raise exception 'region required'; end if;
    if char_length(btrim(coalesce(new.data->>'city', ''))) not between 2 and 60 then raise exception 'city required'; end if;
    em := lower(btrim(coalesce(new.data->>'email', '')));
    ph := right(regexp_replace(coalesce(new.data->>'phone', ''), '\D', '', 'g'), 9);
    if exists (select 1 from public.docs d where d.col = new.col and d.id <> new.id and (
         (em <> '' and lower(btrim(coalesce(d.data->>'email', ''))) = em)
      or (char_length(ph) = 9 and right(regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g'), 9) = ph))) then
      raise exception 'duplicate registration' using errcode = '23505';
    end if;
  end if;
  return new;
end $function$;
select 'محمد علي القحطاني' ~ '^[؀-ۿ]{2,}( [؀-ۿ]{2,}){2,}$' as three_ok, 'محمد' ~ '^[؀-ۿ]{2,}( [؀-ۿ]{2,}){2,}$' as one_rejected;
