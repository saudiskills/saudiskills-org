-- Round 54 (12 Dec 2026, owner decisions): data archive, deletion with a reason, re-registration block, restore.
-- Runs after round 51. Idempotent.
--  * The Technical Delegate deletes a competitor or an expert only through person_del(col, id, reason): the reason is
--    required, the person goes to the archive (TD only), his account is switched off at once (sessions ended), his
--    profile/stage documents leave the shared tables, his rows leave the daily snapshots, and his files are listed and
--    removed (by the database where it may, otherwise silently by the TD's session through the Storage API, policy
--    files_delete_staff; no policy is changed). A direct DELETE of a competitor/expert record through the API is refused.
--  * Section frozen at deletion: «expert»; «intl» = a competitor with any GCC / Asia / World participation; «national» otherwise.
--  * Block: experts and «intl» competitors; e-mail OR mobile only (names never). National competitors may register again.
--  * Exclusion: unchanged for 30 days; on day 30 the daily sweep deletes the record through the same path
--    (src = exclusion, reason = exReason), with or without an account. Exclusions whose day 30 ended before this round
--    are part of the backfill (approval first).
--  * Restore (TD only): competitor back at the eligibility stage, expert back as a nomination; the block entry is removed.
--  * People deleted before this round: person_arch_preview() lists them; nothing is applied until the owner approves and
--    person_arch_apply() is run.

-- ============ 1. tables (no access through the API) ============
create table if not exists public.person_archive (
  kind text not null check (kind in ('competitor', 'expert')),
  id text not null,
  cid text,
  uid uuid,
  skill text,
  reason text not null,
  src text not null default 'delete' check (src in ('delete', 'exclusion')),
  section text not null check (section in ('expert', 'intl', 'national')),
  blocked boolean not null default false,
  deleted_at timestamptz not null default now(),
  deleted_by uuid,
  data jsonb not null default '{}'::jsonb,
  parts jsonb not null default '{}'::jsonb,
  flows jsonb not null default '[]'::jsonb,
  emails text[] not null default '{}',
  phones text[] not null default '{}',
  files jsonb not null default '[]'::jsonb,
  files_purged_at timestamptz,
  primary key (kind, id)
);
alter table public.person_archive enable row level security;
revoke all on public.person_archive from public, anon, authenticated;
create index if not exists person_archive_emails_i on public.person_archive using gin (emails);
create index if not exists person_archive_phones_i on public.person_archive using gin (phones);

-- the moment this round was first applied: exclusions whose 30 days ended before it go through the approved backfill only
create table if not exists public.person_arch_meta (k text primary key, at timestamptz not null default now());
alter table public.person_arch_meta enable row level security;
revoke all on public.person_arch_meta from public, anon, authenticated;
insert into public.person_arch_meta (k) values ('r54') on conflict (k) do nothing;

create table if not exists public.elig_tries (at timestamptz not null default now(), ip_hash text);
alter table public.elig_tries enable row level security;
revoke all on public.elig_tries from public, anon, authenticated;
create index if not exists elig_tries_at_i on public.elig_tries (at);

-- ============ 2. helpers ============
create or replace function public.arch_email_n(p text) returns text
language sql immutable set search_path = public as
$$ select case when lower(btrim(coalesce(p, ''))) ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then lower(btrim(p)) end $$;
-- mobile: Arabic digits to Latin, digits only, last 9 digits (05xxxxxxxx = +9665xxxxxxxx = 009665xxxxxxxx = 5xxxxxxxx)
create or replace function public.arch_phone_n(p text) returns text
language sql immutable set search_path = public as
$$ select case when d ~ '^(0|966|00966)?5[0-9]{8}$' then right(d, 9) end
     from (select regexp_replace(translate(coalesce(p, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '\D', '', 'g') as d) x $$;
create or replace function public.arch_is_file(v jsonb) returns boolean
language sql immutable set search_path = public as
$$ select case jsonb_typeof(v)
     when 'string' then (v #>> '{}') like '#sbfile:%' or (v #>> '{}') ~ '^(c|shared|reg|exam)/[A-Za-z0-9_.-]{1,80}(/[A-Za-z0-9_.-]{1,120}){1,3}$'
     when 'object' then coalesce(v->>'url', '') like '#sbfile:%' or coalesce(v->>'path', '') ~ '^(c|shared|reg|exam)/[A-Za-z0-9_.-]{1,80}(/[A-Za-z0-9_.-]{1,120}){1,3}$'
     else false end $$;
create or replace function public.arch_refs(j jsonb) returns text[]
language sql immutable set search_path = public as
$$ select coalesce(array_agg(distinct p), '{}') from (
     select case when v like '#sbfile:%' then substr(v, 9) else v end as p
       from jsonb_path_query(coalesce(j, '{}'::jsonb), 'strict $.**') e(x), lateral (select e.x #>> '{}' as v) s
      where jsonb_typeof(e.x) = 'string') q
    where p ~ '^(c|shared|reg|exam)/[A-Za-z0-9_.-]{1,80}(/[A-Za-z0-9_.-]{1,120}){1,3}$' $$;
create or replace function public.arch_strip(j jsonb) returns jsonb
language plpgsql immutable set search_path = public as $function$
begin
  if jsonb_typeof(j) = 'object' then
    return coalesce((select jsonb_object_agg(e.key, public.arch_strip(e.value)) from jsonb_each(j) e where not public.arch_is_file(e.value)), '{}'::jsonb);
  elsif jsonb_typeof(j) = 'array' then
    return coalesce((select jsonb_agg(public.arch_strip(e.value) order by e.n) from jsonb_array_elements(j) with ordinality e(value, n) where not public.arch_is_file(e.value)), '[]'::jsonb);
  end if;
  return j;
end $function$;
-- allow-list of kept fields (no passport, no manager / team-mate contact), without file references
create or replace function public.arch_keep(j jsonb, keys text[]) returns jsonb
language sql immutable set search_path = public as
$$ select public.arch_strip(coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(j) = 'object' then j else '{}'::jsonb end) e
                                      where e.key = any(keys)), '{}'::jsonb)) $$;
-- personal file fields (passport image, CV) of a record or profile document
create or replace function public.arch_personal(j jsonb) returns jsonb
language sql immutable set search_path = public as
$$ select coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(j) = 'object' then j else '{}'::jsonb end) e
                     where e.key like 'pp%' or e.key like 'cv%'), '{}'::jsonb) $$;
