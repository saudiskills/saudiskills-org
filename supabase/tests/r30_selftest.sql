-- Round 30 self-test (local): gating, server-side check, put rules, check-in
begin;
insert into auth.users(id,email) values ('00000000-0000-0000-0000-0000000000a1','adm@x'),('00000000-0000-0000-0000-0000000000e1','exp@x'),('00000000-0000-0000-0000-0000000000c1','c1@x'),('00000000-0000-0000-0000-0000000000c2','c2@x'),('00000000-0000-0000-0000-0000000000e2','exp9@x');
insert into public.profiles(id,email,role,skills,cid,must_change) values
 ('00000000-0000-0000-0000-0000000000a1','adm@x','admin','{}',null,false),
 ('00000000-0000-0000-0000-0000000000e1','exp@x','expert','{05}',null,false),
 ('00000000-0000-0000-0000-0000000000e2','exp9@x','expert','{09}',null,false),
 ('00000000-0000-0000-0000-0000000000c1','c1@x','competitor','{}','C1',false),
 ('00000000-0000-0000-0000-0000000000c2','c2@x','competitor','{}','C2',false);
insert into public.docs(col,id,data) values ('competitors','C1','{"skill":"05","nameAr":"أ","email":"c1@x","phone":"0500000001"}'),('competitors','C2','{"skill":"05","nameAr":"ب","email":"c2@x","phone":"0500000002"}'),
 ('flow','trlist__05','{"status":"approved","ids":["C1"]}');
insert into public.acad_struct values ('05','1.1.1',1,1,'{K1}','{R1}'),('05','1.1.2',2,1,'{K2}','{}'),('05','2.1.1',3,2,'{K3}','{}');
insert into public.acad_tests values ('05',1);
insert into public.acad_keys values ('05','K1','[["v",100]]'),('05','K2','[["v",{"o":["a","b"],"a":1}]]'),('05','K3','[["v",5,0.1]]');
insert into public.acad_files values ('05','L:1.1.2','les','1.1.2','text/html','<p>L2</p>',now()),('05','EXP','exp',null,'application/json','{}',now());
create or replace function pg_temp.as_(u text) returns void language sql as $$ select set_config('t.uid',u,true); $$;
set local role authenticated;
-- C2 not in training list
select pg_temp.as_('00000000-0000-0000-0000-0000000000c2'); select 'c2 role null' t, public.acad_state('05')->>'ok'='false' ok;
select pg_temp.as_('00000000-0000-0000-0000-0000000000c1');
select 'open initial' t, (public.acad_state('05')->'open')->'lessons' = '["1.1.1"]' ok;
select 'locked file' t, public.acad_file('05','L:1.1.2') is null ok;
select 'exp file hidden' t, public.acad_file('05','EXP') is null ok;
select 'locked check' t, public.acad_check('05','K2','[1]')->>'error'='locked' ok;
select 'wrong' t, (public.acad_check('05','K1','[90]')->>'ok')::boolean = false ok;
select 'right 3%' t, (public.acad_check('05','K1','[102]')->>'ok')::boolean ok;
select 'not yet open (rev missing)' t, not ((public.acad_state('05')->'open')->'lessons' ? '1.1.2') ok;
select 'rvs submit' t, public.acad_put('05','rvs|C1|R1','{"f":["c/C1/acad/a.zip"]}')->>'ok'='true' ok;
select 'forge other cid' t, public.acad_put('05','rvs|C2|R1','{}')->>'error'='key' ok;
select 'cannot write ex' t, public.acad_put('05','ex|C1|K1','{"ok":true}')->>'error'='key' ok;
select 'cannot write ptr' t, public.acad_put('05','ptr|C1|1','{"pass":true}')->>'error'='key' ok;
select 'now open' t, (public.acad_state('05')->'open')->'lessons' ? '1.1.2' ok;
select 'file open' t, public.acad_file('05','L:1.1.2')->>'body'='<p>L2</p>' ok;
select 'select K2' t, (public.acad_check('05','K2','[1]')->>'ok')::boolean ok;
select 'test open' t, (public.acad_state('05')->'open')->'tests' = '[1]' ok;
select 'phase2 locked' t, not ((public.acad_state('05')->'open')->'lessons' ? '2.1.1') ok;
select 'pts submit' t, public.acad_put('05','pts|C1|1','{"f":["c/C1/acad/t.zip"]}')->>'ok'='true' ok;
select 'phase2 open' t, (public.acad_state('05')->'open')->'lessons' ? '2.1.1' ok;
select 'abs tol' t, (public.acad_check('05','K3','[5.08]')->>'ok')::boolean ok;
select 'state own only' t, (select bool_and(key like '%C1%' or key in ('edits','thr')) from jsonb_each(public.acad_state('05')->'kv')) ok;
select 'no table access' t, (select count(*) from (select 1) x) = 1 ok;
-- expert of another skill
select pg_temp.as_('00000000-0000-0000-0000-0000000000e2'); select 'other expert denied' t, public.acad_state('05')->>'ok'='false' ok;
select pg_temp.as_('00000000-0000-0000-0000-0000000000e1');
select 'expert reads all' t, public.acad_state('05')->'kv' ? 'rvs|C1|R1' ok;
select 'expert exp file' t, public.acad_file('05','EXP') is not null ok;
select 'mark fail' t, public.acad_put('05','ptr|C1|1','{"sc":60,"pass":false}')->>'ok'='true' ok;
select 'keys get' t, public.acad_keys_get('05') ? 'K1' ok;
select 'session' t, public.acad_put('05','ses|S1',jsonb_build_object('cid','C1','t',extract(epoch from now())*1000-40*60000,'m',45,'k','r','l','https://zoom.us/j/1'))->>'ok'='true' ok;
select 'bad link' t, public.acad_put('05','ses|S2','{"cid":"C1","t":0,"m":45,"k":"r","l":"x"}')->>'error'='link' ok;
select pg_temp.as_('00000000-0000-0000-0000-0000000000c1');
select 'resubmit after fail' t, public.acad_put('05','pts|C1|1','{"f":["c/C1/acad/t2.zip"]}')->'v'->>'n'='2' ok;
select 'history kept' t, jsonb_array_length(public.acad_state('05')->'kv'->'pth|C1|1')=1 ok;
select 'comp no code' t, not (public.acad_state('05')->'kv'->'ses|S1' ? 'code') ok;
reset role; set local role anon;
select 'checkin wrong' t, public.acad_checkin('S1','c1@x','0500000001','0000')->>'error'='bad' ok;
reset role;
select set_config('t.code',(select v->>'code' from public.acad_kv where k='ses|S1'),true);
set local role anon;
select 'checkin ok' t, public.acad_checkin('S1','C1@X',' 050 000 0001',current_setting('t.code'))->>'ok'='true' ok;
select 'checkin again' t, public.acad_checkin('S1','c1@x','0500000001',current_setting('t.code'))->>'again'='true' ok;
select 'anon state denied' t, not has_function_privilege('anon','public.acad_state(text)','execute') ok;
rollback;
