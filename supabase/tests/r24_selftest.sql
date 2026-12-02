-- Round 24 self-test. Run after security_hardening24.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; t text; n int; ad uuid; ex uuid; xs text; w uuid := gen_random_uuid(); w2 uuid := gen_random_uuid(); k1 text;
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id, skills[1] into ex, xs from public.profiles where role = 'expert' and active and coalesce(array_length(skills, 1), 0) > 0 limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into auth.users(id, email, instance_id, aud, role) values (w, 'zz-w@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
    (w2, 'zz-w2@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, active, must_change, title, scopes, info_done) values
    (w, 'zz-w@example.com', 'مدير ورشة', 'viewer', true, false, 'مدير الورشة', '{equip}', true),
    (w2, 'zz-w2@example.com', 'متابع', 'viewer', true, false, 'المتابعة', '{kpi}', true);
  perform set_config('request.jwt.claims', '', true);
  insert into public.docs(col, id, data) values
    ('plans', 'zzp', ('{"name":"خطة تجريبية","cities":[{"id":"c1","name":"الأحساء","skills":[{"n":"' || xs || '"}]}]}')::jsonb),
    ('boq', 'zzp__c1__' || xs, jsonb_build_object('plan', 'zzp', 'city', 'c1', 'n', xs, 'status', 'open', 'asgKind', 'w', 'asgId', w::text, 'assignee', 'مدير ورشة', 'xFilled', true,
       'cons', '{"amount":5000}'::jsonb, 'items', '[{"k":"i1","ch":"eq","ar":"حاسب","en":"PC","spec":"i7","unit":"قطعة","q":10,"so":"buy","price":4500,"note":""},{"k":"i2","ch":"eq","ar":"فأرة","unit":"قطعة","q":11,"so":"buy","price":50}]'::jsonb)),
    ('boq', 'zzp__c2__' || xs, jsonb_build_object('plan', 'zzp', 'city', 'c2', 'n', xs, 'status', 'open', 'asgKind', 'w', 'asgId', w::text, 'items', '[{"k":"i9","ar":"طاولة","q":4,"so":"buy","price":900}]'::jsonb)),
    ('boq', 'zzp__c3__' || xs, jsonb_build_object('plan', 'zzp', 'city', 'c3', 'n', xs, 'status', 'open', 'asgKind', 'x', 'items', '[{"k":"i5","ar":"كرسي","q":4,"price":300}]'::jsonb));

  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.equip_list(); t := j::text;
  r := r || ' L=' || jsonb_array_length(j) || '/' || (t like '%4500%')::text || (t like '%price%')::text || (t like '%5000%')::text || (t like '%"so"%')::text || (t like '%كرسي%')::text || '/' || coalesce((select e->>'city' from jsonb_array_elements(j) e where e->>'key' like 'zzp__c1%'), '∅');
  r := r || ' M=' || public.equip_mark('zzp__c1__' || xs, 'i1', true) || '/' || public.equip_mark('zzp__c1__' || xs, 'i2', false) || '/' || public.equip_mark('zzp__c3__' || xs, 'i5', true) || '/' || public.equip_mark('zzp__c1__' || xs, 'nope', true);
  r := r || ' S=' || public.equip_save('zzp__c1__' || xs, '[]', false) || '/' || public.equip_save('zzp__c2__' || xs, '[{"k":"i9","ar":"طاولة كبيرة","q":"6","price":1},{"k":"zz","ar":"جهاز جديد","q":"2"}]', true);
  select count(*) into n from public.docs where col = 'boq'; r := r || ' D=' || n;
  begin update public.docs set data = data || '{"x":1}' where col = 'boq' and id like 'zzp__%'; get diagnostics n = row_count; r := r || ' W=' || n; exception when others then r := r || ' W=denied'; end;
  reset role;
  select (select string_agg(coalesce(x->>'ok', '-') || ':' || coalesce(x->>'price', '-'), ',') from jsonb_array_elements(data->'items') x) into t from public.docs where col = 'boq' and id = 'zzp__c1__' || xs; r := r || ' P1=' || t;
  select (select string_agg(coalesce(x->>'ar', '') || ':' || coalesce(x->>'q', '') || ':' || coalesce(x->>'price', '∅') || ':' || coalesce(x->>'so', '∅'), ',') from jsonb_array_elements(data->'items') x) || '/' || (data->>'status') into t from public.docs where col = 'boq' and id = 'zzp__c2__' || xs; r := r || ' P2=' || t;
  perform set_config('request.jwt.claims', json_build_object('sub', w2, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' V=' || jsonb_array_length(public.equip_list()) || '/' || public.equip_mark('zzp__c1__' || xs, 'i1', false);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  begin update public.docs set data = data || '{"note":"x"}' where col = 'boq' and id = 'zzp__c1__' || xs; get diagnostics n = row_count; r := r || ' E=' || n; exception when others then r := r || ' E=blocked'; end;
  begin update public.docs set data = data || '{"note":"x"}' where col = 'boq' and id = 'zzp__c3__' || xs; get diagnostics n = row_count; r := r || '/' || n; exception when others then r := r || '/' || left(sqlerrm, 25); end;
  r := r || '/' || public.equip_mark('zzp__c1__' || xs, 'i1', false);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' A=' || public.staff_set(w, null, '{equip,kpi,bogus}', null) || '/' || coalesce((public.staff_create('zz-w3@example.com', 'ورشة', '0551112222', 'مدير الورشة', '{equip}'))->>'ok', 'x');
  reset role;
  select array_to_string(scopes, ',') into t from public.profiles where id = w; r := r || '/' || t;
  raise exception 'TEST (rolled back): %', coalesce(r, 'NULL');
end $$;
