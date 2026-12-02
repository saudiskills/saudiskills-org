-- =====================================================================
-- Round 14 (2 Dec 2026): the e-mail inside a profile document (xprof__<skill>, cprof__<cid>) is fixed for
-- everyone except the administrator. An expert or competitor saving "My details" keeps the stored value;
-- a value they send is ignored. Safe to re-run.
-- =====================================================================
create or replace function public.prof_mail_lock() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.col = 'flow' and split_part(new.id, '__', 1) in ('xprof', 'cprof')
     and auth.uid() is not null and coalesce(public.my_role(), '') <> 'admin' then
    if tg_op = 'UPDATE' and old.data ? 'email' then new.data := jsonb_set(new.data, '{email}', old.data->'email');
    else new.data := new.data - 'email'; end if;
  end if;
  return new;
end $$;
revoke all on function public.prof_mail_lock() from public, anon, authenticated;
drop trigger if exists docs_zprof_mail_t on public.docs;
create trigger docs_zprof_mail_t before insert or update on public.docs
  for each row execute function public.prof_mail_lock();
