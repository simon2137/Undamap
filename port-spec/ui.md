# UI spec — App shell, Settings, Points table, dialogs, tokens

Implementation-ready specification for porting the Wi-Fi Heatmapper web UI
(`reference/upstream`, Next.js 16 + React 19 + Tailwind 4 + Radix) to
HarmonyOS **ArkTS** on **tablet** and **2in1**.

Every path below is relative to `reference/upstream/`; every line number refers
to that file as it stands in this checkout (verified against the moved
`reference/upstream` tree: `AppShell.tsx` 153 lines, `PointsTable.tsx` 653,
`globals.css` 277, `SettingsEditor.tsx` 210, `GlobalSettings.tsx` 450).

**Reading rules**

- Text inside `fenced blocks` is **verbatim, user-visible copy**. Inline
  `` `code` `` is verbatim too. Backticks that appear inside a quoted string are
  part of the string (they are plain JS strings, never Markdown).
- `${…}` marks a runtime interpolation; the shape around it is verbatim.
- Where the source is genuinely ambiguous or where a web-only mechanism has no
  ArkTS equivalent, the spec says **[UNCLEAR]** or **[N/A on HarmonyOS]**.
  Nothing has been invented. Where the port must *add* something (e.g. a
  HarmonyOS-specific sentence for the "no sudo" note) it says **[DECIDE]**.
- This document does **not** describe the Floor plan tab, Heat maps tab,
  measurement panel, AP mapping internals beyond the Settings row, or the
  server. Those are other specs. Where they are referenced for context it is
  marked.

---

## 0. Facts that contradict common assumptions (read first)

These come up repeatedly; each is documented again in its section.

| Assumption | Reality in `reference/upstream` |
| --- | --- |
| The header has a subtitle | **No.** The header has the brand mark + the single wordmark `Wi-Fi Heatmapper`. No subtitle, no tagline (`src/components/layout/AppShell.tsx:68-75`). |
| The header shows the version | **No.** The version is only in the About dialog (`src/components/layout/AboutDialog.tsx:41`). |
| There is a footer | **No.** There is no footer element. The only bottom-anchored UI is a fixed round Help button, bottom-right (`src/components/help/HelpMenu.tsx:33`). |
| The theme switch is in Settings | **No.** It is a header control, always visible, on every tab (`src/components/layout/AppShell.tsx:115`, component `src/components/ThemeToggle.tsx`). |
| The points table has a per-row actions column (rename/delete/…) | **No.** Rename is inline in the *Name* cell, enable/disable is a *Used* switch column, and delete exists **only** as a bulk action on the selection (`src/components/PointsTable.tsx:143-651`). |
| There is a `src/components/ui/tabs.tsx` | **No.** The tab primitives are imported straight from `@radix-ui/react-tabs` in `AppShell.tsx:3`. |
| There is a "sudo password (macOS/Linux only)" row on all platforms | The row is conditional. On HarmonyOS it is **[N/A on HarmonyOS]**; see §2.7. |
| Speed columns are always in the table | They are **removed entirely** when no point in the survey has any speed data (`PointsTable.tsx:150`, `354-359`). |
| The tab panels stay mounted | Radix `Tabs.Content` renders only the active panel (no `forceMount`), so each panel **unmounts on tab switch** and its local state (filter text, column visibility, selection, accordion open state) is lost (`AppShell.tsx:133-148`). |

---

## 1. App shell

### 1.1 Tab model

`src/components/layout/AppShell.tsx:21-27`:

```ts
export const TABS = [
  { id: "floorplan", label: "Floor plan" },
  { id: "heatmaps", label: "Heat maps" },
  { id: "points", label: "Survey points" },
  { id: "settings", label: "Settings" },
] as const;
```

| Order | id | Label (verbatim) | Panel component |
| --- | --- | --- | --- |
| 1 | `floorplan` | `Floor plan` | `ClickableFloorplan` (`src/components/Floorplan.tsx`) |
| 2 | `heatmaps` | `Heat maps` | `Heatmaps` |
| 3 | `points` | `Survey points` | `PointsTable` |
| 4 | `settings` | `Settings` | `SettingsEditor` |

**Default tab** = `floorplan` (`AppShell.tsx:56`: `useHashTab("floorplan")`).

Note the DOM order of the panels differs from the tab order: the panels are
written settings, floorplan, heatmaps, points (`AppShell.tsx:133-148`). Only
one is mounted at a time, so DOM order is unobservable.

### 1.2 Hash behaviour (web-only) and what the port keeps

`AppShell.tsx:31-53`, `useHashTab`:

- On mount and on `hashchange`, the hash is read with `#` stripped; if it is a
  known tab id, it becomes the active tab (`:36-43`).
- Selecting a tab writes `history.replaceState(null, "", "#" + id)` when the
  hash already differs (`:45-50`). `replaceState`, not `pushState`: no history
  entry, no back-button step per tab.
- `Tabs.Root onValueChange` rejects unknown values (`:63`).

**On HarmonyOS:** no URL. Keep the *default tab = Floor plan* and the four ids
as an enum for internal routing/state restoration. Nothing else about the hash
carries UI behaviour.

### 1.3 Header (sticky)

`AppShell.tsx:66-129`.

```
<header class="sticky top-0 z-30 border-b bg-background/95 backdrop-blur-sm supports-backdrop-filter:bg-background/80">
  <div class="mx-auto flex max-w-[1440px] flex-wrap items-center gap-x-6 px-4 sm:h-14 sm:flex-nowrap sm:px-6">
```

- Sticky at the top, `z-30`, 1px bottom border (`--border`), background
  `--background` at **95 %** opacity with `backdrop-blur-sm` (8px); where
  backdrop-filter is supported, **80 %** (`AppShell.tsx:66`).
- Inner row: max width **1440px**, horizontal padding **16px**, growing to
  **24px** and a fixed height of **56px** (`h-14`) from `sm`. Column-gap 24px.
  Below `sm` the row wraps, so the tab strip drops to a second line.
- Three flex children with explicit order:
  - brand link `order-1`
  - tab list `order-3 sm:order-2`
  - right controls `order-2 ml-auto sm:order-3`

#### 1.3.1 Brand

`AppShell.tsx:68-75` — an `<a href="#floorplan">` that also sets the tab to
`floorplan`:

- `flex h-14 shrink-0 items-center gap-2 rounded-md text-[15px] font-semibold tracking-tight`
- Icon: `<BrandMark className="h-6 w-6" />` → 24 × 24 logical px.
- Wordmark, verbatim: `Wi-Fi Heatmapper`

**BrandMark** (`src/components/layout/BrandMark.tsx:5-28`) — a survey point with
two signal arcs, drawn in `currentColor`; the dot is the brand colour:

- `viewBox="0 0 24 24"`, `fill="none"`, `aria-hidden="true"`, default class
  `h-6 w-6`.
- Path 1: `d="M4.5 12.5a9 9 0 0 1 15 0"`, `stroke="currentColor"`,
  `stroke-width="1.8"`, `stroke-linecap="round"`.
- Path 2: `d="M8 16a4.5 4.5 0 0 1 8 0"`, same stroke attributes.
- Circle: `cx="12" cy="19.5" r="2"`, `fill="hsl(var(--brand))"` → **#6D54CF**
  light / **#9A86EA** dark.

ArkTS: `Path`/`Circle` in `Shape`/`Canvas` or an imported SVG path via
`Image`/`Path2D`; strokes must follow the *text* colour so it inverts with the
theme, and the dot must follow `brand`.

#### 1.3.2 Tab strip

`AppShell.tsx:77-102`.

- `role="tablist"` with `aria-label="Sections"` (verbatim).
- Classes: `order-3 -mx-4 flex h-11 basis-full items-stretch gap-1 overflow-x-auto px-3 sm:order-2 sm:mx-0 sm:h-14 sm:basis-auto sm:px-0`
  - below `sm`: full-width second row, height **44px**, horizontally
    scrollable, negative 16px side margin with 16px padding (`-mx-4 px-3`), so
    the strip bleeds to the window edges, gap 4px;
  - from `sm`: height 56px, natural width, no bleed.
- Each `Tabs.Trigger` — `data-testid="tab-{id}"`:
  ```
  relative flex items-center whitespace-nowrap px-3 text-sm text-muted-foreground transition-colors
  hover:text-foreground data-[state=active]:text-foreground
  after:absolute after:inset-x-3 after:bottom-0 after:h-0.5 after:rounded-full after:bg-brand after:opacity-0 after:transition-opacity
  data-[state=active]:after:opacity-100
  focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-inset rounded-md
  ```
  i.e. 14px text, 12px horizontal padding, muted text that becomes full
  foreground when active, and a **2px** (`h-0.5`) brand-coloured underline,
  inset 12px from each side, 4px-round, `opacity 0→1`.
- **Points count badge**, only on the `points` tab and only when
  `settings.surveyPoints.length > 0` (`:95-99`):
  ```
  <span class="tabular ml-1.5 rounded-full bg-secondary px-1.5 py-px text-xs text-secondary-foreground">{count}</span>
  ```
  → 12px text, 6px/1px padding, `--secondary` background. The number is the
  **total** point count, not the enabled count.

#### 1.3.3 Right-side controls

Container `AppShell.tsx:104`: `order-2 ml-auto flex items-center gap-1 sm:order-3`
(4px gaps).

In order:

1. **Mock-data badge** — only when `status?.mockMode` (`:105-114`);
   `mr-2 hidden items-center gap-1.5 rounded-full border border-warning/40 bg-warning/10 px-2.5 py-1 text-xs font-medium text-warning sm:inline-flex`,
   `title="WIFI_HEATMAPPER_MOCK is set: measurements are synthetic"`,
   `data-testid="mock-badge"`. Icon `FlaskConical` 14 × 14 (`h-3.5 w-3.5`).
   Text verbatim: `Mock data`. Hidden below `sm`.
2. **ThemeToggle** — see §2.15. Ghost icon button, 36 × 36.
3. **AboutDialog** — ghost icon button, 36 × 36; `aria-label="About Wi-Fi Heatmapper"`,
   `title="About"`, icon `Info` 16 × 16. See §4.1.
4. **GitHub link** (`AppShell.tsx:117-126`):
   - `href="https://github.com/hnykda/wifi-heatmapper"`, `target="_blank"`,
     `rel="noreferrer"`
   - `inline-flex h-10 w-10 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-accent hover:text-foreground`
     → **40 × 40**, 6px radius.
   - `aria-label="Source code on GitHub"`, `title="GitHub"`, icon `GithubIcon`
     16 × 16.
   - `GithubIcon` (`src/components/layout/GithubIcon.tsx:8-27`): line icon,
     `viewBox="0 0 24 24"`, `fill="none" stroke="currentColor" stroke-width="2"`
     round caps/joins, `aria-hidden="true"`; paths
     `M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4`
     and `M9 18c-4.51 2-5-2-7-2`.
     **[N/A on HarmonyOS]** as a link (no browser tab); keep as an icon button
     that opens the system browser, or drop it — [DECIDE].

### 1.4 Main area

`AppShell.tsx:131`: `mx-auto w-full max-w-[1440px] flex-1 px-4 py-6 sm:px-6`
→ max 1440px, padding 16/24px horizontal, 24px vertical. Contains, in order:

1. `<SurveyBar onNavigate={setTab} />` — above **every** tab (`:132`).
2. The active tab panel.

### 1.5 Survey summary strip

`src/components/layout/SurveyBar.tsx` — one line above all tabs: which floor
plan, what a click measures, how many points, when the last one was measured,
and a warning when speed data is going missing.

Container (`:68-72`):
`<section aria-label="Current survey" class="mb-6 flex flex-wrap items-center gap-x-6 gap-y-3" data-testid="survey-bar">`
→ 24px bottom margin, 24px column gap, 12px row gap, wraps.

Fields, in order:

#### 1.5.1 Floor plan

`:73-86`, wrapper `data-testid="summary-floorplan"`.

- Label (`label()` helper `:63-65`): `<span class="text-sm text-muted-foreground">Floor plan</span>`
- While `loading && !settings.floorplanImageName` → `<span class="text-sm">Loading</span>`
- Otherwise the **FloorplanPicker** (`src/components/MediaDropdown.tsx:43-206`):
  - Trigger button, `data-testid="floorplan-picker"`, class `field inline-flex h-9 w-auto max-w-[min(22rem,70vw)] items-center justify-between gap-2 text-left`.
    - `aria-label` = `Floor plan: ${value || "none"}. Choose another`
    - Label: the floor plan file name, or `Choose a floor plan` when empty;
      truncated, with a `ChevronDown` 16 × 16 in muted.
  - Menu content: `z-50 min-w-[16rem] max-w-[90vw] rounded-md border bg-popover p-1 text-popover-foreground shadow-float`, aligned `start`, `sideOffset=4`.
    - A filter text input **only when the list has more than 6 files**
      (`:130-141`): placeholder `Filter`, class `field h-8`, `stopPropagation`
      on keydown.
    - Scroll area `max-h-[50vh] overflow-y-auto`.
    - Empty match text: `No floor plans match.` (`px-2 py-3 text-sm text-muted-foreground`).
    - One item per file: check icon 16 × 16 in `text-brand`, invisible when not
      the current one; file name truncated; the current item is `font-medium`.
    - Separator, then `Upload an image` with `ImagePlus` 16 × 16 muted.
  - Beside the picker: an outline small button, `data-testid="floorplan-upload"`,
    `title="Upload a PNG, JPEG or WebP image of your floor plan. A photo of a sketch works fine."`,
    `ImagePlus` 16 × 16, label `Upload your floor plan`, becoming `Uploading`
    while busy, disabled while uploading.
  - Hidden `<input type="file" accept="image/png,image/jpeg,image/webp">`,
    `data-testid="floorplan-file-input"`.
  - On error a full-basis line: `basis-full text-xs text-destructive`
    (`:203`), text = the fetch/upload error.
  - Toasts: `Upload failed` (+ error), `Floor plan added` /
    `${name} is now the current floor plan.` (see §4.6).

#### 1.5.2 Measuring (mode) dropdown

`:88-156`.

- Label: `Measuring`.
- Trigger button, `data-testid="summary-iperf"`,
  `field inline-flex h-9 w-auto max-w-[min(20rem,70vw)] items-center gap-2 text-left`,
  truncated text + `ChevronDown` 16 × 16 muted.
- **Mode string** (`:42-48`, verbatim shapes):

| Condition | Text |
| --- | --- |
| `measureSpeed` && a server address parses | `Signal and speed ({iperfServerAdrs})` |
| `measureSpeed` && no parsable server | `Signal and speed` |
| not `measureSpeed` | `Signal only` |

- Menu: `z-50 w-80 max-w-[90vw] rounded-md border bg-popover p-1 text-popover-foreground shadow-float`,
  `align="start"`, `sideOffset=4`. Item class
  `flex cursor-pointer items-start gap-2 rounded-sm px-2 py-1.5 text-sm outline-hidden data-highlighted:bg-accent`.
  - Item `data-testid="bar-mode-signal"` → `updateSettings({ measureSpeed: false })`.
    Check icon 16 × 16 `text-brand`, `invisible` when speed is on.
    Title `Signal only`, body `Nothing to set up. About 2 seconds per spot.`
    (body: `text-xs text-muted-foreground`).
  - Item `data-testid="bar-mode-speed"` → `updateSettings({ measureSpeed: true })`
    and, **if no server is set**, `onNavigate("settings")` (`:126-130`).
    Check icon invisible when speed is on. Title `Signal and speed`,
    body `Needs a second computer running iperf3, wired to the router.`
  - Separator (`my-1 h-px bg-border`).
  - Item `Speed test settings` with `Settings2` 16 × 16 muted → settings tab.

#### 1.5.3 Speed warning

`:158-168`. Only when `speedProblem` is non-null:

- `No speed test server set` when speed is on and no server parses;
- else `Newest point has no speed` when the newest point has no speed data
  (`hasSpeedData`, `src/lib/measurement-mode.ts:158-162`);
- otherwise not shown.

Rendered as a button → settings tab:
`flex items-center gap-1.5 rounded-md py-1 text-sm font-medium text-warning hover:underline focus-visible:…`,
`data-testid="summary-speed-warning"`, `TriangleAlert` 16 × 16.

#### 1.5.4 Points

`:170-184`. A button (→ points tab), `data-testid="summary-points"`,
`group flex items-baseline gap-2 rounded-md py-1 text-left …`.

- Label: `Points`
- Value (`tabular text-sm font-medium underline-offset-4 group-hover:underline`):

| Condition | Text |
| --- | --- |
| 0 points | `none yet` |
| all enabled | the total count, e.g. `7` |
| some disabled | `{enabled} of {total} enabled` |

#### 1.5.5 Last measured

`:186-191`. Only when `last > 0` (`last` = max `timestamp`, `:41`),
`data-testid="summary-last"`, `flex items-baseline gap-2`.

- Label: `Last measured`
- Value: `measuredAt(last)` (`tabular text-sm`), per `:11-22`:
  - **today** → local time only, `hour: "2-digit", minute: "2-digit"`
    (e.g. `14:07`);
  - **other day** → `toLocaleDateString([], { day: "numeric", month: "short" })`
    **plus** `year: "numeric"` only when the year differs, then
    `` `${date}, ${time}` `` → e.g. `3 Nov, 14:07` / `3 Nov 2024, 14:07`.
  - Locale is the device locale (no hard-coded English month names).

### 1.6 Help button placement

`src/components/help/HelpMenu.tsx:26-72` — rendered **outside** `<main>`,
after it, as the last child of the tab root.

- Trigger: `<button type="button" aria-label="Help" title="Help" data-testid="help-button">`
  with
  ```
  fixed bottom-4 right-4 z-30 inline-flex [body:has([data-testid=measurement-panel])_&]:hidden h-9 w-9 items-center justify-center rounded-full border bg-popover text-muted-foreground shadow-float transition-colors hover:text-foreground focus-visible:…
  ```
  → fixed **16px** from the bottom and right, **36 × 36** circle, border,
  `--popover` background, `shadow-float`, `CircleHelp` 16 × 16.
- It hides itself while the measurement panel is on screen (CSS
  `body:has([data-testid=measurement-panel])`), because the panel occupies the
  same corner. **[UNCLEAR]** how the port detects this — mirror it with app
  state, not CSS.
