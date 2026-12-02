-- Round 19 self-test. Run after security_hardening19.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; rr text := ''; j jsonb; t text; n int; ad uuid; ex uuid; vu uuid := gen_random_uuid();
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into auth.users(id, email, instance_id, aud, role) values (vu, 'zz-viewer@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, active, must_change) values (vu, 'zz-viewer@example.com', 'متابع', 'viewer', true, false);
  insert into public.docs(col, id, data) values
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"knowledge","status":"active","email":"secret@example.com","phone":"0500000001","nameAr":"أحمد","birthYear":2007,"notes":[{"t":"سري"}],"cvUrl":"#sbfile:x"}'),
    ('flow', 'kt__zz9', '{"status":"published","from":"2027-01-01T09:00","to":"2027-01-01T21:00","minutes":60,"questions":[{"id":"q1","q":"نص السؤال السري","a":"1","b":"2","c":"3","d":"4"}]}'),
    ('flow', 'xprof__zz9', '{"nameAr":"خبير","phone":"0509999999","email":"x@example.com","ppNo":"P123456","ppExp":"2030-01-01","cv":{"name":"cv.pdf","url":"#sbfile:shared/a/cv.pdf"}}'),
    ('flow', 'prs__zz9__zzc1', '{"startedAt":"2027-01-01T09:00:00Z","at":"2027-01-01T10:00:00Z","file":{"url":"#sbfile:exam/h/sol.zip"}}'),
    ('flow', 'ktk__zz9', '{"ans":{"q1":"a"}}'), ('flow', 'zzsecret__zz9', '{"note":"سري"}');

  perform set_config('request.jwt.claims', json_build_object('sub', vu, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.viewer_data(); t := j::text;
  r := r || ' V1=' || coalesce(j->>'ok', '∅') || '/' || (t like '%secret@example.com%')::text || (t like '%0500000001%')::text || (t like '%نص السؤال السري%')::text || (t like '%P123456%')::text || (t like '%0509999999%')::text || (t like '%sol.zip%')::text || (t like '%cv.pdf%')::text || (t like '%"ans"%')::text || (t like '%سري%')::text || '/' || (select count(*) from jsonb_array_elements(j->'flow') e where e->>'id' in ('files', 'roles', 'ktk__zz9', 'zzsecret__zz9'));
  r := r || ' V2=' || coalesce((select (e->'data'->>'nameAr') || '/' || (e->'data'->>'birthYear') || '/' || (e->'data' ? 'phone')::text from jsonb_array_elements(j->'competitors') e where e->>'id' = 'zzc1'), '∅');
  r := r || ' V3=' || coalesce((select (e->'data'->>'phone') || '/' || (e->'data'->>'cv') || '/' || (e->'data'->>'ppExp') from jsonb_array_elements(j->'flow') e where e->>'id' = 'xprof__zz9'), '∅');
  select count(*) into n from public.docs; r := r || ' D=' || n;
  select count(*) into n from public.docs where col = 'competitors'; r := r || '/' || n;
  begin insert into public.docs(col, id, data) values ('flow', 'zzw', '{}'); r := r || ' W1=written'; exception when others then r := r || ' W1=denied'; end;
  update public.docs set data = data || '{"x":1}' where col = 'flow' and id = 'reg'; get diagnostics n = row_count; r := r || ' W2=' || n;
  delete from public.docs where col = 'flow' and id = 'events'; get diagnostics n = row_count; r := r || ' W3=' || n;
  select count(*) into n from public.profiles; r := r || ' P=' || n;
  select count(*) into n from storage.objects; r := r || ' ST=' || n;
  r := r || ' S=' || coalesce(public.send_log()->>'ok', '∅') || '/' || coalesce(public.ws_invite('05', 'intro')->>'reason', '∅') || '/' || coalesce(public.exam_send('05', 'kt')->>'reason', '∅') || '/' || coalesce(public.admin_create_user('zz-new@example.com', 'x', 'viewer')->>'error', '∅');
  begin perform public.ws_code('05__intro__x'); r := r || ' C=' || coalesce(public.ws_code('05__intro__x'), 'null'); exception when others then r := r || ' C=denied'; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' X=' || coalesce(public.viewer_data()->>'ok', '∅');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.admin_create_user('zz-new-viewer@example.com', 'الإدارة التنفيذية', 'viewer'); r := r || ' A=' || coalesce(j->>'ok', j->>'error', '∅');
  r := r || '/' || coalesce(public.viewer_data()->>'ok', '∅');
  reset role;
  select role into t from public.profiles where email = 'zz-new-viewer@example.com'; r := r || '/' || coalesce(t, '∅');
  raise exception 'TEST (rolled back): %', coalesce(r, 'NULL');
end $$;
