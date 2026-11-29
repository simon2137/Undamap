# Wi-Fi Heatmapper — DATA MODEL & PURE LOGIC (port specification)

Target: HarmonyOS / ArkTS port of `wifi-heatmapper` **0.10.0**
(`D:\dsh\wifi-heatmapper\reference\upstream\package.json`).
Source tree: `D:\dsh\wifi-heatmapper\reference\upstream`. Nothing under it may be modified.

This document is self-contained: a programmer can implement the data model, the pure
operations, the measurement pipeline and the CSV export **without reading the TypeScript**.
Where behaviour is intentional but surprising, the surprise is called out as
**SUBTLE** — those are the cases where a naive port produces wrong files or wrong warnings.

All `src/lib/...` paths below are relative to the upstream root
`D:\dsh\wifi-heatmapper\reference\upstream`, and all line references are to the files as they
exist there at the version above.

---

## 0. Source map

| Concern | File | Lines |
|---|---|---|
| Survey file schema, lenient readers, strict request bodies, version | `src/lib/schema.ts` | 1–793 |
| Derived TypeScript types, key lists, event/status shapes | `src/lib/types.ts` | 1–282 |
| Defaults, default gradient, empty Wi-Fi reading, `defaultSurvey()` | `src/lib/survey-defaults.ts` | 1–126 |
| Pure survey mutations (patch / add / update / delete / copy) | `src/lib/survey-ops.ts` | 1–208 |
| Point label rules | `src/lib/point-label.ts` | 1–20 |
| Access-point markers, limits, new-marker id rule | `src/lib/access-points.ts` | 1–144 |
| AP name lookup by BSSID / prefix | `src/lib/apName.ts` | 1–92 |
| Measurement mode + server-address parsing | `src/lib/measurement-mode.ts` | 1–162 |
| "Should we run the speed test, and why not" | `src/lib/speed-test.ts` | 1–88 |
| iperf3 argument building, forbidden options, template migration | `src/lib/iperfUtils.ts` | 1–226 |
| Server reachability + reason strings it feeds into speed-test | `src/lib/iperf-server-check.ts` | 1–93 |
| Heat map key list, units, value extraction, IDW, grid | `src/lib/heatmap-grid.ts` | 1–237 |
| Saved-scale validation and range resolution | `src/lib/heatmap-scale.ts` | 1–81 |
| Radius formulas | `src/lib/radiusCalculations.ts` | 1–107 |
| Shared numeric/format helpers (rssi↔%, SNR, averages, iperf JSON extraction) | `src/lib/utils.ts` | 1–365 |
| CSV export | `src/lib/exportCsv.ts` | 1–104 |
| Floor-plan image URL | `src/lib/media-url.ts` | 1–4 |
| Browser ↔ server survey API (import/export) | `src/lib/fileHandler.ts` | 1–176 |
| Survey file storage (lock, atomic write, meta stamping) | `src/lib/survey-store.ts` | 1–277 |
| Data directory layout | `src/lib/server-paths.ts` | 1–148 |
| Server start-up seeding | `src/lib/server-init.ts` | 1–135 |
| App version / OS description used in `meta` | `src/lib/app-info.ts` | 1–108 |
| Measurement job (state machine, save) | `src/lib/measurement-job.ts` | 1–377 |
| Measurement sequence + aggregation | `src/lib/iperfRunner.ts` | 1–327 |

---

## 1. The survey file

### 1.1 Location and name

* One file per floor plan: `data/surveys/<sanitized floor-plan name>.json`
  (`survey-store.ts:62-68`, `server-paths.ts:21-30`).
* `data/` defaults to `./data` and is overridden by `WIFI_HEATMAPPER_DATA_DIR`.
* File name (`survey-store.ts:62-64`):
  ```ts
  `${sanitizeFilename(floorPlan)}.json`
  ```
  `sanitizeFilename` (`utils.ts:25-27`) replaces **every** character that is not
  `[a-zA-Z0-9._-]` with `_`:
  ```ts
  name.replace(/[^a-zA-Z0-9._-]/g, "_")
  ```
  So floor plan `House & Garage.jpg` → `House___Garage.jpg.json`; `Demo flat.png` →
  `Demo_flat.png.json`. Case is preserved; no length limit; no Unicode allowed
  (non-ASCII becomes `_`).
* "Same file" test used everywhere in the store (`survey-store.ts:70-71`):
  `sanitizeFilename(a) === sanitizeFilename(b)`.
* Media (floor-plan images) live in `data/media/`, **not** the surveys dir
  (`server-paths.ts:32-34`).

### 1.2 Exact on-disk byte format

`survey-store.ts:132-138`:

```ts
const tmpPath = `${filePath}.${process.pid}.${Date.now()}.tmp`;
await writeFile(tmpPath, JSON.stringify(survey, null, 2));
await rename(tmpPath, filePath);
```

Therefore, to be byte-compatible:

* JSON with **2-space indentation**, `JSON.stringify(doc, null, 2)` semantics.
* **No trailing newline** (JSON.stringify adds none).
* Written to a temp file named `<file>.<pid>.<ms>.tmp`, then `rename` over the target —
  atomic; a crash never leaves half a file.
* `undefined` object properties are **omitted** by JSON.stringify. This is load-bearing:
  `wifiData.noise`, `point.label`, `test.retransmits`, `meta`, `meta.speedSettingsFrom`
  are absent (not `null`) when unknown. **Never write `"noise": null`** where the original
  writes nothing.
* `null` **is** written where the schema default is `null` (e.g. `tcpUpload: null`,
  `radiusDivider: null`, `jitterMs: null`).
* Key order: a save writes a **fresh** object that contains only schema fields (the JSON is
  the output of the re-parse in `parseSurveyFile`, never the object the caller passed), and
  in the original app its field order follows the schema declaration order — the order given
  in §1.3. Key order is never read back (any order loads; the demo file proves it), so a
  port that writes its own struct order stays compatible; it just will not be diff-identical.
  The bundled demo file `assets/surveys/Demo_flat.png.json` predates several fields
  (`accessPoints`, `showPointValues*`, `meta`) and has a different order.
* `gradient` is a JSON object whose keys are numeric strings. Beware JS ordering: keys that
  are array indices (`"0"`, `"1"`) are enumerated **before** non-index keys (`"0.37"`,
  `"0.55"`) in ascending integer order; the demo file shows exactly this
  (`{"0":…,"1":…,"0.37":…,"0.4":…,"0.52":…,"0.55":…}`). The round trip preserves whatever
  order the read produced. Colour strings are copied verbatim — never normalise spacing.
* The sudo password is in no schema (`schema.ts:27-29`), so re-parsing before write
  (`survey-store.ts:170-178`) silently drops it.

### 1.3 Every field

Order below = the order of `surveyFileSchema` (`schema.ts:465-497`), which is the order a
save writes.

Notation: **L** = lenient read rule (what happens to a value already on disk);
**S** = strict request rule (`PATCH /api/settings`, `settingsPatchSchema`,
`schema.ts:563-614`). "catch" = Zod `.catch()`, i.e. a missing **or** invalid value is
replaced silently.

| # | Field | Type | Default when missing/invalid (L) | L rule | S rule |
|---|---|---|---|---|---|
| 1 | `surveyPoints` | `SurveyPoint[]` | `[]` | `lenientArray`: non-array → `[]`; each entry parsed, unusable entries dropped (`schema.ts:65-76,466`) | not patchable here |
| 2 | `floorplanImageName` | `string` | `""` | `z.string().catch("")` | not in patch; `POST /api/settings` import requires `min(1)` (`schema.ts:646-648`) |
| 3 | `floorplanImagePath` | `string` | `""` | read, then **always overwritten** by `mediaUrlFor(name)` (`schema.ts:556`) | not patchable |
| 4 | `measureSpeed` | `boolean` (absent allowed) | absent → derived (see §1.5 B) | `z.boolean().optional().catch(undefined)` | `z.boolean()` |
| 5 | `iperfServerAdrs` | `string` | `""` | `.catch("")` | `.trim()` |
| 6 | `testDuration` | `number` | `5` | `.catch(5)` — any finite number, **including 0 or negative** | `z.int().min(1).max(60)` |
| 7 | `udpTests` | `boolean` | **`true`** | `.catch(true)` — deliberately `true`, not `false` (older files ran them) | `z.boolean()` |
| 8 | `apMapping` | `ApMapping[]` | `[]` | `lenientArray`: entries need both fields as strings | array of strict objects, **replaces the whole list** |
| 9 | `accessPoints` | `AccessPoint[]` | `[]` | `lenientArray`; entry needs `id` (min 1) and finite `x`,`y` | array of strict objects, `.max(100)`, ids unique, **replaces the whole list** |
| 10 | `nextPointNum` | `int` | `1` | `z.int().catch(1)` — integer, sign unrestricted, so a file may hold `0`/negative | not patchable (set by `addPoint`) |
| 11 | `dimensions` | `{width:number,height:number}` | `{width:100,height:100}` | `z.object(…).catch(() => ({width:100,height:100}))` — the **whole object** falls back, and negative/zero values are accepted on read | `{width: positive, height: positive}` |
| 12 | `radiusDivider` | `number \| null` | `null` | `finite.nullable().catch(null)` — `0` and negatives accepted on read | `finite.positive().nullable()` |
| 13 | `maxOpacity` | `number` | `0.7` | `.catch(0.7)` (out-of-range accepted on read) | `min(0).max(1)` |
| 14 | `minOpacity` | `number` | `0.2` | `.catch(0.2)` | `min(0).max(1)` |
| 15 | `blur` | `number` | `0.99` | `.catch(0.99)` | `min(0)` |
| 16 | `showPointValues` | `boolean` | `false` | `.catch(false)` | `z.boolean()` |
| 17 | `pointValueScale` | `int` | `75` | `z.int().min(40).max(160).catch(75)` | `z.int().min(40).max(160)` |
| 18 | `pointValueOpacity` | `number` | `0.5` | `finite.min(0).max(1).catch(0.5)` | `min(0).max(1)` |
| 19 | `pointValueColor` | `string` | `"#14181f"` | `hexColour.catch("#14181f")`, `hexColour = /^#[0-9a-fA-F]{6}$/` | same regex |
| 20 | `gradient` | `Gradient` = `Record<number,string>` | current default gradient (§3.1) | `gradientLenient` (§1.5 D) | at least one stop, each valid |
| 21 | `heatmapRanges` | `HeatmapRanges` (partial map) | `{}` | `normalizeHeatmapRanges` (§1.5 E) | record of known keys; value `null` deletes |
| 22 | `iperfCommands` | `IperfCommands` (4 arrays) | `defaultIperfCommands` | per-key migration (§1.5 F) | `.partial()` strict object, each array validated by `iperfArgsProblem` |
| 23 | `meta` | `SurveyFileMeta` | absent (`undefined`) | `surveyFileMetaSchema.optional().catch(undefined)` | not patchable (stamped on save) |

Notes on the table:

* `finite` is `z.number()` (`schema.ts:78`); Zod 4 rejects `NaN` and `±Infinity`. So a JSON
  `NaN`/`1e999` is invalid and falls back.
