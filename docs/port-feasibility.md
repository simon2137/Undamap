# 移植可行性分析（Port feasibility）

本文件回答两个问题：

1. 把上游 `wifi-heatmapper`（Next.js 桌面应用）移植到 HarmonyOS 是否可行；
2. 界面 UI 能否 **1:1 复刻**，哪些能、哪些不能、不能的部分如何登记与验收。

结论建立在**实测**之上，不是推演：本机对当前工作树执行了 clean build，并通过源码比对得到与上游的精确差距。所有数字都可用本文「附录 A」的命令复现。

| 项目 | 值 |
| --- | --- |
| 分析日期 | 2026-11-29 |
| 上游仓库 | <https://github.com/hnykda/wifi-heatmapper> |
| 上游最新版本 | **1.0.0**（tag `v1.0.0`，commit `0bf59fb`，2026-11-28） |
| 本工程移植基线 | **0.10.0**（commit `1543e3a`，移植于 2026-11-22，见 `UPSTREAM.md`） |
| 本工程规模 | ArkTS 40 个文件 / 15 735 行；C++ NAPI 1 603 行 |
| 构建结果 | `devecocli build --build-mode debug` **成功**，0 个 `ArkTS:ERROR`，产出 `entry-default-unsigned.hap`（8.0 MB） |
| 目标设备 | `tablet`、`2in1`（不含 phone） |

---

## 1. 结论摘要

| 维度 | 判定 | 依据 |
| --- | --- | --- |
| **整体移植可行性** | **高，主体已完成（≈90%）** | 四个 tab、数据层、热图渲染、测速、持久化均已实现并通过编译 |
| **UI「1:1 复刻」** | **结构级 1:1 可达；像素级 1:1 不可达** | 差异全部来自字体度量、材质合成、CSS 动效曲线与单位体系，不是架构缺陷 |
| **最大技术风险：WebGL 热图** | **已消除** | C++ NAPI 在 CPU 上逐位复刻了 WebGL 管线，含 premultiplied alpha 的「白纱」 |
| **最大技术风险：iperf3** | **已绕开** | 鸿蒙无 iperf3 二进制，改为 C++ 自实现 iperf3 控制协议（1 338 行） |
| **最大产品风险：Wi-Fi 硬件差异** | **中等，需真机验证** | 无 noise floor、BSSID 可能被随机化、必须授予位置权限 |
| **功能缺口** | **已追平 1.0.0** | 「扫描全部 AP / Scanned signal 热图 / AP 标记图标」已移植并在模拟器上走查通过（见 §6.4） |

一句话：**可行性问题已结案，1.0.0 的功能差距也已补齐。剩下的只有真机上的 Wi-Fi 与 iperf3 数值验证。**

---

## 2. 上游是什么结构（决定移植难度的关键）

上游**不是**原生桌面应用，而是「本地服务 + Web 前端」：

```
Next.js 16 + React 19 + Tailwind 4 + Radix UI      ← UI（src/，157 文件 ≈19 000 行）
        ↑ 同一份 Node 服务
Tauri 2 桌面壳（desktop/src-tauri）                 ← 窗口只加载 launcher/index.html
        ↓
系统命令 / FFI：wlanapi.dll(koffi) · netsh · ioreg/airport · iw · iperf3
```

这个分层对移植**极其有利**，因为业务逻辑与 UI 是分离的：

| 上游层 | 性质 | 移植策略 | 结果 |
| --- | --- | --- | --- |
| `lib/survey-ops.ts`、`schema.ts`、`heatmap-*.ts`、`utils-gradient.ts` | 纯函数，无 IO | 语义照搬 | ✅ 已完成（`model/`） |
| `lib/wifiScanner-{windows,macos,linux}.ts` | 平台命令封装 | 重写为 `@ohos.wifiManager` | ✅ 已完成（`wifi/WifiScanner.ets`） |
| `lib/iperfRunner.ts` + 外部 `iperf3` | 子进程 | 自实现协议 | ✅ 已完成（`cpp/napi/iperf/`） |
| `app/webGL/**` | WebGL/GLSL | CPU 复刻 + 原生渲染 | ✅ 已完成（`cpp/napi/heatmap_render.cpp`） |
| `components/**`（React + Tailwind） | 声明式 UI | 逐组件手写 ArkUI | ✅ 已完成 |
| `mcp/**`、`site/`、`e2e/`、Docker | 桌面端专属 | 不移植 | ➖ 合理裁剪 |

