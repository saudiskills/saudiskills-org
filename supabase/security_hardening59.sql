-- Round 59 (16 Dec 2026): competitors added by an expert go to the TD for approval; the India (WorldSkills Asia 2027) skills.
-- Runs after rounds 54…58. Idempotent. No change to any existing function body, policy or grant except where listed.
--
-- 1. comp_req_add(p jsonb)            the expert of a skill (role expert, the skill in his skills) sends a competitor for approval.
--    The same checks as the public registration (three-part Arabic name, 05 mobile, e-mail, region and city, institution, gender,
--    year of birth and the age limit of the skill, Saudi nationality, teammate of a team skill, consent), the round 54 block
--    (person_hit: a deleted person's e-mail or mobile) and duplicates (a competitor record or a pending request with the same
--    e-mail or mobile, or an existing account with that e-mail). Stored as flow/creq__<skill>__<id> with st = 'pending'.
--    Available at all times (registration open or closed). Not counted in the expert's four nominations (source 'expert_req').
-- 2. comp_req_decide(p_id, p_ok, p_why, p_send)   the TD only (account_me() with role admin: the same rule as account_create,
--    which only the TD may call for a competitor account). Approve: creates the competitor record (stage 'eligibility', status
--    active, source 'expert_req', nomBy, nomAt) and opens the account at once through account_create (same welcome e-mail and
--    temporary password as any account); both or neither; the request then keeps the name only. Reject: a reason is required.
-- 3. flow/creq__ documents: read by the TD / OD and by the expert of that skill only; never written directly (only the two
--    functions above write them). Restrictive policies, so no existing permission is widened.
-- 4. Experts can no longer insert a competitor record directly (trigger docs_aexp_noins_t; editing their skill's existing
--    records is unchanged: an upsert of an existing record passes).
-- 5. part_asia27_r59(p_apply)          one-time India update, SQL editor / server only (EXECUTE revoked from every API role):
--    renumbers the external-skill keys of flow/part__asia27 to the official list (E<sn>, matched by the stored English name),
--    then sets the participating skills to exactly the 24 chosen ones (on: true) and every other one on: false, keeping all
--    selections, manual competitors and experts. The TD / OD approvals are cleared only if the participating list changes
--    (as partSave does). p_apply = false: report only.

begin;