* **SUBTLE**: `udpTests`'s read default is `true` while a **new** survey starts with
  `udpTests: false` (`survey-defaults.ts:111`). A file that has the key keeps its value; a
  file without it means "older file, it ran UDP" → `true`.
* **SUBTLE**: `testDuration`, `dimensions`, `radiusDivider`, the opacities and `blur` are
  *only loosely* validated on read (any finite number; `dimensions` any finite pair). The
  strict rules apply only to `PATCH /api/settings`. A reader must therefore cope with
  `testDuration: 0`, `radiusDivider: 0`, `dimensions: {width: -5, …}`.
* **SUBTLE**: `meta` is all-or-nothing. `surveyFileMetaSchema` requires `schemaVersion`,
  `appVersion`, `platform`, `osName`, `savedAt`. If any of those is missing, the whole
  `meta` object is dropped by `.catch(undefined)` — which makes `schemaVersion` read as `0`
  and therefore **re-runs** the zeros→null migration (§1.5 C).
* `dimensions` is written as a two-key object `{width, height}` in that order.

### 1.4 `meta` (`schema.ts:448-457`, `survey-store.ts:160-169`)

Stamped on **every** save by `mutate()`:

```ts
const meta = {
  schemaVersion: SURVEY_SCHEMA_VERSION,   // 2
  appVersion: APP_VERSION,                // package.json version, "0.10.0"
  platform: os.platform(),                // "darwin" | "win32" | "linux"
  osName: describeOS(),
  savedAt: new Date().toISOString(),
  ...(created?.speedSettingsFrom ? { speedSettingsFrom: created.speedSettingsFrom } : {}),
};
```

| Field | Type | Rule |
|---|---|---|
| `schemaVersion` | `number` | written = `SURVEY_SCHEMA_VERSION` = **2** (`schema.ts:510`) |
| `appVersion` | `string` | app `package.json` `version` (`app-info.ts:16`) |
| `platform` | `string` | `os.platform()` — `darwin`/`win32`/`linux` |
| `osName` | `string` | `describeOS()` (`app-info.ts:70-107`): macOS → `macOS <Name> (<major>)`; win32 → `os.version()`; else `` `${platform} ${os.release()}` `` |
| `savedAt` | `string` | ISO-8601 from `new Date().toISOString()` |
| `speedSettingsFrom` | `string?` | **only on the save that created the survey**, and only when the copied speed settings differ from the defaults; = the source survey's `floorplanImageName`. Absent on every later save (`survey-store.ts:166-168,190-200`; asserted by `__tests__/survey-store.test.ts:211,235,238,245,262,271`) |

