-- Round 17 self-test. Run after security_hardening17.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; rr text := ''; g int := 0; bad int := 0; t text; j jsonb; ad uuid; ex uuid; q0 bigint; anon text := '{"role":"anon"}';
  f1 text := to_char((now() - interval '10 minutes') at time zone 'Asia/Riyadh', 'YYYY-MM-DD"T"HH24:MI'); t1 text := to_char((now() + interval '3 hours') at time zone 'Asia/Riyadh', 'YYYY-MM-DD"T"HH24:MI');
  tk text[] := array[repeat('a1', 24), repeat('b2', 24), repeat('c3', 24), repeat('d4', 24), repeat('e5', 24), repeat('f6', 24)]; h3 text;
  old_iso text := to_char((now() - interval '2 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  h3 := encode(sha256(convert_to(tk[3], 'UTF8')), 'hex');
  insert into public.docs(col, id, data) values
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"knowledge","status":"active","email":"zz1@example.com","nameAr":"أحمد"}'),
    ('competitors', 'zzc2', '{"skill":"zz9","stage":"knowledge","status":"excluded","email":"zz2@example.com","nameAr":"ب"}'),
    ('competitors', 'zzc3', '{"skill":"zz9","stage":"practical","status":"active","email":"zz3@example.com","nameAr":"ج"}'),
    ('competitors', 'zzc4', '{"skill":"zz9","stage":"knowledge","status":"active","email":"zz4@example.com","nameAr":"د"}'),
    ('competitors', 'zzc5', '{"skill":"zz9","stage":"knowledge","status":"active","email":"zz5@example.com","nameAr":"هـ"}'),
    ('competitors', 'zzc6', '{"skill":"zz8","stage":"knowledge","status":"active","email":"zz6@example.com","nameAr":"و"}'),
    ('flow', 'kt__zz9', jsonb_build_object('status', 'published', 'from', f1, 'to', t1, 'minutes', 60, 'pass', 60, 'questions', '[{"id":"q1","q":"س1","a":"1","b":"2","c":"3","d":"4","ans":"a"},{"id":"q2","q":"س2","a":"1","b":"2","c":"3","d":"4","ans":"b"},{"id":"q3","q":"س3","a":"1","b":"2","c":"3","d":"4","ans":"c"}]'::jsonb)),
    ('flow', 'kt__zz8', jsonb_build_object('status', 'published', 'from', t1, 'to', to_char((now() + interval '5 hours') at time zone 'Asia/Riyadh', 'YYYY-MM-DD"T"HH24:MI'), 'minutes', 60, 'questions', '[{"id":"q1","q":"س","a":"1","b":"2","c":"3","d":"4"}]'::jsonb)),
    ('flow', 'prt__zz9', jsonb_build_object('status', 'published', 'from', f1, 'to', t1, 'minutes', 30, 'penPts', 5, 'penMin', 10, 'penMax', 30, 'file', '{"name":"test.zip","url":"#sbfile:shared/zz/test.zip","path":"shared/zz/test.zip"}'::jsonb)),
    ('flow', 'kta__zz9__zzc4', jsonb_build_object('cid', 'zzc4', 'n', 'zz9', 'startedAt', old_iso, 'choices', '{"q1":"a"}'::jsonb, 'done', false)),
    ('flow', 'kta__zz9__zzc5', jsonb_build_object('cid', 'zzc5', 'n', 'zz9', 'startedAt', old_iso, 'choices', '{"q2":"b"}'::jsonb, 'done', false));
  insert into public.exam_links(tok_hash, cid, n, kind) select encode(sha256(convert_to(tk[i], 'UTF8')), 'hex'), 'zzc' || i, case when i = 6 then 'zz8' else 'zz9' end, case when i = 3 then 'pr' else 'kt' end from generate_series(1, 6) i;
  select count(*) into q0 from net.http_request_queue;

  perform set_config('request.jwt.claims', anon, true); set local role anon;
  j := public.exam_info(tk[1]); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E1=' || (j->>'state') || '/' || (j->>'count') || '/' || (j ? 'questions')::text || '/' || (public.exam_info(repeat('0', 48))->>'state') || '/' || (public.exam_info(tk[2])->>'state') || '/' || (public.exam_info(tk[6])->>'state');
  j := public.exam_start(tk[1]); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E2=' || (j->>'state') || '/' || jsonb_array_length(j->'questions') || '/' || ((j->'questions')::text like '%ans%')::text || '/' || ((j->>'left')::int > 3500)::text;
  j := public.exam_save(tk[1], '{"q1":"a","q2":"z","zz":"a"}'); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E3=' || (j->>'state') || '/' || (j->'choices')::text;
  j := public.exam_save(tk[1], '{"q1":"a","q3":"c"}', true); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E4=' || (j->>'state');
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E5=' || (public.exam_save(tk[1], '{"q1":"d"}')->>'state') || '/' || (public.exam_start(tk[1])->>'state');
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' E6=' || (public.exam_info(tk[4])->>'state') || '/' || (public.exam_save(tk[4], '{"q3":"c"}')->>'state');
  j := public.exam_info(tk[3]); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' P1=' || (j->>'state') || '/' || (j ? 'file')::text;
  j := public.exam_start(tk[3]); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' P2=' || (j->>'state') || '/' || (j->>'file') || '/' || ((j->>'h') = h3)::text;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' P3=' || public.exam_upload_ok(h3) || public.exam_upload_ok(repeat('0', 64)) || public.exam_file_ok('shared/zz/test.zip') || public.exam_file_ok('shared/zz/other.zip');
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' P4=' || (public.exam_handin(tk[3], 'sol.zip', 'حلي.zip')->>'state') || '/' || (public.exam_handin(tk[3], '../x.zip', 'x')->>'state');
  begin perform public.exam_send('zz9', 'kt'); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' A=called'; exception when others then if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' A=denied'; end;
  begin select count(*)::text into t from public.exam_links; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' A2=read'; exception when others then if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' A2=denied'; end;
  reset role;
  insert into storage.objects(bucket_id, name, metadata) values ('files', 'exam/' || h3 || '/sol.zip', '{"size":1234}');
  perform set_config('request.jwt.claims', anon, true); set local role anon;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' P5=' || (public.exam_handin(tk[3], 'sol.zip', 'حلي <b>.zip')->>'state');
  reset role;
  select (data->>'done') || '/' || (data->'choices')::text into t from public.docs where col = 'flow' and id = 'kta__zz9__zzc1'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' D1=' || t;
  select (data->>'done') || '/' || coalesce(data->>'auto', '') || '/' || (data->'choices')::text into t from public.docs where col = 'flow' and id = 'kta__zz9__zzc4'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' D4=' || t;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' SW=' || public.exam_sweep();
  select (data->>'done') || '/' || (data->'choices')::text into t from public.docs where col = 'flow' and id = 'kta__zz9__zzc5'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' D5=' || t;
  select (data->'file'->>'url') || '/' || (data->'file'->>'name') || '/' || (data->'file'->>'size') || '/' || (coalesce(data->>'at', '') <> '')::text into t from public.docs where col = 'flow' and id = 'prs__zz9__zzc3'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' D3=' || replace(t, h3, 'H');
  select skill || '/' || cid into t from public.docs where col = 'flow' and id = 'kta__zz9__zzc1'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' K=' || t;

  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' X=' || (public.exam_send_info('zz9', 'kt')->>'ok') || '/' || (public.exam_send('zz9', 'kt')->>'reason');
  reset role;
  insert into public.docs(col, id, data) values ('flow', 'mailset', '{"daily":50}') on conflict (col, id) do update set data = excluded.data;
  delete from public.mail_log;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.exam_send_info('zz9', 'kt'); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' S1=' || (j->>'count') || '/' || (j->'issues')::text || '/' || (j->>'questions');
  j := public.exam_send('zz9', 'kt'); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' S2=' || (j->>'ok') || '/' || (j->>'sent');
  j := public.exam_send('zz9', 'pr'); if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' S3=' || (j->>'ok') || '/' || (j->>'sent');
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' S4=' || (public.exam_send_info('zz8', 'kt')->>'count') || '/' || (public.exam_send('zz7', 'kt')->>'reason');
  reset role;
  select convert_from(body, 'UTF8') into t from net.http_request_queue where convert_from(body, 'UTF8') like '%zz1@example.com%' order by id desc limit 1;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' B=' || (t like '%#exam-%')::text || (t like '%zz2@%')::text || (t like '%zz4@example.com%')::text || (t like '%' || tk[1] || '%')::text;
  select count(*)::text || '/' || (select count(*) from net.http_request_queue) - q0 || '/' || (select coalesce(sum(cnt), 0) from public.mail_log) into t from public.exam_links where n = 'zz9'; if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' L=' || t;
  perform set_config('request.jwt.claims', anon, true); set local role anon;
  if r is null and bad = 0 then bad := g; end if; g := g + 1; rr := coalesce(r, rr); r := r || ' O=' || (public.exam_info(tk[1])->>'state') || '/' || (public.exam_info(tk[5])->>'state');
  reset role;
  raise exception 'TEST (rolled back): bad=% last=% r=%', bad, rr, r;
end $$;
