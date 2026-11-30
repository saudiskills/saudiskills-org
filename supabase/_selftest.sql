-- Self-test: runs inside one transaction and ALWAYS rolls back (ends with an exception carrying the results).
do $$
declare out text := ''; adm uuid; r jsonb; e_id uuid; c_id uuid; x_id uuid; n int; t text;
begin
  select id into adm from public.profiles where role = 'admin' and active limit 1;
  -- visitor registration tries to arrive approved
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  insert into public.docs(col,id,data) values ('experts','t_e1','{"email":"t.e1@example.invalid","skill":"05","status":"approved","nameAr":"x"}');
  insert into public.docs(col,id,data) values ('competitors','t_c1','{"email":"t.c1@example.invalid","phone":"0500001234","skill":"05","stage":"final","activated":true,"ppNo":"P123","nameAr":"y"}');
  select count(*) into n from public.docs; out := out || ' anon_reads=' || n;
  begin insert into storage.objects(bucket_id,name) values ('files','shared/t/a.pdf'); out := out || ' anon_up_shared=ALLOWED!'; exception when others then out := out || ' anon_up_shared=blocked'; end;
  begin insert into storage.objects(bucket_id,name) values ('files','reg/t/a.html'); out := out || ' anon_up_html=ALLOWED!'; exception when others then out := out || ' anon_up_html=blocked'; end;
  begin insert into storage.objects(bucket_id,name) values ('files','reg/t/a.pdf'); out := out || ' anon_up_pdf=ok'; exception when others then out := out || ' anon_up_pdf=BLOCKED! ' || sqlerrm; end;
  for i in 1..6 loop r := public.track_lookup('t.c1@example.invalid','0000'); end loop;
  r := public.track_lookup('t.c1@example.invalid','1234'); out := out || ' track_after_6_wrong=' || coalesce(r::text,'null');
  reset role;
  delete from public.track_tries where email = 't.c1@example.invalid';
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  r := public.track_lookup('t.c1@example.invalid','1234'); out := out || ' track_ok_keys=' || (select string_agg(k,',') from jsonb_object_keys(r) k);
  reset role;
  select data->>'status' into t from public.docs where id='t_e1'; out := out || ' exp_status=' || coalesce(t,'-');
  select (data->>'stage') || '/' || coalesce(data->>'activated','noact') into t from public.docs where id='t_c1'; out := out || ' comp=' || t;
  -- admin creates accounts
  perform set_config('request.jwt.claims', json_build_object('sub',adm,'role','authenticated')::text, true);
  r := public.admin_create_user('t.e1@example.invalid','x','expert',null,null); e_id := (r->>'id')::uuid; out := out || ' create_expert=' || (r - 'password' - 'id')::text || ' pwlen=' || length(r->>'password');
  r := public.admin_create_user('t.c1@example.invalid','y','competitor',null,null); c_id := (r->>'id')::uuid; out := out || ' create_comp=' || coalesce(r->>'ok', r->>'error');
  r := public.admin_create_user('t.x8@example.invalid','z','expert',array['08'],null); x_id := (r->>'id')::uuid;
  r := public.admin_set_password(array[e_id], null); out := out || ' setpw=' || (r->>'done') || '/' || jsonb_array_length(r->'passwords');
  r := public.admin_bulk(array[adm],'disable'); out := out || ' self_disable=' || (r->'skipped'->0->>'why');
  select skills::text || '/' || coalesce(cid,'-') into t from public.profiles where id = c_id; out := out || ' comp_link=' || t;
  update public.profiles set must_change = false where id in (e_id, c_id, x_id);
  insert into public.docs(col,id,data) values ('flow','kt__05','{"status":"published","questions":[{"id":"q1","q":"?","a":"1","b":"2","ans":"b"}]}'),
    ('flow','ktk__05','{"ans":{"q1":"b"}}'), ('flow','cprof__t_c1','{"file":{"url":"#sbfile:c/t/cv.pdf"}}');
  insert into storage.objects(bucket_id,name) values ('files','c/t/cv.pdf'), ('files','shared/t/other.pdf');
  select data::text into t from public.docs where id='kt__05'; out := out || ' kt_has_ans=' || (position('"ans"' in t) > 0);
  -- competitor view
  perform set_config('request.jwt.claims', json_build_object('sub',c_id,'role','authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where id='ktk__05'; out := out || ' comp_sees_key=' || n;
  select count(*) into n from public.docs where id='kt__05'; out := out || ' comp_sees_test=' || n;
  select count(*) into n from public.docs where col='competitors'; out := out || ' comp_sees_comps=' || n;
  select count(*) into n from public.profiles; out := out || ' comp_sees_profiles=' || n;
  select count(*) into n from storage.objects where bucket_id='files'; out := out || ' comp_files=' || n;
  begin insert into public.docs(col,id,data) values ('experts','t_e2','{"email":"t.c1@example.invalid","skill":"05","status":"approved"}'); exception when others then out := out || ' comp_ins_expert=blocked'; end;
  begin r := public.admin_bulk(array[c_id],'role','admin'); out := out || ' comp_admin_bulk=' || r::text; exception when others then out := out || ' comp_admin_bulk=blocked'; end;
  begin perform public.admin_list_users(); out := out || ' comp_list=ALLOWED!'; exception when others then out := out || ' comp_list=blocked'; end;
  begin update public.profiles set role='admin' where id = c_id; get diagnostics n = row_count; out := out || ' comp_self_promote_rows=' || n; exception when others then out := out || ' comp_self_promote=blocked'; end;
  reset role;
  select coalesce(data->>'status','-') into t from public.docs where id='t_e2'; out := out || ' comp_made_expert_status=' || coalesce(t,'none');
  -- expert of another skill
  perform set_config('request.jwt.claims', json_build_object('sub',x_id,'role','authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where id in ('t_c1','kt__05','ktk__05','cprof__t_c1'); out := out || ' other_expert_sees_05=' || n;
  select count(*) into n from storage.objects where bucket_id='files'; out := out || ' other_expert_files=' || n;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',e_id,'role','authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where id in ('t_c1','kt__05','ktk__05','cprof__t_c1'); out := out || ' own_expert_sees_05=' || n;
  select count(*) into n from storage.objects where bucket_id='files'; out := out || ' own_expert_files=' || n;
  reset role;
  raise exception 'SELFTEST (rolled back):%', out;
end $$;
