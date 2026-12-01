/**
 * Schema.ets - reading a survey file leniently and writing it back in the
 * web app's exact JSON format. Ported from src/lib/schema.ts.
 *
 * A field that is missing or has the wrong type falls back to its default,
 * a list entry that is unusable is dropped, and the rest still loads. The
 * migrations of older files (iperfResults -> iperfData, missing fields, the
 * fixed colour scales, "not measured" zeros, the measurement mode) happen
 * here, on load, exactly as in the web app.
 */
import {
  JsonObject,
  JsonValue,
  AccessPoint,
  AccessPointIcon,
  ApMapping,
  Dimensions,
  Gradient,
  HeatmapScale,
  IperfCommands,
  IperfResults,
  IperfTestProperty,
  NearbyNetwork,
  SurveyDocument,
  SurveyFileMeta,
  SurveyPoint,
  WifiResults,
} from './Types';
import {
  ACCESS_POINT_NAME_MAX,
  ACCESS_POINT_NOTE_MAX,
  DEFAULT_POINT_VALUE_COLOR,
  DEFAULT_POINT_VALUE_OPACITY,
  DEFAULT_POINT_VALUE_SCALE,
  POINT_LABEL_MAX,
  SURVEY_SCHEMA_VERSION,
  defaultGradient,
  defaultIperfCommands,
  emptyWifiResults,
  isPreviousDefaultGradient,
  mediaUrlFor,
} from './Defaults';
import { IPERF_TEST_KEYS, iperfArgsProblem, migrateIperfTemplate } from './IperfCommands';
import { normalizeMacAddress } from './Format';
import { fill, t } from '../common/I18n';

export class SurveyFileError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SurveyFileError';
  }
}

/* ---------- lightweight runtime typing ---------- */

export function numOr(v: JsonValue | undefined | null, def: number): number {
  if (v === undefined || v === null) {
    return def;
  }
  if (typeof v === 'number') {
    const n: number = v as number;
    return Number.isFinite(n) ? n : def;
  }
  return def;
}

export function strOr(v: JsonValue | undefined | null, def: string): string {
  if (v === undefined || v === null) {
    return def;
  }
  return typeof v === 'string' ? v as string : def;
}

export function boolOr(v: JsonValue | undefined | null, def: boolean): boolean {
  if (v === undefined || v === null) {
    return def;
  }
  return typeof v === 'boolean' ? v as boolean : def;
}

export function objectOr(v: JsonValue | undefined | null): JsonObject | null {
  if (v === undefined || v === null) {
    return null;
  }
  if (typeof v !== 'object' || Array.isArray(v)) {
    return null;
  }
  return v as JsonObject;
}

export function listOr(v: JsonValue | undefined | null): JsonValue[] {
  if (v === undefined || v === null || !Array.isArray(v)) {
    return [];
  }
  return v as JsonValue[];
}

function isInteger(n: number): boolean {
  return Number.isFinite(n) && Math.floor(n) === n;
}

/* ---------- cleaners ---------- */

/** A stored point label: trimmed and cut to POINT_LABEL_MAX; "" -> none. */
export function cleanPointLabel(value: string): string | undefined {
  const label: string = value.trim().substring(0, POINT_LABEL_MAX).trim();
  return label === '' ? undefined : label;
}

/** A stored AP note: trimmed and cut to ACCESS_POINT_NOTE_MAX; "" -> none. */
export function cleanAccessPointNote(value: string): string | undefined {
  const note: string = value.trim().substring(0, ACCESS_POINT_NOTE_MAX).trim();
  return note === '' ? undefined : note;
}

/**
 * A marker's fields, copied one by one.
 *
 * ArkTS has no object spread, so every copy of an access point has to list
 * its fields - and each such list is a chance to forget one. Use this
 * everywhere instead of writing the literal out again: forgetting `icon`
 * here once made the icon picker look broken, because the patch was applied
 * to a copy that no longer had the icon in it.
 */
export function copyAccessPoint(ap: AccessPoint): AccessPoint {
  const copy: AccessPoint = { id: ap.id, x: ap.x, y: ap.y, name: ap.name };
  if (ap.note !== undefined) {
    copy.note = ap.note;
  }
  if (ap.icon !== undefined) {
    copy.icon = ap.icon;
  }
  return copy;
}

/** An access point's name as the UI shows it. */
export function accessPointName(ap: AccessPoint): string {
  const name: string = ap.name.trim();
  return name === '' ? 'Access point' : name;
}

