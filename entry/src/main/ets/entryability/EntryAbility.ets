import UIAbility from '@ohos.app.ability.UIAbility';
import window from '@ohos.window';
import { AbilityConstant, Configuration, ConfigurationConstant, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LocalStoreService } from '../services/LocalStoreService';
import { SessionService } from '../services/SessionService';
import { DohService } from '../services/DohService';
import { ThemeManager } from '../common/Theme';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate('abilityContext', this.context);
    AppStorage.setOrCreate('safeAreaTop', 38);
    AppStorage.setOrCreate('safeAreaBottom', 16);
    AppStorage.setOrCreate('windowWidthVp', 390);
    AppStorage.setOrCreate('appThemeMode', 'auto');
    AppStorage.setOrCreate('appThemePreset', 'classic');
    AppStorage.setOrCreate('appFontScale', 1.0);
    AppStorage.setOrCreate('showBlockedContent', false);
    AppStorage.setOrCreate('hideSignatures', false);
    AppStorage.setOrCreate('terminalTheme', 'follow');
    AppStorage.setOrCreate('nestedReplyMode', 'tree');
    AppStorage.setOrCreate('readHistoryVersion', 0);
    AppStorage.setOrCreate('sessionSignedIn', false);
    AppStorage.setOrCreate('sessionGeneration', 0);
    AppStorage.setOrCreate('unreadTotalCount', 0);
    AppStorage.setOrCreate('selfUid', 0);
    AppStorage.setOrCreate('selfRank', 0);
    AppStorage.setOrCreate('pendingDeepLinkUrl', '');
    AppStorage.setOrCreate('deepLinkToken', 0);

    this.syncSystemConfiguration(this.context?.config);
    void LocalStoreService.getInstance().ensureInitialized(this.context).then(() => {
      const settings = LocalStoreService.getInstance().getSettings();
      const sysMode = AppStorage.get<number>('systemColorMode') ??
        ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      ThemeManager.applySystemBars(settings.themeMode, sysMode, settings.themePreset);
      SessionService.getInstance().sync(false);
    });
    void DohService.getInstance().init(this.context);

    this.handleIncomingWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.handleIncomingWant(want);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppStorage.setOrCreate('mainWindowStage', windowStage);

    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        return;
      }
      this.setupWindowMetrics(windowStage);
      const settings = LocalStoreService.getInstance().getSettings();
      const sysMode = AppStorage.get<number>('systemColorMode') ??
        ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      ThemeManager.applySystemBars(settings.themeMode, sysMode, settings.themePreset);
    });
  }

  onConfigurationUpdate(config: Configuration): void {
    this.syncSystemConfiguration(config);
    const settings = LocalStoreService.getInstance().getSettings();
    const sysMode = AppStorage.get<number>('systemColorMode') ??
      ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    ThemeManager.applySystemBars(settings.themeMode, sysMode);
  }

  private syncSystemConfiguration(config: Configuration | undefined): void {
    AppStorage.setOrCreate(
      'systemColorMode',
      config?.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
    );
  }

  private handleIncomingWant(want: Want | undefined): void {
    if (!want || !want.uri || want.uri.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingDeepLinkUrl', want.uri);
    const token = AppStorage.get<number>('deepLinkToken') ?? 0;
    AppStorage.setOrCreate('deepLinkToken', token + 1);
  }

  private setupWindowMetrics(windowStage: window.WindowStage): void {
    try {
      const mainWin = windowStage.getMainWindowSync();
      const uiContext = mainWin.getUIContext();

      const updateMetrics = (): void => {
        try {
          const props = mainWin.getWindowProperties();
          const widthVp = uiContext.px2vp(props.windowRect.width);
          if (widthVp > 0) {
            AppStorage.setOrCreate('windowWidthVp', widthVp);
          }
          const sysArea = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
          const navArea = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
          const topVp = uiContext.px2vp(sysArea.topRect.height);
          const bottomVp = Math.max(
            uiContext.px2vp(sysArea.bottomRect.height),
            uiContext.px2vp(navArea.bottomRect.height)
          );
          AppStorage.setOrCreate('safeAreaTop', topVp > 0 ? topVp : 0);
          AppStorage.setOrCreate('safeAreaBottom', bottomVp > 0 ? bottomVp : 0);
        } catch (_e) {
          // ignore
        }
      };

      updateMetrics();
      mainWin.on('windowSizeChange', () => {
        updateMetrics();
      });
      mainWin.on('avoidAreaChange', () => {
        updateMetrics();
      });
    } catch (_e) {
      // ignore
    }
  }
}
