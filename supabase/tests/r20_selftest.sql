-- Round 20 self-test. Run after security_hardening20.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; t text; n int; ad uuid; ex uuid; au uuid := gen_random_uuid(); sk text[];
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id into ex from public.profiles where role = 'expert' and active limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into auth.users(id, email, instance_id, aud, role) values (au, 'zz-assoc@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, active, must_change) values (au, 'zz-assoc@example.com', 'إضافي', 'assoc', true, false);
  insert into public.docs(col, id, data) values
    ('experts', 'zzx1', '{"skill":"zz9","status":"reserve","email":"ZZ-Assoc@example.com","phone":"0551110000","nameAr":"خبير إضافي","ref":"EX-ZZ1"}'),
    ('experts', 'zzx2', '{"skill":"zz9","status":"approved","email":"zz-main@example.com","phone":"0552220000","nameAr":"المعتمد"}'),
    ('experts', 'zzx3', '{"skill":"zz8","status":"approved","email":"zz-assoc@example.com","phone":"0551110000","nameAr":"معتمد في مهارة أخرى"}'),
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"knowledge","status":"active","email":"mine1@example.com","phone":"0500000001","nameAr":"أحمد","xid":"zzx1","notes":[{"t":"ملاحظة سرية"}],"cvUrl":"#sbfile:x"}'),
    ('competitors', 'zzc2', '{"skill":"zz9","stage":"intro","status":"active","email":"mine2@example.com","phone":"0500000002","nameAr":"بدر","nomExpRef":"EX-ZZ1"}'),
    ('competitors', 'zzc3', '{"skill":"zz9","stage":"intro","status":"active","email":"other3@example.com","phone":"0500000003","nameAr":"غريب"}'),
    ('competitors', 'zzc4', '{"skill":"zz9","stage":"intro","status":"active","email":"other4@example.com","phone":"0500000004","nameAr":"مفصول","nomExpRef":"EX-ZZ1","xid":""}'),
    ('competitors', 'zzc5', '{"skill":"zz8","stage":"intro","status":"active","email":"other5@example.com","phone":"0500000005","nameAr":"مهارة أخرى"}'),
    ('flow', 'kt__zz9', '{"status":"published","minutes":60,"questions":[{"id":"q1","q":"نص السؤال السري"}]}'),
    ('flow', 'xprof__zz9', '{"nameAr":"المعتمد","ppNo":"P123456"}'),
    ('flow', 'prs__zz9__zzc1', '{"startedAt":"2027-01-01T09:00:00Z","file":{"url":"#sbfile:exam/h/sol.zip"}}'),
    ('flow', 'ws__zz9__intro', '{"sessions":[{"id":"s1","date":"2027-01-01"}],"att":{"zzc1":{"s1":1}}}'),
    ('flow', 'wsk__zz9__intro', '{"list":[{"id":"w1","link":"https://zoom.example/secret"}]}'),
    ('flow', 'ws__zz8__intro', '{"sessions":[{"id":"s9","date":"2027-02-02"}]}');

  perform set_config('request.jwt.claims', json_build_object('sub', au, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.assoc_data(); t := j::text;
  r := r || ' A1=' || coalesce(j->>'ok', '∅') || '/' || jsonb_array_length(j->'me') || '/' || jsonb_array_length(j->'competitors');
  r := r || ' A2=' || (t like '%mine1@example.com%')::text || (t like '%0500000002%')::text || (t like '%أحمد%')::text || (t like '%بدر%')::text;
  r := r || ' A3=' || (t like '%other3@example.com%')::text || (t like '%غريب%')::text || (t like '%مفصول%')::text || (t like '%0500000004%')::text || (t like '%مهارة أخرى%')::text
         || (t like '%ملاحظة سرية%')::text || (t like '%نص السؤال السري%')::text || (t like '%P123456%')::text || (t like '%sol.zip%')::text || (t like '%zoom.example%')::text || (t like '%s9%')::text || (t like '%sbfile%')::text;
  select count(*) into n from public.docs; r := r || ' D=' || n;
  begin insert into public.docs(col, id, data) values ('flow', 'zzw', '{}'); r := r || ' W1=written'; exception when others then r := r || ' W1=denied'; end;
  update public.docs set data = data || '{"x":1}' where col = 'competitors' and id = 'zzc1'; get diagnostics n = row_count; r := r || ' W2=' || n;
  select count(*) into n from storage.objects; r := r || ' ST=' || n;
  r := r || ' S=' || public.assoc_save('{"nameAr":"","phone":"0559998888"}') || '/' || public.assoc_save('{"nameAr":"اسم جديد","phone":"0559998888","institution":"جهة","email":"hack@example.com"}');
  r := r || ' X=' || coalesce(public.viewer_data()->>'ok', '∅') || '/' || coalesce(public.assoc_sync('zz9')->>'ok', '∅') || '/' || coalesce(public.admin_create_user('zz-n@example.com', 'x', 'assoc')->>'error', 'made');
  reset role;
  select (data->>'nameAr') || '/' || (data->>'phone') || '/' || (data->>'email') into t from public.docs where col = 'experts' and id = 'zzx1'; r := r || ' S2=' || coalesce(t, '∅');
  select data->>'nameAr' into t from public.docs where col = 'experts' and id = 'zzx3'; r := r || '/' || coalesce(t, '∅');
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' E=' || coalesce(public.assoc_data()->>'ok', '∅') || '/' || public.assoc_save('{"nameAr":"x","phone":"0559998888"}');
  reset role;
  -- the accounts follow the records
  perform set_config('request.jwt.claims', '', true);
  update public.docs set data = data || '{"status":"former"}' where col = 'experts' and id = 'zzx2';
  update public.docs set data = data || '{"status":"approved"}' where col = 'experts' and id = 'zzx1';
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.assoc_sync('zz9'); r := r || ' Y1=' || coalesce(j::text, '∅');
  reset role;
  select role, skills into t, sk from public.profiles where id = au; r := r || '/' || t || '/' || coalesce(array_to_string(sk, ','), '∅');
  perform set_config('request.jwt.claims', '', true);
  update public.docs set data = data || '{"status":"former"}' where col = 'experts' and id = 'zzx1';
  update public.docs set data = data || '{"status":"former"}' where col = 'experts' and id = 'zzx3';
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.assoc_sync('zz9'); r := r || ' Y2=' || coalesce(j::text, '∅');
  j := public.admin_create_user('zz-new-assoc@example.com', 'خبير إضافي', 'assoc'); r := r || ' C=' || coalesce(j->>'ok', j->>'error', '∅');
  reset role;
  select role, skills into t, sk from public.profiles where id = au; r := r || '/' || t || '/' || coalesce(array_to_string(sk, ','), '∅');
  r := r || ' K=' || (position('xatt' in pg_get_functiondef('public.ws_checkin(text,text,text,text)'::regprocedure)) > 0)::text;
  raise exception 'TEST (rolled back): %', coalesce(r, 'NULL');
end $$;
