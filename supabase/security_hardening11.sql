-- =====================================================================
-- Round 11 (1 Dec 2026): a competitor's / expert's own profile updates the registration record
-- (name, mobile, institution). The e-mail is the sign-in identity and never changes this way. Safe to re-run.
-- =====================================================================
create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility'
       or (pg_trigger_depth() > 1 and current_setting('ss.sync', true) = '1') then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.comp_lock() from public, anon, authenticated;

create or replace function public.profile_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text; k text; v text; patch jsonb := '{}'::jsonb; tid text; em text; n int;
begin
  if new.col <> 'flow' then return null; end if;
  pre := split_part(new.id, '__', 1);
  if pre not in ('cprof', 'xprof') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  foreach k in array array['nameAr', 'nameEn', 'phone'] loop
    v := trim(coalesce(new.data->>k, ''));
    if v <> '' and v !~ '[<>]' and length(v) <= 120 and (k <> 'phone' or v ~ '^05[0-9]{8}$') then patch := patch || jsonb_build_object(k, v); end if;
  end loop;
  v := trim(coalesce(new.data->>(case when pre = 'cprof' then 'edu' else 'org' end), ''));
  if v <> '' and v !~ '[<>]' and length(v) <= 160 then patch := patch || jsonb_build_object('institution', v); end if;
  if patch = '{}'::jsonb then return null; end if;

  if pre = 'cprof' then
    tid := substr(new.id, 8);
  else
    select lower(p.email) into em from public.profiles p where p.id = auth.uid() and p.role = 'expert';
    select d.id into tid from public.docs d
      where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved' and em is not null and lower(d.data->>'email') = em limit 1;
    if tid is null then
      select count(*), min(d.id) into n, tid from public.docs d where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved';
      if n <> 1 then tid := null; end if;
    end if;
  end if;
  if tid is null then return null; end if;

  perform set_config('ss.sync', '1', true);
  update public.docs d set data = d.data || patch
    where d.col = (case when pre = 'cprof' then 'competitors' else 'experts' end) and d.id = tid and not (d.data @> patch);
  perform set_config('ss.sync', '', true);
  return null;
end $$;
revoke all on function public.profile_sync() from public, anon, authenticated;
drop trigger if exists docs_zy_sync_t on public.docs;
create trigger docs_zy_sync_t after insert or update on public.docs
  for each row execute function public.profile_sync();
