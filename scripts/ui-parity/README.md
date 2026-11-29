# UI parity harness

Tools for proving the port renders the same interface as the desktop app, rather
than judging it by eye. The reasoning, the deviation register and the acceptance
thresholds live in [`docs/ui-parity-plan.md`](../../docs/ui-parity-plan.md); this
file only covers how to run the three scripts.

## Why this is possible at all

The desktop app (WiFi Heatmapper 1.0.0, Tauri) serves its UI over
`http://127.0.0.1:<port>/`. That is the same Next.js page the WebView shows, so
every rectangle and every computed style can be read out of a real browser
instead of measured from a screenshot.

The port is measured from its laid-out tree (`devecocli ui layout --format json`),
which reports physical pixels as `[left, top, right, bottom]`.

## Aligning the viewports

The only fair comparison is at the same layout width:

| side | size | note |
| --- | --- | --- |
| desktop | 1440 × 889 CSS px | the window is resizable; 1280×860 is only its default (`desktop/src-tauri/src/main.rs:552`) |
| tablet emulator | 1440 × 889 vp | 2880×1920 physical at density 2.0, minus the 43 vp status bar |

At 1440 wide the Settings column starts at x=208 on both sides. At 1280 it
starts at 128 on the desktop and 208 on the tablet — that 80 is the viewport,
not a defect. So the canonical viewport is 1440×889 and everything is compared
there.

1 vp and 1 CSS px are both density-independent logical pixels, so the two can be
subtracted directly; differences are written in "vp/px".

## Running

### 1. Desktop reference

Start the installed app, then find the port it picked (it is random, and the
listener is owned by `node`):

```powershell
Get-NetTCPConnection -State Listen |
  Where-Object LocalAddress -eq '127.0.0.1' |
  ForEach-Object {
    $p = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
    if ($p.ProcessName -match 'node|heatmapper') { "$($_.LocalPort) $($p.ProcessName)" }
  }
```

Then capture all four tabs:

```bash
PLAYWRIGHT_CORE=<...>/node_modules/playwright-core \
PLAYWRIGHT_CHROMIUM=<...>/ms-playwright/chromium-1223/chrome-win64/chrome.exe \
node scripts/ui-parity/measure-desktop.mjs --port 14140
```

`PLAYWRIGHT_CORE` is only needed when `playwright-core` is not installed here
(ESM ignores `NODE_PATH`). `PLAYWRIGHT_CHROMIUM` is only needed when the
installed playwright version has no browser of its own — any recent Chrome or
Chromium build works.

Output: `.cache/ui-parity/desktop-<tab>.json` and `.png`.

The script clicks the tab triggers with a real mouse event on purpose: Radix's
`TabsTrigger` ignores a synthetic `element.click()`, and a plain click leaves
every capture on the first tab.

### 2. Port

```bash
DEVECOCLI=<...>/devecocli.cmd node scripts/ui-parity/measure-harmony.mjs --tab 1
```

`--tab 0..3` clicks that tab first. Output: `harmony-tab<N>.json` and `.jpeg`.

Notes:

* the window id changes on every app restart — the script re-queries it;
* screenshots must end in `.jpeg` (`snapshot_display` rejects `.png`);
* `devecocli` is a `.cmd` shim, so it is invoked through the shell (Node refuses
  to `execFile` a `.cmd`).

### 3. Compare

```bash
node scripts/ui-parity/compare.mjs --all --threshold 3 --out .cache/ui-parity/report.md
```

## Reading the report

The compare script is a **screen**, not a verdict. Two known false-positive
classes:

1. Desktop `title=` / `aria-label` values ("Dark theme", "Zoom in (+)",
   "Enlarge") are not rendered text, so the port has no matching node. That is
   correct, not a gap.
2. The two trees split text differently — the web app renders "Survey points"
   and its badge inside one trigger, so `textContent` reads "Survey points18".
   The script normalises digits and punctuation away, but repeated entries (one
   "Rename this point" per survey point) still need to be ignored by hand.

The real gate is the four-level acceptance table in
`docs/ui-parity-plan.md` §4: structure (string set), layout (key containers
within ±2 vp/px), style (font size/weight exactly equal, colour ΔE ≤ 2), and
visual overlay (structure-difference area ≤ 0.5%).

## Known limits

The emulator has no Wi-Fi radio and no OpenGL, so real scans and WebGL
composition must be checked on hardware. Heat-map colour overlays are judged on
layout, not pixels (D6). Font rendering (D1), material (D7) and animation frames
(D3) are registered exceptions, not failures.
