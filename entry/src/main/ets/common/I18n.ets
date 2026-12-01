/**
 * I18n.ets - the interface language: English (the web app's copy, used as the
 * key) or Simplified Chinese, which is the default.
 *
 * Every string the app shows is written in English at the call site and passed
 * through t(). With English chosen t() returns its argument unchanged, so the
 * port keeps the upstream wording verbatim; with Chinese chosen it looks the
 * text up in ZH and falls back to the English when a line is not translated
 * yet.
 *
 * Placeholders are written as {name} and filled with fill(): a template string
 * cannot be a dictionary key, so the sentence is translated with its braces and
 * the values go in afterwards.
 *
 * The choice is kept in AppStorage (so a rebuild re-reads it) and written to the
 * app's preferences file, which is the one setting that must survive a restart.
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { getLogger } from './Log';

const logger = getLogger('i18n');

export type Lang = 'zh' | 'en';

/** Simplified Chinese is the default language. */
export const DEFAULT_LANG: Lang = 'zh';

const STORE_NAME: string = 'settings';
const LANG_KEY: string = 'lang';

let preferencesStore: preferences.Preferences | null = null;

/** The language in force. */
export function currentLang(): Lang {
  const stored: string = AppStorage.get<string>('lang') ?? DEFAULT_LANG;
  return stored === 'en' ? 'en' : 'zh';
}

/** Read the saved language and publish it, before the first frame. */
export async function initLang(context: common.UIAbilityContext): Promise<void> {
  try {
    preferencesStore = await preferences.getPreferences(context, STORE_NAME);
    const saved: string = await preferencesStore.get(LANG_KEY, DEFAULT_LANG) as string;
    AppStorage.setOrCreate<string>('lang', saved === 'en' ? 'en' : 'zh');
  } catch (e) {
    logger.warn(`Reading the language failed: ${e instanceof Error ? e.message : String(e)}`);
    AppStorage.setOrCreate<string>('lang', DEFAULT_LANG);
  }
}

/** Choose a language: the shell is rebuilt, so every t() re-reads it. */
export function setLang(lang: Lang): void {
  AppStorage.setOrCreate<string>('lang', lang);
  const store: preferences.Preferences | null = preferencesStore;
  if (store !== null) {
    store.put(LANG_KEY, lang).then(() => {
      store.flush();
    }).catch((e: Error) => {
      logger.warn(`Saving the language failed: ${e.message}`);
    });
  }
}

/** Fill {name} placeholders. */
export function fill(text: string, values: Record<string, string>): string {
  let out: string = text;
  const keys: string[] = Object.keys(values);
  for (const key of keys) {
    out = out.split(`{${key}}`).join(values[key]);
  }
  return out;
}

/** Translate one English sentence; unknown lines stay English. */
export function t(english: string): string {
  if (currentLang() === 'en') {
    return english;
  }
  const translated: string | undefined = ZH.get(english);
  return translated !== undefined ? translated : english;
}

/** A count of "point"/"points": Chinese has no plural, English does. */
export function pointsCount(count: number): string {
  if (currentLang() === 'en') {
    return count === 1 ? '1 point' : `${count} points`;
  }
  return `${count} 个测点`;
}

