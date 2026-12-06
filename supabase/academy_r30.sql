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
alter table public.acad_tries add column if not exists sid text;
create unique index if not exists acad_kv_ses_uq on public.acad_kv (k) where k like 'ses|%';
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
     where skill = p_skill and (k like '%|' || c || '|%' or k = 'thr' or (k like 'ses|%' and v->>'cid' = c));
    -- تعديلات المحتوى: نصوص الدروس المفتوحة فقط، ولا تصل تعديلات الإجابات أبداً
    rows := rows || jsonb_build_object('edits', (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
      from public.acad_kv kv, jsonb_each(kv.v) e, lateral (select public.acad_open(p_skill, c) op) o
      where kv.skill = p_skill and kv.k = 'edits' and e.key not like 'key|%' and o.op->'lessons' ? split_part(e.key, '|', 1)));
    -- رمز التحضير لا يصل إلى المتسابق
    select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    comps := jsonb_build_array(jsonb_build_object('cid', c, 'name', (select coalesce(d.data->>'nameAr', '') from public.docs d where d.col = 'competitors' and d.id = c)));
  else
    select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) into rows from public.acad_kv
     where skill = p_skill and (ro <> 'viewer' or k not in ('edits', 'elog'));
    if ro = 'viewer' then
      select coalesce(jsonb_object_agg(key, case when key like 'ses|%' then value - 'code' - 'l' else value end), '{}'::jsonb) into rows from jsonb_each(rows);
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('cid', d.id, 'name', coalesce(d.data->>'nameAr', '')) order by d.data->>'nameAr'), '[]'::jsonb)
      into comps from public.docs d where d.col = 'competitors' and ids ? d.id;
  end if;
  return jsonb_build_object('ok', true, 'role', ro, 'cid', c, 'now', now(), 'kv', rows, 'comps', comps, 'skills', m->'skills',
    'tl_at', (select f.data->>'at' from public.docs f where f.col = 'flow' and f.id = 'trlist__' || p_skill and f.data->>'status' = 'approved'),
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


-- حزمة الصفحة دفعة واحدة: نصوص الدروس والاختبارات المفتوحة، والملفات العامة، وحزمة الخبير لمن يحق له
create or replace function public.acad_pack(p_skill text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m jsonb := public.acad_me(); ro text := m->>'role'; op jsonb;
begin
  if not public.acad_can(p_skill, 'read') then return null; end if;
  if ro = 'competitor' then op := public.acad_open(p_skill, m->>'cid'); end if;
  return jsonb_build_object(
    'les', (select coalesce(jsonb_object_agg(ref, body), '{}'::jsonb) from public.acad_files
             where skill = p_skill and aud = 'les' and (ro in ('expert','admin','od') or (ro = 'competitor' and op->'lessons' ? ref))),
    'pt',  (select coalesce(jsonb_object_agg(ref, body), '{}'::jsonb) from public.acad_files
             where skill = p_skill and aud = 'pt' and name like 'T:%' and (ro in ('expert','admin','od') or (ro = 'competitor' and op->'tests' @> to_jsonb(ref::int)))),
    'pub', (select coalesce(jsonb_object_agg(name, body), '{}'::jsonb) from public.acad_files where skill = p_skill and aud = 'pub' and mime = 'application/json'),
    'exp', case when ro in ('expert','admin','od') then (select coalesce(jsonb_object_agg(name, body), '{}'::jsonb) from public.acad_files
             where skill = p_skill and aud = 'exp' and mime = 'application/json') else null end);
end $$;

-- تحميل محتوى المهارة: لمدير النظام فقط
create or replace function public.acad_seed(p_skill text, p_kind text, p_rows jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  if not public.is_admin() then return jsonb_build_object('error', 'role'); end if;
  if p_skill !~ '^[0-9]{2}[A-Za-z]?$' then return jsonb_build_object('error', 'skill'); end if;
  if p_kind = 'reset' then
    delete from public.acad_struct where skill = p_skill; delete from public.acad_tests where skill = p_skill;
    return jsonb_build_object('ok', true);
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if p_kind = 'struct' then
      insert into public.acad_struct (skill, code, ord, ph, auto, rev) values (p_skill, r->>'code', (r->>'ord')::int, (r->>'ph')::int,
        array(select jsonb_array_elements_text(r->'auto')), array(select jsonb_array_elements_text(r->'rev')))
        on conflict (skill, code) do update set ord = excluded.ord, ph = excluded.ph, auto = excluded.auto, rev = excluded.rev;
    elsif p_kind = 'tests' then
      insert into public.acad_tests (skill, ph) values (p_skill, (r->>'ph')::int) on conflict do nothing;
    elsif p_kind = 'keys' then
      -- لا يُستبدل جواب عدّله الخبير
      insert into public.acad_keys (skill, k, spec) values (p_skill, r->>'k', r->'spec') on conflict (skill, k) do nothing;
    elsif p_kind = 'files' then
      insert into public.acad_files (skill, name, aud, ref, mime, body) values (p_skill, r->>'name', r->>'aud', r->>'ref', coalesce(r->>'mime', 'text/html'), r->>'body')
        on conflict (skill, name) do update set aud = excluded.aud, ref = excluded.ref, mime = excluded.mime, body = excluded.body, updated_at = now();
    else return jsonb_build_object('error', 'kind'); end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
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
  if coalesce((cur->>'ok')::boolean, false) then return jsonb_build_object('ok', true, 'n', (cur->>'n')::int, 'done', true); end if;
  if cur->>'d' = to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD') and coalesce((cur->>'dn')::int, 0) >= 10 then
    return jsonb_build_object('error', 'limit'); end if;
  select kv.v into cur from public.acad_kv kv where kv.skill = p_skill and kv.k = 'ex|' || c || '|' || p_k;
  n := coalesce((cur->>'n')::int, 0) + 1;
  cur := jsonb_build_object('n', n, 'ok', ok or coalesce((cur->>'ok')::boolean, false),
                            'first', case when n = 1 then ok else coalesce((cur->>'first')::boolean, false) end, 't', extract(epoch from now()) * 1000,
                            'd', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'),
                            'dn', case when cur->>'d' = to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD') then coalesce((cur->>'dn')::int, 0) + 1 else 1 end);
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
    if pre in ('rvs', 'pts', 'fts') then
      if jsonb_typeof(coalesce(p_v->'f', '[]'::jsonb)) <> 'array' or exists (select 1 from jsonb_array_elements_text(coalesce(p_v->'f', '[]'::jsonb)) x
           where x not like 'c/' || c || '/acad/%' or not exists (select 1 from storage.objects o where o.bucket_id = 'files' and o.name = x and o.owner = auth.uid())) then
        return jsonb_build_object('error', 'files'); end if;
    end if;
    if pre = 'rvs' then
      select s.code into code from public.acad_struct s where s.skill = p_skill and seg[3] = any(s.rev);
      if code is null or not (op->'lessons' ? code) then return jsonb_build_object('error', 'locked'); end if;
      -- لا تسليم جديد بعد اعتماد الخبير للتمرين
      if exists (select 1 from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ok') then
        return jsonb_build_object('error', 'done'); end if;
      -- إعادة التسليم بعد إرجاع الخبير للتمرين تُلغي الإرجاع ليعود التمرين إلى قائمة المراجعة
      delete from public.acad_kv where skill = p_skill and k = 'rvx|' || c || '|' || seg[3] and v->>'st' = 'ret';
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
    elsif pre = 'fts' then
      -- الاختبار النهائي يُفتح بعد اجتياز آخر اختبار مرحلة
      if not exists (select 1 from public.acad_kv where skill = p_skill and (v->>'pass')::boolean
                      and k = 'ptr|' || c || '|' || (select max(ph) from public.acad_tests where skill = p_skill)) then
        return jsonb_build_object('error', 'locked'); end if;
      if not exists (select 1 from public.acad_files where skill = p_skill and name = 'PUB'
                      and (body::jsonb->'FT') @> jsonb_build_array(jsonb_build_object('id', seg[3]))) then return jsonb_build_object('error', 'key'); end if;
      p_v := jsonb_build_object('f', coalesce(p_v->'f', '[]'::jsonb), 'n', coalesce((old->>'n')::int, 0) + 1, 't', extract(epoch from now()) * 1000);
    else return jsonb_build_object('error', 'key'); end if;
  else
    if pre not in ('rvx', 'ptr', 'pth', 'ftr', 'ses', 'edits', 'elog', 'thr', 'exprev', 'mk', 'ftm') then return jsonb_build_object('error', 'key'); end if;
    if pre = 'ses' then
      if p_v is not null then
        if coalesce(p_v->>'cid', '') = '' or not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = p_v->>'cid' and d.data->>'skill' = p_skill) then
          return jsonb_build_object('error', 'cid'); end if;
        if p_v->>'k' = 'r' and coalesce(p_v->>'l', '') !~ '^https://[^\s"''<>]+$' then return jsonb_build_object('error', 'link'); end if;
        p_v := p_v || jsonb_build_object('code', coalesce(old->>'code', lpad(((('x' || encode(extensions.gen_random_bytes(2), 'hex'))::bit(16)::int % 9000) + 1000)::text, 4, '0')));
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
declare s record; d record; en timestamptz; hd json := coalesce(current_setting('request.headers', true), '{}')::json;
  ip text; ih text; imgs jsonb; rec jsonb; bad boolean := false;
begin
  -- عنوان المتصل: ما يضيفه الوسيط (cf-connecting-ip أو آخر عنوان في x-forwarded-for)، لا ما يرسله المتصل
  ip := coalesce(nullif(hd->>'cf-connecting-ip', ''), nullif(trim(regexp_replace(coalesce(hd->>'x-forwarded-for', ''), '^.*,', '')), ''), 'none');
  ih := md5(ip || 'acad');
  delete from public.acad_tries where at < now() - interval '1 day';
  if (select count(*) from public.acad_tries where ip_hash = ih and at > now() - interval '15 minutes') >= 12
     or (select count(*) from public.acad_tries where sid = p_sid and at > now() - interval '1 day') >= 5 then return jsonb_build_object('error', 'limit'); end if;
  select skill, v into s from public.acad_kv where k = 'ses|' || p_sid;
  if s is null then insert into public.acad_tries (ip_hash, sid) values (ih, null); return jsonb_build_object('error', 'bad'); end if;
  en := to_timestamp(((s.v->>'t')::numeric + (s.v->>'m')::numeric * 60000) / 1000);
  if now() < en - interval '15 minutes' then return jsonb_build_object('error', 'early'); end if;
  if now() > en + interval '15 minutes' then return jsonb_build_object('error', 'late'); end if;
  if exists (select 1 from public.acad_kv where skill = s.skill and k = 'att|' || p_sid) then return jsonb_build_object('ok', true, 'again', true); end if;
  select * into d from public.docs where col = 'competitors' and id = s.v->>'cid';
  bad := d is null or lower(trim(d.data->>'email')) <> lower(trim(coalesce(p_email, '')))
     or regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g') <> regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')
     or coalesce(p_code, '') <> s.v->>'code';
  if bad then insert into public.acad_tries (ip_hash, sid) values (ih, p_sid); return jsonb_build_object('error', 'bad'); end if;
  rec := jsonb_build_object('cid', d.id, 'at', extract(epoch from now()) * 1000);
  if s.v->>'k' = 'o' then
    imgs := coalesce(p_extra->'imgs', '[]'::jsonb);
    if coalesce(trim(p_extra->>'prog'), '') = '' or coalesce(trim(p_extra->>'tasks'), '') = '' or jsonb_typeof(imgs) <> 'array' or jsonb_array_length(imgs) <> 3
       or exists (select 1 from jsonb_array_elements(imgs) x where jsonb_typeof(x) <> 'string' or x #>> '{}' !~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$' or length(x #>> '{}') > 520000)
       then return jsonb_build_object('error', 'fields'); end if;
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
    from public.acad_kv kv where k = 'ses|' || p_sid
$$;

-- ---------- 8. الصلاحيات على الدوال ----------
do $$ declare f text; begin
  foreach f in array array['acad_me()','acad_can(text,text)','acad_done(text,text,text)','acad_open(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['acad_state(text)','acad_file(text,text)','acad_check(text,text,jsonb)','acad_put(text,text,jsonb)',
                           'acad_key_set(text,text,jsonb)','acad_keys_get(text)','acad_fields(text)','acad_pack(text)','acad_seed(text,text,jsonb)'] loop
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

-- ---------- 10. المقياس الموحد في «تقييم المهارات» ----------
-- متميز 80% فأكثر، مقبول 60%–79%، دون الحد الأدنى أقل من 60%
update public.docs set data = data || '{"scoreOk":80,"scoreWarn":60}'::jsonb where col = 'flow' and id = 'kpiset';

drop policy if exists files_upload_acad_own on storage.objects;
create policy files_upload_acad_own on storage.objects as restrictive for insert to authenticated
  with check (not (bucket_id = 'files' and (storage.foldername(name))[1] = 'c' and (storage.foldername(name))[3] = 'acad')
              or (public.my_role() = 'competitor' and (storage.foldername(name))[2] = public.my_cid()));
