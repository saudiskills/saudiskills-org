-- Round 35 self-test (local): grants, granted_data scope, edit requests, TD-only delete
begin;
insert into auth.users(id,email) values
 ('00000000-0000-0000-0000-000000035a01','td35@x'),('00000000-0000-0000-0000-000000035d01','od35@x'),
 ('00000000-0000-0000-0000-000000035f01','vw35@x'),('00000000-0000-0000-0000-000000035f02','vwe35@x'),
 ('00000000-0000-0000-0000-000000035e01','ex35@x'),('00000000-0000-0000-0000-000000035b01','as35@x');
insert into public.profiles(id,email,role,skills,must_change,name) values
 ('00000000-0000-0000-0000-000000035a01','td35@x','admin','{}',false,'TD'),
 ('00000000-0000-0000-0000-000000035d01','od35@x','od','{}',false,'OD'),
 ('00000000-0000-0000-0000-000000035f01','vw35@x','viewer','{}',false,'V'),
 ('00000000-0000-0000-0000-000000035f02','vwe35@x','viewer','{}',false,'VE'),
 ('00000000-0000-0000-0000-000000035e01','ex35@x','expert','{91}',false,'E'),
 ('00000000-0000-0000-0000-000000035b01','as35@x','assoc','{91}',false,'A');
insert into public.docs(col,id,data) values
 ('competitors','K91','{"skill":"91","nameAr":"أ","email":"k91@x","phone":"0500000091","status":"active"}'),
 ('competitors','K92','{"skill":"92","nameAr":"ب","email":"k92@x","phone":"0500000092","status":"active"}'),
 ('experts','X91','{"skill":"91","nameAr":"خ","status":"approved","phone":"0500000191"}'),
 ('experts','X91n','{"skill":"91","nameAr":"م","status":"nominated"}'),
 ('flow','stgd__91','{"d":{}}'),('flow','roles','{"x":1}'),('flow','ktk__91','{"k":1}'),
 ('flow','xprof__91','{"nameAr":"خ","ppNo":"P123","ppFile":"f","ppExp":"2030-01-01","org":"o"}');
create or replace function pg_temp.as_(u text) returns void language sql as $$ select set_config('t.uid',u,true); $$;
set local role authenticated;

-- granting
select pg_temp.as_('00000000-0000-0000-0000-000000035a01');
select 'td grants viewer' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"competitors":"view"}','["91"]')->>'ok'='true' ok;
select 'td grants viewer edit' t, public.account_grants('00000000-0000-0000-0000-000000035f02','{"competitors":"edit","experts":"edit"}','[]')->>'ok'='true' ok;
select 'td grants assoc' t, public.account_grants('00000000-0000-0000-0000-000000035b01','{"experts":"view"}','["91"]')->>'ok'='true' ok;
select 'no grants for expert' t, public.account_grants('00000000-0000-0000-0000-000000035e01','{"competitors":"view"}','[]')->>'error'='grants_role' ok;
select 'reject perms key' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"perms":"edit"}','[]')->>'error'='grants' ok;
select 'reject bad value' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"competitors":"admin"}','[]')->>'error'='grants' ok;
select 'reject bad skill' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"competitors":"view"}','["x1"]')->>'error'='gskills' ok;
select 'list has grants' t, (select bool_or(x->'grants' ? 'competitors') from jsonb_array_elements(public.account_list()) x) ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035d01');
select 'od grants viewer' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"competitors":"view"}','["91"]')->>'ok'='true' ok;
select 'od cannot grant assoc' t, public.account_grants('00000000-0000-0000-0000-000000035b01','{"competitors":"edit"}','[]')->>'error'='forbidden' ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035f01');
select 'viewer cannot grant' t, public.account_grants('00000000-0000-0000-0000-000000035f01','{"competitors":"edit"}','[]')->>'error'='forbidden' ok;

