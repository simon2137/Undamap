/**
 * HeatmapModel.ets - which map shows what, the value a point contributes,
 * the colour scale of each map, and the interpolation the renderer performs.
 * Ported from src/lib/heatmap-grid.ts, heatmap-scale.ts and
 * radiusCalculations.ts.
 */
import { HeatmapPoint, HeatmapScale, IperfTestProperty, SurveyPoint, SurveyDocument } from './Types';
import { IDW_POWER, SNR_MAX, SNR_MIN } from './Defaults';
import { snrOf } from './Format';

/** Every map the Heat maps tab can draw, by its HeatmapKey (order matters). */
export const HEATMAP_KEYS: string[] = [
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

export interface ParsedHeatmapKey {
  metric: string;
  property: string;
}

export function parseHeatmapKey(key: string): ParsedHeatmapKey {
  if (key === 'signalStrength') {
    return { metric: 'signalStrength', property: 'signalStrength' };
  }
  if (key === 'snr') {
    return { metric: 'snr', property: 'snr' };
  }
  const dash: number = key.indexOf('-');
  return { metric: key.substring(0, dash), property: key.substring(dash + 1) };
}

export function heatmapKeyFor(metric: string, property: string): string {
  if (metric === 'signalStrength' || metric === 'snr') {
    return metric;
  }
  return `${metric}-${property}`;
}

/** Units of the values a map (and the colour scale controls) use. */
export function displayUnit(property: string): string {
  switch (property) {
    case 'signalStrength':
      return '%';
    case 'snr':
      return 'dB';
    case 'bitsPerSecond':
      return 'Mbps';
    case 'jitterMs':
      return 'ms';
    default:
      return 'count';
  }
}

/** Raw measurement (bits/s for throughput) to display units. */
export function toDisplayUnits(property: string, raw: number): number {
  return property === 'bitsPerSecond' ? raw / 1e6 : raw;
}

/** The raw measurement of a test property, or null when it isn't there. */
export function testValue(test: IperfTestProperty | null, property: string): number | null {
  if (test === null) {
    return null;
  }
  let value: number | null = null;
  switch (property) {
    case 'bitsPerSecond':
      value = test.bitsPerSecond;
      break;
    case 'retransmits':
      value = test.retransmits !== undefined ? test.retransmits : null;
      break;
    case 'jitterMs':
      value = test.jitterMs;
      break;
    case 'lostPackets':
      value = test.lostPackets;
      break;
    case 'packetsReceived':
      value = test.packetsReceived;
      break;
    default:
      value = null;
      break;
  }
  if (value === null || !Number.isFinite(value)) {
    return null;
  }
  return value;
}

/** The value a point contributes to a map, in raw units, or null. */
export function heatmapValue(point: SurveyPoint, metric: string, property: string): number | null {
  if (metric === 'signalStrength') {
    const v: number = point.wifiData.signalStrength;
    return Number.isFinite(v) ? v : null;
  }
  if (metric === 'snr') {
    return snrOf(point.wifiData);
  }
  let test: IperfTestProperty | null = null;
  switch (metric) {
    case 'tcpDownload':
      test = point.iperfData.tcpDownload;
      break;
    case 'tcpUpload':
      test = point.iperfData.tcpUpload;
      break;
    case 'udpDownload':
      test = point.iperfData.udpDownload;
      break;
    case 'udpUpload':
      test = point.iperfData.udpUpload;
      break;
    default:
      test = null;
      break;
  }
  return testValue(test, property);
}

/** The enabled points that have a value for this map, in raw units. */
export function heatmapPoints(points: SurveyPoint[], key: string): HeatmapPoint[] {
  const parsed: ParsedHeatmapKey = parseHeatmapKey(key);
  const out: HeatmapPoint[] = [];
  for (const p of points) {
    if (!p.isEnabled) {
      continue;
    }
    const value: number | null = heatmapValue(p, parsed.metric, parsed.property);
    if (value !== null) {
      out.push({ x: p.x, y: p.y, value: value });
    }
  }
  return out;
}

/** The automatic radius: from the bounding box and the point count. */
export function calculateRadiusByBoundingBox(points: SurveyPoint[]): number {
  if (points.length === 0) {
    return 30;
  }
  let minX: number = Number.POSITIVE_INFINITY;
  let maxX: number = Number.NEGATIVE_INFINITY;
  let minY: number = Number.POSITIVE_INFINITY;
  let maxY: number = Number.NEGATIVE_INFINITY;
  for (const point of points) {
    minX = Math.min(minX, point.x);
    maxX = Math.max(maxX, point.x);
    minY = Math.min(minY, point.y);
    maxY = Math.max(maxY, point.y);
  }
  const width: number = maxX - minX;
  const height: number = maxY - minY;
  const area: number = width * height;
  if (area === 0) {
    return 30;
  }
  return Math.sqrt(area / (points.length * Math.PI)) * 2;
}

export interface InfluenceRadius {
  radius: number;
  automatic: boolean;
}

/** The radius the Heat maps tab uses: the saved one, or the automatic one. */
export function influenceRadius(settings: SurveyDocument): InfluenceRadius {
  const divider: number | null = settings.radiusDivider;
  if (divider !== null && Number.isFinite(divider)) {
    return { radius: divider, automatic: false };
  }
  const enabled: SurveyPoint[] = [];
  for (const p of settings.surveyPoints) {
    if (p.isEnabled) {
      enabled.push(p);
    }
  }
  return { radius: Math.round(calculateRadiusByBoundingBox(enabled)), automatic: true };
}

/** Inverse-distance-weighted value at (x, y), as the fragment shader gets it. */
export function idwValueAt(
  points: HeatmapPoint[],
  x: number,
  y: number,
  radius: number,
  power: number,
): number | null {
  const radiusSq: number = radius * radius;
  let weightedSum: number = 0;
  let weightTotal: number = 0;
  for (const p of points) {
    const dx: number = x - p.x;
    const dy: number = y - p.y;
    const distSq: number = dx * dx + dy * dy;
    if (distSq < 1e-6) {
      return p.value;
    }
    if (distSq > radiusSq) {
      continue;
    }
    const weight: number = 1 / Math.pow(distSq, power * 0.5);
    weightedSum += weight * p.value;
    weightTotal += weight;
  }
  return weightTotal === 0 ? null : weightedSum / weightTotal;
}

export const IDW_POWER_DEFAULT: number = IDW_POWER;

function rawFactor(property: string): number {
  return property === 'bitsPerSecond' ? 1e6 : 1;
}

/** Is this saved scale usable for that map? */
export function isValidHeatmapRange(scale: HeatmapScale | null, property: string): boolean {
  if (scale === null) {
    return false;
  }
  if (!Number.isFinite(scale.min) || !Number.isFinite(scale.max)) {
    return false;
  }
  if (scale.min < 0 || scale.max <= scale.min) {
    return false;
  }
  if (property === 'signalStrength' && scale.max > 100) {
    return false;
  }
  const factor: number = rawFactor(property);
  const rawMin: number = scale.min * factor;
  const rawMax: number = scale.max * factor;
  return Number.isFinite(rawMin) && Number.isFinite(rawMax) && rawMax > rawMin;
}

export interface HeatmapRange {
  min: number;
  max: number;
}

/** Return raw measurement units for both the renderer and the legend. */
export function resolveHeatmapRange(
  property: string,
  values: number[],
  scale: HeatmapScale | undefined,
): HeatmapRange {
  if (scale !== undefined && scale.enabled && isValidHeatmapRange(scale, property)) {
    const factor: number = rawFactor(property);
    return { min: scale.min * factor, max: scale.max * factor };
  }
  if (property === 'signalStrength') {
    return { min: 0, max: 100 };
  }
  if (property === 'snr') {
    return { min: SNR_MIN, max: SNR_MAX };
  }
  let max: number = 0;
  for (const value of values) {
    if (Number.isFinite(value)) {
      max = Math.max(max, value);
    }
  }
  return { min: 0, max: max > 0 ? max : 1 };
}

/** Convert an automatic raw range to the units used by scale controls. */
export function toDisplayRange(property: string, range: HeatmapRange): HeatmapRange {
  const factor: number = rawFactor(property);
  return { min: range.min / factor, max: range.max / factor };
}

/** Why a saved scale isn't valid for its map, or "". */
export function heatmapScaleProblem(key: string, scale: HeatmapScale | null): string {
  const property: string = parseHeatmapKey(key).property;
  if (scale !== null && isValidHeatmapRange(scale, property)) {
    return '';
  }
  const tail: string = property === 'signalStrength'
    ? ' <= 100 (percent)'
    : ', in display units (Mbps, ms, counts or dB)';
  return `must be { min, max, enabled } with 0 <= min < max${tail}`;
}

/** A map's own heatmapRanges entry, or undefined. */
export function savedScale(doc: SurveyDocument, key: string): HeatmapScale | undefined {
  const ranges: Record<string, HeatmapScale> = doc.heatmapRanges;
  return Object.keys(ranges).indexOf(key) !== -1 ? ranges[key] : undefined;
}
