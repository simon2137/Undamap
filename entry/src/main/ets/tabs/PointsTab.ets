/**
 * PointsTab.ets - the Points tab: every measurement of the survey as a
 * table, with the bulk actions, the column picker, the empty states and the
 * pagination of the web app (src/components/PointsTable.tsx).
 *
 * The table scrolls horizontally inside its own box; the page does not. Each
 * row is one survey point, keyed by its id, so a selection can span pages.
 *
 * The copy of every visible string is the web app's, verbatim (ui.md §3).
 */
import { common } from '@kit.AbilityKit';
import { getLogger } from '../common/Log';
import {
  FONT_FAMILY,
  RADIUS_MD,
  RADIUS_SM,
  apChipBackground,
  apChipBorder,
  apChipForeground,
  withAlpha,
} from '../common/Theme';
import { POINT_LABEL_MAX } from '../model/Defaults';
import {
  CHECK,
  CHEVRON_DOWN,
  CHEVRON_UP,
  CHEVRONS_UP_DOWN,
  COLUMNS_3,
  DOWNLOAD,
  PENCIL,
  TRASH_2,
} from '../common/Icons';
import {
  apHues,
  apKeyFor,
  apNameFor,
  formatDateTime,
  formatMacAddress,
  pointName,
  rssiToPercentage,
  snrOf,
  validNoise,
} from '../model/Format';
import { cleanPointLabel } from '../model/Schema';
import { hasSpeedData } from '../model/ServerAddress';
import {
  ApMapping,
  Gradient,
  IperfTestProperty,
  SurveyDocument,
  SurveyPoint,
  SurveyPointPatch,
} from '../model/Types';
import { AppStore } from '../store/AppStore';
import {
  AppButton,
  AppCheckbox,
  AppIcon,
  AppInput,
  AppSwitch,
  CheckboxRow,
  HOVER_TIPS,
  TEXT_LG,
  TEXT_SM,
  TEXT_XS,
  isDark,
  palette,
} from '../components/Ui';
import { exportSurveyCsv, exportSurveyJson } from './ExportActions';
import { ConfirmDialog } from '../components/ConfirmDialog';
import { fill, t } from '../common/I18n';

const logger = getLogger('points-tab');

/** Rows per page: fixed, there is no page-size selector (ui.md §3.8). */
const PAGE_SIZE: number = 25;


/** Left or right, the only two alignments the columns use. */
type PointsAlign = 'left' | 'right';

/** One column of the table, the web app's ColumnDef without the engine. */
interface PointsColumn {
  id: string;
  /** header text, verbatim */
  header: string;
  align: PointsAlign;
  /** fixed width in vp: the table is laid out by hand, like a <table> */
  width: number;
  /** one of the four Mbps columns, dropped when no point has speed data */
  speed: boolean;
}

/** One row: upstream's Row type, formatted at render time. */
interface PointsRowData {
  id: string;
  /** the name, or the id when the point has none: what Name shows and sorts by */
  label: string;
  /** the raw label, "" when the point has none */
  labelRaw: string;
  x: number;
  y: number;
  ssid: string;
  bssid: string;
  accessPoint: string;
  rssi: number;
  noise: number | null;
  snr: number | null;
  signalQuality: number;
  channel: number;
  security: string;
  txRate: number;
  phyMode: string;
  channelWidth: number;
  band: string;
  /** null: that speed test did not run (0 is a measured 0 Mbps) */
  tcpDownloadMbps: number | null;
  tcpUploadMbps: number | null;
  udpDownloadMbps: number | null;
  udpUploadMbps: number | null;
  timestamp: number;
  isEnabled: boolean;
  /** the access point chip's hue (apHues), 220 when unknown */
  apHue: number;
}

/* ---------- colours ---------- */

interface Rgba {
  r: number;
  g: number;
  b: number;
  a: number;
}

interface GradientStop {
  value: number;
  color: string;
}

function hexByte(value: number): string {
  const n: number = Math.round(Math.max(0, Math.min(255, value)));
  const hex: string = n.toString(16).toUpperCase();
  return hex.length === 1 ? `0${hex}` : hex;
}

/** "rgba(255, 0, 0, 0.6)" -> { r, g, b, a }; black for anything else. */
function rgbaStringToObject(text: string): Rgba {
  const match = text.match(/rgba?\((\d+),\s*(\d+),\s*(\d+),?\s*([\d.]*)\)/);
  if (match === null) {
    const black: Rgba = { r: 0, g: 0, b: 0, a: 1 };
    return black;
  }
  const alphaText: string = match[4];
  const color: Rgba = {
    r: parseInt(match[1], 10),
    g: parseInt(match[2], 10),
    b: parseInt(match[3], 10),
    a: alphaText === '' ? 1 : parseFloat(alphaText),
  };
  return color;
}

function interpolateColor(first: Rgba, second: Rgba, factor: number): Rgba {
  const mixed: Rgba = {
    r: Math.round(first.r + (second.r - first.r) * factor),
    g: Math.round(first.g + (second.g - first.g) * factor),
    b: Math.round(first.b + (second.b - first.b) * factor),
    a: first.a + (second.a - first.a) * factor,
  };
  return mixed;
}

