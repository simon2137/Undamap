/**
 * ExportActions.ets - the two exports of the Points tab, and the names the
 * files get. Ported from PointsTable.tsx:394-401 (CSV) and
 * ExportSurveyButton.tsx (JSON).
 *
 * Both are plain saves through the file picker: no server, no dialog of our
 * own. The name and the bytes are the contract (ui.md §5).
 */
import { common } from '@kit.AbilityKit';
import { saveTextFile } from '../common/Files';
import { surveyPointsToCsv } from '../model/Csv';
import { sanitizeFilename } from '../model/Schema';
import { ApMapping, SurveyDocument, SurveyPoint } from '../model/Types';
import { AppStore } from '../store/AppStore';
import { SurveyStore } from '../store/SurveyStore';

/**
 * The CSV name: the floor plan without its last extension, then
 * "-survey-points.csv", with "survey" when nothing is left
 * (ui.md §5.1: "Demo flat.png" -> "Demo flat-survey-points.csv", "" ->
 * "survey-survey-points.csv").
 */
export function surveyCsvFileName(floorPlan: string): string {
  const base: string = floorPlan.replace(/\.[^.]+$/, '');
  const name: string = base === '' ? 'survey' : base;
  return `${name}-survey-points.csv`;
}

/**
 * The JSON name: every character outside [A-Za-z0-9._-] becomes "_", then
 * ".json" (ui.md §5.2: "Demo flat.png" -> "Demo_flat.png.json" - the image
 * extension is kept, unlike in the CSV name).
 */
export function surveyJsonFileName(floorPlan: string): string {
  return `${sanitizeFilename(floorPlan)}.json`;
}

/**
 * Every point of the survey as CSV, in the order the survey stores them:
 * never filtered or sorted by the table (ui.md §5.1).
 */
export async function exportSurveyCsv(
  context: common.UIAbilityContext,
  floorPlan: string,
  points: SurveyPoint[],
  apMapping: ApMapping[],
): Promise<boolean> {
  const csv: string = surveyPointsToCsv(points, apMapping);
  return saveTextFile(context, surveyCsvFileName(floorPlan), csv, 'text/csv');
}

/**
 * The survey as the web app's JSON: points and settings, two-space indented,
 * under the survey's own file name (ui.md §5.2).
 */
export async function exportSurveyJson(context: common.UIAbilityContext): Promise<boolean> {
  const doc: SurveyDocument | null = AppStore.doc;
  if (doc === null || AppStore.surveyName === '') {
    AppStore.toast('Could not export the survey');
    return false;
  }
  const json: string = SurveyStore.exportJson(doc);
  return saveTextFile(context, surveyJsonFileName(AppStore.surveyName), json, 'application/json');
}
