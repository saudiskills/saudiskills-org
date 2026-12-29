-- Round 67 (28 Dec 2026, owner approval «نفذ»): a competitor added by an expert is added at once, as a self-registered one.
--  1. comp_req_add(p) keeps every check (the expert's own skill, the registration rules, the deleted-person block,
--     duplicates) but no longer creates a request for the TD: it inserts the competitor record directly, exactly as the
--     public form leaves it (stage 'eligibility', no status, no account, no e-mail). The account is opened later in the
--     same way as for any self-registered competitor. The record keeps source 'expert_req', nomBy and nomAt for reference
--     only (not one of the expert's four nominations). No notice to the TD. The juniors routing trigger applies as usual.
--  2. comp_req_noins() still refuses a direct insert of a new competitor by an expert, except the one record that
--     comp_req_add is inserting in the same transaction (transaction-local setting ss.creq_add = the record id).
--  3. Requests still pending (flow/creq__, st = 'pending') are added the same way; a request that no longer meets the
--     rules (deleted person, duplicate) is left pending and counted in the report below.
-- Run once in the SQL editor. Each step is guarded: if the live function text differs, nothing changes.

begin;

-- 1. comp_req_add: insert the competitor directly
do $r67_1$ declare d text := pg_get_functiondef('public.comp_req_add(jsonb)'::regprocedure); a int; b int; t text;
begin
  if strpos(d, 'round 67') > 0 then return; end if;
  a := strpos(d, E'  rid := ''creq__'' || sk');
  b := strpos(d, E'  return jsonb_build_object(''ok'', true, ''id'', rid);');
  if a = 0 or b <= a then raise exception 'round 67: comp_req_add text differs; nothing changed'; end if;
  t := E'  -- round 67: added at once, as a self-registered competitor (no TD approval, no account, no notice)\n'
    || E'  rid := ''cx'' || substr(replace(gen_random_uuid()::text, ''-'', ''''), 1, 12);\n'
    || E'  perform set_config(''ss.creq_add'', rid, true);\n'
    || E'  insert into public.docs (col, id, data) values (''competitors'', rid, (d - ''status'') || jsonb_build_object(''stage'', ''eligibility'',\n'
    || E'    ''ref'', right(ph, 4), ''source'', ''expert_req'', ''nomBy'', left(coalesce(me.name, ''''), 120), ''nomAt'', left(public.now_riyadh(), 10)));\n'
    || E'  perform set_config(''ss.creq_add'', '''', true);\n'
    || E'  return jsonb_build_object(''ok'', true, ''id'', rid, ''cid'', rid, ''direct'', true);';
  execute substr(d, 1, a - 1) || t || substr(d, b + char_length(E'  return jsonb_build_object(''ok'', true, ''id'', rid);'));
end $r67_1$;

-- 2. the expert's direct insert stays refused, except the record comp_req_add is adding
create or replace function public.comp_req_noins()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  -- an upsert of an existing record also passes here as INSERT: only a new record is refused
  if new.col = 'competitors' and coalesce(auth.role(), '') in ('anon', 'authenticated') and coalesce(public.my_role(), '') = 'expert'
     and not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = new.id)
     and coalesce(current_setting('ss.creq_add', true), '') is distinct from new.id then   -- round 67: comp_req_add
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return new;
end $fn$;
revoke all on function public.comp_req_noins() from public, anon, authenticated;

-- 3. pending requests: added the same way
do $r67_3$ declare q record; x jsonb; em text; ph text; ncid text;
begin
  for q in select id, data from public.docs where col = 'flow' and id like 'creq\_\_%' and data->>'st' = 'pending' order by data->>'at' loop
    x := coalesce(q.data->'data', '{}'::jsonb); em := btrim(coalesce(x->>'email', '')); ph := coalesce(x->>'phone', '');
    continue when not (coalesce(q.data->>'skill', '') = any(public.ss_skills_all())) or x->>'skill' is distinct from q.data->>'skill';
    continue when public.person_hit(em, ph);
    continue when exists (select 1 from public.docs d where d.col = 'competitors' and (lower(btrim(coalesce(d.data->>'email', ''))) = lower(em)
                          or right(regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g'), 9) = right(ph, 9)));
    ncid := 'cx' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
    insert into public.docs (col, id, data) values ('competitors', ncid, (x - 'status') || jsonb_build_object('stage', 'eligibility',
      'ref', right(ph, 4), 'source', 'expert_req', 'nomBy', coalesce(q.data->>'byName', ''), 'nomAt', left(coalesce(q.data->>'at', public.now_riyadh()), 10), 'saudi', true));
    update public.docs set data = q.data || jsonb_build_object('st', 'approved', 'cid', ncid, 'data', jsonb_build_object('nameAr', x->>'nameAr'),
      'decidedAt', public.now_iso(), 'decidedBy', 'round 67 (auto)') where col = 'flow' and id = q.id;
  end loop;
end $r67_3$;

commit;

-- checks (all true) and what is left pending (counts only)
select
  (select prosrc like '%round 67%' and prosrc like '%ss.creq_add%' and prosrc not like '%''st'', ''pending''%insert%' from pg_proc where proname = 'comp_req_add') as r67_direct,
  (select prosrc like '%ss.creq_add%' from pg_proc where proname = 'comp_req_noins') as r67_noins,
  (select count(*) from public.docs where col = 'flow' and id like 'creq\_\_%' and data->>'st' = 'pending') as still_pending,
  (select count(*) from public.docs where col = 'competitors' and data->>'source' = 'expert_req' and id like 'cx%') as added_by_r67_path;
