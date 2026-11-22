/**
 * UsageCountsSection.ets - Settings > Usage counts: the privacy promise, the
 * switch and what it means right now.
 *
 * Ported from src/components/UsageCountsSettings.tsx. The port has no
 * telemetry sender - there is no usage-counts endpoint to call - so the
 * switch only keeps this device's own preference, in AppStorage under
 * 'usageCountsEnabled' (on by default). The "What's sent" sample request of
 * the web app is therefore not shown: there is no exact request to show.
 */
import { AppIcon, AppSwitch, palette, TEXT_BASE, TEXT_SM, TEXT_XS } from '../components/Ui';

const DESCRIPTION: string =
  'Anonymous counts of installs, app starts and measurements. Never network names, addresses or results.';

/** USAGE_COUNTS_WHY, a space, USAGE_COUNTS_PROMISE: one paragraph. */
const WHY: string =
  'I build wifi-heatmapper on my own, and I only keep working on it if people actually use it. Anonymous counts of installs, app starts and measurements tell me that, and honestly keep me motivated. Nothing identifies you: no IP address is stored, and no network names or results are sent. You can turn it off any time.';

@Component
export struct UsageCountsSection {
  @StorageLink('rev') rev: number = 0;
  @StorageLink('usageCountsEnabled') usageCountsEnabled: boolean = true;

  @State private whyOpen: boolean = false;

  build() {
    Column({ space: 24 }) {
      Text('')
        .fontSize(0)
        .width(0)
        .height(0)
        .id('usage-rev-' + this.rev)
      Column({ space: 4 }) {
        Text('Usage counts')
          .fontSize(TEXT_BASE)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(DESCRIPTION)
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 20 }) {
        Row({ space: 12 }) {
          AppSwitch({
            checked: this.usageCountsEnabled,
            onToggle: (on: boolean) => {
              this.usageCountsEnabled = on;
            },
          })
          Column({ space: 2 }) {
            Text('Send anonymous usage counts')
              .fontSize(TEXT_SM)
              .fontWeight(FontWeight.Medium)
              .fontColor(palette().foreground)
            Text(this.statusText())
              .fontSize(TEXT_XS)
              .fontColor(palette().mutedForeground)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .onClick(() => {
            this.usageCountsEnabled = !this.usageCountsEnabled;
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Text('Nothing sent from this computer yet.')
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .width('100%')

        Column({ space: 8 }) {
          Row() {
            Text('Why')
              .fontSize(TEXT_SM)
              .fontWeight(FontWeight.Medium)
              .fontColor(palette().foreground)
              .layoutWeight(1)
            Row() {
              AppIcon({ symbol: 'sys.symbol.chevron_down', iconSize: 16, color: palette().mutedForeground })
            }
            .rotate({ angle: this.whyOpen ? 180 : 0 })
          }
          .width('100%')
          .onClick(() => {
            this.whyOpen = !this.whyOpen;
          })
          if (this.whyOpen) {
            Text(WHY)
              .fontSize(TEXT_SM)
              .lineHeight(22)
              .fontColor(palette().mutedForeground)
              .width('100%')
          }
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

  private statusText(): string {
    if (this.usageCountsEnabled) {
      return 'On. Saved for this computer, not in your surveys.';
    }
    return 'Off: you turned it off here.';
  }
}
