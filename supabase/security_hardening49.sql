-- Round 49 (11 Dec 2026): batch A of the full review (approved by the owner).
-- Runs after round 48. Idempotent (create or replace / drop … if exists). Ends with a SELECT of booleans, one per change.
--  1. read-only accounts (viewer, assoc) cannot add competitors / experts through the API; only visitors register
--  2. competitor record locks (past, birthDate, xid, nomExpRef, source, nomBy, ref) and practical hand-in only through his own exam link
--  3. readiness numbers are written by the administrator only; the expert cannot edit results of an approved stage nor bring back an excluded competitor
--  4. academy answers and marks: the skill's expert (and the administrator); not the Official Delegate
--  5. part__ / team__: only the OD sets or clears «od», only the administrator sets or clears «td» (reopen that clears both stays)
--  7. participation and age rule on the server (part_pick, new main competitors, and both approvals)
--  8. registration on the server: open window, known skill, e-mail / mobile format, no privileged fields from visitors
--  9. EXECUTE revoked on old functions no page calls
-- 11. deleting a competitor removes his passport data (cprof__<cid>: pp*) and the passport image file

-- ============ shared helpers ============
create or replace function public.ss_skills() returns text[] language sql immutable as $$
  select array['05','08','09','10','11','16','17','18','23','29','31','34','38','39','40','53','54','56','58','59','64'] $$;
create or replace function public.ss_age25() returns text[] language sql immutable as $$ select array['53','54','58','59'] $$;
revoke all on function public.ss_skills() from public, anon, authenticated;
revoke all on function public.ss_age25() from public, anon, authenticated;

-- ============ 1 + 2 + 8 (strip in docs_derive for untrusted) ============
create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $function$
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
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut','xfl','xfd') then new.skill := seg[2];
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

-- 1. only a visitor (no role) inserts through the public registration policy
drop policy if exists docs_public_register on public.docs;
create policy docs_public_register on public.docs for insert to anon, authenticated
  with check (col in ('competitors', 'experts') and public.my_role() is null);