revoke all on function public.arch_email_n(text), public.arch_phone_n(text), public.arch_is_file(jsonb), public.arch_refs(jsonb), public.arch_strip(jsonb),
  public.arch_keep(jsonb, text[]), public.arch_personal(jsonb) from public, anon, authenticated;

-- ============ 3. what belongs to a person ============
-- his documents outside the record: competitor = every flow document of his id (cprof, cpp, sps, ex, act, kta, prs, trs, exreq);
-- expert = the skill's expert profile xprof__<skill> when he is that skill's only approved expert
create or replace function public.person_flows(p_kind text, p_id text, p_data jsonb) returns table (id text, data jsonb)
language sql stable security definer set search_path = public as $function$
  select d.id, d.data from public.docs d
   where p_kind = 'competitor' and d.col = 'flow' and (d.cid = p_id or d.id = 'exreq__' || p_id)
  union all
  select d.id, d.data from public.docs d
   where p_kind = 'expert' and d.col = 'flow' and d.id = 'xprof__' || coalesce(p_data->>'skill', '') and p_data->>'status' = 'approved'
     and not exists (select 1 from public.docs o where o.col = 'experts' and o.id <> p_id and o.data->>'skill' = p_data->>'skill' and o.data->>'status' = 'approved')
$function$;

-- section frozen at deletion (mirrors evSeries / ev_series in the site)
create or replace function public.person_section(p_kind text, p_id text, p_data jsonb) returns text
language sql stable security definer set search_path = public as $function$
  select case when p_kind = 'expert' then 'expert'
    when (jsonb_typeof(p_data->'past') = 'array' and exists (select 1 from jsonb_array_elements(p_data->'past') p where jsonb_typeof(p) = 'object' and p->>'s' in ('gcc', 'asia', 'world')))
      or (jsonb_typeof(p_data->'history') = 'array' and exists (select 1 from jsonb_array_elements(p_data->'history') h where jsonb_typeof(h) = 'object' and h->>'lvl' in ('gcc', 'asia', 'world')))
      or exists (select 1 from jsonb_array_elements(public.ev_list()) o
                   join public.docs pd on pd.col = 'flow' and pd.id = 'part__' || (o->>'id')
                  where public.ev_series(o) in ('gcc', 'asia', 'world')
                    and coalesce(nullif(o->>'end', ''), nullif(o->>'start', ''), '9') < left(public.now_riyadh(), 10)
                    and exists (select 1 from jsonb_each(case when jsonb_typeof(pd.data->'skills') = 'object' then pd.data->'skills' else '{}'::jsonb end) s
                                 where (jsonb_typeof(s.value->'sel') = 'array' and s.value->'sel' ? p_id)
                                    or (jsonb_typeof(s.value->'manual') = 'array' and exists (select 1 from jsonb_array_elements(s.value->'manual') m where m->>'cid' = p_id))))
    then 'intl' else 'national' end
$function$;

-- participations kept with the archive row (past[], history[], competitions he was listed in, expert participations)
create or replace function public.person_parts(p_kind text, p_id text, p_data jsonb, p_flows jsonb) returns jsonb
language sql stable security definer set search_path = public as $function$
  select jsonb_build_object(
    'past', case when jsonb_typeof(p_data->'past') = 'array' then p_data->'past' else '[]'::jsonb end,
    'history', case when jsonb_typeof(p_data->'history') = 'array' then p_data->'history' else '[]'::jsonb end,
    'events', coalesce((select jsonb_agg(jsonb_build_object('ev', o->>'id', 's', public.ev_series(o), 'y', left(coalesce(o->>'start', ''), 4), 'ar', o->>'ar', 'en', o->>'en', 'res', m.res) order by o->>'start')
                          from jsonb_array_elements(public.ev_list()) o
                          join public.docs pd on pd.col = 'flow' and pd.id = 'part__' || (o->>'id')
                          cross join lateral (select (select x->'res' from jsonb_each(case when jsonb_typeof(pd.data->'skills') = 'object' then pd.data->'skills' else '{}'::jsonb end) s,
                                                       jsonb_array_elements(case when jsonb_typeof(s.value->'manual') = 'array' then s.value->'manual' else '[]'::jsonb end) x
                                                       where x->>'cid' = p_id limit 1) as res) m
                         where p_kind = 'competitor' and coalesce(nullif(o->>'end', ''), nullif(o->>'start', ''), '9') < left(public.now_riyadh(), 10)
                           and exists (select 1 from jsonb_each(case when jsonb_typeof(pd.data->'skills') = 'object' then pd.data->'skills' else '{}'::jsonb end) s
                                        where (jsonb_typeof(s.value->'sel') = 'array' and s.value->'sel' ? p_id)
                                           or (jsonb_typeof(s.value->'manual') = 'array' and exists (select 1 from jsonb_array_elements(s.value->'manual') x where x->>'cid' = p_id)))), '[]'::jsonb),
    'xparts', coalesce((select f->'data'->'parts' from jsonb_array_elements(coalesce(p_flows, '[]'::jsonb)) f
                         where p_kind = 'expert' and f->>'id' like 'xprof\_\_%' and jsonb_typeof(f->'data'->'parts') = 'array' limit 1), '[]'::jsonb))
