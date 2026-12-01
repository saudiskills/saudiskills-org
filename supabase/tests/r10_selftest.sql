-- =====================================================================
-- Security hardening, round 10 (1 Dec 2026) — independent security review. Safe to re-run.
-- =====================================================================

-- ---------- 1. document ids can never carry quotes, markup or spaces ----------
alter table public.docs drop constraint if exists docs_id_fmt;
alter table public.docs add constraint docs_id_fmt check (id !~ '[''"<>&\\`[:space:]]' and length(id) between 1 and 200);

-- ---------- 5. registration limits per visitor address (hashed, kept one day) ----------
alter table public.reg_tries add column if not exists ip_hash text;
create index if not exists reg_tries_ip_i on public.reg_tries (ip_hash, at);
create or replace function public.req_ip() returns text
language plpgsql stable security definer set search_path = public as $$
declare h json; v text;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then h := null; end;
  if h is null then return null; end if;
  v := nullif(trim(split_part(coalesce(h->>'cf-connecting-ip', h->>'x-real-ip', ''), ',', 1)), '');
  if v is null then return null; end if;
  return md5('ss:' || v);
end $$;
revoke all on function public.req_ip() from public, anon, authenticated;

-- ---------- 1, 5, 7, 15, 17. derive trigger ----------
create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role','raw'];
  keep jsonb; who jsonb; ip text; api boolean; untrusted boolean; n int; ex boolean := false; t jsonb; mins numeric; started timestamptz;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  seg := string_to_array(new.id, '__'); pre := seg[1];
  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  untrusted := api and (r is null or r = 'competitor');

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
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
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
      if n >= 6 then raise exception 'too many registrations, try later'; end if;
      select count(*) into n from public.reg_tries where ip_hash = ip;
      if n >= 30 then raise exception 'too many registrations, try later'; end if;
    end if;
    select count(*) into n from public.reg_tries where at > now() - interval '10 minutes';
    if n >= (case when ip is null then 60 else 240 end) then raise exception 'too many registrations, try later'; end if;
    insert into public.reg_tries(ip_hash) values (ip);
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
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso());
    else
      keep := old.data;
      if not (old.data ? 'startedAt') then keep := keep || jsonb_build_object('startedAt', public.now_iso()); end if;
      if new.data ? 'file' and (new.data->'file') is distinct from (old.data->'file') then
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
end $$;


-- ---------- 6. expert guard: approvals, activation, competitors' attempts ----------
create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text; cur text;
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
    elsif pre in ('train', 'fin', 'act', 'exreq', 'ex') or (pre = 'cut' and split_part(new.id, '__', 3) <> 'knowledge') then
      -- round 10: the expert submits; approving or rejecting belongs to the administrator / delegate
      select d.data->>'status' into cur from public.docs d where d.col = 'flow' and d.id = new.id;
      if new.data->>'status' in ('approved', 'rejected') and new.data->>'status' is distinct from cur then
        new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(cur, case when pre in ('train', 'fin', 'cut') then 'draft' else 'pending' end)));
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
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;

-- the expert does not delete competitors' attempts or submissions
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col not in ('audit','competitors','experts')
         and not (col = 'flow' and split_part(id,'__',1) in ('kta','prs'))
         and public.expert_may_write(col, id, skill));
revoke execute on function public.expert_may_write(text,text,text) from anon;

-- ---------- 3. published files: each role gets only the files shared with it ----------
create or replace function public.my_files() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(f), '[]'::jsonb)
  from public.docs d, jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) f
  where d.col = 'flow' and d.id = 'files'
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
$$;
revoke all on function public.my_files() from public, anon;
grant execute on function public.my_files() to authenticated;

-- ---------- 2. competitor: own slice of the final evaluation only ----------
create or replace function public.my_docs() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'data',
           jsonb_build_object('comp', d.data->'comp', 'from', d.data->'from', 'days', d.data->'days', 'hours', d.data->'hours', 'status', d.data->'status')
           || case when d.data->>'status' = 'approved'
                   then jsonb_build_object('scheme', coalesce(d.data->'scheme', '[]'::jsonb),
                                           'marks', jsonb_strip_nulls(jsonb_build_object(public.my_cid(), d.data->'marks'->public.my_cid())))
                   else '{}'::jsonb end)), '[]'::jsonb)
  from public.docs d
  where public.my_role() = 'competitor' and public.my_cid() is not null
    and d.col = 'flow' and split_part(d.id,'__',1) = 'fin' and d.skill = any(public.my_skills())
