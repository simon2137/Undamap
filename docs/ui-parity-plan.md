# UI 复刻验证计划

本文回答一个问题：**怎么证明鸿蒙版与桌面版 1.0.0 在界面上是同一个界面**，以及按什么顺序把现有偏差磨掉。

上一轮（`docs/port-feasibility.md` §6.4）追平了 1.0.0 的**功能**。这一轮要处理的是**结构与视觉**。结论先说：现在的差异不是"看起来差不多"的主观判断问题，而是可以量化、可以复跑、可以逐条验收的工程问题——因为桌面版把界面通过 `http://127.0.0.1:<port>/` 暴露出来，可以直接取到活体 DOM 的每一个矩形。

---

## 1. 为什么"1:1"以前做不到，现在可以

| 以前 | 现在 |
| --- | --- |
| 只能人眼看两张截图，说不出差在哪、差多少 | 桌面侧用 Playwright 读 `getBoundingClientRect()` 与 `getComputedStyle()`；鸿蒙侧用 `devecocli ui layout --format json` 读布局树 |
| 两侧视口宽度不同（1280 vs 1440），差异混着缩放，无法归因 | 把对照视口固定成 **1440×889**（桌面窗口可调，平板内容区正好是 1440×889 vp），宽度从变量里消掉 |
| 差异记在文档里，改完不知道有没有改好 | 每次改完重跑三个脚本，出同一张对比表，数值自己说话 |

关键一步是**把视口对齐**。桌面版是 Tauri 套 WebView2，UI 就是同一套 Next.js 页面，窗口内容区默认 1280×860（`desktop/src-tauri/src/main.rs:552`），但可以拉大；页面内容列上限 `max-w-[1440px]`。平板模拟器物理分辨率 2880×1920、密度 2.0，内容区 1440×917 vp（减掉 43vp 状态栏后 1440×889）。所以：

> **桌面 1440×889 CSS px  ⇄  鸿蒙 1440×889 vp**

这不是近似，是同一个布局宽度。实测验证：Settings 页 1024 宽的居中列，两侧正文都从 **x=208** 开始，控件列都从 **x=520** 开始，一模一样。而按桌面默认 1280 宽比，桌面是 128、鸿蒙是 208——差出来的 80 纯粹是视口宽度，不是缺陷。

**单位约定**：1 vp 与 1 CSS px 在这里可以直接相减（两者都是密度无关的逻辑像素），所以下文所有差值单位写"vp/px"，两个数可以直接比。

---

## 2. 度量协议（可复跑）

三个脚本在 `scripts/ui-parity/`，只做测量，不改界面。

### 2.1 桌面侧基准

```bash
# 1) 启动已安装的 1.0.0（D:\Program Files\WiFi Heatmapper\wifi-heatmapper.exe）
# 2) 找到它这一轮的服务端口（随机分配，归 node 进程所有）
#    Get-NetTCPConnection -State Listen | ? LocalAddress -eq '127.0.0.1'
# 3) 采集
PLAYWRIGHT_CORE=<...>/node_modules/playwright-core \
PLAYWRIGHT_CHROMIUM=<...>/ms-playwright/chromium-1223/chrome-win64/chrome.exe \
node scripts/ui-parity/measure-desktop.mjs --port 14140
```

产出 `.cache/ui-parity/desktop-<tab>.json`（几何+样式）与 `desktop-<tab>.png`（整页截图），四个页签各一份。默认视口 1440×889，可用 `--width/--height` 改。

脚本用**真实鼠标点击**切页签：Radix 的 `TabsTrigger` 只认 pointer 事件，`element.click()` 不会触发切换（这一点踩过，四个页签都采成同一页）。

### 2.2 鸿蒙侧基准

```bash
DEVECOCLI=<...>/devecocli.cmd node scripts/ui-parity/measure-harmony.mjs --tab 1
```

`--tab 0..3` 会先点该页签再采集。产出 `.cache/ui-parity/harmony-tab<N>.json` 与截图。

两个必须知道的坑：

- **`bounds` 是 `[left, top, right, bottom]` 物理像素**，不是 `[x, y, w, h]`。脚本已按密度换算成 vp 的 `{left, top, width, height}`，并保留原始物理值便于核对。
- **窗口 id 每次重启都变**。脚本每次都重新查 `ui window list`，不要缓存。
- 截图必须用 `.jpeg` 后缀：`snapshot_display -f x.png` 会直接报 `suffix must be .jpeg`。

### 2.3 对比

```bash
node scripts/ui-parity/compare.mjs --all --threshold 3 --out .cache/ui-parity/report.md
```

按文本内容配对两侧节点，输出 `dx`（左对齐或右对齐取较小者）、`dW`、`dH`、`dyTop`。

**这个脚本是筛查器，不是判据。** 它有两类已知误报，读报告时必须自己判断：

1. 桌面 `title=` / `aria-label`（如 "Dark theme"、"Zoom in (+)"、"Enlarge"）不是渲染文本，鸿蒙侧不会有对应文字节点——这是**正确的**，不是缺失。
2. 同一段文字两侧拆分方式不同（桌面把 "Survey points" 和徽标渲染在同一个 trigger 里，`textContent` 出来是 "Survey points18"）。脚本已做去数字/去标点归一化，但重复条目（如每个点一个 "Rename this point"）仍需人工忽略。

真正的判据是下面第 4 节的验收门槛，由人工按表核对。

---

## 3. 已确认的结构与视觉偏差

以下全部是**同视口（1440×889）实测**，即排除视口宽度后的真实缺陷。按严重程度排序。

### S1 · 热图区宽度塌陷 —— 结构性，最严重

| | 桌面 | 鸿蒙 |
| --- | --- | --- |
| 侧栏 | `[24,205,256,596]` | 256 vp ✓ |
| 热图容器 | `[304,205,**1112**,796]` | `[304,246.5,**534**,369.5]` |

鸿蒙的热图只有可用宽度（1440-24-256-24=1136）的 **47%**，且高度按 4:3 缩小到 369.5。

**根因**（`entry/src/main/ets/tabs/HeatmapsTab.ets:1408`）：

```ts
.width('48%')          // 鸿蒙：写死百分比
.margin({ bottom: 16, right: '2%' })
```

而上游 `src/components/Heatmaps.tsx:921` 是：

```tsx
"grid gap-5",
wanted.length <= 1 ? "grid-cols-1" : "md:grid-cols-2 2xl:grid-cols-3"
```

即：**只有一张热图时占满整行**；多张时按容器列宽均分，不是按百分比。1440 视口下 `2xl`（≥1536）不触发，所以是 2 列。

**修复**：把 `Flex` + `width('48%')` 改成按数量的列数——`count<=1` 用 `width('100%')`，否则 `width('calc((100% - 20) / 2)')` 等价写法（ArkUI 用 `layoutWeight(1)` 配 Row 更稳）。验收：单图宽度 = 1112 ±2vp。

### S2 · 品牌 logo 二次缩放 —— 视觉最明显

放大对照（`cmp-logo3.png`）可见：鸿蒙侧 logo 明显更大、图形溢出 24×24 框、且位置偏上。

**根因**（`entry/src/main/ets/components/Ui.ets:142`）：

```ts
Shape() { /* Path 命令已经是 vp 坐标，M4.5 12.5 … */ }
  .width(this.iconSize)      // 24
  .height(this.iconSize)
  .scale({ x: vpRatio() * this.iconSize / 24, y: ... })   // 再乘一次密度
```

`Path().commands()` 里的数字按 vp 解释，`Shape` 的宽高也已是 24vp，此时再 `.scale(density)` 等于把 24 放大到 48。同一文件第 116-120 行的注释说明作者曾经为了"让 dot 跟弧线同网格"改用 Path，但 `scale` 遗留下来了。

**修复**：删掉 `.scale(...)`（或改成 `scale({x:1,y:1})`）。验收：logo 外接框 24×24，弧线端点与桌面 SVG 逐点重合（可放大截图目测）。

### S3 · 页签活动下划线缺失/不可见

桌面：`::after` 是 `width: 67.48px, height: 2px, bottom: 0, background: rgb(109,84,207)`，即文字宽度、2px、贴头部底边、品牌紫。鸿蒙 `tabItem` 已有 `Row().height(2).borderRadius(1).backgroundColor(brand)`，但截图（`cmp-header.png`）里看不到。

**根因待定**，两个候选：`Stack({alignContent: Alignment.Bottom})` 里那个 2px `Row()` 没有宽度约束，被压成 0；或者被 `padding({left:12,right:12})` 裁掉。需要一次最小复现：给 `Row()` 加 `.width('100%')` 后重测。

**验收**：活动页签下划线可见，宽度 = 文字宽度 ±2vp，2vp 高，贴底。

### S4 · 日期时间格式不符

| | 桌面（实测） | 鸿蒙（实测） |
| --- | --- | --- |
| Last measured | `10月25日, 18:12` | `10/25/2026, 6:12:45 PM` |

桌面 `src/components/layout/SurveyBar.tsx:12` 的 `measuredAt()` 规则很具体：

```ts
const time = d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });   // 无秒
if (d.toDateString() === now.toDateString()) return time;                        // 今天：只给时间
const date = d.toLocaleDateString([], { day:"numeric", month:"short",
  ...(d.getFullYear() !== now.getFullYear() && { year: "numeric" }) });          // 非今年才带年
return `${date}, ${time}`;
```

鸿蒙 `entry/src/main/ets/model/Format.ets:279` 直接 `toLocaleString()`，于是出现秒、带年份、12 小时制。

**修复**：照抄 `measuredAt()` 的三条规则（今天只时间 / 同年省略年 / `2-digit` 时+分）。同处还有 `PointsTab.ets:1321`、`HeatmapRender.ets:640` 用裸 `toLocale*`，一并按上游对应实现改。

### S5 · 平台专属文案（已核实：处理正确，需登记为例外）

桌面 Settings 页有 `No sudo password needed here: Windows reads the signal without it.`（`SettingsEditor.tsx:96`，仅当 `status.desktopApp && !needsSudo` 时出现）。

**已核实**：鸿蒙侧**没有**渲染这句（全量检索 `entry/src/main/ets` 无 "Windows reads" / "No sudo password" 命中）。这是**正确**的——鸿蒙版没有 sudo 概念，README 已声明"无 sudo 密码行"。因此在 Settings 的"Scan all access points"下方，桌面比鸿蒙多一段文字，属**合法平台差异**，应写进 D 表例外，而不是当缺陷修。

但同类风险仍需清查：上游有大量按 `status.docker` / `status.mockMode` / `macosHelper` / `platform` 分支的文案。已检索到 `docker` / `Docker` 出现在 `AboutDialog.ets` 与 `ReportProblemDialog.ets`——那是介绍上游工程形态的说明文字，需人工确认在鸿蒙语境下是否仍成立（"这个应用也能跑在 Docker 里"对鸿蒙用户无意义）。

**判据**：主界面（四个页签 + survey bar）不得出现 `sudo`、`Windows`、`macOS`、`Docker`、`iw`、`wdutil`、`netsh`；About / 报告问题弹窗内的说明性提及可保留，但需逐句确认语义仍成立。

### S6 · 头部图标与右侧锚定

| 元素 | 桌面（1440 视口） | 鸿蒙 |
| --- | --- | --- |
| 主题按钮 | `[1296,10,36,36]` | `Row [1296,48,36,36]` |
| About | `[1336,10,36,36]` | `Row [1336,48,36,36]` |
| GitHub | `[1376,8,40,40]` | `Row [1376,46,40,40]` |

桌面主题/About 是 **36×36**、GitHub 是 40×40；鸿蒙三个统一 40×40。距右边缘：桌面 GitHub 右边界 1256（1440-184），鸿蒙 1416（1440-24）。注意桌面头部内容有 `max-w-[1440px]` 内边距 24，1440 视口下正好贴满，所以右侧应为 1440-24-40=1376 ✓——这一项**鸿蒙是对的**，差异只在 36 vs 40 的按钮尺寸。

**修复**（已完成，`6a0fa37`）：主题/About 按钮 36×36，图标 16。验收（1440 视口实测）：`[1296,10,36,36]` 与 `[1336,10,36,36]`，GitHub `[1376,8,40,40]`。鸿蒙侧 x 坐标 1296/1336/1376 与宽度 36/36/40 完全一致，y 相对页头差 1vp（居中取整）。

### S7 · 字体（D1，只能收敛不能消除）

上游 `globals.css:227` 的字体栈是 `ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, ...`，**没有内嵌字体文件**（已确认 `public/` 与 `src/` 下无 woff/ttf）。Windows 上落到 Segoe UI，鸿蒙只有 HarmonyOS Sans。

已观测到的后果：同一 14px 文本，桌面 "Floor plan" 宽 63.4px，鸿蒙 64.5vp；"Wi-Fi Heatmapper" 15px/600 桌面 132.8px，鸿蒙 127vp。差 1–6vp，会累积成换行点差异。

**结论**：这一项不追求像素相等，只要求（a）字号/字重/行高比例一致；（b）同段落换行位置一致；（c）单行文本宽度差 ≤ 3%。已在 `port-feasibility.md` D1 登记。

### S8 · 逐项小差（需逐条核对）

| 项 | 桌面 | 鸿蒙 | 动作 |
| --- | --- | --- | --- |
| 头部高度 | 57（56+1px 边框） | 56 + 1 边框 ✓ | 确认边框不叠加 |
| 页签文字宽 | Floor plan 63.4 | 64.5 | S7 范畴 |
| 页签区起点 | 212.8 | 219 | 品牌宽度差导致，S7 范畴 |
| 日期时间 | `10月25日, 18:12` | `10/25/2026, 6:12:45 PM` | 见 S4 |
| 开关尺寸 | 44×24 | 待测（布局树里 Stack 为 44×24） | 核对 |
| Settings 分区标题 | 16px/600 | 21vp 高（含行高） | 核对行高 |
| Delete 按钮 | `variant="outline"` 灰描边 | 实测红色（`destructive`） | **确认是否上游本意** |

最后一项值得单独说：上游 `MediaDropdown.tsx:232` 的删除按钮是 `variant="outline"`，不是 destructive；鸿蒙 `SettingsTab.ets:195` 用了 `variant: 'destructive'`，截图里是红底。这是**语义/视觉双重不一致**，应改成 outline。但它也可能是刻意增强可发现性——需要你定。

### S9 · 侧栏纵向节奏漂移

同视口下 Heat maps 侧栏各区块的 `top` 与桌面逐项对比（已减 43vp 状态栏）：

| 区块 | 桌面 top | 鸿蒙 top | dy |
| --- | --- | --- | --- |
| 页标题 Heat maps | 141 | 148 | +7.0 |
| Show | 205 | 204 | −1.5 |
| Signal-to-noise ratio | 259 | 258 | −0.5 |
| Speed | 299 | 293 | −6.0 |
| Colour scales | 455 | 437 | −18.0 |
| Labels | 555 | 526 | −29.5 |
| Show readings at points | 581 | 560 | −21.0 |
| Radius | 665 | 638 | −27.0 |
| Signal legend in percent | 737 | 722 | −15.0 |

漂移在 −29.5 … +7 之间来回，不是单一常量偏移，说明是**多个间距项各自不一致后累积**。已能定位的两个来源：

- 页标题：桌面 h1 高 28（18px/1.56 行高），鸿蒙 21vp → 后续内容整体上移 7。
- 段落间距：桌面侧栏区块之间是 `space-y` 系列（如 `Show` 与首个选项 26、`Speed` 与首个选项 32），鸿蒙用 `Column({space:20})` 加逐项 margin，累加后差 10–20。

**修复方式**：不要整体调一个偏移量，而是按上游逐个量 `space-y-*` / `gap-*` 的实际值填进 ArkUI 的 `space` 与 `margin`。这一项工作量最大、收益最"看起来对"，放在第 3 步做。验收：上表 dy 全部 ≤ ±2。

### S10 · 热图瓦片的图例与页脚（已核实：存在，但被裁切）

桌面瓦片由 canvas 整幅合成：左侧页脚 `Signal strength (%)`、右侧 `Demo flat.png 18 points 2026/10/25`、右侧竖排色标 0–100% 刻度。这些在鸿蒙侧同样由 `HeatmapRender.ets` 绘制（`drawLegend` / `drawCaption`，`legendWidth = legendBar + fontPx*7`、`captionH = fontPx*2.2` 都已进入 `outW/outH`）。

**已核实**：放大截图（`.cache/ui-parity/zoom-hm-tile.png`）可见右侧 20%/40%/60%/80% 刻度**确实渲染**。但页脚那一行与 0%/100% 端点被裁掉——因为瓦片高度被 S1 压到 369.5vp 后，`aspectRatio` 与容器高度冲突，底部 `captionH` 落到了可视区外。

**结论**：S10 是 S1 的次生现象，修好 S1 的宽度与高度后应自动消失。修完 S1 必须复查：页脚左右两段文字完整、色标 0% 与 100% 两端刻度可见。

---

## 4. 验收门槛

复刻不是"看起来像"，用下面四层门槛判定。每层都要在同视口下取证。

| 层级 | 判据 | 工具 | 通过标准 |
| --- | --- | --- | --- |
| L1 结构 | 两侧渲染的**字符串集合**一致（除平台专属文案） | `compare.mjs` + 人工 | 无 "not rendered by the port"，无 port-only 多余文案 |
| L2 布局 | 关键容器的 `left/top/width/height` | 布局树 vs DOM | 差值 ≤ 2vp/px |
| L3 样式 | 字号、字重、行高、圆角、边框宽、内边距、前景/背景色 | `getComputedStyle` vs 布局树+截图取色 | 字号字重完全相等；颜色 ΔE ≤ 2；尺寸差 ≤ 1 |
| L4 视觉 | 同视口截图叠差 | 图像 diff | 结构差异区域面积占比 ≤ 0.5%，且无肉眼可辨的错位 |

L4 允许的例外：字体渲染（S7）、材质（D7 `backdrop-blur`）、动效中间帧（D3）。这三类在报告里显式标注，不算失败。

**关键容器清单**（L2 必须逐项核对，共 12 项）：

1. header `[0,0,W,57]`
2. brand 图标 `[24,16,24,24]` + 文字 `[56,16.8,·,22.5]`
3. 四个页签 trigger（`[212.8,0,91.5,56]` … `[559.8,0,78.3,56]`）
4. 活动页签下划线（文字宽 × 2px，贴底）
5. 右侧图标 `[1296,10,36,36]` `[1336,10,36,36]` `[1376,8,40,40]`（1440 视口实测；早期文档记的 1136/1176/1216 是 1280 视口下的旧值）
6. survey bar 行 `[24,81,·,36]`
7. 页标题 h1 `[24,141,·,28]` 18px/600
8. Settings 居中列 `[208,141,1024,·]`，控件列 `x=520`
9. Heat maps 侧栏 `[24,205,256,596]`，热图 `[304,205,1112,·]`
10. 开关 `44×24`
11. 卡片内边距 `p-3`（12）
12. 页底 padding-bottom 96

---

## 5. 打磨顺序

按"修一个、验一个"推进，不要并行改。每步结束跑一次 §2 三脚本 + L1/L2 核对。

**第 0 步 · 锁定基准（已完成）**
两侧采集脚本跑通，基准数据落在 `.cache/ui-parity/`。这一步的产出是"以后每次都能重来"。

**第 1 步 · 结构性缺陷（S1、S2、S3，连带 S10）—— 已完成（`a38fdaf`）**
这三项是"一眼能看出来"的错，且互相独立。先修 S2（删一行 `scale`），再修 S1（热图列宽，修完复查 S10 的页脚与端点刻度是否恢复），最后 S3（下划线，需最小复现定位）。修完重采 heat-maps 与 floor-plan 两页。

复测结果（1440×889 对齐视口）：

| 项 | 修前 | 修后 | 桌面基准 |
|---|---|---|---|
| S1 单图瓦片 | 534×369.5 | 1112×686 | 1112×796 |
| S1 双图列宽 | 未生效 | 546（第 2 列 870 起） | 546 @ x=304 / 870 |
| S1 宽高比 | 1.445 | 1.444 | 1.445 |
| S2 logo | vp 15..32.5 | vp 27..44.5 | 28.5..43.5 |
| S3 下划线宽 | 0（不可见） | 62.5vp | 67.5 |
| S10 页脚/端点 | 被裁切 | 恢复 | — |

S1 的高度差（686 vs 796）来自瓦片高度按 `aspectRatio` 随宽度推算，而桌面图高由画布固定 768+padding；宽度与宽高比已一致，属 L3 判定内的可接受差。

**第 2 步 · 文本与语义（S4、S8 的 Delete 按钮）—— S4 已完成（`6b8daef`）**
日期格式照抄 `measuredAt()`；Delete 改 outline（待你确认）。这一步会改变 L1 判定，收益最直接。S5 已核实为合法差异，只需把例外写进 D 表。

S4 的实现要点：鸿蒙的 `Date.toLocaleString()` **不跟随系统 locale**（设备是 zh-Hans，输出却是 `10/25/2026, 6:12:45 PM`）。改为 `Intl.DateTimeFormat` + `i18n.System.getSystemLocale()`，复刻上游三条规则：今天只给时间、同年省略年份、跨年带年份。实测输出 `10月25日, 18:12`，与桌面逐字一致。

**第 3 步 · 纵向节奏与尺寸细节（S9、S6、S8 其余）—— 已完成（`6a0fa37`）**
按上游逐个量 `space-y-*` / `gap-*` 的实际值，填进 `space` 与 `margin`——不要整体加偏移量。同时修图标按钮 36×36、行高、内边距，逐项对 12 个关键容器。这一步工作量最大，但直接决定"看起来对不对"。

S6：头部三个图标控件不是同一尺寸。上游只有 GitHub 链接是 `h-10 w-10`（40），主题切换与 About 是 `Button size="icon"` 即 `h-9 w-9`（36）。改后 x 坐标 1296/1336/1376、宽度 36/36/40，与桌面完全一致。

S9：漂移有三个独立原因，**全部是 ArkUI 默认值**而非移植代码写错：

| 位置 | ArkUI 默认 | Tailwind 实际 | 处理 |
|---|---|---|---|
| `CheckboxRow` 标签行盒 | 16.5 | 20（`text-sm`） | `lineHeight(20)` |
| `SectionTitle` L2 | 16.5 | 20 | `lineHeight(20)` |
| `SectionTitle` L3 | 14 | 16（`text-xs`） | `lineHeight(16)` |
| Show 列表 `Column space` | 2 | 0（间距来自标题 `mb-1.5`） | 去掉 space |
| 区块堆叠 `Column space` | 20 | 24（`space-y-6`） | 改 24 |
| 页面标题/副标题 | space 2 + 默认行盒 | 0 + 28/20 | 去 space，设行高 |

复测（扣除 50vp 系统栏偏移）：侧栏各行与桌面的偏差全部收敛到 **±2vp** 以内；"Colours and opacity" 与 "Radius" 仍余 7–8vp，是 outline 按钮自身的盒模型，另立项跟踪。


**第 4 步 · 字体收敛（S7）—— 已完成，结论是登记例外**
在 14/15/16/18px 四档上比对同字符串宽度，记录差率；只调整能调的（letterSpacing、字重、行高），差率 >3% 的登记为例外。

实测：14–15px 档 HarmonyOS Sans 稳定比 Segoe UI 窄 **3–5%**（均值 −3.8%），12px 档仅 −0.3%。全部超过 3%，按口径登记为 **D1 例外**（数据见 `port-feasibility.md` 的 D1 量化表）。**不加 `letterSpacing` 凑宽度**：那会在字间引入 0.2–0.3px 的不均匀空隙，比"整体窄 4%"更显眼，也会破坏中英混排的节奏。

**第 5 步 · 视觉回归与例外登记**
同视口截图叠差，产出最终报告，把 S7/D3/D7 例外写进 `port-feasibility.md` 的 D 表。

---

## 6. 已知边界

- **模拟器无 Wi-Fi 射频、无 OpenGL**。凡是涉及真实扫描与 WebGL 渲染的视觉差异（热图色彩、毛玻璃材质）必须在真机上复核，模拟器结论只对布局与文字有效。
- **热图色彩叠差依赖渲染后端**。ArkUI 的离屏 canvas 与浏览器 canvas 合成路径不同（D6），L4 在这一块按"版式一致"判定，不按像素。
- **hover / tooltip / 焦点环**（D4）触屏不存在，2in1 形态下用 `onHover` 逐个补，不在本计划的截图比对范围内，另立清单。
- **主题（暗色）** 目前只验了亮色。暗色要单独采一轮（桌面点 Dark theme，鸿蒙切主题后重采），色值单独比对。

---

## 7. 需要你定的三件事（已全部确认，见 §8）

1. **Delete 按钮** —— **已核实：无需修改**。上游选择栏是 `variant="ghost" size="sm"` 加 `text-destructive`（无底色、红字、高 32），对话框里才是 `destructive`（红底）；鸿蒙两侧与此一致。之前"灰描边 vs 红底"的记录是误读。
2. **Settings 里 "Scan all access points" 的位置** —— **已核实：无需修改**。上游 `SpeedSettings.tsx` 的顺序是"What to measure → Scan all access points →（仅测速模式）服务器/检查清单/时长"，鸿蒙 `SpeedSettings.ets` 的 `build()` 完全相同。
3. **`SCAN_SETTLE_MS`** —— 已改为自适应轮询，并补了真机实测脚本（见 §8）。

---

## 8. 后续四项的决定与落地

### 8.1 热图栅格断点改按视口判定（已修，`f2b5aeb`）

上游 `md:grid-cols-2 2xl:grid-cols-3` 是媒体查询，按**视口**解析；鸿蒙原来按**容器**宽度判，1440 下恰好一致，900 时却会塌成单列。改用 `windowWidth` 后实测：

| 视口 | 上游 | 鸿蒙 | 瓦片宽 |
|---|---|---|---|
| 760 | 1 列 | — | — |
| 900 | 2 列 | — | — |
| 1600 | 3 列 | 3 列 | 358（上游 357） |

平板模拟器不能改窗口尺寸，所以验证时把 `AppStorage` 的 `windowWidth` 依次钉在 700 / 900 / 1600。700 时瓦片 1110vp（上游单列 1112），1600 时 358vp（上游三列 357）。临时改动已还原。2in1 模拟器已恢复可用，见 §9。

### 8.2 侧栏 Labels 区块（已修，`305cb11`）

`Column({space:8})` 在上游不存在，导致 Radius 偏低 8vp。去掉后段落自带 `mt-1`，实测 Radius 从 +8 收到 **−2vp**。

顺带更正：**"Colours and opacity" 从来不是 7–8vp 偏差**。精确测量两侧的 `<button>` 本身：

| 项 | 桌面 | 鸿蒙 | 差 |
| --- | --- | --- | --- |
| 按钮 y（相对 Colour scales 标题） | 44 | 42 | −2 |
| 按钮高度 | 32 | 32 | 0 |
| 按钮宽度 | 256 | 256 | 0 |

文字在 32vp 盒内垂直居中，顶边落在 497+9=506，看起来"低 7"，其实是拿**文字顶边**去比了**桌面按钮顶边**——两边量的不是同一个东西。

### 8.3 扫描等待改为自适应轮询（已改）

`wifiManager.scan()` 只是把请求排队，结果稍后才进 `getScanInfoList()`。原来固定 `await delay(3000)`，现在改为每 150ms 轮询一次、一旦 BSSID+RSSI 签名变化就返回，`SCAN_SETTLE_MS` 只作最坏情况上限。

这样在多数设备上会明显快于 3 秒，而慢设备仍能拿到结果。

### 8.4 真机扫描耗时实测（已完成）

真机：DAL-W20，OpenHarmony 7.0.0.111。设备报告 `devicetype=tablet`，但实测时开的是**平板 PC 桌面模式**：应用跑在 `[501,255][2535,1563]` 浮窗里而非全屏，窗口管理与鼠标交互走 2in1 那一套，验收环境与 2in1 设备等价。后文提到的"真机"均指这一配置。