/** The Chinese of every line, keyed by the English. */
const ZH: Map<string, string> = new Map<string, string>([
  // ---------- shell ----------
  ['Wi-Fi Heatmapper', 'Wi-Fi 热力图'],
  ['Floor plan', '平面图'],
  ['Heat maps', '热力图'],
  ['Survey points', '测点'],
  ['Settings', '设置'],
  ['Mock data', '模拟数据'],
  ['Measuring', '测量中'],
  ['Points', '测点'],
  ['Last measured', '最近测量'],
  ['Filter', '筛选'],
  ['No floor plans match.', '没有匹配的平面图。'],
  ['Upload an image', '上传图片'],
  ['Upload your floor plan', '上传你的平面图'],
  ['Choose a floor plan', '选择平面图'],
  ['Language', '语言'],
  ['Loading survey', '正在载入调查'],
  ['The language of this app. Simplified Chinese is the default.', '本应用的界面语言。默认为简体中文。'],
  ['Simplified Chinese', '简体中文'],
  ['Signal and speed ({address})', '信号与速率（{address}）'],
  ['No speed test server set', '未设置测速服务器'],
  ['Newest point has no speed', '最新测点没有速率数据'],
  ['none yet', '暂无'],
  ['{enabled} of {total} enabled', '{enabled}/{total} 已启用'],
  ['Loading survey', '正在加载调查'],
  ['Delete {count} point(s)?', '删除 {count} 个测点？'],
  ['Page {page} of {pages}', '第 {page} 页，共 {pages} 页'],
  ['{count} selected', '已选 {count} 项'],
  ['Speed settings copied from {name}.', '测速设置复制自 {name}。'],
  ['Delete "{name}"?', '删除“{name}”？'],
  ['This removes the image and its {count} survey {points}. This cannot be undone.',
    '这将删除图片及其 {count} 个测点，且无法撤销。'],
  ['This removes the image and its (empty) survey file.', '这将删除图片及其（空的）调查文件。'],
  ['point', '测点'],
  ['points', '测点'],
  ['The language of this app. Simplified Chinese is the default.', '本应用的界面语言。默认为简体中文。'],
  ['English', 'English'],
  ['Simplified Chinese', '简体中文'],

  // ---------- floor plan ----------
  ['Stand where you want to measure, then click that spot on the plan. Click a dot to see its details. Drag to move around a zoomed plan.',
    '站在你要测量的位置，然后在平面图上点击该处。点击圆点可查看详情。放大后可拖动查看。'],
  ['Add sample points', '添加示例测点'],
  ['Add access point', '添加接入点'],
  ['Loading floor plan', '正在加载平面图'],
  ['Click where you are standing to take the first measurement', '点击你站立的位置，开始第一次测量'],
  ['Now walk to another room and click where you are', '现在走到另一个房间，再点击你所在的位置'],
  ['See the heat map', '查看热力图'],
  ['Access point', '接入点'],
  ['Name', '名称'],
  ['Icon', '图标'],
  ['Note', '备注'],
  ['Model, height, which way the antennas point', '型号、安装高度、天线朝向'],
  ['Drag the marker to move it.', '拖动标记可移动位置。'],
  ['Remove', '移除'],
  ['Measured from this access point', '从此接入点测量到'],
  ['Measure a few spots first. The access points they connect to are listed here, nearest first.',
    '请先测量几个点。它们连接到的接入点会按距离由近到远列在这里。'],
  ['Tick the ones it broadcasts (often one per band). Their points then show the marker name instead of a MAC address.',
    '勾选它广播的频段（通常每个频段一个）。勾选后，这些点会显示接入点名称而不是 MAC 地址。'],
  ['1 point', '1 个点'],
  ['{n} points', '{n} 个点'],
  ['in range at 1 point', '1 个点可听到'],
  ['in range at {n} points', '{n} 个点可听到'],
  ['now {name}', '现为 {name}'],
  ['Drag the marker to move it. It does not change the heat maps.', '拖动标记可移动位置，不会影响热力图。'],
  ['Delete', '删除'],
  ['Cancel', '取消'],
  ['Channel', '信道'],
  ['Band', '频段'],

  // ---------- heat maps ----------
  ['Adjust the radius until the spots grow together, then download the maps you need.',
    '调整半径，让各个测点连成一片，然后下载需要的热力图。'],
  ['Colours and opacity', '颜色与不透明度'],
  ['Heat map colours', '热力图颜色'],
  ['Green is good. The signal scale runs from 0% (no signal, -100 dBm) to 100% (-40 dBm). Speed maps use the same colours across their own range, or a fixed one set under Colour scales.',
    '绿色表示信号好。信号刻度从 0%（无信号，-100 dBm）到 100%（-40 dBm）。速率图在自己的范围内使用同样的颜色，或在“颜色刻度”里自定义。'],
  ['Colour stops', '颜色节点'],
  ['Opacity at strongest', '最强处不透明度'],
  ['How much the heat map covers the floor plan where the signal is strongest. 0 is invisible, 1 is solid.',
    '信号最强处热力图覆盖平面图的程度。0 为完全透明，1 为完全不透明。'],
  ['Opacity at weakest', '最弱处不透明度'],
  ['Opacity where the signal is weakest.', '信号最弱处的不透明度。'],
  ['Show', '显示'],
  ['Signal strength', '信号强度'],
  ['Signal-to-noise ratio', '信噪比'],
  ['Signal-to-noise ratio needs noise readings. macOS and some Linux Wi-Fi drivers report them; Windows does not.',
    '信噪比需要噪声读数。macOS 和部分 Linux 的无线网卡驱动会提供，Windows 不提供。'],
  ['Speed', '速率'],
  ['Scanned signal', '扫描到的信号'],
  ['Speed detail', '速率详情'],
  ['Colour scales', '颜色刻度'],
  ['Labels', '标注'],
  ['Show readings at points', '在测点显示读数'],
  ['Text size', '文字大小'],
  ['Background opacity', '背景不透明度'],
  ['Text colour', '文字颜色'],
  ['What every access point reaches, not only the one this computer was connected to.',
    '每个接入点的覆盖范围，而不只是本机连接的那个。'],
  ['Network', '网络'],
  ['Radius', '半径'],
  ['How far each measurement reaches. Increase it until neighbouring spots merge into one surface; decrease it to see more detail. The automatic value is based on how spread out your points are.',
    '每个测量点的影响范围。调大直到相邻测点连成一片；调小可看到更多细节。自动值根据测点的分散程度计算。'],
  ['Back to automatic', '恢复自动'],
  ['No measurements yet', '还没有测量数据'],
  ['Take a few measurements on the Floor plan tab and the heat maps appear here.',
    '先在“平面图”页做几次测量，热力图就会出现在这里。'],
  ['No image to show.', '没有可显示的图片。'],
  ['Min', '最小'],
  ['Max', '最大'],
  ['Auto', '自动'],
  ['Best signal', '最佳信号'],

  // ---------- points ----------
  ['Every measurement in this survey. Switch a point off to leave it out of the heat maps, or delete the ones that went wrong.',
    '本次调查的全部测量。关闭某个测点可将其排除在热力图之外，或删除有问题的测点。'],
  ['Export CSV', '导出 CSV'],
  ['Export JSON', '导出 JSON'],
  ['Filter points', '筛选测点'],
  ['Columns', '列'],
  ['Use', '启用'],
  ['Ignore', '忽略'],
  ['Clear', '清除'],
  ['Select all rows on this page', '全选本页所有行'],
  ['Rename this point', '重命名该测点'],
  ['Previous', '上一页'],
  ['Next', '下一页'],
  ['They are removed from this survey. This cannot be undone.', '它们将从本次调查中移除，且无法撤销。'],

  // ---------- settings ----------
  ['Measurement', '测量'],
  ['This survey', '本次调查'],
  ['Survey file', '调查文件'],
  ['Settings from another survey', '从其他调查复制设置'],
  ['Download', '下载'],
  ['Copy settings from…', '复制设置…'],
  ['Delete this floor plan', '删除此平面图'],
  ['Delete floor plan', '删除平面图'],
  ['Advanced', '高级'],
  ['What happens when you click the floor plan. The signal is always measured; speed is optional and needs a second computer. Each survey keeps its own choice.',
    '点击平面图时会发生什么。信号始终会被测量；速率是可选项，需要另一台电脑配合。每份调查各自保存自己的选择。'],
  ['Each floor plan keeps its own survey. Pick or upload a floor plan at the top of the page.',
    '每个平面图各自保存一份调查。在页面顶部选择或上传平面图。'],
  ['Points and settings of this floor plan. Download it to keep a copy or share it.',
    '该平面图的测点与设置。下载后可备份或分享。'],
  ["Copy the speed settings, access point names or heat map look of another floor plan's survey into this one. Points and the floor plan stay as they are.",
    '把其他平面图调查里的测速设置、接入点名称或热力图样式复制到本次调查。测点和平面图保持不变。'],
  ['Removes the floor plan image and all its points.', '删除平面图图片及其所有测点。'],

  // ---------- speed settings ----------
  ['What to measure', '测量内容'],
  ['Signal only', '仅信号'],
  ['Nothing to set up. About 2 seconds per spot. Shows where the signal is weak.',
    '无需任何设置。每个测点约 2 秒。显示信号薄弱的区域。'],
  ['Nothing to set up. About 2 seconds per spot.',
    '无需任何设置。每个测点约 2 秒。'],
  ['Signal and speed', '信号与速率'],
  ['Needs a second computer running iperf3, wired to the router.',
    '需要另一台运行 iperf3 的电脑，用网线连接路由器。'],
  ['Needs iperf3 here and on a second computer, wired to the router. About 6 to 10 seconds per spot. Shows the speed you actually get.',
    '需要本机和另一台通过网线连接路由器的电脑都安装 iperf3。每个测点约 6 到 10 秒。显示你实际得到的速率。'],
  ['Speed test server (uses iperf3)', '测速服务器（使用 iperf3）'],
  ['Test connection', '测试连接'],
  ['iperf3 installed on this computer', '本机已安装 iperf3'],
  ['Speed test server answers', '测速服务器可访问'],
  ['Server wired to the router', '服务器已用网线连接路由器'],
  ['Scan all access points', '扫描所有接入点'],
  ['Test duration (seconds)', '测试时长（秒）'],
  ['Jitter and lost packets', '抖动与丢包'],
  ['Advanced: iperf3 options', '高级：iperf3 参数'],
  ['Download (TCP)', '下载（TCP）'],
  ['Upload (TCP)', '上传（TCP）'],
  ['Fixed-rate download (UDP)', '定速下载（UDP）'],
  ['Fixed-rate upload (UDP)', '定速上传（UDP）'],
  ['Reset options to defaults', '恢复默认参数'],
  ['No extra options', '无额外参数'],
  ['Click Test connection to check.', '点击“测试连接”进行检查。'],

  // ---------- access point names / usage counts ----------
  ['Access point names', '接入点名称'],
  ['No access points named yet.', '还没有命名任何接入点。'],
  ['Usage counts', '使用统计'],
  ['Send anonymous usage counts', '发送匿名使用统计'],
  ['Nothing sent from this computer yet.', '本机尚未发送任何数据。'],
  ['Why', '为什么'],
  ['Anonymous counts of installs, app starts and measurements. Never network names, addresses or results.',
    '仅统计安装、启动和测量次数，绝不包含网络名称、地址或结果。'],

  // ---------- dialogs ----------
  ['Report a problem', '报告问题'],
  ['Docs', '文档'],
  ["What's new", '更新内容'],
  ['Copy settings from another survey', '从其他调查复制设置'],
  ['Copy from', '复制来源'],
  ['What to copy', '复制内容'],
  ['There are no other surveys yet. Set up one floor plan, then copy its settings to the next.',
    '还没有其他调查。先完成一个平面图的设置，再复制到下一个。'],
  ['Include network names and addresses', '包含网络名称和地址'],
  ['Could not copy. Select the text above and copy it yourself.', '无法复制。请选中上面的文本自行复制。'],
  ['Try again', '重试'],
  ['Opens GitHub in your browser. Nothing is sent until you submit it there.',
    '在浏览器中打开 GitHub。在你提交之前不会发送任何内容。'],
  ['Open GitHub issue', '打开 GitHub 问题'],
  ['Something not working? ', '遇到问题？'],
  [': it fills in these details for you. Read the ', '：它会自动填入这些信息。请阅读'],
  [' or the ', ' 或 '],
  ['user guide', '使用指南'],
  ['FAQ', '常见问题'],
  ['.', '。'],
  ['Measures Wi-Fi signal strength, and optionally speed, where you stand, ', '在你所在的位置测量 Wi-Fi 信号强度，并可选择测量速率，'],
  ['Stay where you are until it finishes.', '请留在原地，直到测量完成。'],
  ['Not measured (signal only)', '未测量（仅信号）'],

  // ---------- gradient editor ----------
  ['Position', '位置'],
  ['Colour', '颜色'],
  ['Opacity', '不透明度'],
  ['Add stop', '添加节点'],
  ['Reset to default', '恢复默认'],
  ['0% (-100 dBm)', '0%（-100 dBm）'],
  ['50% (-70 dBm)', '50%（-70 dBm）'],
  ['100% (-40 dBm)', '100%（-40 dBm）'],

  // ---------- toasts and other messages ----------
  ['Copied', '已复制'],
  ['Could not export the survey', '无法导出调查'],
  ['Nothing is saved for this floor plan yet.', '该平面图还没有保存任何内容。'],
  ['This is too long for a link, so the issue gets a short summary. ',
    '内容太长，无法全部放进链接，因此问题只带一段简短摘要。'],
  ['Off: they show as <ssid-1>, <mac-1>, <ip-1>. ', '关闭时显示为 <ssid-1>、<mac-1>、<ip-1>。'],
  ['Wi-Fi works differently on every system and version. ', 'Wi-Fi 在各系统和版本上的行为并不相同。'],

  // ---------- remaining lines ----------
  ['Cancelled', '已取消'],
  ['Error', '错误'],
  ['Pick another survey to copy from', '请选择另一个调查来复制'],
  ['Could not measure', '无法测量'],
  ['Delete this access point?', '删除此接入点？'],
  ['Delete point', '删除测点'],
  ['Download speed', '下载速率'],
  ['Upload speed', '上传速率'],
  ['Speed (Mbps)', '速率（Mbps）'],
  ['Jitter, delay variation (ms)', '抖动、时延变化（ms）'],
  ['Lost packets', '丢包'],
  ['Resent data (retransmits)', '重传数据（重传）'],
  ['Packets received', '接收包数'],
  ['Signal', '信号'],
  ['Signal strength (%)', '信号强度（%）'],
  ['Signal-to-noise ratio (dB)', '信噪比（dB）'],
  ['fixed rate', '定速'],
  ['Heat map look', '热力图样式'],
  ['Speed settings', '测速设置'],
  ['Per access point', '按接入点'],
  ['Per band', '按频段'],
  ['Spot size, opacity, reading labels, colours and fixed colour scales',
    '测点大小、不透明度、读数标注、颜色与固定颜色刻度'],
  ['The names you gave your access points', '你为接入点起的名称'],
  ['What to measure, the speed test server, duration and extra iperf3 options',
    '测量内容、测速服务器、测试时长和额外的 iperf3 参数'],
  ['The marker is removed from the plan. This cannot be undone.', '标记将从平面图中移除，且无法撤销。'],
  ['The measurement is removed from this survey. This cannot be undone.', '该测量将从本次调查中移除，且无法撤销。'],
  ["Put each measurement's value on its spot, on the colour of its dot on the floor plan.",
    '把每个测量值标在测点上，颜色与平面图中该点的圆点一致。'],
  ['Enter the address of the computer that runs iperf3 -s.', '请输入运行 iperf3 -s 的电脑地址。'],
  ["This doesn't look like an address. Use a host name or IP address, optionally followed by :port.",
    '这不像一个地址。请使用主机名或 IP 地址，可在后面加 :端口。'],
  ['This is this computer: the test would not go over Wi-Fi. Use another computer on your network.',
    '这是本机：测试不会经过 Wi-Fi。请使用网络中的另一台电脑。'],
  ['Not found, so speed tests are skipped.', '未找到，因此跳过测速。'],
  ['Mock mode makes up the speed results.', '模拟模式会伪造测速结果。'],
  ['Uploading', '上传中'],
  ['Living room AP', '客厅 AP'],
  ['Router', '路由器'],
  ['Mesh node or extender', 'Mesh 节点或扩展器'],
  ['Outdoor access point', '室外接入点'],
  ['Off', '关闭'],
  ['On. Saved for this computer, not in your surveys.', '已开启。仅保存在本机，不写入调查文件。'],
  ['Off: you turned it off here.', '已关闭：你在这里把它关掉了。'],
  ['mock (synthetic readings)', '模拟（合成读数）'],
  ['not available', '不可用'],
  ['the HarmonyOS WLAN API (wifiManager)', 'HarmonyOS 无线局域网接口（wifiManager）'],
  ['2d', '2 天'],
  // ---------- points table headers ----------
  ['Point', '测点'],
  ['Used', '启用'],
  ['Signal %', '信号 %'],
  ['Signal dBm', '信号 dBm'],
  ['Noise dBm', '噪声 dBm'],
  ['SNR dB', '信噪比 dB'],
  ['Download Mbps', '下载 Mbps'],
  ['Upload Mbps', '上传 Mbps'],
  ['UDP download Mbps', 'UDP 下载 Mbps'],
  ['UDP upload Mbps', 'UDP 上传 Mbps'],
  ['Security', '安全类型'],
  ['TX rate', '发送速率'],
  ['Wi-Fi standard', 'Wi-Fi 标准'],
  ['Width MHz', '带宽 MHz'],

  // ---------- point details and notes ----------
  ['Noise', '噪声'],
  ['Signal-to-noise', '信噪比'],
  ['not measured', '未测量'],
  ['Used in heat maps', '已用于热力图'],
  ['Ignored', '已忽略'],
  ['Measured', '测量时间'],
  ['Click where the access point is. Esc cancels.', '点击接入点所在位置。按 Esc 取消。'],
  ['No measurements yet. Take some on the Floor plan tab.', '还没有测量数据。请先在“平面图”页做几次测量。'],
  ['No points match the filter.', '没有符合筛选条件的测点。'],
  ['Speed columns appear once a point has a speed reading. None has one yet: check the speed setup in ',
    '测点有速率读数后才会出现速率列。目前还没有这样的测点：请检查测速设置，见'],
  ['This survey measures signal only, so there are no speed columns. To measure speed too, choose Signal and speed in ',
    '本次调查只测信号，因此没有速率列。如需同时测速，请在以下位置选择“信号与速率”：'],
  ['Speed maps appear once a point has a speed reading. None has one yet: check the speed setup in ',
    '测点有速率读数后才会出现速率热力图。目前还没有这样的测点：请检查测速设置，见'],
  ['This survey measures signal only. To add speed maps, choose Signal and speed in ',
    '本次调查只测信号。如需增加速率热力图，请在以下位置选择“信号与速率”：'],
  ['Signal legend in percent', '信号图例以百分比显示'],
  ['Signal legend in dBm', '信号图例以 dBm 显示'],
  ['Fixed', '固定'],
  ['{enabled} of {total} {unit} used{rendering}', '{total} {unit}中有 {enabled} 个已启用{rendering}'],
  [', rendering', '，正在渲染'],

  // ---------- speed settings ----------
  ['Scanned at each spot', '每个测点都扫描'],
  ['Not scanned', '不扫描'],
  ['Measured (UDP tests on)', '已测量（已开启 UDP 测试）'],
  ['Not measured', '未测量'],
  ['Connect the server with a cable. Over Wi-Fi it shares the air with this laptop, and the result is roughly halved.',
    '请用网线连接服务器。走 Wi-Fi 时它会和本机争用空口，结果大约减半。'],
  ['Speed test settings', '测速设置'],
  ['Extra iperf3 options for this test, separated by spaces, for example -P 4 for four parallel streams. The server, port and duration come from the settings above. See https://iperf.fr/iperf-doc.php for the options.',
    '本次测试的额外 iperf3 参数，用空格分隔，例如 -P 4 表示四条并行流。服务器、端口和时长取自上面的设置。参数说明见 https://iperf.fr/iperf-doc.php。'],
  ['The signal reading is from the one access point this computer is connected to. With this on, each spot also records every access point in range, on every band, so the Heat maps tab can show what each of them covers. Adds about 5 seconds per spot. Leave it off for a home with one router.',
    '信号读数来自本机所连接的这一个接入点。开启后，每个测点还会记录范围内所有接入点、所有频段的读数，热力图页就能显示每个接入点的覆盖范围。每个测点约多花 5 秒。只有一个路由器的家庭不必开启。'],
  ['-b 100M caps the fixed-rate (UDP) tests at 100 Mbps, which is safe on most networks. If your UDP results sit at exactly 100 Mbps, raise it (for example -b 500M).',
    '-b 100M 把定速（UDP）测试限制在 100 Mbps，对大多数网络都安全。如果 UDP 结果恰好停在 100 Mbps，就把它调高（例如 -b 500M）。'],
  ['The address of a second computer on your network that runs `iperf3 -s`, e.g. 192.168.1.10, 192.168.1.10:5201, nas.local or [fe80::1]:5201. The port defaults to 5201.',
    '网络中另一台运行 `iperf3 -s` 的电脑地址，例如 192.168.1.10、192.168.1.10:5201、nas.local 或 [fe80::1]:5201。端口默认为 5201。'],
  ['Each spot tests download and upload speed. A connection takes a second or two to reach full speed, so 5 seconds per test (the default) gives steady numbers; 3 is the least that does.',
    '每个测点测试下载和上传速率。连接需要一两秒才能达到满速，因此每次测试 5 秒（默认值）能得到稳定数值；最少也要 3 秒。'],
  ["Also send at a fixed rate (UDP) in both directions and record jitter and lost packets, which matter for calls and games. Doubles the time per spot; download and upload speed don't need it.",
    '同时按固定速率（UDP）双向发送，并记录抖动和丢包，这两项对通话和游戏很重要。每个测点耗时翻倍；仅测下载和上传速率则不需要。'],
  ['Extra options added to the iperf3 command of each test. The fixed-rate (UDP) tests are capped at 100 Mbps by ',
    '每次测试的 iperf3 命令会附加这些额外参数。定速（UDP）测试的上限为 100 Mbps，由'],
  ['A quote is not closed.', '引号未闭合。'],

  // ---------- settings descriptions ----------
  ['Optional. Name your access points by MAC address and the survey shows the name instead of the address.',
    '可选。按 MAC 地址为接入点命名，调查中就会显示名称而不是地址。'],
  ['A MAC address has 12 hex digits, e.g. 9E:05:D6:96:E8:30, or ends with *',
    'MAC 地址有 12 位十六进制数字，例如 9E:05:D6:96:E8:30，或以 * 结尾'],
  ['End a MAC address with * to match every address that starts with it.',
    'MAC 地址以 * 结尾可匹配所有以该前缀开头的地址。'],
  ['Anonymous counts of installs, app starts and measurements. Never network names, addresses or results.',
    '仅匿名统计安装、启动和测量次数，绝不包含网络名称、地址或结果。'],
  ['I build wifi-heatmapper on my own, and I only keep working on it if people actually use it. Anonymous counts of installs, app starts and measurements tell me that, and honestly keep me motivated. Nothing identifies you: no IP address is stored, and no network names or results are sent. You can turn it off any time.',
    'wifi-heatmapper 是我一个人开发的，只有确实有人在用，我才会继续做下去。匿名的安装、启动和测量次数能告诉我这一点，也确实让我更有动力。这些数据不会识别到你：不保存 IP 地址，也不发送网络名称或结果。你可以随时关闭。'],

  // ---------- measurement panel ----------
  ['Starting', '正在开始'],
  ['Measurement saved', '测量已保存'],
  ['Saved without speed', '已保存（无速率）'],
  ['Download / upload', '下载 / 上传'],
  ['Fixed rate (UDP)', '定速（UDP）'],
  ['Not measured (signal only)', '未测量（仅信号）'],

  // ---------- dialogs ----------
  ['Copy', '复制'],
  ['Copying…', '正在复制…'],
  ['Version', '版本'],
  ['Operating system', '操作系统'],
  ['Node', 'Node'],
  ['Data folder', '数据目录'],
  ['Measurements', '测量模式'],
  ['mock (synthetic)', '模拟（合成）'],
  ['real', '真实'],
  ['not installed', '未安装'],
  ['yes', '是'],
  ['no', '否'],
  ['and draws heat maps on your floor plan. Your surveys stay on this computer.',
    '并在你的平面图上绘制热力图。调查数据都保存在本机。'],
  ['HarmonyOS port of wifi-heatmapper {version}', 'wifi-heatmapper 的 HarmonyOS 版本 {version}'],
  ['Reports like yours are how we fix it.', '正是像你这样的反馈让我们得以改进。'],
  ['“Open GitHub issue” copies everything first: paste it where the issue says ',
    '“打开 GitHub 问题”会先复制全部内容：请粘贴到问题中提示的位置'],
  ['Your sudo password is never included.', '绝不会包含你的 sudo 密码。'],
  ['What will be shared', '将要共享的内容'],
  ['Could not collect the details: {error}', '无法收集详细信息：{error}'],
  ['Collecting details…', '正在收集详细信息…'],
  ['Copied', '已复制'],
  ['Copy diagnostics', '复制诊断信息'],

  // ---------- measurement: why it stopped ----------
  // These reach the panel's body through job.error, so they are translated
  // where they are produced (WifiScanner, Measurement, ServerAddress): a
  // template string cannot be a dictionary key, so the sentence carries a
  // {name} placeholder and the value goes in with fill().
  ['Wi-Fi is off or not connected to a network.', 'Wi-Fi 已关闭或未连接网络。'],
  ['The system refused to scan again so soon after the last scan. Measure this spot again in a few seconds.',
    '系统拒绝了这次扫描：距上次扫描太近。请过几秒再测量这个点。'],
  ['Wi-Fi Heatmapper needs the Location permission to read Wi-Fi networks. Allow it in Settings, then try again.',
    'Wi-Fi 热力图需要位置权限才能读取 Wi-Fi 网络。请在系统设置中允许，然后重试。'],
  ['iperf3 is not installed on this computer, so the speed test was skipped. Install iperf3, or switch to signal only in Settings.',
    '本机没有安装 iperf3，因此跳过了测速。请安装 iperf3，或在设置中改为仅信号。'],
  ['Measurement cancelled', '测量已取消'],
  ['There is no survey to measure.', '没有可测量的调查。'],
  ['The measurement did not finish in time.', '测量未能在规定时间内完成。'],
  ['The measurement returned no data.', '测量没有返回数据。'],
  ['The measurement failed.', '测量失败。'],
  ['The measurement could not be saved: {error}', '测量无法保存：{error}'],
  ['No Wi-Fi information returned.', '没有返回 Wi-Fi 信息。'],
  ['Cannot get wifi info: {message}', '无法获取 Wi-Fi 信息：{message}'],
  ['Wi-Fi connection changed during the measurement (different access point, band or channel). Stay in one place and try again.',
    '测量过程中 Wi-Fi 连接发生了变化（接入点、频段或信道不同）。请留在原地重试。'],
  ['The speed test failed ({error}). The signal reading was saved without speed.',
    '测速失败（{error}）。信号读数已保存，但没有速率数据。'],
  ['Invalid speed test server "{address}"', '测速服务器地址“{address}”无效'],
  ['The speed test duration must be at least 1 second. The speed test was skipped.',
    '测速时长至少为 1 秒。已跳过测速。'],
  ['No speed test server is set.', '未设置测速服务器。'],
  ['"{address}" is not a valid speed test server address. Use a host name or IP address, optionally followed by :port.',
    '“{address}”不是有效的测速服务器地址。请使用主机名或 IP 地址，可在后面加 :端口。'],
  ["Can't reach the speed test server at {address}. Check that iperf3 -s is running there and that no firewall blocks the port.",
    '无法连接到 {address} 的测速服务器。请确认那台机器上正在运行 iperf3 -s，且没有防火墙拦截该端口。'],
  ['The speed test was skipped. Set the server in Settings, or switch to signal only.',
    '已跳过测速。请在设置中填写服务器，或改为仅信号。'],
  ['The speed test was skipped.', '已跳过测速。'],
  ['The scan found networks, but the system hides their addresses.', '扫描到了网络，但系统隐藏了它们的地址。'],
  ['The scan found no networks.', '没有扫描到任何网络。'],
  ['The speed test was stopped.', '测速已停止。'],
  ['the speed test failed', '测速失败'],
  ['the native iperf3 client is not available', '内置的 iperf3 客户端不可用'],
  ['the speed test did not finish in time', '测速未在规定时间内完成'],
  ['No bits per second found in iperf results. This is fatal.', 'iperf 结果中没有速率数据。这是致命错误。'],

  // ---------- measurement: the steps it is on ----------
  ['Measurement beginning', '开始测量'],
  ['Measurement complete', '测量完成'],
  ['Measuring Wi-Fi', '正在读取 Wi-Fi'],
  ['Measuring Wi-Fi ({ssid})', '正在读取 Wi-Fi（{ssid}）'],
  ['Testing download speed', '正在测试下载速率'],
  ['Testing upload speed', '正在测试上传速率'],
  ['Testing download speed (UDP)', '正在测试下载速率（UDP）'],
  ['Testing upload speed (UDP)', '正在测试上传速率（UDP）'],
  ['Scanning access points', '正在扫描接入点'],
  ['Saving', '正在保存'],
  ['Skipped', '已跳过'],

  // ---------- toasts and file errors ----------
  ['Floor plan added: {name} is now the current floor plan.', '已添加平面图：{name} 现为当前平面图。'],
  ['Upload failed: {error}', '上传失败：{error}'],
  ['Floor plan deleted: {name}', '已删除平面图：{name}'],
  ['Settings copied: {labels} from {name}.', '已复制设置：{labels}，来自 {name}。'],
  ['Change not saved: {error}', '更改未保存：{error}'],
  ['Could not save the image: {error}', '无法保存图片：{error}'],
  ['the map has not finished rendering', '热力图尚未渲染完成'],
  ['Download PNG', '下载 PNG'],
  ['There is no survey for "{name}"', '“{name}”没有对应的调查'],
  ['"{name}" already exists. Choose a different file name.', '“{name}”已存在。请换一个文件名。'],
  ['{name} could not be read', '无法读取 {name}'],
  ['{name} is not valid JSON ({error})', '{name} 不是有效的 JSON（{error}）'],
  ['{name} does not contain a survey', '{name} 中没有调查数据'],
  ['The floor plan "{name}" could not be loaded. Pick another one at the top of the page.',
    '平面图“{name}”无法加载。请在页面顶部另选一个。'],

  // ---------- counts and small templates ----------
  ['{count} spots so far. A dozen or so, spread over the plan, make a good map.',
    '目前有 {count} 个测点。十几个测点、在平面图上分布开，就能得到不错的热力图。'],
  ['{count} access point in range', '{count} 个接入点在范围内'],
  ['{count} access points in range', '{count} 个接入点在范围内'],
  ['{percent}% signal, about {dbm} dBm', '{percent}% 信号，约 {dbm} dBm'],
  ['Not saved.', '未保存。'],

  // ---------- extra iperf3 options ----------
  ['has too many options', '参数太多'],
  ['has an option that is too long', '有参数过长'],
  ['has a line break in an option', '有参数包含换行'],
  ['sets {name} ({reason}), which the app sets itself', '设置了 {name}（{reason}），而这项由应用自己设置'],
  ['the server, from Settings', '服务器，取自设置'],
  ['the port, from the server address', '端口，取自服务器地址'],
  ['the test duration, from Settings', '测试时长，取自设置'],
  ['the JSON output the app reads', '应用读取的 JSON 输出'],
  ['download or upload, by test', '下载或上传，按测试决定'],
  ['TCP or UDP, by test', 'TCP 或 UDP，按测试决定'],
  ['server mode', '服务器模式'],
  ['This {problem}.', '这组参数{problem}。'],
]);
