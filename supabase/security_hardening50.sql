-- Round 50 (batch B–G, approved by the owner on 12 Dec 2026). Apply after security_hardening49.sql. Idempotent: safe to run again.
-- Server side of: B1 exclusion date, B2 excluded competitor sees only the apology, B3 clean profile for a new expert,
-- B4 expert access follows the record / one approved expert per skill, B5 skill of training lists and general tasks,
-- C1 excluded/deleted main competitor leaves a list in preparation, C2 a selected competitor sees his selection,
-- C3 competitor account skill follows the record, C5 readiness computed on the server only, C6 marking discipline,
-- F1 version-checked saves, F3 daily snapshot, F4 audit written by the server, F5 leftover backup table.
-- Not changed (owner decisions): screen grants and the data they expose, consent, privacy link, score formulas and
-- their scaling, birth-year rule, juniors 14–16, hosting.

-- ============ helpers ============
-- an excluded / ineligible competitor (still signed in during the 30 days)
create or replace function public.my_out() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'competitor' and public.comp_lvl(public.my_cid()) = 'out', false) $$;
revoke all on function public.my_out() from public, anon;
grant execute on function public.my_out() to authenticated;

-- the expert records that carry this account's e-mail
create or replace function public.my_expert_ids() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(d.id), '{}') from public.docs d, public.profiles p
   where p.id = auth.uid() and d.col = 'experts' and coalesce(p.email, '') <> '' and lower(d.data->>'email') = lower(p.email) $$;
revoke all on function public.my_expert_ids() from public, anon;
grant execute on function public.my_expert_ids() to authenticated;

-- ============ B1. exclusion date set once ============
-- When a competitor becomes excluded / ineligible without a date, the server sets exAt (Riyadh day) and exStage once;
-- an existing exAt of an excluded record is never moved by later edits.
create or replace function public.comp_exat() returns trigger
language plpgsql security definer set search_path = public as $$
declare o_out boolean; n_out boolean;
begin
  if new.col <> 'competitors' then return new; end if;
  n_out := coalesce(new.data->>'status', '') in ('excluded', 'ineligible');
  if not n_out then return new; end if;
  o_out := tg_op = 'UPDATE' and coalesce(old.data->>'status', '') in ('excluded', 'ineligible');
  if o_out and coalesce(old.data->>'exAt', '') <> '' then
    new.data := jsonb_set(new.data, '{exAt}', old.data->'exAt');
    if coalesce(new.data->>'exStage', '') = '' and coalesce(old.data->>'exStage', '') <> '' then new.data := jsonb_set(new.data, '{exStage}', old.data->'exStage'); end if;
  elsif coalesce(new.data->>'exAt', '') = '' then
    new.data := new.data || jsonb_build_object('exAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'));
  end if;
  if coalesce(new.data->>'exStage', '') = '' then
    new.data := new.data || jsonb_build_object('exStage', coalesce(nullif(case when tg_op = 'UPDATE' then old.data->>'stage' end, ''), nullif(new.data->>'stage', ''), 'eligibility'));
  end if;
  return new;
end $$;
drop trigger if exists docs_zx_exat_t on public.docs;
create trigger docs_zx_exat_t before insert or update on public.docs for each row execute function public.comp_exat();
-- records excluded earlier without a date get today's date once (their clock starts now, it no longer restarts)
update public.docs set data = data || jsonb_build_object('exAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'))
 where col = 'competitors' and coalesce(data->>'status', '') in ('excluded', 'ineligible') and coalesce(data->>'exAt', '') = '';

-- ============ B2. an excluded competitor reads only his own record (the apology screen) ============
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated using (
  public.my_role() = 'competitor' and (
    (col = 'competitors' and id = public.my_cid())
    or (not public.my_out() and (
         (col = 'flow' and cid = public.my_cid())
      or (col = 'flow' and cid is null and skill is null and id = any (array['reg','events','hosts','trset','spset','tpl_cv']))
      or (col = 'flow' and cid is null and skill = any (public.my_skills()) and split_part(id, '__', 1) = any (array['ann','train','sp','wsk','ws','xfl']))
      or (col = 'flow' and split_part(id, '__', 1) = 'fread')
      or (col = 'flow' and split_part(id, '__', 1) = any (array['kt','prt']) and skill = any (public.my_skills())
          and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))))));
drop policy if exists docs_comp_update on public.docs;
create policy docs_comp_update on public.docs for update to authenticated
  using (public.my_role() = 'competitor' and not public.my_out() and ((col = 'competitors' and id = public.my_cid()) or (col = 'flow' and cid = public.my_cid()) or (col = 'flow' and split_part(id, '__', 1) = 'fread')))
  with check (public.my_role() = 'competitor' and not public.my_out() and ((col = 'competitors' and id = public.my_cid()) or (col = 'flow' and cid = public.my_cid()) or (col = 'flow' and split_part(id, '__', 1) = 'fread')));
drop policy if exists docs_comp_write on public.docs;
create policy docs_comp_write on public.docs for insert to authenticated
  with check (public.my_role() = 'competitor' and not public.my_out() and ((col = 'flow' and cid = public.my_cid()) or (col = 'flow' and split_part(id, '__', 1) = 'fread')));
-- files: no upload and no download for an excluded competitor
drop policy if exists files_comp_out_ins on storage.objects;
create policy files_comp_out_ins on storage.objects as restrictive for insert to authenticated with check (not public.my_out());
drop policy if exists files_comp_out_sel on storage.objects;
create policy files_comp_out_sel on storage.objects as restrictive for select to authenticated using (not public.my_out());
-- found while testing (round 45 rule): a competitor's ordinary upload (c/<folder>/<file>, e.g. the practical-test solution or the passport
-- image) was refused because the «academy folder» test evaluated to NULL for paths with two segments; same rule, NULL-safe
drop policy if exists files_upload_acad_own on storage.objects;
create policy files_upload_acad_own on storage.objects as restrictive for insert to authenticated
  with check (not (bucket_id = 'files' and coalesce((storage.foldername(name))[1], '') = 'c' and coalesce((storage.foldername(name))[3], '') = 'acad')
              or (public.my_role() = 'competitor' and (storage.foldername(name))[2] = public.my_cid() and public.my_lvl() = 'final'));
