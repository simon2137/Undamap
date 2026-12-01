# Undamap — Wi-Fi heat maps for HarmonyOS

**Undamap tells you where your Wi-Fi is weak — on your tablet or 2-in-1.**

Undamap is a native HarmonyOS (ArkTS/ArkUI) port of
[wifi-heatmapper](https://github.com/hnykda/wifi-heatmapper) by Daniel Alder.
Walk around with the device and tap where you stand on your floor plan: the
app measures the Wi-Fi signal there (and optionally the real speed through a
native iperf3 client), draws a coverage heat map of your home or office, and
shows the dead zones, which rooms need a mesh node or an extender, and whether
a slow connection is really the Wi-Fi's fault.

It adapts to **tablet** and **2in1** devices only.

![The Floor plan tab on a tablet: the demo flat with its measurements on the plan](docs/images/tablet-floorplan.jpg)
![The Heat maps tab: the signal strength heat map with its legend and caption](docs/images/tablet-heatmaps.jpg)

## What is ported, and how

The whole app is ported, feature for feature, from the web app:

| Tab | What it does here |
| --- | --- |
| **Floor plan** | the plan on its dotted plate, tap-to-measure, dots coloured by signal with their percentage, zoom and pan (1×–8×, the same steps and limits), access point markers with names and notes, dragged to the right spot, the same hints and empty states |
| **Heat maps** | the same maps, the same IDW interpolation (power 3, the same radius rules), the same colour gradient and the same fixed/automatic scales per map, reading labels, per-map PNG download with legend and caption |
| **Survey points** | the same 23 columns (9 shown by default), sorting, filtering, inline rename, the Used switch, bulk use/ignore/delete, 25 rows per page, CSV and JSON export |
| **Settings** | what to measure (signal only / signal and speed), the speed test server and its setup checklist, test duration, UDP tests, advanced iperf3 options, survey download/copy/delete, access point names |

The survey files are **byte-compatible with the desktop app**: JSON with the
same fields, field order and 2-space indentation, `meta.schemaVersion` 2, and
the same lenient reader with every migration (older fields, `iperfResults` →
`iperfData`, "not measured" zeros → null, previous default gradients). A
survey copied from the desktop app opens here, and one exported here opens
there.

### The heat map renderer

The web app draws heat maps with WebGL and composites them onto a 2D canvas.
The port reproduces that pipeline **bit for bit** in native C++
(`libheatmap.so`), including the part that is invisible in the source: because
the WebGL buffer keeps alpha and is composited as premultiplied alpha over
white, every pixel gets a faint white veil (`alpha - alpha²`). That was
verified against a real WebGL implementation and is reproduced in
`entry/src/main/cpp/napi/heatmap_render.cpp`; skipping it changes the colours
by up to 64 levels.

The plan+heat raster is rendered by that native code at the plan's pixel size,
the labels, markers, legend and caption are drawn by ArkUI on top of it, and
the downloaded PNG contains the whole composition. If the native renderer
returns an empty raster on a device (the emulator does that on some calls), the
same maths runs in ArkTS at a reduced resolution and is scaled up, so a map is
never blank.

### Speed test

HarmonyOS has no `iperf3` binary, so the port speaks the iperf3 control
protocol itself (`native/iperf`, reused from the iperf3 test app on this
machine): the same `-c/-p/-t/-R/-u` semantics, the extra options from
Settings (`-b`, `-P`, `-l`, `-O`), and the same numbers the JSON output of
iperf3 would give. The Settings checklist shows it as an installed iperf3.

## Build and run

Requirements: DevEco Studio 6/26 with the HarmonyOS 26 SDK, a tablet or 2in1
device (or the matching emulator).

```bash
hvigorw assembleHap          # or: devecocli build
hdc install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc shell aa start -a EntryAbility -b com.hnykda.wifiheatmapper
```

The emulator accepts the unsigned debug build; for a device, add a signing
config in `build-profile.json5` (DevEco: *Project structure → Signing
configs*).

`build-profile.json5` itself is not in the repository: DevEco and `devecocli
signature generate` write the keystore passwords into it in plain text, and its
paths are per-machine. Copy the tracked template once, then fill in the signing
config:

```bash
cp build-profile.json5.example build-profile.json5
```

### Mock mode

Like the web app's `WIFI_HEATMAPPER_MOCK=1`, the whole app can run with
synthetic readings (useful on an emulator without Wi-Fi, and for screenshots):

```bash
hdc shell aa start -a EntryAbility -b com.hnykda.wifiheatmapper --ps mock true
```

The header then shows a **Mock data** badge, the floor plan tab gains **Add
sample points**, and measurements produce made-up signal values; the speed
test also answers with synthetic iperf3 numbers (as the web app's mock does),
so "Signal and speed" and the speed maps work without a server. The flag is
per app start.

## What differs from the desktop app, and why

* **Wi-Fi readings come from `@ohos.wifiManager`.** HarmonyOS reports no noise
  floor, so `noise` is `null` and the signal-to-noise ratio map is unavailable —
  exactly as on Windows. Without `ohos.permission.GET_WIFI_PEERS_MAC` (a system
  permission) the system may return randomised BSSIDs.
* **The speed test is a native iperf3 client**, not the iperf3 command line;
  see above.
* **No sudo password row** (macOS/Linux only) and no macOS Location helper.
* **No usage counts section.** The desktop app sends anonymous counts to its
  own endpoint; this port has no telemetry sender at all, so the section would
  have been a switch that changes nothing. It is left out rather than shown
  dead.
* **Downloaded heat maps are composed at the on-screen resolution** (the base
  raster is at the plan's full pixel size, the composed PNG is the rendered
  tile), because ArkUI's off-screen canvas cannot draw a colour-map image on
  this platform. Everything else about the image — margins, fonts, legend,
  caption, labels — follows the desktop app.
* **The MCP server, the Docker/Linux/macOS/Windows backends, the site and the
  e2e suite are not ported**; they belong to the desktop app. The reference
  source is kept in `reference/upstream` for exactly that reason.
* **The theme switch rebuilds the UI**: ArkUI does not repaint a component tree
  from a palette read, so switching the theme replaces the shell subtree (the
  page renders one of two shells). The tab you are on, the survey and the
  settings survive, since they live in the store; an open dialog closes.

## Data and privacy

Surveys live in the app's own sandbox as plain JSON
(`/data/storage/el2/100/base/com.hnykda.wifiheatmapper/haps/entry/files/surveys`),
floor plan images next to them in `media`. Nothing is sent anywhere; there is
no network traffic except the speed test to the iperf3 server you configure.

The bundled demo (a flat plan and a survey with 18 measurements) is copied in
once on first start and never overwrites a file you changed.

## Updates from the original project

The upstream project is recorded in [UPSTREAM.md](UPSTREAM.md), and
`scripts/sync-upstream.ps1` fetches it and shows what changed since the ported
commit. The reference source of that commit is kept in `reference/upstream`.

[docs/port-feasibility.md](docs/port-feasibility.md) records how far the port
is from upstream (currently caught up to 1.0.0), what the remaining work is,
and the accepted UI deviations (D1–D9) — the list to check a UI change against.

[docs/ui-parity-plan.md](docs/ui-parity-plan.md) is the verification plan for
the interface itself: how the desktop app's live DOM is measured against the
port's layout tree at the same viewport width (1440×889), the deviations found
so far with their code causes, the four-level acceptance thresholds, and the
order to fix them in. The measuring scripts are in
[`scripts/ui-parity/`](scripts/ui-parity/README.md).

## Licence

MIT, as the original. See [LICENSE](LICENSE) and
[reference/upstream/LICENSE](reference/upstream/LICENSE).
