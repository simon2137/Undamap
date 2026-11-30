/**
 * SurveyStore.ets - the only code that reads or writes the survey files and
 * the floor plan images. Ported from src/lib/survey-store.ts and
 * src/lib/server-init.ts.
 *
 * Where the web app has data/surveys and data/media under the working
 * directory, this app keeps them in its own files directory:
 *
 *   <filesDir>/surveys/<sanitized floor plan>.json
 *   <filesDir>/media/<floor plan image>
 *
 * The bundled demo floor plans and the demo survey are copied in once, and
 * never overwrite a file that is already there (so a user who edits or
 * deletes them keeps their choice).
 */
import { fileIo as fs } from '@kit.CoreFileKit';
import { resourceManager } from '@kit.LocalizationKit';
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  SurveyDocument,
  SurveyFileMeta,
  SurveyPoint,
  IperfResults,
  AccessPoint,
  ApMapping,
} from '../model/Types';
import {
  parseSurveyFile,
  sanitizeFilename,
  surveyFileName,
  surveyToJson,
} from '../model/Schema';
import { defaultSurvey } from '../model/Defaults';
import { cloneCommands, copySettings } from '../model/SurveyOps';
import { getLogger } from '../common/Log';
import { fill, t } from '../common/I18n';

const logger = getLogger('survey-store');

/** The version recorded in every file's meta (the ported web release). */
export const APP_VERSION: string = '1.0.0';
export const SURVEY_SCHEMA_VERSION: number = 2;

export interface ReadResult {
  doc: SurveyDocument | null;
  error: string;
}

export interface MutateResult {
  doc: SurveyDocument | null;
  error: string;
}

export interface NewSurveyResult {
  doc: SurveyDocument;
  speedSettingsFrom: string | undefined;
}

export class SurveyStore {
  private static filesDir: string = '';
  private static cacheDirPath: string = '';
  private static osName: string = 'HarmonyOS';
  private static seeded: boolean = false;

  static init(context: common.UIAbilityContext): void {
    if (SurveyStore.filesDir !== '') {
      return;
    }
    SurveyStore.filesDir = context.filesDir;
    SurveyStore.cacheDirPath = context.cacheDir;
    try {
      SurveyStore.osName = `${deviceInfo.marketName !== '' ? deviceInfo.marketName + ' ' : ''}HarmonyOS ${deviceInfo.osFullName}`;
    } catch (e) {
      SurveyStore.osName = 'HarmonyOS';
    }
    SurveyStore.ensureDirs();
  }

  static dataDir(): string {
    return SurveyStore.filesDir;
  }

  static surveysDir(): string {
    return `${SurveyStore.filesDir}/surveys`;
  }

  static cacheDir(): string {
    return SurveyStore.cacheDirPath !== '' ? SurveyStore.cacheDirPath : SurveyStore.filesDir;
  }

  static mediaDir(): string {
    return `${SurveyStore.filesDir}/media`;
  }

  static ensureDirs(): void {
    if (SurveyStore.filesDir === '') {
      return;
    }
    for (const dir of [SurveyStore.surveysDir(), SurveyStore.mediaDir()]) {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    }
  }

  /* ---------- one-time seeding of the bundled demo ---------- */

  static seedBundled(res: resourceManager.ResourceManager): void {
    if (SurveyStore.seeded) {
      return;
    }
    SurveyStore.seeded = true;
    try {
      SurveyStore.ensureDirs();
      const floorplans: string[] = ['Demo flat.png', 'House & Garage.jpg'];
      for (const name of floorplans) {
        const target: string = `${SurveyStore.mediaDir()}/${name}`;
        if (fs.accessSync(target)) {
          continue;
        }
        const data: Uint8Array = res.getRawFileContentSync(`floorplans/${name}`);
        SurveyStore.writeBytes(target, data);
        logger.info(`Seeded floor plan ${name}`);
      }
      const surveys: string[] = ['Demo_flat.png.json'];
      for (const name of surveys) {
        const target: string = `${SurveyStore.surveysDir()}/${name}`;
        if (fs.accessSync(target)) {
          continue;
        }
        const data: Uint8Array = res.getRawFileContentSync(`surveys/${name}`);
        SurveyStore.writeBytes(target, data);
        logger.info(`Seeded survey ${name}`);
      }
    } catch (e) {
      logger.warn(`Seeding the bundled demo failed: ${e instanceof Error ? e.message : String(e)}`);
    }
  }