-- ============ 2. competitor record locks ============
create or replace function public.comp_res_lock() returns trigger
language plpgsql security definer set search_path = public as $function$
declare k text;
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    foreach k in array array['res', 'exAt', 'exStage', 'exReason', 'actAt', 'status', 'stage', 'activated', 'skill',
                             'past', 'birthDate', 'xid', 'nomExpRef', 'source', 'nomBy', 'ref'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $function$;

create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $function$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','birthDate','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility'
       or (pg_trigger_depth() > 1 and current_setting('ss.sync', true) = '1') then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $function$;

-- ============ 3. expert guard: approved stage results and exclusions ============
create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
declare pre text; cur text; k text; sk text;
begin
  -- skill of equipment / quantity documents comes from their id (for every caller)
  if new.col = 'natlist' then new.skill := new.id;
  elsif new.col = 'boq' then new.skill := nullif(split_part(new.id, '__', 3), ''); end if;

  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' then return new; end if;

  -- round 10: account activation is decided by the administrator / delegate only
  if new.col = 'competitors' then
    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt') || jsonb_strip_nulls(jsonb_build_object('activated', old.data->'activated', 'actAt', old.data->'actAt'));
      -- round 49: a result of a stage whose cut is approved stays as applied
      sk := coalesce(old.data->>'skill', '');
      for k in select jsonb_object_keys(case when jsonb_typeof(old.data->'res') = 'object' then old.data->'res' else '{}'::jsonb end) loop
        if (new.data->'res'->k) is distinct from (old.data->'res'->k)
           and exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'cut__' || sk || '__' || k and d.data->>'status' = 'approved') then
          raise exception 'locked';
        end if;
      end loop;
      -- round 49: bringing back an excluded / ineligible competitor is the administrator's decision
      if coalesce(old.data->>'status', '') in ('excluded', 'ineligible') and (new.data->>'status') is distinct from (old.data->>'status') then
        raise exception 'locked';
      end if;
    else
      new.data := new.data - 'activated' - 'actAt';
    end if;
  end if;

  if new.col in ('competitors', 'experts') then
    if tg_op = 'INSERT' then
      if new.skill is null or not (new.skill = any(public.my_skills())) then
        if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
        new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;
        if new.col = 'competitors' then new.data := (new.data - 'status') || '{"stage":"eligibility"}'::jsonb;
        else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
      elsif new.col = 'experts' then
        new.data := new.data || '{"status":"nominated"}'::jsonb;
      end if;
    elsif tg_op = 'UPDATE' and new.col = 'experts' then
      if old.data ? 'status' then new.data := jsonb_set(new.data, '{status}', old.data->'status');
      else new.data := new.data - 'status'; end if;
    end if;

  elsif new.col in ('natlist', 'boq') then
    -- the expert fills and submits; approval belongs to the administrator / delegate, and approved documents are locked
    if tg_op = 'UPDATE' and old.data->>'status' = 'approved' then raise exception 'locked'; end if;
    if new.data->>'status' = 'approved' then
      new.data := jsonb_set(new.data, '{status}', to_jsonb(case when tg_op = 'UPDATE' then coalesce(old.data->>'status', 'draft') else 'draft' end));
    end if;

  elsif new.col = 'flow' then
    pre := split_part(new.id, '__', 1);
    -- round 33: applied results are final for the expert
    if tg_op = 'UPDATE' and ((pre = 'cut' and old.data->>'status' = 'approved') or (pre = 'ws' and coalesce(old.data->>'closed', '') = 'true')) then raise exception 'locked'; end if;
    if pre = 'prs' and exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'cut__' || split_part(new.id, '__', 2) || '__practical' and d.data->>'status' = 'approved') then raise exception 'locked'; end if;
    if pre = 'prep' then
      -- delegation (open / from) and approval are not the expert's to set
      if tg_op = 'UPDATE' then
        if old.data->>'status' = 'approved' then raise exception 'locked'; end if;
        new.data := (new.data - 'open' - 'from') || jsonb_strip_nulls(jsonb_build_object('open', old.data->'open', 'from', old.data->'from'));
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(old.data->>'status', 'draft'))); end if;
      else
        new.data := new.data || '{"open":false,"from":""}'::jsonb;
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', '"draft"'); end if;
      end if;
    elsif pre in ('train', 'fin', 'act') then
      -- the expert submits; approving or rejecting belongs to the administrator / delegate (round 33: only these)
      select d.data->>'status' into cur from public.docs d where d.col = 'flow' and d.id = new.id;
      if new.data->>'status' in ('approved', 'rejected') and new.data->>'status' is distinct from cur then
        new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(cur, case when pre in ('train', 'fin') then 'draft' else 'pending' end)));
        new.data := new.data - 'approvedAt' - 'approvedBy' - 'decidedAt';
      end if;
    elsif pre = 'kta' then
      -- round 10: a competitor's test attempt is never the expert's to write
      if tg_op = 'UPDATE' then new.data := old.data;
      elsif not exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id) then raise exception 'forbidden'; end if;
    elsif pre = 'prs' and tg_op = 'UPDATE' then
      -- round 10: the expert grades; the submitted file and its times stay as the competitor left them
      new.data := (new.data - 'file' - 'at' - 'startedAt') || jsonb_strip_nulls(jsonb_build_object('file', old.data->'file', 'at', old.data->'at', 'startedAt', old.data->'startedAt'));
    end if;
  end if;
  return new;
end $function$;

-- 3. readiness snapshots: administrator only (the academy page of the expert / OD no longer writes them)
create or replace function public.acad_ready_put(p_skill text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $function$
declare r jsonb; n int := 0; v numeric; cv numeric; av numeric;
begin
  if not public.is_admin() or not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 60 then return jsonb_build_object('error', 'rows'); end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = r->>'cid' and d.skill = p_skill) then continue; end if;
    v := case when jsonb_typeof(r->'idx') = 'number' then (r->>'idx')::numeric end;
    cv := case when jsonb_typeof(r->'cov') = 'number' then (r->>'cov')::numeric end;
    av := case when jsonb_typeof(r->'att') = 'number' then (r->>'att')::numeric end;
    if (v is not null and (v < 0 or v > 100)) or (av is not null and (av < 0 or av > 100)) then continue; end if;
    insert into public.acad_ready(skill, cid, idx, cov, att, at) values (p_skill, r->>'cid', v, cv, av, now())
      on conflict (skill, cid) do update set idx = excluded.idx, cov = excluded.cov, att = excluded.att, at = now()
      where public.acad_ready.idx is distinct from excluded.idx or public.acad_ready.cov is distinct from excluded.cov or public.acad_ready.att is distinct from excluded.att;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
end $function$;