该机 `Density: 2.15`（`hidumper -s DisplayManagerService -a -a`），据此换算可视宽度：

| 形态 | 像素宽 | vp 宽 | 命中断点 | 列数 |
| --- | --- | --- | --- | --- |
| PC 桌面浮窗 | 2034 | 946 | 768 ≤ 946 < 1536 | 2 |
| 全屏 | 3036 | 1412 | 768 ≤ 1412 < 1536 | 2 |

两种形态列数相同，所以之前按浮窗做的验收结论对全屏同样成立。实测确认：右栏内容宽 1330px（619vp），单张热图卡片 640px（298vp），298×2 加间隙正好等于 619vp —— 标准 2 列。

注意 2xl（1536vp）在该机**不可达**（全屏上限 1412vp），已登记为 D11，3 列分支需另找更大屏或调低系统缩放才能验证。

#### 8.4.1 第一次测量为何失败：缺 `SET_WIFI_INFO`

第一次上真机时 9 次测量全部是 `scan settle 3094 ms (TIMEOUT)`，且 `hilog` 里紧跟一条：

```
W WHM/wifi: scan() failed: BussinessError 6: Permission denied.
I WHM/wifi: scan settle 3094 ms (TIMEOUT)
```

根因不在点击注入、也不在等待逻辑，而在权限声明：

- `module.json5` 声明了 `GET_WIFI_INFO` / `LOCATION` / `APPROXIMATELY_LOCATION`，**漏了 `ohos.permission.SET_WIFI_INFO`**；
- SDK 里 `wifiManager.scan()` 的 `@permission` 要求 `SET_WIFI_INFO` **加上**两个定位权限；`startScan()`（API 21+，本项目 targetSdk 26）只要求 `SET_WIFI_INFO`；
- 请求被拒后，`scan()` 只是个空动作，扫描列表永远不变，签名比较永不成立，只能撞到 `SCAN_SETTLE_MS` 上限 —— 所以看到的 TIMEOUT 是**假超时**，它度量的是"等待一个从未发生的扫描"。

修法两条：

1. `module.json5` 补声明 `ohos.permission.SET_WIFI_INFO`（`grantMode=system_grant`，安装即授予，不需要用户点确认）；
2. `WifiScanner.rescan()` 从已废弃的 `wifiManager.scan()` 改为 `wifiManager.startScan()`，并返回 `boolean` 表示请求是否被受理。

#### 8.4.2 实测数据（9 个有效样本）

修复后重新采集，全部为 `changed`（扫描确实落地）：

| # | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 耗时 (ms) | 627 | 628 | 785 | 948 | 1600 | 1606 | 1761 | 1766 | 1915 |

- 最小 627ms，最大 1915ms，**中位数 1600ms**
- 2 × 中位数 = **3200ms**

按"稳定且 < 3000ms → 常数设为中位数 2 倍"的规则，`SCAN_SETTLE_MS` 由 3000 改为 **3200**。原来的 3000ms 其实低于实测最坏值 1915ms 之外的余量已不足（1915 已占 3000 的 64%），且这个常数现在只作为最坏情况上限，正常路径靠轮询提前返回。

#### 8.4.3 新发现：系统会节流拒绝扫描请求

间隔过近时 `startScan()` 直接失败：

```
W WHM/wifi: startScan() failed: BussinessError 1: Operation failed.
I WHM/wifi: scan settle 0 ms (REJECTED)
```

实测约 2 秒内连点必然被拒，间隔 14–25 秒基本都能受理。这是系统侧的扫描节流，不是应用能绕过的。

**这带来一个数据正确性隐患，已修**：请求被拒时列表还是上一次扫描的，若照常往下读，就会把上一个点位的 AP 数据记到当前点位。现在 `rescan()` 返回 `false` 时直接返回 `{ SSIDs: [], reason: SCAN_REJECTED_MESSAGE }`，走既有的"扫描失败"分支——点位仍然保存，只是不带 `nearby`，界面提示"系统拒绝太快连续扫描，请过几秒重测"。

验证：连点触发 2 次 REJECTED 后，落盘的 `Demo_flat.png.json` 中这两个点位 `nearby` 为 `null`，其余点位正常带 23–25 个 AP，确认没有串数据。

#### 8.4.4 图标描边过粗的根因与修正（已完成）

现象：全部图标的线条都比桌面端粗一档，勾选标记尤其明显。

根因是 `strokeWidth` 被换算三次。lucide 的 `stroke-width: 2` 是**24 单位网格上的单位**，而 ArkUI 里：

1. `strokeWidth` 是 **vp** 长度 → 系统乘 density 得到描边用的 px；
2. `Path` 的命令按 1 单位 = 1px 绘制（lucide 的 24 单位网格就落在 24px 上），`Shape` 的 viewPort 被忽略；
3. 整幅 `Shape` 再被 `vpRatio() * iconSize / 24` 缩放到目标 vp 尺寸。

于是原始值 2 最终画出 `2 * density^2 * iconSize / 24` px。density 2.15 下，12vp 的勾选标记画出 **4.6px**，而它应当是 2.15px——正好差 density 倍，这就是"整体偏粗"的来源。

修正：新增 `iconStroke(weight) = weight / density`（`Ui.ets`），在 `AppIcon` / `GithubIcon` / `BrandMark` 三处替换原来的裸值。iconSize 在推导中会约掉，因为缩放那一步已经承载了它。

实测（真机 DAL-W20，density 2.15，`uitest screenCap` 无损 PNG 逐行积分法，45° 斜臂的水平截距 ÷ √2）：

| 图标 | 尺寸 | 修正前 | 修正后 | 目标 | 判定 |
| --- | --- | --- | --- | --- | --- |
| 侧栏勾选标记 `CHECK` | 12vp | 4.60px | **2.15px** | 2.15px | 一致 |
| 顶部帮助 `CIRCLE_HELP` 环壁 | 16vp | ≈4.0px | **2.70–2.81px** | 2.87px | 差 2–6%，抗锯齿量级 |

已登记为偏差表 D12（可消除类）。

### 8.5 字体收敛口径（已确认）

在 14 / 15 / 16 / 18px 四档比对同字符串宽度：差率 **>3% 登记为 D 表例外**，≤3% 用 `letterSpacing` 微调。

#### 8.5.1 Survey points 表格左右留白（已修）

现象：Survey points 页的表格卡片外框是满宽的，但表格内容只占中间一截，左右各空出 278px。

根因：上游是 `<table class="w-full">` + `table-layout: auto`，列宽之和小于容器时浏览器把富余宽度分摊给各列；本工程手写表格，列宽是写死的 vp 累加值（默认列 2378vp），卡片内宽 2934vp，ArkUI 的 `Scroll` 把偏窄的内容居中，于是两边留白。

修正（`PointsTab.ets`）：`onAreaChange` 量出卡片内宽 `tableViewport`，`stretch() = tableViewport / naturalWidth()`（列已溢出时取 1，保留横向滚动），`cellWidth(column) = column.width * stretch()` 替换三处固定列宽。

实测（全屏 3036px，density 2.15，卡片 x 51..2984）：修正前 `Name` 起始 x=475、`Measured` 右边缘 2673（右侧空 311px）；修正后 `Name` 起始 x=225、`Measured` 右边缘 2949，左右各只剩 16vp 的单元格内边距，与上游一致。

注意：`Area.width` 返回的**已经是 vp**（实测浮窗下报 898.6，等于 946vp 减 48vp 内边距），不要再除 density。

#### 8.5.2 Measured 列的日期格式（已修）

上游（`PointsTable.tsx:351`、`PopupDetails.tsx:95`）写的是 `new Date(ts).toLocaleString()`。这是**区域相关**的调用：在浏览器默认的中文区域下它输出 `2026/10/25 18:00:00`（年/月/日，24 小时制，空格分隔）。

本工程原先也调 `toLocaleString()`，但鸿蒙侧跟随的是**设备区域**，验收机是 en-US，于是输出 `10/25/2026 6:00:00 PM`：月/日/年、12 小时制、多了逗号。

| | 格式 |
| --- | --- |
| 上游 | `2026/10/25 18:00:00` |
| 修正前 | `10/25/2026 6:00:00 PM` |
| 修正后 | `2026/10/25 18:00:00` |

修正（`Format.ets` 的 `formatDateTime`）：把格式显式拼出来（`YYYY/MM/DD HH:mm:ss`，各段 `padStart(2, '0')`，小时取 `getHours()` 即 24 小时制），不再依赖区域设置。`PointsTab` 的 Measured 列改为调用它，`FloorplanTab` 的点详情本来就在调，两处同时对齐。

实测（全屏，`uitest dumpLayout` 读文本）：14 行全部为 `2026/10/25 18:00:00` 形式，与上游逐字符一致。

### 8.6 暗色主题

排到最后单独采一轮：桌面切 Dark theme，鸿蒙切主题后重采，色值单独比对。


---

## 9. 2in1 模拟器不可用的排查与恢复

### 9.1 三个独立故障，逐个排掉

| # | 现象 | 根因 | 处理 |
| --- | --- | --- | --- |
| 1 | `device list` 只有 tablet，2in1 的 Serial 为空 | 两个模拟器都抢 `127.0.0.1:5555`；平板 11:58 先起占了端口，2in1 13:43 启动时 `can't bind on socket port 5555`，退到 5557（bridge socket，不是 hdc 通道） | 停掉平板，并用 `-hdcPort 12000` 给 2in1 指定独立端口 |
| 2 | 能绑上端口，但约 60 秒后 kernel panic | GPU：`express_gpu terminate with error -110` → `render_service` SIGSEGV → 关键服务 `foundation` 崩溃 → `bootfail ServiceCrash` → `ExecReboot panic` | 主机有 MuMu / Parsec 虚拟显示适配器，OpenGL 上下文落到了它们上面（`GLFW Error 65542: WGL: The driver does not appear to support OpenGL`）。**切到 AMD Radeon 780M 核显后不再复现** |
| 3 | 首次 `devecocli run` 报 "check developer mode" | 新实例的开发者模式未就绪 | 重试即成功 |

关键日志（故障 2）：

```
E [express_gpu_render.c(glfw_error_callback:1002)] GLFW Error (65542): WGL: The driver does not appear to support OpenGL
express_gpu terminate with error -110 (try free with timer)
[pid=1][Init][WARNING][init_signal_handler.c:63]Child process render_service(pid 2775) exit with signal : 11
[pid=1][Init][INFO][boot_detector_init.cpp:223]bootfail ServiceCrash name: foundation
[pid=1][Init][INFO][init_reboot.c:24]ExecReboot panic
```

### 9.2 恢复后的可用启动方式

```powershell
# 1. 先停掉会抢 5555 的平板
devecocli emulator stop Harmony_Tablet_26

# 2. 给 2in1 指定独立端口 + 冷启动（快照可能已被 panic 污染）
& "C:/Program Files/Huawei/DevEco Studio/tools/emulator/Emulator.exe" `
  -start Harmony_2in1_26 -hdcPort 12000 -bootmode coldboot

# 3. 连接
hdc tconn 127.0.0.1:12000
devecocli run --device 127.0.0.1:12000
```

`Emulator.exe` 支持的启动参数里**没有 GPU 选项**（只有 `-hdcPort` / `-bootMode` / `-noWindow`），所以 GPU 只能从主机侧解决。`-noWindow` 实测会直接退出，不可用。

### 9.3 2in1 上的实测结果

2in1 是自由窗口形态，内容区 1045×662vp（不是平板的 1440×889），所以**不能直接套用平板那套坐标**。验证结论：

- 应用安装、启动、窗口创建正常（`wifiheatmapper0`）。
- Floor plan / Heat maps 页结构完整：页头、tab 条、工具栏、侧栏全部渲染。
- 侧栏坐标与平板一致（`Colours and opacity` 529、`Labels` 574、`Radius` 676.5），说明布局按视口自适应，没有写死尺寸。
- **网格断点在 2in1 上不生效为三列**：内容区仅 1045vp，画廊约 570vp，按视口宽度（1045）判定为 `md:grid-cols-2` 两列——与上游在 1045 宽窗口下的行为一致。

### 9.4 数据导入与完整验证（已补齐）

2in1 新实例里 `surveys/Demo_flat.png.json` 是 **0 字节**，还留了一个 `.tmp` 残file，所以 `doc()` 返回 null、`planName()` 是空串，页面永远停在 "Loading floor plan"。

**不能用 hdc 直接塞文件**：`shell` 用户是 uid 2000，应用沙箱目录虽然 `drwxrwxrwx`，但 SELinux 上下文是 `u:object_r:debug_hap_data_file:s0`，`touch` 直接被 `Permission denied` 拦掉。只能走应用自己的导入路径：

1. 从平板把原图取出来（`/data/app/el2/100/base/.../files/media/Demo flat.png`，12759 字节）；
2. `hdc file send` 推到 2in1 的 `/storage/media/100/local/files/Docs/`（这个目录 shell 可写）；
3. 应用里点 `Upload your floor plan` → 系统文件选择器 → 左侧「文档」→ 选中 `Demo flat.png` → 双击（单击只选中，点"打开"按钮反而没生效，双击直接确认）；
4. 应用会提示 `"Demo flat.png" already exists. Choose a different file name`——因为媒体文件已存在，但 survey JSON 已经重建成功，可以忽略。

**2in1 上的实测结果（内容区 1045×662vp）**：

| 项 | 结果 |
| --- | --- |
| 平面图加载 | 18 个测量点全部渲染，含彩色圆点与房间标签 |
| 热图单图 | 瓦片 658vp 宽，占满单列（画廊 734vp 减去图例边距）；上游 `wanted.length <= 1` 时也是 `grid-cols-1`，一致 |
| 热图两图 | 勾选 SNR 后 `wanted.length = 2`，切为两列，瓦片 276vp（单列应为 (734-20)/2=357，差值来自图例与内边距）；右列留空槽，正是 `padSlots` 的预期行为 |
| 图例 | 右侧绿-黄-红渐变条正常渲染 |
| 网格断点 | 1045 ≥ 768 → `md` 两列，与上游一致；`2xl`（1536）不触发 |

| 导出 PNG | 已通过：点瓦片右上角下载图标 → 系统「选择路径」对话框 → 保存，产出 `heatmap-signalStrength.png` 46412 字节、480×358、RGB，热图着色与房间标签完整（见 `.cache/ui-parity/exported-signal.png`） |

**D6 的实测口径**：导出图是 480×358，不是平面图原始像素尺寸，而是屏幕瓦片的合成分辨率——与 D6 登记的预期一致（ArkUI 离屏 canvas 无法对颜色映射图 `drawImage`）。版式（标题、房间标签、着色、图例）都对，分辨率差异属已登记例外。

### 9.5 2in1 上的坐标换算（容易踩坑）

截图是 3120×2080，但显示时被缩到 800×533。**点击坐标必须按原始像素给**，不能按看图的缩放比例算：

```
phys = 缩放图坐标 × (3120 / 800) ≈ 缩放图坐标 × 3.9
```

`devecocli ui layout` 返回的 `bounds` 同样是物理像素，除以 2 得到 vp。窗口本身在屏幕上的偏移已经包含在 bounds 里，不需要额外加。

---

## 10. 暗色主题验证（已做，发现 3 项新偏差）

第 7 节列的"暗色要单独采一轮"已完成。桌面端（Playwright，1440×889，端口 20435）与鸿蒙端（2in1，内容区 1045×662vp，物理 3120×2080）各采四页，截图存 `.cache/ui-parity/dark/`（桌面 `dark-desk-*.png`）与 `.cache/ui-parity/dark2/`（鸿蒙 `hm-*.png`，2in1 上重采，修正了首次在平板采的坐标偏差）。

切换方式：桌面点页头月亮按钮，`body` 背景变为 `rgb(19,21,27)` = `#13151B` = `darkPalette.background`；鸿蒙点页头第 3 个图标（物理 2366,403），布局树根节点 id 由 `shell-light` 变为 `shell-dark`。

### 10.1 色板逐令牌核对（通过）

对四页做同色值像素占比统计（桌面整图 vs 鸿蒙窗口裁剪），暗色令牌全部命中，**没有出现亮色残留**：

| 令牌 | 桌面 | 鸿蒙 | 判定 |
| --- | --- | --- | --- |
| `background #13151B` | 23.4 / 36.6 / 27.4 / 88.5 % | 32.3 / 44.3 / 34.7 / 82.4 % | 一致（占比差来自窗口尺寸与内容高度） |
| `surface·card #1A1D23` | 31.6 / 1.7 / 63.3 / 4.2 % | 2.6 / 2.5 / 50.8 / 5.3 % | 一致（Floor plan 页差 29 个百分点，因桌面侧栏整块是 card 而鸿蒙该区是 plate，见 10.3） |
| `foreground #E8EAED` | 0.23 / 0.19 / 0.33 / 0.22 % | 0.29 / 0.48 / 0.90 / 0.51 % | 一致（鸿蒙字号略小但字重更实） |
| `mutedForeground #ABB0BA` | 0.08 / 0.08 / 0.09 / 0.24 % | 0.29 / 0.30 / 0.39 / 0.75 % | 一致 |
| `border #32363E` | 0.46 / 0.32 / 1.86 / 0.44 % | 0.25 / 0.23 / 1.00 / 0.31 % | 一致 |
| `brand #9A86EA` | 0.01 / 0.10 / 0.57 / 0.08 % | 0.01 / 0.04 / 0.70 / 0.08 % | 一致 |
| `destructive #D34545` | 0 / 0 / 0 / 0 % | 0 / 0 / 0 / 0.55 % | 见 10.2 |
| `plate #181A20` | 31.6 / 1.6 / 63.2 / 4.1 % | 27.8 / 2.3 / 50.6 / 5.2 % | 一致 |

一个 1px 级细节：`plate` 桌面实测 `(24,26,32)`、鸿蒙 `(24,26,31)`，蓝通道差 1。来自 `#181A20` 在浏览器与 ArkUI 各自做 sRGB→显示色域舍入，不修正。

### 10.2 新发现 ①：Delete 按钮亮暗不一致（鸿蒙红底、桌面灰描边）

§7.1 曾判定"两侧一致、无需修改"。暗色重采后确认那条结论是**误读**，两侧实际不一致：

| | 亮色 | 暗色 |
| --- | --- | --- |
| 桌面 | 灰描边（`variant="outline"`，边框 `#E2E8F0`） | 灰描边（边框 `#32363E`），底色 `surface #1A1D23` |
| 鸿蒙 | **红底 `#DB2728` + 白字** | **红底 `#D34446` + 白字** |

实测像素：鸿蒙 Settings 页 `[1180,1439,1487,1500]` 区间主色 `(211,68,70)` 共 16099 px；桌面同位置主色是 `(19,21,27)`（背景）与 `(26,29,35)`（按钮底），无红色。

**根因**：`entry/src/main/ets/tabs/SettingsTab.ets:194` 用的是 `variant: 'destructive'`，而上游 `reference/upstream/src/components/MediaDropdown.tsx:232` 的 `DeleteFloorplanButton` 是 `variant="outline" size="sm"`——只有确认对话框里的确认按钮才是 `destructive`。

**修复**（本提交）：`SettingsTab.ets` 的 `deleteField()` 改为 `variant: 'outline'`。改完两侧同为灰描边按钮，颜色随 `palette().input` 在亮/暗下自动切换。

### 10.3 新发现 ②：Floor plan 的点阵底板在暗色下完全消失

上游 `globals.css:89-94` 的 `survey-plate` 是 `background-color: hsl(var(--plate))` 加 `radial-gradient(hsl(var(--plate-dot)) 1px, transparent 1px)`，`background-size: 16px 16px`——即 16px 一格、每格中心 1px 的圆点。

实测（同尺寸窗口区域，`plate`/`plateDot` 精确匹配像素数）：

| | 亮色点阵像素 | 暗色点阵像素 |
| --- | --- | --- |
| 桌面 | 1714 | 2788 |
| 鸿蒙 | **0** | **23** |
| 2in1（亮色） | 44 | — |

也就是说**鸿蒙侧从来就没画过点阵**，亮色下同样没有（亮色下点阵是 `#CBCFD7` 落在 `#FCFCFD` 上，对比度低，肉眼不易察觉，所以一直没被发现；暗色下点阵是 `#373B43` 落在 `#181A20` 上，差异明显，桌面一眼就能看到格纹、鸿蒙是纯色）。

**根因**：`FloorplanTab.ets:725-730` 的底板只是一个纯色 `Column().backgroundColor(palette().plate)`，`Theme.ets` 里的 `plateDot` 字段定义了但**从未被引用**（全仓 grep 只有定义处）。

**修复方案（待实现）**：ArkUI 没有 `radial-gradient` 背景，用 `Canvas` 画 16vp 网格点最直接：

```ets
Canvas(this.plateCtx)
  .width('100%').height('100%')
  .onReady(() => {
    const ctx = this.plateCtx;
    ctx.clearRect(0, 0, this.plateW, this.plateH);
    ctx.fillStyle = palette().plateDot;
    for (let y = 8; y < this.plateH; y += 16) {
      for (let x = 8; x < this.plateW; x += 16) {
        ctx.fillRect(x - 0.5, y - 0.5, 1, 1);
      }
    }
  })
```

点从格子中心 (8,8) 起、步长 16，与 CSS `radial-gradient` 的默认 `center` 定位一致。需要在 `onAreaChange` 里重绘，并在主题切换（`rev`）时重绘。

**登记为 D10**（见 `port-feasibility.md`），因为这一项在暗色下才暴露，之前所有亮色截图比对都漏掉了。

### 10.4 新发现 ③：热图瓦片的白色底衬在暗色下压住了瓦片左上角的操作按钮

上游 `HeatmapImage.tsx:12` 是 `<figure className="... border bg-white">`——瓦片容器**恒为白底**，与主题无关（这是刻意的：热图是打印/导出的图，必须白底）。鸿蒙 `HeatmapsTab.ets:390` 也是 `.backgroundColor('#FFFFFF')`，一致。

但两边画布本身的留白处理不同：

| | 瓦片容器底 | canvas 留白 | 操作按钮位置 |
| --- | --- | --- | --- |
| 桌面 | `bg-white` | 合成图本身以 `#ffffff` 填充（`Heatmaps.tsx:341`），所以留白是白的 | 右上角，`opacity-0` → hover 才显示 |
| 鸿蒙 | `#FFFFFF` | `clearRect` 后留白透明，露出容器的白 | **左上角**，`showControls` 时**常驻显示** |

实测：鸿蒙暗色瓦片 `[1092,759,2560,1675]` 内白色占 3.58%，桌面同瓦片 7.33%——差额正是桌面画布内 white 填充的边距，鸿蒙靠容器白底补上，视觉等效。

真正的问题是**按钮位置与显隐**：
- 位置：桌面在右上（`absolute right-2 top-2`），鸿蒙在左上（`.position({x:0,y:0})`）。
- 显隐：桌面 hover 才出现（暗色截图里完全看不到按钮），鸿蒙常驻。

暗色下鸿蒙的两个深色按钮（`popover #1D1F26`）落在绿色热图上，比亮色时显眼得多。这一项在亮色验收时被当作"合理差异"放过了，暗色下观感明显不同。

**修复结果（已实现）**：`.position({ x: 0, y: 0 })` 改为 `.position({ top: 0, right: 0 })`，按钮已锚到瓦片右上角。

**显隐不跟进**：桌面的 `opacity-0 group-hover:opacity-100` 在触屏上无 hover 可触发，若照抄会让按钮在平板形态下永久不可见（等于功能丢失）。按 D4「触屏不出现 hover 态」的口径，**保持常驻**，只对齐位置。2in1 形态理论上可用 `onHover`，但同一份布局在两种形态间切换时按钮显隐规则不一致更易误解，故不做形态分支。

### 10.5 暗色验证的结论

- **色板 100% 对齐**：8 个暗色令牌四页全部命中，无亮色残留，无需改色值。
- **主题切换无副作用**：切换后当前 tab、18 个测量点、全部设置项均保留（对比 `light-hm-floor.png` 与 `hm-floor.png`，除主题外内容逐像素同构，仅整体明度变化，平均通道差 44.5）。
- **发现 3 项新偏差**：10.2（Delete 按钮，已修）、10.3（点阵底板缺失，登记 D10）、10.4（瓦片按钮位置与显隐，位置已修、显隐按 D4 保持常驻）。
- **修复后回验**（2in1，暗色）：Floor plan 页点阵已出现；Heat maps 页瓦片操作按钮已在右上角；Settings 页 Delete this floor plan 已为描边按钮（非红底）。
- 其中 10.3 是**亮色下同样存在但此前未发现**的缺陷，说明"暗色单独采一轮"这个决定本身是对的——低对比度缺陷在亮色下会被掩盖。

#### 10.5.1 点阵实测（修复后）

在 2in1 上按物理像素测量（截图 3120×2080，窗口内容 1045×662vp，密度 2.98≈3）：

| | 桌面暗色 | 鸿蒙暗色 | 鸿蒙亮色 |
| --- | --- | --- | --- |
| 网格周期 | 16 px | 32 物理 px ≈ 16 vp | 32 物理 px ≈ 16 vp |
| 点色实测 | `(55,59,67)` = `#373B43` | 最亮 `(56,57,62)`，网格点上 `(55,59,67)` | 最暗 `(217,217,217)`（`#CBCFD7` 经 3× 缩放与抗锯齿后淡化） |
| 底板底 | `(24,26,32)` = `#181A20` | `(25,26,31)` | `(252,252,252)` |
| 自相关峰 | — | lag 30，ρ=0.49 | lag 30，ρ=0.81 |

结论：网格步长与点色令牌都正确，`plateDot` 已真正生效（此前 `Theme.ets` 里只有定义、无引用）。亮色下点色实测偏浅是因为 1vp 的点在 3× 缩放下被抗锯齿摊薄，与桌面 CSS 在 1× 下的 1px 实心点不同；这属于 D2（单位体系）与 D10 共同覆盖的范围，不再单独登记。

#### 10.5.2 新发现 ④：切换主题时热图瓦片有约 200–300ms 空白

连拍 10 帧（间隔 100ms）量化：切换后的第 1–2 帧瓦片区是 `(38,41,48)`（`palette().muted` 占位块），第 3 帧起才出现热图。桌面切换主题时瓦片不闪。

根因在 `HeatmapsTab.ets:591` 的 `renderNow()`：

```ets
if (signature === this.renderedDocStamp && this.rendered.length > 0) {
  return;   // 签名未变，跳过重渲染
}
```

`pointsSignature()` 只覆盖数据（点数、尺寸、gradient、半径、透明度、标签、AP、量程、选中项），**不包含主题**。但主题切换会重建 shell 子树（D5），`HeatmapsTab` 随之重建、`rendered` 回到空数组，而签名与上次相同 → `renderNow()` 直接 return，`rendered` 永远停在空。占位块 (`rendered.length === 0` 分支) 因此显示出来，直到别的原因触发一次真正的重渲染。

这是 **D5 的一个此前未记录的连带影响**，不是暗色专属问题——亮色切暗色、暗色切亮色都会闪。

**处理决定**：不修。理由：
1. 停留时间 200–300ms，且只在切换主题这一瞬间出现，不影响任何正常操作路径；
2. 真正的修法是在签名里加入主题，但这会让每次主题切换都触发一次完整的原生重渲染（18 个点、单图约 40ms），在 2in1 上是可感知的卡顿，用一个 250ms 的空块换一次 40ms+ 的重算，收益不明确；
3. D5 已经声明"切换主题会重建 shell 子树"，本条属于其登记范围内。

**登记方式**：作为 D5 的实例写在此处，不新增 D 编号。若后续要修，正确做法是把 `theme` 并入 `pointsSignature()`，并接受一次重渲染开销。

---

## 11. 本轮四项修复与多语言（已全部在模拟器验收）

