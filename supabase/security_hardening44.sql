-- Round 44: the expert asks to remove an ineligible competitor from a competition's list; the TD approves. Safe to re-run.
create or replace function public.part_rm(p_ev text, p_k text, p_cid text, p_why text) returns text
language plpgsql security definer set search_path = public as $$
declare d jsonb; x jsonb; base text := regexp_replace(coalesce(p_k, ''), 'J$', ''); claims text; did text := 'part__' || coalesce(p_ev, '');
  w text := left(btrim(regexp_replace(coalesce(p_why, ''), '[<>]', '', 'g')), 300);
begin
  if coalesce(public.my_role(), '') <> 'expert' or not (base = any(coalesce(public.my_skills(), '{}'))) then return 'forbidden'; end if;
  if coalesce(p_ev, '') !~ '^[A-Za-z0-9_-]{1,60}$' then return 'forbidden'; end if;
  select data into d from public.docs where col = 'flow' and id = did;
  if d is null then return 'none'; end if;
  x := d->'skills'->p_k;
  if x is null then return 'not_on'; end if;
  if not exists (select 1 from public.docs c where c.col = 'competitors' and c.id = p_cid and c.data->>'skill' = base) then return 'forbidden'; end if;
  x := x || jsonb_build_object('rm', coalesce(case when jsonb_typeof(x->'rm') = 'object' then x->'rm' end, '{}'::jsonb)
         || jsonb_build_object(p_cid, jsonb_build_object('st', 'pending', 'why', w, 'at', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'))));
  d := jsonb_set(d, array['skills', p_k], x);
  claims := current_setting('request.jwt.claims', true);
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.role', '', true);
  update public.docs set data = d where col = 'flow' and id = did;
  perform set_config('request.jwt.claims', coalesce(claims, ''), true);
  return 'ok';
end $$;
revoke all on function public.part_rm(text, text, text, text) from public, anon;
grant execute on function public.part_rm(text, text, text, text) to authenticated;
select (select count(*) from pg_proc where proname = 'part_rm') = 1 as part_rm;
