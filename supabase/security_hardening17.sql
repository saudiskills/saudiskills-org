-- =====================================================================
-- Round 17 (2 Dec 2026): knowledge and practical tests through a personal link.
-- At these stages the competitor has no account. The expert presses "send the links"; every active
-- competitor at the stage receives a link of his own. The link opens a page with the instructions, the test
-- starts only when he presses start, and the database alone keeps the time, stores the answers and decides
-- what the link may do. Only a hash of the link is stored. Rules:
--   * not started before the window closes: nothing is recorded and the expert's close gives zero;
--   * knowledge: when the time is over the attempt is closed with the answers given so far;
--   * practical: the time starts on download; a late hand-in keeps the existing automatic deduction, and no
--     hand-in is accepted after the window closes.
-- Needs rounds 12, 15 and 16. Safe to re-run.
-- =====================================================================
create table if not exists public.exam_links (tok_hash text primary key, cid text not null, n text not null, kind text not null check (kind in ('kt', 'pr')), at timestamptz not null default now());
create unique index if not exists exam_links_one on public.exam_links (cid, kind);
create table if not exists public.exam_tries (ip_hash text, at timestamptz not null default now());
create index if not exists exam_tries_i on public.exam_tries (at);
create table if not exists public.exam_sends (n text not null, kind text not null, at timestamptz not null default now(), by_email text, cnt int not null, opens timestamptz, primary key (n, kind, at));
alter table public.exam_links enable row level security;
alter table public.exam_tries enable row level security;
alter table public.exam_sends enable row level security;
revoke all on public.exam_links, public.exam_tries, public.exam_sends from public, anon, authenticated;

-- 'YYYY-MM-DDTHH:MM' typed by the expert is Riyadh time
create or replace function public.riyadh_ts(t text) returns timestamptz language plpgsql immutable as $$
begin
  if coalesce(t, '') !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}' then return null; end if;
  return (replace(left(t, 16), 'T', ' '))::timestamp at time zone 'Asia/Riyadh';
exception when others then return null; end $$;

