-- =====================================================================
-- Round 28 (3 Dec 2026): one source for a person's name and mobile.
-- The expert / competitor record (docs experts / competitors) is the reference.
--  * Any change to the record is mirrored to the account (profiles.name, profiles.phone)
--    and to the profile page copy (flow xprof__<skill> / cprof__<cid>).
--  * The profile pages already copy into the record (profile_sync, round 9), so every path meets in the record.
--  * account_update() writes name / mobile of an expert, additional expert or competitor into the record.
--  * One-time backfill of the accounts from their records.
-- Safe to re-run.
-- =====================================================================

create or replace function public.phone05(p text) returns text
language sql immutable as $$
  select case when d ~ '^05[0-9]{8}$' then d when d ~ '^9665[0-9]{8}$' then '0' || substr(d, 4) when d ~ '^009665[0-9]{8}$' then '0' || substr(d, 6) when d ~ '^5[0-9]{8}$' then '0' || d end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') d) x;
$$;

-- profile pages -> record: skip while the record itself is pushing its values out (prevents ping-pong)
do $$ declare s text; begin
  select pg_get_functiondef('public.profile_sync()'::regprocedure) into s;
  if position('ss.mirror' in s) = 0 then
    s := replace(s, E'  if new.col <> ''flow'' then return null; end if;',
                    E'  if new.col <> ''flow'' then return null; end if;\n  if coalesce(current_setting(''ss.mirror'', true), '''') = ''1'' then return null; end if;');
    if position('ss.mirror' in s) = 0 then raise exception 'profile_sync: patch point not found'; end if;
    execute s;
  end if;
end $$;

create or replace function public.record_mirror() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm text; ne text; ph text; em text; fid text; f jsonb; patch jsonb; staff boolean;
begin
  if new.col not in ('experts', 'competitors') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  -- only the administrator / delegate (or the server), or an edit that keeps the record's e-mail, may reach an account
  staff := coalesce(auth.role(), '') not in ('anon', 'authenticated') or coalesce(public.my_role(), '') in ('admin', 'od');
  if not staff and not (tg_op = 'UPDATE' and lower(coalesce(old.data->>'email', '')) = lower(coalesce(new.data->>'email', ''))) then return null; end if;
  nm := nullif(left(trim(coalesce(new.data->>'nameAr', '')), 120), '');
  ne := nullif(left(trim(coalesce(new.data->>'nameEn', '')), 120), '');
  ph := public.phone05(new.data->>'phone');
  em := lower(trim(coalesce(new.data->>'email', '')));
  -- account
  if new.col = 'competitors' then
    update public.profiles p set name = coalesce(nm, p.name), phone = coalesce(ph, p.phone), updated_at = now()
      where p.role = 'competitor' and (p.cid = new.id or (staff and p.cid is null and em <> '' and lower(p.email) = em))
        and (p.name is distinct from coalesce(nm, p.name) or p.phone is distinct from coalesce(ph, p.phone));
  elsif em <> '' and (new.data->>'status' = 'approved'
        or not exists (select 1 from public.docs d where d.col = 'experts' and d.id <> new.id and lower(d.data->>'email') = em and d.data->>'status' = 'approved')) then
    update public.profiles p set name = coalesce(nm, p.name), phone = coalesce(ph, p.phone), updated_at = now()
      where p.role in ('expert', 'assoc') and lower(p.email) = em
        and (p.name is distinct from coalesce(nm, p.name) or p.phone is distinct from coalesce(ph, p.phone));
  end if;
  -- profile page copy (only when it exists; the record stays the reference)
  fid := case when new.col = 'competitors' then 'cprof__' || new.id
              when new.data->>'status' = 'approved' and coalesce(new.skill, new.data->>'skill', '') <> '' then 'xprof__' || coalesce(new.skill, new.data->>'skill') end;
  if fid is not null then
    select d.data into f from public.docs d where d.col = 'flow' and d.id = fid;
    if f is not null then
      patch := jsonb_strip_nulls(jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph));
      if patch <> '{}'::jsonb and not (f @> patch) then
        perform set_config('ss.mirror', '1', true);
        update public.docs d set data = d.data || patch where d.col = 'flow' and d.id = fid;
        perform set_config('ss.mirror', '', true);
      end if;
    end if;
  end if;
  return null;
end $$;
revoke all on function public.record_mirror() from public, anon, authenticated;
drop trigger if exists docs_zy_mirror_t on public.docs;
create trigger docs_zy_mirror_t after insert or update on public.docs
  for each row execute function public.record_mirror();

-- account_update: name / mobile of a person with a record go to the record
do $$ declare s text; begin
  select pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure) into s;
  if position('rec_id' in s) = 0 then
    s := replace(s, 'declare me public.profiles := public.account_me();', 'declare rec_id text; rec_col text; me public.profiles := public.account_me();');
    s := replace(s, E'  -- e-mail (sign-in identity): administrator only',
E'  -- the person''s record is the reference for name and mobile
  if rl in (''expert'', ''assoc'', ''competitor'') and (p ? ''name'' or p ? ''phone'') then
    if rl = ''competitor'' then
      rec_col := ''competitors'';
      if t.cid is not null then select d.id into rec_id from public.docs d where d.col = ''competitors'' and d.id = t.cid;
      elsif (select count(*) from public.docs d where d.col = ''competitors'' and lower(d.data->>''email'') = lower(t.email)) = 1 then
        select d.id into rec_id from public.docs d where d.col = ''competitors'' and lower(d.data->>''email'') = lower(t.email);
      end if;
    else
      rec_col := ''experts''; rec_id := ''*'';
    end if;
    if rec_id is not null then
      update public.docs d set data = d.data || jsonb_strip_nulls(jsonb_build_object(''nameAr'', case when p ? ''name'' then nullif(nm, '''') end, ''phone'', case when p ? ''phone'' then nullif(ph, '''') end))
        where d.col = rec_col and (d.id = rec_id or (rec_id = ''*'' and lower(d.data->>''email'') = lower(t.email)))
          and (d.data->>''nameAr'' is distinct from coalesce(nullif(nm, ''''), d.data->>''nameAr'') or public.phone05(d.data->>''phone'') is distinct from coalesce(nullif(ph, ''''), public.phone05(d.data->>''phone'')));
    end if;
  end if;

  -- e-mail (sign-in identity): administrator only');
    if position('rec_id' in s) = 0 or position('the person''s record' in s) = 0 then raise exception 'account_update: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- one-time backfill: accounts take name and mobile from their record (only an unambiguous record, only when different)
create table if not exists public.profiles_bak28 as select id, email, name, phone, now() as at from public.profiles;
revoke all on public.profiles_bak28 from public, anon, authenticated;
alter table public.profiles_bak28 enable row level security;
update public.profiles p set name = coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name), phone = coalesce(public.phone05(d.data->>'phone'), p.phone), updated_at = now()
  from public.docs d
  where p.role = 'competitor' and d.col = 'competitors' and d.id = p.cid
    and (p.name is distinct from coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name) or p.phone is distinct from coalesce(public.phone05(d.data->>'phone'), p.phone));
update public.profiles p set name = coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name), phone = coalesce(public.phone05(d.data->>'phone'), p.phone), updated_at = now()
  from public.docs d
  where p.role in ('expert', 'assoc') and d.col = 'experts' and lower(d.data->>'email') = lower(p.email)
    and d.id = (select x.id from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email)
                order by (x.data->>'status' = 'approved') desc, x.id limit 1)
    and ((select count(*) from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email) and x.data->>'status' = 'approved') = 1
         or (select count(*) from public.docs x where x.col = 'experts' and lower(x.data->>'email') = lower(p.email)) = 1)
    and (p.name is distinct from coalesce(nullif(trim(d.data->>'nameAr'), ''), p.name) or p.phone is distinct from coalesce(public.phone05(d.data->>'phone'), p.phone));
