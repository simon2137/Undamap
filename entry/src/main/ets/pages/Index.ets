/**
 * Index.ets - the app's only page: start the store, then show the shell.
 */
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { window } from '@kit.ArkUI';
import { AppStore } from '../store/AppStore';
import { SurveyStore, APP_VERSION } from '../store/SurveyStore';
import { AppShell } from '../components/AppShell';
import { WifiScanner } from '../wifi/WifiScanner';
import { iperf3Version } from '../wifi/Iperf';
import { palette, vpRatio } from '../components/Ui';
import { initLang, t } from '../common/I18n';

@Entry
@Component
struct Index {
  @State private ready: boolean = false;
  @State private failed: string = '';
  /** The theme switches by rebuilding the shell, so every palette() re-reads it. */
  @StorageLink('dark') dark: boolean = false;
  /** The language switches the same way, so every t() re-reads it. */
  @StorageLink('lang') lang: string = 'zh';

  aboutToAppear(): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      SurveyStore.init(context);
      AppStore.status.version = APP_VERSION;
      AppStore.status.mockMode = AppStorage.get<boolean>('mockMode') ?? false;
      AppStore.status.iperf3Version = iperf3Version();
      AppStore.status.osName = `HarmonyOS ${deviceInfo.osFullName}`;
      AppStore.status.osRelease = deviceInfo.osFullName;
      AppStore.dark = AppStorage.get<boolean>('dark') ?? false;
      AppStore.init(context.resourceManager);
      // the saved language, before the first frame that shows text
      initLang(context).catch(() => {
      });
      this.ready = true;
      this.readSystemInsets();
      WifiScanner.ensurePermissions(context).catch(() => {
        // denied: measurements show the reason
      });
    } catch (e) {
      this.failed = e instanceof Error ? e.message : String(e);
    }
  }

  /**
   * The window is edge to edge (EntryAbility turns on the full-screen layout),
   * so the page must know how tall the status bar and the navigation indicator
   * are: the header is pushed down by the first, the content keeps clear of the
   * second. Both are published in vp for the shell to pad with.
   */
  private readSystemInsets(): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      window.getLastWindow(context).then((win: window.Window) => {
        const status: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const nav: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        const density: number = vpRatio();
        AppStorage.setOrCreate<number>('safeTop', status.topRect.height / density);
        AppStorage.setOrCreate<number>('safeBottom',
          Math.max(nav.bottomRect.height, nav.topRect.height) / density);
      }).catch(() => {
      });
    } catch (e) {
      AppStorage.setOrCreate<number>('safeTop', 0);
      AppStorage.setOrCreate<number>('safeBottom', 0);
    }
  }

  build() {
    Stack() {
      if (this.ready) {
        // The shell is rebuilt when the language or the theme changes: an
        // if-branch is the only way to make ArkUI throw the subtree away, and
        // only then does every t() and every palette() call in every tab run
        // again. Neither is a tracked dependency of the UI: t() and palette()
        // read a plain module state, so changing the language or `dark` alone
        // only repaints the few attributes that bind to the state directly
        // (the sun/moon glyph) and leaves every colour as it was. Changing
        // .id alone does not recreate the component either.
        if (this.lang === 'en' && this.dark) {
          AppShell({ themeEpoch: 1 })
            .id('shell-en-dark')
        } else if (this.lang === 'en') {
          AppShell({ themeEpoch: 0 })
            .id('shell-en-light')
        } else if (this.dark) {
          AppShell({ themeEpoch: 1 })
            .id('shell-zh-dark')
        } else {
          AppShell({ themeEpoch: 0 })
            .id('shell-zh-light')
        }
      } else {
        Column({ space: 8 }) {
          Text(t('Undamap'))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(palette().foreground)
          Text(this.failed !== '' ? this.failed : t('Loading survey'))
            .fontSize(14)
            .fontColor(palette().mutedForeground)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(palette().background)
    // The page fills the whole window, under both system bars; the shell pads
    // its own content by the two insets instead.
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((oldValue: Area, newValue: Area) => {
      AppStorage.setOrCreate<number>('windowHeight', Number(newValue.height));
      AppStorage.setOrCreate<number>('windowWidth', Number(newValue.width));
    })
  }
}