create or replace function public.acad_skill_put(p_skill text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $function$
declare f text; v numeric; vals numeric[] := '{}';
begin
  if not public.is_admin() or not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'forbidden'); end if;
  if jsonb_typeof(p) <> 'object' then return jsonb_build_object('error', 'data'); end if;
  foreach f in array array['exp_idx', 'on', 'fb', 'skill_idx', 'best', 'rv', 'pass', 'prog'] loop
    v := case when jsonb_typeof(p->f) = 'number' then (p->>f)::numeric end;
    if v is not null and (v < 0 or v > 100) then v := null; end if;
    vals := vals || v;
  end loop;
  insert into public.acad_skill(skill, exp_idx, on_v, fb_v, skill_idx, best, rv_v, pass_v, prog_v, ses_n, ses_req, ses_h, overdue, at)
  values (p_skill, vals[1], vals[2], vals[3], vals[4], vals[5], vals[6], vals[7], vals[8],
    least(greatest(coalesce((p->>'ses_n')::int, 0), 0), 10000), least(greatest(coalesce((p->>'ses_req')::int, 0), 0), 10000),
    least(greatest(coalesce((p->>'ses_h')::numeric, 0), 0), 100000), least(greatest(coalesce((p->>'overdue')::int, 0), 0), 10000), now())
  on conflict (skill) do update set exp_idx = excluded.exp_idx, on_v = excluded.on_v, fb_v = excluded.fb_v, skill_idx = excluded.skill_idx,
    best = excluded.best, rv_v = excluded.rv_v, pass_v = excluded.pass_v, prog_v = excluded.prog_v, ses_n = excluded.ses_n,
    ses_req = excluded.ses_req, ses_h = excluded.ses_h, overdue = excluded.overdue, at = now();
  return jsonb_build_object('ok', true);
exception when invalid_text_representation or numeric_value_out_of_range then return jsonb_build_object('error', 'data');
end $function$;

-- ============ 4. academy answers and marks: the expert (and the administrator), not the OD ============
create or replace function public.acad_key_set(p_skill text, p_k text, p_spec jsonb) returns jsonb
language plpgsql security definer set search_path = public as $function$
declare old jsonb; em text := (select email from public.profiles where id = auth.uid());
begin
  if not public.acad_can(p_skill, 'staff') or coalesce(public.my_role(), '') not in ('expert', 'admin') then return jsonb_build_object('error', 'role'); end if;
  select spec into old from public.acad_keys where skill = p_skill and k = p_k;
  if old is null or jsonb_typeof(p_spec) <> 'array' or jsonb_array_length(p_spec) <> jsonb_array_length(old) then return jsonb_build_object('error', 'input'); end if;
  update public.acad_keys set spec = p_spec where skill = p_skill and k = p_k;
  insert into public.acad_log (skill, k, by_email, role, before, after) values (p_skill, 'key|' || p_k, em, public.my_role(), old, p_spec);
  return jsonb_build_object('ok', true);
end $function$;

create or replace function public.acad_put(p_skill text, p_k text, p_v jsonb) returns jsonb
language plpgsql security definer set search_path = public as $function$
declare m jsonb := public.acad_me(); ro text := m->>'role'; c text := m->>'cid'; seg text[] := string_to_array(p_k, '|');
  pre text := seg[1]; old jsonb; op jsonb; em text := (select email from public.profiles where id = auth.uid()); code text; r jsonb;
