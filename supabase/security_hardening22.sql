-- =====================================================================
-- Round 22 (2 Dec 2026): large files of the approved experts go to the secretariat's own Google Drive.
-- The secretariat's Google account is connected once by the administrator. Its refresh token and the client
-- secret live only in Supabase Vault ( drive_refresh_token , google_client_secret ) and never reach a browser.
-- The database opens an upload session with Google and hands the browser the session address only; the file
-- itself travels from the browser straight to Google.
-- Needs the Vault secret  google_client_secret  (added by the administrator). Safe to re-run.
-- =====================================================================
create extension if not exists http with schema extensions;

create table if not exists public.drive_state (k text primary key, v text, at timestamptz not null default now());
alter table public.drive_state enable row level security;
revoke all on public.drive_state from anon, authenticated;
create table if not exists public.drive_log (id bigserial primary key, at timestamptz not null default now(), uid uuid, n text, op text, name text, size bigint, file_id text);
create index if not exists drive_log_at_i on public.drive_log (at);
alter table public.drive_log enable row level security;
revoke all on public.drive_log from anon, authenticated;

create or replace function public.drive_set(p_k text, p_v text) returns void
language sql security definer set search_path = public as
$$ insert into public.drive_state(k, v, at) values (p_k, p_v, now()) on conflict (k) do update set v = excluded.v, at = now() $$;
revoke all on function public.drive_set(text, text) from public, anon, authenticated;

create or replace function public.drive_connected() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from vault.decrypted_secrets s where s.name = 'drive_refresh_token')
      and exists (select 1 from vault.decrypted_secrets s where s.name = 'google_client_secret')
      and exists (select 1 from public.drive_state where k = 'cid') $$;
revoke all on function public.drive_connected() from public, anon, authenticated;

-- who may use the secretariat's Drive for a skill: administrator, delegate, or the approved expert of that skill
create or replace function public.drive_may(p_n text) returns boolean
language sql stable security definer set search_path = public as
$$ select coalesce(public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())), false) $$;
revoke all on function public.drive_may(text) from public, anon, authenticated;

create or replace function public.drive_status() returns jsonb
language sql stable security definer set search_path = public as
$$ select jsonb_build_object('connected', coalesce(public.my_role(), '') in ('admin', 'od', 'expert') and public.drive_connected(),
     'secret', case when public.my_role() = 'admin' then exists (select 1 from vault.decrypted_secrets s where s.name = 'google_client_secret') end,
     'at', case when public.my_role() in ('admin', 'od') then (select at from public.drive_state where k = 'cid') end) $$;
revoke all on function public.drive_status() from public, anon;
grant execute on function public.drive_status() to authenticated;

-- one-time connection by the administrator: the code Google returns is exchanged here, and the refresh token goes to Vault
create or replace function public.drive_connect(p_code text, p_cid text, p_redirect text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare sec text; st int; body jsonb; rt text; sid uuid;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return 'forbidden'; end if;
  if coalesce(p_code, '') = '' or coalesce(p_cid, '') !~ '^[0-9A-Za-z._-]{10,200}$' or coalesce(p_redirect, '') not in ('https://saudiskills.org/', 'https://www.saudiskills.org/') then return 'invalid'; end if;
  select s.decrypted_secret into sec from vault.decrypted_secrets s where s.name = 'google_client_secret' limit 1;
  if coalesce(sec, '') = '' then return 'nosecret'; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '20');
  select h.status, h.content::jsonb into st, body from extensions.http(('POST', 'https://oauth2.googleapis.com/token', null, 'application/x-www-form-urlencoded',
    'grant_type=authorization_code&code=' || extensions.urlencode(p_code) || '&client_id=' || extensions.urlencode(p_cid) || '&client_secret=' || extensions.urlencode(sec) || '&redirect_uri=' || extensions.urlencode(p_redirect))::extensions.http_request) h;
  if st <> 200 then return 'google:' || coalesce(body->>'error', st::text); end if;
  rt := body->>'refresh_token';
  if coalesce(rt, '') = '' then return 'norefresh'; end if;
  select s.id into sid from vault.secrets s where s.name = 'drive_refresh_token' limit 1;
  if sid is null then perform vault.create_secret(rt, 'drive_refresh_token', 'Google Drive of the secretariat (set by the site)');
  else perform vault.update_secret(sid, rt); end if;
  perform public.drive_set('cid', p_cid);
  perform public.drive_set('tok', body->>'access_token');
  perform public.drive_set('exp', (extract(epoch from now())::bigint + coalesce((body->>'expires_in')::int, 3000))::text);
  delete from public.drive_state where k = 'root' or k like 'f:%';
  return 'ok';