**SURVEY_SCHEMA_VERSION = 2** ("after 0.8: a speed test that did not run is `null`, not
zeros", `schema.ts:505-510`).

A save re-parses the document **with the new meta already applied**
(`survey-store.ts:170-178`) so that old-file migrations do not run on freshly written data:

```ts
const next = parseSurveyFile({ ...changed, meta }, floorPlan, sameFile);
```

Without that, a brand-new point whose TCP test really measured 0 bps would be re-read as
"not measured". A port must reproduce this ordering.

### 1.5 Migrations, in exact order

`parseSurveyFile` (`schema.ts:541-558`) is the single load path:

```ts
const survey = migrateMeasurementMode(
  migrateUnmeasuredTests(surveyFileSchema.parse(raw)),
);
const name = survey.floorplanImageName && sameFile(survey.floorplanImageName, floorPlan)
  ? survey.floorplanImageName
  : floorPlan;
return { ...survey, floorplanImageName: name, floorplanImagePath: mediaUrlFor(name) };
```

So: (1) lenient parse, incl. `iperfResults`→`iperfData`, labels, gradient, ranges, iperf
commands — then (2) zeros→null, then (3) `measureSpeed`, then (4) floor-plan name + URL.

**A. `iperfResults` → `iperfData`** (`schema.ts:204-209`, per point, pre-0.4 files):

```ts
if (!isRecord(value) || value.iperfResults === undefined) return value;
const { iperfResults, ...rest } = value;
return { ...rest, iperfData: iperfResults };
```

`iperfResults` is the old key. **SUBTLE**: if a point has *both* keys, `iperfResults` wins
(the spread puts `iperfData: iperfResults` last). An explicit `iperfResults: null` is *not*
`undefined`, so it also becomes `iperfData: null` → then the field fallback of §2.1 applies.

**B. `measureSpeed`** (`measurement-mode.ts:16-50`):

```ts
isLegacySignalOnlyServer(address) = typeof address !== "string"
  || ["", "localhost"].includes(address.trim().toLowerCase())

measuresSpeed(settings) = typeof settings.measureSpeed === "boolean"
  ? settings.measureSpeed
  : !isLegacySignalOnlyServer(settings.iperfServerAdrs)

migrateMeasurementMode(loaded) = typeof loaded.measureSpeed === "boolean"
  ? loaded
  : { ...loaded, measureSpeed: measuresSpeed(loaded) }
```

So: explicit boolean wins; otherwise empty/`localhost` address (case-insensitive, trimmed)
or a non-string address ⇒ `measureSpeed: false` (signal only); any other address ⇒ `true`.
After parsing, `measureSpeed` is **always** a boolean (`SurveyDocument`,
`schema.ts:500-503`).

**C. "not measured" zeros → `null`** (`schema.ts:518-533`, `savedAsZeros` 122-132):

Applied **only when** `(survey.meta?.schemaVersion ?? 0) < 2`. For each point, for each of
`["tcpDownload","tcpUpload","udpDownload","udpUpload"]` (that order):

```ts
if (test && savedAsZeros(test)) iperfData[key] = null;

savedAsZeros(t) = t.bitsPerSecond === 0
  && nothing(t.retransmits) && nothing(t.jitterMs)
  && nothing(t.lostPackets) && nothing(t.packetsReceived)
  // nothing(v) = v === 0 || v === null || v === undefined
```

`signalStrength` is deliberately ignored (0.3 stored the Wi-Fi signal there even for tests
that did not run). A test with **any** other value is kept; in a file at schema ≥ 2 nothing
is touched, so a real `0` Mbps stays `0` and running the migration twice changes nothing.
The migration returns a new object (`{...survey, surveyPoints: …}`) and does not mutate.

**D. `gradient`** (`schema.ts:435-446`):

1. not a record → current default.
2. keep only entries passing `isGradientStop` (`schema.ts:399-409`): key trimmed is
   non-empty **and** `Number.isFinite(Number(key))` **and** `0 ≤ stop ≤ 1` **and** colour is
   a non-empty string. (The value may be any non-empty string — CSS colours are not
   validated.)
3. no stops left → current default.
4. if the remaining stops equal one of the two **previous default gradients** (compared
   ignoring whitespace inside colours, sorted by stop — `gradientKey`,
   `survey-defaults.ts:64-76`) → current default. Otherwise the file's own gradient is kept.

**E. `heatmapRanges`** (`schema.ts:379-389`): non-record → `{}`. For each key of
`HEATMAP_KEYS` in order, keep it only if `heatmapScaleSchema` accepts the value
(`{min:number, max:number, enabled:boolean}`) **and** `isValidHeatmapRange(value, property)`
passes (§6.9). Everything else (unknown keys, other `HeatmapKey`s such as
`tcpUpload-retransmits`, invalid bounds) is **dropped**. So a saved scale only survives for
one of the 13 drawable maps.

**F. `iperfCommands`** (`schema.ts:323-346`). For each of the four test keys, in the shape
order `tcpDownload, tcpUpload, udpDownload, udpUpload`:

* value is a **string** (a pre-0.8 command template) → `migrateIperfTemplate` (§5.5); if it
  yields args use them, otherwise log a warning and use the default array:
  ```
  The ${key} iperf3 command "${v}" can't be used any more because ${migrated.reason}; using the default options instead. Set extra options under Settings > Advanced.
  ```
* otherwise validate with `iperfExtraArgs` (string array + `iperfArgsProblem`); invalid or
  missing → `[...defaultIperfCommands[key]]`.
* a non-record `iperfCommands` (string/array/number) → all four defaults.

**G. Labels**: stored `label` cleaned by `cleanPointLabel` (§4.1); empty or non-string ⇒
absent.

**H. Floor-plan name / URL**: keep the stored spelling only if it sanitizes to the same file
name as the requested floor plan; else use the requested name. (`parseSurveyFile` takes the
comparator as a parameter; its own default is plain string equality, but the only load path —
`survey-store.read` — passes `sanitizeFilename(a) === sanitizeFilename(b)`, so the sanitized
comparison is the behaviour that matters.) `floorplanImagePath` is always rebuilt:

```ts
mediaUrlFor(name) = `/api/media/${encodeURIComponent(name)}`   // media-url.ts:2-4
```

### 1.6 Full example (shape, not values)

```json
{
  "surveyPoints": [ { … } ],
  "floorplanImageName": "Demo flat.png",
  "floorplanImagePath": "/api/media/Demo%20flat.png",
  "measureSpeed": false,
  "iperfServerAdrs": "",
  "testDuration": 5,
  "udpTests": false,
  "apMapping": [],
  "accessPoints": [],
  "nextPointNum": 19,
  "dimensions": { "width": 1024, "height": 763 },
  "radiusDivider": null,
  "maxOpacity": 0.7,
  "minOpacity": 0.2,
  "blur": 0.99,
  "showPointValues": false,
  "pointValueScale": 75,
  "pointValueOpacity": 0.5,
  "pointValueColor": "#14181f",
  "gradient": { "0": "rgba(255, 0, 0, 0.6)", "1": "rgba(0, 255, 0, 0.6)", "0.37": "…" },
  "heatmapRanges": {},
  "iperfCommands": { "tcpDownload": [], "tcpUpload": [], "udpDownload": ["-b","100M"], "udpUpload": ["-b","100M"] },
  "meta": {
    "schemaVersion": 2,
    "appVersion": "0.10.0",
    "platform": "win32",
    "osName": "Windows 11 Enterprise",
    "savedAt": "2026-11-22T12:00:00.000Z"
  }
}
```

(The bundled demo, `assets/surveys/Demo_flat.png.json`, lacks `accessPoints`,
`showPointValues`, `pointValueScale`, `pointValueOpacity`, `pointValueColor` and `meta`, and
orders `apMapping` before `testDuration` — an older writer, still valid input.)

---

## 2. JSON shapes of the records

### 2.1 `SurveyPoint` (`schema.ts:189-220`)

Key order on write: `x, y, id, wifiData, iperfData, timestamp, isEnabled, label?`.

| Field | Type | Rule |
|---|---|---|
| `x` | `number` | required, finite (negative allowed; no bounds on read or in the point patch) |
| `y` | `number` | same |
| `id` | `string` | required, `min(1)`; **no max**, no pattern. `Point_N` by convention only |
| `wifiData` | `WifiResults` | object required; on read `.catch(emptyWifiResults)` — an unusable value becomes the empty reading (§3.4) |
| `iperfData` | `IperfResults` | object required; on read `.catch(() => iperfResultsSchema.parse({}))` → **all four `null`** |
| `timestamp` | `number` | required; `.catch(0)` → epoch ms. `0` means "unknown" and renders as 1970-01-01 |
| `isEnabled` | `boolean` | required; `.catch(true)` — **missing means enabled** |
| `label` | `string?` | optional; cleaned by `cleanPointLabel` → absent when empty |

A stored point without a usable `x`, `y` or `id` is **dropped** (not repaired) by
`lenientArray`; a bad `label` never drops the point (`__tests__/schema.test.ts:607-612`).

Strict point bodies (`schema.ts:189-198,622-640`):

* `addPointSchema` = strict object of `{x, y, wifiData, iperfData, timestamp, isEnabled,
  label?}` **plus** `id?: string` — all of the former are **required**; unknown keys are
  refused. `wifiData: {}` is legal (all-zero reading); `iperfData: {}` parses to four
  `null`s.
* `pointPatchSchema` = strict object of the same fields, `.partial()` — the **id cannot
  change**; `label: ""` removes the name (because the re-parse cleans `""` to absent).
* `deletePointsSchema` = strict `{ids: string[]}`; unknown ids are ignored.
* `label` in a request: `z.string().trim().max(60, "a label is at most 60 characters")`
  (strict: over-long is an **error**, unlike the stored read which cuts).

### 2.2 `WifiResults` (`schema.ts:135-169`)

Key order on write: `ssid, bssid, rssi, noise?, signalStrength, channel, security, txRate,
phyMode, channelWidth, band, currentSSID, strongestSSID`.

| Field | Type | Fallback on read | Meaning |
|---|---|---|---|
| `ssid` | `string` | `""` | network name |
| `bssid` | `string` | `""` | AP MAC, always 12 lowercase hex chars, no punctuation. Every backend normalises at the point it reads the system (`wifiScanner-*.ts`); HarmonyOS returns `"7c:35:4a:fb:eb:b4"`, so `WifiScanner` normalises too |
| `rssi` | `number` | `0` | dBm; `0` means "no reading" |
| `noise` | `number?`/`null?` | `undefined` | dBm noise floor; **only some platforms report it**. Missing ⇒ key absent from the file. `null` is also legal |
| `signalStrength` | `number` | `0` | **percent**, 0–100 |
| `channel` | `number` | `0` | `0` = unknown |
| `security` | `string` | `""` | e.g. `"WPA3 Personal"` |
| `txRate` | `number` | `0` | Mbps, `0` = unknown |
| `phyMode` | `string` | `""` | e.g. `"11ax"` |
| `channelWidth` | `number` | `0` | MHz, `0` = unknown |
| `band` | `number` | `0` | GHz: `2.4` or `5` (`channelToBand`: `channel <= 14 ? 2.4 : 5`, `utils.ts:337-339`) |
| `currentSSID` | `boolean` | `false` | is this the SSID in use |
| `strongestSSID` | `WifiResults \| null` | `null` | recursive; self-referential schema, never stored as anything but `null` by the app's own writers |

`emptyWifiResults()` (§3.4) has **no `noise` key at all**, which is why a fallback reading
writes without `noise` (confirmed by `__tests__/schema.test.ts:153`:
`expect(p1.wifiData.noise).toBeUndefined()`).

### 2.3 `IperfResults` and `IperfTestProperty` (`schema.ts:86-112`)

```ts
IperfResults = { tcpDownload, tcpUpload, udpDownload, udpUpload }  // each IperfTestProperty | null
```

Key order on write: `tcpDownload, tcpUpload, udpDownload, udpUpload`. `null` = the test did
not run. **A measured `0` is not `null`** — this distinction is the whole point of schema
version 2.

`IperfTestProperty` (`schema.ts:86-94`), key order `bitsPerSecond, retransmits, jitterMs,
lostPackets, packetsReceived, signalStrength`:

| Field | Type | Read fallback | Meaning |
|---|---|---|---|
| `bitsPerSecond` | `number` | — (required; without it the test becomes `null`) | bits/s; **`0` is a real result** |
| `retransmits` | `number?` | `undefined` (absent) | TCP retransmits; from the app's own runs always `0` |
| `jitterMs` | `number \| null` | `null` | UDP only; `null` for TCP or unknown |
| `lostPackets` | `number \| null` | `null` | UDP only |
| `packetsReceived` | `number \| null` | `null` | UDP only (`packets` in iperf3 JSON) |
| `signalStrength` | `number` | `0` | Wi-Fi percent copied into the test; unused by heat maps |

`iperfTestOrNull = iperfTestPropertySchema.nullable().catch(null)`: a test that is missing,
`null`, or unusable (e.g. `bitsPerSecond: "fast"`) becomes `null`. After parsing, all four
keys exist (`iperfResultsSchema.parse({})` gives all `null`).

### 2.4 `AccessPoint` and `apMapping`

`AccessPoint` (`schema.ts:230-266`, marker on the plan, **never feeds a heat map**), key
order on write: `id, x, y, name, note?`.

| Field | Type | L (stored) | S (request) |
|---|---|---|---|
| `id` | `string` | `min(1)`, no max | `.trim().min(1).max(40)` |
| `x`, `y` | `number` | finite | finite (no bounds) — but `newAccessPoint` rounds to integers |
| `name` | `string` | trim + `slice(0, 60)`, `.catch("")` | `.trim().max(60)` — error `a name is at most 60 characters` |
| `note` | `string?` | `cleanAccessPointNote`: trim, cut to 500, trim again; empty ⇒ absent | `.trim().max(500)` — error `a note is at most 500 characters` |

`apMapping` (`schema.ts:291-294`) — AP **names** keyed by BSSID, key order `apName,
macAddress`:

```ts
{ apName: string, macAddress: string }
```

Both are plain `z.string()`; **no** trim, no MAC validation, no uniqueness, **no length
limit**. Entries missing either field are dropped on read. The list replaces the whole
`apMapping` on patch (`z.array(z.strictObject(apMappingSchema.shape))`, `schema.ts:570`).

Match rules (`apName.ts`):

* `normalizeMacAddress(s) = s.replace(/[:-]/g, "").toLowerCase()` (`utils.ts:183-185`).
* A pattern is either a full MAC or a prefix ending in `*`; `isApPrefix` tests
  `/^[0-9a-f]{1,11}\*$/` on the **normalized** pattern (`apName.ts:19-20`).
* `isValidApPattern = isValidMacAddress(trim) || isApPrefix` — i.e. 12 hex digits, or 1–11
  hex digits then `*`. `isValidMacAddress` rejects `000000000000` (`utils.ts:192-199`).
* `formatApPattern`: full MAC → `formatMacAddress` (pairs joined by `-`, uppercased, e.g.
  `9E-05-D6-96-E8-30`, `utils.ts:171-176`); prefix → pairs of the hex part uppercased,
  `*` appended, `-`-joined, e.g. `9E-05-D6-96-E8-*`.
* `apNameFor(bssid, apMapping)` (`apName.ts:42-64`): `undefined` if no bssid or empty list;
  an **exact** normalized match returns immediately (first wins); otherwise the **longest**
  matching prefix wins; ties keep the first-seen longer-than-current rule, i.e. strictly
  `>` so the first of equal length wins.
* `apKeyFor = apNameFor(...) ?? normalizeMacAddress(bssid)` (or `""`).
* `AP_HUES = [150, 205, 32, 270, 345, 180, 55, 230]` (`apName.ts:67`); `apHues()` assigns
  `AP_HUES[i % 8]` to the **sorted, de-duplicated** keys so colours are stable.

### 2.5 `Gradient`, `HeatmapKey`, `HeatmapScale`, `HeatmapRanges` (`types.ts:69-93`)

```ts
Gradient       = Record<number, string>          // stop 0..1 → CSS colour
HeatmapRange   = { min: number; max: number }
HeatmapProperty = keyof IperfTestProperty | "snr"
HeatmapKey     = "signalStrength" | "snr" | `${keyof IperfResults}-${keyof IperfTestProperty}`
HeatmapScale   = { min, max, enabled: boolean }
HeatmapRanges  = Partial<Record<HeatmapKey, HeatmapScale>>
```

`HeatmapKey` as a **type** is broader than the 13 keys the app can draw (`HEATMAP_KEYS`,
§6.1) — e.g. `tcpUpload-retransmits` is a legal `HeatmapKey` but never in `HEATMAP_KEYS`, so
a saved scale for it is dropped on load (§1.5 E).

`HeatmapSettings = SurveyDocument & { sudoerPassword: string }` (`types.ts:93`) — the
password lives in browser memory only and is in **no** schema; a port must keep it out of the
file.

---

## 3. Every default value

### 3.1 `defaultGradient()` (`survey-defaults.ts:27-34`) — quote exactly, comments included

```ts
export const defaultGradient = (): Gradient => ({
  0: "rgba(255, 0, 0, 0.6)",      // 0%, -100 dBm: poor
  0.37: "rgba(255, 0, 0, 0.6)",   // 37%, -78 dBm
  0.4: "rgba(255, 255, 0, 0.6)",  // 40%, -76 dBm: usable from here
  0.52: "rgba(255, 255, 0, 0.6)", // 52%, -69 dBm
  0.55: "rgba(0, 255, 0, 0.6)",   // 55%, -67 dBm: good from here
  1.0: "rgba(0, 255, 0, 0.6)",    // 100%, -40 dBm
});
```

The rationale in the source comment (`survey-defaults.ts:10-26`), which the port should keep
as a comment: percent is linear from `-100 dBm` (0%) to `-40 dBm` (100%); green from
`-67 dBm` (55%) = usual minimum for reliable voice/video and Apple's roam threshold; red
below `-76 dBm` (40%) = WiFi Explorer's default red; each colour holds across its band and
blends over 3% (~2 dB) just below the threshold so edges read as contour lines.

**Note `1.0` vs `1`**: in JS these are the same object key `"1"`, and it serialises first
because it is an array-index-like key (§1.2).

### 3.2 Previous default gradients (`survey-defaults.ts:41-61`)

Compared by `gradientKey` = stops sorted by position, colour with **all whitespace removed**,
rendered `${stop} ${colour}`, joined with `;` (`survey-defaults.ts:64-70`). Matching one of
these on load replaces it with the current default (§1.5 D).

```ts
// October 2025 to 0.9.x: red, yellow, blue, cyan, green; green from 75%
{ 0:"rgba(255, 0, 0, 0.6)", 0.45:"rgba(255, 255, 0, 0.6)", 0.5:"rgba(0, 0, 255, 0.6)",
  0.6:"rgba(0, 255, 255, 0.6)", 0.75:"rgba(0, 255, 0, 0.6)", 0.9:"rgba(0, 255, 0, 0.6)",
  1.0:"rgba(0, 255, 0, 0.6)" }
// June to October 2025 (0.3.x)
{ 0:"rgba(255, 0, 0, 0.6)", 0.35:"rgba(255, 255, 0, 0.6)", 0.4:"rgba(0, 0, 255, 0.6)",
  0.6:"rgba(0, 255, 255, 0.6)", 0.9:"rgba(0, 255, 0, 0.6)", 1.0:"rgba(0, 255, 0, 0.6)" }
```

### 3.3 Reading-label (`pointValue*`) defaults (`survey-defaults.ts:79-83`)

| Constant | Value | Meaning |
|---|---|---|
| `defaultPointValueScale` | `75` | label size as a **percentage of the map's caption font**; allowed 40–160 |
| `defaultPointValueOpacity` | `0.5` | opacity of each label's background; 0–1 |
| `defaultPointValueColor` | `"#14181f"` | label text colour, hex `#RRGGBB` |

### 3.4 `emptyWifiResults()` (`survey-defaults.ts:85-98`) — note the missing `noise`

```ts
{ ssid:"", bssid:"", rssi:0, signalStrength:0, channel:0, band:0,
  channelWidth:0, txRate:0, phyMode:"", security:"", currentSSID:false,
  strongestSSID:null }
```

`utils.getDefaultWifiResults()` (`utils.ts:149-164`) is the same **plus** nothing extra —
also without `noise`. Do not add `noise: null` to either: that would change written files.

### 3.5 `defaultSurvey(floorPlan)` (`survey-defaults.ts:101-126`)

```
surveyPoints: [], floorplanImageName: floorPlan,
floorplanImagePath: floorPlan ? mediaUrlFor(floorPlan) : "",
measureSpeed: false,          // new surveys measure signal only
iperfServerAdrs: "",
apMapping: [], accessPoints: [],
testDuration: 5,
udpTests: false,              // TCP only: half the time per spot
nextPointNum: 1,
dimensions: { width: 100, height: 100 },
radiusDivider: null,          // null = calculated
maxOpacity: 0.7, minOpacity: 0.2, blur: 0.99,
showPointValues: false,
pointValueScale: 75, pointValueOpacity: 0.5, pointValueColor: "#14181f",
gradient: defaultGradient(),
heatmapRanges: {},
iperfCommands: { ...defaultIperfCommands }
```

**No `meta`** — it is added by the first save. `dimensions` starts at 100×100 and is
replaced with the real image size by the UI once the image loads.

### 3.6 iperf defaults (`iperfUtils.ts:28-33`)

```ts
defaultIperfCommands = {
  tcpDownload: [],
  tcpUpload: [],
  udpDownload: ["-b", "100M"],
  udpUpload: ["-b", "100M"],
}
```

Order of the four keys everywhere: `tcpDownload, tcpUpload, udpDownload, udpUpload`
(`IPERF_TESTS`, `iperfUtils.ts:20-25`; also `schema.ts:107-112`).

`getDefaultIperfResults()` (`utils.ts:342-349`) = all four `null`.
`iperfTestResult(bps, values)` (`utils.ts:352-365`) = `{bitsPerSecond, retransmits: 0,
jitterMs: null, lostPackets: null, packetsReceived: null, signalStrength: 0, ...values}`.

### 3.7 Other constant tables

| Constant | Value | Source |
|---|---|---|
| `DEFAULT_IPERF_PORT` | `5201` | `measurement-mode.ts:13` |
| `POINT_LABEL_MAX` | `60` | `point-label.ts:9` |
| `ACCESS_POINT_NAME_MAX` | `60` | `access-points.ts:10` |
| `ACCESS_POINT_NOTE_MAX` | `500` | `access-points.ts:12` |
| `ACCESS_POINTS_MAX` | `100` | `access-points.ts:14` |
| access-point id max (requests only) | `40` | `schema.ts:231` |
| `SURVEY_SCHEMA_VERSION` | `2` | `schema.ts:510` |
| `IDW_POWER` | `3` | `heatmap-grid.ts:36` |
| `SNR_RANGE` | `{min: 0, max: 50}` dB | `heatmap-scale.ts:19` |
| `MEASUREMENT_TIMEOUT_MS` | `600000` (10 min) | `measurement-job.ts:35` |
| `CANCEL_GRACE_MS` | `5000` | `measurement-job.ts:37` |
| `KEEP_FINISHED` | `20` finished jobs | `measurement-job.ts:39` |

---

## 4. Settings patch / add / update / delete as pure functions

`survey-ops.ts` holds the operations; the server applies them under the file lock and the
browser applies the **same** function to its copy before the server answers
(`survey-ops.ts:1-6`). A port should mirror that: one implementation, used by both sides.

### 4.1 Limits and cleaners

```ts
// point-label.ts:9-20
POINT_LABEL_MAX = 60
cleanPointLabel(v) = { const l = v.trim().slice(0, POINT_LABEL_MAX).trim();
                       return l === "" ? undefined : l; }
pointName(point)   = point.label?.trim() || point.id      // label, else id

// access-points.ts:10-25
ACCESS_POINT_NAME_MAX = 60, ACCESS_POINT_NOTE_MAX = 500, ACCESS_POINTS_MAX = 100
cleanAccessPointNote(v) = { const n = v.trim().slice(0, 500).trim();
                            return n === "" ? undefined : n; }
accessPointName(ap)     = ap.name.trim() || "Access point"
```

Note the **double trim** (`trim`, `slice`, `trim`) — slicing can leave a trailing space
that the second trim removes. `newAccessPoint(existing, x, y)` (`access-points.ts:31-45`):

```ts
used = set(existing.map(ap => ap.id)); n = 1;
while (used.has(`AP_${n}`)) n++;
{ id: `AP_${n}`, x: Math.round(x), y: Math.round(y),
  name: existing.length === 0 ? "Access point" : `Access point ${n}` }
```

So coordinates snap to integers and the id counter restarts at 1 (ids are reused after a
delete if the gap is filled).

### 4.2 `applySettingsPatch(survey, patch)` (`survey-ops.ts:98-124`)

```ts
const { heatmapRanges, iperfCommands, ...plain } = patch;
const next = { ...survey };
for (const [key, value] of Object.entries(plain))
  if (value !== undefined) next[key] = value;
if (iperfCommands) {
  next.iperfCommands = { ...survey.iperfCommands };
  for (const [key, command] of Object.entries(iperfCommands))
    if (command !== undefined) next.iperfCommands[key] = command;
}
if (heatmapRanges) {
  const ranges = { ...survey.heatmapRanges };
  for (const [key, scale] of Object.entries(heatmapRanges)) {
    if (scale === null) delete ranges[key];
    else if (scale) ranges[key] = scale;
  }
  next.heatmapRanges = ranges;
}
return next;
```

Rules a port must keep:

* Only keys **present and not `undefined`** are applied — a PATCH is a sparse merge, never a
  replace, for scalar settings.
* `apMapping` and `accessPoints` are **whole-list replacements** when present.
* `iperfCommands` and `heatmapRanges` are **per-key merges**.
  `heatmapRanges: { key: null }` **deletes** that map's saved scale; maps not named are
  kept.
* Because `settingsPatchSchema` is `.partial()` of a strict object, `{}` is a valid patch
  and a PATCH with `{}` **creates** the survey if it does not exist (`fileHandler.ts:67`).
  Unknown keys are refused (400) and nothing is written.
* The 18 patchable keys (`SETTINGS_PATCH_KEYS`, `survey-ops.ts:17-36`):
  `measureSpeed, iperfServerAdrs, testDuration, udpTests, apMapping, accessPoints,
  dimensions, radiusDivider, maxOpacity, minOpacity, blur, showPointValues, pointValueScale,
  pointValueOpacity, pointValueColor, gradient, heatmapRanges, iperfCommands`.
  **Never patchable**: `surveyPoints`, `floorplanImageName`, `floorplanImagePath`,
  `nextPointNum`, `meta`.

### 4.3 `addPoint(survey, point)` (`survey-ops.ts:130-146`)

```ts
const used = new Set(survey.surveyPoints.map(p => p.id));
let num = Math.max(1, survey.nextPointNum);
let id = point.id && !used.has(point.id) ? point.id : "";
if (!id) {
  while (used.has(`Point_${num}`)) num++;
  id = `Point_${num}`;
}
return { ...survey, nextPointNum: num + 1,
         surveyPoints: [...survey.surveyPoints, { ...point, id }] };
```

id assignment rules:

1. A caller-supplied id is kept only if it is non-empty **and** not already used.
2. Otherwise the next free `Point_<n>` starting from `max(1, nextPointNum)` **and stepping
   over already-used names**, so ids stay unique and monotonic.
3. `nextPointNum` becomes `num + 1` **even when an explicit id was used** (and even when
   `num` was raised to skip collisions). Deleting points never lowers it.
4. The new point always gets the computed `id`, overriding `point.id`.
5. The point is appended at the **end** of `surveyPoints` (order matters for the last-element
   read in `measurement-job.ts:329`).
6. `point` itself is not validated here — assume it already passed `addPointSchema`
   (`x, y, wifiData, iperfData, timestamp, isEnabled` required; `label?`, `id?`).

### 4.4 `updatePoint(survey, id, patch)` (`survey-ops.ts:149-161`)

```ts
if (!survey.surveyPoints.some(p => p.id === id)) return null;   // unknown id ⇒ null, no change
{ ...survey, surveyPoints: survey.surveyPoints.map(p =>
    p.id === id ? { ...p, ...patch, id } : p) }
```

* Returns `null` for an unknown id — the caller answers 404; nothing changes.
* Shallow merge; the `id` is re-applied last so a patch can never rename the point.
* `label: ""` in a patch clears the name only because the **save** re-parses and
  `cleanPointLabel("")` drops the key. In-memory it is briefly `""`.

### 4.5 `deletePoints(survey, ids)` (`survey-ops.ts:164-173`)

```ts
const gone = new Set(ids);
{ ...survey, surveyPoints: survey.surveyPoints.filter(p => !gone.has(p.id)) }
```

Unknown ids ignored; never touches `nextPointNum`; never re-numbers surviving points.

### 4.6 Copy settings between surveys (`survey-ops.ts:42-95`)

```ts
COPY_PARTS = {
  speed: ["measureSpeed","iperfServerAdrs","testDuration","udpTests","iperfCommands"],
  apNames: ["apMapping"],
  heatmapLook: ["radiusDivider","maxOpacity","minOpacity","blur","showPointValues",
                "pointValueScale","pointValueOpacity","pointValueColor","gradient",
                "heatmapRanges"],
}
COPY_PART_NAMES = ["speed","apNames","heatmapLook"]      // Object.keys order above
```

`copySettings(target, source, parts)` assigns `structuredClone(source[key])` per key
(deep copy — never share arrays/objects with the source). `samePart(a, b, part)` compares
each key with `JSON.stringify(a[key]) === JSON.stringify(b[key])`.

Never copied: points, the floor plan, its `dimensions`, `nextPointNum`, `meta`, the sudo
password. Import of `copySettingsQuerySchema` (`schema.ts:654-677`) splits `parts` on `,`,
trims, drops empties, **de-duplicates preserving first occurrence**, and requires at least
one valid name.

### 4.7 `keepUnchanged(previous, next)` (`survey-ops.ts:188-208`)

Structural-sharing helper: returns `previous` whenever `next` is deep-equal, recursing into
arrays and plain objects (`Object.getPrototypeOf(value) === Object.prototype`), otherwise a
new value reusing equal sub-parts. It is a **UI memo optimisation only** — it must not change
values. A port may implement it or omit it, but must not copy its identity to a place where
the file content depends on it.

---

## 5. Measurement pipeline

### 5.1 Is the survey measuring speed? (`measurement-mode.ts`)

```ts
measuresSpeed(settings) = explicit boolean ?? !isLegacySignalOnlyServer(iperfServerAdrs)
```

`isLegacySignalOnlyServer(a)`: `a` not a string → `true`; else `a.trim().toLowerCase()` is
`""` or `"localhost"` → `true`.

### 5.2 Server address parsing (`measurement-mode.ts:59-152`)

`parseServerAddress(text)` → `{host, port: number|null} | null`:

1. `a = (address ?? "").trim()`; empty → `null`.
2. `parsePort(p)`: `/^\d{1,5}$/` and `1 ≤ n ≤ 65535`, else "invalid".
3. `a` starts with `[`: match `/^\[([^\]]+)\](?::(.*))?$/`; host must be valid IPv6;
   no port part → `{host, port: null}`; port part must parse.
   (`[]` unmatched or bad → `null`.)
4. `colons >= 2`: bare IPv6 only — `isIPv6(a) ? {host: a, port: null} : null`
   (a bare IPv6 address can **not** carry a port).
5. `colons === 1`: `host:port`; host must be a valid host name, IPv4 or IPv6.
6. no colon: host only, `port: null`.

Helpers:

* `isIPv4`: 4 dotted parts, each `/^(0|[1-9]\d{0,2})$/` (no leading zeros) and `≤ 255`.
* `isIPv6`: optional `%zone` (`/^[A-Za-z0-9._-]+$/`, no second `%`), at most one `::`,
  1–4 hex digits per group, an IPv4 tail counts as two groups; with `::` at most 7 groups,
  without exactly 8.
* `isHostName`: optional final dot stripped; non-empty, ≤ 253 chars, not all digits+dots;
  every label `/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/`.
* `isHost = isIPv4 || isHostName || isIPv6`.
* `formatServerAddress({host, port})` = `` `${host.includes(":") ? `[${host}]` : host}:${port ?? 5201}` ``.
* `hasSpeedData(point)` = any of the four `iperfData.*` is truthy (a measured `0 Mbps`
  object **is** truthy, so it counts).

### 5.3 Speed-test planning (`speed-test.ts:44-74`) — exact order and outcomes

`planSpeedTest(settings)` → `{run: boolean, signalOnly: boolean, warning: string}`.
Checks **in this order**, first hit wins:

| # | Condition | Result |
|---|---|---|
| 1 | `!measuresSpeed(settings)` | `{run:false, signalOnly:true, warning:""}` (nothing to warn about) |
| 2 | `!parseServerAddress(iperfServerAdrs)` | skip with `` `${badAddressReason(addr)} The speed test was skipped. Set the server in Settings, or switch to signal only.` `` |
| 3 | `!(testDuration > 0)` | skip with `The speed test duration must be at least 1 second. The speed test was skipped.` |
| 4 | `iperf3 --version` fails | skip with `IPERF3_MISSING` |
| 5 | server does not accept a TCP connection | skip with `` `${reachable.reason} The speed test was skipped.` `` |
| — | otherwise | `{run:true, signalOnly:false, warning:""}` |

A "skip" is `{run:false, signalOnly:false, warning}` — it never stops the signal reading.

Supporting strings (`speed-test.ts:25-26`, `iperf-server-check.ts:34-50`):

```
IPERF3_MISSING = "iperf3 is not installed on this computer, so the speed test was skipped. Install iperf3, or switch to signal only in Settings."

unreachableReason(addr) = `Can't reach the speed test server at ${where}. Check that iperf3 -s is running there and that no firewall blocks the port.`
   // where = formatServerAddress({...parsed, port: parsed.port ?? 5201}), or the raw address if it does not parse

badAddressReason(addr) = addr?.trim()
   ? `"${addr.trim()}" is not a valid speed test server address. Use a host name or IP address, optionally followed by :port.`
   : "No speed test server is set."
```

`iperf3Version()`: mock mode → the mock's version; else run `iperf3 --version`, take
`` stdout.split("\n")[0].trim() || "iperf3" ``; any throw → `null`.
`checkIperfServer(settings)`: real mode opens a TCP socket to `host:port` (default 5201)
with a 2000 ms timeout (`canConnect`); mock mode consults the e2e scenario.

Failure **during** the run (`speed-test.ts:77-88`):

```ts
raw = error.message (or String(error))
stdout = (error as any).stdout if it is a string, else ""
iperfError = /"error"\s*:\s*"([^"]+)"/ first capture in `${stdout}\n${raw}`
detail = (iperfError ?? raw.split("\n")[0]).trim()
`The speed test failed (${detail}). The signal reading was saved without speed.`
```

### 5.4 iperf3 arguments (`iperfUtils.ts`)

The app builds the command itself as an argument array, **never through a shell**
(`iperfUtils.ts:1-15`). Shape:

```
iperf3 -c <server> [-p <port>] -t <duration> [-R] [-u] <extra...> -J
```

```ts
iperfArgs(test, host, port, duration, extra = defaultIperfCommands[test]) = [
  "-c", host,
  ...(port ? ["-p", port] : []),          // port is "" when the address names none
  "-t", String(duration),
  ...(test.endsWith("Download") ? ["-R"] : []),
  ...(test.startsWith("udp") ? ["-u"] : []),
  ...extra,
  "-J",
]
```

* `host` is one argument whatever it contains (no quoting, no shell).
* `port` is a **string**; `""` = omit `-p`. In `runSingleTest` it comes from
  `parseServerAddress(...).port`, and an unparsable address throws
  `` `Invalid speed test server "${server}"` ``.
* Display form (`iperfFixedPart`) `before` = `iperf3 -c <server> -t <duration>` plus
  ` -R` for downloads and ` -u` for UDP; `after` = `-J`.

**Forbidden options** — `iperfArgsProblem(args)` (`iperfUtils.ts:39-113`) returns the first
problem or `null`:

| Check (in order, per argument, after the two array-level checks) | Message |
|---|---|
| `args.length > 40` (checked first of all) | `has too many options` |
| `arg.length > 200` | `has an option that is too long` |
| `/\0\r\n/.test(arg)` | `has a line break in an option` |
| option name is app-managed | `` `sets ${name} (${MANAGED_OPTIONS[name]}), which the app sets itself` `` |

Name extraction: `--long` → `split("=")[0]`; `-x`, `-xvalue` or `-xy` (starts `/^-[A-Za-z]/`)
→ `slice(0, 2)`; anything else (a bare value, `-` alone, `--` alone, a non-dash token) →
`""`, i.e. **not checked**.

`MANAGED_OPTIONS` (`iperfUtils.ts:39-54`) — name → what it would control:

```
-c / --client      → "the server, from Settings"
-p / --port        → "the port, from the server address"
-t / --time        → "the test duration, from Settings"
-J / --json        → "the JSON output the app reads"
-R / --reverse     → "download or upload, by test"
-u / --udp         → "TCP or UDP, by test"
-s / --server      → "server mode"
```

Options-as-text helpers (used by the Settings field):

* `splitArgs(text)` → `string[] | null`: whitespace separates; `"` and `'` group and are
  removed; no other shell rules, no expansion; an unclosed quote returns `null`. An
  empty-quoted argument (`""`) **is** an argument (empty string).
