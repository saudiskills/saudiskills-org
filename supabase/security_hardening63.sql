-- Round 63 (25 Dec 2026, owner decision): each workshop is sent on its own.
--  * The expert sends a published workshop to all active competitors of the stage, or only to those he ticks
--    (ws_wk_info shows what will be sent; ws_wk_invite sends). Who received each workshop is kept in ws_wk_inv.
--  * The 30-minute reminder of a workshop goes only to those who received that workshop, and a draft workshop in
--    the same stage no longer stops the reminders of the published ones.
--  * Meeting links up to 2000 characters are accepted (Microsoft Teams links are long).
-- The general «جدول الورش» sending is retired from the page; ws_invite / ws_invite_info stay in place, unused.
-- No existing data is changed.

create table if not exists public.ws_wk_inv (
  n text not null, st text not null, wid text not null, cid text not null,
  at timestamptz not null default now(), by_email text,
  primary key (n, st, wid, cid));
alter table public.ws_wk_inv enable row level security;
revoke all on public.ws_wk_inv from public, anon, authenticated;

-- 63.1 long meeting links (in place)
do $r63_1$ declare d text := pg_get_functiondef('public.ws_plan(text,text)'::regprocedure);
begin
  if strpos(d, 'between 12 and 2000') > 0 then return; end if;
  if strpos(d, 'between 12 and 400') = 0 then raise exception 'round 63: ws_plan text differs; nothing changed'; end if;
  execute replace(d, 'between 12 and 400', 'between 12 and 2000');
end $r63_1$;

-- 63.2 one workshop of a stage
create or replace function public.ws_wk_get(p_n text, p_st text, p_wid text) returns jsonb
language sql stable security definer set search_path = public as $$
  select e from public.docs d
    cross join lateral jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) e
   where d.col = 'flow' and d.id = 'wsk__' || p_n || '__' || p_st and e->>'id' = p_wid limit 1
$$;
revoke all on function public.ws_wk_get(text, text, text) from public, anon, authenticated;

create or replace function public.ws_wk_issues(w jsonb) returns text[]
language sql immutable as $$
  select array_remove(array[
    case when coalesce(w->>'status', '') <> 'published' then 'draft' end,
    case when coalesce(w->>'from', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(w->>'t1', '') !~ '^\d{2}:\d{2}$' or coalesce(w->>'t2', '') !~ '^\d{2}:\d{2}$' then 'notime' end,
    case when length(coalesce(w->>'link', '')) not between 12 and 2000 or coalesce(w->>'link', '') !~ '^https://[^\s<>"'']+$' then 'nolink' end,
    case when coalesce(w->>'name', '') = '' then 'noname' end], null)
$$;

-- 63.3 what the expert sees before sending one workshop
create or replace function public.ws_wk_info(p_n text, p_st text, p_wid text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w jsonb; days jsonb; rc jsonb; la timestamptz; lc int;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false); end if;
  w := public.ws_wk_get(p_n, p_st, p_wid);
  if w is null then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('date', to_char(g, 'YYYY-MM-DD'), 't1', w->>'t1', 't2', w->>'t2') order by g), '[]'::jsonb) into days
    from generate_series(case when coalesce(w->>'from', '') ~ '^\d{4}-\d{2}-\d{2}$' then (w->>'from')::date end,
                         case when coalesce(w->>'from', '') ~ '^\d{4}-\d{2}-\d{2}$' then coalesce(nullif(w->>'to', ''), w->>'from')::date end, interval '1 day') g;
  select coalesce(jsonb_agg(jsonb_build_object('cid', d.id, 'name', left(coalesce(d.data->>'nameAr', ''), 80),
           'ok', lower(trim(coalesce(d.data->>'email', ''))) ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$',
           'sent', exists (select 1 from public.ws_wk_inv v where v.n = p_n and v.st = p_st and v.wid = p_wid and v.cid = d.id))
           order by d.data->>'nameAr'), '[]'::jsonb) into rc
    from public.docs d
   where d.col = 'competitors' and d.data->>'skill' = p_n and d.data->>'stage' = p_st and coalesce(d.data->>'status', 'active') = 'active';
  select max(v.at), count(*) into la, lc from public.ws_wk_inv v where v.n = p_n and v.st = p_st and v.wid = p_wid;
  return jsonb_build_object('ok', true, 'name', w->>'name', 'days', days, 'link', w->>'link', 'goal', w->>'goal',
    'issues', to_jsonb(public.ws_wk_issues(w)), 'rcpt', rc, 'left', public.mail_left(), 'sentAt', la, 'sentCnt', lc,
    'skill', p_n || coalesce(' ' || public.skill_name(p_n), ''));
