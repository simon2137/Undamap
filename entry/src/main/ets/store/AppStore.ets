/**
 * AppStore.ets - the app's single source of truth for the UI, the way
 * GlobalSettings.tsx is for the web app: the current survey, the list of
 * floor plans and surveys, the theme, the active tab and any running
 * measurement. Changes are applied locally at once and written to the
 * survey file (settings changes debounced, points at once).
 */
import { resourceManager } from '@kit.LocalizationKit';
import {
  AccessPoint,
  ApMapping,
  AppStatus,
  CopyPart,
  HeatmapScale,
  IperfCommands,
  MeasurementJobStatus,
  NewSurveyPoint,
  SettingsPatch,
  SurveyDocument,
  SurveyPointPatch,
} from '../model/Types';
import { fill, t } from '../common/I18n';
import { SurveyStore, ReadResult, MutateResult, APP_VERSION } from './SurveyStore';
import {
  addPoint,
  applySettingsPatch,
  copySettings,
  deletePoints,
  setPointsEnabled,
  updatePoint,
  cloneSurvey,
} from '../model/SurveyOps';
import { defaultSurvey } from '../model/Defaults';
import { accessPointName } from '../model/Schema';
import { normalizeMacAddress } from '../model/Format';

export const DEFAULT_FLOORPLAN: string = 'Demo flat.png';
/** Settings changes are merged and written this long after the last one. */
const SETTINGS_DEBOUNCE_MS: number = 400;

export class AppStore {
  static doc: SurveyDocument | null = null;
  /** the floor plan the survey belongs to (its name) */
  static surveyName: string = '';
  static surveys: string[] = [];
  static media: string[] = [];
  static dark: boolean = false;
  static tab: number = 0;
  /** the running (or last) measurement, for the progress panel */
  static job: MeasurementJobStatus | null = null;
  static rev: number = 0;
  /** the measurement panel was dismissed (or auto-closed) */
  static jobDismissed: boolean = false;
  static toastText: string = '';
  static toastSeq: number = 0;
  static loading: boolean = false;
  static status: AppStatus = {
    version: APP_VERSION,
    nodeVersion: '',
    platform: 'harmonyos',
    osRelease: '',
    osName: 'HarmonyOS',
    podman: false,
    docker: false,
    mockMode: false,
    iperf3Version: null,
    dataDir: '',
    desktopApp: true,
    macosHelper: null,
  };

  private static pendingPatch: SettingsPatch | null = null;
  private static patchTimer: number = -1;

  /* ---------- change notification ---------- */

  static bump(): void {
    AppStore.rev += 1;
    AppStorage.setOrCreate<number>('rev', AppStore.rev);
  }

  static toast(message: string): void {
    AppStore.toastText = message;
    AppStore.toastSeq += 1;
    AppStorage.setOrCreate<string>('toastText', message);
    AppStorage.setOrCreate<number>('toastSeq', AppStore.toastSeq);
  }

  /* ---------- start-up ---------- */

  static init(res: resourceManager.ResourceManager): void {
    AppStore.media = [];
    SurveyStore.seedBundled(res);
    AppStore.media = SurveyStore.listMedia();
    AppStore.surveys = SurveyStore.listSurveys();
    AppStore.status.dataDir = SurveyStore.dataDir();
    const stored: string = AppStorage.get<string>('floorplanName') ?? '';
    let initial: string = stored;
    if (initial === '' || !SurveyStore.mediaExists(initial)) {
      initial = AppStore.media.indexOf(DEFAULT_FLOORPLAN) !== -1
        ? DEFAULT_FLOORPLAN
        : (AppStore.media.length > 0 ? AppStore.media[0] : '');
    }
    if (initial !== '') {
      AppStore.openSurvey(initial);
    }
    AppStore.loading = false;
    AppStore.bump();
  }

  /* ---------- surveys ---------- */

  /** Open the survey for a floor plan, creating it when it doesn't exist. */
  static openSurvey(floorPlan: string): void {
    if (floorPlan === '') {
      return;
    }
    const result: ReadResult = SurveyStore.read(floorPlan);
    if (result.error !== '') {
      AppStore.toast(result.error);
      return;
    }
    let doc: SurveyDocument | null = result.doc;
    if (doc === null) {
      const mutated: MutateResult = SurveyStore.mutate(floorPlan, (d: SurveyDocument): SurveyDocument => d);
      if (mutated.doc === null) {
        AppStore.toast(mutated.error);
        return;
      }
      doc = mutated.doc;
    } else {
      // older files gain today's defaults and the current meta on first open
      const mutated: MutateResult = SurveyStore.mutate(floorPlan, (d: SurveyDocument): SurveyDocument => d);
      if (mutated.doc !== null) {
        doc = mutated.doc;
      }
    }
    AppStore.surveyName = floorPlan;
    AppStore.doc = doc;
    AppStore.surveys = SurveyStore.listSurveys();
    AppStorage.setOrCreate<string>('floorplanName', floorPlan);
    AppStore.bump();
  }