/* ---------- measurements ---------- */

/** One speed test; null when it did not run or has no usable bitsPerSecond. */
export function parseIperfTest(v: JsonValue | undefined): IperfTestProperty | null {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return null;
  }
  const bps: JsonValue | undefined = rec['bitsPerSecond'];
  if (typeof bps !== 'number' || !Number.isFinite(bps as number)) {
    return null;
  }
  const test: IperfTestProperty = {
    bitsPerSecond: bps as number,
    jitterMs: null,
    lostPackets: null,
    packetsReceived: null,
    signalStrength: numOr(rec['signalStrength'], 0),
  };
  const retransmits: JsonValue | undefined = rec['retransmits'];
  if (typeof retransmits === 'number' && Number.isFinite(retransmits as number)) {
    test.retransmits = retransmits as number;
  }
  test.jitterMs = nullableNumber(rec['jitterMs']);
  test.lostPackets = nullableNumber(rec['lostPackets']);
  test.packetsReceived = nullableNumber(rec['packetsReceived']);
  return test;
}

function nullableNumber(v: JsonValue | undefined): number | null {
  if (typeof v === 'number' && Number.isFinite(v as number)) {
    return v as number;
  }
  return null;
}

export function parseIperfResults(v: JsonValue | undefined): IperfResults {
  const rec: JsonObject | null = objectOr(v);
  const out: IperfResults = {
    tcpDownload: null,
    tcpUpload: null,
    udpDownload: null,
    udpUpload: null,
  };
  if (rec === null) {
    return out;
  }
  out.tcpDownload = parseIperfTest(rec['tcpDownload']);
  out.tcpUpload = parseIperfTest(rec['tcpUpload']);
  out.udpDownload = parseIperfTest(rec['udpDownload']);
  out.udpUpload = parseIperfTest(rec['udpUpload']);
  return out;
}

/** The results of a Wi-Fi reading; never fails, missing fields default. */
export function parseWifiResults(v: JsonValue | undefined): WifiResults {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return emptyWifiResults();
  }
  const wifi: WifiResults = {
    ssid: strOr(rec['ssid'], ''),
    // normalised on the way in as well as on the way out: an earlier build
    // stored HarmonyOS' "7c:35:4a:fb:eb:b4" verbatim, and formatMacAddress()
    // assumes the bare 12 hex digits every other backend writes.
    bssid: normalizeMacAddress(strOr(rec['bssid'], '')),
    rssi: numOr(rec['rssi'], 0),
    signalStrength: numOr(rec['signalStrength'], 0),
    channel: numOr(rec['channel'], 0),
    security: strOr(rec['security'], ''),
    txRate: numOr(rec['txRate'], 0),
    phyMode: strOr(rec['phyMode'], ''),
    channelWidth: numOr(rec['channelWidth'], 0),
    band: numOr(rec['band'], 0),
    currentSSID: boolOr(rec['currentSSID'], false),
    strongestSSID: null,
  };
  const noise: JsonValue | undefined = rec['noise'];
  if (typeof noise === 'number' && Number.isFinite(noise as number)) {
    wifi.noise = noise as number;
  }
  const strongest: JsonValue | undefined = rec['strongestSSID'];
  const strongestRec: JsonObject | null = objectOr(strongest);
  if (strongestRec !== null) {
    wifi.strongestSSID = parseWifiResults(strongest);
  }
  return wifi;
}

/* ---------- survey points and access points ---------- */

/** The icons a marker can have, as the file stores them. */
const ACCESS_POINT_ICONS: string[] = ['router', 'wifi', 'tower'];

function parseAccessPointIcon(v: JsonValue | undefined): AccessPointIcon | undefined {
  if (typeof v !== 'string') {
    return undefined;
  }
  return ACCESS_POINT_ICONS.indexOf(v as string) === -1
    ? undefined
    : v as AccessPointIcon;
}

/**
 * One access point radio a scan heard. An entry without a bssid cannot be
 * told apart from another, so it is dropped (nearby-networks.ts upstream).
 */
export function parseNearbyNetwork(v: JsonValue | undefined): NearbyNetwork | null {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return null;
  }
  const bssid: JsonValue | undefined = rec['bssid'];
  if (typeof bssid !== 'string' || (bssid as string).length === 0) {
    return null;
  }
  const nearby: NearbyNetwork = {
    ssid: strOr(rec['ssid'], ''),
    bssid: normalizeMacAddress(bssid as string),
    rssi: numOr(rec['rssi'], 0),
    signalStrength: numOr(rec['signalStrength'], 0),
    channel: numOr(rec['channel'], 0),
    band: numOr(rec['band'], 0),
    channelWidth: numOr(rec['channelWidth'], 0),
  };
  return nearby;
}

