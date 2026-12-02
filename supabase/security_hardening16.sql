-- =====================================================================
-- Round 16 (2 Dec 2026): workshop schedule by e-mail and a reminder 30 minutes before each workshop.
-- The expert presses one button per workshop stage. The database decides who receives the message (active
-- competitors at that stage only), refuses to send while anything is missing (no published workshop, a draft
-- left, a workshop without times or without a meeting link), and stops before the daily e-mail allowance is
-- exceeded. The wording is fixed; nothing typed freely by the expert goes out. Needs round 12 (pg_net, Vault
-- secret resend_api_key) and round 15. Safe to re-run.
-- =====================================================================
create table if not exists public.mail_log (id bigserial primary key, kind text not null, n text, st text, ref text, cnt int not null default 1, at timestamptz not null default now());
create index if not exists mail_log_at_i on public.mail_log (at);
create table if not exists public.ws_invites (n text not null, st text not null, at timestamptz not null default now(), by_email text, cnt int not null, sig text, first_at timestamptz, primary key (n, st, at));
create table if not exists public.ws_reminded (key text primary key, cnt int, at timestamptz not null default now());
alter table public.mail_log enable row level security;
alter table public.ws_invites enable row level security;
alter table public.ws_reminded enable row level security;
revoke all on public.mail_log, public.ws_invites, public.ws_reminded from public, anon, authenticated;

create or replace function public.skill_name(p_n text) returns text
language sql immutable as $$
  select v.ar from (values
    ('05','التصميم الميكانيكي بالحاسب الآلي'),
    ('08','تطوير تطبيقات الأجهزة المحمولة'),
    ('09','تطوير التطبيقات البرمجية'),
    ('10','اللحام'),
    ('11','اختبار البرمجيات'),
    ('16','الإلكترونيات'),
    ('17','تقنيات الويب'),
    ('18','التمديدات الكهربائية'),
    ('23','الروبوتات المتنقلة ذاتية التشغيل'),
    ('29','تصفيف الشعر'),
    ('31','تقنية الأزياء'),
    ('34','الطهي'),
    ('38','التبريد والتكييف'),
    ('39','إدارة أنظمة شبكات تقنية المعلومات'),
    ('40','تقنية التصميم الجرافيكي'),
    ('53','الحوسبة السحابية'),
    ('54','الأمن السيبراني'),
    ('56','الاستقبال الفندقي'),
    ('58','البناء الرقمي'),
    ('59','تقنية التصميم الصناعي'),
    ('64','الأنظمة الجوية غير المأهولة')
  ) as v(n, ar) where v.n = p_n
$$;

-- e-mails still allowed today (Riyadh day). The allowance is  flow/mailset.daily  (default 90).
create or replace function public.mail_left() returns int
language plpgsql stable security definer set search_path = public as $$
declare cap int; used int;
begin
  begin select (d.data->>'daily')::int into cap from public.docs d where d.col = 'flow' and d.id = 'mailset'; exception when others then cap := null; end;
  cap := coalesce(cap, 90);
  select coalesce(sum(cnt), 0) into used from public.mail_log
    where at >= (date_trunc('day', now() at time zone 'Asia/Riyadh') at time zone 'Asia/Riyadh');
  return greatest(cap - used, 0);
end $$;
revoke all on function public.mail_left() from public, anon, authenticated;

