# FLOOR PLAN tab — implementation-ready specification (ArkTS port)

Source of truth: `D:\dsh\wifi-heatmapper\reference\upstream` (Next.js 16 / React 19 / Tailwind 4).
Every string below is quoted **verbatim** (including sentence case, hyphens and the
`…`/`—` characters used). All file paths below are relative to that upstream root — e.g.
`src/components/Floorplan.tsx:58` means
`D:\dsh\wifi-heatmapper\reference\upstream\src\components\Floorplan.tsx` line 58.
Nothing under `reference/upstream` was modified (the repo moved there from
`D:\dsh\wifi-heatmapper\git-upstream` mid-task; line numbers are unchanged).

Legend for this document:

* **BASE** = behaviour that the ArkTS app must reproduce exactly.
* **GEOM** = a pixel/geometry constant that must be reproduced exactly.
* **SERVER** = a string or behaviour that lives on the Node server today; if the port keeps
  no server, the port must still produce the *same* strings and the same state sequence
  from whatever layer replaces it.
* **UNVERIFIED** = the source does not settle it; do not guess, see §16.

Tailwind → px used throughout (root font-size is 16px, `src/app/globals.css:236`;
`--radius = 0.5rem`, `globals.css:163`, so `rounded-md` = 6px, `rounded-lg`/`--radius` = 8px,
`rounded-sm` = 4px): 1 unit = 4px. `gap-0.5` 2, `gap-1` 4, `gap-1.5` 6, `gap-2` 8,
`gap-3` 12, `gap-x-4` 16, `p-0.5` 2, `p-1` 4, `p-3` 12, `p-4` 16, `p-5` 20, `px-2` 8,
`px-3` 12, `px-3.5` 14, `px-4` 16, `py-1.5` 6, `py-2` 8, `py-3` 12, `h-2.5` 10, `h-3` 12,
`h-3.5` 14, `h-4` 16, `h-5` 20, `h-6` 24, `h-7` 28, `h-8` 32, `h-9` 36, `h-11`/`w-11` 44,
`w-3.5` 14, `w-7` 28, `w-72` 288, `min-h-16` 64, `min-w-11` 44, `top-6` 24,
`right-2/top-2` 8, `bottom-4/right-4` 16, `text-xs` 12, `text-sm` 14, `text-lg` 18,
`border-2` 2px, `aspect-2/1` = aspect-ratio 2/1.

Tokens (`globals.css:130-173` light, `175-214` dark): `--brand: 252 56% 57%`,
`--brand-soft: 252 60% 95%`, `--foreground: 222 20% 12%`, `--muted-foreground: 220 10% 36%`,
`--border: 220 13% 88%`, `--input: 220 13% 84%`, `--popover: 0 0% 100%`,
`--accent: 220 14% 93%`, `--success: 152 60% 36%`, `--warning: 38 92% 45%`,
`--destructive: 0 72% 51%`, `--plate: 220 14% 99%`, `--plate-dot: 220 13% 82%`,
`--ap-chip-bg: 32% 92%`, `--ap-chip-fg: 30% 30%`, `--ap-chip-border: 25% 82%`.
`shadow-float` = `0 1px 2px hsl(222 20% 12% / 0.06), 0 8px 24px -8px hsl(222 20% 12% / 0.18)`
(`globals.css:65-66`).

---

## 1. What the tab is made of (component + state map)

| Concern | File |
| --- | --- |
| Tab body, canvas painting, hit testing, click→measure, AP placement/drag, popup anchoring | `src/components/Floorplan.tsx` (797 lines) |
| Frame, focus/ARIA, zoom control cluster | `src/components/ZoomPanViewport.tsx` (123) |
| Zoom/pan state, gestures, keyboard | `src/hooks/useZoomPan.ts` (308) |
| Pure zoom/pan math | `src/lib/zoom-pan.ts` (150) |
| Measurement job following (start/cancel/dismiss/phases) | `src/hooks/useMeasurement.ts` (320) |
| Measurement progress panel (bottom-right) | `src/components/MeasurementPanel.tsx` (233) |
| Point details popup | `src/components/PopupDetails.tsx` (171) |
| Point name (inline rename) | `src/components/PointLabel.tsx` (86) |
| AP details popup | `src/components/AccessPointDetails.tsx` (114) |
| AP marker drawing + defaults + limits | `src/lib/access-points.ts` (144) |
| AP name↔MAC mapping list (Settings tab, not Floor plan) | `src/components/ApMapping.tsx` (123) |
| AP chip (point popup) | `src/components/ApChip.tsx` (29) |
| Floor-plan chooser / upload (survey bar, above every tab) | `src/components/MediaDropdown.tsx` (244) |
| Survey bar around the chooser | `src/components/layout/SurveyBar.tsx` (194) |
| Tab shell, hash routing, header | `src/components/layout/AppShell.tsx` (153) |
| macOS-only Location banner | `src/components/MacosHelperNotice.tsx:106-146` |
| Client survey state, optimistic updates, debounce | `src/components/GlobalSettings.tsx` (450) |
| Measurement events (SSE) | `src/lib/measurement-events.ts`, `src/lib/measurement-job.ts`, `src/lib/iperfRunner.ts` |
| Upload API (types, duplicate names, listing) | `src/app/api/media/route.ts`, `src/app/api/media/[name]/route.ts`, `src/lib/server-paths.ts` |

Data the tab reads: `settings.floorplanImageName`, `settings.floorplanImagePath`
(`/api/media/<encoded name>` via `src/lib/media-url.ts:2-4`), `settings.dimensions`,
`settings.surveyPoints`, `settings.accessPoints`, `settings.gradient`, `settings.measureSpeed`,
`settings.iperfServerAdrs`, `settings.testDuration`, `settings.udpTests`,
`settings.iperfCommands`, `settings.sudoerPassword` (never persisted).

Tab identity: the tab id is `floorplan`, label **"Floor plan"**, and the active tab lives in
`window.location.hash` (`AppShell.tsx:21-26`, `32-53`). The Floor plan tab is the default
(`AppShell.tsx:56`) and `<a href="#floorplan">` on the brand mark returns to it
(`AppShell.tsx:68-71`).

---

## 2. Full tab layout

Root of the tab body (`Floorplan.tsx:583-584`):

```
<div class="space-y-4">      /* 16px vertical rhythm between the 4 blocks */
```

Block order, top to bottom:

1. **Header row** (title + description + toolbar buttons) — `Floorplan.tsx:585-623`
2. **macOS Location banner** (macOS only, conditional) — `Floorplan.tsx:625-632`
3. **Image-load error alert** (conditional) — `Floorplan.tsx:634-641`
4. **The "plate"** that holds the plan, the hints and the zoom/pan viewport —
   `Floorplan.tsx:643-720`
5. **Measurement panel** — `Floorplan.tsx:722-734`; `position: fixed`, so it does not occupy
   layout space.

Above the tab body, *outside* this component, the **survey bar** (§3) always shows the floor
plan chooser.

### 2.1 Header row

`Floorplan.tsx:585-592`:

```
<div class="flex flex-wrap items-end justify-between gap-3">   /* wrap, items end-aligned, 12px gap */
  <div>
    <h1 class="text-lg font-semibold">Floor plan</h1>          /* 18px, 600 weight */
    <p class="text-sm text-muted-foreground">                  /* 14px, muted */
      Stand where you want to measure, then click that spot on the plan.
      Click a dot to see its details. Drag to move around a zoomed plan.
    </p>
  </div>
  <div class="flex flex-wrap items-center gap-2">               /* toolbar, 8px gaps */
```

**BASE** — the description is exactly (single paragraph, rendered with normal line wrapping):

> Stand where you want to measure, then click that spot on the plan. Click a dot to see its details. Drag to move around a zoomed plan.

### 2.2 Toolbar buttons (verbatim copy, icons, states)

Both buttons are `Button size="sm"` (`src/components/ui/button.tsx:25`): height 32px,
`rounded-md` (6px), `px-3` (12px), font-size 12px, `gap-2` (8px) between icon and label;
`[&_svg]:shrink-0`.

**(a) "Add sample points" — mock mode only** (`Floorplan.tsx:594-606`)

* Condition: `status?.mockMode` (from `GET /api/status`, `src/hooks/useAppStatus.ts`).
  There is also a **"Mock data"** badge in the app header with `title`
  `WIFI_HEATMAPPER_MOCK is set: measurements are synthetic` (`AppShell.tsx:105-114`).
* variant `outline`, size `sm`; icon `FlaskConical` at `h-3.5 w-3.5` (14px).
* label **"Add sample points"**
* `title` (hover tooltip) **"Mock mode only: fills the plan with synthetic points"**
* `disabled={!image || measuring}` — disabled with no image loaded, and while a measurement
  is running.
* `data-testid="add-sample-points"`.
* Click → `addSamplePoints()` (`Floorplan.tsx:509-555`): a 6×4 = 24-point grid over
  `settings.dimensions`, router at `(0.28 W, 0.32 H)`, `maxD = hypot(W,H) * 0.7`,
  x = `round(W * (0.1 + 0.8*c/(cols-1)))`, y = `round(H * (0.12 + 0.76*r/(rows-1)))`,
  strength = `round(clamp(100 - d*95 + ((r*7 + c*13) % 9) - 4, 12, 100))`, fixed
  `ssid: "Demo Network"`, `bssid: "9e05d696e830"`, `noise: -90 - ((r*5 + c*3) % 6)`,
  `channel: 44`, `band: 5`, TCP-only iperf `round(900e6*q*q)` / `round(700e6*q*q)` where
  `q = strength/100`. Each point is added through `surveyPointActions.add`.

**(b) "Add access point" / "Cancel"** (`Floorplan.tsx:607-621`)

* variant `secondary` while placing, otherwise `outline`; size `sm`.
* icon `Router` at `h-3.5 w-3.5` (14px).
* label: **"Add access point"**, or **"Cancel"** while placing.
* `aria-pressed={placing}`, `data-testid="add-access-point"`.
* `title` **"Mark where a router or access point is. It does not change the heat maps."**
* `disabled={!image}` — **only** disabled without an image. It stays enabled during a
  measurement (see the §5 gotcha).
* Click: `select(null)` then `setPlacingOn(placing ? null : path)` — the chooser targets the
  *current image path*, so switching floor plans cancels placing (`Floorplan.tsx:181-182`).

### 2.3 macOS Location banner (macOS-only, port-relevant only as "must not exist")

`Floorplan.tsx:625-632` renders `<LocationBanner>` only when
`macHelper.helper` exists, i.e. `status.platform === "darwin" && !status.mockMode &&
!!status.macosHelper` (`Floorplan.tsx:153-158`) and the hook returned a helper.
`LocationBanner` (`MacosHelperNotice.tsx:106-146`) returns `null` unless
`helper.available && !helper.locationAuthorized`.

Copy if it renders (`MacosHelperNotice.tsx:128-133`):

> To record the network name and access point of each spot, allow Location access for WiFi Heatmapper Helper. Your location itself is not used.

plus, while asking, `" Answer the macOS dialog; it can open behind this window."`; plus the
error in `text-destructive`; button label **"Open Location settings"** when blocked
(`locationStatus` is `denied`/`restricted`, or `locationServicesEnabled === false`), else
**"Allow Location access"**; `disabled={asking}`; `data-testid="floorplan-location"` /
`floorplan-location-allow`. Container: `rounded-md border border-brand/30 bg-brand-soft/60
px-4 py-3 text-sm`, `MapPin` 16px brand-coloured.

**BASE** — this whole block is macOS/`wdutil`-specific; a HarmonyOS port must **not** render
it. Record it only so the absence is deliberate, and so no HarmonyOS equivalent is invented
(§16).

### 2.4 Image-load error alert

`Floorplan.tsx:634-641`: `role="alert"`, `rounded-md border border-destructive/40
bg-destructive/10 px-4 py-3 text-sm text-destructive`.

Message (`Floorplan.tsx:229-235`), with the survey's floor-plan file name interpolated:

> The floor plan "<name>" could not be loaded. Pick another one at the top of the page.

**BASE** — quoted exactly, including the double quotes around the name and the period.

### 2.5 The plate

`Floorplan.tsx:643`:

```
<div class="survey-plate relative rounded-lg border p-3 sm:p-5">
```

* `survey-plate` (`globals.css:89-94`): `background-color: hsl(var(--plate))` plus a dotted
  grid `radial-gradient(hsl(var(--plate-dot)) 1px, transparent 1px)` with
  `background-size: 16px 16px`. GEOM: 1px dots on a 16×16px grid.
* `rounded-lg` 8px, 1px border, padding 12px (≥640px viewport: 20px), `position: relative`
  (anchor for the hints).

Inside, in order:

