#!/usr/bin/env node
// Syntax check before publishing: every inline <script> of the site's pages and every file in assets/js
// goes through `node --check`. Exits non-zero on the first syntax error (used by .github/workflows/check.yml).
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const root = path.resolve(__dirname, '..'), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ssjs-'));
let n = 0, bad = 0;
function check(file, label) {
  n++;
  try { execFileSync(process.execPath, ['--check', file], { stdio: 'pipe' }); }
  catch (e) { bad++; console.error(`SYNTAX ERROR in ${label}\n${String(e.stderr || e.message).trim()}\n`); }
}
for (const page of fs.readdirSync(root).filter(f => f.endsWith('.html'))) {
  const html = fs.readFileSync(path.join(root, page), 'utf8'); const re = /<script(\s[^>]*)?>([\s\S]*?)<\/script>/gi; let m, i = 0;
  while ((m = re.exec(html))) {
    const attrs = m[1] || '';
    if (/\ssrc\s*=/.test(attrs) || (/\stype\s*=/.test(attrs) && !/type\s*=\s*["']?(text\/javascript|application\/javascript)["']?/i.test(attrs))) continue;
    const line = html.slice(0, m.index).split('\n').length, f = path.join(tmp, `${page}.${++i}.js`);
    fs.writeFileSync(f, m[2]); check(f, `${page} (inline script ${i}, line ${line})`);
  }
}
const js = path.join(root, 'assets', 'js');
for (const f of fs.readdirSync(js).filter(f => f.endsWith('.js'))) check(path.join(js, f), `assets/js/${f}`);
fs.rmSync(tmp, { recursive: true, force: true });
console.log(`${n} scripts checked, ${bad} with syntax errors`);
process.exit(bad ? 1 : 0);
