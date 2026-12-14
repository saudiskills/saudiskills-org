-- Round 58 (14 Dec 2026): Security Advisor clean-up (SECURITY DEFINER functions executable by signed-in users / the public).
-- Runs after rounds 54, 55, 56 and 57. Idempotent. Grants only: no function body, search_path, SECURITY mode, policy,
-- table, view or data changes. The service_role keeps exactly the EXECUTE it had.
--
-- A. Newly closed (EXECUTE removed from public, anon, authenticated). Verified against HEAD (= live site): no page, no
--    script (index.html, academy*.html, academy-seed, assets/js/*.js; there are no Netlify functions) calls them, and no RLS
--    policy (tables or storage.objects), view, column default, check constraint, index, trigger condition or SECURITY
--    INVOKER function refers to them. They are called only from SECURITY DEFINER functions (run as their owner) or fire as triggers
--    (EXECUTE on a trigger function is checked only when the trigger is created, never when it fires):
--      admin_list_users()   old accounts reader; the page stopped calling it in round 27 (account_list replaced it)
--      is_admin()           role check used only inside SECURITY DEFINER functions
--      grant_skill_ok(text) skill-grant check used only inside SECURITY DEFINER functions
--      my_scopes()          scope list used only inside viewer_files() (SECURITY DEFINER); no page call, no policy (anon too)
--      boq_expert_guard()   trigger function of docs_boq_expert_guard (anon too)
-- B. Already closed by earlier rounds (internal helpers, trigger and scheduled-job functions: person_*, refdoc_by, refdoc_log,
--    refdoc_exp_sk, refdoc_is_event, part_sign_guard, ...): the same revoke is repeated so a database that drifted from the
--    scripts ends in the same state. On a database built from the scripts this part changes nothing.
-- Guard: a function is skipped (notice) if, on the database where this runs, any policy, view, default, check constraint,
-- index, trigger condition or SECURITY INVOKER function names it, or if it does not exist with that signature.
-- Kept on purpose: every function a page calls, the policy helpers (my_role, my_cid, my_skills, my_lvl, my_out, my_expert_ids,
-- my_files, viewer_files, imp_file, refdoc_obj_ok, expert_may_write, exam_file_ok, exam_upload_ok, public_upload_ok), and
-- functions the regression suites call directly as signed-in users (acad_eval_all, acad_ready_get, refdoc_share) or that the
-- documentation names as the administrator's reader (admin_log).

begin;

create temp table if not exists r58_fn (sig text primary key, grp text not null, oid oid, svc boolean, skipped text) on commit drop;
truncate r58_fn;
insert into r58_fn(sig, grp)
select 'public.' || s, 'A' from unnest(array['admin_list_users()', 'is_admin()', 'grant_skill_ok(text)', 'my_scopes()', 'boq_expert_guard()']) s
union all
select 'public.' || s, 'B' from unnest(array[
    'acad_can(text,text)', 'acad_done(text,text,text)', 'acad_kv_guard()', 'acad_mark_keep()',
    'acad_me()', 'acad_open(text,text)', 'acad_ready_refresh(text)', 'acad_skill_get()',
    'acad_skill_put(text,jsonb)', 'account_me()', 'admin_bulk(uuid[],text,text,text[])', 'admin_create_user(text,text,text,text[],text)',
    'admin_sessions_guard()', 'admin_set_password(uuid[],text)', 'assoc_ids()', 'boq_assigned(text)',
    'comp_del_off()', 'comp_exat()', 'comp_file_rm(text,text)', 'comp_files_purge(text)',
    'comp_lock()', 'comp_lvl(text)', 'comp_off_apply(uuid)', 'comp_off_calc(text)',
    'comp_off_sweep()', 'comp_off_sync()', 'comp_part_drop()', 'comp_ready(text)',
    'comp_res_lock()', 'comp_score(text)', 'comp_skill_sync()', 'docs_derive()',
    'docs_log_f()', 'docs_reg_require()', 'drive_api(text,text,jsonb)', 'drive_folder(text)',
    'drive_may(text)', 'drive_set(text,text)', 'drive_token()', 'end_sessions(uuid)',
    'equip_me()', 'equip_put(text,jsonb)', 'ev_ended(text)', 'ev_list()',
    'eval_can(text)', 'exam_ctx(text)', 'exam_may(text,text)', 'exam_plan(text,text)',
    'exam_sweep()', 'exam_view(jsonb)', 'expert_acc_link(text,text,text,text[],text,boolean)', 'expert_acc_sync(text)',
    'expert_guard()', 'expert_held(text)', 'expert_one_approved()', 'expert_rec_sync()',
    'expert_score(text)', 'expert_sessions_get()', 'gen_temp_password()', 'mail_left()',
    'my_grants()', 'my_profile()', 'part_drop(text)', 'part_elig(text,text,text,text)',
    'part_sign_guard()', 'person_accounts_off(text,text,text)', 'person_arch_apply(text[])', 'person_arch_candidates()',
    'person_arch_preview()', 'person_arch_put(text,text,jsonb,text,text)', 'person_del_core(text,text,text,text)', 'person_files_rm(text,text)',
    'person_files(text,text,jsonb,jsonb)', 'person_flows(text,text,jsonb)', 'person_guard()', 'person_hit(text,text)',
    'person_parts(text,text,jsonb,jsonb)', 'person_section(text,text,jsonb)', 'person_snap_scrub(text,text,text[])', 'prep_open(text)',
    'prof_mail_lock()', 'profile_sync()', 'profiles_grants_reset()', 'profiles_off_fill()',
    'record_mirror()', 'refdoc_aud_ok(public.refdocs)', 'refdoc_by()', 'refdoc_exp_sk(text)',
    'refdoc_granted(text)', 'refdoc_is_event(text)', 'refdoc_log(text,text,text)', 'req_ip()',
    'result_lock_del()', 'send_account_mail(text,text,text,text)', 'send_reset_mail(text,text,text,text)', 'skill_score(text,jsonb)',
    'snap_take()', 'staff_create(text,text,text,text,text[])', 'staff_set(uuid,text,text[],boolean)', 'sys_put(text,jsonb)',
    'ws_may(text,text)', 'ws_plan(text,text)', 'ws_rcpt(text,text)', 'ws_remind()',
    'ws_sess(text)']) s
on conflict do nothing;
update r58_fn set oid = to_regprocedure(sig);
update r58_fn set skipped = 'missing' where oid is null;
update r58_fn set skipped = 'not security definer' where oid is not null and not (select prosecdef from pg_proc where pg_proc.oid = r58_fn.oid);
update r58_fn set svc = has_function_privilege('service_role', oid, 'execute') where oid is not null;

-- reference guard on the target database
with src as (
  select coalesce(qual, '') || ' ' || coalesce(with_check, '') t from pg_policies
  union all select definition from pg_views where schemaname not in ('pg_catalog', 'information_schema')
  union all select definition from pg_matviews
  union all select pg_get_expr(adbin, adrelid) from pg_attrdef
  union all select pg_get_constraintdef(oid) from pg_constraint where contype = 'c'
  union all select pg_get_indexdef(indexrelid) from pg_index where indexprs is not null or indpred is not null
  union all select pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgqual is not null
  union all select p.prosrc from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where not p.prosecdef and n.nspname not in ('pg_catalog', 'information_schema') and p.prolang not in (12, 13))
update r58_fn f set skipped = 'referenced'
 where f.skipped is null and exists (select 1 from src where src.t ~ ('\m' || (select proname from pg_proc where pg_proc.oid = f.oid) || '\M'));

do $$
declare r record; n int := 0;
begin
  for r in select * from r58_fn order by grp, sig loop
    if r.skipped is not null then raise notice 'round 58: % skipped (%)', r.sig, r.skipped; continue; end if;
    execute format('revoke execute on function %s from public, anon, authenticated', r.oid::regprocedure);
    if r.svc then execute format('grant execute on function %s to service_role', r.oid::regprocedure); end if;
    n := n + 1;
  end loop;
  raise notice 'round 58: % function(s) closed to anon / authenticated', n;
end $$;

-- ============ proof ============
select
  (select count(*) = 5 from r58_fn where grp = 'A' and skipped is null) as r58_new_closed,
  not exists (select 1 from r58_fn where skipped is null
              and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))) as r58_revoked,
  not exists (select 1 from r58_fn where skipped is null and svc is distinct from has_function_privilege('service_role', oid, 'execute')) as r58_service_role_same,
  not exists (select 1 from r58_fn where skipped = 'referenced') as r58_no_refs,
  not exists (select 1 from unnest(array[
    'acad_check', 'acad_checkin', 'acad_eval', 'acad_fields', 'acad_file', 'acad_key_set', 'acad_keys_get', 'acad_pack',
    'acad_put', 'acad_ready_put', 'acad_seed', 'acad_ses_info', 'acad_state', 'account_create', 'account_delete', 'account_grants',
    'account_list', 'account_password', 'account_update', 'admin_export', 'admin_snap_get', 'admin_snaps', 'assoc_data', 'assoc_save',
    'assoc_sync', 'audit_add', 'change_my_password', 'comp_result', 'comp_scores', 'drive_begin', 'drive_connect', 'drive_done',
    'drive_share', 'drive_trash', 'editreq_doc', 'editreq_list', 'editreq_mark', 'editreq_submit', 'equip_list', 'equip_mark',
    'equip_note', 'equip_save', 'exam_handin', 'exam_info', 'exam_save', 'exam_send', 'exam_send_info', 'exam_start',
    'expert_doc_put', 'expert_docs', 'forgot_password', 'granted_data', 'mtask_save', 'my_docs', 'my_files', 'my_gone',
    'my_info_save', 'my_out', 'part_mine', 'part_pick', 'part_rm', 'person_arch_list', 'person_del', 'person_purge_done',
    'person_purge_due', 'person_restore', 'refdoc_del', 'refdoc_open', 'refdoc_save', 'refdocs_mine', 'reg_elig_ok', 'reset_password',
    'send_log', 'staff_list', 'track_lookup', 'trlist_exclude_rest', 'viewer_data', 'ws_checkin', 'ws_code', 'ws_info',
    'ws_invite', 'ws_invite_info']) c(n)
    where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.n)
       or exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.n
                  and not has_function_privilege('authenticated', p.oid, 'execute'))) as r58_client_rpcs_kept,
  not exists (select 1 from unnest(array['acad_checkin', 'acad_ses_info', 'exam_file_ok', 'exam_handin', 'exam_info', 'exam_save', 'exam_start',
    'exam_upload_ok', 'expert_may_write', 'forgot_password', 'my_cid', 'my_role', 'my_skills', 'public_upload_ok', 'reg_elig_ok',
    'reset_password', 'track_lookup', 'ws_checkin', 'ws_info']) c(n)
    where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.n and has_function_privilege('anon', p.oid, 'execute'))) as r58_anon_kept,
  not exists (select 1 from unnest(array['my_role', 'my_cid', 'my_skills', 'my_lvl', 'my_out', 'my_expert_ids', 'my_files', 'viewer_files', 'imp_file',
    'refdoc_obj_ok', 'expert_may_write', 'acad_eval_all', 'acad_ready_get', 'refdoc_share', 'admin_log']) c(n)
    where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.n and has_function_privilege('authenticated', p.oid, 'execute'))) as r58_helpers_kept;

commit;
