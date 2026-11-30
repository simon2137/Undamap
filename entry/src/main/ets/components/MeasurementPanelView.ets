/**
 * MeasurementPanelView.ets - the progress panel of a measurement: the step
 * it is on, the readings so far, the warning when it was saved without
 * speed, and the cancel button. Ported from src/components/MeasurementPanel.tsx.
 *
 * AppStore.job is a plain static, so nothing in this component's conditions
 * or texts could observe it. Every value the panel draws is therefore
 * mirrored into @State fields in onChanged(), which the @Watch on the store
 * revision calls: only state fields re-render an ArkUI node.
 */
import { AppStore } from '../store/AppStore';
import { MeasurementEvent, MeasurementFields } from '../model/Types';
import { Measurement } from '../wifi/Measurement';
import { CHECK, CIRCLE_ALERT, TRIANGLE_ALERT, X } from '../common/Icons';
import {
  AppButton,
  AppIcon,
  IconButton,
  TEXT_SM,
  TEXT_XS,
  palette,
} from './Ui';
import { t } from '../common/I18n';

/** How long a successful measurement's panel stays up. */
const DONE_AUTOCLOSE_MS: number = 2500;

@Component
export struct MeasurementPanelView {
  @StorageLink('rev') @Watch('onChanged') rev: number = 0;
  @State private shown: boolean = false;
  @State private state: string = '';
  @State private titleText: string = '';
  @State private bodyText: string = '';
  @State private warningText: string = '';
  @State private mode: string = 'signal';
  @State private fieldStrength: string = '-';
  @State private fieldTcp: string = '-/- Mbps';
  @State private fieldUdp: string = 'Off';
  private closeTimer: number = -1;
  private lastJobId: string = '';

  aboutToAppear(): void {
    this.onChanged();
  }

  aboutToDisappear(): void {
    if (this.closeTimer !== -1) {
      clearTimeout(this.closeTimer);
    }
  }

  onChanged(): void {
    const job = AppStore.job;
    if (job === null) {
      this.shown = false;
      return;
    }
    if (job.id !== this.lastJobId) {
      this.lastJobId = job.id;
      if (this.closeTimer !== -1) {
        clearTimeout(this.closeTimer);
        this.closeTimer = -1;
      }
    }
    this.shown = !AppStore.jobDismissed;
    this.state = job.state;
    this.titleText = this.computeTitle(job.state, job.warning, job.progress);
    this.bodyText = this.computeMessage(job.error, job.progress);
    this.warningText = job.warning !== undefined ? job.warning : '';
    const fields: MeasurementFields | undefined =
      job.progress !== null ? job.progress.fields : undefined;
    this.mode = fields !== undefined && fields.mode !== undefined ? fields.mode : 'signal';
    this.fieldStrength = fields !== undefined ? fields.strength : '-';
    this.fieldTcp = fields !== undefined ? fields.tcp : t('-/- Mbps');
    this.fieldUdp = fields !== undefined ? fields.udp : t('Off');
    if (job.state === 'done' && job.warning === undefined && this.closeTimer === -1) {
      this.closeTimer = setTimeout((): void => {
        AppStore.jobDismissed = true;
        AppStore.bump();
        this.closeTimer = -1;
      }, DONE_AUTOCLOSE_MS);
    }
  }

