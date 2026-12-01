/**
 * Format.ets - the small formatting helpers shared by the tabs, plus the
 * access point name matching. Ported from src/lib/utils.ts, point-label.ts,
 * access-points.ts and apName.ts.
 */
import { AccessPoint, ApMapping, MeasuredBssid, NearbyNetwork, SurveyPoint, WifiResults } from './Types';

export function toMbps(value: number): string {
  return (value / 1000000).toFixed(2);
}

export function rssiToPercentage(rssi: number): number {
  if (rssi === 0) {
    return 0;
  }
  if (rssi <= -100) {
    return 0;
  }
  if (rssi >= -40) {
    return 100;
  }
  return Math.round(((rssi + 100) / 60) * 100);
}

export function percentageToRssi(percentage: number): number {
  return Math.round(-100 + (percentage / 100) * 60);
}

/** The RSSI to store for a measurement: the average dBm readings. */
export function averageRssi(rssis: number[], strength: number): number {
  if (rssis.length === 0) {
    return percentageToRssi(strength);
  }
  for (const r of rssis) {
    if (!r) {
      return percentageToRssi(strength);
    }
  }
  let sum: number = 0;
  for (const r of rssis) {
    sum += r;
  }
  return Math.round(sum / rssis.length);
}

/** A usable noise reading in dBm: a finite negative number, else null. */
export function validNoise(noise: number | null | undefined): number | null {
  if (noise === null || noise === undefined) {
    return null;
  }
  if (!Number.isFinite(noise) || noise >= 0) {
    return null;
  }
  return noise;
}

/** The noise floor to store: the average of the readings that have one. */
export function averageNoise(noises: (number | null | undefined)[]): number | null {
  const valid: number[] = [];
  for (const n of noises) {
    const v: number | null = validNoise(n);
    if (v !== null) {
      valid.push(v);
    }
  }
  if (valid.length === 0) {
    return null;
  }
  let sum: number = 0;
  for (const v of valid) {
    sum += v;
  }
  return Math.round(sum / valid.length);
}

/** Signal-to-noise ratio in dB (RSSI - noise), or null when unknown. */
export function snrOf(wifi: WifiResults | null | undefined): number | null {
  if (wifi === null || wifi === undefined) {
    return null;
  }
  const noise: number | null = validNoise(wifi.noise);
  if (noise === null || !wifi.rssi || !Number.isFinite(wifi.rssi)) {
    return null;
  }
  return wifi.rssi - noise;
}

/**
 * Format a value according to its "natural type":
 *  signalStrength: "78%" or "78 dBm"
 *  snr: "24 dB"
 *  throughput: "123.45 Mbps"
 *  jitter: "0.1234 ms"
 *  other numbers: their value
 */
export function metricFormatter(
  value: number,
  metric: string,
  testType: string,
  showSignalStrengthAsPercentage: boolean,
): string {
  if (metric === 'snr' || testType === 'snr') {
    return `${Math.round(value)} dB`;
  }
  if (metric === 'signalStrength') {
    return showSignalStrengthAsPercentage
      ? `${Math.round(value)}%`
      : `${Math.round(value)} dBm`;
  }
  if (testType === 'bitsPerSecond') {
    return `${toMbps(value)} Mbps`;
  }
  if (testType === 'jitterMs') {
    return `${value.toFixed(4)} ms`;
  }
  if (testType === 'lostPackets' || testType === 'retransmits' ||
    testType === 'packetsReceived') {
    return Math.round(value).toString();
  }
  return value.toFixed(2);
}

/** "1.5" style value for controls. */
export function formatNumber(value: number, digits: number): string {
  return value.toFixed(digits);
}

/** "150%" */
export function formatZoom(zoom: number): string {
  return `${Math.round(zoom * 100)}%`;
}

/** The point's display name: its label, else its id. */
export function pointName(pointId: string, label: string | undefined): string {
  if (label !== undefined) {
    const trimmed: string = label.trim();
    if (trimmed !== '') {
      return trimmed;
    }
  }
  return pointId;
}

/* ---------- MAC addresses and access point names ---------- */

