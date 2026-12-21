-- Round 60 (21 December 2026) — requested by the Technical Delegate.
-- Each block edits the live function text in place (pg_get_functiondef + replace), so only the lines named here change.

-- 60.1 Team skills (23, 54): the competitor registers alone, like an individual skill. No teammate is asked for.
do $r60_1$ declare d text := pg_get_functiondef('public.comp_req_add(jsonb)'::regprocedure); a int; b int;
begin
  a := strpos(d, E'  if sk in (''23'', ''54'') then');
  b := strpos(d, E'  -- round 54: a deleted person''s');
  if a > 0 and b > a then
    execute substr(d, 1, a - 1) || E'  -- round 60: a team skill (23, 54) registers the competitor alone, as an individual skill; no teammate is asked for\n' || substr(d, b);
  end if;
end $r60_1$;

-- 60.2 The national equipment template (natlist) of a skill reaches its experts once the administrator opens it (status «open»),
--      as the bills of quantities do, without also opening «الاستعداد للمسابقة الوطنية».
do $r60_2$ declare d text; o text; n text;
begin
  d := pg_get_functiondef('public.expert_may_write(text,text,text)'::regprocedure);
  o := 'when p_col = ''natlist'' then (p_skill = any(public.my_skills()) and public.prep_open(p_skill))';
  n := 'when p_col = ''natlist'' then (p_skill = any(public.my_skills()) and (public.prep_open(p_skill) or exists (select 1 from public.docs x where x.col = ''natlist'' and x.id = p_id and coalesce(x.data->>''status'', '''') = ''open'')))';
  if strpos(d, o) > 0 then execute replace(d, o, n); end if;
  d := pg_get_functiondef('public.expert_docs()'::regprocedure);
  o := 'where d.col = ''natlist'' and d.skill = any(sk) and public.prep_open(d.skill))';
  n := 'where d.col = ''natlist'' and d.skill = any(sk) and (public.prep_open(d.skill) or coalesce(d.data->>''status'', '''') in (''open'', ''submitted'', ''approved'')))';
  if strpos(d, o) > 0 then execute replace(d, o, n); end if;
end $r60_2$;

-- 60.3 More than one expert with full screens in a skill. The approved record stays the skill's main expert («الخبير الرئيس»);
--      any other record of the skill marked full (data.full = true, not rejected / withdrawn) gives its account the expert role and the skill.
--      New account mode 'co' («خبير بصلاحيات كاملة») keeps the current main expert and adds the person with full screens.
do $r60_3$ declare d text; o text; n text;
  acc constant text := '(d.data->>''status'' = ''approved'' or (d.data->>''full'' = ''true'' and coalesce(d.data->>''status'', '''') not in (''rejected'', ''withdrawn'')))';
begin
  -- expert_acc_sync: an approved or full record of the skill gives the account the skill
  d := pg_get_functiondef('public.expert_acc_sync(text)'::regprocedure);
  o := 'd.data->>''skill'' = p_n and d.data->>''status'' = ''approved'' and lower(d.data->>''email'') = lower(p.email)';
  if strpos(d, o) > 0 then execute replace(d, o, 'd.data->>''skill'' = p_n and ' || acc || ' and lower(d.data->>''email'') = lower(p.email)'); end if;
  -- expert_rec_sync: a change of the full mark syncs too; losing it (or the approval) removes the skill unless another approved / full record keeps it
  d := pg_get_functiondef('public.expert_rec_sync()'::regprocedure);
  d := replace(d, 'and o->>''skill'' is not distinct from nw->>''skill''', 'and o->>''skill'' is not distinct from nw->>''skill'' and o->>''full'' is not distinct from nw->>''full''');
  d := replace(d, 'if o is not null and o->>''status'' = ''approved'' and coalesce(o->>''skill'', '''') <> ''''', 'if o is not null and (o->>''status'' = ''approved'' or o->>''full'' = ''true'') and coalesce(o->>''skill'', '''') <> ''''');
  d := replace(d, 'd.data->>''skill'' = o->>''skill'' and d.data->>''status'' = ''approved''', 'd.data->>''skill'' = o->>''skill'' and ' || acc);
  execute d;
  -- expert_acc_link: mode 'co'
  d := pg_get_functiondef('public.expert_acc_link(text,text,text,text[],text,boolean)'::regprocedure);
  d := replace(d, 'if o.id is not null and p_mode not in (''replace'', ''extra'') then continue; end if;', 'if o.id is not null and p_mode not in (''replace'', ''extra'', ''co'') then continue; end if;');
  o := 'if coalesce(rec->>''status'', '''') in ('''', ''approved'', ''former'', ''inactive'') then rec := rec || ''{"status":"nominated"}''::jsonb; end if;';
  n := o || E'\n      if p_mode = ''co'' then rec := rec || ''{"full":true}''::jsonb; end if;   -- round 60: full screens beside the main expert';
  if strpos(d, o) > 0 and strpos(d, 'p_mode = ''co''') = 0 then d := replace(d, o, n); end if;
  execute d;
