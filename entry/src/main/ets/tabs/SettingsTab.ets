/**
 * SettingsTab.ets - the Settings tab: Measurement (with the speed test),
 * This survey, the Advanced heading and Access point names.
 *
 * Ported from src/components/SettingsEditor.tsx. The web app's sudo password
 * row (macOS/Linux) has no counterpart here and is deliberately absent: the
 * device reads its own Wi-Fi signal and the speed test is a native client, so
 * there is no password to ask for.
 *
 * Usage counts is also absent: the port has no telemetry sender, so the
 * section only held a switch that changed nothing.
 *
 * Content only: the shell adds the page header and the padding.
 */
import { common } from '@kit.AbilityKit';
import { sanitizeFilename } from '../model/Schema';
import { RADIUS_MD, withAlpha } from '../common/Theme';
import {
  AppButton,
  AppDivider,
  FormRow,
  FormSection,
  palette,
  TEXT_SM,
  TEXT_XS,
} from '../components/Ui';
import { AppStore } from '../store/AppStore';
import { ConfirmDialog } from '../components/ConfirmDialog';
import { SpeedSettings } from './SpeedSettings';
import { CopySettingsDialog } from './CopySettingsDialog';
import { ApNamesSection } from './ApNamesSection';
import { exportSurveyJson } from './ExportActions';
import { COPY, DOWNLOAD, TRASH_2 } from '../common/Icons';
import { Lang, currentLang, fill, setLang, t } from '../common/I18n';

const MONO_FONT: string = 'monospace';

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
  /** the interface language: changing it rebuilds the shell */
  @StorageLink('lang') lang: string = 'zh';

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
        this.surveySection()
        this.languageSection()
        this.advancedHeading()
        ApNamesSection()
      }
      // The web app centres the settings in a max-w-5xl (1024px) column.
      .constraintSize({ maxWidth: 1024 })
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
    FormSection({
      title: t('Measurement'),
      description: t(MEASUREMENT_DESCRIPTION),
      first: true,
    }) {
      if (this.speedSettingsFrom() !== '') {
        Text(fill(t('Speed settings copied from {name}.'), { 'name': this.speedSettingsFrom() }))
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .width('100%')
      }
      SpeedSettings()
    }
  }

  /* ---------- This survey ---------- */

  @Builder
  surveySection() {
    FormSection({
      title: t('This survey'),
      description: t(SURVEY_DESCRIPTION),
    }) {
      // row 1: the survey file
      Column({ space: 6 }) {
        FormRow({ label: t('Survey file')}) {
          this.surveyFileField()
        }
        Text(t(SURVEY_FILE_HINT))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // row 2: settings from another survey
      FormRow({
        label: t('Settings from another survey'),
        help: t(COPY_HELP)}) {
        this.copySettingsField()
      }

      // row 3: delete
      Column({ space: 6 }) {
        FormRow({ label: t('Delete')}) {
          this.deleteField()
        }
        Text(t(DELETE_HINT))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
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
        label: t('Download'),
        variant: 'outline',
        small: true,
        iconPath: DOWNLOAD,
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
        label: t('Copy settings from…'),
        variant: 'outline',
        small: true,
        iconPath: COPY,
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
        label: t('Delete this floor plan'),
        // the web's DeleteFloorplanButton is variant="outline" size="sm"; only
        // the confirmation dialog's own button is destructive
        variant: 'outline',
        small: true,
        iconPath: TRASH_2,
        onTap: () => {
          this.deleteOpen = true;
        },
      })
    }
    .width('100%')
  }

  /* ---------- language ---------- */

  @Builder
  languageSection() {
    FormSection({
      title: t('Language'),
      description: t('The language of this app. Simplified Chinese is the default.'),
    }) {
      Column({ space: 8 }) {
        this.languageOption('zh', '简体中文', 'Simplified Chinese')
        this.languageOption('en', 'English', 'English')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  languageOption(code: string, nativeName: string, englishName: string) {
    Row({ space: 12 }) {
      Stack() {
        Circle()
          .width(16)
          .height(16)
          .fill(this.isLang(code) ? palette().brand : '#00000000')
          .stroke(this.isLang(code) ? palette().brand : palette().input)
          .strokeWidth(1)
        if (this.isLang(code)) {
          Circle()
            .width(6)
            .height(6)
            .fill('#FFFFFF')
        }
      }
      .width(16)
      .height(16)

      Column({ space: 2 }) {
        Text(nativeName)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        if (nativeName !== englishName) {
          Text(t(englishName))
            .fontSize(TEXT_XS)
            .fontColor(palette().mutedForeground)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ maxWidth: 384 })
    .padding(12)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.isLang(code) ? withAlpha(palette().brandSoft, 0.6) : palette().surface)
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(this.isLang(code) ? palette().brand : palette().border)
    .onClick(() => {
      this.chooseLang(code);
    })
  }

  private isLang(code: string): boolean {
    return this.lang === code;
  }

  private chooseLang(code: string): void {
    const next: Lang = code === 'en' ? 'en' : 'zh';
    if (next === currentLang()) {
      return;
    }
    setLang(next);
  }

  /* ---------- the Advanced heading ---------- */
  @Builder
  advancedHeading() {
    Column({ space: 0 }) {
      Text(t('Advanced'))
        .fontSize(TEXT_SM)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().mutedForeground)
        .textCase(TextCase.UpperCase)
        .letterSpacing(0.4)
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
      title: fill(t('Delete "{name}"?'), { 'name': this.floorplan() }),
      body: this.deleteDescription(),
      confirmLabel: t('Delete floor plan'),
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
      const points: string = count === 1 ? t('point') : t('points');
      return fill(t('This removes the image and its {count} survey {points}. This cannot be undone.'), {
        'count': String(count),
        'points': points,
      });
    }
    return t('This removes the image and its (empty) survey file.');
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
    AppStore.toast(fill(t('Floor plan deleted: {name}'), { 'name': name }));
  }
}
