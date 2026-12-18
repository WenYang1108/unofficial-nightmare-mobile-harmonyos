import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x004E4D;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'NightmareHM', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'NightmareHM', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'NightmareHM', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'NightmareHM', 'Succeeded in loading the content.');
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, 'NightmareHM', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }

    this.setupWindow();
  }

  private async setupWindow(): Promise<void> {
    try {
      const win: window.Window = await window.getLastWindow(this.context);
      // Headless canvas app: use the whole tablet and keep it landscape like the
      // original Android app, which only ships a landscape canvas.
      await win.setWindowLayoutFullScreen(true);
      await win.setPreferredOrientation(window.Orientation.LANDSCAPE);
      win.setWindowSystemBarEnable([]);
    } catch (err) {
      hilog.error(DOMAIN, 'NightmareHM', 'window setup failed: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'NightmareHM', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
  }

  onBackground(): void {
  }
}
