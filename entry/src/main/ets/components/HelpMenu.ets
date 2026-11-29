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
import { BOOK_OPEN, BUG, SPARKLES } from '../common/Icons';
import { t } from '../common/I18n';

const SITE: string = 'https://wifi-heatmapper.danielalder.cz';
/** `diagnostics.ts:14`. */
const RELEASES_URL: string = 'https://github.com/hnykda/wifi-heatmapper/releases';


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
            label: t('Report a problem'),
            iconPath: BUG,
            brand: true,
            onSelect: () => {
              this.onClose();
              this.onReport();
            },
          })
          HelpMenuItem({
            label: t('Docs'),
            iconPath: BOOK_OPEN,
            onSelect: () => {
              this.onClose();
              openUrl(getContext(this) as common.UIAbilityContext, docsUrl(AppStore.tab));
            },
          })
          HelpMenuItem({
            label: t('What\'s new'),
            iconPath: SPARKLES,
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