$function$;

-- his stored files, frozen at deletion:
--   competitor: c/<cid>/… (academy), exam/<link>/… (practical-test solutions), uploads of his own account (c/…),
--               files his record/documents refer to under c/ reg/ exam/; under shared/ only his passport image / CV fields;
--   expert: only his personal files (CV, passport image) — skill training materials stay.
-- A file another person's document refers to is never included.
create or replace function public.person_files(p_kind text, p_id text, p_data jsonb, p_flows jsonb) returns table (b text, p text)
language sql stable security definer set search_path = public as $function$
  with fl as (select f->>'id' as id, f->'data' as data from jsonb_array_elements(coalesce(p_flows, '[]'::jsonb)) f),
  refs as (
    select unnest(public.arch_refs(p_data)) as r, false as personal where p_kind = 'competitor'
    union select unnest(public.arch_refs(fl.data)), false from fl where p_kind = 'competitor'
    union select unnest(public.arch_refs(public.arch_personal(p_data))), true
    union select unnest(public.arch_refs(public.arch_personal(fl.data))), true from fl),
  own as (select r from refs
           where (left(r, 2) in ('c/') or left(r, 4) = 'reg/' or left(r, 5) = 'exam/' or (personal and left(r, 7) = 'shared/'))
             and not exists (select 1 from public.docs o where position(refs.r in o.data::text) > 0
                               and not (o.col = case when p_kind = 'expert' then 'experts' else 'competitors' end and o.id = p_id)
                               and not (o.col = 'flow' and o.id in (select id from fl))))
  select o.bucket_id::text, o.name::text from storage.objects o
   where coalesce(p_id, '') ~ '^[A-Za-z0-9_.-]{1,60}$' and o.bucket_id in ('files', 'reg') and (
         o.name in (select r from own)
      or (p_kind = 'competitor' and left(o.name, char_length(p_id) + 3) = 'c/' || p_id || '/')
      or (p_kind = 'competitor' and left(o.name, 2) = 'c/' and o.owner in (select pr.id from public.profiles pr where pr.role = 'competitor' and pr.cid = p_id))
      or (p_kind = 'competitor' and left(o.name, 5) = 'exam/' and split_part(o.name, '/', 2) in (select l.tok_hash from public.exam_links l where l.cid = p_id)))
$function$;

-- the person's rows leave the daily snapshots
create or replace function public.person_snap_scrub(p_col text, p_id text, p_flows text[]) returns void
language plpgsql volatile security definer set search_path = public as $function$
begin
  update public.docs_snap s set payload = jsonb_set(jsonb_set(s.payload, '{docs}',
      coalesce((select jsonb_agg(e) from jsonb_array_elements(case when jsonb_typeof(s.payload->'docs') = 'array' then s.payload->'docs' else '[]'::jsonb end) e
                 where not ((e->>'col' = p_col and e->>'id' = p_id) or (e->>'col' = 'flow' and e->>'id' = any(coalesce(p_flows, '{}'))))), '[]'::jsonb)),
      '{profiles}',
      coalesce((select jsonb_agg(e) from jsonb_array_elements(case when jsonb_typeof(s.payload->'profiles') = 'array' then s.payload->'profiles' else '[]'::jsonb end) e
                 where not (p_col = 'competitors' and e->>'role' = 'competitor' and e->>'cid' = p_id)), '[]'::jsonb))
   where exists (select 1 from jsonb_array_elements(case when jsonb_typeof(s.payload->'docs') = 'array' then s.payload->'docs' else '[]'::jsonb end) e
                  where (e->>'col' = p_col and e->>'id' = p_id) or (e->>'col' = 'flow' and e->>'id' = any(coalesce(p_flows, '{}'))));
end $function$;

