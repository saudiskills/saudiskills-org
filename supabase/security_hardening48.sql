-- Round 48 (11 Dec 2026): deleting a competitor record switches its account off at once.
-- The record is removed by the Technical Delegate (delPerson); the account linked to it (profiles.cid) gets off_at = now()
-- and is switched off through comp_off_apply (sign-in refused, academy files removed where allowed). Must run after round 45.
create or replace function public.comp_del_off() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if old.col <> 'competitors' then return null; end if;
  for r in select id from public.profiles where role = 'competitor' and cid = old.id and not off_swept loop
    update public.profiles set off_at = now(), updated_at = now() where id = r.id;
    perform public.comp_off_apply(r.id);
  end loop;
  return null;
end $$;
revoke all on function public.comp_del_off() from public, anon, authenticated;
drop trigger if exists docs_zz_del_off_t on public.docs;
create trigger docs_zz_del_off_t after delete on public.docs for each row execute function public.comp_del_off();

select exists (select 1 from pg_trigger where tgname = 'docs_zz_del_off_t') as del_trigger,
       exists (select 1 from pg_proc where proname = 'comp_del_off') as del_fn;