  private static writeBytes(path: string, data: Uint8Array): void {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, data.buffer as ArrayBuffer);
    } finally {
      fs.closeSync(file);
    }
  }

  /* ---------- reading and writing one survey ---------- */

  static pathFor(floorPlan: string): string {
    return `${SurveyStore.surveysDir()}/${surveyFileName(floorPlan)}`;
  }

  /** The survey for a floor plan, or null if it has none. */
  static read(floorPlan: string): ReadResult {
    const path: string = SurveyStore.pathFor(floorPlan);
    if (!fs.accessSync(path)) {
      return { doc: null, error: '' };
    }
    let text: string = '';
    try {
      text = fs.readTextSync(path);
    } catch (e) {
      return { doc: null, error: fill(t('{name} could not be read'), { 'name': surveyFileName(floorPlan) }) };
    }
    return parseSurveyFile(text, floorPlan);
  }

  /** Write the survey, atomically: a temp file renamed over the old one. */
  static write(floorPlan: string, doc: SurveyDocument): void {
    SurveyStore.ensureDirs();
    const path: string = SurveyStore.pathFor(floorPlan);
    const tmp: string = `${path}.${Date.now()}.tmp`;
    const file = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      const text: string = surveyToJson(doc);
      fs.writeSync(file.fd, text);
    } finally {
      fs.closeSync(file);
    }
    if (fs.accessSync(path)) {
      fs.unlinkSync(path);
    }
    fs.renameSync(tmp, path);
  }

  /**
   * Change a survey and save it; returns what was saved. A survey that does
   * not exist yet starts from the defaults, with the speed settings of the
   * most recently saved other survey (like the web app's newSurvey()).
   */
  static mutate(floorPlan: string, fn: (doc: SurveyDocument) => SurveyDocument): MutateResult {
    const existing: ReadResult = SurveyStore.read(floorPlan);
    let current: SurveyDocument;
    let speedSettingsFrom: string | undefined = undefined;
    if (existing.error !== '') {
      return { doc: null, error: existing.error };
    }
    if (existing.doc !== null) {
      current = existing.doc;
    } else {
      const created = SurveyStore.newSurvey(floorPlan);
      current = created.doc;
      speedSettingsFrom = created.speedSettingsFrom;
    }
    const changed: SurveyDocument = fn(current);
    const meta: SurveyFileMeta = {
      schemaVersion: SURVEY_SCHEMA_VERSION,
      appVersion: APP_VERSION,
      platform: 'harmonyos',
      osName: SurveyStore.osName,
      savedAt: new Date().toISOString(),
    };
    if (speedSettingsFrom !== undefined) {
      meta.speedSettingsFrom = speedSettingsFrom;
    }
    changed.meta = meta;
    // parse again: drops anything that isn't part of a survey, and keeps the
    // current meta so the old-file migrations can't run on today's data
    const text: string = surveyToJson(changed);
    const parsed = parseSurveyFile(text, floorPlan);
    if (parsed.doc === null) {
      return { doc: null, error: parsed.error };
    }
    SurveyStore.write(floorPlan, parsed.doc);
    return { doc: parsed.doc, error: '' };
  }

  /** The defaults, plus the speed settings of the newest other survey. */
  static newSurvey(floorPlan: string): NewSurveyResult {
    const fresh: SurveyDocument = defaultSurvey(floorPlan);
    const source: SurveyDocument | null = SurveyStore.lastSaved(floorPlan);
    if (source === null) {
      return { doc: fresh, speedSettingsFrom: undefined };
    }
    const next: SurveyDocument = copySettings(fresh, source, ['speed']);
    const changed: boolean = next.measureSpeed !== fresh.measureSpeed ||
      next.iperfServerAdrs !== fresh.iperfServerAdrs ||
      next.testDuration !== fresh.testDuration ||
      next.udpTests !== fresh.udpTests ||
      JSON.stringify(next.iperfCommands) !== JSON.stringify(fresh.iperfCommands);
    return {
      doc: next,
      speedSettingsFrom: changed ? source.floorplanImageName : undefined,
    };
  }

  /** The most recently saved survey other than `except`. */
  private static lastSaved(except: string): SurveyDocument | null {
    let best: SurveyDocument | null = null;
    let bestTime: string = '';
    for (const name of SurveyStore.listSurveys()) {
      if (sanitizeFilename(name) === sanitizeFilename(except)) {
        continue;
      }
      const result: ReadResult = SurveyStore.read(name);
      if (result.doc === null) {
        continue;
      }
      const savedAt: string = result.doc.meta !== undefined ? result.doc.meta.savedAt : '';
      if (best === null || savedAt > bestTime) {
        best = result.doc;
        bestTime = savedAt;
      }
    }
    return best;
  }

  static remove(floorPlan: string): void {
    const path: string = SurveyStore.pathFor(floorPlan);
    if (fs.accessSync(path)) {
      fs.unlinkSync(path);
    }
  }

  /** Every survey file's floor plan name, sorted. */
  static listSurveys(): string[] {
    SurveyStore.ensureDirs();
    const names: string[] = [];
    try {
      for (const file of fs.listFileSync(SurveyStore.surveysDir())) {
        if (file.endsWith('.json') && !file.endsWith('.tmp')) {
          names.push(file.substring(0, file.length - 5));
        }
      }
    } catch (e) {
      logger.warn(`Listing the surveys failed: ${e instanceof Error ? e.message : String(e)}`);
    }
    names.sort();
    return names;
  }

  /* ---------- floor plan images ---------- */

  static isImageFileName(name: string): boolean {
    return /\.(png|jpe?g|webp)$/i.test(name);
  }

  static listMedia(): string[] {
    SurveyStore.ensureDirs();
    const names: string[] = [];
    try {
      for (const file of fs.listFileSync(SurveyStore.mediaDir())) {
        if (SurveyStore.isImageFileName(file)) {
          names.push(file);
        }
      }
    } catch (e) {
      logger.warn(`Listing the floor plans failed: ${e instanceof Error ? e.message : String(e)}`);
    }
    names.sort();
    return names;
  }

  static mediaPath(name: string): string {
    return `${SurveyStore.mediaDir()}/${name}`;
  }

  static mediaExists(name: string): boolean {
    return fs.accessSync(SurveyStore.mediaPath(name));
  }

  /** Copy an image into the media directory; returns "" or a reason. */
  static addMedia(name: string, bytes: Uint8Array): string {
    const clean: string = name.replace(/[\/\\]/g, '_');
    const target: string = SurveyStore.mediaPath(clean);
    if (fs.accessSync(target)) {
      return fill(t('"{name}" already exists. Choose a different file name.'), { 'name': clean });
    }
    SurveyStore.writeBytes(target, bytes);
    return '';
  }

  static removeMedia(name: string): void {
    const path: string = SurveyStore.mediaPath(name);
    if (fs.accessSync(path)) {
      fs.unlinkSync(path);
    }
  }

  /* ---------- whole-document import/export ---------- */

  /** Export as the web app's JSON (a file the desktop app can import). */
  static exportJson(doc: SurveyDocument): string {
    return surveyToJson(doc);
  }
}