  build() {
    if (!this.shown) {
      Empty()
    } else {
      Column() {
        Row({ space: 10 }) {
          if (this.state === 'running' || this.state === 'saving') {
            Circle()
              .width(10)
              .height(10)
              .fill(palette().brand)
          } else if (this.state === 'done' && this.warningText === '') {
            AppIcon({ path: CHECK, iconSize: 16, color: palette().success })
          } else if (this.state === 'done') {
            AppIcon({ path: TRIANGLE_ALERT, iconSize: 16, color: palette().warning })
          } else {
            AppIcon({ path: CIRCLE_ALERT, iconSize: 16, color: palette().destructive })
          }
          Text(this.titleText)
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.state !== 'running' && this.state !== 'saving') {
            IconButton({
              path: X,
              buttonSize: 24,
              iconSize: 14,
              color: palette().mutedForeground,
              onTap: () => {
                AppStore.jobDismissed = true;
                AppStore.bump();
              },
            })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 8, top: 10, bottom: 10 })
        .border({ width: { bottom: 1 }, color: palette().border })

        if (this.state === 'running' || this.state === 'saving') {
          this.readingsBody()
        } else if (this.state === 'done' && this.warningText !== '') {
          this.warningBody()
        } else if (this.state === 'done') {
          this.readingsBody()
        } else {
          Text(this.bodyText)
            .fontSize(TEXT_SM)
            .fontColor(palette().foreground)
            .padding(16)
            .width('100%')
        }

        if (this.state === 'running' || this.state === 'saving') {
          Row() {
            Text(t('Stay where you are until it finishes.'))
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
            Blank()
            AppButton({
              label: t('Cancel'),
              variant: 'outline',
              small: true,
              onTap: () => {
                Measurement.cancel();
              },
            })
          }
          .width('100%')
          .padding({ left: 16, right: 12, top: 8, bottom: 8 })
          .border({ width: { top: 1 }, color: palette().border })
        }
      }
      .width('100%')
      .borderRadius(12)
      .backgroundColor(palette().popover)
      .borderWidth(1)
      .borderColor(palette().border)
      .shadow({ radius: 16, color: '#33000000', offsetY: 4 })
      .clip(true)
    }
  }

  private computeTitle(state: string, warning: string | undefined,
    progress: MeasurementEvent | null): string {
    if (state === 'done') {
      return warning !== undefined ? t('Saved without speed') : t('Measurement saved');
    }
    if (state === 'error') {
      return t('Could not measure');
    }
    if (state === 'cancelled') {
      return t('Cancelled');
    }
    return progress !== null ? progress.header : t('Starting');
  }

  private computeMessage(error: string | undefined, progress: MeasurementEvent | null): string {
    if (error !== undefined) {
      return error;
    }
    return progress !== null ? progress.status : '';
  }

  @Builder
  private readingsBody() {
    Column({ space: 6 }) {
      this.field(t('Signal'), this.fieldStrength)
      if (this.mode === 'signal') {
        Row() {
          Text(t('Speed'))
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
          Blank()
          Text(t('Not measured (signal only)'))
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
        }
        .width('100%')
      } else {
        this.field(t('Download / upload'), this.fieldTcp)
        if (this.fieldUdp !== t('Off')) {
          this.field(t('Fixed rate (UDP)'), this.fieldUdp)
        }
      }
    }
    .width('100%')
    .padding(16)
  }

  @Builder
  private warningBody() {
    Column({ space: 6 }) {
      this.field(t('Signal'), this.fieldStrength)
      if (this.mode === 'signal') {
        this.field(t('Speed'), t('Not measured (signal only)'))
      } else {
        this.field(t('Download / upload'), this.fieldTcp)
        if (this.fieldUdp !== t('Off')) {
          this.field(t('Fixed rate (UDP)'), this.fieldUdp)
        }
      }
      Text(this.warningText)
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .padding(12)
        .width('100%')
        .backgroundColor(withAlpha(palette().warning, 0.1))
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  private field(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
      Blank()
      Text(value)
        .fontSize(TEXT_SM)
        .fontWeight(FontWeight.Medium)
        .fontColor(palette().foreground)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
  }
}

/** Placeholder so the panel renders nothing when there is no job. */
@Component
struct Empty {
  build() {
    Column()
      .width(0)
      .height(0)
  }
}

function withAlpha(hex: string, alpha: number): string {
  const a: number = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
  const digits: string = a.toString(16).toUpperCase();
  return `#${digits.length === 1 ? '0' + digits : digits}${hex.substring(1)}`;
}
