/**
 * MeasurementPanelView.ets - the progress panel of a measurement: the step
 * it is on, the readings so far, the warning when it was saved without
 * speed, and the cancel button. Ported from src/components/MeasurementPanel.tsx.
 */
import { AppStore } from '../store/AppStore';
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
import { AppIcon as Icon } from './Ui';
import { t } from '../common/I18n';

/** How long a successful measurement's panel stays up. */
const DONE_AUTOCLOSE_MS: number = 2500;

@Component
export struct MeasurementPanelView {
  @StorageLink('rev') @Watch('onChanged') rev: number = 0;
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
      return;
    }
    if (job.id !== this.lastJobId) {
      this.lastJobId = job.id;
      if (this.closeTimer !== -1) {
        clearTimeout(this.closeTimer);
        this.closeTimer = -1;
      }
    }
    if (job.state === 'done' && job.warning === undefined && this.closeTimer === -1) {
      this.closeTimer = setTimeout((): void => {
        AppStore.jobDismissed = true;
        AppStore.bump();
        this.closeTimer = -1;
      }, DONE_AUTOCLOSE_MS);
    }
  }

  build() {
    if (AppStore.job === null || AppStore.jobDismissed) {
      Empty()
    } else {
      Column() {
        Text('')
          .width(0)
          .height(0)
          .visibility(Visibility.None)
          .id('rev-' + this.rev)
        Row({ space: 10 }) {
          if (AppStore.job.state === 'running' || AppStore.job.state === 'saving') {
            Circle()
              .width(10)
              .height(10)
              .fill(palette().brand)
          } else if (AppStore.job.state === 'done' && AppStore.job.warning === undefined) {
            AppIcon({ path: CHECK, iconSize: 16, color: palette().success })
          } else if (AppStore.job.state === 'done') {
            AppIcon({ path: TRIANGLE_ALERT, iconSize: 16, color: palette().warning })
          } else {
            AppIcon({ path: CIRCLE_ALERT, iconSize: 16, color: palette().destructive })
          }
          Text(this.title())
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (AppStore.job.state !== 'running' && AppStore.job.state !== 'saving') {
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

        if (AppStore.job.state === 'running' || AppStore.job.state === 'saving') {
          this.runningBody()
        } else if (AppStore.job.state === 'done' && AppStore.job.warning !== undefined) {
          this.warningBody()
        } else if (AppStore.job.state === 'done') {
          this.runningBody()
        } else {
          Text(this.message())
            .fontSize(TEXT_SM)
            .fontColor(palette().foreground)
            .padding(16)
            .width('100%')
        }

        if (AppStore.job.state === 'running' || AppStore.job.state === 'saving') {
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

  private title(): string {
    const job = AppStore.job;
    if (job === null) {
      return '';
    }
    if (job.state === 'done') {
      return job.warning !== undefined ? t('Saved without speed') : t('Measurement saved');
    }
    if (job.state === 'error') {
      return t('Could not measure');
    }
    if (job.state === 'cancelled') {
      return t('Cancelled');
    }
    return job.progress !== null ? job.progress.header : t('Starting');
  }

  private message(): string {
    const job = AppStore.job;
    if (job === null) {
      return '';
    }
    if (job.error !== undefined) {
      return job.error;
    }
    return job.progress !== null ? job.progress.status : '';
  }

  @Builder
  private runningBody() {
    Column({ space: 6 }) {
      this.field(t('Signal'), this.fieldsStrength())
      if (this.mode() === 'signal') {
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
        this.field(t('Download / upload'), this.fieldsTcp())
        if (this.fieldsUdp() !== 'Off') {
          this.field(t('Fixed rate (UDP)'), this.fieldsUdp())
        }
      }
    }
    .width('100%')
    .padding(16)
  }

  @Builder
  private warningBody() {
    Column({ space: 6 }) {
      this.field(t('Signal'), this.fieldsStrength())
      if (this.mode() === 'signal') {
        this.field(t('Speed'), t('Not measured (signal only)'))
      } else {
        this.field(t('Download / upload'), this.fieldsTcp())
        if (this.fieldsUdp() !== 'Off') {
          this.field(t('Fixed rate (UDP)'), this.fieldsUdp())
        }
      }
      Text(this.warningText())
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

  private mode(): string {
    const job = AppStore.job;
    if (job === null || job.progress === null || job.progress.fields === undefined) {
      return 'signal';
    }
    return job.progress.fields.mode !== undefined ? job.progress.fields.mode : 'signal';
  }

  private fieldsStrength(): string {
    const job = AppStore.job;
    if (job === null || job.progress === null || job.progress.fields === undefined) {
      return '-';
    }
    return job.progress.fields.strength;
  }

  private fieldsTcp(): string {
    const job = AppStore.job;
    if (job === null || job.progress === null || job.progress.fields === undefined) {
      return t('-/- Mbps');
    }
    return job.progress.fields.tcp;
  }

  private fieldsUdp(): string {
    const job = AppStore.job;
    if (job === null || job.progress === null || job.progress.fields === undefined) {
      return t('Off');
    }
    return job.progress.fields.udp;
  }

  private warningText(): string {
    const job = AppStore.job;
    return job !== null && job.warning !== undefined ? job.warning : '';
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