1. `{image && placing && <PlacingHint />}` — §10.
2. `{image && !measuring && !placing && <NextStepHint points={points.length} />}` — §10.
3. `{!image && !imageError && <div class="flex aspect-2/1 items-center justify-center text-sm
   text-muted-foreground">{loading ? "Loading survey" : "Loading floor plan"}</div>}` —
   a 2:1 box (aspect-ratio 2/1), centred 14px text, muted. **BASE**: the two strings are
   **"Loading survey"** (while `loading` from `useSettings`) and **"Loading floor plan"**.
4. `<ZoomPanViewport …/>` — §2.6.

### 2.6 Viewport and canvas

`ZoomPanViewport.tsx:32-66`. Structure:

```
<div ref=setOuter class="w-full">                                  /* measures available width */
  <div class="relative mx-auto" style="width:{frame.width}px"      /* hidden when !ready */
       + "hidden" when !ready>
    <div ref=setFrame role="group" tabindex=0
         aria-roledescription="zoomable image"
         aria-label="Floor plan. Plus and minus zoom, 0 fits, arrow keys pan."
         class="relative touch-none select-none overflow-hidden
                focus-visible:ring-2 focus-visible:ring-ring
                rounded-md bg-white shadow-xs"
         style="width:{frame.width}px; height:{frame.height}px">
      {children}                    /* the <canvas> */
    </div>
    {overlay}                       /* the details popup, unclipped */
    <ZoomControls/>                 /* top-right cluster */
  </div>
</div>
```

GEOM / BASE:

* the frame's width/height are `frameSize()` (§6.3) in whole CSS px; the wrapper is centred
  horizontally (`mx-auto`) inside a full-width outer div.
* `overflow-hidden` clips the canvas to the frame; `touch-none` disables native
  scrolling/zoom gestures inside the frame; `select-none` prevents text selection.
* the frame is focusable (`tabIndex 0`) and shows a 2px ring
  (`focus-visible:ring-2 ring-ring`, ring = `252 56% 57%`).
* `roundrounded-md` = 6px, `bg-white` (#fff), `shadow-xs`.
* ARIA label is `label + ". Plus and minus zoom, 0 fits, arrow keys pan."` where `label` is
  **"Floor plan"** here (`Floorplan.tsx:657`). `data-testid="floorplan-viewport"`,
  `data-zoom={zoom.toFixed(3)}`, `data-center="{cx.toFixed(1)},{cy.toFixed(1)}"`.

**The canvas** (`Floorplan.tsx:685-710`):

* element: `<canvas>` with `class="absolute inset-0 block h-full w-full"`, `hidden` when
  there is no image (`!image && "hidden"`); `data-testid="floorplan-canvas"`,
  `data-placing="true"` while placing (else the attribute is absent).
* handlers: `onClick`, `onMouseMove`, `onPointerDown`, `onPointerMove`, `onPointerUp`,
  `onPointerCancel` (see §5/§7/§9).
* cursor classes (priority order, `Floorplan.tsx:695-709`):
  1. `cursor-grabbing` while `zp.dragging || apDrag?.at`
  2. `cursor-crosshair` while `placing`
  3. `cursor-grab` when hovering an AP marker
  4. `cursor-pointer` when hovering a survey point
  5. `cursor-progress` while `measuring`
  6. `cursor-crosshair` otherwise
  (`hovering` is only recomputed on mouse move when an image exists and not placing,
  `Floorplan.tsx:501-505`.)

**The pending-measurement dot** (`Floorplan.tsx:712-718`), a DOM element (not canvas), inside
the frame, drawn only while a measurement for this survey is running:

```
class="measuring-dot pointer-events-none absolute h-3.5 w-3.5 -translate-x-1/2
       -translate-y-1/2 rounded-full border-2 border-white bg-brand"
style="left:{dot.x}px; top:{dot.y}px"    /* zp.toFrame(job position), frame px */
```

GEOM: 14×14px circle, 2px white border, fill `--brand`, centred on the point,
`aria-hidden="true"`, no pointer events. `measuring-dot` adds
`animation: measuring-pulse 1.4s ease-out infinite` from
`box-shadow: 0 0 0 0 hsl(var(--brand)/0.45)` to `0 0 0 10px hsl(var(--brand)/0)`
(`globals.css:117-120`, `269-276`).

### 2.7 Measurement panel placement

`aside` is `fixed bottom-4 right-4 z-40`
(`w-[min(22rem,calc(100vw-2rem))]` = min(352px, 100vw−32px)), `rounded-lg border
bg-popover shadow-float overflow-hidden`, entering with
`animate-in slide-in-from-bottom-2 fade-in-0 duration-200` (`MeasurementPanel.tsx:76-87`).
Full copy per phase in §6.

### 2.8 z-order inside the plate (paint order)

1. plate background (dotted grid), 2. the frame + canvas (image, then points, then APs — §8/§9),
3. hints (`absolute … z-10`, rendered *before* the viewport in DOM), 4. zoom controls
(`absolute right-2 top-2 z-10`, `ZoomPanViewport.tsx:74-77`), 5. the details popup overlay
(`absolute z-20`, `Floorplan.tsx:662`) — the popup is above the zoom controls, 6. the
pending dot (in-frame, unpainted layer above the canvas), 7. the measurement panel
(`fixed … z-40`). The app header is `sticky … z-30` (`AppShell.tsx:66`) and toasts are
`fixed … z-100` (`ui/toast.tsx:19`).

> Note: hints and zoom controls are both `z-10`; the controls come later in DOM and would
> paint over the hint if they overlapped. They do not, because the hint is centred and the
> controls sit at the frame's top-right.

---

## 3. The survey bar above the tab (where upload lives)

`SurveyBar.tsx:67-192`, `<section aria-label="Current survey" class="mb-6 flex flex-wrap
items-center gap-x-6 gap-y-3" data-testid="survey-bar">`. It is rendered above the tab
content by `AppShell.tsx:132`, i.e. it is **visible on the Floor plan tab** and is the only
place a floor plan is chosen or uploaded.

* Group 1 (`data-testid="summary-floorplan"`): muted 14px label **"Floor plan"**, then
  either `<span class="text-sm">Loading</span>` while `loading && !floorplanImageName`, or
  the `FloorplanPicker` (§4).
* Group 2: label **"Measuring"**, then a dropdown trigger
  (`class="field inline-flex h-9 w-auto max-w-[min(20rem,70vw)] items-center gap-2 text-left"`,
  `data-testid="summary-iperf"`) showing `mode`:
  * `speed && serverSet` → `Signal and speed (<iperfServerAdrs>)`
  * `speed && !serverSet` → **"Signal and speed"**
  * else → **"Signal only"**
  Menu items: **"Signal only"** with description **"Nothing to set up. About 2 seconds per
  spot."**; **"Signal and speed"** with description **"Needs a second computer running
  iperf3, wired to the router."**; separator; **"Speed test settings"** (navigates to
  Settings). A check mark in `text-brand` 16px marks the active one (`invisible` on the
  other).
* Speed problem button (`data-testid="summary-speed-warning"`, `text-warning`, `TriangleAlert`
  16px): **"No speed test server set"** or **"Newest point has no speed"**; click → Settings.
* Points button (`data-testid="summary-points"`): label **"Points"** + value
  **"none yet"** / `String(points.length)` / `` `${enabled} of ${points.length} enabled` ``;
  click → Survey points tab.
* Last measured (`data-testid="summary-last"`, only when a point exists): label
  **"Last measured"** + `measuredAt(ts)` = time today (`HH:mm` locale), else
  `"<day> <mon>[, <year>], HH:mm"` (`SurveyBar.tsx:10-22`).

`field` utility (`globals.css:105-108`): `h-9 w-full rounded-md border border-input
bg-surface px-3 text-sm` + focus ring; here width is auto with `max-w`.

---

## 4. Uploading a floor plan

### 4.1 Entry points

Three, all in `MediaDropdown.tsx` (rendered by `SurveyBar.tsx:81-85` on every tab):

1. the dropdown menu item **"Upload an image"** (`MediaDropdown.tsx:172-178`) — triggers the
   hidden file input;
2. the visible button **"Upload your floor plan"** (`MediaDropdown.tsx:182-193`);
3. the hidden `<input type="file" accept="image/png,image/jpeg,image/webp">`
   (`MediaDropdown.tsx:195-202`) — `data-testid="floorplan-file-input"`, `class="hidden"`.

**BASE — there is no drag & drop and no paste-to-upload anywhere.** Verified by searching the
whole `src/` tree for `onDrop|onDragOver|dragover|dataTransfer`: the only hits are unrelated
report/paste text. A port must not add D&D as "expected web behaviour".

Nothing uploads from the Floor plan tab body itself; the tab only displays.

### 4.2 Accepted types, size limits

* Client: `accept="image/png,image/jpeg,image/webp"` (`MediaDropdown.tsx:197`).
* Server (`src/app/api/media/route.ts:45-51`): the upload's file name must survive
  `normalizeUploadName()` and match `IMAGE_EXTENSIONS = /\.(png|jpe?g|webp)$/i`
  (`server-paths.ts:117-131`); otherwise HTTP 400.