/** "0123456789ab" -> "01-23-45-67-89-AB" */
export function formatMacAddress(macAddress: string): string {
  if (macAddress.indexOf('redacted') !== -1) {
    return macAddress;
  }
  let out: string = '';
  for (let i = 0; i < macAddress.length; i += 2) {
    if (i > 0) {
      out += '-';
    }
    out += macAddress.substring(i, i + 2);
  }
  return out.toUpperCase();
}

/** Remove punctuation ("-", ":") and lower-case. */
export function normalizeMacAddress(macAddress: string): string {
  return macAddress.replace(/[:-]/g, '').toLowerCase();
}

export function isValidMacAddress(macAddress: string): boolean {
  const cleaned: string = normalizeMacAddress(macAddress);
  if (cleaned === '000000000000') {
    return false;
  }
  return /^[0-9a-f]{12}$/.test(cleaned);
}

function normalizePattern(pattern: string): string {
  return normalizeMacAddress(pattern.trim());
}

/** "aa:bb:cc:dd:ee:*" style prefixes: 1 to 11 hex digits then "*". */
export function isApPrefix(pattern: string): boolean {
  return /^[0-9a-f]{1,11}\*$/.test(normalizePattern(pattern));
}

export function isValidApPattern(pattern: string): boolean {
  return isValidMacAddress(pattern.trim()) || isApPrefix(pattern);
}

/** "9E-05-D6-96-E8-30" or "9E-05-D6-96-E8-*" for display. */
export function formatApPattern(pattern: string): string {
  const normalized: string = normalizePattern(pattern);
  if (!normalized.endsWith('*')) {
    return formatMacAddress(normalized);
  }
  const body: string = normalized.substring(0, normalized.length - 1).toUpperCase();
  const groups: string[] = [];
  for (let i = 0; i < body.length; i += 2) {
    groups.push(body.substring(i, i + 2));
  }
  groups.push('*');
  return groups.join('-');
}

/** Name of the access point for a BSSID, or undefined if none matches. */
export function apNameFor(bssid: string | undefined, apMapping: ApMapping[] | undefined): string | undefined {
  if (bssid === undefined || bssid === '' || apMapping === undefined || apMapping.length === 0) {
    return undefined;
  }
  const target: string = normalizeMacAddress(bssid);
  let bestName: string | undefined = undefined;
  let bestLength: number = 0;
  for (const ap of apMapping) {
    const pattern: string = normalizePattern(ap.macAddress !== undefined ? ap.macAddress : '');
    if (pattern === '') {
      continue;
    }
    if (pattern === target) {
      return ap.apName;
    }
    if (!pattern.endsWith('*')) {
      continue;
    }
    const prefix: string = pattern.substring(0, pattern.length - 1);
    if (prefix !== '' && target.startsWith(prefix) && prefix.length > bestLength) {
      bestName = ap.apName;
      bestLength = prefix.length;
    }
  }
  return bestName;
}

/** Muted hues the access point chips cycle through. */
export const AP_HUES: number[] = [150, 205, 32, 270, 345, 180, 55, 230];

/** What identifies an access point: its name, else its normalized BSSID. */
export function apKeyFor(bssid: string | undefined, apMapping: ApMapping[] | undefined): string {
  const name: string | undefined = apNameFor(bssid, apMapping);
  if (name !== undefined) {
    return name;
  }
  return bssid !== undefined ? normalizeMacAddress(bssid) : '';
}

/** A hue per access point seen in a survey: same AP, same colour. */
export function apHues(bssids: (string | undefined)[], apMapping: ApMapping[] | undefined): Map<string, number> {
  const keys: string[] = [];
  for (const b of bssids) {
    const key: string = apKeyFor(b, apMapping);
    if (key !== '' && keys.indexOf(key) === -1) {
      keys.push(key);
    }
  }
  keys.sort();
  const out: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < keys.length; i++) {
    out.set(keys[i], AP_HUES[i % AP_HUES.length]);
  }
  return out;
}

/**
 * The access points a survey heard, as the marker's panel lists them.
 *
 * Ported from the web app's `measured()` closure in Floorplan.tsx, which is
 * what feeds "Measured from this access point": every BSSID that a point
 * measured or a scan nearby heard, with the bands it was seen on, how many
 * points measured it, how many only heard it, and the plan distance to the
 * nearest point that heard it.
 *
 * Ordering is upstream's too: the marker's own names first, then nearest
 * first, then by BSSID - so ticking one moves it to the top of the list.
 */
