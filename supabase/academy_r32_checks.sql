-- Round 32 (6 Dec 2026): ungraded «تحقق من فهمك» questions are checked by the server (acad_struct.chk), not counted for completion.
-- Purpose: let the ungraded "تحقق من فهمك" questions be checked by the server.
-- Today acad_check accepts only keys listed in acad_struct.auto (the graded auto exercises); a check-question key
-- returns {"error":"locked"} — this is already the live behaviour for skill 05 (102 keys) and would be the same
-- for skill 17 (184 keys). This patch adds acad_struct.chk (keys checked by the server but NOT counted for lesson
-- completion — acad_done keeps using auto only) and teaches acad_seed to fill it from the seed's "chk" field
-- (seed_17.json already carries it; the current seed_05.json does not, so 05 needs a re-seed with chk to benefit).
-- Rollback: re-run the acad_seed and acad_check definitions from academy_r30.sql, then
--           alter table public.acad_struct drop column if exists chk;
begin;
alter table public.acad_struct add column if not exists chk text[] not null default '{}';

create or replace function public.acad_seed(p_skill text, p_kind text, p_rows jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'role'); end if;
  if p_skill !~ '^[0-9]{2}[A-Za-z]?$' then return jsonb_build_object('error', 'skill'); end if;
  if p_kind = 'reset' then
    delete from public.acad_struct where skill = p_skill; delete from public.acad_tests where skill = p_skill;
    return jsonb_build_object('ok', true);
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if p_kind = 'struct' then
      insert into public.acad_struct (skill, code, ord, ph, auto, rev, chk) values (p_skill, r->>'code', (r->>'ord')::int, (r->>'ph')::int,
        array(select jsonb_array_elements_text(r->'auto')), array(select jsonb_array_elements_text(r->'rev')),
        array(select jsonb_array_elements_text(coalesce(r->'chk', '[]'::jsonb))))
        on conflict (skill, code) do update set ord = excluded.ord, ph = excluded.ph, auto = excluded.auto, rev = excluded.rev, chk = excluded.chk;
    elsif p_kind = 'tests' then
      insert into public.acad_tests (skill, ph) values (p_skill, (r->>'ph')::int) on conflict do nothing;
    elsif p_kind = 'keys' then
      -- لا يُستبدل جواب عدّله الخبير
      insert into public.acad_keys (skill, k, spec) values (p_skill, r->>'k', r->'spec') on conflict (skill, k) do nothing;
    elsif p_kind = 'files' then
      insert into public.acad_files (skill, name, aud, ref, mime, body) values (p_skill, r->>'name', r->>'aud', r->>'ref', coalesce(r->>'mime', 'text/html'), r->>'body')
        on conflict (skill, name) do update set aud = excluded.aud, ref = excluded.ref, mime = excluded.mime, body = excluded.body, updated_at = now();
    else return jsonb_build_object('error', 'kind'); end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
end $$;

create or replace function public.acad_check(p_skill text, p_k text, p_vals jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare m jsonb := public.acad_me(); c text := m->>'cid'; sp jsonb; f jsonb; i int := 0; x numeric; t numeric; ok boolean := true;
  cur jsonb; code text; n int;
begin
  if not public.acad_can(p_skill, 'comp') then return jsonb_build_object('error', 'role'); end if;
  select s.code into code from public.acad_struct s where s.skill = p_skill and (p_k = any(s.auto) or p_k = any(s.chk));
  if code is null or not (public.acad_open(p_skill, c)->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
  select spec into sp from public.acad_keys where skill = p_skill and k = p_k;
  if sp is null or jsonb_typeof(p_vals) <> 'array' or jsonb_array_length(p_vals) <> jsonb_array_length(sp) then return jsonb_build_object('error', 'input'); end if;
  for f in select * from jsonb_array_elements(sp) loop
    begin x := (p_vals->>i)::numeric; exception when others then return jsonb_build_object('error', 'input'); end;
    if x is null then return jsonb_build_object('error', 'input'); end if;
    if jsonb_typeof(f->1) = 'object' then ok := ok and x = (f->1->>'a')::numeric;
    else t := (f->>1)::numeric;
      if jsonb_typeof(f->2) = 'number' then ok := ok and abs(x - t) <= (f->>2)::numeric + 1e-12;
      elsif f->>2 = 'e' then ok := ok and abs(x - t) < 1e-9;
      elsif t = 0 then ok := ok and abs(x) < 1e-9;
      else ok := ok and abs(x - t) / abs(t) <= 0.03 + 1e-12; end if;
    end if;
    i := i + 1;
  end loop;
  select kv.v into cur from public.acad_kv kv where kv.skill = p_skill and kv.k = 'ex|' || c || '|' || p_k;
  if coalesce((cur->>'ok')::boolean, false) then return jsonb_build_object('ok', true, 'n', (cur->>'n')::int, 'done', true); end if;
  if cur->>'d' = to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD') and coalesce((cur->>'dn')::int, 0) >= 10 then
    return jsonb_build_object('error', 'limit'); end if;
  select kv.v into cur from public.acad_kv kv where kv.skill = p_skill and kv.k = 'ex|' || c || '|' || p_k;
  n := coalesce((cur->>'n')::int, 0) + 1;
  cur := jsonb_build_object('n', n, 'ok', ok or coalesce((cur->>'ok')::boolean, false),
                            'first', case when n = 1 then ok else coalesce((cur->>'first')::boolean, false) end, 't', extract(epoch from now()) * 1000,
                            'd', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'),
                            'dn', case when cur->>'d' = to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD') then coalesce((cur->>'dn')::int, 0) + 1 else 1 end);
  insert into public.acad_kv (skill, k, v, by_email) values (p_skill, 'ex|' || c || '|' || p_k, cur, (select email from public.profiles where id = auth.uid()))
    on conflict (skill, k) do update set v = excluded.v, at = now();
  return jsonb_build_object('ok', ok, 'n', n);
end $$;

do $$ declare f text; begin
  foreach f in array array['acad_check(text,text,jsonb)','acad_seed(text,text,jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
commit;