* `normalizeUploadName` (`server-paths.ts:127-131`): take `path.basename`, trim, replace every
  char outside `[A-Za-z0-9 ._-]` with `_`, collapse runs of whitespace to one space;
  then `safeFileName` (`server-paths.ts:108-115`) rejects empty, `.`/`..`, dot-prefixed and
  any name containing `\`, `/` or NUL.
* **No byte-size limit exists** in the client, the route handler, or `server-paths.ts`
  (searched for size limits: none). Type is decided by the *file name extension*, not by the
  MIME type or magic bytes. **UNVERIFIED-by-code**: Next may impose its own transport limit;
  the app does not.
* GEOM note for the port: images are stored under `<data dir>/media/<name>` and served at
  `/api/media/<encoded name>` (`server-paths.ts:32-34`, `media-url.ts:2-4`) with
  `Cache-Control: no-cache` (`api/media/[name]/route.ts:36`).

### 4.3 Validation error strings (server, verbatim)

`src/app/api/media/route.ts`:

* 400 **"No file uploaded"** — no `File` under the multipart field `file` (line 42).
* 400 **"Only PNG, JPEG or WebP images can be used as floor plans."** (line 48).
* 409 — duplicate name: `` `A floor plan named "${name}" already exists.` `` (line 60),
  returned **with the `name` field** in the JSON body.
* 500 — `` `Unable to list floor plans: ${err}` `` for `GET` (line 32).
* `[name]/route.ts`: 400 **"Invalid file name"**, 404 **"Not found"**, 500 `String(err)`.

Client fallback when the response has no `error` (`MediaDropdown.tsx:28-31`):
**"The file could not be saved. Use a PNG, JPEG or WebP image."**
List failure (`MediaDropdown.tsx:13`): `throw new Error("Could not list floor plans")`, shown
as a 12px destructive line **under** the picker (`MediaDropdown.tsx:203`).

### 4.4 Duplicate-name behaviour (important, easy to get wrong)

The server **never overwrites and never renames**. A 409 comes back with
`{ error: 'A floor plan named "<name>" already exists.', name }`. The client
(`MediaDropdown.tsx:80-91`) treats it like any other failure: it sets `uploading=false`,
fires a **destructive toast** titled **"Upload failed"** whose description is that error
string, and **does not** switch to the existing floor plan (no `onChange` call on error).
So a user re-uploading `plan.png` gets "Upload failed / A floor plan named "plan.png" already
exists." and stays on the current plan.
(There is no "replace" path and no confirmation dialog for it anywhere.)

### 4.5 What happens on success

`MediaDropdown.tsx:92-98`:

1. `await fetchFiles()` — re-read `GET /api/media` so the menu is fresh;
2. `onChange(result.name)` → `readNewSettingsFromFile(name)` (`SurveyBar.tsx:83` →
   `GlobalSettings.tsx:355-358`) — sets `floorplanImage`, which re-runs the loader effect
   (`GlobalSettings.tsx:329-353`) and sends a **`load`** operation for that name;
   `send()` (`GlobalSettings.tsx:124-130`) does `GET /api/settings?name=<name>`; **if there is
   no survey file yet, an empty `PATCH` creates it** (`created: true`). The server copies the
   speed settings of the last saved survey and records `meta.speedSettingsFrom`
   (`survey-store.ts:199`). The new survey's defaults come from `defaultSurvey()`
   (`survey-defaults.ts:101-126`): no points, `dimensions: {width:100, height:100}`,
   `measureSpeed: false`, `testDuration: 5`, `udpTests: false`, `nextPointNum: 1`,
   `accessPoints: []`, `apMapping: []`, `radiusDivider: null`, `maxOpacity: 0.7`,
   `minOpacity: 0.2`, `blur: 0.99`, `showPointValues: false`, default gradient
   (`survey-defaults.ts:27-34`).
3. `uploading=false`;
4. toast **"Floor plan added"** / `` `${result.name} is now the current floor plan.` ``.

**BASE — an upload does not rename anything and does not copy points.** It switches to the
uploaded image's survey (creating it if new). The previous survey stays on disk untouched.

Because `readNewSettingsFromFile` changes `floorplanImagePath`, the Floorplan component's
`useEffect([path])` (`Floorplan.tsx:237-247`) loads the new `Image()`; on load
`imageLoaded` (`Floorplan.tsx:218-228`) **writes the real pixel size into the survey** when it
differs from `settings.dimensions`:

```js
if (img.naturalWidth !== settings.dimensions.width ||
    img.naturalHeight !== settings.dimensions.height) {
  updateSettings({ dimensions: { width: img.naturalWidth, height: img.naturalHeight } });
}
```

GEOM/BASE — that is the *only* dimension detection: a plain `<img>` load and
`naturalWidth/naturalHeight`. There is no EXIF/DPI/max-size logic and no client-side
downscaling. For the port: decode the image (ArkTS `image.createImageSource` →
`getImageInfo().size`), store integer pixel width/height into the survey, and use them for
every calculation below.

On failure `imageFailed` sets the §2.4 alert; the component then shows nothing in the frame
(canvas `hidden`) but the hint/loading branches still work off `imageError`.

### 4.6 The chooser dropdown: contents and order

`MediaDropdown.tsx:105-180`. Trigger: a `field`-styled button,
`inline-flex h-9 w-auto max-w-[min(22rem,70vw)] items-center justify-between gap-2`,
`data-testid="floorplan-picker"`, `aria-label` =
`` `Floor plan: ${value || "none"}. Choose another` ``, content = the current file name
(`truncate`), or **"Choose a floor plan"** when empty; `ChevronDown` 16px muted at the right.

Menu (`DropdownMenu.Content`, `align="start"`, `sideOffset={4}`):
`z-50 min-w-[16rem] max-w-[90vw] rounded-md border bg-popover p-1 shadow-float`.

Order inside the menu:

1. **Filter field** — only when `files.length > 6`: a plain `input type="text"`,
   `placeholder="Filter"`, `class="field h-8"`, wrapping `p-1 pb-2`; resets to "" every time
   the menu opens (`onOpenChange`, line 108-111), and also re-fetches the list on open
   (`if (open) void fetchFiles()`). Filtering is `f.toLowerCase().includes(search.toLowerCase())`.
   Its keydown does not bubble (`e.stopPropagation()`), so typing does not navigate the menu.
2. **Scroll region** `max-h-[50vh] overflow-y-auto`:
   * if nothing matches: `<div class="px-2 py-3 text-sm text-muted-foreground">No floor plans match.</div>`
   * else one item per file, in the order `GET /api/media` returned them:
     name-sorted with `a.localeCompare(b, undefined, { sensitivity: "base" })`
     (`api/media/route.ts:27`, case-insensitive). Item = check icon (16px, `text-brand`,
     `invisible` when not current) + `truncate` name; current item is `font-medium`;
     `px-2 py-1.5 text-sm rounded-sm`; hover/`data-highlighted` = `bg-accent`.
3. **Separator** `my-1 h-px bg-border`.
4. **"Upload an image"** with `ImagePlus` 16px muted (`MediaDropdown.tsx:172-178`).

Selection: Radix `onSelect` → `onChange(item)` → `readNewSettingsFromFile(item)` (§4.5
steps 2-4 minus the upload toasts). The list is re-fetched on mount *and* on every open
(lines 63-72, 108-111), so a file added/deleted elsewhere shows up.

`GET /api/media` returns `{ files: string[] }` — only names matching the image extensions
(`api/media/route.ts:25-28`).

---

## 5. Click-to-measure interaction

### 5.1 The click decision chain (exact order)

`Floorplan.tsx:357-393`, `handleCanvasClick`. Reproduce this order literally:

```
1. if (!image) return;                          // nothing loaded: no-op
2. if (swallowClick.current) { swallowClick = false; return; }   // a marker drag just ended
3. pt = toImageCoords(event)                    // §5.2
4. if (placing) {
     if (!onPlan(pt)) return;                   // outside the image: stay in placing mode
     ap = newAccessPoint(accessPoints, pt.x, pt.y)   // rounded, AP_n id, auto name (§9.2)
     updateSettings: accessPoints = [...prev, ap]
     setPlacingOn(null)
     select({kind:"ap", id: ap.id})              // its details popup opens
     return;                                     // NO measurement, ever
   }
5. ap = hitTestAp(pt)
   if (ap) { select(selectedAp?.id === ap.id ? null : {kind:"ap", id: ap.id}); return; }
6. hit = hitTest(pt)
   if (hit) { select(selectedId === hit.id ? null : {kind:"point", id: hit.id}); return; }
7. if (selectedPoint || selectedAp) { select(null); return; }   // click-away only closes
8. if (measuring) return;                        // one measurement at a time
9. if (!onPlan(pt)) return;                      // outside the image: no-op
10. x = round(pt.x); y = round(pt.y);
    measurement.start(x, y, measureOptions(settings.sudoerPassword));