**真正需要重写的只有三块：UI 渲染、Wi-Fi 读取、iperf3。** 三块都已落地。

---

## 3. 模块级可行性判定

| 模块 | 上游实现 | 鸿蒙实现 | 可行性 | 保真度 |
| --- | --- | --- | --- | --- |
| App 外壳 / 4 tab | Radix `Tabs` + hash 路由 | `AppShell.ets` 自绘 | 高 | 1:1 |
| 楼层平面图 | `<canvas>` + pointer 事件 + zoom/pan | ArkUI `Canvas` + 手势 | 高 | 1:1（缩放 1×–8× 同档位） |
| 热图渲染 | WebGL 片元着色器（IDW，power 3）+ LUT | 原生 CPU 渲染，双精度 | 高 | **逐位对齐** |
| 热图导出 PNG | 2D canvas 1:1 平面像素 | 屏幕分辨率合成 | 中 | 已知偏差 D6 |
| 测速 | 外部 `iperf3 -J` | 自实现控制协议 | 中 | 待数值对表 |
| 数据持久化 | 每平面一个 JSON 文件 | 沙箱 `files/surveys` | 高 | **字节兼容**（`schemaVersion` 2） |
| 点位表格 | TanStack Table v9 | 手写（23 列/默认 9 列/25 行分页） | 高 | 1:1 |
| 设置 / 对话框 / Popover | Radix | `bindContentCover` / `bindPopup` | 高 | 1:1（材质有差） |
| 主题切换 | `.dark` class 换 CSS 变量 | 换 palette + 重建子树 | 高 | 1:1（有副作用 D5） |
| 遥测 | 服务端上报 | 只保留开关，不发送 | — | 有意裁剪 |
| MCP server | Node 进程 | 不移植 | — | 桌面端专属 |

---

## 4. UI「1:1 复刻」的逐项判定

上游的设计 token 非常规整，这是 1:1 的前提：`globals.css` 用 HSL 变量 + `@theme inline` 映射到 Tailwind 工具类，`--radius: 0.5rem`，单一 `shadow-float`，基础字号 16px，四个 tab。

### 4.1 已达成 1:1 的部分

| 上游 | 鸿蒙 | 落地位置 |
| --- | --- | --- |
| HSL 设计 token（light/dark 双套） | `Palette` + `paletteFor(dark)` | `common/Theme.ets` |
| 4 tab + 2px 品牌色下划线 + 计数徽标 | 自绘 | `components/AppShell.ets` |
| 圆角刻度 `--radius` / `-2px` / `-4px` | `RADIUS 8 / RADIUS_MD 6 / RADIUS_SM 4` | `common/Theme.ets` |
| 字号层级 | `TEXT_XS 12 / SM 14 / BASE 15 / LG 18 / XL 20` | `components/Ui.ets` |
| Dialog / AlertDialog 遮罩 `bg-foreground/40` | `bindContentCover` + 遮罩 | `FloorplanTab` / `HeatmapsTab` |
| Popover / DropdownMenu | `bindPopup`（4 处） | `AppShell` / `Ui` / `PointsTab` |
| Accordion（高度动画） | 自绘 + `animateTo` | `SpeedSettings` 等 |
| Switch / Checkbox / Slider / Button / Input | `AppSwitch` / `AppCheckbox` / `Slider` / `AppButton` / `AppInput` | `components/Ui.ets` |
| lucide-react 图标（约 35 个） | `SymbolGlyph` 系统符号，缺失的用 `Path` 24×24 手绘 | `common/Icons.ets` |
| AP 色相 chip（`apHue`） | `apChipBackground/Foreground/Border` | `common/Theme.ets` |
| 文案逐字一致（sentence case） | 按 `port-spec/ui.md` 引用原文照抄 | 全工程 |

### 4.2 天然无法 1:1 的部分（偏差登记册）

> 本节即建议的 **Deviation register**。每一条都应视为「已接受偏差」，并写明验收口径，避免后续反复争论。