/** A point's scan: unusable entries are dropped, the rest is kept. */
export function parseNearbyList(v: JsonValue | undefined): NearbyNetwork[] | undefined {
  if (!Array.isArray(v)) {
    return undefined;
  }
  const out: NearbyNetwork[] = [];
  for (const item of v as JsonValue[]) {
    const n: NearbyNetwork | null = parseNearbyNetwork(item);
    if (n !== null) {
      out.push(n);
    }
  }
  return out;
}

function parseSurveyPoint(v: JsonValue | undefined): SurveyPoint | null {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return null;
  }
  const x: JsonValue | undefined = rec['x'];
  const y: JsonValue | undefined = rec['y'];
  const id: JsonValue | undefined = rec['id'];
  if (typeof x !== 'number' || !Number.isFinite(x as number)) {
    return null;
  }
  if (typeof y !== 'number' || !Number.isFinite(y as number)) {
    return null;
  }
  if (typeof id !== 'string' || (id as string).length === 0) {
    return null;
  }
  // versions before 0.4 called iperfData "iperfResults"
  const rawIperf: JsonValue | undefined =
    rec['iperfData'] !== undefined ? rec['iperfData'] : rec['iperfResults'];
  const point: SurveyPoint = {
    x: x as number,
    y: y as number,
    id: id as string,
    wifiData: parseWifiResults(rec['wifiData']),
    iperfData: parseIperfResults(rawIperf),
    timestamp: numOr(rec['timestamp'], 0),
    isEnabled: boolOr(rec['isEnabled'], true),
  };
  const label: JsonValue | undefined = rec['label'];
  if (typeof label === 'string') {
    const cleaned: string | undefined = cleanPointLabel(label as string);
    if (cleaned !== undefined) {
      point.label = cleaned;
    }
  }
  const nearby: NearbyNetwork[] | undefined = parseNearbyList(rec['nearby']);
  if (nearby !== undefined) {
    point.nearby = nearby;
  }
  return point;
}

function parseAccessPoint(v: JsonValue | undefined): AccessPoint | null {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return null;
  }
  const id: JsonValue | undefined = rec['id'];
  const x: JsonValue | undefined = rec['x'];
  const y: JsonValue | undefined = rec['y'];
  if (typeof id !== 'string' || (id as string).length === 0) {
    return null;
  }
  if (typeof x !== 'number' || !Number.isFinite(x as number)) {
    return null;
  }
  if (typeof y !== 'number' || !Number.isFinite(y as number)) {
    return null;
  }
  const nameRaw: JsonValue | undefined = rec['name'];
  const name: string = typeof nameRaw === 'string'
    ? (nameRaw as string).trim().substring(0, ACCESS_POINT_NAME_MAX)
    : '';
  const ap: AccessPoint = {
    id: id as string,
    x: x as number,
    y: y as number,
    name: name,
  };
  const note: JsonValue | undefined = rec['note'];
  if (typeof note === 'string') {
    const cleaned: string | undefined = cleanAccessPointNote(note as string);
    if (cleaned !== undefined) {
      ap.note = cleaned;
    }
  }
  const icon: AccessPointIcon | undefined = parseAccessPointIcon(rec['icon']);
  if (icon !== undefined) {
    ap.icon = icon;
  }
  return ap;
}

function parseApMapping(v: JsonValue | undefined): ApMapping | null {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return null;
  }
  const apName: JsonValue | undefined = rec['apName'];
  const mac: JsonValue | undefined = rec['macAddress'];
  if (typeof apName !== 'string' || typeof mac !== 'string') {
    return null;
  }
  const mapping: ApMapping = { apName: apName as string, macAddress: mac as string };
  return mapping;
}

/* ---------- settings ---------- */

const HEATMAP_KEYS: string[] = [
  'signalStrength',
  'snr',
  'tcpDownload-bitsPerSecond',
  'tcpDownload-retransmits',
  'tcpUpload-bitsPerSecond',
  'udpDownload-bitsPerSecond',
  'udpDownload-jitterMs',
  'udpDownload-lostPackets',
  'udpDownload-packetsReceived',
  'udpUpload-bitsPerSecond',
  'udpUpload-jitterMs',
  'udpUpload-lostPackets',
  'udpUpload-packetsReceived',
];