$$;
revoke all on function public.my_docs() from public, anon;
grant execute on function public.my_docs() to authenticated;

-- competitor reads a fixed list of shared documents (anything new is hidden until listed here)
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and skill is null and id in ('reg','events','hosts','trset','spset','tpl_cv'))
       or (col = 'flow' and cid is null and skill = any(public.my_skills()) and split_part(id,'__',1) in ('ann','train','sp','wsk','ws'))
       or (col = 'flow' and split_part(id,'__',1) = 'fread')
       or (col = 'flow' and split_part(id,'__',1) in ('kt','prt') and skill = any(public.my_skills())
           and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))));

-- expert: the files list itself is hidden (served filtered by my_files)
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col not in ('natlist','boq') or (skill is not null and public.prep_open(skill)))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));

-- ---------- 4, 20. storage: visitors upload to their own small bucket; files open by reference or by the filtered list ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('reg', 'reg', false, 10485760,
        array['application/pdf','image/jpeg','image/png','image/webp','application/msword',
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.public_upload_ok() returns boolean
language sql volatile security definer set search_path = public as
$$ select (select count(*) from storage.objects o where o.bucket_id in ('files','reg') and o.owner is null and o.created_at > now() - interval '10 minutes') < 120
      and (select count(*) from storage.objects o where o.bucket_id in ('files','reg') and o.owner is null and o.created_at > now() - interval '1 day') < 1500 $$;
revoke all on function public.public_upload_ok() from public;
grant execute on function public.public_upload_ok() to anon;

drop policy if exists files_upload_public on storage.objects;
create policy files_upload_public on storage.objects for insert to anon
  with check (bucket_id = 'reg' and (storage.foldername(name))[1] = 'reg'
              and lower(storage.extension(name)) in ('pdf','jpg','jpeg','png','webp','doc','docx')
              and public.public_upload_ok());

drop policy if exists files_read_staff on storage.objects;
create policy files_read_staff on storage.objects for select to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('admin','od'));

drop policy if exists files_read_ref on storage.objects;
create policy files_read_ref on storage.objects for select to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('expert','competitor')
         and (exists (select 1 from public.docs d where position(objects.name in d.data::text) > 0)
              or position(objects.name in public.my_files()::text) > 0));

drop policy if exists files_delete_staff on storage.objects;
create policy files_delete_staff on storage.objects for delete to authenticated
  using (bucket_id in ('files','reg') and public.my_role() in ('admin','od'));

-- ---------- 12. change log written by the database itself ----------
create table if not exists public.docs_log (
  id bigserial primary key, at timestamptz not null default now(),
  uid uuid, role text, op text, col text, doc_id text, changed text[]);
create index if not exists docs_log_at_i on public.docs_log (at);
alter table public.docs_log enable row level security;
revoke all on public.docs_log from anon, authenticated;

create or replace function public.docs_log_f() returns trigger
language plpgsql security definer set search_path = public as $$
declare ch text[];
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return null; end if;   -- SQL editor / scheduled jobs
  if tg_op = 'UPDATE' then
    if new.data is not distinct from old.data then return null; end if;
    ch := array(select k from jsonb_object_keys(coalesce(old.data, '{}'::jsonb) || coalesce(new.data, '{}'::jsonb)) k
                where old.data->k is distinct from new.data->k limit 40);
  end if;
  insert into public.docs_log(uid, role, op, col, doc_id, changed)
  values (auth.uid(), coalesce(public.my_role(), 'anon'), tg_op,
          case when tg_op = 'DELETE' then old.col else new.col end,
          case when tg_op = 'DELETE' then old.id else new.id end, ch);
  return null;
end $$;
revoke all on function public.docs_log_f() from public, anon, authenticated;
drop trigger if exists docs_zz_log_t on public.docs;
create trigger docs_zz_log_t after insert or update or delete on public.docs
  for each row execute function public.docs_log_f();

create or replace function public.admin_log(p_limit int default 200, p_col text default null, p_doc text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
            select l.at, l.uid, p.email, l.role, l.op, l.col, l.doc_id, l.changed
            from public.docs_log l left join public.profiles p on p.id = l.uid
            where (p_col is null or l.col = p_col) and (p_doc is null or l.doc_id = p_doc)
            order by l.id desc limit least(greatest(coalesce(p_limit, 200), 1), 2000)) x);
end $$;
revoke all on function public.admin_log(int, text, text) from public, anon;
grant execute on function public.admin_log(int, text, text) to authenticated;