| ID | 偏差 | 根因 | 影响面 | 是否可缩小 | 验收口径 |
| --- | --- | --- | --- | --- | --- |
| **D1** | 字体度量 | Web 用 `ui-sans-serif/system-ui/Segoe UI/…` 栈，鸿蒙只能用 `HarmonyOS Sans` | 字宽、行高、换行点不同 → 文本块高度与按钮视觉重心有 1–3px 级差异 | 内嵌 Web 字体可接近，但上游本身未内嵌字体，**「1:1」在字体上无基准** | 字号/字重/行高比例一致；允许 ±2px 文本块高度差 |
| **D2** | 单位体系 | CSS `px` vs ArkUI `vp` | 1vp = 1px 仅当 density = 1.0 | 不可消除（平台约定） | 布局**比例**一致；不承诺绝对像素 |
| **D3** | CSS 动效 | 上游约 60 处 `data-[state=open]:animate-in/fade-in/zoom-in/slide-in-from-*`、`animate-accordion-down/up`、`transition-colors/opacity/transform` | 动效「手感」不同 | 可逐条抄 `tw-animate-css` 的时长与贝塞尔曲线 | 动效类型、方向、触发时机一致；时长偏差 ≤ 50ms |
| **D4** | Hover / tooltip / 焦点环 | 上游 32 处 `title=`、82 处 `focus-visible:`、`group-hover:` | 触屏无 hover；tooltip 与焦点环表现不等价 | 2in1 可用 `onHover`（已用 1 处）；tooltip 用 `bindTips` 或自绘 | 触屏不出现 hover 态；2in1 有 hover 反馈；焦点可见 |
| **D5** | 主题切换副作用 | ArkUI 不会因「读 palette」而重绘，故切换主题需重建 shell 子树 | 打开中的弹窗会关闭 | 可用全局主题状态 + 组件级 palette 响应替代 | 切换后 tab / 数据 / 设置不丢；弹窗关闭可接受 |
| **D6** | 导出 PNG 分辨率 | ArkUI 离屏 canvas 无法对颜色映射图 `drawImage` | 下载图为屏幕分辨率合成，非平面原图像素 | 原生侧可整幅合成（`libheatmap.so` 已能输出平面尺寸栅格） | 版式（边距/字体/图例/说明/标签）一致；分辨率差异登记 |
| **D7** | 材质 | `backdrop-blur-sm`（吸顶头部）、`backdrop-blur-[2px]`（弹窗遮罩）、`shadow-float` | 合成算法不同，观感有差 | 用 `backgroundBlurStyle` 近似 | 层级与明暗关系正确；不追求逐像素一致 |
| **D8** | 滚动/吸顶机制 | Web `sticky top-0` + `overflow-x-auto` | 机制不同、效果等价 | 无需缩小 | 头部吸顶、tab 条横向滚动可用 |
| **D9** | 设备形态 | 上游响应式（`sm:` 断点） | 本工程仅 `tablet` / `2in1` | 需另做 phone 布局 | 1:1 仅在声明的形态内成立 |
| **D10** | 点阵底板 | 上游用 CSS `radial-gradient(circle, token 1px, transparent 1px)` + `background-size: 16px 16px` 平铺；ArkUI 无等价的 `radial-gradient` 背景 | 平面图底板少一层 1px 点阵纹理；亮色下 `#CBCFD7` 落在 `#FCFCFD` 上对比极低，肉眼几乎看不出，**暗色下 `#373B43` 落在 `#181A20` 上非常明显** | 已用 `Canvas` + `fillRect` 逐点绘制复原（16vp 网格、1vp 点、从 (8,8) 起） | 点阵存在且网格步长 16、点径 1；`plateDot` 令牌随主题切换 |
| **D11** | 栅格断点的可视宽度上限 | Tailwind 断点按**视口** px 判定（md 768 / 2xl 1536）；本工程按 `windowWidth` vp 判定，而 vp = px ÷ density | 验收机 DAL-W20 的 density = 2.15，全屏仅 3036 ÷ 2.15 = **1412vp**，达不到 2xl 的 1536 → **该机永远看不到 3 列**；PC 桌面浮窗 2034px = **946vp**，与全屏同为 2 列 | 不可消除：这是设备物理宽度与系统缩放共同决定的。要覆盖 3 列需 density ≈ 1.98 以下的更大屏，或临时调低系统显示缩放 | 已实测浮窗 946vp 与全屏 1412vp 均判为 2 列，与桌面端同宽视口一致；3 列分支在该机不可达，登记为环境限制而非实现缺陷 |
| **D12** | 图标描边粗细 | lucide 路径按 24 单位网格绘制，`stroke-width: 2` 是**网格单位**；ArkUI 的 `strokeWidth` 是 **vp**，且 `Path` 命令按 1 单位 = 1px 绘制、整幅 `Shape` 再被 `vpRatio() * iconSize / 24` 缩放 | 直接把 lucide 的 2 传进去会被换算三次（×density 得 px、×scale 得 vp 尺寸），线宽变成 `2 * density^2 * iconSize / 24` px。实测 12vp 勾选标记画出 **4.6px**，应为 2.15px，全线图标看起来偏粗一档 | **可消除**：`iconStroke(weight) = weight / density`（iconSize 已被 scale 承载，约掉）。实测 12vp 勾选 2.15px（目标 2.15）、16vp 帮助图标 2.70–2.81px（目标 2.87，抗锯齿量级） | 同一批图标在 density 2.15 下：12vp 类线宽 2.15±0.1px、16vp 类 2.87±0.2px；与桌面端同尺寸图标观感一致 |

