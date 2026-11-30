-- =====================================================================
-- Security hardening, round 2 (2026-11-30). Safe to re-run.
-- =====================================================================
create table if not exists public.reg_tries (at timestamptz not null default now());
alter table public.reg_tries enable row level security;
revoke all on public.reg_tries from anon, authenticated;

create or replace function public.now_iso() returns text language sql stable as
$$ select to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') $$;
create or replace function public.now_riyadh() returns text language sql stable as
$$ select to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD"T"HH24:MI') $$;
-- is "now" inside a window whose ends are 'YYYY-MM-DD' or 'YYYY-MM-DDTHH:MM' (Riyadh time)?
create or replace function public.win_open(p_from text, p_to text) returns boolean language sql stable as
$$ select coalesce(p_from,'') <> '' and coalesce(p_to,'') <> ''
          and left(public.now_riyadh(), length(p_from)) >= p_from and left(public.now_riyadh(), length(p_to)) <= p_to $$;

create or replace function public.docs_derive() returns trigger
language plpgsql security definer set search_path = public as $$
declare seg text[]; pre text; r text; prot text[] := array['stage','status','activated','skill','score','scores','gradedAt','confirmed','rev','revNote','revAt','approved','approvedAt','pass','result','role','raw'];
  keep jsonb; api boolean; untrusted boolean; n int; ex boolean := false; t jsonb; mins numeric; started timestamptz;
begin
  new.updated_at := now();
  new.skill := null; new.cid := null;
  seg := string_to_array(new.id, '__'); pre := seg[1];
  r := public.my_role();
  api := coalesce(auth.role(), '') in ('anon', 'authenticated');   -- not the server key, not the SQL editor
  untrusted := api and (r is null or r = 'competitor');

  if untrusted then
    if new.id !~ '^[A-Za-z0-9_.-]{1,120}$' then raise exception 'bad id'; end if;
    new.data := replace(replace(new.data::text, '<', ''), '>', '')::jsonb;      -- no markup from the public
  end if;

  if new.col = 'competitors' then
    new.cid := new.id; new.skill := new.data->>'skill';
  elsif new.col = 'experts' then
    new.skill := new.data->>'skill';
  elsif new.col = 'flow' then
    if pre in ('kta','prs','trs') then new.skill := seg[2]; new.cid := seg[3];
    elsif pre in ('sps','cprof','cpp','ex','act') then
      new.cid := seg[2];
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre = 'exreq' then
      select d.data->>'skill' into new.skill from public.docs d where d.col = 'competitors' and d.id = seg[2];
    elsif pre in ('train','sp','xprof','ann','kt','ktk','grade','fin','prt','prep','xtdone','ws','wsk','cut') then new.skill := seg[2];
    end if;
    if pre = 'kt' and jsonb_typeof(new.data->'questions') = 'array' then
      new.data := jsonb_set(new.data, '{questions}', coalesce((select jsonb_agg(q - 'ans') from jsonb_array_elements(new.data->'questions') q), '[]'::jsonb));
    end if;
  else
    new.skill := coalesce(new.data->>'skill', new.data->>'n');
  end if;

  -- public registration flood limit
  if api and r is null and tg_op = 'INSERT' and new.col in ('competitors','experts') then
    delete from public.reg_tries where at < now() - interval '1 hour';
    select count(*) into n from public.reg_tries where at > now() - interval '10 minutes';
    if n >= 60 then raise exception 'too many registrations, try later'; end if;
    insert into public.reg_tries default values;
  end if;

  -- an upsert first passes here as INSERT even when the row exists; the UPDATE pass then applies the rules
  if tg_op = 'INSERT' and r = 'competitor' and new.col = 'flow' and pre in ('kta','prs') then
    ex := exists (select 1 from public.docs d where d.col = 'flow' and d.id = new.id);
  end if;
  if ex then
    null;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'kta' then
    -- knowledge test attempt: server clock, one attempt, locked after submit or when time is up
    select d.data into t from public.docs d where d.col = 'flow' and d.id = 'kt__' || seg[2];
    mins := coalesce(nullif(t->>'minutes','')::numeric, 60);
    if tg_op = 'INSERT' then
      if t is null or t->>'status' <> 'published' or not public.win_open(t->>'from', t->>'to') then raise exception 'test not available'; end if;
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso(), 'choices', '{}'::jsonb, 'done', false);
    elsif coalesce((old.data->>'done')::boolean, false) then
      new.data := old.data;
    else
      started := (old.data->>'startedAt')::timestamptz;
      if now() > started + (mins * interval '1 minute') + interval '2 minutes' or t->>'status' <> 'published' then
        new.data := old.data || jsonb_build_object('done', true, 'at', public.now_iso());
      elsif coalesce((new.data->>'done')::boolean, false) then
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end, 'done', true, 'at', public.now_iso());
      else
        new.data := old.data || jsonb_build_object('choices', case when jsonb_typeof(new.data->'choices') = 'object' then new.data->'choices' else old.data->'choices' end);
      end if;
    end if;
  elsif r = 'competitor' and new.col = 'flow' and pre = 'prs' then
    -- practical test submission: server clock for start and hand-in; nothing else is the competitor's to set
    if tg_op = 'INSERT' then
      new.data := jsonb_build_object('cid', seg[3], 'n', seg[2], 'startedAt', public.now_iso());
    else
      keep := old.data;
      if not (old.data ? 'startedAt') then keep := keep || jsonb_build_object('startedAt', public.now_iso()); end if;
      if new.data ? 'file' and (new.data->'file') is distinct from (old.data->'file') then
        keep := keep || jsonb_build_object('file', new.data->'file', 'at', public.now_iso());
      end if;
      new.data := keep;
    end if;
  elsif r = 'competitor' and tg_op = 'UPDATE' then
    select coalesce(jsonb_object_agg(k, old.data->k), '{}'::jsonb) into keep from unnest(prot) k where old.data ? k;
    new.data := (new.data - prot) || keep;
  elsif untrusted then
    if new.col in ('competitors', 'experts') then
      keep := case when new.data ? 'skill' then jsonb_build_object('skill', new.data->'skill') else '{}'::jsonb end;
      new.data := (new.data - prot) - array['exAt','exReason','exStage','res'] || keep;
      if new.col = 'competitors' then new.data := new.data || '{"stage":"eligibility"}'::jsonb;
      else new.data := new.data || '{"status":"nominated"}'::jsonb; end if;
    elsif tg_op = 'INSERT' then
      new.data := new.data - prot;
    end if;
  end if;
  return new;
