/**
 * SurveyOps.ets - the changes made to a survey, as pure functions: apply a
 * settings patch, add, update and delete points, copy settings between
 * surveys. Ported from src/lib/survey-ops.ts (one implementation, used by
 * the UI and the store alike).
 */
import {
  AccessPoint,
  ApMapping,
  CopyPart,
  JsonValue,
  Dimensions,
  HeatmapScale,
  IperfCommands,
  NearbyNetwork,
  NewSurveyPoint,
  SettingsPatch,
  SurveyDocument,
  SurveyFileMeta,
  SurveyPoint,
  SurveyPointPatch,
} from './Types';

/** What "Copy settings from…" can copy from one survey to another. */
export function copyPartKeys(part: CopyPart): string[] {
  switch (part) {
    case 'speed':
      return [
        'measureSpeed', 'iperfServerAdrs', 'testDuration', 'udpTests', 'scanNearby', 'iperfCommands'
      ];
    case 'apNames':
      return ['apMapping'];
    default:
      return [
        'radiusDivider', 'maxOpacity', 'minOpacity', 'blur', 'showPointValues',
        'pointValueScale', 'pointValueOpacity', 'pointValueColor', 'gradient', 'heatmapRanges'
      ];
  }
}

export const COPY_PART_NAMES: CopyPart[] = ['speed', 'apNames', 'heatmapLook'];

/** The human label of each copy part, as the dialog shows it. */
export function copyPartTitle(part: CopyPart): string {
  switch (part) {
    case 'speed':
      return 'What to measure';
    case 'apNames':
      return 'Access point names';
    default:
      return 'Heat map look';
  }
}

/** A deep copy of a survey, so the store's copy and the UI's don't share. */
export function cloneSurvey(doc: SurveyDocument): SurveyDocument {
  const points: SurveyPoint[] = [];
  for (const point of doc.surveyPoints) {
    points.push(clonePoint(point));
  }
  const mappings: ApMapping[] = [];
  for (const mapping of doc.apMapping) {
    mappings.push({ apName: mapping.apName, macAddress: mapping.macAddress });
  }
  const aps: AccessPoint[] = [];
  for (const ap of doc.accessPoints) {
    const copy: AccessPoint = { id: ap.id, x: ap.x, y: ap.y, name: ap.name };
    if (ap.note !== undefined) {
      copy.note = ap.note;
    }
    if (ap.icon !== undefined) {
      copy.icon = ap.icon;
    }
    aps.push(copy);
  }
  const gradient: Record<string, string> = {};
  for (const key of Object.keys(doc.gradient)) {
    gradient[key] = doc.gradient[key];
  }
  const ranges = cloneRanges(doc.heatmapRanges);
  const commands = cloneCommands(doc.iperfCommands);
  const dimensions: Dimensions = { width: doc.dimensions.width, height: doc.dimensions.height };
  const copy: SurveyDocument = {
    surveyPoints: points,
    floorplanImageName: doc.floorplanImageName,
    floorplanImagePath: doc.floorplanImagePath,
    measureSpeed: doc.measureSpeed,
    iperfServerAdrs: doc.iperfServerAdrs,
    testDuration: doc.testDuration,
    udpTests: doc.udpTests,
    scanNearby: doc.scanNearby,
    apMapping: mappings,
    accessPoints: aps,
    nextPointNum: doc.nextPointNum,
    dimensions: dimensions,
    radiusDivider: doc.radiusDivider,
    maxOpacity: doc.maxOpacity,
    minOpacity: doc.minOpacity,
    blur: doc.blur,
    showPointValues: doc.showPointValues,
    pointValueScale: doc.pointValueScale,
    pointValueOpacity: doc.pointValueOpacity,
    pointValueColor: doc.pointValueColor,
    gradient: gradient,
    heatmapRanges: ranges,
    iperfCommands: commands,
  };
  if (doc.meta !== undefined) {
    const meta: SurveyFileMeta = {
      schemaVersion: doc.meta.schemaVersion,
      appVersion: doc.meta.appVersion,
      platform: doc.meta.platform,
      osName: doc.meta.osName,
      savedAt: doc.meta.savedAt,
    };
    if (doc.meta.speedSettingsFrom !== undefined) {
      meta.speedSettingsFrom = doc.meta.speedSettingsFrom;
    }
    copy.meta = meta;
  }
  return copy;
}

