-- Self-service password change without the server key.
-- The signed-in user sets his own new password; the database enforces the rules.
create or replace function public.change_my_password(p_new text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare pr public.profiles; cur text; rec boolean;
begin
  if auth.uid() is null then return 'forbidden'; end if;
  select * into pr from public.profiles where id = auth.uid();
  if pr.id is null or not pr.active then return 'forbidden'; end if;
  if p_new is null or length(p_new) < 8 or p_new !~ '[A-Za-z]' or p_new !~ '[0-9]' or p_new !~ '[^A-Za-z0-9]' then return 'weak'; end if;
  select encrypted_password into cur from auth.users where id = auth.uid();
  if cur is not null and extensions.crypt(p_new, cur) = cur then return 'same_as_initial'; end if;
  rec := coalesce(auth.jwt()->'amr', '[]'::jsonb) @> '[{"method":"recovery"}]'::jsonb;
  if pr.must_change and now() - pr.temp_set_at > interval '72 hours' and not rec then return 'temp_expired'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_new, extensions.gen_salt('bf')), updated_at = now() where id = auth.uid();
  update public.profiles set must_change = false, updated_at = now() where id = auth.uid();
  insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_changed', jsonb_build_object('via', 'rpc', 'recovery', rec));
  return 'ok';
end $$;
revoke all on function public.change_my_password(text) from public, anon;
grant execute on function public.change_my_password(text) to authenticated;