/** The gradient's colour at 0..1 (utils-gradient.ts getColorAt). */
function gradientColorAt(value: number, gradient: Gradient): Rgba {
  const stops: GradientStop[] = [];
  for (const key of Object.keys(gradient)) {
    const stopValue: number = Number(key);
    if (Number.isFinite(stopValue)) {
      const stop: GradientStop = { value: stopValue, color: gradient[key] };
      stops.push(stop);
    }
  }
  if (stops.length === 0) {
    const black: Rgba = { r: 0, g: 0, b: 0, a: 1 };
    return black;
  }
  // largest first, like getColorAt
  stops.sort((a: GradientStop, b: GradientStop): number => b.value - a.value);
  const clamped: number = Math.min(1, Math.max(0, value));
  let result: Rgba = rgbaStringToObject(stops[stops.length - 1].color);
  for (let i = 0; i < stops.length - 1; i++) {
    const upper: number = stops[i].value;
    const lower: number = stops[i + 1].value;
    if (clamped >= lower && clamped <= upper) {
      const factor: number = (upper - clamped) / (upper - lower);
      result = interpolateColor(
        rgbaStringToObject(stops[i].color),
        rgbaStringToObject(stops[i + 1].color),
        factor,
      );
      break;
    }
  }
  return result;
}

/** The 10x10 swatch of the Signal % cell: the gradient colour, opaque. */
function signalColorString(percent: number, gradient: Gradient): string {
  const color: Rgba = gradientColorAt(percent / 100, gradient);
  return `#${hexByte(color.r)}${hexByte(color.g)}${hexByte(color.b)}`;
}

/* ---------- cell formatting (ui.md §3.4) ---------- */

/** A speed test in Mbps, or null when the test did not run. */
function mbpsValue(test: IperfTestProperty | null): number | null {
  if (test === null) {
    return null;
  }
  return Math.round((test.bitsPerSecond / 1000000) * 100) / 100;
}

/** "—" when the test did not run, else two decimals ("0.00" is a result). */
function mbpsText(value: number | null): string {
  return value === null ? '—' : value.toFixed(2);
}

/** Channel, TX rate and width: 0 means "not reported", so 0 prints "—". */
function knownText(value: number): string {
  return value ? String(value) : '—';
}

function makeColumn(id: string, header: string, align: PointsAlign, width: number, speed: boolean): PointsColumn {
  const column: PointsColumn = { id: id, header: header, align: align, width: width, speed: speed };
  return column;
}

/** The column list, in the order ui.md §3.3 lists it. */
function allColumns(): PointsColumn[] {
  const columns: PointsColumn[] = [
    makeColumn('select', '', 'left', 52, false),
    makeColumn('id', 'Point', 'left', 100, false),
    makeColumn('label', 'Name', 'left', 170, false),
    makeColumn('enabled', 'Used', 'right', 80, false),
    makeColumn('signalQuality', 'Signal %', 'right', 104, false),
    makeColumn('rssi', 'Signal dBm', 'right', 104, false),
    makeColumn('noise', 'Noise dBm', 'right', 104, false),
    makeColumn('snr', 'SNR dB', 'right', 96, false),
    makeColumn('band', 'Band', 'right', 84, false),
    makeColumn('channel', 'Channel', 'right', 92, false),
    makeColumn('accessPoint', 'Access point', 'left', 168, false),
    makeColumn('ssid', 'Network', 'left', 168, false),
    makeColumn('tcpDownloadMbps', 'Download Mbps', 'right', 140, true),
    makeColumn('tcpUploadMbps', 'Upload Mbps', 'right', 124, true),
    makeColumn('udpDownloadMbps', 'UDP download Mbps', 'right', 164, true),
    makeColumn('udpUploadMbps', 'UDP upload Mbps', 'right', 148, true),
    makeColumn('security', 'Security', 'left', 104, false),
    makeColumn('txRate', 'TX rate', 'right', 96, false),
    makeColumn('phyMode', 'Wi-Fi standard', 'right', 136, false),
    makeColumn('channelWidth', 'Width MHz', 'right', 104, false),
    makeColumn('x', 'X', 'right', 80, false),
    makeColumn('y', 'Y', 'right', 80, false),
    makeColumn('timestamp', 'Measured', 'right', 184, false),
  ];
  return columns;
}

/** Columns the table starts with hidden (PointsTable.tsx:154-171). */
function defaultHiddenColumns(): string[] {
  const hidden: string[] = [
    'id',
    'rssi',
    'noise',
    'snr',
    'ssid',
    'security',
    'txRate',
    'phyMode',
    'channelWidth',
    'channel',
    'x',
    'y',
    'udpDownloadMbps',
    'udpUploadMbps',
  ];
  return hidden;
}

/** Everything the global filter searches, lower-cased (booleans excluded). */
function searchTextOf(row: PointsRowData): string {
  const parts: string[] = [];
  parts.push(row.id);
  parts.push(row.label);
  parts.push(String(row.x));
  parts.push(String(row.y));
  parts.push(row.ssid);
  parts.push(row.bssid);
  parts.push(row.accessPoint);
  parts.push(String(row.rssi));
  if (row.noise !== null) {
    parts.push(String(row.noise));
  }
  if (row.snr !== null) {
    parts.push(String(row.snr));
  }
  parts.push(String(row.signalQuality));
  parts.push(String(row.channel));
  parts.push(row.security);
  parts.push(String(row.txRate));
  parts.push(row.phyMode);
  parts.push(String(row.channelWidth));
  parts.push(row.band);
  if (row.tcpDownloadMbps !== null) {
    parts.push(String(row.tcpDownloadMbps));
  }
  if (row.tcpUploadMbps !== null) {
    parts.push(String(row.tcpUploadMbps));
  }
  if (row.udpDownloadMbps !== null) {
    parts.push(String(row.udpDownloadMbps));
  }
  if (row.udpUploadMbps !== null) {
    parts.push(String(row.udpUploadMbps));
  }
  parts.push(String(row.timestamp));
  return parts.join('\n').toLowerCase();
}

