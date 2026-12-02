-- Round 21 self-test. Run after security_hardening21.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; t text; n int; ad uuid; ex uuid; od uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); vu uuid; xs text;
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id, skills[1] into ex, xs from public.profiles where role = 'expert' and active and coalesce(array_length(skills, 1), 0) > 0 limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into auth.users(id, email, instance_id, aud, role) values (od, 'zz-od@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
    (cu, 'zz-comp@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, active, must_change) values (od, 'zz-od@example.com', 'مندوب', 'od', true, false);
  perform set_config('request.jwt.claims', '', true);
  insert into public.docs(col, id, data) values
    ('competitors', 'zzc1', '{"skill":"zz9","stage":"qualified","status":"active","activated":true,"email":"zz-comp@example.com","phone":"0500000001","nameAr":"أحمد السري"}'),
    ('flow', 'xfl__zz9', '{"list":[{"id":"f1","title":"ملف ظاهر","file":{"name":"a.zip","url":"https://drive.google.com/file/d/x/view"}}]}'),
    ('flow', 'xfd__zz9', '{"list":[{"id":"f2","title":"ملف مخفي","file":{"name":"b.zip"}}]}'),
    ('plans', 'zzp1', '{"name":"خطة تجريبية"}');
  insert into public.profiles(id, email, name, role, skills, cid, active, must_change) values (cu, 'zz-comp@example.com', 'متسابق', 'competitor', '{zz9}', 'zzc1', true, false);

  -- the Official Delegate adds an administrative user
  perform set_config('request.jwt.claims', json_build_object('sub', od, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' C=' || coalesce(public.staff_create('zz-v@example.com', '', '0551112222', 'المالية', '{plan}')->>'error', 'made')
         || '/' || coalesce(public.staff_create('zz-v@example.com', 'سامي', '123', 'المالية', '{plan}')->>'error', 'made')
         || '/' || coalesce(public.staff_create('zz-v@example.com', 'سامي', '0551112222', '', '{plan}')->>'error', 'made');
  j := public.staff_create('ZZ-V@example.com', 'سامي', '0551112222', 'المالية', '{kpi,admin,everything}'); r := r || '/' || coalesce(j->>'ok', j->>'error', '∅') || '/' || (length(coalesce(j->>'password', '')) >= 8)::text;
  vu := (j->>'id')::uuid;
  r := r || '/' || coalesce(public.staff_create('zz-v@example.com', 'سامي', '0551112222', 'المالية', '{plan}')->>'error', 'made');
  r := r || ' L=' || (select count(*) from jsonb_array_elements(public.staff_list()) e where e->>'email' = 'zz-v@example.com');
  r := r || ' T=' || public.staff_set(vu, null, '{}', null) || '/' || public.staff_set(ex, 'x', '{kpi}', null) || '/' || public.staff_set(ad, 'x', '{kpi}', false) || '/' || public.staff_set(vu, 'المتابعة', '{kpi}', null);
  r := r || ' A=' || coalesce(public.admin_create_user('zz-a@example.com', 'x', 'admin')->>'error', 'made');
  reset role;
  select role || '/' || title || '/' || array_to_string(scopes, ',') || '/' || phone || '/' || must_change::text || '/' || info_done::text into t from public.profiles where id = vu; r := r || ' P=' || coalesce(t, '∅');
  update public.profiles set must_change = false where id = vu;

  -- the administrative user: scope kpi only
  perform set_config('request.jwt.claims', json_build_object('sub', vu, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.viewer_data(); t := j::text;
  r := r || ' V1=' || coalesce(j->>'ok', '∅') || '/' || (t like '%أحمد السري%')::text || (t like '%0500000001%')::text || (t like '%zz-comp@example.com%')::text || (t like '%خطة تجريبية%')::text || (t like '%ملف ظاهر%')::text || (t like '%ملف مخفي%')::text
         || '/' || (select count(*) from jsonb_array_elements(j->'competitors') e where e->>'id' = 'zzc1');
  r := r || ' I=' || public.my_info_save('', '0551112222', 'x') || '/' || public.my_info_save('سامي الحربي', '0559990000', 'الإدارة المالية');
  select count(*) into n from public.docs; r := r || ' D=' || n;
  begin insert into public.docs(col, id, data) values ('flow', 'zzw', '{}'); r := r || ' W=written'; exception when others then r := r || ' W=denied'; end;
  r := r || ' S=' || coalesce(public.staff_create('zz-q@example.com', 'x', '0551112222', 'x', '{kpi}')->>'error', 'made') || '/' || public.staff_set(vu, null, '{kpi,comps,plan,files}', null) || '/' || jsonb_array_length(public.staff_list());
  reset role;
  select name || '/' || phone || '/' || org || '/' || info_done::text || '/' || array_to_string(scopes, ',') into t from public.profiles where id = vu; r := r || ' P2=' || coalesce(t, '∅');

  -- the administrator widens the scopes
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' T2=' || public.staff_set(vu, null, '{kpi,comps,plan,files}', null);
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.docs set data = jsonb_set(data, '{list}', coalesce(data->'list', '[]'::jsonb) || '[{"id":"zzg1","title":"ملف منشور تجريبي","cat":"td","aud":{"exp":true},"skills":"all","file":{"name":"zzpub.pdf","url":"#sbfile:shared/zz/zzpub.pdf"}},{"id":"zzg2","title":"ملف غير مشارك تجريبي","cat":"td","aud":{},"skills":"all","file":{"name":"zzpriv.pdf"}}]'::jsonb) where col = 'flow' and id = 'files';
  get diagnostics n = row_count;
  perform set_config('request.jwt.claims', json_build_object('sub', vu, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.viewer_data(); t := j::text;
  r := r || ' V2=' || n || '/' || (t like '%أحمد السري%')::text || (t like '%خطة تجريبية%')::text || (t like '%ملف منشور تجريبي%')::text || '/' || (t like '%0500000001%')::text || (t like '%zz-comp@example.com%')::text || (t like '%ملف غير مشارك تجريبي%')::text || (t like '%ملف مخفي%')::text;
  reset role;

  -- the competitor reads the shared list of his skill's expert, not the other one
  perform set_config('request.jwt.claims', json_build_object('sub', cu, 'role', 'authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where col = 'flow' and id = 'xfl__zz9'; r := r || ' K=' || n;
  select count(*) into n from public.docs where col = 'flow' and id = 'xfd__zz9'; r := r || '/' || n;
  begin update public.docs set data = '{"list":[]}' where col = 'flow' and id = 'xfl__zz9'; get diagnostics n = row_count; r := r || '/' || n; exception when others then r := r || '/denied'; end;
  reset role;

  -- the approved expert writes both lists of his own skill, and none of another skill
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  begin insert into public.docs(col, id, data) values ('flow', 'xfl__' || xs, '{"list":[{"id":"t1","title":"اختبار"}]}'); r := r || ' X=written'; exception when others then r := r || ' X=' || left(sqlerrm, 30); end;
  begin insert into public.docs(col, id, data) values ('flow', 'xfd__' || xs, '{"list":[]}'); r := r || '/written'; exception when others then r := r || '/' || left(sqlerrm, 30); end;
  begin insert into public.docs(col, id, data) values ('flow', 'xfl__zz7', '{"list":[]}'); r := r || '/written'; exception when others then r := r || '/denied'; end;
  r := r || '/' || jsonb_array_length(public.staff_list());
  reset role;
  raise exception 'TEST (rolled back): %', coalesce(r, 'NULL');
end $$;
