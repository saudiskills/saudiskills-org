-- Round 7 (1 Dec 2026): an expert reads only the competition plans that include one of his skills.
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));