-- removal of the frozen files where the database may do it (Vault key, or a project that allows direct deletes);
-- otherwise the TD's session removes them (person_purge_due / person_purge_done)
create or replace function public.person_files_rm(p_kind text, p_id text) returns void
language plpgsql volatile security definer set search_path = public as $function$
declare key text; url text; f jsonb;
begin
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'storage_service_key' limit 1; exception when others then key := null; end;
  begin select nullif(s.decrypted_secret, '') into url from vault.decrypted_secrets s where s.name = 'project_url' limit 1; exception when others then url := null; end;
  url := coalesce(url, 'https://effqwcadqczxoruceymq.supabase.co');
  for f in select x from public.person_archive a, jsonb_array_elements(a.files) x where a.kind = p_kind and a.id = p_id loop
    if not exists (select 1 from storage.objects o where o.bucket_id = f->>'b' and o.name = f->>'p') then continue; end if;
    if key is not null then
      begin
        perform net.http_delete(url := rtrim(url, '/') || '/storage/v1/object/' || (f->>'b') || '/' || (f->>'p'),
                                headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'apikey', key));
        insert into public.comp_purge_log (cid, path, how) values (p_id, f->>'p', 'arch-api');
      exception when others then insert into public.comp_purge_log (cid, path, how) values (p_id, f->>'p', 'arch-api-error');
      end;
    else
      begin
        delete from storage.objects where bucket_id = f->>'b' and name = f->>'p';
        insert into public.comp_purge_log (cid, path, how) values (p_id, f->>'p', 'arch-sql');
      exception when others then insert into public.comp_purge_log (cid, path, how) values (p_id, f->>'p', 'arch-session');
      end;
    end if;
  end loop;
  update public.person_archive a set files_purged_at = now()
   where a.kind = p_kind and a.id = p_id and a.files_purged_at is null
     and not exists (select 1 from jsonb_array_elements(a.files) x join storage.objects o on o.bucket_id = x->>'b' and o.name = x->>'p');
end $function$;

-- accounts: competitor accounts of the id; expert accounts of the e-mail unless another approved expert record carries it
create or replace function public.person_accounts_off(p_kind text, p_id text, p_email text) returns void
language plpgsql volatile security definer set search_path = public as $function$
declare r record;
begin
  for r in select pr.id from public.profiles pr
            where (p_kind = 'competitor' and pr.role = 'competitor' and pr.cid = p_id)
               or (p_kind = 'expert' and pr.role in ('expert', 'assoc') and public.arch_email_n(pr.email) = public.arch_email_n(p_email)
                   and not exists (select 1 from public.docs d where d.col = 'experts' and d.id <> p_id and d.data->>'status' = 'approved'
                                     and public.arch_email_n(d.data->>'email') = public.arch_email_n(p_email))) loop
    update public.profiles set active = false, off_at = coalesce(off_at, now()), off_swept = case when p_kind = 'competitor' then true else off_swept end, updated_at = now() where id = r.id;
    begin execute 'update auth.users set banned_until = now() + interval ''100 years'' where id = $1' using r.id; exception when others then null; end;
    perform public.end_sessions(r.id);
  end loop;
end $function$;

-- the archive row for one person (record data allow-list, participations, section/block, files, his documents)
create or replace function public.person_arch_put(p_kind text, p_id text, p_data jsonb, p_reason text, p_src text) returns void
language plpgsql volatile security definer set search_path = public as $function$
declare fl jsonb; sec text; em text[]; ph text[]; fi jsonb; u uuid; keys text[]; pkeys text[] := array['nameAr', 'nameEn', 'phone', 'edu', 'org', 'job', 'city', 'parts', 'name2'];
begin
  keys := case when p_kind = 'expert'
    then array['nameAr', 'nameEn', 'email', 'phone', 'skill', 'region', 'city', 'organization', 'title', 'role', 'qualification', 'years', 'wsCount', 'notes', 'status', 'history', 'ref', 'source', 'createdAt', 'approvedAt']
    else array['nameAr', 'nameEn', 'email', 'phone', 'skill', 'region', 'city', 'institution', 'qualification', 'gender', 'birthDate', 'birthYear', 'saudi',
               'stage', 'status', 'exAt', 'exStage', 'exReason', 'res', 'past', 'history', 'source', 'nomBy', 'nomExpRef', 'nomAt', 'nomRel', 'ref', 'createdAt', 'activated', 'actAt'] end;
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'data', f.data)), '[]'::jsonb) into fl from public.person_flows(p_kind, p_id, p_data) f;
  sec := public.person_section(p_kind, p_id, p_data);
  select coalesce(array_agg(distinct v) filter (where v is not null), '{}') into em from (
    select public.arch_email_n(p_data->>'email') v
    union all select public.arch_email_n(pr.email) from public.profiles pr where p_kind = 'competitor' and pr.role = 'competitor' and pr.cid = p_id) q;
  select coalesce(array_agg(distinct v) filter (where v is not null), '{}') into ph from (
    select public.arch_phone_n(p_data->>'phone') v
    union all select public.arch_phone_n(f->'data'->>'phone') from jsonb_array_elements(fl) f where f->>'id' like 'cprof\_\_%' or f->>'id' like 'xprof\_\_%'
    union all select public.arch_phone_n(pr.phone) from public.profiles pr where p_kind = 'competitor' and pr.role = 'competitor' and pr.cid = p_id) q;
  select coalesce(jsonb_agg(distinct jsonb_build_object('b', f.b, 'p', f.p)), '[]'::jsonb) into fi from public.person_files(p_kind, p_id, p_data, fl) f;
  select pr.id into u from public.profiles pr
   where (p_kind = 'competitor' and pr.role = 'competitor' and pr.cid = p_id) or (p_kind = 'expert' and pr.role in ('expert', 'assoc') and public.arch_email_n(pr.email) = public.arch_email_n(p_data->>'email'))
   order by pr.created_at limit 1;
  insert into public.person_archive (kind, id, cid, uid, skill, reason, src, section, blocked, deleted_by, data, parts, flows, emails, phones, files)
  values (p_kind, p_id, case when p_kind = 'competitor' then p_id end, u, p_data->>'skill', left(btrim(p_reason), 500), p_src, sec, sec in ('expert', 'intl'), auth.uid(),
          public.arch_keep(p_data, keys), public.person_parts(p_kind, p_id, p_data, fl),
          coalesce((select jsonb_agg(jsonb_build_object('id', f->>'id', 'data', case when f->>'id' like 'cprof\_\_%' or f->>'id' like 'xprof\_\_%' or f->>'id' like 'cpp\_\_%'
                   then public.arch_keep(f->'data', pkeys)
                   else public.arch_strip(coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(f->'data') = 'object' then f->'data' else '{}'::jsonb end) e
                                                     where e.key not like 'pp%' and e.key not like 'mgr%' and e.key not like 'team%'), '{}'::jsonb)) end)) from jsonb_array_elements(fl) f), '[]'::jsonb),
          em, ph, fi)
  on conflict (kind, id) do update set reason = excluded.reason, src = excluded.src, section = excluded.section, blocked = excluded.blocked,
    deleted_at = now(), deleted_by = excluded.deleted_by, data = excluded.data, parts = excluded.parts, flows = excluded.flows,
    emails = excluded.emails, phones = excluded.phones, files = excluded.files, files_purged_at = null, uid = coalesce(excluded.uid, person_archive.uid);
