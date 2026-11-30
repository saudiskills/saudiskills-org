do $$
declare out text := ''; adm uuid; r jsonb; e_id uuid; c_id uuid; n int; t text;
begin
  select id into adm from public.profiles where role = 'admin' and active limit 1;
  insert into public.docs(col,id,data) values ('competitors','t_c1','{"email":"t.c1@example.invalid","skill":"05","nameAr":"a","birthYear":2006,"phone":"1","stage":"intro"}'),
    ('experts','t_e1','{"email":"t.e1@example.invalid","skill":"05"}'), ('flow','jrexp','{"05":{"phone":"x"}}'), ('flow','part__ev1','{"x":1}'), ('flow','team__ev1','{"x":1}'), ('flow','events','{"x":1}');
  perform set_config('request.jwt.claims', json_build_object('sub',adm,'role','authenticated')::text, true);
  r := public.admin_create_user('t.e1@example.invalid','x','expert',null,null); e_id := (r->>'id')::uuid;
  r := public.admin_create_user('t.c1@example.invalid','y','competitor',null,null); c_id := (r->>'id')::uuid;
  update public.profiles set must_change = false where id in (e_id, c_id);
  r := public.admin_export(); out := out || ' export_docs=' || jsonb_array_length(r->'docs') || ' export_profiles=' || jsonb_array_length(r->'profiles');
  perform set_config('request.jwt.claims', json_build_object('sub',e_id,'role','authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where id in ('jrexp','part__ev1','team__ev1'); out := out || ' exp_reads_private=' || n;
  select count(*) into n from public.docs where id in ('events','t_c1'); out := out || ' exp_reads_ok=' || n;
  begin perform public.admin_export(); out := out || ' exp_export=ALLOWED!'; exception when others then out := out || ' exp_export=blocked'; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub',c_id,'role','authenticated')::text, true); set local role authenticated;
  update public.docs set data = data || '{"birthYear":1990,"nameAr":"zz","email":"other@example.invalid","phone":"2","stage":"final"}' where id='t_c1';
  reset role;
  select (data->>'birthYear')||'/'||(data->>'nameAr')||'/'||(data->>'email')||'/'||(data->>'phone')||'/'||(data->>'stage') into t from public.docs where id='t_c1'; out := out || ' comp_edit=' || t;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin select count(*) into n from public.profiles; out := out || ' anon_profiles=READABLE!'; exception when others then out := out || ' anon_profiles=denied'; end;
  begin insert into storage.objects(bucket_id,name) values ('files','reg/t/a.pdf'); out := out || ' anon_up=ok'; exception when others then out := out || ' anon_up=BLOCKED! ' || sqlerrm; end;
  reset role;
  raise exception 'SELFTEST3 (rolled back):%', out;
end $$;
