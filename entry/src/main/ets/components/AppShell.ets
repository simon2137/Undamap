/**
 * AppShell.ets - the frame of the app: the header with the four tabs, the
 * survey summary strip above every tab, the tab content, toasts and the
 * help button. Ported from src/components/layout/AppShell.tsx and
 * SurveyBar.tsx.
 */
import { common } from '@kit.AbilityKit';
import { AppStore } from '../store/AppStore';
import { SurveyStore } from '../store/SurveyStore';
import { SurveyDocument, SurveyPoint } from '../model/Types';
import {
  AppButton,
  AppIcon,
  BrandMark,
  GithubIcon,
  HOVER_TIPS,
  IconButton,
  TEXT_SM,
  TEXT_XS,
  palette,
} from './Ui';
import { RADIUS_MD } from '../common/Theme';
import { FloorplanTab } from '../tabs/FloorplanTab';
import { HeatmapsTab } from '../tabs/HeatmapsTab';
import { PointsTab } from '../tabs/PointsTab';
import { SettingsTab } from '../tabs/SettingsTab';
import { AboutDialog } from './AboutDialog';
import { HelpMenu } from './HelpMenu';
import { ReportProblemDialog } from './ReportProblemDialog';
import { pickImages } from '../common/Files';
import { getLogger } from '../common/Log';
import { measuredAt } from '../model/Format';
import { fill, t } from '../common/I18n';
import {
  CHECK,
  CHEVRON_DOWN,
  CIRCLE_HELP,
  FLASK_CONICAL,
  IMAGE_PLUS,
  MOON,
  SETTINGS_2,
  SUN,
  TRIANGLE_ALERT,
  UPLOAD,
} from '../common/Icons';

const logger = getLogger('shell');

const TABS: string[] = ['Floor plan', 'Heat maps', 'Survey points', 'Settings'];
const TAB_IDS: string[] = ['floorplan', 'heatmaps', 'points', 'settings'];
const GITHUB_URL: string = 'https://github.com/simon2137/Undamap';
/** the web app shows the plan filter once there are more plans than this */
const PLAN_FILTER_THRESHOLD: number = 6;


interface PickerItem {
  name: string;
  selected: boolean;
}

@Component
export struct AppShell {
  /** Bumped when the theme changes: the shell is rebuilt with the new palette. */
  @Prop themeEpoch: number = 0;
  @StorageLink('rev') @Watch('onChanged') rev: number = 0;
  @StorageLink('tab') @Watch('onChanged') tab: number = 0;
  @StorageLink('dark') @Watch('onChanged') dark: boolean = false;
  /** Insets of the two system bars, in vp (the window is edge to edge). */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State private pickerOpen: boolean = false;
  @State private planFilter: string = '';
  @State private modeOpen: boolean = false;
  /** Which row of the measuring menu the pointer is over (upstream's
   * `data-highlighted:bg-accent`). */
  @State private modeHover: string = '';
  @State private aboutOpen: boolean = false;
  @State private helpOpen: boolean = false;
  @State private reportOpen: boolean = false;
  @State private uploading: boolean = false;
  @State private uploadError: string = '';
  @State private toastVisible: boolean = false;
  @StorageLink('toastSeq') @Watch('onToast') toastSeq: number = 0;

  private toastTimer: number = -1;

  /**
   * The survey strip shows values from a plain store, which ArkUI cannot
   * observe; these mirrors are refreshed on every revision so the strip
   * repaints when the survey changes.
   */
  @State private labelPlan: string = '';
  @State private labelMode: string = 'Signal only';
  @State private labelSpeedProblem: string = '';
  /** measured label widths per tab, so the active rule spans the text */
  @State private tabW: number[] = [0, 0, 0, 0];
  @State private labelPoints: string = 'none yet';
  @State private labelLastMeasured: number = 0;
  /** the tab badge: a state mirror, so it repaints with the survey */
  @State private labelBadge: number = 0;

  aboutToAppear(): void {
    this.onToast();
    this.refreshBar();
  }

  onChanged(): void {
    this.refreshBar();
  }

  private refreshBar(): void {
    const name: string = AppStore.surveyName;
    this.labelPlan = name !== '' ? name : t('Choose a floor plan');
    this.labelMode = this.modeText();
    this.labelSpeedProblem = this.speedProblem();
    this.labelPoints = this.pointsText();
    this.labelLastMeasured = this.lastMeasured();
    this.labelBadge = this.pointCount();
  }

