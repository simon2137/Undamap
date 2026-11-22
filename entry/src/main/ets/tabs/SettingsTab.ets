/**
 * SettingsTab.ets - the Settings tab: Measurement (with the speed test),
 * This survey, the Advanced heading, Access point names and Usage counts.
 *
 * Ported from src/components/SettingsEditor.tsx. The web app's sudo password
 * row (macOS/Linux) has no counterpart here and is deliberately absent: the
 * device reads its own Wi-Fi signal and the speed test is a native client, so
 * there is no password to ask for.
 *
 * Content only: the shell adds the page header and the padding.
 */
import { common } from '@kit.AbilityKit';
import { sanitizeFilename } from '../model/Schema';
import { RADIUS_SM } from '../common/Theme';
import {
  AppButton,
  AppDivider,
  FormRow,
  palette,
  TEXT_BASE,
  TEXT_SM,
  TEXT_XS,
} from '../components/Ui';
import { AppStore } from '../store/AppStore';
import { ConfirmDialog } from '../components/ConfirmDialog';
import { SpeedSettings } from './SpeedSettings';
import { CopySettingsDialog } from './CopySettingsDialog';
import { ApNamesSection } from './ApNamesSection';
import { UsageCountsSection } from './UsageCountsSection';
import { exportSurveyJson } from './ExportActions';

const MONO_FONT: string = 'monospace';
/** lucide's Copy, the "Copy settings from…" trigger's icon. */
const COPY_PATH: string =
  'M9 9h11a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V10a1 1 0 0 1 1-1Z M15 9V5a1 1 0 0 0-1-1H4a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h5';
/** lucide's Download. */
const DOWNLOAD_PATH: string = 'M12 3v12 M7 10l5 5 5-5 M4 21h16';

const MEASUREMENT_DESCRIPTION: string =
  'What happens when you click the floor plan. The signal is always measured; speed is optional and needs a second computer. Each survey keeps its own choice.';
const SURVEY_DESCRIPTION: string =
  'Each floor plan keeps its own survey. Pick or upload a floor plan at the top of the page.';
const SURVEY_FILE_HINT: string =
  'Points and settings of this floor plan. Download it to keep a copy or share it.';
const COPY_HELP: string =
  "Copy the speed settings, access point names or heat map look of another floor plan's survey into this one. Points and the floor plan stay as they are.";
const DELETE_HINT: string = 'Removes the floor plan image and all its points.';

@Component
export struct SettingsTab {
  /** 0 light, 1 dark: a changed value re-renders the palette */
  @Prop theme: number = 0;

  @StorageLink('rev') rev: number = 0;

