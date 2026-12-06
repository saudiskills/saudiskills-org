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

-- Public registration limits (registration is open; no daily cap).
-- Only short bursts are limited, against automated flooding: 30 in 10 minutes from one address,
-- and 6000 in 10 minutes for the whole site. The daily per-address cap is removed.
do $$ declare s text; t text; begin
  select pg_get_functiondef('public.docs_derive()'::regprocedure) into s; t := s;
  t := regexp_replace(t, 'if n >= \d+ then raise exception ''too many registrations, try later''; end if;(\s*select count\(\*\) into n from public\.reg_tries where ip_hash = ip;)',
                         'if n >= 30 then raise exception ''too many registrations, try later''; end if;\1');
  t := regexp_replace(t, 'select count\(\*\) into n from public\.reg_tries where ip_hash = ip;\s*if n >= \d+ then raise exception ''too many registrations, try later''; end if;', '');
  t := regexp_replace(t, 'case when ip is null then \d+ else \d+ end', 'case when ip is null then 1000 else 6000 end');
  if position('n >= 30 then' in t) = 0 or position('then 1000 else 6000' in t) = 0 or position('where ip_hash = ip;' in t) > 0 then
    raise exception 'limits not changed: patch points not found';
  end if;
  if t <> s then execute t; end if;
end $$;

select exists(select 1 from pg_trigger where tgname = 'docs_reg_require_t') as reg_trigger,
  position('n >= 30 then' in pg_get_functiondef('public.docs_derive()'::regprocedure)) > 0 as burst_30_ok,
  position('where ip_hash = ip;' in pg_get_functiondef('public.docs_derive()'::regprocedure)) = 0 as no_daily_cap,
  position('then 1000 else 6000' in pg_get_functiondef('public.docs_derive()'::regprocedure)) > 0 as site_6000_ok;

-- Public CV uploads: no daily cap; only a burst ceiling of 1000 files in 10 minutes for the whole site.
create or replace function public.public_upload_ok() returns boolean
language sql security definer set search_path = public as $$
  select (select count(*) from storage.objects o where o.bucket_id in ('files', 'reg') and o.owner is null
          and o.created_at > now() - interval '10 minutes') < 1000
$$;
