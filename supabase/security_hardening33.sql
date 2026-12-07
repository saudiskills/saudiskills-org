-- =====================================================================
-- Round 33 (7 Dec 2026): stage decisions belong to the skill expert; only account activation
-- (the last stage) stays with the administrator / Official Delegate. Results are final once applied.
-- 1) The expert may now approve attendance exceptions (ex__), exclusions (exreq__) and the practical
--    pass mark (cut__NN__practical), as he already does for the knowledge pass mark.
--    train__ / fin__ / act__ still need the administrator / delegate.
-- 2) Approved results are locked for the expert: an approved pass mark (cut__), a closed workshop (ws__)
--    and the practical scores (prs__) once the practical pass mark is approved. Delete is blocked too.
-- Administrators, the delegate and the server are not affected. Safe to re-run.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.expert_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pre text; cur text;
begin
  -- skill of equipment / quantity documents comes from their id (for every caller)
  if new.col = 'natlist' then new.skill := new.id;
  elsif new.col = 'boq' then new.skill := nullif(split_part(new.id, '__', 3), ''); end if;

  if coalesce(auth.role(), '') not in ('anon', 'authenticated') then return new; end if;   -- SQL editor / server
  if coalesce(public.my_role(), '') <> 'expert' then return new; end if;

  -- round 10: account activation is decided by the administrator / delegate only
  if new.col = 'competitors' then
    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt') || jsonb_strip_nulls(jsonb_build_object('activated', old.data->'activated', 'actAt', old.data->'actAt'));
    else
      new.data := new.data - 'activated' - 'actAt';
    end if;
  end if;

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
    -- round 33: applied results are final for the expert
    if tg_op = 'UPDATE' and ((pre = 'cut' and old.data->>'status' = 'approved') or (pre = 'ws' and coalesce(old.data->>'closed', '') = 'true')) then raise exception 'locked'; end if;
    if pre = 'prs' and exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'cut__' || split_part(new.id, '__', 2) || '__practical' and d.data->>'status' = 'approved') then raise exception 'locked'; end if;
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
    elsif pre in ('train', 'fin', 'act') then
      -- the expert submits; approving or rejecting belongs to the administrator / delegate (round 33: only these)
      select d.data->>'status' into cur from public.docs d where d.col = 'flow' and d.id = new.id;
      if new.data->>'status' in ('approved', 'rejected') and new.data->>'status' is distinct from cur then
        new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(cur, case when pre in ('train', 'fin') then 'draft' else 'pending' end)));
        new.data := new.data - 'approvedAt' - 'approvedBy' - 'decidedAt';
      end if;
    elsif pre = 'kta' then
      -- round 10: a competitor's test attempt is never the expert's to write
      if tg_op = 'UPDATE' then new.data := old.data;
      elsif not exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id) then raise exception 'forbidden'; end if;
    elsif pre = 'prs' and tg_op = 'UPDATE' then
      -- round 10: the expert grades; the submitted file and its times stay as the competitor left them
      new.data := (new.data - 'file' - 'at' - 'startedAt') || jsonb_strip_nulls(jsonb_build_object('file', old.data->'file', 'at', old.data->'at', 'startedAt', old.data->'startedAt'));
    end if;
  end if;
  return new;
end $function$;

-- an expert cannot delete an applied result either
create or replace function public.result_lock_del() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare pre text;
begin
  if coalesce(auth.role(), '') not in ('anon', 'authenticated') or coalesce(public.my_role(), '') <> 'expert' or old.col <> 'flow' then return old; end if;
  pre := split_part(old.id, '__', 1);
  if (pre = 'cut' and old.data->>'status' = 'approved') or (pre = 'ws' and coalesce(old.data->>'closed', '') = 'true') then raise exception 'locked'; end if;
  return old;
end $$;
revoke execute on function public.result_lock_del() from public, anon, authenticated;
drop trigger if exists docs_result_lock_del_t on public.docs;
create trigger docs_result_lock_del_t before delete on public.docs for each row execute function public.result_lock_del();

select (position('round 33' in pg_get_functiondef('public.expert_guard()'::regprocedure)) > 0) as guard_v33,
       exists (select 1 from pg_trigger where tgname = 'docs_result_lock_del_t') as del_lock;