export function heatmapPropertyOfKey(key: string): string {
  if (key === 'signalStrength' || key === 'snr') {
    return key;
  }
  const dash: number = key.indexOf('-');
  return dash === -1 ? key : key.substring(dash + 1);
}

function isValidHeatmapScale(key: string, scale: HeatmapScale): boolean {
  const property: string = heatmapPropertyOfKey(key);
  if (!Number.isFinite(scale.min) || !Number.isFinite(scale.max)) {
    return false;
  }
  if (scale.min < 0 || scale.max <= scale.min) {
    return false;
  }
  if (property === 'signalStrength' && scale.max > 100) {
    return false;
  }
  const factor: number = property === 'bitsPerSecond' ? 1e6 : 1;
  const rawMin: number = scale.min * factor;
  const rawMax: number = scale.max * factor;
  return Number.isFinite(rawMin) && Number.isFinite(rawMax) && rawMax > rawMin;
}

/** Keep only known maps with a valid saved scale (lenient). */
export function normalizeHeatmapRanges(v: JsonValue | undefined): Record<string, HeatmapScale> {
  const out: Record<string, HeatmapScale> = {};
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return out;
  }
  for (const key of HEATMAP_KEYS) {
    const value: JsonObject | null = objectOr(rec[key]);
    if (value === null) {
      continue;
    }
    const enabled: JsonValue | undefined = value['enabled'];
    if (typeof enabled !== 'boolean') {
      continue;
    }
    const scale: HeatmapScale = {
      min: numOr(value['min'], NaN),
      max: numOr(value['max'], NaN),
      enabled: enabled as boolean,
    };
    if (isValidHeatmapScale(key, scale)) {
      out[key] = scale;
    }
  }
  return out;
}

function isGradientStop(key: string, color: JsonValue | undefined): boolean {
  if (key.trim() === '' || typeof color !== 'string') {
    return false;
  }
  const stop: number = Number(key);
  return Number.isFinite(stop) && stop >= 0 && stop <= 1 && (color as string) !== '';
}

/** Bad stops are dropped; with none left, the default gradient. */
export function normalizeGradient(v: JsonValue | undefined): Gradient {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return defaultGradient();
  }
  const gradient: Gradient = {};
  let count: number = 0;
  for (const key of Object.keys(rec)) {
    const color: JsonValue | undefined = rec[key];
    if (isGradientStop(key, color)) {
      gradient[key] = color as string;
      count++;
    }
  }
  if (count === 0) {
    return defaultGradient();
  }
  return isPreviousDefaultGradient(gradient) ? defaultGradient() : gradient;
}

function stringArray(v: JsonValue | undefined): string[] | null {
  if (!Array.isArray(v)) {
    return null;
  }
  const list: JsonValue[] = v as JsonValue[];
  const out: string[] = [];
  for (const item of list) {
    if (typeof item !== 'string') {
      return null;
    }
    out.push(item as string);
  }
  return out;
}

/** The four option lists, with old command templates read as options. */
export function normalizeIperfCommands(v: JsonValue | undefined): IperfCommands {
  const rec: JsonObject | null = objectOr(v);
  const defaults: IperfCommands = defaultIperfCommands();
  const out: IperfCommands = defaultIperfCommands();
  if (rec === null) {
    return out;
  }
  for (const key of IPERF_TEST_KEYS) {
    const value: JsonValue | undefined = rec[key];
    if (typeof value === 'string') {
      const migrated = migrateIperfTemplate(value as string);
      if (migrated.args !== null) {
        setIperfCommand(out, key, migrated.args);
      } else {
        setIperfCommand(out, key, getIperfCommand(defaults, key));
      }
      continue;
    }
    const args: string[] | null = stringArray(value);
    if (args !== null && iperfArgsProblem(args) === '') {
      setIperfCommand(out, key, args);
    } else {
      setIperfCommand(out, key, getIperfCommand(defaults, key));
    }
  }
  return out;
}

export function getIperfCommand(cmds: IperfCommands, key: string): string[] {
  switch (key) {
    case 'tcpDownload':
      return cmds.tcpDownload;
    case 'tcpUpload':
      return cmds.tcpUpload;
    case 'udpDownload':
      return cmds.udpDownload;
    default:
      return cmds.udpUpload;
  }
}

