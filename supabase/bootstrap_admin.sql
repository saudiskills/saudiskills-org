-- Run AFTER schema.sql, and AFTER creating the first user from
-- Authentication → Users → Add user (email + initial password, "Auto Confirm User" ticked).
-- Replace the email below with the administrator's email.
insert into public.profiles (id, email, name, role, skills, active, must_change, temp_set_at)
select id, lower(email), 'مدير النظام', 'admin', '{}', true, true, now()
from auth.users where lower(email) = lower('ADMIN_EMAIL_HERE')
on conflict (id) do update set role = 'admin', active = true;
