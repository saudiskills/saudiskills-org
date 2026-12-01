-- Round 8 (1 Dec 2026): equipment template, bills of quantities and price list are open to an expert
-- only for his own skill and only while preparation is delegated to it (flow/prep__<skill>.open, from date).
create or replace function public.prep_open(p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'prep__' || p_skill
                 and coalesce((d.data->>'open')::boolean, false)
                 and (coalesce(d.data->>'from','') = '' or (d.data->>'from') <= to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD')))
$$;
revoke all on function public.prep_open(text) from public, anon;
grant execute on function public.prep_open(text) to authenticated;

create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq','natlist')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              when p_col in ('boq','natlist') then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;

drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col not in ('audit','mtasks') and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team'))
         and not (col = 'experts' and coalesce(data->>'status','') = 'inactive')
         and (col not in ('natlist','boq') or (skill is not null and public.prep_open(skill)))
         and (col <> 'prices' or exists (select 1 from unnest(public.my_skills()) s where public.prep_open(s)))
         and (col <> 'plans'
              or exists (select 1 from jsonb_array_elements(case when jsonb_typeof(data->'cities') = 'array' then data->'cities' else '[]'::jsonb end) c,
                                       jsonb_array_elements(case when jsonb_typeof(c->'skills') = 'array' then c->'skills' else '[]'::jsonb end) k
                         where k->>'n' = any(public.my_skills()))
              or exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(data->'skills') = 'array' then data->'skills' else '[]'::jsonb end) n
                         where n = any(public.my_skills()))));

create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text;
begin
  -- skill of equipment / quantity documents comes from their id (for every caller)
  if new.col = 'natlist' then new.skill := new.id;
  elsif new.col = 'boq' then new.skill := nullif(split_part(new.id, '__', 3), ''); end if;

  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' then return new; end if;

  if new.col in ('competitors', 'experts') then
    if tg_op = 'INSERT' then
      if new.skill is null or not (new.skill = any(public.my_skills())) then
        if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
        new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;
        if new.col = 'competitors' then new.data := (new.data - 'status') || '{"stage":"eligibility"}'::jsonb;
        else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
      elsif new.col = 'experts' then
        new.data := new.data || '{"status":"nominated"}'::jsonb;
      end if;
    elsif tg_op = 'UPDATE' and new.col = 'experts' then
      if old.data ? 'status' then new.data := jsonb_set(new.data, '{status}', old.data->'status');
      else new.data := new.data - 'status'; end if;
    end if;

  elsif new.col in ('natlist', 'boq') then
    -- the expert fills and submits; approval belongs to the administrator / delegate, and approved documents are locked
    if tg_op = 'UPDATE' and old.data->>'status' = 'approved' then raise exception 'locked'; end if;
    if new.data->>'status' = 'approved' then
      new.data := jsonb_set(new.data, '{status}', to_jsonb(case when tg_op = 'UPDATE' then coalesce(old.data->>'status', 'draft') else 'draft' end));
    end if;

  elsif new.col = 'flow' then
    pre := split_part(new.id, '__', 1);
    if pre = 'prep' then
      -- delegation (open / from) and approval are not the expert's to set
      if tg_op = 'UPDATE' then
        if old.data->>'status' = 'approved' then raise exception 'locked'; end if;
        new.data := (new.data - 'open' - 'from') || jsonb_strip_nulls(jsonb_build_object('open', old.data->'open', 'from', old.data->'from'));
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(old.data->>'status', 'draft'))); end if;
      else
        new.data := new.data || '{"open":false,"from":""}'::jsonb;
        if new.data->>'status' = 'approved' then new.data := jsonb_set(new.data, '{status}', '"draft"'); end if;
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;