end $$;

-- ---------- expert: reads as before; writes only his skill's documents (no global settings) ----------
drop policy if exists docs_expert_rw on public.docs;
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col <> 'audit' and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and id in ('roles')));
create or replace function public.expert_may_write(p_col text, p_id text, p_skill text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.my_role() = 'expert'
     and p_col in ('competitors','experts','flow','tasks','evals','readiness','audit','boq')
     and case when p_col = 'flow' then (p_skill = any(public.my_skills()) or split_part(p_id,'__',1) = 'fread')
              else (p_skill is null or p_skill = any(public.my_skills())) end
$$;
drop policy if exists docs_expert_insert on public.docs;
create policy docs_expert_insert on public.docs for insert to authenticated with check (public.expert_may_write(col, id, skill));
drop policy if exists docs_expert_update on public.docs;
create policy docs_expert_update on public.docs for update to authenticated
  using (col <> 'audit' and public.expert_may_write(col, id, skill)) with check (public.expert_may_write(col, id, skill));
drop policy if exists docs_expert_delete on public.docs;
create policy docs_expert_delete on public.docs for delete to authenticated
  using (col <> 'audit' and public.expert_may_write(col, id, skill));

-- ---------- competitor: tests are readable only while published and inside their window ----------
drop policy if exists docs_comp_read on public.docs;
create policy docs_comp_read on public.docs for select to authenticated
  using (public.my_role() = 'competitor' and (
          (col = 'competitors' and id = public.my_cid())
       or (col = 'flow' and cid = public.my_cid())
       or (col = 'flow' and cid is null and (skill is null or skill = any(public.my_skills()))
           and split_part(id,'__',1) not in ('roles','part','team','exreq','xtasks','xtdone','jrexp','grade','cut','evskills','prt','prep','ktk','kt'))
       or (col = 'flow' and split_part(id,'__',1) in ('kt','prt') and skill = any(public.my_skills())
           and data->>'status' = 'published' and public.win_open(data->>'from', data->>'to'))));