```

**BASE gotchas** (each of these is a bug waiting to happen in a port):

* **Step 7 before step 8**: with a details popup open, the first click on empty plan merely
  closes the popup and measures nothing. Only the *next* click measures. (`e2e/access-points.spec.ts:70-79`
  and `e2e/measurement.spec.ts:216-246` both depend on this.)
* **APs are hit-tested before points** (they are drawn on top).
* **Clicking the already-selected item deselects it** (toggle).
* `placing` wins over everything: while placing, a click never selects and never measures.
* While `measuring`, a click on empty plan does nothing at all (no queueing), but clicking a
  point or AP still selects/deselects it (steps 5-7 come first).
* `swallowClick` is reset at the start of every `pointerdown` (`Floorplan.tsx:417`), so a
  stale swallow cannot eat the next click.
* The *viewport* has its own swallow flag for pans; a completed pan never reaches
  `handleCanvasClick` at all because `onClickCapture` on the frame calls
  `stopPropagation()` + `preventDefault()` (`useZoomPan.ts:256-261`). Both flags must exist
  in the port (or one flag that distinguishes pan-drag from marker-drag).

`onPlan` (`Floorplan.tsx:350-355`): `!!image && pt.x >= 0 && pt.y >= 0 && pt.x <=
image.naturalWidth && pt.y <= image.naturalHeight` (inclusive bounds, image px).

### 5.2 Coordinate conversion

`toImageCoords` (`Floorplan.tsx:311-314`):

```js
rect = canvas.getBoundingClientRect();
pt = zp.toImage({ x: e.clientX - rect.left, y: e.clientY - rect.top });
```

`zp.toImage` = `frameToImage(view, frame, fit, p)` (`zoom-pan.ts:74-78`):

```
scale   = fit * view.zoom
offsetX = frame.width/2  - view.cx * scale
offsetY = frame.height/2 - view.cy * scale
imageX  = (p.x - offsetX) / scale
imageY  = (p.y - offsetY) / scale
```

The canvas is `inset-0` inside the frame, so canvas rect == frame rect; measure clicks,
AP placement and hit tests all use frame-relative CSS px. Both `x` and `y` are **rounded** to
integers only at the moment a point/marker is created or moved (never for hit testing).
`e2e/zoom-pan.spec.ts:77-112` pins the maths: at 200% a click at 25%/25% of the frame yields
image ≈ `(W/2 − W/8, H/2 − H/8)` ±1.5px, and ctrl+wheel zoom keeps the image point under the
cursor to ±1.5px.

### 5.3 No-plan / disabled states

| Situation | Effect |
| --- | --- |
| No image yet (`!image`) | canvas has `hidden`; the plate shows the 2:1 "Loading survey" / "Loading floor plan" box; toolbar "Add access point" disabled; "Add sample points" disabled (mock). |
| Image failed | §2.4 alert; canvas `hidden`; hints not shown (`image` null); sidebar chooser still usable. |
| Measurement running | cursor `cursor-progress`; empty-plan clicks ignored; "Add sample points" disabled; "Add access point" **still enabled**. |
| Placing | cursor `cursor-crosshair`; hint shows; clicks place APs only. |
| Session's survey has points | nothing disabled; hints change (§10). |

### 5.4 Markers before/after a measurement

* **Before**: nothing at the spot. Only the pending dot exists once a job is running.
* **While running / connecting**: the 14px pulsing brand dot at the exact rounded job
  coordinates (`Floorplan.tsx:709-712` logic: `pending = measuring &&
  measurement.job?.survey === settings.floorplanImageName ? measurement.job : null`), drawn
  from `zp.toFrame(pending)`. It disappears when `measuring` becomes false.
* **After success** (`phase === "done"`, no warning): `reloadSettings()` re-reads the survey
  (`useMeasurement` is constructed with `settings.floorplanImageName, reloadSettings`,
  `Floorplan.tsx:203-206`), the new `SurveyPoint` appears and the canvas re-renders it as a
  full marker (§8). The dot is gone. The panel closes itself after 2500ms.
* **After error / cancel**: no point, no dot; panel stays until dismissed.
* A point saved by another tab / an agent appears through the same reload path
  (`GlobalSettings.tsx:317-326` listens for `done` events with a `pointId`).

### 5.5 Cancel behaviour

* The measurement panel's **"Cancel"** (`data-testid="measurement-cancel"`) calls
  `measurement.cancel()` (`useMeasurement.ts:299-312`): sets phase `cancelled`, header
  **"Cancelled"**, message **"Measurement cancelled"**, POSTs
  `POST /api/start-task?action=stop` `{jobId}` (best effort); if the start has not answered
  yet, `start()` stops the job as soon as the id arrives (lines 281-286).
* Nothing is ever saved for a cancelled job — the server refuses to save after abort
  (`measurement-job.ts:304-309`).
* "Cancel" does **not** dismiss the panel; the panel shows the "Cancelled" state with the
  message, and the user closes it with **Dismiss**.
* Cancel also drops the pending dot immediately (phase no longer active).

### 5.6 Measurement options sent with a click

`Floorplan.tsx:484-491`:

```js
measureOptions(sudoerPassword) = {
  measureSpeed: settings.measureSpeed,
  iperfServerAdrs: settings.iperfServerAdrs,
  testDuration: settings.testDuration,
  udpTests: settings.udpTests,
  sudoerPassword,
  iperfCommands: settings.iperfCommands,
}
```

POST body: `{ survey: <floorplanImageName>, x, y, settings }` to
`/api/start-task?action=start` (`useMeasurement.ts:88-108`); the survey key is the
**file name**, not the path. If the server refuses (non-2xx or no `jobId`) the message is
`body.error` or `` `The server answered ${res.status}.` ``.

The **sudo retry** path (`Floorplan.tsx:493-499`): on a password prompt, the panel calls back
with the password; the component does `updateSettings({ sudoerPassword: password })` (memory
only; forwarded to `PUT /api/sudo-password` after a 400ms debounce,
`GlobalSettings.tsx:364-390`) and re-runs `measurement.start(job.x, job.y, …)` at the *same*
coordinates.

---

## 6. Measurement panel: exact copy per state

`MeasurementPanel.tsx`. Rendered only when `measurement.phase !== "idle"`
(`Floorplan.tsx:722`). Container attributes for tests: `role="status"`, `aria-live="polite"`,
`data-testid="measurement-panel"`, `data-phase={phase}`, `data-mode={mode}`,
`data-warning="true"` only for "done with warning". `mode` = `fields.mode ??
(measureSpeed ? "speed" : "signal")`.

GEOM header row (`MeasurementPanel.tsx:88`): `flex items-center gap-2.5 border-b px-4 py-3`
(10px gap, 16px/12px padding). Title: `h3 text-sm font-semibold truncate`. Dismiss button:
`ml-auto rounded p-1` with `X` 16px, `aria-label="Dismiss"`, rendered **only when not
running**.

Title logic (`MeasurementPanel.tsx:64-73`):

| phase | warning | Title |
| --- | --- | --- |
| `done` | set | **"Saved without speed"** |
| `done` | none | **"Measurement saved"** |
| `error` | — | **"Could not measure"** |
| `cancelled` | — | **"Cancelled"** |
| `connecting` / `running` | — | `header` (server-provided, §6.6) |

Header icon (`MeasurementPanel.tsx:89-100`): running → 10px `bg-brand` dot with the
`measuring-dot` pulse; `done` without warning → `Check` 16px `text-success`;
done with warning → `TriangleAlert` 16px `text-warning`; `error`/`cancelled` → `CircleAlert`
16px `text-destructive`.

### 6.1 Running / connecting body

`dl class="tabular grid grid-cols-[auto_1fr] gap-x-4 gap-y-1.5 px-4 py-3 text-sm"`,
label `dt` in `text-muted-foreground`, value `dd` right-aligned `font-medium`:

* **"Signal"** → `fields.strength` (`"78%"` or `"-"`).
* If `mode === "signal"`:
  * **"Speed"** → **"Not measured (signal only)"**, `text-muted-foreground`,
    `data-testid="measurement-speed-off"`.
* If `mode === "speed"`:
  * **"Download / upload"** → `fields.tcp` (`truncate`).
  * **"Fixed rate (UDP)"** → `fields.udp`, only when `fields.udp !== "Off"` (`truncate`).

Footer while `connecting`/`running` (`MeasurementPanel.tsx:216-230`):
`flex items-center justify-between border-t px-4 py-2.5`; 12px muted text
**"Stay where you are until it finishes."**; button `size="sm" variant="outline"`
**"Cancel"**, `data-testid="measurement-cancel"`.

### 6.2 Done with warning

Body = the same `dl` plus a warning block (`MeasurementPanel.tsx:194-212`):
`p class="border-t bg-warning/10 px-4 py-3 text-sm"`, `data-testid="measurement-warning"`:

> {warning} **Open Settings**

where the trailing link is `<a href="#settings" class="prose-link whitespace-nowrap">`
**"Open Settings"**, followed by a block-level 12px brand-underlined button
**"Report this"** (`data-testid="measurement-warning-report"`, calls
`openReport(`Saved without speed: ${warning}`)`).

Warning strings the server produces (SERVER, `src/lib/speed-test.ts`, `iperf-server-check.ts`):

* `IPERF3_MISSING` = **"iperf3 is not installed on this computer, so the speed test was
  skipped. Install iperf3, or switch to signal only in Settings."**
* no valid address → `` `${badAddressReason(addr)} The speed test was skipped. Set the server in Settings, or switch to signal only.` ``
  where `badAddressReason` is **"No speed test server is set."** or
  `"\"<addr>\" is not a valid speed test server address. Use a host name or IP address, optionally followed by :port."`
* duration ≤ 0 → **"The speed test duration must be at least 1 second. The speed test was skipped."**
* server unreachable → `` `${unreachableReason(addr)} The speed test was skipped.` `` with
  **"Can't reach the speed test server at <host[:port]>. Check that iperf3 -s is running there and that no firewall blocks the port."**
* a test failed midway → `speedTestFailedWarning` =
  **"The speed test failed (<detail>). The signal reading was saved without speed."**

**BASE**: a "done with warning" state must **not** auto-close — the auto-close timer is
skipped when `warning` is set (`MeasurementPanel.tsx:53-57`).

### 6.3 Success auto-close

`DONE_AUTOCLOSE_MS = 2500` (`MeasurementPanel.tsx:30`); on `phase === "done"` with no
warning, `setTimeout(onClose, 2500)`, cleared on unmount/change.

### 6.4 Error / cancelled body

If `onRetryWithPassword` exists **and** the message needs a sudo password
(`needsSudoPassword(message)`, `sudo-messages.ts:20-22`: message contains
`"Please set sudo password."` or `"Please enter a valid sudo password."`), the panel renders
the sudo form (`data-testid="measurement-sudo"`, `space-y-3 px-4 py-3 text-sm`):

* paragraph: if the message `.includes("valid")` →
  **"That password did not work. Enter the password you log in to this computer with."**
  else **"Reading the Wi-Fi signal here needs your computer's administrator (sudo) password."**
* `PasswordInput id="measurement-sudo-password"` (input 36px tall, `pr-10`, eye toggle with
  `aria-label` **"Show password"** / **"Hide password"**, placeholder
  **"Enter password"**, `autoComplete="off"`).
* 12px muted note **"Kept in memory until the app quits, never saved."**
* submit `Button size="sm" variant="brand"` disabled when empty, `data-testid="measurement-sudo-retry"`,
  label **"Measure again"**.

Otherwise (`MeasurementPanel.tsx:148-161`), `div class="px-4 py-3 text-sm"` with the message
in `whitespace-pre-line`, and — for `error` only — a 12px brand underlined button
**"Report this"** (`data-testid="measurement-report"`, `openReport(message)`).

`cancelled` message is exactly **"Measurement cancelled"** (`useMeasurement.ts:306`).

`error` messages that can reach this body (SERVER / client):

* `useMeasurement.ts:243-246`: **"The server no longer knows this measurement. Was it restarted?"**
  (404 status) and **"Lost contact with the server. Is it still running?"** (5 consecutive
  poll failures, `MAX_POLL_FAILURES = 5`, `POLL_INTERVAL_MS = 1500`).
* `measurement-job.ts`: **"The measurement did not finish in time."** (timeout
  `MEASUREMENT_TIMEOUT_MS = 10 * 60 * 1000`, line 35), **"The measurement returned no data."**,
  `` `The measurement could not be saved: ${err}` ``, and any runner error text such as
  **"Wi-Fi connection changed during the measurement (different access point, band or
  channel). Stay in one place and try again."** (`iperfRunner.ts:247-251`).

### 6.5 Dismiss

`measurement.dismiss()` → `viewRef = IDLE` (`useMeasurement.ts:314-317`); panel unmounts.
Dismiss is available in every non-running phase (the X in the header).

### 6.6 Server-produced `header` strings (progress "steps")

`Starting` is set by the client for its `connecting` phase
(`useMeasurement.ts:265`, phase `"connecting"`), the server sends `Starting` too
(`measurement-job.ts:217`). Then `iperfRunner.ts`:

1. **"Measurement beginning"** (line 146) — sent immediately.
2. **"Measuring Wi-Fi"** (line 166), then **"Measuring Wi-Fi (<SSID>)"** only when the SSID is
   non-empty and does not contain `redacted` (lines 227-231).
3. Per speed test (lines 193, 204-205): **"Testing download speed"**,
   **"Testing upload speed"**, **"Testing download speed (UDP)"**,
   **"Testing upload speed (UDP)"**, falling back to the measuring header afterwards.
4. **"Saving"** (line 253) while the point is written.
5. Terminal headers from `finish()` (`measurement-job.ts:251-258`):
   **"Measurement complete"**, **"Saved without speed"**, **"Cancelled"**, **"Error"**.

Field placeholders (`iperfRunner.ts:62-64, 78-92`): `PENDING = "-/- Mbps"`,
`OFF = "Off"`, `SKIPPED = "Skipped"`, strength `"-"` until a reading; `strength` is emitted
as `` `${n}%` `` (or `"-"`); the event's `status` line is
`` `Signal strength: ${strength}\nSpeed: ${tcp}\nUDP: ${udp}` ``. In signal-only surveys
`tcp`/`udp` are `"Off"`.

**BASE for the port**: this sequence is what the user sees in the panel title while
measuring. If the port measures locally, it must still emit the same titles/fields — or the
port must document a deliberate deviation (§16). Do not invent new titles.

---

## 7. Zoom / pan

State is **per component instance and never persisted**: `resetKey` is the floor plan *path*,
so choosing a different plan (or reloading) goes back to fit (`useZoomPan.ts:50-61`,
`Floorplan.tsx:191-198`). Panning the frame never moves the survey coordinates.

### 7.1 View model (`zoom-pan.ts`)

* `View = { zoom, cx, cy }` — zoom factor plus the **image point at the frame's centre**,
  in image px (this is why a resize keeps the same part of the plan visible).
* `MIN_ZOOM = 1`, `MAX_ZOOM = 8`, `ZOOM_STEPS = [1, 1.5, 2, 3, 4, 6, 8]`
  (`zoom-pan.ts:17-20`). Zoom is relative to *fit*: 1 = 100% = whole plan visible.
* `fitScale(image, max)` = `min(max.width / image.width, max.height / image.height)`;
  returns `1` when the image is degenerate or the result is ≤0/non-finite (lines 23-27).
* `frameSize(image, fit)` = `{ width: max(1, round(image.width*fit)), height: max(1, round(image.height*fit)) }`
  (lines 30-35) — GEOM: the frame is the image at fit scale, rounded to whole CSS px.
* `fitView(image)` = `{ zoom: 1, cx: image.width/2, cy: image.height/2 }` (37-39).
* `clampZoom` → clamp into [1, 8], non-finite → 1 (41-44).
* `clampView` (51-62): `hw = image.width/(2*zoom)`, `hh = image.height/(2*zoom)`;
  `cx ∈ [hw, image.width−hw]`, `cy ∈ [hh, image.height−hh]`; non-finite → the midpoint.
  Consequence: at zoom 1 the centre is pinned to the middle (no panning at fit).
* `viewTransform` (65-72): `scale = fit*zoom`, `offsetX = frame.width/2 − cx*scale`,
  `offsetY = frame.height/2 − cy*scale`.
* `zoomAt(view, zoom, image, frame, fit, anchor = frame centre)` (90-109): keeps the image
  point under `anchor` (frame px) fixed
  (`cx = under.x − (anchor.x − frame.width/2)/scale`), then clamps.
* `panBy(view, dx, dy, …)` (112-124): `cx −= dx/scale`, `cy −= dy/scale`, clamped.
* `stepZoom(zoom, ±1)` (127-133) with `EPS = 1e-6`: up → first step `> zoom+EPS`, else 8;
  down → first step `< zoom−EPS`, else 1. From 100%: up 150, 200, 300, 400, 600, 800.
* `wheelZoomFactor(deltaY, deltaMode=0)` (140-145):
  `px = deltaMode===1 ? deltaY*16 : deltaMode===2 ? deltaY*400 : deltaY`;
  `capped = clamp(px, −25, 25)`; `factor = exp(−capped*0.01)`.
  GEOM: one 100px notch = `exp(±0.25)` = **1.2840× / 0.7788×** per event; a trackpad's small
  deltas are proportional.
* `formatZoom(zoom)` = `` `${Math.round(zoom*100)}%` `` (148-149) → "100%", "150%", ….

Fit inputs (`useZoomPan.ts:77-97`): `availWidth` = the outer div's `clientWidth` observed by a
`ResizeObserver` (line 83-89); `maxHeight = (h) => Math.max(240, h - 250)`
(`Floorplan.tsx:196`) where `h = window.innerHeight` (SSR fallback 800, line 34).
So `fit = fitScale(image ?? {1,1}, { width: availWidth, height: max(240, innerHeight−250) })`,
`frame = frameSize(image, fit)`, `ready = !!image && availWidth > 0`.

GEOM: the `−250` accounts for header + survey bar + title; the 240px floor keeps a frame on
tiny/short windows. `e2e/zoom-pan.spec.ts:146-155` asserts a 500×2000 plan yields a frame
height ≤ `innerHeight − 100` and keeps the aspect ratio.

### 7.2 Gestures

| Input | Behaviour | Where |
| --- | --- | --- |
| Wheel **without** Ctrl/⌘ | does nothing to the view; the page scrolls normally (`onWheel` returns unless `e.ctrlKey \|\| e.metaKey`) | `useZoomPan.ts:127-133` |
| **Ctrl/⌘ + wheel** | `preventDefault`, zoom to `zoom * wheelZoomFactor(...)` **anchored at the cursor** (frame px) | 127-133 |
| Trackpad pinch (WebKit `gesturestart`/`gesturechange`) | `preventDefault`; `gesturestart` stores the current zoom; `gesturechange` zooms to `stored * e.scale` anchored at (`clientX`,`clientY`) | 134-145 |
| **Drag (mouse ≥4px, touch ≥8px)** | pans via `panBy(delta from press)`; sets `dragging`; the click that follows is swallowed | 26-27, 179-261 |
| Press that moves **less** than the threshold | stays a click (no pan), click proceeds | 224-229 |
| **Two-finger pinch (pointer events)** | `dist = max(1, hypot(a−b))`, `mid`; zoom = `startZoom * dist / startDist`, anchored at the midpoint, and the midpoint delta also pans | 171-222 |
| Lifting one of two fingers | becomes a pan with the remaining finger (no jump) | 241-249 |
| Keyboard (frame focused) | `+`/`=` zoom in, `-`/`_` zoom out, `0` fit, arrows pan by **10%** of the frame | 263-281 |
| Keyboard guard | ignored if `!ready`, if the event target is not the frame itself (`e.target !== e.currentTarget`), or if Ctrl/Meta/Alt is held | 264-265 |
| Arrow keys | only when `view.zoom > 1` | 276 |
| Arrow mapping | `ArrowLeft: [+0.1*frame.width, 0]`, `ArrowRight: [−0.1*frame.width, 0]`, `ArrowUp: [0, +0.1*frame.height]`, `ArrowDown: [0, −0.1*frame.height]`, then `preventDefault` | 267-280 |
| Mouse press with non-left button | ignored | 181 |

`DRAG_THRESHOLD = { mouse: 4, touch: 8 }` (`useZoomPan.ts:27`) — CSS px, measured from the
press point with `Math.hypot`. The AP-marker drag uses its **own copy** of the same numbers,
`AP_DRAG_THRESHOLD = { mouse: 4, touch: 8 }` (`Floorplan.tsx:58`).

Pointer bookkeeping: `pointers` is a `Map<pointerId, {x,y}>`; `setPointerCapture` on the frame
when a drag or pinch begins (lines 197, 226). `touch-none` on the frame stops the browser from
handling the same gesture.

### 7.3 Control cluster (verbatim copy, geometry)

`ZoomPanViewport.tsx:70-121`, inside the frame's parent, `absolute right-2 top-2 z-10` (8px
from the top-right of the **frame**), `data-testid="zoom-controls"`:

```
<div class="absolute right-2 top-2 z-10 flex items-center gap-0.5 rounded-md border
            bg-popover/95 p-0.5 text-popover-foreground shadow-float">