do $$ begin
  perform cron.unschedule('ss-log-trim');
exception when others then null; end $$;
select cron.schedule('ss-log-trim', '20 0 * * 0', $$delete from public.docs_log where at < now() - interval '12 months'$$);

-- ---------- 14. request tracking: at most 10 wrong attempts per e-mail per day ----------
do $$ declare s text; begin
  select pg_get_functiondef('public.track_lookup(text,text)'::regprocedure) into s;
  if position('interval ''1 day'' and' in s) = 0 and position('n >= 10' in s) = 0 then
    s := replace(s, 'if n >= 5 then return null; end if;',
                    'if n >= 5 then return null; end if;' || chr(10) ||
                    '  select count(*) into n from public.track_tries where email = e and at > now() - interval ''1 day'';' || chr(10) ||
                    '  if n >= 10 then return null; end if;');
    execute s;
  end if;
end $$;

-- ---------- 16. an expert account takes its skills only from APPROVED expert records ----------
do $$ declare s text; begin
  select pg_get_functiondef('public.admin_bulk(uuid[],text,text,text[])'::regprocedure) into s;
  if position('''approved''' in s) = 0 then
    s := replace(s, 'lower(d.data->>''email'') = lower(t.email) and coalesce(d.data->>''skill'', '''') <> '''';',
                    'lower(d.data->>''email'') = lower(t.email) and coalesce(d.data->>''skill'', '''') <> '''' and d.data->>''status'' = ''approved'';');
    execute s;
  end if;
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('d.data->>''status'' = ''approved''' in s) = 0 then
    s := replace(s, 'lower(d.data->>''email'') = e and coalesce(d.data->>''skill'','''') <> '''';',
                    'lower(d.data->>''email'') = e and coalesce(d.data->>''skill'','''') <> '''' and d.data->>''status'' = ''approved'';');
    execute s;
  end if;
end $$;

-- ---------- 19. leftovers of the removed agent channel (none expected) ----------
drop function if exists public.agent_push_tasks(text, jsonb);
drop function if exists public.admin_new_agent_token();
drop function if exists public.admin_agent_status();
drop function if exists public.admin_agent_revoke();
drop table if exists public.agent_channel;

do $$
declare r text := ''; ad uuid; ex uuid; cu uuid := gen_random_uuid(); c5 text; c9 text; n int; t text; j jsonb;
  cl_ex text; cl_cu text; cl_ad text;
