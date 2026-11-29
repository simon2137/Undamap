/**
 * measure-desktop.mjs - capture the reference geometry of the desktop app.
 *
 * The desktop app (WiFi Heatmapper 1.0.0, Tauri) serves its Next.js UI over
 * http://127.0.0.1:<random port>/ and opens a 1280x860 CSS-pixel window
 * (desktop/src-tauri/src/main.rs: inner_size(1280.0, 860.0), no scale factor
 * on a 96 DPI display). That is the only honest baseline for the port: the
 * same DOM, the same stylesheet, measured rather than eyeballed.
 *
 * Usage:
 *   node scripts/ui-parity/measure-desktop.mjs --port 14140
 *   node scripts/ui-parity/measure-desktop.mjs --port 14140 --out .cache/ui-parity
 *
 * Finding the port: the app picks a free one at start-up. It shows up as a
 * loopback listener owned by node, e.g.
 *   Get-NetTCPConnection -State Listen |
 *     Where-Object LocalAddress -eq '127.0.0.1'   # then match OwningProcess
 * or read the log in %LOCALAPPDATA%\com.github.hnykda.wifiheatmapper\logs.
 *
 * Requires playwright-core. Point PLAYWRIGHT_CHROMIUM at a chrome.exe when the
 * installed playwright version has no browser of its own:
 *   PLAYWRIGHT_CHROMIUM=C:\...\ms-playwright\chromium-1223\chrome-win64\chrome.exe
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';

/**
 * playwright-core has to be importable. Either install it next to this script
 * (`npm i playwright-core`), or point PLAYWRIGHT_CORE at an existing
 * node_modules/playwright-core directory. ESM ignores NODE_PATH, hence the
 * explicit fallback.
 */
async function loadPlaywright() {
  try {
    return await import('playwright-core');
  } catch (err) {
    const dir = process.env.PLAYWRIGHT_CORE;
    if (!dir) {
      throw new Error(
        'playwright-core not found. Run `npm i playwright-core` in scripts/ui-parity, ' +
          'or set PLAYWRIGHT_CORE to a node_modules/playwright-core directory.',
      );
    }
    const entry = pathToFileURL(resolve(dir, 'index.js')).href;
    const mod = await import(entry);
    // playwright-core is CommonJS: the named exports only appear on `default`.
    return mod.chromium ? mod : mod.default;
  }
}

const { chromium } = await loadPlaywright();

const args = process.argv.slice(2);
const argOf = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};

const PORT = argOf('port', '14140');

/** The window the desktop app opens by default (main.rs: inner_size(1280, 860)). */
const DEFAULT_VIEWPORT = { width: 1280, height: 860 };

/**
 * The comparison viewport. The desktop UI is a resizable web page whose content
 * column is capped at max-w-[1440px]; the tablet's content area is 1440x889 vp.
 * Measuring the desktop at 1440x889 therefore removes the viewport width from
 * the diff entirely - anything that still differs is a real port bug, not a
 * consequence of a narrower window. Verified: at 1440 wide the Settings column
 * starts at x=208 on both sides, at 1280 it starts at 128 on the desktop only.
 */
const CANONICAL_VIEWPORT = { width: 1440, height: 889 };

const VIEWPORT = {
  width: Number(argOf('width', String(CANONICAL_VIEWPORT.width))),
  height: Number(argOf('height', String(CANONICAL_VIEWPORT.height))),
};
const OUT = resolve(argOf('out', '.cache/ui-parity'));
const BASE = `http://127.0.0.1:${PORT}/`;

/** Tab label -> x centre in the header, for a real mouse click (Radix ignores
 *  synthetic .click() on the trigger because it wants pointer events). */
const TABS = [
  ['floor-plan', 258.6],
  ['heat-maps', 356.4],
  ['survey-points', 482.1],
  ['settings', 598.9],
];

const launchOptions = { headless: true, args: ['--force-device-scale-factor=1'] };
if (process.env.PLAYWRIGHT_CHROMIUM) launchOptions.executablePath = process.env.PLAYWRIGHT_CHROMIUM;