create or replace function public.esc_html(t text) returns text language sql immutable as $$
  select replace(replace(replace(replace(coalesce(t, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;')
$$;

create or replace function public.mail_wrap(p_name text, p_body text) returns text language sql immutable as $$
  select '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:620px;margin:0 auto;padding:24px">'
      || '<p>السلام عليكم ورحمة الله وبركاته' || case when coalesce(trim(p_name), '') <> '' then '، ' || public.esc_html(trim(p_name)) else '' end || '</p>'
      || p_body
      || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها.</p></div>'
$$;

-- one row per workshop day of the published workshops of a stage, and what is missing
create or replace function public.ws_plan(p_n text, p_st text, out days jsonb, out issues text[], out sig text, out first_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare L jsonb; w jsonb; pub int := 0; nm text;
begin
  days := '[]'::jsonb; issues := array[]::text[];
  select d.data->'list' into L from public.docs d where d.col = 'flow' and d.id = 'wsk__' || p_n || '__' || p_st;
  if L is null or jsonb_typeof(L) <> 'array' then L := '[]'::jsonb; end if;
  for w in select e from jsonb_array_elements(L) e loop
    nm := left(coalesce(w->>'name', ''), 120);
    if coalesce(w->>'status', '') <> 'published' then issues := issues || ('draft:' || nm); continue; end if;
    pub := pub + 1;
    if nm = '' then issues := issues || 'noname:'::text; end if;
    if coalesce(w->>'from', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(w->>'t1', '') !~ '^\d{2}:\d{2}$' or coalesce(w->>'t2', '') !~ '^\d{2}:\d{2}$' then issues := issues || ('notime:' || nm); continue; end if;
    if length(coalesce(w->>'link', '')) not between 12 and 400 or (w->>'link') !~ '^https://[^\s<>"'']+$' then issues := issues || ('nolink:' || nm); continue; end if;
    days := days || coalesce((select jsonb_agg(jsonb_build_object('date', to_char(g, 'YYYY-MM-DD'), 't1', w->>'t1', 't2', w->>'t2', 'name', nm, 'link', w->>'link', 'wid', w->>'id'))
              from generate_series((w->>'from')::date, coalesce(nullif(w->>'to', ''), w->>'from')::date, interval '1 day') g), '[]'::jsonb);
  end loop;
  if pub = 0 then issues := issues || 'none'::text; end if;
  select coalesce(jsonb_agg(e order by e->>'date', e->>'t1'), '[]'::jsonb) into days from jsonb_array_elements(days) e;
  sig := md5(days::text);
  select min(((e->>'date') || ' ' || (e->>'t1'))::timestamp at time zone 'Asia/Riyadh') into first_at from jsonb_array_elements(days) e;
end $$;
revoke all on function public.ws_plan(text, text) from public, anon, authenticated;

create or replace function public.ws_rcpt(p_n text, p_st text) returns table (cid text, email text, name text)
language sql stable security definer set search_path = public as $$
  select d.id, lower(trim(d.data->>'email')), left(coalesce(d.data->>'nameAr', ''), 80) from public.docs d
   where d.col = 'competitors' and d.data->>'skill' = p_n and d.data->>'stage' = p_st and coalesce(d.data->>'status', 'active') = 'active'
     and lower(trim(coalesce(d.data->>'email', ''))) ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$'
$$;
revoke all on function public.ws_rcpt(text, text) from public, anon, authenticated;

create or replace function public.ws_may(p_n text, p_st text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_st in ('intro', 'special') and coalesce(p_n, '') ~ '^[A-Za-z0-9]{1,8}$'
     and (public.my_role() in ('admin', 'od') or (public.my_role() = 'expert' and p_n = any(public.my_skills())))
$$;
revoke all on function public.ws_may(text, text) from public, anon, authenticated;

-- what the expert sees before sending
create or replace function public.ws_invite_info(p_n text, p_st text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p record; k int; last record;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false); end if;
  select * into p from public.ws_plan(p_n, p_st);
  select count(*) into k from public.ws_rcpt(p_n, p_st);
  select * into last from public.ws_invites i where i.n = p_n and i.st = p_st order by i.at desc limit 1;
  return jsonb_build_object('ok', true, 'count', k, 'issues', to_jsonb(p.issues), 'days', p.days, 'left', public.mail_left(),
    'sentAt', last.at, 'sentCnt', last.cnt, 'changed', (last.at is not null and last.sig is distinct from p.sig));
end $$;
revoke all on function public.ws_invite_info(text, text) from public, anon;
grant execute on function public.ws_invite_info(text, text) to authenticated;

create or replace function public.ws_dow(d date) returns text language sql immutable as $$
  select (array['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'])[extract(dow from d)::int + 1]
$$;

-- send the schedule: {ok, sent} or {ok:false, reason: incomplete | none | cap | mail | forbidden}
create or replace function public.ws_invite(p_n text, p_st text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p record; k int; key text; tbl text; body text; stn text; skn text; arr jsonb; me text;
begin
  if not coalesce(public.ws_may(p_n, p_st), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden'); end if;
  select * into p from public.ws_plan(p_n, p_st);
  if array_length(p.issues, 1) is not null then return jsonb_build_object('ok', false, 'reason', 'incomplete', 'issues', to_jsonb(p.issues)); end if;
  select count(*) into k from public.ws_rcpt(p_n, p_st);
  if k = 0 then return jsonb_build_object('ok', false, 'reason', 'none'); end if;
  if public.mail_left() < k then return jsonb_build_object('ok', false, 'reason', 'cap', 'left', public.mail_left(), 'count', k); end if;
  begin select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then key := null; end;
  if coalesce(key, '') = '' then return jsonb_build_object('ok', false, 'reason', 'mail'); end if;
  stn := case p_st when 'intro' then 'ورش العمل التعريفية' else 'ورش العمل التخصصية' end;
  skn := p_n || coalesce(' ' || public.skill_name(p_n), '');
  select string_agg('<tr><td style="border:1px solid #d9d6ea;padding:6px 10px">' || public.ws_dow((e->>'date')::date) || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || to_char((e->>'date')::date, 'DD/MM/YYYY') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px" dir="ltr">' || (e->>'t1') || ' – ' || (e->>'t2') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px">' || public.esc_html(e->>'name') || '</td>'
      || '<td style="border:1px solid #d9d6ea;padding:6px 10px"><a href="' || public.esc_html(e->>'link') || '" style="color:#5b3fd6">رابط الحضور</a></td></tr>', '' order by e->>'date', e->>'t1')
    into tbl from jsonb_array_elements(p.days) e;
  body := '<p>تأهلت لمرحلة ' || stn || ' في مهارة ' || public.esc_html(skn) || '. جدول الورش:</p>'
       || '<table style="border-collapse:collapse;margin:12px 0;font-size:14px"><tr style="background:#f5f4fb"><th style="border:1px solid #d9d6ea;padding:6px 10px">اليوم</th><th style="border:1px solid #d9d6ea;padding:6px 10px">التاريخ</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الوقت</th><th style="border:1px solid #d9d6ea;padding:6px 10px">عنوان الورشة</th><th style="border:1px solid #d9d6ea;padding:6px 10px">الرابط</th></tr>' || tbl || '</table>'
       || '<p>الحضور شرط للاستمرار: الحد الأدنى 90% من الورش. يُسجَّل حضورك في آخر 15 دقيقة من كل ورشة برابط ورمز يعرضهما الخبير.</p>';
  for arr in
    select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
             'subject', 'جدول ' || stn || ' – المهارات السعودية', 'html', public.mail_wrap(q.name, body)))
      from (select r.*, (row_number() over (order by r.cid) - 1) / 100 as grp from public.ws_rcpt(p_n, p_st) r) q group by q.grp
  loop
    perform net.http_post(url := 'https://api.resend.com/emails/batch', body := arr,
      headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  end loop;
  select lower(pr.email) into me from public.profiles pr where pr.id = auth.uid();
  insert into public.ws_invites(n, st, by_email, cnt, sig, first_at) values (p_n, p_st, me, k, p.sig, p.first_at);
  insert into public.mail_log(kind, n, st, cnt) values ('ws_invite', p_n, p_st, k);
  return jsonb_build_object('ok', true, 'sent', k);
end $$;
revoke all on function public.ws_invite(text, text) from public, anon;
grant execute on function public.ws_invite(text, text) to authenticated;

-- every 5 minutes: remind 30 minutes before a workshop day starts (only stages whose schedule was sent)
create or replace function public.ws_remind() returns int
language plpgsql security definer set search_path = public as $$
declare x record; api_key text; k int; total int := 0; arr jsonb; body text; st_at timestamptz;
begin
  begin select s.decrypted_secret into api_key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1; exception when others then api_key := null; end;
  if coalesce(api_key, '') = '' then return 0; end if;
  for x in
    select i.n, i.st, e.value as d from (select distinct n, st from public.ws_invites) i
      cross join lateral (select * from public.ws_plan(i.n, i.st)) p
      cross join lateral jsonb_array_elements(p.days) e
      where array_length(p.issues, 1) is null
        and not coalesce((select (w.data->>'closed')::boolean from public.docs w where w.col = 'flow' and w.id = 'ws__' || i.n || '__' || i.st), false)
  loop
    st_at := ((x.d->>'date') || ' ' || (x.d->>'t1'))::timestamp at time zone 'Asia/Riyadh';
    if st_at - now() < interval '24 minutes' or st_at - now() > interval '36 minutes' then continue; end if;
    insert into public.ws_reminded(key) values (x.n || '__' || x.st || '__' || (x.d->>'wid') || '_' || (x.d->>'date')) on conflict (key) do nothing;
    if not found then continue; end if;
    select count(*) into k from public.ws_rcpt(x.n, x.st);
    if k = 0 or public.mail_left() < k then continue; end if;
    body := '<p>تبدأ ورشة «' || public.esc_html(x.d->>'name') || '» الساعة <span dir="ltr">' || (x.d->>'t1') || '</span>.</p>'
         || '<p><a href="' || public.esc_html(x.d->>'link') || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">رابط الحضور</a></p>';
    for arr in
      select jsonb_agg(jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(q.email),
               'subject', 'تذكير: ورشة ' || left(x.d->>'name', 60) || ' بعد نصف ساعة', 'html', public.mail_wrap(q.name, body)))
        from (select r.*, (row_number() over (order by r.cid) - 1) / 100 as grp from public.ws_rcpt(x.n, x.st) r) q group by q.grp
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

do $$ begin
  perform cron.unschedule('ss-ws-remind');
exception when others then null; end $$;
select cron.schedule('ss-ws-remind', '*/5 * * * *', 'select public.ws_remind()');
