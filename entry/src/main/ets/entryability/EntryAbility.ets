/*
 * EntryAbility - the app's window. Besides loading pages/Index it records
 * the developer mock mode (started with `-p mock true`), which mirrors the
 * web app's WIFI_HEATMAPPER_MOCK=1 and lets the UI run without Wi-Fi.
 */
import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x1290;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'WHM/ability', 'Failed to set colorMode: %{public}s', JSON.stringify(err));
    }
    const params = want.parameters;
    if (params !== undefined) {
      const mock = params['mock'];
      if (mock === 'true' || mock === true) {
        AppStorage.setOrCreate<boolean>('mockMode', true);
      }
    }
    hilog.info(DOMAIN, 'WHM/ability', '%{public}s', 'Ability onCreate');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'WHM/ability', 'Failed to load the content: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        const mainWindow = windowStage.getMainWindowSync();
        // Draw edge to edge: the page then paints under the status bar and the
        // navigation bar, and Index/AppShell add the insets back as padding, so
        // no system-coloured band is left at the bottom of the window.
        mainWindow.setWindowLayoutFullScreen(true);
        mainWindow.setWindowSystemBarProperties({
          statusBarContentColor: '#000000',
          navigationBarContentColor: '#000000',
        });
      } catch (e) {
        hilog.warn(DOMAIN, 'WHM/ability', 'Window setup failed: %{public}s', JSON.stringify(e));
      }
    });
  }

  onWindowStageDestroy(): void {
  }

  onForeground(): void {
  }

  onBackground(): void {
  }
}