begin
  select id into ad from public.profiles where role = 'admin' limit 1;
  select id into ex from public.profiles where role = 'expert' and '05' = any(skills) limit 1;
  select id into c5 from public.docs where col = 'competitors' and skill = '05' limit 1;
  select id into c9 from public.docs where col = 'competitors' and skill <> '05' limit 1;
  insert into auth.users(id, email, instance_id, aud, role) values (cu, 'zz-test@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, role, skills, cid, active, must_change) values (cu, 'zz-test@example.com', 'competitor', array['05'], c5, true, false)
    on conflict (id) do update set role = 'competitor', skills = array['05'], cid = excluded.cid, active = true, must_change = false;
  update public.profiles set active = true, must_change = false where id = ex;
  cl_ex := json_build_object('sub', ex, 'role', 'authenticated')::text;
  cl_cu := json_build_object('sub', cu, 'role', 'authenticated')::text;
  cl_ad := json_build_object('sub', ad, 'role', 'authenticated')::text;
  -- fixtures (as SQL editor)
  insert into public.docs(col,id,data) values
    ('flow','xprof__05','{"passport":"X"}'),
    ('flow','fin__05', jsonb_build_object('status','approved','from','2027-01-01','days',2,'file','F','judges','["a"]'::jsonb,'scheme','[{"a":1}]'::jsonb,'marks', jsonb_build_object(c5,'{"m":1}'::jsonb,'other','{"m":2}'::jsonb))),
    ('flow','kta__05__'||c5,'{"done":true,"choices":{"q":"a"}}'),
    ('flow','prs__05__'||c5,'{"file":{"url":"#sbfile:c/x"},"at":"T1","startedAt":"T0"}')
  on conflict (col,id) do update set data = excluded.data;
  update public.docs set data = jsonb_build_object('list', jsonb_build_array(
      jsonb_build_object('id','f1','title','exp05','aud','{"exp":true,"comp":false}'::jsonb,'skills','["05"]'::jsonb,'file','{"url":"#sbfile:shared/aaa/x.pdf"}'::jsonb),
      jsonb_build_object('id','f2','title','exp99','aud','{"exp":true,"comp":false}'::jsonb,'skills','["99"]'::jsonb),
      jsonb_build_object('id','f3','title','compall','aud','{"exp":false,"comp":true}'::jsonb,'skills','"all"'::jsonb),
      jsonb_build_object('id','f4','title','expired','aud','{"exp":true,"comp":true}'::jsonb,'skills','"all"'::jsonb,'exp','2020-01-01')))
    where col = 'flow' and id = 'files';

  ---------------- expert ----------------
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin insert into public.docs(col,id,data) values ('flow','ex__'||c5||'__''x','{"status":"pending"}'); r := r || ' T1:FAIL-inserted';
  exception when others then r := r || ' T1:' || sqlerrm; end;
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin insert into public.docs(col,id,data) values ('competitors','zzt1','{"skill":"05<b>","nameAr":"t"}'); r := r || ' T7:FAIL';
  exception when others then r := r || ' T7:' || sqlerrm; end;
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin
    update public.docs set data = data || '{"activated":true,"actAt":"now"}' where col = 'competitors' and id = c5;
    insert into public.docs(col,id,data) values ('flow','train__05','{"status":"approved","approvedBy":"me","weeks":[]}') on conflict (col,id) do update set data = excluded.data;
    insert into public.docs(col,id,data) values ('flow','cut__05__knowledge','{"status":"approved","cut":60}') on conflict (col,id) do update set data = excluded.data;
    insert into public.docs(col,id,data) values ('flow','cut__05__practical','{"status":"approved","cut":60}') on conflict (col,id) do update set data = excluded.data;
    insert into public.docs(col,id,data) values ('flow','act__'||c5,'{"status":"approved"}') on conflict (col,id) do update set data = excluded.data;
    insert into public.docs(col,id,data) values ('flow','fread__f1','{"who":{"exp:05":"x","exp:99":"x","comp:zz":"x"}}') on conflict (col,id) do update set data = excluded.data;
    update public.docs set data = '{"done":false,"choices":{}}' where col = 'flow' and id = 'kta__05__'||c5;
    update public.docs set data = '{"raw":80,"file":{"url":"evil"},"at":"T9"}' where col = 'flow' and id = 'prs__05__'||c5;
    delete from public.docs where col = 'flow' and id in ('kta__05__'||c5, 'prs__05__'||c5); get diagnostics n = row_count; r := r || ' T9del=' || n;
    select count(*) into n from public.docs where col = 'flow' and id = 'files'; r := r || ' T6files=' || n;
    select jsonb_agg(f->>'id') into j from jsonb_array_elements(public.my_files()) f; r := r || ' T6my=' || coalesce(j::text,'[]');
  exception when others then r := r || ' EXPERT-ERR:' || sqlerrm; end;
  reset role;
  select data->>'activated' into t from public.docs where col='competitors' and id=c5; r := r || ' T2act=' || coalesce(t,'null');
  select data->>'status' into t from public.docs where col='flow' and id='train__05'; r := r || ' T3train=' || coalesce(t,'null');
  select data->>'status' into t from public.docs where col='flow' and id='cut__05__knowledge'; r := r || ' T4k=' || coalesce(t,'null');
  select data->>'status' into t from public.docs where col='flow' and id='cut__05__practical'; r := r || ' T5p=' || coalesce(t,'null');
  select data->>'status' into t from public.docs where col='flow' and id='act__'||c5; r := r || ' T5act=' || coalesce(t,'null');
  select (select string_agg(k, ',' order by k) from jsonb_object_keys(data->'who') k) into t from public.docs where col='flow' and id='fread__f1'; r := r || ' T8who=' || coalesce(t,'null');
  select data::text into t from public.docs where col='flow' and id='kta__05__'||c5; r := r || ' T10kta=' || t;
  select data::text into t from public.docs where col='flow' and id='prs__05__'||c5; r := r || ' T10prs=' || t;

  ---------------- competitor ----------------
  perform set_config('request.jwt.claims', cl_cu, true); set local role authenticated;
  begin
    select count(*) into n from public.docs where col='flow' and split_part(id,'__',1) in ('xprof','fin','files','roles','cut'); r := r || ' T11hidden=' || n;
    select count(*) into n from public.docs where col='flow'; r := r || ' T11flowvisible=' || n;
    r := r || ' T12=' || public.my_docs()::text;
    select jsonb_agg(f->>'id') into j from jsonb_array_elements(public.my_files()) f; r := r || ' T16my=' || coalesce(j::text,'[]');
    update public.docs set data = data || '{"skill":"99","stage":"qualified"}' where col='competitors' and id=c5;
    insert into public.docs(col,id,data) values ('flow','fread__f3', jsonb_build_object('who', jsonb_build_object('comp:'||c5,'x','exp:05','x'))) on conflict (col,id) do update set data = excluded.data;
  exception when others then r := r || ' COMP-ERR:' || sqlerrm; end;
  perform set_config('request.jwt.claims', cl_cu, true); set local role authenticated;
  begin insert into public.docs(col,id,data) values ('flow','cpp__'||c5,'{"on":true}') on conflict (col,id) do update set data = excluded.data; r := r || ' T14:FAIL';
  exception when others then r := r || ' T14:' || sqlerrm; end;
  reset role;
  select skill || '/' || (data->>'skill') || '/' || coalesce(data->>'stage','') into t from public.docs where col='competitors' and id=c5; r := r || ' T13=' || t;
  select (select string_agg(k, ',' order by k) from jsonb_object_keys(data->'who') k) into t from public.docs where col='flow' and id='fread__f3'; r := r || ' T15who=' || coalesce(t,'null');

  ---------------- visitor ----------------
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.9"}', true); set local role anon;
  begin
    insert into public.docs(col,id,data) values ('competitors','zzanon0','{"skill":"05","nameAr":"t","email":"zz0@example.com","cvUrl":"https://evil.example/x","stage":"final","activated":true}');
    r := r || ' T17ins=ok';
  exception when others then r := r || ' T17:' || sqlerrm; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin insert into public.docs(col,id,data) values ('competitors','zzanonbig', jsonb_build_object('skill','05','email','zzb@example.com','x', repeat('a', 40000))); r := r || ' T17big:FAIL';
  exception when others then r := r || ' T17big:' || sqlerrm; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin
    for n in 1..6 loop insert into public.docs(col,id,data) values ('competitors','zzanon'||n, jsonb_build_object('skill','05','email','zz'||n||'@example.com')); end loop;
    r := r || ' T18:FAIL-7-allowed';
  exception when others then r := r || ' T18(n=' || n || '):' || sqlerrm; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.10"}', true); set local role anon;
  begin insert into public.docs(col,id,data) values ('competitors','zzother','{"skill":"05","email":"zzo@example.com"}'); r := r || ' T18other=ok';
  exception when others then r := r || ' T18other:' || sqlerrm; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin select count(*) into n from public.docs where col <> 'flow' or id not in ('reg','events'); r := r || ' T19anonread=' || n;
        perform public.my_files(); r := r || ' T19:FAIL-my_files';
  exception when others then r := r || ' T19:' || sqlerrm; end;
  reset role;
  select (data ? 'cvUrl')::text || '/' || (data->>'stage') || '/' || coalesce(data->>'activated','null') into t from public.docs where col='competitors' and id='zzanon0'; r := r || ' T17=' || coalesce(t,'null');

  ---------------- administrator ----------------
  perform set_config('request.jwt.claims', cl_ad, true); set local role authenticated;
  begin
    update public.docs set data = data || '{"status":"approved"}' where col='flow' and id='train__05';
    update public.docs set data = data || '{"activated":true}' where col='competitors' and id=c5;
    select jsonb_array_length(public.admin_log(500)) into n; r := r || ' T20log=' || n;
    select count(*) into n from jsonb_array_elements(public.admin_log(500)) x where x->>'role' = 'expert' and x->>'doc_id' = c5 ; r := r || ' T20expertlog=' || n;
    select jsonb_array_length(public.my_files()) into n; r := r || ' T20adminfiles=' || n;
  exception when others then r := r || ' ADMIN-ERR:' || sqlerrm; end;
  reset role;
  select data->>'status' into t from public.docs where col='flow' and id='train__05'; r := r || ' T20train=' || t;
  select data->>'activated' into t from public.docs where col='competitors' and id=c5; r := r || ' T20act=' || t;
  select position('n >= 10' in pg_get_functiondef('public.track_lookup(text,text)'::regprocedure))::text || '/' ||
         position('''approved''' in pg_get_functiondef('public.admin_bulk(uuid[],text,text,text[])'::regprocedure))::text || '/' ||
         position('d.data->>''status'' = ''approved''' in pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure))::text into t;
  r := r || ' PATCH=' || t;
  raise exception 'TEST (rolled back): %', r;
end $$;