  @State private copyOpen: boolean = false;
  @State private deleteOpen: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text('')
        .width(0)
        .height(0)
        .visibility(Visibility.None)
        .id('rev-' + this.rev)
      Column({ space: 0 }) {
        this.measurementSection()
        AppDivider()
        this.surveySection()
        AppDivider()
        this.advancedHeading()
        ApNamesSection()
        AppDivider()
        UsageCountsSection()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      if (this.rev >= 0 && this.copyOpen) {
        CopySettingsDialog({
          visible: true,
          onClose: () => {
            this.copyOpen = false;
          },
        })
      }

      this.deleteDialog()
    }
    .width('100%')
  }

  /* ---------- Measurement ---------- */

  @Builder
  measurementSection() {
    Column({ space: 24 }) {
      Column({ space: 4 }) {
        Text('Measurement')
          .fontSize(TEXT_BASE)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(MEASUREMENT_DESCRIPTION)
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 20 }) {
        if (this.speedSettingsFrom() !== '') {
          Text(`Speed settings copied from ${this.speedSettingsFrom()}.`)
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
            .width('100%')
        }
        SpeedSettings()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: 0, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- This survey ---------- */

  @Builder
  surveySection() {
    Column({ space: 24 }) {
      Column({ space: 4 }) {
        Text('This survey')
          .fontSize(TEXT_BASE)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(SURVEY_DESCRIPTION)
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 20 }) {
        // row 1: the survey file
        Column({ space: 6 }) {
          FormRow({ label: 'Survey file'}) {
            this.surveyFileField()
          }
          Text(SURVEY_FILE_HINT)
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // row 2: settings from another survey
        FormRow({
          label: 'Settings from another survey',
          help: COPY_HELP}) {
          this.copySettingsField()
        }

        // row 3: delete
        Column({ space: 6 }) {
          FormRow({ label: 'Delete'}) {
            this.deleteField()
          }
          Text(DELETE_HINT)
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: 24, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- the three "This survey" controls ---------- */

  @Builder
  surveyFileField() {
    Row({ space: 12 }) {
      Text(this.surveyPath())
        .fontSize(TEXT_XS)
        .fontColor(palette().mutedForeground)
        .fontFamily(MONO_FONT)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      AppButton({
        label: 'Download',
        variant: 'outline',
        small: true,
        iconPath: DOWNLOAD_PATH,
        onTap: () => {
          this.exportSurvey();
        },
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  copySettingsField() {
    Row() {
      AppButton({
        label: 'Copy settings from…',
        variant: 'outline',
        small: true,
        iconPath: COPY_PATH,
        onTap: () => {
          this.copyOpen = true;
        },
      })
    }
    .width('100%')
  }

  @Builder
  deleteField() {
    Row() {
      AppButton({
        label: 'Delete this floor plan',
        variant: 'destructive',
        small: true,
        iconSymbol: 'sys.symbol.trash',
        onTap: () => {
          this.deleteOpen = true;
        },
      })
    }
    .width('100%')
  }

  /* ---------- the Advanced heading ---------- */
  @Builder
  advancedHeading() {
    Column({ space: 0 }) {
      Text('Advanced')
        .fontSize(TEXT_SM)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().mutedForeground)
        .textCase(TextCase.UpperCase)
        .letterSpacing(1)
        .width('100%')
        .padding({ top: 24, bottom: 12 })
      AppDivider()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- the delete confirmation ---------- */

  @Builder
  deleteDialog() {
    ConfirmDialog({
      visible: this.deleteOpen,
      title: `Delete "${this.floorplan()}"?`,
      body: this.deleteDescription(),
      confirmLabel: 'Delete floor plan',
      destructive: true,
      onConfirm: () => {
        this.confirmDelete();
      },
      onCancel: () => {
        this.deleteOpen = false;
      },
    })
  }

  /* ---------- values ---------- */

  private floorplan(): string {
    const doc = AppStore.doc;
    if (doc !== null && doc.floorplanImageName !== '') {
      return doc.floorplanImageName;
    }
    return AppStore.surveyName;
  }

  private speedSettingsFrom(): string {
    const doc = AppStore.doc;
    if (doc === null || doc.meta === undefined) {
      return '';
    }
    const from: string | undefined = doc.meta.speedSettingsFrom;
    return from !== undefined ? from : '';
  }

  /** Where the survey for this floor plan is saved. */
  private surveyPath(): string {
    const name: string = this.floorplan();
    if (name === '') {
      return '';
    }
    const file: string = `${sanitizeFilename(name)}.json`;
    const dir: string = AppStore.status.dataDir;
    if (dir === '') {
      return `data/surveys/${file}`;
    }
    return `${dir}/surveys/${file}`;
  }

  private deleteDescription(): string {
    const doc = AppStore.doc;
    const count: number = doc !== null ? doc.surveyPoints.length : 0;
    if (count > 0) {
      const points: string = count === 1 ? 'point' : 'points';
      return `This removes the image and its ${count} survey ${points}. This cannot be undone.`;
    }
    return 'This removes the image and its (empty) survey file.';
  }

  /* ---------- actions ---------- */

  /** Save the survey as a JSON file the desktop app can import. */
  private exportSurvey(): void {
    if (AppStore.doc === null) {
      AppStore.toast('Nothing is saved for this floor plan yet.');
      return;
    }
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    exportSurveyJson(context).catch(() => {
      AppStore.toast('Could not export the survey');
    });
  }

  private confirmDelete(): void {
    const name: string = this.floorplan();
    this.deleteOpen = false;
    if (name === '') {
      return;
    }
    AppStore.flushSettings();
    AppStore.deleteFloorplan();
    AppStore.toast(`Floor plan deleted: ${name}`);
  }
}