### 11.1 列表删除后确认弹窗不消失

`PointsTab` 原来用 `CustomDialogController` 打开删除确认框。ArkUI 的 `CustomDialogController.close()` 与列表数据变更（`AppStore.deletePoints` → `bump()` → 表格重建）在同一个 tick 里竞争：数据先重建，弹窗的宿主节点被回收，`close()` 落空，遮罩留在屏上，必须点一下遮罩才散。

改法：删除确认框改为**受控组件** `ConfirmDialog`，放在 `PointsTab` 自己的 `Stack` 里，用 `@State deleteOpen` 控制。数据变更不再能回收它，`deleteOpen = false` 一定生效。

**验收（2in1，全新安装）**：测点页勾选 Point_1 → 点"删除" → 弹窗出现（标题"删除 1 个测点？"、正文"它们将从本次调查中移除，且无法撤销。"、按钮"取消/删除"）→ 点"删除" → 弹窗消失、列表首行直接变成 Point_2，遮罩同时消失，无需二次点击。

### 11.2 What to measure 两个卡片

原实现用 `ModeOption` 子组件承载选中态，父组件的 `@State` 变化传不进 `@Prop`，导致点击后高亮不跟随。改为在 `SpeedSettings` 内联 `signalOnlyCard()` / `speedCard()` 两个 `@Builder`，直接读 `this.speedMode`，并在 `aboutToAppear` 里从 `AppStore` 同步一次初值。

布局按上游 `grid gap-2 sm:grid-cols-2`：`windowWidth >= 640` 时两栏，否则 `Column` 单栏。上游是 CSS Grid，`grid` 的默认对齐是 `stretch`——同一行的两个格子被拉齐到行高，**两张卡等高、共用一条底边**，短文案那张下方留白。所以两栏时用 `Flex({ direction: Row, alignItems: ItemAlign.Stretch })`，并且**两张卡必须直接作为 Flex 的子项**，不能再各包一层 `Column`：

```ets
Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
  this.signalOnlyCard()   // .width(twoColumns() ? undefined : '100%')
  this.speedCard()        // .layoutWeight(twoColumns() ? 1 : 0)
}                         // .margin({ left: twoColumns() ? 8 : 0 }) 即 gap-2
```

踩过的坑：先试过"两个 `Column` 各 `layoutWeight(1)` 包住卡片，`Column` 上加 `.height('100%')`"，结果卡片被拉到**整页**高度（底边落到 y=1099）。原因是 `100%` 的百分比是相对页面解析的，而 Flex 拉伸的是那个 `Column` 本身，卡片只是跟着 `Column` 撑满。结论：**要被拉伸的元素必须自己就是 flex item**，宽度用条件 `layoutWeight`（两栏 1、单栏 0），间距用右卡的 `margin-left` 补。

**验收（2in1 与平板，中文）**：默认"仅信号"选中——浅紫底 + 品牌色描边 + 实心单选圈；另一张白底灰边空心圈。点另一张后底色、边框、实心圈三处**同时**切过去。像素量取边框：2in1 上左卡 top=680 / bottom=1039，右卡 top=680 / bottom=1039，**两卡等高**；点右卡切换选中后仍等高，底色、描边、单选圈同步跟随。平板（2880×1920）上同样等高。

**踩到的第二个坑**：把圈做成 `radio(checked: boolean)` 这个带参 `@Builder` 后，底色和边框已经跟着切，**圈却不跟**——左卡已经变白底灰边，圈仍是实心紫。原因同样是 ArkUI 的刷新规则：`@Builder` 的**按值参数在调用处求值一次，重渲染时不会重算**，所以 `radio(!this.speedMode)` 里的 `!` 永远停在首次渲染的结果。最终把圈内联进两张卡片，属性表达式直接读 `this.speedMode`，三处才同步。这条与 §11.2 开头"`@Prop` 传不进"是同一个根因的两种表现：**凡是需要在重渲染后变化的东西，读取必须发生在被追踪的表达式里**。

### 11.3 Settings 两栏 → 一栏

`FormSection`（`components/Ui.ets`）改读 `@StorageLink('windowWidth')`，`twoColumns()` 用 `windowWidth >= 768`（对应 Tailwind `md`）。

**验收（2in1）**：全屏窗口（物理宽 2090px）时两栏——左"测量"标题+说明，右"测量内容"卡片；从窗口右边缘向内拖到物理宽 1237px 后，变单栏——"测量"标题在上，"测量内容"标签紧随其下，说明文字再下一行。拖回原宽恢复两栏。断点切换正确。

> 记录一条工具经验：`devecocli ui drag <x1> <y1> <x2> <y2>` 从**窗口边框**起拖才能改窗口大小（此前在内容区起拖无效，误判为"模拟器不支持改窗口"）。拖动时偶发把应用切到后台，用 `aa start` 拉回即可。

### 11.4 多语言（简体中文 / English，默认简体中文）

新增 `common/I18n.ets`：

- `t(english)` —— 英文串本身就是字典 key。`lang === 'en'` 时原样返回，保证英文界面与上游**逐字一致**；否则查 `ZH` 表。
- `fill(text, values)` 替换 `{key}` 占位；`pointsCount()`、`currentLang()`、`setLang()`、`initLang(context)`。
- 语言存于 preferences（store `settings`，key `lang`），`Index.aboutToAppear` 首帧前读取，写入 `AppStorage('lang')`。

**切换后整壳重建**：只改 `.id()` 不生效（实测切到英文后页签仍是中文）。最终在 `Index.ets` 的 `build()` 里用分支强制重建子树：

```ets
if (this.lang === 'en') {
  AppShell({ themeEpoch: this.themeEpoch }).id('shell-en')
} else {
  AppShell({ themeEpoch: this.themeEpoch }).id('shell-zh')
}
```

分支切换让 ArkUI 销毁并重建 `AppShell`，所有 `t()` 重新求值。

**日期跟随界面语言**：`Format.ets` 原来用 `i18n.System.getSystemLocale()`（设备语言），改为 `uiLocale()` 读 `AppStorage('lang')` → `en-US` / `zh-CN`。英文界面显示 `Oct 25, 18:12`，中文显示 `10月25日, 18:12`。

**翻译覆盖范围**（约 290 条）：页签与标题栏、调查条、测点表头与空行、测点详情、平面图信息行与提示、热图图例与页脚、Settings 全部区块（测量内容、接入点命名、使用统计、本次调查、删除、语言）、Speed settings 全部帮助文案、测量面板、关于对话框、报告问题对话框、确认对话框。

**验收（2in1，全新安装）**：默认简体中文；设置→语言→English 后，页签变 `Floor plan / Heat maps / Survey points / Settings`、调查条变 `Floor plan / Demo flat.png / Measuring / Signal and speed / No speed test server set / Survey points / Last measured / Oct 25, 18:12`，测点表头与设置全部英文；再切回简体中文全部还原。**杀进程重启后仍保持 English**（`aa force-stop` + `aa start`，布局 dump 全英文，日期 `Oct 25, 18:12`）。

**验收（平板模拟器 2880×1920）**：全新安装、授予位置权限后为简体中文，两栏设置、日期 `10月25日, 18:12`、What to measure 两卡并排中文文案，均正常。

### 11.5 顺手清掉的临时埋点

诊断"批量 Use/Ignore 慢"时在 `AppStore.persist`、`SurveyStore.mutate`、`HeatmapsTab.renderNow`、`PointsTab.deleteSelected` 加的 `Date.now()` 计时日志全部移除（`AppStore` / `HeatmapsTab` 因此不再需要 `getLogger`，一并删掉 import 与 logger 常量）。`WifiScanner` 里的 `scan settle … ms` 是 §8.3 自适应扫描的正常日志，保留。

同时把 `SurveyOps.setPointsEnabled(survey, ids, enabled)` 接上：`PointsTab.setSelectedEnabled` 现在走一次 read-modify-write，而不是每点一次 `updatePoint`（每次都会整份读写 + 全量 JSON 解析），批量 Use/Ignore 不再逐点落盘。

## 12. 第二轮多语言：测量与文件的动态文案（已在 2in1 与平板验收）

§11.4 只覆盖了渲染处直接写死的串。截图反馈暴露了另一类：**"无法测量"标题已经是中文，下面的正文仍是英文**（`Wi-Fi is off or not connected to a network.`）。原因是这类串不是渲染处产生的，而是测量流程、文件读写、iperf 客户端在别处拼好后塞进 `job.error` / toast / 步骤头里，面板只是原样显示。

### 12.1 两条新规则

1. **在哪产生就在哪翻译**。`Measurement`、`WifiScanner`、`ServerAddress`、`Iperf`、`IperfCommands`、`SurveyStore`、`Schema`、`AppStore` 里产生的文案，在产生处调 `t()`，不在显示处补。这样 toast、测量面板、控制台日志看到的是同一份。
2. **模块级常量必须改成函数**。`const NOT_CONNECTED = t('...')` 会在模块加载那一刻把当时的语言固化下来，之后切语言不生效。全部改成 `function notConnectedMessage(): string { return t('...'); }` 这种形式，调用时才算语言。本轮改了 `notConnectedMessage` / `scanRejectedMessage` / `locationMessage` / `iperf3Missing`，以及 `Measurement` 里的 `PENDING` / `OFF` / `SKIPPED`（改为 `pendingText()` / `offText()` / `skippedText()`）。

模板串不能当字典 key，用占位符 + `fill()`：`fill(t('The speed test failed ({error}). The signal reading was saved without speed.'), { 'error': ... })`。本轮这样改了约 15 处，`I18n.ets` 新增约 80 条（分类：测量中断原因、测量步骤标题、toast 与文件错误、计数与小模板、iperf3 额外选项）。

### 12.2 面板不显示正文的真正原因（不是翻译问题）

翻译就位后日志已确认 `job.error` 是中文（`finish error err=Wi-Fi 已关闭或未连接网络。`），但面板**整块不出现**。根因是 ArkUI 的状态观察：

- `AppStore.job` 是普通 static，不是 `@StorageLink`。`FloorplanTab` 里 `if (AppStore.job !== null)` 这个条件没有任何可观察依赖，`AppStore.bump()` 递增 `rev` 时 ArkUI 不会把该分支标脏，所以面板永远不创建。
- `MeasurementPanelView` 内部同理：`build()` 里所有 `AppStore.job.state` 判断、`Text(this.title())` / `Text(this.message())` 都是普通函数/静态读取，`@Watch('onChanged')` 触发后节点也不会重绘。所以即使面板出现，也停在创建时的状态（实测出现过"面板显示但一直是开始测量 + 取消按钮"）。

修法（两处都要）：

```ets
// FloorplanTab：条件里显式读一次 rev，让分支可观察
if (this.rev >= 0 && AppStore.job !== null) {
  MeasurementPanelView().margin({ right: 16, bottom: 16 }).width(352)
}
```

```ets
// MeasurementPanelView：把要画的东西全部镜像进 @State，在 onChanged() 里填
@State private shown: boolean = false;
@State private state: string = '';
@State private titleText: string = '';
@State private bodyText: string = '';
@State private warningText: string = '';
@State private mode: string = 'signal';
@State private fieldStrength: string = '-';
@State private fieldTcp: string = '-/- Mbps';
@State private fieldUdp: string = 'Off';
```

`build()` 与两个 `@Builder` 只读这些 `@State`，不再碰 `AppStore.job`。原 `title()` / `message()` / `mode()` / `fields*()` / `warningText()` 改成 `computeTitle()` / `computeMessage()`，只在 `onChanged()` 里调用。`rev` 的隐藏 `Text` 也一并去掉，不再需要。

### 12.3 验收

- **2in1 模拟器（简体中文）**：平面图上点一下 → 右下角面板标题 `无法测量`，正文 `Wi-Fi 已关闭或未连接网络。`，右上角关闭按钮可点。
- **2in1（English）**：同样操作 → `Could not measure` + `Wi-Fi is off or not connected to a network.`，与上游英文逐字一致。
- **平板模拟器（简体中文）**：`无法测量` + `Wi-Fi 已关闭或未连接网络。`，位置在右下角，不与帮助气泡重叠。
- 面板在 `running` 状态仍显示步骤头、信号/速率字段与"取消"，`done` 状态 2.5 秒自动收起，均未回归。
- 构建 0 ArkTS:ERROR。三处临时 `logger.info`（`start` / `finish` / `runSurveyTests threw`）已删除。

---

## 13. 热力图文字尺寸：canvas 的 `ctx.scale()` 不缩放字号（已在 2in1 与平板验收）

### 13.1 现象

用户对比截图指出：鸿蒙版热力图右侧图例的百分比（`100%`、`80%` …）明显比 Windows 版小，跟旁边的渐变条不成比例。

### 13.2 根因：两个单位都没换算

`HeatmapRender.drawAll()` 把图按"平面图像素"画好，再用 `ctx.scale(scale, scale)` 缩放到显示宽度（2in1 上约 1.84×）。渐变条、边框、平面图都跟着缩放，**但 `ctx.font` 的字号不跟着变**。查上游 `Heatmaps.tsx:277` 用的是 `${fontPx}px`（同样不缩放），区别在于浏览器里 canvas 坐标是 CSS px、字号也是 CSS px，两者同一单位；而 ArkUI 的 canvas 有两个坑叠在一起：

1. **变换**：`ctx.scale()` 只作用于坐标和 `fillRect`/`roundRect`/`arc`，不作用于 `ctx.font`。按平面图像素算出的字号必须在写进 `ctx.font` 之前自己乘 `scale`。
2. **密度**：canvas 的坐标单位是 **vp**，但 `ctx.font` 里的 `px` 是**物理像素**。同一个数字在 2× 屏上只有坐标所对应的 1/2 大小——这一条是"看起来小"的主因，比变换那一条影响更大。

还有第三条容易踩的：**字号必须是整数**。`ctx.font` 的简写不接受小数 px，会静默回退到默认字号（比原字号还小）。第一版按 `Math.round(size*scale*100)/100` 保留了两位小数，实测标签反而从 13px 缩到 10px，就是这个原因。

### 13.3 修法

`HeatmapRender` 增加一个统一出口，所有画文字的地方都走它：

```ets
private static fontPx(size: number, scale: number): string {
  const device: number = Math.round(size * scale * vp2px(1));
  return `${device > 1 ? device : 1}px`;
}
```

`scale` 从 `drawAll()` 一路传给 `drawPointValues()` / `drawAccessPoints()` / `drawLegend()` / `drawCaption()`，六个 `ctx.font` 赋值点全部改成 `HeatmapRender.fontPx(n, scale)`。

### 13.4 顺带修的一处：图例挡住了瓦片按钮

字号恢复正常后，`100%` 标签正好落在瓦片右上角的放大/下载按钮下面。上游能靠 hover 隐藏按钮规避，触摸屏没有 hover，所以给 `HeatmapTileView` 加 `controlsInset()`：按图例列宽（`legendWidth + margin`）× `scale` 换算出内缩量，按钮 `.position({ top: 0, right: controlsInset() })`，停在图例左侧、盖在平面图上，不再压住标签。

### 13.5 验收（量化）

同一张截图里量"图例条高度"与"`100%` 墨迹高度"，取比值与上游对比：

| 端 | 图例条高 | `100%` 墨迹高 | 比值 |
| --- | --- | --- | --- |
| 上游 Windows（1489×902） | 642 px | 12 px | **0.0187** |
| 平板模拟器 2880×1920 修复前 | 1315 px | 13 px | 0.0099 |
| 平板模拟器 2880×1920 修复后 | 1315 px | 21–22 px | **0.0160–0.0167** |
| 2in1 模拟器 3120×2080 修复后 | 1328 px | 21 px | **0.0158** |

测点读数胶囊（`80%`、`65%` 等）同比例放大，与上游胶囊内字高/条高一致；标题 `Signal strength (%)` 与右下信息行（`Demo flat.png  18 points  10/25/2026`）未回归。平板与 2in1 均为 0 ArkTS:ERROR。

---

## 14. 测点页"列"下拉菜单未翻译（已验收）

### 14.1 现象

用户截图指出：测点页右上角的"列"按钮弹出后，里面的筛选项（`Point`、`Name`、`Used`、`Signal %`、`Signal dBm`、`Noise dBm`、`SNR dB`、`Band`、`Channel`、`Access point`、`Network`、`Download Mbps`…）全是英文，而同一页的表头那一行是中文的。

### 14.2 根因：菜单漏了一次 `t()`

列定义在 `PointsTab.allColumns()` 里，`header` 存的是英文原文（这是字典键，也是英文界面要显示的文案）。表头单元格写的是 `Text(t(column.header))`，翻译正常；弹出菜单写的是 `label: column.header`，**少了 `t()`**，所以直接显示英文键。字典里 22 个键其实都齐（`I18n.ets` 里 `Signal dBm` → `信号 dBm`、`Noise dBm` → `噪声 dBm`、`Access point` → `接入点` 等），纯粹是这一处调用点漏了。

### 14.3 修法

```ets
CheckboxRow({
  // the same word the header row shows, not the column's raw id
  label: t(column.header),
  ...
})
```

`PointsTab.ets` 里现在只剩两处引用 `column.header`，且都在 `t()` 里（`t(column.header)`），不会再有第三处漏网。

### 14.4 验收

- **简体中文**：菜单逐项为 测点 / 名称 / 启用 / 信号 % / 信号 dBm / 噪声 dBm / 信噪比 dB / 频段 / 信道 / 接入点 / 网络 / 下载 Mbps / 上传 Mbps / UDP 下载 Mbps / UDP 上传 Mbps / 安全类型 / 发送速率 / Wi-Fi 标准 / 带宽 MHz / X / Y / 测量时间。
- **English**：切到 English 后逐项回到上游原文（`Point`、`Name`、`Used`、`Signal %`、`Signal dBm`、`Noise dBm`、`SNR dB`、`Band`、`Channel`、`Access point`、`Network`、`Download Mbps` …），与上游逐字一致。
- 两种语言下页面的 `devecocli ui layout` 全量文本里，英文界面无任何中文字符、中文界面无任何未翻译的英文文案（数据本身如 `Point_1`、`9E-05-D6-96-E8-30`、`Demo flat.png`、频段值 `5 GHz` 除外）。
- `X` / `Y` 两列在两语言下都保持 `X` / `Y`：它们本来就是坐标符号，不是词。
- 构建 0 ArkTS:ERROR。

---

## 15. 热力图页左下角"方形空白区域"挡住文字（已验收）

### 15.1 现象

用户截图（1106×737）指出：热力图页左栏底部有一块白色方形区域，把文字挡住；同一栏在它上面的一行（`半径 180 px (auto)`）只露出上半截，滑块、"信号图例以百分比显示"、"18 个测点中有 18 个已启用"整行都看不到。

### 15.2 根因：侧栏被当成内层滚动容器，被裁到一屏高

上游 `Heatmaps.tsx` 的侧栏是

```
grid gap-6 lg:grid-cols-[16rem_minmax(0,1fr)]
  <div class="space-y-6 lg:sticky lg:top-30 lg:self-start">   ← 侧栏
```

即**整页滚动、侧栏自然撑高**。我们的 `HeatmapsTab.ets` 却把侧栏包在 `Scroll()` 里，并给它 `.constraintSize({ maxHeight: '100%' })`，外面那层 `Row` 又加了 `.layoutWeight(1)`、最外层 `Stack` 加了 `.height('100%')`。结果：

- 侧栏高度 = 视口剩余高度，而不是内容高度；
- 超出的部分被 `Scroll` 的裁剪边界切断 —— 半径行在边界上被切掉下半截，滑块及之后三行整块不可见；
- 被切掉的区域留在浅灰底板上，视觉上就是一块"空白方块压住文字"。

之所以看起来像浮层：切边正好落在半径行的基线附近，断口是一条平直的水平线，加上 `Stack` 的圆角裁剪，读起来像叠了一个白色面板。

### 15.3 修法

让热力图页按上游那样"内容撑高、整页滚动"，三层容器同时去掉限高：

```ets
// HeatmapsTab.build()
Stack({ alignContent: Alignment.TopStart }) {
  ...
}
.width('100%')
// 不再 height('100%')：本页在页面 Scroll 内，100% 等于视口高，会把侧栏裁到一屏
.bindContentCover(...)

Row({ space: 24 }) {
  Column({ space: 24 }) {        // 原来是 Scroll() { ... }
    this.showBlock()
    ...
  }
  .width(256)
  .alignItems(HorizontalAlign.Start)
  ...
}
.width('100%')
.alignItems(VerticalAlign.Top)
// 不再 layoutWeight(1)：本行是页面内容，应取较高一列（侧栏）的高度
```

侧栏由 `Scroll` 改回普通 `Column`，去掉 `scrollBar(BarState.Off)` 与 `constraintSize({ maxHeight: '100%' })`；右列 gallery 保留 `layoutWeight(1)` 以继续占满剩余宽度。

### 15.4 验收

- **平板模拟器 2880×1920**：`devecocli ui layout` 中侧栏元素依次为 半径 `[48,1372,105,1405]`、`180 px (auto)` `[389,1372,560,1405]`、半径滑块 `[48,1420,560,1500]`（完整 80vp 高）、`信号图例以百分比显示` `[100,1548,381,1581]`、`18 测点中有 18 个已启用` `[48,1629,315,1657]`，全部落在视口内且无截断；页面滚动后这些行随页面整体移动，侧栏与地图不再互相挤压。
- **2in1 模拟器 3120×2080**：同样全部可达（半径行 `[687,1349,…]`、滑块 `[687,1394,1173,1470]`、图例复选 `[736,1516,1002,1547]`、测点统计 `[687,1592,940,1619]`）。
- 修复前那块白色方块消失：侧栏区域自 `半径` 往下是连续的内容，底板不再出现无内容的空白带。
- 地图瓦片（`Stack#heatmap-signalStrength`）宽高比、图例、放大/下载按钮位置、`?` 帮助气泡位置均未回归。
- 构建 0 ArkTS:ERROR。

## 16. 信号图例压在户型图上、单位切换不生效（已在 2in1 与平板验收）

用户反馈两点（附 Windows 上游截图 `截图-20261130-124509-d469.png`，1166×833）：

1. 上游把信号图例放在户型图**右侧**，本移植版却和图叠在一起；
2. 侧栏"信号图例以百分比显示"勾选框点了没反应，图例和读数都不换成 dBm。

### 16.1 上游的摆法

`reference/upstream/src/components/Heatmaps.tsx` 的 `drawLegend` 把色带画在 `x = margin + W + margin`，也就是户型图右边缘再往右一个 `margin`，两者之间留白。实测用户截图（1166×833）：户型图内容到 x≈984，留白 x≈984–1008，色带 x1008–1035，瓦片白底延续到 x1144，页面底色 `#F6F7F8` 从 x1145 开始。即"图—留白—色带"三段式。

### 16.2 原因一：底图被拉满整个瓦片

瓦片是 `Stack(TopStart)`：底下是 `Image`（户型图 + 热力层，尺寸等于户型图像素），上面盖 `Canvas`（`drawAll` 把描边、读数、AP、图例、脚注一并合成，宽度是 `geometry.outW = w + 2*margin + legendWidth`）。

原来底图写的是 `.width('100%').height('100%').objectFit(ImageFit.Fill)`，即把"只有户型图"的位图拉伸铺满整个瓦片——包括本该属于图例的那一列。于是户型图的像素一直铺到图例下面，色带落在房间上。

### 16.3 原因二：Canvas 不会因为 `@Prop` 变化重绘

`Canvas.onReady` 只触发一次，之后画布保留已有像素。`asPercentage` 只是 `@Prop`，改它只会重跑 `build()`，画布里的百分比和图例仍是旧单位，看起来就是"勾选框没生效"。

### 16.4 修法

底图按 `drawAll` 的同一套几何量定位，不再铺满：

```ets
// vp / 户型图像素；drawAll 里算的是同一个数
private planScale(): number {
  const geometry: HeatmapGeometry = this.item.geometry;
  if (this.canvasW <= 0 || geometry.outW <= 0) {
    return 0;
  }
  return this.canvasW / geometry.outW;
}

Image('file://' + this.item.basePath)
  .position({
    x: this.item.geometry.margin * this.planScale(),
    y: this.item.geometry.margin * this.planScale(),
  })
  .width(this.item.geometry.w * this.planScale())
  .height(this.item.geometry.h * this.planScale())
  .objectFit(ImageFit.Fill)
```

让画布对属性变化有反应，靠 `@Watch`：

```ets
@Prop @Watch('onChanged') item: MapRender = { ... };
@Prop @Watch('onChanged') asPercentage: boolean = true;
```

`onChanged()` 走原来的 `redraw()`，与 `@StorageLink('rev')` 同一条路径。`item` 也加上 `@Watch`，是因为重建后的地图是新对象，同样不会自己重绘。

### 16.5 验收

- **平板模拟器 2880×1920**：色带 x2559–2614，留白 x2521–2559，户型图内容止于 x≈2521（修复前户型图铺到 x≈2830，色带压在其上）。点侧栏勾选框 → 图例刻度变为 `-52 dBm … -100 dBm`、标题 `Signal strength (dBm)`、勾选框文案 `信号图例以 dBm 显示`；再点一次回到百分比。放大视图（`bindContentCover`，标题 `信号强度`）同样"图在左、图例在右、中间留白"。
- **2in1 模拟器 3120×2080**：色带 x2506–2543，户型图内容止于 x2411（留白约 95px）；勾选框切换 → dBm 与百分比互相切换，读数标签同步。
- 瓦片右上角的放大/下载按钮仍在图例左侧（`controlsInset()` 未改），未遮住 `100%`。
- 构建 0 ArkTS:ERROR。

## 17. 信号图例的单位开关用错了控件（已验收）

上一轮修好"切换不生效"之后，用户指出控件本身也不对：上游那一行是开关（Switch），不是复选框。

### 17.1 上游

`reference/upstream/src/components/Heatmaps.tsx:769-777`：

```tsx
<label className="flex items-center gap-2.5 text-sm">
  <Switch
    id="signal-strength-percentage"
    checked={asPercentage}
    onCheckedChange={setAsPercentage}
  />
  Signal legend in {asPercentage ? "percent" : "dBm"}
</label>
```

`Switch` 来自 shadcn（`ui/switch.tsx`）：`h-6 w-11 rounded-full border-2 border-transparent`，拇指 `h-5 w-5 rounded-full bg-white`，选中 `translate-x-5`；容器 `gap-2.5`（10px）。

### 17.2 我们的问题

这一行写的是 `AppCheckbox`（16×16 的方框），其余同类行（Show 列表、列菜单）才用复选框。项目里本来就有与上游同构的 `AppSwitch`，只是这里没用。

### 17.3 修法

`HeatmapsTab.ets` 的图例行改用 `AppSwitch`，并去掉不再使用的 `AppCheckbox` 导入：

```ets
if (this.selectedMetrics.indexOf('signalStrength') !== -1) {
  Row({ space: 10 }) {          // 上游 gap-2.5 = 10px
    AppSwitch({
      checked: this.asPercentage,
      onToggle: (value: boolean) => {
        this.asPercentage = value;
        this.scheduleRender();
      },
    })
    Text(this.asPercentage ? t('Signal legend in percent') : t('Signal legend in dBm'))
      .fontSize(TEXT_SM)
      .fontColor(palette().foreground)
      // 上游用 <label> 包住开关和文字，点文字同样切换
      .onClick(() => {
        this.asPercentage = !this.asPercentage;
        this.scheduleRender();
      })
  }
  .width('100%')
}
```

顺带修正 `AppSwitch` 的拇指行程：上游 `border-2 border-transparent` + `border-box`，44×24 的轨道里实际可见 40×20，拇指两端各留 2px。原来写的是 `21 / 1`，与上游差 1vp，改成 `22 / 2`。

### 17.4 验收

