# ArkTS port conventions (read this before writing any UI code)

This repository is a HarmonyOS ArkTS port of `wifi-heatmapper` (Next.js). The
upstream source is at `reference/upstream/`; the extracted, implementation-ready
specs are in `port-spec/` (`ui.md`, `heatmap.md`, `floorplan.md`, `data.md`).

Everything below is already implemented and compiles. Use it, do not duplicate it,
and **do not modify these files** (if something is missing, add it inside your own
file):

| File | What it gives you |
| --- | --- |
| `entry/src/main/ets/model/Types.ets` | All interfaces: `SurveyDocument`, `SurveyPoint`, `WifiResults`, `IperfResults`, `HeatmapScale`, `SettingsPatch`, `AccessPoint`, `ApMapping`, … |
| `entry/src/main/ets/model/Defaults.ets` | `defaultSurvey()`, `defaultGradient()`, constants (`POINT_LABEL_MAX`, `ACCESS_POINT_*`, `DEFAULT_POINT_VALUE_*`, `DEFAULT_IPERF_PORT`, …) |
| `entry/src/main/ets/model/Schema.ets` | `parseSurveyFile`, `surveyToJson`, `cleanPointLabel`, `cleanAccessPointNote`, `accessPointName`, `normalizeHeatmapRanges`, `getIperfCommand/setIperfCommand`, `IPT…` |
| `entry/src/main/ets/model/SurveyOps.ets` | `applySettingsPatch`, `addPoint`, `updatePoint`, `deletePoints`, `copySettings`, `samePart`, `COPY_PART_NAMES`, `copyPartTitle`, `copyPartKeys`, `cloneSurvey` |
| `entry/src/main/ets/model/Format.ets` | `toMbps`, `metricFormatter`, `rssiToPercentage`, `percentageToRssi`, `snrOf`, `validNoise`, `pointName`, `apNameFor`, `isValidApPattern`, `formatApPattern`, `apKeyFor`, `apHues`, `AP_HUES`, `newAccessPoint`, `formatMacAddress`, `normalizeMacAddress`, `isValidMacAddress`, `formatDateTime`, `formatIsoDateTime`, `formatZoom` |
| `entry/src/main/ets/model/ServerAddress.ets` | `parseServerAddress`, `formatServerAddress`, `badAddressReason`, `unreachableReason`, `isIPv4/isIPv6/isHostName`, `hasSpeedData` |
| `entry/src/main/ets/model/IperfCommands.ets` | `iperfArgsProblem`, `iperfOptionName`, `splitArgs`, `formatArgs`, `migrateIperfTemplate`, `IPERF_TEST_KEYS` |
| `entry/src/main/ets/model/HeatmapModel.ets` | `HEATMAP_KEYS`, `parseHeatmapKey`, `heatmapValue`, `displayUnit`, `resolveHeatmapRange`, `toDisplayRange`, `isValidHeatmapRange`, `heatmapScaleProblem`, `influenceRadius`, `calculateRadiusByBoundingBox` |
| `entry/src/main/ets/model/Csv.ets` | `surveyPointsToCsv`, `csvFileName` |
| `entry/src/main/ets/store/SurveyStore.ets` | file layer: `read`, `write`, `mutate`, `listSurveys`, `listMedia`, `mediaPath`, `addMedia`, `removeMedia`, app version |
| `entry/src/main/ets/store/AppStore.ets` | app state + operations: `AppStore.doc` (`SurveyDocument | null`), `AppStore.surveyName`, `AppStore.media`, `AppStore.surveys`, `AppStore.dark`, `AppStore.tab`, `AppStore.job`, `AppStore.status`, `patchSettings(SettingsPatch)`, `flushSettings()`, `addPoint`, `updatePoint`, `deletePoints`, `setPointEnabled`, `setAccessPoints`, `setFloorplan`, `deleteFloorplan`, `copySettingsFrom`, `setDark`, `setTab`, `toast(message)`, `bump`, `rev` |
| `entry/src/main/ets/common/Theme.ets` | `Palette`, `paletteFor(dark)`, `withAlpha(hex, a)`, `apChipBackground/Foreground/Border(hue, dark)`, `hsl(h,s,l)`, `RADIUS*` |
| `entry/src/main/ets/components/Ui.ets` | `palette()`, `isDark()`, `TEXT_XS/SM/BASE/LG/XL`, `AppIcon`, `GithubIcon`, `BrandMark`, `AppButton`, `IconButton`, `AppSwitch`, `AppCheckbox`, `CheckboxRow`, `AppInput`, `SwitchRow`, `SectionTitle`, `ModalFrame`, `HelpDot`, `FormRow`, `Divider`, `hexToRgba` |