  static reload(): void {
    if (AppStore.surveyName === '') {
      return;
    }
    const result: ReadResult = SurveyStore.read(AppStore.surveyName);
    if (result.doc !== null) {
      AppStore.doc = result.doc;
      AppStore.bump();
    }
  }

  /** Persist the current document through the store (meta stamped). */
  private static persist(fn: (doc: SurveyDocument) => SurveyDocument): void {
    if (AppStore.doc === null || AppStore.surveyName === '') {
      return;
    }
    const mutated: MutateResult = SurveyStore.mutate(AppStore.surveyName, fn);
    if (mutated.doc === null) {
      AppStore.toast(mutated.error);
      return;
    }
    AppStore.doc = mutated.doc;
    AppStore.surveys = SurveyStore.listSurveys();
    AppStore.bump();
  }

  /* ---------- settings ---------- */

  /**
   * Apply a settings patch locally at once, and write it (merged) after the
   * debounce, like GlobalSettings.tsx.
   */
  static patchSettings(patch: SettingsPatch): void {
    if (AppStore.doc === null) {
      return;
    }
    AppStore.doc = applySettingsPatch(AppStore.doc, patch);
    AppStore.bump();
    AppStore.pendingPatch = AppStore.mergePatch(AppStore.pendingPatch, patch);
    if (AppStore.patchTimer !== -1) {
      clearTimeout(AppStore.patchTimer);
    }
    AppStore.patchTimer = setTimeout((): void => {
      AppStore.patchTimer = -1;
      AppStore.flushSettings();
    }, SETTINGS_DEBOUNCE_MS);
  }

  /** Write any patch the debounce has not written yet. */
  static flushSettings(): void {
    const patch: SettingsPatch | null = AppStore.pendingPatch;
    AppStore.pendingPatch = null;
    if (patch === null || AppStore.doc === null) {
      return;
    }
    const saved: SettingsPatch = patch;
    AppStore.persist((doc: SurveyDocument): SurveyDocument => applySettingsPatch(doc, saved));
  }

  private static mergePatch(base: SettingsPatch | null, patch: SettingsPatch): SettingsPatch {
    const merged: SettingsPatch = {};
    if (base !== null) {
      AppStore.assignPatch(merged, base);
    }
    AppStore.assignPatch(merged, patch);
    return merged;
  }

  private static assignPatch(target: SettingsPatch, source: SettingsPatch): void {
    if (source.measureSpeed !== undefined) {
      target.measureSpeed = source.measureSpeed;
    }
    if (source.iperfServerAdrs !== undefined) {
      target.iperfServerAdrs = source.iperfServerAdrs;
    }
    if (source.testDuration !== undefined) {
      target.testDuration = source.testDuration;
    }
    if (source.udpTests !== undefined) {
      target.udpTests = source.udpTests;
    }
    if (source.scanNearby !== undefined) {
      target.scanNearby = source.scanNearby;
    }
    if (source.apMapping !== undefined) {
      target.apMapping = source.apMapping;
    }
    if (source.accessPoints !== undefined) {
      target.accessPoints = source.accessPoints;
    }
    if (source.dimensions !== undefined) {
      target.dimensions = source.dimensions;
    }
    if (source.radiusDivider !== undefined) {
      target.radiusDivider = source.radiusDivider;
    }
    if (source.maxOpacity !== undefined) {
      target.maxOpacity = source.maxOpacity;
    }
    if (source.minOpacity !== undefined) {
      target.minOpacity = source.minOpacity;
    }
    if (source.blur !== undefined) {
      target.blur = source.blur;
    }
    if (source.showPointValues !== undefined) {
      target.showPointValues = source.showPointValues;
    }
    if (source.pointValueScale !== undefined) {
      target.pointValueScale = source.pointValueScale;
    }
    if (source.pointValueOpacity !== undefined) {
      target.pointValueOpacity = source.pointValueOpacity;
    }
    if (source.pointValueColor !== undefined) {
      target.pointValueColor = source.pointValueColor;
    }
    if (source.gradient !== undefined) {
      target.gradient = source.gradient;
    }
    if (source.heatmapRanges !== undefined) {
      const ranges: Record<string, HeatmapScale | null> =
        target.heatmapRanges !== undefined ? target.heatmapRanges : {};
      for (const key of Object.keys(source.heatmapRanges)) {
        ranges[key] = source.heatmapRanges[key];
      }
      target.heatmapRanges = ranges;
    }
    if (source.iperfCommands !== undefined) {
      const commands: Partial<IperfCommands> =
        target.iperfCommands !== undefined ? target.iperfCommands : {};
      if (source.iperfCommands.tcpDownload !== undefined) {
        commands.tcpDownload = source.iperfCommands.tcpDownload;
      }
      if (source.iperfCommands.tcpUpload !== undefined) {
        commands.tcpUpload = source.iperfCommands.tcpUpload;
      }
      if (source.iperfCommands.udpDownload !== undefined) {
        commands.udpDownload = source.iperfCommands.udpDownload;
      }
      if (source.iperfCommands.udpUpload !== undefined) {
        commands.udpUpload = source.iperfCommands.udpUpload;
      }
      target.iperfCommands = commands;
    }
  }

