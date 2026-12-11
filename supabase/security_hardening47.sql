-- =====================================================================
-- Round 47 (11 Dec 2026): an expert sign-in account brings its expert record with it.
-- Found live: an expert account created from «الصلاحيات» (role expert, skill N) had no approved expert
-- record in docs(col='experts'), so every screen showed «بلا خبير» for that skill.
--  · account_create / account_update (role expert, new skill N):
--      - an approved record with the same e-mail in skill N        → linked, nothing is added;
--      - no approved expert in skill N                              → the approved record is created in the same
--        transaction (an existing record of the same e-mail in N is reused), the profile page copy xprof__N is set
--        as «تعيين خبير معتمد» sets it, assoc_sync(N) runs, and an audit entry is written;
--      - another approved expert in skill N and no choice yet      → nothing is written; the call returns
--        {error:'expert_exists', conflicts:[…]} and the portal asks «يحل محل الخبير الحالي» or «خبير إضافي»;
--      - with the choice (p.xmode 'replace' / 'extra')              → the account and a nominated record are written
--        here; the portal then runs the existing flows (xaPromoteGo / the additional-expert acceptance).
--  · The Arabic name of a new record prefers a full (three-part) name already on a record of the same e-mail.
--  · No name-length rule is added for accounts the administrator creates (public registration is unchanged).
--  · Second part (end of file): acad_state active competitors only, comp_scores for the «المشاركات» grant,
--    track_lookup ignores past participants (status 'past').
--  · Third part: account_update keeps a fuller record name; profile_sync copies only a copy that belongs to the record.
-- Safe to re-run.
-- =====================================================================
begin;

-- number of name parts, as the portal counts them (arParts): titles and connectors are not parts
create or replace function public.ar_parts(s text) returns int
language plpgsql immutable set search_path = public as $$
declare t text[]; w text; i int := 1; n int := 0;
  titles text[] := array['د','م','أ','ا','أد','دكتور','الدكتور','دكتورة','الدكتورة','مهندس','المهندس','مهندسة','المهندسة','الأستاذ','الأستاذة','أستاذ','أستاذة'];
begin
  t := array(select x from regexp_split_to_table(regexp_replace(regexp_replace(coalesce(s, ''), '[ً-ْـ]', '', 'g'), '[./،,]', ' ', 'g'), '\s+') x
             where x <> '' and not (x = any(titles)));
  while i <= coalesce(array_length(t, 1), 0) loop
    w := t[i];
    if w = any(array['بن','بنت','ابن','آل','ال']) then i := i + 1; continue; end if;
    if w = any(array['عبد','أبو','ابو']) and i < array_length(t, 1) then i := i + 1; end if;
    n := n + 1; i := i + 1;
  end loop;
  return n;
end $$;

