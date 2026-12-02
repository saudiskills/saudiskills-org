-- Round 22 self-test. Run after security_hardening22.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; j jsonb; t text; n int; ad uuid; ex uuid; xs text; cu uuid := gen_random_uuid(); st int;
begin
  select id into ad from public.profiles where role = 'admin' and active limit 1;
  select id, skills[1] into ex, xs from public.profiles where role = 'expert' and active and coalesce(array_length(skills, 1), 0) > 0 limit 1;
  update public.profiles set must_change = false where id in (ad, ex);
  insert into auth.users(id, email, instance_id, aud, role) values (cu, 'zz-comp@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, skills, active, must_change) values (cu, 'zz-comp@example.com', 'متسابق', 'competitor', array[xs], true, false);
  select h.status into st from extensions.http_get('https://www.googleapis.com/discovery/v1/apis/drive/v3/rest?fields=name') h; r := r || ' H=' || st;
  r := r || ' N=' || public.drive_connected()::text;

  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' E=' || (public.drive_status()->>'connected') || '/' || (public.drive_begin(xs, 'a.zip', 1000, 'application/zip', 'https://saudiskills.org')->>'reason')
         || '/' || (public.drive_begin('zz7', 'a.zip', 1000, 'application/zip', 'https://saudiskills.org')->>'reason')
         || '/' || public.drive_connect('code', '1234567890-abc.apps.googleusercontent.com', 'https://saudiskills.org/')
         || '/' || (public.drive_done('zz7', 'abcdefghijklmnop')->>'reason') || '/' || public.drive_trash('zz7', 'abcdefghijklmnop');
  begin select count(*) into n from public.drive_state; r := r || '/read'; exception when others then r := r || '/noread'; end;
  begin perform public.drive_token(); r := r || '/tok'; exception when others then r := r || '/notok'; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', cu, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' C=' || (public.drive_status()->>'connected') || '/' || (public.drive_begin(xs, 'a.zip', 1000, 'application/zip', 'https://saudiskills.org')->>'reason');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' A=' || public.drive_connect('code', '1234567890-abc.apps.googleusercontent.com', 'https://evil.example/') || '/' || public.drive_connect('code', '1234567890-abc.apps.googleusercontent.com', 'https://saudiskills.org/');
  reset role;

  -- with made-up secrets Google must refuse, and nothing is handed to the browser
  perform set_config('request.jwt.claims', '', true);
  if not exists (select 1 from vault.secrets where name = 'google_client_secret') then perform vault.create_secret('zz-not-a-real-secret', 'google_client_secret'); r := r || ' F=made'; else r := r || ' F=present'; end if;
  if not exists (select 1 from vault.secrets where name = 'drive_refresh_token') then perform vault.create_secret('zz-not-a-real-token', 'drive_refresh_token'); end if;
  perform public.drive_set('cid', '1234567890-abc.apps.googleusercontent.com'); delete from public.drive_state where k in ('tok', 'exp');
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  j := public.drive_begin(xs, 'a.zip', 1000, 'application/zip', 'https://saudiskills.org');
  r := r || ' G=' || (public.drive_status()->>'connected') || '/' || coalesce(j->>'reason', 'opened') || '/' || (public.drive_begin(xs, 'a.zip', 1000, 'application/zip', 'https://evil.example')->>'reason') || '/' || (public.drive_begin(xs, 'a.zip', 0, 'application/zip', 'https://saudiskills.org')->>'reason');
  reset role;
  select v into t from public.drive_state where k = 'err'; r := r || '/' || coalesce(t, '∅');
  perform set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' A2=' || public.drive_connect('zz-bad-code', '1234567890-abc.apps.googleusercontent.com', 'https://saudiskills.org/');
  reset role;
  raise exception 'TEST (rolled back): %', coalesce(r, 'NULL');
end $$;
