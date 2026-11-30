// Administrator-only account management: create, reset password, change role/skills, enable/disable.
import { json, cfgOk, admin, caller, INITIAL } from '../lib/sb.mjs';
const ROLES = ['admin', 'od', 'expert', 'competitor'];

export default async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'method' });
  if (!cfgOk() || !INITIAL) return json(500, { error: 'server_not_configured' });
  const me = await caller(req);
  if (!me || !me.profile || me.profile.role !== 'admin' || !me.profile.active || me.profile.must_change) return json(403, { error: 'forbidden' });
  let b; try { b = await req.json(); } catch (e) { return json(400, { error: 'bad_json' }); }
  const by = me.profile.email;

  if (b.action === 'create') {
    const email = String(b.email || '').trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json(400, { error: 'email' });
    if (!ROLES.includes(b.role)) return json(400, { error: 'role' });
    const skills = Array.isArray(b.skills) ? b.skills.map(String).slice(0, 30) : [];
    const exist = await admin.findByEmail(email);
    if (exist) return json(409, { error: 'exists', profile: exist });
    const cu = await admin.createUser(email, INITIAL);
    if (!cu.ok) return json(cu.status === 422 ? 409 : 502, { error: 'auth_create', detail: cu.body && (cu.body.msg || cu.body.message) });
    const id = cu.body.id;
    const p = await admin.upsertProfile({ id, email, name: String(b.name || '').slice(0, 120), role: b.role, skills, cid: b.cid ? String(b.cid) : null, active: true, must_change: true, temp_set_at: new Date().toISOString() });
    if (!p.ok) return json(502, { error: 'profile_create' });
    await admin.log(by, email, 'create', { role: b.role, skills });
    return json(200, { ok: true, profile: p.body[0] });
  }

  const target = b.id ? await admin.profile(b.id) : null;
  if (!target) return json(404, { error: 'not_found' });
  if (target.id === me.user.id && (b.action === 'disable' || (b.action === 'update' && b.role && b.role !== 'admin'))) return json(400, { error: 'self' });

  if (b.action === 'reset') {
    const r = await admin.setPassword(target.id, INITIAL); if (!r.ok) return json(502, { error: 'auth_reset' });
    await admin.patchProfile(target.id, { must_change: true, temp_set_at: new Date().toISOString() });
    await admin.log(by, target.email, 'reset_password', {});
    return json(200, { ok: true });
  }
  if (b.action === 'update') {
    const patch = {};
    if (b.role) { if (!ROLES.includes(b.role)) return json(400, { error: 'role' }); patch.role = b.role; }
    if (Array.isArray(b.skills)) patch.skills = b.skills.map(String).slice(0, 30);
    if (b.name != null) patch.name = String(b.name).slice(0, 120);
    if (b.cid !== undefined) patch.cid = b.cid ? String(b.cid) : null;
    const r = await admin.patchProfile(target.id, patch); if (!r.ok) return json(502, { error: 'update' });
    await admin.log(by, target.email, 'update', patch);
    return json(200, { ok: true, profile: r.body[0] });
  }
  if (b.action === 'disable' || b.action === 'enable') {
    const r = await admin.patchProfile(target.id, { active: b.action === 'enable' }); if (!r.ok) return json(502, { error: 'update' });
    await admin.log(by, target.email, b.action, {});
    return json(200, { ok: true, profile: r.body[0] });
  }
  return json(400, { error: 'action' });
};
export const config = { path: '/api/users' };
