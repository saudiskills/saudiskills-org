-- Round 16 self-test. Run after security_hardening16.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; t text; j jsonb; ad uuid; ex uuid; q0 bigint; q1 bigint; d1 text := to_char((now() + interval '3 days') at time zone 'Asia/Riyadh', 'YYYY-MM-DD');
  d0 text := to_char((now() + interval '30 minutes') at time zone 'Asia/Riyadh', 'YYYY-MM-DD'); t0 text := to_char((now() + interval '30 minutes') at time zone 'Asia/Riyadh', 'HH24:MI');
  t9 text := to_char((now() + interval '150 minutes') at time zone 'Asia/Riyadh', 'HH24:MI');
begin
  if t0 > '21:00' or t0 < '00:40' then raise exception 'TEST (rolled back): run again away from midnight'; end if;
  insert into public.docs(col, id, data) values
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"intro","status":"active","email":"zz1@example.com","phone":"0500000001","nameAr":"أحمد <b>"}'),
    ('competitors', 'zzc2', '{"skill":"zz9","stage":"intro","email":"ZZ2@example.com","phone":"0500000002","nameAr":"بدر"}'),
    ('competitors', 'zzc3', '{"skill":"zz9","stage":"intro","status":"excluded","email":"zz3@example.com","nameAr":"ج"}'),
    ('competitors', 'zzc4', '{"skill":"zz9","stage":"knowledge","status":"active","email":"zz4@example.com","nameAr":"د"}'),
    ('competitors', 'zzc5', '{"skill":"zz9","stage":"intro","status":"active","email":"not-an-email","nameAr":"هـ"}'),
    ('flow', 'ws__zz9__intro', '{"closed":false,"sessions":[],"att":{}}'),
    ('flow', 'wsk__zz9__intro', jsonb_build_object('list', jsonb_build_array(
        jsonb_build_object('id', 'w1', 'name', 'ورشة أولى', 'from', d1, 'to', d1, 't1', '09:00', 't2', '13:00', 'status', 'published'),
        jsonb_build_object('id', 'w2', 'name', 'ورشة مسودة', 'from', d1, 't1', '09:00', 't2', '13:00', 'link', 'https://zoom.us/j/1', 'status', 'draft'))));
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  select count(*) into q0 from net.http_request_queue;

  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' X=' || (public.ws_invite_info('zz9', 'intro')->>'ok') || '/' || (public.ws_invite('zz9', 'intro')->>'reason');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.ws_invite_info('zz9', 'intro'); r := r || ' I1=' || (j->>'count') || '/' || (j->'issues')::text;
  r := r || ' S1=' || (public.ws_invite('zz9', 'intro')->>'reason');
  reset role;
  -- complete the data
  update public.docs set data = jsonb_build_object('list', jsonb_build_array(
        jsonb_build_object('id', 'w1', 'name', 'ورشة أولى', 'from', d1, 'to', to_char((d1::date + 1), 'YYYY-MM-DD'), 't1', '09:00', 't2', '13:00', 'link', 'https://zoom.us/j/123', 'status', 'published'),
        jsonb_build_object('id', 'w0', 'name', 'ورشة قريبة', 'from', d0, 'to', d0, 't1', t0, 't2', t9, 'link', 'https://zoom.us/j/456', 'status', 'published')))
    where col = 'flow' and id = 'wsk__zz9__intro';
  -- allowance too small
  insert into public.docs(col, id, data) values ('flow', 'mailset', '{"daily":1}') on conflict (col, id) do update set data = excluded.data;
  delete from public.mail_log;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.ws_invite_info('zz9', 'intro'); r := r || ' I2=' || (j->>'count') || '/' || (j->'issues')::text || '/' || jsonb_array_length(j->'days') || '/' || (j->>'left');
  r := r || ' S2=' || (public.ws_invite('zz9', 'intro')->>'reason');
  reset role;
  update public.docs set data = '{"daily":50}' where col = 'flow' and id = 'mailset';
  -- reminder before any schedule was sent: nothing
  r := r || ' R0=' || public.ws_remind();
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.ws_invite('zz9', 'intro'); r := r || ' S3=' || (j->>'ok') || '/' || (j->>'sent');
  j := public.ws_invite_info('zz9', 'intro'); r := r || ' I3=' || (j->>'sentCnt') || '/' || (j->>'changed') || '/' || (j->>'left');
  reset role;
  select count(*) into q1 from net.http_request_queue; r := r || ' Q=' || (q1 - q0);
  select convert_from(body, 'UTF8') into t from net.http_request_queue order by id desc limit 1;
  r := r || ' B=' || (t like '%zz1@example.com%')::text || (t like '%zz2@example.com%')::text || (t like '%zz3@%')::text || (t like '%zz4@%')::text || (t like '%not-an-email%')::text
         || (t like '%<b>%')::text || (t like '%zoom.us/j/123%')::text || (t like '%zoom.us/j/456%')::text || (t like '%emails/batch%')::text;
  select url into t from net.http_request_queue order by id desc limit 1; r := r || ' U=' || right(t, 13);
  r := r || ' R1=' || public.ws_remind() || ' R2=' || public.ws_remind();
  select count(*)::text || '/' || coalesce(sum(cnt), 0)::text into t from public.mail_log; r := r || ' M=' || t;
  update public.docs set data = jsonb_set(data, '{list,0,t1}', '"10:00"') where col = 'flow' and id = 'wsk__zz9__intro';
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' CH=' || (public.ws_invite_info('zz9', 'intro')->>'changed');
  reset role;
  r := r || ' N=' || coalesce(public.skill_name('05'), 'null') || '/' || coalesce(public.skill_name('zz9'), 'null');
  raise exception 'TEST (rolled back): %', r;
end $$;
