/**
 * Types.ets - the shape of a survey file, of the measurements inside it and
 * of the values the UI passes around. Ported 1:1 from src/lib/schema.ts,
 * src/lib/types.ts and src/lib/heatmap-grid.ts of wifi-heatmapper
 * (https://github.com/hnykda/wifi-heatmapper).
 *
 * The JSON field names must stay exactly as the web app writes them, so a
 * survey file can move between the desktop app and this one.
 */

/** The type of a value read from JSON: anything, including null. */
export type JsonValue = Object | null;
export type JsonObject = Record<string, JsonValue>;

/** One speed test that ran: iperf3's numbers for one direction/type. */
export interface IperfTestProperty {
  /** raw bits/second; 0 is a real result (nothing got through) */
  bitsPerSecond: number;
  /** TCP retransmits; absent when the test didn't report them */
  retransmits?: number;
  /** null: the test does not report it (TCP has no jitter) or unknown */
  jitterMs: number | null;
  lostPackets: number | null;
  packetsReceived: number | null;
  signalStrength: number;
}

/** The four speed tests of a point; null for each one that did not run. */
export interface IperfResults {
  tcpDownload: IperfTestProperty | null;
  tcpUpload: IperfTestProperty | null;
  udpDownload: IperfTestProperty | null;
  udpUpload: IperfTestProperty | null;
}

/** The results of one Wi-Fi reading. */
export interface WifiResults {
  ssid: string;
  bssid: string;
  /** dBm */
  rssi: number;
  /** noise floor in dBm; missing/absent means unknown */
  noise?: number | null;
  /** percent, 0..100 */
  signalStrength: number;
  channel: number;
  security: string;
  /** Mbps */
  txRate: number;
  phyMode: string;
  /** MHz */
  channelWidth: number;
  /** frequency band, 2.4 or 5 (GHz) */
  band: number;
  /** true if this is the SSID currently in use */
  currentSSID: boolean;
  strongestSSID: WifiResults | null;
}

/**
 * One access point radio heard by a scan (nearby-networks.ts upstream).
 * ssid is "" for a network that hides its name; bssid is 12 hex digits,
 * lower case.
 */
export interface NearbyNetwork {
  ssid: string;
  bssid: string;
  /** dBm */
  rssi: number;
  /** percent, 0..100 */
  signalStrength: number;
  channel: number;
  /** GHz: 2.4, 5 or 6 (0 if the system did not say) */
  band: number;
  /** MHz, 0 if not reported */
  channelWidth: number;
}

/** The icons an access point marker can have (upstream ACCESS_POINT_ICONS). */
export type AccessPointIcon = 'router' | 'wifi' | 'tower';

/** An access point marker on the floor plan (not a measurement). */
export interface AccessPoint {
  id: string;
  x: number;
  y: number;
  name: string;
  /** optional free text: model, height, which way the antennas point */
  note?: string;
  /** the marker's icon; router when left out */
  icon?: AccessPointIcon;
}

export interface ApMapping {
  apName: string;
  macAddress: string;
}

/**
 * One access point radio as the marker's panel lists it: what the survey
 * heard, how far the nearest point that heard it is from the marker, and
 * which name it currently answers to. Built by measuredFromMarker().
 */
export interface MeasuredBssid {
  /** 12 lower-case hex digits */
  bssid: string;
  /** the SSID last seen on it, "" when none was recorded */
  ssid: string;
  /** the bands it was heard on, ascending */
  bands: number[];
  /** survey points that measured it */
  points: number;
  /** survey points whose scan heard it but did not measure it */
  heard: number;
  /** plan distance from the marker to the nearest point that heard it */
  distance: number;
  /** the name apMapping gives it, undefined when none matches */
  name?: string;
  /** true when a prefix rule names it rather than an exact address */
  byPrefix: boolean;
}

/** SurveyPoint - all the information we have about a particular location. */
export interface SurveyPoint {
  x: number;
  y: number;
  id: string;
  wifiData: WifiResults;
  iperfData: IperfResults;
  /** epoch milliseconds */
  timestamp: number;
  isEnabled: boolean;
  /** optional name shown instead of the id ("Kitchen"); display only */
  label?: string;
  /** every access point a scan heard here; missing: measured without a scan */
  nearby?: NearbyNetwork[];
}

/** Provenance recorded in each survey file so bug reports can be understood. */
export interface SurveyFileMeta {
  schemaVersion: number;
  appVersion: string;
  platform: string;
  osName: string;
  /** ISO timestamp */
  savedAt: string;
  /** Only on the save that created the survey. */
  speedSettingsFrom?: string;
}

export interface Dimensions {
  width: number;
  height: number;
}

/** One iperf3 extra-options list per test (argument arrays). */
export interface IperfCommands {
  tcpDownload: string[];
  tcpUpload: string[];
  udpDownload: string[];
  udpUpload: string[];
}

/** Saved bounds in display units: Mbps, ms, counts, signal percent or dB. */
export interface HeatmapScale {
  min: number;
  max: number;
  enabled: boolean;
}

/** Colour stops 0..1 -> CSS colour, as the web app stores them. */
export type Gradient = Record<string, string>;

/**
 * The full set of data for a particular floor plan: the survey file
 * (SurveyDocument) plus the sudo password, which lives only in memory.
 */
