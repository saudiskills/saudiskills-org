-- =====================================================================
-- Round 15 (2 Dec 2026): workshop attendance by link.
-- The expert shows a link and a 4-digit code during the meeting. A competitor opens the link without an
-- account, enters e-mail, mobile and the code, and is marked present. The database accepts this only in the
-- last 15 minutes of the session (Riyadh time, server clock) plus 5 minutes after its end, only for an
-- active competitor of that skill at that stage, and only with the right code. Wrong details always get the
-- same answer. Attempts are limited per visitor. Safe to re-run.
-- =====================================================================
create table if not exists public.ws_codes (key text primary key, code text not null, at timestamptz not null default now());
create table if not exists public.ws_tries (ip_hash text, key text, at timestamptz not null default now());
create table if not exists public.ws_checkins (key text not null, cid text not null, at timestamptz not null default now(), primary key (key, cid));
create index if not exists ws_tries_i on public.ws_tries (at);
alter table public.ws_codes enable row level security;
alter table public.ws_tries enable row level security;
alter table public.ws_checkins enable row level security;
revoke all on public.ws_codes, public.ws_tries, public.ws_checkins from public, anon, authenticated;

-- the session behind a key  <skill>__<stage>__<session id>
drop function if exists public.ws_sess(text);
create or replace function public.ws_sess(p_key text, out n text, out st text, out sid text, out label text, out day text,
                                         out opens timestamptz, out closes timestamptz, out closed boolean, out hit boolean)
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; s jsonb;
begin
  hit := false;
  if coalesce(p_key, '') !~ '^[A-Za-z0-9_.-]{5,120}$' then return; end if;
  n := split_part(p_key, '__', 1); st := split_part(p_key, '__', 2); sid := split_part(p_key, '__', 3);
  if n = '' or st not in ('intro', 'special') or sid = '' then return; end if;
  select x.data into d from public.docs x where x.col = 'flow' and x.id = 'ws__' || n || '__' || st;
  if d is null or jsonb_typeof(d->'sessions') <> 'array' then return; end if;
  select e into s from jsonb_array_elements(d->'sessions') e where e->>'id' = sid limit 1;
  if s is null then return; end if;
  closed := coalesce((d->>'closed')::boolean, false);
  label := left(coalesce(s->>'label', ''), 120); day := s->>'date';
  if coalesce(s->>'date', '') ~ '^\d{4}-\d{2}-\d{2}$' and coalesce(s->>'t2', '') ~ '^\d{2}:\d{2}$' then
    closes := ((s->>'date') || ' ' || (s->>'t2'))::timestamp at time zone 'Asia/Riyadh';
    opens := closes - interval '15 minutes';
  end if;
  hit := true;
end $$;
revoke all on function public.ws_sess(text) from public, anon, authenticated;

-- what the public page may show: no personal data
create or replace function public.ws_info(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s record; stt text;
begin
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) or s.closed or s.opens is null then return jsonb_build_object('state', 'na'); end if;
  stt := case when now() < s.opens then 'before' when now() <= s.closes + interval '5 minutes' then 'open' else 'after' end;
  return jsonb_build_object('state', stt, 'skill', s.n, 'stage', s.st, 'label', s.label, 'date', s.day,
    'opens', to_char(s.opens at time zone 'Asia/Riyadh', 'HH24:MI'), 'closes', to_char(s.closes at time zone 'Asia/Riyadh', 'HH24:MI'));
end $$;
revoke all on function public.ws_info(text) from public;
grant execute on function public.ws_info(text) to anon, authenticated;

-- the expert of the skill (or the administration) reads the session code; it is created on first use
create or replace function public.ws_code(p_key text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare s record; r text; c text;
begin
  r := public.my_role();
  if r is null or r not in ('admin', 'od', 'expert') then return null; end if;
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) then return null; end if;
  if r = 'expert' and not (s.n = any(public.my_skills())) then return null; end if;
  select code into c from public.ws_codes where key = p_key;
  if c is null then
    c := lpad(((get_byte(gen_random_bytes(2), 0) * 256 + get_byte(gen_random_bytes(2), 1)) % 10000)::text, 4, '0');
    insert into public.ws_codes(key, code) values (p_key, c) on conflict (key) do nothing;
    select code into c from public.ws_codes where key = p_key;
  end if;
  return c;
end $$;
revoke all on function public.ws_code(text) from public, anon;
grant execute on function public.ws_code(text) to authenticated;

-- 'ok' | 'nomatch' | 'closed' | 'busy'
create or replace function public.ws_checkin(p_key text, p_email text, p_phone text, p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare s record; ip text; k int; e text; ph text; v_cid text; c text; claims text; doc text;
begin
  select * into s from public.ws_sess(p_key);
  if not coalesce(s.hit, false) or s.closed or s.opens is null then return 'closed'; end if;
  delete from public.ws_tries where at < now() - interval '1 day';
  ip := public.req_ip();
  select count(*) into k from public.ws_tries t where t.at > now() - interval '10 minutes' and (ip is null or t.ip_hash = ip);
  if k >= (case when ip is null then 300 else 12 end) then return 'busy'; end if;
  insert into public.ws_tries(ip_hash, key) values (ip, p_key);
  if now() < s.opens or now() > s.closes + interval '5 minutes' then return 'closed'; end if;
  e := lower(trim(coalesce(p_email, ''))); ph := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  if e = '' or length(e) > 200 or ph !~ '^05[0-9]{8}$' or coalesce(p_code, '') !~ '^[0-9]{4}$' then return 'nomatch'; end if;
  select code into c from public.ws_codes where key = p_key;
  if c is null or c <> p_code then return 'nomatch'; end if;
  select d.id into v_cid from public.docs d
    where d.col = 'competitors' and d.data->>'skill' = s.n and d.data->>'stage' = s.st
      and coalesce(d.data->>'status', 'active') = 'active'
      and lower(d.data->>'email') = e and regexp_replace(coalesce(d.data->>'phone', ''), '[^0-9]', '', 'g') = ph
    limit 1;
  if v_cid is null then return 'nomatch'; end if;
  doc := 'ws__' || s.n || '__' || s.st;
  -- written as the system, like the SQL editor: the visitor has no rights on this document
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs d set data = d.data || jsonb_build_object('att',
      coalesce(d.data->'att', '{}'::jsonb) || jsonb_build_object(v_cid, coalesce(d.data->'att'->v_cid, '{}'::jsonb) || jsonb_build_object(s.sid, 1)))
    where d.col = 'flow' and d.id = doc;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  insert into public.ws_checkins(key, cid) values (p_key, v_cid) on conflict (key, cid) do nothing;
  return 'ok';
end $$;
revoke all on function public.ws_checkin(text, text, text, text) from public;
grant execute on function public.ws_checkin(text, text, text, text) to anon, authenticated;