- **平板模拟器 2880×1920**：图例行 `[48,1548][560,1596]`，开关 44×24 胶囊形、开启为品牌紫、拇指靠右留 2px 边；文字 `信号图例以百分比显示` 起于 x156（gap 10vp）。点开关 → 图例刻度 `-52 dBm … -100 dBm`、标题 `Signal strength (dBm)`、文字变 `信号图例以 dBm 显示`、开关变灰拇指靠左；点文字同样切换；再点回百分比。
- **2in1 模拟器 3120×2080**：同上，开关在 `[723,1523]` 附近，dBm 与百分比互相切换，读数标签与图例同步。
- 构建 0 ArkTS:ERROR。

## 18. 颜色设置要点击后打开调色盘（已在 2in1 与平板验收）

用户指出：热力图页"颜色与不透明度"和"文字颜色"两处都应当是点击后弹出调色盘，且调色盘的样式要和上游一致。

### 18.1 上游

两处都用原生 `<input type="color">`，样式相同：

- `reference/upstream/src/components/ReadingLabelSettings.tsx:106-113`（文字颜色）
- `reference/upstream/src/components/GradientEditor.tsx:102-109`（渐变色标）

```tsx
<input
  type="color"
  aria-label="Stop colour"
  value={hex}
  onChange={(e) => replaceStop(pos, pos, hexToRgba(e.target.value, a))}
  className="h-9 w-12 cursor-pointer rounded-md border bg-surface p-1"
/>
```

即 48×36 的色块，4px 内边距、6px 圆角、1px 边框；点它由浏览器弹出系统调色盘（SV 方块 + 吸管 + 当前色 + 色相条 + R/G/B 通道框 + 格式下拉）。旁边**没有**十六进制输入框。

### 18.2 我们的问题

- 文字颜色行是"小圆点 + 十六进制 TextInput"，要手打 `#RRGGBB` 再回车才生效；
- 渐变色标行是"色块 + 十六进制 TextInput"，同上；
- 两处都没有调色盘，与上游交互不同。

另外发现三处连带缺陷：

1. 渐变的"位置/不透明度"输入框用了 `InputType.Number`，会把小数点过滤掉，`0.37` 只能打成 `037`。改用 `InputType.NUMBER_DECIMAL`。
2. `AppStore.doc` 是普通静态字段，ArkUI 观察不到：改色后热力图重绘了（那是命令式 canvas 调用），但色块本身仍显示打开时的旧颜色。`GradientEditor` 增加 `@State stops` 与 `commit()`，`HeatmapsTab` 增加 `@State textColour` 与 `seedTextColour()`，让 UI 有自己看得见的状态。
3. `ForEach` 的 key 只用了 `stop.position`，颜色变了但 key 没变，行组件被复用不重绘。改成 `${position}|${colour}|${opacity}`。

### 18.3 修法

新增 `entry/src/main/ets/components/ColorPicker.ets`，导出两样东西：

- `ColorField`：48×36 的色块（4px 内边距、6px 圆角、1px 边框），点击用 `bindPopup` 在下方弹出面板；
- `ColorPickerPanel`：照抄浏览器调色盘的结构与尺寸。

面板尺寸按上游截图逐像素量出来（`截图-20261130-170420-fea3.png` 与 `截图-20261130-170444-44b3.png`）：

| 部位 | 尺寸 |
|---|---|
| 卡片宽 | 233 |
| SV 方块 | 233×138，与卡片上/左/右**齐边**，无外边距 |
| 方块下方内边距 | 11 |
| 色相条 | 12 高 |
| 当前色圆点 | 30 直径 |
| 吸管图标 | 16 |
| 吸管/圆点/色相条间距 | 15 |
| 通道输入框 | 每个约 52 宽 |
| 格式下拉图标 | 16 |

色相条方向按上游实测：左端红 → 品红 → 蓝 → 青 → 绿 → 黄 → 右端红，即色相从左到右**递减** 360→0；`hueX()` 因此用 `(360 - hue) / 360`，红色（hue 0/360）落在左端。

滑块是个白色描边的圆环，中心透出色条颜色。上游靠 `box-shadow` 让环在白色卡片上也看得见；ArkUI 的 `shadow()` 在这里会画成一个不透明方块，改为在环后面垫一个 1px 的 `#33000000` 细圆替代。

`GradientEditor.ets` 的色标行改成上游的 `grid-cols-[5.5rem_3rem_5rem_1fr_2rem] gap-2`，即位置 88、颜色 48、不透明度 80、句子占剩余、删除 32，间距 8；`HeatmapsTab.ets` 的文字颜色行改成"标签 + `ColorField`"。

### 18.4 验收

- **2in1 模拟器 3120×2080**：点渐变色标的色块 → 弹出面板，SV 方块与卡片齐边（233×138）、红色拇指在右上角、吸管/红点/色相条一行、R/G/B 三个框显示 `255 / 0 / 0`，格式下拉可切到十六进制输入框。拖色相条，色条方向为红→品红→蓝→青→绿→黄→红，R/G/B 与色块同步；拖 SV 方块同理。改色后色标行的色块立刻变色，热力图同步重绘，`Demo_flat.png.json` 的 `gradient` 写入新值。
- **2in1 模拟器**：文字颜色行点色块 → 同样面板；选色后热力图的测点数值标签变色并落盘（`pointValueColor`）。
- **平板模拟器 2880×1920**：同上，两处调色盘均可打开、拖拽、保存；"恢复默认"按钮把渐变还原成默认六段。
- 构建 0 ArkTS:ERROR。

### 18.5 测试数据的清理

验证过程中把平板上的文字颜色改成了 `#4D78C2`、2in1 上的渐变第 0 段改成了黑色，都已改回默认（`#14181F` 与 `rgba(255, 0, 0, 0.6)`），两台模拟器的 `Demo_flat.png.json` 现在都是默认配色。

## 19. 标注三个滑块：读数、卡顿、半径不重绘

**问题**（用户反馈）：热力图页「文字大小」「背景不透明度」「半径」三个滑块都卡，拖动时右侧数字不变，尤其半径拖完热力图画面不变。

三个症状其实是三个独立原因叠在一起。

### 19.1 读数不跟随：`AppStore.doc` 不可观察

三个滑块的 `value` / `readout` 都在 `build()` 里直接读 `this.doc()`，即 `AppStore.doc`。它是一个普通静态字段，写入不会让 ArkUI 重跑 `build()`：

- 滑块拇指会动，因为那是 `Slider` 内部的动画；
- 右侧的读数文本仍是这块 UI 第一次创建时的值 —— 实测把「文字大小」拖到 160，`uitest dumpLayout` 里 `Slider` 的 value 是 `160.000000`，紧邻的 `Text` 还是 `50%`。

第 18 轮修文字颜色时遇到过同一个坑（`textColour`），这次给三个滑块各加一份 `@State` 镜像：`textScale`、`bgOpacity`、`radiusPx`，在 `aboutToAppear()` 与 `onStoreChanged()` 里由 `seedSliderValues()` 从文档取值；拖动时先写镜像（立刻重绘读数），松手才写文档。

`seedSliderValues()` 在 `dragging` 为真时直接返回：设置写入有 400ms 防抖，落盘时会 `bump()` 一次；若此时手还在拖，用文档值回填会把拇指从手指下弹回去。

### 19.2 卡顿与"半径不重绘"：每次 `onChange` 都重渲染

`SliderRow` 的 `onChange` 原来只传 value，丢掉了 `SliderChangeMode`，调用方无法区分「拖动中」和「松手」。于是每移动一格都走 `patchSettings` + `scheduleRender()` → `renderNow()` → `HeatmapRender.prepare()`：

- `prepare()` 会按平面图像素尺寸重新光栅化平面图、跑一次原生 `renderHeatmap`（逐像素 IDW）、PNG 编码、写文件；
- 半径滑块 `step` 是 10、范围 10–800，一次拖动能触发几十次；
- 每次渲染都比手指慢，渲染结果被下一次 `renderSeq` 丢弃，所以画面看起来"完全没变"，实际上一直在算。

改法：

- `SliderRow.onChange` 改为 `(value: number, mode: SliderChangeMode)`，把 mode 原样传出去（`Ui.ets`）；
- 三个滑块都只在 `SliderChangeMode.End` / `Click` 时 `patchSettings` + `flushSettings()` + `scheduleRender()`；`Moving` 阶段只更新 `@State` 镜像，读数照样实时跟随，但不再重渲染；
- 半径块同样加了 `radiusAuto`：拖过就不再显示 "(auto)"，"恢复自动"链接的显隐也读它。

### 19.3 "恢复自动"点了不消失

`radiusBlock()` 里的 `if (this.doc() !== null && doc.radiusDivider !== null)` 写在 `@Builder` 里。`@Builder` 不会因静态字段变化重新求值，所以点完链接、`radiusDivider` 已经是 `null`，链接仍在。改成读 `@State radiusAuto`，并在点击时同步置 `true`、把 `radiusPx` 换成自动值。

「在测点显示读数」的开关与它下方的滑块区块同理：`checked` 和 `if (...)` 都改读 `@State showLabels`，`seedSliderValues()` 一并播种。

### 19.4 验收

- **2in1 模拟器 3120×2080**：「文字大小」从 160 拖到 40，读数逐步变为 `160%` → `40%`；「背景不透明度」95% → 50% → 95%；「半径」570 → 290 px 后热力图斑点明显收小（截图 `r290.jpeg`），"恢复自动"点击后链接消失、读数回到 `180 px (auto)`。
- **平板模拟器 2880×1920**：三个滑块读数均跟随拖动（100% → 75%、40% → 55% → 50%、800 → 180 px），拖动结束后热力图按新半径重绘（截图 `pv.jpeg` 为 410 px 的效果），「恢复自动」同样即时生效。
- 拖动过程中不再逐格重渲染，手感连续。
- 构建 0 ArkTS:ERROR。

### 19.5 测试数据的清理

验证时把 2in1 的文字大小改成 40%、不透明度改成 50%、半径改成 290；平板改成 100%、55%、800。两台现在都已回到默认（`radiusDivider = null`、`pointValueScale = 75`、`pointValueOpacity = 0.5`、`showPointValues = true`、`pointValueColor = #14181F`）。

## 20. 半径拖动"看不到变化"：三层问题（已验收）

### 20.1 现象

第 19 轮之后读数已经能跟随拖动，但热力图本身在模拟器上仍然不随半径变化；偶尔拖到很大（760 px）会整幅变白。

### 20.2 原因一：`ForEach` 的 key 不变，旧节点被复用

`HeatmapsTab` 里画廊的 `ForEach` 用 `(item: MapRender) => item.spec.key` 当 key。重新渲染后 `MapRender` 对象换了、`spec.key` 没变，ArkUI 认为还是同一个子节点，直接复用旧的 `HeatmapTileView`，`@Prop item` 没有更新，`mapTile` 也就不会再被调用一次 —— 新光栅路径永远到不了 `Image`。

**修法**：两处 `ForEach`（`mapTile` 内层与 `mapRows` 外层）的 key 都改成 `${item.spec.key}|${item.basePath}`。`basePath` 每次渲染都是新文件名（见 20.4），key 必然变化，子节点重建。

### 20.3 原因二：原生渲染器在大半径下只填了几行

这一轮给原生渲染器加了"逐行候选点筛选"（把落在当前行带内的点先挑出来，避免每像素遍历全部点）。它在宿主机上用 Python 复现算法是正确的，但 x86_64 原生构建出来的结果只有末尾几行有内容：

```
probe r=760 1024x763 firstRow=760 nonWhite=3072/781312
```

整幅图因此被 `hasContent()` 判为空 → 走 ArkTS 兜底 → 兜底分辨率只有 768，放大后看起来就是一片白。

**修法**：去掉这个逐行筛选，恢复逐像素遍历全部点。修复后同一探针：

```
probe r=760 1024x763 firstRow=0 nonWhite=781312/781312
```

### 20.4 原因三：`Image` 会缓存同一个 URI 的解码结果

每次渲染都写到同一个 `raster.png`，`Image` 认为 URI 没变、复用旧位图。改成 `rasterSeq` 自增 + `rasterPath(key)` 生成唯一文件名，只保留最近两个文件（旧的在下一轮删除，避免 `Image` 还在读时被删）。

### 20.5 原因四（本轮真正的崩溃点）：`napi_get_typedarray_info` 返回的是字节数

验证时拖动半径直接把进程打崩了：

```
Reason:Signal:SIGSEGV(SEGV_ACCERR)
#00 renderRows   heatmap_render.cpp:71
#01 renderHeatmap heatmap_render.cpp:220
```

`heatmap_render.cpp` 里把 `napi_get_typedarray_info` 的 `length` 当成元素个数用了：

```cpp
in.pointCount = pointsLength / 3;          // 错：length 是字节数
```

`Float64Array` 每个元素 8 字节，所以 `pointCount` 大了 8 倍（再除 3 的那一步本意是"每个点三个 double"）。小半径时循环提前被 `distSq > radiusSq` 的 `continue` 挡住，越界读到的只是同页内存，静默出错误结果；半径一大，每个点都要访问，直接走进未映射页 → SIGSEGV。

**修法**：

```cpp
in.pointCount = pointsLength / (3 * sizeof(double));
```

顺带把 `std::pow(distSq, 1.5)` 换成 `distSq * std::sqrt(distSq)`（同值，省掉超越函数调用），并把线程池改回单线程 —— 线程池在这个 x86 模拟器上同样在 `renderRows` 里崩过，还会偶尔不写任何内容就返回（纯白图且无报错）。

### 20.6 验收

- **平板 2880×1920**：半径 60 px（斑点收成小圆点）、430 px、800 px（各点连成一片）三档全部即时重绘，进程 `pid` 全程存活，无新的 `cppcrash` 日志。
- **2in1 3120×2080**：半径从 180 px 拖到 800 px，热力图随之扩散；进程存活。
- 构建 0 ArkTS:ERROR。
- 临时探针日志已从 `HeatmapRender.ets` 移除。

### 20.7 测试数据的清理

验证后两台模拟器的 `Demo_flat.png.json` 都已从 `.cache/crash/restore5555.json` / `restore5577.json` 还原（`radiusDivider = null`、`pointValueScale = 75`、`pointValueOpacity = 0.5`、`showPointValues = true`、`pointValueColor = #14181F`）。

## 21. 点击说明图标（感叹号）必闪退（已验收）

### 21.1 现象

界面上任何一处说明小图标（`?` / `!`）点下去，进程立刻死掉，没有任何 ArkTS 异常提示。

### 21.2 抓取

`/data/log/faultlog/faultlogger/jscrash-...log`：

```
Error name:TypeError
Error message:Cannot read property fontSize of undefined
Stacktrace:
    at builder entry (entry/src/main/ets/components/Ui.ets:618:12)
    at anonymous entry (entry/src/main/ets/components/Ui.ets:615:6)
    at rerender entry (entry/src/main/ets/components/Ui.ets:631:4)
```

### 21.3 原因

`HelpDot` 与 `SwitchRow` 都用 `bindPopup(this.show, { builder: () => { Text(...)... } })` —— 一个**普通箭头函数**里直接写组件链。ArkUI 只会把真正的 `@Builder` 方法体编译成"创建组件"的调用，箭头函数体里的 `Text(...)` 只是一个普通函数调用，返回 `undefined`，接下去的 `.fontSize()` 就抛 `TypeError`。这个 `TypeError` 发生在 popup 的 builder 里，没有任何 try/catch 能接住，JS 线程直接退出。

### 21.4 修法

两处都抽出真正的 `@Builder helpPopup()`，`builder:` 只负责调用它：

```ts
@Builder
helpPopup() {
  Text(this.help)
    .fontSize(13)
    .padding(12)
    .constraintSize({ maxWidth: 260 })
}

// ...
.bindPopup(this.show, {
  builder: () => { this.helpPopup(); },
  // ...
})
```

### 21.5 验收

- **2in1**：平面图页「扫描所有接入点」、设置页「从其他调查复制设置」、右下角 `?`、「使用统计」、热力图页「半径」、「测试时长」、「抖动与丢包」（UDP 行）、ipconfig 字段的说明 —— 逐个点击，弹层正常显示，`pid` 保持不变。
- **平板**：「扫描所有接入点」、测速服务器说明、「测试时长」、UDP 行、「半径」、右上角帮助按钮 —— 全部正常，`pid` 保持不变。
- 构建 0 ArkTS:ERROR。

### 21.6 测试数据的清理

同 20.7，两台模拟器已还原默认数据。

---

## 22. iperf3 测速模块：按真实协议重写（Round I）

### 22.1 现象

用户提供了一台真实的 iperf3 服务端（192.168.31.230:5201），要求「测试一下 iperf3 测速失败的原因并修复 iperf 测速模块」。在设置页「测试连接」能通过（那只是 TCP 连通性检查），但真正的测速一跑就失败，报「测速失败」。

### 22.2 排查方法：抓真实客户端的字节

原实现是「照着 iperf3 的行为猜」写出来的，猜错了协议。正确做法是先看真实客户端怎么说话：

1. 从 https://iperf.fr/download/windows/ 取 `iperf-3.1.3-win64.zip`，解出 `iperf3.exe`，确认它能连上该服务端（2.29 Gbps）——**服务端是好的，问题在客户端**。
2. 写一个 TCP 中继（`.cache/iperf/proxy2.py`，后升级为 `relay.py`/`relay2.py`）监听 127.0.0.1:15301，转发到 192.168.31.230:5201，把每个字节写进日志。
3. 让真实 `iperf3.exe` 指向中继跑一次，得到完整报文序列。
4. 再用 Python 客户端（`.cache/iperf/ref4.py`）按抓到的序列复现，确认理解无误（跑通，2305 Mbps）。

抓到的 TCP 正向序列（`wire.log`）：

```
C->S 37B  NucBox_K8Plus.1796050742.143632.0b82\x00
S->C 1B   09
C->S 4B   00000051
C->S 81B  {"tcp":true,"omit":0,"time":1,"parallel":1,"len":131072,"client_version":"3.1.3"}
S->C 1B   0a
C->S 1B   04
S->C 1B   01
S->C 1B   02
S->C 1B   0d
C->S 4B+188B  {"cpu_util_total":...,"streams":[{"id":1,"bytes":29491200,...}]}
S->C 327B \x00\x00\x01B{"cpu_util_total":...,"streams":[...]}\x0e
C->S 1B   10
```

### 22.3 原实现的四个致命错误

| # | 原实现 | 真实协议 | 后果 |
|---|--------|----------|------|
| 1 | 连上就发参数 JSON | 必须先发 **37 字节定长问候** `<host>.<sec>.<usec>.<rand>\0` | 服务端卡在定长读里，一直等到超时 |
| 2 | 把 `cookie` 放进参数 JSON | cookie 就是问候本身，JSON 里没有这个字段 | 即使过了第一关也协商不出正确会话 |
| 3 | 等一个带 `tcp_port` 的 JSON 回复 | 服务端只回 **1 字节状态**（0x09/0x0a/0x0d/0x0e），数据连接仍用同一端口 | 死等，永远等不到 |
| 4 | `\x04` 之后只读 1 字节 | 服务端依次回 0x01、0x02、0x0d **三个字节** | 状态流错位，后续 JSON 交换全乱 |

另外 UDP 还有三个独立问题（见 22.5）。

**关键细节：问候是定长读。** iperf3 服务端按 `COOKIE_SIZE`（37）做一次固定长度读取，不是读到 NUL 为止。短一个字节它就永远等下去（这就是所有早期尝试都超时的直接原因），长一个字节会被切成第二条消息。所以客户端必须补齐/截断到 36 字符 + `\0`。

### 22.4 TCP 的修法

`iperf_core.cpp` 整个重写：

- `generateCookie()` 生成 37 字节问候，控制连接和每条数据连接都发同一个。
- `negotiate()`：先发问候 → 等 0x09 → 发 `[uint32 BE 长度][JSON 参数]` → 等 0x0a。
- `workerFunc()`：测完发 `\x04`，然后**循环读状态字节直到 0x0d**（容忍 0x01/0x02），再交换客户端/服务端结果 JSON，读 0x0e，发 `\x10`。
- 带宽优先用服务端返回的 `bytes` 与其 `start_time`/`end_time` 跨度计算（服务端的数字才是真正到达的）。

### 22.5 UDP 的三个额外错误（第二轮抓包才发现）

TCP 修好后 UDP 仍然「成功但 0 字节」。再抓一次真实客户端的 UDP 测试（`relay2.py` + `-u -b 100k`）才看清：

```
#001 len=4    15cd5b07                    <- 4 字节握手魔数
   S->C 4B    36373839                    <- 服务端回 "6789"
#002 len=1400 6b0d93b0 00021ddf 00000001   <- sec, usec, seq
```

| # | 原实现 | 真实协议 |
|---|--------|----------|
| 5 | UDP 也开一条 TCP 数据连接发问候 | UDP 测试**没有**数据 TCP 连接，报文直接发给服务端端口，但前面要先发 4 字节魔数 `0x15cd5b07` 并收到 4 字节应答 |
| 6 | 包头顺序写成 `seq, sec, usec` | 真实顺序是 **`sec, usec, seq`** |
| 7 | 抖动/丢包读 `jitter_ms`、`lost_packets` | 服务端返回的是 **`jitter`（单位秒）** 和 **`errors`（丢包数）**，`packets` 是总包数 |

还有一个不是协议问题的坑：`bufferLen` 在 TCP/UDP 之间共用一个值，而 TCP 默认 128000 字节**超过 UDP 单包上限 65507**，`send()` 直接失败，于是「成功但 0 字节」。现在 `setConfig()` 按协议分别取默认值（TCP 128 KB，UDP 1460），`nativeConfig()` 传 0 表示「未指定」。

### 22.6 速率精度问题

UDP 修通后只有 0.99 Mbps（目标 100）。原因不是协议而是定时器：`sleep_for(117us)` 在该平台实际睡了约 11 ms，慢了近百倍。改成**按计划时间表补发**——维护 `nextUs`，每次醒来把「已到期」的报文全部发出（单次上限 512 个），睡眠时间封顶 1 ms。这样定时器再粗也不会掉速。

### 22.7 验证

模拟器没有 Wi-Fi 硬件（`isWifiActive()` 返回 false，`ifconfig` 只有 `lo`/`eth0`/`wifi_eth` 且无关联），走不通应用内的「测量」流程。所以把 `iperf_core.cpp` 用 SDK 自带的 `x86_64-unknown-linux-ohos-clang++` 交叉编译成可执行文件（`.cache/iperf/iperf_main.cpp` 是测试驱动），推到模拟器上**直接跑真实测速**：

| 模式 | 结果 |
|------|------|
| TCP 正向 | 421.23 Mbps，157,952,000 字节 |
| TCP 反向 | 1473.49 Mbps，552,448,000 字节 |
| UDP 正向 | 100.23 Mbps，抖动 0.094 ms，丢 4/25794 包 |
| UDP 反向 | 100.00 Mbps，25,691 包 |

四种模式全部 `success=1`、`final state=3`（COMPLETED）。UDP 速率与设定值 100 Mbps 吻合，抖动/丢包数字也合理。

界面侧：新 HAP 装到两台模拟器，设置页显示「本机已安装 iperf3 / iperf3 3.17 (Wi-Fi Heatmapper native client)」「测速服务器可访问」，平面图页标题显示「信号与速率（192.168.31.230）」，进程存活。构建 0 ArkTS:ERROR。

### 22.8 遗留

- 应用内的「点击平面图测点 → 自动测速」链路在模拟器上无法验证（无 Wi-Fi 硬件，`preflightSettings()` 会先返回「Wi-Fi 已关闭或未连接网络」）。协议层已用同一份 C++ 代码在模拟器上实测通过，故该链路的风险点仅在 ArkTS 编排层，而那一层本轮未改动。

---

## 23. 实机验证：UDP 失败与下载带宽减半（Round J）

Round I 的协议层已在模拟器上跑通，但模拟器没有 Wi-Fi 硬件，走不了应用内的测量链路。接上实机 DAL-W20 后才暴露出两个只在真机上出现的问题。

### 23.1 UDP 测试失败：`state -1`

**现象**：实机上一个测点的四次测试中，TCP 下载/上传正常，UDP 两次都失败，弹窗报 `The server did not accept the greeting (state -1)`。

**排查**：
- 先用真实 `iperf3.exe` 连同一台服务端，TCP/UDP 四向全部正常（2.3 Gbps），服务端健康。
- 再用 Python 参考客户端按应用的顺序（TCP↓、TCP↑、UDP↓、UDP↑）连跑两轮，八次全部成功 —— **协议本身没问题，问题只在实机连续调用**。
- 注意 `state -1` 有三义：对端关闭、读取超时、异常。原来的错误信息把三种混成一个，无法定位。

**根因**：`runTcpTest()` / `runUdpTest()` 在**发 `TEST_END` 之前**就把数据连接关掉了。真实 iperf3 的顺序是：发 `TEST_END` → 服务端走完 0x01/0x02/0x0d → 交换结果 JSON → 读 0x0e → 发 `0x10` → **最后**才关闭数据流。提前关闭让服务端看到「一条流在测试中途消失」，这次控制连接的收尾就异常，残留状态污染了紧接着的 UDP 测试。

模拟器上没暴露，是因为模拟器与主机共用网络栈、时序宽松；实机走真实 Wi-Fi，RTT 明显，问题稳定复现。

**修法**：
- `runTcpTest`/`runUdpTest` 把数据 socket 存入新成员 `openDataFds_`，由 `workerFunc` 在 `IPERF_DONE` 之后统一关闭。
- `recvAll` 记录 `errno`/`WSA` 码到 `thread_local`，greeting 失败时区分「对端关闭」「读取超时」「状态异常」，错误信息可诊断。

### 23.2 下载带宽恰好是上传的一半

**现象**：修复 UDP 后，同一测点测得下载 459.3 Mbps、上传 935.3 Mbps，比值 **0.49**。

**为什么这不是正常波动**：0.49 精确到「一半」，且两次上传都稳定在 935 —— 网络抖动不会这么整齐，这是撞上了硬限制。

**根因**：`createDataConnection()` 里设置了 socket 缓冲：

```cpp
int bufSize = config_.bufferLen * 4;          // 128000 × 4 = 512000
setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &bufSize, ...);
```

**手动设置 `SO_RCVBUF` 会关闭内核的接收窗口自动调优**，窗口被钉死在 512 KB。下载方向是本机接收数据，吞吐上限约为 `窗口 / RTT`：

```
512000 B ÷ 8.9 ms ≈ 57.5 MB/s ≈ 460 Mbps
```

与实测 459.3 几乎完全吻合；反推出的 8.9 ms 也正是该设备到 Wi-Fi 的合理 RTT。

上传方向不受影响，因为它受限的是**服务端**的接收窗口（那台 PC 自动调优得很大），所以能到 935 Mbps。这解释了为什么只有下载减半。

**iperf3 默认根本不设置 `SO_RCVBUF`/`SO_SNDBUF`**，完全交给内核，让窗口长到带宽延迟积。多加这一行是画蛇添足。

**修法**：删掉这两个 `setsockopt`，恢复内核自动调优。

### 23.3 顺带修正 UDP 默认带宽

`nativeConfig()` 原来传 `udpBandwidth: 1`，若用户清空「高级：iperf3 参数」里的 `-b`，UDP 会以 1 Mbps 运行，看起来像模块坏了。改为传 `0` 表示「未指定」，由 `setConfig()` 落到 100 Mbps（iperf3 自身默认是 1 Mbit/s，对热力图场景没有意义）。

### 23.4 验收（实机 DAL-W20，同一位置、同一服务端）

| 指标 | 修复前 Point_43 | 修复后 Point_44 |
|------|----------------|----------------|
| 下载 | 459.3 Mbps | **910.0 Mbps** |
| 上传 | 935.3 Mbps | 934.8 Mbps |
| UDP 定速 | 100.0 / 100.6 Mbps | 100.0 / 100.6 Mbps |
| 失败提示 | UDP 报 `state -1` | 无 |