export function setIperfCommand(cmds: IperfCommands, key: string, args: string[]): void {
  switch (key) {
    case 'tcpDownload':
      cmds.tcpDownload = args;
      break;
    case 'tcpUpload':
      cmds.tcpUpload = args;
      break;
    case 'udpDownload':
      cmds.udpDownload = args;
      break;
    default:
      cmds.udpUpload = args;
      break;
  }
}

/* ---------- the survey file ---------- */

function parseMeta(v: JsonValue | undefined): SurveyFileMeta | undefined {
  const rec: JsonObject | null = objectOr(v);
  if (rec === null) {
    return undefined;
  }
  const version: JsonValue | undefined = rec['schemaVersion'];
  const appVersion: JsonValue | undefined = rec['appVersion'];
  const platform: JsonValue | undefined = rec['platform'];
  const osName: JsonValue | undefined = rec['osName'];
  const savedAt: JsonValue | undefined = rec['savedAt'];
  if (typeof version !== 'number' || !Number.isFinite(version as number)) {
    return undefined;
  }
  if (typeof appVersion !== 'string' || typeof platform !== 'string' ||
    typeof osName !== 'string' || typeof savedAt !== 'string') {
    return undefined;
  }
  const meta: SurveyFileMeta = {
    schemaVersion: version as number,
    appVersion: appVersion as string,
    platform: platform as string,
    osName: osName as string,
    savedAt: savedAt as string,
  };
  const speedSettingsFrom: JsonValue | undefined = rec['speedSettingsFrom'];
  if (typeof speedSettingsFrom === 'string') {
    meta.speedSettingsFrom = speedSettingsFrom as string;
  }
  return meta;
}

export interface ParsedSurvey {
  doc: SurveyDocument | null;
  error: string;
}

/** replace [^a-zA-Z0-9._-] with "_" (the web app's sanitizeFilename). */
export function sanitizeFilename(name: string): string {
  let out: string = '';
  for (let i = 0; i < name.length; i++) {
    const ch: string = name.charAt(i);
    out += /[a-zA-Z0-9._-]/.test(ch) ? ch : '_';
  }
  return out;
}

/** Two floor plan names name the same survey file. */
export function sameFile(a: string, b: string): boolean {
  return sanitizeFilename(a) === sanitizeFilename(b);
}

export function surveyFileName(floorPlan: string): string {
  return `${sanitizeFilename(floorPlan)}.json`;
}

/** "Not measured" zeros of files before schema version 2 become null. */
function migrateUnmeasuredTests(doc: SurveyDocument): SurveyDocument {
  const version: number = doc.meta !== undefined ? doc.meta.schemaVersion : 0;
  if (version >= 2) {
    return doc;
  }
  const points: SurveyPoint[] = [];
  for (const point of doc.surveyPoints) {
    const data: IperfResults = {
      tcpDownload: point.iperfData.tcpDownload,
      tcpUpload: point.iperfData.tcpUpload,
      udpDownload: point.iperfData.udpDownload,
      udpUpload: point.iperfData.udpUpload,
    };
    for (const key of IPERF_TEST_KEYS) {
      const test: IperfTestProperty | null = getIperfTest(data, key);
      if (test !== null && savedAsZeros(test)) {
        setIperfTest(data, key, null);
      }
    }
    points.push({
      x: point.x,
      y: point.y,
      id: point.id,
      wifiData: point.wifiData,
      iperfData: data,
      timestamp: point.timestamp,
      isEnabled: point.isEnabled,
      label: point.label,
      nearby: point.nearby,
    });
  }
  doc.surveyPoints = points;
  return doc;
}

function nothingNumber(v: number | null | undefined): boolean {
  return v === 0 || v === null || v === undefined;
}

/** Before schema version 2 a test that did not run was saved as zeros. */
function savedAsZeros(test: IperfTestProperty): boolean {
  return test.bitsPerSecond === 0 &&
    nothingNumber(test.retransmits) &&
    nothingNumber(test.jitterMs) &&
    nothingNumber(test.lostPackets) &&
    nothingNumber(test.packetsReceived);
}

export function getIperfTest(data: IperfResults, key: string): IperfTestProperty | null {
  switch (key) {
    case 'tcpDownload':
      return data.tcpDownload;
    case 'tcpUpload':
      return data.tcpUpload;
    case 'udpDownload':
      return data.udpDownload;
    default:
      return data.udpUpload;
  }
}

