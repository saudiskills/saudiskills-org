-- =====================================================================
-- Round 11 (1 Dec 2026): a competitor's / expert's own profile updates the registration record
-- (name, mobile, institution). The e-mail is the sign-in identity and never changes this way. Safe to re-run.
-- =====================================================================
create or replace function public.comp_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; locked text[] := array['nameAr','nameEn','birthYear','saudi','gender','teamWith','teamBirthYear'];
begin
  if new.col = 'competitors' and public.my_role() = 'competitor' then
    if coalesce(old.data->>'stage', 'eligibility') = 'eligibility'
       or (pg_trigger_depth() > 1 and current_setting('ss.sync', true) = '1') then locked := array[]::text[]; end if;
    foreach k in array locked || array['email'] loop
      if old.data ? k then new.data := jsonb_set(new.data, array[k], old.data->k); else new.data := new.data - k; end if;
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.comp_lock() from public, anon, authenticated;

create or replace function public.profile_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare pre text; k text; v text; patch jsonb := '{}'::jsonb; tid text; em text; n int;
begin
  if new.col <> 'flow' then return null; end if;
  pre := split_part(new.id, '__', 1);
  if pre not in ('cprof', 'xprof') then return null; end if;
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then return null; end if;
  foreach k in array array['nameAr', 'nameEn', 'phone'] loop
    v := trim(coalesce(new.data->>k, ''));
    if v <> '' and v !~ '[<>]' and length(v) <= 120 and (k <> 'phone' or v ~ '^05[0-9]{8}$') then patch := patch || jsonb_build_object(k, v); end if;
  end loop;
  v := trim(coalesce(new.data->>(case when pre = 'cprof' then 'edu' else 'org' end), ''));
  if v <> '' and v !~ '[<>]' and length(v) <= 160 then patch := patch || jsonb_build_object('institution', v); end if;
  if patch = '{}'::jsonb then return null; end if;

  if pre = 'cprof' then
    tid := substr(new.id, 8);
  else
    select lower(p.email) into em from public.profiles p where p.id = auth.uid() and p.role = 'expert';
    select d.id into tid from public.docs d
      where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved' and em is not null and lower(d.data->>'email') = em limit 1;
    if tid is null then
      select count(*), min(d.id) into n, tid from public.docs d where d.col = 'experts' and d.skill = substr(new.id, 8) and d.data->>'status' = 'approved';
      if n <> 1 then tid := null; end if;
    end if;
  end if;
  if tid is null then return null; end if;

  perform set_config('ss.sync', '1', true);
  update public.docs d set data = d.data || patch
    where d.col = (case when pre = 'cprof' then 'competitors' else 'experts' end) and d.id = tid and not (d.data @> patch);
  perform set_config('ss.sync', '', true);
  return null;
end $$;
revoke all on function public.profile_sync() from public, anon, authenticated;
drop trigger if exists docs_zy_sync_t on public.docs;
create trigger docs_zy_sync_t after insert or update on public.docs
  for each row execute function public.profile_sync();

do $$
declare r text := ''; ex uuid; cu uuid := gen_random_uuid(); c5 text; xid text; t text; cl_ex text; cl_cu text;
begin
  select id into ex from public.profiles where role = 'expert' and '05' = any(skills) limit 1;
  select d.id into xid from public.docs d join public.profiles p on lower(p.email) = lower(d.data->>'email') where d.col='experts' and p.id = ex and d.data->>'status'='approved' limit 1;
  select id into c5 from public.docs where col = 'competitors' and skill = '05' and coalesce(data->>'stage','') <> 'eligibility' limit 1;
  insert into auth.users(id, email, instance_id, aud, role) values (cu, 'zz-test@example.com', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
  insert into public.profiles(id, email, role, skills, cid, active, must_change) values (cu, 'zz-test@example.com', 'competitor', array['05'], c5, true, false);
  update public.profiles set active = true, must_change = false where id = ex;
  cl_ex := json_build_object('sub', ex, 'role', 'authenticated')::text; cl_cu := json_build_object('sub', cu, 'role', 'authenticated')::text;
  select (data->>'email') || '/' || coalesce(data->>'birthYear','') || '/' || (data->>'stage') into t from public.docs where col='competitors' and id=c5; r := r || ' before=' || md5(t);

  perform set_config('request.jwt.claims', cl_cu, true); set local role authenticated;
  begin
    insert into public.docs(col,id,data) values ('flow','cprof__'||c5, '{"nameAr":"اسم جديد","nameEn":"New Name","phone":"0501112222","edu":"جهة جديدة","email":"evil@example.com","birthYear":1990,"stage":"final"}')
      on conflict (col,id) do update set data = excluded.data;
    update public.docs set data = data || '{"nameAr":"direct edit","birthYear":1991}' where col='competitors' and id=c5;
  exception when others then r := r || ' COMP-ERR:' || sqlerrm; end;
  reset role;
  select (data->>'nameAr') || '|' || (data->>'nameEn') || '|' || (data->>'phone') || '|' || (data->>'institution') into t from public.docs where col='competitors' and id=c5; r := r || ' comp=' || t;
  select (data->>'email') || '/' || coalesce(data->>'birthYear','') || '/' || (data->>'stage') into t from public.docs where col='competitors' and id=c5; r := r || ' after=' || md5(t);

  perform set_config('request.jwt.claims', cl_ex, true); set local role authenticated;
  begin
    insert into public.docs(col,id,data) values ('flow','xprof__05', '{"nameAr":"خبير محدث","nameEn":"Updated Expert","phone":"0503334444","org":"جهة الخبير","email":"evil@example.com"}')
      on conflict (col,id) do update set data = excluded.data;
  exception when others then r := r || ' EXP-ERR:' || sqlerrm; end;
  reset role;
  select (data->>'nameAr') || '|' || (data->>'phone') || '|' || (data->>'institution') || '|' || (data->>'status') || '|emailsame=' || (lower(data->>'email') = (select lower(email) from public.profiles where id = ex))::text into t from public.docs where col='experts' and id=xid; r := r || ' exp(' || coalesce(xid,'null') || ')=' || coalesce(t,'null');
  select count(*)::text into t from public.docs_log where doc_id in (c5, xid) and at > now() - interval '1 minute'; r := r || ' log=' || t;
  raise exception 'TEST (rolled back): %', r;
end $$;