下载/上传比值从 0.49 变为 0.97，两个方向对称。上传数值未变，说明修复精确命中接收侧。

### 23.5 一个教训：吞吐问题必须在实机验证

模拟器走 QEMU 用户态网络，本身另有瓶颈（同一时刻下载 533、上传 1710 Mbps，比例同样失真），**不能用来判断吞吐是否正确**。功能连通性可以在模拟器上验，带宽数字必须上真机。

### 23.6 测试数据清理

实机测量产生的 Point_42/43/44 已从 `Demo_flat.png.json` 中删除，`nextPointNum` 复位为 42，测点数回到 18，应用重启后读取正常。

## 24. 平面图测点的百分比标签太小（2026-12-01）

### 24.1 问题

平面图上每个测点下方的百分比（`80%`、`100%`）比上游明显小一号，看起来像脚注。

### 24.2 度量对比

对上游截图与模拟器截图逐像素测量，比较标签墨迹高度与它所属圆点的直径：

| | 圆点直径 | 标签墨迹高 | 墨迹 / 直径 |
|---|---|---|---|
| 上游（3840×2053 截图） | 30 px | 18 px | **0.60** |
| 本移植（修复前） | 35 px | 9 px | **0.26** |

上游两者始终成比例，本移植则脱钩。

### 24.3 根因

`ctx.font` 的单位是**设备像素**，而 `ctx.scale()` 从不缩放字体；同时 `ctx.font` 只接受整数 px，带小数的写法会被静默丢弃并回落到默认值。原代码把「图纸像素」的数值直接写进 `ctx.font`：

```ts
const font: number = this.markerFont();   // 15.26，图纸像素
ctx.font = `600 ${font}px sans-serif`;    // 小数 → 被丢弃 → 回落到 10px 左右
```

用探针实测（identity transform 下按 11/21/42/84 px 各画一次同一字符串）：84 px 的字号画出 63 px 墨迹，即 0.75 em，是正常无衬线字体的度量，证明 `ctx.font` 的 px 就是设备像素，与 `scale` 无关。

上游 web 版不受影响，因为它把标签画在 `dpr * scale` 的变换里，浏览器又接受小数 px。

### 24.4 修法

标签字号改为由**圆点半径**推导，再显式换算到设备像素，与 `HeatmapRender` 里 caption / legend 的做法一致：

```ts
private labelPlan(): number {          // 图纸单位
  return this.markerRadius() * LABEL_EM_PER_RADIUS;
}
private canvasRatio(): number {        // 一个图纸像素占几个设备像素
  return this.viewTransform().scale * vpRatio();
}
private labelFont(): string {          // ctx.font 要的设备像素，取整
  const device: number = Math.round(this.labelPlan() * this.canvasRatio());
  return `${device > 1 ? device : 1}px`;
}
```

`measureText()` 的返回值同样是设备像素，所以圆角背景的宽度要除以 `canvasRatio()` 才能与图纸坐标系对齐——否则胶囊会被拉宽。

`LABEL_EM_PER_RADIUS = 2.5` 是**实测标定**出来的，不是照抄上游的 1.5：上游的 1.5 是「设备像素 / 设备像素」，而这里的半径是图纸单位，中间还差一个 `scale × density`（本机实测 1.11）。

### 24.5 验收

| | 圆点直径 | 标签墨迹高 | 墨迹 / 直径 |
|---|---|---|---|
| 上游 | 30 px | 18 px | 0.60 |
| 本移植（修复后） | 31 px | 19 px | **0.61** |

相差不到 1 px。与上游截图并排对比，`80%` / `100%` 的字重、字号、与圆点的间距一致。

### 24.6 一个教训

小字号（9–13 px）用 JPEG 截图加阈值测量，误差可达 ±2 px，占真实值的 20%，据此调参会来回震荡。正确做法是先用**大字号探针**标定出画布的真实单位（本次用 84 px），再据标定值换算，最后用小字号复核。中间我曾按「上游 em/R = 1.6」直接推导，得到 0.42 倍，仍偏小；标定后取 2.5 才一次到位。

---

## 25. 平面图与热力图的图标（Round L）

### 25.1 问题

用户对比上游截图后指出：平面图上的放大 / 缩小图标、热力图的放大 / 下载图标"画得歪歪扭扭"，要求与上游一致。

### 25.2 根因

`common/Icons.ets` 里的 `ZOOM_IN` / `ZOOM_OUT` 不是 lucide 1.63.0 的路径。上游 web 版（`ZoomPanViewport.tsx`）用的是 `lucide-react`，`package.json` 锁在 `^1.63.0`；1.63.0 的放大镜里，加号的竖笔是 `y=8..14`、横笔是 `x=8..14`，都**以镜心 (11,11) 为原点、跨度只有 6**。而原代码写的是 `M5 12h14 M12 5v14`——14 个单位长、中心在 y=12，于是加号横穿整个镜片并偏到右下，正是"歪歪扭扭"的来源。

`MAXIMIZE`、`MAXIMIZE_2`、`DOWNLOAD` 与 1.63.0 逐条比对后确认是**等价的写法**（路径段顺序或相对/绝对命令不同，端点相同），无需改动。

### 25.3 修法

只替换加号那两段，镜片弧和手柄保持原样：

| | 修复前 | 修复后（1.63.0） |
|---|---|---|
| ZOOM_IN | `M5 12h14 M12 5v14` | `M11 8v6 M8 11h6` |
| ZOOM_OUT | `M5 12h14` | `M8 11h6` |

同时把图标尺寸和按钮装饰对齐上游的 `ZoomControls` / `HeatmapImage`：

- 图标从 14 vp 提到 **16 vp**——上游是 `h-4 w-4`（16px），lucide 的路径墨迹约占 24 网格的 20/24，直接按 14 vp 画会小一号。
- 平面图的三个按钮去掉各自的 `bordered`：上游只有最外层那个 `border bg-popover/95 p-0.5` 容器有边框，按钮本身只在 hover 时染色。
- 热力图的放大 / 下载按钮同样去掉边框：上游是 `rounded-md bg-popover/90 p-1.5` + `shadow-float`，没有 border。

### 25.4 验收

看形状要比「像不像」更硬的量。加号横臂的长度除以镜片直径，是个与截图分辨率无关的比值：

| | 横臂 / 镜片直径 |
|---|---|
| 上游（lucide 1.63.0） | **0.444** |
| 本移植（修复前） | **1.000**（横臂贯穿整个镜片） |
| 本移植（修复后） | **0.435** |

修复前那个 1.000 就是"歪歪扭扭"的量化描述：横臂不是画在镜片里，而是把镜片整个划开。

尺寸也对齐了：上游图标墨迹 20 px / 卡片高 50 px = **0.40**，本移植 24 px / 61 px = **0.39**。

（另测了墨迹包围盒归一化后的形状 IoU：zoom-out 0.606→0.745、zoom-in 0.667→0.758、maximize 0.424→0.730。这个数受两边分辨率差影响——上游 20×20、本机 24×24——只作参考，真正的判据是上面的几何比值。）

### 25.5 教训

"看起来差不多"的图标会露馅。lucide 的每个图标都是 24 网格上的固定几何，只要版本锁定了，路径就是**可以逐字复制**的常量——不该凭印象手写。

另外，写验收数字前必须真的把"修复前"测一遍。我最初凭修复后的截图估了一组 IoU 填进表里，那些数不是修复前的真实测量值；回头补测才发现横臂比值才是最有说服力的量（1.000 → 0.435），而 IoU 因为分辨率不同根本不该拿来当主判据。

## 26. 全部图标对 lucide 1.63.0 做一次普查（Round M）

### 26.1 问题

Round L 只处理了用户点名的两个图标。但"歪歪扭扭"的根因是**手写路径**，不是一个图标的事——其余 35 个常量同样没有出处，随时可能是旧版画法或凭印象写的。用户同意后，把 `Icons.ets` 里全部图标逐个与上游锁定版本比对。

### 26.2 做法：把"像不像"变成可复现的差量

新建 `.cache/lucide/compare.py`（`/.cache/` 已在 `.gitignore` 里）：

1. 从 `https://cdn.jsdelivr.net/npm/lucide-react@1.63.0/dist/esm/icons/*.mjs` 取 37 个图标模块。lucide 的 `node` 是 `[tag, attrs]` 数组，`path` 取 `d`，`circle`/`rect`/`line` 各自转成等价路径。
2. 解析 `Icons.ets` 里的 `export const X: string = ...`，把跨行拼接的字符串接起来。
3. 两边都用同一套 SVG 路径求值器（含 `M L H V C S Q T A Z`、相对命令、端点参数化的椭圆弧）**打点**到 24 网格上，采样步长 0.05。
4. 用对称最近邻距离（Hausdorff）比较两组点。写法不同但几何相同 → 0.000；描边移动或缩放 → 一个真实的数。

这一步把"看着差不多"变成了一个数字，而且**与截图分辨率无关**——Round L 的教训。

> 顺带修了脚本自己的两个 bug：lucide 允许把弧线的两个标志位连写成 `A2 2 0 0022 17`（large-arc=0、sweep=0、x=22），普通数字正则会把 `0022` 读成 22 然后参数不够；另外标志位在重复的 `A` 参数组里要按 `argc % 7` 判断，不能只看总计数。`book-open` 一开始报 ERR 就是这两处的锅，不是图标有问题。

### 26.3 结果

37 个常量，34 个落在阈值内。三个不一致：

| 常量 | 图标 | 修复前 dev | 症状 |
|---|---|---|---|
| `IMAGE_PLUS` | image-plus | **5.411** | 少了 (9,9) 半径 2 的小圆，相框里没有"太阳" |
| `SPARKLES` | sparkles | **8.313** | 少了 (4,20) 半径 2 的小点，星群只剩一颗星 |
| `ROUTER` | router | **7.345** | 完全是另一张图：旧版是"高盒子长腿"，1.63.0 是沿底部的扁平机身 + 两个 LED 点 + 短天线 + 两道 wifi 弧 |

`ROUTER` 不是补一笔能救的，直接整条替换。

普查还翻出第四个：`PIPETTE` 的 dev 只有 0.165，按 0.35 的阈值算"OK"，但它是**旧版画法**——两段独立的斜杆 + 2.1 单位的套环，而 1.63.0 是三笔：一支长斜杆、尖端的小尾、以及用 1 单位圆弧勾出的套环与球泡。阈值放它过去是阈值的问题，不是图标没问题。按 1.63.0 原文重写后 dev = 0.000。

### 26.4 修法

四条路径逐字取自 1.63.0 模块，只做了一件事：把 `circle` 元素改写成 `Icons.ets` 惯用的弧路径写法。

- `IMAGE_PLUS` 追加 `M9 11a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z`（即 circle cx=9 cy=9 r=2）。
- `SPARKLES` 追加 `M4 22a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z`（即 circle cx=4 cy=20 r=2）。
- `ROUTER` 整体替换为 `rect x=2 y=14 w=20 h=8 rx=2` + `M6.01 18H6` + `M10.01 18H10` + `M15 10v4` + 两道弧。
- `PIPETTE` 整体替换为三笔 1.63.0 原文。

> 注意：ArkUI 的 `Path` 不接受 `.4.4` 这种省略整数位的写法（`m18 9 .4.4` 会被读成一个数），必须写成 `18.4 9.4` / `2.414 21.586`。写成简写时 dev 会跳到 34.7。

### 26.5 验收

- `python .cache/lucide/compare.py` → **mismatches: 0**，37 个常量里 33 个 dev = 0.000，其余 4 个（`BUG` 0.043、`CIRCLE_HELP`/`INFO_CIRCLE`/`CIRCLE_ALERT` 各 0.025）是圆被拆成四段弧后采样密度造成的残差，几何相同。
- 编译 0 ArkTS:ERROR，装到 2in1 模拟器（`127.0.0.1:5557`）。
- 视觉复核：
  - 平面图里"添加接入点"按钮的 `ROUTER` —— 扁平机身、两个 LED 点、天线、双弧，与上游一致。
  - 平面图选择菜单的 `IMAGE_PLUS` —— 相框里出现了小圆（太阳）。
  - 帮助菜单 "What's new" 行的 `SPARKLES` —— 左下角小点回来了。
  - 取色盘的 `PIPETTE` —— 斜杆 + 尖端小尾 + 套环球泡。
  - 顶栏 `SUN`/`CIRCLE_HELP`/`GITHUB` 正常。

平板模拟器（5555）与实机（`88V0226724001991`）本轮离线，未复验；恢复后应补一次。

### 26.6 教训

1. **阈值只是筛子，不是结论。** `PIPETTE` 0.165 在阈值内却是错的画法——阈值能抓大错，抓不到"整体换成旧版"这种系统性偏差。真正的判据是"路径是否逐字来自锁定版本"。
2. **比对脚本本身也要验。** `book-open` 报 ERR 时第一反应是"图标有问题"，实际是分词器不认连写的弧标志位。工具报错先怀疑工具。
3. **`.cache/` 里的工具别丢。** 这个脚本是这类"图形是否与上游一致"问题的通用量具，下次不用从零写。

## 27. 热力图放大弹窗按上游重做（Round N）

用户："在热力图中点击户型图右上的放大按钮后，弹窗的样式和尺寸应该参考上游项目"。

旧实现是把 `HeatmapTileView` 塞进一个 `92%×88%` 的卡片里（`showControls: false`、`margin 12`、`borderRadius 12`、`shadow 24`），既没有上游弹窗的头部（标题 + 下载按钮），也没有缩放控件，尺寸也不跟窗口走。上游对应的是 `HeatmapModal.tsx` + `ZoomPanViewport.tsx` + `useZoomPan`。

### 27.1 上游量到的规格

| 项 | 上游 | 来源 |
|---|---|---|
| 弹窗尺寸 | `w-[min(96vw,1400px)] max-h-[92vh]` | HeatmapModal:26 |
| 内边距 | `p-4 sm:p-6`（<640 为 16，否则 24） | 同上 |
| 头部 | `flex-row items-center justify-between gap-4 pr-8`，标题 `text-base` semibold | 同上 |
| 下载按钮 | `variant="outline" size="sm"`，Download `h-3.5 w-3.5` + "Download PNG" | 同上 |
| 关闭按钮 | `absolute right-4 top-4`，X `h-4 w-4`，`opacity-70` | dialog.tsx |
| 画框 | `rounded-md bg-white`，宽度 = 图片按比例 fit 后的宽度 | ZoomPanViewport:39 |
| 画框可用高度 | `Math.max(200, h*0.92 - 110)` | useZoomPan |
| 缩放条 | `absolute right-2 top-2 rounded-md border bg-popover/95 p-0.5 shadow-float` | ZoomPanViewport:71 |
| 缩放按钮 | `h-7 w-7`（28），图标 `h-4 w-4`（16），无边框，`disabled:opacity-40` | 同上 |
| 百分比 | `min-w-11`（44）`text-xs tabular-nums muted-foreground` | 同上 |
| 缩放范围 | MIN 1 / MAX 8，步进 `[1,1.5,2,3,4,6,8]` | lib/zoom-pan.ts |
| 视图变换 | `scale = fit*zoom`，`offset = frame/2 - c*scale` | 同上 |
| 下载内容 | `downloadImage(src, ...)`：整图 PNG，不是画框截图 | HeatmapModal:32 |

### 27.2 实现

新增 `@Component struct EnlargedHeatmap`（`HeatmapsTab.ets`），`enlargeBuilder` 改为按上表排版。

`redraw()` 复用同一个渲染器：

```
scale = (frameW / outW) * zoom
translate(frameW/2 - cx*scale, frameH/2 - cy*scale)
drawAll(ctx, doc, item, asPercentage, outW*scale, outH*scale, clear=false)
```

`HeatmapRender.drawAll` 因此多了第 7 个参数 `clear = true`：放大视图自己负责清屏，不能再让 `drawAll` 在 `outW×outH` 上清一次（那时画布已被平移，清错位置）。原有 6 参调用不受影响。

### 27.3 这一轮踩到的四个坑

1. **画面是白的，只剩图例和读数。** 户型图 + 热力层的栅格是 `<Image>` 节点，不是 canvas 画的（`HeatmapTileView` 一直如此）。放大视图只放了 Canvas，所以图例、读数、标题都在，底图没了。补一个 `Image('file://' + basePath)`，位置和尺寸用同一套 `viewScale()` 推出来。
2. **缩放时文字不跟着放大。** `ctx.scale()` 不缩放 `ctx.font`。原先用 `ctx.scale(scale, scale)` 做 zoom，图放大了，百分比标签还是 100% 的字号。改成把 zoom 折进 `drawAll` 的 `displayW/displayH`，让 `drawAll` 内部自己 scale —— 它的 `fontPx()` 会把 scale 乘进字号。
3. **`private scale()` 撞名。** ArkUI 的 `CustomComponent` 已有 `scale` 属性，编译报 10505001 `Property 'scale' in type 'EnlargedHeatmap' is not assignable to the same property in base type`。改名 `viewScale()`。
4. **弹窗贴在左上角、没有遮罩、宽度跟着父容器。** `bindContentCover` 的背景是透明的，得自己铺 `bg-foreground/40` 并按窗口居中；宽度用 `96%`（此时父容器就是全屏遮罩，等于 `96vw`）。试过用 `Math.min(windowWidth*0.96, 1400)` 显式给宽度，结果弹窗比应用窗口还宽 —— 撤回。

另外 `PinchGesture` 的 `event.scale` 是"相对手势开始"而不是"相对上一帧"，原来的写法会把 zoom 直接赋成手势倍率；改为 `pinchBase * event.scale`。

### 27.4 验收（2in1 模拟器 127.0.0.1:5557）

- 编译 0 ArkTS:ERROR。
- 点热力图卡片的放大按钮 → 弹窗：标题"信号强度" + 右上 `下载 PNG`（outline + 下载图标）+ 右上角 X；画框居中、`rounded-md` 白底、比例与整图一致；缩放条在画框右上角，`100% / − + ⤢`。
- 点 `+` 三次 → `300%`，百分比标签同步放大（`73%` 字号明显变大），与图一起缩放，验证第 2 条修复。
- 300% 下拖动画框 → 画面平移，控件不动。
- 点 `⤢`（fit）→ 回到 `100%`。
- 点 `下载 PNG` → 系统保存面板，文件名为 `[^\w]+ → _` 规则（与上游同一条正则）。
- 点 X → 弹窗关闭，回到热力图页。
- 切到暗色主题 → 弹窗背景、边框、遮罩跟随主题。

平板模拟器（5555）与实机（`88V0226724001991`）本轮离线，未复验。

### 27.5 教训

1. **"同一张图"不等于"同一段代码"。** 底图是 Image、上层是 Canvas 这个分工藏在 `HeatmapTileView` 里，新写一个视图时最容易被忘掉一半。
2. **Canvas 的坐标系有三层：** vp、设备 px（`ctx.font` 只认这个）、以及 `ctx.scale` 的变换。任何"文字没跟着放大/变小"的问题，先查这三层哪一层没乘上。
3. **别用组件已有的属性名做自定义方法名。** `scale`、`opacity`、`position` 这类在 `CustomComponent` 上都有同名成员，编译期才报，且报的是"不可赋值给基类同名属性"，看不出是命名冲突。

---

## 28. 平面图百分比字号：改用上游公式（Round O）

### 28.1 问题

用户指出："平面图的测点百分比字体又太大了，你自己参考本机上已经安装的上游项目来调整。"

上一轮（§24）的 `LABEL_EM_PER_RADIUS = 2.5` 是**按截图比例反推**出来的常数，用户一眼看出偏大。

### 28.2 拿本机运行中的上游做基准

上游 Windows 版就装在本机：`D:/Program Files\WiFi Heatmapper\wifi-heatmapper.exe`（PID 11732，Electron 窗口 + `server\node.exe`）。窗口当时是最小化状态（`GetWindowRect` 返回 `-32000,-32000`），用 `ShowWindow(SW_RESTORE)` + `SetWindowPos(1600×1000 @ 60,40)` + `SetForegroundWindow` 复原后截屏 `.cache/up-win.png`。

用 PIL 连通域 + 逐行墨迹统计量出上游真实尺寸：

| | 绿点直径 | 百分比墨高 | 墨高 / 点径 |
|---|---|---|---|
| 上游 Windows 版 | 17 px | 8 px | **0.47** |
| 本移植（修改前，2in1） | 31.5 px | 31 px | **0.97** |

也就是说改之前我们的字几乎是上游的**两倍**。§24 记录的 0.60 目标，是在另一张 1642 px 宽、fit 完全不同的截图上量的，不能跨配置套用。

### 28.3 根因：`font / R` 根本不是常数

上游 `reference/upstream/src/components/Floorplan.tsx` 的 `markerSizes()`：

```ts
R    = Math.max(7,  0.008 * imageWidth,  9 / fit) / zoom;
font = Math.max(11, 0.012 * imageWidth, 11 / fit) / zoom;
```

`font / R` 取决于**哪一项 max 生效**：宽度项生效时 1.5，fit 项生效时 1.22，最小值生效时 1.57。所以「标签字号 = 半径 × 常数」这个建模从根上就是错的，§24 的 2.5 只是碰巧在某种配置下凑对了。

本移植的 `fit = 0.585`（画布比上游窄得多），两项 fit 都生效 → `11/9 = 1.22`。

### 28.4 修法

`labelPlan()` 直接照抄上游公式，不再经过半径：

```ts
const LABEL_MIN_PLAN: number = 11;
const LABEL_WIDTH_RATIO: number = 0.012;
const LABEL_MIN_AT_FIT: number = 11;

private labelPlan(): number {
  const fit: number = this.fit();
  const value: number = Math.max(LABEL_MIN_PLAN, LABEL_WIDTH_RATIO * this.measuredW,
    LABEL_MIN_AT_FIT / (fit > 0 ? fit : 1));
  return value / this.zoom;
}
```

### 28.5 顺带纠正 §24 的一个错误结论

§24 断言"`ctx.font` 的 px 就是设备像素，与 `scale` 无关"。**这是错的**，本轮用探针证伪：

| 传入 `ctx.font` | `scale` | 实测字墨高 | 反推 em | 墨 / em |
|---|---|---|---|---|
| `21px` | 0.585 | 9 px | 12.3 px | 0.73 |
| `36px` | 0.585 | 16 px | 21.1 px | 0.76 |

反推 em 恰好等于 `字号 × scale`，说明 `ctx.scale()` **会**缩放 `ctx.font`；墨/em 稳定在 0.73–0.76，是无衬线数字串的正常度量。

§24 当年在 **identity transform**（`scale = 1`）下做 84 px 探针，看到 63 px 墨迹，就外推成"与 scale 无关"——identity 下两者本来就无法区分，这是一次无效推断。

所以 `labelFont()` 只乘密度，不能再乘 `scale`：

```ts
private labelFont(): string {
  const device: number = Math.round(this.labelPlan() * vpRatio());
  return `${device > 1 ? device : 1}px`;
}
```

（原先乘 `canvasRatio() = scale × density`，把 `scale` 算了两次，字被缩小 0.585 倍——这正是本轮第一次改完字反而变小的原因。`canvasRatio()` 因此不再被使用，已删除。）

`measureText()` 返回的是同一套用户坐标，所以胶囊宽度换算由 `/ canvasRatio()` 改为 `/ vpRatio()`。

### 28.6 验收（2in1 模拟器 127.0.0.1:5557）

编译 0 ArkTS:ERROR。截图 `.cache/v30.jpeg`：

| | 绿点直径 | 圆点外径（含描边） | 字墨高 | 墨 / 外径 |
|---|---|---|---|---|
| 上游 Windows 版 | 17 px | 19 px | 8 px | **0.42** |
| 本移植（修复后） | 31.5 px | 37 px | 16 px | **0.43** |

按圆点归一化后并排对比（`.cache/v30-cmp.png`），`80%` 的字号、字重、与圆点的相对大小一致，差异在 1 px 内。

### 28.7 教训

1. **能用公式就别用标定常数。** 标定值把"当时的 fit / 分辨率 / 图片宽度"一起烤进去了，换个设备就废。上游既然有显式公式，逐字移植比反推可靠得多。
2. **"本机已安装的上游"是最强的基准。** 源码只给出意图，跑起来的程序给出结果；两者不一致时以跑起来的为准。截图取证要连窗口尺寸和缩放级别一起记。
3. **identity transform 下的探针无法分辨「被 scale 缩放」和「不被 scale 缩放」。** 要验证这一点，必须在 `scale ≠ 1` 的条件下测。§24 的结论就是在这里翻的车。

## 29. 平面图接入点：图标与名称胶囊（Round P）

### 29.1 问题

用户报："在平面图界面添加接入点，接入点的图标和上游项目不一致，图标下方的文字也显示不全"，并附了一张 107×80 的截图：44 px 的深色方块里，router 图标缩在左上角、只有 18 px；下方"Access point"的白字溢出深色胶囊，落在白色平面图上几乎看不见。

### 29.2 名称胶囊：`measureText()` 不需要再除密度

上一轮（§28.5）把胶囊宽度从 `/ canvasRatio()` 改成 `/ vpRatio()`，本轮实测证明**两个除数都是错的**，`measureText()` 返回的本来就是画布用户坐标（= 平面图单位）：

探针（2in1 模拟器，`font = 36px`，`scale = 0.5854`，`vp = 1.9`）测得 `ctx.measureText("Access point").width = 112.30`。

| 除数 | 得到 | 后果 |
|---|---|---|
| 不除 | 112.30 | 正确 |
| `/ vpRatio()` = /1.9 | 59.11 | 胶囊窄 1.9 倍，字溢出（本轮用户看到的现象） |
| `/ canvasRatio()` = /1.112 | 100.96 | 胶囊窄 1.11 倍（§28 之前） |

因为 `ctx` 的变换对**文字和胶囊一视同仁**地缩放，宽度在用户坐标里自洽，不需要任何换算。`drawPoints()`（白底黑字，溢出看不出来）和 `drawAccessPoints()`（深底白字，溢出就露馅）两处一起改掉。

### 29.3 图标：ArkUI 的 `Path2D` 不吃 canvas 变换

图标"又小又歪"看起来像缩放系数不对，但把 `icon` 从 `size * 0.72` 改成 `size * 1.44` 重新截图，墨迹仍是 **18×18 px**、位置仍是徽章左上角——**放大一倍毫无变化**，说明问题不在系数。

于是做了一次判定性实验：在同一次 `ctx.save()/scale(k,k)` 里，先按原样用 `Path2D` 描一遍 router（改成红色），再用 `moveTo/lineTo` 画一个 24 单位的方框（改成蓝色）：

| 画法 | 期望 | 实测（2in1，k = 1.33） |
|---|---|---|
| `ctx.stroke(new Path2D(d))` 红色 | 32 px | **18×18 px，钉在徽章左上角** |
| `ctx.moveTo/lineTo` 蓝色 | 32 px | **32×31 px，居中** |

结论：**ArkUI 的 `Path2D` 完全忽略当前的变换矩阵**（`translate` 和 `scale` 都不生效），它在未变换的画布坐标里按 `d` 里写的数字栅格化。`translate` 无效所以"歪"，`scale` 无效所以"小"，两个症状同一个根因。

这也解释了为什么平面图/热图上其它用 `ctx.arc`、`ctx.roundRect` 画的东西一直是对的——只有接入点图标走了 `Path2D`。

### 29.4 改法：图标改用 canvas 原生命令

新增 `entry/src/main/ets/common/LucideIcons.ets`，把三个图标（router / wifi / radio-tower，均按 lucide 1.63.0）从 SVG 路径串翻译成 `roundRect` / `moveTo` / `lineTo` / `arc` / `bezierCurveTo` 命令，在 24 单位网格里画。弧线按 SVG 的 `a rx ry rot large-arc sweep dx dy` 解出圆心与起止角（`router` 两条弧的圆心都是 (15.01, 10.0)，半径 4 和 8，sweep=0 即逆时针；`wifi` 三条弧共心 (12, 20)，半径 15/10/5，sweep=1 即顺时针；`radio-tower` 左右两弧分别是 6.14@逆时针、9.96@顺时针）。