-- the competitor's own reduced copies
create or replace function public.my_docs()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'data',
           jsonb_build_object('comp', d.data->'comp', 'from', d.data->'from', 'days', d.data->'days', 'hours', d.data->'hours', 'status', d.data->'status')
           || case when d.data->>'status' = 'approved'
                   then jsonb_build_object('scheme', coalesce(d.data->'scheme', '[]'::jsonb),
                                           'marks', jsonb_strip_nulls(jsonb_build_object(public.my_cid(), d.data->'marks'->public.my_cid())))
                   else '{}'::jsonb end)), '[]'::jsonb)
  from public.docs d
  where public.my_role() = 'competitor' and public.my_cid() is not null and not public.my_out()   -- round 50
    and d.col = 'flow' and split_part(d.id,'__',1) = 'fin' and d.skill = any(public.my_skills())
$function$;
create or replace function public.my_files()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(f), '[]'::jsonb)
  from public.docs d, jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) f
  where d.col = 'flow' and d.id = 'files' and not public.my_out()   -- round 50
    and case public.my_role()
          when 'admin' then true when 'od' then true
          when 'expert' then coalesce(f->'aud'->>'exp', '') = 'true'
          when 'competitor' then coalesce(f->'aud'->>'comp', '') = 'true'
          else false end
    and (public.my_role() in ('admin','od')
         or f->'skills' = '"all"'::jsonb
         or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(f->'skills') = 'array' then f->'skills' else '[]'::jsonb end) s
                    where s = any(public.my_skills())))
    and (public.my_role() in ('admin','od') or coalesce(f->>'exp','') = ''
         or f->>'exp' >= to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'))
$function$;

-- ============ C2. part_mine: the expert's share, and a competitor's own selection (approved lists he is in) ============
create or replace function public.part_mine()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare sk text[]; c text;
begin
  if coalesce(public.my_role(), '') = 'competitor' then
    c := public.my_cid();
    if c is null or public.my_out() then return '[]'::jsonb; end if;
    -- only the lists approved by both delegates, only the skill keys where he is a main competitor, only his own id
    return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_build_object(
        'td', jsonb_build_object('at', d.data->'td'->'at'), 'od', jsonb_build_object('at', d.data->'od'->'at'),
        'skills', (select jsonb_object_agg(e.key, jsonb_build_object('sel', jsonb_build_array(c)))
                     from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                    where jsonb_typeof(e.value->'sel') = 'array' and e.value->'sel' ? c))))
      from public.docs d where d.col = 'flow' and d.id like 'part\_\_%'
        and jsonb_typeof(d.data->'td') = 'object' and jsonb_typeof(d.data->'od') = 'object' and jsonb_typeof(d.data->'skills') = 'object'
        and exists (select 1 from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                     where jsonb_typeof(e.value->'sel') = 'array' and e.value->'sel' ? c)), '[]'::jsonb);
  end if;
  if coalesce(public.my_role(), '') <> 'expert' then return '[]'::jsonb; end if;
  sk := coalesce(public.my_skills(), '{}');
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'data', jsonb_build_object(
      'td', d.data->'td', 'od', d.data->'od',
      'skills', coalesce((select jsonb_object_agg(e.key, e.value - 'manual') from jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
                          where regexp_replace(e.key, 'J$', '') = any(sk)), '{}'::jsonb))))
    from public.docs d where d.col = 'flow' and d.id like 'part\_\_%'), '[]'::jsonb);
end $function$;

-- ============ B3. profile_sync: the previous expert's details stay with him ============
CREATE OR REPLACE FUNCTION public.profile_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pre text; k text; v text; patch jsonb := '{}'::jsonb; tid text; em text; n int; handed boolean := false;
begin
  if new.col <> 'flow' then return null; end if;
  if coalesce(current_setting('ss.mirror', true), '') = '1' then return null; end if;
  pre := split_part(new.id, '__', 1);
  if pre not in ('cprof', 'xprof') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  -- round 50: when the profile changes hands (another e-mail), only what was written for the new expert reaches the record
  handed := tg_op = 'UPDATE' and lower(trim(coalesce(new.data->>'email', ''))) is distinct from lower(trim(coalesce(old.data->>'email', '')));
  foreach k in array array['nameAr', 'nameEn', 'phone'] loop
    if handed and (new.data->k) is not distinct from (old.data->k) then continue; end if;
    v := trim(coalesce(new.data->>k, ''));
    if v <> '' and v !~ '[<>]' and length(v) <= 120 and (k <> 'phone' or v ~ '^05[0-9]{8}$') then patch := patch || jsonb_build_object(k, v); end if;
  end loop;
  v := trim(coalesce(new.data->>(case when pre = 'cprof' then 'edu' else 'org' end), ''));
  if handed and (new.data->(case when pre = 'cprof' then 'edu' else 'org' end)) is not distinct from (old.data->(case when pre = 'cprof' then 'edu' else 'org' end)) then v := ''; end if;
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
    -- round 47: the copy reaches the record only when it is his: same e-mail, no e-mail on the record, or written by the record's own expert
    if tid is not null and not exists (select 1 from public.docs d where d.col = 'experts' and d.id = tid
         and (coalesce(trim(d.data->>'email'), '') = '' or lower(trim(d.data->>'email')) = lower(trim(coalesce(new.data->>'email', ''))) or lower(trim(d.data->>'email')) = coalesce(em, ''))) then
      tid := null;
    end if;
  end if;
  if tid is null then return null; end if;

  perform set_config('ss.sync', '1', true);
  update public.docs d set data = d.data || patch
    where d.col = (case when pre = 'cprof' then 'competitors' else 'experts' end) and d.id = tid and not (d.data @> patch);
  perform set_config('ss.sync', '', true);
  return null;
end $function$;


-- ============ B4. expert access follows the expert record; one approved expert per skill ============
CREATE OR REPLACE FUNCTION public.expert_acc_sync(p_n text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare up int := 0; dn int := 0; k int;
begin
  update public.profiles p set role = 'expert', skills = (select array_agg(distinct x) from unnest(coalesce(p.skills, '{}') || array[p_n]) x)
    where p.role in ('expert', 'assoc') and not (p_n = any(coalesce(p.skills, '{}')) and p.role = 'expert')
      and exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and d.data->>'status' = 'approved' and lower(d.data->>'email') = lower(p.email));
  get diagnostics up = row_count;
  update public.profiles p set skills = array_remove(coalesce(p.skills, '{}'), p_n)
    where p.role = 'expert' and p_n = any(coalesce(p.skills, '{}'))
      -- only an account whose own record in this skill is no longer approved; an account with no record is left alone
      and exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and lower(d.data->>'email') = lower(p.email))
      and not exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = p_n and d.data->>'status' = 'approved' and lower(d.data->>'email') = lower(p.email));
  get diagnostics dn = row_count;
  update public.profiles p set role = 'assoc', skills = '{}'
    where p.role = 'expert' and coalesce(array_length(p.skills, 1), 0) = 0
      and exists (select 1 from public.docs d where d.col = 'experts' and lower(d.data->>'email') = lower(p.email) and coalesce(d.data->>'status', '') not in ('approved', 'rejected', 'withdrawn'));
  get diagnostics k = row_count;
  return jsonb_build_object('ok', true, 'up', up, 'down', dn, 'assoc', k);
