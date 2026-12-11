-- =====================================================================
-- Round 46b (11 Dec 2026): the portal screens keep their pre-round-46 design and show the server numbers.
-- Users granted portal screens see the same numbers those screens showed them before:
--  · comp_scores: also for an executive viewer or additional expert granted «المتسابقون» (or the academy / kpi scope),
--    within his granted skills, and for an additional expert his own linked competitors.
--  · eval_can (acad_eval, acad_eval_all): also for a viewer or additional expert granted «الخبراء».
-- No other change. Safe to re-run.
-- =====================================================================
begin;

create or replace function public.eval_can(p_skill text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); gs text[];
begin
  if ro in ('admin', 'od') then return true; end if;
  if ro = 'expert' then return p_skill = any(coalesce(public.my_skills(), '{}')); end if;
  if (ro = 'viewer' and ('kpi' = any(public.my_scopes()) or public.my_grants() ?| array['academy', 'experts']))
     or (ro = 'assoc' and public.my_grants() ?| array['academy', 'experts']) then
    select coalesce(gskills, '{}') into gs from public.profiles where id = auth.uid();
    return coalesce(array_length(gs, 1), 0) = 0 or p_skill = any(gs);
  end if;
  return false;
end $$;
revoke all on function public.eval_can(text) from public, anon, authenticated;

create or replace function public.comp_scores(p_skill text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); sk text[]; gr boolean := false; own text[] := '{}';
begin
  if ro in ('admin', 'od') then sk := null;
  elsif ro = 'expert' then sk := coalesce(public.my_skills(), '{}');
  elsif ro in ('viewer', 'assoc') then
    gr := public.my_grants() ?| array['competitors', 'academy'] or (ro = 'viewer' and 'kpi' = any(public.my_scopes()));
    if gr then select case when coalesce(array_length(gskills, 1), 0) = 0 then null else gskills end into sk from public.profiles where id = auth.uid();
    else sk := '{}'; end if;
    if ro = 'assoc' then
      select coalesce(array_agg(d.id), '{}') into own from public.docs d, public.assoc_ids() a
       where d.col = 'competitors' and d.data->>'skill' = a.n and public.assoc_owns(d.data, a.xid, a.ref);
    end if;
  else return '[]'::jsonb; end if;
  if p_skill is not null and sk is not null and not (p_skill = any(sk)) and cardinality(own) = 0 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by (x->>'total')::numeric desc nulls last, x->>'name')
    from (select public.comp_score(d.id) || case when public.comp_lvl(d.id) = 'final' then jsonb_build_object('rd', public.comp_ready(d.id)) else '{}'::jsonb end x from public.docs d
           where d.col = 'competitors' and (p_skill is null or d.data->>'skill' = p_skill)
             and (sk is null or d.data->>'skill' = any(sk) or d.id = any(own))
             and public.comp_lvl(d.id) in ('pre', 'final')) q), '[]'::jsonb);
end $$;
revoke all on function public.comp_scores(text) from public, anon;
grant execute on function public.comp_scores(text) to authenticated;
commit;

select position('experts' in pg_get_functiondef('public.eval_can(text)'::regprocedure)) > 0 as eval_can_46b,
       position('assoc_ids' in pg_get_functiondef('public.comp_scores(text)'::regprocedure)) > 0 as comp_scores_46b;