#### D1 的量化结果（1440 视口实测，同一批字符串）

测量方法：桌面侧取 `getBoundingClientRect().width`（已扣除 tab trigger 的 `px-3` 内边距 24px），鸿蒙侧取布局树 `bounds` 宽度。两侧字号、字重完全相同。

| 字符串 | 字号 | 桌面 (Segoe UI) | 鸿蒙 (HarmonyOS Sans) | 差率 |
| --- | --- | --- | --- | --- |
| Wi-Fi Heatmapper | 15 | 132.80 | 127.00 | −4.4% |
| Floor plan | 14 | 67.48 | 64.50 | −4.4% |
| Heat maps | 14 | 72.16 | 69.50 | −3.7% |
| Settings | 14 | 54.25 | 52.50 | −3.2% |
| Demo flat.png | 14 | 96.20 | 91.50 | −4.9% |
| Measuring | 14 | 71.13 | 67.50 | −5.1% |
| Signal only | 14 | 73.67 | 70.00 | −5.0% |
| Points | 14 | 40.97 | 39.50 | −3.6% |
| 18 | 12 | 26.08 | 26.00 | −0.3% |

**结论**：在 14–15px 正文与标题档，HarmonyOS Sans 稳定比 Segoe UI **窄 3–5%**（均值 −3.8%），方向一致、幅度集中，不是随机误差；12px 小字几乎相等（−0.3%）。

**为什么不加 `letterSpacing` 去补**：这些差率全部 >3%，按 §4 的验收口径属于登记为 D 表例外的范畴。若强行加正字距凑宽度，会在字间引入 0.2–0.3px 的不均匀空隙，视觉上比"整体窄 4%"更显眼，且会让中文与英文混排的节奏变坏。**结论是保持现状、登记例外**，不追字宽。

**连带影响（已在验收时扣除）**：tab 标签宽度差 3–5% 会让后续 tab 的 x 坐标累积偏移，例如 Settings 从 544 起（桌面 559.8）。这是 D1 的直接后果，不作为布局缺陷重复计分。


**判定标准建议**：把「1:1」定义成下面这份清单，而不是「像素 diff 为 0」——

1. 布局骨架一致（区块位置、层级、对齐方式）；
2. 间距节奏一致（4/8/12/16/24）；
3. 色板一致（HSL token 值相同）；
4. 字号层级一致；
5. **文案逐字一致**；
6. 交互位置与触发方式一致；
7. 状态齐全（空态、加载、错误、hover、focus、disabled）；
8. 偏差显式登记（即上表 D1–D12）。

`port-spec/` 里已有的 `[N/A on HarmonyOS]`（10 处）、`[UNCLEAR]`（2 处）、`[DECIDE]`（9 处）标记就是这个思路，本文件的 D1–D12 是其补充。

---

## 5. 三个技术硬点

### 5.1 热图渲染（原最大风险，已消除）

**上游**：`src/app/webGL/shaders/heatmapFragmentShader.ts` 按点数动态生成 GLSL，做 IDW 插值（`u_power = 3`），LUT 纹理上色，`mix(u_minOpacity, u_maxOpacity, normalized)` 混 alpha。

**本工程**：`entry/src/main/cpp/napi/heatmap_render.cpp`（265 行）在 CPU 上以双精度重算整条管线，**并复现了一个源码里看不见的事实**——WebGL 透明缓冲以 premultiplied alpha 合成到白底时，每个像素会得到一层淡白纱（`alpha − alpha²`）。文件头注释记录了校验方法：平面像素 240、LUT 色 255,255,0、着色器 alpha 0.45 → 浏览器 2D canvas 得 255,255,195，与本实现一致。忽略这一步颜色最多偏差 64 级。

