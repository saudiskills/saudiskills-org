-- Round 66 (25 Dec 2026, owner approval «نفذ الجميع»): fixes found in the full review.
--  1. Juniors routing ran before the public-registration check, which allows only the 21 public skills, so a 14–16
--     year-old registering in 16 / 23 was refused («bad skill»). The routing now runs after that check (trigger renamed
--     so it fires after docs_reg_require_t) and sets the skill column too. Range unchanged: born 2011–2013 (India 2027).
--  2. «Another chance» (round 62): an expert may exclude at the eligibility stage for any reason, so «exStage =
--     eligibility» no longer blocks the return. What blocks it now is the competitor actually failing the registration
--     rules (not Saudi, or over the skill's age; juniors outside 2011–2013).
--  3. ws_wk_issues gets a fixed search_path (advisor warning).
--  4. The retired general schedule RPCs (ws_invite, ws_invite_info) are closed to signed-in users.
-- No data change.

-- 1
create or replace function public.comp_jr_route() returns trigger
language plpgsql security definer set search_path = public as $$
declare sk text := coalesce(new.data->>'skill', ''); byr int;
begin
  if tg_op <> 'INSERT' or new.col <> 'competitors' or sk = '' or sk like '%J' then return new; end if;
  if coalesce(new.data->>'birthYear', '') !~ '^\d{4}$' then return new; end if;
  byr := (new.data->>'birthYear')::int;
  if byr between 2011 and 2013 and exists (
       select 1 from public.docs d cross join lateral jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) x
        where d.col = 'flow' and d.id = 'skset' and x->>'n' = sk || 'J' and x->>'cat' = 'jr' and coalesce(x->>'active', 'true') <> 'false') then
    new.data := jsonb_set(new.data, '{skill}', to_jsonb(sk || 'J'));
    new.skill := sk || 'J';
  end if;
  return new;
end $$;
revoke all on function public.comp_jr_route() from public, anon, authenticated;
drop trigger if exists docs_ajr_route_t on public.docs;
drop trigger if exists docs_regz_jr_route_t on public.docs;
create trigger docs_regz_jr_route_t before insert on public.docs for each row execute function public.comp_jr_route();

-- 2 (expert_guard, in place)
do $r66$ declare d text := pg_get_functiondef('public.expert_guard()'::regprocedure);
  o text := $q$or coalesce(old.data->>'exStage', '') = 'eligibility'$q$;
  n text := $q$or coalesce(old.data->>'saudi', 'true') = 'false'   -- round 66: fails the registration rules
           or (coalesce(old.data->>'birthYear', '') ~ '^\d{4}$' and (
                 (sk like '%J' and (old.data->>'birthYear')::int not between 2011 and 2013)
              or (sk not like '%J' and (old.data->>'birthYear')::int < (case when sk in ('53','54','58','59') then 2003 else 2006 end))))$q$;
begin
  if strpos(d, 'round 66') > 0 then return; end if;
  if strpos(d, o) = 0 then raise exception 'round 66: expert_guard text differs; nothing changed'; end if;
  execute replace(d, o, n);
end $r66$;

-- 3
alter function public.ws_wk_issues(jsonb) set search_path = public, pg_temp;

-- 4
revoke execute on function public.ws_invite(text, text) from authenticated;
revoke execute on function public.ws_invite_info(text, text) from authenticated;

-- checks (last row: all true)
select
  exists (select 1 from pg_trigger where tgname = 'docs_regz_jr_route_t') and not exists (select 1 from pg_trigger where tgname = 'docs_ajr_route_t') as r66_route_after_check,
  (select prosrc like '%round 66%' and prosrc not like '%''exStage'', '''') = ''eligibility''%' from pg_proc where proname = 'expert_guard') as r66_restore_rule,
  (select coalesce(array_to_string(proconfig, ','), '') like '%search_path%' from pg_proc where proname = 'ws_wk_issues') as r66_path,
  (not has_function_privilege('authenticated', 'public.ws_invite(text,text)', 'execute')
   and not has_function_privilege('authenticated', 'public.ws_invite_info(text,text)', 'execute')) as r66_old_rpcs_closed;
