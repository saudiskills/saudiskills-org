-- =====================================================================
-- Round 23 (2 Dec 2026): a large file the expert keeps to himself is not shared by link on Google Drive.
-- drive_done shares only when asked; drive_share turns the public link on or off when the expert shows or hides
-- the file. Only files inside the folder of that skill in the secretariat's Drive. Safe to re-run.
-- =====================================================================
drop function if exists public.drive_done(text, text);
create or replace function public.drive_done(p_n text, p_id text, p_share boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,name,size,parents,trashed');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  if coalesce(p_share, true) then perform public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone')); end if;
  insert into public.drive_log(uid, n, op, name, size, file_id) values (auth.uid(), p_n, case when coalesce(p_share, true) then 'done' else 'done-private' end, m->>'name', (m->>'size')::bigint, p_id);
  return jsonb_build_object('ok', true, 'id', p_id, 'name', m->>'name', 'size', (m->>'size')::bigint, 'shared', coalesce(p_share, true), 'url', 'https://drive.google.com/file/d/' || p_id || '/view');
end $$;
revoke all on function public.drive_done(text, text, boolean) from public, anon;
grant execute on function public.drive_done(text, text, boolean) to authenticated;

create or replace function public.drive_share(p_n text, p_id text, p_on boolean) returns text
language plpgsql security definer set search_path = public as $$
declare f text; m jsonb; st int;
begin
  if not public.drive_may(p_n) or coalesce(p_id, '') !~ '^[A-Za-z0-9_-]{10,100}$' or p_on is null then return 'forbidden'; end if;
  select v into f from public.drive_state where k = 'f:' || p_n;
  m := public.drive_api('GET', 'files/' || p_id || '?fields=id,parents');
  if f is null or (m->>'_status')::int <> 200 or not coalesce(m->'parents', '[]'::jsonb) ? f then return 'forbidden'; end if;
  if p_on then m := public.drive_api('POST', 'files/' || p_id || '/permissions', jsonb_build_object('role', 'reader', 'type', 'anyone'));
  else m := public.drive_api('DELETE', 'files/' || p_id || '/permissions/anyoneWithLink'); end if;
  st := (m->>'_status')::int;
  insert into public.drive_log(uid, n, op, file_id) values (auth.uid(), p_n, case when p_on then 'share' else 'unshare' end, p_id);
  return case when st in (200, 204) or (not p_on and st = 404) then 'ok' else 'google' end;
end $$;
revoke all on function public.drive_share(text, text, boolean) from public, anon;
grant execute on function public.drive_share(text, text, boolean) to authenticated;