begin
  if not public.acad_can(p_skill, 'read') or ro = 'viewer' then return jsonb_build_object('error', 'role'); end if;
  if ro = 'competitor' and coalesce(m->>'lvl', '') <> 'final' then return jsonb_build_object('error', 'role'); end if;
  -- round 49: the Official Delegate does not mark nor edit answers (sessions stay open to him)
  if ro = 'od' and pre is distinct from 'ses' then return jsonb_build_object('error', 'role'); end if;
  if length(p_k) > 120 or p_k !~ '^[A-Za-z0-9_.|-]+$' then return jsonb_build_object('error', 'key'); end if;
  if pg_column_size(p_v) > 2000000 then return jsonb_build_object('error', 'size'); end if;
  select v into old from public.acad_kv where skill = p_skill and k = p_k;
  if ro = 'competitor' then
    if array_length(seg, 1) <> 3 or seg[2] <> c then return jsonb_build_object('error', 'key'); end if;
    op := public.acad_open(p_skill, c);
    if pre in ('rvs', 'pts', 'fts') then
      if jsonb_typeof(coalesce(p_v->'f', '[]'::jsonb)) <> 'array' or exists (select 1 from jsonb_array_elements_text(coalesce(p_v->'f', '[]'::jsonb)) x
           where x not like 'c/' || c || '/acad/%' or not exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name = x and o.owner = auth.uid())) then
        return jsonb_build_object('error', 'files'); end if;
    end if;
    if pre = 'rvs' then
      select s.code into code from public.acad_struct s where s.skill = p_skill and seg[3] = any(s.rev);
      if code is null or not (op->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
      if exists (select 1 from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ok') then
        return jsonb_build_object('error', 'done'); end if;
      delete from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ret';
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    elsif pre = 'pts' then
      if not (op->'tests' @> to_jsonb(seg[3]::int)) then return jsonb_build_object('error', 'locked'); end if;
      select v into r from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      if coalesce((r->>'pass')::boolean, false) then return jsonb_build_object('error', 'done'); end if;
      if r is not null then
        insert into public.acad_kv (skill, k, v, by_email) values (p_skill, 'pth|' || c || '|' || seg[3],
          coalesce((select v from public.acad_kv where skill = p_skill and k = 'pth|' || c || '|' || seg[3]), '[]'::jsonb) || jsonb_build_array(jsonb_build_object('s', old, 'r', r)), em)
          on conflict (skill, k) do update set v = excluded.v, at = now();
        delete from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + case when r is not null then 1 else case when old is null then 1 else 0 end end, 't', extract(epoch from now()) * 1000);
    elsif pre = 'fts' then
      if not exists (select 1 from public.acad_kv where skill = p_skill and (v->>'pass')::boolean
                      and k = 'ptr|' || c || '|' || (select max(ph) from public.acad_tests where skill = p_skill)) then
        return jsonb_build_object('error', 'locked'); end if;
      if not exists (select 1 from public.acad_files where skill = p_skill and name = 'PUB'
                      and (body::jsonb->'FT') @> jsonb_build_array(jsonb_build_object('id', seg[3]))) then return jsonb_build_object('error', 'key'); end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    else return jsonb_build_object('error', 'key'); end if;
  else
    if pre not in ('rvx', 'ptr', 'pth', 'ftr', 'ses', 'edits', 'elog', 'thr', 'exprev', 'mk', 'ftm') then return jsonb_build_object('error', 'key'); end if;
    if pre = 'ses' then
      if p_v is not null then
        if coalesce(p_v->>'cid', '') = '' or not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = p_v->>'cid' and d.data->>'skill' = p_skill) then
          return jsonb_build_object('error', 'cid'); end if;
        if p_v->>'k' = 'r' and coalesce(p_v->>'l', '') !~ '^https://[^\s"''<>]+$' then return jsonb_build_object('error', 'link'); end if;
        p_v := p_v || jsonb_build_object('code', coalesce(old->>'code', lpad(((('x' || encode(extensions.gen_random_bytes(2), 'hex'))::bit(16)::int % 9000) + 1000)::text, 4, '0')));
      end if;
    end if;
    if pre in ('rvx', 'ptr', 'ftr') and p_v is not null then p_v := p_v || jsonb_build_object('t', extract(epoch from now()) * 1000, 'by', em); end if;
  end if;
  if p_v is null then delete from public.acad_kv where skill = p_skill and k = p_k;
  else insert into public.acad_kv (skill, k, v, by_email) values (p_skill, p_k, p_v, em)
         on conflict (skill, k) do update set v = excluded.v, by_email = excluded.by_email, at = now(); end if;
  insert into public.acad_log (skill, k, by_email, role, before, after) values (p_skill, p_k, em, ro,
    case when pre in ('edits', 'elog') then null else old end, case when pre in ('edits', 'elog') then null else p_v end);
  return jsonb_build_object('ok', true, 'v', p_v);
end $function$;

-- ============ 7. participation and age rule (mirrors ptElig in index.html) ============
-- the events list the portal uses (flow/events, or the built-in list when none is saved)
create or replace function public.ev_list() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select d.data->'list' from public.docs d where d.col = 'flow' and d.id = 'events'
                    and jsonb_typeof(d.data->'list') = 'array' and jsonb_array_length(d.data->'list') > 0),
    '[{"id":"gcc27","ar":"مسابقة WorldSkills GCC — الكويت","en":"WorldSkills GCC — Kuwait","start":"2027-11-01","end":"2027-11-30"},
      {"id":"asia27","ar":"مسابقة WorldSkills Asia — الهند","en":"WorldSkills Asia — India","start":"2027-12-01","end":"2027-12-31"},
      {"id":"ws26","ar":"المسابقة العالمية شنغهاي 2026","en":"WorldSkills Competition — Shanghai 2026","start":"2026-09-22","end":"2026-09-27","series":"world"},
      {"id":"ws28","ar":"المسابقة العالمية WorldSkills — اليابان","en":"WorldSkills Competition — Japan","start":"2028-11-15","end":"2028-11-20"}]'::jsonb) $$;
