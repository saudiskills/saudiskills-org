-- =====================================================================
-- Round 55 (12 Dec 2026): «وثائق منظمة المهارات والاجتماعات» (Skills Organisation & Meetings Documents) and «ملفات المشاركة»
-- — approved by the owner. Runs after rounds 50–54. Idempotent (safe to re-run). The last statement returns one row of checks, all true.
--   * table refdocs + private bucket refdocs (up to 5 GB a file; files above 6 MB are sent by resumable upload)
--   * TD (role admin): add, edit, delete, «عرض للخبراء».  OD (role od): view and download every document.
--   * a document shared («عرض للخبراء», aud.exp) and tied to a participation event is shown, view only, in «ملفات المشاركة»
--     of that event: to the experts whose skill takes part in it (part__<ev>, skill «on»), and to the administrative users /
--     additional experts the TD granted the «المشاركات» screen (existing grants, key parts).
--     Shared and not tied to an event: every expert's «الملفات المهمة», and the users granted that screen (key files).
--     Never a document flagged «بيانات شخصية».
--   * every add / edit / delete / share / view / download writes a line in the existing decisions log (docs col audit).
--   * «الملفات المهمة» is closed to the OD: no read or change of its list (flow/files) and read confirmations (flow/fread__*),
--     and no read or delete of the files that list points to. Files uploaded there earlier stay, for the TD.
--   * Kuwait GCC 2027: competition dates 25–27 October 2027 in the server copy of the events list.
-- Nobody but the TD writes; all writes go through the functions below (security definer), never the table itself.
-- =====================================================================

-- ---------- 1. tables ----------
create table if not exists public.refdocs (
  id text primary key check (id ~ '^[A-Za-z0-9_-]{6,40}$'),
  title_ar text not null check (length(title_ar) between 1 and 300),
  title_en text not null default '' check (length(title_en) <= 300),
  cat text not null check (cat in ('corr', 'inv', 'rules', 'mins', 'lists', 'rep', 'fin', 'res')),
  ev text not null default '' check (ev ~ '^[A-Za-z0-9_-]{0,20}$'),
  doc_date date not null,
  src text not null default 'upload' check (src in ('upload', 'email', 'meeting', 'portal')),
  issuer text not null default '' check (length(issuer) <= 200),
  notes text not null default '' check (length(notes) <= 4000),
  personal boolean not null default false,
  fin boolean not null default false,
  act boolean not null default false,
  due text not null default '' check (length(due) <= 300),
  aud jsonb not null default '{}'::jsonb,          -- {"exp": bool}; ready for more audiences later
  files jsonb not null default '[]'::jsonb,        -- [{"p": "<id>/<f>.<ext>", "name": "...", "size": n, "type": "..."}]
  rel jsonb not null default '[]'::jsonb,          -- related document ids
  created_at timestamptz not null default now(), created_by uuid,
  updated_at timestamptz not null default now(), updated_by uuid);
alter table public.refdocs enable row level security;
revoke all on public.refdocs from anon, authenticated;
grant select on public.refdocs to authenticated;
drop policy if exists refdocs_staff_read on public.refdocs;
create policy refdocs_staff_read on public.refdocs for select to authenticated using (public.my_role() in ('admin', 'od'));

-- groups that are not participation events (missions, general correspondence); TD / OD read
create table if not exists public.refdoc_groups (id text primary key check (id ~ '^[A-Za-z0-9_-]{1,20}$'), ar text not null, en text not null default '',
  whn text not null default '', whr text not null default '', ord int not null default 0);
alter table public.refdoc_groups enable row level security;
revoke all on public.refdoc_groups from anon, authenticated;
grant select on public.refdoc_groups to authenticated;
drop policy if exists refdoc_groups_read on public.refdoc_groups;
create policy refdoc_groups_read on public.refdoc_groups for select to authenticated using (public.my_role() in ('admin', 'od'));
insert into public.refdoc_groups (id, ar, en, whn, whr, ord) values
  ('ga26', 'الجمعية العمومية للمهارات الآسيوية — دلي 2026', 'WorldSkills Asia GA — Dili 2026', '16–21 نوفمبر 2026', 'تيمور الشرقية', 1),
  ('wsi', 'WorldSkills International — تعاميم عامة', 'WorldSkills International — circulars', '', '', 2),
  ('wsa', 'WorldSkills Asia — مخاطبات عامة', 'WorldSkills Asia — general', '', '', 3)
