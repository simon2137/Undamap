# HEAT MAP TAB + RENDERING — EXACT PORT SPECIFICATION (Next.js/WebGL → HarmonyOS ArkTS/Canvas)

Status: implementation-ready specification, derived only from the source listed in §0.2 (no
guessing; every claim is cited as `path:line`). One behaviour that cannot be read off the source —
the final WebGL→2D-canvas hand-off — was **verified empirically** against the committed reference
screenshot; see §3.5 and Appendix D.

Language in this document: "MUST" = required for a faithful port, "SHOULD" = strongly recommended,
"MUST NOT" = would change the picture.

---

## 0. Ground rules

### 0.1 Source tree

All paths below are relative to the upstream checkout root, which in this workspace is
`D:\dsh\wifi-heatmapper\reference\upstream\` (the repo was moved here from
`D:\dsh\wifi-heatmapper\git-upstream\`; contents and line numbers are unchanged). Line numbers are
1-based and refer to that checkout.

### 0.2 Files that define this tab (all of them read in full)

| Purpose | File |
| --- | --- |
| The tab itself | `src/components/Heatmaps.tsx` (870 lines) |
| One rendered tile | `src/components/HeatmapImage.tsx` |
| Enlarge dialog | `src/components/HeatmapModal.tsx` |
| "Colours and opacity" dialog | `src/components/HeatmapLookSettings.tsx` |
| Per-map colour scale control | `src/components/HeatmapScaleControl.tsx` |
| "Labels" section | `src/components/ReadingLabelSettings.tsx` |
| Gradient (colour stop) editor | `src/components/GradientEditor.tsx` |
| Radius slider | `src/components/Slider.tsx` |
| Number input | `src/components/NumberField.tsx` |
| Form row / help popover | `src/components/FormRow.tsx`, `src/components/PopoverHelpText.tsx` |
| Tabs shell | `src/components/layout/AppShell.tsx` |
| WebGL entry | `src/app/webGL/renderers/mainRenderer.ts` |
| Background layer | `src/app/webGL/renderers/layers/imageLayerRenderer.ts` |
| Heat layer | `src/app/webGL/renderers/layers/heatmapLayerRenderer.ts` |
| Full-screen texture helper | `src/app/webGL/renderers/helpers/drawFullScreenTexture.ts` |
| LUT texture | `src/app/webGL/renderers/textures/createGradientLUTTexture.ts` |
| Shaders | `src/app/webGL/shaders/heatmapFragmentShader.ts`, `fullscreenQuadVertexShader.ts`, `fullscreenTextureFragmentShader.ts` |
| GL utilities | `src/app/webGL/utils/webGLUtils.ts`, `webGLDefaults.ts` |
| Value range / scales | `src/lib/heatmap-scale.ts` |
| Label text / font size | `src/lib/heatmap-label.ts` |
| Colour maths | `src/lib/utils-gradient.ts` |
| Radius maths | `src/lib/radiusCalculations.ts` |
| Formatting / SNR | `src/lib/utils.ts` (`metricFormatter`, `percentageToRssi`, `snrOf`, `validNoise`) |
| Number grid (server-side mirror of the shader) | `src/lib/heatmap-grid.ts` |
| Access-point marker drawing | `src/lib/access-points.ts` |
| Download helper | `src/lib/downloadImage.ts` |
| Defaults | `src/lib/survey-defaults.ts`, `src/components/GlobalSettings.tsx` |
| Types | `src/lib/types.ts` |
| "Does this point have a speed reading" | `src/lib/measurement-mode.ts` (`hasSpeedData`) |
| Persistence schema | `src/lib/schema.ts` |
| Zoom/pan in the enlarge dialog | `src/components/ZoomPanViewport.tsx`, `src/hooks/useZoomPan.ts`, `src/lib/zoom-pan.ts` |
| Reference screenshots (ground truth) | `docs/images/heatmaps.png`, `docs/images/heatmap-reading-labels.png` |

`src/components/ThemeToggle.tsx` is **not** referenced by `Heatmaps.tsx` or any file in this list, and
dark mode does not change any rendered pixel: the exported image and every canvas colour in it are
hard-coded (`#ffffff`, `#14181f`, `#6b7280`, `rgba(20,24,33,·)`), and the tile wrapper is `bg-white`
(`HeatmapImage.tsx:12`). A port MUST NOT theme the map image.

### 0.3 One-paragraph summary of what the tab does

`Heatmaps.tsx` decides which maps the user wants (§2), collects each map's point values (§3.2),
resolves each map's value range (§4.1), then for every map builds **one PNG image**
`W+2·margin+legendWidth` × `H+2·margin+captionH` pixels: white background, the floor plan
(`W`×`H`, floor-plan pixels) with the inverse-distance-weighted heat layer composited on it, an
optional per-point reading label, optional access-point markers, a vertical colour legend to the
right of the plan, and a caption line underneath. The map grid shows those PNGs as `<img>`; the user
can enlarge one (dialog) or download one (one PNG per map — there is **no** combined export).

---

## 1. Layout of the Heat maps tab

### 1.1 The tab in the app shell

* Tab id `heatmaps`, label **"Heat maps"**, in the header's tab strip
  (`src/components/layout/AppShell.tsx:23`), rendered by
  `<Tabs.Content value="heatmaps">` (AppShell.tsx:139). The active tab lives in `location.hash`
  (`#heatmaps`), so deep-link/reload must restore it (AppShell.tsx:31-51).
* Header also carries: floor-plan picker, "Upload your floor plan", the measuring mode select,
  "Points" count, "Last measured" time (AppShell.tsx; out of scope here except that the tab is
  mounted inside it). In the reference screenshot the strip is:
  `Wi-Fi Heatmapper | Floor plan | Heat maps | Survey points 24 | Settings`, right side
  `Mock data`, sun (theme), info (i), feedback icon.

### 1.2 Tab header (inside the tab)

`Heatmaps.tsx:620-627`, root container is `space-y-4`:

| Element | Copy (verbatim) | Classes |
| --- | --- | --- |
| `<h1>` | `Heat maps` | `text-lg font-semibold` |
| `<p>` | `Adjust the radius until the spots grow together, then download the maps you need.` | `text-sm text-muted-foreground` |

### 1.3 Two-column frame

`Heatmaps.tsx:629-630`: `div.grid.gap-6.lg:grid-cols-[16rem_minmax(0,1fr)]`, i.e. a fixed 16 rem
(256 px) sidebar and a fluid content column; gap 1.5 rem (24 px). Below `lg` it is one column.
The `<aside>` is `space-y-6 lg:sticky lg:top-30 lg:self-start` (sticks 7.5 rem below the viewport top
while the gallery scrolls).

The gallery column is `div.grid.gap-5` + (`wanted.length <= 1` → `grid-cols-1`, else
`md:grid-cols-2 2xl:grid-cols-3`) and carries `data-testid="heatmap-gallery"`
(`Heatmaps.tsx:787-795`). Gap between tiles: 1.25 rem (20 px).

### 1.4 Sidebar controls, in exact top-to-bottom order

Everything below is inside `<aside className="space-y-6 …">` (Heatmaps.tsx:630-785).

#### 1.4.1 "Show" block (`Heatmaps.tsx:631-687`)

1. `<h2 className="mb-1.5 text-sm font-medium">` → **"Show"**.
2. Checkbox rows for the *single-map* metrics, in `testTypes` order
   (`{signalStrength, snr, tcpDownload, tcpUpload, udpDownload, udpUpload}`, `types.ts:58-65`), i.e.:
   * `metric-signalStrength` → label **"Signal strength"**
   * `metric-snr` → label **"Signal-to-noise ratio"**; **disabled** when `!hasNoise` (§2.2)
3. If `!hasNoise && points.length > 0`: a note, `data-testid="snr-unavailable"`,
   `mt-1 text-xs text-muted-foreground`:
   > `Signal-to-noise ratio needs noise readings. macOS and some Linux Wi-Fi drivers report them; Windows does not.`
4. **Speed** sub-block (`Heatmaps.tsx:655-686`):
   * If `hasSpeed`: `<h3 className="mb-1 mt-3 text-xs font-medium text-muted-foreground">` →
     **"Speed"**, then checkbox rows `metric-tcpDownload` → **"Download speed"**,
     `metric-tcpUpload` → **"Upload speed"**, `metric-udpDownload` →
     **"Fixed-rate download (UDP)"**, `metric-udpUpload` → **"Fixed-rate upload (UDP)"**.
   * Else, if `points.length > 0`: one paragraph, `data-testid="speed-maps-off"`,
     `mt-3 text-xs text-muted-foreground`, made of text + a link + text:
     * when `settings.measureSpeed` is true:
       > `Speed maps appear once a point has a speed reading. None has one yet: check the speed setup in `
       > [`Settings`] (link, `href="#settings"`, `class="prose-link"`)
       > `.`
     * otherwise:
       > `This survey measures signal only. To add speed maps, choose Signal and speed in `
       > [`Settings`] (same link)
       > `.`
   * Else (no points at all) nothing is shown.

Checkbox row template (`checkboxRow`, `Heatmaps.tsx:586-615`) — used by all three checkbox groups:
`<label class="flex items-center gap-2.5 rounded-md py-1 text-sm">` + (`disabled` →
`cursor-not-allowed text-muted-foreground`, else `cursor-pointer`) + Radix `Checkbox`
(`h-4 w-4 rounded-sm border border-input bg-surface`; checked: `bg-brand border-brand
text-brand-foreground` with a 16 px check glyph, `ui/checkbox.tsx:16`) + `<span>{label}</span>`
+ optional `<span className="ml-auto text-xs text-muted-foreground">{note}</span>`.
Row height: text-sm (14 px) with `py-1`.

#### 1.4.2 "Speed detail" block — conditional (`Heatmaps.tsx:689-704`)

Rendered only when `anyIperfSelected` = `hasSpeed && selectedMetrics.some(m => !singleMapProperty[m])`
(Heatmaps.tsx:583-584).

* `<h2 className="mb-1.5 text-sm font-medium">` → **"Speed detail"**
* One checkbox row per `testProperties` entry except `signalStrength`, in `testProperties` order
  (`bitsPerSecond, jitterMs, lostPackets, retransmits, packetsReceived`; `types.ts:44-52`):
  | test id | label (verbatim) | note (verbatim, rendered right-aligned) |
  | --- | --- | --- |
  | `property-bitsPerSecond` | `Speed (Mbps)` | — |
  | `property-jitterMs` | `Jitter, delay variation (ms)` | `fixed rate` |
  | `property-lostPackets` | `Lost packets` | `fixed rate` |
  | `property-retransmits` | `Resent data (retransmits)` | `download` |
  | `property-packetsReceived` | `Packets received` | `fixed rate` |

Notes come from `propertyNotes` (`Heatmaps.tsx:72-77`). None of these rows is disabled: a property
that a metric does not have simply produces no map (§2.3).

#### 1.4.3 "Colour scales" accordion (`Heatmaps.tsx:706-756`)

Radix single/collapsible accordion, one item with `className="border-b-0"`:

* Trigger: `className="py-0 text-sm font-medium"`, `data-testid="colour-scales-toggle"`,
  text **"Colour scales"**, plus a 16 px chevron on the right that rotates 180° when open
  (`ui/accordion.tsx:31-37`). The component's base row classes are `flex flex-1 items-center
  justify-between py-4` + `hover:underline`; the `py-0` above removes the vertical padding.
* Content: `className="space-y-4 pt-3"`, `aria-label="Colour scale settings"`; wrapper adds
  `pb-4 pt-0`.
* For each **selected metric** (`selectedMetrics.map`, Heatmaps.tsx:718-753), in selected order:
  * skip the metric when `wanted.filter(w => w.metric === metric)` is empty;
  * container `div.space-y-3`;
  * `<h3 className="text-xs font-medium text-muted-foreground">` = `metricTitles[metric]`
    (`"Signal strength"`, `"Signal-to-noise ratio"`, `"Download speed"`, `"Upload speed"`,
    `"Fixed-rate download (UDP)"`, `"Fixed-rate upload (UDP)"`);
  * one `HeatmapScaleControl` per map of that metric, `key={floorplanImageName + "-" + w.key}`
    (remounts when the floor plan changes), `data-testid="scale-<HeatmapKey>"`; full spec in §6.

#### 1.4.4 "Colours and opacity" button (`Heatmaps.tsx:758`, `HeatmapLookSettings.tsx`)

* Outline button, size `sm`, `className="w-full justify-start"`, `data-testid="heatmap-look-open"`,
  16 px palette icon, text **"Colours and opacity"**.
* Opens a dialog (`max-w-xl` = 36 rem) with:
  * Title **"Heat map colours"** (default `DialogTitle`: `text-lg font-semibold leading-none
    tracking-tight`); the description is `text-sm text-muted-foreground` (`ui/dialog.tsx:84-109`).
  * Description (verbatim):
    > `Green is good. The signal scale runs from 0% (no signal, -100 dBm) to 100% (-40 dBm). Speed maps use the same colours across their own range, or a fixed one set under Colour scales.`
  * `FormRow` **"Colour stops"** wrapping the `GradientEditor` (§1.5).
  * A `grid gap-4 sm:grid-cols-2` of two `FormRow`s (`FormRow` = label on top, control below,
    optional "i" help popover, `FormRow.tsx:45-70`):
    | id | label | help text (in the "i" popover) | control |
    | --- | --- | --- | --- |
    | `maxOpacity` | `Opacity at strongest` | `How much the heat map covers the floor plan where the signal is strongest. 0 is invisible, 1 is solid.` | `NumberField min=0 max=1 step=0.1` |
    | `minOpacity` | `Opacity at weakest` | `Opacity where the signal is weakest.` | `NumberField min=0 max=1 step=0.1` |
  * The dialog applies live: every change goes straight to `updateSettings`, and the maps behind
    re-render (§3.8). Values are persisted per survey.
  * The "i" helper is a circular 20×20 button (`aria-label="More information"`, 14 px info icon)
    that opens a 18 rem popover above-left of it (`PopoverHelpText.tsx:9-28`).

#### 1.4.5 "Labels" section (`ReadingLabelSettings.tsx`, mounted at `Heatmaps.tsx:760`)

* `<h2 className="mb-1.5 text-sm font-medium">` → **"Labels"**
* Row `flex items-center gap-2.5 text-sm`: `Switch` `id="show-point-values"`
  `data-testid="show-point-values"` + text **"Show readings at points"**.
  Switch visual: `h-6 w-11 rounded-full border-2 border-transparent`, checked `bg-brand`,
  unchecked `bg-input`, 20 px white thumb translating 20 px (`ui/switch.tsx:14-24`).
* Help paragraph `mt-1 text-xs text-muted-foreground`:
  > `Put each measurement's value on its spot, on the colour of its dot on the floor plan.`
  (The apostrophe is `&apos;` in JSX; plain `'` in the UI.)
* When `showPointValues` is true, a block `mt-3 space-y-3 border-t pt-3` with three controls, each a
  `LabelSlider` (`ReadingLabelSettings.tsx:6-52`) — row header `flex items-center justify-between
  gap-2 text-sm` with the label and a `tabular text-xs text-muted-foreground` read-out, then a Radix
  slider: track `h-1.5 grow rounded-full bg-secondary`, filled range `bg-brand`, thumb
  `h-4 w-4 rounded-full border-2 border-brand bg-white shadow-sm`; slider root is `h-5 w-full`:

  | test id | label | min | max | step | read-out | thumb aria-label |
  | --- | --- | --- | --- | --- | --- | --- |
  | `point-value-scale` | `Text size` | 40 | 160 | 5 | `{pointValueScale}%` | `Reading text size` |
  | `point-value-opacity` | `Background opacity` | 0 | 1 | 0.05 | `{Math.round(pointValueOpacity*100)}%` | `Reading background opacity` |
  | `point-value-colour` | `Text colour` (row is not a slider: a native `<input type="color">`, `h-9 w-12 rounded-md border bg-surface p-1`, `aria-label="Text colour"`) | | | | | |

  Defaults: scale `75`, opacity `0.5`, colour `#14181f` (`survey-defaults.ts:79-83`).

#### 1.4.6 Radius slider (`Heatmaps.tsx:762-767`, `Slider.tsx`)

* Container `space-y-2`, `data-testid="radius-control"`.
* Header `flex items-center gap-1.5`: `<label htmlFor="radius" className="text-sm font-medium">`
  **"Radius"**; then `PopoverHelper` with `aria-label="More information"` and this exact text:
  > `How far each measurement reaches. Increase it until neighbouring spots merge into one surface; decrease it to see more detail. The automatic value is based on how spread out your points are.`
  ; then `<span className="tabular ml-auto text-sm text-muted-foreground">` reading
  `{value} px{isAuto ? " (auto)" : ""}` — e.g. `225 px (auto)`.
* Slider: `min=10`, `max=800`, `step=10`, thumb `aria-label="Radius of each heat spot"`
  (`Slider.tsx:31-47`). The slider value **is** `settings.radiusDivider` (no transformation);
  `isAuto = settings.radiusDivider === null`; the thumb is shown at `settings.radiusDivider ??
  autoRadius` (Heatmaps.tsx:202-203, 763-765).
* When `!isAuto`, a link-style button `variant="link" size="sm" className="h-auto p-0 text-xs"`
  with text **"Back to automatic"** → `updateSettings({ radiusDivider: null })`
  (`Slider.tsx:48-57`, Heatmaps.tsx:766).
* **There is no "drag to 0 restores automatic" rule.** `docs/dev/architecture.md:376` still says
  "drag it to zero to restore the automatically calculated value", but the current code has
  `min={10}` (`Slider.tsx:34`), treats any finite `radiusDivider` as manual
  (`Heatmaps.tsx:203`, `heatmap-grid.ts:146-151`), and restores automatic only through
  "Back to automatic" (`null`). See §4.4 for what a stored `0` would do.

#### 1.4.7 Legend unit switch — conditional (`Heatmaps.tsx:769-778`)

Only when `selectedMetrics.includes("signalStrength")`: a `label.flex.items-center.gap-2.5.text-sm`
with a `Switch` (`id="signal-strength-percentage"`) and text
**`Signal legend in percent`** when `asPercentage`, else **`Signal legend in dBm`**.
This only changes the *legend/label* units; the map is always drawn from the % value (§4.1).

#### 1.4.8 Points-used counter (`Heatmaps.tsx:780-784`)

`<p className="text-xs text-muted-foreground">`, text =
`{enabledPoints.length} of {points.length} point{points.length === 1 ? "" : "s"} used` +
(`, rendering` while a render pass is in flight).
Examples: `24 of 24 points used`, `23 of 24 points used`, `0 of 1 point used`,
`24 of 24 points used, rendering`. Note the plural is keyed on the **total** count.

### 1.5 GradientEditor (inside the "Colours and opacity" dialog)

`GradientEditor.tsx`. A `Gradient` is `Record<number, string>` — stop position `0..1` →
`"rgba(r, g, b, a)"` (`types.ts:69`). Stops are rendered sorted ascending by position
(`sortedStops`, GradientEditor.tsx:21-26).

1. A 20 px (`h-5`) preview strip, `rounded-md border`, background
   `gradientToCss(gradient)` = `linear-gradient(to right, rgb(r g b) 0%, … , rgb(r g b) 100%)`
   (utils-gradient.ts:109-119). Alpha is ignored in this preview.
2. A caption row `tabular text-[11px] text-muted-foreground` with three labels, space-between:
   `0% (-100 dBm)`, `50% (-70 dBm)`, `100% (-40 dBm)`.
3. A header row `grid grid-cols-[5.5rem_3rem_5rem_1fr_2rem] items-center gap-2 text-xs
   text-muted-foreground`: `Position`, `Colour`, `Opacity`, empty, empty.
4. One row per stop, same grid, `key={pos}`:
   * `NumberField` `aria-label="Stop position"` `min=0 max=1 step=0.05`;
   * `<input type="color">` `aria-label="Stop colour"` (`h-9 w-12 rounded-md border bg-surface p-1`),
     value = `rgbaToHex(rgba)`;
   * `NumberField` `aria-label="Stop opacity"` `min=0 max=1 step=0.1`, value = the alpha of the stop;
   * a `tabular text-xs text-muted-foreground` sentence:
     `{Math.round(pos * 100)}% signal, about {percentageToRssi(pos * 100)} dBm`
     (note the literal `" signal, about "` with spaces, then the dBm number);
   * a ghost icon button `aria-label="Remove stop"`, `h-8 w-8`, X icon, **disabled when
     `stops.length <= 2`**.
5. Footer `flex gap-2`: outline `sm` button **"Add stop"** (plus icon) and ghost `sm` button
   **"Reset to default"** (rotate-ccw icon).
   * Add: inserts at the midpoint of the widest existing gap, rounded to 2 decimals
     (`Math.round(mid*100)/100`) with colour `"rgba(128, 128, 128, 0.6)"`.
   * Reset: `onChange(getDefaults("").gradient)` → the default gradient (§Appendix B.1).
   * Editing a stop's position deletes the old key and writes the new one; changing colour keeps the
     alpha and changing opacity keeps the colour (`hexToRgba(hex, a)` / `hexToRgba(hex, n)`).

The gradient feeds both the heat LUT (§3.7) and the reading-label chip colour (§5), and the LUT
ignores the gradient's alpha channel (App. B.1, `createGradientLUTTexture.ts:32-40`).

### 1.6 Gallery tiles

`Heatmaps.tsx:802-840`.

* When `points.length === 0`: a single `EmptyTile` (`Heatmaps.tsx:796-801`) with
  title **"No measurements yet"** and body
  **"Take a few measurements on the Floor plan tab and the heat maps appear here."**
  Every `wanted.map` entry renders `null` in that state.
* For a wanted map without a result yet: `SkeletonTile` (`Heatmaps.tsx:863-869`): a
  `aspect-4/3 animate-pulse rounded-md border bg-muted` block with `space-y-1.5` and the map title
  below (`text-sm font-medium`).
* For a wanted map with `src === null` (render failed / no data): `EmptyTile` with `title = w.title`
  and body one of (`Heatmaps.tsx:806-819`):
  * signal strength: `Could not render this map.`
  * SNR: `None of the points in use has a noise reading.`
  * any speed property: `None of the points in use has this measurement.`
  `EmptyTile` visual: `flex aspect-4/3 flex-col items-start justify-end rounded-md border
  border-dashed p-4`, title `text-sm font-medium`, body `mt-1 text-sm text-muted-foreground`.
* Otherwise a `<figure className="space-y-1.5" data-testid="heatmap-<HeatmapKey>">` containing
  `HeatmapImage` and a `<figcaption className="flex items-baseline justify-between text-sm">`
  with the map title (`font-medium`, left) and `{r.count} point{r.count === 1 ? "" : "s"}`
  (`tabular text-xs text-muted-foreground`, right). **This "N points" caption is the only
  per-map information in the DOM besides the image itself** (§8).

`HeatmapImage` (`HeatmapImage.tsx`):

* Wrapper `<figure className="group relative overflow-hidden rounded-md border bg-white">`.
* The image is a button (`aria-label="Enlarge {alt}"`, `block w-full`) containing
  `<img src={src} alt={alt} className="block w-full" />` — i.e. the PNG is **scaled by CSS to the
  tile width**, keeping its aspect ratio; its intrinsic size is the full image size from §3.1.
* A hover/focus overlay at the top-right (`right-2 top-2 flex gap-1`, hidden until
  hover/focus-within) with two 1.5-padded buttons `rounded-md bg-popover/90 p-1.5
  text-foreground shadow-float`:
  * `aria-label="Enlarge"` + `title="Enlarge"` (maximise icon) → opens the dialog;
  * `aria-label="Download PNG"` + `title="Download PNG"` (download icon) → `downloadImage(src,
    file)` with `file = alt.replace(/[^\w]+/g, "_") + ".png"` (§7).

### 1.7 Enlarge dialog (`HeatmapModal.tsx`)

* `Dialog` whose open state is driven by `enlarged !== null`; closing sets `null`; Escape and
  outside-click close it (Radix default).
* `DialogContent` classes: `max-h-[92vh] w-[min(96vw,1400px)] max-w-none overflow-auto p-4 sm:p-6`.
* Header `flex-row items-center justify-between gap-4 pr-8`:
  * `DialogTitle className="text-base"` = the map title;
  * outline `sm` button: download icon + text **"Download PNG"** → `downloadImage(src,
    alt.replace(/[^\w]+/g, "_") + ".png")`.
