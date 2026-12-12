-- Round 28 self-test. Runs in one transaction and always rolls back.
do $$
declare a uuid; m public.profiles; r jsonb; out text := ''; e public.profiles;
begin
  select id into a from public.profiles where email = 'admin@example.invalid';
  select * into m from public.profiles where email = 'competitor@example.invalid';
  out := 'B=' || m.name || ':' || coalesce(m.phone, '-');
  -- record -> account
  perform set_config('request.jwt.claims', '', true);
  update public.docs set data = data || '{"nameAr":"متسابق اختبار","phone":"+966500000009"}'::jsonb where col = 'competitors' and id = m.cid;
  out := out || ' R=' || (select name || ':' || coalesce(phone, '-') from public.profiles where id = m.id)
             || '/' || coalesce((select data->>'nameAr' from public.docs where col = 'flow' and id = 'cprof__' || m.cid), 'no-cprof');
  -- account dialog -> record
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  r := public.account_update(m.id, jsonb_build_object('name', 'متسابق تجريبي', 'phone', '0500000001'));
  out := out || ' U=' || coalesce(r->>'ok', r->>'error') || '/' || (select data->>'nameAr' || ':' || (data->>'phone') from public.docs where col = 'competitors' and id = m.cid)
             || '/' || (select name || ':' || coalesce(phone, '-') from public.profiles where id = m.id);
  -- expert
  select * into e from public.profiles where email = 'expert@example.invalid';
  r := public.account_update(e.id, jsonb_build_object('name', 'خبير اختبار'));
  out := out || ' X=' || coalesce(r->>'ok', r->>'error') || '/' || (select string_agg(id || ':' || (data->>'nameAr'), ',') from public.docs where col = 'experts' and lower(data->>'email') = e.email)
             || '/' || coalesce((select data->>'nameAr' from public.docs where col = 'flow' and id = 'xprof__05'), 'no-xprof');
  -- profile page -> record -> account (expert editing own page)
  perform set_config('request.jwt.claims', json_build_object('sub', e.id, 'role', 'authenticated')::text, true);
  update public.docs set data = data || '{"nameAr":"خبير من الصفحة"}'::jsonb where col = 'flow' and id = 'xprof__05';
  out := out || ' P=' || (select data->>'nameAr' from public.docs where col = 'experts' and lower(data->>'email') = e.email and data->>'status' = 'approved' limit 1)
             || '/' || (select name from public.profiles where id = e.id);
  out := out || ' N=' || (select count(*) from public.profiles where role in ('expert', 'competitor') and phone is null);
  raise exception 'TEST (rolled back) %', out;
end $$;