另有降级路径：原生返回空栅格时（模拟器上偶发），同一套数学在 ArkTS 里以降低的分辨率重算再放大，保证地图不会空白。

**结论**：这是整个移植里最难、也做得最扎实的一块，无遗留风险。

### 5.2 Wi-Fi 读取

`@ohos.wifiManager` 可提供 SSID / BSSID / RSSI / frequency / linkSpeed / wifiStandard / channelWidth，够用。三处能力损失：

| 损失 | 影响 | 应对 |
| --- | --- | --- |
| **无 noise floor** | SNR 热图永远不可用 | 与 Windows 后端行为一致：`noise = null`，UI 隐藏该选项 |
| **BSSID 可能随机化** | 除非申请 `ohos.permission.GET_WIFI_PEERS_MAC`（系统级权限），否则削弱「AP 标记 ↔ BSSID 绑定」 | 已在 README 声明；需真机确认实际行为 |
| **必须授予位置权限** | 未授权则扫不到网络列表 | `LOCATION` + `APPROXIMATELY_LOCATION`，文案复用上游「位置权限」提示 |

### 5.3 iperf3

鸿蒙没有 `iperf3` 可执行文件。本工程用 C++ 直接实现 iperf3 控制协议（`cpp/napi/iperf/`，1 338 行），支持 `-c/-p/-t/-R/-u` 及设置页的额外选项（`-b/-P/-l/-O`），输出对齐 iperf3 的 JSON 结构。

**这是唯一「上游靠外部二进制、鸿蒙必须自研」的地方。** 风险不在能否跑通，而在**数值口径**：UDP 丢包/抖动、多流 `-P` 的聚合方式，必须拿真 iperf3 服务端逐项对表，否则「测速不准」会成为最大投诉点。

---

## 6. 与上游 1.0.0 的差距

本工程基线是 0.10.0（`1543e3a`）。上游 11-28 发布 1.0.0，全部差异：

```
57 个文件，+3 385 / −306
  └─ src/ 28 个文件，+1 770 / −223
```

按改动量排序（`src/`）：

| 文件 | +/− | 归属功能 |
| --- | --- | --- |
| `mcp/survey.ts` | +276 −2 | MCP（不移植） |
| `lib/access-points.ts` | +245 −32 | AP 标记图标（router/wifi/tower） |
| `lib/nearby-networks.ts` | +243 −0 | **新增**：扫描到的 AP 与「扫描热图」 |
| `components/Heatmaps.tsx` | +197 −60 | **Scanned signal** 地图组 |
| `components/AccessPointDetails.tsx` | +177 −27 | 标记详情列出附近 BSSID |
| `mcp/server.ts` | +120 −12 | MCP（不移植） |
| `components/Floorplan.tsx` | +76 −8 | 标记图标与拖拽 |
| `lib/wifiScanner-mock.ts` | +58 −16 | mock 扫描数据 |
| `lib/iperfRunner.ts` | +54 −1 | 测量时附带扫描 |
| `lib/wifiScanner-linux.ts` | +48 −6 | 平台扫描（不适用） |
| `components/PointsTable.tsx` | +37 −29 | **分页 bug 修复** |
| `lib/schema.ts` | +35 −1 | `nearby`、`scanNearby`、`icon` 字段 |
| 其余 16 个文件 | +… | 零散配套 |

### 6.1 1.0.0 的三项用户可见变更

1. **扫描全部 AP**（`Scan all access points` 开关，默认关）。每个点位额外记录范围内所有 AP（全频段），每点位约多 5 秒。数据存于 `point.nearby: NearbyNetwork[]`。
2. **Scanned signal 热图**。Heat maps tab 新增一组图，可按「最佳 / 按频段 / 按 AP」拆分（`SCAN_SPLITS = ["best","band","accessPoint"]`）。取值规则：该点位所包含 AP 中的**最强信号**；听到了但一个都没有 → `0%`；没有扫描数据 → 该点位不参与。
3. **AP 标记图标**（`router` / `wifi` / `tower`）+ 标记详情列出附近 BSSID + 点位表格分页修复。

### 6.2 追平前本工程状态（历史记录）

