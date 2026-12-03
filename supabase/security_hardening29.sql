-- =====================================================================
-- Round 29 (3 Dec 2026): official names. The additional expert's save keeps the
-- «my passport name has two parts» answer (name2) on his record.
-- Safe to re-run.
-- =====================================================================
do $$ declare s text; begin
  select pg_get_functiondef('public.assoc_save(jsonb)'::regprocedure) into s;
  if position('name2' in s) = 0 then
    s := replace(s, $q$jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph, 'institution', org)$q$,
                    $q$jsonb_build_object('nameAr', nm, 'nameEn', ne, 'phone', ph, 'institution', org, 'name2', coalesce((p->>'name2')::boolean, false))$q$);
    if position('name2' in s) = 0 then raise exception 'assoc_save: patch point not found'; end if;
    execute s;
  end if;
end $$;