end $$;
revoke all on function public.drive_connect(text, text, text) from public, anon;
grant execute on function public.drive_connect(text, text, text) to authenticated;

create or replace function public.drive_token() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; ex bigint; sec text; rt text; cid text; st int; body jsonb;
begin
  select v into tok from public.drive_state where k = 'tok'; select v::bigint into ex from public.drive_state where k = 'exp';
  if tok is not null and ex is not null and ex - 120 > extract(epoch from now())::bigint then return tok; end if;
  select s.decrypted_secret into sec from vault.decrypted_secrets s where s.name = 'google_client_secret' limit 1;
  select s.decrypted_secret into rt from vault.decrypted_secrets s where s.name = 'drive_refresh_token' limit 1;
  select v into cid from public.drive_state where k = 'cid';
  if sec is null or rt is null or cid is null then return null; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '20');
  select h.status, h.content::jsonb into st, body from extensions.http(('POST', 'https://oauth2.googleapis.com/token', null, 'application/x-www-form-urlencoded',
    'grant_type=refresh_token&refresh_token=' || extensions.urlencode(rt) || '&client_id=' || extensions.urlencode(cid) || '&client_secret=' || extensions.urlencode(sec))::extensions.http_request) h;
  if st <> 200 or coalesce(body->>'access_token', '') = '' then perform public.drive_set('err', left(coalesce(body->>'error', st::text), 80)); return null; end if;
  perform public.drive_set('tok', body->>'access_token');
  perform public.drive_set('exp', (extract(epoch from now())::bigint + coalesce((body->>'expires_in')::int, 3000))::text);
  return body->>'access_token';
end $$;
revoke all on function public.drive_token() from public, anon, authenticated;

