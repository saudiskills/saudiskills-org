-- =====================================================================
-- Round 25 (2 Dec 2026): a bill of quantities opened to the skill expert is visible to him at once,
-- without delegating the whole preparation screen. He reads it while it is open, submitted or approved,
-- and saves it while it is open, as long as it is not assigned to a workshop manager. Safe to re-run.
-- =====================================================================
create or replace function public.boq_assigned(p_id text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'boq' and d.id = p_id
                 and coalesce(d.data->>'status', '') = 'open' and coalesce(d.data->>'asgKind', 'x') <> 'w')
$$;
revoke all on function public.boq_assigned(text) from public, anon;
grant execute on function public.boq_assigned(text) to authenticated;

create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq','natlist')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              when p_col = 'natlist' then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))
              when p_col = 'boq' then (p_skill = any(public.my_skills()) and (public.prep_open(p_skill) or public.boq_assigned(p_id)))
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;
revoke execute on function public.expert_may_write(text,text,text) from anon;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team','files'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col <> 'natlist' or (skill is not null and public.prep_open(skill)))
         and (col <> 'boq' or (skill is not null and (public.prep_open(skill) or (coalesce(data->>'status', '') in ('open', 'submitted', 'approved') and coalesce(data->>'asgKind', 'x') <> 'w'))))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));