- Menu: `side="top" align="end"` `w-52` (208px). Items in §4.2.
- `ReportProblemDialog` is mounted next to the menu (`:70`), always present,
  shown by the report store (§4.3).

### 1.7 Shell toasts

Mounted once in the root layout (`src/app/layout.tsx:32-33`:
`<SettingsProvider>{children}</SettingsProvider><Toaster />`), viewport
top-right, below the header (`top-14 right-0 z-100`, `md:max-w-[380px]`,
`p-4`). Details in §4.6.

---

## 2. Settings tab

Component: `src/components/SettingsEditor.tsx`, rendered inside the tab panel
(`AppShell.tsx:133-135`).

- Root container: `mx-auto max-w-5xl` (`SettingsEditor.tsx:67`) → **max 1024px**,
  centred.
- Sections are **separated by hairlines, not cards** (`src/components/FormRow.tsx:6-42`):
  ```
  <section class="grid gap-6 border-b py-8 first:pt-0 last:border-b-0 md:grid-cols-[minmax(0,17rem)_minmax(0,1fr)] md:gap-10">
    <div>
      <h2 class="text-base font-semibold">{title}</h2>
      {description && <p class="mt-1 max-w-[36ch] text-sm text-muted-foreground">{description}</p>}
    </div>
    <div class="min-w-0 space-y-5">{children}</div>
  </section>
  ```
  - One column below `md`, two columns from `md`: left = title + description,
    fixed **272px** (`17rem`) max track; right = controls; gap **40px**;
    24px internal gap; 32px vertical padding; `first:pt-0`; no border on the
    last section.
  - Section title: 16px semibold `<h2>`.
  - Description: 14px muted, `max-width: 36ch`, 4px below the title.
  - Controls column: 20px between rows.
- Every field row (`FormRow`, `FormRow.tsx:45-72`): label on top (`Label`,
  14px/500), optional **help popover** (small "i" button, §2.14), control
  below, optional hint text under it (`text-xs text-muted-foreground`). 6px
  gaps. `FormRow` renders `<div class="grid gap-1.5">` and the label row is
  `flex items-center gap-1.5`.

Sections in order: **Measurement**, **This survey**, `Advanced` heading,
**Access point names**, **Usage counts**.

### 2.1 Section "Measurement"

`SettingsEditor.tsx:68-130`.

- Title: `Measurement`
- Description, verbatim:
  ```
  What happens when you click the floor plan. The signal is always measured; speed is optional and needs a second computer. Each survey keeps its own choice.
  ```