* `formatArgs(args)` → each argument unchanged unless it is `""` or contains
  whitespace/quote, in which case it is wrapped in `"` — or in `'` when the value itself
  contains a `"`. Joined with single spaces.

### 5.5 Migrating a pre-0.8 command template (`iperfUtils.ts:177-226`)

`migrateIperfTemplate(template)` → `{args}` or `{args: null, reason}`.

1. `text = template.trim()`.
2. Remove the placeholders `{server}`, `{port}`, `{duration}`; if what is left matches
   `SHELL_SYNTAX = /[|&;<>()$`\\*?[\]{}~!#\n]/` **or** the original text contains `"`/`'` →
   `{args: null, reason: "it contains shell syntax"}`.
3. `tokens = text.split(/\s+/)`; shift the program; it must match
   `/(^|[/\\])iperf3(\.exe)?$/i` else
   `{args: null, reason: `it runs "${program}", not iperf3`}`.
4. Tokens must include `{server}` else `{args: null, reason: "it has no {server}"}`.
5. Walk the remaining tokens:
   * a bare placeholder token is dropped;
   * `-c/--client`, `-p/--port`, `-t/--time` **must** be followed by exactly their
     placeholder (`{server}`/`{port}`/`{duration}`) — they and the placeholder are dropped;
     otherwise `{args: null, reason: `it sets ${t} ${next ?? ""}`.trim() + " itself"}` (e.g.
     `it sets -p 5201 itself`);
   * `-J`, `--json`, `-R`, `--reverse`, `-u`, `--udp` are dropped;
   * everything else is kept verbatim.
