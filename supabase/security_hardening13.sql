-- =====================================================================
-- Round 13 (1 Dec 2026): forgot password.
-- A visitor asks for a reset link by e-mail. The answer is always the same, whether the address is
-- registered, inactive, an administrator's, or over a limit. A link is mailed only to an active account that
-- is not an administrator. The link works once, for 30 minutes; the current password stays valid until the
-- new one is saved. Limits: 2 an hour and 4 a day per address, 5 an hour per visitor, 60 mails a day in all.
-- Only hashes of the link, the address and the visitor address are stored.
-- Needs round 12 (pg_net and the Vault secret resend_api_key). Safe to re-run.
-- =====================================================================
create table if not exists public.pw_reset (
  tok_hash text primary key,
  user_id  uuid not null references auth.users(id) on delete cascade,
  at       timestamptz not null default now(),
  used_at  timestamptz
);
create index if not exists pw_reset_user_i on public.pw_reset (user_id);
create table if not exists public.pw_reset_tries (
  kind    text not null,            -- ask | use
  em_hash text,
  ip_hash text,
  sent    boolean not null default false,
  at      timestamptz not null default now()
);
create index if not exists pw_reset_tries_i on public.pw_reset_tries (kind, at);
alter table public.pw_reset enable row level security;
alter table public.pw_reset_tries enable row level security;
revoke all on public.pw_reset, public.pw_reset_tries from public, anon, authenticated;