export function measuredFromMarker(
  marker: AccessPoint,
  points: SurveyPoint[],
  mapping: ApMapping[] | undefined,
): MeasuredBssid[] {
  const trimmed: string = marker.name.trim();
  const own: string = trimmed === '' ? 'Access point' : trimmed;
  const byBssid = new Map<string, MeasuredBssid>();
  const latest = new Map<string, number>();
  const bandSets = new Map<string, Set<number>>();
  const ssids = new Set<string>();
  for (const point of points) {
    if (point.wifiData.ssid !== '') {
      ssids.add(point.wifiData.ssid);
    }
  }

  const entry = (bssid: string, distance: number): MeasuredBssid => {
    let found: MeasuredBssid | undefined = byBssid.get(bssid);
    if (found === undefined) {
      const name: string | undefined = apNameFor(bssid, mapping);
      found = {
        bssid: bssid,
        ssid: '',
        bands: [],
        points: 0,
        heard: 0,
        distance: distance,
        byPrefix: name !== undefined && !namesExactly(bssid, mapping),
      };
      if (name !== undefined) {
        found.name = name;
      }
      byBssid.set(bssid, found);
      latest.set(bssid, -Infinity);
      bandSets.set(bssid, new Set<number>());
    }
    return found;
  };

  for (const point of points) {
    const distance: number = Math.hypot(point.x - marker.x, point.y - marker.y);
    const bssid: string = normalizeMacAddress(point.wifiData.bssid);
    if (bssid !== '') {
      const found: MeasuredBssid = entry(bssid, distance);
      found.points++;
      found.distance = Math.min(found.distance, distance);
      if (point.wifiData.band !== 0) {
        const set: Set<number> | undefined = bandSets.get(bssid);
        if (set !== undefined) {
          set.add(point.wifiData.band);
        }
      }
      const seen: number | undefined = latest.get(bssid);
      if ((seen === undefined || point.timestamp >= seen) && point.wifiData.ssid !== '') {
        latest.set(bssid, point.timestamp);
        found.ssid = point.wifiData.ssid;
      }
    }
    const nearby: NearbyNetwork[] = point.nearby !== undefined ? point.nearby : [];
    for (const scan of nearby) {
      // only radios that either measured a point or share an SSID we saw:
      // otherwise every phone in the building would be listed
      if (!ssids.has(scan.ssid) && !byBssid.has(normalizeMacAddress(scan.bssid))) {
        continue;
      }
      const scanned: string = normalizeMacAddress(scan.bssid);
      const found: MeasuredBssid = entry(scanned, distance);
      found.heard++;
      found.distance = Math.min(found.distance, distance);
      if (scan.band !== 0) {
        const set: Set<number> | undefined = bandSets.get(scanned);
        if (set !== undefined) {
          set.add(scan.band);
        }
      }
      if (found.ssid === '') {
        found.ssid = scan.ssid;
      }
    }
  }

  const out: MeasuredBssid[] = [];
  for (const found of byBssid.values()) {
    const set: Set<number> | undefined = bandSets.get(found.bssid);
    const bands: number[] = set !== undefined ? Array.from(set) : [];
    bands.sort((a: number, b: number): number => a - b);
    const copy: MeasuredBssid = {
      bssid: found.bssid,
      ssid: found.ssid,
      bands: bands,
      points: found.points,
      heard: found.heard,
      distance: found.distance,
      byPrefix: found.byPrefix,
    };
    if (found.name !== undefined) {
      copy.name = found.name;
    }
    out.push(copy);
  }
  out.sort((a: MeasuredBssid, b: MeasuredBssid): number => {
    const ownA: number = a.name === own ? 1 : 0;
    const ownB: number = b.name === own ? 1 : 0;
    if (ownA !== ownB) {
      return ownB - ownA;
    }
    if (a.distance !== b.distance) {
      return a.distance - b.distance;
    }
    return a.bssid < b.bssid ? -1 : (a.bssid > b.bssid ? 1 : 0);
  });
  return out;
}