export function clonePoint(point: SurveyPoint): SurveyPoint {
  const copy: SurveyPoint = {
    x: point.x,
    y: point.y,
    id: point.id,
    wifiData: point.wifiData,
    iperfData: point.iperfData,
    timestamp: point.timestamp,
    isEnabled: point.isEnabled,
  };
  if (point.label !== undefined) {
    copy.label = point.label;
  }
  if (point.nearby !== undefined) {
    const nearby: NearbyNetwork[] = [];
    for (const n of point.nearby) {
      nearby.push({
        ssid: n.ssid,
        bssid: n.bssid,
        rssi: n.rssi,
        signalStrength: n.signalStrength,
        channel: n.channel,
        band: n.band,
        channelWidth: n.channelWidth,
      });
    }
    copy.nearby = nearby;
  }
  return copy;
}

export function cloneRanges(ranges: Record<string, HeatmapScale>): Record<string, HeatmapScale> {
  const out: Record<string, HeatmapScale> = {};
  for (const key of Object.keys(ranges)) {
    const scale = ranges[key];
    out[key] = { min: scale.min, max: scale.max, enabled: scale.enabled };
  }
  return out;
}

export function cloneCommands(commands: IperfCommands): IperfCommands {
  const out: IperfCommands = {
    tcpDownload: [],
    tcpUpload: [],
    udpDownload: [],
    udpUpload: [],
  };
  for (const a of commands.tcpDownload) {
    out.tcpDownload.push(a);
  }
  for (const a of commands.tcpUpload) {
    out.tcpUpload.push(a);
  }
  for (const a of commands.udpDownload) {
    out.udpDownload.push(a);
  }
  for (const a of commands.udpUpload) {
    out.udpUpload.push(a);
  }
  return out;
}

/** Apply a validated settings patch. */
export function applySettingsPatch(survey: SurveyDocument, patch: SettingsPatch): SurveyDocument {
  const next: SurveyDocument = cloneSurvey(survey);
  if (patch.measureSpeed !== undefined) {
    next.measureSpeed = patch.measureSpeed;
  }
  if (patch.iperfServerAdrs !== undefined) {
    next.iperfServerAdrs = patch.iperfServerAdrs;
  }
  if (patch.testDuration !== undefined) {
    next.testDuration = patch.testDuration;
  }
  if (patch.udpTests !== undefined) {
    next.udpTests = patch.udpTests;
  }
  if (patch.scanNearby !== undefined) {
    next.scanNearby = patch.scanNearby;
  }
  if (patch.apMapping !== undefined) {
    const mappings: ApMapping[] = [];
    for (const mapping of patch.apMapping) {
      mappings.push({ apName: mapping.apName, macAddress: mapping.macAddress });
    }
    next.apMapping = mappings;
  }
  if (patch.accessPoints !== undefined) {
    const aps: AccessPoint[] = [];
    for (const ap of patch.accessPoints) {
      const copy: AccessPoint = { id: ap.id, x: ap.x, y: ap.y, name: ap.name };
      if (ap.note !== undefined) {
        copy.note = ap.note;
      }
      aps.push(copy);
    }
    next.accessPoints = aps;
  }
  if (patch.dimensions !== undefined) {
    next.dimensions = { width: patch.dimensions.width, height: patch.dimensions.height };
  }
  if (patch.radiusDivider !== undefined) {
    next.radiusDivider = patch.radiusDivider;
  }
  if (patch.maxOpacity !== undefined) {
    next.maxOpacity = patch.maxOpacity;
  }
  if (patch.minOpacity !== undefined) {
    next.minOpacity = patch.minOpacity;
  }
  if (patch.blur !== undefined) {
    next.blur = patch.blur;
  }
  if (patch.showPointValues !== undefined) {
    next.showPointValues = patch.showPointValues;
  }
  if (patch.pointValueScale !== undefined) {
    next.pointValueScale = patch.pointValueScale;
  }
  if (patch.pointValueOpacity !== undefined) {
    next.pointValueOpacity = patch.pointValueOpacity;
  }
  if (patch.pointValueColor !== undefined) {
    next.pointValueColor = patch.pointValueColor;
  }
  if (patch.gradient !== undefined) {
    const gradient: Record<string, string> = {};
    for (const key of Object.keys(patch.gradient)) {
      gradient[key] = patch.gradient[key];
    }
    next.gradient = gradient;
  }
  if (patch.iperfCommands !== undefined) {
    const commands: IperfCommands = cloneCommands(next.iperfCommands);
    const partial = patch.iperfCommands;
    if (partial.tcpDownload !== undefined) {
      commands.tcpDownload = copyStrings(partial.tcpDownload);
    }
    if (partial.tcpUpload !== undefined) {
      commands.tcpUpload = copyStrings(partial.tcpUpload);
    }
    if (partial.udpDownload !== undefined) {
      commands.udpDownload = copyStrings(partial.udpDownload);
    }
    if (partial.udpUpload !== undefined) {
      commands.udpUpload = copyStrings(partial.udpUpload);
    }
    next.iperfCommands = commands;
  }
  if (patch.heatmapRanges !== undefined) {
    const ranges: Record<string, HeatmapScale> = cloneRanges(next.heatmapRanges);
    const merged: Record<string, HeatmapScale> = {};
    for (const key of Object.keys(ranges)) {
      const scale = patch.heatmapRanges[key];
      if (Object.keys(patch.heatmapRanges).indexOf(key) !== -1 && scale === null) {
        continue;
      }
      merged[key] = ranges[key];
    }
    for (const key of Object.keys(patch.heatmapRanges)) {
      const scale = patch.heatmapRanges[key];
      if (scale !== null) {
        merged[key] = { min: scale.min, max: scale.max, enabled: scale.enabled };
      }
    }
    next.heatmapRanges = merged;
  }
  return next;
}