on conflict (id) do nothing;

-- who has opened which shared document (clears the «وثيقة جديدة» item) — server only
create table if not exists public.refdoc_seen (uid uuid not null, doc_id text not null, at timestamptz not null default now(), primary key (uid, doc_id));
alter table public.refdoc_seen enable row level security;
revoke all on public.refdoc_seen from anon, authenticated;
-- a short permission to sign one file, written by refdoc_open (experts and the follow-up account) — server only
create table if not exists public.refdoc_grant (uid uuid not null, path text not null, at timestamptz not null default now());
create index if not exists refdoc_grant_i on public.refdoc_grant (uid, path, at);
alter table public.refdoc_grant enable row level security;
revoke all on public.refdoc_grant from anon, authenticated;

-- ---------- 2. helpers ----------
create or replace function public.refdoc_prev(p text) returns boolean language sql immutable set search_path = public as
$$ select lower(coalesce(substring(p from '\.([A-Za-z0-9]{1,5})$'), '')) in ('pdf', 'png', 'jpg', 'jpeg', 'webp', 'gif') $$;
create or replace function public.refdoc_is_event(p_ev text) returns boolean language sql stable security definer set search_path = public as
$$ select coalesce(p_ev, '') <> '' and exists (select 1 from jsonb_array_elements(public.ev_list()) e where e->>'id' = p_ev) $$;
drop function if exists public.refdoc_fu();
-- an administrative user / additional expert granted a screen through «الصلاحيات» (key parts or files, view or edit)
create or replace function public.refdoc_granted(p_k text) returns boolean language sql stable security definer set search_path = public as
$$ select coalesce((select p.role in ('viewer', 'assoc') and coalesce(p.grants->>p_k, '') in ('view', 'edit') from public.profiles p
                    where p.id = auth.uid() and p.active and not p.must_change and (p.off_at is null or p.off_at > now())), false) $$;
-- the expert's skills that take part in an event (part__<ev>: skill key or its juniors key, «on»)
create or replace function public.refdoc_exp_sk(p_ev text) returns text[] language sql stable security definer set search_path = public as
$$ select coalesce(array_agg(distinct regexp_replace(e.key, 'J$', '')), '{}')
     from public.docs d, jsonb_each(case when jsonb_typeof(d.data->'skills') = 'object' then d.data->'skills' else '{}'::jsonb end) e
    where d.col = 'flow' and d.id = 'part__' || p_ev and public.my_role() = 'expert'
      and jsonb_typeof(e.value) = 'object' and coalesce(e.value->>'on', 'false') = 'true'
      and regexp_replace(e.key, 'J$', '') = any(coalesce(public.my_skills(), '{}')) $$;
-- may the caller (expert / granted user) see this document?
create or replace function public.refdoc_aud_ok(r public.refdocs) returns boolean language sql stable security definer set search_path = public as
$$ select not r.personal and coalesce((r.aud->>'exp')::boolean, false) and case when public.refdoc_is_event(r.ev)
     then (public.my_role() = 'expert' and cardinality(public.refdoc_exp_sk(r.ev)) > 0) or public.refdoc_granted('parts')
     else coalesce(public.my_role(), '') = 'expert' or public.refdoc_granted('files') end $$;
-- storage: an expert / granted user object read needs the document shared to him, a previewable file, and his own permission of the last 5 minutes
create or replace function public.refdoc_obj_ok(p_name text) returns boolean language sql stable security definer set search_path = public as
$$ select public.refdoc_prev(p_name) and exists (
     select 1 from public.refdocs r where r.id = split_part(p_name, '/', 1) and r.files @> jsonb_build_array(jsonb_build_object('p', p_name)) and public.refdoc_aud_ok(r))
   and exists (select 1 from public.refdoc_grant g where g.uid = auth.uid() and g.path = p_name and g.at > now() - interval '5 minutes') $$;
create or replace function public.refdoc_by() returns text language sql stable security definer set search_path = public as
$$ select case public.my_role() when 'admin' then 'الممثل الفني' when 'od' then 'الممثل الرسمي'
     when 'expert' then 'خبير المهارة ' || coalesce((public.my_skills())[1], '') when 'assoc' then 'خبير إضافي'
     else coalesce((select nullif(title, '') from public.profiles where id = auth.uid()), 'مستخدم إداري') end $$;