create or replace function public.ev_series(e jsonb) returns text language plpgsql immutable as $$
declare t text;
begin
  if coalesce(e->>'series', '') <> '' then return e->>'series'; end if;
  t := lower(coalesce(e->>'id', '') || ' ' || coalesce(e->>'en', '') || ' ' || coalesce(e->>'ar', ''));
  return case when t ~ '(gcc|خليج)' then 'gcc' when t ~ '(asia|آسيا)' then 'asia'
              when t ~ '(^ws[0-9]|worldskills competition|العالمية)' then 'world' else coalesce(e->>'id', '') end;
end $$;
create or replace function public.ev_ended(p_ev text) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(nullif(e->>'end', ''), nullif(e->>'start', ''), '9') < left(public.now_riyadh(), 10)
                   from jsonb_array_elements(public.ev_list()) e where e->>'id' = p_ev limit 1), false) $$;
-- '' when eligible, else 'age' or 'series'. p_birth is used for manual entries (no record).
create or replace function public.part_elig(p_ev text, p_k text, p_cid text, p_birth text default null) returns text
language plpgsql stable security definer set search_path = public as $function$
declare L jsonb := public.ev_list(); e jsonb; c jsonb; y int; b int; a int; base text; mx int; sr text; bs text;
begin
  select x into e from jsonb_array_elements(L) x where x->>'id' = p_ev limit 1;
  if e is null then return ''; end if;
  if p_cid is not null then select d.data into c from public.docs d where d.col = 'competitors' and d.id = p_cid; end if;
  -- age in the competition year
  y := coalesce(nullif(left(coalesce(e->>'start', ''), 4), '')::int, extract(year from now())::int);
  bs := coalesce(nullif(left(coalesce(c->>'birthDate', p_birth, ''), 4), ''), nullif(c->>'birthYear', ''));
  b := case when bs ~ '^[0-9]{4}$' then bs::int end;
  base := regexp_replace(coalesce(p_k, ''), 'J$', '');
  if b is not null and b > 0 then
    a := y - b;
    if p_k ~ '^E' then mx := 22;
    elsif base = any(public.ss_skills()) then
      if p_k ~ 'J$' then if a < 14 or a > 16 then return 'age'; end if; mx := null;
      else mx := case when base = any(public.ss_age25()) then 25 else 22 end; end if;
    end if;
    if mx is not null and a > mx then return 'age'; end if;
  end if;
  if p_cid is null or c is null then return ''; end if;
  -- no second participation in the same series: an earlier approved list of the series, or a past[] entry
  sr := public.ev_series(e);
  if exists (select 1 from jsonb_array_elements(L) o join public.docs pd on pd.col = 'flow' and pd.id = 'part__' || (o->>'id')
             where o->>'id' <> p_ev and public.ev_series(o) = sr and coalesce(o->>'start', '') < coalesce(e->>'start', '')
               and jsonb_typeof(pd.data->'td') = 'object' and jsonb_typeof(pd.data->'od') = 'object'
               and exists (select 1 from jsonb_each(case when jsonb_typeof(pd.data->'skills') = 'object' then pd.data->'skills' else '{}'::jsonb end) s
                           where jsonb_typeof(s.value->'sel') = 'array' and s.value->'sel' ? p_cid)) then return 'series'; end if;
  if jsonb_typeof(c->'past') = 'array' and exists (select 1 from jsonb_array_elements(c->'past') p
       where jsonb_typeof(p) = 'object' and p->>'s' = sr and (p->>'ev') is distinct from p_ev) then return 'series'; end if;
  return '';
end $function$;
revoke all on function public.ev_list() from public, anon, authenticated;
revoke all on function public.ev_series(jsonb) from public, anon, authenticated;
revoke all on function public.ev_ended(text) from public, anon, authenticated;
revoke all on function public.part_elig(text, text, text, text) from public, anon, authenticated;

create or replace function public.part_pick(p_ev text, p_k text, p_cid text, p_on boolean, p_cap integer, p_why text default null)
returns text language plpgsql security definer set search_path = public as $function$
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
    if jsonb_array_length(sel) + (select count(*) from jsonb_array_elements(case when jsonb_typeof(x->'manual') = 'array' then x->'manual' else '[]'::jsonb end) m where (m->>'sel')::boolean) >= cap then return 'cap'; end if;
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