export function setIperfTest(data: IperfResults, key: string, value: IperfTestProperty | null): void {
  switch (key) {
    case 'tcpDownload':
      data.tcpDownload = value;
      break;
    case 'tcpUpload':
      data.tcpUpload = value;
      break;
    case 'udpDownload':
      data.udpDownload = value;
      break;
    default:
      data.udpUpload = value;
      break;
  }
}

/** Does this survey measure speed? An explicit value wins. */
export function measuresSpeed(measureSpeed: boolean | undefined, server: string): boolean {
  if (measureSpeed !== undefined) {
    return measureSpeed;
  }
  const a: string = server.trim().toLowerCase();
  return !(a === '' || a === 'localhost');
}

/**
 * parseSurveyFile() - whatever is in a survey file, as a complete survey for
 * that floor plan.
 */
export function parseSurveyFile(text: string, floorPlan: string): ParsedSurvey {
  let raw: JsonValue;
  try {
    raw = JSON.parse(text) as JsonValue;
  } catch (e) {
    const message: string = e instanceof Error ? e.message : String(e);
    return {
      doc: null,
      error: fill(t('{name} is not valid JSON ({error})'),
        { 'name': surveyFileName(floorPlan), 'error': message }),
    };
  }
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return { doc: null, error: fill(t('{name} does not contain a survey'), { 'name': surveyFileName(floorPlan) }) };
  }
  const rec: JsonObject = raw as JsonObject;

  const points: SurveyPoint[] = [];
  for (const item of listOr(rec['surveyPoints'])) {
    const point: SurveyPoint | null = parseSurveyPoint(item);
    if (point !== null) {
      points.push(point);
    }
  }
  const accessPoints: AccessPoint[] = [];
  for (const item of listOr(rec['accessPoints'])) {
    const ap: AccessPoint | null = parseAccessPoint(item);
    if (ap !== null) {
      accessPoints.push(ap);
    }
  }
  const mappings: ApMapping[] = [];
  for (const item of listOr(rec['apMapping'])) {
    const mapping: ApMapping | null = parseApMapping(item);
    if (mapping !== null) {
      mappings.push(mapping);
    }
  }
  const dimensionsRaw: JsonObject | null = objectOr(rec['dimensions']);
  const dimensions: Dimensions = dimensionsRaw !== null
    ? {
      width: numOr(dimensionsRaw['width'], 100),
      height: numOr(dimensionsRaw['height'], 100),
    }
    : { width: 100, height: 100 };
  const storedName: string = strOr(rec['floorplanImageName'], '');
  const name: string = storedName !== '' && sameFile(storedName, floorPlan) ? storedName : floorPlan;
  const radiusRaw: JsonValue | undefined = rec['radiusDivider'];
  const radiusDivider: number | null = typeof radiusRaw === 'number' && Number.isFinite(radiusRaw as number)
    ? radiusRaw as number
    : null;
  const scaleRaw: JsonValue | undefined = rec['pointValueScale'];
  let pointValueScale: number = DEFAULT_POINT_VALUE_SCALE;
  if (typeof scaleRaw === 'number' && isInteger(scaleRaw as number)) {
    const n: number = scaleRaw as number;
    if (n >= 40 && n <= 160) {
      pointValueScale = n;
    }
  }
  const opacityRaw: JsonValue | undefined = rec['pointValueOpacity'];
  let pointValueOpacity: number = DEFAULT_POINT_VALUE_OPACITY;
  if (typeof opacityRaw === 'number' && Number.isFinite(opacityRaw as number)) {
    const n: number = opacityRaw as number;
    if (n >= 0 && n <= 1) {
      pointValueOpacity = n;
    }
  }
  const colorRaw: JsonValue | undefined = rec['pointValueColor'];
  const pointValueColor: string = typeof colorRaw === 'string' && /^#[0-9a-fA-F]{6}$/.test(colorRaw as string)
    ? colorRaw as string
    : DEFAULT_POINT_VALUE_COLOR;
  const nextRaw: JsonValue | undefined = rec['nextPointNum'];
  const nextPointNum: number = typeof nextRaw === 'number' && isInteger(nextRaw as number)
    ? nextRaw as number
    : 1;

  const doc: SurveyDocument = {
    surveyPoints: points,
    floorplanImageName: name,
    // the URL is always derived from the name: older files stored a /media/...
    // path the web app no longer serves
    floorplanImagePath: mediaUrlFor(name),
    measureSpeed: false,
    iperfServerAdrs: strOr(rec['iperfServerAdrs'], ''),
    testDuration: numOr(rec['testDuration'], 5),
    udpTests: boolOr(rec['udpTests'], true),
    scanNearby: boolOr(rec['scanNearby'], false),
    apMapping: mappings,
    accessPoints: accessPoints,
    nextPointNum: nextPointNum,
    dimensions: dimensions,
    radiusDivider: radiusDivider,
    maxOpacity: numOr(rec['maxOpacity'], 0.7),
    minOpacity: numOr(rec['minOpacity'], 0.2),
    blur: numOr(rec['blur'], 0.99),
    showPointValues: boolOr(rec['showPointValues'], false),
    pointValueScale: pointValueScale,
    pointValueOpacity: pointValueOpacity,
    pointValueColor: pointValueColor,
    gradient: normalizeGradient(rec['gradient']),
    heatmapRanges: normalizeHeatmapRanges(rec['heatmapRanges']),
    iperfCommands: normalizeIperfCommands(rec['iperfCommands']),
    meta: parseMeta(rec['meta']),
  };
  const measureSpeedRaw: JsonValue | undefined = rec['measureSpeed'];
  const explicitSpeed: boolean | undefined = typeof measureSpeedRaw === 'boolean'
    ? measureSpeedRaw as boolean : undefined;
  doc.measureSpeed = measuresSpeed(explicitSpeed, doc.iperfServerAdrs);
  return { doc: migrateUnmeasuredTests(doc), error: '' };
}

