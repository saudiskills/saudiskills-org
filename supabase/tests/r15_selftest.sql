-- Round 15 self-test. Run after security_hardening15.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; t text; j jsonb; ad uuid; ex uuid; d text := to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD');
  t_open text := to_char((now() + interval '6 minutes') at time zone 'Asia/Riyadh', 'HH24:MI');
  t_late text := to_char((now() + interval '50 minutes') at time zone 'Asia/Riyadh', 'HH24:MI');
  t_past text := to_char((now() - interval '40 minutes') at time zone 'Asia/Riyadh', 'HH24:MI');
  anon text := '{"role":"anon"}';
begin
  if t_open < '00:10' or t_late < '01:00' or t_past > '23:15' then raise exception 'TEST (rolled back): run again away from midnight'; end if;
  insert into public.docs(col, id, data) values
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"intro","status":"active","email":"Zz1@Example.com","phone":"0500000001","nameAr":"أ"}'),
    ('competitors', 'zzc2', '{"skill":"zz9","stage":"intro","status":"excluded","email":"zz2@example.com","phone":"0500000002","nameAr":"ب"}'),
    ('competitors', 'zzc3', '{"skill":"zz9","stage":"knowledge","status":"active","email":"zz3@example.com","phone":"0500000003","nameAr":"ج"}'),
    ('flow', 'ws__zz9__intro', jsonb_build_object('closed', false, 'att', jsonb_build_object('zzc9', jsonb_build_object('old', 1)), 'sessions', jsonb_build_array(
        jsonb_build_object('id', 'w1_a', 'date', d, 't1', '00:00', 't2', t_open, 'label', 'ورشة <b>'),
        jsonb_build_object('id', 'w1_b', 'date', d, 't1', '00:00', 't2', t_late, 'label', 'لاحقة'),
        jsonb_build_object('id', 'w1_c', 'date', d, 't1', '00:00', 't2', t_past, 'label', 'منتهية'),
        jsonb_build_object('id', 'w1_d', 'date', d, 'label', 'بلا وقت'))));
  insert into public.ws_codes(key, code) values ('zz9__intro__w1_a', '4321'), ('zz9__intro__w1_b', '4321');

  perform set_config('request.jwt.claims', anon, true); set local role anon;
  r := r || ' I=' || (public.ws_info('zz9__intro__w1_a')->>'state') || '/' || (public.ws_info('zz9__intro__w1_b')->>'state') || '/' || (public.ws_info('zz9__intro__w1_c')->>'state')
         || '/' || (public.ws_info('zz9__intro__w1_d')->>'state') || '/' || (public.ws_info('zz9__intro__nope')->>'state') || '/' || (public.ws_info('x')->>'state');
  r := r || ' C1=' || public.ws_checkin('zz9__intro__w1_a', 'zz1@example.com', '0500000001', '0000');
  r := r || ' C2=' || public.ws_checkin('zz9__intro__w1_a', 'zz1@example.com', '0500000009', '4321');
  r := r || ' C3=' || public.ws_checkin('zz9__intro__w1_b', 'zz1@example.com', '0500000001', '4321');
  r := r || ' C4=' || public.ws_checkin('zz9__intro__w1_c', 'zz1@example.com', '0500000001', '4321');
  r := r || ' C5=' || public.ws_checkin('zz9__intro__w1_a', 'zz2@example.com', '0500000002', '4321');
  r := r || ' C6=' || public.ws_checkin('zz9__intro__w1_a', 'zz3@example.com', '0500000003', '4321');
  r := r || ' C7=' || public.ws_checkin('zz9__intro__w1_a', ' ZZ1@example.com ', '050 000 0001', '4321');
  r := r || ' C8=' || public.ws_checkin('zz9__intro__w1_a', 'zz1@example.com', '0500000001', '4321');
  begin t := public.ws_code('zz9__intro__w1_a'); r := r || ' K0=' || coalesce(t, 'null'); exception when others then r := r || ' K0=denied'; end;
  begin select count(*)::text into t from public.ws_codes; r := r || ' K1=read'; exception when others then r := r || ' K1=denied'; end;
  reset role;
  select data into j from public.docs where col = 'flow' and id = 'ws__zz9__intro';
  r := r || ' A=' || coalesce(j->'att'->'zzc1'->>'w1_a', 'null') || '/' || coalesce(j->'att'->'zzc9'->>'old', 'null') || '/' || jsonb_array_length(j->'sessions') || '/' || (j->'att' ? 'zzc2')::text || (j->'att' ? 'zzc3')::text
         || '/' || ((j->'sessions'->0->>'label') like '%<b>%')::text;
  select skill into t from public.docs where col = 'flow' and id = 'ws__zz9__intro'; r := r || ' S=' || coalesce(t, 'null');
  select count(*)::text into t from public.ws_checkins where key = 'zz9__intro__w1_a'; r := r || ' L=' || t;
  select count(*)::text into t from public.ws_tries where key like 'zz9__%'; r := r || ' T=' || t;

  -- code access
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' K2=' || coalesce(public.ws_code('zz9__intro__w1_a'), 'null') || '/' || (coalesce(public.ws_code('zz9__intro__w1_c'), '') ~ '^[0-9]{4}$')::text || '/' || coalesce(public.ws_code('zz9__intro__nope'), 'null');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' K3=' || coalesce(public.ws_code('zz9__intro__w1_a'), 'null');
  reset role;
  -- closed stage
  update public.docs set data = data || '{"closed":true}' where col = 'flow' and id = 'ws__zz9__intro';
  perform set_config('request.jwt.claims', anon, true); set local role anon;
  r := r || ' Z=' || (public.ws_info('zz9__intro__w1_a')->>'state') || '/' || public.ws_checkin('zz9__intro__w1_a', 'zz1@example.com', '0500000001', '4321');
  reset role;
  raise exception 'TEST (rolled back): %', r;
end $$;
