-- Round 18 self-test. Run after security_hardening18.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; ad uuid; ex uuid;
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into public.ws_invites(n, st, by_email, cnt, sig, first_at) values ('zz9', 'intro', 'x', 7, 's', now() + interval '3 days');
  insert into public.exam_sends(n, kind, by_email, cnt, opens) values ('zz9', 'kt', 'x', 5, now() + interval '1 day');
  insert into public.mail_log(kind, n, cnt) values ('t', 'zz9', 12);
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' X=' || (public.send_log()->>'ok');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.send_log();
  r := r || ' A=' || (j->>'ok') || '/' || (select count(*) from jsonb_array_elements(j->'ws') e where e->>'n' = 'zz9' and (e->>'cnt')::int = 7) || '/' || (select count(*) from jsonb_array_elements(j->'ex') e where e->>'n' = 'zz9') || '/' || ((j->>'mailToday')::int >= 12)::text;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin perform public.send_log(); r := r || ' N=called'; exception when others then r := r || ' N=denied'; end;
  reset role;
  raise exception 'TEST (rolled back): %', r;
end $$;