end $r60_3$;

-- 60.4 Classes of expert per skill (round 60, second part): رئيسي (the approved record, one per skill), ثانوي (full = true; may be several),
--      إضافي (an assoc account with the screens the administrator grants). Filling the national template and the bills of quantities
--      belongs to the main expert, and to a secondary expert only when the administrator gives it (data.eq = true on his record).
create or replace function public.eq_fill_ok(p_skill text) returns boolean
  language sql stable security definer set search_path to 'public' as $f$
  select exists (select 1 from public.docs d join public.profiles p on lower(p.email) = lower(d.data->>'email')
                 where p.id = auth.uid() and d.col = 'experts' and d.data->>'skill' = p_skill
                   and (d.data->>'status' = 'approved'
                        or (d.data->>'full' = 'true' and d.data->>'eq' = 'true' and coalesce(d.data->>'status', '') not in ('rejected', 'withdrawn'))))
$f$;
revoke all on function public.eq_fill_ok(text) from public, anon;
grant execute on function public.eq_fill_ok(text) to authenticated;
do $r60_4$ declare d text;
begin
  d := pg_get_functiondef('public.expert_may_write(text,text,text)'::regprocedure);
  if strpos(d, 'eq_fill_ok') = 0 then
    d := replace(d, 'when p_col = ''natlist'' then (p_skill = any(public.my_skills()) and (', 'when p_col = ''natlist'' then (p_skill = any(public.my_skills()) and public.eq_fill_ok(p_skill) and (');
    d := replace(d, 'when p_col = ''boq'' then (p_skill = any(public.my_skills()) and (', 'when p_col = ''boq'' then (p_skill = any(public.my_skills()) and public.eq_fill_ok(p_skill) and (');
    execute d;
  end if;
end $r60_4$;

-- 60.5 Internal skills (الإعدادات ← المهارات, flow «skset»): skills added by the administrator for internal management only,
--      such as the juniors skills 16J and 23J. They work in the expert / administrator paths; public registration keeps ss_skills().
--      Juniors (code ending in J): 14–16 years old in the coming participation year (next calendar year); 16 is accepted and flagged on screen.
create or replace function public.ss_skills_all() returns text[]
  language sql stable security definer set search_path to 'public' as $f$
  select public.ss_skills() || coalesce((select array_agg(x->>'n') from public.docs d, jsonb_array_elements(case when jsonb_typeof(d.data->'list') = 'array' then d.data->'list' else '[]'::jsonb end) x
     where d.col = 'flow' and d.id = 'skset' and coalesce(x->>'active', 'true') <> 'false' and coalesce(x->>'n', '') ~ '^[A-Za-z0-9]{1,8}$'), '{}')
$f$;
revoke all on function public.ss_skills_all() from public, anon;
grant execute on function public.ss_skills_all() to authenticated;
do $r60_5$ declare d text; y text := '(extract(year from now() at time zone ''Asia/Riyadh'')::int + 1)';
begin
  d := pg_get_functiondef('public.comp_req_add(jsonb)'::regprocedure);
  if strpos(d, 'ss_skills_all') = 0 then
    d := replace(d, 'or not (sk = any(public.ss_skills())) then', 'or not (sk = any(public.ss_skills_all())) then');
    d := replace(d, 'or (p->>''birthYear'')::int not between 1995 and 2015 then', 'or (p->>''birthYear'')::int not between 1995 and ' || y || ' - 14 then');
    d := replace(d, '  if by_ < minY then return jsonb_build_object(''error'', ''age''); end if;',
      '  if sk ~ ''J$'' then   -- round 60: juniors, 14–16 in the coming participation year' || E'\n' ||
      '    if by_ < ' || y || ' - 16 or by_ > ' || y || ' - 14 then return jsonb_build_object(''error'', ''age''); end if;' || E'\n' ||
      '  elsif by_ < minY then return jsonb_build_object(''error'', ''age''); end if;');
    execute d;
  end if;
  d := pg_get_functiondef('public.comp_req_decide'::regproc);
  if strpos(d, 'ss_skills_all') = 0 then execute replace(d, 'if not (sk = any(public.ss_skills()))', 'if not (sk = any(public.ss_skills_all()))'); end if;
end $r60_5$;
-- the two juniors skills Saudi Arabia competes in (GCC Kuwait 2027, Asia Delhi-NCR 2027)
insert into public.docs(col, id, data) values ('flow', 'skset', jsonb_build_object('list', jsonb_build_array(
  jsonb_build_object('n','16J','ar','الإلكترونيات – ناشئين','en','Electronics (Juniors)','sec','mfg','team',1,'cat','jr','base','16','active',true,'createdAt','2026-12-21'),
  jsonb_build_object('n','23J','ar','الروبوتات المتنقلة ذاتية التشغيل – ناشئين','en','Autonomous Mobile Robotics (Juniors)','sec','mfg','team',1,'cat','jr','base','23','active',true,'createdAt','2026-12-21'))))
on conflict (col, id) do nothing;