```

Each button (`class="flex h-7 w-7 items-center justify-center rounded text-foreground
hover:bg-accent hover:text-brand disabled:pointer-events-none disabled:opacity-40"`):
28×28px, 4px radius, icons 16px.

| # | icon | `aria-label` | `title` | `data-testid` | disabled when |
| --- | --- | --- | --- | --- | --- |
| 1 | `ZoomOut` | **"Zoom out"** | **"Zoom out (-)"** | `zoom-out` | `zoom <= MIN_ZOOM` |
| 2 | (none) | `` `Zoom ${formatZoom(zoom)}` `` | — | `zoom-level` | — |
| 3 | `ZoomIn` | **"Zoom in"** | **"Zoom in (+)"** | `zoom-in` | `zoom >= MAX_ZOOM` |
| 4 | `Maximize` | **"Fit to view"** | **"Fit to view (0)"** | `zoom-fit` | `zoom <= MIN_ZOOM` |

The zoom read-out is `<span class="min-w-11 text-center text-xs tabular-nums
text-muted-foreground" aria-live="polite" data-testid="zoom-level">` (min 44px wide, 12px,
tabular figures) and shows `formatZoom(zoom)` — e.g. **"100%"**, **"150%"**, **"800%"**.

GEOM: gap between items is 2px, cluster padding 2px, so it reads
`[−] 150% [+] [⤢]`. Buttons are disabled (40% opacity, no pointer events) rather than hidden.

`zoomIn/zoomOut` step through `ZOOM_STEPS` around the **frame centre** (no anchor argument,
`useZoomPan.ts:119-122`); `reset` = `fitView`.

### 7.4 Window resize

Two independent subscriptions:

* `window.addEventListener("resize", onChange)` → `useSyncExternalStore` → new
  `window.innerHeight` (`useZoomPan.ts:29-34`, 77-81) → new `maxHeight` → new `fit` and
  `frame`.
* `ResizeObserver` on the outer div → `setAvailWidth(el.clientWidth)` (83-89) → new `fit`,
  `frame`.

`view` is **kept** (only clamped in image coordinates), so after a resize the same *part* of
the plan stays centred at the same zoom percentage, but the frame, `scale` and offsets change
with the new fit. If the frame shrinks so the clamp no longer allows the old centre, it is
pulled in. The zoom percentage does **not** change on resize.

### 7.5 Painting (device pixel ratio)

`Floorplan.tsx:257-307`, an effect re-run on image/points/APs/selection/frame/scale/offset/
fit/zoom/gradient changes:

```
dpr = min(3, window.devicePixelRatio || 1)
canvas.width  = round(frame.width  * dpr)
canvas.height = round(frame.height * dpr)
ctx.setTransform(1,0,0,1,0,0)
ctx.fillStyle = "#ffffff"; ctx.fillRect(0,0,canvas.width, canvas.height)
ctx.setTransform(dpr*scale, 0, 0, dpr*scale, dpr*offsetX, dpr*offsetY)
ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = "high"
ctx.drawImage(image, 0, 0)                      // natural size, scaled by the transform
sizes = markerSizes(image.naturalWidth, fit, zoom)
for (p of settings.surveyPoints) drawPoint(ctx, p, sizes, p.id === selectedId, settings.gradient)
for (ap of settings.accessPoints) {
  at = (apDrag?.id === ap.id && apDrag.at) ? apDrag.at : ap
  drawAccessPointMarker(ctx, at.x, at.y, apSize(sizes), { label: accessPointName(ap),
                            font: sizes.font, selected: selectedApId === ap.id })
}
```

BASE: the canvas is exactly the frame (what is on screen) at `min(3, dpr)`; there is no
off-screen image buffer, and the cost does not grow with zoom or image size. APs are painted
**after** points ("on top"). During an AP drag the marker is drawn at the live drag position
(`apDrag.at`), while the stored AP is untouched until pointer-up.
AP hit testing uses `apSize(markerSizes(imageWidth, fit, zoom))` — i.e. the drag preview and
the hit slack are consistent with the drawn size.

### 7.6 Marker size formula (shared by dots, labels, AP badge)

`Floorplan.tsx:70-80`:

```
s = fit > 0 ? fit : 1
z = zoom > 0 ? zoom : 1
R           = max(7, 0.008 * imageWidth, 9 / s) / z
font        = max(11, 0.012 * imageWidth, 11 / s) / z
labelOffset = R * 1.9
pad         = max(2, 0.004 * imageWidth, 2.5 / s) / z
apSize      = R * 2.8                                    // Floorplan.tsx:61
```

All values are **image px** (they are drawn inside the transformed canvas). `/z` makes them
constant on screen while zoomed; the `9/s`, `11/s`, `2.5/s` terms are screen minimums
(9px radius, 11px font, 2.5px padding) expressed in image px; the `0.008*imageWidth` etc.
terms make markers grow with big plans so they are not lost. BASE: markers keep the same
**on-screen** size at every zoom.

---

## 8. Survey point markers

### 8.1 Drawing (`Floorplan.tsx:83-134`, exact parameters)

Painted at `(point.x, point.y)` in image px, in the canvas transform above. A point without
`wifiData` is skipped (`if (!wifi) return`).

1. **Dot**: `arc(x, y, R, 0, 2π)`.
   * fill = gradient colour at `signalStrength/100` with alpha forced to 1:
     `objectToRGBAString({ ...getColorAt(wifi.signalStrength / 100, gradient), a: 1 })`
     (`utils-gradient.ts:54-84`; output format `rgba(r, g, b, a.toFixed(2))`);
   * **disabled** (`isEnabled === false`) fill = `"rgba(160, 165, 175, 0.9)"`
     (grey-blue) **and** the outline is dashed;
   * stroke `lineWidth = R * 0.18`, colour `"rgba(20, 24, 33, 0.65)"`;
     dash pattern for disabled points `[R * 0.6, R * 0.5]`; dash reset to `[]` afterwards.
   * No shadow, no opacity on the fill beyond the gradient's own alpha (the default gradient
     stops are `rgba(..., 0.6)` but the dot forces `a: 1`).
2. **Selection ring** (`selected`, `Floorplan.tsx:110-116`): a second `arc(x, y, R * 1.5)`,
   `lineWidth = R * 0.25`, stroke `"hsl(252 56% 57%)"` — the brand violet (`--brand`).
3. **Label** (always drawn, one per point), `Floorplan.tsx:118-133`:
   * text = `` `${wifi.signalStrength}%` `` (integer percent, e.g. `78%`);
   * `font = "600 " + font + "px ui-sans-serif, system-ui, sans-serif"`, `textAlign="center"`,
     `textBaseline="top"`;
   * background: `roundRect(x − w/2, y + labelOffset, w, h, pad)` filled with
     `"rgba(255, 255, 255, 0.85)"`, where `w = measureText(text).width + pad*2`,
     `h = font * 1.25 + pad * 2`, corner radius `pad`;
   * text colour `"#14181f"` when enabled, `"#6b7280"` when disabled;
   * text drawn at `(point.x, y + pad)`.
   * The label sits **below** the dot: `y = point.y + R * 1.9`.

### 8.2 Z-order

White background → floor plan image → every survey point (in `surveyPoints` array order, dot
then its label) → every access point (badge then its name). Later points paint over earlier
ones; APs paint over points.

### 8.3 Hit testing (selection)

`Floorplan.tsx:332-346`: Euclidean distance in image px, `tolerance = max(R * 1.6, 14 / scale)`
(the second term guarantees ≥14 CSS px of slack on a touch screen). The **nearest** point
within tolerance wins. Hit test runs after the AP test (§9.1), so an AP on top of a point wins.

### 8.4 Selection / deselection

* Click a marker → select it (`select({kind:"point", id})`), which opens the popup; clicking
  the same marker again deselects; clicking an AP selects that instead; clicking empty plan
  while something is selected deselects (§5.1 step 7); pressing "Add access point" also
  clears the selection (`Floorplan.tsx:611`); deleting the point/AP closes the popup.
* Selection is remembered with the image path: `selection` is stored as
  `{kind, id, path}` and only honoured while `path` still matches (`Floorplan.tsx:166-171`).
  Switching floor plans therefore shows no stale popup.
* The selected point gets the violet ring (§8.1) — there is no other highlight and no
  selection state for the canvas as a whole.
* Hover (mouse only) never opens the popup; it only sets the cursor (§2.6) via
  `hitTestAp` then `hitTest` (`Floorplan.tsx:501-505`). **BASE**: on a touch-only device
  there is no hover state.

### 8.5 The popup (`PopupDetails.tsx`)

Panel geometry: `w-72` (288px), `overflow-hidden rounded-lg border bg-popover
text-popover-foreground shadow-float`, `data-testid="point-details"`, clicks inside it are
`stopPropagation`'d so they do not deselect (`PopupDetails.tsx:98-102`).

**Placement** (`Floorplan.tsx:559-576`, GEOM): the popup is rendered in the viewport's
`overlay` slot (clipped by nothing, `absolute z-20`), anchored in **frame CSS px**:
`at = zp.toFrame(anchorPoint)`; `px = clamp(at.x, 0, frame.width)`;
`py = clamp(at.y, 0, frame.height)`; `POPUP_W = 288`, `GAP = 14`;
`flipX = px + 14 + 288 > frame.width && px − 14 − 288 >= 0`;
`left = flipX ? px − 14 − 288 : px + 14`;
`top = min(max(8, py − 40), max(8, frame.height − 260))`.
So it sits 14px right of the marker (or 14px left when that would overflow and there is room),
40px above it, never above 8px and never below `frame.height − 260`.

**Header** (`PopupDetails.tsx:103-126`): `flex items-center gap-2 border-b px-3 py-2`;
12×12px colour swatch (`h-3 w-3 rounded-full border border-black/20`) filled with the point's
gradient colour at alpha 1; the point name (§8.6) in an `h3` (`min-w-0 flex-1 text-sm
font-semibold`); coordinates `<span class="tabular shrink-0 text-xs text-muted-foreground">`
rendering **`x {point.x}, y {point.y}`**, prefixed with `` `${point.id} · ` `` **only when the
point has a label**; close button (`X` 16px, `aria-label="Close"`, `p-0.5`).

**Body** (`dl class="tabular grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 px-3 py-2 text-xs"`,
label muted, value `truncate text-right`) — rows in this exact order:

| Label | Value | Source |
| --- | --- | --- |
| **"Signal"** | `` `${signalStrength}% (${rssi} dBm)` `` | line 54 |
| **"Noise"** | `` `${noise} dBm` `` or **"—"** | `validNoise` (finite, < 0) |
| **"Signal-to-noise"** | `` `${snr} dB` `` or **"—"** | `snrOf` = `rssi − noise`, null when noise invalid or `rssi` falsy |
| **"Network"** | `ssid \|\| "not available"` | |
| **"Access point"** | `ApChip` with the mapped name, else `formatMacAddress(bssid)`, else **"not available"** | `apNameFor` |
| **"Channel"** | `` `${channel} (${band} GHz)` `` or **"not available"** | `channel ? … : …` |
| **"Download / upload"** | `` `${mbps(tcpDownload)} / ${mbps(tcpUpload)} Mbps` `` | only when `hasSpeedData(point)` |
| **"Fixed rate (UDP)"** | `` `${mbps(udpDownload)} / ${mbps(udpUpload)} Mbps` `` | only when `udpDownload \|\| udpUpload` |
| **"Speed"** | **"not measured"** | when no speed data |
| **"Measured"** | `new Date(point.timestamp).toLocaleString()` | always last |

`mbps(test)` = `test ? (test.bitsPerSecond / 1_000_000).toFixed(1) : "—"` — one decimal, and
**"—"** (em dash) for a test that did not run; a measured `0` shows as `0.0`
(`PopupDetails.tsx:46-51`).

`formatMacAddress` (`utils.ts:171-176`): uppercase, 2-digit groups joined with `-` and one
trailing `-` removed → `9E-05-D6-96-E8-30`; a string containing `redacted` is returned
unchanged. Note the *popup* therefore shows dashes, while the ApMapping input example uses
colons (`9E:05:D6:96:E8:30`) — both are accepted, `normalizeMacAddress` strips `:` and `-`
and lowercases.