-- ============ 5 + 7. part__ / team__ approvals ============
create or replace function public.part_sign_guard() returns trigger
language plpgsql security definer set search_path = public as $function$
declare pre text; r text; o_td jsonb; o_od jsonb; n_td jsonb; n_od jsonb; ev text; s record; v text; m jsonb; prev jsonb;
begin
  if new.col <> 'flow' then return new; end if;
  pre := split_part(new.id, '__', 1);
  if pre not in ('part', 'team') then return new; end if;
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server paths
  r := coalesce(public.my_role(), '');
  n_td := case when jsonb_typeof(new.data->'td') = 'object' then new.data->'td' end;
  n_od := case when jsonb_typeof(new.data->'od') = 'object' then new.data->'od' end;
  if tg_op = 'UPDATE' then
    o_td := case when jsonb_typeof(old.data->'td') = 'object' then old.data->'td' end;
    o_od := case when jsonb_typeof(old.data->'od') = 'object' then old.data->'od' end;
  end if;
  -- reopening (both cleared) stays open to the administrator and the OD, as before
  if not (n_td is null and n_od is null) then
    if n_od is distinct from o_od and r <> 'od' then raise exception 'forbidden'; end if;
    if n_td is distinct from o_td and r <> 'admin' then raise exception 'forbidden'; end if;
  end if;
  if pre <> 'part' then return new; end if;
  ev := substr(new.id, 7);
  if public.ev_ended(ev) then return new; end if;            -- past competitions are records
  -- a new main competitor must meet the rule
  for s in select key, value from jsonb_each(case when jsonb_typeof(new.data->'skills') = 'object' then new.data->'skills' else '{}'::jsonb end) loop
    prev := case when tg_op = 'UPDATE' and jsonb_typeof(old.data->'skills'->s.key->'sel') = 'array' then old.data->'skills'->s.key->'sel' else '[]'::jsonb end;
    for v in select jsonb_array_elements_text(case when jsonb_typeof(s.value->'sel') = 'array' then s.value->'sel' else '[]'::jsonb end) loop
      if not (prev ? v) and public.part_elig(ev, s.key, v) <> '' then raise exception 'inelig'; end if;
    end loop;
  end loop;
  -- an approval (td or od newly set) checks every main competitor of the participating skills
  if (n_td is not null and n_td is distinct from o_td) or (n_od is not null and n_od is distinct from o_od) then
    for s in select key, value from jsonb_each(case when jsonb_typeof(new.data->'skills') = 'object' then new.data->'skills' else '{}'::jsonb end)
             where coalesce((value->>'on')::boolean, false) loop
      for v in select jsonb_array_elements_text(case when jsonb_typeof(s.value->'sel') = 'array' then s.value->'sel' else '[]'::jsonb end) loop
        if public.part_elig(ev, s.key, v) <> '' then raise exception 'inelig'; end if;
      end loop;
      for m in select x from jsonb_array_elements(case when jsonb_typeof(s.value->'manual') = 'array' then s.value->'manual' else '[]'::jsonb end) x
               where coalesce((x->>'sel')::boolean, false) and coalesce(x->>'birthDate', '') <> '' loop
        if public.part_elig(ev, s.key, null, m->>'birthDate') <> '' then raise exception 'inelig'; end if;
      end loop;
    end loop;
  end if;
  return new;
end $function$;
revoke all on function public.part_sign_guard() from public, anon, authenticated;
drop trigger if exists docs_zpart_sign_t on public.docs;
create trigger docs_zpart_sign_t before insert or update on public.docs for each row execute function public.part_sign_guard();