end $function$;

revoke all on function public.expert_acc_sync(text) from public, anon, authenticated;
CREATE OR REPLACE FUNCTION public.assoc_sync(p_n text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(public.my_role(), '') <> 'admin' then return jsonb_build_object('ok', false); end if;
  return public.expert_acc_sync(p_n);
end $function$;

revoke all on function public.assoc_sync(text) from public, anon;
grant execute on function public.assoc_sync(text) to authenticated;

create or replace function public.expert_one_approved() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col = 'experts' and new.data->>'status' = 'approved' and coalesce(new.data->>'skill', '') <> ''
     and (tg_op = 'INSERT' or old.data->>'status' is distinct from 'approved' or old.data->>'skill' is distinct from new.data->>'skill')
     and exists (select 1 from public.docs d where d.col = 'experts' and d.id <> new.id and d.data->>'skill' = new.data->>'skill' and d.data->>'status' = 'approved') then
    raise exception 'one approved expert per skill';
  end if;
  return new;
end $$;
drop trigger if exists docs_zx_one_expert_t on public.docs;
create trigger docs_zx_one_expert_t before insert or update on public.docs for each row execute function public.expert_one_approved();

-- after any change of an expert record's status, skill or e-mail (or its deletion) the accounts follow at once
create or replace function public.expert_rec_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare s text; o jsonb; nw jsonb;
begin
  if coalesce(case when tg_op = 'DELETE' then old.col else new.col end, '') <> 'experts' then return null; end if;
  o := case when tg_op in ('UPDATE', 'DELETE') then old.data end; nw := case when tg_op in ('INSERT', 'UPDATE') then new.data end;
  if tg_op = 'UPDATE' and o->>'status' is not distinct from nw->>'status' and o->>'skill' is not distinct from nw->>'skill'
     and lower(coalesce(o->>'email', '')) = lower(coalesce(nw->>'email', '')) then return null; end if;
  -- the account of a record that was approved and no longer is (status changed, record deleted, e-mail or skill moved) loses that skill,
  -- unless another approved record of the same skill carries its e-mail
  if o is not null and o->>'status' = 'approved' and coalesce(o->>'skill', '') <> '' and coalesce(o->>'email', '') <> '' then
    update public.profiles p set skills = array_remove(coalesce(p.skills, '{}'), o->>'skill'), updated_at = now()
     where p.role = 'expert' and (o->>'skill') = any(coalesce(p.skills, '{}')) and lower(p.email) = lower(o->>'email')
       and not exists (select 1 from public.docs d where d.col = 'experts' and d.data->>'skill' = o->>'skill' and d.data->>'status' = 'approved'
                         and lower(d.data->>'email') = lower(p.email));
  end if;
  for s in select distinct x from unnest(array[o->>'skill', nw->>'skill']) x where coalesce(x, '') <> '' loop
    perform public.expert_acc_sync(s);
  end loop;
  return null;
end $$;
drop trigger if exists docs_zy_expert_sync_t on public.docs;
create trigger docs_zy_expert_sync_t after insert or update or delete on public.docs for each row execute function public.expert_rec_sync();

-- ============ B5. training lists carry their skill; general tasks only for the expert they are assigned to ============
CREATE OR REPLACE FUNCTION public.docs_derive()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role','raw'];
  keep jsonb; who jsonb; ip text; api boolean; untrusted boolean; n int; ex boolean := false; t jsonb; mins numeric; started timestamptz; fp text;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  seg := string_to_array(new.id, '__'); pre := seg[1];
  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  -- round 49: the read-only accounts (viewer / assoc) are treated as visitors for competitor and expert records
  untrusted := api and (r is null or r = 'competitor' or (r in ('viewer', 'assoc') and new.col in ('competitors', 'experts')));

  -- round 10: document ids are plain tokens for every caller except the administrator / delegate (table constraint covers them)
  if api and coalesce(r, '') not in ('admin', 'od') and new.id !~ '^[A-Za-z0-9_.|:-]{1,160}$' then raise exception 'bad id'; end if;
  if api and new.col in ('competitors', 'experts') and coalesce(new.data->>'skill', '') !~ '^[A-Za-z0-9]{0,8}$' then raise exception 'bad skill'; end if;
  if untrusted then
    if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
    if length(new.data::text) > (case when r is null then 32768 else 262144 end) then raise exception 'too large'; end if;
    new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;      -- no markup from the public
    -- a CV link is only ever a file uploaded through the site
    if new.col = 'competitors' and new.data ? 'cvUrl' and coalesce(new.data->>'cvUrl', '') !~ '^#sbfile:[A-Za-z0-9_./-]{1,200}$' then
      new.data := new.data - 'cvUrl' - 'cvId' - 'cvName';
    end if;
  end if;

  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre = 'exreq' then
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut','xfl','xfd','trlist') then new.skill := seg[2];   -- round 50: trlist
    end if;
    if pre = 'kt' and jsonb_typeof(new.data->'questions') = 'array' then
      new.data := jsonb_set(new.data, '{questions}', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(new.data->'questions') q), '[]'::jsonb));
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  -- public registration flood limit
  if api and r is null and tg_op = 'INSERT' and new.col in ('competitors','experts') then
    delete from public.reg_tries where at < now() - interval '1 day';
    ip := public.req_ip();
    if ip is not null then
      select count(*) into n from public.reg_tries where ip_hash = ip and at > now() - interval '10 minutes';
      if n >= 30 then raise exception 'too many registrations, try later'; end if;
    end if;
    select count(*) into n from public.reg_tries where at > now() - interval '10 minutes';
    if n >= (case when ip is null then 1000 else 6000 end) then raise exception 'too many registrations, try later'; end if;
    insert into public.reg_tries(ip_hash) values (ip);
  end if;

  -- round 49: once the practical cut of the skill is approved, the competitor's submission is closed
  if api and r = 'competitor' and new.col = 'flow' and pre = 'prs'
     and exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'cut__' || seg[2] || '__practical' and d.data->>'status' = 'approved') then
    raise exception 'locked';
  end if;

  -- an upsert first passes here as INSERT even when the row exists; the UPDATE pass then applies the rules
  if tg_op = 'INSERT' and r = 'competitor' and new.col = 'flow' and pre in ('kta','prs') then
    ex := exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id);
  end if;
  if ex then
    null;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'kta' then
    -- knowledge test attempt: server clock, one attempt, locked after submit or when time is up
    select d.data into t from public.docs d where d.col = 'flow' and d.id = 'kt__' || seg[2];
    mins := coalesce(nullif(t->>'minutes','')::numeric, 60);
    if tg_op = 'INSERT' then
      if t is null or t->>'status' <> 'published' or not public.win_open(t->>'from', t->>'to') then raise exception 'test not available'; end if;
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso(), 'choices', '{}'::jsonb, 'done', false);
    elsif coalesce((old.data->>'done')::boolean, false) then
      new.data := old.data;
    else
      started := (old.data->>'startedAt')::timestamptz;
      if now() > started + (mins * interval '1 minute') + interval '2 minutes' or t->>'status' <> 'published' then
        new.data := old.data || jsonb_build_object('done', true, 'at', public.now_iso());
      elsif coalesce((new.data->>'done')::boolean, false) then
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end, 'done', true, 'at', public.now_iso());
      else
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end);
      end if;
    end if;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'prs' then
    -- practical test submission: server clock for start and hand-in; nothing else is the competitor's to set
    if tg_op = 'INSERT' then
      -- round 49: the test must be published and inside its window
      select d.data into t from public.docs d where d.col = 'flow' and d.id = 'prt__' || seg[2];
      if t is null or t->>'status' <> 'published' or not public.win_open(t->>'from', t->>'to') then raise exception 'test not available'; end if;
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso());
    else
      keep := old.data;
      if not (old.data ? 'startedAt') then keep := keep || jsonb_build_object('startedAt', public.now_iso()); end if;
      if new.data ? 'file' and (new.data->'file') is distinct from (old.data->'file') then
        -- round 49: a new file only while his own exam link is open, and only a file under that link's folder
        fp := coalesce(new.data->'file'->>'path', '');
        -- (a) his own exam link while it is open, file under that link's folder; or
        -- (b) the portal upload: test published and inside its window, started, file uploaded by this account under c/
        select d.data into t from public.docs d where d.col = 'flow' and d.id = 'prt__' || seg[2];
        if fp = '' or fp like '%..%' or seg[3] is distinct from public.my_cid() or not (
             exists (select 1 from public.exam_links l
               where l.kind = 'pr' and l.cid = seg[3] and l.n = seg[2]
                 and fp like 'exam/' || l.tok_hash || '/%' and public.exam_upload_ok(l.tok_hash))
          or (fp like 'c/%' and t is not null and t->>'status' = 'published' and public.win_open(t->>'from', t->>'to')
              and old.data ? 'startedAt'
              and exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name = fp and o.owner = auth.uid()))) then
          raise exception 'submission closed';
        end if;
        keep := keep || jsonb_build_object('file', new.data->'file', 'at', public.now_iso());
      end if;
      new.data := keep;
    end if;
  elsif r = 'competitor' and tg_op = 'UPDATE' then
    select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
    new.data := (new.data - prot) || keep;
  elsif untrusted then
    if new.col in ('competitors', 'experts') then
      keep := case when new.data ? 'skill' then jsonb_build_object('skill', new.data->'skill') else '{}'::jsonb end;
      new.data := (new.data - prot) - array['exAt','exReason','exStage','res'] || keep;
      if new.col = 'competitors' then new.data := new.data || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif tg_op = 'INSERT' then
      new.data := new.data - prot;
    end if;
  end if;
  -- round 10: the skill column of a competitor record always follows the (protected) value inside the record
  if new.col = 'competitors' then new.skill := new.data->>'skill'; end if;
  -- round 10: read confirmations: an expert / competitor adds only his own mark and cannot remove anyone's
  if api and r in ('expert', 'competitor') and new.col = 'flow' and pre = 'fread' then
    select coalesce(x.data->'who', '{}'::jsonb) into who from public.docs x where x.col = 'flow' and x.id = new.id;
    who := coalesce(who, '{}'::jsonb);
    select who || coalesce(jsonb_object_agg(k.key, to_jsonb(public.now_iso())), '{}'::jsonb) into who
    from jsonb_each(case when jsonb_typeof(new.data->'who') = 'object' then new.data->'who' else '{}'::jsonb end) k
    where not (who ? k.key)
      and ( (r = 'competitor' and k.key = 'comp:' || public.my_cid())
         or (r = 'expert' and k.key in (select 'exp:' || s from unnest(public.my_skills()) s)) );
    new.data := jsonb_build_object('who', who);
  end if;
  -- round 10: making passport data available to a competitor is the expert's decision
  if api and r = 'competitor' and new.col = 'flow' and pre = 'cpp' then raise exception 'forbidden'; end if;
  return new;