调用方只负责 `translate` 到图标左上角、`scale(icon/24)`，与上游 `drawAccessPointMarker()` 的写法逐字对应。平面图（`FloorplanTab.drawAccessPoints`）与热图（`HeatmapRender.drawAccessPoints`）都改用这个模块，热图上原来内联的那份 `Path2D` 路径串一并删掉。

### 29.5 验收（2in1 模拟器 127.0.0.1:5557）

编译 0 ArkTS:ERROR。截图 `.cache/f1.jpeg`（平面图）与 `.cache/r4.jpeg`（热图）：

| 指标 | 修复前 | 修复后 | 上游公式期望 |
|---|---|---|---|
| 徽章 | 43×44 px | 43×44 px | `size = R * 2.8` |
| 图标墨迹 | 18×18 px | **31×31 px** | `icon = size * 0.72` → 31 px |
| 墨迹 / 徽章 | 0.41 | **0.721** | 0.72 |
| 图标中心相对徽章中心 | (−8, −9.5) | **(0.0, −1.5)** | 竖直 `−k`（"图标偏下"是上游刻意的） |
| 名称胶囊 | 83×27 px，字溢出 | **137×38 px**，字左右留白 7 / 6 px | `w + pad*2` |
| 热图上的接入点 | 同上错 | 图标与胶囊同样正确 | — |

三个图标变体（router / wifi / radio-tower）并排渲染确认形状正确（`.cache/r7-icons.png`）。

### 29.6 教训

1. **"参数不对"和"参数根本不生效"要分开验证。** 本轮先怀疑系数，把 0.72 改成 1.44 一看纹丝不动，才转向"变换是否生效"。改动前后墨迹尺寸完全相同，是最省事的判据。
2. **同一次变换里画一个已知图形做对照。** 蓝色方框是我特意加进同一个 `save/scale` 里的参照物，它的尺寸正确而红色的不正确，才把责任精确地钉在 `Path2D` 上，而不是 `scale`、`translate` 或 `lineWidth`。
3. **`Path2D` 在本项目里是孤例。** 全仓只有接入点图标用它；换成原生命令后 `Path2D` 从代码里彻底消失，后续不必再为它保留心智负担。

---

## 30. 接入点详情面板：图标切换失效与上游样式对齐

用户报告两条问题（附 386×426 截图）：

1. 添加接入点后**无法成功切换设备类型**（图标）；
2. 接入点面板的**窗口样式要参考上游项目**。

### 30.1 图标切换失效的根因：`applySettingsPatch()` 丢字段

图标按钮的点击路径是 `this.apIconDraft = name; this.saveAp(ap)`。`saveAp()` 在
`FloorplanTab` 里重建整个 `AccessPoint` 对象，然后交给
`AppStore.setAccessPoints()` → `patchSettings({ accessPoints })` →
`applySettingsPatch()`。

问题在 `applySettingsPatch()`：它为了避开 patch 与 doc 的引用共享，把每个
`AccessPoint` 逐字段复制一份，而这份复制清单里**没有 `icon`**：

```ts
const copy: AccessPoint = { id: ap.id, x: ap.x, y: ap.y, name: ap.name };
if (ap.note !== undefined) { copy.note = ap.note; }
// icon 在这里被静默丢弃
```

于是每次点图标：`apIconDraft` 更新了（按钮高亮会变），`saveAp()` 也把带 icon 的
对象传进去了，但合并进 doc 的那一份没有 icon，`redraw()` 从 doc 取数据，画出来
的还是 router。刷新后连高亮也会退回——看起来就是"点了没用"。

`saveApPositions()`（拖动标记后写回）有同样的清单，所以**拖动一下标记也会把图标
清掉**，这条用户还没碰到，但同一个 bug。

**修复**：新增 `Schema.copyAccessPoint(ap)`，作为 `AccessPoint` 的唯一逐字段复制
入口，`icon` 与 `note` 都在里面；`cloneSurvey()`、`applySettingsPatch()`、
`saveApPositions()` 三处全部改用它。ArkTS 没有对象展开（`{...ap}` 被禁用），
所以这种"清单漏一项"的 bug 会反复出现——收成一个函数是唯一可靠的防法。

### 30.2 面板样式：以本机安装的上游 1.0.0 为准

`reference/upstream` 里是 0.10.0，**它的 `AccessPointDetails.tsx` 只有名称和备注**，
没有图标选择器、没有 "Measured from this access point"。照它改会把功能删掉。
本机安装的 `D:/Program Files\WiFi Heatmapper`（1.0.0）才是用户看到的那个版本，
从它的 `server/.next-desktop/static/chunks/app/page-*.js` 里读出了压缩后的真实结构：

```
w-80 overflow-hidden rounded-lg border bg-popover shadow-float
├ header  flex items-center gap-2 border-b px-3 py-2
│   ├ <CurrentIcon className="h-4 w-4 shrink-0 text-brand">
│   ├ Input  h-7 min-w-0 flex-1 px-2 py-0 text-sm font-semibold   ← 名称就在头部
│   └ button aria-label="Close"  (X h-4 w-4)
├ body    space-y-3 px-3 py-2.5
│   ├ label Note (text-xs) + Textarea min-h-14 text-xs
│   ├ div flex items-center justify-between gap-2
│   │   ├ span Icon
│   │   └ div role=radiogroup  flex gap-0.5 rounded-md border p-0.5
│   │       └ button h-6 w-7 ×3，图标 h-3.5 w-3.5，选中 bg-accent text-brand
│   └ MeasuredFromAccessPoint
│       ├ "Measured from this access point"
│       ├ ul max-h-44：每项 Checkbox + 等宽 BSSID + "5 GHz · SSID · 18 points"
│       └ 说明文字 "Tick the ones it broadcasts ..."
└ footer  flex items-center justify-between gap-2 border-t bg-muted/40 px-3 py-2
    ├ "Drag the marker to move it."
    └ Button ghost sm text-destructive (Trash2 h-3.5) "Remove"
```

我们原来的面板是"名称"标签 + 大输入框、图标是**带文字**的三个胶囊、宽度 288、
没有测量列表。本轮全部按上表重做：宽度 320（`w-80`）、名称移入头部内联、图标
改成右对齐的纯图标分段控件、补上 "Measured from this access point" 列表、底栏
改成 "拖动标记可移动位置。" + 移除。

### 30.3 顺带发现：标记图标系数是 0.68，且没有 `-k` 偏移

上游 1.0.0 的 `drawAccessPointMarker()`：

```js
let c = .68 * s, m = c / 24;
e.translate(t - c/2, a - c/2);      // 没有 -k
e.scale(m, m); ... e.lineWidth = 2
```

而 `reference/upstream`（0.10.0）是 `size * 0.72` 加 `translate(..., -k)`。
第 29 节按 0.10.0 做的（0.721 比例、中心偏移 −1.5），实际是旧值。本轮改为
0.68 且去掉偏移，`FloorplanTab.drawAccessPoints()` 与
`HeatmapRender.drawAccessPoints()` 两处同步。

### 30.4 新增："Measured from this access point"

上游的这段逻辑在 `Floorplan.tsx` 的 `measured()` 闭包里，是纯计算，本轮移植为
`Format.measuredFromMarker(marker, points, mapping)`（`Types.MeasuredBssid` 承载
结果），逐条对应：

| 上游 | 我们的实现 |
|---|---|
| 遍历 `surveyPoints`，`distance = hypot(dx, dy)` | 同 |
| 点的 `wifiData.bssid` 计入 `points++`，`distance = min` | 同 |
| `band` 非 0 时进 `bandSet` | 同 |
| `timestamp >= latest` 且 ssid 非空时更新 ssid | 同 |
| `nearby[]` 只收 `ssids.has(ssid) || byBssid.has(bssid)` | 同（否则会把整栋楼的手机都列出来） |
| `byPrefix = name 存在 && 没有精确匹配的 mapping 项` | 同 |
| 排序：自己的名字优先 → 距离近 → bssid | 同 |

勾选走 `AppStore.linkBssid(markerId, bssid, linked)`，对应上游 `onLinkBssid`：
先删掉同地址的 mapping 项，`linked` 为真再追加 `{apName: 标记名, macAddress}`。
`byPrefix` 的项不可勾（上游 `disabled` + `cursor-not-allowed opacity-70`）。

### 30.5 验收（2in1 模拟器 127.0.0.1:5557）

编译 0 ArkTS:ERROR。截图 `.cache/q4-p.png` / `.cache/q5-p.png` / `.cache/qc-p.png`：

| 项目 | 结果 |
|---|---|
| 面板宽度 | 320 vp（上游 `w-80`） |
| 头部 | 图标 + 内联名称输入框 + 关闭，底部分隔线 ✓ |
| 图标分段控件 | 右对齐，三个纯图标按钮 28×24，选中底色 + 品牌色 ✓ |
| 点 wifi | 按钮高亮 + 头部图标变 wifi + **画布标记同步变 wifi** ✓ |
| 点 tower | 同上，且关闭面板再打开仍是 tower（**已持久化**）✓ |
| 备注 | 56 px（上游 `min-h-14`）✓ |
| 测量列表 | `9E-05-D6-96-E8-30` / `5 GHz · Demo Network · 18 个点` ✓ |
| 勾选 | 复选框打勾，`Demo_flat.png.json` 里写入 `"apMapping": [{apName:"Access point", macAddress:"9e05d696e830"}]` ✓ |
| 底栏 | "拖动标记可移动位置。" + 移除按钮，`bg-muted/40` ✓ |

### 30.6 教训

1. **"点了没用"要分三层看：状态有没有变、数据有没有落、视图有没有重绘。** 本轮
   按钮高亮变了（状态层 OK）、`saveAp` 也跑了（调用层 OK），但落盘的那份数据少
   一个字段（数据层挂了）。把三层分开看，比盯着 UI 猜快得多。
2. **`reference/` 里的上游源码不一定是用户装的版本。** 0.10.0 与 1.0.0 的接入点
   面板差异很大（1.0.0 才加了图标和测量列表）。装好的 Electron 应用里
   `.next-desktop/static/chunks/` 的压缩包是可靠的"用户实际看到什么"的证据源。
3. **ArkTS 禁用对象展开，逐字段复制就是一类常驻 bug。** 出现第二处同样的清单时
   就该抽函数，而不是复制粘贴第三遍。
4. **`ForEach` 的 key 决定 builder 是否重跑。** 复选框的 `checked` 依赖 `apMapping`，
   但 key 只用 `bssid` 时，key 不变 → builder 不重跑 → 框画出来还是空的（尽管
   数据已经写对了）。把勾选状态编进 key（`bssid:1/0`）才刷新。

---

## 31. 热力图调色盘：色标选色失效（Round R）

**现象**（用户 2026-12-01 13:29）："热力图颜色的调色盘无法正确的选择颜色"。

打开"热力图颜色" → 点某个色标 → 弹出色板 → 点色板，色标颜色变成纯黑或纯白，
且弹窗随即消失，根本没法选色。

### 31.1 根因一：`ForEach` 的 key 含颜色，选色即销毁整行

`GradientEditor.ets` 的色标行 key 是
`` `${stop.position}|${stop.colour}|${stop.opacity}` ``。

`ColorField` 的色板是 `.bindPopup()` 挂在**行内**的组件上。选色 → `onChange` →
`commit()` → `stops` 换新 → 颜色变了 → **key 变了** → `ForEach` 认为这是另一个
item，销毁旧行、新建新行 → 挂在旧行上的 popup 随之消失。

这就是"选不中"的直接体感：颜色确实写进去了，但弹窗在落笔的瞬间被拆掉，用户看到
的是"点一下弹窗就没了"。

**改法**：key 只用 index（`` `${index}` ``），行不再因颜色变化被重建。但这样一来
又引出 31.2。

### 31.2 根因二：key 稳定后 `@Prop` 不再下发，色块停在旧值

key 固定为 index 之后，父组件 `stops` 里的值虽然更新了，但 ArkUI 对**key 未变的
`ForEach` 子项不会重新推送 `@Prop`**：`GradientStopRow` 的四个 `@Prop`
（`stopPosition/stopColour/stopHex/stopOpacity`）保持首次出现时的值。

实测证据：点击后 `Demo_flat.png.json` 里已经写成
`"0": "rgba(229, 109, 109, 0.6)"`（数据层正确），色板里的 RGB 也是 229/109/109
（面板层正确），**但第一行的色块仍是空白**（视图层没跟上）。

**改法**：把 `GradientStop` 从 `interface` 改成 `@Observed class`，行组件用
`@ObjectLink stop` 直接观察对象，绕开 `@Prop` 的下发机制。同时 `commit()` 必须
**按下标复用已有的 `GradientStop` 对象**（原地改字段），否则每轮都换新对象，
`@ObjectLink` 会指向孤儿。

```ts
@Observed
class GradientStop { position; colour; opacity; hex; }

// 行
@ObjectLink @Watch('syncDrafts') stop: GradientStop;

// commit：按下标复用，不换对象
const next = sortedStops(gradient);
for (let i = 0; i < next.length; i++) {
  const existing = this.stops[i];
  if (existing === undefined) { merged.push(next[i]); }
  else { existing.position = next[i].position; /* ... */ merged.push(existing); }
}
```

`@Watch('syncDrafts')` 让两个文本草稿跟着对象走；再加 `editingPosition` /
`editingOpacity` 标志，光标在框里时不被重新格式化。

### 31.3 顺带修掉：色板纵向比例用了常量而非实测高度

`ColorPickerPanel` 的 S/V 方块纵向用的是常量 `SV_H`（138），横向却用实测的
`squareW`。两者本应一致，但一旦方块的实测高度与常量不符（布局挤压、圆角、边距），
纵向取值就会整体偏移。改为同样用 `onAreaChange` 实测的 `squareH`。

### 31.4 排查过程中的一条否定结论（保留以免重犯）

一度怀疑 `TouchObject.x/y` 是窗口坐标而非元素局部坐标，于是减掉了
`onAreaChange().globalPosition` 并做 `px2vp()` 换算——**这是错的**。

用 `console.info` 打点实测（点击窗口坐标 (1300,1200)）：

```
CPSQ touch=122.10,14.21 win=307.89,483.68 pos=291.05,469.63 size=233.0,138.0
```

`touch`（122.10）≈ `win - pos`（307.89-291.05=16.84 不对；但 touch 与
`(1300-1000)/2.5≈120` 吻合）。结论：**`touches[0].x/y` 已经是元素局部 vp
坐标**，直接除以实测宽高即可，不要做任何换算。这段代码已全部回退。

### 31.5 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。证据链：

| 步骤 | 证据 | 结果 |
|---|---|---|
| 恢复默认 | `.cache/z1x-c.png` | 6 个色标红/红/黄/黄/绿/绿，预览条正确 ✓ |
| 点第 1 行色块开板 | `.cache/z2x-c.png` | 色板弹出，光标在 (102,76,76) 对应位置 ✓ |
| 点方块内部 | `.cache/w1x-c.png` | 第 1 行色块**实时**变浅红 (229,109,109) ✓ |
| **弹窗保持打开** | 同上 | 点完仍在，可连续调 ✓ |
| 点色相条 | `.cache/w3x-c.png` | 方块整体变绿，RGB 153/229/109，光标移动 ✓ |
| 换行不串色 | `.cache/w4x-c.png` | 第 1 行绿、第 2 行仍红 ✓ |
| 落盘 | `Demo_flat.png.json` | `"0":"rgba(153, 229, 109, 0.6)"` 等全部正确 ✓ |
| 热力图重绘 | `.cache/w5x-c.png` | 平面图/热力图按新渐变重绘 ✓ |
| 切 tab 再回来 | `.cache/w7x-c.png` | 色标全部保留，预览条与行一致 ✓ |

### 31.6 教训

1. **`ForEach` 的 key 同时管两件事：重不重建、传不传 prop。** key 里编进会变的
   值 → 每次都重建（挂在子组件上的 popup、焦点、滚动位置全丢）；key 只编进
   index → 不重建，但 `@Prop` 也不再下发，视图会停在旧值。要"不重建且能更新"，
   只有 `@Observed` + `@ObjectLink` 这一条路。
2. **`@ObjectLink` 要求对象身份稳定。** 父组件每次 `commit` 都 `new` 一批对象，
   子组件的 `@ObjectLink` 就成了悬空引用，改了也没人听。必须按下标复用对象、
   原地写字段。
3. **排查坐标类问题必须打点实测，不能靠推。** 本轮因为"看起来像窗口坐标"而写了
   一版 `px2vp() - globalPosition` 的错误修复，一次 `console.info` 就推翻了。
   打点成本远低于一轮错误修改 + 构建 + 部署。

## 32. 模态框被挤在 tab 里：改用 `bindContentCover`（Round S）

### 32.1 现象

用户截图（`Screenshot_2026-12-01T135728.png`，3120×2080）显示"热力图颜色"弹窗里的
两个不透明度字段——"最强处不透明度"和"最弱处不透明度"——被挤出卡片外，只剩卡片
上半部分可见，且无法滚动到它们。

### 32.2 第一层原因：两列布局没生效

上游是 `<div class="grid gap-4 sm:grid-cols-2">`，两个字段并排。我们的实现里两个
`FormRow` 直接挂在 `Row({ space: 16 })` 下，`FormRow` 自身 `width('100%')`，
第一个就把整行占满，第二个被挤到不可见。

**修复**：给两个 `FormRow` 各包一层 `Column().layoutWeight(1)`，两列各占一半。

### 32.3 真正的根因：模态框的 `maxHeight` 是相对 tab 的

改完两列后字段仍是空白，`r32a` 截图暴露了更深的问题：卡片高度只有约 348 vp。
`ModalFrame` 当时用内嵌 `Stack` 画遮罩和卡片，`constraintSize({ maxHeight: '88%' })`
的百分比是相对**父容器**算的——而 `ModalFrame` 的调用方都在 tab 里，tab 又在页面的
`Scroll` 里，父容器只是 tab 的盒子（约 396 vp 高），不是窗口（1095 vp）。
88% × 396 ≈ 348 vp，两个字段自然被裁掉，而且 `Stack` 没有滚动，怎么划都出不来。

用 PIL 量用户截图也印证了：白色卡片纵向 429–1818 物理像素，正好是 tab 区域的高度。

### 32.4 修复：`ModalFrame` 挂到窗口层

`bindContentCover` 渲染在窗口自己的图层上，和"放大热力图预览"用的是同一套机制。
`ModalFrame` 重写成：

- 一个 1×1 的 `Stack()` 作锚点，不占调用方的布局空间；
- 锚点 `.bindContentCover(this.visible, this.dialogLayer(), {...})`；
- `dialogLayer()` 里是全窗口 `Stack`：遮罩 `#66000000` + 居中卡片；
- 卡片 `constraintSize({ maxWidth: '92%', maxHeight: '85%' })`，对应上游的
  `max-h-[85vh]`；
- 卡片内部：头部 `Row` 固定，body 放在 `Scroll` 里，对应上游的
  `overflow-y-auto`。

命名坑：第一版 builder 叫 `overlay()`，和 `CustomComponent` 的基类成员冲突，
编译报 `Property 'overlay' … not assignable to … base type 'CustomComponent'`，
改名为 `dialogLayer()` 后通过。

### 32.5 第二处坑：`layoutWeight(1)` 把卡片撑满

body 的 `Scroll` 一开始加了 `.layoutWeight(1)`。有加权子节点时，`Column` 会
把 `maxHeight` 吃满，于是**短内容也变成一张 85% 高的大白纸**——About 弹窗就成了
这样。去掉 `layoutWeight(1)` 后卡片贴合内容，长内容仍由卡片的 `maxHeight` 封顶，
在 `Scroll` 里滚。

### 32.6 第三处坑：`FloorplanTab` 自己的 `bindContentCover` 变成双层

`FloorplanTab` 原来写的是
`.bindContentCover(this.confirmDeletePoint || this.confirmDeleteAp, this.confirmBuilder())`，
而 `confirmBuilder()` 内部就是 `ModalFrame`。`ModalFrame` 现在自带 cover，
于是成了 cover 套 cover：删除确认框画在外层 cover 里，`ModalFrame` 的遮罩却
盖在卡片**之上**，取消/删除按钮全部点不动（截图 `bi.json` 里按钮 bounds 正常，
但 `click` 无反应）。

**修复**：删掉 `FloorplanTab` 那层 `bindContentCover`，改成在树的末尾直接写
`this.confirmBuilder()`（它自己是 1×1 锚点，不占位）。

### 32.7 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。证据链：

| 步骤 | 证据 | 结果 |
|---|---|---|
| 热力图颜色弹窗 | `.cache/rs/y1.jpeg` | 全窗口居中，色标 6 行 + 两个不透明度字段全部可见，无需滚动 ✓ |
| 两字段并排 | `af.json` | "最强处不透明度" x 687–874、"最弱处不透明度" x 1203–1390，同一行 ✓ |
| 遮罩点击关闭 | `.cache/rs/z4.jpeg` | 点卡片外关闭 ✓ |
| 色板在 cover 层内 | `.cache/rs/ai.jpeg` | 点色块弹出 233 宽的色板 ✓ |
| 色板选色生效 | `.cache/rs/aj.jpeg` | 色块与 RGB 字段同步变 195/136/136，弹窗保持打开 ✓ |
| About 弹窗贴合内容 | `.cache/rs/y6.jpeg` | 不再撑满 85%，卡片随内容收窄 ✓ |
| About 内链接可用 | `.cache/rs/an.jpeg` → `aq.jpeg` | "报告问题"打开报告弹窗，"用户指南"打开浏览器 ✓ |
| 删除确认框按钮可用 | `.cache/rs/bl.jpeg` | 点"取消"关闭，面板恢复 ✓ |
| 删除确认框真删除 | `.cache/rs/bm.jpeg` | 点"删除测点"后测点数 18 → 17 ✓ |

### 32.8 教训

1. **百分比尺寸是相对父容器的，先问"父容器是谁"。** `ModalFrame` 的 `'88%'`
   看起来像窗口高度，实际是 tab 的盒子高度。页面里的组件要覆盖全窗口，必须
   换一层（`bindContentCover` / `bindSheet`），改百分比没用。
2. **同一个模态不要套两层 cover。** cover 内部再 bind 一个 cover，层级会反过来：
   内层的遮罩盖住外层的内容，表现为"看得见、点不动"。发现按钮失效要先数 cover。
3. **`layoutWeight(1)` 会把剩余空间吃满。** 想"最多这么高、内容少就收着"，
   只能用 `constraintSize` 的 `maxHeight`，不能给子节点加权。

## 33. 测点名称的铅笔图标位置与编辑框行高（Round T）

用户报两处：「光标要靠近名称项才会出现编辑按钮」「点击编辑后，默认名称显示不全」。

### 33.1 图标跑到列的最右边

上游（`page-087234d10a9579e7.js`）的名称按钮是 **inline-flex**：

```jsx
<button className="group inline-flex min-w-0 items-center gap-1.5 rounded px-1 -mx-1
                   text-left hover:bg-accent">
  <span className="truncate">{name}</span>
  <Pencil className="h-3 w-3 shrink-0 text-muted-foreground opacity-0
                     group-hover:opacity-100" />
</button>
```

`inline-flex` 只吃内容宽度，所以铅笔紧跟名称、间隔 `gap-1.5`（6vp）。

我们写的是 `Row` 里 `Text(...).layoutWeight(1)`：`layoutWeight` 让文字吃满整列，
把铅笔推到列的**最右端**。名称列 170vp 宽，`123` 只有 21vp 文字，铅笔落在
x=551–573，而文字在 x=325–368 —— 中间空了 180px，看起来像"没有按钮"。

**修复**：文字改用 `flexShrink(1)`（内容宽度，超长才缩），`Row` 用
`constraintSize({ maxWidth: '100%' })` 替代 `width('100%')`，让整行只包住内容。
再按上游补 `hover:bg-accent`：`hoveredId` 命中时给按钮本身刷 `palette().accent`。

### 33.2 编辑框里的字被切掉底部

`TextInput` 的默认内边距包含上下留白。我们设了 `height(28)`，只覆盖
`padding({ left: 8, right: 8 })`，上下仍是默认值，于是 28vp 里减去上下留白
只剩不到一行 `14fp` 文字的高度——`Point_2` 的下划线（`_`）被裁掉，截图里
只剩 `Point 2` 的形状。

**修复**：`padding({ left: 8, right: 8, top: 0, bottom: 0 })`。

同时补上上游的 `onFocus={e => e.target.select()}`：`TextInput` 加
`.selectAll(true)`，聚焦即全选默认名称，直接输入就替换。

### 33.3 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。

| 步骤 | 证据 | 结果 |
|---|---|---|
| 铅笔紧贴名称 | `.cache/rs/m2-rows.png` | `123 ✏` / `Point_4 ✏`，间隔 6vp，不再飞到列右端 ✓ |
| 编辑态下划线完整 | `.cache/rs/m4-in.png` | `Point_4` 的 `_` 完整可见，不再被裁 ✓ |
| 聚焦全选 | `.cache/rs/m3-in.png` | `123` 整段高亮选中 ✓ |

### 33.4 教训

1. **`layoutWeight(1)` 是"吃满剩余空间"，不是"占内容宽度"。** 想复刻
   `inline-flex` 的"包住内容、超长才截断"，要用 `flexShrink(1)` +
   `constraintSize({ maxWidth: '100%' })`。
2. **给固定高度的 `TextInput` 必须同时压掉上下内边距。** 只写
   `padding({ left, right })` 时上下取默认值，高度不够就切字，而且切的是
   最下面的笔画，很容易被误判成"字体问题"。

### 33.5 补充：铅笔改成悬停才出现

上游铅笔是 `opacity-0 group-hover:opacity-100`，静止时**完全不可见**，只有
指针进到这一行才淡入；同时整行按钮刷 `hover:bg-accent`。第 33.1 节的修复
让铅笔位置对了，但它仍然常显，和上游不符。

**修复**：给 `AppIcon` 加 `.opacity(this.hoveredId === row.id ? 1 : 0)`。

验收（`.cache/rs/p1-rows.png` / `p2-rows.png`）：

| 状态 | 结果 |
|---|---|
| 静止（无指针） | 只剩名称文本，`123` / `Point_4` / `Point_5` / `Point_6` 干净无图标 ✓ |
| 悬停第 1 行 | 只有该行出现灰底按钮 + 铅笔，其余行不受影响 ✓ |

## 34. 深色主题点不动（Round U）

用户报「深色主题无法切换」。点右上角的月亮后，图标变成了太阳（说明状态确实变了），
但整个界面还是浅色。

### 34.1 根因：`palette()` 不是响应式依赖

`palette()` 的实现是：

```ets
export function palette(): Palette {
  const dark: boolean = AppStorage.get<boolean>('dark') ?? false;
  return paletteFor(dark);
}
```

`AppStorage.get` 是**普通函数调用**，不是 `@StorageLink`/`@StorageProp` 那样的
观察者。ArkUI 只在「构建函数里引用过的状态变量」变化时重跑对应的属性更新，
而 `palette()` 的返回值没有和 `dark` 建立依赖关系。于是：

- 直接写 `this.dark ? SUN : MOON` 的地方 → 会更新（图标换了）
- 写 `palette().background` 的地方 → **不更新**（颜色没变）

语言切换之所以看起来正常，是因为 `Index.build()` 里用了
`if (this.lang === 'en')` 分支：`if` 条件变化会让 ArkUI **销毁并重建**
整棵子树，重建时每个 `palette()` 都重新求值，颜色才跟着换。

### 34.2 修复：让 `if` 分支同时区分主题

`Index.ets` 原来只有「中文 / 英文」两个分支，`themeEpoch` 只是作为 `@Prop`
传进去、并没有被任何分支条件使用（`@Prop` 变化只更新用到它的属性，
同样带不动 `palette()`）。改成四种组合：

