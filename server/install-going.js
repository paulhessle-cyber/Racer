'use strict';
/**
 * Split going, for the odds proxy. Run it once on the droplet:
 *
 *     cd /root/formintel-proxy
 *     curl -fsSLO https://raw.githubusercontent.com/paulhessle-cyber/Racer/main/server/install-going.js
 *     node install-going.js
 *
 * Some courses report their tracks separately: "Hurdle: yielding to soft;
 * chase: yielding". The proxy turned anything with "yielding" in it into one
 * going for the whole course, so an Irish split was lost (British ones got
 * through). After this it keeps every part, and the app (v17.0 and later)
 * gives each race its own.
 *
 * It backs up server.js, checks the edited file before saving it, restarts the
 * proxy and makes sure it answers. If it doesn't, the old file goes back. It
 * does nothing if the change is already in.
 */
const fs = require('fs');
const path = require('path');
const cp = require('child_process');
const http = require('http');

const dir = __dirname;
const serverFile = path.join(dir, 'server.js');
const say = (s) => console.log(s);
const stop = (s) => { console.error('✗ ' + s); process.exit(1); };
const MARK = 'Formintel split going';

if (!fs.existsSync(serverFile)) stop('No server.js here (' + dir + '). Put this file in the proxy folder and run it from there.');

const PART = [
  '  // ' + MARK + ': tracks reported separately keep a going each, and the app picks',
  "  if (/;/.test(String(g)) && /\\b(chase|hurdles?|bumper|a\\.?w|all[- ]weather|turf|flat|straight|round)\\b[^:;]*:/i.test(String(g))) {",
  "    return String(g).split(';').map((p) => p.trim()).filter(Boolean).map((p) => {",
  "      const i = p.indexOf(':');",
  "      if (i < 0) return normaliseGoing(p);",
  "      return p.slice(0, i).trim().toLowerCase().replace(/\\b[a-z]/g, (c) => c.toUpperCase()) + ': ' + normaliseGoing(p.slice(i + 1));",
  "    }).join('; ');",
  '  }',
  ''
].join('\n');

let s = fs.readFileSync(serverFile, 'utf8');
if (s.indexOf(MARK) > -1) { say('✓ server.js already keeps split goings. Nothing to change.'); process.exit(0); }
const m = s.match(/^function normaliseGoing\(g\) \{\r?\n/m);
if (!m) stop('Couldn\'t find normaliseGoing() in server.js. Nothing was changed.');
const next = s.slice(0, m.index + m[0].length) + PART + s.slice(m.index + m[0].length);

// Try the edited function on real examples before saving anything
const at = next.indexOf('function normaliseGoing(g) {');
const end = next.indexOf('\n}', at) + 2;
try {
  const f = new Function(next.slice(at, end) + '\nreturn normaliseGoing;')();
  const want = [
    ['Hurdle: yielding to soft; chase: yielding', 'Hurdle: Soft; Chase: Good to Soft'],
    ['Hurdle: good to soft-soft in places; chase: good', 'Hurdle: Good To Soft-Soft In Places; Chase: Good'],
    ['Chase: good (good to soft in places); hurdle: soft (heavy in places)', 'Chase: Good; Hurdle: Soft'],
    ['Good to firm (good in places)', 'Good To Firm'], ['Yielding', 'Good to Soft'], ['Standard', 'Standard']
  ];
  want.forEach(([a, b]) => { if (f(a) !== b) throw new Error('"' + a + '" came out as "' + f(a) + '"'); });
} catch (e) { stop('The edited going function didn\'t behave (' + e.message + '). Nothing was changed.'); }

const tmp = path.join(dir, '.server.going-check.js');
fs.writeFileSync(tmp, next);
try { cp.execFileSync(process.execPath, ['--check', tmp], { stdio: 'pipe' }); }
catch (e) { try { fs.unlinkSync(tmp); } catch (x) {} stop('The edited server.js wouldn\'t run, so it was NOT saved:\n' + String(e.stderr || e.message)); }
try { fs.unlinkSync(tmp); } catch (x) {}
const backup = serverFile + '.before-going';
fs.copyFileSync(serverFile, backup);
fs.writeFileSync(serverFile, next);
say('✓ server.js updated (the old one is saved as ' + path.basename(backup) + ')');

// Restart, and check it answers
let port = process.env.PORT || '';
try { const l = fs.readFileSync(path.join(dir, '.env'), 'utf8').match(/^\s*PORT\s*=\s*['"]?(\d+)/m); if (!port && l) port = l[1]; } catch (e) {}
port = port || '3001';
let restart = null;
try {
  // The service that runs this folder: there may be others on the droplet
  const units = cp.execSync('systemctl list-units --type=service --all --no-legend --plain 2>/dev/null', { encoding: 'utf8' })
    .split('\n').map((l) => l.trim().split(/\s+/)[0]).filter((u) => /^[\w@.-]+\.service$/.test(u || ''));
  const mine = units.filter((u) => /formintel|proxy|odds/i.test(u)).filter((u) => {
    try { return cp.execSync('systemctl cat ' + u + ' 2>/dev/null', { encoding: 'utf8' }).split(/[\s='"]+/).map((w) => w.replace(/\/+$/, '')).some((w) => w === dir || w === serverFile); } catch (e) { return false; }
  });
  if (mine.length === 1) restart = 'systemctl restart ' + mine[0];
} catch (e) {}
if (!restart) { try { cp.execSync('pm2 jlist', { stdio: 'pipe' }); restart = 'pm2 restart all'; } catch (e) {} }
if (!restart) { say('Now restart the proxy the way you normally do.'); process.exit(0); }

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const alive = () => new Promise((r) => {
  const q = http.get('http://localhost:' + port + '/health', (res) => { res.resume(); r(res.statusCode === 200); });
  q.on('error', () => r(false)); q.setTimeout(4000, () => { q.destroy(); r(false); });
});
(async () => {
  cp.execSync(restart, { stdio: 'pipe' });
  for (let i = 0; i < 15; i++) { await sleep(2000); if (await alive()) { say('✓ Proxy restarted and answering. Split goings are on.'); return; } }
  fs.copyFileSync(backup, serverFile);
  try { cp.execSync(restart, { stdio: 'pipe' }); } catch (e) {}
  stop('The proxy didn\'t answer after the restart, so the old server.js was put back and restarted. Nothing has changed.');
})().catch((e) => {
  fs.copyFileSync(backup, serverFile);
  stop('Restarting failed (' + e.message + '), so the old server.js was put back.');
});