function copyStrings(values: string[]): string[] {
  const out: string[] = [];
  for (const v of values) {
    out.push(v);
  }
  return out;
}

/**
 * Add a point. It keeps a given id that is free, else gets the next free
 * "Point_N" (never below nextPointNum, never one already used).
 */
export function addPoint(survey: SurveyDocument, point: NewSurveyPoint): SurveyDocument {
  const next: SurveyDocument = cloneSurvey(survey);
  const used = new Set<string>();
  for (const p of next.surveyPoints) {
    used.add(p.id);
  }
  let num: number = Math.max(1, next.nextPointNum);
  let id: string = point.id !== undefined && point.id !== '' && !used.has(point.id) ? point.id : '';
  if (id === '') {
    while (used.has(`Point_${num}`)) {
      num++;
    }
    id = `Point_${num}`;
  }
  const added: SurveyPoint = {
    x: point.x,
    y: point.y,
    id: id,
    wifiData: point.wifiData,
    iperfData: point.iperfData,
    timestamp: point.timestamp,
    isEnabled: point.isEnabled,
  };
  if (point.label !== undefined) {
    added.label = point.label;
  }
  if (point.nearby !== undefined) {
    const nearby: NearbyNetwork[] = [];
    for (const n of point.nearby) {
      nearby.push({
        ssid: n.ssid,
        bssid: n.bssid,
        rssi: n.rssi,
        signalStrength: n.signalStrength,
        channel: n.channel,
        band: n.band,
        channelWidth: n.channelWidth,
      });
    }
    added.nearby = nearby;
  }
  const points: SurveyPoint[] = [];
  for (const p of next.surveyPoints) {
    points.push(p);
  }
  points.push(added);
  next.surveyPoints = points;
  next.nextPointNum = num + 1;
  return next;
}

/** Change one point; returns null if there is no point with that id. */
export function updatePoint(
  survey: SurveyDocument,
  id: string,
  patch: SurveyPointPatch,
): SurveyDocument | null {
  let found: boolean = false;
  for (const p of survey.surveyPoints) {
    if (p.id === id) {
      found = true;
      break;
    }
  }
  if (!found) {
    return null;
  }
  const next: SurveyDocument = cloneSurvey(survey);
  const points: SurveyPoint[] = [];
  for (const p of next.surveyPoints) {
    if (p.id !== id) {
      points.push(p);
      continue;
    }
    const updated: SurveyPoint = {
      x: patch.x !== undefined ? patch.x : p.x,
      y: patch.y !== undefined ? patch.y : p.y,
      id: p.id,
      wifiData: patch.wifiData !== undefined ? patch.wifiData : p.wifiData,
      iperfData: patch.iperfData !== undefined ? patch.iperfData : p.iperfData,
      timestamp: patch.timestamp !== undefined ? patch.timestamp : p.timestamp,
      isEnabled: patch.isEnabled !== undefined ? patch.isEnabled : p.isEnabled,
    };
    if (patch.label !== undefined) {
      if (patch.label !== '') {
        updated.label = patch.label;
      }
    } else if (p.label !== undefined) {
      updated.label = p.label;
    }
    points.push(updated);
  }
  next.surveyPoints = points;
  return next;
}

/** Switch many points on or off at once: one save, not one per point. */
export function setPointsEnabled(survey: SurveyDocument, ids: string[], enabled: boolean): SurveyDocument {
  const next: SurveyDocument = cloneSurvey(survey);
  const targets = new Set<string>();
  for (const id of ids) {
    targets.add(id);
  }
  const points: SurveyPoint[] = [];
  for (const p of next.surveyPoints) {
    if (targets.has(p.id) && p.isEnabled !== enabled) {
      const updated: SurveyPoint = {
        x: p.x,
        y: p.y,
        id: p.id,
        wifiData: p.wifiData,
        iperfData: p.iperfData,
        timestamp: p.timestamp,
        isEnabled: enabled,
      };
      if (p.label !== undefined) {
        updated.label = p.label;
      }
      if (p.nearby !== undefined) {
        updated.nearby = p.nearby;
      }
      points.push(updated);
    } else {
      points.push(p);
    }
  }
  next.surveyPoints = points;
  return next;
}