6. `iperfArgsProblem(kept)` → if a problem, `{args: null, reason: `it ${problem}`}`.
7. Otherwise `{args: kept}`.

### 5.6 The job state machine (`measurement-job.ts`)

States (`types.ts:158-159`): `"running" | "saving" | "done" | "error" | "cancelled"`.
`isFinished = done | error | cancelled`. One job at a time; the hub lives on `globalThis`.

```
start ──▶ running ──▶ saving ──▶ done            (point written)
              │           │
              ├──────────▶ error                 (no point)
              └──────────▶ cancelled              (no point; only from running)
```

Facts a port must keep:

* **Start** (`startMeasurement`, 175-223): if the previous job is `cancelled` and not yet
  settled, wait up to `CANCEL_GRACE_MS = 5000` for it; then if a job is still busy →
  `{ok:false, running}`. Otherwise a new job `id = nanoid(10)` (10 URL-safe chars),
  `startedAt` ISO, `state: "running"`, its own `AbortController`, and the first event is
  published immediately:
  `{type:"update", header:"Starting", status:""}`.
  Finished jobs are pruned to the newest 20.
* **Cancel** (`stopMeasurement`, 230-238): only while `state === "running"` (not while
  saving); aborts the controller (`new Error("cancelled")`), then
  `finish(job, "cancelled", {error: "Measurement cancelled"})`.
* **Timeout**: a timer of 10 minutes aborts with `new Error("timeout")`; the job then ends
  with `error: "The measurement did not finish in time."`.
* **Terminal events** (`finish`, 242-270) — headers and statuses verbatim:

| Final state | `header` | `status` |
|---|---|---|
| `done` without warning | `Measurement complete` | the last progress `status` (`job.progress?.status ?? ""`) |
| `done` with `warning` | `Saved without speed` | same, plus `warning` |
| `cancelled` | `Cancelled` | `details.error ?? "The measurement failed."` |
| `error` | `Error` | `details.error ?? "The measurement failed."` |

  The event is `{type:"done", header, status, fields?, warning?, pointId?}`; `finish` is a
  no-op if the job is already finished (a cancel racing the end wins).
* **Failure strings** in `run` (272-343):
  `The measurement did not finish in time.`,
  `The measurement returned no data.`,
  `` `The measurement could not be saved: ${err}` ``,
  and the runner's own `status` string when `result.status` is non-empty.