- First, when `speedSettingsFrom` is set (a survey created in this session
  inherited another survey's speed settings), a line
  `data-testid="speed-settings-copied"`, `text-sm text-muted-foreground`:
  ```
  Speed settings copied from {speedSettingsFrom}.
  ```
- Then `<SpeedSettings status={status} />` (§2.2–§2.6), then the macOS helper
  notice (macOS only, **N/A**), then the sudo row or the "no sudo" note
  (§2.7).

### 2.2 "What to measure" (Signal only / Signal and speed)

`src/components/SpeedSettings.tsx:121-145`.

```
<div role="radiogroup" aria-labelledby="measure-mode-label" class="grid gap-1.5">
  <span id="measure-mode-label" class="text-sm font-medium">What to measure</span>
  <div class="grid gap-2 sm:grid-cols-2">
```

- Group label, verbatim: `What to measure` (14px, weight 500).
- Two cards side by side from `sm`, stacked below, 8px gap.
- Card (`ModeOption`, `SpeedSettings.tsx:403-441`) is a **label** wrapping a
  native radio plus text:
  ```
  flex cursor-pointer gap-3 rounded-md border p-3 transition-colors
  hover:border-brand/50 has-focus-visible:ring-2 has-focus-visible:ring-ring
  ```
  checked → `border-brand bg-brand-soft/60`; unchecked → `bg-surface`.
  `data-testid` = the id, `data-state="checked" | "unchecked"`.
  Radio input: `mt-0.5 h-4 w-4 shrink-0 accent-brand dark:scheme-dark`,
  `name="measure-mode"`.
  Text block: `grid gap-0.5`; title `text-sm font-medium`; body
  `text-xs text-muted-foreground`.

| id | Title (verbatim) | Body (verbatim) |
| --- | --- | --- |
| `measure-mode-signal` | `Signal only` | `Nothing to set up. About 2 seconds per spot. Shows where the signal is weak.` |
| `measure-mode-speed` | `Signal and speed` | `Needs iperf3 here and on a second computer, wired to the router. About 6 to 10 seconds per spot. Shows the speed you actually get.` |

Selecting a card writes `updateSettings({ measureSpeed: false|true })`
immediately (no save button). Default for a new survey: **`measureSpeed: false`**
(`src/lib/survey-defaults.ts:106`: `measureSpeed: false, // new surveys measure signal only`).

### 2.3 Speed test server (only when "Signal and speed")

`SpeedSettings.tsx:149-192`.

- Row id `iperfServer`.
- Label, verbatim: `Speed test server (uses iperf3)`
- Help (popover), verbatim (backticks are part of the text):
  ```
  The address of a second computer on your network that runs `iperf3 -s`, e.g. 192.168.1.10, 192.168.1.10:5201, nas.local or [fe80::1]:5201. The port defaults to 5201.
  ```
- Input: `id="iperfServer"`, `type="text"`, `autoComplete="off"`,
  `spellCheck={false}`, `placeholder="192.168.1.10"`, `class="max-w-sm"`,
  value = `settings.iperfServerAdrs`, `onChange` stores
  **`e.target.value.trim()`** (trailing/leading whitespace never saved).
- Test-connection button: outline, small, `data-testid="speed-test-connection"`,
  icon `PlugZap` 14 × 14, or `Loader2` 14 × 14 with `animate-spin` while
  checking; label `Test connection`; **disabled when `!parsed || checking`**.
  Behaviour: `POST /api/speed-test` with `{ server }`; on HTTP error the reason
  becomes `` `The app answered ${res.status}.` ``; on throw `String(err)`.
  Result is remembered **per address** — a result only shows for the address it
  was made for (`:96-98`).
- Hint under the field (`:153-161`), exactly one of:

| Condition | Hint |
| --- | --- |
| no address | `Enter the address of the computer that runs iperf3 -s.` |
| address does not parse | `This doesn't look like an address. Use a host name or IP address, optionally followed by :port.` |
| parses and is local | `This is this computer: the test would not go over Wi-Fi. Use another computer on your network.` |
| parses, not local | (no hint) |

  "Local" test (`:116-117`): `/^(localhost|127\.|::1$)/i.test(parsed.host.toLowerCase())`.
- Address grammar (`src/lib/measurement-mode.ts:110-146`): `host`, `host:port`,
  `[ipv6]`, `[ipv6]:port`, bare IPv6 (no port possible); port 1–65535; default
  port **5201** (`DEFAULT_IPERF_PORT`).

### 2.4 Setup checklist (only when "Signal and speed")

`SpeedSettings.tsx:194-231`:

```
<ul aria-label="Speed setup" data-testid="speed-checklist"
    class="grid max-w-xl gap-2 rounded-md border bg-surface p-3 text-sm">
```

Three items (`ChecklistItem`, `:443-482`); each `<li class="flex gap-2.5"
data-testid="…" data-state="ok|bad|unknown|advice">` with a 16 × 16 icon
(`mt-0.5 shrink-0`), a `font-medium` title and a
`wrap-break-word text-xs text-muted-foreground` detail. Icon colours:
`ok` → `Check` in `--success`; `bad` → `X` in `--destructive`;
`unknown` → `CircleHelp` muted; `advice` → `Cable` muted.

| testid | state | Title | Detail |
| --- | --- | --- | --- |
| `check-iperf3` | `unknown` when no status; else `ok` when `iperf3` truthy, `bad` otherwise | `iperf3 installed on this computer` | no status → `Checking.`; ok and mock mode → `Mock mode makes up the speed results.`; ok otherwise → the iperf3 version string itself; bad → `` `Not found, so speed tests are skipped. ${installHint(status)}` `` |
| `check-server` | `unknown` with no check result; `ok`/`bad` from `reachable` | `Speed test server answers` | no result → `Click Test connection to check.`; ok → `` `${address} accepted the connection.` ``; bad → `check.reason` |
| `check-wired` | always `advice` | `Server wired to the router` | `Connect the server with a cable. Over Wi-Fi it shares the air with this laptop, and the result is roughly halved.` |

`installHint` (`SpeedSettings.tsx:48-58`) — exact strings:

| Condition | String |
| --- | --- |
| Docker or Podman | `Rebuild the container image.` |
| `darwin` | `Install it with Homebrew: brew install iperf3.` |
| `win32` | `Install it so it is on your PATH, for example scoop install iperf3, choco install iperf3 or winget.` |
| anything else | `Install it with your package manager, for example sudo apt install iperf3.` |

**[DECIDE]** for HarmonyOS: none of these apply (the device *is* the client and
there is no iperf3 binary). The port needs its own wording for the `bad` case
and for `check-iperf3`'s title.

### 2.5 Test duration

`SpeedSettings.tsx:233-247`.

- Row id `testDuration`.
- Label: `Test duration (seconds)`
- Help, verbatim:
  ```
  Each spot tests download and upload speed. A connection takes a second or two to reach full speed, so 5 seconds per test (the default) gives steady numbers; 3 is the least that does.
  ```
- Control: `NumberField` (`src/components/NumberField.tsx`) —
  `type="number"`, `inputMode="decimal"`, **min 1, max 60, step 1**,
  `class="max-w-32"` (128px), `tabular`.
  - Default value **5** (`survey-defaults.ts:110`).
  - Commit rule (`NumberField.tsx:33-40`): keep the typed string as the draft;
    if `parseFloat` is not finite, or below `min`, or above `max`, **do not
    call `onChange`** (the draft stays on screen until blur); on blur the draft
    resets to the current committed value.
  - Saved value is `Math.round(n)` (`SpeedSettings.tsx:245`).
- No hint, no validation message.

### 2.6 Jitter and lost packets (UDP tests)

`SpeedSettings.tsx:249-263`.

- Row id `udpTests`.
- Label: `Jitter and lost packets`
- Help, verbatim:
  ```
  Also send at a fixed rate (UDP) in both directions and record jitter and lost packets, which matter for calls and games. Doubles the time per spot; download and upload speed don't need it.
  ```
- Control: a `<label class="flex items-center gap-2.5 text-sm">` containing the
  `Switch` (`id="udpTests"`, `data-testid="udp-tests"`) and a text that follows
  the value:
  - on → `Measured (UDP tests on)`
  - off → `Not measured`
- Default **false** (`survey-defaults.ts:111`: `udpTests: false, // TCP only: half the time per spot`).
- Switch geometry (`src/components/ui/switch.tsx:14-24`): track
  `h-6 w-11` = **44 × 24**, fully rounded, 2px transparent border; checked →
  `bg-brand`, unchecked → `bg-input`. Thumb **20 × 20** white circle with
  `shadow-sm`, `translate-x-5` (20px) when checked, `0` when not.
  Disabled → `opacity-50`, `cursor-not-allowed`.

### 2.7 Advanced: iperf3 options (collapsed)

`SpeedSettings.tsx:265-313`, only when "Signal and speed".

- `Accordion type="single" collapsible class="max-w-xl"` — one item open at a
  time, item `value="commands"` with `border-b-0` (no rule above the trigger).
- Trigger, verbatim: `Advanced: iperf3 options`, `data-testid="iperf-commands-toggle"`,
  `class="py-1 text-sm font-medium"` + the shared trigger styling
  (`flex flex-1 items-center justify-between … hover:underline`, `ChevronDown`
  16 × 16 rotating 180° when open, `duration-200`). Header is
  `AccordionPrimitive.Header` = `display:flex`.
- Content (`AccordionContent`, animated height **0.2s ease-out**, inner
  `pb-4 pt-0` + `space-y-4 pt-3` from the caller):
  - Intro paragraph, `text-sm text-muted-foreground`, verbatim (the `-b 100M`
    is a monospace `<code>`; the visible text is):
    ```
    Extra options added to the iperf3 command of each test. The fixed-rate (UDP) tests are capped at 100 Mbps by -b 100M.
    ```
  - Four option fields, in this order (`SpeedSettings.tsx:279-297`), each a
    `FormRow` with an `Input` (`font-mono text-xs`, `placeholder="No extra options"`,
    `aria-invalid` when in error):

| key | Label | Help |
| --- | --- | --- |
| `tcpDownload` | `Download (TCP)` | `IPERF_HELP` |
| `tcpUpload` | `Upload (TCP)` | `IPERF_HELP` |
| `udpDownload` | `Fixed-rate download (UDP)` | `UDP_HELP` |
| `udpUpload` | `Fixed-rate upload (UDP)` | `UDP_HELP` |

  `IPERF_HELP`, verbatim:
  ```
  Extra iperf3 options for this test, separated by spaces, for example -P 4 for four parallel streams. The server, port and duration come from the settings above. See https://iperf.fr/iperf-doc.php for the options.
  ```
  `UDP_HELP`, verbatim:
  ```
  -b 100M caps the fixed-rate (UDP) tests at 100 Mbps, which is safe on most networks. If your UDP results sit at exactly 100 Mbps, raise it (for example -b 500M).
  ```

  Default options (`src/lib/iperfUtils.ts:28-33`):
  `tcpDownload: []`, `tcpUpload: []`, `udpDownload: ["-b","100M"]`,
  `udpUpload: ["-b","100M"]`.

  - Field behaviour (`IperfOptionsField`, `SpeedSettings.tsx:327-401`):
    - The typed text is the source of truth; it is parsed on every change with
      `splitArgs` (spaces separate, `"`/`'` quote, nothing expanded).
    - `splitArgs` returns `null` on an unclosed quote → error
      `A quote is not closed.`
    - `iperfArgsProblem(args)` → error `` `This ${problem}.` `` where `problem`
      is one of: `has too many options` (> 40 args), `has an option that is too
      long` (arg > 200 chars), `has a line break in an option` (`\0`, `\r`,
      `\n`), or `` `sets ${name} (${reason}), which the app sets itself` `` for a
      managed option.
    - Managed options and their reasons (`iperfUtils.ts:39-54`), with the
      *first two characters* used for short flags and the part before `=` for
      `--long`:
      `-c` / `--client` → `the server, from Settings`;
      `-p` / `--port` → `the port, from the server address`;
      `-t` / `--time` → `the test duration, from Settings`;
      `-J` / `--json` → `the JSON output the app reads`;
      `-R` / `--reverse` → `download or upload, by test`;
      `-u` / `--udp` → `TCP or UDP, by test`;
      `-s` / `--server` → `server mode`.
    - Hint line under the field — error state: the error text plus
      ` Not saved.` in `--destructive`, `role="alert"`,
      `data-testid="iperf-options-error-{test}"`. Normal state: monospace
      `` `Runs: {before} {draft.trim()} {after}` `` (the typed part is styled
      `text-foreground`, the rest inherits the muted hint colour).
    - `before`/`after` from `iperfFixedPart` (`iperfUtils.ts:57-69`):
      `before` = `iperf3 -c <server> -t <duration>` + ` -R` if the test is a
      download + ` -u` if it is UDP; `after` = `-J`. So:
      - `tcpDownload` → `Runs: iperf3 -c <server> -t <duration> -R … -J`
      - `tcpUpload` → `Runs: iperf3 -c <server> -t <duration> … -J`
      - `udpDownload` → `Runs: iperf3 -c <server> -t <duration> -R -u … -J`
      - `udpUpload` → `Runs: iperf3 -c <server> -t <duration> -u … -J`
    - A draft that differs from the saved value but parses cleanly is saved
      immediately; `formatArgs` re-renders a saved value (quoting arguments that
      contain spaces or quotes).
  - Reset button: ghost, small, `RotateCcw` 14 × 14, label
    `Reset options to defaults`; sets `iperfCommands` to a copy of
    `defaultIperfCommands` for **all four** tests.

### 2.8 sudo password row — **[N/A on HarmonyOS]**

`SettingsEditor.tsx:106-129`. Present only when `needsSudo` (`:36-44`):

```ts
!status || (status.mockMode
  ? !!status.mockNeedsSudo
  : !status.docker && status.platform !== "win32" && !helperWorks && !helperPending)
```

So on a non-macOS, non-Windows, non-Docker host **without** the macOS helper
(i.e. Linux, and by extension any future platform such as HarmonyOS) the row
**would** render. The port must not ship a password field for a capability it
cannot use.

For completeness, the upstream row is:

- Row id `sudoPassword`.
- Label: `sudo password`
- Help, verbatim:
  ```
  macOS (wdutil) needs administrator rights to read the Wi-Fi signal. Linux (iw) usually doesn't. If a measurement needs it, the app asks for it then. The password is kept in memory only, until the app quits, and never written to disk. Measurements an AI agent starts use it too.
  ```
- Hints:
  - `darwin` and the helper errored →
    `` `Required: the Wi-Fi helper did not work (${macHelper.helper.error}). Not saved.` ``
  - `darwin`, desktop app →
    `Required: the app's Wi-Fi helper is missing, so the signal is read with wdutil. Not saved.`
  - `darwin` otherwise →
    `Required, unless you build the Wi-Fi helper (npm run build:macos-helper). Not saved.`
  - other platforms → `On Linux, only if a measurement asks for it. Not saved.`
- Control: `PasswordInput` (`src/components/PasswordInput.tsx`) inside
  `max-w-sm`:
  - input `type` toggles `password`/`text`, `placeholder="Enter password"`,
    `autoComplete="off"`, right padding `pr-10`, value bound to
    `settings.sudoerPassword` via `updateSettings({ sudoerPassword })`.
  - Show/hide button: `absolute right-1 top-1/2`, **28 × 28** (`h-7 w-7`),
    `aria-label` = `Hide password` / `Show password`, icons `EyeOff` / `Eye`
    16 × 16.
  - The password is **never persisted**: it lives in client memory, is debounced
    400 ms to `PUT /api/sudo-password` (server memory only), and is stripped
    from every settings read/write (`GlobalSettings.tsx:177-197`).

**Port decision:** omit the whole row, and omit the `sudo-not-needed` note's
platform wording. See §2.9 for the note; **[DECIDE]** its HarmonyOS sentence.

### 2.9 "No sudo password needed here" note

`SettingsEditor.tsx:91-105`. Shown when `status && !needsSudo && !helperWorks && !helperPending`,
`data-testid="sudo-not-needed"`, `text-sm text-muted-foreground`. Base text
verbatim:

```
No sudo password needed here: {reason}
```

with `reason` one of:

| Condition | Reason |
| --- | --- |
| mock mode && desktop app | `mock mode makes up the measurements. Start the app without WIFI_HEATMAPPER_MOCK for real ones.` |
| mock mode && not desktop | `mock mode makes up the measurements. Run `npm run dev` for real ones.` (backticks literal) |
| Docker | `the container already runs as root.` |
| otherwise | `Windows reads the signal without it.` |

### 2.10 Section "This survey"

`SettingsEditor.tsx:132-180`.

- Title: `This survey`
- Description, verbatim:
  ```
  Each floor plan keeps its own survey. Pick or upload a floor plan at the top of the page.
  ```

Three rows:

**Row 1 — `Survey file`**

- Hint: `Points and settings of this floor plan. Download it to keep a copy or share it.`
- If a floor plan is selected:
  - `<code data-testid="survey-path" class="break-all rounded bg-muted px-1.5 py-0.5 font-mono text-xs">`
    showing `surveyPath(status, floorplanImageName)` (`SettingsEditor.tsx:205-210`):
    `` `${status.dataDir}` + sep + `surveys` + sep + `${sanitizeFilename(name)}.json` ``,
    sep = `"\\"` when `platform === "win32"`, else `"/"`; when there is no
    status: `` `data/surveys/${file}` `` (forward slashes).
    `sanitizeFilename` (`src/lib/utils.ts:25-27`): `name.replace(/[^a-zA-Z0-9._-]/g, "_")`.
  - `ExportSurveyButton` with `variant="outline"`, `testId="export-json-settings"`,
    child text `Download` (§5.2).
  - Wrapper: `flex flex-wrap items-center gap-x-3 gap-y-1.5` (12px / 6px).
- Else: `<p class="text-sm text-muted-foreground">No floor plan yet.</p>`

**Row 2 — `Settings from another survey`**

- Help, verbatim:
  ```
  Copy the speed settings, access point names or heat map look of another floor plan's survey into this one. Points and the floor plan stay as they are.
  ```
- Control: `CopySettingsDialog` trigger, outline small button, `Copy` icon
  16 × 16, label `Copy settings from…` (U+2026 ellipsis),
  `data-testid="copy-settings-open"`. Dialog in §4.4.

**Row 3 — `Delete`**

- Hint: `Removes the floor plan image and all its points.`
- Control: `DeleteFloorplanButton` (§4.5.1): outline small button, `Trash2`
  16 × 16, label `Delete this floor plan`, disabled when no floor plan,
  `data-testid="floorplan-delete"`.
- After a confirmed delete (`SettingsEditor.tsx:46-64`):
  `DELETE /api/media/{name}`; on failure a destructive toast
  `Could not delete floor plan` + the server's `error` (or `statusText`) and it
  stops; then `DELETE /api/settings?name={name}`; toast
  `Floor plan deleted` / `{name}`; then switch to `DEFAULT_FLOORPLAN`
  = `"Demo flat.png"` (`GlobalSettings.tsx:40`).

### 2.11 "Advanced" heading

`SettingsEditor.tsx:182-187` — a bare `<h2>`, **not** a `FormSection`:

```
<h2 class="border-b pb-3 pt-6 text-sm font-medium uppercase tracking-wide text-muted-foreground" data-testid="settings-advanced">Advanced</h2>
```

→ 14px, weight 500, uppercase, letter-spacing wide, muted, 1px bottom rule,
24px above (plus the previous section's 32px) and 12px below.

### 2.12 Section "Access point names"

`SettingsEditor.tsx:189-197`.

- Title: `Access point names`
- Description, verbatim:
  ```
  Optional. Name your access points by MAC address and the survey shows the name instead of the address.
  ```
- Control: `EditableApMapping` (`src/components/ApMapping.tsx`), `data-testid="ap-mapping"`,
  `space-y-2`:
  - Empty state: `No access points named yet.` (14px muted).
  - One row per mapping: `grid grid-cols-[1fr_1fr_2.25rem] gap-2` (two equal
    fields + a **36px** icon column):
    - name input, `aria-label="Access point name"`, `placeholder="Living room AP"`;
    - MAC input, `aria-label="MAC address"`,
      `placeholder="9E:05:D6:96:E8:30"`, `font-mono text-xs`;
    - ghost icon 36 × 36 button, `aria-label="Remove access point"`, `Trash2`
      16 × 16.
  - Validation on commit (blur / remove / add): each non-empty MAC must match
    `isValidApPattern`; otherwise the row shows, in `text-xs text-destructive`:
    ```
    A MAC address has 12 hex digits, e.g. 9E:05:D6:96:E8:30, or ends with *
    ```
    and **nothing is saved** until it is valid.
  - Saved values: `apName` trimmed, `macAddress` normalised (punctuation
    removed, lowercased).
  - Helper text: `End a MAC address with * to match every address that starts with it.`
  - Add button: outline small, `Plus` 14 × 14, label `Add access point`.

### 2.13 Section "Usage counts" (privacy)

`src/components/UsageCountsSettings.tsx`.

- Title: `Usage counts`
- Description, verbatim:
  ```
  Anonymous counts of installs, app starts and measurements. Never network names, addresses or results.
  ```
- Layout: `flex items-start gap-3` — the `Switch` (`id="usageCounts"`,
  `data-testid="usage-toggle"`, `aria-describedby="usage-status"`) then a
  `grid gap-0.5` block with:
  - `<label for="usageCounts" class="text-sm font-medium">Send anonymous usage counts</label>`
  - status paragraph, `id="usage-status"`, `data-testid="usage-status"`,
    `text-xs text-muted-foreground`:

| State | Text |
| --- | --- |
| info not loaded | `Checking…` |
| `offReason` set | `describeOffReason(offReason, { desktopApp })` (table below) |
| on | `On. Saved for this computer, not in your surveys.` |

- The switch is **disabled** while `info` is null and whenever the reason is
  locked (`isLockedOff`: any reason except `null` and `"setting"`).
- `describeOffReason` (`src/lib/usage-counts.ts:48-70`), verbatim:

| reason | Text |
| --- | --- |
| `env` | `Off: WIFI_HEATMAPPER_TELEMETRY is set to turn it off.` |
| `dnt` | `Off: DO_NOT_TRACK is set on this computer.` |
| `mock` | desktop app → `Off in mock mode: the measurements are made up, so nothing is counted.`; else `Off in mock mode (WIFI_HEATMAPPER_MOCK): the measurements are made up, so nothing is counted.` |
| `ci` | `Off: CI is set, so this looks like an automated test run.` |
| `dev` | `Off in the development server (npm run dev). Set WIFI_HEATMAPPER_TELEMETRY=1 to send them anyway.` |
| `test` | `Off while tests run.` |
| `setting` | `Off: you turned it off here.` |

- Last-sent line, `data-testid="usage-last-sent"`, `text-sm text-muted-foreground`:
  - some → `` `Last sent: ${event}, ${formatTime(at)}.` `` where
    `formatTime` = `new Date(iso).toLocaleString()` (falls back to the raw
    string when unparseable);
  - none → `Nothing sent from this computer yet.`
- Accordion `type="multiple"`, `class="max-w-[70ch]"` (two independent items):
  - **`Why`** (`data-testid="usage-why-toggle"`, content `data-testid="usage-why"`,
    `leading-relaxed`): content is `USAGE_COUNTS_WHY` + a space +
    `USAGE_COUNTS_PROMISE`, verbatim:
    ```
    I build wifi-heatmapper on my own, and I only keep working on it if people actually use it. Anonymous counts of installs, app starts and measurements tell me that, and honestly keep me motivated. Nothing identifies you: no IP address is stored, and no network names or results are sent. You can turn it off any time.
    ```
  - **`What's sent`** (source `What&apos;s sent` → renders `What's sent`;
    `data-testid="usage-sent-toggle"`). Content, `grid gap-3`:
    1. Paragraph, `max-w-[70ch] text-sm text-muted-foreground`, verbatim:
       ```
       A measurement sends exactly this. Install (once) and App start (at most once a day) send the same without speed_test, which only says whether this survey runs speed tests, never what they measured. The install id is a random id made on this computer; it is only in the User-Agent header, which the server uses to count each install once a day and does not store.
       ```
       (`speed_test` is a monospace `<code class="rounded bg-muted px-1 py-0.5 font-mono text-xs">`.)
    2. The exact request as a `<pre>`, `data-testid="usage-sample"`,
       `class="max-h-80 overflow-auto whitespace-pre-wrap break-all rounded-md border bg-muted/40 p-3 font-mono text-xs"`, built as:
       `` `POST ${info.sample.endpoint}\n` `` + one `Key: Value` line per header
       + `\n\n` + `JSON.stringify(info.sample.body, null, 2)`.
    3. Paragraph, same width/style, with the off-switches and the privacy link:
       ```
       To turn it off without opening the app, start it with WIFI_HEATMAPPER_TELEMETRY=0 or DO_NOT_TRACK=1. Privacy and usage counts lists everything in detail.
       ```
       Both env vars are monospace `<code>`s. Link text `Privacy and usage counts`,
       `href="https://wifi-heatmapper.danielalder.cz/docs/privacy"`
       (`SITE_URL` + `/` + `PRIVACY_DOC_PATH`), `class="text-brand underline-offset-4 hover:underline"`,
       `data-testid="usage-privacy-link"`, `target="_blank"`, `rel="noreferrer"`.
- Toggle failure → toast §4.6 #4.
- Data source: `GET /api/telemetry` → `UsageCountsInfo`
  (`src/lib/usage-counts.ts:34-45`); toggling → `PATCH /api/telemetry`
  `{ enabled }`; a shared one-shot cache (`src/hooks/useUsageCounts.ts`).
- **[N/A on HarmonyOS]** unless the port keeps an app-analytics channel; if it
  does not, omit the section entirely rather than showing a dead switch
  (**[DECIDE]**).

### 2.14 Help popovers (`PopoverHelper`)

`src/components/PopoverHelpText.tsx:9-28` — the "i" next to any label with
`help`:

- Trigger: `<button type="button" aria-label="More information">`,
  `inline-flex h-5 w-5 items-center justify-center rounded-full text-muted-foreground hover:bg-accent hover:text-foreground`,
  `Info` icon 14 × 14.
- Content: popover `side="top" align="start"`, `class="w-72 p-3 text-sm leading-relaxed shadow-float"`
  → 288px wide, 12px padding, 14px text, 1.625 line-height, `--popover`
  background, 1px border, 6px radius.
- Touch consideration: a 20 × 20 target is below the HarmonyOS minimum; the
  port should keep the visual size but widen the hit area (**[DECIDE]**, not
  upstream behaviour).

### 2.15 Theme switch (header, not Settings)

`src/components/ThemeToggle.tsx`:

- Ghost icon button 36 × 36, `data-testid="theme-toggle"`.
- `aria-label` = `Switch to light theme` when dark, else `Switch to dark theme`.
- `title` = `Light theme` when dark, else `Dark theme`.
- Icon 16 × 16: `Sun` when dark (meaning "switch to light"), `Moon` when
  light, an empty 16 × 16 box while the theme is unknown.
- Toggling flips the `.dark` class on the document root and remembers it:
  - storage key **`wifi-heatmapper-theme`** in `localStorage`, values
    `"dark"` / `"light"`;
  - if the new value equals the OS preference, the key is **removed** so the
    app keeps following the OS (`ThemeToggle.tsx:16-24`);
  - storage failures are swallowed.
- Before first paint, an inline script sets the class (`src/app/layout.tsx:18`),
  reproduced verbatim:
  ```js
  (function(){try{var t=localStorage.getItem("wifi-heatmapper-theme");var d=t==="dark"||((!t||t==="system")&&window.matchMedia("(prefers-color-scheme: dark)").matches);document.documentElement.classList.toggle("dark",d);}catch(e){}})();
  ```
  So the effective default is `"system"`. Dark mode follows the **class**, not
  the media query, after load.
- ArkTS: `AppStorage`/`Preferences` key `wifi-heatmapper-theme` with the same
  three effective states (light / dark / follow system); follow the system
  colour mode when the key is absent.

### 2.16 Settings save pipeline (debounce, merge, order)

`src/components/GlobalSettings.tsx`.

- **Debounce**: `const SAVE_DEBOUNCE_MS = 400;` (`:43`). Every settings change
  after the last one restarts a 400 ms timer; when it fires the accumulated
  patch is sent.
- **Merge** (`:378-388`): if a draft is pending for the same survey, patches are
  shallow-merged `{...draft.patch, ...patch}` — so a slider drag or fast typing
  becomes one PATCH with the last value per key. If the survey changed, the old
  draft is flushed first.
- **Sudo password**: also debounced by 400 ms, but sent to
  `PUT /api/sudo-password` (never in the settings patch; `toPatch` skips the key
  at `:184`).
- **Allowed patch keys** (`src/lib/survey-ops.ts:17-36`): `measureSpeed`,
  `iperfServerAdrs`, `testDuration`, `udpTests`, `apMapping`, `accessPoints`,
  `dimensions`, `radiusDivider`, `maxOpacity`, `minOpacity`, `blur`,
  `showPointValues`, `pointValueScale`, `pointValueOpacity`, `pointValueColor`,
  `gradient`, `heatmapRanges`, `iperfCommands`. Any other key is logged as
  `updateSettings: "{key}" is not a setting` and dropped.
- **Point changes are not debounced**: `sendNow` flushes the pending settings
  draft first, then enqueues the point operation (`:392-399`).
- **Ordering**: all operations go through one promise chain (`queue`,
  `:237`, `:256-273`), so they reach the server strictly in the order made.
  Each answer replaces the local survey; unanswered operations are replayed on
  top of the last server answer so the UI feels immediate
  (`current()`, `:239-249`).
- **Flush on leave** (`:302-315`): on `visibilitychange` → hidden and on
  `pagehide`, the pending patch is flushed with `keepalive: true`; on unmount
  without keepalive.
- **Failures** toast `Change not saved` (or `Could not read the survey` for a
  load) with the error message, and the operation is dropped (`:157-175`).
- **One-time migration** toast on first run (`:333-344`):
  title `Survey data migrated`, description
  `` `Moved ${count} survey(s) from browser storage into data/surveys/ as JSON files.` ``

**[N/A on HarmonyOS]** as written (no HTTP server); keep the 400 ms debounce,
the merge semantics and the strict ordering, and persist to the local survey
store instead.

---

## 3. Points table

Component: `src/components/PointsTable.tsx` (default export
`SurveyPointsTable`). Rendered by `AppShell.tsx:142-148` with
`data={settings.surveyPoints}`, `surveyPointActions` and
`apMapping={settings.apMapping}`.

Table engine: TanStack Table v9 with explicit features (column filtering,
global filtering, column visibility, sorting, row selection, pagination;
`PointsTable.tsx:79-96`). Pagination: `{ pageIndex: 0, pageSize: 25 }`
(`:378`). Sorting default: **none** (`sorting` starts `[]`, `:153`).
Selection is keyed by **point id**, not row index (`:368`).

### 3.1 Header block

`PointsTable.tsx:406-428`:

- Left: `<h1 class="text-lg font-semibold">Survey points</h1>` (18px semibold)
  and a description, `text-sm text-muted-foreground`:
  ```
  Every measurement in this survey. Switch a point off to leave it out of the heat maps, or delete the ones that went wrong.
  ```
- Right: `flex gap-2` with
  - **Export CSV** — outline, small, `Download` 14 × 14, `data-testid="export-csv"`,
    **disabled when `data.length === 0`**;
  - **Export JSON** — `ExportSurveyButton` defaults (`variant="outline"`,
    label `Export JSON`, `testid="export-json"`), disabled when there is no
    floor plan.
- Wrapper: `flex flex-wrap items-end justify-between gap-3`.

### 3.2 Toolbar

`PointsTable.tsx:430-510`, `flex flex-wrap items-center gap-2`:

1. **Filter input** — `placeholder="Filter points"`,
   `aria-label="Filter points"`, `class="max-w-xs"` (320px), bound to the global
   filter state. It matches text and number columns only: a column is
   searchable when the first row's value for it is a `string` or a `number`
   (`:370-373`), so e.g. the booleans (`isEnabled`) and object-valued columns
   are never matched. Matching is TanStack's `includesString` (case-insensitive
   substring).
2. **Columns** button — outline, small, `Columns3` 14 × 14, label `Columns`;
   menu aligned start, `max-h-[60vh] overflow-y-auto`; one checkbox item per
   **hideable** column, labelled by the header string (the `select` column is
   not hideable, `:231`). Toggling changes that column's visibility.
3. **Selection bar**, only when at least one row is selected (`:466-509`):
   ```
   ml-auto flex flex-wrap items-center gap-2 rounded-md border bg-brand-soft/60 py-1 pl-3 pr-1 text-sm
   ```
   - `<span class="tabular">{n} selected</span>` → e.g. `3 selected`
   - **`Use`** — ghost, small → sets `isEnabled: true` on every selected point
   - **`Ignore`** — ghost, small → sets `isEnabled: false` on every selected
     point
   - **`Delete`** — ghost, small, `text-destructive hover:text-destructive`,
     `Trash2` 14 × 14, `data-testid="delete-selected"`; opens the bulk-delete
     confirmation (§4.5.2), and on confirm deletes every selected point and
     clears the selection
   - **`Clear`** — ghost, small → clears the selection only

There is **no per-row delete, rename or enable button** beyond the two described
in §3.4 (`Name` cell, `Used` switch). The `Use`/`Ignore`/`Delete` bulk actions
operate on the selected rows, which may span pages.

### 3.3 Columns

`PointsTable.tsx:208-353`. Column definition order (this is also the left-to-right
order in the table):

| # | accessor / id | Header (verbatim) | Align | Visible by default |
| --- | --- | --- | --- | --- |
| 1 | `select` | (checkbox) | – | yes (not hideable) |
| 2 | `id` | `Point` | left | **no** |
| 3 | `label` | `Name` | left | yes |
| 4 | `enabled` (`isEnabled`) | `Used` | right | yes |
| 5 | `signalQuality` | `Signal %` | right | yes |
| 6 | `rssi` | `Signal dBm` | right | **no** |
| 7 | `noise` | `Noise dBm` | right | **no** |
| 8 | `snr` | `SNR dB` | right | **no** |
| 9 | `band` | `Band` | right | yes |
| 10 | `channel` | `Channel` | right | **no** |
| 11 | `accessPoint` | `Access point` | left | yes |
| 12 | `ssid` | `Network` | left | **no** |
| 13 | `tcpDownloadMbps` | `Download Mbps` | right | yes |
| 14 | `tcpUploadMbps` | `Upload Mbps` | right | yes |
| 15 | `udpDownloadMbps` | `UDP download Mbps` | right | **no** |
| 16 | `udpUploadMbps` | `UDP upload Mbps` | right | **no** |
| 17 | `security` | `Security` | left | **no** |
| 18 | `txRate` | `TX rate` | right | **no** |
| 19 | `phyMode` | `Wi-Fi standard` | right | **no** |
| 20 | `channelWidth` | `Width MHz` | right | **no** |
| 21 | `x` | `X` | right | **no** |
| 22 | `y` | `Y` | right | **no** |
| 23 | `timestamp` | `Measured` | right | yes |

Initial visibility map (`:154-171`) sets these to `false`: `id`, `rssi`, `noise`,
`snr`, `ssid`, `security`, `txRate`, `phyMode`, `channelWidth`, `channel`, `x`,
`y`, `udpDownloadMbps`, `udpUploadMbps`. Everything else starts visible.

**Speed columns are dropped from the table entirely** when no point has speed
data (`hasSpeed = data.some(hasSpeedData)`, `:150`; filter at `:354-359`,
`SPEED_COLUMNS` = the four Mbps accessors `:136-141`). They are not merely
hidden — they do not exist, so they also disappear from the Columns menu.

The `heading` of a column is the header string; sorting is enabled on every
column except `select` (`enableSorting: false`, `:231`).

### 3.4 Cell formatting

Row data mapping (`:178-205`):

| Row field | Source |
| --- | --- |
| `id` | `point.id` (e.g. `Point_1`) |
| `label` | `point.label \|\| point.id` (used for sorting/filtering, i.e. it sorts by the visible name) |
| `x`, `y` | `point.x`, `point.y` |
| `ssid` | `wifiData.ssid` |
| `bssid` | `wifiData.bssid` |
| `accessPoint` | `apNameFor(bssid, apMapping) ?? ""` |
| `rssi` | `wifiData.rssi` (dBm, integer) |
| `noise` | `validNoise(wifiData.noise)` → finite negative number, else **null** |
| `snr` | `snrOf(wifiData)` → `rssi - noise`, **null** if either is unknown or `rssi` is 0 |
| `signalQuality` | `wifiData.signalStrength \|\| rssiToPercentage(rssi)` (percent, integer) |
| `channel` | `wifiData.channel` |
| `security` | `wifiData.security` |
| `txRate` | `wifiData.txRate` |
| `phyMode` | `wifiData.phyMode` |
| `channelWidth` | `wifiData.channelWidth` |
| `band` | `` `${wifiData.band} GHz` `` when band is truthy, else `""` |
| `tcpDownloadMbps` etc. | `toMbps(test)` = `test ? Math.round((test.bitsPerSecond / 1_000_000) * 100) / 100 : null` |
| `timestamp` | `point.timestamp` (ms) |
| `isEnabled` | `point.isEnabled` |

`rssiToPercentage` (`src/lib/utils.ts:29-34`): `0` → 0 (no reading), `≤ -100` →
0, `≥ -40` → 100, else `Math.round(((rssi + 100) / 60) * 100)`.

Per-cell rendering:

1. **select** — header checkbox selects/deselects **all rows on the current
   page only** (`toggleAllPageRowsSelected`), `aria-label="Select all rows on this page"`,
   indeterminate when some but not all page rows are selected. Row checkbox
   `aria-label={`Select ${id}`}`.
2. **Point** — the raw id text.
3. **Name** — `PointLabel` (`src/components/PointLabel.tsx`), `class="max-w-48"`:
   - Idle: a `<button type="button" title="Rename this point">` with
     `data-testid="point-name"`, `group inline-flex min-w-0 items-center gap-1.5 rounded px-1 -mx-1 text-left hover:bg-accent`,
     showing `pointName(point)` = `label.trim() || id`, truncated, plus a
     `Pencil` icon **12 × 12** (`h-3 w-3`) in muted that is `opacity-0` until
     hover/focus, and an sr-only `Rename`.
   - Editing: an `Input` (autofocus, text selected on focus) with
     `class="h-7 px-2 py-0 text-sm"` (28px tall), `maxLength={60}`
     (`POINT_LABEL_MAX`), `placeholder={id}`, `aria-label={`Name of ${id}`}`,
     `data-testid="point-name-input"`.
     - **Enter** → save; **Escape** → cancel and `stopPropagation` (so it does
       not close a surrounding dialog); **blur** → save.
     - Saving runs `cleanPointLabel`: trim, cut to **60** characters, trim
       again, and `""` removes the label. Saved through
       `surveyPointActions.update(point, { label })` only when the value
       actually changed.
4. **Used** — a `Switch` bound to `isEnabled`,
   `aria-label={`Use ${id} in heat maps`}`, writes
   `surveyPointActions.update(point, { isEnabled })` immediately (no debounce).
5. **Signal %** — `inline-flex items-center gap-2` with:
   - a **10 × 10** swatch: `h-2.5 w-2.5 rounded-full border border-black/15`,
     background = the survey gradient's colour at `percent / 100` with alpha 1
     (`signalColor`, `:649-651`; `objectToRGBAString({...getColorAt(p/100, gradient), a: 1})`);
   - the integer percentage.
   - When the point is disabled, an sr-only ` (ignored)` is appended inside the
     cell. (Screen-reader only — nothing visual.)
   - Default gradient stops (`src/lib/survey-defaults.ts:27-34`) so the swatch
     colour can be reproduced: `0 → rgba(255,0,0,.6)`, `0.37 → rgba(255,0,0,.6)`,
     `0.4 → rgba(255,255,0,.6)`, `0.52 → rgba(255,255,0,.6)`,
     `0.55 → rgba(0,255,0,.6)`, `1.0 → rgba(0,255,0,.6)`.
6. **Signal dBm** — the number (negative).
7. **Noise dBm** — `value ?? "—"`.
8. **SNR dB** — `value ?? "—"`.
9. **Band** — `{band} GHz` or empty.
10. **Channel** — `value || "—"` → **0 renders as `—`** (0 means "not reported").
11. **Access point** — if both the name and the BSSID are empty: empty cell.
    Else an `ApChip` (`src/components/ApChip.tsx`):
    `ap-chip inline-flex max-w-full items-center truncate rounded-full px-2 py-0.5 text-xs font-medium`
    plus `font-mono` when there is no name; the hue comes from
    `apHues(...)` keyed by `apKeyFor(bssid, apMapping)`, fallback **220**,
    set as CSS variable `--ap-hue`. The chip colours come from
    `--ap-chip-bg` / `--ap-chip-fg` / `--ap-chip-border` (§6.6). Text = the AP
    name, or `formatMacAddress(bssid)` = `01-23-45-67-89-AB` (uppercase,
    dash-separated; a BSSID containing `redacted` is returned unchanged).
    `data-testid="ap-chip"`.
12. **Network** — the SSID string.
13. **Download Mbps** / 14. **Upload Mbps** / 15. **UDP download Mbps** /
    16. **UDP upload Mbps** — `mbps(v)`: **`—` when `null`**, else
    `v.toFixed(2)` (always two decimals, e.g. `312.10`, `0.00`).
17. **Security** — the string as reported (e.g. `WPA2`).
18. **TX rate** — `value || "—"` (no unit in the cell).
19. **Wi-Fi standard** — `phyMode` string.
20. **Width MHz** — `value || "—"`.
21. **X**, 22. **Y** — the numbers as stored (floor-plan image pixel
    coordinates).
23. **Measured** — `new Date(timestamp).toLocaleString()` (device locale, both
    date and time; unlike the summary strip this is never shortened).

**null vs 0 — the rule the port must keep**

- A speed test that **did not run** is `null` → `—`. A test that ran and moved
  nothing is `0` → `0.00`. These are different (see
  `src/lib/measurement-mode.ts:154-162` and the comment at `PointsTable.tsx:116`).
- **`channel`, `txRate` and `channelWidth` treat `0` as "not reported"** and
  print `—`; a real measured 0 is indistinguishable and is also hidden.
- **`noise` and `snr`** print `—` when `null` (no noise reading: Windows and
  some Linux drivers never report one).
- `band` prints nothing (not `—`) when absent.
- The access-point cell prints nothing (not `—`) when both name and BSSID are
  empty.

### 3.5 Header and row styling

- Table wrapper: `overflow-hidden rounded-md border bg-surface`, containing
  `Table` = `<div class="relative w-full overflow-auto"><table class="w-full caption-bottom text-sm">`
  (`src/components/ui/table.tsx:9-16`) → the table scrolls horizontally inside
  its own box; the page does not.
- Header cells: `h-10 whitespace-nowrap text-xs` plus
  `text-left` when `meta.align === "left"` else `text-right`
  (`PointsTable.tsx:521-527`), on top of the base `h-12 px-4 text-left align-middle font-medium text-muted-foreground`
  (the `h-10` overrides the height). 12px text, muted, 16px horizontal padding.
- Body cells: `tabular whitespace-nowrap py-2` plus the same left/right rule;
  base `p-4 align-middle` → 8px vertical after override, 16px horizontal,
  tabular figures everywhere.
- Rows: 1px bottom border per row (`[&_tr]:border-b` on the header container and
  `border-b` per row), `hover:bg-muted/50`, selected rows `bg-muted`
  (`data-state="selected"`), and **a disabled point's whole row is
  `text-muted-foreground`** (`:568`). Rows carry `data-testid="points-row"`.
- The header row is forced `hover:bg-transparent`.
- Sortable header content is a `<button type="button">`:
  `inline-flex items-center gap-1 hover:text-foreground`, reversed
  (`flex-row-reverse`) on right-aligned columns so the icon sits on the outside
  edge. Icon 14 × 14: `ChevronUp` (asc), `ChevronDown` (desc),
  `ChevronsUpDown` at `opacity-40` (unsorted).
- Sorting cycle: TanStack default — first click ascending, then descending,
  then unsorted (removal enabled by default); the initial state is unsorted.

### 3.6 Empty states

A single full-width cell, `colSpan={columns.length}`,
`class="h-24 text-center text-muted-foreground"` (`:590-601`):

| Condition | Text (verbatim) |
| --- | --- |
| survey has no points at all | `No measurements yet. Take some on the Floor plan tab.` |
| points exist but the filter matches none | `No points match the filter.` |

### 3.7 Speed-columns note

`:606-619`, shown when `!hasSpeed && data.length > 0`,
`data-testid="speed-columns-off"`, `text-xs text-muted-foreground`:

- survey measures speed → 
  `Speed columns appear once a point has a speed reading. None has one yet: check the speed setup in ` + link `Settings` + `.`
- survey measures signal only →
  `This survey measures signal only, so there are no speed columns. To measure speed too, choose Signal and speed in ` + link `Settings` + `.`

The link is `<a href="#settings" class="prose-link">Settings</a>` — on
HarmonyOS it must switch to the Settings tab instead of following a hash.

### 3.8 Pagination

`:621-644`. Rendered **only when `getPageCount() > 1`**:

```
<div class="flex items-center justify-end gap-2 text-sm">
  <span class="tabular text-muted-foreground">Page {index+1} of {pageCount}</span>
  <Button variant="outline" size="sm">Previous</Button>   // disabled on page 1
  <Button variant="outline" size="sm">Next</Button>       // disabled on last page
</div>
```

Page size is fixed at **25**; there is no page-size selector.

### 3.9 Row actions summary (what exists, what does not)

| Action | Where | Confirm? |
| --- | --- | --- |
| Rename | inline in the `Name` cell (button → input) | no |
| Enable / disable one point | `Used` switch cell | no |
| Select rows | checkbox column (per page for "select all") | no |
| Enable / disable selected | selection bar `Use` / `Ignore` | no |
| Delete selected | selection bar `Delete` | **yes** (§4.5.2) |
| Clear selection | selection bar `Clear` | no |
| Delete one point | **does not exist** | – |
| Per-row menu / actions column | **does not exist** | – |
| Export | header `Export CSV`, `Export JSON` | no |

---

## 4. Dialogs, help menu, report, confirmations, toasts

### 4.1 About

`src/components/layout/AboutDialog.tsx`.

- Trigger: `Button variant="ghost" size="icon"`, `aria-label="About Wi-Fi Heatmapper"`,
  `title="About"`, `Info` 16 × 16.
- Also opens on the window event **`wifi-heatmapper:show-about`** (`:23`,
  `SHOW_ABOUT_EVENT`), dispatched by the desktop shell's native menu item.
  **[N/A on HarmonyOS]** — no such event source; keep the button.
- Dialog content: `max-w-md` (448px). Shared dialog chrome (§4.7).
- Title: `Wi-Fi Heatmapper`
- Description, verbatim:
  ```
  Measures Wi-Fi signal strength, and optionally speed, where you stand, and draws heat maps on your floor plan. Your surveys stay on this computer.
  ```
- Facts list (`<dl class="grid grid-cols-[auto_1fr] gap-x-6 gap-y-1.5 text-sm">`,
  term muted, value `break-all`), only when `status` is loaded (`:39-57`):

| Term | Value |
| --- | --- |
| `Version` | `status.version` (= `package.json` version; this checkout is **0.10.0**) |
| `Operating system` | `status.osName` |
| `Node` | `status.nodeVersion` |
| `iperf3` | `status.iperf3Version ?? "not installed"` |
| `Data folder` | `status.dataDir` |
| `Docker` | `"yes"` / `"no"` |
| `Measurements` | `"mock (synthetic)"` when `status.mockMode`, else `"real"` |
| `Wi-Fi helper` | **only** when `platform === "darwin" && !mockMode`; `status.macosHelper ?? "not built (uses wdutil and sudo)"` |

  When `status` is null the list is empty (no skeleton, no placeholder).
- Closing paragraph, `text-sm text-muted-foreground` (`:88-119`), verbatim
  (the report link is a `<DialogClose>`-wrapped button, so it also closes the
  dialog):
  ```
  Something not working? Report a problem: it fills in these details for you. Read the user guide or the FAQ.
  ```
  - `Report a problem` — button, `class="prose-link"`, `data-testid="about-report"`,
    calls `openReport()`.
  - `user guide` — `<a href="https://wifi-heatmapper.danielalder.cz/docs/using-the-app" target="_blank" rel="noreferrer" class="prose-link">`
  - `FAQ` — `<a href="https://wifi-heatmapper.danielalder.cz/docs/faq" target="_blank" rel="noreferrer" class="prose-link">`
  - `SITE = "https://wifi-heatmapper.danielalder.cz"` (`AboutDialog.tsx:17`).
- **[DECIDE]** for HarmonyOS: `Version`, `Operating system`, `Node`, `iperf3`,
  `Docker` and `Wi-Fi helper` have no meaning. Suggested mapping (a decision,
  not upstream copy): keep `Version`; replace the rest with device model /
  HarmonyOS version / "No iperf3 on this device" style rows — but note that this
  is **new copy**, so it must be authored deliberately, not inferred.

### 4.2 Help menu

`src/components/help/HelpMenu.tsx:26-72`. Trigger described in §1.6; menu
`side="top" align="end" class="w-52"` (208px), items `px-2 py-1.5 text-sm`,
icons `mr-2 h-4 w-4`:

| Order | Label (verbatim) | Icon / colour | Action | `data-testid` |
| --- | --- | --- | --- | --- |
| 1 | `Report a problem` | `Bug`, `text-brand` | `openReport()` (no argument) | `help-report` |
| 2 | `Docs` | `BookOpen`, muted | link to `docsUrl(tab)` | `help-docs` |
| 3 | `What's new` (source `What&apos;s new`) | `Sparkles`, muted | link to `RELEASES_URL` | `help-whats-new` |

- `docsUrl(tab)` (`src/lib/diagnostics.ts:296-306`): per-tab anchors —

| tab | URL |
| --- | --- |
| `settings` | `https://wifi-heatmapper.danielalder.cz/docs/using-the-app#settings` |
| `floorplan` | `…/docs/using-the-app#floor-plan` |
| `heatmaps` | `…/docs/using-the-app#heat-maps` |
| `points` | `…/docs/using-the-app#survey-points` |
| (any other) | `https://wifi-heatmapper.danielalder.cz/docs/using-the-app` |

- `RELEASES_URL` = `https://github.com/hnykda/wifi-heatmapper/releases`
  (`diagnostics.ts:14`).
- Both links open in the system browser with `target="_blank" rel="noreferrer"`
  (the desktop app routes `_blank` there). **[N/A on HarmonyOS]** as links —
  open the system browser.
- The menu is `modal={false}` (the page stays interactive). ArkTS: use a
  `Menu`/popup that does not block the page.

### 4.3 Report a problem

`src/components/help/ReportProblemDialog.tsx` + `report-store.ts`.

**Open/close plumbing** (`report-store.ts`): a tiny external store
`{ open: boolean, problem: string | null }`; `openReport(problem?)` trims the
problem and stores it (empty/missing → `null`); `closeReport()` keeps the
problem text. Any component can open it — Help menu, About, the measurement
panel, and (via the toaster) a destructive toast's `Report this` action, which
passes `"{title}: {description}"` (`src/components/ui/toaster.tsx:16-20`).

**On open** it fetches `GET /api/diagnostics?survey=…&problem=…[&network=include]`
and refetches whenever `open`, the survey name, the problem or the include-network
switch changes.

Dialog content: `max-w-2xl` (672px), `data-testid="report-dialog"`.

- Title: `Report a problem`
- Description, verbatim:
  ```
  Wi-Fi works differently on every system and version. Reports like yours are how we fix it.
  ```
- Switch row (`:160-176`): `Switch id="report-include-network"`,
  `data-testid="report-include-network"`, then a block with
  - `<Label>` `Include network names and addresses`
  - `text-xs text-muted-foreground`, verbatim (the angle brackets are rendered
    as literal `<` `>`):
    ```
    Off: they show as <ssid-1>, <mac-1>, <ip-1>. Your sudo password is never included.
    ```
  - **Reset to off on every close** (`:148`).
- Section label (`:179-187`), `text-sm font-medium`:
  ```
  What will be shared
  ```
  followed, when a report exists, by ` · details and the last {logLineCount} log lines`
  inside a `font-normal text-muted-foreground` span — note the leading space, the
  **U+00B7 middle dot**, e.g. `What will be shared · details and the last 200 log lines`.
- Preview (`:201-209`): `<pre data-testid="report-preview" data-network-hidden={String(safe.networkHidden)} class="max-h-72 min-h-24 overflow-auto whitespace-pre-wrap break-all rounded-md border bg-muted/40 p-3 font-mono text-xs">`
  containing `safe.text`, or `Collecting details…` while loading.
- Load error (`:188-200`): a bordered box, `rounded-md border p-3 text-sm`:
  ```
  Could not collect the details: {error} Try again
  ```
  where `Try again` is a link-variant small button (`class="h-auto p-0"`) that
  refetches. Errors are `The server answered {status}.` for a non-OK response,
  or the thrown message.
- Too long for a link (`:213-222`), `text-xs text-muted-foreground`,
  `data-testid="report-too-long"`, verbatim (curly quotes included):
  ```
  This is too long for a link, so the issue gets a short summary. “Open GitHub issue” copies everything first: paste it where the issue says “Paste the copied diagnostics here.”
  ```
  (the last part is `“{PASTE_HINT}”`, `PASTE_HINT = "Paste the copied diagnostics here."`).
- Copy failure (`:223-227`), `text-xs text-destructive`:
  ```
  Could not copy. Select the text above and copy it yourself.
  ```
- Footer (`DialogFooter class="items-center gap-2 sm:justify-between"`):
  - Left note, `text-xs text-muted-foreground`:
    ```
    Opens GitHub in your browser. Nothing is sent until you submit it there.
    ```
  - Right, `flex gap-2`:
    - **Copy diagnostics** — outline, small, `disabled={!safe}`,
      `data-testid="report-copy"`; icon `Check` when copied, else `Copy`
      (16 × 16); label becomes `Copied` after a successful copy.
      Copy path: `navigator.clipboard.writeText(text)`, falling back to a hidden
      read-only `<textarea>` + `document.execCommand("copy")`.
    - **Open GitHub issue** — brand, small, `asChild` link,
      `data-testid="report-open-issue"`, `ExternalLink` 16 × 16,
      `href={link?.url ?? "#"}`, `target="_blank"`, `rel="noreferrer"`,
      `aria-disabled` when there is no link; clicking with no link is
      `preventDefault`ed. When the link is *incomplete*, clicking it first
      copies the full text (for the user to paste).
- Client-side belt-and-braces scrub (`:25-41`): if the sudo password in memory
  is ≥ 3 characters, every occurrence is replaced by `<password>` in `os`,
  `runMode`, `wifiMethod`, `problem`, `summary`, `logExcerpt` and `text`
  (the server already removed it).

#### 4.3.1 What the report contains

Built by `buildDiagnostics` (`src/lib/diagnostics.ts:112-202`) from
`GET /api/diagnostics`. One `Key: value` line each, in this order (newlines
inside a value are collapsed to single spaces):

| Line | Value |
| --- | --- |
| `App version` | version |
| `Operating system` | `` `${osName} (${platform} ${osRelease}, ${arch})` `` |
| `Runs as` | run mode, with `, mock mode` appended when mock |
| `Node` | node version |
| `Wi-Fi reading` | `not read yet (expected: {expected})` when nothing was read; else `method` or `method (detail)` |
| `Wi-Fi last read` | the timestamp — **only if** a method exists and a time is known |
| `Wi-Fi tools` | `iw found, nmcli not found, …` — only if any tools are known |
| `iperf3` | version, or `not installed` |
| `Measuring` | `Signal only`, or `` `Signal and speed (server ${iperfServer \|\| "not set"}, ${testDuration} s, ${udpTests === false ? "TCP only" : "TCP and UDP"})` ``; `unknown (no survey open)` when there is no survey |
| `Survey points` | `{n}` or `` `${n} (${speedPoints} with speed)` `` when speed tests are on |
| `Last measurement` | `worked at {at}` / `failed at {at}: {error ?? "no reason given"}` / `none since the app started` |
| `Measurement note` | the optional note — only if present |
| `Problem shown` | the error the app showed, truncated to **2000** characters — only if a problem was passed |
| `Data folder` | the data directory |
| `Usage counts` | `on`, or `off (reason)` — only if known; never the install id |
| `Network names and addresses` | `hidden` / `included` |
| `Generated` | ISO timestamp |

Then a blank line and:

- `Recent log (last {N} lines):` + the log excerpt, or `Recent log: empty`
  when there are no lines.

`DiagnosticsReport` also carries `networkHidden`, `version`, `os`, `runMode`,
`wifiMethod`, `problem`, `summary`, `logExcerpt`, `logLineCount`, `text`
(`diagnostics.ts:86-100`).

#### 4.3.2 What is redacted

`src/lib/redact.ts`. One redactor per report, so the **same value keeps the same
placeholder** across summary and log:

1. **Always:** every literal occurrence of each known secret (the sudo
   password; values shorter than 3 characters are ignored) → `<password>`;
   and any `echo … | sudo -S` command line → `echo <password> | sudo -S`
   (`SUDO_ECHO_RE = /echo\s+[^\n]*?\|\s*sudo\s+-S\b/g`).
2. **Always:** the home directory → `~`.
3. **Only while network details are NOT included.** The dialog switch starts
   **off**, and the request then has no `network=include` parameter, so the
   route builds the report with `hideNetwork: true`
   (`src/app/api/diagnostics/route.ts:23`:
   `hideNetwork: params.get("network") !== "include"`). With that flag set:
   - this computer's name → `<hostname>`;
   - known host names (the iperf3 server) → `<host-1>`, `<host-2>`, …;
   - SSIDs (those after an `ssid:`/`SSID 1 :`/`"ssid":"…"` label, plus the
     survey's own SSIDs) → `<ssid-1>`, …; names shorter than 3 characters are
     only replaced after a label, so ordinary words survive;
   - MAC addresses in any spelling (colon, dash, `nmcli` escaped colons, plain
     12 hex characters containing at least one letter) → `<mac-1>`, …;
   - IPv4 and IPv6 addresses → `<ip-1>`, … — but loopback and wildcard
     addresses are kept: `127.*`, `0.0.0.0`, `255.*`, `::1`, `::`.
4. Placeholder numbering is per kind and stable within one report.

So **off** (the default) hides network names, MACs, IPs and the hostname;
**on** still hides the sudo password and the home directory. This is stated in
the UI as: `Off: they show as <ssid-1>, <mac-1>, <ip-1>. Your sudo password is never included.`

The prefilled issue (`buildIssueUrl`, `diagnostics.ts:237-293`) targets
`https://github.com/hnykda/wifi-heatmapper/issues/new` with
`template=bug_report.yml`, `title=Problem: {first line, ≤ 80 chars, else 79 + "…"}`,
`what-happened` (`The app said:\n\n{problem}\n\n` when there is one),
`version`, `os`, `run-mode`, `wifi-method`, `diagnostics`. If the URL would
exceed **7500** characters the diagnostics are cut down to the summary plus
`Paste the copied diagnostics here.`, other fields are shortened as needed, and
`complete: false` is returned (which triggers the "too long" note).

**[N/A on HarmonyOS]** as a GitHub flow; the shape of the report (the lines and
the redaction rules) is what should be kept, with the destination changed.

### 4.4 Copy settings from…

`src/components/CopySettingsDialog.tsx`.

- Trigger: outline small, `Copy` 16 × 16, label `Copy settings from…`,
  `data-testid="copy-settings-open"` (§2.10 row 2).
- Content `max-w-md`, `data-testid="copy-settings-dialog"`.
- Title: `Copy settings from another survey`
- Description, verbatim (interpolated):
  ```
  Into {settings.floorplanImageName}. Its points and floor plan stay as they are.
  ```
- On open (`:60-74`): reset the part checkboxes to defaults, list surveys via
  `listSurveys()` = `GET /api/settings?list=true`, drop the current survey
  (`sanitizeFilename(settings.floorplanImageName)`), sort with
  `localeCompare`, preselect the first (keeping the previous choice if still
  present). A failed list shows the empty state (it is caught and becomes `[]`).
- States:
  - loading (`surveys === null`): `Loading surveys…` (`text-sm text-muted-foreground`);
  - none: `data-testid="copy-settings-none"`,
    ```
    There are no other surveys yet. Set up one floor plan, then copy its settings to the next.
    ```
  - otherwise a `grid gap-5` with:
    1. `<Label for="copy-from">Copy from</Label>` + a native `<select>`,
       `data-testid="copy-settings-source"`,
       `class="h-9 w-full rounded-md border border-input bg-surface px-2 text-sm text-foreground …"`,
       one `<option>` per survey name (the raw survey name).
    2. A `<fieldset>` with legend `What to copy` and one row per checkbox, in
       `COPY_PART_NAMES` order (`src/lib/survey-ops.ts:42-69` → `speed`,
       `apNames`, `heatmapLook`), each `<label>` =
       `flex cursor-pointer items-start gap-2.5 rounded-md py-1 text-sm` with a
       `Checkbox` (`data-testid="copy-part-{part}"`, `class="mt-0.5"`) and text
       = label + a `block text-xs text-muted-foreground` detail:

| part | Checkbox label | Detail | Default |
| --- | --- | --- | --- |
| `speed` | `Speed settings` | `What to measure, the speed test server, duration and extra iperf3 options` | **on** |
| `apNames` | `Access point names` | `The names you gave your access points` | off |
| `heatmapLook` | `Heat map look` | `Spot size, opacity, reading labels, colours and fixed colour scales` | off |

    Checkbox geometry (`src/components/ui/checkbox.tsx:16-17`): **16 × 16**
    (`h-4 w-4`), 4px radius (`rounded-sm`), 1px `--input` border, `--surface`
    background; checked → `bg-brand`, border `--brand`, `Check` icon 16 × 16 in
    `--brand-foreground`; disabled → `opacity-50`.
- Footer (`DialogFooter class="gap-2"`):
  - **`Cancel`** — outline, small → closes (does not call the server).
  - **`Copy`** — **brand** (filled) small, `data-testid="copy-settings-confirm"`,
    **disabled when `!from || chosen.length === 0 || copying`**; label
    `Copying…` while copying, else `Copy`; `cursor-wait` while copying.
- On success the dialog closes and a toast appears (§4.6 #3). On failure the
  dialog stays open; the failure toast comes from the settings pipeline
  (`Change not saved`).

### 4.5 Delete confirmations

Both use `AlertDialogModal` (`src/components/AlertDialogModal.tsx`), which is a
Radix `AlertDialog`: **Cancel** (outline) on the left, the confirm action on the
right (`AlertDialogAction` = the default primary button variant), and the
confirm action gets the destructive variant when `destructive` is set
(`:50-58`). Escape closes it (Radix behaviour); there is no "don't ask again".

#### 4.5.1 Delete this floor plan

`src/components/MediaDropdown.tsx:209-244`, shown in Settings → This survey →
Delete.

- Title, verbatim: `Delete "{value}"?` (`value` = the floor plan name, in
  straight double quotes).
- Description:
  - when `pointCount > 0`:
    ```
    This removes the image and its {pointCount} survey point{s if ≠ 1}. This cannot be undone.
    ```
    (`point` / `points` singular/plural);
  - when `pointCount === 0`:
    ```
    This removes the image and its (empty) survey file.
    ```
- Confirm label: `Delete floor plan`; Cancel label: `Cancel`.
- Trigger: `Delete this floor plan` (outline small, `Trash2`), disabled when no
  floor plan, and the `AlertDialogTrigger` is also disabled (`:230`).
- Effect: §2.10 row 3.

#### 4.5.2 Delete N selected points

`src/components/PointsTable.tsx:483-500`, shown in the points-table selection
bar.

- Title, verbatim: `` `Delete ${n} point${n === 1 ? "" : "s"}?` `` →
  `Delete 1 point?` / `Delete 3 points?`
- Description, verbatim:
  ```
  They are removed from this survey. This cannot be undone.
  ```
- Confirm label: `Delete`; Cancel label: `Cancel`.
- Trigger: the `Delete` button in the selection bar (`data-testid="delete-selected"`).
- Effect: `surveyPointActions.delete(selectedPoints)` then clear the selection
  (`PointsTable.tsx:385-388`). Points on other pages that are selected are
  included.

### 4.6 Toasts (every message, verbatim)

Plumbing (`src/components/ui/toast.tsx`, `use-toast.ts`, `toaster.tsx`):

- `TOAST_LIMIT = 1` — **only one toast at a time**; a new toast replaces the
  old one.
- `TOAST_REMOVE_DELAY = 1000000` — a dismissed toast is removed from state after
  ~16.7 minutes (effectively "stays until dismissed or replaced").
- Viewport: `fixed top-14 right-0 z-100 flex max-h-screen w-full flex-col gap-2 p-4 md:max-w-[380px]`
  → top-right, **56px** below the top (under the header), full width on small
  screens, **380px** max from `md`, 16px padding, 8px gap.
- Toast card: `group pointer-events-auto relative flex w-full items-center justify-between space-x-4 overflow-hidden rounded-md border p-4 pr-8 shadow-float`
  plus variant styles:
  - default → `border bg-popover text-popover-foreground`;
  - destructive → `border-destructive bg-destructive text-destructive-foreground`.
  - Animations: slide in from the top (8px), slide out to the right on close,
    fade 80 %; swipe-right to dismiss on touch.
- Title `text-sm font-semibold`; description `text-sm opacity-90`.
- Close button: `absolute right-2 top-2 rounded-md p-1`, `X` 16 × 16,
  `text-foreground/50`, visible on hover/focus (on touch: always).
- **Destructive toasts get an action button** `Report this`
  (`data-testid="toast-report"`, `altText="Report this problem"`,
  `ToastAction` = 32px-tall bordered button) that calls
  `openReport("{title}: {description}")`. Non-destructive toasts have no action.

Messages, complete for the surfaces in this spec:

| # | Trigger | Variant | Title (verbatim) | Description (verbatim) |
| --- | --- | --- | --- | --- |
| 1 | floor-plan delete failed (`SettingsEditor.tsx:51-58`) | destructive | `Could not delete floor plan` | the API's `error`, else `res.statusText` |
| 2 | floor plan deleted (`:62`) | default | `Floor plan deleted` | the floor plan name |
| 3 | settings copied (`CopySettingsDialog.tsx:85-92`) | default | `Settings copied` | `` `${labels} from ${from}.` `` — first part label as written, later ones `.toLowerCase()`, joined `", "` |
| 4 | usage-counts toggle failed (`UsageCountsSettings.tsx:41-47`) | destructive | `Could not change usage counts` | `The setting was not saved. Try again.` |
| 5 | CSV/JSON export not available (`ExportSurveyButton.tsx:28-38`) | destructive | `Could not export the survey` | `Nothing is saved for this floor plan yet.` when the survey is 404/null; `The app did not answer. Try again.` when the request failed |
| 6 | floor-plan upload failed (`MediaDropdown.tsx:85-90`) | destructive | `Upload failed` | the server's `error`, else `The file could not be saved. Use a PNG, JPEG or WebP image.`, else `String(err)` |
| 7 | floor plan uploaded (`MediaDropdown.tsx:95-98`) | default | `Floor plan added` | `` `${result.name} is now the current floor plan.` `` |
| 8 | any point/settings operation failed (`GlobalSettings.tsx:157-175`) | destructive | `Change not saved` (point/settings/copy) — `Could not read the survey` when the operation was a load | the error message |
| 9 | one-time localStorage migration (`GlobalSettings.tsx:338-342`) | default | `Survey data migrated` | `` `Moved ${count} survey(s) from browser storage into data/surveys/ as JSON files.` `` |

Example for #3: copying `Speed settings` and `Access point names` from
`Demo flat.json` → title `Settings copied`, description
`Speed settings, access point names from Demo flat.json.`

### 4.7 Shared dialog chrome

`src/components/ui/dialog.tsx`:

- Overlay: `fixed inset-0 z-50 bg-foreground/40 backdrop-blur-[2px]` (the
  **foreground** token at 40 % alpha, plus a 2px backdrop blur), fade in/out.
  Note the overlay is derived from the *text* colour, so it inverts with the
  theme: dark page → light veil.
- Content: centred (`left/top 50 %`, translated −50 %), `w-full max-w-lg`
  (512px) by default overridden per dialog, `gap-4`, `border`,
  `bg-background`, `p-6`, `shadow-lg`, **8px** radius from `sm`
  (`sm:rounded-lg`), 200 ms open/close animation (fade + 95 %→100 % zoom, plus a
  slide from the top `48%` centre).
- Close button: `absolute right-4 top-4 rounded-sm`, `X` 16 × 16, opacity 70 % →
  100 % on hover; sr-only `Close`.
- Title: `text-lg font-semibold leading-none tracking-tight` (18px).
- Description: `text-sm text-muted-foreground`.
- Header: `flex flex-col space-y-1.5 text-center sm:text-left`.
- Footer: `flex flex-col-reverse sm:flex-row sm:justify-end sm:space-x-2` — on
  phones the buttons stack with the primary on top; from `sm` they are a right
  aligned row.

---

## 5. Export

Two exports, both plain downloads in the browser. Neither goes through a save
dialog; the file lands in the browser's download folder.

### 5.1 Export CSV — “Export CSV” button (points tab)

`src/components/PointsTable.tsx:394-401`.

- File name, verbatim expression:
  ```ts
  const name = settings.floorplanImageName.replace(/\.[^.]+$/, "") || "survey";
  downloadText(surveyPointsToCsv(data, apMapping), `${name}-survey-points.csv`);
  ```
  → strip the **last** `.extension`, fall back to `survey` when the result is
  empty, then append `-survey-points.csv`.
  Examples: `Demo flat.png` → `Demo flat-survey-points.csv`; `plan` →
  `plan-survey-points.csv`; `""` → `survey-survey-points.csv`.
- MIME: default of `downloadText` = `text/csv;charset=utf-8`.
- Disabled when the survey has no points.
- Content (`src/lib/exportCsv.ts:22-88`) — header row verbatim, in this order:

```
id,label,enabled,x,y,signal_percent,rssi_dbm,noise_dbm,snr_db,ssid,bssid,access_point,channel,band_ghz,channel_width_mhz,tx_rate_mbps,phy_mode,security,tcp_download_mbps,tcp_upload_mbps,udp_download_mbps,udp_upload_mbps,udp_download_jitter_ms,udp_download_lost_packets,measured_at
```

  - One row per point, all points (never filtered or sorted by the UI).
  - `enabled` → `yes` / `no`.
  - `access_point` is the mapped name or `""`.
  - `channel`, `band_ghz`, `channel_width_mhz`, `tx_rate_mbps` use
    `known(n) = n ? n : ""` — **0 becomes an empty cell**.
  - `noise_dbm` and `snr_db` are empty when null.
  - The four Mbps columns are `Math.round(bitsPerSecond/1e6*100)/100`, empty
    when the test did not run, `0` when it measured 0.
  - `udp_download_jitter_ms` / `udp_download_lost_packets` come from
    `iperfData.udpDownload`, empty when absent; no upload variants exist.
  - `measured_at` is `new Date(timestamp).toISOString()`.
  - CSV quoting: a cell containing `"`, `,` or a newline is wrapped in double
    quotes with inner `"` doubled.
  - The file ends with a trailing newline (`…join("\n") + "\n"`).
- Save mechanism (`exportCsv.ts:90-104`): `Blob` → object URL → synthetic
  `<a download>` click → object URL revoked after **1000 ms**.
  **[N/A on HarmonyOS]** — replace with the ArkTS equivalent (file picker /
  Files app via `@ohos.file.picker` or the download API); the *name* and the
  *bytes* are the contract.

### 5.2 Export JSON / survey export — “Export JSON” and “Download”

`src/components/ExportSurveyButton.tsx`.

- Component props/ defaults: `children = "Export JSON"`, `testId = "export-json"`,
  `variant = "outline"`, small; shows the `Download` icon only for the outline
  variant (`:56`); `disabled={!floorplan}`.
- Instances:
  - Points tab header: `Export JSON` (`PointsTable.tsx:426`), defaults.
  - Settings → This survey → Survey file: `Download`
    (`testId="export-json-settings"`, `SettingsEditor.tsx:148-154`).
- Behaviour (`:26-44`): `GET /api/settings?name={floorplan}` (the **saved**
  survey as the server has it — points and settings, never the sudo password);
  then
  ```ts
  downloadText(JSON.stringify(survey, null, 2), `${sanitizeFilename(floorplan)}.json`, "application/json");
  ```
- File name: `sanitizeFilename` first (every character outside
  `[A-Za-z0-9._-]` → `_`), then `.json`.
  Example: `Demo flat.png` → **`Demo_flat.png.json`** (the image extension is
  kept, a space becomes `_`). Note the asymmetry with the CSV name, which keeps
  spaces and drops the extension — reproduce both exactly.
- Indented with **2 spaces**.
- Failure → destructive toast §4.6 #5 and no file.

---

## 6. Design tokens

Source of truth: `src/app/globals.css`. Tokens are **HSL triplets** consumed as
`hsl(var(--token))`; the hex column below is the computed sRGB equivalent for
rounding-safe reproduction in HarmonyOS resources. The **HSL values are
authoritative**; hex is provided because ArkTS colour resources want a value.
(Computed with the standard HSL→RGB formula, hue in degrees, S/L in percent.)

Dark mode is **class-based**, not media-query based:
`@custom-variant dark (&:is(.dark *));` (`globals.css:5`) — everything under a
`.dark` ancestor is dark. A theme swap only swaps the tokens (`globals.css:18-22`).

### 6.1 Light palette (`:root`, `globals.css:130-173`)

| Token | HSL | Hex | Role |
| --- | --- | --- | --- |
| `--background` | `220 14% 97%` | `#F6F7F8` | App background (cool near-white) |
| `--foreground` | `222 20% 12%` | `#181C25` | Body text, icons, heading text |
| `--surface` | `0 0% 100%` | `#FFFFFF` | Panels: inputs, table box, option cards, checklist box |
| `--surface-foreground` | `222 20% 12%` | `#181C25` | Text on surface |
| `--card` | `0 0% 100%` | `#FFFFFF` | Card background (defined, unused in these screens) |
| `--card-foreground` | `222 20% 12%` | `#181C25` | Card text |
| `--popover` | `0 0% 100%` | `#FFFFFF` | Menus, popovers, toasts |
| `--popover-foreground` | `222 20% 12%` | `#181C25` | Text in menus/popovers |
| `--primary` | `222 20% 14%` | `#1D212B` | Default (filled) button, e.g. dialog confirm |
| `--primary-foreground` | `0 0% 100%` | `#FFFFFF` | Text on primary |
| `--secondary` | `220 14% 93%` | `#EBECF0` | Tab count badge background |
| `--secondary-foreground` | `222 20% 14%` | `#1D212B` | Text on secondary |
| `--muted` | `220 14% 94%` | `#EEEFF2` | Subtle fills (survey path chip, selected table row, muted pre backgrounds at /40) |
| `--muted-foreground` | `220 10% 36%` | `#535965` | Secondary text: labels, hints, descriptions, inactive tabs, disabled row text |
| `--accent` | `220 14% 93%` | `#EBECF0` | Hover fill for ghost buttons, menu highlight |
| `--accent-foreground` | `222 20% 14%` | `#1D212B` | Text on accent |
| `--brand` | `252 56% 57%` | `#6D54CF` | **The one interactive accent**: active tab underline, checked switch, checked checkbox, brand buttons, links, ring, selection highlight |
| `--brand-foreground` | `0 0% 100%` | `#FFFFFF` | Text on brand |
| `--brand-soft` | `252 60% 95%` | `#EEEBFA` | Tinted background for the selected mode card and the selection bar (used at 60 % opacity) |
| `--destructive` | `0 72% 51%` | `#DC2828` | Destructive buttons, delete text, validation text, destructive toasts |
| `--destructive-foreground` | `0 0% 100%` | `#FFFFFF` | Text on destructive |
| `--success` | `152 60% 36%` | `#25935F` | Checklist "ok" icon only |
| `--warning` | `38 92% 45%` | `#DC8F09` | Survey-bar speed warning, mock badge |
| `--border` | `220 13% 88%` | `#DCDFE4` | All 1px borders and separators |
| `--input` | `220 13% 84%` | `#D1D4DC` | Input borders, unchecked switch track, checkbox border |
| `--ring` | `252 56% 57%` | `#6D54CF` | Focus ring (same as brand) |
| `--radius` | `0.5rem` | `8px` | Base radius; `lg = 8`, `md = 6`, `sm = 4` |
| `--plate` | `220 14% 99%` | `#FCFCFD` | Floor-plan plate background (floor plan tab) |
| `--plate-dot` | `220 13% 82%` | `#CBCFD7` | Dotted grid dot colour on the plate |
| `--ap-chip-bg` | `32% 92%` | (L 92 % alpha) | Access-point chip background: `hsl(var(--ap-hue) 32% 92%)` |
| `--ap-chip-fg` | `30% 30%` | (L 30 % alpha) | Access-point chip text: `hsl(var(--ap-hue) 30% 30%)` |
| `--ap-chip-border` | `25% 82%` | (L 82 % alpha) | Access-point chip border: `hsl(var(--ap-hue) 25% 82%)` |

The last three are **HSL with the hue slot left open**: they are written as
`hsl(var(--ap-hue) var(--ap-chip-bg))`, where `--ap-hue` is a bare number
(default **220**) and the token supplies `S% L%` only. So the chip colours are
generated per access point, not fixed.

### 6.2 Dark palette (`.dark`, `globals.css:175-214`)

| Token | HSL | Hex | Role |
| --- | --- | --- | --- |
| `--background` | `222 16% 9%` | `#13151B` | App background |
| `--foreground` | `220 14% 92%` | `#E8EAED` | Body text |
| `--surface` | `222 14% 12%` | `#1A1D23` | Panels |
| `--surface-foreground` | `220 14% 92%` | `#E8EAED` | Text on surface |
| `--card` | `222 14% 12%` | `#1A1D23` | Card |
| `--card-foreground` | `220 14% 92%` | `#E8EAED` | Card text |
| `--popover` | `222 14% 13%` | `#1D1F26` | Menus, popovers, toasts (1 % lighter than surface) |
| `--popover-foreground` | `220 14% 92%` | `#E8EAED` | Text in menus |
| `--primary` | `220 14% 92%` | `#E8EAED` | Default button (light fill in dark mode) |
| `--primary-foreground` | `222 16% 10%` | `#15181E` | Text on primary |
| `--secondary` | `222 12% 18%` | `#282C33` | Tab count badge |
| `--secondary-foreground` | `220 14% 92%` | `#E8EAED` | Text on secondary |
| `--muted` | `222 12% 17%` | `#262931` | Subtle fills |
| `--muted-foreground` | `220 10% 70%` | `#ABB0BA` | Secondary text |
| `--accent` | `222 12% 19%` | `#2B2E36` | Hover fill |
| `--accent-foreground` | `220 14% 92%` | `#E8EAED` | Text on accent |
| `--brand` | `252 70% 72%` | `#9A86EA` | Interactive accent (lighter for contrast on dark) |
| `--brand-foreground` | `222 16% 10%` | `#15181E` | Text on brand |
| `--brand-soft` | `252 30% 20%` | `#2A2442` | Tinted background |
| `--destructive` | `0 62% 55%` | `#D34545` | Destructive |
| `--destructive-foreground` | `0 0% 100%` | `#FFFFFF` | Text on destructive |
| `--success` | `152 50% 48%` | `#3DB87E` | Checklist ok |
| `--warning` | `38 90% 58%` | `#F4AE34` | Warning text/badge |
| `--border` | `222 10% 22%` | `#32363E` | Borders |
| `--input` | `222 10% 26%` | `#3C4049` | Input borders, switch track |
| `--ring` | `252 70% 72%` | `#9A86EA` | Focus ring |
| `--plate` | `222 14% 11%` | `#181A20` | Floor-plan plate |
| `--plate-dot` | `222 10% 24%` | `#373B43` | Plate dots |
| `--ap-chip-bg` | `18% 20%` | (L 20 % alpha) | Chip background: `hsl(var(--ap-hue) 18% 20%)` |
| `--ap-chip-fg` | `30% 78%` | (L 78 % alpha) | Chip text |
| `--ap-chip-border` | `16% 30%` | (L 30 % alpha) | Chip border |

`--radius` is **not** redefined in `.dark` (stays 8px).

### 6.3 Derived colour usages (exact composites)

These appear as Tailwind opacity modifiers; a HarmonyOS theme needs the blended
value or a runtime alpha:

| Usage | Where | Composite |
| --- | --- | --- |
| `bg-background/95` | header | `--background` at 95 % over whatever is behind (page background) → effectively `#F6F7F8` (light, nearly opaque) |
| `bg-background/80` | header when backdrop-filter works | `--background` at 80 % |
| `bg-foreground/40` + `backdrop-blur-[2px]` | dialog overlay | foreground at 40 % (light ≈ `#181C25` @40 % = `#66696F` over the page; dark ≈ `#E8EAED` @40 %) |
| `bg-brand-soft/60` | selected mode card, selection bar | `--brand-soft` at 60 % |
| `bg-muted/40` | report preview, telemetry sample `<pre>` | `--muted` at 40 % |
| `bg-muted/50` | table row hover | `--muted` at 50 % |
| `hover:bg-primary/90`, `bg-brand/90`, `bg-destructive/90`, `bg-secondary/80` | button hover states | 90 % / 80 % of the token |
| `border-warning/40`, `bg-warning/10` | mock badge | warning at 40 % border / 10 % fill |
| `border-brand/50` | mode-card hover border | brand at 50 % |
| `border-black/15` | signal swatch border in the table | pure black at 15 % (theme-independent) |
| `text-foreground/50` | toast close icon | foreground at 50 % |
| `::selection` | text selection | `hsl(var(--brand) / 0.25)` (brand at 25 %) |
| focus ring | `:focus-visible` | `outline: 2px solid hsl(var(--ring)); outline-offset: 2px` — plus the component-level `ring-2` + `ring-offset` patterns |

### 6.4 Radii

| Utility | Value | Used for |
| --- | --- | --- |
| `rounded-sm` | 4px (`--radius - 4px`) | menu items, table checkboxes, small close buttons |
| `rounded` | 4px (Tailwind base `0.25rem`) | the point-name hover chip, the eye button in PasswordInput |
| `rounded-md` | 6px (`--radius - 2px`) | buttons, inputs, cards, table boxes, popovers, toasts, header brand hit area |
| `rounded-lg` | 8px (`--radius`) | dialog content from `sm` |
| `rounded-full` | 9999px | tab count badge, badges, AP chips, help button, switch track/thumb, signal dot |

### 6.5 Typography

- Root (`globals.css:226-242`): `font-size: 16px`, `-webkit-text-size-adjust: 100%`,
  `body { line-height: 1.5 }`, `bg-background text-foreground`.
- Font stack, verbatim (`:227-235`):
  ```
  ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif
  ```
  No web font is loaded (the app must work offline — `CLAUDE.md` convention).
  ArkTS: `HarmonyOS Sans` (system) is the closest available; do **not** bundle a
  font.
- Monospace (`font-mono`) is Tailwind 4's default stack, not overridden here
  (**assumed**, since `node_modules` is absent): `ui-monospace, SFMono-Regular,
  Menlo, Monaco, Consolas, "Liberation Mono", "Courier New", monospace`.
  Used for: the survey path, the iperf option fields, `Runs: …` hints, the
  telemetry sample, the report preview, MAC addresses in AP chips.
- Tabular numbers: the `tabular` utility = `font-variant-numeric: tabular-nums`
  (`globals.css:101-103`). Applied to: tab count badge, point values in the
  summary strip, table cells, the "N selected" counter, the page counter, the
  number field, the last-measured time.
- Headings `h1..h4`: `letter-spacing: -0.01em; text-wrap: balance`
  (`globals.css:243-249`).
- Sizes in use:

| Class | Size / line-height | Seen in |
| --- | --- | --- |
| `text-[15px]` | 15px / inherit | header wordmark (also `font-semibold tracking-tight`) |
| `text-lg` | 18px / 28px | dialog titles, `Survey points` h1 (`font-semibold`) |
| `text-base` | 16px / 24px | Settings section titles (`font-semibold`) |
| `text-sm` | 14px / 20px | almost all UI text, buttons, inputs, table body |
| `text-xs` | 12px / 16px | hints, descriptions under labels, table headers, chips, badges, small buttons (`size="sm"` also sets 12px) |

- Weights: `font-normal` (400) body, `font-medium` (500) labels/headings on
  small text/titles, `font-semibold` (600) page and dialog titles and the
  wordmark.

### 6.6 Shadows, z-order, motion

- `--shadow-float` (`globals.css:65-66`), verbatim:
  ```
  0 1px 2px hsl(222 20% 12% / 0.06), 0 8px 24px -8px hsl(222 20% 12% / 0.18)
  ```
  Used by: the survey-bar menus, the floor-plan menu, popovers, toasts, the Help
  button. It is **theme-independent** (always mixed from `222 20% 12%`).
- Other shadows are Tailwind defaults (not overridden): `shadow-sm` (switch
  thumb), `shadow-md` (dropdown menus), `shadow-lg` (dialog content).
- z-order: header `z-30`; Help button `z-30`; dialogs/overlays/menus/popovers
  `z-50`; toasts `z-100`.
- Animations:
  - accordion open/close height, **0.2s ease-out** (`--animate-accordion-down/up`);
  - dialog open/close **200 ms** (`duration-200`), fade + zoom 95→100 +
    slide from `48%` top;
  - dropdown/popover: standard `data-[state]` enter/exit (fade + zoom 95 +
    2px side slide);
  - toast: slide in from top 8px, slide out right, fade 80 %;
  - `transition-colors` on buttons/tabs/menus (Tailwind default 150 ms);
  - accordion chevron `transition-transform duration-200`, rotates 180°.
  - `prefers-reduced-motion: reduce` collapses every animation and transition
    to **0.01 ms** and iteration-count 1 (`globals.css:257-265`).
- `measuring-dot` (`globals.css:117-120`, `:268-276`): a brand pulse
  (`box-shadow` 0→10px, `1.4s ease-out infinite`) — measurement panel only.

### 6.7 Non-colour utilities the port must reproduce

| Utility | Definition (`globals.css`) | Used by |
| --- | --- | --- |
| `prose-link` | `text-brand underline-offset-4 hover:underline` (`:96-99`) | About links, report link, points-table "Settings" link |
| `field` | `h-9 w-full rounded-md border border-input bg-surface px-3 text-sm text-foreground shadow-none placeholder:text-muted-foreground focus-visible:ring-2 ring-offset-1 disabled:opacity-50` (`:105-108`) | The survey-bar floor-plan button and mode button, the floor-plan filter input |
| `survey-plate` | plate colour + `radial-gradient(dot 1px, transparent 1px)`, 16px tile (`:89-94`) | Floor plan tab plate |
| `ap-chip` | bg/fg/border from `--ap-hue` (`:110-115`) | AP chips in the table |
| `tabular` | `font-variant-numeric: tabular-nums` | see §6.5 |
| container | centred, 24px inline padding, `max-width: none` from `sm`, **1440px** from 1440px (`:7-16`) | (defined; the shell uses explicit max-widths instead) |

### 6.8 Spacing scale in use

Tailwind's 4px step (`0.25rem`). The steps that actually appear here:

| Step | px | Examples |
| --- | --- | --- |
| `0.5` | 2px | switch thumb offset, tiny paddings |
| `1` | 4px | badge padding, item gaps, `gap-1` in the header controls |
| `1.5` | 6px | `FormRow` label/control gaps, icon-text gaps, chip padding |
| `2` | 8px | button gaps, checklist gaps, table toolbar gap, toast gaps |
| `2.5` | 10px | checklist icon gap, badge padding-x |
| `3` | 12px | section control gaps, indent of the mode card, `p-3` boxes |
| `3.5` | 14px | small icons (`h-3.5 w-3.5`) |
| `4` | 16px | page padding, dialog padding, table cell padding, menu padding |
| `5` | 20px | settings rows (`space-y-5`), copy-dialog grid gap |
| `6` | 24px | header gaps, section grid gap, `px-6` |
| `8` | 32px | section vertical padding (`py-8`), dialog shadow offset |
| `10` | 40px | settings two-column gap (`md:gap-10`) |

Widths / heights that are hard-coded:

| Value | px | Where |
| --- | --- | --- |
| `max-w-[1440px]` | 1440 | header inner row, main |
| `max-w-5xl` | 1024 | Settings container |
| `max-w-2xl` | 672 | Report dialog |
| `max-w-lg` | 512 | default dialog width |
| `max-w-md` | 448 | About, Copy-settings dialogs |
| `max-w-xl` | 576 | speed server row, checklist, iperf accordion |
| `max-w-sm` | 384 | server input, password row |
| `max-w-xs` | 320 | filter input |
| `max-w-32` | 128 | test-duration input |
| `max-w-48` | 192 | point-name cell |
| `max-w-[36ch]` | 36ch | section descriptions |
| `max-w-[70ch]` | 70ch | usage-counts accordion and paragraphs |
| `w-52` | 208 | Help menu |
| `w-72` | 288 | help popovers |
| `w-80` | 320 | survey-bar mode menu |
| `w-9`/`h-9` | 36 | icon buttons, default button height, Help button |
| `w-10`/`h-10` | 40 | GitHub link, `lg` button |
| `h-8` | 32 | small button |
| `h-14` | 56 | header row, brand hit area, toast viewport top offset |
| `h-11` / `w-11` | 44 | tab strip (below `sm`), switch track width |
| `h-6` | 24 | switch track height |
| `h-5`/`w-5` | 20 | switch thumb, help "i" button |
| `h-4`/`w-4` | 16 | most icons, checkbox |
| `h-3.5`/`w-3.5` | 14 | small icons |
| `h-3`/`w-3` | 12 | pencil, dot in radio menu items |
| `h-2.5`/`w-2.5` | 10 | signal swatch in the table |
| `h-0.5` | 2 | active-tab underline |
| `max-h-[60vh]` | 60vh | Columns menu |
| `max-h-[50vh]` | 50vh | floor-plan list |
| `max-h-72` / `min-h-24` | 288 / 96 | report preview |
| `max-h-80` | 320 | telemetry sample |
| `h-24` | 96 | empty table cell |

---

## 7. Window and responsive behaviour (tablet / 2in1)

Breakpoints are **Tailwind 4 defaults**, none overridden in `globals.css`
(**assumed**, since `node_modules` is absent): `sm` 640px, `md` 768px,
`lg` 1024px, `xl` 1280px, `2xl` 1536px. Only `sm` and `md` are actually used by
these screens (plus `supports-backdrop-filter` and `prefers-reduced-motion`).

| Area | < 640px | ≥ 640px (`sm`) | ≥ 768px (`md`) |
| --- | --- | --- | --- |
| Header | wraps: brand row + tab row; auto height; `px-4` | one row, fixed **56px**, `px-6` | – |
| Tab strip | full-width second row, 44px tall, horizontally scrollable, bleeds 16px each side | inline, 56px tall, natural width | – |
| Brand | 56px hit area, 24px mark, 15px semibold text | same | – |
| Right controls | after the brand (order-2), mock badge hidden | after the tabs (order-3), mock badge visible | – |
| Main | `px-4 py-6`, max 1440px | `px-6` | – |
| Survey bar | wraps, 12px row gap, 24px column gap | same (wraps by content) | – |
| Settings sections | one column | one column | two columns: **272px** label track + `1fr` controls, 40px gap |
| Mode cards | stacked | 2 columns | 2 columns |
| Points table | horizontally scrollable inside the bordered box; only the 9 default-visible columns | same | same |
| Dialogs | full width, no radius, buttons stacked (primary on top) | 8px radius, buttons in a right-aligned row; `max-w-lg` default, `max-w-md`/`max-w-2xl` per dialog | – |
| Toasts | full width, right | `md`-only 380px max width | 380px |
| Copy-settings checkbox rows | stacked | – | – |

Notes specific to a faithful tablet/2in1 layout:

- **Sticky header**: `position: sticky; top: 0` with `z-30`, a 1px bottom
  border, 95 % opaque background and an 8px backdrop blur. In ArkTS use a fixed
  top bar or a sticky `List` header; keep the 56px height and the blur/opacity.
- **No minimum width is specified anywhere.** Below `sm` everything wraps or
  scrolls; there is no horizontal page scroll except inside the table box and
  the tab strip.
- **Table overflow**: the bordered box is `overflow-hidden`, and the inner
  `div` is `overflow-auto` — so the table scrolls within its card, and the card
  itself never grows past the content width. Row heights are not fixed; cells
  are `whitespace-nowrap` single-line, so a row is roughly 8+8+20 = ~36–40px
  tall.
- **Two-column Settings at ≥ 768px** is the layout a 2in1 tablet gets by
  default: leave the description column at 272px and let the controls take the
  rest.
- **Touch sizing (upstream is mouse-first)**: buttons are 32/36px tall, the help
  popover trigger is 20×20, the checkbox view is 16×16, the switch is 44×24.
  These are below the HarmonyOS recommended touch target. **[DECIDE]** — the
  spec records upstream sizes; growing hit areas (not visuals) is a port
  decision.
- **Dark mode**: the toggle is available on every screen and the whole app
  re-themes; there is no per-tab theme and no "high contrast" variant.
- **Orientation**: nothing is orientation-specific; landscape simply gives the
  two-column Settings and a wider table.

---

## 8. Other things a faithful ArkTS port needs

### 8.1 Keyboard and focus behaviour

There are **no app-defined global shortcuts** (no hotkey hook, no keydown
listener in these components). What exists:

| Where | Key | Effect |
| --- | --- | --- |
| Tabs (Radix) | ← / → | move between tabs (roving tabindex) |
| Tabs | Tab | moves into the strip; one tab stop for the whole strip |
| Point name input (`PointLabel.tsx:69-79`) | `Enter` | save the label |
| Point name input | `Escape` | cancel the edit and **stop propagation** so a surrounding dialog/popup does not close |
| Any dialog (Radix) | `Escape` | close |
| Select / menus | ↑ / ↓, Enter, Esc | standard Radix roving behaviour |
| Floor plan tab (out of scope) | `Escape` | stops placing an access point (`Floorplan.tsx:474-482`) |

Focus visibility: every interactive element uses `focus-visible` rings — a 2px
`--ring` ring (or the global `:focus-visible { outline: 2px solid hsl(var(--ring)); outline-offset: 2px }`
in `globals.css:253-256`). Dialogs trap focus (Radix `Dialog`); menus restore
focus to their trigger on close.

### 8.2 ARIA and behavioural test ids

**Dialogs / menus**
- `aria-label="Sections"` on the tab list.
- `aria-label="About Wi-Fi Heatmapper"` / `title="About"` on the About button.
- `aria-label="Source code on GitHub"` / `title="GitHub"` on the GitHub link.
- `aria-label="Help"` / `title="Help"` on the help button.
- `aria-label` on the theme toggle: `Switch to light theme` / `Switch to dark theme`.
- `aria-label="More information"` on every help popover trigger.
- `aria-label="Select all rows on this page"` and `Select {id}` on checkboxes.
- `aria-label="Use {id} in heat maps"` on the row switch.
- `aria-label="Filter points"` on the filter input.
- `aria-label="Speed setup"` on the checklist list.
- `aria-describedby="usage-status"` on the usage switch.
- `role="radiogroup"` + `aria-labelledby="measure-mode-label"` on the mode cards.
- `role="alert"` on the iperf-option error hint.
- `aria-invalid` on the iperf-option input while it is in error.
- `aria-disabled` on the "Open GitHub issue" link when there is no URL.
- `sr-only` strings that carry meaning for assistive tech: `Rename` (point
  name), ` (ignored)` (disabled point in the signal cell), `Close` (dialog X).

**Test ids — the behavioural contract** (keep the names if the port has any UI
automation; they are also the most reliable map of what is interactive):

| Screen | test ids |
| --- | --- |
| Shell | `tab-floorplan`, `tab-heatmaps`, `tab-points`, `tab-settings`, `mock-badge`, `theme-toggle`, `survey-bar` |
| Survey bar | `summary-floorplan`, `floorplan-picker`, `floorplan-upload`, `floorplan-file-input`, `summary-iperf`, `bar-mode-signal`, `bar-mode-speed`, `summary-speed-warning`, `summary-points`, `summary-last` |
| Settings | `speed-settings-copied`, `speed-test-connection`, `speed-checklist`, `check-iperf3`, `check-server`, `check-wired`, `udp-tests`, `iperf-commands-toggle`, `iperf-options-error-{test}`, `sudo-not-needed`, `survey-path`, `export-json-settings`, `copy-settings-open`, `settings-advanced`, `ap-mapping`, `floorplan-delete`, `usage-toggle`, `usage-status`, `usage-last-sent`, `usage-why-toggle`, `usage-why`, `usage-sent-toggle`, `usage-sample`, `usage-privacy-link`, `measure-mode-signal`, `measure-mode-speed` |
| Points table | `points-table`, `points-row`, `export-csv`, `export-json`, `delete-selected`, `point-name`, `point-name-input`, `ap-chip`, `speed-columns-off` |
| Dialogs | `copy-settings-dialog`, `copy-settings-source`, `copy-part-speed`, `copy-part-apNames`, `copy-part-heatmapLook`, `copy-settings-confirm`, `copy-settings-none`, `about-report`, `help-button`, `help-report`, `help-docs`, `help-whats-new`, `report-dialog`, `report-include-network`, `report-preview`, `report-too-long`, `report-copy`, `report-open-issue`, `toast-report` |

Data attributes that change rendering, not just semantics:
`data-state="checked|unchecked"` (mode cards), `data-state="ok|bad|unknown|advice"`
(checklist items), `data-state="selected"` (table rows),
`data-network-hidden` (report preview).

### 8.3 Disabled states (complete for these screens)

| Control | Disabled when |
| --- | --- |
| Test connection | the address does not parse, or a check is running |
| Copy (in the copy dialog) | no source survey, no part checked, or copying |
| Copy settings from… / Cancel | never |
| Delete this floor plan (button *and* trigger) | no floor plan selected |
| Export JSON / Download | no floor plan |
| Export CSV | the survey has no points |
| Usage-counts switch | usage info not loaded, or the off-reason is locked (env/DNT/mock/CI/dev/test) |
| Previous / Next (pagination) | first / last page |
| Copy diagnostics | no report yet |
| Open GitHub issue | no link yet (`aria-disabled`, click prevented) |
| All controls | their owning operation never disables them; only the listed conditions do |

Disabled styling: `opacity-50` plus `pointer-events-none` on buttons
(`buttonVariants` base) and `cursor-not-allowed` on inputs/switches/checkboxes.

### 8.4 Number and date formatting

| Thing | Rule | Example |
| --- | --- | --- |
| Percentage | integer (`signalStrength` is already an int, or `rssiToPercentage` rounds) | `78` |
| dBm | integer as stored, no sign normalization | `-58` |
| SNR | `rssi - noise`, integer | `37` |
| Mbps (table) | 2 decimals, always | `312.10`, `0.00` |
| Mbps (internal) | `Math.round(bitsPerSecond/1e6*100)/100` | – |
| Time (survey bar) | locale, `hour`/`minute` 2-digit | `14:07` |
| Date (survey bar) | locale, `day` numeric + `month` short, `year` only if not this year | `3 Nov` / `3 Nov 2024` |
| Timestamp (table) | `toLocaleString()` | `3. 11. 2024 14:07:33` (locale-dependent) |
| Timestamps (export) | ISO 8601 | `2024-11-03T13:07:33.000Z` |
| Last sent (usage) | `toLocaleString()` | – |

`—` (U+2014 em dash) is the "no value" marker in the table; `…` (U+2026) ends
`Copy settings from…`, `Copying…`, `Loading surveys…`, `Checking…`,
`Collecting details…`. `·` (U+00B7) separates the report heading parts.

### 8.5 Icon inventory (lucide, sizes as used)

| Icon | Size | Where |
| --- | --- | --- |
| `FlaskConical` | 14 | mock badge |
| `Info` | 16 / 14 | About button / help popover trigger |
| `CircleHelp` | 16 | Help button; "unknown" checklist state |
| `Bug`, `BookOpen`, `Sparkles` | 16 | Help menu items |
| `Sun` / `Moon` | 16 | theme toggle |
| `Check` | 16 / 14 / 12 | menu check marks, checklist ok, copies, checkbox indicator |
| `ChevronDown` | 16 | dropdown triggers, accordion trigger |
| `ChevronUp`, `ChevronsUpDown` | 14 | table sort indicators |
| `TriangleAlert` | 16 | survey-bar speed warning |
| `Settings2` | 16 | "Speed test settings" menu item |
| `PlugZap` / `Loader2` | 14 | Test connection (idle / spinning) |
| `Cable` | 16 | checklist "advice" |
| `X` | 16 | checklist "bad", toast close, dialog close |
| `RotateCcw` | 14 | reset iperf options |
| `Copy` | 16 | copy-settings trigger, report copy |
| `ExternalLink` | 16 | open GitHub issue |
| `Download` | 14 | export buttons |
| `Trash2` | 14 / 16 | selection bar delete; delete floor plan, remove AP |
| `Plus` | 14 | add access point |
| `Columns3` | 14 | Columns menu |
| `Pencil` | 12 | point-name hover affordance |
| `ImagePlus` | 16 | upload floor plan |
| `Eye` / `EyeOff` | 16 | show/hide sudo password |

### 8.6 Data model the screens read

**Survey (per floor plan)** — `SurveyDocument` + `sudoerPassword`
(`src/lib/types.ts:93`, defaults `src/lib/survey-defaults.ts:101-126`). Fields
these screens touch:

| Field | Default | Used by |
| --- | --- | --- |
| `surveyPoints` | `[]` | survey bar count, tab badge, table |
| `floorplanImageName` | `""` | survey bar picker, survey path, export names, copy dialog text |
| `measureSpeed` | `false` | mode cards, survey bar mode string, warning |
| `iperfServerAdrs` | `""` | server field, mode string, warning |
| `testDuration` | `5` | duration field |
| `udpTests` | `false` | UDP row; also the report's "TCP only / TCP and UDP" |
| `iperfCommands` | `{tcpDownload: [], tcpUpload: [], udpDownload: ["-b","100M"], udpUpload: ["-b","100M"]}` | advanced options |
| `apMapping` | `[]` | AP chips, access-point names section, CSV |
| `gradient` | the 6-stop default (§3.4) | signal swatch colour |
| `sudoerPassword` | `""`, never persisted | password row (N/A) |

**Point** — `SurveyPoint` (`src/lib/schema.ts:189-198`): `id`, optional `label`,
`x`, `y`, `wifiData`, `iperfData`, `timestamp`, `isEnabled`.
`wifiData` (`schema.ts:135-151`): `ssid`, `bssid`, `rssi`, optional `noise`,
`signalStrength`, `channel`, `security`, `txRate`, `phyMode`, `channelWidth`,
`band` (GHz number 2.4/5), `currentSSID`, `strongestSSID` (recursive, nullable).
`iperfData` (`schema.ts:100-105`): `tcpDownload`, `tcpUpload`, `udpDownload`,
`udpUpload`, each `null` or `{ bitsPerSecond, retransmits?, jitterMs, lostPackets, packetsReceived, signalStrength }`.

**App status** — `AppStatus` (`src/lib/types.ts:113-130`): `version`,
`nodeVersion`, `platform` (`darwin|win32|linux`), `osRelease`, `osName`,
`podman`, `docker`, `mockMode`, `iperf3Version | null`, `dataDir`,
`desktopApp`, `macosHelper | null`, optional `mockNeedsSudo`. One fetch per page
load, shared by every consumer (`src/hooks/useAppStatus.ts`), and it is the
source for About + the conditional Settings rows. **[DECIDE]** its HarmonyOS
replacement.

### 8.7 API surface these screens depend on (to be replaced)

| Call | Used by |
| --- | --- |
| `GET /api/status` | About, Settings conditionals, mock badge |
| `GET /api/settings?name=` (404 → no survey) | loading a survey, JSON export |
| `GET /api/settings?list=true` → `{surveys: string[]}` | copy-settings source list |
| `PATCH /api/settings?name=` | every settings change (debounced, merged) |
| `POST /api/settings/copy?from=&to=&parts=speed,apNames,heatmapLook` | copy settings |
| `POST /api/surveys/{name}/points`, `PATCH …/points/{id}`, `DELETE …/points` | point add / rename / enable / bulk delete |
| `POST /api/speed-test` `{server}` → `{iperf3, reachable, reason}` | Test connection |
| `GET /api/media` → `{files}`; `POST /api/media` (multipart); `DELETE /api/media/{name}`; `GET /api/media/{name}` | floor-plan picker / upload / delete |
| `PUT /api/sudo-password` | password (N/A) |
| `GET /api/telemetry`, `PATCH /api/telemetry` | usage counts |
| `GET /api/diagnostics?survey=&problem=&network=include` | Report a problem |
| `PUT /api/settings` (whole document) | only the old localStorage migration — not these screens |

### 8.8 Persisted keys

| Key | Store | Values | Notes |
| --- | --- | --- | --- |
| `wifi-heatmapper-theme` | `localStorage` | `"dark"`, `"light"` (the pre-paint script also accepts the legacy `"system"`) | **absent** = follow the OS; writing the value that equals the OS preference deletes the key |
| survey files | server data dir `surveys/<sanitized name>.json` | JSON | never contains `sudoerPassword` |

### 8.9 Open questions / explicitly unclear

1. **Header subtitle and version** — do not exist upstream; if the port wants
   them, that is new design, not a port.
2. **HarmonyOS wording** for: the iperf3 install hint, the `bad` state of
   `check-iperf3`, the "no sudo password needed" sentence, the About rows, and
   whether the usage-counts section exists at all.
3. **Help button suppression** while the measurement panel is visible is done
   with CSS `:has()`; the port needs an explicit state flag, which the source
   does not describe.
4. **`Open GitHub issue`** and all doc/release links assume an external browser.
   ArkTS needs `want`/browser intent handling; the URLs themselves are exact.
5. **Clipboard**: the report dialog prefers `navigator.clipboard`, with an
   `execCommand` fallback for old webviews. On HarmonyOS use
   `@ohos.pasteboard`.
6. **Dialog width on small tablets**: upstream drops the radius below `sm` and
   stacks the footer; an ArkTS `CustomDialog` should pick one of the two
   layouts by width, not by device class.
7. **Toast lifetime**: `TOAST_REMOVE_DELAY = 1000000` ms means a dismissed
   toast lingers in state for ~16.7 min (invisible). Practically: toasts stay
   until replaced or dismissed. Do not "fix" this into a 5 s auto-dismiss
   without a decision — it changes behaviour.
8. **`text-wrap: balance`** on headings is web-only; ArkTS has no equivalent.
9. **`supports-backdrop-filter`** header opacity switch (95 % → 80 %) has no
   direct ArkTS equivalent; pick the 95 % look or a real blur.

---

## Appendix A — verbatim copy index

Every user-visible string in scope, with its source. `${}` = interpolation.
Backticks inside a string are literal characters.

| String (verbatim) | Source |
| --- | --- |
| `Wi-Fi Heatmapper` | `layout/AppShell.tsx:74`, `layout/AboutDialog.tsx:73` |
| `Floor plan` / `Heat maps` / `Survey points` / `Settings` | `layout/AppShell.tsx:22-25` |
| `Mock data` (+ title `WIFI_HEATMAPPER_MOCK is set: measurements are synthetic`) | `layout/AppShell.tsx:108,112` |
| `Source code on GitHub` / `GitHub` | `layout/AppShell.tsx:122-123` |
| `Switch to light theme` / `Switch to dark theme` / `Light theme` / `Dark theme` | `ThemeToggle.tsx:53-55` |
| `About Wi-Fi Heatmapper` / `About` | `layout/AboutDialog.tsx:65-66` |
| `Measures Wi-Fi signal strength, and optionally speed, where you stand, and draws heat maps on your floor plan. Your surveys stay on this computer.` | `layout/AboutDialog.tsx:75-78` |
| `Version` `Operating system` `Node` `iperf3` `Data folder` `Docker` `Measurements` `Wi-Fi helper` | `layout/AboutDialog.tsx:41-48` |
| `not installed` `not built (uses wdutil and sudo)` `mock (synthetic)` `real` `yes` `no` | `layout/AboutDialog.tsx:44-53` |
| `Something not working?` `Report a problem` `: it fills in these details for you. Read the` `user guide` `or the` `FAQ` | `layout/AboutDialog.tsx:89-118` |
| `Help` | `help/HelpMenu.tsx:30-31` |
| `Report a problem` / `Docs` / `What's new` | `help/HelpMenu.tsx:44,55,65` |
| `Floor plan` `Measuring` `Points` `Last measured` | `layout/SurveyBar.tsx:77,89,176,188` |
| `Loading` | `layout/SurveyBar.tsx:79` |
| `Signal and speed (${iperfServerAdrs})` / `Signal and speed` / `Signal only` | `layout/SurveyBar.tsx:45-48` |
| `Nothing to set up. About 2 seconds per spot.` | `layout/SurveyBar.tsx:120` |
| `Needs a second computer running iperf3, wired to the router.` | `layout/SurveyBar.tsx:142` |
| `Speed test settings` | `layout/SurveyBar.tsx:152` |
| `No speed test server set` / `Newest point has no speed` | `layout/SurveyBar.tsx:58,60` |
| `none yet` / `${enabled} of ${points.length} enabled` | `layout/SurveyBar.tsx:179,182` |
| `Choose a floor plan` | `MediaDropdown.tsx:120` |
| `Floor plan: ${value \|\| "none"}. Choose another` | `MediaDropdown.tsx:117` |
| `Filter` / `No floor plans match.` / `Upload an image` | `MediaDropdown.tsx:134,146,177` |
| `Upload your floor plan` / `Uploading` | `MediaDropdown.tsx:192` |
| `Upload a PNG, JPEG or WebP image of your floor plan. A photo of a sketch works fine.` | `MediaDropdown.tsx:189` |
| `What happens when you click the floor plan. …` | `SettingsEditor.tsx:70` |
| `Speed settings copied from ${speedSettingsFrom}.` | `SettingsEditor.tsx:77` |
| `What to measure` | `SpeedSettings.tsx:127` |
| `Signal only` + `Nothing to set up. About 2 seconds per spot. Shows where the signal is weak.` | `SpeedSettings.tsx:134-135` |
| `Signal and speed` + `Needs iperf3 here and on a second computer, wired to the router. About 6 to 10 seconds per spot. Shows the speed you actually get.` | `SpeedSettings.tsx:141-142` |
| `Speed test server (uses iperf3)` | `SpeedSettings.tsx:151` |
| `The address of a second computer on your network that runs \`iperf3 -s\`, e.g. 192.168.1.10, 192.168.1.10:5201, nas.local or [fe80::1]:5201. The port defaults to 5201.` | `SpeedSettings.tsx:152` |
| `192.168.1.10` (placeholder) / `Test connection` | `SpeedSettings.tsx:169,189` |
| `Enter the address of the computer that runs iperf3 -s.` | `SpeedSettings.tsx:155` |
| `This doesn't look like an address. Use a host name or IP address, optionally followed by :port.` | `SpeedSettings.tsx:157` |
| `This is this computer: the test would not go over Wi-Fi. Use another computer on your network.` | `SpeedSettings.tsx:159` |
| `iperf3 installed on this computer` / `Speed test server answers` / `Server wired to the router` | `SpeedSettings.tsx:203,216,228` |
| `Checking.` / `Mock mode makes up the speed results.` / `Click Test connection to check.` | `SpeedSettings.tsx:205,208,219` |
| `Not found, so speed tests are skipped. ${installHint}` | `SpeedSettings.tsx:210` |
| `${address} accepted the connection.` | `SpeedSettings.tsx:221` |
| `Rebuild the container image.` / `Install it with Homebrew: brew install iperf3.` / `Install it so it is on your PATH, for example scoop install iperf3, choco install iperf3 or winget.` / `Install it with your package manager, for example sudo apt install iperf3.` | `SpeedSettings.tsx:49-57` |
| `Connect the server with a cable. Over Wi-Fi it shares the air with this laptop, and the result is roughly halved.` | `SpeedSettings.tsx:229` |
| `Test duration (seconds)` | `SpeedSettings.tsx:235` |
| `Each spot tests download and upload speed. … 3 is the least that does.` | `SpeedSettings.tsx:236` |
| `Jitter and lost packets` | `SpeedSettings.tsx:251` |
| `Also send at a fixed rate (UDP) in both directions … don't need it.` | `SpeedSettings.tsx:252` |
| `Measured (UDP tests on)` / `Not measured` | `SpeedSettings.tsx:261` |
| `Advanced: iperf3 options` | `SpeedSettings.tsx:271` |
| `Extra options added to the iperf3 command of each test. The fixed-rate (UDP) tests are capped at 100 Mbps by -b 100M.` | `SpeedSettings.tsx:274-278` |
| `Download (TCP)` / `Upload (TCP)` / `Fixed-rate download (UDP)` / `Fixed-rate upload (UDP)` | `SpeedSettings.tsx:281-284` |
| `IPERF_HELP` / `UDP_HELP` text | `SpeedSettings.tsx:36-39` |
| `No extra options` (placeholder) / `Runs: …` | `SpeedSettings.tsx:394,380` |
| `A quote is not closed.` / `This ${problem}.` / ` Not saved.` | `SpeedSettings.tsx:355-357,376` |
| `has too many options` / `has an option that is too long` / `has a line break in an option` / `sets ${name} (${reason}), which the app sets itself` | `iperfUtils.ts:98-109` |
| `Reset options to defaults` | `SpeedSettings.tsx:309` |
| `No sudo password needed here: …` | `SettingsEditor.tsx:96-103` |
| `sudo password` + its help string | `SettingsEditor.tsx:109-110` |
| `This survey` / `Each floor plan keeps its own survey. Pick or upload a floor plan at the top of the page.` | `SettingsEditor.tsx:133-134` |
| `Survey file` / `Points and settings of this floor plan. Download it to keep a copy or share it.` | `SettingsEditor.tsx:137-138` |
| `No floor plan yet.` / `Download` | `SettingsEditor.tsx:157,153` |
| `Settings from another survey` + help | `SettingsEditor.tsx:161-162` |
| `Delete` / `Removes the floor plan image and all its points.` / `Delete this floor plan` | `SettingsEditor.tsx:169-170`, `MediaDropdown.tsx:241` |
| `Advanced` | `SettingsEditor.tsx:186` |
| `Access point names` + description | `SettingsEditor.tsx:191-192` |
| `No access points named yet.` / `Living room AP` / `9E:05:D6:96:E8:30` / `Add access point` | `ApMapping.tsx:67,75,82,119` |
| `A MAC address has 12 hex digits, e.g. 9E:05:D6:96:E8:30, or ends with *` | `ApMapping.tsx:44` |
| `End a MAC address with * to match every address that starts with it.` | `ApMapping.tsx:110` |
| `Access point name` / `MAC address` / `Remove access point` (aria-labels) | `ApMapping.tsx:74,81,100` |
| `Usage counts` + description | `UsageCountsSettings.tsx:52-53` |
| `Send anonymous usage counts` | `UsageCountsSettings.tsx:66` |
| `Checking…` / `On. Saved for this computer, not in your surveys.` | `UsageCountsSettings.tsx:74,79` |
| `Off: …` variants (7) | `usage-counts.ts:53-68` |
| `Last sent: ${event}, ${time}.` / `Nothing sent from this computer yet.` | `UsageCountsSettings.tsx:90-91` |
| `Why` / `What's sent` | `UsageCountsSettings.tsx:101,112` |
| `USAGE_COUNTS_WHY` + `USAGE_COUNTS_PROMISE` | `usage-counts.ts:79,82` |
| `A measurement sends exactly this. … does not store.` | `UsageCountsSettings.tsx:118-124` |
| `To turn it off without opening the app, start it with … lists everything in detail.` | `UsageCountsSettings.tsx:140-152` |
| `Privacy and usage counts` | `UsageCountsSettings.tsx:150` |
| `More information` (aria-label) | `PopoverHelpText.tsx:14` |
| `Every measurement in this survey. Switch a point off to leave it out of the heat maps, or delete the ones that went wrong.` | `PointsTable.tsx:410-413` |
| `Export CSV` / `Export JSON` / `Columns` / `Filter points` | `PointsTable.tsx:424,17,442,432` |
| `Point` `Name` `Used` `Signal %` `Signal dBm` `Noise dBm` `SNR dB` `Band` `Channel` `Access point` `Network` `Download Mbps` `Upload Mbps` `UDP download Mbps` `UDP upload Mbps` `Security` `TX rate` `Wi-Fi standard` `Width MHz` `X` `Y` `Measured` | `PointsTable.tsx:234-351` |
| `Select all rows on this page` / `Select ${id}` / `Use ${id} in heat maps` | `PointsTable.tsx:221,228,257` |
| `Rename this point` / `Rename` / `Name of ${id}` | `PointLabel.tsx:43,55,66` |
| `${n} selected` / `Use` / `Ignore` / `Delete` / `Clear` | `PointsTable.tsx:468-505` |
| `Delete ${n} point${s}?` / `They are removed from this survey. This cannot be undone.` | `PointsTable.tsx:484-485` |
| `No measurements yet. Take some on the Floor plan tab.` / `No points match the filter.` | `PointsTable.tsx:597-598` |
| `Speed columns appear once a point has a speed reading. None has one yet: check the speed setup in ` / `This survey measures signal only, so there are no speed columns. To measure speed too, choose Signal and speed in ` | `PointsTable.tsx:611-613` |
| `Page ${i} of ${n}` / `Previous` / `Next` | `PointsTable.tsx:624-641` |
| `Copy settings from…` | `CopySettingsDialog.tsx:100` |
| `Copy settings from another survey` | `CopySettingsDialog.tsx:105` |
| `Into ${floorplanImageName}. Its points and floor plan stay as they are.` | `CopySettingsDialog.tsx:107-108` |
| `Loading surveys…` | `CopySettingsDialog.tsx:113` |
| `There are no other surveys yet. Set up one floor plan, then copy its settings to the next.` | `CopySettingsDialog.tsx:119-120` |
| `Copy from` / `What to copy` | `CopySettingsDialog.tsx:126,143` |
| `Speed settings` / `Access point names` / `Heat map look` | `CopySettingsDialog.tsx:24,29,33` |
| `What to measure, the speed test server, duration and extra iperf3 options` / `The names you gave your access points` / `Spot size, opacity, reading labels, colours and fixed colour scales` | `CopySettingsDialog.tsx:26,30,35` |
| `Cancel` / `Copy` / `Copying…` | `CopySettingsDialog.tsx:175,185` |
| `Delete "${value}"?` | `MediaDropdown.tsx:220` |
| `This removes the image and its ${n} survey point${s}. This cannot be undone.` / `This removes the image and its (empty) survey file.` | `MediaDropdown.tsx:223-224` |
| `Delete floor plan` | `MediaDropdown.tsx:227` |
| `Report a problem` | `ReportProblemDialog.tsx:153` |
| `Wi-Fi works differently on every system and version. Reports like yours are how we fix it.` | `ReportProblemDialog.tsx:155-157` |
| `Include network names and addresses` | `ReportProblemDialog.tsx:169` |
| `Off: they show as <ssid-1>, <mac-1>, <ip-1>. Your sudo password is never included.` | `ReportProblemDialog.tsx:172-174` |
| `What will be shared` / ` · details and the last ${n} log lines` | `ReportProblemDialog.tsx:180-185` |
| `Collecting details…` | `ReportProblemDialog.tsx:208` |
| `Could not collect the details: ${error}` / `Try again` | `ReportProblemDialog.tsx:190,197` |
| `This is too long for a link, so the issue gets a short summary. “Open GitHub issue” copies everything first: paste it where the issue says “Paste the copied diagnostics here.”` | `ReportProblemDialog.tsx:218-220` |
| `Could not copy. Select the text above and copy it yourself.` | `ReportProblemDialog.tsx:225` |
| `Opens GitHub in your browser. Nothing is sent until you submit it there.` | `ReportProblemDialog.tsx:231-232` |
| `Copy diagnostics` / `Copied` / `Open GitHub issue` | `ReportProblemDialog.tsx:247,267` |
| `The server answered ${status}.` | `ReportProblemDialog.tsx:76` |
| `Report this` (+ altText `Report this problem`) | `ui/toaster.tsx:32-37` |
| `Could not delete floor plan` / `Floor plan deleted` | `SettingsEditor.tsx:53,62` |
| `Upload failed` / `Floor plan added` / `${name} is now the current floor plan.` | `MediaDropdown.tsx:87,96,97` |
| `Settings copied` | `CopySettingsDialog.tsx:86` |
| `Could not change usage counts` / `The setting was not saved. Try again.` | `UsageCountsSettings.tsx:44-45` |
| `Could not export the survey` / `Nothing is saved for this floor plan yet.` / `The app did not answer. Try again.` | `ExportSurveyButton.tsx:31-35` |
| `Change not saved` / `Could not read the survey` | `GlobalSettings.tsx:169` |
| `Survey data migrated` / `Moved ${count} survey(s) from browser storage into data/surveys/ as JSON files.` | `GlobalSettings.tsx:339-341` |
| `The file could not be saved. Use a PNG, JPEG or WebP image.` | `MediaDropdown.tsx:30` |
| `Close` / `Sections` | `ui/dialog.tsx:49`, `layout/AppShell.tsx:78` |
| `Page {i} of {n}` see above | – |

## Appendix B — file → what this spec took from it

| File | Sections |
| --- | --- |
| `src/components/layout/AppShell.tsx` | 1.1–1.4, 8.1 |
| `src/components/layout/SurveyBar.tsx` | 1.5 |
| `src/components/layout/BrandMark.tsx` | 1.3.1 |
| `src/components/layout/GithubIcon.tsx` | 1.3.3 |
| `src/components/layout/AboutDialog.tsx` | 4.1 |
| `src/components/MediaDropdown.tsx` | 1.5.1, 2.10, 4.5.1 |
| `src/components/SettingsEditor.tsx` | 2.1, 2.8–2.12 |
| `src/components/SpeedSettings.tsx` | 2.2–2.7 |
| `src/components/CopySettingsDialog.tsx` | 4.4 |
| `src/components/UsageCountsSettings.tsx` | 2.13 |
| `src/components/PointsTable.tsx` | 3 |
| `src/components/ExportSurveyButton.tsx` | 5.2 |
| `src/components/FormRow.tsx` | 2 preamble, 2.14 |
| `src/components/PasswordInput.tsx` | 2.8 |
| `src/components/AlertDialogModal.tsx` | 4.5 |
| `src/components/PointLabel.tsx` | 3.4 |
| `src/components/ApChip.tsx` | 3.4, 6.1 |
| `src/components/ApMapping.tsx` | 2.12 |
| `src/components/PopoverHelpText.tsx` | 2.14 |
| `src/components/NumberField.tsx` | 2.5 |
| `src/components/ThemeToggle.tsx` | 2.15 |
| `src/components/GlobalSettings.tsx` | 2.16, 8.6 |
| `src/components/help/{HelpMenu,ReportProblemDialog,report-store}.tsx/.ts` | 4.2, 4.3 |
| `src/components/ui/*` | 4.7, 6, 8.3 |
| `src/app/globals.css` | 6 |
| `src/app/layout.tsx` | 1.7, 2.15 |
| `src/hooks/useAppStatus.ts`, `useUsageCounts.ts` | 2.13, 8.6 |
| `src/lib/app-info.ts` (via `AppStatus`) | 4.1, 8.6 |
| `src/lib/diagnostics.ts`, `src/lib/redact.ts` | 4.3.1, 4.3.2 |
| `src/lib/usage-counts.ts` | 2.13 |
| `src/lib/measurement-mode.ts`, `src/lib/iperfUtils.ts` | 2.3, 2.7, 3.4 |
| `src/lib/survey-defaults.ts`, `src/lib/survey-ops.ts` | 2.16, 3.4, 6.1 |
| `src/lib/exportCsv.ts` | 5.1 |
| `src/lib/point-label.ts`, `src/lib/utils.ts` | 3.4, 2.10 |


