-- Round 51 (12 Dec 2026): technical cleanup from the live review (approved by the owner).
-- Runs after round 50. Idempotent. Changes no behaviour: trigger functions are never called through the API,
-- and the four helpers keep their bodies; only grants and search_path change.
do $$
declare f record;
begin
  -- 1. trigger functions: nobody calls them directly
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace s on s.oid = p.pronamespace
           where s.nspname = 'public' and p.proname in ('comp_exat','comp_off_sync','comp_part_drop','comp_res_lock','comp_skill_sync',
                 'expert_one_approved','expert_rec_sync','profiles_off_fill','acad_mark_keep') loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
  end loop;
  -- 2. helpers without a fixed search_path
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace s on s.oid = p.pronamespace
           where s.nspname = 'public' and p.proname in ('ss_skills','ss_age25','ev_series','comp_num') loop
    execute format('alter function %s set search_path = public', f.sig);
  end loop;
end $$;

select
  not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace
              where s.nspname = 'public' and p.proname in ('comp_exat','comp_off_sync','comp_part_drop','comp_res_lock','comp_skill_sync',
                    'expert_one_approved','expert_rec_sync','profiles_off_fill','acad_mark_keep')
                and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))) as triggers_not_callable,
  not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace
              where s.nspname = 'public' and p.proname in ('ss_skills','ss_age25','ev_series','comp_num')
                and not coalesce(array_to_string(p.proconfig, ',') like '%search_path=%', false)) as helpers_search_path;