create or replace function public.refdoc_log(p_id text, p_t text, p_n text default null) returns void language plpgsql security definer set search_path = public as $$
declare i text := 'a' || to_char(clock_timestamp() at time zone 'UTC', 'YYYYMMDDHH24MISSUS') || substr(md5(random()::text), 1, 6);
begin
  insert into public.docs(col, id, data) values ('audit', i, jsonb_build_object('at', to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'by', public.refdoc_by(), 'n', coalesce(nullif(p_n, ''), '—'), 't', left(regexp_replace(p_t, '[<>]', '', 'g'), 2000), 'rd', p_id));
end $$;
do $$ declare f text; begin
  foreach f in array array['refdoc_prev(text)', 'refdoc_is_event(text)', 'refdoc_granted(text)', 'refdoc_exp_sk(text)', 'refdoc_aud_ok(public.refdocs)', 'refdoc_obj_ok(text)', 'refdoc_by()', 'refdoc_log(text, text, text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f); end loop;
  -- the storage policies run as the caller
  execute 'grant execute on function public.refdoc_obj_ok(text) to authenticated';
  execute 'grant execute on function public.refdoc_prev(text) to authenticated';
end $$;

-- ---------- 3. storage: private bucket ----------
insert into storage.buckets (id, name, public) values ('refdocs', 'refdocs', false) on conflict (id) do nothing;
update storage.buckets set public = false, file_size_limit = 5368709120, allowed_mime_types = array[
  'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'image/gif',
  'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'text/csv', 'text/plain', 'message/rfc822', 'application/vnd.ms-outlook', 'application/zip', 'application/x-zip-compressed', 'application/octet-stream']
 where id = 'refdocs';
drop policy if exists refdocs_obj_ins on storage.objects;
create policy refdocs_obj_ins on storage.objects for insert to authenticated
  with check (bucket_id = 'refdocs' and public.my_role() = 'admin'
    and name ~ '^[A-Za-z0-9_-]{6,40}/[A-Za-z0-9_-]{6,40}\.(pdf|png|jpe?g|webp|gif|docx?|xlsx?|pptx?|csv|txt|eml|msg|zip)$');
drop policy if exists refdocs_obj_staff on storage.objects;
create policy refdocs_obj_staff on storage.objects for select to authenticated using (bucket_id = 'refdocs' and public.my_role() in ('admin', 'od'));
drop policy if exists refdocs_obj_aud on storage.objects;
create policy refdocs_obj_aud on storage.objects for select to authenticated
  using (bucket_id = 'refdocs' and public.my_role() in ('expert', 'viewer', 'assoc') and public.refdoc_obj_ok(name));
drop policy if exists refdocs_obj_del on storage.objects;
create policy refdocs_obj_del on storage.objects for delete to authenticated using (bucket_id = 'refdocs' and public.my_role() = 'admin');

-- ---------- 4. functions the page calls ----------
-- add / edit (TD). Files must already be in the bucket under <id>/.
create or replace function public.refdoc_save(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare i text := btrim(coalesce(p->>'id', '')); old public.refdocs; r public.refdocs; fl jsonb := '[]'::jsonb; x jsonb; pth text; aexp boolean; ev_ text;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return jsonb_build_object('ok', false, 'error', 'forbidden'); end if;
  if i !~ '^[A-Za-z0-9_-]{6,40}$' then return jsonb_build_object('ok', false, 'error', 'id'); end if;
  select * into old from public.refdocs where id = i;
  ev_ := btrim(coalesce(p->>'ev', ''));
  if ev_ <> '' and not public.refdoc_is_event(ev_) and not exists (select 1 from public.refdoc_groups g where g.id = ev_) then return jsonb_build_object('ok', false, 'error', 'ev'); end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p->'files') = 'array' then p->'files' else '[]'::jsonb end) loop
    pth := coalesce(x->>'p', '');
    if split_part(pth, '/', 1) <> i or not exists (select 1 from storage.objects o where o.bucket_id = 'refdocs' and o.name = pth) then return jsonb_build_object('ok', false, 'error', 'file'); end if;
    fl := fl || jsonb_build_array(jsonb_build_object('p', pth, 'name', left(regexp_replace(coalesce(x->>'name', ''), '[<>\x00-\x1f]', '', 'g'), 200),
      'size', coalesce((select (o.metadata->>'size')::bigint from storage.objects o where o.bucket_id = 'refdocs' and o.name = pth), nullif(x->>'size', '')::bigint, 0),
      'type', left(coalesce(x->>'type', ''), 100)));
  end loop;
  aexp := coalesce((p->'aud'->>'exp')::boolean, false);
  if aexp and coalesce((p->>'personal')::boolean, false) then return jsonb_build_object('ok', false, 'error', 'personal'); end if;
  if aexp and not exists (select 1 from jsonb_array_elements(fl) f where public.refdoc_prev(f->>'p')) then return jsonb_build_object('ok', false, 'error', 'nopreview'); end if;
  insert into public.refdocs as t (id, title_ar, title_en, cat, ev, doc_date, src, issuer, notes, personal, fin, act, due, aud, files, rel, created_by, updated_by)
  values (i, left(btrim(coalesce(p->>'title_ar', '')), 300), left(btrim(coalesce(p->>'title_en', '')), 300), coalesce(p->>'cat', ''), ev_,
    (p->>'doc_date')::date, coalesce(nullif(p->>'src', ''), 'upload'), left(btrim(coalesce(p->>'issuer', '')), 200), left(coalesce(p->>'notes', ''), 4000),
    coalesce((p->>'personal')::boolean, false), coalesce((p->>'fin')::boolean, false), coalesce((p->>'act')::boolean, false), left(btrim(coalesce(p->>'due', '')), 300),
    (coalesce(old.aud, '{}'::jsonb) - 'fu') || jsonb_build_object('exp', aexp), fl,
    coalesce(case when jsonb_typeof(p->'rel') = 'array' then (select jsonb_agg(v) from jsonb_array_elements_text(p->'rel') v where v ~ '^[A-Za-z0-9_-]{6,40}$') end, '[]'::jsonb),
    auth.uid(), auth.uid())
  on conflict (id) do update set title_ar = excluded.title_ar, title_en = excluded.title_en, cat = excluded.cat, ev = excluded.ev, doc_date = excluded.doc_date,
    src = excluded.src, issuer = excluded.issuer, notes = excluded.notes, personal = excluded.personal, fin = excluded.fin, act = excluded.act, due = excluded.due,
    aud = excluded.aud, files = excluded.files, rel = case when jsonb_typeof(p->'rel') = 'array' then excluded.rel else t.rel end, updated_at = now(), updated_by = auth.uid()
  returning * into r;
  perform public.refdoc_log(i, case when old.id is null then 'إضافة وثيقة: ' else 'تعديل وثيقة: ' end || r.title_ar);
  if coalesce((old.aud->>'exp')::boolean, false) <> aexp then
    perform public.refdoc_log(i, case when aexp then 'عرض وثيقة للخبراء: ' else 'إيقاف عرض وثيقة للخبراء: ' end || r.title_ar);
    if aexp then delete from public.refdoc_seen s where s.doc_id = i; end if; end if;
  return jsonb_build_object('ok', true, 'row', to_jsonb(r));
exception when check_violation or invalid_datetime_format or invalid_text_representation or not_null_violation then
  return jsonb_build_object('ok', false, 'error', 'invalid');
end $$;

-- sharing switch (TD): p_kind 'exp' («عرض للخبراء»)
create or replace function public.refdoc_share(p_id text, p_kind text, p_on boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.refdocs;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return jsonb_build_object('ok', false, 'error', 'forbidden'); end if;
  if p_kind <> 'exp' or p_on is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  select * into r from public.refdocs where id = p_id; if r.id is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
  if p_on and r.personal then return jsonb_build_object('ok', false, 'error', 'personal'); end if;
  if p_on and not exists (select 1 from jsonb_array_elements(r.files) f where public.refdoc_prev(f->>'p')) then return jsonb_build_object('ok', false, 'error', 'nopreview'); end if;
  if coalesce((r.aud->>p_kind)::boolean, false) = p_on then return jsonb_build_object('ok', true, 'row', to_jsonb(r)); end if;
  update public.refdocs set aud = aud || jsonb_build_object(p_kind, p_on), updated_at = now(), updated_by = auth.uid() where id = p_id returning * into r;
  if p_on then delete from public.refdoc_seen s where s.doc_id = p_id; end if;
  perform public.refdoc_log(p_id, case when p_on then 'عرض وثيقة للخبراء: ' else 'إيقاف عرض وثيقة للخبراء: ' end || r.title_ar);
  return jsonb_build_object('ok', true, 'row', to_jsonb(r));
end $$;

-- delete (TD): the page removes the files from the bucket first; the row goes only when none of its files is left
create or replace function public.refdoc_del(p_id text) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.refdocs;
begin
  if coalesce(public.my_role(), '') <> 'admin' then return jsonb_build_object('ok', false, 'error', 'forbidden'); end if;
  select * into r from public.refdocs where id = p_id; if r.id is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
  if exists (select 1 from storage.objects o where o.bucket_id = 'refdocs' and split_part(o.name, '/', 1) = p_id) then return jsonb_build_object('ok', false, 'error', 'files'); end if;
  delete from public.refdocs where id = p_id;
  delete from public.refdoc_seen where doc_id = p_id; delete from public.refdoc_grant where split_part(path, '/', 1) = p_id;
  update public.refdocs set rel = rel - p_id where rel ? p_id;
  perform public.refdoc_log(p_id, 'حذف وثيقة: ' || r.title_ar);
  return jsonb_build_object('ok', true);
end $$;

-- open one file to view (p_dl false) or download (p_dl true): checks, the decisions log, and for experts / granted users the 5-minute permission to sign it
create or replace function public.refdoc_open(p_id text, p_path text, p_dl boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.refdocs; ro text := coalesce(public.my_role(), ''); sk text;
begin
  select * into r from public.refdocs where id = p_id;
  if r.id is null or not (r.files @> jsonb_build_array(jsonb_build_object('p', coalesce(p_path, '')))) then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
  if ro in ('admin', 'od') then null;
  elsif ro in ('expert', 'viewer', 'assoc') then
    if coalesce(p_dl, false) or not public.refdoc_prev(p_path) or not public.refdoc_aud_ok(r) then return jsonb_build_object('ok', false, 'error', 'forbidden'); end if;
    delete from public.refdoc_grant where at < now() - interval '1 hour';
    insert into public.refdoc_grant(uid, path) values (auth.uid(), p_path);
    insert into public.refdoc_seen(uid, doc_id) values (auth.uid(), p_id) on conflict (uid, doc_id) do nothing;
    if ro = 'expert' then sk := (public.refdoc_exp_sk(r.ev))[1]; end if;
  else return jsonb_build_object('ok', false, 'error', 'forbidden'); end if;
  perform public.refdoc_log(p_id, case when coalesce(p_dl, false) then 'تحميل وثيقة: ' else 'عرض وثيقة: ' end || r.title_ar, sk);
  return jsonb_build_object('ok', true, 'path', p_path);
end $$;

-- the documents shared with the calling expert / granted user (previewable files only, no notes, issuer or action)
create or replace function public.refdocs_mine() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'event', public.refdoc_is_event(r.ev), 'title_ar', r.title_ar, 'title_en', r.title_en, 'doc_date', r.doc_date, 'ev', r.ev, 'cat', r.cat, 'src', r.src, 'fin', r.fin,
      'ev_ar', coalesce((select e->>'ar' from jsonb_array_elements(public.ev_list()) e where e->>'id' = r.ev limit 1), (select g.ar from public.refdoc_groups g where g.id = r.ev), ''),
      'ev_en', coalesce((select e->>'en' from jsonb_array_elements(public.ev_list()) e where e->>'id' = r.ev limit 1), (select g.en from public.refdoc_groups g where g.id = r.ev), ''),
      'files', (select jsonb_agg(jsonb_build_object('p', f->>'p', 'name', f->>'name', 'size', f->'size')) from jsonb_array_elements(r.files) f where public.refdoc_prev(f->>'p')),
      'seen', exists (select 1 from public.refdoc_seen s where s.uid = auth.uid() and s.doc_id = r.id)) order by r.doc_date desc, r.id), '[]'::jsonb)
  from public.refdocs r
  where public.my_role() in ('expert', 'viewer', 'assoc') and public.refdoc_aud_ok(r) and exists (select 1 from jsonb_array_elements(r.files) f where public.refdoc_prev(f->>'p')) $$;

