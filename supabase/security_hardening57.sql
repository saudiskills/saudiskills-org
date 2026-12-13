-- Round 57 (13 Dec 2026, owner decisions): the Official Delegate (role od) and the data archive.
-- Runs after rounds 54, 55 and 56. Idempotent.
--  * The OD deletes competitors and experts through the same path as the TD: person_del(col, id, reason), reason required,
--    archive, account off, files listed and removed (policy files_delete_staff already allows the OD; no storage policy changes).
--  * The OD sees «أرشيف البيانات» (person_arch_list) and restores (person_restore) like the TD; his session removes the
--    files still due (person_purge_due / person_purge_done).
--  * The OD's «معاينة مؤقتة» is view only in the page; nothing is widened on the server for it.
--  * Everything else stays as it was: the archive table stays closed to the API, no access for experts, administrative
--    users, additional experts, competitors or visitors; a direct API delete of a competitor / expert record is still
--    refused by the round 54 guard (docs_aperson_guard_t) for everyone.

-- ============ 1. the five round 54 functions: administrator or Official Delegate ============
-- Only the role check of each function changes; the rest of its body is kept exactly as round 54 left it.
do $$
declare f text; def text; n int := 0;
begin
  foreach f in array array['person_del(text,text,text)', 'person_restore(text,text)', 'person_arch_list()', 'person_purge_due(integer)', 'person_purge_done(jsonb)'] loop
    def := pg_get_functiondef(('public.' || f)::regprocedure);
    if position('if not (public.is_admin() or coalesce(public.my_role(), '''') = ''od'') then' in def) > 0 then continue; end if;   -- already applied
    if position('if not public.is_admin() then' in def) = 0 then raise exception 'round 57: unexpected body of %', f; end if;
    execute replace(def, 'if not public.is_admin() then', 'if not (public.is_admin() or coalesce(public.my_role(), '''') = ''od'') then');
    n := n + 1;
  end loop;
  raise notice 'round 57: % function(s) updated', n;
end $$;

-- grants unchanged from round 54 (signed-in users call them; the function checks the role); repeated for safety
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
    ('person_del', 'person_arch_list', 'person_purge_due', 'person_purge_done', 'person_restore') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;

-- ============ 2. table policy: delete of competitor / expert records for the TD and the OD ============
-- (round 35 kept these two collections to the TD; the round 54 guard still refuses any delete that is not person_del)
drop policy if exists docs_staff_del on public.docs;
create policy docs_staff_del on public.docs for delete using (public.my_role() in ('admin', 'od'));

-- ============ proof ============
select
  (select count(*) = 5 from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('person_del', 'person_restore', 'person_arch_list', 'person_purge_due', 'person_purge_done')
     and p.prosrc like '%if not (public.is_admin() or coalesce(public.my_role(), '''') = ''od'') then%'
     and p.prosrc not like '%if not public.is_admin() then%') as r57_td_od,
  (select prosrc like '%reason%' and prosrc like '%person_del_core%' from pg_proc where proname = 'person_del') as r57_reason_kept,
  exists (select 1 from pg_policies where tablename = 'docs' and policyname = 'docs_staff_del' and qual like '%''admin''%' and qual like '%''od''%') as r57_staff_del,
  exists (select 1 from pg_trigger where tgname = 'docs_aperson_guard_t' and not tgisinternal)
    and (select prosrc like '%ss.person_del%' from pg_proc where proname = 'person_guard') as r57_direct_delete_refused,
  (select relrowsecurity from pg_class where oid = 'public.person_archive'::regclass)
    and not has_table_privilege('anon', 'public.person_archive', 'select') and not has_table_privilege('authenticated', 'public.person_archive', 'select') as r57_archive_private,
  not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('person_del', 'person_arch_list', 'person_purge_due', 'person_purge_done', 'person_restore')
              and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute'))) as r57_grants,
  exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'files_delete_staff' and qual like '%''od''%') as r57_od_files_delete;