-- a document written by the system on behalf of a visitor who has no rights on it
create or replace function public.sys_put(p_id text, p_data jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare claims text;
begin
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  insert into public.docs(col, id, data) values ('flow', p_id, p_data) on conflict (col, id) do update set data = excluded.data;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
end $$;
revoke all on function public.sys_put(text, jsonb) from public, anon, authenticated;

-- everything about a link, for the functions below (never returned to the visitor as is)
create or replace function public.exam_ctx(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare h text; l record; c jsonb; d jsonb; a jsonb; f timestamptz; t timestamptz; mins numeric; started timestamptz; dl timestamptz; st text; fin boolean; aid text;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{48}$' then return jsonb_build_object('state', 'na'); end if;
  h := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  select * into l from public.exam_links x where x.tok_hash = h;
  if l.tok_hash is null then return jsonb_build_object('state', 'na'); end if;
  select x.data into c from public.docs x where x.col = 'competitors' and x.id = l.cid;
  select x.data into d from public.docs x where x.col = 'flow' and x.id = (case l.kind when 'kt' then 'kt__' else 'prt__' end) || l.n;
  aid := (case l.kind when 'kt' then 'kta__' else 'prs__' end) || l.n || '__' || l.cid;
  select x.data into a from public.docs x where x.col = 'flow' and x.id = aid;
  fin := case l.kind when 'kt' then coalesce((a->>'done')::boolean, false) else (a ? 'file' and coalesce(a->>'at', '') <> '') end;
  st := null;
  if fin then st := 'done';
  elsif c is null or coalesce(c->>'status', 'active') <> 'active' or c->>'skill' is distinct from l.n
        or c->>'stage' is distinct from (case l.kind when 'kt' then 'knowledge' else 'practical' end) then st := 'na';
  elsif d is null then st := 'na';
  end if;
  f := public.riyadh_ts(d->>'from'); t := public.riyadh_ts(d->>'to');
  begin mins := (d->>'minutes')::numeric; exception when others then mins := null; end;
  begin started := (a->>'startedAt')::timestamptz; exception when others then started := null; end;
  if st is null then
    if f is null or t is null or coalesce(mins, 0) <= 0 then st := 'na';
    elsif started is null then
      st := case when coalesce(d->>'status', '') <> 'published' then 'na' when now() < f then 'before' when now() > t then 'after' else 'ready' end;
    elsif l.kind = 'kt' then
      dl := least(started + make_interval(secs => mins * 60), t);
      st := case when now() > dl + interval '60 seconds' or coalesce(d->>'status', '') in ('closed', 'final') then 'over' else 'running' end;
    else
      dl := started + make_interval(secs => mins * 60);
      st := case when now() > t or coalesce(d->>'status', '') <> 'published' then 'after' else 'running' end;
    end if;
  end if;
  return jsonb_build_object('state', st, 'h', h, 'cid', l.cid, 'n', l.n, 'kind', l.kind, 'aid', aid, 'c', c, 'd', d, 'a', a,
    'from', f, 'to', t, 'mins', mins, 'dl', dl, 'left', case when dl is null then null else floor(extract(epoch from dl - now())) end);
end $$;
revoke all on function public.exam_ctx(text) from public, anon, authenticated;

-- what the page shows
create or replace function public.exam_view(x jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st text := x->>'state'; d jsonb := x->'d'; a jsonb := x->'a'; out jsonb; fmt text := 'YYYY-MM-DD HH24:MI';
begin
  if st = 'na' or st is null then return jsonb_build_object('state', 'na'); end if;
  if st = 'over' then st := 'done'; end if;
  out := jsonb_build_object('state', st, 'kind', x->>'kind', 'skill', x->>'n', 'skillName', public.skill_name(x->>'n'), 'name', left(coalesce(x->'c'->>'nameAr', ''), 80),
    'from', to_char((x->>'from')::timestamptz at time zone 'Asia/Riyadh', fmt), 'to', to_char((x->>'to')::timestamptz at time zone 'Asia/Riyadh', fmt), 'minutes', x->'mins');
  if x->>'kind' = 'kt' then
    out := out || jsonb_build_object('count', coalesce(jsonb_array_length(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end), 0));
    if st = 'running' then
      out := out || jsonb_build_object('left', x->'left', 'choices', coalesce(a->'choices', '{}'::jsonb),
        'questions', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(d->'questions') q), '[]'::jsonb));
    end if;
  else
    out := out || jsonb_build_object('penPts', d->'penPts', 'penMin', d->'penMin', 'penMax', d->'penMax');
    if st = 'running' then
      out := out || jsonb_build_object('left', x->'left', 'file', coalesce(d->'file'->>'path', substr(coalesce(d->'file'->>'url', ''), 9)), 'fileName', left(coalesce(d->'file'->>'name', ''), 120), 'h', x->>'h');
    end if;
  end if;
  return out;
end $$;
revoke all on function public.exam_view(jsonb) from public, anon, authenticated;

create or replace function public.exam_info(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; ip text; k int;
begin
  x := public.exam_ctx(p_token);
  if x->>'state' = 'na' then      -- only wrong or dead links count against the visitor
    delete from public.exam_tries where at < now() - interval '1 day';
    ip := public.req_ip();
    select count(*) into k from public.exam_tries t where t.at > now() - interval '10 minutes' and (ip is null or t.ip_hash = ip);
    if k < 400 then insert into public.exam_tries(ip_hash) values (ip); end if;
    if k >= (case when ip is null then 300 else 20 end) then perform pg_sleep(1); end if;
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_info(text) from public;
grant execute on function public.exam_info(text) to anon, authenticated;

create or replace function public.exam_start(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  x := public.exam_ctx(p_token);
  if x->>'state' = 'ready' then
    if x->>'kind' = 'kt' then
      perform public.sys_put(x->>'aid', jsonb_build_object('cid', x->>'cid', 'n', x->>'n', 'startedAt', now_iso, 'choices', '{}'::jsonb, 'done', false, 'via', 'link'));
    else
      perform public.sys_put(x->>'aid', (case when jsonb_typeof(x->'a') = 'object' then x->'a' else '{}'::jsonb end) || jsonb_build_object('cid', x->>'cid', 'n', x->>'n', 'startedAt', now_iso, 'via', 'link'));
    end if;
    x := public.exam_ctx(p_token);
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_start(text) from public;
grant execute on function public.exam_start(text) to anon, authenticated;

-- answers: only the test's own questions and the four options are kept
create or replace function public.exam_clean(d jsonb, p_choices jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(q->>'id', p_choices->>(q->>'id')), '{}'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end) q
   where jsonb_typeof(p_choices) = 'object' and p_choices->>(q->>'id') in ('a', 'b', 'c', 'd')
$$;

-- p_done false: save while answering. p_done true: hand in.
create or replace function public.exam_save(p_token text, p_choices jsonb, p_done boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; a jsonb; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  if length(coalesce(p_choices, '{}'::jsonb)::text) > 20000 then return jsonb_build_object('state', 'na'); end if;
  x := public.exam_ctx(p_token);
  if x->>'kind' = 'kt' and x->>'state' = 'running' then
    a := (x->'a') || jsonb_build_object('choices', public.exam_clean(x->'d', coalesce(p_choices, '{}'::jsonb)));
    if p_done then a := a || jsonb_build_object('done', true, 'at', now_iso); end if;
    perform public.sys_put(x->>'aid', a);
    x := public.exam_ctx(p_token);
  elsif x->>'kind' = 'kt' and x->>'state' = 'over' then
    perform public.sys_put(x->>'aid', (x->'a') || jsonb_build_object('done', true, 'auto', true,
      'at', to_char((x->>'dl')::timestamptz at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
    x := public.exam_ctx(p_token);
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_save(text, jsonb, boolean) from public;
grant execute on function public.exam_save(text, jsonb, boolean) to anon, authenticated;

-- practical: the solution was uploaded under exam/<link hash>/<file>; record it
create or replace function public.exam_handin(p_token text, p_file text, p_label text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; path text; sz bigint; now_iso text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  x := public.exam_ctx(p_token);
  if x->>'kind' = 'pr' and x->>'state' = 'running' and coalesce(p_file, '') ~ '^[A-Za-z0-9._-]{1,80}\.(zip|rar|7z)$' then
    path := 'exam/' || (x->>'h') || '/' || p_file;
    select coalesce((o.metadata->>'size')::bigint, 0) into sz from storage.objects o where o.bucket_id = 'files' and o.name = path;
    if sz is not null then
      perform public.sys_put(x->>'aid', (x->'a') || jsonb_build_object('at', now_iso,
        'file', jsonb_build_object('name', left(regexp_replace(coalesce(nullif(trim(p_label), ''), p_file), '[<>"]', '', 'g'), 120), 'url', '#sbfile:' || path, 'path', path, 'size', sz)));
      x := public.exam_ctx(p_token);
    end if;
  end if;
  return public.exam_view(x);
end $$;
revoke all on function public.exam_handin(text, text, text) from public;
grant execute on function public.exam_handin(text, text, text) to anon, authenticated;

-- storage: the test file is readable while its window is open; a solution may be uploaded only under a started link
create or replace function public.exam_file_ok(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'flow' and d.id like 'prt\_\_%' and d.data->>'status' = 'published'
     and coalesce(d.data->'file'->>'path', substr(coalesce(d.data->'file'->>'url', ''), 9)) = p_name
     and now() between public.riyadh_ts(d.data->>'from') and public.riyadh_ts(d.data->>'to'))
$$;
create or replace function public.exam_upload_ok(p_hash text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.exam_links l
     join public.docs s on s.col = 'flow' and s.id = 'prs__' || l.n || '__' || l.cid
     join public.docs t on t.col = 'flow' and t.id = 'prt__' || l.n
     join public.docs c on c.col = 'competitors' and c.id = l.cid
    where l.tok_hash = p_hash and l.kind = 'pr' and coalesce(s.data->>'startedAt', '') <> '' and t.data->>'status' = 'published'
      and coalesce(c.data->>'status', 'active') = 'active' and c.data->>'stage' = 'practical'
      and now() <= public.riyadh_ts(t.data->>'to'))
$$;
revoke all on function public.exam_file_ok(text) from public;
revoke all on function public.exam_upload_ok(text) from public;
grant execute on function public.exam_file_ok(text) to anon;
grant execute on function public.exam_upload_ok(text) to anon;
drop policy if exists files_exam_read on storage.objects;
create policy files_exam_read on storage.objects for select to anon
  using (bucket_id = 'files' and public.exam_file_ok(name));
drop policy if exists files_exam_upload on storage.objects;
create policy files_exam_upload on storage.objects for insert to anon
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = 'exam'
              and lower(storage.extension(name)) in ('zip', 'rar', '7z')
              and public.exam_upload_ok((storage.foldername(name))[2]));

-- every 5 minutes: close knowledge attempts whose time is over, with the answers given so far
create or replace function public.exam_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; k int := 0; dl timestamptz;
begin
  for r in
    select a.id, a.data as a, t.data as d from public.docs a
      join public.docs t on t.col = 'flow' and t.id = 'kt__' || split_part(a.id, '__', 2)
     where a.col = 'flow' and a.id like 'kta\_\_%' and not coalesce((a.data->>'done')::boolean, false) and coalesce(a.data->>'startedAt', '') <> ''
  loop
    begin
      dl := least((r.a->>'startedAt')::timestamptz + make_interval(secs => (r.d->>'minutes')::numeric * 60), coalesce(public.riyadh_ts(r.d->>'to'), 'infinity'::timestamptz));
      if now() > dl + interval '90 seconds' then
        update public.docs set data = data || jsonb_build_object('done', true, 'auto', true, 'at', to_char(dl at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))
          where col = 'flow' and id = r.id;
        k := k + 1;
      end if;
    exception when others then null; end;
  end loop;
  return k;
end $$;
revoke all on function public.exam_sweep() from public, anon, authenticated;
do $$ begin perform cron.unschedule('ss-exam-sweep'); exception when others then null; end $$;
select cron.schedule('ss-exam-sweep', '*/5 * * * *', 'select public.exam_sweep()');

-- ---------- sending the links ----------
create or replace function public.exam_may(p_n text, p_kind text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_kind in ('kt', 'pr') and coalesce(p_n, '') ~ '^[A-Za-z0-9]{1,8}$'
     and (public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())))
$$;
revoke all on function public.exam_may(text, text) from public, anon, authenticated;

create or replace function public.exam_plan(p_n text, p_kind text, out d jsonb, out issues text[])
language plpgsql stable security definer set search_path = public as $$
begin
  issues := array[]::text[];
  select x.data into d from public.docs x where x.col = 'flow' and x.id = (case p_kind when 'kt' then 'kt__' else 'prt__' end) || p_n;
  if d is null or coalesce(d->>'status', '') <> 'published' then issues := issues || 'unpublished'::text; return; end if;
  if public.riyadh_ts(d->>'from') is null or public.riyadh_ts(d->>'to') is null or public.riyadh_ts(d->>'to') <= public.riyadh_ts(d->>'from') then issues := issues || 'window'::text;
  elsif public.riyadh_ts(d->>'to') <= now() then issues := issues || 'past'::text; end if;
  if coalesce(d->>'minutes', '') !~ '^[0-9]+(\.[0-9]+)?$' or (d->>'minutes')::numeric <= 0 then issues := issues || 'minutes'::text; end if;
  if p_kind = 'kt' and coalesce(jsonb_array_length(case when jsonb_typeof(d->'questions') = 'array' then d->'questions' else '[]'::jsonb end), 0) = 0 then issues := issues || 'questions'::text; end if;
  if p_kind = 'pr' and coalesce(d->'file'->>'path', substr(coalesce(d->'file'->>'url', ''), 9), '') = '' then issues := issues || 'file'::text; end if;
end $$;
revoke all on function public.exam_plan(text, text) from public, anon, authenticated;

create or replace function public.exam_send_info(p_n text, p_kind text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p record; k int; last record; stg text := case p_kind when 'kt' then 'knowledge' else 'practical' end;
begin
  if not coalesce(public.exam_may(p_n, p_kind), false) then return jsonb_build_object('ok', false); end if;
  select * into p from public.exam_plan(p_n, p_kind);
  select count(*) into k from public.ws_rcpt(p_n, stg);
  select * into last from public.exam_sends s where s.n = p_n and s.kind = p_kind order by s.at desc limit 1;
  return jsonb_build_object('ok', true, 'count', k, 'issues', to_jsonb(p.issues), 'left', public.mail_left(), 'sentAt', last.at, 'sentCnt', last.cnt,
    'from', p.d->>'from', 'to', p.d->>'to', 'minutes', p.d->'minutes',
    'questions', coalesce(jsonb_array_length(case when jsonb_typeof(p.d->'questions') = 'array' then p.d->'questions' else '[]'::jsonb end), 0));
end $$;
revoke all on function public.exam_send_info(text, text) from public, anon;
grant execute on function public.exam_send_info(text, text) to authenticated;

create or replace function public.exam_send(p_n text, p_kind text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare p record; k int; api_key text; r record; tok text; arr jsonb := '[]'::jsonb; me text; stg text := case p_kind when 'kt' then 'knowledge' else 'practical' end;
  skn text; body text; subj text; f text; t text; n_q int;
begin
  if not coalesce(public.exam_may(p_n, p_kind), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into p from public.exam_plan(p_n, p_kind);
  if array_length(p.issues, 1) is not null then return jsonb_build_object('ok', false, 'reason', 'incomplete', 'issues', to_jsonb(p.issues)); end if;
  select count(*) into k from public.ws_rcpt(p_n, stg);
  if k = 0 then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if public.mail_left() < k then return jsonb_build_object('ok', false, 'reason', 'cap', 'left', public.mail_left(), 'count', k); end if;
  begin select s.decrypted_secret into api_key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then api_key := null; end;
  if coalesce(api_key, '') = '' then return jsonb_build_object('ok', false, 'reason', 'mail'); end if;
  skn := p_n || coalesce(' ' || public.skill_name(p_n), '');
  f := to_char(public.riyadh_ts(p.d->>'from') at time zone 'Asia/Riyadh', 'DD/MM/YYYY HH24:MI'); t := to_char(public.riyadh_ts(p.d->>'to') at time zone 'Asia/Riyadh', 'DD/MM/YYYY HH24:MI');
  n_q := coalesce(jsonb_array_length(case when jsonb_typeof(p.d->'questions') = 'array' then p.d->'questions' else '[]'::jsonb end), 0);
  subj := (case p_kind when 'kt' then 'الاختبار المعرفي' else 'الاختبار العملي' end) || ' – المهارات السعودية';
  for r in select * from public.ws_rcpt(p_n, stg) order by cid loop
    tok := encode(gen_random_bytes(24), 'hex');
    delete from public.exam_links where cid = r.cid and kind = p_kind;
    insert into public.exam_links(tok_hash, cid, n, kind) values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), r.cid, p_n, p_kind);
    body := '<p>موعد ' || (case p_kind when 'kt' then 'الاختبار المعرفي' else 'الاختبار العملي' end) || ' لمهارة ' || public.esc_html(skn) || ':</p>'
         || '<table style="border-collapse:collapse;margin:12px 0" cellpadding="8">'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">يفتح</td><td style="border:1px solid #d9d6ea" dir="ltr">' || f || '</td></tr>'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">يغلق</td><td style="border:1px solid #d9d6ea" dir="ltr">' || t || '</td></tr>'
         || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">المدة</td><td style="border:1px solid #d9d6ea">' || (p.d->>'minutes') || ' دقيقة</td></tr>'
         || case when p_kind = 'kt' then '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">عدد الأسئلة</td><td style="border:1px solid #d9d6ea">' || n_q || '</td></tr>' else '' end
         || '</table>'
         || case when p_kind = 'kt' then '<p>يبدأ الوقت عند الضغط على «ابدأ» ولا يتوقف. من لم يؤدِّ الاختبار قبل الإغلاق تُسجَّل درجته صفراً.</p>'
                 else '<p>يبدأ الوقت عند تحميل ملف الاختبار ولا يتوقف، ويُرفع الحل من الرابط نفسه. التأخير عن المدة يُخصم من الدرجة، ومن لم يسلّم قبل الإغلاق تُسجَّل درجته صفراً.</p>' end
         || '<p><a href="https://saudiskills.org/#exam-' || tok || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">رابط الاختبار</a></p>'
         || '<p style="color:#6b6790;font-size:13px">هذا رابطك الشخصي، فلا تشاركه مع أحد.<br><span dir="ltr" style="word-break:break-all">https://saudiskills.org/#exam-' || tok || '</span></p>';
    arr := arr || jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(r.email), 'subject', subj, 'html', public.mail_wrap(r.name, body));
    if jsonb_array_length(arr) >= 100 then
      perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr, headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
      arr := '[]'::jsonb;
    end if;
  end loop;
  if jsonb_array_length(arr) > 0 then
    perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr, headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
  end if;
  select lower(pr.email) into me from public.profiles pr where pr.id = auth.uid();
  insert into public.exam_sends(n, kind, by_email, cnt, opens) values (p_n, p_kind, me, k, public.riyadh_ts(p.d->>'from'));
  insert into public.mail_log(kind, n, st, cnt) values ('exam_' || p_kind, p_n, stg, k);
  return jsonb_build_object('ok', true, 'sent', k);
end $$;
revoke all on function public.exam_send(text, text) from public, anon;
grant execute on function public.exam_send(text, text) to authenticated;