end $function$;

update public.docs set skill = split_part(id, '__', 2) where col = 'flow' and id like 'trlist\_\_%' and skill is distinct from split_part(id, '__', 2);

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated using (
  public.my_role() = 'expert'
  and col <> all (array['audit','mtasks','plans','prices','boq','natlist'])
  and ( skill = any (public.my_skills())
        -- round 50: documents without a skill only while the account still holds a skill; general tasks only when assigned to him
        or (skill is null and cardinality(public.my_skills()) > 0 and col <> 'tasks')
        or (col = 'tasks' and skill is null and cardinality(public.my_skills()) > 0 and data->>'assigneeType' = 'expert' and data->>'assignee' = any (public.my_expert_ids())) )
  and not (col = 'flow' and split_part(id, '__', 1) = any (array['roles','jrexp','part','team','files']))
  and not (col = 'experts' and coalesce(data->>'status', '') = 'inactive'));

-- F4 also: the expert no longer writes audit lines directly (the server writes them: audit_add)
create or replace function public.expert_may_write(p_col text, p_id text, p_skill text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','boq','natlist')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or (split_part(p_id,'__',1) = 'fread' and cardinality(public.my_skills()) > 0))
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              when p_col = 'natlist' then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))
              when p_col = 'boq' then (p_skill = any(public.my_skills()) and (public.prep_open(p_skill) or public.boq_assigned(p_id)))
              when p_col = 'tasks' then p_skill = any(public.my_skills())   -- round 50: no general tasks
              else (cardinality(public.my_skills()) > 0 and (p_skill is null or p_skill = any(public.my_skills()))) end