* **Saving the point** (316-335). State becomes `"saving"` first, then:
  ```ts
  await store.mutate(job.survey, survey => {
    const next = addPoint(survey, {
      id: "",                      // server-assigned "Point_N"
      x: job.x, y: job.y,
      wifiData, iperfData,
      timestamp: Date.now(),
      isEnabled: true,
    });
    pointId = next.surveyPoints[next.surveyPoints.length - 1].id;
    return next;
  });
  ```
  i.e. the point is always enabled, always labelled with the server's next `Point_N`, has
  **no `label`**, and the id is read back as the last element of the array. A save failure
  turns the job into `error` (nothing is written, because `mutate` writes only after `fn`).
  After a successful save: diagnostics record `Saved without speed: ${warning}` when there
  is a warning, telemetry reports, and `finish(job,"done", {pointId, warning?})`.
* Events also carry `jobId`, `survey`, `x`, `y`, `state` on every publish (121-132), and a
  finished job's last event is stored as `progress` and returned by
  `GET /api/start-task?action=status&id=…` (`types.ts:181-192`).

### 5.7 The measurement sequence and aggregation (`iperfRunner.ts:123-282`)

Order of steps:

1. `preflightSettings(settings)` — aborting throws; a non-empty `reason` returns
   `{iperfData:null, wifiData:null, status: reason}` (a job error, no point).
2. `planSpeedTest(settings)` → `runSpeed`, `mode = signalOnly ? "signal" : "speed"`.
3. `udpTests = settings.udpTests !== false` (**missing ⇒ true**).
4. Build the display and emit the first progress event:

   | field | value |
   |---|---|
   | `header` | `Measurement beginning` |
   | `strength` | `-` → emitted as `-`; any other value is emitted as `${n}%` |
   | `tcp` | `Off` if signal-only, else `Skipped` if the plan has a warning, else `-/- Mbps` |
   | `udp` | `Off` if signal-only **or** `!udpTests`, else `Skipped` if warning, else `-/- Mbps` |
   | `mode` | `"signal"` / `"speed"` |
   | `warning` | the plan's warning (`""` omitted) |

   Every progress event's `status` is exactly
   `` `Signal strength: ${strength}\nSpeed: ${d.tcp}\nUDP: ${d.udp}` ``
   (three lines, `\n` separators) and its `fields` = `{strength, tcp, udp, mode}`.
5. `header = "Measuring Wi-Fi"`, then `readWifi()` (**sample 1**) which pushes
   `SSIDs[0].signalStrength`, `.rssi`, `.noise` and updates the running average in
   `strength`.
6. If the reading's `ssid` is non-empty and does not contain `redacted`:
   `header = `Measuring Wi-Fi (${ssid})``.
7. TCP pair: `runPair("TCP")` → then emit.
8. `readWifi()` again (**sample 2**).
9. If `udpTests`: `runPair("UDP")` → emit.
10. `readWifi()` again (**sample 3**, only reached when `udpTests`).
11. Consistency check: `bssid`, `ssid`, `band`, `channel` of the **first** and **last**
    readings must be equal, else throw
    `Wi-Fi connection changed during the measurement (different access point, band or channel). Stay in one place and try again.`
12. `header = "Saving"` → emit.
13. Aggregate (below) and return `{iperfData, wifiData, status:"", fields, warning?}`.

**Number of samples**: `readWifi()` is called **2 times** when `udpTests` is false
(step 5 + 8) and **3 times** when true (5 + 8 + 10) — unconditionally, even when the speed
tests were skipped or a test failed. Each sample is `resp.SSIDs[0]`.

`runPair(type)` (208-220):

* `!runSpeed` → wait 300 ms and return `Off` (signal-only) or `Skipped`.
* `down = speedTest("Down", type)`, then `up = speedTest("Up", type)`.
* Each non-null result is stored: `iperfData[`${tcp|udp}Download`] = down`,
  `…Upload = up`. **SUBTLE**: partial results are kept — if the download succeeded and the
  upload failed, `tcpDownload` is stored even though the pair displays `Skipped`.
* `!down || !up` → return `Skipped`; else
  `` `${toMbps(down.bitsPerSecond)} / ${toMbps(up.bitsPerSecond)} Mbps` ``
  with `toMbps(v) = (v/1e6).toFixed(2)` (`utils.ts:92-94`).

`speedTest(dir, type)` (188-206): sets
`header = `Testing ${dir === "Down" ? "download" : "upload"} speed${type === "UDP" ? " (UDP)" : ""}``
and emits; on a non-abort error it logs, sets `runSpeed = false` (so all remaining speed
tests are skipped), sets `display.warning = speedTestFailedWarning(error)` and returns
`null`; the header is restored to the measuring header in `finally`.

**Aggregation rules** (256-262):

```ts
const strength = arrayAverage(wifiStrengths);        // Math.round(sum/len), 0 for empty
const newWifiData = {
  ...wifiDataBefore,                                  // sample 1 supplies ssid/bssid/channel/…
  signalStrength: strength,
  rssi: averageRssi(wifiRssis, strength),
  noise: averageNoise(wifiNoises),
};
```

with (`utils.ts:36-77`):

```ts
percentageToRssi(p) = Math.round(-100 + (p / 100) * 60)

averageRssi(rssis, strength) =
  (rssis.length === 0 || rssis.some(r => !r))   // any falsy (0) reading ⇒ fall back
    ? percentageToRssi(strength)
    : Math.round(sum(rssis) / rssis.length)

validNoise(n) = typeof n === "number" && isFinite(n) && n < 0 ? n : null

averageNoise(noises) = valid.length === 0 ? null
                     : Math.round(sum(valid) / valid.length)    // only valid readings
```

So `noise` is `null` whenever no sample reported a negative noise floor (Windows, many
Linux drivers) — written as `"noise": null`. `rssi` is the rounded dBm average, unless any
sample had `rssi === 0`, in which case it is derived from the averaged percentage.

`wifiDataIsConsistent(before, after)` compares `bssid`, `ssid`, `band`, `channel`.

`readWifi()` throws `No Wi-Fi information returned.` when the scanner returns no reason and
no SSIDs; any other scanner reason is thrown as-is. `runSingleTest` (284-319) parses the
server address, builds the args with `iperfCommands[test] ?? defaultIperfCommands[test]`,
runs `iperf3` with those args (mock mode answers like iperf3), `JSON.parse`s stdout, and
extracts the test result with `extractIperfResults(result, isUdp)`.

### 5.8 `extractIperfResults(result, isUdp)` (`utils.ts:209-282`)

```ts
const end = result.end;
const isNewVersion = !!end.sum_received;
const bitsPerSecond = isNewVersion
  ? (isUdp ? end.sum?.bits_per_second : end.sum_received!.bits_per_second)
  : end.sum?.bits_per_second;
if (typeof bitsPerSecond !== "number" || !Number.isFinite(bitsPerSecond))
  throw new Error("No bits per second found in iperf results. This is fatal.");

const retransmits = isNewVersion ? (end.sum_sent?.retransmits || 0)
                                 : (end.sum?.retransmits || 0);
return { bitsPerSecond, retransmits,
  jitterMs:        isUdp ? (end.sum?.jitter_ms ?? null)      : null,
  lostPackets:     isUdp ? (end.sum?.lost_packets ?? null)   : null,
  packetsReceived: isUdp ? (end.sum?.packets ?? null)        : null,
  signalStrength: 0 };
```

Rationale to keep in a comment: new iperf3 (macOS 3.17+) has `sum_received`/`sum_sent`;
old (Ubuntu 3.9) has only `sum`. For UDP on new iperf3 the **reported** rate is
`sum.bits_per_second`, not the received one. `0` bps is a result (a dead spot); a missing or
non-finite value is fatal. `?? null` (not `|| null`) so a measured `0` jitter/lost/packets
is kept.

---

## 6. Heat maps: keys, units, values, IDW, radius, ranges

### 6.1 `HEATMAP_KEYS` (`heatmap-grid.ts:39-53`) — order matters (UI order)

```
signalStrength
snr
tcpDownload-bitsPerSecond
tcpDownload-retransmits
tcpUpload-bitsPerSecond
udpDownload-bitsPerSecond
udpDownload-jitterMs
udpDownload-lostPackets
udpDownload-packetsReceived
udpUpload-bitsPerSecond
udpUpload-jitterMs
udpUpload-lostPackets
udpUpload-packetsReceived
```

13 keys. `isGridHeatmapKey(key)` = membership in that list. Note what is **absent**:
`tcpUpload-retransmits`, `tcpDownload-jitterMs`, … — those are valid `HeatmapKey`s
type-wise but not drawable.

### 6.2 `parseHeatmapKey(key)` (`heatmap-grid.ts:61-74`)

```ts
if (key === "signalStrength") return { metric: "signalStrength", property: "signalStrength" };
if (key === "snr")            return { metric: "snr",            property: "snr" };
const [metric, property] = key.split("-");        // e.g. "udpDownload-jitterMs"
return { metric, property };
```

Only exact `signalStrength` / `snr` take the first branches; everything else splits on the
single `-`. `heatmapKey(metric, property)` (`heatmap-scale.ts:10-16`) is the inverse and
returns `metric` for `signalStrength`/`snr`, else `` `${metric}-${property}` ``.

### 6.3 Display units (`heatmap-grid.ts:77-95`)

```ts
displayUnit(property) =
  signalStrength → "%"
  snr            → "dB"
  bitsPerSecond  → "Mbps"
  jitterMs       → "ms"
  default        → "count"          // lostPackets, packetsReceived, retransmits

toDisplayUnits(property, raw) = property === "bitsPerSecond" ? raw / 1e6 : raw
```

Saved scale bounds are **always in display units** (Mbps, ms, counts, %, dB). Raw
measurements are converted for the colour scale and legend; the reverse factor is
`rawFactor(property) = property === "bitsPerSecond" ? 1e6 : 1` (`heatmap-scale.ts:25-27`).

### 6.4 Value extraction (`heatmap-grid.ts:101-136`)

```ts
heatmapValue(point, metric, property) =
  metric === "signalStrength"
    → point.wifiData?.signalStrength, number && finite else null
  metric === "snr"
    → snrOf(point.wifiData)
  otherwise
    → test = point.iperfData?.[metric]; if (!test) null        // test not run
      v = test[property]; number && finite ? v : null
```

`snrOf(wifi)` (`utils.ts:83-90`): `null` if `wifi` is null, `validNoise(wifi.noise)` is null
(i.e. no finite negative noise), or `!wifi.rssi` (0 = "no reading") or the rssi is not
finite; else **`rssi - noise`** (dB, not rounded).

`heatmapPoints(points, key)` keeps only `isEnabled` points with a non-null value, in the
input order, as `{x, y, value}` in **raw units**.

### 6.5 `influenceRadius(settings)` (`heatmap-grid.ts:142-157`)

```ts
if (typeof settings.radiusDivider === "number" && Number.isFinite(settings.radiusDivider))
  return { radius: settings.radiusDivider, automatic: false };
const enabled = settings.surveyPoints.filter(p => p.isEnabled);
return { radius: Math.round(calculateRadiusByBoundingBox(enabled)), automatic: true };
```

* The saved `radiusDivider` is the radius **in floor-plan pixels**, used as-is
  (**not** rounded) — even `0` or a negative number, which a hand-edited file may hold.
* Automatic radius is computed over **all enabled points**, not just those with the metric,
  and is rounded.