create or replace function public.send_reset_mail(p_email text, p_name text, p_kind text, p_link text default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare key text; subj text; html text; nm text; body text;
begin
  if coalesce(p_email, '') !~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' then return false; end if;
  if p_kind = 'link' and coalesce(p_link, '') !~ '^https://saudiskills\.org/#reset-[0-9a-f]{64}$' then return false; end if;
  begin
    select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1;
  exception when others then key := null; end;
  if coalesce(key, '') = '' then return false; end if;
  nm := replace(replace(replace(coalesce(nullif(trim(p_name), ''), ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  if p_kind = 'link' then
    subj := 'تعيين كلمة مرور جديدة – المهارات السعودية';
    body := '<p>وصلنا طلب لتعيين كلمة مرور جديدة لحسابك في موقع المهارات السعودية.</p>'
         || '<p><a href="' || p_link || '" style="display:inline-block;background:#5b3fd6;color:#ffffff;text-decoration:none;padding:10px 22px;border-radius:8px">تعيين كلمة مرور جديدة</a></p>'
         || '<p>الرابط صالح 30 دقيقة ويُستخدم مرة واحدة. كلمة المرور الحالية تبقى كما هي حتى تحفظ الجديدة.</p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم يعمل الزر فانسخ هذا الرابط إلى المتصفح:<br><span dir="ltr" style="word-break:break-all">' || p_link || '</span></p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم تطلب ذلك فتجاهل هذه الرسالة، ولن يتغير شيء في حسابك.</p>';
  else
    subj := 'تم تغيير كلمة المرور – المهارات السعودية';
    body := '<p>تم تغيير كلمة المرور لحسابك في موقع المهارات السعودية، وأُغلقت الجلسات المفتوحة على الحساب.</p>'
         || '<p>للدخول: <a href="https://saudiskills.org/#login" style="color:#5b3fd6">https://saudiskills.org</a> ثم «الدخول».</p>'
         || '<p style="color:#6b6790;font-size:13px">إن لم تكن أنت من غيّرها فتواصل مع الأمانة العامة: <span dir="ltr">info@saudiskills.org</span></p>';
  end if;
  html := '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:560px;margin:0 auto;padding:24px">'
       || '<p>السلام عليكم ورحمة الله وبركاته' || case when nm <> '' then '، ' || nm else '' end || '</p>'
       || body
       || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها.</p>'
       || '</div>';
  perform net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(p_email), 'subject', subj, 'html', html),
    headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  return true;
exception when others then
  return false;
end $$;
revoke all on function public.send_reset_mail(text, text, text, text) from public, anon, authenticated;

-- Always answers 'ok'.
create or replace function public.forgot_password(p_email text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare e text; eh text; ip text; n int; pr public.profiles; tok text; ok boolean := false;
begin
  e := lower(trim(coalesce(p_email, '')));
  if length(e) > 200 or e !~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' then return 'ok'; end if;
  delete from public.pw_reset_tries where at < now() - interval '1 day';
  delete from public.pw_reset where at < now() - interval '1 day';
  eh := md5('ss:e:' || e);
  ip := public.req_ip();
  if ip is not null then
    select count(*) into n from public.pw_reset_tries where kind = 'ask' and ip_hash = ip and at > now() - interval '1 hour';
    if n >= 5 then return 'ok'; end if;
  end if;
  select count(*) into n from public.pw_reset_tries where kind = 'ask' and at > now() - interval '10 minutes';
  if n >= 300 then return 'ok'; end if;                        -- flood guard on the table itself
  select count(*) into n from public.pw_reset_tries where kind = 'ask' and em_hash = eh and at > now() - interval '1 hour';
  if n < 2 then
    select count(*) into n from public.pw_reset_tries where kind = 'ask' and em_hash = eh;
    if n < 4 then
      select count(*) into n from public.pw_reset_tries where kind = 'ask' and sent;
      if n < 60 then
        select * into pr from public.profiles where lower(email) = e limit 1;
        if pr.id is not null and pr.active and pr.role <> 'admin' then
          tok := encode(gen_random_bytes(32), 'hex');
          delete from public.pw_reset where user_id = pr.id and used_at is null;
          insert into public.pw_reset(tok_hash, user_id) values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), pr.id);
          ok := public.send_reset_mail(pr.email, pr.name, 'link', 'https://saudiskills.org/#reset-' || tok);
          if not ok then delete from public.pw_reset where user_id = pr.id and used_at is null; end if;
        end if;
      end if;
    end if;
  end if;
  insert into public.pw_reset_tries(kind, em_hash, ip_hash, sent) values ('ask', eh, ip, ok);
  if ok then
    insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_reset_asked', '{}'::jsonb);
  end if;
  return 'ok';
exception when others then
  return 'ok';
end $$;
revoke all on function public.forgot_password(text) from public;
grant execute on function public.forgot_password(text) to anon, authenticated;

-- p_new null: only says whether the link is still good ('valid' / 'invalid').
-- Otherwise: 'ok' | 'weak' | 'invalid'.
create or replace function public.reset_password(p_token text, p_new text default null) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare ip text; n int; t public.pw_reset; pr public.profiles;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then return 'invalid'; end if;
  ip := public.req_ip();
  select count(*) into n from public.pw_reset_tries where kind = 'use' and at > now() - interval '1 hour' and (ip is null or ip_hash = ip);
  if n >= (case when ip is null then 200 else 20 end) then return 'invalid'; end if;
  insert into public.pw_reset_tries(kind, ip_hash) values ('use', ip);
  select * into t from public.pw_reset where tok_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if t.tok_hash is null or t.used_at is not null or t.at < now() - interval '30 minutes' then return 'invalid'; end if;
  select * into pr from public.profiles where id = t.user_id;
  if pr.id is null or not pr.active or pr.role = 'admin' then return 'invalid'; end if;
  if p_new is null then return 'valid'; end if;
  if length(p_new) < 8 or length(p_new) > 200 or p_new !~ '[A-Za-z]' or p_new !~ '[0-9]' or p_new !~ '[^A-Za-z0-9]' then return 'weak'; end if;
  update public.pw_reset set used_at = now() where tok_hash = t.tok_hash and used_at is null;
  if not found then return 'invalid'; end if;
  update auth.users set encrypted_password = crypt(p_new, gen_salt('bf')), updated_at = now() where id = pr.id;
  update public.profiles set must_change = false, updated_at = now() where id = pr.id;
  delete from public.pw_reset where user_id = pr.id and used_at is null;
  perform public.end_sessions(pr.id);
  insert into public.role_log(by_email, target_email, action, detail) values (pr.email, pr.email, 'password_changed', jsonb_build_object('via', 'reset_link'));
  perform public.send_reset_mail(pr.email, pr.name, 'changed', null);
  return 'ok';
end $$;
revoke all on function public.reset_password(text, text) from public;
grant execute on function public.reset_password(text, text) to anon, authenticated;
