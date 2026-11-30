// Server-side helpers. The service-role key lives ONLY in Netlify environment variables.
const URL_ = (process.env.SUPABASE_URL || '').trim().replace(/\/+$/, '');
const SRV = (process.env.SUPABASE_SERVICE_ROLE_KEY || '').replace(/[\s\u200b-\u200f\u202a-\u202e\ufeff"']/g, '');
const ANON = (process.env.SUPABASE_ANON_KEY || '').trim();
export const INITIAL = process.env.INITIAL_PASSWORD || '';

export const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });

export function keyType() { return !SRV ? 'missing' : SRV.startsWith('sb_secret_') ? 'secret' : SRV.startsWith('sb_publishable_') ? 'PUBLISHABLE(wrong)' : SRV.startsWith('eyJ') ? 'legacy-jwt' : 'unknown'; }
export function cfgOk() { return !!(URL_ && SRV && ANON); }

async function call(path, opt = {}) {
  const r = await fetch(URL_ + path, { ...opt, headers: { apikey: SRV, ...(SRV && SRV.startsWith('sb_secret_') ? {} : { authorization: 'Bearer ' + SRV }), 'content-type': 'application/json', ...(opt.headers || {}) } });
  const t = await r.text(); let b = null; try { b = t ? JSON.parse(t) : null; } catch (e) { b = t; }
  return { ok: r.ok, status: r.status, body: b };
}
export const admin = {
  createUser: (email, password) => call('/auth/v1/admin/users', { method: 'POST', body: JSON.stringify({ email, password, email_confirm: true }) }),
  setPassword: (id, password) => call('/auth/v1/admin/users/' + id, { method: 'PUT', body: JSON.stringify({ password }) }),
  findByEmail: async (email) => { const r = await call('/rest/v1/profiles?select=*&email=eq.' + encodeURIComponent(email.toLowerCase())); return r.ok && r.body && r.body[0] || null; },
  profile: async (id) => { const r = await call('/rest/v1/profiles?select=*&id=eq.' + id); if (!r.ok || !r.body || !r.body[0]) console.log('profile read', r.status, JSON.stringify(r.body).slice(0, 300), 'urlset', !!URL_, 'keylen', SRV ? SRV.length : 0); return r.ok && r.body && r.body[0] || null; },
  upsertProfile: (p) => call('/rest/v1/profiles?on_conflict=id', { method: 'POST', headers: { prefer: 'resolution=merge-duplicates,return=representation' }, body: JSON.stringify(p) }),
  patchProfile: (id, p) => call('/rest/v1/profiles?id=eq.' + id, { method: 'PATCH', headers: { prefer: 'return=representation' }, body: JSON.stringify({ ...p, updated_at: new Date().toISOString() }) }),
  log: (by, target, action, detail) => call('/rest/v1/role_log', { method: 'POST', body: JSON.stringify({ by_email: by, target_email: target, action, detail }) })
};

// Identify the caller from his own access token (never trust the browser for the role).
// Uses only the public key + the user's token, so it works even if the server key is wrong.
export async function userRpc(tok, fn, args) {
  const r = await fetch(URL_ + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { apikey: ANON, authorization: 'Bearer ' + tok, 'content-type': 'application/json' }, body: JSON.stringify(args || {}) });
  const t = await r.text(); let b = null; try { b = t ? JSON.parse(t) : null; } catch (e) { b = t; }
  if (!r.ok) console.log('rpc', fn, r.status, String(t).slice(0, 200));
  return { ok: r.ok, status: r.status, body: b };
}
export async function caller(req) {
  const h = req.headers.get('authorization') || ''; const tok = h.replace(/^Bearer\s+/i, '');
  if (!tok) return null;
  const r = await fetch(URL_ + '/auth/v1/user', { headers: { apikey: ANON, authorization: 'Bearer ' + tok } });
  if (!r.ok) return null; const u = await r.json();
  let amr = []; try { amr = JSON.parse(Buffer.from(tok.split('.')[1], 'base64url').toString()).amr || []; } catch (e) {}
  const pr = await userRpc(tok, 'my_profile', {});
  const p = pr.ok && pr.body && pr.body.id ? pr.body : null;
  return { user: u, profile: p, token: tok, recovery: amr.some(a => a && a.method === 'recovery') };
}

export function strong(pw) { return typeof pw === 'string' && pw.length >= 8 && /[A-Za-z]/.test(pw) && /\d/.test(pw) && /[^A-Za-z0-9]/.test(pw); }