* Body: if `src` empty → `<p class="py-10 text-center text-sm text-muted-foreground">`
  **"No image to show."**; else a zoom/pan viewport:
  * `ZoomPanViewport` with `label = alt`, `testId="heatmap-viewport"`,
    `className="cursor-grab rounded-md bg-white"`, `role="group"`,
    `aria-roledescription="zoomable image"`, `aria-label="{alt}. Plus and minus zoom, 0 fits,
    arrow keys pan."`, tabbable, clipped (`overflow-hidden`).
  * The image is shown at its natural size, `origin-top-left`, transformed by
    `translate(offsetX, offsetY) scale(scale)`; a new `src` restarts at "fit".
  * Fit box: width = the available column width, height = `max(200, windowHeight * 0.92 - 110)`.
  * Zoom/pan controls overlay top-right (`absolute right-2 top-2`, bordered popover, `zoom-out`,
    a `min-w-11` centred percentage (`formatZoom`), `zoom-in`, `fit`), buttons 28×28 with
    `aria-label`s `Zoom out`, `Zoom in`, `Fit to view` and `title`s `Zoom out (-)`, `Zoom in (+)`,
    `Fit to view (0)`.
  * Gestures: drag to pan; ctrl/⌘+wheel or pinch zooms at the cursor; plain wheel scrolls the page;
    keys `+`/`-`/`0`/arrows when the frame is focused; a press that moves < 4 px (mouse) / 8 px
    (touch) is a click, and the click after a drag is swallowed.

### 1.8 Shared input components (behaviour to copy)

* `NumberField` (`NumberField.tsx`): keeps the typed text as a draft (so `"0."`, `""` are allowed
  while editing), reports `onChange` only for finite in-range numbers, resets the draft to the
  canonical value on blur (`type=number inputMode=decimal`, `className="tabular"`).
* Radix sliders: clicking on the track moves the thumb to that value; arrows/Home/End are keyboard
  steps of `step`; the value is always one of `min + k·step`.
* Switches/checkboxes commit immediately (no debounce) except the scale inputs (§6, 300 ms).

---

## 2. Which maps are shown, and when

### 2.1 Selection state (`Heatmaps.tsx:194-200`)

```
selectedMetrics   = ["signalStrength"]      // MeasurementTestType[]
selectedProperties= ["bitsPerSecond"]       // (keyof IperfTestProperty)[]
asPercentage      = true                     // signal legend in % (not dBm)
```

Both arrays are kept **in canonical order**, not insertion order: after every toggle they are sorted
by the key order of `testTypes` (`Heatmaps.tsx:560-569`) and `testProperties`
(`Heatmaps.tsx:571-581`). `toggleMetric`/`toggleProperty` add when absent, remove when present.

### 2.2 Feature availability (over **all** points, enabled or not)

| Flag | Definition | Used for |
| --- | --- | --- |
| `hasNoise` | `points.some(p => snrOf(p.wifiData) !== null)` (Heatmaps.tsx:182); `snrOf` = `rssi - noise` with `noise` a finite **negative** number and `rssi` non-zero and finite, else `null` (`utils.ts:60-90`) | disables the SNR checkbox, hides the SNR map, shows the `snr-unavailable` note |
| `hasSpeed` | `points.some(hasSpeedData)`; `hasSpeedData` = `point.iperfData` has any of `tcpDownload / tcpUpload / udpDownload / udpUpload` (`measurement-mode.ts:158-162`) | shows/hides the whole "Speed" checkbox group and the speed maps |
| `enabledPoints` | `points.filter(p => p.isEnabled)` (Heatmaps.tsx:177-180) | everything that is drawn, and the automatic radius |

### 2.3 The `wanted` list (order matters — it is the gallery order)

`Heatmaps.tsx:472-504`:

```
for (const metric of selectedMetrics) {            // canonical metric order
  const single = singleMapProperty[metric]         // signalStrength→"signalStrength", snr→"snr"
  if (single) {
    if (single === "snr" && !hasNoise) continue     // no noise anywhere: no SNR map
    push { key: heatmapKey(metric, single), metric, property: single, title: metricTitles[metric] }
  } else {                                         // tcpDownload | tcpUpload | udpDownload | udpUpload
    if (!hasSpeed) continue                        // no point has a speed reading: no speed maps
    for (const property of selectedProperties)
      if (getAvailableProperties(metric).includes(property))
        push { key: heatmapKey(metric, property), metric, property, title: speedMapTitle(metric, property) }
  }
}
```

* `heatmapKey` (`heatmap-scale.ts:10-16`): `signalStrength` / `snr` for the single maps, else
  `` `${metric}-${property}` `` (e.g. `tcpDownload-bitsPerSecond`, `udpUpload-jitterMs`).
* `getAvailableProperties` (`Heatmaps.tsx:89-103`):
  * `tcpDownload` → `bitsPerSecond`, `retransmits`
  * `tcpUpload` → `bitsPerSecond`
  * `udpDownload`, `udpUpload` → `bitsPerSecond`, `jitterMs`, `lostPackets`, `packetsReceived`
  * (anything else → `[]`)
  So selecting "Resent data (retransmits)" with only Upload/UDP metrics selected yields no map.
* Gallery title (`w.title`), also used as the `<img alt>` and the download file name:
  * single maps: `metricTitles[metric]` → **"Signal strength"**, **"Signal-to-noise ratio"**
  * `bitsPerSecond`: `` `${metricTitles[metric]} (Mbps)` `` → e.g. **"Download speed (Mbps)"**,
    **"Fixed-rate download (UDP) (Mbps)"**
  * other properties: `` `${metricTitles[metric]}: ${propertyTitles[property].toLowerCase()}` `` →
    **"Download speed: resent data (retransmits)"**,
    **"Fixed-rate download (UDP): lost packets"**,
    **"Fixed-rate upload (UDP): jitter, delay variation (ms)"**,
    **"Fixed-rate upload (UDP): packets received"** (`speedMapTitle`, Heatmaps.tsx:80-87).
    `propertyTitles` (`Heatmaps.tsx:63-70`): `Speed (Mbps)`, `Jitter, delay variation (ms)`,
    `Lost packets`, `Resent data (retransmits)`, `Packets received`, `Signal`.
* Consequences to reproduce: the SNR map can never be selected without noise readings; speed maps
  can never appear in a signal-only survey (`hasSpeed === false`) even if the metric is ticked
  (that is why the group is hidden); selecting a metric and no property yields no speed map at all.

### 2.4 Empty / failure states per map

* `points.length === 0` → one `EmptyTile` "No measurements yet" and no tiles (§1.6).
* A speed/SNR map whose data list is empty → `renderHeatmap` returns `{src: null, count: 0}`
  immediately (`Heatmaps.tsx:316-318`) → `EmptyTile` with
  `None of the points in use has this measurement.` / `None of the points in use has a noise reading.`
* A signal-strength map is **not** short-circuited when its data list is empty: it still renders the
  plan, the legend and a caption saying `0 points`, because the shader simply outputs nothing
  (`heatmapLayerRenderer.ts:36`) and the image is still assembled (`Heatmaps.tsx:313-456`).
* `W <= 1 || H <= 1` (missing dimensions) → `{src: null}` → `Could not render this map.` for signal.
* WebGL failure (throw) or no 2D context → `{src: null, count: data.length}` → `EmptyTile`.
* All of these are logged with `getLogger("Heatmaps")` (`logger.error("WebGL render failed: …")`,
  `"Failed to get 2D context"`); not user visible.

---

## 3. The rendering pipeline

### 3.1 Canvas sizes (floor-plan pixels, with **no** devicePixelRatio anywhere)

Let `W = settings.dimensions.width`, `H = settings.dimensions.height` (`Heatmaps.tsx:311-312`).
`dimensions` is the floor plan image's **natural pixel size**, written when the image loads
(`Floorplan.tsx:221-225`); the default survey has `{width:100, height:100}`
(`survey-defaults.ts:113`).

Derived constants (`Heatmaps.tsx:321-349`):

```
fontPx    = max(13, round(min(W, H) * 0.022))        // caption/legend font size
legendBar = round(fontPx * 1.8)                       // legend bar width
legendWidth = legendBar + fontPx * 7                  // reserved strip right of the plan
captionH  = round(fontPx * 2.2)                       // caption strip height
margin    = round(fontPx * 1.2)                       // white margin on all four sides
          // widened when reading labels are on, see §5.3
out.width  = W + margin*2 + legendWidth
out.height = H + margin*2 + captionH
glCanvas   = W × H                                    // the heat + floor-plan layer
```

Worked example (the reference screenshot, 1536×1024 plan): `fontPx 23`, `legendBar 41`,
`legendWidth 202`, `captionH 51`, `margin 28` → the PNG is **1794 × 1131**. That exact geometry was
confirmed against `docs/images/heatmaps.png` (plan begins 7 px into the white margin at scale
0.2586; legend bar starts exactly at the predicted x; see Appendix D).

**There is no `devicePixelRatio` and no CSS-size involvement.** `devicePixelRatio` in the app is
used only by the Floor plan tab's interactive canvas (`Floorplan.tsx:262`, `Math.min(3, …)`). The
heat map image is produced at 1 floor-plan pixel = 1 image pixel; the browser then scales the
`<img>` down to the tile width. So an ArkTS port MUST render at `W × H` (scaled by `margin`,
`legendWidth`, `captionH`), not at the on-screen size, and MUST NOT multiply by `vp2px`/density.
An ArkUI `Canvas` showing the result may be any size; the rasterisation target is the image
`out.width × out.height`.

### 3.2 Step 1 — collect the points for one map (order = draw order = shader loop order)

`getMetricValue` (`Heatmaps.tsx:207-228`) + `generateHeatmapData` (`Heatmaps.tsx:230-246`):

```
data = []
for (const p of settings.surveyPoints)              // survey file order, NOT sorted
  if (!p.isEnabled) continue                        // enabled only
  value = getMetricValue(p, metric, property)
  if (value === null) continue                      // "no reading" (a measured 0 IS a reading)
  data.push({ x: p.x, y: p.y, value, signalStrength: p.wifiData.signalStrength })

getMetricValue:
  metric === "signalStrength" → p.wifiData.signalStrength          // always the %, never dBm
  metric === "snr"            → snrOf(p.wifiData)                  // null unless rssi & noise known
  else (a speed test)         → t = p.iperfData?.[metric]
                                if (!t) null                        // the test did not run
                                v = (property && property !== "snr") ? t[property] : t.bitsPerSecond
                                finite(v) ? v : null
```

Notes the port must keep:

* Values are in **raw measurement units**: percent for signal, dB for SNR, **bits per second** for
  every throughput property, ms for jitter, count for the rest (§4.1 converts to display units).
* `x`, `y` are floor-plan pixels of the measurement spot, and they are used **unchanged** as the
  heat canvas coordinates — no scaling, no aspect correction, no DPR.
* `signalStrength` on each datum is the point's Wi-Fi signal **percent**, independent of the map
  being drawn; it is only used for the reading-label chip colour (§5).
* SNR is a *derived* value (`rssi - noise`); `noise` must be a finite negative number
  (`utils.ts:60-64`), `rssi` non-zero.
* For a speed map, a point whose test ran but measured `0` is included with value `0`.

### 3.3 Step 2 — the heat layer (WebGL shader, must be reproduced pixel-exactly on the CPU)

Inputs: `points` (= `data`), `gradient`, `valueRange` = `{min,max}` in raw units (§4.1),
`influenceRadius` = `radius` in floor-plan pixels (§4.4), `minOpacity`, `maxOpacity`, `width=W`,
`height=H` (`mainRenderer.ts:25-62`, `heatmapLayerRenderer.ts:28-68`).

Two GL layers are drawn into a `W × H` canvas with `alpha: true` and blending enabled
`gl.enable(BLEND); gl.blendFunc(SRC_ALPHA, ONE_MINUS_SRC_ALPHA)` (`webGLUtils.ts:75-85`). The
drawing buffer starts fully transparent (a fresh canvas per render) and is never explicitly cleared.

**2a. The background layer** (`imageLayerRenderer.ts:35-51`, `drawFullScreenTexture.ts`):

