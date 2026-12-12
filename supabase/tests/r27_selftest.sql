-- Round 27 self-test. Runs in one transaction and always rolls back.
do $$
declare a uuid; r jsonb; v jsonb; uid uuid; uid2 uuid; out text := ''; q int;
begin
  select id into a from public.profiles where email = 'admin@example.invalid';
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select count(*) into q from net.http_request_queue;
  -- create an expert without e-mail
  r := public.account_create(jsonb_build_object('email', 'r27.test@example.com', 'name', 'تجربة', 'role', 'expert', 'skills', jsonb_build_array('05'), 'phone', '0500000000', 'send', false));
  uid := (r->>'id')::uuid; out := out || 'C=' || coalesce(r->>'ok', r->>'error') || '/' || coalesce(r->>'mailed', '?') || '/' || ((select count(*) from net.http_request_queue) - q);
  out := out || ' P=' || coalesce((select phone from public.profiles where id = uid), '-');
  -- create a viewer without e-mail
  r := public.account_create(jsonb_build_object('email', 'r27.view@example.com', 'name', 'إداري', 'role', 'viewer', 'title', 'المالية', 'scopes', jsonb_build_array('kpi'), 'phone', '0511111111', 'send', false));
  uid2 := (r->>'id')::uuid; out := out || ' V=' || coalesce(r->>'ok', r->>'error') || '/' || ((select count(*) from net.http_request_queue) - q);
  -- update name, phone, skills, then role to assoc and back
  r := public.account_update(uid, jsonb_build_object('name', 'تجربة 2', 'phone', '0522222222', 'skills', jsonb_build_array('05', '17')));
  out := out || ' U=' || coalesce(r->>'ok', r->>'error') || '/' || (select name || ':' || phone || ':' || array_to_string(skills, ',') from public.profiles where id = uid);
  r := public.account_update(uid2, jsonb_build_object('title', 'المتابعة', 'scopes', jsonb_build_array('kpi', 'equip'), 'active', false));
  out := out || ' UV=' || coalesce(r->>'ok', r->>'error') || '/' || (select title || ':' || array_to_string(scopes, ',') || ':' || active from public.profiles where id = uid2);
  -- e-mail change
  r := public.account_update(uid, jsonb_build_object('email', 'r27.new@example.com'));
  out := out || ' E=' || coalesce(r->>'ok', r->>'error') || '/' || (select email from auth.users where id = uid) || '/' || (select email from public.profiles where id = uid);
  -- password without e-mail
  r := public.account_password(uid, false);
  out := out || ' W=' || coalesce(r->>'ok', r->>'error') || '/' || coalesce(r->>'mailed', '?') || '/' || ((select count(*) from net.http_request_queue) - q);
  -- guards
  r := public.account_delete(uid, 'wrong@example.com'); out := out || ' D1=' || coalesce(r->>'error', 'ok');
  r := public.account_delete(a, 'admin@example.invalid'); out := out || ' D2=' || coalesce(r->>'error', 'ok');
  r := public.account_update(a, jsonb_build_object('active', false)); out := out || ' S=' || coalesce(r->>'error', 'ok');
  r := public.account_delete(uid, 'r27.new@example.com'); out := out || ' D3=' || coalesce(r->>'ok', r->>'error') || '/' || (select count(*) from auth.users where id = uid);
  -- list
  v := public.account_list(); out := out || ' L=' || (jsonb_array_length(v) > 0)::text || '/' || (v->0 ? 'phone')::text;
  -- an e-mail does go out when asked (queued, rolled back)
  r := public.account_password(uid2, true); out := out || ' M=' || coalesce(r->>'mailed', '?') || '/' || ((select count(*) from net.http_request_queue) - q);
  raise exception 'TEST (rolled back) %', out;
end $$;
