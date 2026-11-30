do $$
declare out text := ''; adm uuid; r jsonb; e_id uuid; c_id uuid; n int; t text;
begin
  select id into adm from public.profiles where role = 'admin' and active limit 1;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  insert into public.docs(col,id,data) values ('competitors','t_c1','{"email":"t.c1@example.invalid","phone":"0500001234","skill":"05","nameAr":"<img src=x onerror=alert(1)>y"}');
  insert into public.docs(col,id,data) values ('experts','t_e1','{"email":"t.e1@example.invalid","skill":"05"}');
  begin insert into public.docs(col,id,data) values ('competitors','x'');alert(1);//','{"email":"t.c2@example.invalid"}'); out := out || ' bad_id=ALLOWED!'; exception when others then out := out || ' bad_id=blocked'; end;
  reset role;
  select data->>'nameAr' into t from public.docs where id='t_c1'; out := out || ' name=' || t;
  select count(*) into n from public.reg_tries; out := out || ' reg_tries=' || n;
  perform set_config('request.jwt.claims', json_build_object('sub',adm,'role','authenticated')::text, true);
  r := public.admin_create_user('t.e1@example.invalid','x','expert',null,null); e_id := (r->>'id')::uuid;
  r := public.admin_create_user('t.c1@example.invalid','y','competitor',null,null); c_id := (r->>'id')::uuid;
  update public.profiles set must_change = false where id in (e_id, c_id);
  insert into public.docs(col,id,data) values
    ('flow','kt__05', jsonb_build_object('status','published','minutes',60,'from','2020-01-01T00:00','to','2099-01-01T00:00','questions','[{"id":"q1","q":"?"}]'::jsonb)),
    ('flow','kt__08', jsonb_build_object('status','published','minutes',60,'from','2020-01-01','to','2099-01-01','questions','[]'::jsonb)),
    ('flow','prt__05', jsonb_build_object('status','published','minutes',60,'from','2098-01-01T00:00','to','2099-01-01T00:00')),
    ('flow','reg','{"open":true}'), ('flow','train__05','{"x":1}'), ('flow','train__08','{"x":1}');
  -- competitor
  perform set_config('request.jwt.claims', json_build_object('sub',c_id,'role','authenticated')::text, true); set local role authenticated;
  select count(*) into n from public.docs where id='kt__05'; out := out || ' comp_kt_open=' || n;
  select count(*) into n from public.docs where id='prt__05'; out := out || ' comp_prt_future=' || n;
  insert into public.docs(col,id,data) values ('flow','kta__05__t_c1','{"cid":"t_c1","n":"05","startedAt":"2099-01-01T00:00:00Z","choices":{"q1":"a"},"done":false}');
  select data->>'startedAt' into t from public.docs where id='kta__05__t_c1'; out := out || ' kta_start_server=' || (t < '2090');
  insert into public.docs(col,id,data) values ('flow','kta__05__t_c1','{"cid":"t_c1","n":"05","startedAt":"2099-01-01T00:00:00Z","choices":{"q1":"b"},"done":false}') on conflict (col,id) do update set data = excluded.data;
  select (data->'choices'->>'q1') || '/' || ((data->>'startedAt') < '2090') into t from public.docs where id='kta__05__t_c1'; out := out || ' kta_upsert=' || t;
  update public.docs set data = data || '{"done":true,"startedAt":"2099-01-01T00:00:00Z"}' where id='kta__05__t_c1';
  update public.docs set data = data || '{"choices":{"q1":"c"},"done":false}' where id='kta__05__t_c1';
  select (data->'choices'->>'q1') || '/' || (data->>'done') || '/' || ((data->>'startedAt') < '2090') into t from public.docs where id='kta__05__t_c1'; out := out || ' kta_after_submit=' || t;
  insert into public.docs(col,id,data) values ('flow','prs__05__t_c1','{"cid":"t_c1","n":"05","startedAt":"2000-01-01T00:00:00Z","raw":100}');
  update public.docs set data = data || '{"raw":100,"startedAt":"2099-01-01T00:00:00Z","file":{"url":"#sbfile:c/t/s.zip"},"at":"2000-01-01T00:00:00Z"}' where id='prs__05__t_c1';
  select coalesce(data->>'raw','noraw') || '/' || ((data->>'startedAt') between '2020' and '2090') || '/' || ((data->>'at') > '2020') || '/' || (data ? 'file') into t from public.docs where id='prs__05__t_c1'; out := out || ' prs=' || t;
  reset role;
  -- expert of skill 05
  perform set_config('request.jwt.claims', json_build_object('sub',e_id,'role','authenticated')::text, true); set local role authenticated;
  update public.docs set data = '{"open":false}' where col='flow' and id='reg'; get diagnostics n = row_count; out := out || ' exp_edit_reg_rows=' || n;
  delete from public.docs where col='flow' and id='reg'; get diagnostics n = row_count; out := out || ' exp_del_reg_rows=' || n;
  begin insert into public.docs(col,id,data) values ('flow','events','{"x":1}'); out := out || ' exp_ins_global=ALLOWED!'; exception when others then out := out || ' exp_ins_global=blocked'; end;
  update public.docs set data = '{"x":2}' where id='train__05'; get diagnostics n = row_count; out := out || ' exp_own_skill_rows=' || n;
  update public.docs set data = '{"x":2}' where id='train__08'; get diagnostics n = row_count; out := out || ' exp_other_skill_rows=' || n;
  insert into public.docs(col,id,data) values ('flow','exreq__t_c1','{"cid":"t_c1","n":"05","note":"x","status":"pending"}'); out := out || ' exp_exreq=ok';
  update public.docs set data = data || '{"stage":"intro"}' where id='t_c1'; get diagnostics n = row_count; out := out || ' exp_advance_comp_rows=' || n;
  insert into public.docs(col,id,data) values ('flow','kt__05','{"status":"draft","questions":[]}') on conflict (col,id) do update set data = excluded.data; out := out || ' exp_edit_kt=ok';
  select count(*) into n from public.docs where id in ('reg','kt__05','t_c1'); out := out || ' exp_reads=' || n;
  reset role;
  raise exception 'SELFTEST2 (rolled back):%', out;
end $$;