  onToast(): void {
    if (AppStore.toastSeq === 0) {
      return;
    }
    this.toastVisible = true;
    if (this.toastTimer !== -1) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout((): void => {
      this.toastVisible = false;
      this.toastTimer = -1;
    }, 5000);
  }

  private doc(): SurveyDocument | null {
    return AppStore.doc;
  }

  private pointCount(): number {
    const doc: SurveyDocument | null = this.doc();
    return doc === null ? 0 : doc.surveyPoints.length;
  }

  private enabledCount(): number {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return 0;
    }
    let n: number = 0;
    for (const p of doc.surveyPoints) {
      if (p.isEnabled) {
        n++;
      }
    }
    return n;
  }

  private lastMeasured(): number {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return 0;
    }
    let last: number = 0;
    for (const p of doc.surveyPoints) {
      last = Math.max(last, p.timestamp);
    }
    return last;
  }

  /** Whether this survey measures speed as well as signal. */
  private measuringSpeed(): boolean {
    const doc: SurveyDocument | null = this.doc();
    return doc !== null && doc.measureSpeed;
  }

  private modeText(): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null) {
      return t('Signal only');
    }
    if (!doc.measureSpeed) {
      return t('Signal only');
    }
    const address: string = doc.iperfServerAdrs.trim();
    if (address !== '' && address.toLowerCase() !== 'localhost') {
      return fill(t('Signal and speed ({address})'), { 'address': address });
    }
    return t('Signal and speed');
  }

  private speedProblem(): string {
    const doc: SurveyDocument | null = this.doc();
    if (doc === null || !doc.measureSpeed) {
      return '';
    }
    const address: string = doc.iperfServerAdrs.trim();
    if (address === '' || address.toLowerCase() === 'localhost') {
      return t('No speed test server set');
    }
    const newest: SurveyPoint | null = doc.surveyPoints.length > 0
      ? doc.surveyPoints[doc.surveyPoints.length - 1] : null;
    if (newest !== null) {
      const has: boolean = newest.iperfData.tcpDownload !== null || newest.iperfData.tcpUpload !== null ||
        newest.iperfData.udpDownload !== null || newest.iperfData.udpUpload !== null;
      if (!has) {
        return t('Newest point has no speed');
      }
    }
    return '';
  }

  private pointsText(): string {
    const total: number = this.pointCount();
    if (total === 0) {
      return t('none yet');
    }
    const enabled: number = this.enabledCount();
    if (enabled === total) {
      return String(total);
    }
    return fill(t('{enabled} of {total} enabled'), {
      'enabled': String(enabled),
      'total': String(total),
    });
  }

  private async upload(): Promise<void> {
    if (this.uploading) {
      return;
    }
    this.uploading = true;
    this.uploadError = '';
    const context = getContext(this) as common.UIAbilityContext;
    try {
      const picked = await pickImages(context);
      if (picked.length === 0) {
        return;
      }
      let firstName: string = '';
      for (const item of picked) {
        const problem: string = SurveyStore.addMedia(item.name, item.bytes);
        if (problem !== '') {
          this.uploadError = problem;
          AppStore.toast(problem);
          continue;
        }
        if (firstName === '') {
          firstName = item.name;
        }
        AppStore.toast(fill(t('Floor plan added: {name} is now the current floor plan.'),
          { 'name': item.name }));
      }
      if (firstName !== '') {
        AppStore.flushSettings();
        AppStore.uploadedFloorplan(firstName);
      }
    } catch (e) {
      const message: string = e instanceof Error ? e.message : String(e);
      logger.warn(`Upload failed: ${message}`);
      AppStore.toast(fill(t('Upload failed: {error}'), { 'error': message }));
    } finally {
      this.uploading = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Text('')
        .fontSize(0)
        .width(0)
        .height(0)
        .id('rev-' + this.rev + '-' + this.tab)
      Column() {
        // ---------- header ----------
        // Mirrors the web app's header: brand and tab list sit next to each
        // other in normal flow (gap-x-6), and only the icon group is pushed to
        // the right (ml-auto). The row is h-14 (56px) with px-6 (24px).
        Row() {
          Row({ space: 8 }) {
            BrandMark({
              iconSize: 24,
              color: palette().foreground,
              dotColor: palette().brand,
            })
            Text(t('Undamap'))
              .fontSize(15)
              .fontWeight(600)
              .letterSpacing(-0.3)
              .fontColor(palette().foreground)
          }
          .onClick(() => {
            AppStore.setTab(0);
          })

          Row({ space: 4 }) {
            this.tabItem(t('Floor plan'), 0)
            this.tabItem(t('Heat maps'), 1)
            this.tabItem(t('Survey points'), 2)
            this.tabItem(t('Settings'), 3)
          }
          .margin({ left: 24 })

          Blank()

          Row({ space: 4 }) {
            if (AppStore.status.mockMode) {
              Row({ space: 6 }) {
                AppIcon({ path: FLASK_CONICAL, iconSize: 14, color: palette().warning })
                Text(t('Mock data'))
                  .fontSize(TEXT_XS)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(palette().warning)
              }
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(12)
              .borderWidth(1)
              .borderColor(withAlpha(palette().warning, 0.4))
              .backgroundColor(withAlpha(palette().warning, 0.1))
              .margin({ right: 8 })
              // AppShell.tsx:108 - the badge carries a `title` explaining where
              // the synthetic numbers come from.
              .bindTips(t('WIFI_HEATMAPPER_MOCK is set: measurements are synthetic'), HOVER_TIPS)
            }
            // The web header's three icon controls are not one size: the
            // theme toggle and the About trigger are Button size="icon"
            // (h-9 w-9, i.e. 36px), while the GitHub link is h-10 w-10
            // (40px). All three use a 16px glyph.
            IconButton({
              path: this.dark ? SUN : MOON,
              buttonSize: 36,
              iconSize: 16,
              color: palette().mutedForeground,
              // ThemeToggle.tsx:54 - the `title` names the theme the click
              // leads to, not the one that is showing.
              hint: t(this.dark ? 'Light theme' : 'Dark theme'),
              onTap: () => {
                AppStore.setDark(!AppStore.dark);
              },
            })
            IconButton({
              path: CIRCLE_HELP,
              buttonSize: 36,
              iconSize: 16,
              color: palette().mutedForeground,
              hint: t('About'),
              onTap: () => {
                this.aboutOpen = true;
              },
            })
            Row() {
              GithubIcon({ iconSize: 16, color: palette().mutedForeground })
            }
            .width(40)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(6)
            // AppShell.tsx:123 - the header's GitHub link.
            .bindTips(t('GitHub'), HOVER_TIPS)
            .onClick(() => {
              this.openGithub();
            })
          }
        }
        .width('100%')
        .height(56 + this.safeTop)
        .padding({ left: 24, right: 24, top: this.safeTop })
        .border({ width: { bottom: 1 }, color: palette().border })
        .backgroundColor(palette().background)

        // ---------- the survey strip and the tab ----------
        Scroll() {
          Column() {
            this.surveyBar()
            if (this.tab === 0) {
              FloorplanTab({ theme: this.dark ? 1 : 0 })
            } else if (this.tab === 1) {
              HeatmapsTab({ theme: this.dark ? 1 : 0 })
            } else if (this.tab === 2) {
              PointsTab({ theme: this.dark ? 1 : 0 })
            } else {
              SettingsTab({ theme: this.dark ? 1 : 0 })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 1440 })
          .padding({ left: 24, right: 24, top: 24, bottom: 96 + this.safeBottom })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Auto)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(palette().background)

      // ---------- toasts ----------
      if (this.toastVisible) {
        Row({ space: 8 }) {
          Text(AppStore.toastText)
            .fontSize(TEXT_SM)
            .fontColor(palette().popoverForeground)
            .layoutWeight(1)
        }
        .width(380)
        .padding(16)
        .margin({ top: 72, right: 16 })
        .borderRadius(8)
        .backgroundColor(palette().popover)
        .borderWidth(1)
        .borderColor(palette().border)
        .shadow({ radius: 16, color: '#33000000', offsetY: 4 })
      }

      // ---------- help button ----------
      if (AppStore.job === null || AppStore.job.state !== 'running') {
        Column() {
          Row() {
            Text(t('?'))
              .fontSize(16)
              .fontColor(palette().mutedForeground)
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(palette().popover)
          .borderWidth(1)
          .borderColor(palette().border)
          .shadow({ radius: 8, color: '#22000000', offsetY: 2 })
          .margin({ right: 16, bottom: 16 + this.safeBottom })
          // HelpMenu.tsx:31 - the trigger's `title`.
          .bindTips(t('Help'), HOVER_TIPS)
          .onClick(() => {
            this.helpOpen = true;
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .alignItems(HorizontalAlign.End)
        .hitTestBehavior(HitTestMode.None)
      }

      AboutDialog({
        visible: this.aboutOpen,
        onClose: () => {
          this.aboutOpen = false;
        },
        onReport: () => {
          this.aboutOpen = false;
          this.reportOpen = true;
        },
      })
      HelpMenu({
        visible: this.helpOpen,
        onClose: () => {
          this.helpOpen = false;
        },
        onReport: () => {
          this.helpOpen = false;
          this.reportOpen = true;
        },
        onAbout: () => {
          this.helpOpen = false;
          this.aboutOpen = true;
        },
      })
      ReportProblemDialog({
        visible: this.reportOpen,
        onClose: () => {
          this.reportOpen = false;
        },
      })
    }
    .width('100%')
    .height('100%')
  }

  private openGithub(): void {
    const context = getContext(this) as common.UIAbilityContext;
    context.startAbility({
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: GITHUB_URL,
    }).catch((err: Error) => {
      logger.warn(`Opening GitHub failed: ${err.message}`);
    });
  }

  @Builder
  private tabItem(label: string, index: number) {
    // h-14 (56px) like the web trigger, with the active rule as the web's
    // `after:inset-x-3 after:bottom-0 after:h-0.5`: text-width only and flush
    // with the header's bottom edge.
    Column({ space: 0 }) {
      Row({ space: 6 }) {
        Text(label)
          .fontSize(TEXT_SM)
          .fontColor(this.tab === index ? palette().foreground : palette().mutedForeground)
        if (index === 2 && this.rev >= 0 && this.pointCount() > 0) {
          Text(String(this.labelBadge))
            .fontSize(TEXT_XS)
            .fontColor(palette().secondaryForeground)
            .backgroundColor(palette().secondary)
            .borderRadius(9)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
        }
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .onAreaChange((_o: Area, n: Area) => {
        // remember the label's width so the active rule can match it
        const w: number = Number(n.width);
        if (w > 0 && Math.abs(w - this.tabW[index]) >= 0.5) {
          this.tabW[index] = w;
        }
      })

      // The rule must be given an explicit width: a Row() with no children and
      // no width collapses to zero, which is why the active tab had no
      // underline at all (no brand-coloured pixel anywhere in the header).
      // width('100%') is wrong here - inside the header's Row it resolves to the
      // remaining space and drew a 480vp bar across every tab. The label's
      // measured width is the only value that matches the web's `inset-x-3`
      // rule, so the row above reports it and the rule follows it.
      Row()
        .width(this.tabW[index] > 0 ? this.tabW[index] : 0)
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.tab === index ? palette().brand : '#00000000')
    }
    .height(56)
    .padding({ left: 12, right: 12 })
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      AppStore.setTab(index);
    })
  }

  @Builder
  private surveyBar() {
    Column({ space: 12 }) {
      // reading the revision keeps this builder in step with the survey
      Text('')
        .fontSize(0)
        .width(0)
        .height(0)
        .id('survey-bar-' + this.rev)
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        // floor plan
        Row({ space: 8 }) {
          Text(t('Floor plan'))
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
          Row({ space: 8 }) {
            Text(this.labelPlan)
              .fontSize(TEXT_SM)
              .fontColor(palette().foreground)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 260 })
            AppIcon({ path: CHEVRON_DOWN, iconSize: 16, color: palette().mutedForeground })
          }
          .height(36)
          .padding({ left: 12, right: 12 })
          .borderRadius(6)
          .borderWidth(1)
          .borderColor(palette().input)
          .backgroundColor(palette().surface)
          .onClick(() => {
            this.planFilter = '';
            this.pickerOpen = !this.pickerOpen;
          })
          .bindPopup(this.pickerOpen, {
            builder: this.pickerPopup,
            placement: Placement.Bottom,
            popupColor: palette().popover,
            // The default COMPONENT_ULTRA_THICK blur washes the popover
            // colour out to a light grey, so dark-theme text ended up
            // white on near-white.
            backgroundBlurStyle: BlurStyle.NONE,
            enableArrow: false,
            onStateChange: (event) => {
              if (!event.isVisible) {
                this.pickerOpen = false;
              }
            },
          })
          AppButton({
            label: this.uploading ? t('Uploading') : t('Upload your floor plan'),
            variant: 'outline',
            small: true,
            iconPath: UPLOAD,
            disabled: this.uploading,
            // MediaDropdown.tsx:189 - which formats are accepted, before the
            // file picker opens.
            hint: t('Upload a PNG, JPEG or WebP image of your floor plan. A photo of a sketch works fine.'),
            onTap: () => {
              this.upload();
            },
          })
        }

        Row({ space: 8 }) {
          Text(t('Measuring'))
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
          Row({ space: 8 }) {
            Text(this.labelMode)
              .fontSize(TEXT_SM)
              .fontColor(palette().foreground)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 240 })
            AppIcon({ path: CHEVRON_DOWN, iconSize: 16, color: palette().mutedForeground })
          }
          .height(36)
          .padding({ left: 12, right: 12 })
          .borderRadius(6)
          .borderWidth(1)
          .borderColor(palette().input)
          .backgroundColor(palette().surface)
          .onClick(() => {
            this.modeOpen = !this.modeOpen;
          })
          .bindPopup(this.modeOpen, {
            builder: this.modeMenu,
            // Upstream opens the menu with align="start", sideOffset 4: its
            // left edge lines up with the trigger, 4px below it.
            placement: Placement.BottomLeft,
            popupColor: palette().popover,
            // Without this the COMPONENT_ULTRA_THICK material lightens the
            // popover colour, which breaks the dark theme.
            backgroundBlurStyle: BlurStyle.NONE,
            enableArrow: false,
            radius: RADIUS_MD,
            // Upstream's `shadow-float`: a tight 1px shadow plus a wide soft
            // one, both from the same translucent ink.
            shadow: { radius: 24, color: '#181C252E', offsetX: 0, offsetY: 8 },
            onStateChange: (event) => {
              if (!event.isVisible) {
                this.modeOpen = false;
              }
            },
          })
        }
        .margin({ left: 24 })

        if (this.labelSpeedProblem !== '') {
          Row({ space: 6 }) {
            AppIcon({ path: TRIANGLE_ALERT, iconSize: 16, color: palette().warning })
            Text(this.labelSpeedProblem)
              .fontSize(TEXT_SM)
              .fontWeight(FontWeight.Medium)
              .fontColor(palette().warning)
          }
          .margin({ left: 24 })
          .onClick(() => {
            AppStore.setTab(3);
          })
        }

        Row({ space: 8 }) {
          Text(t('Points'))
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
          Text(this.labelPoints)
            .fontSize(TEXT_SM)
            .fontWeight(FontWeight.Medium)
            .fontColor(palette().foreground)
        }
        .margin({ left: 24 })
        .onClick(() => {
          AppStore.setTab(2);
        })

        if (this.labelLastMeasured > 0) {
          Row({ space: 8 }) {
            Text(t('Last measured'))
              .fontSize(TEXT_SM)
              .fontColor(palette().mutedForeground)
            Text(measuredAt(this.labelLastMeasured))
              .fontSize(TEXT_SM)
              .fontColor(palette().foreground)
          }
          .margin({ left: 24 })
        }
      }
      .width('100%')

      if (this.uploadError !== '') {
        Text(this.uploadError)
          .fontSize(TEXT_XS)
          .fontColor(palette().destructive)
      }
    }
    .width('100%')
    .margin({ bottom: 24 })
  }

  /** the plan names that match the filter field */
  private filteredPlans(): string[] {
    const query: string = this.planFilter.trim().toLowerCase();
    const out: string[] = [];
    for (const name of AppStore.media) {
      if (query === '' || name.toLowerCase().indexOf(query) !== -1) {
        out.push(name);
      }
    }
    return out;
  }

  /**
   * The floor plan picker. The web app opens a dropdown with a filter field
   * once there are more than six plans, the plans below it (the current one
   * ticked) and "Upload an image" last; a plain ArkUI menu cannot hold the
   * field, so this is a custom popup with the same content.
   */
  @Builder
  private pickerPopup() {
    Column({ space: 2 }) {
      if (AppStore.media.length > PLAN_FILTER_THRESHOLD) {
        TextInput({ text: this.planFilter, placeholder: t('Filter') })
          .height(32)
          .width('100%')
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
          .placeholderColor(palette().mutedForeground)
          .backgroundColor(palette().background)
          .borderRadius(6)
          .borderWidth(1)
          .borderColor(palette().input)
          .padding({ left: 8, right: 8 })
          .margin({ bottom: 4 })
          .onChange((value: string) => {
            this.planFilter = value;
          })
      }
      Scroll() {
        Column({ space: 1 }) {
          if (this.filteredPlans().length === 0) {
            Text(t('No floor plans match.'))
              .fontSize(TEXT_SM)
              .fontColor(palette().mutedForeground)
              .padding({ left: 8, right: 8, top: 12, bottom: 12 })
              .width('100%')
          }
          ForEach(this.filteredPlans(), (name: string) => {
            Row({ space: 8 }) {
              if (AppStore.surveyName === name) {
                AppIcon({ path: CHECK, iconSize: 16, color: palette().brand })
              } else {
                Text('')
                  .width(16)
                  .height(16)
              }
              Text(name)
                .fontSize(TEXT_SM)
                .fontColor(palette().popoverForeground)
                .fontWeight(AppStore.surveyName === name ? FontWeight.Medium : FontWeight.Normal)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .height(32)
            .padding({ left: 8, right: 8 })
            .borderRadius(4)
            .onClick(() => {
              AppStore.flushSettings();
              AppStore.setFloorplan(name);
              this.pickerOpen = false;
            })
          }, (name: string) => name)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 320 })
      .scrollBar(BarState.Auto)
      .align(Alignment.Top)

      Divider()
        .color(palette().border)
        .margin({ top: 4, bottom: 4 })

      Row({ space: 8 }) {
        AppIcon({
          path: IMAGE_PLUS,
          iconSize: 16,
          color: palette().mutedForeground,
        })
        Text(t('Upload an image'))
          .fontSize(TEXT_SM)
          .fontColor(palette().popoverForeground)
      }
      .width('100%')
      .height(32)
      .padding({ left: 8, right: 8 })
      .borderRadius(4)
      .onClick(() => {
        this.pickerOpen = false;
        this.upload();
      })
    }
    .width(288)
    .padding(4)
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * The "Measuring" menu, laid out as upstream's SurveyBar dropdown:
   * 320 wide, 6 radius, a 1px border and the popover colour, one 4px inset.
   * Each mode row is a 16px check column, a medium title and a muted 12px
   * explanation underneath; the speed settings row sits below a hairline.
   */
  @Builder
  private modeMenu() {
    Column() {
      this.modeRow('signal', !this.measuringSpeed(), t('Signal only'),
        t('Nothing to set up. About 2 seconds per spot.'), () => {
          AppStore.patchSettings({ measureSpeed: false });
          AppStore.flushSettings();
          this.modeOpen = false;
        })
      this.modeRow('speed', this.measuringSpeed(), t('Signal and speed'),
        t('Needs a second computer running iperf3, wired to the router.'), () => {
          const doc: SurveyDocument | null = this.doc();
          AppStore.patchSettings({ measureSpeed: true });
          AppStore.flushSettings();
          this.modeOpen = false;
          if (doc === null || doc.iperfServerAdrs.trim() === '') {
            AppStore.setTab(3);
          }
        })

      Divider()
        .color(palette().border)
        .margin({ top: 4, bottom: 4 })

      Row({ space: 8 }) {
        AppIcon({ path: SETTINGS_2, iconSize: 16, color: palette().mutedForeground })
          .margin({ top: 2 })
        Text(t('Speed test settings'))
          .fontSize(TEXT_SM)
          .fontColor(palette().popoverForeground)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .borderRadius(4)
      .backgroundColor(this.modeHover === 'settings' ? palette().accent : Color.Transparent)
      .onHover((isHover: boolean) => {
        this.modeHover = isHover ? 'settings' : '';
      })
      .onClick(() => {
        this.modeOpen = false;
        AppStore.setTab(3);
      })
    }
    .width(320)
    .padding(4)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(RADIUS_MD)
    .borderWidth(1)
    .borderColor(palette().border)
  }

  /** One selectable row of the measuring menu: the tick, a title, a hint. */
  @Builder
  private modeRow(id: string, selected: boolean, title: string, hint: string, onSelect: () => void) {
    Row({ space: 8 }) {
      AppIcon({ path: CHECK, iconSize: 16, color: palette().brand })
        .margin({ top: 2 })
        .opacity(selected ? 1 : 0)
      Column({ space: 2 }) {
        Text(title)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().popoverForeground)
        Text(hint)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 8, right: 8, top: 6, bottom: 6 })
    .borderRadius(4)
    .backgroundColor(this.modeHover === id ? palette().accent : Color.Transparent)
    .onHover((isHover: boolean) => {
      this.modeHover = isHover ? id : '';
    })
    .onClick(() => {
      onSelect();
    })
  }
}

function withAlpha(hex: string, alpha: number): string {
  const a: number = Math.round(Math.max(0, Math.min(1, alpha)) * 255);
  const digits: string = a.toString(16).toUpperCase();
  return `#${digits.length === 1 ? '0' + digits : digits}${hex.substring(1)}`;
}
