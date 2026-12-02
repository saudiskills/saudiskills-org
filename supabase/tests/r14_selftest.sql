-- Round 14 self-test. Run after security_hardening14.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; ex uuid; ad uuid; sk text; t text; cl_ex text; cl_ad text; had boolean;
begin
  select id, skills[1] into ex, sk from public.profiles where role = 'expert' and active and array_length(skills, 1) >= 1 limit 1;
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  update public.profiles set must_change = false where id in (ex, ad);
  cl_ex := json_build_object('sub', ex, 'role', 'authenticated')::text; cl_ad := json_build_object('sub', ad, 'role', 'authenticated')::text;
  select exists(select 1 from public.docs where col = 'flow' and id = 'xprof__' || sk) into had; r := r || ' had=' || had;
  -- start from a known state
  insert into public.docs(col, id, data) values ('flow', 'xprof__' || sk, '{"nameAr":"أ","email":"keep@example.com","ppNo":"A1"}')
    on conflict (col, id) do update set data = excluded.data;
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin
    update public.docs set data = data || '{"email":"evil@example.com","ppNo":"B2","ppExp":"2030-01-01"}' where col = 'flow' and id = 'xprof__' || sk;
  exception when others then r := r || ' EXP-ERR:' || sqlerrm; end;
  reset role;
  select (data->>'email') || '/' || (data->>'ppNo') || '/' || (data->>'ppExp') into t from public.docs where col = 'flow' and id = 'xprof__' || sk; r := r || ' T1=' || t;
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin
    update public.docs set data = data - 'email' where col = 'flow' and id = 'xprof__' || sk;
  exception when others then r := r || ' EXP-ERR2:' || sqlerrm; end;
  reset role;
  select coalesce(data->>'email', 'null') into t from public.docs where col = 'flow' and id = 'xprof__' || sk; r := r || ' T2=' || t;
  -- insert by the expert with an e-mail: dropped
  delete from public.docs where col = 'flow' and id = 'xprof__' || sk;
  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin
    insert into public.docs(col, id, data) values ('flow', 'xprof__' || sk, '{"nameAr":"ب","email":"evil@example.com","ppNo":"C3"}');
  exception when others then r := r || ' EXP-ERR3:' || sqlerrm; end;
  reset role;
  select coalesce(data->>'email', 'null') || '/' || (data->>'ppNo') into t from public.docs where col = 'flow' and id = 'xprof__' || sk; r := r || ' T3=' || t;
  -- the administrator may set it
  perform set_config('request.jwt.claims', cl_ad, true); set local role authenticated;
  begin
    update public.docs set data = data || '{"email":"admin-set@example.com"}' where col = 'flow' and id = 'xprof__' || sk;
  exception when others then r := r || ' ADM-ERR:' || sqlerrm; end;
  reset role;
  select coalesce(data->>'email', 'null') into t from public.docs where col = 'flow' and id = 'xprof__' || sk; r := r || ' T4=' || t;
  raise exception 'TEST (rolled back): %', r;
end $$;
