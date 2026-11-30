// Administrator-only: create accounts (needs the server key) and reset to the initial password.
// Role, skills, enable/disable and custom temporary passwords are done in the database (admin_* functions).
import { json, cfgOk, admin, caller, userRpc, INITIAL, keyType } from '../lib/sb.mjs';
const ROLES = ['admin', 'od', 'expert', 'competitor'];

export default async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'method' });
  const me = await caller(req);
  if (!me || !me.profile || me.profile.role !== 'admin' || !me.profile.active || me.profile.must_change) return json(403, { error: 'forbidden' });
  let b; try { b = await req.json(); } catch (e) { return json(400, { error: 'bad_json' }); }
  const by = me.profile.email;

  if (b.action === 'reset') {
    if (!INITIAL) return json(500, { error: 'server_not_configured' });
    const ids = Array.isArray(b.ids) ? b.ids : b.id ? [b.id] : [];
    const r = await userRpc(me.token, 'admin_set_password', { p_ids: ids, p_password: INITIAL });
    if (!r.ok || (r.body && r.body.error)) return json(400, { error: (r.body && r.body.error) || 'reset' });
    return json(200, { ok: true, ...r.body });
  }

  if (b.action === 'create') {
    if (!cfgOk() || !INITIAL) return json(500, { error: 'server_not_configured' });
    const email = String(b.email || '').trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json(400, { error: 'email' });
    if (!ROLES.includes(b.role)) return json(400, { error: 'role' });
    const skills = Array.isArray(b.skills) ? b.skills.map(String).slice(0, 30) : [];
    const exist = await admin.findByEmail(email);
    if (exist) return json(409, { error: 'exists' });
    const cu = await admin.createUser(email, INITIAL);
    if (!cu.ok) {
      console.log('createUser failed', cu.status, JSON.stringify(cu.body).slice(0, 200), 'keytype', keyType());
      if (cu.status === 401 || cu.status === 403) return json(500, { error: 'server_key' });
      return json(cu.status === 422 ? 409 : 502, { error: cu.status === 422 ? 'exists' : 'auth_create' });
    }
    const id = cu.body.id;
    const p = await admin.upsertProfile({ id, email, name: String(b.name || '').slice(0, 120), role: b.role, skills, cid: b.cid ? String(b.cid) : null, active: true, must_change: true, temp_set_at: new Date().toISOString() });
    if (!p.ok) return json(502, { error: 'profile_create' });
    await admin.log(by, email, 'create', { role: b.role, skills });
    return json(200, { ok: true, profile: p.body[0] });
  }
  return json(400, { error: 'action' });
};
export const config = { path: '/api/users' };