```ets
if (this.lang === 'en' && this.dark) {
  AppShell({ themeEpoch: 1 }).id('shell-en-dark')
} else if (this.lang === 'en') {
  AppShell({ themeEpoch: 0 }).id('shell-en-light')
} else if (this.dark) {
  AppShell({ themeEpoch: 1 }).id('shell-zh-dark')
} else {
  AppShell({ themeEpoch: 0 }).id('shell-zh-light')
}
```

`dark` 一变化，`if` 条件就换分支，子树重建，所有 `palette()` 重新求值。

### 34.3 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。取页头像素作判据（浅色 `#F6F7F8`、深色 `#13151B`）：

| 步骤 | 证据 | 页头像素 | 结果 |
|---|---|---|---|
| 初始（浅色） | `y0.jpeg` | `246 247 249` | 浅色 ✓ |
| 点月亮 | `y1.jpeg` | `20 21 26` | 整窗转深色 ✓ |
| 再点太阳 | `y2.jpeg` | `246 247 249` | 切回浅色 ✓ |
| 深色下平面图 | `y5.jpeg` | — | 画布、卡片、测点标签全为深色配色 ✓ |
| 深色下设置 | `y6.jpeg` | — | 分段卡片、开关、提示条均正确 ✓ |
| 深色下热力图 | `y8.jpeg` | — | 侧栏、图例、色标正确 ✓ |
| 深色下测点表 | `z2.jpeg` | — | 表头、行分隔线、AP 徽章、开关正确 ✓ |

### 34.4 教训

1. **`AppStorage.get()` 不是响应式读取。** 想让它参与重绘，必须换成
   `@StorageLink`/`@StorageProp`，或者像 `t()` 一样靠 `if` 分支重建整棵树。
2. **`@Prop` 传参不等于触发重算。** `themeEpoch` 传进去了但没被任何表达式
   引用，等于没用；真正起作用的是 `if` 的条件本身。
3. **一个主题/语言开关要同时管「文案」和「配色」时，用同一套重建机制。**
   两套机制（一个响应式、一个不是）会让人以为"只有一部分生效"。

---

## 35. 深色主题下弹出层白底白字（Round V）

### 35.1 现象

深色主题下点击平面图下拉（survey bar 上的「Demo flat.png」控件），
弹出来的列表**底色是浅灰、文字是白色**，几乎看不清。测点页的「列」菜单、
颜色面板、两个帮助浮层同样如此。

### 35.2 根因：`bindPopup` 默认带一层厚模糊材质

这五处弹层都用 `bindPopup` 手写，且都显式给了
`popupColor: palette().popover`（深色下是 `#14151A`）。但实测弹出层的
底色像素是 `185 186 191`，根本不是 `popover` 的颜色。

查 SDK 原型
`C:/Program Files\Huawei\DevEco Studio\sdk\default\openharmony\ets\component\common.d.ts`，
`PopupCommonOptions.backgroundBlurStyle` 的默认值是
`BlurStyle.COMPONENT_ULTRA_THICK`。这层模糊材质是**叠加在 popupColor 之上**
的，会把自定义底色整体提亮、去饱和，于是深色 popover 被冲成浅灰；
而 `Text` 用的是 `palette().popoverForeground`（深色下是浅色），
就成了白字配浅灰底。

文档注释里也写明了这一点：「To remove the background blur, set
`backgroundBlurStyle` to `BlurStyle.NONE`」。

### 35.3 修复

五处 `bindPopup` 统一加一行，`bindMenu`（header 的模式选择）不动 ——
`bindMenu` 用的是系统菜单，不受 `PopupCommonOptions` 影响。

```ets
popupColor: palette().popover,
// The default COMPONENT_ULTRA_THICK blur washes the popover colour out
// to a light grey, so dark-theme text ended up white on near-white.
backgroundBlurStyle: BlurStyle.NONE,
```

涉及文件：

| 文件 | 行 | 弹层 |
|---|---|---|
| `components/AppShell.ets` | 550 | 平面图选择下拉 |
| `components/ColorPicker.ets` | 589 | 颜色面板 |
| `components/Ui.ets` | 487 | `SwitchRow` 的帮助浮层 |
| `components/Ui.ets` | 680 | `HelpDot` 的帮助浮层 |
| `tabs/PointsTab.ets` | 1042 | 测点表「列」菜单 |

### 35.4 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR（`BUILD SUCCESSFUL in 18 s 237 ms`）。以弹出层底色像素为判据：

| 主题 | 弹层 | 证据 | 弹出层底色 | 结果 |
|---|---|---|---|---|
| 深色 | 平面图下拉（修前） | `d1.jpeg` | `185 186 191` | 白底白字 ✗ |
| 深色 | 平面图下拉（修后） | `d2.jpeg` / `d3.jpeg` | `20 21 26` | 与页面同色 ✓ |
| 深色 | 平面图下拉（复验） | `v1.jpeg` / `z2b.jpeg` | 深底浅字 | ✓ |
| 深色 | 帮助浮层 | `w9.jpeg` | 深底浅字 | ✓ |
| 深色 | 测点「列」菜单 | `x3b.jpeg` | 深底浅字 | ✓ |
| 深色 | 颜色面板 | `x7b.jpeg` | 深底浅字 | ✓ |
| 浅色 | 平面图下拉 | `v5.jpeg` / `z2b.jpeg` | `255 255 255` | 白底深字 ✓ |
| 浅色 | 帮助浮层 | `w6.jpeg` | 白底深字 | ✓ |
| 浅色 | 测点「列」菜单 | `y2b.jpeg` | 白底深字 | ✓ |
| 浅色 | 颜色面板 | `x9b.jpeg` | 白底深字 | ✓ |

### 35.5 教训

1. **`popupColor` 不等于最终底色。** 只要没显式关掉
   `backgroundBlurStyle`，材质层会覆盖在上面；自定义 popover 配色必须
   配 `BlurStyle.NONE`。
2. **`bindPopup` 与 `bindMenu` 是两套实现。** `bindMenu` 走系统菜单，
   不吃 `PopupCommonOptions` 的模糊默认值，不要一起改。
3. **深色主题的每一处新弹层都要单独验。** 这一轮是用户点到平面图下拉
   才暴露的，前面几轮深色回归只看了页面主体，没展开过弹层。

---

## 36. 「测量中」下拉菜单按上游重做（Round W）

### 36.1 现象

survey bar 上的「测量中」控件展开后，是一个系统菜单：三行裸文字
（仅信号 / 信号与速率 / 测速设置），浅色系统底、系统高亮，跟上游完全不是一个东西，
深色主题下也不跟随（`bindMenu` 用的是系统菜单，不吃 `PopupCommonOptions`）。

### 36.2 上游实现（`page-087234d10a9579e7.js`，SurveyBar）

上游是一个自绘 dropdown：

```
align="start"  sideOffset={4}
className="z-50 w-80 max-w-[90vw] rounded-md border bg-popover
           p-1 text-popover-foreground shadow-float"
```

每行 `eb = "flex cursor-pointer items-start gap-2 rounded-sm px-2 py-1.5
text-sm outline-hidden data-highlighted:bg-accent"`，结构是：

| 列 | 内容 |
|---|---|
| 16px 图标列 | `Check`（`h-4 w-4 text-brand`，未选中时 `invisible`） |
| 文本列 | 标题 `font-medium`（14px），下方 `text-xs text-muted-foreground`（12px）说明 |

两行模式之后是一条 `h-px bg-border` 分隔线，再一行
「Speed test settings」，图标是 lucide 的 **settings-2**
（`M14 17H5`、`M19 7h-9`、circle(17,17,r3)、circle(7,7,r3)），
图标色 `text-muted-foreground`。

文案：`Signal only` / `Nothing to set up. About 2 seconds per spot.`；
`Signal and speed` / `Needs a second computer running iperf3, wired to the router.`

### 36.3 修复

`AppShell.ets` 的 `bindMenu(this.modeMenu)` 换成 `bindPopup(this.modeOpen, ...)`：

```ets
placement: Placement.BottomLeft,   // 上游 align="start"
popupColor: palette().popover,
backgroundBlurStyle: BlurStyle.NONE,   // 否则深色底被材质冲成浅灰
enableArrow: false,
radius: RADIUS_MD,                     // rounded-md = 6
shadow: { radius: 24, color: '#181C252E', offsetX: 0, offsetY: 8 },
```

弹层本身 `.width(320).padding(4)`、1px `border`、6 圆角；两个模式行用
`modeRow(id, selected, title, hint, onSelect)` 这个 `@Builder` 复用
（16px `Check` 列 + 标题 + 12px 灰色说明），`Divider` 之后是设置行。

顺带：

- `Icons.ets` 新增 `SETTINGS_2`（lucide settings-2，两个圆用两段弧写出，
  因为 `AppIcon` 只吃 path 命令）。
- `I18n.ets` 补两条上游短文案的中文（`Nothing to set up. About 2 seconds
  per spot.` / `Needs a second computer running iperf3, wired to the router.`）。
- 悬停高亮：新增 `modeHover` 状态，行背景在命中时刷 `palette().accent`，
  对应上游的 `data-highlighted:bg-accent`。

### 36.4 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。弹层底色像素与上游截图逐点比对：

| 主题 | 证据 | 弹层底色 | 上游同位置 | 结果 |
|---|---|---|---|---|
| 浅色 | `n1b.jpeg` | 白 | 白 | ✓ |
| 深色 | `n6b.jpeg` | `28 31 38` = `#1C1F26` | `28 31 38` | 完全一致 ✓ |

结构验收（`n3b.jpeg` / `n6b.jpeg`）：

- 左边缘与「测量中」按钮左边缘对齐（`Placement.BottomLeft`），不再居中 ✓
- 两行模式各为「勾选 + 粗体标题 + 灰色小字说明」两行式 ✓
- 当前模式（信号与速率）左侧显示紫色 `Check`，另一行图标位留空 ✓
- 分隔线之后是 settings-2 图标 + 「测速设置」 ✓
- 点击「信号与速率」→ 标签变为「信号与速率 (192.168.31.230)」并跳到设置页（`n2b.jpeg`）✓

### 36.5 教训

1. **`bindMenu` 不是「菜单」的通用答案。** 上游的 dropdown 是自绘的
   （标题 + 说明两行、勾选列、分隔线、图标行），`MenuItem` 只能放一行
   `content`，结构上就表达不出来，只能用 `bindPopup` + 自绘。
2. **深色主题下每换一个 `bindPopup` 都要带 `backgroundBlurStyle: NONE`。**
   这是 §35 的结论，本轮新写的弹层同样适用，否则颜色立刻回到浅灰。
3. **对齐方式也是样式的一部分。** 上游 `align="start"` 让弹层左缘贴住
   触发器；`Placement.Bottom` 是居中对齐，宽弹层会明显偏右，一眼就能看出不对。

## 37. 数字输入框的上下调节箭头

### 37.1 问题

用户指出：「所有填数字的框里光标划过或者选中应该都会显示上下调节的箭头」。
在 Windows 上游里，每个数字框右侧确实有一对上下三角，悬停或聚焦时出现。

### 37.2 根因

这不是上游自己画的，是浏览器给的。上游的数字框是原生
`<input type="number">`（`page-087234d10a9579e7.js` 里 `e5` 组件渲染
`type:"number" inputMode:"decimal"`，`min`/`max`/`step` 一并传入），
浏览器在它的右侧车道里绘制 spinner，并规定「悬停或聚焦才显示」。
ArkUI 的 `TextInput` 没有任何等价控件，所以移植版的数字框看起来像死控件。

### 37.3 做法

新增 `NumberSpinner`（`components/Ui.ets`）：

```ets
Column() {
  this.arrow(true)
  this.arrow(false)
}
.width(16).height(28)
.opacity(this.visible || this.hovered ? 1 : 0)   // 悬停或聚焦才出现
.onHover((isHover: boolean) => { this.hovered = isHover; })
```

- 每个箭头 16×14，内部 `Polygon` 10×6 的三角，填充 `palette().mutedForeground`，
  与浏览器 spinner 的灰度一致。
- 点击按字段自己的 `step` 增减：`value + direction * step`，再 `toFixed(6)`
  只剥掉浮点噪声（`0.7 + 0.1 = 0.7999999999999999`）。**不要**先
  `Math.round(next / step) * step` 对齐网格，见 §38。最后 `clamp` 到 `[min, max]`。
- 宿主字段把箭头车道用右内边距让出来，光标不会跑到箭头底下：
  `NumberField` 36 高、`right: 24`；渐变的两个框 36 高、`right: 20`；
  颜色选择器的 RGB 框 32 高、`right: 18`。

接入的三处（覆盖全部数字框）：

| 位置 | 字段 | step |
|---|---|---|
| `Ui.ets` `NumberField` | 热力图 min/max、最强/最弱不透明度、测速时长 | 调用方传入 |
| `GradientEditor.ets` 停止点 | 位置、不透明度 | 0.05 / 0.1 |
| `ColorPicker.ets` `ChannelField` | R / G / B | 1 |

显示状态由宿主字段持有（`@State live`），`onHover` 与 `onFocus` 置真、
`onBlur` 置假，再作为 `visible` 传给 `NumberSpinner`。

### 37.4 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 未聚焦时不显示箭头 | `s7.jpeg` | 三个不透明度框右侧干净 ✓ |
| 聚焦后出现箭头 | `s8.jpeg` / `s8-crop.png` | 两枚三角，灰 `85 88 97` ✓ |
| 点箭头步进（渐变位置） | `s9.jpeg` | 0 → 0.05，右侧说明同步为「5% 信号，约 -97 dBm」✓ |
| 关弹窗后箭头消失 | `sb.jpeg` | ✓ |
| 深色主题渐变位置框 | `u7.jpeg` / `u7c.png` | 箭头清晰，无白底 ✓ |
| 深色主题递减 | `u8.jpeg` | 1 → 0.95 ✓ |
| 不透明度 0.1 步进 | `uc.jpeg` | 0.7 → 0.8，只跳一格 ✓ |
| RGB 通道框（最窄，56vp） | `ue.jpeg` / `ue-crop.png` | 箭头完整不挤，G 通道 86 → 87 且色板同步 ✓ |

### 37.5 教训

1. **先查上游是怎么实现的，再决定要不要画。** 这里上游「有箭头」并不是它
   写了什么，而是原生控件的默认行为；移植时要复现的是**行为与观感**，
   而不是去找上游并不存在的代码。
2. **`opacity(0)` 比条件渲染更稳。** 用 `if` 包住箭头会让它从布局里消失，
   宿主高度和光标位置都会跟着跳；用透明度隐藏，布局恒定，显示时也不会抖。
3. **步进必须收口浮点噪声。** 浮点累加在 0.1 这种步长上一定会脏，
   `toFixed(6)` 只剥噪声、不改增量（§38 修正了这里的对齐写法）。
4. **窄框要给箭头留出车道。** RGB 框只有 56vp 宽，若沿用原来的 `right: 4`，
   三位数字会顶到箭头下面；改成 `right: 18` 后才正常。

## 38. 数字框的步进量：一次一格，从眼前的值起算

### 38.1 问题

用户指出：「最强处不透明和最弱处不透明调节的步进单位应该是 0.1」。
`step` 早就写着 `0.1`（`HeatmapsTab.ets` 两处，与上游 `page-087234d10a9579e7.js`
的 `step:.1` 一致），所以问题不在配置，而在点一次箭头到底跳多少。

### 38.2 根因（两个，叠在一起）

1. **对齐网格会吃掉半个步长。** `steppedValue()` 原本是
   `Math.round(next / step) * step`：这是「就近吸附到网格」，不是「走一格」。
   框里是手打的 0.25、step 0.1 时，`Math.round(0.35 / 0.1) * 0.1` 因为
   `3.5` 向上取整得到 `0.4`，向下点则 `Math.round(0.15 / 0.1) * 0.1` 得到
   `0.2`——一个走了 0.15，一个走了 0.05，用户看到的就是「不是 0.1」。
2. **从模型值起算，而不是从框里的值。** 宿主传给 `NumberSpinner` 的是
   `this.value`（store 里的 `@Prop`）。而 `onChange` 只在数值合法且落在
   `[min, max]` 内才提交，手打 0.25 时 store 里仍是旧的 0.7，于是点一下
   箭头从 0.7 跳到 0.8——看上去像「一次跳了 0.55」。

### 38.3 改法

- `steppedValue()` 改为 `value + direction * step`，再 `Number(next.toFixed(6))`。
  六位小数只剥浮点噪声，**不做**按 step 的取整，所以 0.25 + 0.1 = 0.35。
  `decimalsOf()` 因此不再被使用，一并删除。
- 三处宿主都改成传「框里显示的值」，而不是模型值：

| 文件 | 新增函数 | 传给 `NumberSpinner` |
|---|---|---|
| `Ui.ets` `NumberField` | `currentValue()` 读 `this.draft` | `value: this.currentValue()` |
| `GradientEditor.ets` | `draftNumber(draft, fallback)` | 位置 `draftNumber(this.positionDraft, this.stop.position)`；不透明度同理 |
| `ColorPicker.ets` | `draftChannel(draft, fallback)` | `value: draftChannel(this.draft, this.value)` |

三处都做了空串/非有限数回落：框被清空时退回模型值，不会跳到 `NaN`。

### 38.4 验收（2in1 模拟器 127.0.0.1:5557，3120×2080 / density 1.9）

编译 0 ArkTS:ERROR。逐次点箭头后 `uitest dumpLayout` 读回输入框文本：

| 字段 | step | 操作 | 结果 |
|---|---|---|---|
| 最强处不透明度 | 0.1 | 手打 0.25 → 上箭头 | 0.35 ✓（旧代码给 0.8） |
| 最强处不透明度 | 0.1 | 连点下箭头 | 0.35→0.25→0.15→0.05，每格 0.1 ✓ |
| 最强处不透明度 | 0.1 | 手打 0.25 → 连点上箭头 | 0.35→0.45→0.55 ✓ |
| 最弱处不透明度 | 0.1 | 手打 0.4 → 连点上箭头 | 0.5→0.6 ✓ |
| 渐变停止点位置 | 0.05 | 手打 0.33 → 连点上箭头 | 0.38→0.43→0.48 ✓ |
| 渐变停止点不透明度 | 0.1 | 手打 0.33 → 连点上箭头 | 0.43→0.53 ✓ |
| 深色主题 | — | 同上弹窗 | 数值与浅色一致，弹窗无白底 ✓ |

证据：`.cache/rs/c4.jpeg`（浅色）、`d2.jpeg`（深色）、`p1.jpeg`（RGB 通道）。

### 38.5 教训

1. **`Math.round(x / step) * step` 是「吸附」，不是「步进」。** 只要框里可能
   出现不在网格上的值（手打、外部写入、旧数据），它就会给出半个或一个半步长。
   步进的语义是「在当前值上加一个 step」，就该写成加法。
2. **控件要读它自己显示的东西。** 受控输入框的「显示值」和「模型值」在
   编辑过程中本来就会短暂不一致；箭头属于显示层，必须从显示值起算，
   否则用户刚打的字会被旧值覆盖。
3. **`toFixed` 的位数要选「够剥噪声」，不要选「刚好等于精度」。**
   用 `toFixed(decimalsOf(step))` 会顺带把 0.35 变成 0.4（step 0.1 时只留一位），
   等于又做了一次取整。固定 6 位只解决 `0.7 + 0.1` 这类二进制误差。

## 39. 删除设置页的「使用统计」区块

### 39.1 决定

用户要求：「删除设置-使用统计的所有内容」。整个 `Usage counts` 区块从设置页移除，
不是隐藏、不是置灰。

### 39.2 为什么可以直接删，而不是保留一个开关

上游 `src/components/UsageCountsSettings.tsx` 是真的会发遥测：开关控制
`POST /api/usage` 的匿名计数，页面上那句「本机尚未发送任何数据」也是真实状态。

移植版从来没有实现发送端——`UsageCountsSection.ets` 的头注释就写着
「The port has no telemetry sender - there is no usage-counts endpoint to call」，
开关只把 `usageCountsEnabled` 写进 `AppStorage`，没有任何消费者读它。
也就是说这一整块在鸿蒙版里是**零功能的装饰**，删掉不会改变任何行为，
也不存在「用户以为关掉了但其实还在上报」的风险（本来就没上报）。

### 39.3 改了什么

| 文件 | 动作 |
|---|---|
| `entry/src/main/ets/tabs/UsageCountsSection.ets` | 整文件删除（109 行） |
| `entry/src/main/ets/tabs/SettingsTab.ets` | 去掉 import 与 `UsageCountsSection()` 调用；头注释补一句说明为什么没有这一块 |
| `entry/src/main/ets/tabs/ApNamesSection.ets` | 承接末区块角色，`FormSection` 加 `last: true`，去掉底部分隔线 |
| `entry/src/main/ets/common/I18n.ets` | 删掉 8 条只服务于该区块的文案键（标题、开关、状态两态、Why、两段说明） |

`AppStorage` 里遗留的 `usageCountsEnabled` 无需清理：没有任何代码读它，
下次启动也不会被写入。

### 39.4 验收（2in1 模拟器 127.0.0.1:5557）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色主题滚到底 | `.cache/rs/s7.jpeg` | 「接入点名称」为最后一块，下面直接是空白 ✓ |
| 深色主题滚到底 | `.cache/rs/sa.jpeg` | 同上，无残留白底/分割线 ✓ |
| 中文界面 | `s7.jpeg` | 无「使用统计」字样 ✓ |
| 英文界面 | `s6.jpeg` → 切英文 | 无 "Usage counts" 字样 ✓ |
| 版式 | `s7.jpeg` | 高级标题、接入点名称、末尾留白间距与删除前一致 ✓ |

### 39.5 教训

1. **删之前先确认它到底做了什么。** 这块的注释已经写明没有发送端，所以是
   「删掉没有副作用」而不是「删掉会丢功能」；如果它真的在发请求，正确做法是
   先停发送、再删界面。
2. **`last: true` 是布局契约，不是装饰。** 末区块靠它去掉底部分隔线；
   删掉最后一个区块时必须把它交给新的末区块，否则页面底部会多出一条悬空的线。
3. **文案键要跟着一起删。** 留着不用的翻译键不会报错，但会让「这条文案在
   哪里用」变成假线索，下一个人搜 `Usage counts` 会搜到一条死记录。

## 40. 按钮悬停说明（「添加节点」）

### 40.1 决定

用户要求：「添加节点光标在图标上时应有说明」。热力图颜色对话框里的
「+ 添加节点」是个纯文字按钮，点下去会发生什么并不自明，需要在悬停时给一句解释。

上游 `src/components/GradientEditor.tsx` 的这个按钮**没有** `title`，所以这一条
不是对齐上游，是用户额外要求的增强。文案按上游其它 `title` 的语气写：

> 在最宽的颜色区间中点插入一个颜色节点，再调整它的位置和颜色。

### 40.2 为什么不能直接用 bindPopup（关键坑）

`AppButton` 一开始就用最朴素的 `bindPopup`，结果**弹层在布局里存在但从来没画出来**。

原因在 §32 已经记过：对话框（`ModalFrame`）是挂在窗口级 `bindContentCover` 上的。
在对话框自己的图层里 `bindPopup`，弹层属于同一个节点树，被上面那层 cover 压住；
`uitest dumpLayout` 能看到 `[881,1258][1413,1342]` 这个矩形确实生成了，
但截图上什么都没有。

试过的三条路：

| 方案 | 现象 | 结论 |
|---|---|---|
| `bindPopup`（默认） | dumpLayout 有矩形，截图全无 | 被 ModalFrame 的 cover 埋掉，弃用 |
| `bindTips` | 能画出来，但在独立系统层，位置偏低偏小、压住输入框、无箭头 | 弃用 |
| `bindPopup` + `showInSubWindow: true` | 按钮正上方、带向下箭头、层级在 cover 之上 | **采用** |

也就是说：**对话框里的锚定提示，必须给弹层自己的子窗口，才能盖过 cover。**

### 40.3 改了什么

| 文件 | 动作 |
|---|---|
| `entry/src/main/ets/components/Ui.ets` | `AppButton` 新增 `@Prop hint: string = ''`、`@State hintShown`、`@Builder hintPopup()`；`build()` 里加 `.onHover` 与 `.bindPopup(..., { showInSubWindow: true })` |
| `entry/src/main/ets/components/GradientEditor.ets` | 「添加节点」按钮传 `hint:` |
| `entry/src/main/ets/common/I18n.ets` | 补该句的中文译文 |

样式要点：

- `placement: Placement.Top` —— 说明必须在按钮**上方**。放下方会盖住下面的
  「最强处不透明度 / 最弱处不透明度」两个输入框。
- `backgroundBlurStyle: BlurStyle.NONE` —— 默认的 `COMPONENT_ULTRA_THICK` 会把
  `popupColor` 洗成浅灰，深色主题下就变成白字白底。这是本项目所有 `bindPopup` 的通用约束。
- `radius: RADIUS_SM`、`padding: 8`、`fontSize: TEXT_XS`、`lineHeight: 16`、
  `constraintSize({ maxWidth: 288 })` —— 与其它弹层保持同一套尺寸语言，
  宽度上限让它最多折成两行。

`@Builder` 而不是箭头函数里直接写组件链：`bindPopup` 的 builder 必须是
`@Builder` 方法，普通箭头函数里的组件链不会被 ArkTS 编译器转换（同 `SwitchRow.helpPopup`）。

### 40.4 验收（2in1 模拟器 127.0.0.1:12000）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色主题悬停「添加节点」 | `.cache/u1.jpeg` / `u1c.png` | 按钮正上方白色气泡、向下箭头、中文两行、不遮挡输入框 ✓ |
| 深色主题悬停「添加节点」 | `.cache/h4.jpeg` / `h4-crop.png` | 深灰气泡 `#1D1F26` + 浅色字，对比度正常，无白底 ✓ |
| 位置 | 两张截图 | 气泡下沿箭头正对按钮中心，未压住「最强/最弱处不透明度」 ✓ |
| 无 hint 的按钮 | 全应用 | `hint === ''` 时 `onHover` 直接 return，不弹任何东西 ✓ |

### 40.5 教训

1. **「布局里有、屏幕上没有」先怀疑层级，不要怀疑代码。** dumpLayout 能给出
   矩形就说明节点树是对的，问题在绘制层被谁盖住。
2. **`showInSubWindow` 是对话框内浮层的开关。** 只要锚点在 `bindContentCover`
   之上，普通 `bindPopup` 一律画不出来。
3. **`bindTips` 看着能用，但位置由系统规则决定。** 它对「贴边的小图标」合适，
   对「按钮上方一句解释」不合适——那种场景需要自己定 `placement`。
4. **默认弹层背景模糊会毁掉深色主题。** 每个 `bindPopup` 都要显式写
   `backgroundBlurStyle: BlurStyle.NONE`，这条在本项目已经重复踩过多次。

## 41. 接入点图标按钮的悬停说明

### 41.1 决定

用户指出的位置是「接入点详情」里的图标三选一（`图标  [router] [wifi] [tower]`）：
光标停在某个字形上时，应当告诉用户这个图标叫什么。上游
`src/components/AccessPointDetails.tsx:139-140` 就是每个 radio 同时带
`aria-label` 和 `title={ACCESS_POINT_ICONS[key].label}`，浏览器把 `title`
画成原生提示，所以上游本来就有这个行为。

三句话来自 `src/lib/access-points.ts` 的 `label`：

| 图标 | 文案（英文键） | 中文 |
|---|---|---|
| router | Router | 路由器 |
| wifi | Mesh node or extender | Mesh 节点或扩展器 |
| tower | Outdoor access point | 室外接入点 |

三条中文译文在 §40 之前就已经在 `I18n.ets` 里了（原本给别处用），这次直接复用，
没有新增翻译键。

