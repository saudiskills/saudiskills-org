-- =====================================================================
-- Round 30 (6 Dec 2026): أكاديمية المهارات السعودية — قاعدة البيانات
-- جداول جديدة فقط، ولا تعديل على الجداول أو الدوال القائمة.
-- كل الوصول عبر دوال تتحقق من الدور والمهارة؛ الجداول نفسها مغلقة.
-- الإجابات والحلول النموذجية لا تصل إلى المتسابق أبداً.
-- Safe to re-run.
-- =====================================================================

-- ---------- 1. الجداول ----------
-- بنية البرنامج لكل مهارة: الدروس بترتيبها، وتمارينها الآلية، وتمارين المراجعة، واختبارات المراحل
create table if not exists public.acad_struct (
  skill text not null,
  code  text not null,            -- رمز الدرس مثل 3.2.1
  ord   int  not null,            -- ترتيب الدرس في البرنامج
  ph    int  not null,            -- رقم المرحلة
  auto  text[] not null default '{}',   -- مفاتيح التمارين الآلية
  rev   text[] not null default '{}',   -- رموز تمارين المراجعة
  primary key (skill, code)
);
create table if not exists public.acad_tests (
  skill text not null, ph int not null, primary key (skill, ph)
);
-- إجابات التمارين الآلية: [[التسمية, القيمة أو {o,a}, السماحية]]
create table if not exists public.acad_keys (
  skill text not null, k text not null, spec jsonb not null,
  primary key (skill, k)
);
-- ملفات المحتوى: نص الدرس، وحزمة الخبير، وملفات الاختبارات، والصور
--   aud: pub (كل أعضاء المهارة) · les (نص درس، يُفتح للمتسابق حسب الشروط) · exp (الخبير والإدارة) · pt (ملفات اختبار مرحلة)
create table if not exists public.acad_files (
  skill text not null, name text not null, aud text not null check (aud in ('pub','les','exp','pt')),
  ref text,                        -- les: رمز الدرس · pt: رقم المرحلة
  mime text not null default 'text/html', body text not null,
  updated_at timestamptz not null default now(),
  primary key (skill, name)
);
-- حالة الأكاديمية: مفتاح وقيمة لكل مهارة (التسليمات، والتصحيح، والجلسات، وتعديلات المحتوى)
create table if not exists public.acad_kv (
  skill text not null, k text not null, v jsonb, by_email text,
  at timestamptz not null default now(),
  primary key (skill, k)
);
create index if not exists acad_kv_skill_idx on public.acad_kv (skill);
create table if not exists public.acad_log (
  id bigserial primary key, at timestamptz not null default now(),
  skill text, k text, by_email text, role text, before jsonb, after jsonb
);
create table if not exists public.acad_tries (ip_hash text, at timestamptz not null default now());
-- لقطة شهرية لمؤشرات لوحة الإدارة العليا
create table if not exists public.acad_snap (
  month text not null, skill text not null, data jsonb not null,
  at timestamptz not null default now(), primary key (month, skill)
);

do $$ declare t text; begin
  foreach t in array array['acad_struct','acad_tests','acad_keys','acad_files','acad_kv','acad_log','acad_tries','acad_snap'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------- 2. من المتصل ----------
-- المتسابق المعتمد في قائمة التدريب لمهارته
create or replace function public.acad_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ro text := public.my_role(); c text := public.my_cid(); sk text; ok boolean;
begin
  if ro = 'competitor' then
    select d.data->>'skill' into sk from public.docs d where d.col = 'competitors' and d.id = c;
    select exists (select 1 from public.docs f where f.col = 'flow' and f.id = 'trlist__' || sk
                   and f.data->>'status' = 'approved' and f.data->'ids' ? c) into ok;
    if not coalesce(ok, false) then return jsonb_build_object('role', null); end if;
    return jsonb_build_object('role', 'competitor', 'cid', c, 'skills', jsonb_build_array(sk));
  elsif ro = 'expert' then
    return jsonb_build_object('role', 'expert', 'skills', to_jsonb(public.my_skills()));
  elsif ro in ('admin', 'od') then
    return jsonb_build_object('role', ro, 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct), '[]'::jsonb));
  elsif ro = 'viewer' then
    return jsonb_build_object('role', 'viewer', 'skills', coalesce((select jsonb_agg(distinct skill) from public.acad_struct), '[]'::jsonb));
  end if;
  return jsonb_build_object('role', null);
