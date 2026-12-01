-- Round 9 (1 Dec 2026): files up to 50 MB stay in the site storage (larger ones go to Google Drive from the page);
-- the administrator and the official delegate may upload any file type.
update storage.buckets set file_size_limit = 52428800 where id = 'files';
drop policy if exists files_upload_user on storage.objects;
create policy files_upload_user on storage.objects for insert to authenticated
  with check (bucket_id = 'files'
              and ( (public.my_role() in ('admin','od') and (storage.foldername(name))[1] = 'shared')
                 or (lower(storage.extension(name)) not in ('html','htm','xhtml','svg','js','mjs','exe','bat','cmd','sh','php','msi','scr')
                     and ( (public.my_role() = 'expert' and (storage.foldername(name))[1] = 'shared')
                        or (public.my_role() = 'competitor' and (storage.foldername(name))[1] = 'c') )) ));
