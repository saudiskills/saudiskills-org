-- Round 13 self-test. Run after security_hardening13.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare cu uuid := gen_random_uuid(); iu uuid := gen_random_uuid(); au uuid := gen_random_uuid();
  r text := ''; n int; v text; h text; tk text := repeat('ab', 32); tk2 text := repeat('cd', 32); tk3 text := repeat('ef', 32);
begin
  insert into auth.users(id, email, instance_id, aud, role) values
    (cu, 'zz-c@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
    (iu, 'zz-i@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
    (au, 'zz-a@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, name, role, skills, active, must_change) values
    (cu, 'zz-c@example.com', 'Test', 'expert', array['05'], true, true),
    (iu, 'zz-i@example.com', 'Test', 'expert', array['05'], false, false),
    (au, 'zz-a@example.com', 'Test', 'admin', '{}', true, false);
  delete from public.pw_reset_tries;

  v := public.forgot_password('nobody-zz@example.com');
  select count(*) into n from public.pw_reset;                                   r := r || ' T1=' || v || '/' || n;
  v := public.forgot_password('zz-i@example.com');
  select count(*) into n from public.pw_reset where user_id = iu;                r := r || ' T2=' || v || '/' || n;
  v := public.forgot_password('zz-a@example.com');
  select count(*) into n from public.pw_reset where user_id = au;                r := r || ' T3=' || v || '/' || n;
  v := public.forgot_password(' ZZ-C@example.com ');
  select count(*) into n from public.pw_reset where user_id = cu;
  select tok_hash into h from public.pw_reset where user_id = cu;                r := r || ' T4=' || v || '/' || n;
  select count(*) into n from public.pw_reset_tries where sent;                  r := r || ' T4sent=' || n;
  v := public.forgot_password('zz-c@example.com');
  select count(*) into n from public.pw_reset where user_id = cu and tok_hash <> h;   r := r || ' T5new=' || n;
  select tok_hash into h from public.pw_reset where user_id = cu;
  v := public.forgot_password('zz-c@example.com');
  select count(*) into n from public.pw_reset where user_id = cu and tok_hash = h;    r := r || ' T6same=' || v || '/' || n;
  select count(*) into n from public.pw_reset_tries where sent;                  r := r || ' T6sent=' || n;
  -- daily limit: age the three tries, a fourth passes, a fifth does not
  update public.pw_reset_tries set at = now() - interval '2 hours';
  perform public.forgot_password('zz-c@example.com'); perform public.forgot_password('zz-c@example.com');
  select count(*) into n from public.pw_reset_tries where sent;                  r := r || ' T7sent=' || n;
  update public.pw_reset_tries set at = now() - interval '3 hours';
  perform public.forgot_password('zz-c@example.com');
  select count(*) into n from public.pw_reset_tries where sent;                  r := r || ' T8sent=' || n;
  -- site-wide limit of 60 mails a day
  delete from public.pw_reset_tries;
  insert into public.pw_reset_tries(kind, em_hash, sent, at) select 'ask', 'x' || g, true, now() - interval '5 hours' from generate_series(1, 60) g;
  perform public.forgot_password('zz-c@example.com');
  select count(*) into n from public.pw_reset_tries where sent;                  r := r || ' T9sent=' || n;
  r := r || ' T10=' || public.forgot_password('bad') || public.forgot_password(null);

  -- using the link
  delete from public.pw_reset; delete from public.pw_reset_tries;
  insert into public.pw_reset(tok_hash, user_id) values (encode(sha256(convert_to(tk, 'UTF8')), 'hex'), cu);
  insert into public.pw_reset(tok_hash, user_id, at) values (encode(sha256(convert_to(tk2, 'UTF8')), 'hex'), cu, now() - interval '31 minutes');
  insert into public.pw_reset(tok_hash, user_id) values (encode(sha256(convert_to(tk3, 'UTF8')), 'hex'), au);
  r := r || ' U1=' || public.reset_password(tk) || ' U2=' || public.reset_password(tk2) || ' U3=' || public.reset_password(tk3)
         || ' U4=' || public.reset_password(repeat('00', 32)) || ' U5=' || public.reset_password('x') || ' U6=' || public.reset_password(tk, 'short1!')
         || ' U7=' || public.reset_password(tk, 'nodigits!!') || ' U8=' || public.reset_password(tk2, 'Good#Pass1') || ' U9=' || public.reset_password(tk3, 'Good#Pass1');
  select count(*) into n from auth.users where id = cu and encrypted_password is not null;   r := r || ' U10=' || n;
  r := r || ' U11=' || public.reset_password(tk, 'Good#Pass1');
  select count(*) into n from auth.users where id = cu and encrypted_password = extensions.crypt('Good#Pass1', encrypted_password);   r := r || ' U12=' || n;
  select count(*) into n from public.profiles where id = cu and not must_change;  r := r || ' U13=' || n;
  r := r || ' U14=' || public.reset_password(tk) || public.reset_password(tk, 'Other#Pass2');
  select count(*) into n from public.pw_reset where user_id = cu and used_at is null;   r := r || ' U15=' || n;
  select count(*) into n from public.role_log where target_email = 'zz-c@example.com' and action = 'password_changed';   r := r || ' U16=' || n;
  -- inactive account with a live link
  update public.profiles set active = false where id = cu;
  insert into public.pw_reset(tok_hash, user_id) values (encode(sha256(convert_to(repeat('12', 32), 'UTF8')), 'hex'), cu);
  r := r || ' U17=' || public.reset_password(repeat('12', 32), 'Good#Pass1');

  r := r || ' P=' || has_function_privilege('anon', 'public.forgot_password(text)', 'execute') || has_function_privilege('anon', 'public.reset_password(text,text)', 'execute')
         || has_function_privilege('anon', 'public.send_reset_mail(text,text,text,text)', 'execute') || has_table_privilege('anon', 'public.pw_reset', 'select')
         || has_table_privilege('authenticated', 'public.pw_reset', 'select') || has_table_privilege('anon', 'public.pw_reset_tries', 'insert');
  raise exception 'TEST (rolled back): %', r;
end $$;