/** The numeric sort value of a column, or null for the text columns. */
function rowNumber(row: PointsRowData, key: string): number | null {
  switch (key) {
    case 'enabled':
      return row.isEnabled ? 1 : 0;
    case 'signalQuality':
      return row.signalQuality;
    case 'rssi':
      return row.rssi;
    case 'noise':
      return row.noise;
    case 'snr':
      return row.snr;
    case 'channel':
      return row.channel;
    case 'txRate':
      return row.txRate;
    case 'channelWidth':
      return row.channelWidth;
    case 'x':
      return row.x;
    case 'y':
      return row.y;
    case 'timestamp':
      return row.timestamp;
    case 'tcpDownloadMbps':
      return row.tcpDownloadMbps;
    case 'tcpUploadMbps':
      return row.tcpUploadMbps;
    case 'udpDownloadMbps':
      return row.udpDownloadMbps;
    case 'udpUploadMbps':
      return row.udpUploadMbps;
    default:
      return null;
  }
}

/** The text sort value of a column, "" for the numeric columns. */
function rowText(row: PointsRowData, key: string): string {
  switch (key) {
    case 'id':
      return row.id;
    case 'label':
      return row.label;
    case 'band':
      return row.band;
    case 'accessPoint':
      return row.accessPoint;
    case 'ssid':
      return row.ssid;
    case 'security':
      return row.security;
    case 'phyMode':
      return row.phyMode;
    default:
      return '';
  }
}

/** A column's values for two rows: numbers numerically, text alphabetically. */
function compareRows(first: PointsRowData, second: PointsRowData, key: string): number {
  const firstNumber: number | null = rowNumber(first, key);
  const secondNumber: number | null = rowNumber(second, key);
  if (firstNumber !== null || secondNumber !== null) {
    // a missing reading (—) sorts before the numbers that exist
    const a: number = firstNumber !== null ? firstNumber : Number.NEGATIVE_INFINITY;
    const b: number = secondNumber !== null ? secondNumber : Number.NEGATIVE_INFINITY;
    if (a === b) {
      return 0;
    }
    return a < b ? -1 : 1;
  }
  const firstText: string = rowText(first, key).toLowerCase();
  const secondText: string = rowText(second, key).toLowerCase();
  if (firstText === secondText) {
    return 0;
  }
  return firstText < secondText ? -1 : 1;
}

@Component
export struct PointsTab {
  /** 0 light, 1 dark: a changed value re-renders the palette */
  @Prop theme: number = 0;

  /** bumped by AppStore.bump() after every change to the survey */
  @StorageLink('rev') rev: number = 0;

  @State private filter: string = '';
  @State private pageIndex: number = 0;
  @State private sortKey: string = '';
  @State private sortAsc: boolean = true;
  /** selected point ids: a selection may span pages, like the web table */
  @State private selected: string[] = [];
  @State private hiddenColumns: string[] = defaultHiddenColumns();
  @State private editingId: string = '';
  @State private editingDraft: string = '';
  @State private hoveredId: string = '';
  @State private showColumns: boolean = false;
  /** the card's inner width, measured so the table can fill it */
  @State private tableViewport: number = 0;

  private tableScroller: Scroller = new Scroller();
  /** the "Delete N points?" confirmation is open */
  @State private deleteOpen: boolean = false;
  /** how many points the open confirmation is about */
  @State private deleteCount: number = 0;
  /** rows are recomputed only when the survey changed */
  private rowsRev: number = -1;
  private rowsCache: PointsRowData[] = [];
  private buildCount: number = 0;

  /* ---------- data ---------- */