### 6.6 Radius formulas (`radiusCalculations.ts`)

Only `calculateRadiusByBoundingBox` is used by the app (`radiusCalculations.ts:40-71`); the
other two exist and must be ported if the UI exposes a choice.

```ts
calculateRadiusByBoundingBox(points):
  if (points.length === 0) return 30;
  minX/maxX/minY/maxY over points
  width = maxX - minX; height = maxY - minY; area = width * height
  if (area === 0) return 30;                      // all points at one spot / one line
  return Math.sqrt(area / (points.length * Math.PI)) * 2;
```

```ts
calculateRadiusByDensity(points):
  if (points.length <= 1) return 30;
  for each i: minDistance = min over j != i of euclidean distance
  return count > 0 ? (totalDistance / count) * 0.6 : 30;   // 60% of avg nearest neighbour
```

```ts
calculateOptimalRadius(points):
  if (points.length <= 1) return 30;
  meanX, meanY, varX = E[x²]-meanX², varY = E[y²]-meanY²
  stdDevX = sqrt(max(0, varX)); stdDevY = sqrt(max(0, varY))
  densityRadius = calculateRadiusByDensity(points)
  spreadRadius  = Math.min(stdDevX, stdDevY) * 0.2
  return Math.max(Math.min(densityRadius, spreadRadius), 10);
```

### 6.7 IDW (`heatmap-grid.ts:163-184`)

```ts
idwValueAt(points, x, y, radius, power = 3):
  radiusSq = radius * radius
  for each p:
    distSq = (x-p.x)² + (y-p.y)²
    if (distSq < 1e-6) return p.value            // sample sits on a point: that value
    if (distSq > radiusSq) continue             // outside the influence radius
    weight = 1 / Math.pow(distSq, power * 0.5)  // = 1 / dist^3 for power 3
    weightedSum += weight * p.value; weightTotal += weight
  return weightTotal === 0 ? null : weightedSum / weightTotal
```

* The "on a point" test is `< 1e-6` on the **squared** distance (≈ 1 px), and it returns
  immediately — the first such point in array order wins.
* Points beyond the radius contribute nothing; if none is within it the result is `null`
  (a hole in the map).
* Values are **not** clamped to the colour scale (unlike the shader): they are interpolated
  measurements in display units.

### 6.8 `computeHeatmapGrid(options)` (`heatmap-grid.ts:206-237`)

```
cells    = Math.max(1, Math.floor(options.cells))
longer   = Math.max(width, height)
columns  = width  >= height ? cells : Math.max(1, Math.round(cells * width  / longer))
rows     = height >= width  ? cells : Math.max(1, Math.round(cells * height / longer))
cellWidth  = width / columns ;  cellHeight = height / rows
x[i] = (i + 0.5) * cellWidth ;  y[j] = (j + 0.5) * cellHeight
values[j][i] = idwValueAt(points, x[i], y[j], radius, power), then options.round(v) if non-null
```

Cells are approximately square; the longer side gets exactly `cells` cells; sampling is at
cell **centres**; `round` is not applied to `null`.

### 6.9 Saved scale validation and range resolution (`heatmap-scale.ts`)

`isValidHeatmapRange(range, property)` — all must hold:

1. `range` is a non-array record.
2. `typeof min === "number"`, `typeof max === "number"`, both finite.
3. `min >= 0`, `max > min`.
4. `property === "signalStrength"` ⇒ `max <= 100`.
5. After multiplying by `rawFactor` (1e6 for `bitsPerSecond`): both products finite and
   `rawMax > rawMin` (guards against display values that collapse after conversion).
6. No upper bound for `snr`, throughput, jitter or counts.

`resolveHeatmapRange(property, values, scale?)` → **raw units**:

```ts
if (scale?.enabled === true && isValidHeatmapRange(scale, property))
    return { min: scale.min * factor, max: scale.max * factor };
if (property === "signalStrength") return { min: 0, max: 100 };
if (property === "snr")            return { ...SNR_RANGE };        // {0, 50}
const max = values.reduce((m, v) => Number.isFinite(v) ? Math.max(m, v) : m, 0);
return { min: 0, max: max > 0 ? max : 1 };                         // automatic max
```

Rules to keep:

* A saved scale only applies when it is `enabled === true` **and** valid; a disabled entry
  keeps its bounds in the file but is ignored.
* Signal strength is always `0..100` (percent) unless a valid saved scale overrides it.
* SNR is always `0..50` dB unless overridden — no automatic max.
* Everything else (Mbps, ms, counts, retransmits) is `0` to the **maximum finite value
  passed in**, floored at `1` so the scale never degenerates. Non-finite values are ignored
  by the reducer (they do not poison the max).
* `toDisplayRange(property, rawRange)` divides both bounds by `rawFactor` for the controls.

Mock/UI strings around scales (`schema.ts:358-376`, `589-603`):

```
scaleProblem = "must be { min, max, enabled } with 0 <= min < max"
             + (signalStrength ? " <= 100 (percent)"
                               : ", in display units (Mbps, ms, counts or dB)")
unknown heat map key → "is not a heat map"
```

---

## 7. CSV export (`exportCsv.ts:22-88`)

`surveyPointsToCsv(points, apMapping)` → one header line, one line per point (input order),
rows joined with `\n`, **terminating `\n`**:

```ts
return [header.join(","), ...rows].join("\n") + "\n";
```

### 7.1 Header (exact text and order, 25 columns)

```
id,label,enabled,x,y,signal_percent,rssi_dbm,noise_dbm,snr_db,ssid,bssid,access_point,channel,band_ghz,channel_width_mhz,tx_rate_mbps,phy_mode,security,tcp_download_mbps,tcp_upload_mbps,udp_download_mbps,udp_upload_mbps,udp_download_jitter_ms,udp_download_lost_packets,measured_at
```

(As an array: `id`, `label`, `enabled`, `x`, `y`, `signal_percent`, `rssi_dbm`,
`noise_dbm`, `snr_db`, `ssid`, `bssid`, `access_point`, `channel`, `band_ghz`,
`channel_width_mhz`, `tx_rate_mbps`, `phy_mode`, `security`, `tcp_download_mbps`,
`tcp_upload_mbps`, `udp_download_mbps`, `udp_upload_mbps`, `udp_download_jitter_ms`,
`udp_download_lost_packets`, `measured_at`.)

### 7.2 Cell values, in column order

| Column | Value |
|---|---|
| `id` | `p.id` |
| `label` | `p.label ?? ""` |
| `enabled` | `"yes"` / `"no"` (not `true`/`false`) |
| `x`, `y` | raw numbers (no rounding) |
| `signal_percent` | `w.signalStrength` |
| `rssi_dbm` | `w.rssi` |
| `noise_dbm` | `validNoise(w.noise) ?? ""` — so `null` **and** non-negative values become empty |
| `snr_db` | `snrOf(w) ?? ""` (unrounded dB) |
| `ssid`, `bssid` | as stored |
| `access_point` | `apNameFor(w.bssid, apMapping) ?? ""` |
| `channel`, `band_ghz`, `channel_width_mhz`, `tx_rate_mbps` | `known(n)` = `n ? n : ""` — **0 means unknown, so it prints empty** |
| `phy_mode`, `security` | as stored |
| `*_mbps` (4) | `test ? Math.round(test.bitsPerSecond / 1_000_000 * 100) / 100 : ""` — **empty** when the test did not run, `0` when it measured 0 |
| `udp_download_jitter_ms` | `i.udpDownload?.jitterMs ?? ""` — **raw**, unrounded; only the download test's value |
| `udp_download_lost_packets` | `i.udpDownload?.lostPackets ?? ""` — same |
| `measured_at` | `new Date(p.timestamp).toISOString()` (UTC, e.g. `2026-11-22T12:00:00.000Z`; a `timestamp` of `0` prints `1970-01-01T00:00:00.000Z`) |

### 7.3 Escaping (`csvCell`, `exportCsv.ts:12-15`)

```ts
const s = v === null || v === undefined ? "" : String(v);
return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
```

* Quote only when the text contains `"`, `,` or `\n`; inner `"` doubled.
* A **carriage return does not trigger quoting** (a quirk; keep it for identical output).
* `null`/`undefined` → empty cell. Numbers use JS `String(number)` formatting.
* No BOM; the download helper (`downloadText`, 90-104) uses mime `text/csv` +
  `;charset=utf-8` and a 1 s delayed revoke of the object URL.

---

## 8. Verbatim user-facing strings from these modules

### 8.1 Measurement / speed test

| String | Source |
|---|---|
| `iperf3 is not installed on this computer, so the speed test was skipped. Install iperf3, or switch to signal only in Settings.` | `speed-test.ts:25-26` |
| `The speed test duration must be at least 1 second. The speed test was skipped.` | `speed-test.ts:61-64` |
| `` `${badAddressReason(...)} The speed test was skipped. Set the server in Settings, or switch to signal only.` `` | `speed-test.ts:56-60` |
| `"<addr>" is not a valid speed test server address. Use a host name or IP address, optionally followed by :port.` | `iperf-server-check.ts:47-49` |
| `No speed test server is set.` | `iperf-server-check.ts:49` |
| `` `Can't reach the speed test server at ${where}. Check that iperf3 -s is running there and that no firewall blocks the port.` `` | `iperf-server-check.ts:42` |
| `` `The speed test failed (${detail}). The signal reading was saved without speed.` `` | `speed-test.ts:87` |
| `Wi-Fi connection changed during the measurement (different access point, band or channel). Stay in one place and try again.` | `iperfRunner.ts:248-250` |
| `No Wi-Fi information returned.` | `iperfRunner.ts:173` |
| `` `Invalid speed test server "${server}"` `` | `iperfRunner.ts:297` |
| `No bits per second found in iperf results. This is fatal.` | `utils.ts:262-264` |

### 8.2 Job state strings

| String | When |
|---|---|
| `Starting` | first progress header (`measurement-job.ts:217`) |
| `Measurement beginning` | runner's initial header (`iperfRunner.ts:146`) |
| `Measuring Wi-Fi` / `` `Measuring Wi-Fi (${ssid})` `` | `iperfRunner.ts:166,229` |
| `` `Testing download speed` `` / `` `Testing upload speed` `` / `` `Testing download speed (UDP)` `` / `` `Testing upload speed (UDP)` `` | `iperfRunner.ts:193` |
| `Saving` | `iperfRunner.ts:253` |
| `Measurement complete` / `Saved without speed` / `Cancelled` / `Error` | final headers (`measurement-job.ts:251-258`) |
| `` `Signal strength: ${strength}\nSpeed: ${tcp}\nUDP: ${udp}` `` | every progress status (`iperfRunner.ts:88`) |
| `-` / `${n}%` | strength field (`iperfRunner.ts:78`) |
| `-/- Mbps`, `Off`, `Skipped` | tcp/udp placeholders (`iperfRunner.ts:62-64`) |
| `` `${toMbps(down)} / ${toMbps(up)} Mbps` `` | finished pair (`iperfRunner.ts:219`) |
| `Measurement cancelled` | cancel error (`measurement-job.ts:236`) |
| `The measurement did not finish in time.` | timeout (`measurement-job.ts:296,306`) |
| `The measurement returned no data.` | `measurement-job.ts:313` |
| `` `The measurement could not be saved: ${err}` `` | `measurement-job.ts:334` |
| `The measurement failed.` | fallback terminal status (`measurement-job.ts:265`) |