do $$ declare f text; begin
  foreach f in array array['refdoc_save(jsonb)', 'refdoc_share(text, text, boolean)', 'refdoc_del(text)', 'refdoc_open(text, text, boolean)', 'refdocs_mine()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f); end loop;
end $$;

-- ---------- 5. «الملفات المهمة» closed to the OD (the TD only; experts keep their own view) ----------
create or replace function public.imp_file(p_name text) returns boolean language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.docs d where d.col = 'flow' and d.id = 'files' and position(p_name in d.data::text) > 0) $$;
revoke all on function public.imp_file(text) from public, anon;
grant execute on function public.imp_file(text) to authenticated;
drop policy if exists docs_od_no_files on public.docs;
create policy docs_od_no_files on public.docs as restrictive for all to authenticated
  using (not (public.my_role() = 'od' and col = 'flow' and (id = 'files' or id like 'fread\_\_%')))
  with check (not (public.my_role() = 'od' and col = 'flow' and (id = 'files' or id like 'fread\_\_%')));
drop policy if exists files_od_no_imp_sel on storage.objects;
create policy files_od_no_imp_sel on storage.objects as restrictive for select to authenticated
  using (not (bucket_id = 'files' and public.my_role() = 'od' and public.imp_file(name)));
drop policy if exists files_od_no_imp_del on storage.objects;
create policy files_od_no_imp_del on storage.objects as restrictive for delete to authenticated
  using (not (bucket_id = 'files' and public.my_role() = 'od' and public.imp_file(name)));