`ApChip` (`ApChip.tsx:16-28`): `<span class="ap-chip inline-flex max-w-full items-center
truncate rounded-full px-2 py-0.5 text-xs font-medium">` (+ `font-mono` for a raw BSSID),
`style="--ap-hue: <hue>"` default 220, `data-testid="ap-chip"`. `ap-chip`
(`globals.css:110-115`) = `background-color: hsl(var(--ap-hue) var(--ap-chip-bg))`,
`color: hsl(var(--ap-hue) var(--ap-chip-fg))`, `border: 1px solid hsl(var(--ap-hue)
var(--ap-chip-border))`. Hues come from `apHues(allBssids, apMapping)` — `AP_HUES = [150, 205,
32, 270, 345, 180, 55, 230]` (`apName.ts:67`), assigned over the **sorted, deduplicated** keys
of all points' BSSIDs so the same AP keeps its colour (`apName.ts:84-92`).

**Footer** (`border-t bg-muted/40 px-3 py-2`, `flex items-center justify-between`):

* a `<label>` with a `Switch` (`aria-label="Use this point in heat maps"`) and the text
  **"Used in heat maps"** when `isEnabled`, else **"Ignored"**; toggling calls
  `surveyPointActions.update(point, { isEnabled: v })`.
  Switch GEOM (`ui/switch.tsx:14-22`): 44×24px track (`h-6 w-11`), 2px transparent border,
  `rounded-full`, checked `bg-brand` / unchecked `bg-input`, 20px white thumb (`h-5 w-5`)
  translating 20px when checked.
* a delete `AlertDialogModal` wrapping a ghost `sm` destructive `Button` with `Trash2` 14px
  and the label **"Delete"**. Dialog copy: title `` `Delete ${pointName(point)}?` ``,
  description **"The measurement is removed from this survey. This cannot be undone."**,
  confirm **"Delete point"** (destructive), cancel **"Cancel"**
  (`AlertDialogModal.tsx:49-58`). On confirm: `surveyPointActions.delete([point])` then
  `onClose()`.

### 8.6 The point's name (`PointLabel.tsx`)

* Display state: a button (`title="Rename this point"`, `data-testid="point-name"`) showing
  `pointName(point)` = `label?.trim() || id` (`point-label.ts:18-20`) — so an unnamed point
  shows its id, e.g. `Point_1`; plus a `Pencil` 12px icon at `opacity-0`,
  `group-hover`/`group-focus-visible:opacity-100`, and an `sr-only` **"Rename"**.
* Edit state: an `Input` with `autoFocus`, `maxLength = POINT_LABEL_MAX = 60`
  (`point-label.ts:9`), `placeholder={point.id}`, `aria-label` `` `Name of ${point.id}` ``,
  all text selected on focus, `h-7 px-2 py-0 text-sm`, `data-testid="point-name-input"`.
  **Enter** saves, **Escape** cancels (stops propagation so it does not close the popup),
  blur saves.
* Saving: `cleanPointLabel(draft) ?? ""` = trim, cut to 60, trim again, `""` when empty →
  `onSave(next)` only when it differs; `surveyPointActions.update(point, { label })`.
  An empty label removes it (`schema.ts:177-187`); an empty request label is a 60-char max
  and `""` deletes.
* The label is **display only**; the id never changes.

---

## 9. Access points (AP markers)

Purpose (`access-points.ts:1-6`, `AccessPointDetails.tsx:97`): a reference pin for a router /
mesh node with an optional name and note. **It never feeds a heat map and never creates a
measurement** — the port must keep that (the UI says so twice).

### 9.1 Placing

* Press **"Add access point"** → `placing = true` (bound to the current image path),
  `select(null)` first. The button becomes **"Cancel"** (`aria-pressed=true`,
  `variant="secondary"`), the cursor becomes `crosshair`, and the hint
  **"Click where the access point is. Esc cancels."** appears over the plan (§10).
* The next click **on the plan** creates the marker at the rounded click position
  (`newAccessPoint`, §9.2), appends it with `updateSettings({accessPoints: [...prev, ap]})`,
  ends placing, and selects the new marker so its details open.
* **Escape** while placing cancels (`Floorplan.tsx:474-482` — a window `keydown` listener
  added only while placing).
* Pressing "Cancel" also cancels; so does choosing another floor plan (the placing target is
  the old path).
* A click **outside** the image (only possible at zoom 1 edges/rounding) does nothing and
  keeps placing.
* While placing, the canvas gets `data-placing="true"` and no hover tracking happens.

### 9.2 Defaults and limits

`access-points.ts`:

```js
ACCESS_POINT_NAME_MAX = 60      // line 10, after trimming
ACCESS_POINT_NOTE_MAX = 500     // line 12, after trimming
ACCESS_POINTS_MAX     = 100     // line 14, most markers one survey can have
cleanAccessPointNote(v) = v.trim().slice(0, 500).trim(); "" → undefined
accessPointName(ap)     = ap.name.trim() || "Access point"
newAccessPoint(existing, x, y):
  used = Set(existing.ids); n = 1; while (used.has(`AP_${n}`)) n++
  { id: `AP_${n}`, x: round(x), y: round(y),
    name: existing.length === 0 ? "Access point" : `Access point ${n}` }
```

So the first marker is `AP_1` named **"Access point"**; the second is `AP_2` named
**"Access point 2"** — unless `AP_2` was taken, in which case the id and the number agree with
the first free slot (`e2e/access-points.spec.ts:58-66` pins `id: "AP_1"`, `name: "Living room"`
after rename). ids are at most 40 chars and unique per survey (`schema.ts:231`, `269-287`).

**UNVERIFIED / note**: the *client* does not check `ACCESS_POINTS_MAX` when placing; the limit
is enforced by the server schema (`.max(ACCESS_POINTS_MAX)`, `schema.ts:271`). A 101st marker
would therefore be rejected by the save (surfacing as a "Change not saved" toast,
`GlobalSettings.tsx:166-172`). The port should enforce 100 at placement time to avoid a
silent failure — flag this as a deliberate, documented improvement if it does.

### 9.3 Marker rendering (`access-points.ts:71-144`, exact parameters)

Drawn centred on `(x, y)` with `size = apSize = R * 2.8`, inside the canvas transform
(image px). A **rounded square badge**, deliberately unlike a point's round dot.

1. **Selection ring** (when selected): `roundRect(x − half*1.45, y − half*1.45, size*1.45,
   size*1.45, radius size*0.38)`, `lineWidth = size*0.12`, stroke `"hsl(252 56% 57%)"`
   (brand violet), where `half = size/2`.
2. **Badge**: `roundRect(x − half, y − half, size, size, radius size*0.24)`;
   fill **`#14181f`** (graphite), stroke **`#ffffff`** at `lineWidth = size*0.08`.
3. **Router icon** (Lucide "router", ISC, on a 24×24 grid — transcribed in
   `access-points.ts:53-62`):
   * drawn at `icon = size*0.72`, scale `k = icon/24`,
     translated to `(x − icon/2, y − icon/2 − k*1)` ("the icon sits low");
   * stroke `#ffffff`, `lineWidth = 2` (in icon units), `lineCap = "round"`,
     `lineJoin = "round"`;
   * a `roundRect(2, 14, 20, 8, r=2)` plus five stroked paths:
     `"M6.01 18H6"`, `"M10.01 18H10"`, `"M15 10v4"`,
     `"M17.84 7.17a4 4 0 0 0-5.66 0"`, `"M20.66 4.34a8 8 0 0 0-11.31 0"`.
4. **Name label** (when `label` and `font` given): `accessPointName(ap)` below the badge,
   `pad = font * 0.3`, `font = "600 " + font + "px ui-sans-serif, system-ui, sans-serif"`,
   centred, `textBaseline = "top"`, background
   `roundRect(x − w/2, y + half + size*0.25, w, h, pad)` filled
   **`rgba(20, 24, 31, 0.85)`**, text **`#ffffff`** at `(x, top + pad)`,
   `w = measureText + pad*2`, `h = font*1.25 + pad*2`.

**Always labelled**: the Floorplan passes `label: accessPointName(ap)`, so even an unnamed
marker shows "Access point" / "Access point 2".

GEOM recap with `R` from §7.6: badge side `2.8R`, corner radius `0.672R`, white rim `0.224R`,
icon `2.016R`, selection ring `4.06R` across with radius `1.064R` and stroke `0.336R`, label
top at `center + 1.4R + 0.7R = center + 2.1R`.

### 9.4 Hit testing and dragging

* Hit test (`Floorplan.tsx:316-330`) uses **Chebyshev** distance
  `max(|ap.x−pt.x|, |ap.y−pt.y|)` — a square target, matching the square badge —
  `tolerance = max(half*1.15, 14/scale)` where `half = apSize(markerSizes(...))/2`, and the
  nearest AP within tolerance wins. Runs **before** the point test.