### 8.3 Validation / API messages

| String | Source |
|---|---|
| `a label is at most 60 characters` | `schema.ts:180` (uses `POINT_LABEL_MAX`) |
| `a name is at most 60 characters` | `schema.ts:237-240` |
| `a note is at most 500 characters` | `schema.ts:242-248` |
| `` `"${ap.id}" is used twice` `` | `schema.ts:280` |
| `must be { min, max, enabled } with 0 <= min < max` (+` <= 100 (percent)` or `, in display units (Mbps, ms, counts or dB)`) | `schema.ts:370-375` |
| `is not a heat map` | `schema.ts:594` |
| `needs at least one stop` | `schema.ts:417` |
| `a stop is a number from 0 to 1 and a colour` | `schema.ts:424` |
| `has too many options` / `has an option that is too long` / `has a line break in an option` / `` `sets ${name} (${...}), which the app sets itself` `` | `iperfUtils.ts:98-110` |
| `it contains shell syntax` / `` `it runs "${program}", not iperf3` `` / `it has no {server}` / `` `it sets ${t} …` `` / `` `it ${problem}` `` | `iperfUtils.ts:184-224` |
| `` `The ${key} iperf3 command "${v}" can't be used any more because ${reason}; using the default options instead. Set extra options under Settings > Advanced.` `` | `schema.ts:334-337` (log warning) |
| `` `"${input}" is not one of ${COPY_PART_NAMES.join(", ")}` `` / `` `name at least one of ${COPY_PART_NAMES.join(", ")}` `` | `schema.ts:672,675` |
| `Pick another survey to copy from` | `survey-store.ts:240` |
| `` `There is no survey for "${from}"` `` (HTTP 404) | `survey-store.ts:244` |
| `` `${surveyFileName(name)} is not valid JSON (${message})` `` | `survey-store.ts:120-123` |
| `` `${surveyFileName(name)} does not contain a survey` `` | `survey-store.ts:126-128` |
| `` `${response.status} ${response.statusText}` `` (when the API body has no `error` string) | `fileHandler.ts:45-46,107-111` |
| `` `[wifi-heatmapper] Failed to save settings for "${floorplanImageName}":` `` (console) | `fileHandler.ts:171-174` |
| `Access point` / `` `Access point ${n}` `` | `access-points.ts:24,43` |

`describeIssues(error)` (`schema.ts:782-793`) renders a 400 body: one item per issue,
`where = path.join(".")`; unknown keys become `` `${where}: unknown ${keys}` `` or
`` `unknown field ${keys}` `` when the path is empty; otherwise `` `${where}: ${message}` ``
or just `message`; items joined with `"; "`.

---

## 9. Byte-compatibility checklist

1. Write `JSON.stringify(doc, null, 2)` with **no trailing newline**; 2-space indent; LF
   inside JSON strings escaped as `\n`; non-ASCII written raw (JSON.stringify does not
   escape it) — do not `\uXXXX`-escape or a diff vs. the original becomes noisy.
2. Omit `undefined`: `wifiData.noise`, `point.label`, `test.retransmits`, `meta`,
   `meta.speedSettingsFrom`. Never emit `null` for these.
3. Emit `null` for: `iperfData.<any test that did not run>`, `radiusDivider` (default),
   `jitterMs`/`lostPackets`/`packetsReceived` of a test, `strongestSSID`.
4. `gradient` values are the raw colour strings; keys are numeric strings; no re-ordering or
   whitespace normalisation.
5. `timestamp` is epoch **milliseconds** as an integer number, not an ISO string.
   `meta.savedAt` is an ISO string.
6. `band` is a GHz number (`2.4` or `5`), `signalStrength` a percent 0–100, `bitsPerSecond`
   a raw bits/s integer, `txRate` Mbps, `channelWidth` MHz.
7. `bssid` is normally 12 lowercase hex digits (no separators); `apMapping.macAddress` may be
   formatted or a `*` prefix — never rewrite it on save (the whole array is stored as given).
8. `dimensions` is `{width, height}`; `nextPointNum` is an integer that only ever grows.
9. `udpTests` default on read is `true`, on a new survey `false`; `measureSpeed` is always
   present after a save.
10. `meta` must be present and complete on every write, with `schemaVersion: 2` — that value
    is what stops the zeros→null migration from destroying a real 0 Mbps on the next load.
11. Re-parse before writing (or apply the same normalisation) so a save cannot introduce
    fields the schema does not know — this is how the sudo password is kept out of the file.
12. Ids: `Point_<n>` (server) and `AP_<n>` (marker). Never rename an existing point when the
    label changes; the label is display-only.

---

## 10. Storage, API surface and start-up seeding

### 10.1 `survey-store.ts` — the only writer

* **Locking** (`81-100`): one promise chain per file name, kept on `globalThis` under
  `__wifiHeatmapperSurveyLocks__`, so two tabs / the browser + the MCP server cannot lose
  each other's changes. `settled()` awaits all chains (used by e2e resets). The lock only
  covers one process — one data directory is not meant to be shared by two servers.
* **`read(name)`** (`108-130`): read the file; `ENOENT` → `null`; unparsable JSON →
  `SurveyFileError`; a non-object/array → `SurveyFileError`; otherwise
  `parseSurveyFile(raw, name, sameFile)`.
* **`mutate(name, fn, {inherit = true})`** (`146-182`): under the lock — read; if absent,
  either `newSurvey(name)` (inherit speed settings from the most recently saved other
  survey) or `defaultSurvey(name)` when `inherit: false`; run `fn`; stamp `meta` (§1.4);
  re-parse with that meta; write atomically; return what was saved. `fn` may throw
  `SurveyChangeError(message, status = 400)` to refuse — nothing is written then.
* **`newSurvey(name)`** (`190-200`): the defaults, with `copySettings(fresh, source,
  ["speed"])` from the most recently saved **other** survey; if that changed anything,
  record `speedSettingsFrom: source.floorplanImageName`. "Most recently saved" =
  max `meta.savedAt`, or the file's mtime for files older than 0.5 that have no `meta`;
  unreadable files are skipped (`207-227`). `nextPointNum` is **not** inherited (starts 1).
* **`copyFrom(from, to, parts)`** (`234-247`): same file → `SurveyChangeError("Pick another
  survey to copy from")`; missing source → 404 `` `There is no survey for "${from}"` ``;
  else `mutate(to, t => copySettings(t, source, parts))`.
* **`replace(name, survey)`** (`250-257`): the old whole-document import
  (`POST /api/settings`); `mutate(..., inherit: false)` and the document is parsed like a
  file, so any version imports.
* **`remove(name)`**, **`list()`** (`260-277`): `list()` returns file names without `.json`,
  after `mkdir -p`.

### 10.2 `fileHandler.ts` — what import/export do

Browser side; every function returns the **whole updated survey** and throws
`SurveyApiError(message, status)` when the server refuses (`27-50`).

| Function | Request |
|---|---|
| `getSurvey(name)` | `GET /api/settings?name=<enc>`; a **404 becomes `null`** (no survey yet) |
| `patchSettings(name, patch, {keepalive})` | `PATCH /api/settings?name=`; JSON body; **an empty patch creates the survey** |
| `copySettings(from, to, parts)` | `POST /api/settings/copy?from=&to=&parts=a,b` |
| `addPoint(name, point)` | `POST /api/surveys/<name>/points` |
| `updatePoint(name, id, patch)` | `PATCH /api/surveys/<name>/points/<id>` |
| `deletePoints(name, ids)` | `DELETE /api/surveys/<name>/points`, body `{ids}` |
| `listSurveys()` | `GET /api/settings?list=true` → `body.surveys ?? []` |
| `shareSudoPassword(pw)` | `PUT /api/sudo-password` `{password}`; best effort, never stored |
| `readSettingsFromFile(name)` | = `getSurvey`, but **never throws** (returns `null`, logs `Error reading settings:`) |
| `writeSettingsToFile(settings)` | the **import/export path**: `POST /api/settings` with the whole document; **never rejects**; failure only logs `[wifi-heatmapper] Failed to save settings for "<name>":` |

So "export" is just the survey JSON from `GET /api/settings` and "import" is `POST
/api/settings` with any version's document — the server re-parses it leniently. The only
requirement the import schema adds is a non-empty `floorplanImageName`
(`surveyImportSchema`, `schema.ts:646-648`); `looseObject` means unknown keys are allowed.

### 10.3 `server-init.ts` — bundled demo seeding

`initServer()` runs once per process (guarded by a module-level `initPromise`, `95-109`):

1. log system information;
2. `mkdir -p` the media and surveys directories;
3. fire-and-forget the usage-counts "app start" report;
4. `seedBundledFloorplans()` (`87-93`);
5. migrate pre-0.5 uploads from `public/media` into the media dir
   (`copyMissing(getLegacyMediaDir(), mediaDir)`), logging
   `` `Migrated ${n} floor plan(s) from public/media to ${mediaDir}` `` when `n > 0`;
6. on Windows only, load the localization tables.

`seedBundledFloorplans()` / `copyMissing(from, to, wanted)` (`58-93`):

* Reads `from`; if the directory does not exist, returns 0.
* Copies only entries accepted by `wanted` (default `isImageFileName` =
  `/\.(png|jpe?g|webp)$/i`), and only when `fs.access(dest)` fails — i.e. **never
  overwrites** an existing file. Returns the count copied.
* Floor plans: `assets/floorplans/*` (images) → `data/media/`.
* Demo survey: `assets/surveys/*.json` (`wanted = name.endsWith(".json")`) →
  `data/surveys/`. Consequence: a demo survey the user edited (or one seeded by an older
  version) is kept as-is; deleting it re-seeds the bundled one on the next start.
* Bundled resources live under the resources dir (`WIFI_HEATMAPPER_RESOURCES_DIR` or
  `process.cwd()`), which is never written to (`server-paths.ts:44-61`).
* Init failures are caught and logged (`server-init.ts:132-134`) — a start-up problem must
  never take the app down.

---

## 11. Port notes (non-normative)

* `Gradient` ↔ ArkTS: use `Record<string, string>` / `Map<string, string>` with **string**
  keys; remember JS/ArkTS object semantics for `"0"`, `"1"` (integer-like keys first).
  A JSON round trip through a class with named fields will reorder the stops — keep the
  gradient as an ordered list of `{stop: number, color: string}` internally and re-serialise
  as the object only when writing, preserving the read order.
* Every "catch" fallback in §1.3 is a required behaviour, not a nicety: the app's
  compatibility guarantee is "a field that is missing or has the wrong type falls back to its
  default, a list entry that is unusable is dropped, and the rest still loads"
  (`schema.ts:8-14`). Reproduce it field by field; a hard failure on one bad field would
  refuse files the original opens.
* Keep three separate notions of a number: `undefined`/absent (never measured, unknown),
  `null` (measured-and-unknown, or not-run test), and `0` (a real zero — a dead spot,
  0% signal, 0 retransmits). Most of the subtle rules in this document exist to keep those
  three apart.