$function$;

-- ============ C1. an excluded / deleted main competitor leaves the lists still being prepared ============
create or replace function public.part_drop(p_cid text) returns int
language plpgsql security definer set search_path = public as $$
declare r record; d jsonb; s record; x jsonb; ch boolean; n int := 0; claims text;
begin
  if coalesce(p_cid, '') = '' then return 0; end if;
  for r in select id, data from public.docs where col = 'flow' and id like 'part\_\_%' and position(p_cid in data::text) > 0 loop
    if jsonb_typeof(r.data->'td') = 'object' and jsonb_typeof(r.data->'od') = 'object' then continue; end if;   -- approved lists are records
    if public.ev_ended(substr(r.id, 7)) then continue; end if;                                                   -- past competitions are records
    d := r.data; ch := false;
    for s in select key, value from jsonb_each(case when jsonb_typeof(d->'skills') = 'object' then d->'skills' else '{}'::jsonb end) loop
      x := s.value;
      if jsonb_typeof(x->'sel') = 'array' and x->'sel' ? p_cid then
        x := x || jsonb_build_object('sel', coalesce((select jsonb_agg(v) from jsonb_array_elements(x->'sel') v where v <> to_jsonb(p_cid)), '[]'::jsonb));
        if jsonb_typeof(x->'by') = 'object' then x := jsonb_set(x, '{by}', (x->'by') - p_cid); end if;
        if jsonb_typeof(x->'why') = 'object' then x := jsonb_set(x, '{why}', (x->'why') - p_cid); end if;
        ch := true;
      end if;
      if jsonb_typeof(x->'manual') = 'array' and exists (select 1 from jsonb_array_elements(x->'manual') m where m->>'cid' = p_cid and coalesce((m->>'sel')::boolean, false)) then
        x := jsonb_set(x, '{manual}', (select jsonb_agg(case when m->>'cid' = p_cid then m || '{"sel":false}'::jsonb else m end order by o) from jsonb_array_elements(x->'manual') with ordinality t(m, o)));
        ch := true;
      end if;
      d := jsonb_set(d, array['skills', s.key], x);
    end loop;
    if ch then
      -- the list changed: a partial approval is cleared, as part_pick does
      d := d || jsonb_build_object('td', null, 'od', null, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
      claims := current_setting('request.jwt.claims', true);
      perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
      update public.docs set data = d where col = 'flow' and id = r.id;
      perform set_config('request.jwt.claims', coalesce(claims, ''), true);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.part_drop(text) from public, anon, authenticated;

create or replace function public.comp_part_drop() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.col = 'competitors' then perform public.part_drop(old.id); end if;
    return null;
  end if;
  if new.col = 'competitors' and coalesce(new.data->>'status', '') in ('excluded', 'ineligible')
     and (tg_op = 'INSERT' or coalesce(old.data->>'status', '') not in ('excluded', 'ineligible')) then
    perform public.part_drop(new.id);
  end if;
  return null;
end $$;
drop trigger if exists docs_zy_part_drop_t on public.docs;
create trigger docs_zy_part_drop_t after insert or update or delete on public.docs for each row execute function public.comp_part_drop();
CREATE OR REPLACE FUNCTION public.part_pick(p_ev text, p_k text, p_cid text, p_on boolean, p_cap integer, p_why text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d jsonb; x jsonb; sel jsonb; base text := regexp_replace(coalesce(p_k, ''), 'J$', ''); cap int := greatest(1, least(coalesce(p_cap, 1), 2));
  w text := left(btrim(regexp_replace(coalesce(p_why, ''), '[<>]', '', 'g')), 500); claims text; did text := 'part__' || coalesce(p_ev, '');
begin
  if coalesce(public.my_role(), '') <> 'expert' or not (base = any(coalesce(public.my_skills(), '{}'))) then return 'forbidden'; end if;
  if coalesce(p_ev, '') !~ '^[A-Za-z0-9_-]{1,60}$' then return 'forbidden'; end if;
  select data into d from public.docs where col = 'flow' and id = did;
  if d is null then return 'none'; end if;
  x := d->'skills'->p_k;
  if x is null or coalesce((x->>'on')::boolean, false) is not true then return 'not_on'; end if;
  if jsonb_typeof(d->'td') = 'object' and jsonb_typeof(d->'od') = 'object' then return 'locked'; end if;
  if not exists (select 1 from public.docs c where c.col = 'competitors' and c.id = p_cid and c.data->>'skill' = base) then return 'forbidden'; end if;
  -- round 49: the participation and age rule
  if p_on and not public.ev_ended(p_ev) and public.part_elig(p_ev, p_k, p_cid) <> '' then return 'inelig'; end if;
  sel := coalesce((select jsonb_agg(v) from jsonb_array_elements_text(case when jsonb_typeof(x->'sel') = 'array' then x->'sel' else '[]'::jsonb end) v where v <> p_cid), '[]'::jsonb);
  if p_on then
    if (select count(*) from jsonb_array_elements_text(sel) v where public.ev_ended(p_ev) or exists (select 1 from public.docs c where c.col = 'competitors' and c.id = v and coalesce(c.data->>'status', '') not in ('excluded', 'ineligible')))   -- round 50
       + (select count(*) from jsonb_array_elements(case when jsonb_typeof(x->'manual') = 'array' then x->'manual' else '[]'::jsonb end) m where (m->>'sel')::boolean) >= cap then return 'cap'; end if;
    sel := sel || to_jsonb(p_cid);
    x := x || jsonb_build_object('by', coalesce(case when jsonb_typeof(x->'by') = 'object' then x->'by' end, '{}'::jsonb) || jsonb_build_object(p_cid, 'ex'));
    x := x || jsonb_build_object('why', (coalesce(case when jsonb_typeof(x->'why') = 'object' then x->'why' end, '{}'::jsonb) - p_cid) || case when w <> '' then jsonb_build_object(p_cid, w) else '{}'::jsonb end);
  else
    x := x || jsonb_build_object('by', coalesce(case when jsonb_typeof(x->'by') = 'object' then x->'by' end, '{}'::jsonb) - p_cid,
                                 'why', coalesce(case when jsonb_typeof(x->'why') = 'object' then x->'why' end, '{}'::jsonb) - p_cid);
  end if;
  x := x || jsonb_build_object('sel', sel);
  d := jsonb_set(d, array['skills', p_k], x) || jsonb_build_object('td', null, 'od', null, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs set data = d where col = 'flow' and id = did;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return 'ok';
end $function$;

-- lists already holding an excluded / deleted main competitor
do $$ declare r record; begin
  for r in select distinct v as cid from public.docs d, jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e,
                  jsonb_array_elements_text(case when jsonb_typeof(e.value->'sel') = 'array' then e.value->'sel' else '[]'::jsonb end) v
            where d.col = 'flow' and d.id like 'part\_\_%'
              and not exists (select 1 from public.docs c where c.col = 'competitors' and c.id = v and coalesce(c.data->>'status', '') not in ('excluded', 'ineligible')) loop
    perform public.part_drop(r.cid);
  end loop;
end $$;

-- ============ C3. a competitor account's skill follows his record ============
create or replace function public.comp_skill_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare sk text[];
begin
  if new.col <> 'competitors' then return null; end if;
  sk := case when coalesce(new.data->>'skill', '') = '' then '{}'::text[] else array[new.data->>'skill'] end;
  update public.profiles set skills = sk, updated_at = now() where role = 'competitor' and cid = new.id and coalesce(skills, '{}') is distinct from sk;
  -- his own documents take the new skill (docs_derive reads it from the record)
  if tg_op = 'UPDATE' and new.data->>'skill' is distinct from old.data->>'skill' then
    update public.docs set updated_at = now()
     where col = 'flow' and ((cid = new.id and split_part(id, '__', 1) in ('sps', 'cprof', 'cpp', 'ex', 'act')) or id = 'exreq__' || new.id);
  end if;
  return null;
end $$;
drop trigger if exists docs_zy_skill_sync_t on public.docs;
create trigger docs_zy_skill_sync_t after insert or update on public.docs for each row execute function public.comp_skill_sync();
update public.profiles p set skills = array[d.data->>'skill'], updated_at = now() from public.docs d
 where p.role = 'competitor' and d.col = 'competitors' and d.id = p.cid and coalesce(d.data->>'skill', '') <> ''
   and coalesce(p.skills, '{}') is distinct from array[d.data->>'skill'];
update public.docs f set updated_at = now() from public.docs c
 where f.col = 'flow' and c.col = 'competitors' and split_part(f.id, '__', 1) in ('sps', 'cprof', 'cpp', 'ex', 'act', 'exreq')
   and split_part(f.id, '__', 2) = c.id and f.skill is distinct from c.data->>'skill';

-- ============ C5. readiness: the server's figure (comp_ready, the academy's formula) everywhere ============
-- acad_ready stays as a cache that only the server fills; the numbers sent by a page are not used.
create or replace function public.acad_ready_refresh(p_skill text) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; r record; x jsonb;
begin
  delete from public.acad_ready a where a.skill = p_skill and not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = a.cid and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final');
  for r in select d.id from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final' loop
    x := public.comp_ready(r.id);
    insert into public.acad_ready(skill, cid, idx, cov, att, at) values (p_skill, r.id, (x->>'total')::numeric, (x->>'cov')::numeric, null, now())
      on conflict (skill, cid) do update set idx = excluded.idx, cov = excluded.cov, att = null, at = now();
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.acad_ready_refresh(text) from public, anon, authenticated;
create or replace function public.acad_ready_put(p_skill text, p_rows jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() or not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  -- round 50: the page's numbers are ignored; the cache is refreshed from the server's own calculation
  return jsonb_build_object('ok', true, 'n', public.acad_ready_refresh(p_skill));
end $function$;
create or replace function public.acad_ready_get()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare ro text := public.my_role(); sk text[];
begin
  if ro in ('admin', 'od') then sk := null;
  elsif ro = 'expert' then sk := coalesce(public.my_skills(), '{}');
  else return '[]'::jsonb; end if;
  -- round 50: computed now (comp_ready), not a stored snapshot
  return coalesce((select jsonb_agg(jsonb_build_object('skill', d.data->>'skill', 'cid', d.id, 'idx', (x->>'total')::numeric, 'cov', (x->>'cov')::numeric, 'att', null, 'at', now()))
    from public.docs d, lateral public.comp_ready(d.id) x
    where d.col = 'competitors' and (sk is null or d.data->>'skill' = any(sk)) and public.comp_lvl(d.id) = 'final' and x is not null and x->>'total' is not null), '[]'::jsonb);
end $function$;
do $$ declare s text; begin for s in select distinct skill from public.acad_ready union select distinct skill from public.acad_struct loop perform public.acad_ready_refresh(s); end loop; end $$;

-- ============ C6. marking discipline ============
-- editing an existing mark keeps the time of the first marking; a new hand-in after the mark starts a new clock
create or replace function public.acad_mark_keep() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text := split_part(new.k, '|', 1); c text := split_part(new.k, '|', 2); x text := split_part(new.k, '|', 3); sk text; st numeric;
begin
  if pre not in ('rvx', 'ptr', 'ftr') or old.v is null or new.v is null then return new; end if;
  if public.comp_num(old.v->'t') is null or public.comp_num(new.v->'t') is null or (new.v->'t') is not distinct from (old.v->'t') then return new; end if;
  if pre = 'rvx' then sk := 'rvs|' || c || '|' || x;
  elsif pre = 'ptr' then sk := 'pts|' || c || '|' || x;
  else
    sk := 'fts|' || c || '|' || coalesce((select o.e->>'id' from public.acad_files f, jsonb_array_elements(case when jsonb_typeof(f.body::jsonb->'FT') = 'array' then f.body::jsonb->'FT' else '[]'::jsonb end) with ordinality o(e, i)
                                           where f.skill = new.skill and f.name = 'PUB' and x ~ '^[0-9]+$' and o.i - 1 = x::int limit 1), '-');
  end if;
  select public.comp_num(v->'t') into st from public.acad_kv where skill = new.skill and k = sk;
  if st is null or st <= public.comp_num(old.v->'t') then
    new.v := new.v || jsonb_build_object('t', old.v->'t', 'te', new.v->'t');
  end if;
  return new;
end $$;
drop trigger if exists acad_kv_mark_keep_t on public.acad_kv;
create trigger acad_kv_mark_keep_t before update on public.acad_kv for each row execute function public.acad_mark_keep();
CREATE OR REPLACE FUNCTION public.expert_score(p_skill text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare prog numeric; mark numeric; reg numeric; att numeric; sesv numeric; now_ms numeric := extract(epoch from now()) * 1000; day_ms numeric := 86400000;
  td date := (now() at time zone 'Asia/Riyadh')::date; r record; s jsonb; w jsonb; st text;
  ok int := 0; cnt int := 0; mt numeric; held_dates date[] := '{}'; d0 date; nweeks int; nw int; exp_n int := 0; att_n int := 0;
  tw numeric := 0; tv numeric := 0; ft jsonb;
begin
  if not exists (select 1 from public.acad_struct where skill = p_skill) then return null; end if;
  if not exists (select 1 from public.docs x where x.col = 'experts' and x.data->>'skill' = p_skill and x.data->>'status' = 'approved') then return null; end if;
  -- progress: approved competitors' readiness; with none approved, the pre-final filtering results
  if exists (select 1 from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final') then
    select avg((public.comp_ready(d.id)->>'total')::numeric) into prog from public.docs d
     where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'final' and public.comp_ready(d.id)->>'total' is not null;
  else
    select avg((public.comp_score(d.id)->>'total')::numeric) into prog from public.docs d
     where d.col = 'competitors' and d.data->>'skill' = p_skill and public.comp_lvl(d.id) = 'pre' and public.comp_score(d.id)->>'total' is not null;
  end if;
  -- marking discipline: every submission with its marking record
  select body::jsonb->'FT' into ft from public.acad_files where skill = p_skill and name = 'PUB';
  for r in select k, v, split_part(k, '|', 1) pre, split_part(k, '|', 2) c, split_part(k, '|', 3) x from public.acad_kv
            where skill = p_skill and split_part(k, '|', 1) in ('rvs', 'pts', 'fts') and public.comp_num(v->'t') is not null
              -- round 50: only competitors still in the race (excluded / ineligible / deleted are not counted)
              and exists (select 1 from public.docs cc where cc.col = 'competitors' and cc.id = split_part(acad_kv.k, '|', 2)
                            and coalesce(cc.data->>'status', '') not in ('excluded', 'ineligible')) loop
    select public.comp_num(m.v->'t') into mt from public.acad_kv m where m.skill = p_skill and m.k =
      case r.pre when 'rvs' then 'rvx|' || r.c || '|' || r.x when 'pts' then 'ptr|' || r.c || '|' || r.x
        else 'ftr|' || r.c || '|' || coalesce((select (o.i - 1)::text from jsonb_array_elements(coalesce(ft, '[]'::jsonb)) with ordinality o(e, i) where o.e->>'id' = r.x), '-') end;
    if mt is not null and mt >= public.comp_num(r.v->'t') then
      cnt := cnt + 1; if mt - public.comp_num(r.v->'t') <= 5 * day_ms then ok := ok + 1; end if;
    elsif now_ms - public.comp_num(r.v->'t') > 5 * day_ms then cnt := cnt + 1;
    end if;
    mt := null;
  end loop;
  if cnt > 0 then mark := ok::numeric / cnt * 100; end if;
  -- sessions held (academy sessions ended; workshop days up to today) and attendance at them
  for r in select k, v from public.acad_kv where skill = p_skill and k like 'ses|%' loop
    if public.comp_num(r.v->'t') is null or public.comp_num(r.v->'t') + coalesce(public.comp_num(r.v->'m'), 60) * 60000 > now_ms then continue; end if;
    held_dates := held_dates || (to_timestamp(public.comp_num(r.v->'t') / 1000) at time zone 'Asia/Riyadh')::date;
    exp_n := exp_n + 1;
    if exists (select 1 from public.acad_kv a where a.skill = p_skill and a.k = 'att|' || substr(r.k, 5)) then att_n := att_n + 1; end if;
  end loop;
  foreach st in array array['intro', 'special'] loop
    select data into w from public.docs where col = 'flow' and id = 'ws__' || p_skill || '__' || st;
    if w is null or jsonb_typeof(w->'sessions') <> 'array' then continue; end if;
    for s in select * from jsonb_array_elements(w->'sessions') loop
      if coalesce(s->>'date', '') !~ '^\d{4}-\d{2}-\d{2}' or left(s->>'date', 10)::date > td then continue; end if;
      held_dates := held_dates || left(s->>'date', 10)::date;
      for r in select d.id, d.data from public.docs d where d.col = 'competitors' and d.data->>'skill' = p_skill
                 and (w->'att' ? d.id or d.data->'res' ? st or d.data->>'stage' = st) loop
        exp_n := exp_n + 1;
        if coalesce(w->'att'->r.id->>(s->>'id'), '') in ('1', 'true') then att_n := att_n + 1; end if;
      end loop;
    end loop;
  end loop;
  if array_length(held_dates, 1) > 0 then
    select greatest(td - 55, min(x)) into d0 from unnest(held_dates) x;
    nweeks := ceil((td - d0 + 1) / 7.0);
    select count(distinct (x - d0) / 7) into nw from unnest(held_dates) x where x >= d0 and x <= td;
    if nweeks > 0 then reg := least(100, nw::numeric / nweeks * 100); end if;
  end if;
  if exp_n > 0 then att := att_n::numeric / exp_n * 100; end if;
  if reg is not null or att is not null then sesv := (coalesce(reg, 0) * (reg is not null)::int * 15 + coalesce(att, 0) * (att is not null)::int * 15)
    / (15 * (reg is not null)::int + 15 * (att is not null)::int); end if;
  if prog is not null then tw := tw + 40; tv := tv + 40 * prog; end if;
  if mark is not null then tw := tw + 30; tv := tv + 30 * mark; end if;
  if sesv is not null then tw := tw + 30; tv := tv + 30 * sesv; end if;
  return jsonb_build_object('prog', round(prog * 0.4, 2), 'mark', round(mark * 0.3, 2), 'ses', round(sesv * 0.3, 2),
    'reg', round(reg, 2), 'att', round(att, 2), 'total', case when tw > 0 then round(tv / tw, 2) end);
end $function$;


-- ============ F1. shared documents saved over the version that was read ============
-- Runs with the caller's rights (row level security and every trigger apply as for a direct save).
create or replace function public.doc_save_v(p_col text, p_id text, p_data jsonb, p_ver text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path TO 'public'
AS $function$
declare t timestamptz;
begin
  if coalesce(p_ver, '') = '' then
    insert into public.docs(col, id, data) values (p_col, p_id, p_data) on conflict (col, id) do nothing returning updated_at into t;
  else
    update public.docs set data = p_data where col = p_col and id = p_id and updated_at = p_ver::timestamptz returning updated_at into t;
  end if;
  if t is null then return jsonb_build_object('ok', false, 'conflict', true); end if;
  return jsonb_build_object('ok', true, 'at', t);
end $function$;
revoke all on function public.doc_save_v(text, text, jsonb, text) from public, anon;
grant execute on function public.doc_save_v(text, text, jsonb, text) to authenticated;

-- ============ F3. the daily snapshot also keeps the academy, attendance, exams and edit requests ============
create or replace function public.snap_take()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare d date := (now() at time zone 'Asia/Riyadh')::date;
begin
  insert into public.docs_snap(day, taken_at, n_docs, payload)
  values (d, now(), (select count(*) from public.docs), jsonb_build_object(
    'exported_at', now(),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('col', col, 'id', id, 'data', data, 'updated_at', updated_at)) from public.docs), '[]'::jsonb),
    'profiles', coalesce((select jsonb_agg(to_jsonb(p)) from public.profiles p), '[]'::jsonb),
    'role_log', coalesce((select jsonb_agg(to_jsonb(l)) from public.role_log l), '[]'::jsonb),
    -- round 50 (academy content bundles acad_files and the change log acad_log are in the weekly backup)
    'acad_kv', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_kv x), '[]'::jsonb),
    'acad_struct', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_struct x), '[]'::jsonb),
    'acad_tests', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_tests x), '[]'::jsonb),
    'acad_keys', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_keys x), '[]'::jsonb),
    'acad_skill', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_skill x), '[]'::jsonb),
    'acad_ready', coalesce((select jsonb_agg(to_jsonb(x)) from public.acad_ready x), '[]'::jsonb),
    'edit_requests', coalesce((select jsonb_agg(to_jsonb(x)) from public.edit_requests x), '[]'::jsonb),
    'ws_checkins', coalesce((select jsonb_agg(to_jsonb(x)) from public.ws_checkins x), '[]'::jsonb),
    'ws_invites', coalesce((select jsonb_agg(to_jsonb(x)) from public.ws_invites x), '[]'::jsonb),
    'ws_codes', coalesce((select jsonb_agg(to_jsonb(x)) from public.ws_codes x), '[]'::jsonb),
    'exam_links', coalesce((select jsonb_agg(to_jsonb(x)) from public.exam_links x), '[]'::jsonb),
    'exam_sends', coalesce((select jsonb_agg(to_jsonb(x)) from public.exam_sends x), '[]'::jsonb)))
  on conflict (day) do update set taken_at = excluded.taken_at, n_docs = excluded.n_docs, payload = excluded.payload;
  delete from public.docs_snap where day < d - 14;
