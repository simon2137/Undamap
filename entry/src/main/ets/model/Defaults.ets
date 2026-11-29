/**
 * Defaults.ets - what a new survey starts with, and the constants the rest
 * of the app shares. Ported from src/lib/survey-defaults.ts, iperfUtils.ts
 * and the constant tables of src/lib/*.ts.
 */
import {
  Dimensions,
  Gradient,
  IperfCommands,
  IperfResults,
  SurveyDocument,
  WifiResults,
} from './Types';

/** Signal strength colours: green is good, yellow is usable, red is poor. */
export function defaultGradient(): Gradient {
  const g: Gradient = {};
  g['0'] = 'rgba(255, 0, 0, 0.6)'; // 0%, -100 dBm: poor
  g['0.37'] = 'rgba(255, 0, 0, 0.6)'; // 37%, -78 dBm
  g['0.4'] = 'rgba(255, 255, 0, 0.6)'; // 40%, -76 dBm: usable from here
  g['0.52'] = 'rgba(255, 255, 0, 0.6)'; // 52%, -69 dBm
  g['0.55'] = 'rgba(0, 255, 0, 0.6)'; // 55%, -67 dBm: good from here
  g['1'] = 'rgba(0, 255, 0, 0.6)'; // 100%, -40 dBm
  return g;
}

/** The default gradient of earlier versions, so old files get upgraded. */
export function previousDefaultGradients(): Gradient[] {
  const october: Gradient = {};
  october['0'] = 'rgba(255, 0, 0, 0.6)';
  october['0.45'] = 'rgba(255, 255, 0, 0.6)';
  october['0.5'] = 'rgba(0, 0, 255, 0.6)';
  october['0.6'] = 'rgba(0, 255, 255, 0.6)';
  october['0.75'] = 'rgba(0, 255, 0, 0.6)';
  october['0.9'] = 'rgba(0, 255, 0, 0.6)';
  october['1'] = 'rgba(0, 255, 0, 0.6)';

  const june: Gradient = {};
  june['0'] = 'rgba(255, 0, 0, 0.6)';
  june['0.35'] = 'rgba(255, 255, 0, 0.6)';
  june['0.4'] = 'rgba(0, 0, 255, 0.6)';
  june['0.6'] = 'rgba(0, 255, 255, 0.6)';
  june['0.9'] = 'rgba(0, 255, 0, 0.6)';
  june['1'] = 'rgba(0, 255, 0, 0.6)';
  return [october, june];
}

/** Stops as sorted "position colour" pairs, ignoring spacing in the colour. */
export function gradientKey(gradient: Gradient): string {
  const keys: string[] = Object.keys(gradient);
  const entries: string[] = [];
  for (const key of keys) {
    const stop: number = Number(key);
    const colour: string = gradient[key].replace(/\s+/g, '');
    entries.push(`${stop} ${colour}`);
  }
  // sort by numeric position
  entries.sort((a: string, b: string): number => {
    return Number(a.split(' ')[0]) - Number(b.split(' ')[0]);
  });
  return entries.join(';');
}

/** True if `gradient` is the default of an earlier version. */
export function isPreviousDefaultGradient(gradient: Gradient): boolean {
  const key: string = gradientKey(gradient);
  const previous: Gradient[] = previousDefaultGradients();
  for (const g of previous) {
    if (gradientKey(g) === key) {
      return true;
    }
  }
  return false;
}

/** Reading-label size as a percentage of the map's caption font. */
export const DEFAULT_POINT_VALUE_SCALE: number = 75;
/** Opacity of each reading label's background. */
export const DEFAULT_POINT_VALUE_OPACITY: number = 0.5;
/** Reading-label text colour (hex). */
export const DEFAULT_POINT_VALUE_COLOR: string = '#14181f';

/** A point's label can be this long (trimmed afterwards). */
export const POINT_LABEL_MAX: number = 60;
export const ACCESS_POINT_NAME_MAX: number = 60;
export const ACCESS_POINT_NOTE_MAX: number = 500;
export const ACCESS_POINTS_MAX: number = 100;
/** The version of the survey file format stamped into `meta`. */
export const SURVEY_SCHEMA_VERSION: number = 2;
/** The shader's weight falloff exponent. */
export const IDW_POWER: number = 3;
/** Automatic SNR range in dB. */
export const SNR_MIN: number = 0;
export const SNR_MAX: number = 50;
/** The iperf3 server port when the address doesn't name one. */
export const DEFAULT_IPERF_PORT: number = 5201;
/** A measurement is stopped after ten minutes. */
export const MEASUREMENT_TIMEOUT_MS: number = 600000;

export function emptyWifiResults(): WifiResults {
  const w: WifiResults = {
    ssid: '',
    bssid: '',
    rssi: 0,
    signalStrength: 0,
    channel: 0,
    band: 0,
    channelWidth: 0,
    txRate: 0,
    phyMode: '',
    security: '',
    currentSSID: false,
    strongestSSID: null,
  };
  return w;
}

/** A point's speed tests before any has run: all null (not measured). */
export function getDefaultIperfResults(): IperfResults {
  const r: IperfResults = {
    tcpDownload: null,
    tcpUpload: null,
    udpDownload: null,
    udpUpload: null,
  };
  return r;
}

export function defaultIperfCommands(): IperfCommands {
  const c: IperfCommands = {
    tcpDownload: [],
    tcpUpload: [],
    udpDownload: ['-b', '100M'],
    udpUpload: ['-b', '100M'],
  };
  return c;
}

/** URL the web app uses to load a floor plan image (kept for file parity). */
export function mediaUrlFor(name: string): string {
  return `/api/media/${encodeURIComponent(name)}`;
}

/** A complete new survey for a floor plan ("" if not known yet). */
export function defaultSurvey(floorPlan: string): SurveyDocument {
  const dimensions: Dimensions = { width: 100, height: 100 };
  const doc: SurveyDocument = {
    surveyPoints: [],
    floorplanImageName: floorPlan,
    floorplanImagePath: floorPlan ? mediaUrlFor(floorPlan) : '',
    measureSpeed: false, // new surveys measure signal only
    iperfServerAdrs: '',
    apMapping: [],
    accessPoints: [],
    testDuration: 5,
    udpTests: false, // TCP only: half the time per spot
    scanNearby: false, // one router at home needs no scan
    nextPointNum: 1,
    dimensions: dimensions,
    radiusDivider: null,
    maxOpacity: 0.7,
    minOpacity: 0.2,
    blur: 0.99,
    showPointValues: false,
    pointValueScale: DEFAULT_POINT_VALUE_SCALE,
    pointValueOpacity: DEFAULT_POINT_VALUE_OPACITY,
    pointValueColor: DEFAULT_POINT_VALUE_COLOR,
    gradient: defaultGradient(),
    heatmapRanges: {},
    iperfCommands: defaultIperfCommands(),
  };
  return doc;
}