* **Drag** (`Floorplan.tsx:415-472`):
  * `pointerdown`: ignore if `!image || placing || apDrag`; ignore non-left mouse buttons;
    clear `swallowClick`; hit-test; if an AP is hit, `stopPropagation()` (so the viewport does
    **not** start panning) and remember `{id, pointerId, startX, startY, dx: ap.x − pt.x,
    dy: ap.y − pt.y, at: null}`. `dx/dy` keep the marker from jumping under the cursor.
  * `pointermove` (same pointerId): if not yet moved, compare `hypot(now − start)` with
    `AP_DRAG_THRESHOLD` (4px mouse / 8px touch); below it, nothing happens (still a click).
    Above it, `setPointerCapture` and the marker's live position becomes
    `clamp(round(pt.x + dx), 0, imageWidth)` × `clamp(round(pt.y + dy), 0, imageHeight)`,
    clamped **to the image**.
  * `pointerup` (`e.type === "pointerup"`): commit with
    `changeAccessPoint(id, at)` (PATCH-style `updateSettings`); `swallowClick = true`.
  * `pointercancel`: discard (`at` not committed) but still swallow the following click.
  * Either way `apDrag` is cleared, the interim drawing stops and the marker snaps to the
    saved position.
  * A drag never pans (the viewport's handlers were stopped) and never measures, and it does
    **not** close the details popup (`Floorplan.tsx:414`, `e2e/access-points.spec.ts:88-110`).

### 9.5 Details panel (`AccessPointDetails.tsx`)

`w-72` (288px), `overflow-hidden rounded-lg border bg-popover shadow-float`,
`data-testid="access-point-details"`, clicks stopped from bubbling. Rendered in the same
overlay/anchoring as the point popup, with `key={selectedAp.id}` so switching markers resets
the local text state (`Floorplan.tsx:666`).

* **Header** (`flex items-center gap-2 border-b px-3 py-2`): `Router` icon 16px `text-brand`;
  name `Input`: `maxLength = 60`, `placeholder="Access point"`,
  `aria-label="Access point name"`, `class="h-7 min-w-0 flex-1 px-2 py-0 text-sm
  font-semibold"`, `data-testid="access-point-name"`; close button `X` 16px,
  `aria-label="Close"`.
* **Name saving**: on **blur** (and Enter, which just blurs — no form submit): 
  `next = name.trim().slice(0, 60)`; the field is set to `next`; if `next !== ap.name` →
  `onChange({ name: next })`. An all-blank name therefore becomes `""` and the marker's label
  falls back to "Access point" (§9.3).
* **Note block** (`space-y-1.5 px-3 py-2`): `<label>` **"Note"** (12px muted, `htmlFor`
  `` `ap-note-${ap.id}` ``); `Textarea` with `maxLength = 500`,
  `placeholder="Model, height, which way the antennas point"`,
  `class="min-h-16 text-xs"` (min-height 64px, 12px text), `id="ap-note-<id>"`,
  `data-testid="access-point-note"`; saved on blur via
  `cleanAccessPointNote(note)` (trim → cut 500 → trim; `""` → `undefined` removes the note);
  then the hint line **"Drag the marker to move it. It does not change the heat maps."**
  (12px muted).
* **Footer** (`flex items-center justify-end border-t bg-muted/40 px-3 py-2`): ghost `sm`
  destructive button with `Trash2` 14px and the label **"Remove"**
  (`data-testid="access-point-delete"`) → `removeAccessPoint(id)`: drop it from
  `settings.accessPoints` and `select(null)`.
* No move/coordinate fields, no colour picker: position is changed only by dragging.

**BASE**: naming is **not** "save on Enter" only — Enter blurs and the blur saves; there is no
Save/Cancel button pair, and no validation message for names (they are just trimmed and cut).

### 9.6 Access point ⇄ MAC mapping UI (Settings tab, "Advanced")

`ApMapping.tsx`, mounted by `SettingsEditor.tsx:189-197` under the heading
**"Access point names"** with description **"Optional. Name your access points by MAC address
and the survey shows the name instead of the address."** This is *not* on the Floor plan tab;
it is listed here because it drives the "Access point" row of the point popup and the chip
colour. A faithful port may put it in Settings, but must keep the semantics.

* Rows `grid grid-cols-[1fr_1fr_2.25rem] gap-2` per row: name `Input`
  (`aria-label="Access point name"`, `placeholder="Living room AP"`) · MAC `Input`
  (`aria-label="MAC address"`, `placeholder="9E:05:D6:96:E8:30"`,
  `class="font-mono text-xs"`) · ghost icon button (`aria-label="Remove access point"`,
  `Trash2` 16px).
* Errors: per row, 12px `text-destructive`:
  **"A MAC address has 12 hex digits, e.g. 9E:05:D6:96:E8:30, or ends with \*"**.
* Footer hint: **"End a MAC address with \* to match every address that starts with it."**
* Add button: outline `sm`, `Plus` 14px, **"Add access point"** (appends `{apName:"",
  macAddress:""}`).
* Empty state: **"No access points named yet."** (14px muted).
* Commit happens **on blur** (of either field) or on remove/add: it validates every row; if
  any MAC is non-empty and invalid, errors are set and **nothing is saved**; otherwise it
  saves `{ apName: trim, macAddress: normalizeMacAddress(trim) }` for all rows via
  `onSave` → `updateSettings({ apMapping })`.
* Display formatting: a valid pattern is shown through `formatApPattern`
  (`apName.ts:27-36`): full MAC → `9E-05-D6-96-E8-30`; prefix → groups of 2 uppercase hex
  joined by `-` then `-*`, e.g. `9E-05-D6:96:E8:*` normalized → `9E-05-D6-96-E8-*`.
* Matching (`apNameFor`, `apName.ts:42-64`): normalise both sides (strip `:`/`-`, lowercase);
  an **exact** match wins immediately; otherwise the **longest** matching prefix ending in `*`
  wins; `isApPrefix = /^[0-9a-f]{1,11}\*$/` (`apName.ts:19-20`); a MAC of
  `000000000000` is invalid (`utils.ts:192-199`).

---

## 10. Empty states and hints (verbatim)

All inside the plate, `pointer-events-none absolute inset-x-0 top-6 z-10 flex
justify-center px-4` (24px from the plate's top edge, horizontally centred, no pointer
events); the pill is `flex items-center gap-2 rounded-full border bg-popover/95 px-3.5
py-1.5 text-sm shadow-float` (14px horizontal / 6px vertical padding, fully rounded).

1. **Placing hint** — `data-testid="placing-access-point-hint"`
   (`Floorplan.tsx:740-752`), shown when `image && placing`:
   `Router` icon 16px `text-brand` + text
   > Click where the access point is. Esc cancels.

2. **Next-step hint** — `data-testid="next-step-hint"`, `data-step={1|2|3}`
   (`Floorplan.tsx:762-797`), shown when `image && !measuring && !placing` **and**
   `points.length < ENOUGH_POINTS` where `ENOUGH_POINTS = 12` (line 755). Icon 16px
   `text-brand`; content depends on the number of points in the survey:

   | condition | `data-step` | icon | text |
   | --- | --- | --- | --- |
   | `points === 0` | `1` | `MousePointerClick` | **"Click where you are standing to take the first measurement"** |
   | `points < 3` | `2` | `Footprints` | **"Now walk to another room and click where you are"** |
   | `3 ≤ points < 12` | `3` | `ChartArea` | `` `${points} spots so far. A dozen or so, spread over the plan, make a good map.` `` |

   From step 3 on, an extra inline link is appended:
   `<a href="#heatmaps" class="prose-link pointer-events-auto font-medium"
   data-testid="next-step-heatmaps">` **"See the heat map"** — it is the only interactive part
   (`pointer-events-auto`), and it switches to the Heat maps tab.
   At 12+ points the hint disappears entirely (nothing to dismiss — it follows the survey).
   This hint has a different container: `flex flex-wrap items-center justify-center gap-x-2
   gap-y-1` (so long copy wraps).

3. **No image / loading** — §2.5 item 3: **"Loading survey"** while `loading`, else
   **"Loading floor plan"**, in a 2:1 centred muted box.

4. **Image failed** — the destructive alert of §2.4.

5. **No floor plans in the chooser** — **"No floor plans match."**
   (filtered) — and the chooser trigger itself reads **"Choose a floor plan"** when no plan is
   selected.

6. **Survey bar** — **"Loading"** while the first survey read is in flight and no plan name is
   known; **"Points" / "none yet"**; **"Last measured"** absent when there is no point.

7. **Point popup** — **"not available"** (network / access point / channel), **"—"**
   (noise, SNR, an iperf value that did not run), **"Speed" → "not measured"**.

8. **AP details** — no empty-state text; the name field shows the placeholder
   **"Access point"** when the name is blank, the note field its placeholder.

9. **Settings tab, survey file row** — **"No floor plan yet."** (only when no plan is chosen).

**There is no "Upload a floor plan to begin" string anywhere in this codebase.** The nearest
thing is the chooser's placeholder **"Choose a floor plan"** and the NextStepHint step 1. Do
not invent that copy in the port.

---

## 11. Toasts (copy + behaviour, for upload errors and save failures)

`src/components/ui/use-toast.ts` + `toaster.tsx` + `toast.tsx`:

* **One toast at a time**: `TOAST_LIMIT = 1` (newest replaces the previous array entry) —
  `use-toast.ts:8, 80`.
* Viewport: `fixed top-14 right-0 z-100 flex max-h-screen w-full flex-col gap-2 p-4
  md:max-w-[380px]` (`toast.tsx:19`) — top-right, 56px down (below the sticky header), max
  380px wide from `md`.
* Card: `rounded-md border p-4 pr-8 shadow-float`, `w-full`, title `text-sm font-semibold`,
  description `text-sm opacity-90`; variants `default` (`bg-popover`) and `destructive`
  (`border-destructive bg-destructive text-destructive-foreground`). Close X top-right,
  `opacity-0` until hover/focus.
* Auto-dismiss: the app sets no `duration`, so Radix's default (~5s) closes it; the entry is
  then kept for `TOAST_REMOVE_DELAY = 1000000` ms (effectively, until replaced) —
  `use-toast.ts:9`.
* **Destructive toasts grow a "Report this" action** (`toaster.tsx:28-38`,
  `altText="Report this problem"`, `data-testid="toast-report"`) that calls
  `openReport([title, description].join(": "))`. A toast that supplies its own `action` does
  not get one.
* Copy used by the floor-plan path: **"Upload failed"** (destructive, description = the server
  error), **"Floor plan added"** / `"<name> is now the current floor plan."`,
  **"Could not read the survey"**, **"Change not saved"** (both destructive, from
  `GlobalSettings.tsx:166-172`), **"Could not delete floor plan"**, **"Floor plan deleted"**.

---

## 12. Constant table (everything numeric, one place)

### 12.1 Floor plan / markers (`Floorplan.tsx`, `access-points.ts`)

| Constant | Value | Ref |
| --- | --- | --- |
| `AP_DRAG_THRESHOLD.mouse` | 4 CSS px | Floorplan.tsx:58 |
| `AP_DRAG_THRESHOLD.touch` | 8 CSS px | Floorplan.tsx:58 |
| `apSize` | `R * 2.8` | Floorplan.tsx:61 |
| `R` | `max(7, 0.008*imageWidth, 9/fit) / zoom` | :73 |
| `font` | `max(11, 0.012*imageWidth, 11/fit) / zoom` | :76 |
| `labelOffset` | `R * 1.9` | :77 |
| `pad` | `max(2, 0.004*imageWidth, 2.5/fit) / zoom` | :78 |
| dot stroke width | `R * 0.18` | :105 |
| dot stroke colour | `rgba(20, 24, 33, 0.65)` | :106 |
| disabled dot fill | `rgba(160, 165, 175, 0.9)` | :103 |
| disabled dot dash | `[R * 0.6, R * 0.5]` | :107 |
| selection ring radius / width / colour | `R*1.5` / `R*0.25` / `hsl(252 56% 57%)` | :112-114 |
| label background | `rgba(255, 255, 255, 0.85)`, radius `pad` | :127-129 |
| label text colour | `#14181f` / `#6b7280` (disabled) | :131 |
| label box height | `font * 1.25 + pad * 2` | :124 |
| AP point tolerance | `max(half*1.15, 14/scale)`, Chebyshev | :319 |
| point tolerance | `max(R*1.6, 14/scale)`, Euclidean | :335 |
| AP badge fill / rim | `#14181f` / `#ffffff`, rim `size*0.08` | access-points.ts:103-107 |
| AP badge radius | `size*0.24` | :102 |
| AP icon size / stroke | `size*0.72` / 2 icon-units, round caps | :110-118 |
| AP ring | `size*1.45` box, radius `size*0.38`, stroke `size*0.12`, `hsl(252 56% 57%)` | :88-96 |
| AP label bg / text | `rgba(20,24,31,0.85)` / `#ffffff`, pad `font*0.3` | :128-140 |
| AP label top | `y + half + size*0.25` | :134 |
| dpr cap | `min(3, devicePixelRatio \|\| 1)` | :262 |
| popup width / gap | 288 px / 14 px | :568-569 |
| popup top | `min(max(8, py-40), max(8, frame.height-260))` | :571 |
| popup z | 20 | :662 |
| pending dot | 14×14 px, 2px white border, brand fill | :715 |
| canvas background | `#ffffff` | :266 |
| `ENOUGH_POINTS` | 12 | :755 |
| viewport max height | `max(240, innerHeight - 250)` | :196 |
| `POINT_LABEL_MAX` | 60 | point-label.ts:9 |
| `ACCESS_POINT_NAME_MAX` | 60 | access-points.ts:10 |
| `ACCESS_POINT_NOTE_MAX` | 500 | access-points.ts:12 |
| `ACCESS_POINTS_MAX` | 100 | access-points.ts:14 |
| `AP_HUES` | `[150, 205, 32, 270, 345, 180, 55, 230]` | apName.ts:67 |
| ApChip default hue | 220 | ApChip.tsx:23 |

### 12.2 Zoom/pan (`zoom-pan.ts`, `useZoomPan.ts`)

| Constant | Value | Ref |
| --- | --- | --- |
| `MIN_ZOOM` / `MAX_ZOOM` | 1 / 8 | zoom-pan.ts:17-18 |
| `ZOOM_STEPS` | `[1, 1.5, 2, 3, 4, 6, 8]` | :20 |
| `stepZoom` EPS | `1e-6` | :128 |
| wheel px per line / page | `*16` / `*400` | :142 |
| wheel delta cap | ±25 px | :143 |
| wheel factor | `exp(-capped*0.01)` (max 1.2840 / 0.7788) | :144 |
| `DRAG_THRESHOLD` mouse/touch | 4 / 8 px | useZoomPan.ts:27 |
| keyboard pan step | 10% of frame dimension | :266 |
| pinch distance floor | 1 px | :174 |
| SSR window height fallback | 800 | :34 |
| canvas data-zoom precision | `toFixed(3)` | ZoomPanViewport.tsx:45 |
| data-center precision | `toFixed(1)` | :46 |

### 12.3 Panels / controls geometry

| Item | Value | Ref |
| --- | --- | --- |
| measurement panel | `fixed bottom-4 right-4 z-40`, width `min(22rem, 100vw-2rem)` (352px) | MeasurementPanel.tsx:84 |
| done auto-close | 2500 ms | :30 |
| poll interval / max failures | 1500 ms / 5 | useMeasurement.ts:46-48 |
| measurement timeout | 600 000 ms | measurement-job.ts:35 |
| keepalive of finished jobs | 20 | measurement-job.ts:39 |
| settings save debounce | 400 ms | GlobalSettings.tsx:43 |
| zoom control cluster | `right-2 top-2`, gap 2, pad 2, buttons 28×28 | ZoomPanViewport.tsx:72-75 |
| zoom label width | min 44 px, 12 px text | :90 |
| toast viewport | `top-14 right-0`, `max-w-[380px]` at md, gap 8, pad 16 | ui/toast.tsx:19 |
| toast limit | 1 | use-toast.ts:8 |
| plate padding | 12px, 20px from `sm` | Floorplan.tsx:643 |
| hint pill | `top-6`, `px-3.5 py-1.5 text-sm`, rounded-full | :742-744 |
| popup / AP panel | 288px wide, 12px radius, shadow-float | PopupDetails.tsx:99 |
| dialog buttons | cancel `AlertDialogCancel`, confirm = destructive variant | AlertDialogModal.tsx:49-57 |

---

## 13. `data-testid` contract (keep them in the port's UI automation)

`survey-bar`, `summary-floorplan`, `floorplan-picker`, `floorplan-upload`,
`floorplan-file-input`, `floorplan-delete`, `summary-iperf`, `summary-points`,
`summary-last`, `summary-speed-warning`, `add-sample-points`, `add-access-point`,
`floorplan-viewport`, `floorplan-canvas`, `placing-access-point-hint`, `next-step-hint`,
`next-step-heatmaps`, `zoom-controls`, `zoom-out`, `zoom-in`, `zoom-fit`, `zoom-level`,
`measurement-panel`, `measurement-cancel`, `measurement-speed-off`, `measurement-warning`,
`measurement-warning-report`, `measurement-report`, `measurement-sudo`,
`measurement-sudo-retry`, `point-details`, `point-name`, `point-name-input`,
`access-point-details`, `access-point-name`, `access-point-note`, `access-point-delete`,
`ap-chip`, `ap-mapping`, `toast-report`, `floorplan-location`,
`floorplan-location-allow`, `mock-badge`, `tab-floorplan`/`tab-heatmaps`/`tab-points`/
`tab-settings`.

State assertions used by the e2e suite and worth keeping as instrumentation:
`canvas[data-placing]`, frame `data-zoom` / `data-center`,
`measurement-panel[data-phase]` / `[data-mode]` / `[data-warning]`,
`next-step-hint[data-step]`.

---

## 14. What a faithful ArkTS port must reproduce

Grouped so nothing is missed; each line is testable.

### 14.1 Structure

1. Tab label **"Floor plan"**, id `floorplan`, default tab, hash-driven, with the survey bar
   rendered above every tab.
2. Header exactly: `h1` **"Floor plan"** (18px/600) + the one-sentence description (14px,
   muted) + right-aligned toolbar (wrap, items end-aligned, 12px column gap / 8px button gap).
3. Toolbar: **"Add access point"**/**"Cancel"** with the quoted tooltip, `aria-pressed`
   semantics, disabled only without an image; **"Add sample points"** only in mock mode with
   its own tooltip and disabled state.
4. Plate: rounded 8px, 1px border, dotted grid (1px dots, 16px pitch), 12/20px padding,
   relative.
5. Frame: fitted, whole-pixel size, centred, clipped, focus ring, focusable, ARIA
   "Floor plan. Plus and minus zoom, 0 fits, arrow keys pan.".
6. Canvas paints background → image → points → APs, at `min(3, dpr)`, smoothing on/high.
7. Hints overlay (§10), zoom cluster (§7.3), details overlay z-20, measurement panel
   bottom-right z-40, toasts top-right below the header.
8. Cursors per §2.6 priority, plus `grab`/`grabbing`/`crosshair`/`pointer`/`progress`.

### 14.2 Measurement flow

9. Click chain in the exact order of §5.1, with the four guard clauses (no image, swallowed
   click, placing, off-plan) and the select-before-measure rule (popup open ⇒ first click only
   closes).
10. Integer rounded image coordinates, `frameToImage` maths verbatim, ±1.5px accuracy at any
    zoom/pan.
11. One measurement at a time; while running the empty-plan click is a no-op, but points/APs
    can still be selected.
12. Pending dot (14px, pulsing, brand) at the job position until the phase is no longer
    active; point appears on completion via a survey reload.
13. Panel copies per §6, including the 2500ms auto-close only without a warning, the sudo
    form (with its two paragraph variants and the "Measure again" retry at the same
    coordinates), "Report this", "Open Settings", "Stay where you are until it finishes.",
    "Cancel", "Dismiss", and the 5 progress titles of §6.6 in order.
14. Cancel = stop immediately, save nothing, show `Cancelled` / `Measurement cancelled`,
    require explicit dismiss.

### 14.3 Zoom/pan

15. Fit-to-available-space with `maxHeight = max(240, innerHeight − 250)`; whole-pixel frame;
    `fit` recomputed on any resize; view kept in image coordinates when the frame changes.
16. Constants 1…8, steps `[1, 1.5, 2, 3, 4, 6, 8]`, clamp rules (`cx/cy ∈ [w/2z, w − w/2z]`,
    pinned at fit), `formatZoom` rounding, min-44px read-out.
17. Ctrl/⌘+wheel zoom at the pointer with `exp(∓0.25)` per 100px notch; plain wheel scrolls the
    page; pinch (trackpad/touch) zooms at the pinch midpoint and also pans; drag pans after a
    4px/8px threshold; `+`/`=`/`-`/`_`/`0` and arrow keys (10% of frame, only when zoom > 1,
    only when the frame itself is focused, never with Ctrl/Meta/Alt); swallow the click after a
    pan.
18. Buttons: four items with the exact `aria-label`/`title` pairs, disabled at the limits
    (including **Fit to view** disabled at 100%).

### 14.4 Markers, points and APs

19. Point dot: gradient colour at `signalStrength/100` alpha 1, `R*0.18` graphite stroke,
    grey+dashed when disabled, `R*1.5` violet ring when selected, `%`-label in a white 85%
    rounded chip below the dot.
20. Screen-constant marker sizing via `markerSizes()` (exact formula, `/zoom`).
21. Hit-test tolerances (`max(R*1.6, 14/scale)` Euclidean for points; `max(half*1.15,
    14/scale)` Chebyshev for APs; APs first, nearest wins).
22. Selection toggling, click-away closes, selection bound to the image path.
23. Popup: 288px, 14px gap, flip at the right edge, top formula, colour swatch, name (inline
    rename, ≤60 chars, Enter/Escape/blur semantics, empty → id), `x n, y n` (id prefix only
    when labelled), the 9 data rows in order with `—`/`not available`/`not measured`, the
    switch text pair, the delete dialog strings.
24. APs: place → select; Esc/`Cancel` stop placing; drag with threshold, clamped to the image,
    live preview, commit on pointer-up only; delete; name/note on blur with 60/500 limits and
    `undefined` for an empty note; auto ids `AP_n` and names "Access point" / "Access point n";
    rounded-square graphite badge, white rim, 24-unit router glyph, always-visible name chip;
    violet selection ring.
25. Points and APs are independent: APs never create measurements and never affect heat maps.

### 14.5 Upload / survey switching

26. Chooser + upload button + hidden file input; accept PNG/JPEG/WebP *by extension*; the
    quoted error strings; 409 duplicate ⇒ destructive toast, no switch, no overwrite.
27. On success: refresh list, switch survey (creating it when new with `defaultSurvey()`
    defaults and inherited speed settings), toast **"Floor plan added"** /
    `"<name> is now the current floor plan."`.
28. Chooser menu: filter only above 6 files, 50vh scroll, name-sorted case-insensitively, check
    mark on the current, separator, "Upload an image"; **"No floor plans match."**;
    trigger label = file name or **"Choose a floor plan"**.
29. Image dimensions: read the decoded pixel size, write it into `settings.dimensions` when it
    differs, and use it everywhere (marker sizing, clamping, `onPlan`).
30. No drag & drop, no paste, no auto-rename, no client-side image transcoding.

### 14.6 Mapping to ArkTS (what is known vs. what must be verified)

Behavioural mapping (do this):

* The web `PointerEvent` stream (mouse + touch, `pointerId`, `pointerType`, `setPointerCapture`)
  ≈ ArkUI `onTouch(TouchEvent)` with `touches`/`changedTouches` (multi-finger pinch is
  therefore implementable manually), **or** a combination of `PanGesture`, `PinchGesture`
  and `TapGesture` with `GestureGroup`. Whichever is used must produce: a 4px (mouse) / 8px
  (touch) drag threshold, a "is this a tap or a drag" decision, a swallowed tap after a drag,
  and pinch-zoom anchored at the pinch midpoint.
* `onMouseMove`/hover ≈ `onHover` (mouse-capable devices only); `cursor-*` ≈
  `cursorControl`/pointer style where supported. Hover is optional; it must never be the only
  way to reach a feature (the popup is click/tap only, so this is consistent).
* `canvas.getContext("2d")` ≈ ArkUI `CanvasRenderingContext2D`; `arc`, `fill`, `stroke`,
  `setLineDash`, `measureText`, `font`, `textAlign`, `textBaseline`, `translate`, `scale`,
  `save`/`restore`, `drawImage` all exist in equivalent form. **Verify** `roundRect`
  (all marker/label chips use it): if absent, build the rounded rect path manually
  (`arcTo`/`quadraticCurveTo`) with the same radius rules — 4 call sites in
  `access-points.ts` (lines 88-93, 101-107, 120-122, 136-138) and 1 in `Floorplan.tsx:128`.
* `drawImage(image, 0, 0)` at natural size ≈ `drawImage(PixelMap, 0, 0)` after
  `image.createImageSource(...).createPixelMap()`; scale via the canvas transform, exactly as
  the web version does (do **not** pre-scale the bitmap).
* DPR: ArkUI canvases are in vp, and the `Canvas` component renders at device density itself;
  the web code multiplies the backing store by `min(3, dpr)`. Equivalent fidelity can be had
  with `context.scale`/a `Canvas` of `frame.width × frame.height` vp — **verify** whether the
  device density factor must be applied manually, and keep "markers and labels stay sharp at
  any zoom" as the acceptance criterion.
* Keyboard: `+`/`=`/`-`/`_`/`0`/arrows are desktop/2-in-1 only; use
  `onKeyEvent` where a physical keyboard exists, and keep the same guards. On phones there is
  no focus ring, so the arrow-key and `+`/`-` paths simply never fire — the buttons and pinch
  still cover everything.
* Ctrl/⌘ + wheel: ArkUI axis/wheel events are delivered by `onAxisEvent`/mouse wheel support —
  **verify** the modifier flags available there (the web version checks
  `e.ctrlKey || e.metaKey` and caps `deltaY` to ±25px, and scales `deltaMode` 1 by 16 and 2 by
  400). If modifiers cannot be read, an equivalent (e.g. always-zoom-on-wheel inside the frame,
  or two-finger scroll) is a **behavioural change** and must be listed as such, not silently
  substituted.
* Image dimensions: `image.createImageSource(...).getImageInfo()` gives pixel size; there is no
  `naturalWidth`. Keep the same "write into the survey if different" step.
* File picking: no `<input type=file>`; the picker must still be limited to PNG/JPEG/WebP and
  must still surface the same three server-side error strings (or local equivalents with the
  **same wording**) and the same duplicate-name refusal.
* Toasts, dialogs and the macOS banner: the banner is dropped (§2.3). Toasts/dialogs need an
  ArkUI equivalent with the same text, one-at-a-time behaviour and the "Report this" action.

Do **not** carry over: `localStorage` migration, SSE (`/api/events`) if the port has no server,
the `#heatmaps`/`#settings` anchor links (use in-app navigation with the same labels),
`window.devicePixelRatio` clamping if the platform has no equivalent, and the macOS helper.

---

## 15. Interaction rules that are easy to get wrong (short list)

1. With a popup open, an empty-plan click **only closes it**; the *next* click measures.
2. APs are hit-tested (and painted) **before** points; AP hit targets are square (Chebyshev).
3. A drag never measures/selects; both the viewport and the marker drag set their own
   "swallow the next click" flag, reset on the next pointer-down.
4. Marker sizes divide by zoom, so they are screen-constant; recomputing them without `/zoom`
   makes dots grow when zooming.
5. `Fit to view` is disabled at 100% (same condition as zoom-out).
6. Plain wheel scrolls the page; only Ctrl/⌘+wheel zooms.
7. Arrow-key panning is a no-op at zoom 1 and requires the frame itself (not a child) focused.
8. Placing an access point is allowed **while a measurement runs**; the click then places a
   marker instead of selecting/measuring.
9. Access point names/notes save on blur (Enter just blurs), trimmed, 60/500 chars, empty
   note deletes it; an empty name renders as "Access point".
10. The zoom is never persisted; it resets on floor-plan change because the reset key is the
    image path, and the survey/selection are also keyed by that path.

---

## 16. Explicitly unclear / not settled by the code

These are gaps in the source, listed so the port does not invent behaviour:

1. **No byte-size limit** on uploads anywhere in the reviewed code (§4.2); whether Next or the
   desktop shell imposes one is not visible here.
2. **`ACCESS_POINTS_MAX = 100` is not enforced client-side** on placement (§9.2); only the
   server rejects the 101st. The exact user-visible result (a destructive toast) is inferred
   from `GlobalSettings.tsx:166-172`, not from a test.
3. **Hover tooltips** are native `title` attributes, so their rendering (delay, styling) is
   browser-determined; the spec quotes the text, not a tooltip design.
4. **Toast auto-dismiss timing** comes from Radix's default duration (the app passes none);
   the app's own `TOAST_REMOVE_DELAY` is 1 000 000 ms, which is not a visible dwell time.
5. **The `→ "Report this"` flow** opens the app's own report dialog
   (`src/components/help/ReportProblemDialog.tsx`, `report-store.ts`); its contents were out of
   scope here, so the port needs a separate spec for it.
6. **`markerSizes` on very large plans**: the `0.008 * imageWidth` / `0.012 * imageWidth` terms
   grow markers with image width; the intent is stated in the comment
   (`Floorplan.tsx:63-69`) but there is no test pinning an upper bound.
7. **What "ready" means on a first frame**: `ready = !!image && availWidth > 0`; the frame is
   `hidden` until then, so there is a brief moment where the plate has no frame. The port
   should keep the layout stable, but the exact placeholder height during that frame is
   whatever the hidden frame would have been (its width/height are computed already).
8. **Kit / colour values under `.dark`** are given in §preamble; the Floorplan tab is not
   dark-mode-specific, but every token above has a dark twin in `globals.css:175-214`, and the
   canvas itself is always white (`ctx.fillStyle = "#ffffff"`), i.e. the plan is never
   re-tinted in dark mode.