-- ============ 8. registration on the server ============
create or replace function public.docs_reg_require() returns trigger
language plpgsql security definer set search_path = public as $function$
declare em text; ph text; nm text; rg jsonb; td text; x jsonb; ref text; k int;
  strip text[] := array['source','nomBy','nomExpRef','nomRel','nomAt','past','history','xid','ref','stage','status','res','activated','actAt',
                        'exAt','exReason','exStage','score','scores','cid','approved','approvedAt','role','by','decidedAt','rm'];
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') and public.my_role() is null and new.col in ('competitors', 'experts') then
    -- round 49: registration open and inside its window (flow/reg; no document = open)
    select d.data into rg from public.docs d where d.col = 'flow' and d.id = 'reg';
    td := left(public.now_riyadh(), 10);
    if rg is not null and (coalesce((rg->>'open')::boolean, true) is not true
         or (coalesce(rg->>'from', '') <> '' and td < rg->>'from') or (coalesce(rg->>'to', '') <> '' and td > rg->>'to')) then
      raise exception 'registration closed';
    end if;
    if not (coalesce(new.data->>'skill', '') = any(public.ss_skills())) then raise exception 'bad skill'; end if;
    nm := btrim(regexp_replace(coalesce(new.data->>'nameAr', ''), '\s+', ' ', 'g'));
    if nm !~ '^[؀-ۿ]{2,}( [؀-ۿ]{2,}){2,}$' then raise exception 'name3 required'; end if;
    if coalesce(new.data->>'region', '') not in ('west', 'central', 'east', 'north', 'south') then raise exception 'region required'; end if;
    if char_length(btrim(coalesce(new.data->>'city', ''))) not between 2 and 60 then raise exception 'city required'; end if;
    -- round 49: the same formats as the form (PHONE_RE and the e-mail pattern)
    if coalesce(new.data->>'phone', '') !~ '^05[0-9]{8}$' then raise exception 'phone format'; end if;
    if coalesce(new.data->>'email', '') !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'email format'; end if;
    em := lower(btrim(coalesce(new.data->>'email', '')));
    ph := right(regexp_replace(coalesce(new.data->>'phone', ''), '\D', '', 'g'), 9);
    if exists (select 1 from public.docs d where d.col = new.col and d.id <> new.id and (
         (em <> '' and lower(btrim(coalesce(d.data->>'email', ''))) = em)
      or (char_length(ph) = 9 and right(regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g'), 9) = ph))) then
      raise exception 'duplicate registration' using errcode = '23505';
    end if;
    -- round 49: no privileged field from a visitor; the markers are set here
    if new.col = 'competitors' then
      ref := new.data->>'nomExpRef';
      x := null;
      if new.data->>'source' = 'expert' and coalesce(ref, '') ~ '^[A-Za-z0-9-]{4,40}$' then
        -- a competitor added by an expert application: that application exists for the same skill, was sent in the last two hours,
        -- and has fewer than four competitors so far
        select d.data into x from public.docs d where d.col = 'experts' and d.data->>'ref' = ref and d.data->>'skill' = new.data->>'skill'
          and d.updated_at > now() - interval '2 hours' order by d.updated_at desc limit 1;
        if x is not null then
          select count(*) into k from public.docs d where d.col = 'competitors' and d.data->>'source' = 'expert' and d.data->>'nomExpRef' = ref;
          if k >= 4 then x := null; end if;
        end if;
      end if;
      new.data := (new.data - strip) || jsonb_build_object('stage', 'eligibility', 'ref', right(regexp_replace(new.data->>'phone', '\D', '', 'g'), 4));
      if x is not null then
        new.data := new.data || jsonb_build_object('source', 'expert', 'nomBy', left(coalesce(x->>'nameAr', ''), 120), 'nomExpRef', ref,
                                                   'nomAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'));
      else
        new.data := new.data || '{"source":"public"}'::jsonb;
      end if;
    else
      ref := new.data->>'ref';
      new.data := (new.data - strip) || '{"status":"nominated","source":"public"}'::jsonb;
      if coalesce(ref, '') ~ '^[A-Za-z0-9-]{4,40}$' then new.data := new.data || jsonb_build_object('ref', ref); end if;
    end if;
  end if;
  return new;
end $function$;

-- ============ 9. old functions no page uses ============
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
    ('admin_create_user', 'admin_bulk', 'admin_set_password', 'staff_create', 'staff_set', 'acad_skill_get', 'acad_skill_put', 'acad_open', 'acad_me',
     'expert_sessions_get', 'flow_reduced', 'boq_assigned', 'equip_item', 'assoc_owns', 'prep_open', 'my_profile', 'my_grants', 'exam_clean', 'gen_temp_password') loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;

-- ============ 11. deleting a competitor: account off at once (round 48) + passport data removed ============
create or replace function public.comp_file_rm(p_cid text, p_path text) returns void
language plpgsql security definer set search_path = public as $function$
declare key text; url text;
begin
  if coalesce(p_path, '') !~ '^(c|shared)/[A-Za-z0-9_.-]{1,80}/[A-Za-z0-9_.-]{1,120}$' then return; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'files' and name = p_path) then return; end if;
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'storage_service_key' limit 1; exception when others then key := null; end;
  begin select nullif(s.decrypted_secret, '') into url from vault.decrypted_secrets s where s.name = 'project_url' limit 1; exception when others then url := null; end;
  url := coalesce(url, 'https://effqwcadqczxoruceymq.supabase.co');
  if key is not null then
    begin
      perform net.http_delete(url := rtrim(url, '/') || '/storage/v1/object/files/' || p_path,
                              headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'apikey', key));
      insert into public.comp_purge_log (cid, path, how) values (p_cid, p_path, 'api');
    exception when others then insert into public.comp_purge_log (cid, path, how) values (p_cid, p_path, 'api-error');
    end;
  else
    begin
      delete from storage.objects where bucket_id = 'files' and name = p_path;
      insert into public.comp_purge_log (cid, path, how) values (p_cid, p_path, 'sql');
    exception when others then insert into public.comp_purge_log (cid, path, how) values (p_cid, p_path, 'no-key');
    end;
  end if;
end $function$;
revoke all on function public.comp_file_rm(text, text) from public, anon, authenticated;

create or replace function public.comp_del_off() returns trigger
language plpgsql security definer set search_path = public as $function$
declare r record; p jsonb; k text; claims text;
begin
  if old.col <> 'competitors' then return null; end if;
  for r in select id from public.profiles where role = 'competitor' and cid = old.id and not off_swept loop
    update public.profiles set off_at = now(), updated_at = now() where id = r.id;
    perform public.comp_off_apply(r.id);
  end loop;
  -- round 49: passport data only (pp* fields of cprof__<cid>) and the passport image; everything else stays
  select d.data into p from public.docs d where d.col = 'flow' and d.id = 'cprof__' || old.id;
  if p is not null and exists (select 1 from jsonb_object_keys(p) x where x like 'pp%') then
    for k in select x from jsonb_object_keys(p) x where x like 'pp%' loop
      if jsonb_typeof(p->k) = 'object' then
        perform public.comp_file_rm(old.id, coalesce(nullif(p->k->>'path', ''), case when p->k->>'url' like '#sbfile:%' then substr(p->k->>'url', 9) end));
      end if;
    end loop;
    claims := current_setting('request.jwt.claims', true);
    perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
    update public.docs set data = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(p) e where e.key not like 'pp%')
      where col = 'flow' and id = 'cprof__' || old.id;
    perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  end if;
  return null;
