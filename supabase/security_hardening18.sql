-- =====================================================================
-- Round 18 (2 Dec 2026): what the administration needs for the skill indicators: when each schedule and each
-- set of test links was sent, and how far ahead of the event. Administrator and Official Delegate only.
-- Safe to re-run.
-- =====================================================================
create or replace function public.send_log() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.my_role(), '') not in ('admin', 'od') then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true,
    'ws', coalesce((select jsonb_agg(jsonb_build_object('n', i.n, 'st', i.st, 'at', i.at, 'cnt', i.cnt, 'first', i.first_at) order by i.at) from public.ws_invites i), '[]'::jsonb),
    'ex', coalesce((select jsonb_agg(jsonb_build_object('n', s.n, 'kind', s.kind, 'at', s.at, 'cnt', s.cnt, 'first', s.opens) order by s.at) from public.exam_sends s), '[]'::jsonb),
    'mailLeft', public.mail_left(),
    'mailToday', coalesce((select sum(cnt) from public.mail_log where at >= (date_trunc('day', now() at time zone 'Asia/Riyadh') at time zone 'Asia/Riyadh')), 0));
end $$;
revoke all on function public.send_log() from public, anon;
grant execute on function public.send_log() to authenticated;