create or replace function public.drive_api(p_method text, p_path text, p_body jsonb default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare tok text := public.drive_token(); st int; c text;
begin
  if tok is null then return jsonb_build_object('_status', 0); end if;
  select h.status, h.content into st, c from extensions.http((p_method, 'https://www.googleapis.com/drive/v3/' || p_path,
    array[extensions.http_header('Authorization', 'Bearer ' || tok)], case when p_body is null then null else 'application/json' end, p_body::text)::extensions.http_request) h;
  return coalesce(case when coalesce(c, '') like '{%' then c::jsonb end, '{}'::jsonb) || jsonb_build_object('_status', st);
end $$;
revoke all on function public.drive_api(text, text, jsonb) from public, anon, authenticated;

create or replace function public.drive_folder(p_n text) returns text
language plpgsql security definer set search_path = public as $$
declare root text; f text; r jsonb;
begin
  select v into root from public.drive_state where k = 'root';
  if root is null then
    r := public.drive_api('POST', 'files?fields=id', jsonb_build_object('name', 'ملفات خبراء المهارات السعودية', 'mimeType', 'application/vnd.google-apps.folder'));
    root := r->>'id'; if root is null then return null; end if; perform public.drive_set('root', root);
  end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  if f is null then
    r := public.drive_api('POST', 'files?fields=id', jsonb_build_object('name', p_n || ' ' || coalesce(public.skill_name(p_n), ''), 'mimeType', 'application/vnd.google-apps.folder', 'parents', jsonb_build_array(root)));
    f := r->>'id'; if f is null then return null; end if; perform public.drive_set('f:' || p_n, f);
  end if;
  return f;
end $$;
revoke all on function public.drive_folder(text) from public, anon, authenticated;

-- open an upload session; the browser sends the bytes to the returned address
create or replace function public.drive_begin(p_n text, p_name text, p_size bigint, p_type text, p_origin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; f text; st int; loc text; nm text := left(regexp_replace(coalesce(p_name, ''), '[\x00-\x1f/\\]', '', 'g'), 200); k int;
begin
  if not public.drive_may(p_n) or coalesce(p_n, '') !~ '^[A-Za-z0-9]{1,8}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  if not public.drive_connected() then return jsonb_build_object('ok', false, 'reason', 'notconnected'); end if;
  if nm = '' or coalesce(p_size, 0) <= 0 or p_size > 5368709120 then return jsonb_build_object('ok', false, 'reason', 'size'); end if;
  if coalesce(p_origin, '') not in ('https://saudiskills.org', 'https://www.saudiskills.org') then return jsonb_build_object('ok', false, 'reason', 'origin'); end if;
  delete from public.drive_log where at < now() - interval '90 days';
  select count(*) into k from public.drive_log l where l.uid = auth.uid() and l.op = 'begin' and l.at > now() - interval '1 hour';
  if k >= 30 then return jsonb_build_object('ok', false, 'reason', 'busy'); end if;
  tok := public.drive_token(); if tok is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  f := public.drive_folder(p_n); if f is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  select h.status, (select x.value from unnest(h.headers) x where lower(x.field) = 'location' limit 1) into st, loc
    from extensions.http(('POST', 'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id',
      array[extensions.http_header('Authorization', 'Bearer ' || tok), extensions.http_header('X-Upload-Content-Type', coalesce(nullif(p_type, ''), 'application/octet-stream')),
            extensions.http_header('X-Upload-Content-Length', p_size::text), extensions.http_header('Origin', p_origin)],
      'application/json; charset=UTF-8', jsonb_build_object('name', nm, 'parents', jsonb_build_array(f))::text)::extensions.http_request) h;
  if st <> 200 or loc is null then return jsonb_build_object('ok', false, 'reason', 'google'); end if;
  insert into public.drive_log(uid, n, op, name, size) values (auth.uid(), p_n, 'begin', nm, p_size);
  return jsonb_build_object('ok', true, 'url', loc);
end $$;
revoke all on function public.drive_begin(text, text, bigint, text, text) from public, anon;
grant execute on function public.drive_begin(text, text, bigint, text, text) to authenticated;

-- after the upload: the file must sit in the folder of that skill; it is then shared by link
create or replace function public.drive_done(p_n text, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,name,size,parents,trashed');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  perform public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone'));
  insert into public.drive_log(uid, n, op, name, size, file_id) values (auth.uid(), p_n, 'done', m->>'name', (m->>'size')::bigint, p_id);
  return jsonb_build_object('ok', true, 'id', p_id, 'name', m->>'name', 'size', (m->>'size')::bigint, 'url', 'https://drive.google.com/file/d/' || p_id || '/view');
end $$;
revoke all on function public.drive_done(text, text) from public, anon;
grant execute on function public.drive_done(text, text) to authenticated;

create or replace function public.drive_trash(p_n text, p_id text) returns text
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return 'forbidden'; end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,parents');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return 'forbidden'; end if;
  m := public.drive_api('PATCH', 'files/' || p_id, jsonb_build_object('trashed', true));
  insert into public.drive_log(uid, n, op, file_id) values (auth.uid(), p_n, 'trash', p_id);
  return case when (m->>'_status')::int = 200 then 'ok' else 'google' end;
end $$;
revoke all on function public.drive_trash(text, text) from public, anon;
grant execute on function public.drive_trash(text, text) to authenticated;
