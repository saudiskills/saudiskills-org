-- Round 62 (25 Dec 2026, owner decision): the expert gives an excluded competitor of his skill another chance —
-- he brings him back directly, without the Technical Delegate's approval and with no limit on the number of times.
-- Exclusion itself is unchanged. The server refuses the return when: more than 30 days passed since the exclusion
-- (the record is purged; the TD / OD restore it from the data archive), he was not eligible at registration
-- (exStage = eligibility), the TD / OD excluded him themselves (exBy = admin, written by the portal for their own
-- exclusions), or he is outside an approved training list of the skill. The returned record is built on the server
-- from the stored one: back to the stage of exclusion, with only that stage's result cleared.
-- Only public.expert_guard() changes, edited in place (pg_get_functiondef + replace); every anchor must match once,
-- otherwise nothing changes. No data is changed.

do $r62$
declare d text; n int;
begin
  d := pg_get_functiondef('public.expert_guard()'::regprocedure);
  if strpos(d, 'round 62') > 0 then raise notice 'round 62 already applied'; return; end if;
  if (length(d) - length(replace(d, $q$    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt')$q$, ''))) / length($q$    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt')$q$) <> 1
     or (length(d) - length(replace(d, $q$      new.data := new.data - 'activated' - 'actAt';
    end if;$q$, ''))) / length($q$      new.data := new.data - 'activated' - 'actAt';
    end if;$q$) <> 1
     or (length(d) - length(replace(d, $q$declare pre text; cur text; k text; sk text;$q$, ''))) / length($q$declare pre text; cur text; k text; sk text;$q$) <> 1 then
    raise exception 'round 62: expert_guard text differs from the expected one; nothing changed';
  end if;
  d := replace(d, $q$    if tg_op = 'UPDATE' then
      new.data := (new.data - 'activated' - 'actAt')$q$, $q$    if tg_op = 'UPDATE' then
      sk := coalesce(old.data->>'skill', '');
      -- round 62: the expert gives an excluded competitor of his skill another chance (owner decision 25 Dec 2026).
      -- Allowed within 30 days of the exclusion, except: not eligible at registration, excluded by the TD / OD
      -- themselves (exBy = admin), or left off an approved training list. The server builds the restored record
      -- from the stored one: back to the stage of exclusion, only that stage's result cleared.
      if coalesce(old.data->>'status', '') = 'excluded' and coalesce(new.data->>'status', '') = 'active' then
        if not (sk = any(public.my_skills()))
           or coalesce(old.data->>'exBy', '') = 'admin'
           or coalesce(old.data->>'exStage', '') = 'eligibility'
           or coalesce(old.data->>'exAt', '') < to_char((now() at time zone 'Asia/Riyadh')::date - 30, 'YYYY-MM-DD')
           or exists (select 1 from public.docs t where t.col = 'flow' and t.id = 'trlist__' || sk and t.data->>'status' = 'approved'
                        and jsonb_typeof(t.data->'ids') = 'array' and not (t.data->'ids' ? new.id)) then
          raise exception 'locked';
        end if;
        st := coalesce(nullif(old.data->>'exStage', ''), nullif(old.data->>'stage', ''), 'eligibility');
        new.data := (old.data - 'status' - 'stage' - 'exAt' - 'exStage' - 'exReason' - 'exBy' - 'res')
          || jsonb_build_object('status', 'active', 'stage', st,
               'res', (case when jsonb_typeof(old.data->'res') = 'object' then old.data->'res' else '{}'::jsonb end) - st,
               'rsAt', to_char(now() at time zone 'Asia/Riyadh', 'YYYY-MM-DD'));
        return new;
      end if;
      -- round 62: who excluded is kept as stored (the expert cannot set or clear it)
      new.data := (new.data - 'exBy') || jsonb_strip_nulls(jsonb_build_object('exBy', old.data->'exBy'));
      new.data := (new.data - 'activated' - 'actAt')$q$);
  d := replace(d, $q$      new.data := new.data - 'activated' - 'actAt';
    end if;$q$, $q$      new.data := new.data - 'activated' - 'actAt' - 'exBy';
    end if;$q$);
  d := replace(d, $q$declare pre text; cur text; k text; sk text;$q$, $q$declare pre text; cur text; k text; sk text; st text;$q$);
  execute d;
end $r62$;

-- ============ checks (last row: all true) ============
select
  (select prosrc like '%round 62%' and prosrc like '%trlist__%' and prosrc like '%exStage%eligibility%' from pg_proc where proname = 'expert_guard') as r62_restore_branch,
  (select prosrc like '%cut__%' and prosrc like '%''excluded'', ''ineligible''%' from pg_proc where proname = 'expert_guard') as r49_locks_kept,
  (select prosrc like '%activated%' and prosrc like '%nominated%' and prosrc like '%kta%' from pg_proc where proname = 'expert_guard') as earlier_rules_kept,
  exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid where p.proname = 'expert_guard' and not t.tgisinternal) as trigger_on,
  (select prosecdef and coalesce(array_to_string(proconfig, ','), '') like '%search_path=public%' from pg_proc where proname = 'expert_guard') as definer_path;
