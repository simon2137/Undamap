/**
 * compare.mjs - diff the desktop reference against the port, text by text.
 *
 * The two apps lay out at different widths (1280x860 CSS px on the desktop,
 * 1440x917 vp on the tablet), so nothing is compared as an absolute x unless
 * it is measured from the left edge. Each row reports:
 *   dxLeft   - difference in distance from the left content edge
 *   dxRight  - difference in distance from the right content edge
 *   dW, dH   - size differences
 * and picks the smaller of the two x deltas as `dx`, because a block that is
 * pinned to the right of a wider viewport legitimately moves left.
 *
 * Text is matched in document order after normalising whitespace, which is
 * good enough because the port copies the upstream strings verbatim. A row
 * with `missing: 'harmony'` is a string the port does not render at all - the
 * most serious kind of structural gap.
 *
 * Usage:
 *   node scripts/ui-parity/compare.mjs --tab heat-maps
 *   node scripts/ui-parity/compare.mjs --all
 *   node scripts/ui-parity/compare.mjs --all --threshold 2 --out report.md
 */
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { resolve } from 'node:path';

const args = process.argv.slice(2);
const argOf = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};
const has = (name) => args.includes(`--${name}`);

const DIR = resolve(argOf('dir', '.cache/ui-parity'));
const THRESHOLD = Number(argOf('threshold', '2'));
const OUT = argOf('out', null);
const ALL = has('all');
const TAB = argOf('tab', 'floor-plan');
/** Height of the system status bar, in vp, above the app's content box. */
const STATUSBAR = Number(argOf('statusbar', '43'));

const TABS = ['floor-plan', 'heat-maps', 'survey-points', 'settings'];

const norm = (s) => (s || '').replace(/\s+/g, ' ').replace(/[\u202f\u00a0]/g, ' ').trim();

/**
 * Matching key. The two trees do not always split text the same way: the web
 * app renders "Survey points" and its badge inside one trigger, so textContent
 * comes out as "Survey points18", while ArkUI exposes two Text nodes. Dropping
 * digits, punctuation and case makes those two forms compare equal without
 * hiding a real string change.
 */
const key = (s) => norm(s).toLowerCase().replace(/[0-9]+/g, '').replace(/[^a-z ]/g, '').replace(/\s+/g, ' ').trim();