-- ---------- 6. Kuwait GCC 2027: competition 25–27 October 2027 (server copy of the events list, and a saved list if any) ----------
create or replace function public.ev_list() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select d.data->'list' from public.docs d where d.col = 'flow' and d.id = 'events'
                    and jsonb_typeof(d.data->'list') = 'array' and jsonb_array_length(d.data->'list') > 0),
    '[{"id":"gcc27","ar":"مسابقة WorldSkills GCC — الكويت","en":"WorldSkills GCC — Kuwait","start":"2027-10-25","end":"2027-10-27"},
      {"id":"asia27","ar":"مسابقة WorldSkills Asia — الهند","en":"WorldSkills Asia — India","start":"2027-12-01","end":"2027-12-31"},
      {"id":"ws26","ar":"المسابقة العالمية شنغهاي 2026","en":"WorldSkills Competition — Shanghai 2026","start":"2026-09-22","end":"2026-09-27","series":"world"},
      {"id":"ws28","ar":"المسابقة العالمية WorldSkills — اليابان","en":"WorldSkills Competition — Japan","start":"2028-11-15","end":"2028-11-20"}]'::jsonb) $$;
update public.docs d set data = jsonb_set(d.data, '{list}', (select jsonb_agg(case when e->>'id' = 'gcc27' and e->>'start' like '2027-11%'
      then (e - 'month') || '{"start":"2027-10-25","end":"2027-10-27"}'::jsonb else e end order by o) from jsonb_array_elements(d.data->'list') with ordinality x(e, o)))
 where d.col = 'flow' and d.id = 'events' and jsonb_typeof(d.data->'list') = 'array'
   and exists (select 1 from jsonb_array_elements(d.data->'list') e where e->>'id' = 'gcc27' and e->>'start' like '2027-11%');