end $function$;

-- ============ 4. the single delete path ============
create or replace function public.person_del_core(p_col text, p_id text, p_reason text, p_src text) returns boolean
language plpgsql volatile security definer set search_path = public as $function$
declare d jsonb; k text; fl text[];
begin
  if p_col not in ('competitors', 'experts') or coalesce(btrim(p_reason), '') = '' then return false; end if;
  select x.data into d from public.docs x where x.col = p_col and x.id = p_id;
  if d is null then return false; end if;
  k := case when p_col = 'experts' then 'expert' else 'competitor' end;
  perform public.person_arch_put(k, p_id, d, p_reason, p_src);
  select coalesce(array_agg(f->>'id'), '{}') into fl from public.person_archive a, jsonb_array_elements(a.flows) f where a.kind = k and a.id = p_id;
  perform set_config('ss.person_del', p_col || ':' || p_id, true);
  delete from public.docs where col = p_col and id = p_id;      -- round 48/49 trigger: competitor account off, passport fields
  perform set_config('ss.person_del', '', true);
  delete from public.docs where col = 'flow' and id = any(fl);  -- his documents now live only in the archive
  perform public.person_accounts_off(k, p_id, d->>'email');
  perform public.person_snap_scrub(p_col, p_id, fl);
  perform public.person_files_rm(k, p_id);
  return true;
end $function$;

create or replace function public.person_del(p_col text, p_id text, p_reason text) returns jsonb
language plpgsql volatile security definer set search_path = public as $function$
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  if char_length(btrim(coalesce(p_reason, ''))) not between 1 and 500 then return jsonb_build_object('error', 'reason'); end if;
  if not public.person_del_core(p_col, p_id, p_reason, 'delete') then return jsonb_build_object('error', 'not_found'); end if;
  return jsonb_build_object('ok', true);
end $function$;

-- ============ 5. guards: no direct API delete of a record, no revival of an archived id, the block ============
create or replace function public.person_hit(p_email text, p_phone text) returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.person_archive a where a.blocked and (
     (public.arch_email_n(p_email) is not null and public.arch_email_n(p_email) = any(a.emails))
  or (public.arch_phone_n(p_phone) is not null and public.arch_phone_n(p_phone) = any(a.phones)))) $$;

create or replace function public.person_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then
    if old.col in ('competitors', 'experts') and coalesce(current_setting('ss.person_del', true), '') <> old.col || ':' || old.id then
      raise exception 'delete through person_del' using errcode = 'P0001';
    end if;
    return old;
  end if;
  if new.col in ('competitors', 'experts') and coalesce(current_setting('ss.person_restore', true), '') <> new.col || ':' || new.id then
    if exists (select 1 from public.person_archive a where a.kind = case when new.col = 'experts' then 'expert' else 'competitor' end and a.id = new.id) then
      raise exception 'archived record' using errcode = 'P0001';
    end if;
    -- a new record (an existing record saved again is not a registration) with the e-mail or mobile of a blocked person
    if not exists (select 1 from public.docs d where d.col = new.col and d.id = new.id) and public.person_hit(new.data->>'email', new.data->>'phone') then
      raise exception 'not eligible to register' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $function$;
drop trigger if exists docs_aperson_guard_t on public.docs;
create trigger docs_aperson_guard_t before insert or delete on public.docs for each row execute function public.person_guard();

-- the forms ask before uploading anything: true/false only, valid formats only, limited per address
create or replace function public.reg_elig_ok(p_email text, p_phone text) returns boolean
language plpgsql volatile security definer set search_path = public as $function$
declare ip text := public.req_ip(); n int; em text; ph text;
begin
  em := case when char_length(coalesce(p_email, '')) <= 200 and btrim(coalesce(p_email, '')) ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then p_email end;
  ph := case when btrim(coalesce(p_phone, '')) ~ '^05[0-9]{8}$' then p_phone end;
  if em is null and ph is null then return true; end if;
  delete from public.elig_tries where at < now() - interval '1 day';
  if ip is not null then
    select count(*) into n from public.elig_tries where ip_hash = ip and at > now() - interval '1 hour';
    if n >= 30 then return true; end if;                       -- the registration itself is still checked on the server
  end if;
  select count(*) into n from public.elig_tries where at > now() - interval '10 minutes';
  if n >= 600 then return true; end if;
  insert into public.elig_tries (ip_hash) values (ip);
  return not public.person_hit(em, ph);