-- granted data: scope and allowlist
select 'viewer scope comps' t, (select string_agg(x->>'id', ',') from jsonb_array_elements(public.granted_data()->'competitors') x) = 'K91' ok;
select 'viewer only approved experts' t, (select string_agg(x->>'id', ',') from jsonb_array_elements(public.granted_data()->'experts') x) = 'X91' ok;
select 'no roles/ktk' t, not exists (select 1 from jsonb_array_elements(public.granted_data()->'flow') x where x->>'id' in ('roles','ktk__91')) ok;
select 'passport stripped' t, (select x->'data' from jsonb_array_elements(public.granted_data()->'flow') x where x->>'id'='xprof__91') - 'phone' = '{"nameAr":"خ","ppExp":"2030-01-01","org":"o"}' ok;
select 'viewer no direct read' t, (select count(*) from public.docs where col='competitors') = 0 ok;
select 'viewer view cannot request' t, public.editreq_submit('{"kind":"comp_edit","id":"K91","patch":{"nameAr":"ج"}}')->>'error'='forbidden' ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035b01');
select 'assoc experts grant sees nominated' t, jsonb_array_length(public.granted_data()->'experts') = 2 ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035e01');
select 'expert no granted data' t, public.granted_data()->>'ok'='false' ok;

-- edit requests
select pg_temp.as_('00000000-0000-0000-0000-000000035f02');
select 'all-skills scope' t, (select count(*) from jsonb_array_elements(public.granted_data()->'competitors') x where x->>'id' in ('K91','K92')) = 2 ok;
select 'edit request ok' t, public.editreq_submit('{"kind":"comp_edit","id":"K92","patch":{"nameAr":"<b>جديد</b>","email":"evil@x","activated":true,"skill":"91"}}')->>'ok'='true' ok;
select 'exclude needs reason' t, public.editreq_submit('{"kind":"comp_exclude","id":"K91","patch":{"reason":""}}')->>'error'='reason' ok;
select 'exclude request ok' t, public.editreq_submit('{"kind":"comp_exclude","id":"K91","patch":{"reason":"غياب"}}')->>'ok'='true' ok;
select 'bad kind' t, public.editreq_submit('{"kind":"comp_delete","id":"K91","patch":{}}')->>'error'='kind' ok;
select 'no change' t, public.editreq_submit('{"kind":"exp_edit","id":"X91","patch":{"email":"x@y"}}')->>'error'='no_change' ok;
select 'requester cannot list' t, public.editreq_list() = '[]'::jsonb ok;
select 'requester cannot mark' t, public.editreq_mark(1,'approved')->>'error'='forbidden' ok;
reset role;
select 'patch filtered' t, (select patch from public.edit_requests where target_id='K92') = '{"nameAr":"bجديد/b"}' ok;
set local role authenticated;
select pg_temp.as_('00000000-0000-0000-0000-000000035d01');
select 'od cannot list' t, public.editreq_list() = '[]'::jsonb ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035a01');
select 'td lists' t, jsonb_array_length(public.editreq_list()) = 2 ok;
select 'td marks' t, public.editreq_mark((select (x->>'id')::bigint from jsonb_array_elements(public.editreq_list()) x where x->>'kind'='comp_edit'),'rejected')->>'ok'='true' ok;
select 'no double mark' t, public.editreq_mark((select (x->>'id')::bigint from jsonb_array_elements(public.editreq_list()) x where x->>'kind'='comp_edit'),'approved')->>'error'='state' ok;

-- delete: TD only for competitors / experts
select pg_temp.as_('00000000-0000-0000-0000-000000035d01');
with d as (delete from public.docs where col='competitors' and id='K92' returning 1) select 'od cannot delete comp' t, (select count(*) from d) = 0 ok;
select 'od can still update' t, true ok;
update public.docs set data = data || '{"note":"x"}' where col='competitors' and id='K92';
select 'od update applied' t, (select data->>'note' from public.docs where col='competitors' and id='K92') = 'x' ok;
select pg_temp.as_('00000000-0000-0000-0000-000000035a01');
with d as (delete from public.docs where col='competitors' and id='K92' returning 1) select 'td deletes comp' t, (select count(*) from d) = 1 ok;

-- role change clears grants
reset role;
update public.profiles set role='expert', skills='{91}' where id='00000000-0000-0000-0000-000000035f02';
select 'role change clears' t, (select grants = '{}'::jsonb from public.profiles where id='00000000-0000-0000-0000-000000035f02') ok;
rollback;