-- ---------- 7. checks (all true) ----------
select
  (select relrowsecurity from pg_class where oid = 'public.refdocs'::regclass) and (select relrowsecurity from pg_class where oid = 'public.refdoc_seen'::regclass)
    and (select relrowsecurity from pg_class where oid = 'public.refdoc_grant'::regclass) as rls_on,
  not has_table_privilege('anon', 'public.refdocs', 'select') and not has_table_privilege('authenticated', 'public.refdocs', 'insert')
    and not has_table_privilege('authenticated', 'public.refdocs', 'update') and not has_table_privilege('authenticated', 'public.refdocs', 'delete') as table_writes_closed,
  (select not public and file_size_limit = 5368709120 from storage.buckets where id = 'refdocs') as bucket_private_5gb,
  (select count(*) = 4 from pg_policy where polname in ('refdocs_obj_ins', 'refdocs_obj_staff', 'refdocs_obj_aud', 'refdocs_obj_del')) as storage_policies,
  not has_function_privilege('anon', 'public.refdoc_save(jsonb)', 'execute') and not has_function_privilege('anon', 'public.refdocs_mine()', 'execute')
    and not has_function_privilege('authenticated', 'public.refdoc_log(text, text, text)', 'execute') as grants_ok,
  (select e->>'start' = '2027-10-25' and e->>'end' = '2027-10-27' from jsonb_array_elements(public.ev_list()) e where e->>'id' = 'gcc27') as gcc27_dates,
  (select count(*) = 3 from pg_policy where polname in ('docs_od_no_files', 'files_od_no_imp_sel', 'files_od_no_imp_del')) and not exists (select 1 from pg_proc where proname = 'refdoc_fu') as od_files_closed;