/** The desktop side: text nodes are h1..h4, label, button, and stray text. */
function desktopTexts(metrics) {
  const rows = [];
  const push = (text, rect, kind) => {
    const t = norm(text);
    if (!t || !rect) return;
    rows.push({ text: t, left: rect[0], top: rect[1], width: rect[2], height: rect[3], kind });
  };
  for (const h of metrics.headings) push(h.text, h.rect, h.tag.toLowerCase());
  for (const l of metrics.labels) push(l.text, l.rect, 'label');
  for (const b of metrics.buttons) push(b.text, b.rect, 'button');
  for (const t of metrics.tabs) push(t.text, t.rect, 'tab');
  if (metrics.brand) push('Wi-Fi Heatmapper', metrics.brand.textRect, 'brand');
  // headings/labels/buttons overlap; keep the first occurrence of each (text, top) pair
  const seen = new Set();
  return rows.filter((r) => {
    const key = `${r.text}@${Math.round(r.top)}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  }).sort((a, b) => a.top - b.top || a.left - b.left);
}

function compare(desktop, harmony) {
  const dRows = desktopTexts(desktop);
  // Text height in the layout dump is the LINE BOX of the innermost Text node,
  // while the DOM rect of a button/label is the whole clickable box. Comparing
  // those two directly would report a false gap on every row, so height and
  // width are only reported for headings (where both sides are the text box).
  const hRows = harmony.texts.map((t) => ({
    text: norm(t.text), left: t.left, top: t.top - STATUSBAR, width: t.width, height: t.height, type: t.type,
  }));
  const hPool = hRows.slice();
  const dLeft = desktop.aside ? desktop.aside.rect[0] : (desktop.headings[0] ? desktop.headings[0].rect[0] : 24);
  const dRight = desktop.viewport.width - dLeft;
  // the port's content box starts at the same 24 vp inset
  const hLeft = 24;
  const hRight = harmony.contentVp.width - hLeft;

  const out = [];
  for (const d of dRows) {
    const dk = key(d.text);
    const idx = hPool.findIndex((h) => key(h.text) === dk);
    if (idx < 0) {
      out.push({ text: d.text, kind: d.kind, missing: 'harmony', desktop: d });
      continue;
    }
    const h = hPool.splice(idx, 1)[0];
    const dxLeft = +(h.left - hLeft - (d.left - dLeft)).toFixed(1);
    const dxRight = +((hRight - (h.left + h.width)) - (dRight - (d.left + d.width))).toFixed(1);
    const dx = Math.abs(dxLeft) <= Math.abs(dxRight) ? dxLeft : dxRight;
    const isHeading = d.kind === 'h1' || d.kind === 'h2' || d.kind === 'h3' || d.kind === 'h4';
    const dW = isHeading ? +(h.width - d.width).toFixed(1) : null;
    const dH = isHeading ? +(h.height - d.height).toFixed(1) : null;
    const dyTop = +(h.top - d.top).toFixed(1);
    out.push({ text: d.text, kind: d.kind, dx, dxLeft, dxRight, dW, dH, dyTop, desktop: d, harmony: h });
  }
  // anything left in the pool is rendered by the port but not by the desktop
  for (const h of hPool) out.push({ text: h.text, missing: 'desktop', harmony: h });
  return { rows: out, dLeft, hLeft, dRight, hRight };
}

function toMarkdown(tab, result) {
  const lines = [];
  const rows = result.rows;
  const bad = rows.filter((r) => r.missing || Math.abs(r.dx) > THRESHOLD || Math.abs(r.dW) > THRESHOLD || Math.abs(r.dH) > THRESHOLD || Math.abs(r.dyTop) > THRESHOLD);
  lines.push(`### ${tab}`);
  lines.push('');
  lines.push(`compared ${rows.length} strings, ${bad.length} outside ±${THRESHOLD} vp/px`);
  lines.push('');
  if (bad.length === 0) return lines.join('\n');
  lines.push('| text | dx | dW | dH | dyTop | note |');
  lines.push('| --- | --- | --- | --- | --- | --- |');
  for (const r of bad) {
    const t = r.text.length > 46 ? `${r.text.slice(0, 45)}…` : r.text;
    const note = r.missing === 'harmony' ? '**not rendered by the port**' : r.missing === 'desktop' ? 'port-only' : '';
    lines.push(`| ${t.replace(/\|/g, '\\|')} | ${r.dx ?? '-'} | ${r.dW ?? '-'} | ${r.dH ?? '-'} | ${r.dyTop ?? '-'} | ${note} |`);
  }
  return lines.join('\n');
}

const tabs = ALL ? TABS : [TAB];
const sections = [];
let totalBad = 0;
let viewportLine = '';
for (const tab of tabs) {
  const dp = resolve(DIR, `desktop-${tab}.json`);
  const hp = resolve(DIR, `harmony-tab${TABS.indexOf(tab)}.json`);
  if (!existsSync(dp) || !existsSync(hp)) {
    sections.push(`### ${tab}\n\nmissing ${!existsSync(dp) ? dp : hp} - run the two measure scripts first\n`);
    continue;
  }
  const desktop = JSON.parse(readFileSync(dp, 'utf8'));
  const harmony = JSON.parse(readFileSync(hp, 'utf8'));
  if (!viewportLine) {
    const dv = desktop.viewport;
    const hv = harmony.contentVp;
    viewportLine = `desktop ${dv.width}x${dv.height} CSS px (dpr ${dv.dpr}) vs port ${hv.width}x${hv.height} vp`;
    if (dv.width !== hv.width) {
      viewportLine += ` — **widths differ, x positions are not directly comparable**`;
    }
  }
  const result = compare(desktop, harmony);
  totalBad += result.rows.filter((r) => r.missing || Math.abs(r.dx) > THRESHOLD || Math.abs(r.dW) > THRESHOLD || Math.abs(r.dH) > THRESHOLD).length;
  sections.push(toMarkdown(tab, result));
}

const report = [`# UI parity report`, '', `${viewportLine} · threshold ±${THRESHOLD}`, '', ...sections].join('\n\n');
if (OUT) {
  writeFileSync(resolve(OUT), report, 'utf8');
  console.log(`report: ${resolve(OUT)}`);
} else {
  console.log(report);
}
console.log(`\n${totalBad} rows outside threshold across ${tabs.length} tab(s)`);