-- ============ 1. the expert's request ============
create or replace function public.comp_req_add(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare sk text := coalesce(p->>'skill', ''); nm text; em text; ph text; ph9 text; rg text; ct text; inst text; g text; by_ int; minY int;
  tw text; tby int; tph text; d jsonb; me public.profiles; k int; rid text; cv jsonb := '{}'::jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' or coalesce(public.my_role(), '') <> 'expert'
     or not (sk = any(coalesce(public.my_skills(), '{}'))) or not (sk = any(public.ss_skills())) then
    return jsonb_build_object('error', 'forbidden');
  end if;
  if length(p::text) > 32768 then return jsonb_build_object('error', 'too_large'); end if;
  nm := btrim(regexp_replace(coalesce(p->>'nameAr', ''), '\s+', ' ', 'g'));
  if nm !~ '^[؀-ۿ]{2,}( [؀-ۿ]{2,}){2,}$' or char_length(nm) > 120 then return jsonb_build_object('error', 'name'); end if;
  em := btrim(coalesce(p->>'email', ''));
  if char_length(em) > 200 or em !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or em ~ '[<>"''`]' then return jsonb_build_object('error', 'email'); end if;
  ph := btrim(coalesce(p->>'phone', ''));
  if ph !~ '^05[0-9]{8}$' then return jsonb_build_object('error', 'phone'); end if;
  rg := coalesce(p->>'region', '');
  if rg not in ('west', 'central', 'east', 'north', 'south') then return jsonb_build_object('error', 'region'); end if;
  ct := btrim(regexp_replace(coalesce(p->>'city', ''), '[<>]', '', 'g'));
  if char_length(ct) not between 2 and 60 then return jsonb_build_object('error', 'city'); end if;
  inst := btrim(regexp_replace(coalesce(p->>'institution', ''), '[<>]', '', 'g'));
  if char_length(inst) not between 2 and 200 then return jsonb_build_object('error', 'institution'); end if;
  g := coalesce(p->>'gender', '');
  if g not in ('m', 'f') then return jsonb_build_object('error', 'gender'); end if;
  if coalesce(p->>'birthYear', '') !~ '^[0-9]{4}$' or (p->>'birthYear')::int not between 1995 and 2015 then return jsonb_build_object('error', 'birth'); end if;
  by_ := (p->>'birthYear')::int;
  if coalesce(p->>'saudi', '') <> 'true' then return jsonb_build_object('error', 'saudi'); end if;
  if coalesce(p->>'consent', '') <> 'true' then return jsonb_build_object('error', 'consent'); end if;
  minY := case when sk = any(public.ss_age25()) then 2003 else 2006 end;          -- the form's eligibility(): born in minY or later
  if by_ < minY then return jsonb_build_object('error', 'age'); end if;
  if sk in ('23', '54') then                                                       -- team skills (team of two): the teammate, as the form
    tw := btrim(regexp_replace(coalesce(p->>'teamWith', ''), '[<>]', '', 'g')); tph := btrim(coalesce(p->>'teamPhone', ''));
    if tw = '' or char_length(tw) > 120 or coalesce(p->>'teamBirthYear', '') !~ '^[0-9]{4}$' or tph !~ '^05[0-9]{8}$' then return jsonb_build_object('error', 'team'); end if;
    tby := (p->>'teamBirthYear')::int;
    if tby < minY or tby > 2015 then return jsonb_build_object('error', 'team'); end if;
  end if;
  -- round 54: a deleted person's e-mail or mobile cannot come back
  if public.person_hit(em, ph) then return jsonb_build_object('error', 'not_eligible'); end if;
  -- duplicates: a competitor record, a pending request or an account with the same e-mail / mobile
  ph9 := right(ph, 9);
  if exists (select 1 from public.docs x where x.col = 'competitors' and (lower(btrim(coalesce(x.data->>'email', ''))) = lower(em)
               or right(regexp_replace(coalesce(x.data->>'phone', ''), '\D', '', 'g'), 9) = ph9))
     or exists (select 1 from public.docs x where x.col = 'flow' and x.id like 'creq\_\_%' and x.data->>'st' = 'pending'
               and (lower(btrim(coalesce(x.data->'data'->>'email', ''))) = lower(em) or right(regexp_replace(coalesce(x.data->'data'->>'phone', ''), '\D', '', 'g'), 9) = ph9))
     or exists (select 1 from auth.users u where lower(u.email) = lower(em)) then
    return jsonb_build_object('error', 'duplicate');
  end if;
  select count(*) into k from public.docs x where x.col = 'flow' and x.id like 'creq\_\_' || sk || '\_\_%' and x.data->>'st' = 'pending';
  if k >= 30 then return jsonb_build_object('error', 'too_many'); end if;
  -- a CV is only ever a file uploaded through the site (as for the public)
  if coalesce(p->>'cvUrl', '') ~ '^#sbfile:[A-Za-z0-9_./-]{1,200}$' then
    cv := jsonb_build_object('cvUrl', p->>'cvUrl', 'cvName', left(regexp_replace(coalesce(p->>'cvName', ''), '[<>]', '', 'g'), 200));
  end if;
  d := jsonb_strip_nulls(jsonb_build_object('nameAr', nm, 'nameEn', nullif(left(btrim(regexp_replace(coalesce(p->>'nameEn', ''), '[<>]', '', 'g')), 120), ''),
         'skill', sk, 'birthYear', by_::text, 'gender', g, 'region', rg, 'city', ct, 'institution', inst, 'phone', ph, 'email', em,
         'saudi', true, 'consent', true, 'teamWith', tw, 'teamBirthYear', case when tby is not null then tby::text end, 'teamPhone', tph)) || cv;
  select * into me from public.profiles where id = auth.uid();
  rid := 'creq__' || sk || '__' || to_char(clock_timestamp() at time zone 'UTC', 'YYMMDDHH24MISS') || substr(md5(gen_random_uuid()::text), 1, 8);
  insert into public.docs (col, id, data) values ('flow', rid, jsonb_build_object('st', 'pending', 'skill', sk, 'at', public.now_iso(),
    'by', auth.uid()::text, 'byName', left(coalesce(me.name, ''), 120), 'byEmail', coalesce(me.email, ''), 'data', d));
  return jsonb_build_object('ok', true, 'id', rid);
end $fn$;

-- ============ 2. the TD's decision ============
create or replace function public.comp_req_decide(p_id text, p_ok boolean, p_why text default null, p_send boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare me public.profiles := public.account_me(); r jsonb; x jsonb; sk text; em text; ph text; w text; new_cid text; acc jsonb; e text;
begin
  if me.id is null or me.role <> 'admin' then return jsonb_build_object('error', 'forbidden'); end if;
  if coalesce(p_id, '') !~ '^creq__[0-9]{2}__[A-Za-z0-9]{6,40}$' then return jsonb_build_object('error', 'not_found'); end if;
  select data into r from public.docs where col = 'flow' and id = p_id for update;
  if r is null then return jsonb_build_object('error', 'not_found'); end if;
  if coalesce(r->>'st', '') <> 'pending' then return jsonb_build_object('error', 'state'); end if;
  if not coalesce(p_ok, false) then
    w := left(btrim(regexp_replace(coalesce(p_why, ''), '[<>]', '', 'g')), 500);
    if w = '' then return jsonb_build_object('error', 'reason'); end if;
    update public.docs set data = r || jsonb_build_object('st', 'rejected', 'why', w, 'decidedAt', public.now_iso(), 'decidedBy', me.email)
     where col = 'flow' and id = p_id;
    return jsonb_build_object('ok', true);
  end if;
  x := coalesce(r->'data', '{}'::jsonb); sk := coalesce(r->>'skill', ''); em := btrim(coalesce(x->>'email', '')); ph := coalesce(x->>'phone', '');
  if not (sk = any(public.ss_skills())) or x->>'skill' is distinct from sk then return jsonb_build_object('error', 'state'); end if;
  if public.person_hit(em, ph) then return jsonb_build_object('error', 'not_eligible'); end if;
  if exists (select 1 from public.docs d where d.col = 'competitors' and (lower(btrim(coalesce(d.data->>'email', ''))) = lower(em)
               or right(regexp_replace(coalesce(d.data->>'phone', ''), '\D', '', 'g'), 9) = right(ph, 9))) then
    return jsonb_build_object('error', 'duplicate');
  end if;
  if exists (select 1 from auth.users u where lower(u.email) = lower(em)) then return jsonb_build_object('error', 'exists'); end if;
  new_cid := 'cq' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
  begin
    insert into public.docs (col, id, data) values ('competitors', new_cid, x || jsonb_build_object('skill', sk, 'stage', 'eligibility', 'status', 'active',
      'ref', right(ph, 4), 'source', 'expert_req', 'nomBy', coalesce(r->>'byName', ''), 'nomAt', left(public.now_riyadh(), 10), 'saudi', true));
    acc := public.account_create(jsonb_build_object('email', em, 'name', x->>'nameAr', 'role', 'competitor', 'skills', jsonb_build_array(sk),
                                                    'cid', new_cid, 'send', coalesce(p_send, true)));
    if coalesce(acc->>'ok', '') <> 'true' then raise exception 'creq_acc:%', coalesce(acc->>'error', 'failed'); end if;
  exception when others then
    e := sqlerrm;
    return jsonb_build_object('error', case when e like 'creq_acc:%' then substr(e, 10) when e like '%not eligible%' then 'not_eligible'
                                            when sqlstate = '23505' then 'duplicate' else 'failed' end);
  end;
  -- the personal data now lives in the competitor record (and leaves with it under the deletion rules): the request keeps the name only
  update public.docs set data = r || jsonb_build_object('st', 'approved', 'cid', new_cid, 'data', jsonb_build_object('nameAr', x->>'nameAr'), 'decidedAt', public.now_iso(), 'decidedBy', me.email)
   where col = 'flow' and id = p_id;
  return acc || jsonb_build_object('cid', new_cid, 'name', x->>'nameAr');
end $fn$;

do $$
declare f text;
begin
  foreach f in array array['public.comp_req_add(jsonb)', 'public.comp_req_decide(text,boolean,text,boolean)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ============ 3. the request documents ============
drop policy if exists docs_creq_read on public.docs;
create policy docs_creq_read on public.docs as restrictive for select using (
  not (col = 'flow' and split_part(id, '__', 1) = 'creq')
  or public.my_role() in ('admin', 'od')
  or (public.my_role() = 'expert' and split_part(id, '__', 2) = any(public.my_skills())));
drop policy if exists docs_creq_ins on public.docs;
create policy docs_creq_ins on public.docs as restrictive for insert with check (not (col = 'flow' and split_part(id, '__', 1) = 'creq'));
drop policy if exists docs_creq_upd on public.docs;
create policy docs_creq_upd on public.docs as restrictive for update using (not (col = 'flow' and split_part(id, '__', 1) = 'creq'))
  with check (not (col = 'flow' and split_part(id, '__', 1) = 'creq'));
drop policy if exists docs_creq_del on public.docs;
create policy docs_creq_del on public.docs as restrictive for delete using (not (col = 'flow' and split_part(id, '__', 1) = 'creq'));

-- ============ 4. no direct insert of a competitor by an expert ============
create or replace function public.comp_req_noins()
returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  -- an upsert of an existing record also passes here as INSERT: only a new record is refused
  if new.col = 'competitors' and coalesce(auth.role(), '') in ('anon', 'authenticated') and coalesce(public.my_role(), '') = 'expert'
     and not exists (select 1 from public.docs d where d.col = 'competitors' and d.id = new.id) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return new;
end $fn$;
revoke all on function public.comp_req_noins() from public, anon, authenticated;
drop trigger if exists docs_aexp_noins_t on public.docs;
create trigger docs_aexp_noins_t before insert on public.docs for each row execute function public.comp_req_noins();

-- ============ 5. India (asia27): official numbering of the external skills, and the 24 participating skills ============
create or replace function public.part_asia27_r59(p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare L jsonb := '[{"sn": 1, "en": "Bricklaying", "ar": "أعمال البناء بالطوب", "k": null}, {"sn": 2, "en": "Cabinetmaking", "ar": "صناعة الأثاث والخزائن", "k": null}, {"sn": 3, "en": "Carpentry", "ar": "النجارة الإنشائية", "k": null}, {"sn": 4, "en": "Concrete Construction Work", "ar": "أعمال الخرسانة", "k": null}, {"sn": 5, "en": "Digital Construction", "ar": "البناء الرقمي", "k": "58"}, {"sn": 6, "en": "Electrical Installations", "ar": "التمديدات الكهربائية", "k": "18"}, {"sn": 7, "en": "Intelligent Security Technology", "ar": "تقنية الأنظمة الأمنية الذكية", "k": null}, {"sn": 8, "en": "Joinery", "ar": "النجارة المعمارية", "k": null}, {"sn": 9, "en": "Landscape Gardening", "ar": "تنسيق الحدائق والمواقع", "k": null}, {"sn": 10, "en": "Painting and Decorating", "ar": "الدهانات والديكور", "k": null}, {"sn": 11, "en": "Plastering and Drywall Systems", "ar": "اللياسة وأنظمة الجدران الجافة", "k": null}, {"sn": 12, "en": "Plumbing and Heating", "ar": "السباكة والتدفئة", "k": null}, {"sn": 13, "en": "Refrigeration and Air Conditioning", "ar": "التبريد والتكييف", "k": "38"}, {"sn": 14, "en": "Wall and Floor Tiling", "ar": "تبليط الجدران والأرضيات", "k": null}, {"sn": 15, "en": "3D Digital Game Art", "ar": "فنون الألعاب الرقمية ثلاثية الأبعاد", "k": null}, {"sn": 16, "en": "Fashion Technology", "ar": "تقنية الأزياء", "k": "31"}, {"sn": 17, "en": "Floristry", "ar": "تنسيق الزهور", "k": null}, {"sn": 18, "en": "Graphic Design Technology", "ar": "تقنية التصميم الجرافيكي", "k": "40"}, {"sn": 19, "en": "Jewellery", "ar": "صياغة المجوهرات", "k": null}, {"sn": 20, "en": "Visual Merchandising", "ar": "العرض المرئي للمنتجات", "k": null}, {"sn": 21, "en": "Digital Interactive Media", "ar": "الوسائط الرقمية التفاعلية", "k": null}, {"sn": 22, "en": "Cloud Computing", "ar": "الحوسبة السحابية", "k": "53"}, {"sn": 23, "en": "Cyber Security", "ar": "الأمن السيبراني", "k": "54"}, {"sn": 24, "en": "ICT Network Infrastructure", "ar": "البنية التحتية لشبكات الاتصالات وتقنية المعلومات", "k": null}, {"sn": 25, "en": "IT Network Systems Administration", "ar": "إدارة أنظمة شبكات تقنية المعلومات", "k": "39"}, {"sn": 26, "en": "Software Applications Development", "ar": "تطوير التطبيقات البرمجية", "k": "09"}, {"sn": 27, "en": "Mobile Applications Development", "ar": "تطوير تطبيقات الأجهزة المحمولة", "k": "08"}, {"sn": 28, "en": "Web Technologies", "ar": "تقنيات الويب", "k": "17"}, {"sn": 29, "en": "Software Testing", "ar": "اختبار البرمجيات", "k": "11"}, {"sn": 30, "en": "Additive Manufacturing", "ar": "التصنيع بالإضافة", "k": null}, {"sn": 31, "en": "Autonomous Mobile Robotics", "ar": "الروبوتات المتنقلة ذاتية التشغيل", "k": "23"}, {"sn": 32, "en": "Chemical Laboratory Technology", "ar": "تقنية المختبرات الكيميائية", "k": null}, {"sn": 33, "en": "CNC Milling", "ar": "التفريز الآلي (CNC)", "k": null}, {"sn": 34, "en": "CNC Turning", "ar": "الخراطة الآلية (CNC)", "k": null}, {"sn": 35, "en": "Electronics", "ar": "الإلكترونيات", "k": "16"}, {"sn": 36, "en": "Industrial Control", "ar": "التحكم الصناعي", "k": null}, {"sn": 37, "en": "Industrial Design Technology", "ar": "تقنية التصميم الصناعي", "k": "59"}, {"sn": 38, "en": "Industrial Mechanics", "ar": "الميكانيكا الصناعية", "k": null}, {"sn": 39, "en": "Industry 4.0", "ar": "الثورة الصناعية الرابعة (الصناعة 4.0)", "k": null}, {"sn": 40, "en": "Mechanical Engineering CAD", "ar": "التصميم الميكانيكي بالحاسب الآلي", "k": "05"}, {"sn": 41, "en": "Mechatronics", "ar": "الميكاترونكس", "k": null}, {"sn": 42, "en": "Optoelectronic Technology", "ar": "تقنية الإلكترونيات الضوئية", "k": null}, {"sn": 43, "en": "Renewable Energy", "ar": "الطاقة المتجددة", "k": null}, {"sn": 44, "en": "Robot Systems Integration", "ar": "تكامل أنظمة الروبوتات", "k": null}, {"sn": 45, "en": "Water Technology", "ar": "تقنية المياه", "k": null}, {"sn": 46, "en": "Welding", "ar": "اللحام", "k": "10"}, {"sn": 47, "en": "Bakery", "ar": "المخبوزات", "k": null}, {"sn": 48, "en": "Beauty Therapy", "ar": "العناية بالتجميل", "k": null}, {"sn": 49, "en": "Cooking", "ar": "الطهي", "k": "34"}, {"sn": 50, "en": "Hairdressing", "ar": "تصفيف الشعر", "k": "29"}, {"sn": 51, "en": "Health and Social Care", "ar": "الرعاية الصحية والاجتماعية", "k": null}, {"sn": 52, "en": "Hotel Reception", "ar": "الاستقبال الفندقي", "k": "56"}, {"sn": 53, "en": "Pâtisserie and Confectionery", "ar": "الحلويات والمعجنات الفاخرة", "k": null}, {"sn": 54, "en": "Restaurant Service", "ar": "خدمة المطاعم", "k": null}, {"sn": 55, "en": "Dental Prosthetics", "ar": "تقنية التركيبات السنية", "k": null}, {"sn": 56, "en": "Retail Sales", "ar": "مبيعات التجزئة", "k": null}, {"sn": 57, "en": "Aircraft Maintenance", "ar": "صيانة الطائرات", "k": null}, {"sn": 58, "en": "Autobody Repair", "ar": "إصلاح هياكل السيارات", "k": null}, {"sn": 59, "en": "Automobile Technology", "ar": "تقنية السيارات", "k": null}, {"sn": 60, "en": "Car Painting", "ar": "دهان السيارات", "k": null}, {"sn": 61, "en": "Logistics and Freight Forwarding", "ar": "الخدمات اللوجستية وشحن البضائع", "k": null}, {"sn": 62, "en": "Unmanned Aerial Systems", "ar": "الأنظمة الجوية غير المأهولة", "k": "64"}, {"sn": 63, "en": "Electrical Installations for Juniors", "ar": "التمديدات الكهربائية – ناشئين", "k": "18J"}, {"sn": 64, "en": "Graphic Design Technology for Juniors", "ar": "تقنية التصميم الجرافيكي – ناشئين", "k": "40J"}, {"sn": 65, "en": "Web Technologies for Juniors", "ar": "تقنيات الويب – ناشئين", "k": "17J"}, {"sn": 66, "en": "Mechanical Engineering CAD for Juniors", "ar": "التصميم الميكانيكي بالحاسب الآلي – ناشئين", "k": "05J"}, {"sn": 67, "en": "Electronics for Juniors", "ar": "الإلكترونيات – ناشئين", "k": "16J"}, {"sn": 68, "en": "Autonomous Mobile Robotics for Juniors", "ar": "الروبوتات المتنقلة ذاتية التشغيل – ناشئين", "k": "23J"}]'::jsonb;
  want text[] := array['58', '18', '38', '40', '53', '54', '39', '09', '08', '17', '23', '16', '59', '05', '10', '34', '29', 'E51', '56', 'E54', 'E55', '64', '16J', '23J']; sa_keys text[] := array['05', '10', '23', '59', '18', '58', '08', '17', '39', '54', '64', '29', '56', '31', '40'];
  d jsonb; s0 jsonb; s1 jsonb := '{}'::jsonb; k text; v jsonb; rw jsonb; nk text; mig jsonb := '[]'::jsonb; unres jsonb := '[]'::jsonb;
  ons jsonb := '[]'::jsonb; offs jsonb := '[]'::jsonb; before_on boolean; had boolean; lst boolean := false; fresh boolean := false; fin text[];
begin
  if coalesce(auth.role(), '') in ('anon', 'authenticated') then raise exception 'forbidden'; end if;
  select data into d from public.docs where col = 'flow' and id = 'part__asia27' for update;
  if d is null then
    fresh := true;
    d := jsonb_build_object('skills', '{}'::jsonb, 'td', null, 'od', null, 'dl', jsonb_build_array(
      jsonb_build_object('t', 'إغلاق التسجيل الأولي', 'te', 'Preliminary registration closes', 'date', '2026-12-19'),
      jsonb_build_object('t', 'التحقق من الشروط العمرية للمتسابقين المرشحين', 'te', 'Age check of the nominated competitors', 'date', '2026-12-19')));
  end if;
  had := jsonb_typeof(d->'td') = 'object' or jsonb_typeof(d->'od') = 'object';
  s0 := case when jsonb_typeof(d->'skills') = 'object' then d->'skills' else '{}'::jsonb end;
  -- a. external skills: E<old number> → E<official number>, matched by the English name stored with the key
  for k, v in select key, value from jsonb_each(s0) order by key loop
    if k ~ '^E[0-9]+$' then
      select x into rw from jsonb_array_elements(L) x where x->>'k' is null and lower(x->>'en') = lower(btrim(coalesce(v->>'en', ''))) limit 1;
      if rw is null then unres := unres || jsonb_build_object('key', k, 'en', v->>'en', 'why', 'no official skill with this English name'); s1 := s1 || jsonb_build_object(k, v); continue; end if;
      nk := 'E' || (rw->>'sn');
      if s1 ? nk or (nk <> k and s0 ? nk and lower(coalesce(s0->nk->>'en', '')) <> lower(rw->>'en')) then
        unres := unres || jsonb_build_object('key', k, 'en', v->>'en', 'why', 'target key ' || nk || ' already used'); s1 := s1 || jsonb_build_object(k, v); continue;
      end if;
      if nk <> k then mig := mig || jsonb_build_object('from', k, 'to', nk, 'en', rw->>'en'); end if;
      s1 := s1 || jsonb_build_object(nk, v || jsonb_build_object('ext', true, 'en', rw->>'en', 'ar', rw->>'ar'));
    else
      s1 := s1 || jsonb_build_object(k, v);
    end if;
  end loop;
  -- b. the participating list (on), as the page shows it: a stored key's «on», or the pre-registration default (sa) when absent
  foreach k in array want loop
    v := s1->k; before_on := case when v is null then k = any(sa_keys) else coalesce((v->>'on')::boolean, false) end;
    if not before_on then ons := ons || to_jsonb(k); lst := true; end if;
    v := coalesce(v, jsonb_build_object('status', 'initial', 'sel', '[]'::jsonb, 'manual', '[]'::jsonb)) || jsonb_build_object('on', true);
    if k ~ '^E' then
      select x into rw from jsonb_array_elements(L) x where 'E' || (x->>'sn') = k;
      v := v || jsonb_build_object('ext', true, 'en', rw->>'en', 'ar', rw->>'ar');
    end if;
    s1 := s1 || jsonb_build_object(k, v);
  end loop;
  for k, v in select key, value from jsonb_each(s1) loop
    if not (k = any(want)) and coalesce((v->>'on')::boolean, false) then
      offs := offs || to_jsonb(k); lst := true; s1 := s1 || jsonb_build_object(k, v || '{"on":false}'::jsonb);
    end if;
  end loop;
  foreach k in array sa_keys loop
    if not (k = any(want)) and not (s1 ? k) then
      offs := offs || to_jsonb(k); lst := true; s1 := s1 || jsonb_build_object(k, jsonb_build_object('on', false, 'status', 'initial', 'sel', '[]'::jsonb, 'manual', '[]'::jsonb));
    end if;
  end loop;
  select array_agg(key order by key) into fin from jsonb_each(s1) where coalesce((value->>'on')::boolean, false);
  if p_apply and (lst or jsonb_array_length(mig) > 0 or fresh) then
    d := d || jsonb_build_object('skills', s1, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
    if lst then d := d || jsonb_build_object('td', null, 'od', null); end if;
    insert into public.docs (col, id, data) values ('flow', 'part__asia27', d) on conflict (col, id) do update set data = excluded.data;
  end if;
  return jsonb_build_object('applied', coalesce(p_apply, false) and (lst or jsonb_array_length(mig) > 0 or fresh), 'renumbered', mig, 'unresolved', unres,
    'turned_on', ons, 'turned_off', offs, 'list_changed', lst, 'approvals_cleared', lst and had,
    'participating', to_jsonb(fin), 'count', coalesce(array_length(fin, 1), 0));
end $fn$;
revoke all on function public.part_asia27_r59(boolean) from public, anon, authenticated;

commit;

-- ============ proof ============
select
  (select count(*) = 2 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('comp_req_add', 'comp_req_decide') and p.prosecdef
     and not has_function_privilege('anon', p.oid, 'execute') and has_function_privilege('authenticated', p.oid, 'execute')) as r59_rpcs,
  (select prosrc like '%person_hit%' and prosrc like '%my_role(), '''') <> ''expert''%' from pg_proc where proname = 'comp_req_add') as r59_add_checks,
  (select prosrc like '%account_me()%' and prosrc like '%me.role <> ''admin''%' and prosrc like '%account_create%' from pg_proc where proname = 'comp_req_decide') as r59_td_only,
  (select count(*) = 4 from pg_policies where tablename = 'docs' and policyname in ('docs_creq_read', 'docs_creq_ins', 'docs_creq_upd', 'docs_creq_del') and permissive = 'RESTRICTIVE') as r59_creq_policies,
  exists (select 1 from pg_trigger where tgname = 'docs_aexp_noins_t' and tgrelid = 'public.docs'::regclass and not tgisinternal)
    and not has_function_privilege('authenticated', 'public.comp_req_noins()', 'execute') as r59_expert_no_insert,
  not has_function_privilege('authenticated', 'public.part_asia27_r59(boolean)', 'execute') and not has_function_privilege('anon', 'public.part_asia27_r59(boolean)', 'execute') as r59_india_server_only;
