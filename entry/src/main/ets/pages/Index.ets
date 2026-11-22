/**
 * Index.ets - the app's only page: start the store, then show the shell.
 */
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AppStore } from '../store/AppStore';
import { SurveyStore, APP_VERSION } from '../store/SurveyStore';
import { AppShell } from '../components/AppShell';
import { WifiScanner } from '../wifi/WifiScanner';
import { iperf3Version } from '../wifi/Iperf';
import { palette } from '../components/Ui';

@Entry
@Component
struct Index {
  @State private ready: boolean = false;
  @State private failed: string = '';
  /** The theme switches by rebuilding the shell, so every palette() re-reads it. */
  @StorageLink('dark') dark: boolean = false;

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
      this.ready = true;
      WifiScanner.ensurePermissions(context).catch(() => {
        // denied: measurements show the reason
      });
    } catch (e) {
      this.failed = e instanceof Error ? e.message : String(e);
    }
  }

  build() {
    Stack() {
      if (this.ready) {
        if (this.dark) {
          AppShell({ themeEpoch: 1 })
            .id('shell-dark')
        } else {
          AppShell({ themeEpoch: 0 })
            .id('shell-light')
        }
      } else {
        Column({ space: 8 }) {
          Text('Wi-Fi Heatmapper')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(palette().foreground)
          Text(this.failed !== '' ? this.failed : 'Loading survey')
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
    .onAreaChange((oldValue: Area, newValue: Area) => {
      AppStorage.setOrCreate<number>('windowHeight', Number(newValue.height));
      AppStorage.setOrCreate<number>('windowWidth', Number(newValue.width));
    })
  }
}
