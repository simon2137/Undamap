/**
 * measure-harmony.mjs - capture the port's geometry, in the same units as the
 * desktop reference, so the two can be compared number by number.
 *
 * Two sources, both needed:
 *   1. `devecocli ui layout --format json` - the real laid-out tree. Its
 *      `bounds` are PHYSICAL pixels as [left, top, right, bottom] (not
 *      [x, y, w, h]). Divide by the density to get vp.
 *   2. `hdc shell snapshot_display -f <file>.jpeg` - the pixels, for the
 *      visual side-by-side.
 *
 * Units. The port lays out in vp. On the tablet emulator the display is
 * 2880x1920 at density 2.0, so the content area is 1440x917 vp. The desktop
 * reference is 1280x860 CSS px. Those widths differ, so a raw coordinate
 * comparison is only valid for x positions measured from the left edge and for
 * sizes; x positions that depend on the right edge (anything after `Blank()`,
 * anything centred) must be compared as "distance from the right edge".
 *
 * Usage:
 *   node scripts/ui-parity/measure-harmony.mjs
 *   node scripts/ui-parity/measure-harmony.mjs --serial 127.0.0.1:5555 --density 2
 *   node scripts/ui-parity/measure-harmony.mjs --tab 2      # 0..3, click first
 */
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync, copyFileSync } from 'node:fs';
import { resolve } from 'node:path';

const args = process.argv.slice(2);
const argOf = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};

const SERIAL = argOf('serial', '127.0.0.1:5555');
const DENSITY = Number(argOf('density', '2'));
const OUT = resolve(argOf('out', '.cache/ui-parity'));
const TAB = argOf('tab', null);
const DEVECO = process.env.DEVECOCLI || 'devecocli';
const HDC = process.env.HDC || 'C:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe';
const PACKAGE = 'com.hnykda.wifiheatmapper';

/** Tab centre x in vp, from the laid-out header. Physical = vp * density. */
const TAB_X_VP = [251, 346, 452.5, 582];

/**
 * Run a command. `devecocli` is a .cmd shim on Windows, and Node refuses to
 * execFile a .cmd (EINVAL, the CVE-2024-27980 hardening), so anything that is
 * not a real executable goes through the shell instead.
 */
const run = (cmd, argv, options = {}) => {
  const isShim = /\.(cmd|bat)$/i.test(cmd) || !/\.[a-z0-9]+$/i.test(cmd);
  const quote = (s) => (/[\s"]/.test(s) ? `"${s.replace(/"/g, '\\"')}"` : s);
  if (isShim) {
    return execFileSync(`${quote(cmd)} ${argv.map(quote).join(' ')}`, {
      encoding: 'utf8', shell: true, maxBuffer: 64 * 1024 * 1024, ...options,
    });
  }
  return execFileSync(cmd, argv, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024, ...options });
};

const hdc = (argv) => run(HDC, ['-t', SERIAL, ...argv]);

/** The window id changes whenever the app restarts, so always re-query it. */
function windowId() {
  const out = run(DEVECO, ['ui', 'window', 'list', '--device', SERIAL]);
  const line = out.split(/\r?\n/).find((l) => l.includes('wifiheatmapper'));
  if (!line) throw new Error('the app window is not open; start the app first');
  const id = line.trim().split(/\s+/)[0].replace(/\x1b\[[0-9;]*m/g, '');
  return id;
}

/** Convert the raw layout tree into vp, keeping the tree shape. */
function toVp(node) {
  const b = node.bounds || [0, 0, 0, 0];
  const out = {
    type: node.type || '?',
    vp: {
      left: +(b[0] / DENSITY).toFixed(1),
      top: +(b[1] / DENSITY).toFixed(1),
      width: +((b[2] - b[0]) / DENSITY).toFixed(1),
      height: +((b[3] - b[1]) / DENSITY).toFixed(1),
    },
  };
  if (node.text !== undefined) out.text = node.text;
  if (node.clickable) out.clickable = true;
  if (node.scrollable) out.scrollable = true;
  if (node.id) out.id = node.id;
  const kids = node.children || [];
  if (kids.length) out.children = kids.map(toVp);
  return out;
}

/** Every text node, flattened - the easiest thing to diff against the DOM. */
function flattenText(node, acc = []) {
  if (node.text !== undefined) {
    acc.push({ text: node.text, left: node.vp.left, top: node.vp.top, width: node.vp.width, height: node.vp.height, type: node.type });
  }
  for (const c of node.children || []) flattenText(c, acc);
  return acc;
}

mkdirSync(OUT, { recursive: true });

if (TAB !== null) {
  const index = Number(TAB);
  run(DEVECO, ['ui', 'click', '--device', SERIAL, String(Math.round(TAB_X_VP[index] * DENSITY)), String(Math.round(66 * DENSITY))]);
  // the tab crossfade is quick, but the render queue is not: give it room
  execFileSync(process.execPath, ['-e', 'setTimeout(()=>{}, 1800)']);
}

const win = windowId();
const rawLayout = JSON.parse(run(DEVECO, ['ui', 'layout', '--device', SERIAL, '--window', win, '--format', 'json']));
const root = toVp(rawLayout[0]);

const display = JSON.parse(hdc(['shell', `param get const.product.devicetype`]).trim() ? '{}' : '{}');
const deviceType = hdc(['shell', 'param get const.product.devicetype']).trim();
const model = hdc(['shell', 'param get const.product.model']).trim();

const remote = '/data/local/tmp/ui-parity.jpeg';
hdc(['shell', `snapshot_display -f ${remote}`]);
const shot = `${OUT}/harmony-${TAB === null ? 'current' : `tab${TAB}`}.jpeg`;
hdc(['file', 'recv', remote, shot]);

const data = {
  serial: SERIAL,
  device: { type: deviceType, model, density: DENSITY },
  windowId: win,
  /** The app's own content area, excluding the system status bar. */
  contentVp: root.children && root.children[0] ? root.children[0].vp : root.vp,
  tree: root,
  texts: flattenText(root),
  screenshot: shot,
  capturedAt: new Date().toISOString(),
};

const name = TAB === null ? 'harmony-current' : `harmony-tab${TAB}`;
const json = `${OUT}/${name}.json`;
writeFileSync(json, JSON.stringify(data, null, 2), 'utf8');
console.log(`${name}: ${json}`);
console.log(`  window ${win}, content ${data.contentVp.width}x${data.contentVp.height} vp, ${data.texts.length} text nodes`);
