// Renders the Bula mark SVG to PNG icons with a local headless Edge/Chrome
// (no image libraries needed). Only opens a data: URL; no network.
//
// Usage: node tools/prototype/render_icons.mjs <browser.exe> <svg> <out dir>
// Writes:
//   web/favicon.png (64), web/icons/Icon-192/512 (rounded square),
//   web/icons/Icon-maskable-192/512 (full bleed), android mipmaps
//   ic_launcher.png (48..192, rounded square), preview.png (512).
import { spawn } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

const [browser, svgPath, out] = process.argv.slice(2);
const svg = readFileSync(svgPath, 'utf8');
// Shiny Guangut blue (BulaColors.shine, D-30).
const BG = 'linear-gradient(135deg, #0A4F8F 0%, #0B5FA5 55%, #1AA3E0 100%)';
const PORT = 9334;

// shape: 'round' = rounded square tile, 'bleed' = full square background,
// 'none' = transparent. zoom: how much of the 108 grid the tile shows.
const jobs = [
  ['web/favicon.png', 64, 'round', 0.78],
  ['web/icons/Icon-192.png', 192, 'round', 0.78],
  ['web/icons/Icon-512.png', 512, 'round', 0.78],
  ['web/icons/Icon-maskable-192.png', 192, 'bleed', 1],
  ['web/icons/Icon-maskable-512.png', 512, 'bleed', 1],
  ['android/app/src/main/res/mipmap-mdpi/ic_launcher.png', 48, 'round', 0.78],
  ['android/app/src/main/res/mipmap-hdpi/ic_launcher.png', 72, 'round', 0.78],
  ['android/app/src/main/res/mipmap-xhdpi/ic_launcher.png', 96, 'round', 0.78],
  ['android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png', 144, 'round', 0.78],
  ['android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png', 192, 'round', 0.78],
  ['preview.png', 512, 'round', 0.78],
];

function page(size, shape, zoom) {
  const art = size / zoom;
  const off = (size - art) / 2;
  const radius = shape === 'round' ? size * 0.22 : 0;
  const bg = shape === 'none' ? 'transparent' : BG;
  return `<!doctype html><html><body style="margin:0;background:transparent">
<div style="width:${size}px;height:${size}px;overflow:hidden;position:relative;
background:${bg};border-radius:${radius}px">
<div style="position:absolute;left:${off}px;top:${off}px;width:${art}px;height:${art}px">
${svg.replace('<svg ', '<svg width="100%" height="100%" ')}</div></div></body></html>`;
}

const profile = mkdtempSync(join(tmpdir(), 'bula-icons-'));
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

await send('Emulation.setDefaultBackgroundColorOverride', {
  color: { r: 0, g: 0, b: 0, a: 0 },
});
for (const [file, size, shape, zoom] of jobs) {
  await send('Emulation.setDeviceMetricsOverride', {
    width: size,
    height: size,
    deviceScaleFactor: 1,
    mobile: false,
  });
  const html = page(size, shape, zoom);
  await send('Page.navigate', {
    url: 'data:text/html;base64,' + Buffer.from(html).toString('base64'),
  });
  await sleep(400);
  const r = await send('Page.captureScreenshot', {
    format: 'png',
    clip: { x: 0, y: 0, width: size, height: size, scale: 1 },
  });
  if (!r.result) throw new Error(`${file}: ${JSON.stringify(r.error)}`);
  const dest = join(out, file);
  mkdirSync(dirname(dest), { recursive: true });
  writeFileSync(dest, Buffer.from(r.result.data, 'base64'));
  console.log(`${file} (${size})`);
}
ws.close();
proc.kill();