/** True when some mapping entry names this BSSID by its exact address. */
function namesExactly(bssid: string, mapping: ApMapping[] | undefined): boolean {
  if (mapping === undefined) {
    return false;
  }
  const target: string = normalizeMacAddress(bssid);
  for (const ap of mapping) {
    if (normalizeMacAddress(ap.macAddress !== undefined ? ap.macAddress : '') === target) {
      return true;
    }
  }
  return false;
}

/** A new marker at (x, y): the first free "AP_N" id. */
export function newAccessPoint(existing: AccessPoint[], x: number, y: number): AccessPoint {
  const used = new Set<string>();
  for (const ap of existing) {
    used.add(ap.id);
  }
  let n: number = 1;
  while (used.has(`AP_${n}`)) {
    n++;
  }
  const ap: AccessPoint = {
    id: `AP_${n}`,
    x: Math.round(x),
    y: Math.round(y),
    name: existing.length === 0 ? 'Access point' : `Access point ${n}`,
  };
  return ap;
}

/**
 * A date and time in the form the points table shows: "2026/10/25 18:00:00".
 *
 * The web app writes `new Date(ts).toLocaleString()` (PointsTable.tsx:351),
 * which is a locale call: in the browser it runs in (zh-CN) that prints
 * "2026/10/25 18:00:00" — year first, 24-hour clock. Calling toLocaleString()
 * here would instead follow the device locale, which on the acceptance tablet
 * is en-US and prints "10/25/2026, 6:00:00 PM": month first, 12-hour clock,
 * a comma and a different separator. The format is therefore spelled out, so
 * the column reads the same whatever the device is set to.
 */
export function formatDateTime(timestamp: number): string {
  if (!Number.isFinite(timestamp) || timestamp === 0) {
    return '—';
  }
  const d: Date = new Date(timestamp);
  const month: string = String(d.getMonth() + 1).padStart(2, '0');
  const day: string = String(d.getDate()).padStart(2, '0');
  const hours: string = String(d.getHours()).padStart(2, '0');
  const minutes: string = String(d.getMinutes()).padStart(2, '0');
  const seconds: string = String(d.getSeconds()).padStart(2, '0');
  return `${d.getFullYear()}/${month}/${day} ${hours}:${minutes}:${seconds}`;
}

/**
 * The locale the dates are written in: the interface language, not the
 * device's. The app's own language decides, so choosing English in Settings
 * also gives "Oct 25, 18:12" on a Chinese device (and the other way round).
 */
function uiLocale(): string {
  const lang: string = AppStorage.get<string>('lang') ?? 'zh';
  return lang === 'en' ? 'en-US' : 'zh-CN';
}

/**
 * The survey bar's "Last measured" stamp, as the web's `measuredAt` builds it:
 * the time alone when the reading is from today, else the date and the time,
 * with the year only when it is not this year.
 * e.g. "18:12", "10月25日, 18:12", "2025年12月31日, 18:12".
 */
export function measuredAt(timestamp: number): string {
  if (!Number.isFinite(timestamp) || timestamp === 0) {
    return '—';
  }
  const d: Date = new Date(timestamp);
  const now: Date = new Date();
  const locale: string = uiLocale();
  const timeOptions: Intl.DateTimeFormatOptions = {
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  };
  const time: string = new Intl.DateTimeFormat(locale, timeOptions).format(d);
  if (d.toDateString() === now.toDateString()) {
    return time;
  }
  const sameYear: boolean = d.getFullYear() === now.getFullYear();
  const dateOptions: Intl.DateTimeFormatOptions = {
    day: 'numeric',
    month: 'short',
    year: sameYear ? undefined : 'numeric',
  };
  const date: string = new Intl.DateTimeFormat(locale, dateOptions).format(d);
  return `${date}, ${time}`;
}

/** An ISO timestamp (UTC), as the CSV writes it. */
export function formatIsoDateTime(timestamp: number): string {
  return new Date(timestamp).toISOString();
}

/** "n point(s)" with the survey's plural rules. */
export function plural(count: number, singular: string, pluralForm: string): string {
  return count === 1 ? singular : pluralForm;
}
