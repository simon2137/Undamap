# Undamap — Wi-Fi Heatmapper for HarmonyOS

**English** · [简体中文](#中文版)

**Undamap tells you where your Wi-Fi is weak — on your tablet or 2-in-1.**

Walk around with the device and tap where you stand on your floor plan: the app
measures the Wi-Fi signal there (and optionally the real speed through a native
iperf3 client), draws a coverage heat map of your home or office, and shows the
dead zones, which rooms need a mesh node or an extender, and whether a slow
connection is really the Wi-Fi's fault.

It adapts to **tablet** and **2in1** devices only.

![The Floor plan tab on a tablet: the demo flat with its measurements on the plan](docs/images/tablet-floorplan.jpg)
![The Heat maps tab: the signal strength heat map with its legend and caption](docs/images/tablet-heatmaps.jpg)
![The Survey points tab: every measurement with its signal, band and speed](docs/images/tablet-points.jpg)
![The Settings tab: what to measure, the survey file, the interface language](docs/images/tablet-settings.jpg)

## Credits — this app is someone else's work, ported

Undamap is a HarmonyOS port of **[wifi-heatmapper](https://github.com/hnykda/wifi-heatmapper)**,
written by **[Daniel Alder](https://github.com/hnykda)** ([@hnykda](https://github.com/hnykda))
and released under the MIT licence.

Everything that makes this app worth using — the idea, the heat map maths, the
survey format, the iperf3 speed test, the colour scales, the interface and its
wording, the design decisions behind all of it — is his. This repository is the
ArkTS/ArkUI translation of that work for HarmonyOS; the port adds no features
of its own.

If you find Undamap useful, **please thank and support the original author**:
star [hnykda/wifi-heatmapper](https://github.com/hnykda/wifi-heatmapper), read
the guide at <https://wifi-heatmapper.danielalder.cz>, and use the desktop app
on macOS, Windows or Linux — it is the real thing, and it runs everywhere
Undamap cannot.

The upstream version this port tracks, its commit and the sync procedure are
recorded in [UPSTREAM.md](UPSTREAM.md). The upstream source at that commit is
kept verbatim in [`reference/upstream/`](reference/upstream) (MIT, read-only)
so the port can always be compared against what it was ported from.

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
hdc shell aa start -a EntryAbility -b com.undamap.app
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
hdc shell aa start -a EntryAbility -b com.undamap.app --ps mock true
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
(`/data/storage/el2/100/base/com.undamap.app/haps/entry/files/surveys`),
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

MIT, as the original — see [LICENSE](LICENSE). The copyright of the ported work
belongs to Daniel Alder; the upstream licence is kept verbatim at
[reference/upstream/LICENSE](reference/upstream/LICENSE).

---

<a id="中文版"></a>

# Undamap — 鸿蒙 Wi-Fi 热力图工具

[English](#undamap--wi-fi-heatmapper-for-harmonyos) · **简体中文**

**Undamap 告诉你家里的 Wi-Fi 哪里弱 —— 在平板或二合一设备上就能测。**

拿着设备在屋里走一圈，走到哪就在平面图上点一下：应用会测量该处的 Wi-Fi
信号（还可以用内置的 iperf3 客户端测真实速率），然后画出家里或办公室的
信号覆盖热力图，标出信号死角、哪些房间需要加 Mesh 节点或扩展器，以及网速慢
到底是不是 Wi-Fi 的问题。

仅适配**平板**和**二合一（2in1）**设备。

![平板上的平面图页：示例户型和图上的测点](docs/images/tablet-floorplan-zh.jpg)
![热力图页：信号强度热力图，带图例和说明](docs/images/tablet-heatmaps-zh.jpg)
![测点页：每个测点的信号、频段与速率](docs/images/tablet-points-zh.jpg)
![设置页：测量内容、调查文件与界面语言](docs/images/tablet-settings-zh.jpg)

## 致谢 —— 这个应用是别人的作品，我只是移植

Undamap 是 **[wifi-heatmapper](https://github.com/hnykda/wifi-heatmapper)**
的鸿蒙移植版，原作者是 **[Daniel Alder](https://github.com/hnykda)**
（[@hnykda](https://github.com/hnykda)），以 MIT 协议开源。

这个应用之所以好用，靠的全是他的东西 —— 想法、热力图算法、调查文件格式、
iperf3 测速、配色刻度、界面与全部文案、以及这些决定背后的每一个取舍。
本仓库只是把这份工作翻译成鸿蒙的 ArkTS/ArkUI，移植本身没有增加任何新功能。

如果你觉得 Undamap 有用，**请去感谢并支持原作者**：
给 [hnykda/wifi-heatmapper](https://github.com/hnykda/wifi-heatmapper)
点个 star，看看 <https://wifi-heatmapper.danielalder.cz> 上的使用指南，
并在 macOS、Windows 或 Linux 上用原版桌面程序 —— 那才是正主，而且它能跑的
地方 Undamap 跑不了。

本移植所跟踪的上游版本、对应提交和同步流程记录在
[UPSTREAM.md](UPSTREAM.md)。该提交的上游源码原样保留在
[`reference/upstream/`](reference/upstream)（MIT，只读），这样任何时候都能
拿移植版和它的来源做比对。

## 移植了什么，怎么移植的

整个应用是按功能逐项移植过来的，没有裁剪：

| 页签 | 在这里做什么 |
| --- | --- |
| **平面图** | 平面图放在点阵底板上，点图测量，测点按信号着色并标出百分比，缩放平移（1×–8×，步长和上下限都一致），接入点标记带名称和备注、可拖到正确位置，提示语和空状态也一致 |
| **热力图** | 同样的图、同样的 IDW 插值（幂次 3，同样的半径规则）、同样的渐变色和每张图各自的固定/自动刻度，读数标签，单图 PNG 下载（含图例和说明） |
| **测点** | 同样的 23 列（默认显示 9 列）、排序、筛选、行内改名、Used 开关、批量使用/忽略/删除、每页 25 行、CSV 与 JSON 导出 |
| **设置** | 测什么（仅信号 / 信号和速率）、测速服务器及其检查清单、测试时长、UDP 测试、iperf3 高级参数、调查下载/复制/删除、接入点名称 |

调查文件与桌面版**逐字节兼容**：同样的字段、字段顺序和 2 空格缩进，
`meta.schemaVersion` 为 2，连宽松读取逻辑和全部历史迁移都一致（旧字段、
`iperfResults` → `iperfData`、"未测量"的 0 → null、旧的默认渐变）。桌面版
复制过来的调查能在这里打开，这里导出的也能在桌面版打开。

### 热力图渲染

上游用 WebGL 画热力图，再合成到 2D canvas 上。移植版用原生 C++
（`libheatmap.so`）**逐位复现**了这条管线，包括源码里看不见的那一步：因为
WebGL 缓冲保留 alpha、并以预乘 alpha 合成到白底上，每个像素都会蒙上一层淡淡
的白色（`alpha - alpha²`）。这一点是拿真实的 WebGL 实现验证出来的，复现在
`entry/src/main/cpp/napi/heatmap_render.cpp`；漏掉它颜色最多会差 64 级。

平面图+热力图的底图由这段原生代码按平面图的像素尺寸渲染，标签、标记、图例和
说明由 ArkUI 画在上面，下载的 PNG 包含整幅合成结果。如果原生渲染在某些设备上
返回空图（模拟器在部分调用下会这样），同一套算法会在 ArkTS 里以较低分辨率
跑一遍再放大，所以图永远不会是空白。

### 测速

鸿蒙没有 `iperf3` 可执行文件，所以移植版自己实现了 iperf3 控制协议
（`native/iperf`，复用本机 iperf3 测试应用的实现）：`-c/-p/-t/-R/-u`
语义一致，设置里的额外参数（`-b`、`-P`、`-l`、`-O`）也一致，给出的数字与
iperf3 的 JSON 输出相同。设置里的检查清单会把它识别为已安装的 iperf3。

## 编译与运行

需要：DevEco Studio 6/26 与 HarmonyOS 26 SDK，一台平板或二合一设备
（或对应的模拟器）。

```bash
hvigorw assembleHap          # 或：devecocli build
hdc install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc shell aa start -a EntryAbility -b com.undamap.app
```

模拟器接受未签名的调试包；真机需要在 `build-profile.json5` 里配置签名
（DevEco：*Project structure → Signing configs*）。

`build-profile.json5` 本身不在仓库里：DevEco 和 `devecocli signature generate`
会把密钥库口令明文写进去，里面的路径也是每台机器各自的。把仓库里的模板复制
一份，再填签名配置：

```bash
cp build-profile.json5.example build-profile.json5
```

### 模拟模式

与上游的 `WIFI_HEATMAPPER_MOCK=1` 一样，整个应用可以用合成读数运行
（在没 Wi-Fi 的模拟器上、或截图时很有用）：

```bash
hdc shell aa start -a EntryAbility -b com.undamap.app --ps mock true
```

顶栏会出现 **Mock data** 徽标，平面图页多出 **添加示例测点**，测量会产生编造
的信号值；测速也会返回合成的 iperf3 数字（和上游的 mock 一样），所以"信号和
速率"以及速率图在没有服务器的情况下也能用。该开关只在本次启动有效。

## 与桌面版的差异，以及原因

* **Wi-Fi 读数来自 `@ohos.wifiManager`。** 鸿蒙不提供噪声底，所以 `noise`
  为 `null`，信噪比图不可用 —— 与 Windows 上的情况完全相同。没有
  `ohos.permission.GET_WIFI_PEERS_MAC`（系统权限）时，系统可能返回随机化的
  BSSID。
* **测速是原生 iperf3 客户端**，不是 iperf3 命令行；见上文。
* **没有 sudo 口令行**（那是 macOS/Linux 专有），也没有 macOS 定位助手。
* **没有"使用统计"区块。** 桌面版会往自己的端点发送匿名计数；移植版根本没有
  遥测发送端，这块留着也只是一个改了没反应的开关，所以宁可不显示。
* **下载的热力图按屏幕分辨率合成**（底图是平面图的完整像素尺寸，合成后的
  PNG 是实际渲染的那一块），因为 ArkUI 的离屏画布在这个平台上画不出颜色映射
  图像。图像的其余部分 —— 边距、字体、图例、说明、标签 —— 都照桌面版来。
* **MCP 服务器、Docker/Linux/macOS/Windows 后端、官网和 e2e 测试没有移植**；
  它们属于桌面版。保留 `reference/upstream` 里的参考源码正是为了这个。
* **主题切换会重建界面**：ArkUI 不会因为读到新的调色板就重绘整棵组件树，所以
  切换主题时整个外壳子树会被替换（页面渲染两套外壳之一）。当前页签、调查和
  设置不会丢，因为它们存在 store 里；已打开的对话框会关闭。

## 数据与隐私

调查以纯 JSON 存在应用自己的沙箱里
（`/data/storage/el2/100/base/com.undamap.app/haps/entry/files/surveys`），
平面图图片放在旁边的 `media` 目录。不会向任何地方发送数据；除了你配置的
iperf3 服务器上的测速，没有任何网络流量。

内置示例（一套户型和 18 个测点的调查）在首次启动时复制一次，之后永远不会覆盖
你改动过的文件。

## 跟随上游更新

上游项目记录在 [UPSTREAM.md](UPSTREAM.md)，`scripts/sync-upstream.ps1` 会拉取
它并显示自移植提交以来的变化。该提交的参考源码保留在 `reference/upstream`。

[docs/port-feasibility.md](docs/port-feasibility.md) 记录移植距离上游还差多少
（目前已追平 1.0.0）、还剩哪些工作，以及已接受的界面偏差（D1–D9）——
改界面前应逐条对照这张表。

[docs/ui-parity-plan.md](docs/ui-parity-plan.md) 是界面本身的验收方案：如何在
相同视口宽度（1440×889）下测量桌面版的实时 DOM 与移植版的布局树、目前发现的
偏差及其代码原因、四级验收阈值，以及修复的先后顺序。测量脚本在
[`scripts/ui-parity/`](scripts/ui-parity/README.md)。

## 许可

MIT，与原作一致 —— 见 [LICENSE](LICENSE)。移植所依据作品的著作权归
Daniel Alder 所有；上游许可证原文保留在
[reference/upstream/LICENSE](reference/upstream/LICENSE)。
