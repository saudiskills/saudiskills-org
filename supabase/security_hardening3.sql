-- =====================================================================
-- Security hardening, round 3 (2026-12-01). Safe to re-run.
-- =====================================================================
-- 6. table privileges: only what the policies need
revoke all on public.profiles, public.role_log from anon;
revoke truncate, references, trigger on public.docs, public.profiles, public.role_log from anon, authenticated;

-- 9. expert does not read assistant-expert contacts or delegation lists
drop policy if exists docs_expert_read on public.docs;
create policy docs_expert_read on public.docs for select to authenticated
  using (public.my_role() = 'expert' and col <> 'audit' and (skill is null or skill = any(public.my_skills()))
         and not (col = 'flow' and split_part(id,'__',1) in ('roles','jrexp','part','team')));

-- 5. visitors: limit on the number of uploaded files
create or replace function public.public_upload_ok() returns boolean
language sql volatile security definer set search_path = public as
$$ select (select count(*) from storage.objects o where o.bucket_id = 'files' and o.owner is null and o.created_at > now() - interval '10 minutes') < 120 $$;
revoke all on function public.public_upload_ok() from public;
grant execute on function public.public_upload_ok() to anon;
drop policy if exists files_upload_public on storage.objects;
create policy files_upload_public on storage.objects for insert to anon
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = 'reg'
              and lower(storage.extension(name)) in ('pdf','jpg','jpeg','png','webp','doc','docx')
              and public.public_upload_ok());

-- 4. competitor cannot change identity / eligibility fields once past the eligibility stage (email: never)
create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility' then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists docs_zcomp_lock_t on public.docs;
create trigger docs_zcomp_lock_t before update on public.docs for each row execute function public.comp_lock();

-- 1. backup: the administrator downloads everything as one file
create or replace function public.admin_export() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'exported_at', now(),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('col', col, 'id', id, 'data', data, 'updated_at', updated_at)) from public.docs), '[]'::jsonb),
    'profiles', coalesce((select jsonb_agg(to_jsonb(p)) from public.profiles p), '[]'::jsonb),
    'role_log', coalesce((select jsonb_agg(to_jsonb(l)) from public.role_log l), '[]'::jsonb),
    'files', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'created_at', created_at)) from storage.objects where bucket_id = 'files'), '[]'::jsonb));
end $$;
revoke all on function public.admin_export() from public, anon;
grant execute on function public.admin_export() to authenticated;