-- expert records for an expert account (internal: called by account_create / account_update only)
create or replace function public.expert_acc_link(p_email text, p_name text, p_phone text, p_skills text[], p_mode text, p_dry boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e text := lower(trim(coalesce(p_email, ''))); n text; o record; rid text; rec jsonb; src jsonb; nm text; ph text := public.phone05(p_phone);
  conf jsonb := '[]'; appr jsonb := '[]'; pend jsonb := '[]'; lnk jsonb := '[]'; xp jsonb; k int; now_t text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  today text := to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD');
begin
  if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  if e = '' then return jsonb_build_object('conflicts', conf, 'approved', appr, 'pending', pend, 'linked', lnk); end if;
  if ph !~ '^05[0-9]{8}$' then ph := null; end if;
  -- the fullest Arabic name already on a record of this e-mail (approved first, then the latest)
  select d.data into src from public.docs d where d.col = 'experts' and lower(d.data->>'email') = e
    order by public.ar_parts(d.data->>'nameAr') >= 3 desc, (d.data->>'status' = 'approved') desc, d.updated_at desc limit 1;
  nm := nullif(trim(coalesce(p_name, '')), '');
  if src is not null and public.ar_parts(src->>'nameAr') >= 3 and public.ar_parts(src->>'nameAr') >= public.ar_parts(nm) then nm := trim(src->>'nameAr'); end if;

  foreach n in array array(select distinct trim(x) from unnest(coalesce(p_skills, '{}')) x where trim(x) ~ '^[A-Za-z0-9]{1,8}$') loop
    -- same person already approved in this skill: link only
    select d.id into rid from public.docs d where d.col = 'experts' and d.data->>'skill' = n and d.data->>'status' = 'approved' and lower(d.data->>'email') = e limit 1;
    if rid is not null then
      lnk := lnk || to_jsonb(rid);
      -- the record stays the reference: a fuller name on it reaches the account (as record_mirror does on a record edit)
      if not p_dry then
        update public.profiles p set name = left(trim(d.data->>'nameAr'), 120), updated_at = now() from public.docs d
          where d.col = 'experts' and d.id = rid and p.role in ('expert', 'assoc') and lower(p.email) = e and public.ar_parts(d.data->>'nameAr') > public.ar_parts(p.name);
      end if;
      continue;
    end if;
    select d.id, d.data into o from public.docs d where d.col = 'experts' and d.data->>'skill' = n and d.data->>'status' = 'approved' order by d.updated_at limit 1;
    if o.id is not null and p_mode is null then
      conf := conf || jsonb_build_array(jsonb_build_object('skill', n, 'id', o.id, 'name', coalesce(o.data->>'nameAr', ''), 'email', coalesce(o.data->>'email', '')));
      continue;
    end if;
    if p_dry then continue; end if;
    if o.id is not null and p_mode not in ('replace', 'extra') then continue; end if;

    -- reuse this person's record in the skill (never a rejected / withdrawn one), else a new record
    select d.id, d.data into rid, rec from public.docs d where d.col = 'experts' and d.data->>'skill' = n and lower(d.data->>'email') = e
      and coalesce(d.data->>'status', '') not in ('rejected', 'withdrawn') order by d.updated_at desc limit 1;
    if rid is null then
      rid := null;
      for k in 0..25 loop
        if not exists (select 1 from public.docs d where d.col = 'experts' and d.id = 'EX-' || lpad(n, 3, '0') || chr(65 + k)) then rid := 'EX-' || lpad(n, 3, '0') || chr(65 + k); exit; end if;
      end loop;
      rid := coalesce(rid, 'EX-' || lpad(n, 3, '0') || '-' || substr(md5(random()::text || clock_timestamp()::text), 1, 6));
      rec := jsonb_strip_nulls(jsonb_build_object('nameAr', nm, 'nameEn', nullif(src->>'nameEn', ''), 'email', e, 'phone', coalesce(ph, public.phone05(src->>'phone')),
               'institution', nullif(src->>'institution', ''), 'skill', n, 'source', 'account-link', 'createdAt', now_t));
    else
      rec := rec || jsonb_strip_nulls(jsonb_build_object('phone', case when coalesce(rec->>'phone', '') = '' then ph end,
               'nameAr', case when public.ar_parts(rec->>'nameAr') < public.ar_parts(nm) then nm end));
    end if;
    rec := rec || jsonb_build_object('updatedAt', now_t);

    if o.id is null then
      -- no approved expert in this skill: this person becomes the approved expert
      rec := rec || jsonb_build_object('status', 'approved', 'approvedAt', today);
      insert into public.docs(col, id, data) values ('experts', rid, rec) on conflict (col, id) do update set data = excluded.data;
      select d.data into xp from public.docs d where d.col = 'flow' and d.id = 'xprof__' || n;
      if xp is null or lower(coalesce(xp->>'email', '')) <> e then
        insert into public.docs(col, id, data) values ('flow', 'xprof__' || n, jsonb_build_object('nameAr', coalesce(rec->>'nameAr', ''), 'nameEn', coalesce(rec->>'nameEn', ''),
          'phone', coalesce(rec->>'phone', ''), 'org', coalesce(rec->>'institution', rec->>'org', ''), 'email', e, 'parts', '[]'::jsonb, 'createdAt', now_t, 'updatedAt', now_t))
          on conflict (col, id) do update set data = excluded.data;
      end if;
      perform public.assoc_sync(n);
      insert into public.docs(col, id, data) values ('audit', 'ax' || substr(md5(random()::text || clock_timestamp()::text), 1, 12),
        jsonb_build_object('at', now_t, 'by', 'مدير النظام', 'n', n, 't', 'تعيين خبير معتمد من حساب الدخول: ' || coalesce(rec->>'nameAr', e), 'createdAt', now_t, 'updatedAt', now_t));
      appr := appr || jsonb_build_array(jsonb_build_object('id', rid, 'skill', n, 'data', rec,
                'xprof', (select d.data from public.docs d where d.col = 'flow' and d.id = 'xprof__' || n)));
    else
      -- another approved expert: the portal finishes it with «تعيين خبير معتمد» or the additional-expert acceptance
      if coalesce(rec->>'status', '') in ('', 'approved', 'former', 'inactive') then rec := rec || '{"status":"nominated"}'::jsonb; end if;
      insert into public.docs(col, id, data) values ('experts', rid, rec) on conflict (col, id) do update set data = excluded.data;
      pend := pend || jsonb_build_array(jsonb_build_object('id', rid, 'skill', n, 'mode', p_mode, 'data', rec));
    end if;
  end loop;
  return jsonb_build_object('conflicts', conf, 'approved', appr, 'pending', pend, 'linked', lnk);
end $$;
revoke all on function public.expert_acc_link(text, text, text, text[], text, boolean) from public, anon, authenticated;
revoke all on function public.ar_parts(text) from public, anon, authenticated;

-- account_create: check before the account is made, link after (same transaction)
do $$ declare s text; begin
  select pg_get_functiondef('public.account_create(jsonb)'::regprocedure) into s;
  if position('expert_acc_link' in s) = 0 then
    s := replace(s, 'sk text[]; sc text[];', 'sk text[]; sc text[]; x47 jsonb; xs47 text[];');
    s := replace(s, E'    r := public.admin_create_user(p->>''email'', p->>''name'', p->>''role'', sk, nullif(p->>''cid'', ''''));',
E'    -- round 47: an expert account needs its expert record; another approved expert in the skill needs the administrator''s choice
    -- (with «خبير إضافي» the skills that already have an approved expert come in p.xskills)
    xs47 := array(select distinct x from unnest(coalesce(case when p->>''role'' = ''expert'' then sk end, ''{}'')
              || case when p->>''role'' in (''expert'', ''assoc'') and p->>''xmode'' = ''extra'' and jsonb_typeof(p->''xskills'') = ''array'' then array(select jsonb_array_elements_text(p->''xskills'')) else ''{}''::text[] end) x where x <> '''');
    if coalesce(array_length(xs47, 1), 0) > 0 then
      if exists (select 1 from auth.users where lower(email) = lower(trim(coalesce(p->>''email'', '''')))) then perform set_config(''ss.nomail'', '''', true); return jsonb_build_object(''error'', ''exists''); end if;
      x47 := public.expert_acc_link(p->>''email'', p->>''name'', ph, xs47, nullif(p->>''xmode'', ''''), true);
      if jsonb_array_length(coalesce(x47->''conflicts'', ''[]'')) > 0 then perform set_config(''ss.nomail'', '''', true); return jsonb_build_object(''error'', ''expert_exists'', ''conflicts'', x47->''conflicts''); end if;
    end if;
    r := public.admin_create_user(p->>''email'', p->>''name'', p->>''role'', sk, nullif(p->>''cid'', ''''));');
    s := replace(s, E'    if (r->>''ok'') = ''true'' and ph <> '''' then update public.profiles set phone = ph where id = (r->>''id'')::uuid; end if;',
E'    if (r->>''ok'') = ''true'' and ph <> '''' then update public.profiles set phone = ph where id = (r->>''id'')::uuid; end if;
    if (r->>''ok'') = ''true'' and coalesce(array_length(xs47, 1), 0) > 0 then r := r || jsonb_build_object(''xrec'', public.expert_acc_link(p->>''email'', p->>''name'', ph, xs47, nullif(p->>''xmode'', ''''), false)); end if;');
    if position('expert_acc_link(p->>''email'', p->>''name'', ph, xs47, nullif(p->>''xmode'', ''''), true)' in s) = 0
       or position('expert_acc_link(p->>''email'', p->>''name'', ph, xs47, nullif(p->>''xmode'', ''''), false)' in s) = 0
       or position('x47 jsonb' in s) = 0 then raise exception 'account_create: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- account_update: the same when an account becomes an expert or gains a skill
do $$ declare s text; begin
  select pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure) into s;
  if position('expert_acc_link' in s) = 0 then
    s := replace(s, 'declare rec_id text; rec_col text;', 'declare x47 jsonb; ns47 text[]; rec_id text; rec_col text;');
    s := replace(s, E'  -- role / skills / status through admin_bulk',
E'  -- round 47: an expert account needs its expert record in each new skill; another approved expert needs the administrator''s choice
  ns47 := array(select distinct x from unnest(
              case when rl = ''expert'' and (rl <> t.role or sk is not null) then array(select y from unnest(coalesce(sk, t.skills, ''{}'')) y where rl <> t.role or not (y = any(coalesce(t.skills, ''{}'')))) else ''{}''::text[] end
              || case when rl in (''expert'', ''assoc'') and p->>''xmode'' = ''extra'' and jsonb_typeof(p->''xskills'') = ''array'' then array(select jsonb_array_elements_text(p->''xskills'')) else ''{}''::text[] end) x where x <> '''');
  if coalesce(array_length(ns47, 1), 0) > 0 and nullif(p->>''xmode'', '''') is null then
    x47 := public.expert_acc_link(e, nm, ph, ns47, null, true);
    if jsonb_array_length(coalesce(x47->''conflicts'', ''[]'')) > 0 then return jsonb_build_object(''error'', ''expert_exists'', ''conflicts'', x47->''conflicts''); end if;
  end if;

  -- role / skills / status through admin_bulk');
    s := regexp_replace(s, E'  return jsonb_build_object\\(''ok'', true\\);\\s*end\\s*\\$function\\$\\s*$',
E'  if coalesce(array_length(ns47, 1), 0) > 0 then return jsonb_build_object(''ok'', true, ''xrec'', public.expert_acc_link(e, nm, ph, ns47, nullif(p->>''xmode'', ''''), false)); end if;
  return jsonb_build_object(''ok'', true);
end $function$
');
    if position('ns47 := array' in s) = 0 or position('expert_acc_link(e, nm, ph, ns47, nullif' in s) = 0 or position('x47 jsonb; ns47' in s) = 0 then raise exception 'account_update: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Round 47 (second part, approved by the TD the same day)
--  · acad_state: the academy's competitor list (staff view) holds only active competitors of the approved list.
--  · comp_scores: the «المشاركات» (parts) screen grant also reads the scores it shows.
--  · track_lookup: a past participant (status 'past', «مشارك سابق») is not an application to track.
-- ---------------------------------------------------------------------
do $$ declare s text; begin
  select pg_get_functiondef('public.acad_state(text)'::regprocedure) into s;
  if position('round 47' in s) = 0 then
    s := replace(s, E'into comps from public.docs d where d.col = ''competitors'' and ids ? d.id;',
                    E'into comps from public.docs d where d.col = ''competitors'' and ids ? d.id and coalesce(d.data->>''status'', '''') in ('''', ''active'');   -- round 47: active only');
    if position('round 47' in s) = 0 then raise exception 'acad_state: patch point not found'; end if;
    execute s;
  end if;
end $$;

do $$ declare s text; begin
  select pg_get_functiondef('public.comp_scores(text)'::regprocedure) into s;
  if position('''parts''' in s) = 0 then
    s := replace(s, E'public.my_grants() ?| array[''competitors'', ''academy'']', E'public.my_grants() ?| array[''competitors'', ''academy'', ''parts'']');
    if position('''parts''' in s) = 0 then raise exception 'comp_scores: patch point not found (run security_hardening46b.sql first)'; end if;
    execute s;
  end if;
end $$;

do $$ declare s text; begin
  select pg_get_functiondef('public.track_lookup(text,text)'::regprocedure) into s;
  if position('''past''' in s) = 0 then
    s := replace(s, E'where x.col = ''competitors'' and lower(x.data->>''email'') = e',
                    E'where x.col = ''competitors'' and lower(x.data->>''email'') = e and coalesce(x.data->>''status'', '''') <> ''past''');
    if position('''past''' in s) = 0 then raise exception 'track_lookup: patch point not found'; end if;
    execute s;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Round 47 (third part)
--  · account_update: an expert record's Arabic name is filled from the account only when it is empty or the
--    account name has more parts (a fuller official name is never replaced by a shorter one).
--  · profile_sync: an edit of the profile copy xprof__N reaches the approved record only when the copy's e-mail
--    matches the record's e-mail (case-insensitive), the record has no e-mail, or the writer is that record's own
--    expert (his sign-in e-mail is the record's e-mail).
-- ---------------------------------------------------------------------
do $$ declare s text; begin
  select pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure) into s;
  if position('round 47: fuller name kept' in s) = 0 then
    s := replace(s, E'jsonb_build_object(''nameAr'', case when p ? ''name'' then nullif(nm, '''') end,',
      E'jsonb_build_object(''nameAr'', case when p ? ''name'' and nullif(nm, '''') is not null and (coalesce(trim(d.data->>''nameAr''), '''') = '''' or public.ar_parts(nm) > public.ar_parts(d.data->>''nameAr'')) then nm end /* round 47: fuller name kept */,');
    if position('round 47: fuller name kept' in s) = 0 then raise exception 'account_update (name): patch point not found'; end if;
    execute s;
  end if;
end $$;

do $$ declare s text; begin
  select pg_get_functiondef('public.profile_sync()'::regprocedure) into s;
  if position('round 47' in s) = 0 then
    s := replace(s, E'      if n <> 1 then tid := null; end if;\n    end if;\n',
E'      if n <> 1 then tid := null; end if;\n    end if;
    -- round 47: the copy reaches the record only when it is his: same e-mail, no e-mail on the record, or written by the record''s own expert
    if tid is not null and not exists (select 1 from public.docs d where d.col = ''experts'' and d.id = tid
         and (coalesce(trim(d.data->>''email''), '''') = '''' or lower(trim(d.data->>''email'')) = lower(trim(coalesce(new.data->>''email'', ''''))) or lower(trim(d.data->>''email'')) = coalesce(em, ''''))) then
      tid := null;
    end if;\n');
    if position('round 47' in s) = 0 then raise exception 'profile_sync: patch point not found'; end if;
    execute s;
  end if;
end $$;
commit;

select position('expert_acc_link' in pg_get_functiondef('public.account_create(jsonb)'::regprocedure)) > 0 as account_create_47,
       position('expert_acc_link' in pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure)) > 0 as account_update_47,
       position('round 47' in pg_get_functiondef('public.acad_state(text)'::regprocedure)) > 0 as acad_state_47,
       position('''parts''' in pg_get_functiondef('public.comp_scores(text)'::regprocedure)) > 0 as comp_scores_47,
       position('''past''' in pg_get_functiondef('public.track_lookup(text,text)'::regprocedure)) > 0 as track_lookup_47,
       position('round 47: fuller name kept' in pg_get_functiondef('public.account_update(uuid,jsonb)'::regprocedure)) > 0 as account_update_name_47,
       position('round 47' in pg_get_functiondef('public.profile_sync()'::regprocedure)) > 0 as profile_sync_47;