end $$;

create or replace function public.acad_can(p_skill text, p_need text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role';
begin
  if ro is null or not (m->'skills' ? p_skill) then return false; end if;
  if p_need = 'read'  then return true; end if;
  if p_need = 'staff' then return ro in ('expert', 'admin', 'od'); end if;
  if p_need = 'comp'  then return ro = 'competitor'; end if;
  return false;
end $$;

-- ---------- 3. الفتح المشروط (يُحسب في الخادم) ----------
create or replace function public.acad_done(p_skill text, p_cid text, p_code text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select (select bool_and(coalesce((kv.v->>'ok')::boolean, false))
              from unnest(s.auto) a left join public.acad_kv kv on kv.skill = p_skill and kv.k = 'ex|' || p_cid || '|' || a) is not false
       and (select bool_and(exists (select 1 from public.acad_kv kv where kv.skill = p_skill and kv.k = 'rvs|' || p_cid || '|' || r))
              from unnest(s.rev) r) is not false
    from public.acad_struct s where s.skill = p_skill and s.code = p_code), false)
$$;

create or replace function public.acad_open(p_skill text, p_cid text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r record; prev record; o boolean; opened text[] := '{}'; done text[] := '{}'; tests int[] := '{}';
  tph int; all_done boolean; prev_t int; prev_ok boolean; first boolean := true; prev_open boolean := false;
begin
  for r in select * from public.acad_struct where skill = p_skill order by ord loop
    if first then o := true; first := false;
    elsif prev.ph = r.ph then o := prev_open and prev.code = any(done);
    elsif exists (select 1 from public.acad_tests t where t.skill = p_skill and t.ph = prev.ph) then
      o := exists (select 1 from public.acad_kv kv where kv.skill = p_skill and kv.k = 'pts|' || p_cid || '|' || prev.ph);
    else o := prev_open and prev.code = any(done); end if;
    if o then opened := opened || r.code; end if;
    if public.acad_done(p_skill, p_cid, r.code) then done := done || r.code; end if;
    prev := r; prev_open := o;
  end loop;
  for tph in select t.ph from public.acad_tests t where t.skill = p_skill order by t.ph loop
    select bool_and(s.code = any(done)) into all_done from public.acad_struct s where s.skill = p_skill and s.ph = tph;
    select max(t.ph) into prev_t from public.acad_tests t where t.skill = p_skill and t.ph < tph;
    prev_ok := prev_t is null or exists (select 1 from public.acad_kv kv where kv.skill = p_skill
                                         and kv.k = 'ptr|' || p_cid || '|' || prev_t and (kv.v->>'pass')::boolean);
    if coalesce(all_done, false) and prev_ok then tests := tests || tph; end if;
  end loop;
  return jsonb_build_object('lessons', to_jsonb(opened), 'done', to_jsonb(done), 'tests', to_jsonb(tests));
end $$;

-- ---------- 4. قراءة الحالة ----------
-- المتسابق: بياناته فقط. الخبير والإدارة: كل بيانات المهارة. الإدارة التنفيذية: قراءة فقط دون تعديلات المحتوى.
create or replace function public.acad_state(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; c text := m->>'cid'; ids jsonb; rows jsonb; comps jsonb;
begin
  if not public.acad_can(p_skill, 'read') then return jsonb_build_object('ok', false); end if;
  select coalesce(f.data->'ids', '[]'::jsonb) into ids from public.docs f where f.col = 'flow' and f.id = 'trlist__' || p_skill and f.data->>'status' = 'approved';
  ids := coalesce(ids, '[]'::jsonb);
  if ro = 'competitor' then
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into rows from public.acad_kv
     where skill = p_skill and (k like '%|' || c || '|%' or k in ('edits', 'thr')
            or (k like 'ses|%' and v->>'cid' = c));
    -- رمز التحضير لا يصل إلى المتسابق
    select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    comps := jsonb_build_array(jsonb_build_object('cid', c));
  else
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into rows from public.acad_kv
     where skill = p_skill and (ro <> 'viewer' or k not in ('edits', 'elog'));
    if ro = 'viewer' then
      select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' - 'link' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('cid', d.id, 'name', coalesce(d.data->>'nameAr', '')) order by d.data->>'nameAr'), '[]'::jsonb)
      into comps from public.docs d where d.col = 'competitors' and ids ? d.id;
  end if;
  return jsonb_build_object('ok', true, 'role', ro, 'cid', c, 'now', now(), 'kv', rows, 'comps', comps,
    'expert', (select coalesce(d.data->>'nameAr', '') from public.docs d where d.col = 'experts' and d.data->>'skill' = p_skill and coalesce(d.data->>'status', '') = 'approved' limit 1),
    'open', case when ro = 'competitor' then public.acad_open(p_skill, c) else null end,
    'struct', (select coalesce(jsonb_agg(jsonb_build_object('code', code, 'ph', ph, 'auto', auto, 'rev', rev) order by ord), '[]'::jsonb) from public.acad_struct where skill = p_skill),
    'tests', (select coalesce(jsonb_agg(ph order by ph), '[]'::jsonb) from public.acad_tests where skill = p_skill));
end $$;

-- ملفات المحتوى حسب الصلاحية
create or replace function public.acad_file(p_skill text, p_name text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; f public.acad_files; op jsonb;
begin
  if not public.acad_can(p_skill, 'read') then return null; end if;
  select * into f from public.acad_files where skill = p_skill and name = p_name;
  if f is null then return null; end if;
  if f.aud = 'exp' and ro not in ('expert', 'admin', 'od') then return null; end if;
  if ro = 'competitor' and f.aud in ('les', 'pt') then
    op := public.acad_open(p_skill, m->>'cid');
    if f.aud = 'les' and not (op->'lessons' ? f.ref) then return null; end if;
    if f.aud = 'pt' and not (op->'tests' @> to_jsonb(f.ref::int)) then return null; end if;
  end if;
  if ro = 'viewer' and f.aud <> 'pub' then return null; end if;
  return jsonb_build_object('mime', f.mime, 'body', f.body);
end $$;

-- ---------- 5. التحقق من التمرين الآلي في الخادم ----------
create or replace function public.acad_check(p_skill text, p_k text, p_vals jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare m jsonb := public.acad_me(); c text := m->>'cid'; sp jsonb; f jsonb; i int := 0; x numeric; t numeric; ok boolean := true;
  cur jsonb; code text; n int;
begin
  if not public.acad_can(p_skill, 'comp') then return jsonb_build_object('error', 'role'); end if;
  select s.code into code from public.acad_struct s where s.skill = p_skill and p_k = any(s.auto);
  if code is null or not (public.acad_open(p_skill, c)->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
  select spec into sp from public.acad_keys where skill = p_skill and k = p_k;
  if sp is null or jsonb_typeof(p_vals) <> 'array' or jsonb_array_length(p_vals) <> jsonb_array_length(sp) then return jsonb_build_object('error', 'input'); end if;
  for f in select * from jsonb_array_elements(sp) loop
    begin x := (p_vals->>i)::numeric; exception when others then return jsonb_build_object('error', 'input'); end;
    if x is null then return jsonb_build_object('error', 'input'); end if;
    if jsonb_typeof(f->1) = 'object' then ok := ok and x = (f->1->>'a')::numeric;
    else t := (f->>1)::numeric;
      if jsonb_typeof(f->2) = 'number' then ok := ok and abs(x - t) <= (f->>2)::numeric + 1e-12;
      elsif f->>2 = 'e' then ok := ok and abs(x - t) < 1e-9;
      elsif t = 0 then ok := ok and abs(x) < 1e-9;
      else ok := ok and abs(x - t) / abs(t) <= 0.03 + 1e-12; end if;
    end if;
    i := i + 1;
  end loop;
  select kv.v into cur from public.acad_kv kv where kv.skill = p_skill and kv.k = 'ex|' || c || '|' || p_k;
  n := coalesce((cur->>'n')::int, 0) + 1;
  cur := jsonb_build_object('n', n, 'ok', ok or coalesce((cur->>'ok')::boolean, false),
                            'first', case when n = 1 then ok else coalesce((cur->>'first')::boolean, false) end, 't', extract(epoch from now()) * 1000);
  insert into public.acad_kv (skill, k, v, by_email) values (p_skill, 'ex|' || c || '|' || p_k, cur, (select email from public.profiles where id = auth.uid()))
    on conflict (skill, k) do update set v = excluded.v, at = now();
  return jsonb_build_object('ok', ok, 'n', n);
end $$;

-- ---------- 6. الكتابة ----------
-- المتسابق: تسليم تمرين مراجعة أو اختبار مرحلة (ضمن ما فُتح له فقط).
-- الخبير والإدارة: التصحيح، ونتائج الاختبار النهائي، والجلسات، وتعديلات المحتوى.
create or replace function public.acad_put(p_skill text, p_k text, p_v jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; c text := m->>'cid'; seg text[] := string_to_array(p_k, '|');
  pre text := seg[1]; old jsonb; op jsonb; em text := (select email from public.profiles where id = auth.uid()); code text; r jsonb;
begin
  if not public.acad_can(p_skill, 'read') or ro = 'viewer' then return jsonb_build_object('error', 'role'); end if;
  if length(p_k) > 120 or p_k !~ '^[A-Za-z0-9_.|-]+$' then return jsonb_build_object('error', 'key'); end if;
  if pg_column_size(p_v) > 2000000 then return jsonb_build_object('error', 'size'); end if;
  select v into old from public.acad_kv where skill = p_skill and k = p_k;
  if ro = 'competitor' then
    if array_length(seg, 1) <> 3 or seg[2] <> c then return jsonb_build_object('error', 'key'); end if;
    op := public.acad_open(p_skill, c);
    if pre = 'rvs' then
      select s.code into code from public.acad_struct s where s.skill = p_skill and seg[3] = any(s.rev);
      if code is null or not (op->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
      -- لا تسليم جديد بعد اعتماد الخبير للتمرين
      if exists (select 1 from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and coalesce((v->>'ok')::boolean, false)) then
        return jsonb_build_object('error', 'done'); end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    elsif pre = 'pts' then
      if not (op->'tests' @> to_jsonb(seg[3]::int)) then return jsonb_build_object('error', 'locked'); end if;
      select v into r from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      if coalesce((r->>'pass')::boolean, false) then return jsonb_build_object('error', 'done'); end if;
      if r is not null then
        -- محاولة جديدة بعد عدم الاجتياز: تُحفظ المحاولة السابقة في السجل
        insert into public.acad_kv (skill, k, v, by_email) values (p_skill, 'pth|' || c || '|' || seg[3],
          coalesce((select v from public.acad_kv where skill = p_skill and k = 'pth|' || c || '|' || seg[3]), '[]'::jsonb) || jsonb_build_array(jsonb_build_object('s', old, 'r', r)), em)
          on conflict (skill, k) do update set v = excluded.v, at = now();
        delete from public.acad_kv where skill = p_skill and k = 'ptr|' || c || '|' || seg[3];
      end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + case when r is not null then 1 else case when old is null then 1 else 0 end end, 't', extract(epoch from now()) * 1000);
    else return jsonb_build_object('error', 'key'); end if;
  else
    if pre not in ('rvx', 'ptr', 'pth', 'ftr', 'ses', 'edits', 'elog', 'thr', 'exprev') then return jsonb_build_object('error', 'key'); end if;
    if pre = 'ses' then
      if p_v is not null then
        if coalesce(p_v->>'cid', '') = '' or not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = p_v->>'cid' and d.data->>'skill' = p_skill) then
          return jsonb_build_object('error', 'cid'); end if;
        if p_v->>'k' = 'r' and coalesce(p_v->>'l', '') !~ '^https://\S+$' then return jsonb_build_object('error', 'link'); end if;
        p_v := p_v || jsonb_build_object('code', coalesce(old->>'code', lpad((floor(random() * 9000) + 1000)::int::text, 4, '0')));
      end if;
    end if;
    if pre in ('rvx', 'ptr', 'ftr') and p_v is not null then p_v := p_v || jsonb_build_object('t', extract(epoch from now()) * 1000, 'by', em); end if;
  end if;
  if p_v is null then delete from public.acad_kv where skill = p_skill and k = p_k;
  else insert into public.acad_kv (skill, k, v, by_email) values (p_skill, p_k, p_v, em)
         on conflict (skill, k) do update set v = excluded.v, by_email = excluded.by_email, at = now(); end if;
  insert into public.acad_log (skill, k, by_email, role, before, after) values (p_skill, p_k, em, ro,
    case when pre in ('edits', 'elog') then null else old end, case when pre in ('edits', 'elog') then null else p_v end);
  return jsonb_build_object('ok', true, 'v', p_v);
end $$;

-- تعديل الخبير لإجابة تمرين آلي أو سماحيته (يُسجَّل في سجل التعديلات)
create or replace function public.acad_key_set(p_skill text, p_k text, p_spec jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare old jsonb; em text := (select email from public.profiles where id = auth.uid());
begin
  if not public.acad_can(p_skill, 'staff') then return jsonb_build_object('error', 'role'); end if;
  select spec into old from public.acad_keys where skill = p_skill and k = p_k;
  if old is null or jsonb_typeof(p_spec) <> 'array' or jsonb_array_length(p_spec) <> jsonb_array_length(old) then return jsonb_build_object('error', 'input'); end if;
  update public.acad_keys set spec = p_spec where skill = p_skill and k = p_k;
  insert into public.acad_log (skill, k, by_email, role, before, after) values (p_skill, 'key|' || p_k, em, public.my_role(), old, p_spec);
  return jsonb_build_object('ok', true);
end $$;

-- إجابات التمارين الآلية للخبير والإدارة فقط (للعرض وللتعديل)
create or replace function public.acad_keys_get(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.acad_can(p_skill, 'staff') then return null; end if;
  return (select coalesce(jsonb_object_agg(k, spec), '{}'::jsonb) from public.acad_keys where skill = p_skill);
end $$;

-- حقول التمرين الآلي للمتسابق: التسميات والخيارات دون الإجابة
create or replace function public.acad_fields(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.acad_can(p_skill, 'read') then return null; end if;
  return (select coalesce(jsonb_object_agg(k, (select jsonb_agg(case when jsonb_typeof(f->1) = 'object'
            then jsonb_build_array(f->0, jsonb_build_object('o', f->1->'o')) else jsonb_build_array(f->0) end)
            from jsonb_array_elements(spec) f)), '{}'::jsonb) from public.acad_keys where skill = p_skill);
end $$;

-- ---------- 7. التحضير برابط اللقاء (دون حساب) ----------
-- يُقبل في آخر 15 دقيقة من اللقاء وحتى 15 دقيقة بعد نهايته، للمتسابق المسجل في اللقاء فقط، والرد واحد عند أي خطأ.
create or replace function public.acad_checkin(p_sid text, p_email text, p_phone text, p_code text, p_extra jsonb default null) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare s record; d record; en timestamptz; ih text := md5(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for', '') || 'acad');
  imgs jsonb; rec jsonb;
begin
  if (select count(*) from public.acad_tries where ip_hash = ih and at > now() - interval '15 minutes') >= 12 then return jsonb_build_object('error', 'limit'); end if;
  insert into public.acad_tries (ip_hash) values (ih);
  select skill, v into s from public.acad_kv where k = 'ses|' || p_sid limit 1;
  if s is null then return jsonb_build_object('error', 'bad'); end if;
  en := to_timestamp(((s.v->>'t')::numeric + (s.v->>'m')::numeric * 60000) / 1000);
  if now() < en - interval '15 minutes' then return jsonb_build_object('error', 'early'); end if;
  if now() > en + interval '15 minutes' then return jsonb_build_object('error', 'late'); end if;
  if exists (select 1 from public.acad_kv where skill = s.skill and k = 'att|' || p_sid) then return jsonb_build_object('ok', true, 'again', true); end if;
  select * into d from public.docs where col = 'competitors' and id = s.v->>'cid';
  if d is null or lower(trim(d.data->>'email')) <> lower(trim(coalesce(p_email, '')))
     or regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g') <> regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')
     or coalesce(p_code, '') <> s.v->>'code' then return jsonb_build_object('error', 'bad'); end if;
  rec := jsonb_build_object('cid', d.id, 'at', extract(epoch from now()) * 1000);
  if s.v->>'k' = 'o' then
    imgs := coalesce(p_extra->'imgs', '[]'::jsonb);
    if coalesce(trim(p_extra->>'prog'), '') = '' or coalesce(trim(p_extra->>'tasks'), '') = '' or jsonb_array_length(imgs) <> 3
       or pg_column_size(imgs) > 1600000 then return jsonb_build_object('error', 'fields'); end if;
    rec := rec || jsonb_build_object('prog', left(p_extra->>'prog', 200), 'tasks', left(p_extra->>'tasks', 1000), 'imgs', imgs);
  end if;
  insert into public.acad_kv (skill, k, v, by_email) values (s.skill, 'att|' || p_sid, rec, lower(p_email));
  return jsonb_build_object('ok', true);
end $$;

-- بيانات صفحة التحضير: المهارة والموعد والنوع فقط
create or replace function public.acad_ses_info(p_sid text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('skill', skill, 't', v->'t', 'm', v->'m', 'k', v->'k',
           'done', exists (select 1 from public.acad_kv a where a.skill = kv.skill and a.k = 'att|' || p_sid))
    from public.acad_kv kv where k = 'ses|' || p_sid limit 1
$$;

-- ---------- 8. الصلاحيات على الدوال ----------
do $$ declare f text; begin
  foreach f in array array['acad_me()','acad_can(text,text)','acad_done(text,text,text)','acad_open(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['acad_state(text)','acad_file(text,text)','acad_check(text,text,jsonb)','acad_put(text,text,jsonb)',
                           'acad_key_set(text,text,jsonb)','acad_keys_get(text)','acad_fields(text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['acad_checkin(text,text,text,text,jsonb)','acad_ses_info(text)'] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;

-- ---------- 9. ملفات تسليم الأكاديمية في مخزن الموقع ----------
-- المسار: c/<رقم سجل المتسابق>/acad/<الملف>. المتسابق يرفع في مجلده (السياسة القائمة تسمح بـ c/)،
-- والخبير يفتح ملفات متسابقي مهارته، والإدارة تفتح كل الملفات (السياسة القائمة).
drop policy if exists files_read_acad on storage.objects;
create policy files_read_acad on storage.objects for select to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = 'c' and (storage.foldername(name))[3] = 'acad'
         and ( (public.my_role() = 'competitor' and (storage.foldername(name))[2] = public.my_cid())
            or (public.my_role() = 'expert' and exists (select 1 from public.docs d where d.col = 'competitors'
                  and d.id = (storage.foldername(name))[2] and d.data->>'skill' = any(public.my_skills()))) ));
