-- =====================================================================
-- Agent channel: the correspondence agent's tasks reach the site automatically.
-- The token can ONLY add tasks to the management task list; it cannot read, edit or delete anything.
-- =====================================================================
create table if not exists public.agent_channel (
  id int primary key default 1 check (id = 1),
  token_hash text, created_at timestamptz, created_by text,
  last_used timestamptz, total int not null default 0, today date, today_count int not null default 0, bad_tries int not null default 0);
alter table public.agent_channel enable row level security;
revoke all on public.agent_channel from anon, authenticated;

create or replace function public.admin_new_agent_token() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare tok text; me public.profiles;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into me from public.profiles where id = auth.uid();
  tok := 'sst_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.agent_channel(id, token_hash, created_at, created_by, bad_tries)
  values (1, encode(extensions.digest(tok, 'sha256'), 'hex'), now(), me.email, 0)
  on conflict (id) do update set token_hash = excluded.token_hash, created_at = now(), created_by = excluded.created_by, bad_tries = 0;
  insert into public.role_log(by_email, target_email, action, detail) values (me.email, 'agent-channel', 'agent_token', '{}'::jsonb);
  return tok;
end $$;

create or replace function public.admin_agent_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_build_object('set', token_hash is not null, 'created_at', created_at, 'last_used', last_used, 'total', total, 'bad_tries', bad_tries) from public.agent_channel where id = 1), '{"set":false}'::jsonb);
end $$;

create or replace function public.admin_agent_revoke() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  update public.agent_channel set token_hash = null where id = 1;
end $$;

create or replace function public.agent_push_tasks(p_token text, p_tasks jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare ch public.agent_channel; t jsonb; added int := 0; skipped int := 0; ttl text; pr text; du text; nid text;
  clean text;
begin
  select * into ch from public.agent_channel where id = 1;
  if ch.token_hash is null or coalesce(p_token, '') = '' or ch.bad_tries >= 200
     or encode(extensions.digest(p_token, 'sha256'), 'hex') <> ch.token_hash then
    update public.agent_channel set bad_tries = bad_tries + 1 where id = 1 and token_hash is not null;
    perform pg_sleep(1);
    return jsonb_build_object('error', 'forbidden');
  end if;
  if jsonb_typeof(p_tasks) <> 'array' then return jsonb_build_object('error', 'tasks'); end if;
  if ch.today is distinct from current_date then update public.agent_channel set today = current_date, today_count = 0 where id = 1; ch.today_count := 0; end if;
  for t in select * from jsonb_array_elements(p_tasks) loop
    ttl := left(trim(regexp_replace(coalesce(t->>'title', ''), '[<>]', '', 'g')), 200);
    if ttl = '' then skipped := skipped + 1; continue; end if;
    if ch.today_count + added >= 60 then skipped := skipped + 1; continue; end if;        -- daily cap
    if exists (select 1 from public.docs d where d.col = 'mtasks' and trim(d.data->>'title') = ttl) then skipped := skipped + 1; continue; end if;
    pr := case when t->>'prio' in ('urgent','important','info') then t->>'prio' else 'important' end;
    du := case when coalesce(t->>'due', '') ~ '^\d{4}-\d{2}-\d{2}$' then t->>'due' else '' end;
    nid := 'ag' || encode(extensions.gen_random_bytes(8), 'hex');
    insert into public.docs(col, id, data) values ('mtasks', nid, jsonb_build_object(
      'title', ttl,
      'need', left(regexp_replace(coalesce(t->>'need', ''), '[<>]', '', 'g'), 1500),
      'src', left(regexp_replace(coalesce(t->>'src', ''), '[<>]', '', 'g'), 300),
      'review', left(regexp_replace(coalesce(t->>'review', ''), '[<>]', '', 'g'), 600),
      'due', du, 'prio', pr, 'notes', '[]'::jsonb, 'seen', '{}'::jsonb, 'fromAgent', true,
      'createdAt', public.now_iso(), 'createdBy', 'وكيل المراسلات', 'createdRole', 'agent'));
    added := added + 1;
  end loop;
  update public.agent_channel set last_used = now(), total = total + added, today_count = today_count + added, bad_tries = 0 where id = 1;
  return jsonb_build_object('added', added, 'skipped', skipped);
end $$;

revoke all on function public.admin_new_agent_token(), public.admin_agent_status(), public.admin_agent_revoke() from public, anon;
grant execute on function public.admin_new_agent_token(), public.admin_agent_status(), public.admin_agent_revoke() to authenticated;
revoke all on function public.agent_push_tasks(text, jsonb) from public;
grant execute on function public.agent_push_tasks(text, jsonb) to anon, authenticated;