### 41.2 为什么不是只给这一个对话框写一遍

`AppButton` 在 §40 已经拿到了 `hint`，但这里是三个 28×24 的字形小按钮，不是
`AppButton`（它有 label、有 32/36 的高度、有左右 padding）。为了不再复制一遍
`onHover` + `bindPopup` + `showInSubWindow` + `backgroundBlurStyle: NONE`
这一套，把同样的 `hint` 契约搬到了 `IconButton`：

- 新增 `@Prop hint: string = ''`、`@Prop buttonHeight: number = 0`（0 = 正方形，
  高度跟随 `buttonSize`，这样 28×24 的横向小格可以复用同一个组件）；
- `hintPopup()` 与 `AppButton` 的同名 builder 一致（`TEXT_XS` / 行高 16 /
  `maxWidth` 288 / padding 8）；
- `onHover` 里 `hint === ''` 直接 return，没写 hint 的图标按钮行为完全不变。

对话框里锚定的浮层必须是子窗口，理由见 §40.2：`ModalFrame` 的
`bindContentCover` 会把同层的 popup 埋掉。

### 41.3 验收（2in1 模拟器 127.0.0.1:12000）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色主题 · 悬停 tower | `.cache/v6-crop.png` | 「室外接入点」气泡在字形上方，带箭头 ✓ |
| 浅色主题 · 悬停 wifi | `.cache/v8.jpeg` | 「Mesh 节点或扩展器」✓ |
| 深色主题 · 悬停 wifi | `.cache/vf-crop.png` | 深灰气泡 `#1D1F26` + 浅字，无白底 ✓ |
| 深色主题 · 悬停 router | `.cache/w1-crop.png` | 「路由器」✓ |
| 布局未变 | `.cache/v9.jpeg` | 三个字形仍是 28×24、2px 间隔、选中态 28×24 圆角高亮 ✓ |
| 点击仍生效 | — | 点 wifi 后选中框移到 wifi，标记图标随之改变 ✓ |

### 41.4 教训

1. **「没有 title」不等于「上游没有这个提示」。** 上一轮给「添加节点」加 hint 时
   记的是「上游 Add stop 上没有 `title`，是用户额外要的」；这一处正好相反，
   `title` 就在 JSX 里，只是之前移植时漏了。逐处对照 `title=` 比凭印象补要可靠。
2. **`IconButton` 缺 `hint` 会逼出重复实现。** 一旦有两个地方需要同一种悬停提示，
   就该把它下沉到共用组件，而不是在调用点各写一份 `bindPopup`——`showInSubWindow`
   这种容易忘的参数只应该出现一次。
3. **横向小格子要能复用正方形组件，就得放开高度。** `buttonHeight` 默认 0 保持
   原有行为，是这种「加一个可选尺寸」最省事的写法。

## 42. 悬停说明吃掉了第一次点击

### 42.1 现象

§41 上线后用户报：点接入点图标下面的三个字形，要**点两下**才切过去。

这不是「有时不灵」——是稳定复现：光标在字形上停一会儿（气泡出现），再单击，
选中框纹丝不动；第二下才动。若光标不停留直接点，第一次就生效。三条 md5 相同的
截图（`.cache/p2-ico.png` … `.cache/p5-ico.png`）证明了「点了但没反应」，不是
「点偏了」。

### 42.2 根因：`bindPopup` 自己带着「点一下关掉我」的手势

`bindPopup` 的默认值是 `focusable: true` + `autoCancel: true`。悬停时气泡已经
弹出，用户的这一次点击先被气泡当作「点外面，关掉自己」消费掉，锚点上的控件收
不到。这不是子窗口独有的问题，四种组合都试过：

| 组合 | 单击是否切换 |
|---|---|
| `bindPopup` + `showInSubWindow: true` | ✗（第一下用来重新激活主窗口） |
| `bindPopup` + `showInSubWindow: true` + `focusable: false` | ✗ |
| `bindPopup` + `showInSubWindow: true` + `focusable: false` + `autoCancel: false` | ✗ |
| `bindPopup`（同窗口） | ✗ |
| `bindTips` | ✓ |

前四行都是 `bindPopup` 家族：气泡在，点击就一定先归它。最后一行换成了平台自
己的悬停提示 `bindTips`，它从设计上就不接管指针，点击永远落到锚点上。

### 42.3 最终写法

`IconButton` 改用 `bindTips`，同时删掉本地的 `@State hintShown` 和 `hintPopup()`
builder（`bindTips` 自己管显隐和样式）：

```ts
.bindTips(this.hint, {
  appearingTime: 400,
  disappearingTime: 100,
  enableArrow: true,
  showAtAnchor: TipsAnchorType.TARGET,
})
```

- `appearingTime` 默认 1.5 s，鼠标上像坏了；400 ms 约等于浏览器 `title` 的延迟。
- `TipsOptions` **没有** `placement`（写了会报
  `'placement' does not exist in type 'TipsOptions'`）；位置由
  `showAtAnchor: TipsAnchorType.TARGET` 决定，落在锚点上方带箭头。
- 气泡底色跟系统主题走，深色下自然是深色，不需要 `popupColor` /
  `backgroundBlurStyle` 这一套手工配色。

`AppButton` 的 hint 仍留在 `bindPopup`：它锚在 `GradientEditor` 里，而对话框内容
挂在 `ModalFrame` 的 `bindContentCover` 上，普通 `bindTips` 未必画得上去。但给它
补了 `focusable: false` + `autoCancel: false` 去掉「点一下关掉我」这半边行为，
实测「添加节点」悬停后单击一次就能加出节点。

### 42.4 验收（2in1 模拟器 127.0.0.1:12000）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色 · 悬停 tower 出气泡 | `.cache/v1t.jpeg` | 「室外接入点」气泡 + 箭头 ✓ |
| 浅色 · 悬停后单击 wifi | `.cache/crop-v5t.png` | 选中框一次就移到 wifi ✓ |
| 浅色 · 悬停后单击 tower | `.cache/crop-v6t.png` | 一次切到 tower，AP 标记同步换图 ✓ |
| 深色 · 悬停 router | `.cache/d4t.jpeg` | 深色气泡「路由器」✓ |
| 深色 · 悬停后单击 router | `.cache/crop-d5t.png` | 一次切换，选中框 + 标记都变 ✓ |
| 「添加节点」未被波及 | `.cache/g3t.jpeg` → `.cache/g4t.jpeg` | 悬停出气泡后单击一次即新增节点 ✓ |

### 42.5 教训

1. **悬停提示不能用会抢手势的浮层。** 只要是 `bindPopup`，无论焦点、子窗口、
   自动取消怎么配，它都先把「这一下点击」拿走。悬停类的提示应当选
   `bindTips`，它不参与手势竞争。
2. **「先测出 md5 一致」比反复调参数值钱。** 前四种组合每改一次都像有希望，是
   截图哈希相同才把问题锁定为「点击被吞」而不是「点击没到」，从而跳出
   `bindPopup` 的参数空间。
3. **`uinput -M` 的鼠标点击在这台模拟器上根本送不到应用。** 点普通页签也无反应，
   而 `uitest uiInput click` 正常。做「单击是否生效」这类 A/B 时，先确认注入
   通道本身有效，否则会把工具故障误判成应用 bug。

---

## 43. 详情弹窗里的开关与勾选框：改完要立刻看见

### 43.1 现象

在测点详情里点「已用于热力图」的开关，文字**没有**从「已用于热力图」变成「已忽略」；
在接入点详情里勾「从此接入点测量到」的单选框，勾也**没有**出现。两者的共同点：
**关掉弹窗再打开，状态就对了**。

数据层是好的。直接读设备上的
`/data/app/el2/100/base/com.undamap.app/haps/entry/files/surveys/Demo_flat.png.json`，
`isEnabled` 已经写成新值（23 true / 1 false），`apMapping` 也写进了新条目。
所以问题不在「写没写」，而在「写完之后界面看没看见」。

### 43.2 根因：`@Builder` 是按值收参数的

两个详情面板都是 `@Builder` 方法：

```ts
@Builder private pointDetails(point: SurveyPoint) { ... }
@Builder private apMeasuredList(ap: AccessPoint) { ... }
```

ArkUI 的 `@Builder` 有两个独立的问题叠在一起：

1. **body 不重跑。** 一个 `@Builder` 只有读到它自己 body 里直接出现的状态变量变化时才会
   重跑。这两个面板的内容全部来自 `AppStore.doc`——一个**普通 static**，不是
   `@State`/`@StorageLink`，ArkUI 对它一无所知。于是开关写盘之后，body 压根没再执行过。
2. **就算重跑了，参数也是旧副本。** `@Builder` 按值收的参数是**快照**。body 重跑时
   `point` 仍是当初传进来的那个对象引用所代表的旧状态，`point.isEnabled` 不会自己变。

实验把这两点分得很清楚：在 `pointDetails` 里加一行 `Text('rev' + this.rev)`，点一下开关，
`rev` 从 2 跳到 4——**证明 body 确实重跑了**，但同一时刻 `point.isEnabled` 仍是旧值。
`SpeedSettings.ets` 里早就有同类注释（`speedMode` 那个 `@State` 副本），这次是同一条规律
的第二个现场。

### 43.3 修法：让属性表达式自己读状态，并按 id 现查

三步，缺一不可。

**第一步：让 body 重跑。** 在每个 builder body 开头放一个 0×0 的隐藏节点，把 `rev` 写进
它的 `id`：

```ts
Text('')
  .width(0).height(0)
  .visibility(Visibility.None)
  .id(`point-rev-${this.rev}`)
```

**第二步：不要用参数里的值，按 id 现查。** 新增两个只读查询：

```ts
private isPointEnabled(id: string): boolean   // 遍历 doc.surveyPoints 取 isEnabled
private isLinkedToMarker(ap, bssid): boolean  // apNameFor(bssid, doc.apMapping) === apDisplayName(ap)
```

**第三步（关键）：`this.rev` 必须出现在每个属性表达式**里。ArkUI 只重算「表达式自身读到
了状态变量」的属性；调用一个内部读 `AppStore.doc` 的方法**不算**读过状态：

```ts
AppSwitch({
  checked: this.rev >= 0 ? this.isPointEnabled(point.id) : true,
  ...
})
Text(this.rev >= 0 && this.isPointEnabled(point.id) ? t('Used in heat maps') : t('Ignored'))
```

`this.rev >= 0` 这个恒真条件看着多余，它就是「把这个属性挂到状态变量上」的钩子。

**第四步（ForEach 专用）：key 里带上勾选状态。** `ForEach` 在 key 不变时不会重跑
item 的 builder，所以只按 BSSID 做 key 的话，勾上了、`apMapping` 也写了，框还是空的：

```ts
}, (m) => `${m.bssid}:${this.rev >= 0 && this.isLinkedToMarker(ap, m.bssid) ? '1' : '0'}`)
```

顺带把 `onClick` 里的 `m.name !== apDisplayName(ap)` 也改成
`!this.isLinkedToMarker(ap, m.bssid)`——`m.name` 来自那个被快照的数组，同样会过期。

### 43.4 走过的两条弯路

- **只在内层 `if` 里读 `rev` 不够。** `if (this.rev >= 0 && this.measuredFor(ap).length === 0)`
  能让外层分支重判，但分支里面那些按值参数的属性还是旧的。
- **用 `.id()` 强制重建整个面板不行。** 把 `point-details-${point.id}-${this.rev}` 挂到面板
  根节点确实能刷新，但每次点击都重建整棵子树，正在编辑的 `TextInput` 会**失焦**，
  输入被打断。所以隐藏节点只放一个 0×0 的叶子，把「重跑」和「重建」分开。

### 43.5 验收（2in1 模拟器 127.0.0.1:12000，mock 数据 25 点）

编译 0 ArkTS:ERROR。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色 · 点「已用于热力图」 | `.cache/v3.json` → `.cache/v4.json` | 文字即变「已忽略」，顶栏 24/25 → 23/25 ✓ |
| 浅色 · 再点回来 | `.cache/v5.json` | 回到「已用于热力图」，23/25 → 24/25 ✓ |
| 浅色 · 勾「从此接入点测量到」 | `.cache/w1-crop.png` | 方框立刻打勾（无需重开弹窗）✓ |
| 浅色 · 取消勾选 | `.cache/w2-crop.png` | 勾立刻消失 ✓ |
| 深色 · 点开关 | `.cache/dk5-crop.png` | 深色下开关拨到关、文字「已忽略」✓ |
| 深色 · 勾单选框 | `.cache/dk7-crop.png` | 深色下勾正常显示 ✓ |

### 43.6 教训

1. **`@Builder` 按值传参 = 冻结快照。** 只要面板内容是「传进来的对象」，刷新就必须绕开
   参数本身，改成按 id 从数据源现查。
2. **属性表达式要自己读状态变量。** 「方法内部读了 `@StorageLink`」对 ArkUI 是不可见的，
   必须把 `this.rev` 直接写进那个表达式。
3. **`ForEach` 的 key 是刷新开关。** 想让 item 重绘，就把让它变的东西塞进 key。

## 44. 被省略号吃掉的「现为 xxx」

用户在详情弹窗里框出了这样一行：

```
5 GHz · Xiaomi_90FA_5G_Game · 4 个点 · 现...
```

红框里是「现为 “AX3000(1)”」——`·` 之后那段被 `Ellipsis` 切掉了。讽刺的是，
这一段恰恰是整行的**唯一目的**：告诉你「这个 BSSID 已经被另一个标记认领了」。

### 44.1 上游是怎么处理的

`reference/upstream/src/components/AccessPointDetails.tsx`：

```tsx
const details = [band, ssid, pointCount];
elsewhere && details.push(`now "${m.name}"`);
// ...
<span className="truncate" title={details.join(" · ")}>{details.join(" · ")}</span>
```

三件事值得对齐：

1. `truncate` 就是单行省略号，宽度 320 px，跟我们一模一样。**上游也不换行**。
2. 完整文本挂在 `title` 上——浏览器原生悬停提示。**上游靠这个补上被切掉的部分**。
3. 引号是真的引号：`now "AX3000(1)"`，我们之前写成了 `now AX3000(1)`。

再看下面那句提示语：

```tsx
{linked === 0 && (
  <p>Tick the ones it broadcasts (often one per band).
     Their points then show "{apName}" instead of a MAC address.</p>
)}
```

4. 只在**一个都没勾**（`linked === 0`）时出现。勾上之后这句话的任务已经完成。
5. 句子里嵌的是**这个标记自己的名字**，不是「接入点名称」这种泛称。

### 44.2 改法

方案取「保持单行截断 + 悬停看全文」，因为上游就是单行——为了不截断而换行反而是
偏离上游。

**① 悬停补全文。** 行上的 `Text` 加 `.bindTips(...)`：

```ts
.bindTips(this.rev >= 0 ? this.measuredHint(m, ap) : '', {
  appearingTime: 400, disappearingTime: 100,
  enableArrow: true, showAtAnchor: TipsAnchorType.TARGET,
})
```

这里**必须**用 `bindTips` 而不是 `bindPopup`：这个弹窗里同一行还有单选框，popup 会
吞掉第一次点击（§42 的教训）。

`measuredHint` 直接复用 `measuredDetail` 拼出来的整行，所以提示里永远是完整的
「band · ssid · N 个点 · 现为 “xxx”」。若这条 BSSID 是**前缀规则**命名的
（`m.byPrefix`），再追一行说明——对应上游给 `byPrefix` 项加的 `title`：

```ts
private measuredHint(m: MeasuredBssid, ap: AccessPoint): string {
  const line: string = this.measuredDetail(m, ap);
  if (!m.byPrefix) return line;
  return `${line}\n${fill(t('Named "{name}" by a prefix in Settings'), { 'name': m.name ?? '' })}`;
}
```

**② 提示语加条件、嵌名字。** 用 `linkedCount(ap) === 0` 判 `linked === 0`，文案里
`{name}` 填 `apDisplayName(ap)`：

```ts
if (this.rev >= 0 && this.linkedCount(ap) === 0) {
  Text(fill(t('Tick the ones ... show "{name}" instead of a MAC address.'),
            { 'name': apDisplayName(ap) }))
}
```

`this.rev >= 0` 还是那个钩子：勾选框变了要重判这句在不在。

**③ 文案加引号。**

| key | 中文 |
|---|---|
| `now "{name}"` | 现为“{name}” |
| `Named "{name}" by a prefix in Settings` | 由设置中的前缀命名为“{name}” |

中文用全角引号 `“”`，英文用半角 `""`，跟各自上游/系统的习惯一致。

### 44.3 验收（2in1 模拟器 127.0.0.1:12000）

编译 0 ArkTS:ERROR。为了造出「现为」这一行，往 `Demo_flat.png.json` 里注入了一条
前缀映射 `{"apName":"Access point 9","macAddress":"9e05d696e8*"}`，让
`Access point 1` 的 5 GHz 记录变成「已被别的标记命名」。

| 场景 | 证据 | 结果 |
|---|---|---|
| 浅色 · 行文字 | `.cache/j2.json` | `5 GHz · Mock Network · 130 个点 · 现为“Access point 9”`，引号在 ✓ |
| 浅色 · 悬停看全文 | `.cache/j3-crop.png` | 气泡显示完整行（含被截断的「现为…」）✓ |
| 浅色 · 提示语嵌名字 | `.cache/j3-crop.png` | 「…这些点会显示“Access point 1”而不是 MAC 地址。」✓ |
| 浅色 · 勾选后提示语消失 | `.cache/z6.json`、`.cache/y5.json` | `linked === 0` 不成立，句子不再渲染 ✓ |
| 深色 · 悬停 | `.cache/dk-hint-crop.png` | 深色下气泡正常、文字完整 ✓ |

### 44.4 教训

1. **先看上游有没有同样的「缺陷」。** 我第一反应是「换成两行就好了」，但上游本来就
   是单行 `truncate`——它把全文放进了 `title`。1:1 对齐包括对齐它的**补救手段**。
2. **`title` 在 ArkUI 里的对应物是 `bindTips`。** 不是 `bindPopup`：同一个弹窗里有
   单选框，popup 会吃掉第一次点击。
3. **提示语要跟着状态走。** 「勾上就消失」不是省事，是上游的语义：这句话只在你还没
   做决定时需要。
4. **文案里的名字要嵌具体值。** 「接入点名称」这种泛称读起来像文档，不像提示。

## 45. 上游的悬停说明（`title`）逐处补齐

用户截了桌面版的一张图：鼠标停在月亮图标上，浏览器弹出原生气泡「Dark theme」。要求
是——上游**所有**有悬停说明的地方，鸿蒙版都要有同样的效果。

### 45.1 先把「`title=`」分类

`reference/upstream/src` 里一共 31 处 `title=`。直接照着做会做错一半：

| 类别 | 例子 | 是不是悬停气泡 |
|---|---|---|
| 组件自己的标题属性 | `FormSection title="Measurement"`、`ModeOption title="Signal only"`、`ChecklistItem title="iperf3 installed…"`、`EmptyTile`、`SkeletonTile`、`AlertDialogModal`、`HeatmapScaleControl` | ✗ 它们在页面上就是可见文字 |
| 真正挂在 DOM 元素上 | `<button title="…">`、`<a title="GitHub">`、`<span title={…}>` | ✓ 浏览器原生气泡 |

**真正是气泡的只有 12 处元素，共 15 个控件**：

| 上游 | 端口位置 |
|---|---|
| `ThemeToggle.tsx:54` | 头部主题按钮（“Dark theme”/“Light theme”，**按你要去的主题命名**） |
| `layout/AboutDialog.tsx:66` | 头部信息按钮（“About”） |
| `layout/AppShell.tsx:123` | 头部 GitHub 链接（“GitHub”） |
| `layout/AppShell.tsx:108` | 模拟数据徽标（“WIFI_HEATMAPPER_MOCK is set: measurements are synthetic”） |
| `help/HelpMenu.tsx:31` | 右下角 “?” 按钮（“Help”） |
| `MediaDropdown.tsx:189` | 「上传你的平面图」（接受 PNG/JPEG/WebP） |
| `Floorplan.tsx:661` | 「添加示例测点」（仅模拟模式） |
| `Floorplan.tsx:677` | 「添加接入点」 |
| `ZoomPanViewport.tsx:84/103/114` | 平面图缩放 ×3、放大视图缩放 ×3（带快捷键写法 “(-)”、“(+)”、“(0)”） |
| `HeatmapImage.tsx:27/36` | 瓦片右上角的放大、下载 PNG |
| `PointLabel.tsx:43` | 测点表里的名字（“Rename this point”） |
| `AccessPointDetails.tsx:140` | 接入点图标按钮（§41 已做） |
| `AccessPointDetails.tsx:225` | 前缀命名的行（§44 已做） |

### 45.2 一个常量，所有气泡共用

`Ui.ets` 里提出 `HOVER_TIPS`，`IconButton`、各处的 `bindTips` 都用它：

```ts
export const HOVER_TIPS: TipsOptions = {
  appearingTime: 400,          // 浏览器 `title` 的延迟；平台默认 1.5 s 像坏了
  disappearingTime: 100,
  enableArrow: true,
  showAtAnchor: TipsAnchorType.TARGET,
};
```

两个现成的载体直接传 `hint`：`IconButton`（`bindTips`）与 `AppButton`（sub-window
popup，见 §42）。四类「不是按钮」的元素给自身加 `.bindTips(…, HOVER_TIPS)`：
HTML 上它们本来就是 `title` 挂在那个 `span`/`button` 上的，位置必须与上游一致（例如
重命名气泡挂在**整行名字**上，不是只挂在铅笔上）。

### 45.3 验收（2in1 模拟器 127.0.0.1:5555）

`uinput -M -m x y` 移动指针（§42 记过它送不到*点击*，但悬停够用），1.2 s 后
`snapshot_display` 取图，按坐标裁切。

| 场景 | 证据 | 结果 |
|---|---|---|
| 头部 · 主题 | `.cache/tips/darktheme.png` | 「深色主题」✓ |
| 头部 · 信息 | `.cache/tips/about.png` | 「关于」✓ |
| 头部 · GitHub | `.cache/tips/github.png` | 「GitHub」✓ |
| 头部 · 模拟数据徽标 | `.cache/tips/mockbadge4.png` | 「已设置 WIFI_HEATMAPPER_MOCK：测量读数为模拟数据」✓ |
| 右下角 · ? | `.cache/tips/help3.png` | 「帮助」（窗口贴底，气泡自动翻到下方）✓ |
| 工具条 · 上传平面图 | `.cache/tips/upload3.png` | 「上传平面图的 PNG、JPEG 或 WebP 图片。手绘草图的照片也可以。」✓ |
| 平面图 · 添加示例测点 | `.cache/tips/samplepts2.png` | 「仅模拟模式：用合成测点填满平面图」✓ |
| 平面图 · 添加接入点 | `.cache/tips/addap.png` | 「标记路由器或接入点所在的位置。不会改变热力图。」✓ |
| 平面图 · 缩放 | `.cache/tips/zoomin2.png`、`.cache/tips/zoomfit.png` | 「放大（+）」「适应窗口（0）」✓ |
| 热力图瓦片 · 放大/下载 | `.cache/tips/enlarge.png`、`.cache/tips/tilepng.png` | 「放大查看」「下载 PNG」✓ |
| 放大视图（内容层弹窗）· 缩放 | `.cache/tips/dlgzoomin.png`、`.cache/tips/dlgzoomfit.png` | 「放大（+）」「适应窗口（0）」✓ |
| 测点表 · 名字 | `.cache/tips/rename.png` | 「重命名该测点」，同时铅笔与行底色进入 hover 态 ✓ |

### 45.4 教训

1. **`title=` 先分类再动手。** 31 处里 19 处是组件标题属性（面板标题、弹窗标题），
   照着全做成气泡会把静态标题变成悬停提示。
2. **`bindTips` 在 `bindContentCover` 的弹窗里画得出来。** §42 当时只能确定
   `AppButton` 的 popup 可行，这次放大视图的三个缩放按钮直接用 `bindTips`，实测正常
   ——「内容层里的 tips 未必画得上去」这个顾虑可以放下。
3. **系统弹窗盖着时，应用收不到 hover。** 模拟数据徽标的气泡一开始怎么都不出现，
   根因是位置权限框还开着；点掉它立刻正常。判定「提示没接上」之前先确认窗口是不是
   前台。
4. **注入指针要「走进去」，别「跳过去」。** 大跨度直接落点偶尔不触发 hover-enter；
   先落到邻近点再进入就稳定了。

## 46. 设置里的「扫描所有接入点」打不开

### 46.1 现象

用户报：设置 →「扫描所有接入点」的开关点不动，右边一直写「不扫描」。

### 46.2 先把「点没点上」和「画没画上」分开

点一次，然后直接读设备上的调查文件（不等界面）：

```
/data/app/el2/100/base/com.undamap.app/haps/entry/files/surveys/Demo_flat.png.json
→ "scanNearby": true
```

**数据已经写进去了。** 杀掉进程重开，设置页立刻显示「每个测点都扫描」——所以不是
开关没响应，是**这一页没重绘**。

### 46.3 根因：属性表达式里没有可观察状态

```ts
AppSwitch({ checked: this.scanNearby(), ... })
Text(this.scanNearby() ? t('Scanned at each spot') : t('Not scanned'))
```

`scanNearby()` 读的是 `AppStore.doc`（普通静态字段），**表达式里没有任何 `@State` /
`@StorageLink`**。ArkUI 是按属性登记依赖的：这一次求值没有登记到任何状态，`rev` 变了
也不会把这两个属性标脏，于是它们永远停在旧值上。

`onStoreChanged`（`@Watch('rev')`）确实跑了，但它只同步了 `speedMode`——`speedMode`
一变才会重绘，而这一次 `measureSpeed` 没变，于是什么都没发生。

同一个文件里的「抖动与丢包」（`checked: this.udpTests()`）是**一模一样**的写法，同样
打不开；只是它要先把测量内容切到「信号与速率」才会出现，所以没人先撞上。

### 46.4 改法：给开关一份能观察的副本

照 `speedMode` 的既有做法：

```ts
@State private scanOn: boolean = false;
@State private udpOn: boolean = false;

aboutToAppear(): void { …; this.scanOn = this.scanNearby(); this.udpOn = this.udpTests(); }
onStoreChanged(): void { …; this.scanOn = this.scanNearby(); this.udpOn = this.udpTests(); }

private setScanNearby(on: boolean): void {
  this.scanOn = on;                       // 点击立刻跟手
  AppStore.patchSettings({ scanNearby: on });  // 再落盘（防抖 400 ms）
}
```

`build` 里只读 `this.scanOn` / `this.udpOn`，包括右侧那行文字和「点文字也能切」的
`onClick`。

### 46.5 验收（2in1 模拟器 127.0.0.1:5555）

| 场景 | 证据 | 结果 |
|---|---|---|
| 重开应用（文件里 true） | `.cache/tips/scan-on.png` | 开关在开位、写「每个测点都扫描」✓ |
| 点一下 → 关 | `.cache/tips/scan-off-after-click.png` | 滑块左移、写「不扫描」，文件 `false` ✓ |
| 再点一下 → 开 | `.cache/tips/scan-on-after-click.png` | 滑块右移、写「每个测点都扫描」，文件 `true` ✓ |
| 抖动与丢包 → 关 | `.cache/tips/udp-after.png` | 写「未测量」，文件 `udpTests: false` ✓ |

### 46.6 教训

1. **属性的依赖必须写在表达式里。** 和 §43.2 同一条：`this.rev >= 0 && …` 或者
   `@State` 副本，二者选一个；把读取藏进方法里，ArkUI 就看不见。
2. **「先读落盘结果」能一步切开两类问题。** 文件已经是 `true`，就说明点上了、只是
   没画出来；否则才去查命中区、禁用态。
3. **同一段复制粘贴的开关要一起查。** 「抖动与丢包」是同一个写法，改一处就得看另一处。