exception when others then return true;
end $function$;

-- ============ 6. the Technical Delegate: archive, files to remove, restore ============
create or replace function public.person_arch_list() returns jsonb
language plpgsql stable security definer set search_path = public as $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('kind', a.kind, 'id', a.id, 'skill', a.skill, 'section', a.section, 'reason', a.reason, 'src', a.src,
                                                       'at', a.deleted_at, 'data', a.data, 'parts', a.parts) order by a.deleted_at desc) from public.person_archive a), '[]'::jsonb);
end $function$;

create or replace function public.person_purge_due(p_cap int default 50) returns jsonb
language plpgsql volatile security definer set search_path = public as $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  update public.person_archive a set files_purged_at = now()
   where a.files_purged_at is null and not exists (select 1 from jsonb_array_elements(a.files) x join storage.objects o on o.bucket_id = x->>'b' and o.name = x->>'p');
  return coalesce((select jsonb_agg(jsonb_build_object('b', q.b, 'p', q.p)) from (
    select distinct x->>'b' as b, x->>'p' as p from public.person_archive a, jsonb_array_elements(a.files) x
     where a.files_purged_at is null and exists (select 1 from storage.objects o where o.bucket_id = x->>'b' and o.name = x->>'p')
     limit greatest(1, least(coalesce(p_cap, 50), 200))) q), '[]'::jsonb);
end $function$;

create or replace function public.person_purge_done(p_files jsonb) returns int
language plpgsql volatile security definer set search_path = public as $function$
declare n int := 0;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  insert into public.comp_purge_log (cid, path, how)
  select a.id, x->>'p', 'session' from public.person_archive a, jsonb_array_elements(a.files) x
   where jsonb_typeof(p_files) = 'array' and p_files @> jsonb_build_array(jsonb_build_object('b', x->>'b', 'p', x->>'p'))
     and not exists (select 1 from storage.objects o where o.bucket_id = x->>'b' and o.name = x->>'p');
  get diagnostics n = row_count;
  update public.person_archive a set files_purged_at = now()
   where a.files_purged_at is null and not exists (select 1 from jsonb_array_elements(a.files) x join storage.objects o on o.bucket_id = x->>'b' and o.name = x->>'p');
  return n;
end $function$;