* Loads `backgroundImageSrc` = `settings.floorplanImagePath` (a URL of the form
  `/api/media/<encodeURIComponent(floorplanImageName)>`, `media-url.ts`) into an `Image`
  (`crossOrigin="anonymous"`), uploads it with `UNPACK_FLIP_Y_WEBGL = true`, texture params
  `MIN/MAG = LINEAR`, `WRAP_S/T = CLAMP_TO_EDGE` (`webGLDefaults.ts`), and draws it across the
  whole viewport with a full-screen quad. Net effect on screen: **the floor plan is stretched to
  exactly `W × H`**, upright, y down, no letterboxing and no aspect preservation.
* The texture is cached per renderer instance — but a new renderer is created for every map render
  (`Heatmaps.tsx:362`), so the image is re-fetched/re-decoded per map render. (Port note: cache it
  once per floor plan; visually identical.)
* If `backgroundImageSrc` is falsy (no floor plan chosen) this layer is skipped and the buffer stays
  transparent there — see the derived formula in §3.5.2.

**2b. The heat layer** (`heatmapFragmentShader.ts`, `heatmapLayerRenderer.ts`) on top of it:

* `u_power = 3` (hard-coded, `heatmapLayerRenderer.ts:56`), `u_radius = influenceRadius`,
  `u_minOpacity`, `u_maxOpacity`, `u_resolution = (W,H)`, `u_pointCount = points.length`.
* Point data uploaded as `Float32Array` triples `(x, y, (value - min) / span)` with
  `span = max - min`; **the scaling happens in JS double precision, and the scaled value is NOT
  clamped** (`heatmapLayerRenderer.ts:39-48`). If `!(span > 0)` or `span` is not finite it throws
  `RangeError("Heatmap valueRange must have finite min < max")` → that map becomes an `EmptyTile`.
* Empty point list → `draw()` returns immediately, nothing is drawn (`heatmapLayerRenderer.ts:36`).
* The fragment loop, exactly (`heatmapFragmentShader.ts:29-81`). For output pixel centre
  `pixel = (px, py)` — **see the +0.5 rule below**:

```
weightedSum = 0
weightTotal = 0
for i in 0 .. pointCount-1:                     # the point order from §3.2
    point = points[i].xy
    value = points[i].z                          # scaled to 0..1 (may be <0 or >1)
    diff  = pixel - point
    distSq = dot(diff, diff)
    if distSq < 1e-6:                            # "on the point": take its value and stop
        weightedSum = value
        weightTotal = 1.0
        break
    if distSq > u_radius * u_radius: continue    # outside the influence radius: no weight
    weight = 1.0 / pow(distSq, u_power * 0.5)    # = 1 / dist^3
    weightedSum += weight * value
    weightTotal += weight

if weightTotal == 0.0: discard                   # leave the background pixel untouched
signal     = weightedSum / weightTotal
normalized = clamp(signal, 0.0, 1.0)             # clamp AFTER interpolating
color      = LUT_sample(normalized)              # §3.7, bilinear 256-entry LUT, .rgb only
alpha      = mix(u_minOpacity, u_maxOpacity, normalized)   # = min + (max-min)*normalized
write vec4(color, alpha) with SRC_ALPHA / ONE_MINUS_SRC_ALPHA
```

**The +0.5 pixel-centre rule (important, easy to get wrong).** The fragment's varying is
`v_uv = (x_ndc*0.5+0.5, -y_ndc*0.5+0.5)` (`fullscreenQuadVertexShaderFlipY`,
`fullscreenQuadVertexShader.ts:20-27`), and the shader computes
`pixel = v_uv * u_resolution` (`heatmapFragmentShader.ts:31`). Evaluated at fragment centres this
gives `pixel = (col + 0.5, row + 0.5)` with `row` counted from the **top** of the image (the flip
makes `v_uv.y = 0` at the top). Therefore:

* For canvas pixel `(col, row)`, the IDW distance is measured to `(col + 0.5, row + 0.5)`.
* Points sit at integer floor-plan coordinates, so `distSq < 1e-6` (the "exact hit" branch)
  practically **never fires** in the web app — a port must sample at `+0.5` too, otherwise every
  measurement gets a hard single-pixel dot with its exact value.
* The flip also means the heat layer and the background layer end up in the same orientation
  (y down); do **not** flip again when porting. The two shader variants + `UNPACK_FLIP_Y_WEBGL`
  cancel out.

**Numeric types**: shader uses `highp float` when available else `mediump` (`heatmapFragmentShader.ts:12-16`);
point values arrive as float32 while the `(value-min)/span` scaling was done in float64. A float64
CPU implementation is at least as accurate and is what the port SHOULD use.

### 3.4 Step 3 — the 2D composition (`Heatmaps.tsx:347-450`)

`out` is a fresh 2D canvas of `out.width × out.height`. Operations, in this order (this order is the
z-order and MUST be kept):

1. `ctx.fillStyle = "#ffffff"; ctx.fillRect(0, 0, out.width, out.height)` — opaque white base.
2. `ctx.drawImage(glCanvas, margin, margin)` — the `W × H` GL result at 1:1, no smoothing
   rescaling (same size), at the plan origin `(margin, margin)`.
3. Plan outline: `ctx.strokeStyle = "rgba(20,24,33,0.15)"`, `ctx.lineWidth = 1`,
   `ctx.strokeRect(margin + 0.5, margin + 0.5, W - 1, H - 1)` (the half-pixel offset keeps the 1 px
   line crisp).
4. Reading labels, if `settings.showPointValues` (§5).
5. Access-point markers, always, after the labels (`Heatmaps.tsx:403-409`): for each
   `settings.accessPoints`, `drawAccessPointMarker(ctx, margin + ap.x, margin + ap.y,
   apSize = fontPx * 1.7, { label: accessPointName(ap), font: Math.round(fontPx * 0.8) })`
   — see §8.4 for the marker's geometry.
6. The legend, right of the plan (§8.1).
7. The caption line under the plan (§8.2).
8. `out.toDataURL()` → `"data:image/png;base64,…"` (default PNG), stored as the tile's `src`.

### 3.5 Step 4 — the GL→2D hand-off: **an extra white veil (verified)**

This is the one part not visible in the source, because it is the browser's canvas semantics.

`createWebGLContext` asks for `{ alpha: true }` and does **not** pass `premultipliedAlpha`, so the
drawing buffer keeps WebGL's default `premultipliedAlpha: true` (`webGLUtils.ts:78`). Consequences
the port must reproduce:

**3.5.1 With a floor plan (the normal case).** Let `bg` be the plan pixel (opaque, alpha 1),
`c` the LUT colour, `α` the shader alpha. Blending writes, for all four channels,

```
buffer.rgb = c*α + bg*(1-α)
buffer.a   = α*α + 1*(1-α) = 1 - α + α²
```

and `drawImage` composites that premultiplied buffer onto the opaque white `out` canvas:

```
out.rgb = buffer.rgb + 255*(1 - buffer.a)
        = c*α + bg*(1-α) + 255*(α - α²)        ← the veil
```

`(α - α²)` peaks at 0.25 when α = 0.5 → **up to 64 levels of white**. With the default
`minOpacity 0.2` … `maxOpacity 0.7` the term therefore never drops below `255·0.16 ≈ 41` levels
(α = 0.2) and never exceeds 64; on the reference map it averaged 61 levels over the drawn area. It
is the reason the map looks "washed out" in the reference screenshot; ignoring it changes the
colours dramatically.

**This formula was verified against `docs/images/heatmaps.png`** by reconstructing the whole
pipeline from source for that exact survey (24 synthetic points, default gradient, auto radius
225 px): the plan-region mean came out `(151.0, 215.9, 98.9)` observed vs `(151.5, 216.1, 99.2)`
predicted **with** the veil (errors 0.5/0.1/0.3 of 255) and `(92.3, 157.6, 38.2)` **without** it
(errors 59/58/61). For the strong-signal core (`normalized > 0.9`): observed
`(94.8, 255.0, 96.7)` vs `(95.0, 255.0, 96.9)` with the veil. Details in Appendix D.

Where the shader discards (`weightTotal == 0`) nothing is written, so the pixel is the bare floor
plan (`bg`, alpha 1) — no veil.

**3.5.2 Without a floor plan** (`floorplanImagePath === ""`, the default survey): the buffer starts
`(0,0,0,0)` and gets `buffer.rgb = c*α`, `buffer.a = α²` (from `0 + 0*(1-α)`… precisely
`α*α + 0`), hence

```
out.rgb = c*α + 255*(1 - α²)
```

Derived from the same two rules; not covered by the screenshot check, so treat it as
"algebraically implied" rather than "observed".

**3.5.3 Quantisation.** The GL buffer is RGBA8 and the blend is applied in 8 bits per stage. To
match the reference within ≤1 level:

```
r1 = round8(c*α + bg*(1-α))                    # buffer.rgb, 8-bit
a1 = 1 - α + α*α                               # buffer.a (float; equivalently round8(255*a1)/255)
out = round8(r1 + 255*(1-a1))                  # / clamp 0..255
```

Round-half-up with clamping (`min(255, max(0, floor(v + 0.5)))`) reproduced the screenshot to
0.1–0.5 of 255 on average. `discard` pixels are simply `bg` (no rounding needed).

### 3.6 Render scheduling, caching and the "rendering" flag (`Heatmaps.tsx:518-550`)

* The effect runs whenever `wanted`, `renderHeatmap` (its dependency list: dimensions, gradient,
  opacities, label settings, floor plan path/name, access points, radius, `asPercentage`,
  `enabledPoints`) or `settings.heatmapRanges` change.
* `setRendering(true)`; then, **sequentially in `wanted` order**:
  `range = resolveHeatmapRange(w.property, values, settings.heatmapRanges?.[w.key])`
  (`values` = the map's raw values, passed only for the automatic max); then the per-map cache
  (`renderCache`, `Heatmaps.tsx:508-516`) is consulted: an entry `{min, max, result}` is reused when
  `entry.min === range.min && entry.max === range.max`, otherwise `renderHeatmap` is started and the
  promise stored. Each result is awaited before the next map is started.
* After the loop: `setHeatmaps(next)` (one state update — tiles appear together, they do **not**
  stream in one by one) and `setRendering(false)`.
* The whole cache is dropped whenever `renderHeatmap`'s identity changes (i.e. any drawing input
  changed) — so changing one map's scale must not re-render the others (an e2e test asserts the
  WebGL context count stays 0 during typing and becomes exactly 1 afterwards,
  `e2e/heatmaps-and-points.spec.ts:289-320`).
* A cancelled/unmounted run returns early without clearing `rendering`; harmless.
* `updateScale` (`Heatmaps.tsx:552-556`) writes the whole `heatmapRanges` object with the new scale
  for that key (a shallow merge over the previous settings object).

### 3.7 The colour LUT (256 samples, bilinear, alpha ignored)

`createGradientLUTTexture.ts`:

```
lutData = Uint8Array(256*4)
for i in 0..255:
    color = getColorAt(i / 255, gradient)        # §4.5
    lut[i*4+0] = color.r                         # already an integer (see interpolateColor)
    lut[i*4+1] = color.g
    lut[i*4+2] = color.b
    lut[i*4+3] = round(color.a * 255)            # stored, but the shader only reads .rgb
texture: 256 × 1, RGBA8, MIN/MAG = LINEAR, WRAP_S/T = CLAMP_TO_EDGE
```

* The shader samples `texture2D(u_lut, vec2(normalized, 0.5))` and takes `.rgb`; the alpha channel
  of the gradient is **discarded** — opacity comes only from `mix(minOpacity, maxOpacity, n)`.
* `getColorAt` clamps its input to `0..1` and returns the **lowest** stop for values below it and
  the highest for values above (see §4.5), with `Math.round` on r/g/b and a *linear* alpha.
* Bilinear sampling on a 256-wide texture, with `u = normalized`:
  `t = 256*u - 0.5`, clamp `t` to `[0,255]`, `i0 = floor(t)`, `f = t - i0`,
  `c = lut[i0]*(1-f) + lut[i0+1]*f`, and for `t == 255` use `lut[255]` (CLAMP_TO_EDGE).
  Do **not** use `u*255`; that shifts every colour stop by half a texel.
* The LUT is rebuilt per render from the current gradient (the texture is created in
  `createHeatmapLayerRenderer`, i.e. per map render).

### 3.8 Layers summary