  /* ---------- points ---------- */

  static addPoint(point: NewSurveyPoint): void {
    AppStore.persist((doc: SurveyDocument): SurveyDocument => addPoint(doc, point));
  }

  static updatePoint(id: string, patch: SurveyPointPatch): void {
    if (AppStore.doc === null) {
      return;
    }
    const next = updatePoint(AppStore.doc, id, patch);
    if (next === null) {
      return;
    }
    AppStore.doc = next;
    AppStore.bump();
    AppStore.persist((doc: SurveyDocument): SurveyDocument => {
      const updated = updatePoint(doc, id, patch);
      return updated !== null ? updated : doc;
    });
  }

  static deletePoints(ids: string[]): void {
    AppStore.persist((doc: SurveyDocument): SurveyDocument => deletePoints(doc, ids));
  }

  static setPointEnabled(id: string, enabled: boolean): void {
    AppStore.updatePoint(id, { isEnabled: enabled });
  }

  /** Switch many points on or off at once: one read-modify-write, not one per point. */
  static setPointsEnabled(ids: string[], enabled: boolean): void {
    AppStore.persist((doc: SurveyDocument): SurveyDocument => setPointsEnabled(doc, ids, enabled));
  }

  /* ---------- access points ---------- */

  static setAccessPoints(aps: AccessPoint[]): void {
    AppStore.patchSettings({ accessPoints: aps });
    AppStore.flushSettings();
  }

  /**
   * Tick or untick the radio a marker answers to, which is the web app's
   * `onLinkBssid`: the name goes into apMapping, so every point on that
   * radio starts showing the marker's name instead of its MAC address.
   *
   * Upstream removes any mapping for the same address first, so ticking a
   * radio twice leaves one entry, and unticking removes it again. Prefix
   * rules are left alone - they are Settings' business, not a marker's.
   */
  static linkBssid(markerId: string, bssid: string, linked: boolean): void {
    const doc: SurveyDocument | null = AppStore.doc;
    if (doc === null) {
      return;
    }
    let marker: AccessPoint | null = null;
    for (const ap of doc.accessPoints) {
      if (ap.id === markerId) {
        marker = ap;
      }
    }
    if (marker === null) {
      return;
    }
    const name: string = accessPointName(marker);
    const target: string = normalizeMacAddress(bssid);
    const mapping: ApMapping[] = [];
    for (const existing of doc.apMapping) {
      if (normalizeMacAddress(existing.macAddress.trim()) !== target) {
        mapping.push({ apName: existing.apName, macAddress: existing.macAddress });
      }
    }
    if (linked) {
      mapping.push({ apName: name, macAddress: target });
    }
    AppStore.patchSettings({ apMapping: mapping });
    AppStore.flushSettings();
  }

  /* ---------- floor plans ---------- */

  static refreshMedia(): void {
    AppStore.media = SurveyStore.listMedia();
    AppStore.bump();
  }

  /** Switch to another floor plan (its survey opens or is created). */
  static setFloorplan(name: string): void {
    AppStore.flushSettings();
    AppStore.openSurvey(name);
  }

  /** A new floor plan was uploaded: switch to it. */
  static uploadedFloorplan(name: string): void {
    AppStore.refreshMedia();
    AppStore.setFloorplan(name);
  }

  /** Delete the current floor plan: its survey and the image. */
  static deleteFloorplan(): void {
    if (AppStore.surveyName === '') {
      return;
    }
    SurveyStore.remove(AppStore.surveyName);
    SurveyStore.removeMedia(AppStore.surveyName);
    AppStore.doc = null;
    AppStore.surveyName = '';
    AppStore.surveys = SurveyStore.listSurveys();
    AppStore.media = SurveyStore.listMedia();
    const next: string = AppStore.media.length > 0 ? AppStore.media[0] : '';
    if (next !== '') {
      AppStore.openSurvey(next);
    } else {
      AppStore.bump();
    }
  }

  /* ---------- copy settings from another survey ---------- */

  static copySettingsFrom(from: string, parts: CopyPart[]): string {
    if (AppStore.doc === null) {
      return '';
    }
    if (from === AppStore.surveyName) {
      return t('Pick another survey to copy from');
    }
    const source: ReadResult = SurveyStore.read(from);
    if (source.doc === null) {
      return fill(t('There is no survey for "{name}"'), { 'name': from });
    }
    AppStore.persist((doc: SurveyDocument): SurveyDocument => copySettings(doc, source.doc as SurveyDocument, parts));
    return '';
  }

  /* ---------- theme ---------- */

  static setDark(dark: boolean): void {
    AppStore.dark = dark;
    AppStorage.setOrCreate<boolean>('dark', dark);
    AppStore.bump();
  }

  static setTab(tab: number): void {
    AppStore.tab = tab;
    AppStorage.setOrCreate<number>('tab', tab);
    AppStore.bump();
  }
}

