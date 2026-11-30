// Change password. Required before any other screen while must_change = true.
import { json, cfgOk, admin, caller, strong, keyType } from '../lib/sb.mjs';
const TEMP_HOURS = 72;

export default async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'method' });
  if (!cfgOk()) return json(500, { error: 'server_not_configured' });
  const me = await caller(req);
  if (!me) { console.log('password: no caller (token rejected)'); return json(403, { error: 'forbidden', step: 'token' }); }
  if (!me.profile) { console.log('password: profile not readable for', me.user.id, 'keytype', keyType()); return json(403, { error: 'forbidden', step: 'profile' }); }
  if (!me.profile.active) return json(403, { error: 'disabled' });
  let b; try { b = await req.json(); } catch (e) { return json(400, { error: 'bad_json' }); }
  if (!strong(b.password)) return json(400, { error: 'weak' });
  if (b.password === process.env.INITIAL_PASSWORD) return json(400, { error: 'same_as_initial' });
  const age = (Date.now() - new Date(me.profile.temp_set_at).getTime()) / 36e5;
  if (me.profile.must_change && age > TEMP_HOURS && !me.recovery) return json(403, { error: 'temp_expired' });
  const r = await admin.setPassword(me.user.id, b.password);
  if (!r.ok) { console.log('password: setPassword failed', r.status, JSON.stringify(r.body).slice(0, 300), 'keytype', keyType()); return json(502, { error: 'auth', status: r.status }); }
  await admin.patchProfile(me.user.id, { must_change: false });
  await admin.log(me.profile.email, me.profile.email, 'password_changed', { recovery: me.recovery });
  return json(200, { ok: true });
};
export const config = { path: '/api/password' };
