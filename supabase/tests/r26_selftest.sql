-- Round 26 self-test. Run after security_hardening26.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; t text; n int; ex uuid; xs text; w uuid := gen_random_uuid();
begin
  select id, skills[1] into ex, xs from public.profiles where role = 'expert' and active and coalesce(array_length(skills, 1), 0) > 0 limit 1;
  update public.profiles set must_change = false where id = ex;
  insert into auth.users(id, email, instance_id, aud, role) values (w, 'zz-w@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, active, must_change, title, scopes, info_done) values (w, 'zz-w@example.com', 'ورشة', 'viewer', true, false, 'مدير الورشة', '{equip}', true);
  perform set_config('request.jwt.claims', '', true);
  delete from public.docs where col = 'flow' and id = 'prep__' || xs;
  insert into public.docs(col, id, data) values
    ('plans', 'zzp', ('{"v":2,"name":"خطة","vat":15,"rates":{"hotel":999},"central":{"x":7777},"cities":[{"id":"c1","name":"جدة","staff":[{"cost":5555}],"skills":[{"n":"' || xs || '","c":10,"e":1,"cost":4444}]}]}')::jsonb),
    ('prices', 'zzpr', '{"price":3333}'),
    ('boq', 'zzp__c1__' || xs, jsonb_build_object('n', xs, 'status', 'open', 'asgKind', 'x', 'cons', '{"amount":5000,"note":"n"}'::jsonb,
       'items', '[{"k":"i1","ar":"حاسب","q":10,"price":4500},{"k":"i2","ar":"فأرة","q":11,"price":50}]'::jsonb)),
    ('boq', 'zzp__c2__' || xs, jsonb_build_object('n', xs, 'status', 'approved', 'asgKind', 'w', 'asgId', w::text, 'items', '[{"k":"j1","ar":"طاولة","q":4,"price":900}]'::jsonb)),
    ('natlist', xs, '{"v":2,"status":"approved","cons":{"per":120},"items":[{"k":"t1","ar":"بند","price":77}]}');
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where col in ('plans', 'prices', 'boq', 'natlist'); r := r || ' D=' || n;
  j := public.expert_docs(); t := j::text;
  r := r || ' X=' || jsonb_array_length(j->'plans') || '/' || jsonb_array_length(j->'boq') || '/' || jsonb_array_length(j->'natlist')
         || '/' || (t like '%4500%')::text || (t like '%5000%')::text || (t like '%7777%')::text || (t like '%5555%')::text || (t like '%4444%')::text || (t like '%999%')::text || (t like '%"price"%')::text || (t like '%3333%')::text
         || '/' || coalesce((select e->'data'->'cities'->0->'skills'->0->>'c' from jsonb_array_elements(j->'plans') e where e->>'id' = 'zzp'), '∅');
  r := r || ' S=' || public.expert_doc_put('boq', 'zzp__c1__' || xs, jsonb_build_object('n', xs, 'status', 'submitted', 'asgKind', 'w', 'cons', '{"amount":1,"note":"m"}'::jsonb,
         'items', '[{"k":"i1","ar":"حاسب محدث","q":12,"price":1},{"k":"","ar":"جديد","q":2,"price":9}]'::jsonb))
       || '/' || public.expert_doc_put('boq', 'zzp__c1__' || xs, '{"status":"open"}'::jsonb)
       || '/' || public.expert_doc_put('boq', 'zzp__c2__' || xs, '{"items":[]}'::jsonb)
       || '/' || public.expert_doc_put('natlist', xs, '{"items":[]}'::jsonb)
       || '/' || public.expert_doc_put('plans', 'zzp', '{}'::jsonb);
  begin update public.docs set data = data || '{"x":1}' where col = 'boq'; get diagnostics n = row_count; r := r || ' U=' || n; exception when others then r := r || ' U=blocked'; end;
  begin insert into public.docs(col, id, data) values ('boq', 'zzq__c9__' || xs, '{"items":[]}'); r := r || ' I=inserted'; exception when others then r := r || ' I=blocked'; end;
  reset role;
  select (select string_agg(coalesce(x->>'ar', '') || ':' || coalesce(x->>'q', '') || ':' || coalesce(x->>'price', '∅'), ',') from jsonb_array_elements(data->'items') x) || '/' || (data->>'status') || '/' || (data->'cons'->>'amount') || '/' || (data->'cons'->>'note') || '/' || (data->>'asgKind')
    into t from public.docs where col = 'boq' and id = 'zzp__c1__' || xs; r := r || ' P=' || coalesce(t, '∅');
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' M=' || public.equip_mark('zzp__c2__' || xs, 'j1', true) || '/' || public.equip_save('zzp__c2__' || xs, '[]', false);
  reset role;
  raise exception 'TEST (rolled back): %', r;
end $$;