/* ---------- writing ---------- */

function wifiToJson(wifi: WifiResults): JsonObject {
  const out: JsonObject = {};
  out['ssid'] = wifi.ssid;
  out['bssid'] = wifi.bssid;
  out['rssi'] = wifi.rssi;
  if (wifi.noise !== undefined && wifi.noise !== null) {
    out['noise'] = wifi.noise;
  }
  out['signalStrength'] = wifi.signalStrength;
  out['channel'] = wifi.channel;
  out['security'] = wifi.security;
  out['txRate'] = wifi.txRate;
  out['phyMode'] = wifi.phyMode;
  out['channelWidth'] = wifi.channelWidth;
  out['band'] = wifi.band;
  out['currentSSID'] = wifi.currentSSID;
  out['strongestSSID'] = wifi.strongestSSID === null ? null : wifiToJson(wifi.strongestSSID);
  return out;
}

function iperfTestToJson(test: IperfTestProperty | null): JsonObject | null {
  if (test === null) {
    return null;
  }
  const out: JsonObject = {};
  out['bitsPerSecond'] = test.bitsPerSecond;
  if (test.retransmits !== undefined) {
    out['retransmits'] = test.retransmits;
  }
  out['jitterMs'] = test.jitterMs;
  out['lostPackets'] = test.lostPackets;
  out['packetsReceived'] = test.packetsReceived;
  out['signalStrength'] = test.signalStrength;
  return out;
}

function pointToJson(point: SurveyPoint): JsonObject {
  const out: JsonObject = {};
  out['x'] = point.x;
  out['y'] = point.y;
  out['id'] = point.id;
  out['wifiData'] = wifiToJson(point.wifiData);
  const data: JsonObject = {};
  data['tcpDownload'] = iperfTestToJson(point.iperfData.tcpDownload);
  data['tcpUpload'] = iperfTestToJson(point.iperfData.tcpUpload);
  data['udpDownload'] = iperfTestToJson(point.iperfData.udpDownload);
  data['udpUpload'] = iperfTestToJson(point.iperfData.udpUpload);
  out['iperfData'] = data;
  out['timestamp'] = point.timestamp;
  out['isEnabled'] = point.isEnabled;
  if (point.label !== undefined && point.label !== '') {
    out['label'] = point.label;
  }
  if (point.nearby !== undefined) {
    const list: JsonValue[] = [];
    for (const n of point.nearby) {
      list.push(nearbyToJson(n));
    }
    out['nearby'] = list;
  }
  return out;
}

function nearbyToJson(n: NearbyNetwork): JsonObject {
  const out: JsonObject = {};
  out['ssid'] = n.ssid;
  out['bssid'] = n.bssid;
  out['rssi'] = n.rssi;
  out['signalStrength'] = n.signalStrength;
  out['channel'] = n.channel;
  out['band'] = n.band;
  out['channelWidth'] = n.channelWidth;
  return out;
}