  private points(): SurveyPoint[] {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      return [];
    }
    return doc.surveyPoints;
  }

  private apMapping(): ApMapping[] {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      return [];
    }
    return doc.apMapping;
  }

  private gradient(): Gradient {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      const empty: Gradient = {};
      return empty;
    }
    return doc.gradient;
  }

  private measureSpeed(): boolean {
    const doc: SurveyDocument | null = AppStore.doc;
    return doc !== null ? doc.measureSpeed : false;
  }

  /** Speed columns exist only when at least one point has a speed reading. */
  private hasSpeed(): boolean {
    for (const point of this.points()) {
      if (hasSpeedData(point)) {
        return true;
      }
    }
    return false;
  }

  private buildRows(): PointsRowData[] {
    const points: SurveyPoint[] = this.points();
    const mapping: ApMapping[] = this.apMapping();
    const bssids: (string | undefined)[] = [];
    for (const point of points) {
      bssids.push(point.wifiData.bssid);
    }
    const hues: Map<string, number> = apHues(bssids, mapping);
    const rows: PointsRowData[] = [];
    for (const point of points) {
      const wifi = point.wifiData;
      const apName: string | undefined = apNameFor(wifi.bssid, mapping);
      const hue: number | undefined = hues.get(apKeyFor(wifi.bssid, mapping));
      const row: PointsRowData = {
        id: point.id,
        label: point.label !== undefined && point.label !== '' ? point.label : point.id,
        labelRaw: point.label !== undefined ? point.label : '',
        x: point.x,
        y: point.y,
        ssid: wifi.ssid,
        bssid: wifi.bssid,
        accessPoint: apName !== undefined ? apName : '',
        rssi: wifi.rssi,
        noise: validNoise(wifi.noise),
        snr: snrOf(wifi),
        signalQuality: wifi.signalStrength ? wifi.signalStrength : rssiToPercentage(wifi.rssi),
        channel: wifi.channel,
        security: wifi.security,
        txRate: wifi.txRate,
        phyMode: wifi.phyMode,
        channelWidth: wifi.channelWidth,
        band: wifi.band ? `${wifi.band} GHz` : '',
        tcpDownloadMbps: mbpsValue(point.iperfData.tcpDownload),
        tcpUploadMbps: mbpsValue(point.iperfData.tcpUpload),
        udpDownloadMbps: mbpsValue(point.iperfData.udpDownload),
        udpUploadMbps: mbpsValue(point.iperfData.udpUpload),
        timestamp: point.timestamp,
        isEnabled: point.isEnabled,
        apHue: hue !== undefined ? hue : 220,
      };
      rows.push(row);
    }
    return rows;
  }

  private rows(): PointsRowData[] {
    if (this.rowsRev !== this.rev) {
      this.rowsCache = this.buildRows();
      this.rowsRev = this.rev;
    }
    return this.rowsCache;
  }

  /** The columns that exist right now: speed columns drop out without data. */
  private columns(): PointsColumn[] {
    const all: PointsColumn[] = allColumns();
    const speed: boolean = this.hasSpeed();
    const columns: PointsColumn[] = [];
    for (const column of all) {
      if (column.speed && !speed) {
        continue;
      }
      columns.push(column);
    }
    return columns;
  }

  /** What the table shows: the visible columns, left to right. */
  private visibleColumns(): PointsColumn[] {
    const columns: PointsColumn[] = [];
    for (const column of this.columns()) {
      if (this.hiddenColumns.indexOf(column.id) === -1) {
        columns.push(column);
      }
    }
    return columns;
  }

  /** What the Columns menu lists: every column except the checkbox column. */
  private menuColumns(): PointsColumn[] {
    const columns: PointsColumn[] = [];
    for (const column of this.columns()) {
      if (column.id !== 'select') {
        columns.push(column);
      }
    }
    return columns;
  }

  /** The natural width of the table: the sum of the columns' own widths. */
  private naturalWidth(): number {
    let width: number = 0;
    for (const column of this.visibleColumns()) {
      width += column.width;
    }
    return width > 0 ? width : 1;
  }

  /**
   * How much to stretch each column so the table fills its card.
   *
   * The web table is `<table class="w-full">` with `table-layout: auto`: when
   * the columns' own widths do not add up to the container, the browser hands
   * the surplus out across them. The hand-rolled table here summed fixed vp
   * widths instead, so with the default columns inside a wider card the
   * content sat in the middle and left a blank strip on each side. 1 when the
   * columns already overflow, which keeps the horizontal scroll.
   */
  private stretch(): number {
    if (this.tableViewport <= 0) {
      return 1;
    }
    const natural: number = this.naturalWidth();
    return natural < this.tableViewport ? this.tableViewport / natural : 1;
  }

  /** A column's width on screen, after the stretch above. */
  private cellWidth(column: PointsColumn): number {
    return column.width * this.stretch();
  }

  private tableWidth(): number {
    return this.naturalWidth() * this.stretch();
  }

  private filteredRows(): PointsRowData[] {
    const rows: PointsRowData[] = this.rows();
    const query: string = this.filter.toLowerCase();
    if (query === '') {
      return rows;
    }
    const out: PointsRowData[] = [];
    for (const row of rows) {
      if (searchTextOf(row).indexOf(query) !== -1) {
        out.push(row);
      }
    }
    return out;
  }

  private sortedRows(): PointsRowData[] {
    const rows: PointsRowData[] = this.filteredRows();
    if (this.sortKey === '') {
      return rows;
    }
    const key: string = this.sortKey;
    const ascending: boolean = this.sortAsc;
    const sorted: PointsRowData[] = rows.slice();
    sorted.sort((first: PointsRowData, second: PointsRowData): number => {
      const order: number = compareRows(first, second, key);
      return ascending ? order : -order;
    });
    return sorted;
  }

  private pageCount(): number {
    const count: number = this.sortedRows().length;
    return Math.ceil(count / PAGE_SIZE);
  }

  /** The page shown, clamped: filtering can remove the page you are on. */
  private currentPage(): number {
    const count: number = this.pageCount();
    if (count <= 0) {
      return 0;
    }
    if (this.pageIndex < 0) {
      return 0;
    }
    return this.pageIndex >= count ? count - 1 : this.pageIndex;
  }

  private pageRows(): PointsRowData[] {
    const rows: PointsRowData[] = this.sortedRows();
    const start: number = this.currentPage() * PAGE_SIZE;
    return rows.slice(start, start + PAGE_SIZE);
  }

  /* ---------- selection ---------- */

  private isSelected(id: string): boolean {
    return this.selected.indexOf(id) !== -1;
  }

  private setSelected(id: string, selected: boolean): void {
    if (selected) {
      if (this.isSelected(id)) {
        return;
      }
      const next: string[] = this.selected.slice();
      next.push(id);
      this.selected = next;
      return;
    }
    const next: string[] = [];
    for (const current of this.selected) {
      if (current !== id) {
        next.push(current);
      }
    }
    this.selected = next;
  }

  private allPageSelected(): boolean {
    const rows: PointsRowData[] = this.pageRows();
    if (rows.length === 0) {
      return false;
    }
    for (const row of rows) {
      if (!this.isSelected(row.id)) {
        return false;
      }
    }
    return true;
  }

  private somePageSelected(): boolean {
    const rows: PointsRowData[] = this.pageRows();
    for (const row of rows) {
      if (this.isSelected(row.id)) {
        return true;
      }
    }
    return false;
  }

  /** The header checkbox: all rows of this page, not of the whole survey. */
  private togglePageSelection(): void {
    const rows: PointsRowData[] = this.pageRows();
    if (this.allPageSelected()) {
      const next: string[] = [];
      for (const id of this.selected) {
        let onPage: boolean = false;
        for (const row of rows) {
          if (row.id === id) {
            onPage = true;
          }
        }
        if (!onPage) {
          next.push(id);
        }
      }
      this.selected = next;
      return;
    }
    const next: string[] = this.selected.slice();
    for (const row of rows) {
      if (next.indexOf(row.id) === -1) {
        next.push(row.id);
      }
    }
    this.selected = next;
  }

  private setSelectedEnabled(enabled: boolean): void {
    const ids: string[] = this.selected.slice();
    if (ids.length === 0) {
      return;
    }
    AppStore.setPointsEnabled(ids, enabled);
  }

  private openDeleteDialog(): void {
    const count: number = this.selected.length;
    if (count === 0) {
      return;
    }
    this.deleteCount = count;
    this.deleteOpen = true;
  }

  private deleteSelected(): void {
    const ids: string[] = this.selected.slice();
    if (ids.length === 0) {
      return;
    }
    AppStore.deletePoints(ids);
    this.selected = [];
  }

  /* ---------- columns, sorting, paging ---------- */

  private setColumnVisible(id: string, visible: boolean): void {
    const next: string[] = [];
    for (const hidden of this.hiddenColumns) {
      if (hidden !== id) {
        next.push(hidden);
      }
    }
    if (!visible) {
      next.push(id);
    }
    this.hiddenColumns = next;
  }

  /** asc, then desc, then unsorted again (TanStack's default cycle). */
  private toggleSort(id: string): void {
    if (this.sortKey !== id) {
      this.sortKey = id;
      this.sortAsc = true;
    } else if (this.sortAsc) {
      this.sortAsc = false;
    } else {
      this.sortKey = '';
      this.sortAsc = true;
    }
    this.pageIndex = 0;
  }

  /* ---------- renaming ---------- */

  private startLabelEdit(row: PointsRowData): void {
    this.editingId = row.id;
    this.editingDraft = row.labelRaw;
  }

  /** Enter or leaving the field saves; "" removes the name. */
  private saveLabel(row: PointsRowData): void {
    if (this.editingId !== row.id) {
      return;
    }
    this.editingId = '';
    const cleaned: string | undefined = cleanPointLabel(this.editingDraft);
    const next: string = cleaned !== undefined ? cleaned : '';
    if (next !== row.labelRaw) {
      const patch: SurveyPointPatch = { label: next };
      AppStore.updatePoint(row.id, patch);
    }
  }

  private cancelLabel(): void {
    this.editingId = '';
    this.editingDraft = '';
  }

  /* ---------- exports ---------- */

  private exportCsv(): void {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      return;
    }
    const context = getContext(this) as common.UIAbilityContext;
    exportSurveyCsv(context, doc.floorplanImageName, doc.surveyPoints, doc.apMapping)
      .catch((error: Error) => {
        logger.warn(`The CSV export failed: ${error.message}`);
      });
  }

  private exportJson(): void {
    const context = getContext(this) as common.UIAbilityContext;
    exportSurveyJson(context).catch((error: Error) => {
      logger.warn(`The JSON export failed: ${error.message}`);
    });
  }

  /* ---------- render ---------- */

  private rowColor(row: PointsRowData): string {
    return row.isEnabled ? palette().foreground : palette().mutedForeground;
  }

  private rowBackground(row: PointsRowData): string {
    if (this.isSelected(row.id)) {
      return palette().muted;
    }
    if (this.hoveredId === row.id) {
      return withAlpha(palette().muted, 0.5);
    }
    return '#00000000';
  }

  private cellText(id: string, row: PointsRowData): string {
    switch (id) {
      case 'id':
        return row.id;
      case 'ssid':
        return row.ssid;
      case 'rssi':
        return String(row.rssi);
      case 'noise':
        return row.noise === null ? '—' : String(row.noise);
      case 'snr':
        return row.snr === null ? '—' : String(row.snr);
      case 'band':
        return row.band;
      case 'channel':
        return knownText(row.channel);
      case 'security':
        return row.security;
      case 'txRate':
        return knownText(row.txRate);
      case 'phyMode':
        return row.phyMode;
      case 'channelWidth':
        return knownText(row.channelWidth);
      case 'x':
        return String(row.x);
      case 'y':
        return String(row.y);
      case 'tcpDownloadMbps':
        return mbpsText(row.tcpDownloadMbps);
      case 'tcpUploadMbps':
        return mbpsText(row.tcpUploadMbps);
      case 'udpDownloadMbps':
        return mbpsText(row.udpDownloadMbps);
      case 'udpUploadMbps':
        return mbpsText(row.udpUploadMbps);
      default:
        return '';
    }
  }

  private speedNoteText(): string {
    return this.measureSpeed()
      ? t('Speed columns appear once a point has a speed reading. None has one yet: check the speed setup in ')
      : t('This survey measures signal only, so there are no speed columns. To measure speed too, choose Signal and speed in ');
  }

  build() {
    // The confirmation is a plain component in the tab's own Stack, the way
    // HeatmapsTab shows its modals. A CustomDialogController here kept its
    // window on screen after Delete (the table re-render raced the close), so
    // only a tap on the mask dismissed it.
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 16 }) {
        this.headerBlock()
        if (this.rev >= 0) {
          Text('')
            .width(1)
            .height(1)
            .opacity(0)
        }
        this.toolbarBuilder()
        this.tableBlock()
        this.speedNote()
        this.paginationBar()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      ConfirmDialog({
        visible: this.deleteOpen,
        title: fill(t('Delete {count} point(s)?'), { 'count': String(this.deleteCount) }),
        body: t('They are removed from this survey. This cannot be undone.'),
        confirmLabel: t('Delete'),
        destructive: true,
        onConfirm: () => {
          this.deleteOpen = false;
          this.deleteSelected();
        },
        onCancel: () => {
          this.deleteOpen = false;
        },
      })
    }
    .width('100%')
  }

  /* ---------- header ---------- */

  @Builder
  headerBlock() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(t('Survey points'))
          .fontSize(TEXT_LG)
          .fontWeight(600)
          .fontColor(palette().foreground)
        Text(t('Every measurement in this survey. Switch a point off to leave it out of the heat maps, or delete the ones that went wrong.'))
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 8 }) {
        AppButton({
          label: t('Export CSV'),
          variant: 'outline',
          small: true,
          iconPath: DOWNLOAD,
          iconSize: 14,
          disabled: this.points().length === 0,
          onTap: () => {
            this.exportCsv();
          },
        })
        AppButton({
          label: t('Export JSON'),
          variant: 'outline',
          small: true,
          iconPath: DOWNLOAD,
          iconSize: 14,
          disabled: AppStore.surveyName === '',
          onTap: () => {
            this.exportJson();
          },
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }

  /* ---------- toolbar ---------- */

  @Builder
  toolbarBuilder() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row() {
          AppInput({
            placeholder: t('Filter points'),
            onChanged: (value: string) => {
              this.filter = value;
              this.pageIndex = 0;
            },
          })
        }
        .accessibilityText(t('Filter points'))
        .layoutWeight(1)
        .constraintSize({ maxWidth: 320 })
        this.columnsButton()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.selected.length > 0) {
        Row() {
          this.selectionBar()
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  columnsButton() {
    Row({ space: 6 }) {
      AppIcon({ path: COLUMNS_3, iconSize: 14, color: palette().foreground })
      Text(t('Columns'))
        .fontSize(TEXT_XS)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().foreground)
    }
    .height(32)
    .padding({ left: 12, right: 12 })
    .borderRadius(RADIUS_MD)
    .backgroundColor(palette().surface)
    .borderWidth(1)
    .borderColor(palette().input)
    .onClick(() => {
      this.showColumns = true;
    })
    .bindPopup(this.showColumns, {
      builder: () => {
        this.columnsMenu()
      },
      placement: Placement.Bottom,
      onStateChange: (event) => {
        if (!event.isVisible) {
          this.showColumns = false;
        }
      },
      popupColor: palette().popover,
      // The default COMPONENT_ULTRA_THICK blur washes the popover colour out
      // to a light grey, so dark-theme text ended up white on near-white.
      backgroundBlurStyle: BlurStyle.NONE,
      radius: RADIUS_MD,
    })
  }

  @Builder
  columnsMenu() {
    Scroll() {
      Column({ space: 2 }) {
        ForEach(this.menuColumns(), (column: PointsColumn) => {
          CheckboxRow({
            // the same word the header row shows, not the column's raw id
            label: t(column.header),
            checked: this.hiddenColumns.indexOf(column.id) === -1,
            onToggle: (visible: boolean) => {
              this.setColumnVisible(column.id, visible);
            },
          })
        }, (column: PointsColumn) => `${column.id}:${this.hiddenColumns.indexOf(column.id) === -1}`)
      }
      .width('100%')
      .padding(8)
      .alignItems(HorizontalAlign.Start)
    }
    .width(220)
    .constraintSize({ maxHeight: 360 })
    .scrollBar(BarState.Auto)
  }

  @Builder
  selectionBar() {
    Row({ space: 4 }) {
      Text(fill(t('{count} selected'), { 'count': String(this.selected.length) }))
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .fontFeature('"tnum" 1')
      AppButton({
        label: t('Use'),
        variant: 'ghost',
        small: true,
        onTap: () => {
          this.setSelectedEnabled(true);
        },
      })
      AppButton({
        label: t('Ignore'),
        variant: 'ghost',
        small: true,
        onTap: () => {
          this.setSelectedEnabled(false);
        },
      })
      Row({ space: 6 }) {
        AppIcon({ path: TRASH_2, iconSize: 14, color: palette().destructive })
        Text(t('Delete'))
          .fontSize(TEXT_XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().destructive)
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(RADIUS_MD)
      .onClick(() => {
        this.openDeleteDialog();
      })
      AppButton({
        label: t('Clear'),
        variant: 'ghost',
        small: true,
        onTap: () => {
          this.selected = [];
        },
      })
    }
    .padding({ left: 12, right: 4, top: 4, bottom: 4 })
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(palette().border)
    .backgroundColor(withAlpha(palette().brandSoft, 0.6))
    .alignItems(VerticalAlign.Center)
  }

  /* ---------- table ---------- */

  @Builder
  tableBlock() {
    Scroll(this.tableScroller) {
      Column() {
        this.headerRow()
        if (this.pageRows().length === 0) {
          this.emptyRow()
        } else {
          ForEach(this.pageRows(), (row: PointsRowData) => {
            this.bodyRow(row)
          }, (row: PointsRowData) => `${row.id}:${this.rev}`)
        }
      }
      .width(this.tableWidth())
      .alignItems(HorizontalAlign.Start)
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Auto)
    .width('100%')
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(palette().border)
    .backgroundColor(palette().surface)
    .clip(true)
    // The web table is w-full, so it stretches to whatever the card gives it;
    // measuring the card here lets the columns do the same (see stretch()).
    // Area.width is already in vp, the same unit as the column widths.
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const inner: number = Number(newArea.width) - 2;
      if (inner > 0 && Math.abs(inner - this.tableViewport) > 0.5) {
        this.tableViewport = inner;
      }
    })
  }

  @Builder
  headerRow() {
    Row() {
      ForEach(this.visibleColumns(), (column: PointsColumn) => {
        this.headerCell(column)
      }, (column: PointsColumn) => column.id)
    }
    .width(this.tableWidth())
    .height(40)
    .backgroundColor(palette().surface)
    .border({ width: { bottom: 1 }, color: palette().border })
  }

  @Builder
  headerCell(column: PointsColumn) {
    Row() {
      if (column.id === 'select') {
        this.selectAllCell()
      } else {
        Row({ space: 4 }) {
          if (column.align === 'right') {
            this.sortIcon(column)
          }
          Text(t(column.header))
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
            .maxLines(1)
          if (column.align === 'left') {
            this.sortIcon(column)
          }
        }
        .onClick(() => {
          this.toggleSort(column.id);
        })
      }
    }
    .width(this.cellWidth(column))
    .height(40)
    .padding({ left: 16, right: 16 })
    .justifyContent(column.align === 'left' ? FlexAlign.Start : FlexAlign.End)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  sortIcon(column: PointsColumn) {
    if (this.sortKey !== column.id) {
      AppIcon({ path: CHEVRONS_UP_DOWN, iconSize: 14, color: withAlpha(palette().mutedForeground, 0.4) })
    } else if (this.sortAsc) {
      AppIcon({ path: CHEVRON_UP, iconSize: 14, color: palette().mutedForeground })
    } else {
      AppIcon({ path: CHEVRON_DOWN, iconSize: 14, color: palette().mutedForeground })
    }
  }

  @Builder
  selectAllCell() {
    Row() {
      Row() {
        if (this.allPageSelected()) {
          AppIcon({ path: CHECK, iconSize: 12, color: palette().brandForeground })
        } else if (this.somePageSelected()) {
          Row()
            .width(8)
            .height(2)
            .borderRadius(1)
            .backgroundColor(palette().brandForeground)
        }
      }
      .width(16)
      .height(16)
      .borderRadius(RADIUS_SM)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.allPageSelected() || this.somePageSelected() ? palette().brand : palette().surface)
      .borderWidth(1)
      .borderColor(this.allPageSelected() || this.somePageSelected() ? palette().brand : palette().input)
      .onClick(() => {
        this.togglePageSelection();
      })
    }
    .accessibilityText(t('Select all rows on this page'))
  }

  @Builder
  bodyRow(row: PointsRowData) {
    Row() {
      ForEach(this.visibleColumns(), (column: PointsColumn) => {
        this.bodyCell(column, row)
      }, (column: PointsColumn) => column.id)
    }
    .width(this.tableWidth())
    .height(36)
    .backgroundColor(this.rowBackground(row))
    .border({ width: { bottom: 1 }, color: palette().border })
    .onHover((isHover: boolean) => {
      if (isHover) {
        this.hoveredId = row.id;
      } else if (this.hoveredId === row.id) {
        this.hoveredId = '';
      }
    })
  }

  @Builder
  bodyCell(column: PointsColumn, row: PointsRowData) {
    Row() {
      if (column.id === 'select') {
        Row() {
          AppCheckbox({
            checked: this.isSelected(row.id),
            onToggle: (checked: boolean) => {
              this.setSelected(row.id, checked);
            },
          })
        }
        .accessibilityText(`Select ${row.id}`)
      } else if (column.id === 'label') {
        this.nameCell(row)
      } else if (column.id === 'enabled') {
        Row() {
          AppSwitch({
            checked: row.isEnabled,
            onToggle: (checked: boolean) => {
              AppStore.setPointEnabled(row.id, checked);
            },
          })
        }
        .accessibilityText(`Use ${row.id} in heat maps`)
      } else if (column.id === 'signalQuality') {
        Row({ space: 8 }) {
          Row()
            .width(10)
            .height(10)
            .borderRadius(5)
            .backgroundColor(signalColorString(row.signalQuality, this.gradient()))
            .borderWidth(1)
            .borderColor(withAlpha('#000000', 0.15))
          Text(String(row.signalQuality))
            .fontSize(TEXT_SM)
            .fontColor(this.rowColor(row))
            .fontFeature('"tnum" 1')
        }
        .accessibilityText(row.isEnabled
          ? String(row.signalQuality)
          : `${row.signalQuality} (ignored)`)
      } else if (column.id === 'accessPoint') {
        this.accessPointCell(row)
      } else if (column.id === 'timestamp') {
        Text(formatDateTime(row.timestamp))
          .fontSize(TEXT_SM)
          .fontColor(this.rowColor(row))
          .maxLines(1)
          .fontFeature('"tnum" 1')
      } else {
        Text(this.cellText(column.id, row))
          .fontSize(TEXT_SM)
          .fontColor(this.rowColor(row))
          .maxLines(1)
          .fontFeature('"tnum" 1')
      }
    }
    .width(this.cellWidth(column))
    .height(36)
    .padding({ left: 16, right: 16 })
    .justifyContent(column.align === 'left' ? FlexAlign.Start : FlexAlign.End)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  nameCell(row: PointsRowData) {
    if (this.editingId === row.id) {
      TextInput({ text: this.editingDraft, placeholder: row.id })
        .height(28)
        .width('100%')
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .placeholderColor(palette().mutedForeground)
        .backgroundColor(palette().surface)
        .borderRadius(RADIUS_SM)
        .borderWidth(1)
        .borderColor(palette().ring)
        .padding({ left: 8, right: 8, top: 0, bottom: 0 })
        .maxLength(POINT_LABEL_MAX)
        .enterKeyType(EnterKeyType.Done)
        .selectAll(true)
        .key('point-name-input')
        .onAppear(() => {
          focusControl.requestFocus('point-name-input');
        })
        .accessibilityText(`Name of ${row.id}`)
        .onChange((value: string) => {
          this.editingDraft = value;
        })
        .onSubmit((enterKey: EnterKeyType) => {
          this.saveLabel(row);
        })
        .onBlur(() => {
          this.saveLabel(row);
        })
        .onKeyEvent((event: KeyEvent) => {
          if (event.type === KeyType.Down && event.keyCode === 2070) {
            this.cancelLabel();
          }
        })
    } else {
      // Upstream is an inline-flex button: the pencil sits right after the
      // name (gap-1.5), not at the far edge of the cell, and the whole
      // button is the click target (h-7 px-2 rounded hover:bg-accent).
      // The pencil itself is opacity-0 until the row is hovered, so the name
      // reads as plain text at rest and only shows the affordance on hover.
      Row({ space: 6 }) {
        Text(pointName(row.id, row.labelRaw))
          .fontSize(TEXT_SM)
          .fontColor(this.rowColor(row))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        AppIcon({ path: PENCIL, iconSize: 12, color: palette().mutedForeground })
          .opacity(this.hoveredId === row.id ? 1 : 0)
      }
      .constraintSize({ maxWidth: '100%' })
      .height(28)
      .padding({ left: 4, right: 4 })
      .borderRadius(RADIUS_SM)
      .backgroundColor(this.hoveredId === row.id ? palette().accent : '#00000000')
      .onClick(() => {
        this.startLabelEdit(row);
      })
      // PointLabel.tsx:43 - the whole name button carries the `title`, not
      // just the pencil.
      .bindTips(t('Rename this point'), HOVER_TIPS)
      .accessibilityText(t('Rename this point'))
    }
  }

  @Builder
  accessPointCell(row: PointsRowData) {
    if (row.accessPoint === '' && row.bssid === '') {
      Text('')
        .fontSize(TEXT_SM)
    } else {
      Row() {
        Text(row.accessPoint !== '' ? row.accessPoint : formatMacAddress(row.bssid))
          .fontSize(TEXT_XS)
          .fontWeight(FontWeight.Medium)
          .fontColor(apChipForeground(row.apHue, isDark()))
          .fontFamily(row.accessPoint === '' ? 'monospace' : FONT_FAMILY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .borderRadius(999)
      .backgroundColor(apChipBackground(row.apHue, isDark()))
      .borderWidth(1)
      .borderColor(apChipBorder(row.apHue, isDark()))
    }
  }

  @Builder
  emptyRow() {
    Row() {
      Text(this.points().length === 0
        ? t('No measurements yet. Take some on the Floor plan tab.')
        : t('No points match the filter.'))
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
    }
    .width(this.tableWidth())
    .height(96)
    .justifyContent(FlexAlign.Center)
  }

  /* ---------- note and pagination ---------- */

  @Builder
  speedNote() {
    if (!this.hasSpeed() && this.points().length > 0) {
      Text() {
        Span(this.speedNoteText())
        Span(t('Settings'))
          .fontColor(palette().brand)
        Span('.')
      }
      .fontSize(TEXT_XS)
      .fontColor(palette().mutedForeground)
      .onClick(() => {
        AppStore.setTab(3);
      })
    }
  }

  @Builder
  paginationBar() {
    if (this.pageCount() > 1) {
      Row({ space: 8 }) {
        Text(fill(t('Page {page} of {pages}'), {
          'page': String(this.currentPage() + 1),
          'pages': String(this.pageCount()),
        }))
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .fontFeature('"tnum" 1')
        AppButton({
          label: t('Previous'),
          variant: 'outline',
          small: true,
          disabled: this.currentPage() === 0,
          onTap: () => {
            this.pageIndex = this.currentPage() - 1;
          },
        })
        AppButton({
          label: t('Next'),
          variant: 'outline',
          small: true,
          disabled: this.currentPage() >= this.pageCount() - 1,
          onTap: () => {
            this.pageIndex = this.currentPage() + 1;
          },
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    }
  }
}