| Layer | Where | Blend |
| --- | --- | --- |
| opaque white base | 2D canvas, whole image | source |
| floor plan | GL buffer, full `W × H` (stretched) | `SRC_ALPHA / ONE_MINUS_SRC_ALPHA` over transparent |
| heat colour+alpha | GL buffer on top of the plan | `SRC_ALPHA / ONE_MINUS_SRC_ALPHA`, `discard` where no weight |
| GL result → 2D canvas | `drawImage` at `(margin, margin)` | premultiplied `over` white (§3.5) |
| plan outline / labels / AP markers / legend / caption | 2D canvas | source-over |

---

## 4. Exact maths

### 4.1 Value range per map (`resolveHeatmapRange`, `heatmap-scale.ts:54-70`)

```
resolveHeatmapRange(property, values, scale):
  if (scale?.enabled === true && isValidHeatmapRange(scale, property)):
      factor = (property === "bitsPerSecond") ? 1e6 : 1
      return { min: scale.min * factor, max: scale.max * factor }     # display → raw
  if (property === "signalStrength") return { min: 0, max: 100 }      # always percent
  if (property === "snr")            return { min: 0, max: 50 }        # SNR_RANGE
  max = values.reduce((m, v) => finite(v) ? max(m, v) : m, 0)
  return { min: 0, max: max > 0 ? max : 1 }                            # automatic max
```

* Fixed scales are stored in **display units** (`HeatmapScale` = `{min,max,enabled}`, `types.ts:82-83`):
  Mbps, ms, counts, signal percent, SNR dB. Throughput multiplies by `1e6` on the way in.
* Automatic max = the **largest raw value in that map's data** (bits/s for throughput), falling back
  to `1` when the max is 0 (all zeros) so the range stays valid. It is per map, so two speed maps
  can have different maxima; the legend in the screenshot showed `778.41 Mbps` for the download map
  of a survey whose fastest measurement was exactly 778,410,000 bit/s.
* `isValidHeatmapRange` (`heatmap-scale.ts:29-51`) — the single source of truth for validity:
  `{min, max}` numbers, both finite, `min >= 0`, `max > min`, and `max <= 100` when
  `property === "signalStrength"`; plus, after scaling by `factor`, `rawMax > rawMin` (guards
  display values that collapse to the same float).
* `toDisplayRange(property, {min,max})` (`heatmap-scale.ts:73-79`) divides by the same factor; used
  by the scale controls (§6).

### 4.2 Scaled value for the shader

`scaled = (value - min) / span`, `span = max - min`, computed in double precision, **not clamped**
(`heatmapLayerRenderer.ts:39-48`). Clamping happens only after interpolation
(`heatmapFragmentShader.ts:71-72`), so a measurement outside a fixed scale still pulls its
neighbours before being clipped. A port MUST let `scaled` be `< 0` or `> 1`.

### 4.3 Influence radius

```
autoRadius = Math.round(calculateRadiusByBoundingBox(enabledPoints))    # Heatmaps.tsx:202
radius     = settings.radiusDivider ?? autoRadius                      # Heatmaps.tsx:203
```

`calculateRadiusByBoundingBox` (`radiusCalculations.ts:44-71`):

```
if (points.length === 0) return 30
minX/maxX/minY/maxY over ALL enabled points (not only those with this map's value)
width = maxX-minX; height = maxY-minY; area = width*height
if (area === 0) return 30
return Math.sqrt(area / (points.length * Math.PI)) * 2
```

then rounded. The same radius is used by every map on the tab, and it is computed from **all**
enabled points, so a map with few measurements still gets the survey-wide radius. Reference survey:
bounding box 1228 × 778 over 24 points → 225.13 → **225 px**, which is exactly the
`225 px (auto)` in `docs/images/heatmaps.png`.

`radiusDivider` semantics:

* `null` → automatic (the only "auto" state).
* any finite number → used verbatim as the pixel radius (no scaling, no clamping in this tab).
* Persistence: the lenient file schema accepts any finite number or null
  (`schema.ts:484`, `finite.nullable()`), the strict API patch requires a **positive** finite number
  or null (`schema.ts:577`), and the MCP allow-list accepts `1 … 10_000` rounded
  (`mcp/settings-allowlist.ts:56,101-107`). So a hand-edited survey file **can** contain
  `radiusDivider: 0`, which is *not* automatic: it would give `radius = 0`, no pixel can satisfy
  `distSq <= 0` except an exact hit, so the whole plan would come out blank (only the plan, the
  legend and the caption). Reproduce that literally; do not "fix" it to auto.
* The slider's own range is `10 … 800` step `10` (`Slider.tsx:34-36`), i.e. the UI cannot produce 0,
  and a stored value outside the range (e.g. `1200`) must still render with that value while the
  thumb sits at the clamped end.

### 4.4 Opacity

* `minOpacity` default `0.2`, `maxOpacity` default `0.7` (`survey-defaults.ts:115-116`); edited in
  the dialog as plain numbers in `[0,1]` step `0.1` (`HeatmapLookSettings.tsx:52-81`); schema
  clamps to `[0,1]` on load (`schema.ts:485-486`).
* Shader: `alpha = minOpacity + (maxOpacity - minOpacity) * normalized`
  (`heatmapFragmentShader.ts:79`). No clamping of the inputs beyond the schema.
* If `minOpacity > maxOpacity` the shader happily interpolates the other way (no guard in the code);
  the dialog allows it. Reproduce literally.

### 4.5 Colour lookup `getColorAt(value, gradient)` (`utils-gradient.ts:54-84`)

```
entries = Object.entries(gradient).map(([k,v]) => [Number(k), v]).sort((a,b) => b[0]-a[0])  # descending
v = min(1, max(0, value))
result = colour of the LAST entry (the lowest stop position)          # fallback / v below all stops
for i in 0 .. len-2:
    upper = entries[i][0]; lower = entries[i+1][0]
    if (lower <= v && v <= upper):
        f = (upper - v) / (upper - lower)
        result = interpolateColor(entry[i], entry[i+1], f)             # round each of r,g,b; linear a
        break
return result
```

`interpolateColor` (`utils-gradient.ts:38-49`): `r/g/b = Math.round(c1 + (c2-c1)*f)`, `a = c1.a + (c2.a-c1.a)*f`
(alpha is **not** rounded here; it is rounded only when written into the LUT, ×255).

Numbers are parsed with `rgbaStringToObject` (`utils-gradient.ts:13-24`),
`/rgba?\((\d+),\s*(\d+),\s*(\d+),?\s*([\d.]+)?\)/`: integers for r/g/b, missing alpha → 1, a
non-matching string → `{0,0,0,1}` (black). A port MUST parse the persisted strings the same way
(they are always `"rgba(r, g, b, a)"` from the editor, e.g. `"rgba(255, 0, 0, 0.6)"`).

### 4.6 Legend maths — see §8.1. Reading-label maths — see §5.

### 4.7 `blur` — **stored, never used**

`settings.blur` exists, defaults to `0.99` (`survey-defaults.ts:117`), is validated
(`schema.ts:487,580`), is copied by "copy settings" (`survey-ops.ts:28,58`) and is mentioned in the
MCP docs (`src/mcp/server.ts:458`), but:

* no component reads it (the "Colours and opacity" dialog has no blur control),
* it is not passed into `createHeatmapWebGLRenderer` (`Heatmaps.tsx:362-376` passes only
  `valueRange`, `influenceRadius`, `maxOpacity`, `minOpacity`, `backgroundImageSrc`, `width`,
  `height`),
* no shader or 2D code mentions blur.

So a port MUST ignore `blur` (keep persisting it for file compatibility, but draw nothing
differently). Do not invent a blur pass.

---

## 5. Reading labels (`showPointValues`)

`drawPointValues` (`Heatmaps.tsx:128-164`) — pure 2D text, no collision handling.

### 5.1 Text per point

`pointValueText(value, metric, property, asPercentage)` (`heatmap-label.ts:5-16`):

```
shown = (metric === "signalStrength" && !asPercentage) ? percentageToRssi(value) : value
return metricFormatter(shown, metric, property, asPercentage)
```

`metricFormatter` (`utils.ts:110-138`), in this precedence order:

| Condition | Output | Example |
| --- | --- | --- |
| `metric === "snr"` **or** `testType === "snr"` | `` `${Math.round(v)} dB` `` | `34 dB` |
| `metric === "signalStrength"` | `` `${Math.round(v)}%` `` when `asPercentage`, else `` `${Math.round(v)} dBm` `` | `73%` / `73 dBm` |
| `testType === "bitsPerSecond"` | `` `${(v/1e6).toFixed(2)} Mbps` `` | `778.41 Mbps` |
| `testType === "jitterMs"` | `` `${v.toFixed(4)} ms` `` | `3.4210 ms` |
| `testType` in `lostPackets`, `retransmits`, `packetsReceived` | `` Math.round(v).toString() `` | `12` |
| otherwise | `v.toFixed(2)` | `1.50` |

`percentageToRssi(p) = Math.round(-100 + (p/100)*60)` (`utils.ts:36-38`): 0 % → −100 dBm,
50 % → −70 dBm, 100 % → −40 dBm.

Note the double rounding for the dBm case (percentage→dBm rounds, then `metricFormatter` rounds
again) — harmless but reproduce it.

### 5.2 Font and chip geometry

```
font   = labelFontSize(fontPx, settings.pointValueScale)     # heatmap-label.ts:22-24
       = max(6, round(fontPx * scale / 100))                 # scale is a percent, default 75
padX   = round(font * 0.4)
padY   = round(font * 0.2)
ctx.font = `600 ${font}px ui-sans-serif, system-ui, sans-serif`   # weight 600
ctx.textAlign = "center"; ctx.textBaseline = "middle"
width  = ctx.measureText(text).width + padX * 2
height = font + padY * 2
```

For each datum, in `data` order:

1. `cx = offsetX + x`, `cy = offsetY + y` (offset = `margin` on both axes, so the point's own spot).
2. Chip: `ctx.roundRect(cx - width/2, cy - height/2, width, height, height/2)` — a full pill
   (corner radius = half the height) — filled with
   `rgba(<dotColour.r>, <dotColour.g>, <dotColour.b>, <pointValueOpacity>)` where
   `dotColour = getColorAt(signalStrength / 100, gradient)` and `signalStrength` is the **point's
   signal percentage** (§3.2), *not* the value plotted on this map. Alpha is formatted with
   `objectToRGBAString`, i.e. `a.toFixed(2)` (`utils-gradient.ts:31-33`).
3. Text: `ctx.fillStyle = settings.pointValueColor` (default `#14181f`, any `#rrggbb`),
   `ctx.fillText(text, cx, cy)`.

Default look: `fontPx 23` → `font = round(23*75/100) = 17`; `padX = 7`, `padY = 3`,
`height = 23`. Chips are drawn in data order, so later chips paint over earlier ones.

### 5.3 The margin is widened so chips are not clipped

`Heatmaps.tsx:326-345`:

```
margin = round(fontPx * 1.2)
if (showPointValues):
    # a throwaway 2D canvas is used to measure text with the label font
    widest = max over data of measureText(pointValueText(value, metric, property, asPercentage)).width
    padX   = round(font * 0.4)
    margin = max(margin, ceil(widest / 2 + padX + 2))
```

So a map with long labels (e.g. `778.41 Mbps`) gets a wider white margin on **all four sides**
(`out.width/height` grow accordingly). A port MUST do the same two-pass thing (measure first, then
size the canvas); if the ArkTS text metrics differ slightly, use the ArkTS-measured widths — the
formula is what matters.

### 5.4 Collision / overlap rules

**There are none.** Labels are drawn unconditionally at their point, may overlap each other, may
overflow onto the legend/caption area horizontally if a point is near the plan edge (only the
margin widening mitigates that), and are painted *before* access-point markers (so a marker badge
covers a chip). No leader lines, no decluttering, no priority. A port MUST NOT add any.

### 5.5 Interaction with the tile

`showPointValues` is baked into the PNG: toggling it re-renders every map. It is persisted per
survey (e2e test `heatmaps-and-points.spec.ts:54-106`).

---

## 6. Colour scale controls (per map)

`HeatmapScaleControl` (`HeatmapScaleControl.tsx`), mounted once per map in the "Colour scales"
accordion (§1.4.3), `data-testid="scale-<HeatmapKey>"`, container `space-y-2`.

### 6.1 Props (what the tab passes, `Heatmaps.tsx:727-750`)

| Prop | Value |
| --- | --- |
| `mapKey` | the map's `HeatmapKey` |
| `property` | the map's `HeatmapProperty` (`signalStrength`, `snr`, `bitsPerSecond`, `jitterMs`, `lostPackets`, `retransmits`, `packetsReceived`) |
| `title` | `singleMapTitles[property] ?? propertyTitles[property]` → **"Signal strength (%)"**, **"Signal-to-noise ratio (dB)"**, otherwise **"Speed (Mbps)"**, **"Jitter, delay variation (ms)"**, **"Lost packets"**, **"Resent data (retransmits)"**, **"Packets received"** |
| `label` | `singleMapTitles[property] ?? w.title` → e.g. **"Signal strength (%)"**, **"Download speed (Mbps)"**; used inside aria-labels |
| `scale` | `settings.heatmapRanges?.[w.key]` (saved, may be `undefined`) |
| `automaticRange` | `toDisplayRange(property, resolveHeatmapRange(property, values))` — the automatic range **in display units** (no saved scale passed) |
| `onChange` | `(key, scale) => updateSettings(prev => ({ heatmapRanges: { ...prev.heatmapRanges, [key]: scale } }))` |

### 6.2 State derivation (`HeatmapScaleControl.tsx:29-37`)

```
remembered = isValidHeatmapRange(scale, property)      # §4.1 rules
fixed      = remembered && scale.enabled
current    = remembered ? scale : automaticRange       # both in display units
min/max    = String(current.min), String(current.max)  # local draft text, re-seeded whenever
                                                        # "<current.min>:<current.max>:<fixed>" changes
draft      = { min: Number(min), max: Number(max) }
valid      = min.trim() !== "" && max.trim() !== "" && isValidHeatmapRange(draft, property)
```

### 6.3 UI

Row 1 — `label flex items-center justify-between gap-2 text-sm`, `<span>{title}</span>` and a
`Switch` (`id="scale-<key>"`, `aria-label="Fixed scale for {label}"`, `checked={fixed}`).

Toggling the switch (`HeatmapScaleControl.tsx:71-76`):

```
onChange(mapKey, { ...(fixed && valid ? draft : current), enabled })
```

* auto → fixed: sends `{...current, enabled: true}` — the automatic range becomes the saved range,
  so the picture does **not** change (an e2e test compares map pixels before/after,
  `heatmaps-and-points.spec.ts:166-183`); after that, edits below take over.
* fixed → auto: sends the current bounds with `enabled: false` — the bounds are **retained**, only
  the flag flips. Re-enabling restores the same numbers.

Row 2a — when `fixed` is true (`HeatmapScaleControl.tsx:79-115`):

* `grid grid-cols-2 gap-2`, two labelled inputs, each with a `text-xs text-muted-foreground` caption
  above:
  * **"Lower"** — `Input type="number"`, `aria-label="{label} lower value"`, `min=0`,
    `max={property === "signalStrength" ? 100 : undefined}`, `step="any"`;
  * **"Upper"** — same with `aria-label="{label} upper value"`.
* If `!valid`, a `role="alert"` paragraph `text-xs text-muted-foreground`, verbatim:
  * signal strength: `Lower must be 0 or more and less than upper. Upper must be 100 or less.`
    (built as `"Lower must be 0 or more and less than upper."` + `" Upper must be 100 or less."`)
  * anything else: `Lower must be 0 or more and less than upper.`
* Commit is **debounced 300 ms** after the last keystroke, only when `fixed && valid` and the numbers
  differ from `current` (`HeatmapScaleControl.tsx:47-57`); invalid drafts are never sent, so the
  last valid scale stays saved.

Row 2b — when `fixed` is false (`HeatmapScaleControl.tsx:116-124`), one
`text-xs text-muted-foreground` paragraph, verbatim:

| property | text |
| --- | --- |
| `signalStrength` | `Default: 0–100%.` (en dash) |
| `snr` | `Default: 0–50 dB.` (en dash) |
| everything else | `Automatic: 0 to this map's maximum.` |

### 6.4 Invalid / malformed saved scales

* `isValidHeatmapRange` false (e.g. `{min: 90, max: 10, enabled: true}`, `{min: 10, max: 10}`,
  `min < 0`, `max > 100` for signal) → the control shows the **automatic** range with the switch
  off, and `resolveHeatmapRange` also ignores the saved scale. The map still renders; nothing is
  blanked (e2e `heatmaps-and-points.spec.ts:325-357`).
* On load, `normalizeHeatmapRanges` (`schema.ts:379-394`) silently drops any saved scale that fails
  `{min,max,enabled}` + `isValidHeatmapRange` for its key (only keys in `HEATMAP_KEYS` are kept,
  `heatmap-grid.ts:39-53`).
* The MCP/API hints for the same rule (`schema.ts:358-376`):
  `must be { min, max, enabled } with 0 <= min < max` (+ ` <= 100 (percent)` for signal, or
  `, in display units (Mbps, ms, counts or dB)`).
* Saved scales are per map key, independent, and survive switching maps off/on and reloading.

---

## 7. Download / export

* **One PNG per map, per click. There is no combined/download-all export and no ZIP.** The only
  ways to get an image are: the tile hover button, and the enlarge dialog's button — both call
  `downloadImage(src, filename)` (`downloadImage.ts:1-8`), which creates an `<a>`,
  sets `href = src` (the `data:image/png;base64,…` URL), `download = filename`, clicks it and removes
  it. The image is the **full-resolution composite**: plan + heat + labels + markers + legend +
  caption.
* Format: PNG, as produced by `canvas.toDataURL()` with no arguments.
* File name: `` `${alt.replace(/[^\w]+/g, "_")}.png` `` where `alt` is the map title (§2.3) and
  `\w` is JavaScript's ASCII `[A-Za-z0-9_]`; each **run** of other characters becomes a single `_`
  (`[^\w]+`, `g`). Exact results:

  | Map title (alt) | File name |
  | --- | --- |
  | `Signal strength` | `Signal_strength.png` |
  | `Signal-to-noise ratio` | `Signal_to_noise_ratio.png` |
  | `Download speed (Mbps)` | `Download_speed_Mbps_.png` |
  | `Download speed: resent data (retransmits)` | `Download_speed_resent_data_retransmits_.png` |
  | `Upload speed (Mbps)` | `Upload_speed_Mbps_.png` |
  | `Fixed-rate download (UDP) (Mbps)` | `Fixed_rate_download_UDP_Mbps_.png` |
  | `Fixed-rate download (UDP): jitter, delay variation (ms)` | `Fixed_rate_download_UDP_jitter_delay_variation_ms_.png` |
  | `Fixed-rate download (UDP): lost packets` | `Fixed_rate_download_UDP_lost_packets.png` |
  | `Fixed-rate download (UDP): packets received` | `Fixed_rate_download_UDP_packets_received.png` |
  | `Fixed-rate upload (UDP) (Mbps)` | `Fixed_rate_upload_UDP_Mbps_.png` |
  | `Fixed-rate upload (UDP): jitter, delay variation (ms)` | `Fixed_rate_upload_UDP_jitter_delay_variation_ms_.png` |
  | `Fixed-rate upload (UDP): lost packets` | `Fixed_rate_upload_UDP_lost_packets.png` |
  | `Fixed-rate upload (UDP): packets received` | `Fixed_rate_upload_UDP_packets_received.png` |

  Note the trailing `_` before `.png` whenever the title ends in `)`.
* Dialog copy involved: title = the map title; button **"Download PNG"**; empty state
  **"No image to show."**; viewport aria-label `"{title}. Plus and minus zoom, 0 fits, arrow keys
  pan."`. There is **no** confirmation dialog, no size/format choice, no "include legend" option.
* Multiple maps are **never** combined. (The docs screenshots show two tiles side by side only
  because the gallery lays them out; each is a separate PNG.)

For a HarmonyOS port the equivalent is: encode the `PixelMap` with `image.ImagePacker` (PNG), then
save through the file picker / `photoAccessHelper` / app sandbox and offer the same file name. The
pixel content is what matters, not the transport.

---

## 8. The legend, the caption, and the markers (all baked into the PNG)

**There is no legend, scale bar or value axis under the tiles in the DOM.** The only thing below a
tile is the `figcaption` (§1.6). Everything else is drawn *inside* the image: a vertical colour bar
to the right of the plan, and a caption line under the plan. This is deliberate ("caption so a
downloaded image explains itself", `Heatmaps.tsx:424`).

### 8.1 Vertical legend bar (`drawLegend`, `Heatmaps.tsx:250-303`)

Placement: `x = margin + W + margin`, `y = margin`, `barWidth = legendBar = round(fontPx*1.8)`,
`height = H` — i.e. exactly the plan's height, one margin to the right of the plan; the reserved
`legendWidth = legendBar + fontPx*7` leaves room for the tick labels.

```
# bar: one 1-px row per image row, top = highest value
for i in 0 .. H-1:
    normalized = (H - i) / H                       # 1 at the top, >0 at the bottom
    ctx.fillStyle = rgba(colour(getColorAt(normalized, gradient)), a = 1)   # alpha forced to 1.00
    ctx.fillRect(x, y + i, barWidth, 1)

# frame
ctx.strokeStyle = "rgba(20,24,33,0.25)"; ctx.lineWidth = 1
ctx.strokeRect(x + 0.5, y + 0.5, barWidth - 1, height - 1)

# ticks: 5 intervals → 6 labels
ticks = 5
ctx.fillStyle = "#14181f"; ctx.font = `${fontPx}px ui-sans-serif, system-ui, sans-serif`
ctx.textAlign = "left"; ctx.textBaseline = "middle"
for i in 0 .. ticks:
    ty    = y + (height * i) / ticks
    value = max - ((max - min) * i) / ticks               # max at the top, min at the bottom
    # tick mark, 1 px, from the bar's right edge outward
    ctx.beginPath(); ctx.moveTo(x + barWidth, ty); ctx.lineTo(x + barWidth + fontPx*0.5, ty)
    ctx.strokeStyle = "rgba(20,24,33,0.6)"; ctx.stroke()
    text = metricFormatter(metric === "signalStrength" && !asPercentage
                             ? percentageToRssi(value) : value,
                           metric, property, asPercentage)
    ctx.fillText(text, x + barWidth + fontPx*0.8, ty)
```

* `min`/`max` are the **raw** range from §4.1, so `metricFormatter` formats them as %/dBm/dB/Mbps/
  ms/counts (§5.1). Examples from the reference screenshot: `100%`, `80%`, `60%`, `40%`, `20%`,
  `0%` for signal in percent; `778.41 Mbps`, `622.73 Mbps`, `467.05 Mbps`, `311.36 Mbps`,
  `155.68 Mbps`, `0.00 Mbps` for an automatic range of 0…778.41 Mbps.
* The gradient's alpha is ignored here (forced to `1`); the bar is fully opaque.
* The bar's height is always the full plan height, even for a map with no data.
* Reading values at the very top/bottom: the loop uses `normalized = (H - i)/H`, so the colour of
  row 0 is `getColorAt(1)` and the bottom row is `getColorAt(1/H)` — slightly off pure `min`
  (a 1-row effect; reproduce it if you want bit-identical output).

### 8.2 Caption line (`Heatmaps.tsx:424-448`)

Baseline: `captionY = margin + H + captionH/2 + margin/2` (vertically centred in the strip below the
plan+margins), `textBaseline = "middle"`.

Left, at `x = margin`, `textAlign = "left"`, `ctx.fillStyle = "#14181f"`,
`ctx.font = `600 ${fontPx}px ui-sans-serif, system-ui, sans-serif``:

| condition | title |
| --- | --- |
| `metric === "signalStrength"` | `Signal strength (%)` or `Signal strength (dBm)` (per `asPercentage`) |
| `property === "snr"` | `Signal-to-noise ratio (dB)` |
| else | `speedMapTitle(metric, property)` — the gallery title, §2.3 |

Right, at `x = margin + W`, `textAlign = "right"`, `fillStyle = "#6b7280"`,
`font = `${fontPx * 0.85}px ui-sans-serif, system-ui, sans-serif`` (normal weight; the size is
fractional, e.g. `19.55px`):

```
`${settings.floorplanImageName}   ${data.length} point${data.length === 1 ? "" : "s"}   ${when}`
```

with **three literal spaces** between the three parts and `when` =
`data.length ? new Date(Math.max(...enabledPoints.map(p => p.timestamp))).toLocaleDateString() : ""`
(`timestamp` is `Date.now()` ms; `toLocaleDateString()` is locale-dependent — the reference shows
`11/15/2025`). With no data the line still prints, ending in the trailing spaces:
`House & Garage.jpg   0 points   `.

The caption is at the plan's right edge, not the image's, so it always ends underneath the legend's
left edge.

### 8.3 What the user sees around the image

Only the tile's `figcaption` (title + `N points`, §1.6) and, in the dialog, the title + download
button. No legend chrome, no axis, no colour chips in the DOM.

### 8.4 Access-point markers (`access-points.ts:71-144`)

`size = fontPx * 1.7`, centred at `(margin + ap.x, margin + ap.y)`, `half = size/2`,
`label = accessPointName(ap)` = the trimmed name or `"Access point"`, `font = round(fontPx*0.8)`,
`selected = false`:

1. Badge: `roundRect(x-half, y-half, size, size, size*0.24)`, filled `#14181f`, stroked `#ffffff`
   with `lineWidth = size*0.08` (a rounded dark square, deliberately not a round dot).
2. Lucide "router" icon, white, `lineWidth 2`, round caps/joins, on a 24-unit grid scaled to
   `icon = size*0.72` (`k = icon/24`), translated to `(x - icon/2, y - icon/2 - k)`;
   icon paths: `rect(2,14,20,8,r=2)` and the paths `M6.01 18H6`, `M10.01 18H10`, `M15 10v4`,
   `M17.84 7.17a4 4 0 0 0-5.66 0`, `M20.66 4.34a8 8 0 0 0-11.31 0`.
3. Name chip below: `pad = font*0.3`, `w = measureText(label).width + 2*pad`,
   `h = font*1.25 + 2*pad`, `top = y + half + size*0.25`, `roundRect(x-w/2, top, w, h, pad)` filled
   `rgba(20, 24, 31, 0.85)`, text `#ffffff`, `600 {font}px`, centred, `textBaseline = "top"` at
   `(x, top + pad)`.

Markers come from `settings.accessPoints` and never influence the heat (§3.2).

---

## 9. What a faithful ArkTS Canvas port must reproduce — checklist

### 9.1 Sizing and coordinates

1. Render one image of `W + 2·margin + legendWidth` × `H + 2·margin + captionH` **pixels**, where
   `W,H = survey.dimensions` (the floor plan's natural size) — **not** the on-screen size, and with
   **no DPR factor** (§3.1). `devicePixelRatio` is used only by the Floor plan tab
   (`Floorplan.tsx:262`); using it here would change margins, fonts, radius and legend.
2. Point coordinates are floor-plan pixels used 1:1 as image coordinates; the floor plan is
   stretched to exactly `W × H` (§3.3 2a).
3. Sample the IDW at pixel centres `(col + 0.5, row + 0.5)` (§3.3, +0.5 rule).
4. Set `showPointValues`'s wider `margin` by measuring text first (§5.3).

### 9.2 The heat kernel

5. Per pixel: loop all points in survey order; `distSq < 1e-6` → take that point's scaled value and
   stop; `distSq > radius²` → skip; else `w = 1 / distSq^1.5`;
   `normalized = clamp(Σw·v / Σw, 0, 1)`; **`discard` (leave the plan untouched) when `Σw == 0`**.
6. The scaled value is `(value - min)/span`, computed in double precision, **unclamped**; clamping
   only after interpolation (§4.2).
7. `alpha = minOpacity + (maxOpacity - minOpacity)·normalized` — from the *normalized* (clamped)
   signal, not the raw one.
8. Colour from the 256-entry LUT with bilinear filtering at `t = 256·normalized − 0.5`
   (clamped to edge), `.rgb` only — the gradient's alpha is ignored (§3.7).
9. Power is exactly `3`; weights use `pow(distSq, 1.5)` (== `dist³`).

### 9.3 Compositing (the part that is easy to get wrong)

10. Compose the heat over the plan with `src·α + dst·(1−α)` on **all four channels**, giving
    `a1 = 1 − α + α²`, then composite the result over **white** as a premultiplied image:
    `out = heat·α + plan·(1−α) + 255·(α − α²)` (§3.5.1, verified). Round to 8 bits at each stage
    (§3.5.3).
11. The base canvas is opaque white (`#ffffff`) and the plan layer is opaque, so the output has no
    transparency; the intermediate GL buffer's alpha must not be dropped from the maths.
12. Layer order: white → plan → heat → plan outline (`rgba(20,24,33,0.15)`, 1 px, half-pixel
    offset) → reading labels → AP markers → legend → caption (§3.4).

### 9.4 Colour and rounding

13. All colours are 8-bit sRGB, written as `Uint8` — round half up and clamp 0..255 at each write
    (LUT: `round(a*255)`; interpolation: `Math.round` per channel; the final composite as in §3.5.3).
14. Gradients are `rgba(r, g, b, a)` strings with **alpha**: the alpha matters for the reading-label
    chip (`pointValueOpacity`, formatted `toFixed(2)`), is ignored by the heat LUT and the legend,
    and is parsed with the exact regex in §4.5 (unparsable → opaque black).
15. Text is 8-bit alpha-blended by the canvas text engine; the fonts used are
    `600 {font}px ui-sans-serif, system-ui, sans-serif` (labels, caption title, AP name) and
    `{fontPx}px …` (legend, caption right). Use the closest platform sans (HarmonyOS Sans) with the
    same weight/size; widths will differ slightly, so keep the formulas rather than hard-coded pixel
    positions.
16. Strokes that must stay 1 px crisp use the `+0.5` offset trick (outline, legend frame).

### 9.5 Behaviour

17. One PNG per map; the same title strings, the same `N points` caption and the same file names
    (§7). No combined export.
18. The `src` of a map is the full composite, so all of the §9.1–9.4 work is done per map, not
    per frame; cache per map key + `{min,max}` and re-render only what changed (§3.6).
19. `blur` is ignored (§4.7); dark mode must not alter the image (§0.2).
20. Deterministic: the same survey + settings must produce a byte-identical image (no time, no
    random, no device-dependent scaling; the only locale-dependent part is the caption date).

### 9.6 Suggested ArkTS mapping (not upstream behaviour — engineering only)

* Build the raster in an `ArrayBuffer` (`Uint8Array` RGBA_8888, `W*H*4` for the heat pass, then the
  full `out` buffer), then `image.createPixelMap(buffer, { size, pixelFormat: RGBA_8888 })` and
  encode with `ImagePacker` (PNG) / show it in an `Image`.
* Or draw the plan + decorations on an `OffscreenCanvas`/`CanvasRenderingContext2D` and, *only for
  the heat layer*, produce pixel data; but then the §3.5 composite must be done manually on the
  pixel buffer before drawing, because an ArkUI `ImageData`/`PixelMap` is straight (non-premultiplied)
  alpha and would not reproduce the veil automatically.
* Cost: `W·H·P` distance evaluations per map (1536×1024×24 ≈ 37.7 M; 13 maps ≈ 0.5 G). Use typed
  arrays and row-wise loops. Equivalence-preserving accelerations: precompute per point
  `x²+y²`, reject points whose `|dx| > radius` or `|dy| > radius` before the multiply (exactly the
  same as the `distSq > r²` `continue`), and skip the `sqrt`/`pow` (use `d2·sqrt(d2)`).
  Do **not** approximate the weighting.

---

## 10. Explicitly unclear / not in the code (do not invent)

1. **`blur`** — persisted since an older version, never rendered (§4.7). No control exists. If the
   porting goal expects a blur, it is not this app's behaviour.
2. **"0 restores automatic"** — stale documentation (`docs/dev/architecture.md:376`); not in the
   code (§1.4.6). The slider cannot reach 0 (min 10).
3. **`imageSmoothingEnabled` / `imageSmoothingQuality`** are set on the *Floor plan* tab's canvas
   (`Floorplan.tsx:276-277`) but **never** on the heat map's 2D canvas; its `drawImage` is 1:1 so it
   does not matter. Do not enable smoothing resampling between the heat buffer and the `out` canvas.
4. **Exact GL rounding mode** of the blend and of the 8-bit write is not specified by the code
   (round-to-nearest in practice; verified to ±0.5 level in Appendix D).
5. **`browserLocale`** date format in the caption is whatever `toLocaleDateString()` gives on the
   user's machine; no fixed format exists.
6. **The floor plan's own alpha** is assumed opaque. A PNG floor plan with transparency would leave
   `a1 < 1` after the plan layer and therefore add *more* white at the hand-off; the code does not
   handle that case specially.
7. **`radiusDivider` outside the slider range** (e.g. 1200, or 0 from a hand-edited file) is used
   verbatim with no UI feedback beyond the thumb sitting at the clamp — no validation error exists
   for the radius.
8. **The 0.5-pixel sampling rule** is a consequence of the shader/vertex setup, not a comment in the
   code; it is derived in §3.3 and is what makes the "exact hit" branch dead in practice.
9. There is **no** "download all", no PDF/SVG export, no legend in the DOM, no accessibility
   alternative text beyond the title, and no keyboard shortcut on the maps themselves.

---

## Appendix A — every user-visible string on this tab (verbatim)

| String | Where |
| --- | --- |
| `Heat maps` | Heatmaps.tsx:622 (h1), AppShell.tsx:23 (tab) |
| `Adjust the radius until the spots grow together, then download the maps you need.` | Heatmaps.tsx:624 |
| `Show` | Heatmaps.tsx:632 |
| `Signal strength` | Heatmaps.tsx:55 |
| `Signal-to-noise ratio` | Heatmaps.tsx:56 |
| `Signal-to-noise ratio needs noise readings. macOS and some Linux Wi-Fi drivers report them; Windows does not.` | Heatmaps.tsx:651 |
| `Speed` | Heatmaps.tsx:658 |
| `Download speed` / `Upload speed` / `Fixed-rate download (UDP)` / `Fixed-rate upload (UDP)` | Heatmaps.tsx:57-60 |
| `Speed maps appear once a point has a speed reading. None has one yet: check the speed setup in ` | Heatmaps.tsx:678 |
| `This survey measures signal only. To add speed maps, choose Signal and speed in ` | Heatmaps.tsx:679 |
| `Settings` (link, `#settings`) | Heatmaps.tsx:681 |
| `Speed detail` | Heatmaps.tsx:691 |
| `Speed (Mbps)` / `Jitter, delay variation (ms)` / `Lost packets` / `Resent data (retransmits)` / `Packets received` | Heatmaps.tsx:64-68 |
| `fixed rate` / `download` (row notes) | Heatmaps.tsx:73-76 |
| `Colour scales` | Heatmaps.tsx:712 |
| `Colour scale settings` (aria-label) | Heatmaps.tsx:716 |
| `Colours and opacity` | HeatmapLookSettings.tsx:34 |
| `Heat map colours` | HeatmapLookSettings.tsx:38 |
| `Green is good. The signal scale runs from 0% (no signal, -100 dBm) to 100% (-40 dBm). Speed maps use the same colours across their own range, or a fixed one set under Colour scales.` | HeatmapLookSettings.tsx:40-42 |
| `Colour stops` | HeatmapLookSettings.tsx:46 |
| `Opacity at strongest` | HeatmapLookSettings.tsx:55 |
| `How much the heat map covers the floor plan where the signal is strongest. 0 is invisible, 1 is solid.` | HeatmapLookSettings.tsx:56 |
| `Opacity at weakest` | HeatmapLookSettings.tsx:70 |
| `Opacity where the signal is weakest.` | HeatmapLookSettings.tsx:71 |
| `More information` (aria-label, every "i") | PopoverHelpText.tsx:14 |
| `Labels` | ReadingLabelSettings.tsx:59 |
| `Show readings at points` | ReadingLabelSettings.tsx:69 |
| `Put each measurement's value on its spot, on the colour of its dot on the floor plan.` | ReadingLabelSettings.tsx:72-73 |
| `Text size` / `Background opacity` / `Text colour` | ReadingLabelSettings.tsx:79, 90, 105 |
| `Reading text size` / `Reading background opacity` (aria-labels) | ReadingLabelSettings.tsx:85, 96 |
| `Radius` | Slider.tsx:24 |
| `How far each measurement reaches. Increase it until neighbouring spots merge into one surface; decrease it to see more detail. The automatic value is based on how spread out your points are.` | Slider.tsx:26 |
| `{value} px` + ` (auto)` | Slider.tsx:28 |
| `Back to automatic` | Slider.tsx:55 |
| `Radius of each heat spot` (aria-label) | Slider.tsx:45 |
| `Signal legend in percent` / `Signal legend in dBm` | Heatmaps.tsx:776 |
| `{enabled} of {total} point{s} used` + `, rendering` | Heatmaps.tsx:781-783 |
| `No measurements yet` | Heatmaps.tsx:798 |
| `Take a few measurements on the Floor plan tab and the heat maps appear here.` | Heatmaps.tsx:799 |
| `Could not render this map.` | Heatmaps.tsx:813 |
| `None of the points in use has a noise reading.` | Heatmaps.tsx:815 |
| `None of the points in use has this measurement.` | Heatmaps.tsx:816 |
| `{title}` + `{count} point{s}` (figcaption) | Heatmaps.tsx:833-835 |
| `Enlarge {alt}` (aria-label, image button) | HeatmapImage.tsx:17 |
| `Enlarge` (aria-label + title) | HeatmapImage.tsx:27-28 |
| `Download PNG` (aria-label + title) | HeatmapImage.tsx:35-36 |
| `Download PNG` (dialog button text) | HeatmapModal.tsx:36 |
| `No image to show.` | HeatmapModal.tsx:44 |
| `{alt}. Plus and minus zoom, 0 fits, arrow keys pan.` | ZoomPanViewport.tsx:41 |
| `zoomable image` (aria-roledescription) | ZoomPanViewport.tsx:42 |
| `Zoom out` / `Zoom in` / `Fit to view` (+ `Zoom out (-)`, `Zoom in (+)`, `Fit to view (0)` titles) | ZoomPanViewport.tsx:84-115 |
| `Fixed scale for {label}` (switch aria-label) | HeatmapScaleControl.tsx:69 |
| `Lower` / `Upper` | HeatmapScaleControl.tsx:83, 95 |
| `{label} lower value` / `{label} upper value` (aria-labels) | HeatmapScaleControl.tsx:85, 97 |
| `Lower must be 0 or more and less than upper.` (+` Upper must be 100 or less.` for signal) | HeatmapScaleControl.tsx:109-111 |
| `Default: 0–100%.` / `Default: 0–50 dB.` / `Automatic: 0 to this map's maximum.` | HeatmapScaleControl.tsx:119-122 |
| `Signal strength (%)` / `Signal-to-noise ratio (dB)` (scale titles) | Heatmaps.tsx:115-116 |
| `0% (-100 dBm)` / `50% (-70 dBm)` / `100% (-40 dBm)` | GradientEditor.tsx:73-75 |
| `Position` / `Colour` / `Opacity` | GradientEditor.tsx:80-82 |
| `Stop position` / `Stop colour` / `Stop opacity` (aria-labels) | GradientEditor.tsx:95, 104, 112 |
| `{n}% signal, about {rssi} dBm` | GradientEditor.tsx:120-121 |
| `Remove stop` (aria-label) | GradientEditor.tsx:128 |
| `Add stop` / `Reset to default` | GradientEditor.tsx:142, 146 |
| Caption titles: `Signal strength (%)`, `Signal strength (dBm)`, `Signal-to-noise ratio (dB)`, plus §2.3 speed titles | Heatmaps.tsx:427-430 |
| Caption right: `{floorplanImageName}   {n} point{s}   {localeDate}` | Heatmaps.tsx:445 |

## Appendix B — numeric constants and defaults

### B.1 Default gradient (`survey-defaults.ts:27-34`)

```
0     rgba(255, 0, 0, 0.6)      # 0 %, -100 dBm
0.37  rgba(255, 0, 0, 0.6)      # -78 dBm
0.4   rgba(255, 255, 0, 0.6)    # -76 dBm
0.52  rgba(255, 255, 0, 0.6)    # -69 dBm
0.55  rgba(0, 255, 0, 0.6)      # -67 dBm
1.0   rgba(0, 255, 0, 0.6)      # 100 %, -40 dBm
```

### B.2 Survey settings that affect this tab (`survey-defaults.ts:100-125`)

| Setting | Default | Range / validation |
| --- | --- | --- |
| `dimensions` | `{width:100, height:100}` | floor plan natural size; strict API requires positive finite numbers (`schema.ts:573-576`) |
| `radiusDivider` | `null` (automatic) | slider 10…800 step 10; file: any finite or null; patch: positive or null; MCP 1…10000 |
| `maxOpacity` | `0.7` | 0…1 |
| `minOpacity` | `0.2` | 0…1 |
| `blur` | `0.99` | 0…∞ — **unused** |
| `showPointValues` | `false` | boolean |
| `pointValueScale` | `75` | int 40…160 |
| `pointValueOpacity` | `0.5` | 0…1 |
| `pointValueColor` | `#14181f` | `#rrggbb` |
| `gradient` | B.1 | ≥ 2 stops, `[0,1]` keys, `rgba()` strings |
| `heatmapRanges` | `{}` | valid `{min,max,enabled}` per `HEATMAP_KEYS` |

### B.3 Rendering constants

| Constant | Value | Source |
| --- | --- | --- |
| IDW power | `3` | heatmapLayerRenderer.ts:56, heatmap-grid.ts:36 |
| distance for "on the point" | `distSq < 1e-6` | heatmapFragmentShader.ts:47 |
| radius test | `distSq > u_radius²` → skip | heatmapFragmentShader.ts:55 |
| weight | `1 / pow(distSq, power*0.5)` | heatmapFragmentShader.ts:59 |
| LUT size | `256` samples, `i/(size-1)` | createGradientLUTTexture.ts:26,33 |
| LUT alpha byte | `round(a*255)` | createGradientLUTTexture.ts:39 |
| LUT filter | `LINEAR`, `CLAMP_TO_EDGE` | createGradientLUTTexture.ts:60-63 |
| signal range | `0…100` (%) | heatmap-scale.ts:63 |
| SNR range | `0…50` dB | heatmap-scale.ts:19,64 |
| automatic max | max raw value, else `1` | heatmap-scale.ts:65-69 |
| Mbps factor | `1e6` | heatmap-scale.ts:26 |
| radius default (0/1 points / zero area) | `30` | radiusCalculations.ts:45,66 |
| auto radius formula | `round(sqrt(area/(n·π))·2)` | radiusCalculations.ts:70 + Heatmaps.tsx:202 |
| `fontPx` | `max(13, round(min(W,H)·0.022))` | Heatmaps.tsx:321 |
| `legendBar` | `round(fontPx·1.8)` | Heatmaps.tsx:322 |
| `legendWidth` | `legendBar + fontPx·7` | Heatmaps.tsx:323 |
| `captionH` | `round(fontPx·2.2)` | Heatmaps.tsx:324 |
| `margin` | `round(fontPx·1.2)` (widened by labels) | Heatmaps.tsx:327,343 |
| legend ticks | `5` (6 labels) | Heatmaps.tsx:275 |
| tick mark length | `fontPx·0.5` | Heatmaps.tsx:285 |
| tick label x offset | `barWidth + fontPx·0.8` | Heatmaps.tsx:297 |
| caption right font | `fontPx·0.85` | Heatmaps.tsx:437 |
| caption colour | `#14181f` / `#6b7280` | Heatmaps.tsx:431,436 |
| legend frame | `rgba(20,24,33,0.25)` | Heatmaps.tsx:271 |
| legend tick stroke | `rgba(20,24,33,0.6)` | Heatmaps.tsx:286 |
| plan outline | `rgba(20,24,33,0.15)`, 1 px | Heatmaps.tsx:382-383 |
| label chip pad | `round(f·0.4)` ×, `round(f·0.2)` y | Heatmaps.tsx:143-144 |
| label minimum font | `6` | heatmap-label.ts:23 |
| label font weight | `600` | Heatmaps.tsx:146 |
| AP marker size / font | `fontPx·1.7` / `round(fontPx·0.8)` | Heatmaps.tsx:403-408 |
| AP badge / chip colours | `#14181f` fill, `#ffffff` stroke/text, `rgba(20,24,31,0.85)` chip | access-points.ts:103-139 |
| output format | `toDataURL()` → PNG | Heatmaps.tsx:450 |
| background white | `#ffffff` | Heatmaps.tsx:355 |

## Appendix C — `data-testid` contract on this tab

`heatmap-gallery` (the grid), `heatmap-<HeatmapKey>` (each figure), `snr-unavailable`,
`speed-maps-off`, `metric-<metric>`, `property-<property>`, `colour-scales-toggle`,
`scale-<HeatmapKey>`, `heatmap-look-open`, `show-point-values`, `point-value-scale`,
`point-value-opacity`, `point-value-colour`, `radius-control`, `heatmap-viewport`, `zoom-out`,
`zoom-in`, `zoom-fit`, `zoom-level`, `zoom-controls`. The tab itself is `#heatmaps` in the URL hash.

## Appendix D — empirical verification log (why §3.5 is trustworthy)

Goal: decide how a WebGL (premultiplied, `alpha: true`) layer behaves when it is drawn onto the
opaque white 2D canvas, since the source cannot answer it.

Method:

1. `docs/images/heatmaps.png` (1280×860) shows the tab with the bundled `House & Garage.jpg`
   (1536×1024) and the mock "Add sample points" data, default settings.
2. Reconstructed that survey exactly from source: `Floorplan.tsx:509-555` generates 24 points
   deterministically (`x = round(W·(0.1 + 0.8c/5))`, `y = round(H·(0.12 + 0.76r/3))`,
   `strength = round(clamp(100 − d·95 + ((7r+13c) mod 9) − 4, 12, 100))`,
   `d = |p − (0.28W, 0.32H)| / (0.7·|(W,H)|)`, `tcpDownload = round(900e6·(strength/100)²)`).
3. Predicted radius: `round(sqrt(1228·778/(24π))·2) = 225` — the screenshot literally shows
   `225 px (auto)`.
4. Predicted automatic download maximum: 778,410,000 bit/s → legend `778.41 Mbps` with ticks
   `622.73 / 467.05 / 311.36 / 155.68 / 0.00` — exactly the six values in the screenshot.
5. Predicted geometry: `fontPx 23, margin 28, legendBar 41, legendWidth 202, captionH 51`
   → PNG 1794×1131, displayed at 464 px wide → scale 0.2586. Measured from the screenshot: the plan
   starts 7 px inside the white margin (28·0.2586 = 7.2), the legend bar starts at screen x 717
   (305 + 1592·0.2586 = 716.7) and is 10 px wide (41·0.2586 = 10.6). Match.
6. Rendered the full IDW + LUT + alpha pipeline in float64 at 1536×1024, sampled at pixel centres
   `+0.5`, and compared the plan region against the screenshot (region means, insensitive to the
   browser's downscaling):

| Quantity | Observed | With the veil (§3.5.1) | Without the veil |
| --- | --- | --- | --- |
| plan mean RGB | 151.0, 215.9, 98.9 | **151.5, 216.1, 99.2** | 92.3, 157.6, 38.2 |
| abs error | — | **0.5 / 0.1 / 0.3** | 58.7 / 58.3 / 60.7 |
| strong core (n>0.9) | 94.8, 255.0, 96.7 | **95.0, 255.0, 96.9** | 37.8, 205.6, 39.7 |

7. Orientation check (luminance correlation of the screenshot's plan region against
   `House & Garage.jpg` at the same size): upright **0.687**, flipped-Y 0.261, mirrored 0.413,
   rotated 180° 0.103 — the floor plan is drawn upright, y down, 1 : 1, i.e. the
   `UNPACK_FLIP_Y_WEBGL` flip and the flipped-Y vertex shader do cancel out (§3.3).

Conclusion: the hand-off is `out = c·α + plan·(1−α) + 255·(α − α²)` (§3.5.1), i.e. the GL buffer's
alpha is `1 − α + α²` and the browser composites it as premultiplied over white. This is a
**35–60 level** difference: a port that blends the heat straight onto the plan will look obviously
wrong (far too saturated) next to the reference.

The reconstruction script used for the check lived outside the repository
(`%TEMP%\spec-heatmap\{recon,means,means2}.py`) and nothing under `reference/upstream` was modified.
