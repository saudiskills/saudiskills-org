-- Round 64 (25 Dec 2026, owner decision): the meeting link of a workshop is not checked — any non-empty link is accepted
-- (the page adds https:// when it is missing). Links are still HTML-escaped in every email, so nothing in them can run.
-- In place: ws_plan (the «nolink» test) and ws_wk_issues. No data change.

do $r64$ declare d text := pg_get_functiondef('public.ws_plan(text,text)'::regprocedure);
  o text := $q$length(coalesce(w->>'link', '')) not between 12 and 2000 or (w->>'link') !~ '^https://[^\s<>"'']+$'$q$;
begin
  if strpos(d, 'round 64') > 0 then return; end if;
  if strpos(d, o) = 0 then raise exception 'round 64: ws_plan text differs; nothing changed'; end if;
  execute replace(d, o, $q$coalesce(trim(w->>'link'), '') = '' /* round 64: link not checked */$q$);
end $r64$;

create or replace function public.ws_wk_issues(w jsonb) returns text[]
language sql immutable as $$
  select array_remove(array[
    case when coalesce(w->>'status', '') <> 'published' then 'draft' end,
    case when coalesce(w->>'from', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(w->>'t1', '') !~ '^\d{2}:\d{2}$' or coalesce(w->>'t2', '') !~ '^\d{2}:\d{2}$' then 'notime' end,
    case when coalesce(trim(w->>'link'), '') = '' then 'nolink' end,   -- round 64: any non-empty link
    case when coalesce(w->>'name', '') = '' then 'noname' end], null)
$$;

-- checks (last row: all true)
select
  (select prosrc like '%round 64%' from pg_proc where proname = 'ws_plan') as r64_plan,
  (select prosrc like '%round 64%' and prosrc not like '%2000%' from pg_proc where proname = 'ws_wk_issues') as r64_issues,
  (select prosrc like '%esc_html(w->>''link'')%' from pg_proc where proname = 'ws_wk_invite') as link_escaped_in_mail;
