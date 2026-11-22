/**
 * HelpMenu.ets - the "?" menu: report a problem, the guide for the tab that
 * is open, what's new, about. Ported from
 * reference/upstream/src/components/help/HelpMenu.tsx (§1.6, §4.2).
 *
 * The trigger button stays with the shell (fixed bottom-right, aria-label
 * "Help"); this component is the menu itself, opened by `visible`. The two
 * dialogs are owned by the parent: `onReport` opens ReportProblemDialog,
 * `onAbout` opens AboutDialog.
 */
import { common } from '@kit.AbilityKit';
import { openUrl } from '../common/Files';
import { AppStore } from '../store/AppStore';
import { RADIUS, RADIUS_SM, withAlpha } from '../common/Theme';
import { AppIcon, TEXT_SM, palette } from './Ui';

const SITE: string = 'https://wifi-heatmapper.danielalder.cz';
/** `diagnostics.ts:14`. */
const RELEASES_URL: string = 'https://github.com/hnykda/wifi-heatmapper/releases';

/* lucide icons, 24x24 viewBox, drawn as paths (no system symbol for them) */
const BUG_PATH: string =
  'M8 2l1.88 1.88M14.12 3.88L16 2M9 7.13v-1a3.003 3.003 0 1 1 6 0v1' +
  'M12 20c-3.3 0-6-2.7-6-6v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3c0 3.3-2.7 6-6 6' +
  'M12 20v-9M6.53 9C4.6 8.8 3 7.1 3 5M6 13H2M3 21c0-2.1 1.7-3.9 3.8-4' +
  'M20.97 5c0 2.1-1.6 3.8-3.5 4M22 13h-4M17.2 17c2.1.1 3.8 1.9 3.8 4';
const BOOK_OPEN_PATH: string =
  'M12 7v14M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5' +
  'a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z';
const SPARKLES_PATH: string =
  'M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936' +
  'A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937' +
  'l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135' +
  'a.5.5 0 0 1-.963 0zM20 3v4M22 5h-4M4 17v2M5 18H3';

/**
 * `docsUrl(tab)` (`diagnostics.ts:296-306`): the guide page for the tab that
 * is open, with its anchor. The shell's tabs are 0 floor plan, 1 heat maps,
 * 2 survey points, 3 settings.
 */
function docsUrl(tab: number): string {
  switch (tab) {
    case 0:
      return `${SITE}/docs/using-the-app#floor-plan`;
    case 1:
      return `${SITE}/docs/using-the-app#heat-maps`;
    case 2:
      return `${SITE}/docs/using-the-app#survey-points`;
    case 3:
      return `${SITE}/docs/using-the-app#settings`;
    default:
      return `${SITE}/docs/using-the-app`;
  }
}

/** One `<DropdownMenuItem>`: icon `mr-2`, label `text-sm`, `px-2 py-1.5`. */
@Component
struct HelpMenuItem {
  @Prop label: string = '';
  @Prop iconPath: string = '';
  @Prop iconSymbol: string = '';
  @Prop brand: boolean = false;
  onSelect: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      AppIcon({
        path: this.iconPath,
        symbol: this.iconSymbol,
        iconSize: 16,
        color: this.brand ? palette().brand : palette().mutedForeground,
      })
      Text(this.label)
        .fontSize(TEXT_SM)
        .fontColor(palette().popoverForeground)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(RADIUS_SM)
    .onClick(() => {
      this.onSelect();
    })
  }
}

@Component
export struct HelpMenu {
  @Prop visible: boolean = false;
  onClose: () => void = () => {};
  /** "Report a problem" → ReportProblemDialog */
  onReport: () => void = () => {};
  /** "About" → AboutDialog (kept in the API; the menu has three items, as upstream) */
  onAbout: () => void = () => {};
  /** the moment the menu appeared: the opening tap must not close it */
  private openedAt: number = 0;

  aboutToAppear(): void {
    this.openedAt = Date.now();
  }

  build() {
    if (this.visible) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        // the menu is not modal: a tap outside closes it, like Radix does
        Column()
          .width('100%')
          .height('100%')
          .onClick(() => {
            if (Date.now() - this.openedAt < 300) {
              return;
            }
            this.onClose();
          })
        Column({ space: 2 }) {
          HelpMenuItem({
            label: 'Report a problem',
            iconPath: BUG_PATH,
            brand: true,
            onSelect: () => {
              this.onClose();
              this.onReport();
            },
          })
          HelpMenuItem({
            label: 'Docs',
            iconPath: BOOK_OPEN_PATH,
            onSelect: () => {
              this.onClose();
              openUrl(getContext(this) as common.UIAbilityContext, docsUrl(AppStore.tab));
            },
          })
          HelpMenuItem({
            label: "What's new",
            iconPath: SPARKLES_PATH,
            onSelect: () => {
              this.onClose();
              openUrl(getContext(this) as common.UIAbilityContext, RELEASES_URL);
            },
          })
        }
        .width(208)
        .padding(4)
        .margin({ right: 16, bottom: 60 })
        .backgroundColor(palette().popover)
        .borderRadius(RADIUS)
        .borderWidth(1)
        .borderColor(palette().border)
        .shadow({ radius: 24, color: withAlpha(palette().foreground, 0.2), offsetY: 8 })
      }
      .width('100%')
      .height('100%')
    }
  }
}