end $function$;
revoke all on function public.snap_take() from public, anon, authenticated;

-- ============ F4. the decisions log is written by the server only (append-only) ============
create or replace function public.audit_add(p_n text, p_t text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare r text := coalesce(public.my_role(), ''); n text := nullif(left(btrim(coalesce(p_n, '')), 20), ''); t text; by_ text; i text; d jsonb;
begin
  t := left(btrim(regexp_replace(coalesce(p_t, ''), '[<>]', '', 'g')), 2000);
  if r not in ('admin', 'od', 'expert') or t = '' then return jsonb_build_object('ok', false); end if;
  if n is not null and n !~ '^[A-Za-z0-9—-]{1,20}$' then return jsonb_build_object('ok', false); end if;
  if r = 'expert' then
    if n is null or not (n = any(coalesce(public.my_skills(), '{}'))) then return jsonb_build_object('ok', false); end if;
    by_ := 'خبير المهارة ' || n;
  elsif r = 'od' then by_ := 'الممثل الرسمي';
  else by_ := 'الممثل الفني'; end if;
  i := 'a' || to_char(clock_timestamp() at time zone 'UTC', 'YYYYMMDDHH24MISSUS') || substr(md5(random()::text), 1, 6);
  d := jsonb_build_object('at', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'by', by_, 'n', coalesce(n, '—'), 't', t);
  insert into public.docs(col, id, data) values ('audit', i, d);
  return jsonb_build_object('ok', true, 'id', i, 'data', d);
end $function$;
revoke all on function public.audit_add(text, text) from public, anon;
grant execute on function public.audit_add(text, text) to authenticated;
-- no direct insert, change or deletion of audit lines from the site (every role; server functions are not affected)
drop policy if exists docs_audit_no_ins on public.docs;
create policy docs_audit_no_ins on public.docs as restrictive for insert to anon, authenticated with check (col <> 'audit');
drop policy if exists docs_audit_no_upd on public.docs;
create policy docs_audit_no_upd on public.docs as restrictive for update to anon, authenticated using (col <> 'audit');
drop policy if exists docs_audit_no_del on public.docs;
create policy docs_audit_no_del on public.docs as restrictive for delete to anon, authenticated using (col <> 'audit');

-- ============ F5. leftover backup table of round 28 (nothing reads it) ============
drop table if exists public.profiles_bak28;

-- ============ proof ============
select
  exists (select 1 from pg_trigger where tgname = 'docs_zx_exat_t') as b1_exat,
  (select pg_get_expr(polqual, polrelid) like '%my_out()%' from pg_policy where polname = 'docs_comp_read' and polrelid = 'public.docs'::regclass) as b2_out_read,
  exists (select 1 from pg_policy where polname = 'files_comp_out_sel') as b2_files,
  (select prosrc like '%handed%' from pg_proc where proname = 'profile_sync') as b3_clean,
  exists (select 1 from pg_trigger where tgname = 'docs_zy_expert_sync_t') and exists (select 1 from pg_trigger where tgname = 'docs_zx_one_expert_t') as b4,
  not exists (select 1 from public.docs where col = 'flow' and id like 'trlist\_\_%' and skill is null) as b5_trlist,
  exists (select 1 from pg_trigger where tgname = 'docs_zy_part_drop_t') as c1,
  (select prosrc like '%competitor%' from pg_proc where proname = 'part_mine') as c2,
  exists (select 1 from pg_trigger where tgname = 'docs_zy_skill_sync_t') as c3,
  (select prosrc like '%comp_ready%' from pg_proc where proname = 'acad_ready_get') as c5,
  exists (select 1 from pg_trigger where tgname = 'acad_kv_mark_keep_t') as c6,
  exists (select 1 from pg_proc where proname = 'doc_save_v') as f1,
  (select prosrc like '%acad_kv%' from pg_proc where proname = 'snap_take') as f3,
  exists (select 1 from pg_policy where polname = 'docs_audit_no_ins') and not (select prosrc like '%''audit''%' from pg_proc where proname = 'expert_may_write') as f4,
  to_regclass('public.profiles_bak28') is null as f5;