end $$;
revoke all on function public.ws_wk_info(text, text, text) from public, anon;
grant execute on function public.ws_wk_info(text, text, text) to authenticated;

-- 63.4 send one workshop: p_ids null = every active competitor of the stage, otherwise only the ticked ones
create or replace function public.ws_wk_invite(p_n text, p_st text, p_wid text, p_ids jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w jsonb; k int; key text; tbl text; body text; stn text; skn text; arr jsonb; me text;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  if p_ids is not null and (jsonb_typeof(p_ids) <> 'array' or jsonb_array_length(p_ids) = 0 or jsonb_array_length(p_ids) > 200) then
    return jsonb_build_object('ok', false, 'reason', 'ids'); end if;
  w := public.ws_wk_get(p_n, p_st, p_wid);
  if w is null then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if array_length(public.ws_wk_issues(w), 1) is not null then return jsonb_build_object('ok', false, 'reason', 'incomplete', 'issues', to_jsonb(public.ws_wk_issues(w))); end if;
  create temp table if not exists ws_wk_to (cid text, email text, name text) on commit drop;
  truncate ws_wk_to;
  insert into ws_wk_to select r.cid, r.email, r.name from public.ws_rcpt(p_n, p_st) r where p_ids is null or p_ids ? r.cid;
  select count(*) into k from ws_wk_to;
  if k = 0 then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if public.mail_left() < k then return jsonb_build_object('ok', false, 'reason', 'cap', 'left', public.mail_left(), 'count', k); end if;
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then key := null; end;
  if coalesce(key, '') = '' then return jsonb_build_object('ok', false, 'reason', 'mail'); end if;
  stn := case p_st when 'intro' then 'ورش العمل التعريفية' else 'ورش العمل التخصصية' end;
  skn := p_n || coalesce(' ' || public.skill_name(p_n), '');
  select string_agg('<tr><td style="border:1px solid #d9d6ea;padding:6px 10px">' || public.ws_dow(g::date) || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || to_char(g, 'DD/MM/YYYY') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || (w->>'t1') || ' – ' || (w->>'t2') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px"><a href="' || public.esc_html(w->>'link') || '" style="color:#5b3fd6">رابط الحضور</a></td></tr>', '' order by g)
    into tbl from generate_series((w->>'from')::date, coalesce(nullif(w->>'to', ''), w->>'from')::date, interval '1 day') g;
  body := '<p>يسرّنا دعوتك لحضور ورشة «' || public.esc_html(left(w->>'name', 120)) || '» ضمن مرحلة ' || stn || ' في مهارة ' || public.esc_html(skn) || '.</p>'
       || '<table style="border-collapse:collapse;margin:12px 0;font-size:14px"><tr style="background:#f5f4fb"><th style="border:1px solid #d9d6ea;padding:6px 10px">اليوم</th><th style="border:1px solid #d9d6ea;padding:6px 10px">التاريخ</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الوقت</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الرابط</th></tr>' || tbl || '</table>'
       || case when coalesce(trim(w->>'goal'), '') <> '' then '<p>الهدف من الورشة: ' || public.esc_html(left(w->>'goal', 600)) || '</p>' else '' end
       || '<ul style="padding-inline-start:20px;margin:8px 0"><li>الحضور شرط للاستمرار في المسابقة، والحد الأدنى 90% من ورش المرحلة.</li>'
       || '<li>يُسجَّل حضورك في آخر 15 دقيقة من الورشة، برابط ورمز يعرضهما الخبير.</li>'
       || '<li>يصلك تذكير قبل بدء الورشة بثلاثين دقيقة.</li></ul>'
       || '<p>مع تمنياتنا لك بالتوفيق،<br>المهارات السعودية</p>';
  for arr in
    select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
             'subject', 'دعوة لحضور ورشة «' || left(w->>'name', 80) || '» – المهارات السعودية', 'html', public.mail_wrap(q.name, body)))
      from (select t.*, (row_number() over (order by t.cid) - 1) / 100 as grp from ws_wk_to t) q group by q.grp
  loop
    perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr,
      headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  end loop;
  select lower(pr.email) into me from public.profiles pr where pr.id = auth.uid();
  insert into public.ws_wk_inv(n, st, wid, cid, at, by_email) select p_n, p_st, p_wid, t.cid, now(), me from ws_wk_to t
    on conflict (n, st, wid, cid) do update set at = excluded.at, by_email = excluded.by_email;
  insert into public.mail_log(kind, n, st, ref, cnt) values ('ws_wk_invite', p_n, p_st, p_wid, k);
  return jsonb_build_object('ok', true, 'sent', k);