## Non-negotiable ArkTS rules in this codebase

- No object spread, no `delete`, no `any`, no index signatures in interfaces
  (use `Record<string, T>`), no object literal used as a type. Object literals must
  have an explicit interface type.
- Read JSON as `Object`, check with `typeof`, convert with the helpers in
  `Schema.ets` (`numOr`, `strOr`, `boolOr`, `objectOr`, `listOr`).
- State: read data from `AppStore` inside `build()`; add
  `@StorageLink('rev') rev: number = 0;` to every component that shows survey data
  so it re-renders after a change (`AppStore.bump()` bumps it). Dialogs and local
  controls can use `@State`.
- Custom components are `@Component export struct Name { … }`. `@BuilderParam` for
  content slots; function props must have an initialiser
  (`onTap: () => void = () => {};`).
- Every string the user sees must match `reference/upstream` **verbatim**
  (sentence case, plain verbs). The specs quote them; copy them, do not reword.
- Use `palette()` for every colour (never a raw hex except the documented ones:
  white, `#14181f`, `#6D54CF`, heat map colours).
- Sizes: 14 px body text, 12 px hints, 36 px controls, 8 px cards, 6 px small
  controls, 4 px small radii. Spacing: 4/8/12/16/24.
- Icons: `SymbolGlyph($r('sys.symbol.…'))` through `AppIcon({symbol: …})` when the
  symbol exists (`checkmark`, `chevron_down`, `chevron_right`, `xmark`, `plus`,
  `trash`, `info_circle`, `dark_mode`, `house`, `gearshape`, `wifi_router`,
  `square_and_pencil`, `magnifyingglass`, `arrow_clockwise`, `arrow_up_right_and_square`,
  `exclamationmark_circle`, `checkmark_circle`, `dot_radiowaves_left_and_right`,
  `wand_and_stars`, `textformat`, `wifi`, `arrow_up_left_and_arrow_down_right`);
  otherwise draw a `Path` with `AppIcon({path: …})` (24×24 viewBox).
- Run `arkts_check` on the files you write and fix every error before you finish.
- Do not run the project build (`build_project`); the parent does that.

## Persistence rules

- Settings changes: `AppStore.patchSettings({…})` — applied instantly, written after
  a 400 ms debounce. Call `AppStore.flushSettings()` before an action that needs the
  file (switching floor plan, copying settings, deleting).
- Point changes: `AppStore.addPoint/updatePoint/deletePoints` — written at once.
- A survey's `doc` is replaced by a new object on every change; never mutate
  `AppStore.doc` in place, always go through the store methods or
  `patchSettings`.

## Tabs

The shell in `pages/Index.ets` renders one of:

```
if (tab == 0) FloorplanTab()
if (tab == 1) HeatmapsTab()
if (tab == 2) PointsTab()
if (tab == 3) SettingsTab()
```

Each tab is a standalone `@Component export struct XTab { … build() { … } }` that
takes **no required parameters**, reads `AppStore` itself, and is wrapped by the
shell in a scrolling column. Tabs are plain content: no header, no page padding
(the shell adds 24 px padding).