/** Everything the comparison needs, in one evaluate. Values are CSS pixels. */
const PROBE = () => {
  const R = (e) => {
    if (!e) return null;
    const r = e.getBoundingClientRect();
    return [+r.x.toFixed(1), +r.y.toFixed(1), +r.width.toFixed(1), +r.height.toFixed(1)];
  };
  const S = (e) => {
    if (!e) return null;
    const c = getComputedStyle(e);
    return {
      fontSize: c.fontSize,
      fontWeight: c.fontWeight,
      lineHeight: c.lineHeight,
      padding: c.padding,
      margin: c.margin,
      gap: c.gap,
      radius: c.borderRadius,
      borderWidth: c.borderTopWidth,
      borderColor: c.borderTopColor,
      color: c.color,
      background: c.backgroundColor,
      boxShadow: c.boxShadow,
      fontFamily: c.fontFamily,
    };
  };
  const textOf = (e) => (e ? (e.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 80) : null);

  const header = document.querySelector('header');
  const brand = header && header.querySelector('a');
  const brandSvg = brand && brand.querySelector('svg');
  const activeTab = [...document.querySelectorAll('[role="tab"]')]
    .find((e) => e.getAttribute('data-state') === 'active');
  let tabRule = null;
  if (activeTab) {
    const c = getComputedStyle(activeTab, '::after');
    tabRule = { width: c.width, height: c.height, left: c.left, right: c.right, bottom: c.bottom, background: c.backgroundColor };
  }

  const tabs = [...document.querySelectorAll('[role="tab"]')].map((e) => ({
    text: textOf(e),
    rect: R(e),
    style: S(e),
    badge: R(e.querySelector('span[class*="rounded"],div[class*="rounded"]')),
  }));

  const headerIcons = [...document.querySelectorAll('header button, header a[title]')]
    .filter((e) => !e.getAttribute('role'))
    .map((e) => ({ label: e.title || e.getAttribute('aria-label') || textOf(e), rect: R(e), style: S(e) }));

  const headings = [...document.querySelectorAll('h1,h2,h3,h4')]
    .map((e) => ({ tag: e.tagName, text: textOf(e), rect: R(e), style: S(e) }));

  const labels = [...document.querySelectorAll('label')]
    .map((e) => ({ text: textOf(e), rect: R(e), style: S(e) }));

  const switches = [...document.querySelectorAll('[role="switch"]')]
    .map((e) => ({ on: e.getAttribute('aria-checked'), rect: R(e), style: S(e) }));

  const buttons = [...document.querySelectorAll('button')]
    .map((e) => ({ text: e.title || textOf(e), rect: R(e), style: S(e) }));

  const fields = [...document.querySelectorAll('input,select,textarea')]
    .map((e) => ({ kind: e.type || e.tagName, rect: R(e), style: S(e) }));

  const images = [...document.querySelectorAll('img')]
    .map((e) => ({ rect: R(e), natural: [e.naturalWidth, e.naturalHeight], style: S(e) }));

  const figures = [...document.querySelectorAll('figure')]
    .map((e) => ({ rect: R(e), style: S(e) }));

  const aside = document.querySelector('aside');

  return {
    viewport: { width: innerWidth, height: innerHeight, dpr: devicePixelRatio },
    body: { fontFamily: getComputedStyle(document.body).fontFamily, background: getComputedStyle(document.body).backgroundColor, color: getComputedStyle(document.body).color, scrollHeight: document.body.scrollHeight },
    html: { className: document.documentElement.className, fontSize: getComputedStyle(document.documentElement).fontSize },
    header: { rect: R(header), style: S(header) },
    brand: { rect: R(brand), style: S(brand), textRect: R(brand && (brand.querySelector('span') || brand)), svg: brandSvg ? { rect: R(brandSvg), viewBox: brandSvg.getAttribute('viewBox'), markup: brandSvg.innerHTML.replace(/\s+/g, ' ').trim() } : null },
    activeTab: activeTab ? { text: textOf(activeTab), rect: R(activeTab), rule: tabRule, className: String(activeTab.className).slice(0, 220) } : null,
    tabs,
    headerIcons,
    headings,
    labels,
    switches,
    buttons,
    fields,
    images,
    figures,
    aside: aside ? { rect: R(aside), style: S(aside) } : null,
  };
};

mkdirSync(OUT, { recursive: true });

const browser = await chromium.launch(launchOptions);
const page = await browser.newPage({ viewport: VIEWPORT, deviceScaleFactor: 1 });
await page.goto(BASE, { waitUntil: 'networkidle', timeout: 60000 });
await page.waitForTimeout(2000);

const index = { base: BASE, viewport: VIEWPORT, tabs: {}, capturedAt: new Date().toISOString() };

for (const [tag, x] of TABS) {
  await page.mouse.click(x, 28);
  await page.waitForTimeout(1400);
  const data = await page.evaluate(PROBE);
  const shot = `${OUT}/desktop-${tag}.png`;
  await page.screenshot({ path: shot, fullPage: true });
  const json = `${OUT}/desktop-${tag}.json`;
  writeFileSync(json, JSON.stringify(data, null, 2), 'utf8');
  index.tabs[tag] = { screenshot: shot, metrics: json, heading: (data.headings[0] || {}).text || null, scrollHeight: data.body.scrollHeight };
  console.log(`${tag}: ${json}`);
}

writeFileSync(`${OUT}/desktop-index.json`, JSON.stringify(index, null, 2), 'utf8');
console.log(`index: ${resolve(OUT, 'desktop-index.json')}`);
await browser.close();
