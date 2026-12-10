-- Round 42b: administrative users who saw competitor names through the old «comps» scope keep it as a view grant on «المتسابقون»
update public.profiles set grants = grants || '{"competitors":"view"}'::jsonb
  where role = 'viewer' and 'comps' = any(scopes) and not grants ? 'competitors';
select count(*) filter (where 'comps' = any(scopes) and not grants ? 'competitors') = 0 as comps_migrated from public.profiles where role = 'viewer';
