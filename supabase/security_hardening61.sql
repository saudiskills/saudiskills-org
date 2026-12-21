-- Round 61: skills added from the WorldSkills list (flow «skset») — the list itself (codes and names only) is readable by every role,
-- so a competitor or additional expert of an added skill sees its name. Removal reasons are kept in the audit log, not in this list.
alter policy docs_public_read on public.docs using ((col = 'flow') and (id = any (array['reg', 'events', 'skset'])));

-- 61.2 Account sync: excluded (inactive) and former records never count. A full record that was excluded grants nothing,
--      and an expert who lost all his skills is not turned into an additional expert because of such records.
do $m$
declare d text;
begin
  d := pg_get_functiondef('public.expert_acc_sync(text)'::regprocedure);
  d := replace(d, $q$(d.data->>'full' = 'true' and coalesce(d.data->>'status', '') not in ('rejected', 'withdrawn'))$q$,
                  $q$(d.data->>'full' = 'true' and coalesce(d.data->>'status', '') not in ('rejected', 'withdrawn', 'inactive', 'former'))$q$);
  d := replace(d, $q$coalesce(d.data->>'status', '') not in ('approved', 'rejected', 'withdrawn'));$q$,
                  $q$coalesce(d.data->>'status', '') not in ('approved', 'rejected', 'withdrawn', 'inactive', 'former'));$q$);
  execute d;
end $m$;

-- 61.3 Functions no page, function, trigger, policy or scheduled job uses (review of 21 Dec 2026)
drop function if exists public.part_asia27_r59(boolean);
drop function if exists public.acad_eval_all();
drop function if exists public.acad_ready_get();
drop function if exists public.admin_log(integer, text, text);
drop function if exists public.refdoc_share(text, text, boolean);