/** Remove points by id; unknown ids are ignored. */
export function deletePoints(survey: SurveyDocument, ids: string[]): SurveyDocument {
  const next: SurveyDocument = cloneSurvey(survey);
  const gone = new Set<string>();
  for (const id of ids) {
    gone.add(id);
  }
  const points: SurveyPoint[] = [];
  for (const p of next.surveyPoints) {
    if (!gone.has(p.id)) {
      points.push(p);
    }
  }
  next.surveyPoints = points;
  return next;
}

function getField(doc: SurveyDocument, key: string): JsonValue | undefined {
  switch (key) {
    case 'measureSpeed':
      return doc.measureSpeed;
    case 'iperfServerAdrs':
      return doc.iperfServerAdrs;
    case 'testDuration':
      return doc.testDuration;
    case 'udpTests':
      return doc.udpTests;
    case 'scanNearby':
      return doc.scanNearby;
    case 'iperfCommands':
      return JSON.stringify(doc.iperfCommands);
    case 'apMapping':
      return JSON.stringify(doc.apMapping);
    case 'radiusDivider':
      return doc.radiusDivider;
    case 'maxOpacity':
      return doc.maxOpacity;
    case 'minOpacity':
      return doc.minOpacity;
    case 'blur':
      return doc.blur;
    case 'showPointValues':
      return doc.showPointValues;
    case 'pointValueScale':
      return doc.pointValueScale;
    case 'pointValueOpacity':
      return doc.pointValueOpacity;
    case 'pointValueColor':
      return doc.pointValueColor;
    case 'gradient':
      return JSON.stringify(doc.gradient);
    case 'heatmapRanges':
      return JSON.stringify(doc.heatmapRanges);
    default:
      return undefined;
  }
}

function setField(target: SurveyDocument, source: SurveyDocument, key: string): void {
  switch (key) {
    case 'measureSpeed':
      target.measureSpeed = source.measureSpeed;
      break;
    case 'iperfServerAdrs':
      target.iperfServerAdrs = source.iperfServerAdrs;
      break;
    case 'testDuration':
      target.testDuration = source.testDuration;
      break;
    case 'udpTests':
      target.udpTests = source.udpTests;
      break;
    case 'scanNearby':
      target.scanNearby = source.scanNearby;
      break;
    case 'iperfCommands':
      target.iperfCommands = cloneCommands(source.iperfCommands);
      break;
    case 'apMapping':
      const mappings: ApMapping[] = [];
      for (const m of source.apMapping) {
        mappings.push({ apName: m.apName, macAddress: m.macAddress });
      }
      target.apMapping = mappings;
      break;
    case 'radiusDivider':
      target.radiusDivider = source.radiusDivider;
      break;
    case 'maxOpacity':
      target.maxOpacity = source.maxOpacity;
      break;
    case 'minOpacity':
      target.minOpacity = source.minOpacity;
      break;
    case 'blur':
      target.blur = source.blur;
      break;
    case 'showPointValues':
      target.showPointValues = source.showPointValues;
      break;
    case 'pointValueScale':
      target.pointValueScale = source.pointValueScale;
      break;
    case 'pointValueOpacity':
      target.pointValueOpacity = source.pointValueOpacity;
      break;
    case 'pointValueColor':
      target.pointValueColor = source.pointValueColor;
      break;
    case 'gradient':
      const gradient: Record<string, string> = {};
      for (const k of Object.keys(source.gradient)) {
        gradient[k] = source.gradient[k];
      }
      target.gradient = gradient;
      break;
    case 'heatmapRanges':
      target.heatmapRanges = cloneRanges(source.heatmapRanges);
      break;
    default:
      break;
  }
}

/** `target` with the given parts of `source`'s settings (deep copies). */
export function copySettings(
  target: SurveyDocument,
  source: SurveyDocument,
  parts: CopyPart[],
): SurveyDocument {
  const next: SurveyDocument = cloneSurvey(target);
  for (const part of parts) {
    const keys: string[] = copyPartKeys(part);
    for (const key of keys) {
      setField(next, source, key);
    }
  }
  return next;
}

/** true if every setting in `part` is the same in both surveys. */
export function samePart(a: SurveyDocument, b: SurveyDocument, part: CopyPart): boolean {
  const keys: string[] = copyPartKeys(part);
  for (const key of keys) {
    const left: JsonValue | undefined = getField(a, key);
    const right: JsonValue | undefined = getField(b, key);
    if (JSON.stringify(left) !== JSON.stringify(right)) {
      return false;
    }
  }
  return true;
}