end $$;
revoke all on function public.ws_wk_invite(text, text, text, jsonb) from public, anon;
grant execute on function public.ws_wk_invite(text, text, text, jsonb) to authenticated;

-- 63.5 reminders: per published workshop, only to those who received it (a draft beside it no longer blocks)
create or replace function public.ws_remind() returns int
language plpgsql security definer set search_path = public as $$
declare x record; api_key text; k int; total int := 0; arr jsonb; body text; st_at timestamptz;
begin
  begin select s.decrypted_secret into api_key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then api_key := null; end;
  if coalesce(api_key, '') = '' then return 0; end if;
  for x in
    select i.n, i.st, e.value as d from (select distinct n, st from public.ws_wk_inv) i
      cross join lateral (select * from public.ws_plan(i.n, i.st)) p
      cross join lateral jsonb_array_elements(p.days) e
      where exists (select 1 from public.ws_wk_inv v where v.n = i.n and v.st = i.st and v.wid = e.value->>'wid')
        and not coalesce((select (w.data->>'closed')::boolean from public.docs w where w.col = 'flow' and w.id = 'ws__' || i.n || '__' || i.st), false)
  loop
    st_at := ((x.d->>'date') || ' ' || (x.d->>'t1'))::timestamp at time zone 'Asia/Riyadh';
    if st_at - now() < interval '24 minutes' or st_at - now() > interval '36 minutes' then continue; end if;
    insert into public.ws_reminded(key) values (x.n || '__' || x.st || '__' || (x.d->>'wid') || '_' || (x.d->>'date')) on conflict (key) do nothing;
    if not found then continue; end if;
    select count(*) into k from public.ws_rcpt(x.n, x.st) r
     where exists (select 1 from public.ws_wk_inv v where v.n = x.n and v.st = x.st and v.wid = x.d->>'wid' and v.cid = r.cid);
    if k = 0 or public.mail_left() < k then continue; end if;
    body := '<p>تبدأ ورشة «' || public.esc_html(x.d->>'name') || '» الساعة <span dir="ltr">' || (x.d->>'t1') || '</span>.</p>'
         || '<p><a href="' || public.esc_html(x.d->>'link') || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">رابط الحضور</a></p>';
    for arr in
      select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
               'subject', 'تذكير: ورشة ' || left(x.d->>'name', 60) || ' بعد نصف ساعة', 'html', public.mail_wrap(q.name, body)))
        from (select r.*, (row_number() over (order by r.cid) - 1) / 100 as grp from public.ws_rcpt(x.n, x.st) r
               where exists (select 1 from public.ws_wk_inv v where v.n = x.n and v.st = x.st and v.wid = x.d->>'wid' and v.cid = r.cid)) q group by q.grp
    loop
      perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr,
        headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'));
    end loop;
    update public.ws_reminded set cnt = k where key = x.n || '__' || x.st || '__' || (x.d->>'wid') || '_' || (x.d->>'date');
    insert into public.mail_log(kind, n, st, ref, cnt) values ('ws_remind', x.n, x.st, x.d->>'wid', k);
    total := total + k;
  end loop;
  return total;
end $$;
revoke all on function public.ws_remind() from public, anon, authenticated;

-- ============ checks (last row: all true) ============
select
  exists (select 1 from pg_class where relname = 'ws_wk_inv' and relrowsecurity) as r63_table_rls,
  (select prosrc like '%between 12 and 2000%' from pg_proc where proname = 'ws_plan') as r63_long_links,
  (has_function_privilege('authenticated', 'public.ws_wk_info(text,text,text)', 'execute')
   and has_function_privilege('authenticated', 'public.ws_wk_invite(text,text,text,jsonb)', 'execute')
   and not has_function_privilege('anon', 'public.ws_wk_invite(text,text,text,jsonb)', 'execute')) as r63_grants,
  (select prosrc like '%ws_wk_inv%' and prosrc not like '%array_length(p.issues%' from pg_proc where proname = 'ws_remind') as r63_remind,
  (select prosrc like '%ws_may%' from pg_proc where proname = 'ws_wk_invite') as r63_send_guard;
