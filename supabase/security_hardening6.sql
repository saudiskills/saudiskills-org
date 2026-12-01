-- Round 6 (1 Dec 2026): narrower expert writes, storage size cap, visitor grants.

-- 1) Expert: competitor/expert records only inside his own skill(s) (never records without a skill).
create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              when p_col in ('competitors','experts') then p_skill = any(public.my_skills())
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;

--    Expert never deletes competitor/expert records.
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col not in ('audit','competitors','experts') and public.expert_may_write(col, id, skill));

-- 2) Expert guard (runs after docs_derive): an expert's registration outside his skill is treated as a
--    public registration; an expert cannot change the status of an expert record.
create or replace function public.expert_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' or new.col not in ('competitors', 'experts') then return new; end if;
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
  return new;
end $$;
revoke all on function public.expert_guard() from public, anon, authenticated;
drop trigger if exists docs_zexpert_guard_t on public.docs;
create trigger docs_zexpert_guard_t before insert or update on public.docs
  for each row execute function public.expert_guard();

-- 3) Storage: 25 MB per file (the bucket limit applies to everyone; visitors are further limited to
--    the registration folder and to pdf / image / Word by policy).
update storage.buckets set file_size_limit = 26214400 where id = 'files';

-- 4) Visitors need insert (registration) and select (public documents) only.
revoke update, delete, truncate on public.docs from anon;