export interface SurveyDocument {
  surveyPoints: SurveyPoint[];
  floorplanImageName: string;
  /** URL the browser loads the image from; always derived from the name */
  floorplanImagePath: string;
  /** "Signal and speed" (true) or "Signal only" (false) */
  measureSpeed: boolean;
  /** the speed test (iperf3) server, host[:port] */
  iperfServerAdrs: string;
  testDuration: number;
  /** the fixed-rate (UDP) tests */
  udpTests: boolean;
  /** each spot also records every access point in range (about 5 s more) */
  scanNearby: boolean;
  apMapping: ApMapping[];
  accessPoints: AccessPoint[];
  nextPointNum: number;
  dimensions: Dimensions;
  /** null: calculated */
  radiusDivider: number | null;
  maxOpacity: number;
  minOpacity: number;
  blur: number;
  /** label every measurement with the value its map shows */
  showPointValues: boolean;
  pointValueScale: number;
  pointValueOpacity: number;
  pointValueColor: string;
  gradient: Gradient;
  heatmapRanges: Record<string, HeatmapScale>;
  iperfCommands: IperfCommands;
  meta?: SurveyFileMeta;
}

/** The subset of settings a measurement needs (PS: plus the password). */
export interface PartialHeatmapSettings {
  measureSpeed?: boolean;
  iperfServerAdrs: string;
  testDuration: number;
  udpTests?: boolean;
  scanNearby?: boolean;
  sudoerPassword: string;
  iperfCommands: IperfCommands;
}

/** What PATCH /api/settings accepts: every field optional. */
export interface SettingsPatch {
  measureSpeed?: boolean;
  iperfServerAdrs?: string;
  testDuration?: number;
  udpTests?: boolean;
  scanNearby?: boolean;
  apMapping?: ApMapping[];
  accessPoints?: AccessPoint[];
  dimensions?: Dimensions;
  radiusDivider?: number | null;
  maxOpacity?: number;
  minOpacity?: number;
  blur?: number;
  showPointValues?: boolean;
  pointValueScale?: number;
  pointValueOpacity?: number;
  pointValueColor?: string;
  gradient?: Gradient;
  heatmapRanges?: Record<string, HeatmapScale | null>;
  iperfCommands?: Partial<IperfCommands>;
}

/** A point as it is added: the store assigns the id unless one is given. */
export interface NewSurveyPoint {
  x: number;
  y: number;
  wifiData: WifiResults;
  iperfData: IperfResults;
  timestamp: number;
  isEnabled: boolean;
  label?: string;
  id?: string;
  /** every access point a scan heard here, when the survey scans */
  nearby?: NearbyNetwork[];
}

/** PATCH of one point; the id cannot change. */
export interface SurveyPointPatch {
  x?: number;
  y?: number;
  wifiData?: WifiResults;
  iperfData?: IperfResults;
  timestamp?: number;
  isEnabled?: boolean;
  /** "" removes the point's name */
  label?: string;
}

/** What the progress panel shows while measuring. */
export interface MeasurementFields {
  /** "78%" or "-" */
  strength: string;
  /** "312.10 / 280.55 Mbps", "Skipped" or "Off" */
  tcp: string;
  udp: string;
  /** "signal": the survey measures signal only; "speed": signal and speed */
  mode?: string;
  /** the scan of access points in range: "12 access points", "Failed";
   * missing when the survey doesn't scan */
  nearby?: string;
  /** why the scan failed (the point is saved without it) */
  nearbyNote?: string;
}

export type MeasurementState =
  'running' | 'saving' | 'done' | 'error' | 'cancelled';

/** One progress event of a measurement (the web app's SSE event). */
export interface MeasurementEvent {
  type: string;
  jobId?: string;
  survey?: string;
  x?: number;
  y?: number;
  header: string;
  /** human readable, multi-line */
  status: string;
  fields?: MeasurementFields;
  /** set when the reading is saved without speed although the survey wants it */
  warning?: string;
  state?: MeasurementState;
  pointId?: string;
}

/** A measurement job as the UI follows it. */
export interface MeasurementJobStatus {
  id: string;
  survey: string;
  x: number;
  y: number;
  state: MeasurementState;
  /** ISO time */
  startedAt: string;
  progress: MeasurementEvent | null;
  pointId?: string;
  warning?: string;
  error?: string;
}

/** AppStatus - facts about the running app (the port's GET /api/status). */
export interface AppStatus {
  version: string;
  nodeVersion: string;
  /** darwin | win32 | linux in the web app; "harmonyos" here */
  platform: string;
  osRelease: string;
  osName: string;
  podman: boolean;
  docker: boolean;
  mockMode: boolean;
  /** null when the speed test cannot run */
  iperf3Version: string | null;
  dataDir: string;
  desktopApp: boolean;
  macosHelper: string | null;
}

/** Where a point contributes to a map. */
export interface HeatmapPoint {
  x: number;
  y: number;
  value: number;
}

/** A floor plan image in the media directory. */
export interface MediaItem {
  name: string;
  path: string;
}

/** Result of a scanner call: readings plus a reason when it failed. */
export interface WifiScanResults {
  SSIDs: WifiResults[];
  /** "" when it worked, else an explanation for the UI */
  reason: string;
}

/** One row of the points table, formatted for display. */
export interface PointsRowCells {
  id: string;
  label: string;
  enabled: string;
  x: string;
  y: string;
  signalPercent: string;
  rssi: string;
  noise: string;
  snr: string;
  ssid: string;
  bssid: string;
  accessPoint: string;
  channel: string;
  band: string;
  width: string;
  txRate: string;
  phyMode: string;
  security: string;
  tcpDown: string;
  tcpUp: string;
  udpDown: string;
  udpUp: string;
  jitter: string;
  lost: string;
  measuredAt: string;
}

/** A copy-settings part name (survey-ops.ts COPY_PART_NAMES). */
export type CopyPart = 'speed' | 'apNames' | 'heatmapLook';