function accessPointToJson(ap: AccessPoint): JsonObject {
  const out: JsonObject = {};
  out['id'] = ap.id;
  out['x'] = ap.x;
  out['y'] = ap.y;
  out['name'] = ap.name;
  if (ap.note !== undefined && ap.note !== '') {
    out['note'] = ap.note;
  }
  // an empty note and the default icon are left out, as upstream does
  if (ap.icon !== undefined && ap.icon !== 'router') {
    out['icon'] = ap.icon;
  }
  return out;
}

function commandToJson(args: string[]): JsonValue[] {
  const out: JsonValue[] = [];
  for (const a of args) {
    out.push(a);
  }
  return out;
}

function commandsToJson(cmds: IperfCommands): JsonObject {
  const out: JsonObject = {};
  out['tcpDownload'] = commandToJson(cmds.tcpDownload);
  out['tcpUpload'] = commandToJson(cmds.tcpUpload);
  out['udpDownload'] = commandToJson(cmds.udpDownload);
  out['udpUpload'] = commandToJson(cmds.udpUpload);
  return out;
}

function rangesToJson(ranges: Record<string, HeatmapScale>): JsonObject {
  const out: JsonObject = {};
  for (const key of Object.keys(ranges)) {
    const scale: HeatmapScale = ranges[key];
    const entry: JsonObject = {};
    entry['min'] = scale.min;
    entry['max'] = scale.max;
    entry['enabled'] = scale.enabled;
    out[key] = entry;
  }
  return out;
}

function gradientToJson(gradient: Gradient): JsonObject {
  const out: JsonObject = {};
  for (const key of Object.keys(gradient)) {
    out[key] = gradient[key];
  }
  return out;
}

function metaToJson(meta: SurveyFileMeta): JsonObject {
  const out: JsonObject = {};
  out['schemaVersion'] = meta.schemaVersion;
  out['appVersion'] = meta.appVersion;
  out['platform'] = meta.platform;
  out['osName'] = meta.osName;
  out['savedAt'] = meta.savedAt;
  if (meta.speedSettingsFrom !== undefined && meta.speedSettingsFrom !== '') {
    out['speedSettingsFrom'] = meta.speedSettingsFrom;
  }
  return out;
}

/** The survey as the web app writes it: 2-space JSON, field order kept. */
export function surveyToJson(doc: SurveyDocument): string {
  const out: JsonObject = {};
  const points: JsonValue[] = [];
  for (const point of doc.surveyPoints) {
    points.push(pointToJson(point));
  }
  out['surveyPoints'] = points;
  out['floorplanImageName'] = doc.floorplanImageName;
  out['floorplanImagePath'] = doc.floorplanImagePath;
  out['measureSpeed'] = doc.measureSpeed;
  out['iperfServerAdrs'] = doc.iperfServerAdrs;
  out['testDuration'] = doc.testDuration;
  out['udpTests'] = doc.udpTests;
  out['scanNearby'] = doc.scanNearby;
  const mappings: JsonValue[] = [];
  for (const mapping of doc.apMapping) {
    const entry: JsonObject = {};
    entry['apName'] = mapping.apName;
    entry['macAddress'] = mapping.macAddress;
    mappings.push(entry);
  }
  out['apMapping'] = mappings;
  const aps: JsonValue[] = [];
  for (const ap of doc.accessPoints) {
    aps.push(accessPointToJson(ap));
  }
  out['accessPoints'] = aps;
  out['nextPointNum'] = doc.nextPointNum;
  const dimensions: JsonObject = {};
  dimensions['width'] = doc.dimensions.width;
  dimensions['height'] = doc.dimensions.height;
  out['dimensions'] = dimensions;
  out['radiusDivider'] = doc.radiusDivider;
  out['maxOpacity'] = doc.maxOpacity;
  out['minOpacity'] = doc.minOpacity;
  out['blur'] = doc.blur;
  out['showPointValues'] = doc.showPointValues;
  out['pointValueScale'] = doc.pointValueScale;
  out['pointValueOpacity'] = doc.pointValueOpacity;
  out['pointValueColor'] = doc.pointValueColor;
  out['gradient'] = gradientToJson(doc.gradient);
  out['heatmapRanges'] = rangesToJson(doc.heatmapRanges);
  out['iperfCommands'] = commandsToJson(doc.iperfCommands);
  if (doc.meta !== undefined) {
    out['meta'] = metaToJson(doc.meta);
  }
  return JSON.stringify(out, null, 2);
}

export { ACCESS_POINT_NAME_MAX, ACCESS_POINT_NOTE_MAX, SURVEY_SCHEMA_VERSION, POINT_LABEL_MAX };
