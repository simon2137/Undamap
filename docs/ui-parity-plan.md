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

### 8.4 真机扫描耗时实测（待你接真机时执行）

模拟器无 Wi-Fi 射频，这个数只能上真机量。脚本已备好：

```bash
bash scripts/ui-parity/measure-scan-latency.sh [serial]
```

步骤：

1. USB 连接真机，接受 hdc 授权；
2. 确认设备已连 Wi-Fi，且应用已授予位置权限（扫描结果需要它）；
3. 安装并启动一次应用，停在 Floor plan 页；
4. 运行上面的脚本，然后在应用里点一次平面图触发测量。

读数原则：

- 稳定远低于 3000ms → 把 `SCAN_SETTLE_MS` 降到实测值的 2 倍左右（给繁忙射频留余量），并在此处记录实测值；
- 经常撞到 3000ms 上限 → 调高并记录原因；
- **每次都返回空列表** → 这不是超时问题，而是缺位置权限，调 `SCAN_SETTLE_MS` 没用。

### 8.5 字体收敛口径（已确认）

在 14 / 15 / 16 / 18px 四档比对同字符串宽度：差率 **>3% 登记为 D 表例外**，≤3% 用 `letterSpacing` 微调。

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
