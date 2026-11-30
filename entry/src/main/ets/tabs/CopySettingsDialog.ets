/**
 * CopySettingsDialog.ets - "Copy settings from…": pick another survey and
 * what to copy from it into the current one. Points and the floor plan stay
 * as they are.
 *
 * Ported from src/components/CopySettingsDialog.tsx. The trigger button
 * lives in Settings > This survey; the dialog is created when it opens, so
 * its survey list is read fresh every time.
 */
import { CopyPart } from '../model/Types';
import { COPY_PART_NAMES } from '../model/SurveyOps';
import { sanitizeFilename } from '../model/Schema';
import { AppStore } from '../store/AppStore';
import { RADIUS_MD } from '../common/Theme';
import { AppButton, AppCheckbox, ModalFrame, palette, TEXT_SM, TEXT_XS } from '../components/Ui';
import { fill, t } from '../common/I18n';

const DIALOG_WIDTH: number = 448;

/** What a copy part is called, as the dialog and its toast show it. */
function partLabel(part: string): string {
  switch (part) {
    case 'speed':
      return t('Speed settings');
    case 'apNames':
      return t('Access point names');
    default:
      return t('Heat map look');
  }
}

/** The line under a copy part's label. */
function partDetail(part: string): string {
  switch (part) {
    case 'speed':
      return t('What to measure, the speed test server, duration and extra iperf3 options');
    case 'apNames':
      return t('The names you gave your access points');
    default:
      return t('Spot size, opacity, reading labels, colours and fixed colour scales');
  }
}

@Component
export struct CopySettingsDialog {
  @Prop visible: boolean = false;
  onClose: () => void = () => {};

  @State private surveys: string[] = [];
  @State private from: string = '';
  @State private copySpeed: boolean = true;
  @State private copyApNames: boolean = false;
  @State private copyHeatmapLook: boolean = false;
  @State private copying: boolean = false;

  aboutToAppear(): void {
    const current: string = sanitizeFilename(this.currentName());
    const others: string[] = [];
    for (const name of AppStore.surveys) {
      if (sanitizeFilename(name) !== current) {
        others.push(name);
      }
    }
    others.sort((a: string, b: string): number => a.localeCompare(b));
    this.surveys = others;
    if (others.length > 0) {
      this.from = others[0];
    }
  }

  build() {
    ModalFrame({
      visible: this.visible,
      title: t('Copy settings from another survey'),
      description: `Into ${this.currentName()}. Its points and floor plan stay as they are.`,
      maxWidth: DIALOG_WIDTH,
      onClose: () => {
        this.onClose();
      },
    }) {
      this.dialogBody()
    }
  }

  @Builder
  dialogBody() {
    Column({ space: 16 }) {
      if (this.surveys.length === 0) {
        Text(t('There are no other surveys yet. Set up one floor plan, then copy its settings to the next.'))
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .width('100%')
      } else {
        Column({ space: 6 }) {
          Text(t('Copy from'))
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
          Select(this.options())
            .selected(this.selectedIndex())
            .value(this.from)
            .font({ size: TEXT_SM, weight: FontWeight.Regular })
            .fontColor(palette().foreground)
            .backgroundColor(palette().surface)
            .borderRadius(RADIUS_MD)
            .width('100%')
            .height(36)
            .onSelect((index: number, value: string) => {
              this.from = value;
            })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column({ space: 4 }) {
          Text(t('What to copy'))
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
            .margin({ bottom: 4 })
          this.partRow('speed')
          this.partRow('apNames')
          this.partRow('heatmapLook')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      Row({ space: 8 }) {
        AppButton({
          label: t('Cancel'),
          variant: 'outline',
          small: true,
          onTap: () => {
            this.onClose();
          },
        })
        Row() {
          Text(this.copying ? t('Copying…') : t('Copy'))
            .fontSize(TEXT_XS)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().brandForeground)
        }
        .height(32)
        .padding({ left: 14, right: 14 })
        .backgroundColor(palette().brand)
        .borderRadius(RADIUS_MD)
        .opacity(this.copyDisabled() ? 0.5 : 1)
        .onClick(() => {
          if (!this.copyDisabled()) {
            this.copy();
          }
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  partRow(part: string) {
    Row({ space: 10 }) {
      AppCheckbox({
        checked: this.isChosen(part),
        onToggle: (checked: boolean) => {
          this.setChosen(part, checked);
        },
      })
      Column({ space: 2 }) {
        Text(partLabel(part))
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
        Text(partDetail(part))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        this.setChosen(part, !this.isChosen(part));
      })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Top)
  }

  /* ---------- values ---------- */

  private currentName(): string {
    const doc = AppStore.doc;
    if (doc !== null && doc.floorplanImageName !== '') {
      return doc.floorplanImageName;
    }
    return AppStore.surveyName;
  }

  private options(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const name of this.surveys) {
      const option: SelectOption = { value: name };
      out.push(option);
    }
    return out;
  }

  private selectedIndex(): number {
    const index: number = this.surveys.indexOf(this.from);
    return index === -1 ? 0 : index;
  }

  private isChosen(part: string): boolean {
    switch (part) {
      case 'speed':
        return this.copySpeed;
      case 'apNames':
        return this.copyApNames;
      default:
        return this.copyHeatmapLook;
    }
  }

  private setChosen(part: string, checked: boolean): void {
    switch (part) {
      case 'speed':
        this.copySpeed = checked;
        break;
      case 'apNames':
        this.copyApNames = checked;
        break;
      default:
        this.copyHeatmapLook = checked;
        break;
    }
  }

  /** The chosen parts, in the order the app always copies them. */
  private chosen(): CopyPart[] {
    const out: CopyPart[] = [];
    for (const part of COPY_PART_NAMES) {
      if (this.isChosen(part)) {
        out.push(part);
      }
    }
    return out;
  }

  private copyDisabled(): boolean {
    return this.from === '' || this.chosen().length === 0 || this.copying;
  }

  /** "Speed settings, access point names" - the first label as written. */
  private labels(): string {
    const chosen: CopyPart[] = this.chosen();
    const parts: string[] = [];
    for (let i = 0; i < chosen.length; i++) {
      const label: string = partLabel(chosen[i]);
      parts.push(i === 0 ? label : label.toLowerCase());
    }
    return parts.join(', ');
  }

  private copy(): void {
    const parts: CopyPart[] = this.chosen();
    if (this.from === '' || parts.length === 0 || this.copying) {
      return;
    }
    this.copying = true;
    AppStore.flushSettings();
    const failure: string = AppStore.copySettingsFrom(this.from, parts);
    this.copying = false;
    if (failure !== '') {
      AppStore.toast(fill(t('Change not saved: {error}'), { 'error': failure }));
      return;
    }
    this.onClose();
    AppStore.toast(fill(t('Settings copied: {labels} from {name}.'),
      { 'labels': this.labels(), 'name': this.from }));
  }
}
