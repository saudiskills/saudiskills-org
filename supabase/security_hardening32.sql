-- =====================================================================
-- Round 32 (7 Dec 2026): Security Advisor warnings.
-- 1) A fixed search_path for the 17 helper functions that had none (lint: function_search_path_mutable).
--    They use only built-ins and schema-qualified public.* calls, so behaviour does not change.
-- 2) The trigger function boq_expert_guard is fired by its trigger only; nobody calls it directly
--    (lint: anon/authenticated security definer function executable). Triggers still fire.
-- Not changed on purpose: the RPC functions the site calls (each checks the caller's role inside),
-- and the pg_net extension in public (used for mail and Drive; moving it means drop/recreate — after registration).
-- Safe to re-run.
-- =====================================================================
alter function public.assoc_owns(jsonb, text, text) set search_path = public, pg_temp;
alter function public.equip_item(jsonb) set search_path = public, pg_temp;
alter function public.esc_html(text) set search_path = public, pg_temp;
alter function public.exam_clean(jsonb, jsonb) set search_path = public, pg_temp;
alter function public.flow_reduced(text, jsonb) set search_path = public, pg_temp;
alter function public.mail_wrap(text, text) set search_path = public, pg_temp;
alter function public.money_items(jsonb) set search_path = public, pg_temp;
alter function public.money_keep(text, jsonb, jsonb) set search_path = public, pg_temp;
alter function public.money_strip(text, jsonb) set search_path = public, pg_temp;
alter function public.now_iso() set search_path = public, pg_temp;
alter function public.now_riyadh() set search_path = public, pg_temp;
alter function public.phone05(text) set search_path = public, pg_temp;
alter function public.riyadh_ts(text) set search_path = public, pg_temp;
alter function public.scopes_ok(text[]) set search_path = public, pg_temp;
alter function public.skill_name(text) set search_path = public, pg_temp;
alter function public.win_open(text, text) set search_path = public, pg_temp;
alter function public.ws_dow(date) set search_path = public, pg_temp;

revoke execute on function public.boq_expert_guard() from public, anon, authenticated;

-- check: both counts must be 0, and the sample calls must return the same values as before
select
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f'
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')) as no_path,
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'boq_expert_guard'
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))) as guard_open,
  public.phone05('966512345678') as phone, public.skill_name('54') as skill, public.ws_dow(date '2026-12-07') as dow,
  public.scopes_ok(array['kpi', 'x']) as scopes, length(public.now_riyadh()) as riyadh_len;