end $function$;
revoke all on function public.comp_del_off() from public, anon, authenticated;
drop trigger if exists docs_zz_del_off_t on public.docs;
create trigger docs_zz_del_off_t after delete on public.docs for each row execute function public.comp_del_off();

-- ============ proof ============
select
  exists (select 1 from pg_policies where tablename = 'docs' and policyname = 'docs_public_register' and with_check like '%my_role() IS NULL%') as r1_register_visitors_only,
  (select prosrc like '%r in (''viewer'', ''assoc'')%' from pg_proc where proname = 'docs_derive') as r1_derive_viewer_untrusted,
  (select prosrc like '%''past'', ''birthDate'', ''xid'', ''nomExpRef'', ''source'', ''nomBy'', ''ref''%' from pg_proc where proname = 'comp_res_lock') as r2_res_lock_keys,
  (select prosrc like '%''birthDate''%' from pg_proc where proname = 'comp_lock') as r2_birthdate_lock,
  (select prosrc like '%submission closed%' and prosrc like '%exam_upload_ok%' from pg_proc where proname = 'docs_derive') as r2_prs_file_rule,
  (select prosrc like '%is_admin()%' from pg_proc where proname = 'acad_ready_put') as r3_ready_admin,
  (select prosrc like '%is_admin()%' from pg_proc where proname = 'acad_skill_put') as r3_skill_admin,
  (select prosrc like '%cut__%' and prosrc like '%''excluded'', ''ineligible''%' from pg_proc where proname = 'expert_guard') as r3_expert_res_lock,
  (select prosrc like '%''expert'', ''admin''%' from pg_proc where proname = 'acad_key_set') as r4_keys_no_od,
  (select prosrc like '%ro = ''od'' and pre is distinct from ''ses''%' from pg_proc where proname = 'acad_put') as r4_marks_no_od,
  exists (select 1 from pg_trigger where tgname = 'docs_zpart_sign_t') as r5_sign_trigger,
  (select prosrc like '%part_elig%' from pg_proc where proname = 'part_pick') as r7_pick_rule,
  exists (select 1 from pg_proc where proname = 'part_elig') as r7_elig_fn,
  (select prosrc like '%registration closed%' and prosrc like '%email format%' and prosrc like '%nomExpRef%' from pg_proc where proname = 'docs_reg_require') as r8_reg_rules,
  not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_create_user', 'admin_bulk', 'staff_create', 'exam_clean', 'gen_temp_password', 'acad_skill_get', 'my_profile')
              and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))) as r9_revoked,
  (select prosrc like '%cprof__%' and prosrc like '%comp_file_rm%' from pg_proc where proname = 'comp_del_off') as r11_passport_purge,
  exists (select 1 from pg_trigger where tgname = 'docs_zz_del_off_t') as r11_del_trigger;
