// Review-03 evidence: per-role EN/AM screenshots of the BULA-103 web build.
// Drives a local headless Edge/Chrome over the DevTools protocol with real
// device emulation (headless --window-size cannot go narrower than ~500 px).
// Only talks to 127.0.0.1. Demo build only (uses `as=<staff id>` deep links).
//
// Usage (web build served on 127.0.0.1:8090):
//   node tools/prototype/web_shots.mjs <browser.exe> <out dir>
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [browser, out = 'docs/qa/review03_screens'] = process.argv.slice(2);
const BASE = 'http://127.0.0.1:8090/#';
const PORT = 9333;
mkdirSync(out, { recursive: true });

const PHONE = { width: 390, height: 844, mobile: true };
const TABLET = { width: 1280, height: 800, mobile: false };

const shots = [];
for (const L of ['en', 'am']) {
  shots.push(
    [PHONE, `phone_${L}_02_login`, `/login?lang=${L}`],
    [PHONE, `phone_${L}_03_waiter_abebe`, `/waiter?lang=${L}&as=s-abebe`],
    [PHONE, `phone_${L}_05_kitchen_tigist`, `/kitchen?lang=${L}&as=s-tigist`],
    [PHONE, `phone_${L}_06_cashier_meron`, `/cashier?lang=${L}&as=s-meron`],
    [PHONE, `phone_${L}_07_tips_abebe`, `/tips?lang=${L}&as=s-abebe`],
    [PHONE, `phone_${L}_09_owner_selam`, `/owner?lang=${L}&as=s-selam`],
    [PHONE, `phone_${L}_D1_waiter_to_cashier_denied`, `/cashier?lang=${L}&as=s-abebe`],
    [PHONE, `phone_${L}_D2_kitchen_to_owner_denied`, `/owner?lang=${L}&as=s-tigist`],
    [PHONE, `phone_${L}_D3_cashier_to_admin_denied`, `/admin?lang=${L}&as=s-meron`],
    [PHONE, `phone_${L}_D4_signed_out_kitchen`, `/kitchen?lang=${L}`],
    [TABLET, `tablet_${L}_05_kitchen_tigist`, `/kitchen?lang=${L}&as=s-tigist`],
    [TABLET, `tablet_${L}_06_cashier_meron`, `/cashier?lang=${L}&as=s-meron`],
    [TABLET, `tablet_${L}_09_owner_selam`, `/owner?lang=${L}&as=s-selam`],
    ...['rolesNav', 'devicesNav', 'backupNav', 'settings'].map((s) => [
      TABLET,
      `tablet_${L}_11_admin_${s}`,
      `/admin?lang=${L}&as=s-selam&section=${s}`,
    ]),
  );
}
shots.push([PHONE, 'phone_en_01_onboarding', '/onboarding']);

const profile = mkdtempSync(join(tmpdir(), 'bula-shots-'));
const proc = spawn(browser, [
  '--headless=new',
  `--remote-debugging-port=${PORT}`,
  '--remote-debugging-address=127.0.0.1',
  `--user-data-dir=${profile}`,
  '--no-first-run',
  'about:blank',
]);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let target;
for (let i = 0; i < 50 && !target; i++) {
  await sleep(300);
  try {
    const list = await (await fetch(`http://127.0.0.1:${PORT}/json`)).json();
    target = list.find((t) => t.type === 'page');
  } catch {}
}
if (!target) throw new Error('browser did not start');

const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((r) => ws.addEventListener('open', r, { once: true }));
let id = 0;
const pending = new Map();
ws.addEventListener('message', (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) {
    pending.get(m.id)(m);
    pending.delete(m.id);
  }
});
const send = (method, params = {}) =>
  new Promise((r) => {
    const i = ++id;
    pending.set(i, r);
    ws.send(JSON.stringify({ id: i, method, params }));
  });

for (const [dev, name, route] of shots) {
  await send('Emulation.setDeviceMetricsOverride', {
    width: dev.width,
    height: dev.height,
    deviceScaleFactor: 2,
    mobile: dev.mobile,
  });
  // Fresh app start per shot: the route carries language and demo user.
  await send('Page.navigate', { url: 'about:blank' });
  await sleep(300);
  await send('Page.navigate', { url: BASE + route });
  await sleep(6000);
  const r = await send('Page.captureScreenshot', { format: 'png' });
  if (!r.result) throw new Error(`${name}: ${JSON.stringify(r.error)}`);
  writeFileSync(join(out, `${name}.png`), Buffer.from(r.result.data, 'base64'));
  console.log(`${name} <- ${route}`);
}
ws.close();
proc.kill();
