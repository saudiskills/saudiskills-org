-- =====================================================================
-- Round 12 (1 Dec 2026): account e-mails. When the administrator creates an account or sets a temporary
-- password, the database sends the sign-in details from noreply@saudiskills.org (Resend).
-- The sending key lives only in Supabase Vault under the name  resend_api_key ; without it nothing is sent.
-- Safe to re-run.
-- =====================================================================
create extension if not exists pg_net;

create or replace function public.send_account_mail(p_email text, p_name text, p_pw text, p_kind text default 'new') returns boolean
language plpgsql security definer set search_path = public as $$
declare key text; subj text; html text; nm text; pw text; lead text;
begin
  if coalesce(p_email, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or coalesce(p_pw, '') = '' then return false; end if;
  begin
    select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'resend_api_key' limit 1;
  exception when others then key := null; end;
  if coalesce(key, '') = '' then return false; end if;
  nm := replace(replace(replace(coalesce(nullif(trim(p_name), ''), ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  pw := replace(replace(replace(p_pw, '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
  if p_kind = 'reset' then
    subj := 'كلمة مرور مؤقتة جديدة – المهارات السعودية';
    lead := 'عُيّنت لحسابك في موقع المهارات السعودية كلمة مرور مؤقتة جديدة.';
  else
    subj := 'تم إنشاء حسابك – المهارات السعودية';
    lead := 'تم إنشاء حسابك في موقع المهارات السعودية.';
  end if;
  html := '<div dir="rtl" lang="ar" style="font-family:Tahoma,Arial,sans-serif;font-size:15px;line-height:1.9;color:#1a1147;max-width:560px;margin:0 auto;padding:24px">'
       || '<p>السلام عليكم ورحمة الله وبركاته' || case when nm <> '' then '، ' || nm else '' end || '</p>'
       || '<p>' || lead || '</p>'
       || '<table style="border-collapse:collapse;margin:12px 0" cellpadding="8">'
       || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">بريد الدخول</td><td style="border:1px solid #d9d6ea" dir="ltr">' || p_email || '</td></tr>'
       || '<tr><td style="border:1px solid #d9d6ea;background:#f5f4fb">كلمة المرور المؤقتة</td><td style="border:1px solid #d9d6ea;font-family:Consolas,monospace;font-size:16px" dir="ltr">' || pw || '</td></tr>'
       || '</table>'
       || '<p>للدخول: <a href="https://saudiskills.org/#login" style="color:#5b3fd6">https://saudiskills.org</a> ثم «الدخول».</p>'
       || '<p>يطلب منك الموقع تغيير كلمة المرور عند أول دخول. الكلمة المؤقتة صالحة 72 ساعة.</p>'
       || '<p style="color:#6b6790;font-size:13px">هذه رسالة آلية من الأمانة العامة للمسابقات الوطنية للمهارات، ولا يُستقبل الرد عليها. إن لم تكن تتوقع هذه الرسالة فتجاهلها.</p>'
       || '</div>';
  perform net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object('from', 'المهارات السعودية <noreply@saudiskills.org>', 'to', jsonb_build_array(p_email), 'subject', subj, 'html', html),
    headers := jsonb_build_object('Authorization', 'Bearer ' || key, 'Content-Type', 'application/json'));
  return true;
exception when others then
  return false;
end $$;
revoke all on function public.send_account_mail(text, text, text, text) from public, anon, authenticated;

do $$ declare s text; begin
  select pg_get_functiondef('public.admin_create_user(text,text,text,text[],text)'::regprocedure) into s;
  if position('send_account_mail' in s) = 0 then
    s := replace(s, 'return jsonb_build_object(''ok'', true, ''id'', uid, ''email'', e, ''password'', pw);',
                    'return jsonb_build_object(''ok'', true, ''id'', uid, ''email'', e, ''password'', pw, ''mailed'', public.send_account_mail(e, p_name, pw, ''new''));');
    if position('send_account_mail' in s) = 0 then raise exception 'admin_create_user: patch point not found'; end if;
    execute s;
  end if;
  select pg_get_functiondef('public.admin_set_password(uuid[],text)'::regprocedure) into s;
  if position('send_account_mail' in s) = 0 then
    s := replace(s, 'if p_password is null then given := given',
                    'perform public.send_account_mail(t.email, t.name, pw, ''reset'');' || chr(10) || '    if p_password is null then given := given');
    if position('send_account_mail' in s) = 0 then raise exception 'admin_set_password: patch point not found'; end if;
    execute s;
  end if;
end $$;