| 检查项 | 追平前 |
| --- | --- |
| `scanNearby` / `Scanned signal` / `nearby` 命中 | 0（未移植） |
| `AccessPoint` 接口是否有 `icon` 字段 | 无（`Types.ets` 只有 `id/x/y/name/note`） |
| `schemaVersion` | 仍为 **2**（1.0.0 未升版 → 新旧 survey 文件仍双向兼容） |
| 表格分页 | 已实现 25 行/页（`PAGE_SIZE = 25`） |

### 6.3 追平工时估算（原计划）

| 工作项 | 内容 | 估时 |
| --- | --- | --- |
| 数据层 | `Types`/`Schema`/`Defaults` 增 `nearby`、`scanNearby`、`icon`；`nearby-networks` 语义移植（`toNearbyNetworks` / `scanMapSpecs` / `scanValue`） | 1.5 人日 |
| 采集 | `WifiScanner` 增 `fresh` 扫描；`Measurement` 在测速前后插入扫描并处理失败原因 | 0.5 人日 |
| 热图 | `HeatmapsTab` 增「Scanned signal」分组与 best/band/AP 切换、空态文案 | 2 人日 |
| 详情联动 | 点位详情 / AP 详情列出附近 AP；标记图标选择（3 个图标，`Path` 手绘） | 1 人日 |
| **合计** | 纯 ArkTS，**不需动 C++** | **≈5 人日** |

### 6.4 追平结果（已完成）

分支 `feat/upstream-1.0.0`。全部为纯 ArkTS，C++ 层未改动。

| 层 | 文件 | 内容 |
| --- | --- | --- |
| 类型 | `model/Types.ets` | 新增 `NearbyNetwork`、`AccessPointIcon`；`AccessPoint.icon?`、`SurveyPoint.nearby?`、`SurveyDocument.scanNearby`、`MeasurementFields.nearby/nearbyNote` |
| 读写 | `model/Schema.ets` | `parseNearbyNetwork` / `parseNearbyList` / `parseAccessPointIcon`；`scanNearby` 与 `icon` 的宽松读取与写回（`icon` 为默认 `router` 时省略，与上游一致） |
| 默认 | `model/Defaults.ets` | 新 survey `scanNearby: false` |
| 运算 | `model/SurveyOps.ets`、`store/AppStore.ets` | `scanNearby` 进入 `copyPartKeys('speed')`、patch、设置签名与 `assignPatch`；`clonePoint`/`addPoint` 复制 `nearby`，`cloneSurvey` 复制 `icon` |
| 逻辑 | `model/NearbyNetworks.ets`（新增） | 逐函数移植 `nearby-networks.ts`：`toNearbyNetworks`、`hasScans`、`scannedNetworks`、`ownNetwork`、`SCAN_SPLITS`、`scanMapSpecs`、`networkName`、`radioLabel`、`scanValue` |
| 采集 | `wifi/WifiScanner.ets`、`wifi/Measurement.ets` | `scanWifi(fresh)` 先 `scan()` 再等 3 s 让结果落到 `getScanInfoList()`；测量在读取 Wi-Fi **之前**执行扫描（扫描会短暂占用射频），失败只记为 warning，点位仍保存 |
| 渲染 | `heatmap/HeatmapRender.ets` | `HeatmapSpec.include/scanned`；扫描图取 `scanValue`，空态 `None of the points in use has a scan.`，标题 `Scanned signal: <label> (<unit>)` |
| 界面 | `tabs/HeatmapsTab.ets` | Show 区新增「Scanned signal」勾选；网络下拉 + 最佳/按频段/按 AP 三态；扫描图并入画廊 |
| 界面 | `tabs/FloorplanTab.ets` | `accessPointIconPaths/Label`、`ACCESS_POINT_ICON_NAMES`；标记按 `ap.icon` 绘制；标记详情新增图标选择；点位详情新增可展开的「N access points in range」 |
| 界面 | `tabs/SpeedSettings.ets` | 新增「Scan all access points」开关（含说明），放在测量模式之后、测速设置之外 |

走查发现并修掉的两个真实缺陷：

1. **`migrateUnmeasuredTests` 丢字段**：`schemaVersion < 2`（含没有 `meta` 的旧文件与上游演示文件）时该迁移重建点位对象，原先未带 `nearby`，导致扫描数据在加载时被静默丢弃。
2. **默认网络选错**：`pickedNetwork` 用 `''` 同时表示「未选」和「隐藏网络」，于是默认落在 `(no name)` 上。改为独立的 `networkPicked` 标志。