create or replace function public.person_restore(p_kind text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = public as $function$
declare a public.person_archive; v_col text; d jsonb; em text; f jsonb;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  select * into a from public.person_archive x where x.kind = p_kind and x.id = p_id;
  if a.id is null then return jsonb_build_object('error', 'not_found'); end if;
  v_col := case when p_kind = 'expert' then 'experts' else 'competitors' end;
  if exists (select 1 from public.docs x where x.col = v_col and x.id = p_id) then return jsonb_build_object('error', 'exists'); end if;
  em := public.arch_email_n(a.data->>'email');
  if em is not null and exists (select 1 from public.docs x where x.col = v_col and public.arch_email_n(x.data->>'email') = em) then
    return jsonb_build_object('error', 'email_used');
  end if;
  if p_kind = 'expert' then
    d := a.data || '{"status":"nominated"}'::jsonb;
  else
    d := (a.data - 'exAt' - 'exStage' - 'exReason') || '{"stage":"eligibility","status":"active"}'::jsonb;
  end if;
  perform set_config('ss.person_restore', v_col || ':' || p_id, true);
  insert into public.docs (col, id, data) values (v_col, p_id, d);
  perform set_config('ss.person_restore', '', true);
  if p_kind = 'competitor' then
    for f in select x from jsonb_array_elements(a.flows) x where x->>'id' = 'cprof__' || p_id loop
      insert into public.docs (col, id, data) values ('flow', f->>'id', f->'data') on conflict (col, id) do nothing;
    end loop;
    -- the old account comes back linked to the record
    update public.profiles pr set cid = p_id, updated_at = now()
     where pr.role = 'competitor' and pr.cid is null and em is not null and public.arch_email_n(pr.email) = em;
    for f in select to_jsonb(pr.id) from public.profiles pr where pr.role = 'competitor' and pr.cid = p_id loop
      update public.profiles set active = true, off_at = null, off_swept = false, updated_at = now() where id = (f #>> '{}')::uuid;
      begin execute 'update auth.users set banned_until = null where id = $1' using (f #>> '{}')::uuid; exception when others then null; end;
    end loop;
  else
    for f in select to_jsonb(pr.id) from public.profiles pr where pr.role in ('expert', 'assoc') and em is not null and public.arch_email_n(pr.email) = em loop
      update public.profiles set active = true, off_at = null, updated_at = now() where id = (f #>> '{}')::uuid;
      begin execute 'update auth.users set banned_until = null where id = $1' using (f #>> '{}')::uuid; exception when others then null; end;
    end loop;
  end if;
  delete from public.person_archive x where x.kind = p_kind and x.id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

-- ============ 7. exclusion: day 30 deletes through the same path ============
create or replace function public.comp_off_sweep() returns int
language plpgsql volatile security definer set search_path = public as $function$
declare r record; n int := 0; d jsonb;
begin
  for r in select id, cid from public.profiles where role = 'competitor' and off_at is not null and off_at <= now() and not off_swept loop
    select x.data into d from public.docs x where x.col = 'competitors' and x.id = r.cid;
    if d is not null and coalesce(d->>'status', '') in ('excluded', 'ineligible') then
      perform public.person_del_core('competitors', r.cid, coalesce(nullif(btrim(d->>'exReason'), ''), '—'), 'exclusion');
    end if;
    perform public.comp_off_apply(r.id); n := n + 1;
  end loop;
  -- round 54: excluded competitors without an account too (day 30 counted from exAt, as for accounts)
  for r in select d.id, d.data from public.docs d
            where d.col = 'competitors' and coalesce(d.data->>'status', '') in ('excluded', 'ineligible') and coalesce(d.data->>'exAt', '') <> ''
              and public.comp_off_calc(d.id) <= now()
              and public.comp_off_calc(d.id) > (select m.at from public.person_arch_meta m where m.k = 'r54') loop
    if public.person_del_core('competitors', r.id, coalesce(nullif(btrim(r.data->>'exReason'), ''), '—'), 'exclusion') then n := n + 1; end if;
  end loop;
  -- files still present for accounts already switched off (the Storage API works asynchronously): try again
  for r in select distinct p.cid from public.profiles p where p.role = 'competitor' and p.off_swept and p.cid is not null
             and exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name like 'c/' || p.cid || '/acad/%') loop
    perform public.comp_files_purge(r.cid);
  end loop;
  return n;
end $function$;

-- ============ 8. people deleted before this round: preview first, apply after the owner's approval ============
create or replace function public.person_arch_candidates() returns table (kind text, id text, source text, data jsonb)
language sql stable security definer set search_path = public as $function$
  with gone as (
    select 'competitor'::text as kind, x as id from (
      select l.doc_id as x from public.docs_log l where l.op = 'DELETE' and l.col = 'competitors'
      union select pr.cid from public.profiles pr where pr.role = 'competitor' and pr.cid is not null
      union select substr(f.id, 8) from public.docs f where f.col = 'flow' and f.id like 'cprof\_\_%'
      union select e->>'id' from public.docs_snap s, jsonb_array_elements(s.payload->'docs') e where e->>'col' = 'competitors') c
     where not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = c.x)
    union
    select 'expert', x from (
      select l.doc_id as x from public.docs_log l where l.op = 'DELETE' and l.col = 'experts'
      union select e->>'id' from public.docs_snap s, jsonb_array_elements(s.payload->'docs') e where e->>'col' = 'experts') c
     where not exists (select 1 from public.docs d where d.col = 'experts' and d.id = c.x))
  select g.kind, g.id, 'deleted',
         coalesce((select e->'data' from public.docs_snap s, jsonb_array_elements(s.payload->'docs') e
                    where e->>'col' = case when g.kind = 'expert' then 'experts' else 'competitors' end and e->>'id' = g.id order by s.day desc limit 1), '{}'::jsonb)
         -- passport image / CV left behind by deletions before this round: from the snapshots of his profile page and the purge log
         || case when g.kind = 'competitor' then jsonb_build_object(
              'ppSnap', coalesce((select jsonb_agg(v.value) from public.docs_snap s, jsonb_array_elements(s.payload->'docs') e, jsonb_each(case when jsonb_typeof(e->'data') = 'object' then e->'data' else '{}'::jsonb end) v
                                   where e->>'col' = 'flow' and e->>'id' = 'cprof__' || g.id and (v.key like 'pp%' or v.key like 'cv%')), '[]'::jsonb),
              'ppLog', coalesce((select jsonb_agg(jsonb_build_object('path', l.path)) from public.comp_purge_log l where l.cid = g.id and l.how in ('no-key', 'api-error')), '[]'::jsonb))
            else '{}'::jsonb end
         || case when g.kind = 'competitor' then coalesce((select jsonb_strip_nulls(jsonb_build_object('nameAr', coalesce(nullif(f.data->>'nameAr', ''), pr.name), 'email', pr.email, 'phone', coalesce(nullif(f.data->>'phone', ''), pr.phone)))
                    from (select 1) z left join public.profiles pr on pr.role = 'competitor' and pr.cid = g.id
                    left join public.docs f on f.col = 'flow' and f.id = 'cprof__' || g.id limit 1), '{}'::jsonb) else '{}'::jsonb end
    from gone g
   where g.id ~ '^[A-Za-z0-9_.-]{1,60}$' and not exists (select 1 from public.person_archive a where a.kind = g.kind and a.id = g.id)
  union all
  -- excluded competitors whose 30 days already ended (account switched off, record still kept)
  select 'competitor', d.id, 'exclusion', d.data from public.docs d
   where d.col = 'competitors' and coalesce(d.data->>'status', '') in ('excluded', 'ineligible')
     and (exists (select 1 from public.profiles pr where pr.role = 'competitor' and pr.cid = d.id and pr.off_swept)
          or (coalesce(d.data->>'exAt', '') <> '' and public.comp_off_calc(d.id) <= (select m.at from public.person_arch_meta m where m.k = 'r54')
              and not exists (select 1 from public.profiles pr where pr.role = 'competitor' and pr.cid = d.id)))
$function$;

create or replace function public.person_arch_preview() returns table (kind text, id text, name text, skill text, section text, blocked boolean, source text, contact boolean)
language sql stable security definer set search_path = public as $function$
  select c.kind, c.id, coalesce(nullif(c.data->>'nameAr', ''), c.data->>'nameEn'), c.data->>'skill', s.sec, s.sec in ('expert', 'intl'), c.source,
         public.arch_email_n(c.data->>'email') is not null or public.arch_phone_n(c.data->>'phone') is not null
    from public.person_arch_candidates() c, lateral (select public.person_section(c.kind, c.id, c.data) as sec) s
   order by c.kind desc, s.sec, c.id
$function$;

-- p_ids: the ids the owner approved ('kind:id'); null = every candidate
create or replace function public.person_arch_apply(p_ids text[] default null) returns int
language plpgsql volatile security definer set search_path = public as $function$
declare c record; n int := 0; fl text[]; reason text;
begin
  for c in select * from public.person_arch_candidates() x where p_ids is null or (x.kind || ':' || x.id) = any(p_ids) loop
    if c.source = 'exclusion' then
      if public.person_del_core('competitors', c.id, coalesce(nullif(btrim(c.data->>'exReason'), ''), '—'), 'exclusion') then n := n + 1; end if;
      continue;
    end if;
    reason := '—';
    perform public.person_arch_put(c.kind, c.id, c.data, reason, 'delete');
    select coalesce(array_agg(f->>'id'), '{}') into fl from public.person_archive a, jsonb_array_elements(a.flows) f where a.kind = c.kind and a.id = c.id;
    delete from public.docs where col = 'flow' and id = any(fl);
    perform public.person_accounts_off(c.kind, c.id, c.data->>'email');
    perform public.person_snap_scrub(case when c.kind = 'expert' then 'experts' else 'competitors' end, c.id, fl);
    perform public.person_files_rm(c.kind, c.id);
    n := n + 1;
  end loop;
  return n;
end $function$;

-- ============ 9. grants ============
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
    ('person_flows', 'person_section', 'person_parts', 'person_files', 'person_snap_scrub', 'person_files_rm', 'person_accounts_off', 'person_arch_put',
     'person_del_core', 'person_hit', 'person_guard', 'comp_off_sweep', 'person_arch_candidates', 'person_arch_preview', 'person_arch_apply') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
    ('person_del', 'person_arch_list', 'person_purge_due', 'person_purge_done', 'person_restore') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke all on function public.reg_elig_ok(text, text) from public;
grant execute on function public.reg_elig_ok(text, text) to anon, authenticated;

-- ============ proof ============
select
  (select relrowsecurity from pg_class where oid = 'public.person_archive'::regclass)
    and not has_table_privilege('anon', 'public.person_archive', 'select') and not has_table_privilege('authenticated', 'public.person_archive', 'select') as r54_archive_private,
  exists (select 1 from pg_trigger where tgname = 'docs_aperson_guard_t' and not tgisinternal) as r54_guard_trigger,
  (select prosrc like '%ss.person_del%' and prosrc like '%not eligible to register%' and prosrc like '%archived record%' from pg_proc where proname = 'person_guard') as r54_guard_rules,
  (select prosrc like '%a.blocked%' and prosrc like '%emails%' and prosrc like '%phones%' and prosrc not like '%name%' from pg_proc where proname = 'person_hit') as r54_block_email_or_mobile,
  (select prosrc like '%is_admin()%' and prosrc like '%reason%' from pg_proc where proname = 'person_del')
    and (select prosrc like '%is_admin()%' from pg_proc where proname = 'person_restore')
    and (select prosrc like '%is_admin()%' from pg_proc where proname = 'person_arch_list')
    and (select prosrc like '%is_admin()%' from pg_proc where proname = 'person_purge_due')
    and (select prosrc like '%is_admin()%' from pg_proc where proname = 'person_purge_done') as r54_td_only,
  (select prosrc like '%person_del_core%' and prosrc like '%exReason%' and prosrc like '%exclusion%' and prosrc like '%person_arch_meta%' from pg_proc where proname = 'comp_off_sweep')
    and exists (select 1 from public.person_arch_meta where k = 'r54') as r54_exclusion_day30,
  public.arch_phone_n('+966 50 123 4567') = '501234567' and public.arch_phone_n('0501234567') = '501234567' and public.arch_phone_n('00966501234567') = '501234567'
    and public.arch_phone_n('٠٥٠١٢٣٤٥٦٧') = '501234567' and public.arch_phone_n('12345') is null and public.arch_email_n(' A@B.Com ') = 'a@b.com' as r54_normalize,
  has_function_privilege('anon', 'public.reg_elig_ok(text,text)', 'execute')
    and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
         ('person_flows', 'person_section', 'person_parts', 'person_files', 'person_snap_scrub', 'person_files_rm', 'person_accounts_off', 'person_arch_put',
          'person_del_core', 'person_hit', 'person_guard', 'person_arch_candidates', 'person_arch_preview', 'person_arch_apply', 'arch_strip', 'arch_keep')
         and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
    and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('person_del', 'person_arch_list', 'person_purge_due', 'person_purge_done', 'person_restore')
         and has_function_privilege('anon', p.oid, 'execute')) as r54_grants,
  not exists (select 1 from public.person_archive a, jsonb_object_keys(a.data) k where k like 'pp%' or k like 'mgr%' or k like 'team%')
    and not exists (select 1 from public.person_archive a where cardinality(public.arch_refs(a.data)) > 0 or cardinality(public.arch_refs(a.flows)) > 0) as r54_archive_minimal,
  not exists (select 1 from public.person_archive a where exists (select 1 from public.docs d where d.col = case when a.kind = 'expert' then 'experts' else 'competitors' end and d.id = a.id)) as r54_archive_only_deleted;
