-- Round 25 self-test. Run after security_hardening25.sql. Changes nothing: ends with an exception that rolls everything back.
do $$
declare r text := ''; n int; ex uuid; xs text; os text;
begin
  select id, skills[1] into ex, xs from public.profiles where role = 'expert' and active and coalesce(array_length(skills, 1), 0) > 0 limit 1;
  update public.profiles set must_change = false where id = ex;
  select s into os from unnest(array['zz1','zz2']) s limit 1;
  perform set_config('request.jwt.claims', '', true);
  delete from public.docs where col = 'flow' and id = 'prep__' || xs;
  insert into public.docs(col, id, data) values
    ('boq', 'zzp__a__' || xs, jsonb_build_object('n', xs, 'status', 'open', 'asgKind', 'x', 'items', '[]'::jsonb)),
    ('boq', 'zzp__b__' || xs, jsonb_build_object('n', xs, 'status', 'open', 'asgKind', 'w', 'items', '[]'::jsonb)),
    ('boq', 'zzp__c__' || xs, jsonb_build_object('n', xs, 'status', 'admin', 'items', '[]'::jsonb)),
    ('boq', 'zzp__d__' || xs, jsonb_build_object('n', xs, 'status', 'submitted', 'asgKind', 'x', 'items', '[]'::jsonb)),
    ('boq', 'zzp__e__' || os, jsonb_build_object('n', os, 'status', 'open', 'asgKind', 'x', 'items', '[]'::jsonb)),
    ('natlist', xs, '{"v":2}'::jsonb);
  perform set_config('request.jwt.claims', json_build_object('sub', ex, 'role', 'authenticated')::text, true); set local role authenticated;
  r := r || ' P=' || public.prep_open(xs)::text || ' R=' || coalesce((select string_agg(split_part(id, '__', 2), ',' order by id) from public.docs where col = 'boq' and id like 'zzp__%'), '∅');
  select count(*) into n from public.docs where col = 'natlist' and id = xs; r := r || ' N=' || n;
  update public.docs set data = data || '{"status":"submitted"}' where col = 'boq' and id = 'zzp__a__' || xs; get diagnostics n = row_count; r := r || ' Wa=' || n;
  update public.docs set data = data || '{"x":1}' where col = 'boq' and id = 'zzp__d__' || xs; get diagnostics n = row_count; r := r || ' Wd=' || n;
  begin update public.docs set data = data || '{"x":1}' where col = 'boq' and id = 'zzp__b__' || xs; get diagnostics n = row_count; r := r || ' Wb=' || n; exception when others then r := r || ' Wb=blocked'; end;
  reset role;
  r := r || ' A=' || coalesce((select data->>'status' from public.docs where col = 'boq' and id = 'zzp__a__' || xs), '∅');
  raise exception 'TEST (rolled back): %', r;
end $$;