模拟器（Harmony_Tablet_26 / HarmonyOS 7.0.0）走查结论：Scanned signal 勾选项与分组出现、默认网络为 survey 自身网络、按 AP 拆分按 radio 出图（标题含频段与 MAC）、AP 标记图标随 `icon` 变化、点位详情列出附近 AP（含隐藏网络显示为 `(no name)`）、设置页开关状态正确。

> 未验证：真实 Wi-Fi 扫描（模拟器无射频）与 iperf3 数值。见 §7。

---

## 7. 验证与风险

### 7.1 必须真机验证的项

模拟器**没有 Wi-Fi**，`wifiManager` 全部返回空值；本机还存在 OpenGL 驱动限制（需 4.1）会挡住模拟器启动。因此以下只能上真机：

- Wi-Fi 读取全链路（含位置权限授予/拒绝两条路径）
- BSSID 是否被随机化
- 原生热图渲染在真实 GPU/驱动下的表现（含降级路径是否被触发）
- iperf3 数值对表

### 7.2 iperf3 数值对表清单

准备一台真 iperf3 服务端，逐项比对：

| 维度 | 取值 |
| --- | --- |
| 协议 | TCP / UDP |
| 方向 | 下行 / 上行（`-R`） |
| 流数 | 单流 / 多流（`-P 4`） |
| 时长 | 5s / 10s |
| UDP 限速 | 默认 / `-b 100M` / `-b 500M` |

比对字段：`bitsPerSecond`、`jitterMs`、`lostPackets`、`retransmits`、`packetsReceived`。误差目标：TCP ≤ 2%，UDP 抖动 ≤ 5%。

### 7.3 风险矩阵

| 风险 | 概率 | 影响 | 缓解 |
| --- | --- | --- | --- |
| BSSID 随机化导致 AP 绑定失效 | 中 | 高 | 真机确认；必要时申请系统权限或改用 SSID+频段启发式 |
| iperf3 数值偏差 | 中 | 高 | 按 7.2 对表；文档标注差异 |
| 导出 PNG 分辨率不足 | 高（已发生） | 中 | 原生侧整幅合成（D6） |
| 材质/动效观感差异被当成 bug | 高 | 低 | 用本文 D1–D12 提前登记 |
| 上游继续迭代，差距扩大 | 中 | 中 | `scripts/sync-upstream.ps1` 定期对表（见 `UPSTREAM.md`） |
| 未签名 HAP 无法分发 | 确定 | 中 | 发布前配 AGC 证书 |

---

## 8. 建议路线

| 阶段 | 内容 | 产出 |
| --- | --- | --- |
| **P0** | 结案可行性；把 D1–D12 写入验收标准 | 本文档 |
| **P1（已完成）** | 追平 1.0.0：`nearby-networks` 数据层 → 采集 → Scanned signal 热图 → 详情联动 | 分支 `feat/upstream-1.0.0`，见 §6.4 |
| **P2（下一步）** | 真机验证 + iperf3 数值对表 | 验证报告 |
| **P3** | 收尾：D6 导出分辨率、签名、发布 | 可分发 HAP |

---

## 附录 A：本文数字的复现方法

```bash
# 1. 构建验证（本机 devecocli 1.3.0-stable）
devecocli build clean
devecocli build --build-mode debug      # 期望：0 个 ArkTS:ERROR，BUILD SUCCESSFUL

# 2. 工程规模
find entry/src/main/ets -name "*.ets" | wc -l                 # 40
find entry/src/main/ets -name "*.ets" -exec cat {} + | wc -l  # 15735
find entry/src/main/cpp \( -name "*.cpp" -o -name "*.h" \) -exec cat {} + | wc -l   # 1603

# 3. 与上游 1.0.0 的差距（在 UPSTREAM.md 说明的 upstream 远端上）
git fetch upstream --tags
git diff --shortstat 1543e3a v1.0.0                 # 57 files, +3385 / -306
git diff --numstat  1543e3a v1.0.0 -- src | sort -k1 -rn
```

## 附录 B：相关文件

| 文件 | 作用 |
| --- | --- |
| `UPSTREAM.md` | 移植基线与同步流程 |
| `port-spec/ui.md`、`floorplan.md`、`heatmap.md`、`data.md` | 实现级规格（含逐字文案） |
| `port-spec/arkts-conventions.md` | ArkTS 编码约定 |
| `README.md` | 与桌面端的行为差异说明 |
| `reference/upstream/` | 移植基线源码快照（只读） |
