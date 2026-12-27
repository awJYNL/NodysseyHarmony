import promptAction from '@ohos.promptAction';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { AppSettings, NestedReplyMode, TerminalThemeMode, ThemeMode, ThemePreset } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { ThemeManager } from '../common/Theme';
import { AppPalette, AppTheme } from '../theme/AppTheme';
import { LocalStoreService } from '../services/LocalStoreService';
import { SessionService } from '../services/SessionService';
import { WebFetchBridge } from '../services/WebFetchBridge';
import { DohService } from '../services/DohService';

@Component
export struct SettingsPage {
  @Prop palette: AppPalette;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('systemColorMode') systemColorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;

  @State settings: AppSettings = LocalStoreService.getInstance().getSettings();
  @State uaPreview: string = '';
  @State cookieCount: number = 0;
  @State hasClearance: boolean = false;
  @State isSignedIn: boolean = false;
  @State bridgeReady: boolean = false;

  private readonly store: LocalStoreService = LocalStoreService.getInstance();
  private readonly session: SessionService = SessionService.getInstance();

  onBack?: () => void;
  onOpenTerms?: () => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) => void;

  aboutToAppear(): void {
    this.settings = this.store.getSettings();
    this.refreshDiagnostics();
  }

  private refreshDiagnostics(): void {
    const snap = this.session.peek();
    this.uaPreview = this.session.getUserAgent();
    this.cookieCount = snap.cookieCount;
    this.hasClearance = snap.hasClearance;
    this.isSignedIn = snap.isSignedIn;
    this.bridgeReady = WebFetchBridge.getInstance().isReady();
  }

  private async saveUpdatedSettings(next: AppSettings): Promise<void> {
    this.settings = next;
    await this.store.saveSettings(next);
    ThemeManager.applySystemBars(next.themeMode, this.systemColorMode, next.themePreset);
    AppTheme.applySystemChrome(next.themeMode, this.systemColorMode, next.themePreset);
  }

  private async updateTheme(mode: ThemeMode): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: mode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async updatePreset(preset: ThemePreset): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: preset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async updateTerminalTheme(term: TerminalThemeMode): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: term,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async updateNestedMode(nested: NestedReplyMode): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: nested,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async updateFontScale(scale: number): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: scale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async toggleHideSignatures(val: boolean): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: val,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  private async toggleShowBlocked(val: boolean): Promise<void> {
    await this.saveUpdatedSettings({
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: val,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    });
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(this.palette.textPrimary)
          .padding({ left: 4, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onBack) {
              this.onBack();
            }
          })
        Text('设置')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      Scroll() {
        Column({ space: 14 }) {
          // Appearance
          Column({ space: 12 }) {
            Text('外观与主题')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.textPrimary)
              .width('100%')

            Row({ space: 8 }) {
              this.themeChip('跟随系统', 'auto')
              this.themeChip('浅色', 'light')
              this.themeChip('深色', 'dark')
            }
            .width('100%')

            Text('主题风格预设（支持浅色 / 深色双模式）')
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')
              .margin({ top: 4 })

            Row({ space: 8 }) {
              this.presetChip('经典青灰', 'classic')
              this.presetChip('纸墨 (Ink Paper)', 'ink_paper')
            }
            .width('100%')

            Text('终端 / 测评报告配色')
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')
              .margin({ top: 4 })

            Row({ space: 8 }) {
              this.terminalChip('跟随应用', 'follow')
              this.terminalChip('浅色终端', 'light')
              this.terminalChip('深色终端', 'dark')
            }
            .width('100%')

            Text('阅读字号缩放')
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')
              .margin({ top: 4 })

            Row({ space: 8 }) {
              this.fontChip('紧凑', 0.92)
              this.fontChip('标准', 1.0)
              this.fontChip('舒适', 1.1)
              this.fontChip('大字', 1.22)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })

          // Reading & Privacy
          Column({ space: 12 }) {
            Text('帖子阅读与缓存')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.textPrimary)
              .width('100%')

            Text('评论楼中楼默认样式')
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')

            Row({ space: 8 }) {
              this.nestedChip('关闭', 'off')
              this.nestedChip('归组', 'grouped')
              this.nestedChip('树状', 'tree')
              this.nestedChip('内嵌', 'inline')
            }
            .width('100%')

            Divider().color(this.palette.divider)

            Row() {
              Column({ space: 2 }) {
                Text('隐藏主帖和回复签名')
                  .fontSize(14.5)
                  .fontColor(this.palette.textPrimary)
                Text('隐藏用户签名与分隔线，不影响正文内容')
                  .fontSize(12)
                  .fontColor(this.palette.textMuted)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.hideSignatures })
                .selectedColor(this.palette.accent)
                .onChange((isOn: boolean) => {
                  void this.toggleHideSignatures(isOn);
                })
            }
            .width('100%')

            Divider().color(this.palette.divider)

            Row() {
              Column({ space: 2 }) {
                Text('临时显示被屏蔽内容')
                  .fontSize(14.5)
                  .fontColor(this.palette.textPrimary)
                Text('仅在本次运行生效，重启应用后自动恢复隐藏')
                  .fontSize(12)
                  .fontColor(this.palette.textMuted)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.showBlockedContent })
                .selectedColor(this.palette.accent)
                .onChange((isOn: boolean) => {
                  void this.toggleShowBlocked(isOn);
                })
            }
            .width('100%')

            Divider().color(this.palette.divider)

            Row() {
              Column({ space: 2 }) {
                Text('清除本地列表缓存')
                  .fontSize(14.5)
                  .fontColor(this.palette.textPrimary)
                Text('保留登录会话与设置，清理已缓存的帖子列表')
                  .fontSize(12)
                  .fontColor(this.palette.textMuted)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Button('清理')
                .height(32)
                .fontSize(12.5)
                .fontColor(this.palette.accentText)
                .backgroundColor(this.palette.accentSoft)
                .borderRadius(16)
                .onClick(() => {
                  void this.store.clearSessionCaches().then(() => {
                    promptAction.showToast({ message: '缓存已清理' });
                  });
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })

          // Network & Session Diagnostics
          Column({ space: 8 }) {
            Row() {
              Text('会话与网络诊断')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.textPrimary)
              Blank()
              Text('刷新状态')
                .fontSize(12.5)
                .fontColor(this.palette.accent)
                .onClick(() => this.refreshDiagnostics())
            }
            .width('100%')

            Text(`网络传输通道：${DohService.getInstance().shouldUseNativeEch() ? DohService.getInstance().getLastApplyStatus() : (this.bridgeReady ? 'ArkWeb Chromium Fetch Bridge（已就绪）' : '原生 HTTP 回退')}`)
              .fontSize(13)
              .fontColor(DohService.getInstance().shouldUseNativeEch() || this.bridgeReady ? this.palette.badgeSuccess : this.palette.textSecondary)
              .width('100%')
            Text(`登录状态：${this.isSignedIn ? '已检测到会话 Cookie' : '未登录（游客模式）'}`)
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')
            Text(`Cloudflare 通行证 (cf_clearance)：${this.hasClearance ? '已持有' : '未持有'} · 共 ${this.cookieCount} 条 Cookie`)
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .width('100%')
            Text(`运行时 ArkWeb UA：${this.uaPreview}`)
              .fontSize(11.5)
              .fontColor(this.palette.textMuted)
              .width('100%')

            Row({ space: 10 }) {
              Button('手动过盾验证')
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(this.palette.accentText)
                .backgroundColor(this.palette.accentSoft)
                .borderRadius(18)
                .onClick(() => {
                  if (this.onOpenWebAuth) {
                    this.onOpenWebAuth('challenge', `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
                  }
                })
              Button('查看服务条款')
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(this.palette.textPrimary)
                .backgroundColor(this.palette.surfaceMuted)
                .borderRadius(18)
                .onClick(() => {
                  if (this.onOpenTerms) {
                    this.onOpenTerms();
                  }
                })
            }
            .width('100%')
            .margin({ top: 4 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })

          // About card
          Column({ space: 6 }) {
            Text('关于 Nodyssey for HarmonyOS')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.textPrimary)
              .width('100%')
            Text('版本 1.0.0 (Phase 1) · HarmonyOS NEXT (API 20) 原生 ArkTS/ArkUI 实现')
              .fontSize(12.5)
              .fontColor(this.palette.textSecondary)
              .width('100%')
            Text('架构与站点协议参考开源项目 5151561/nodyssey（GPL-3.0）。本应用与 NodeSeek 官方无关，请求频率保持克制，不上传任何凭据或 Cookie。')
              .fontSize(12)
              .fontColor(this.palette.textMuted)
              .lineHeight(18)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })
        }
        .padding({ left: 14, right: 14, top: 14, bottom: 28 })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  themeChip(label: string, mode: ThemeMode) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.settings.themeMode === mode ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.settings.themeMode === mode ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.settings.themeMode === mode ? this.palette.accent : this.palette.surfaceMuted)
      .borderRadius(14)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.updateTheme(mode);
      })
  }

  @Builder
  presetChip(label: string, preset: ThemePreset) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.settings.themePreset === preset ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.settings.themePreset === preset ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.settings.themePreset === preset ? this.palette.accent : this.palette.surfaceMuted)
      .borderRadius(14)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.updatePreset(preset);
      })
  }

  @Builder
  terminalChip(label: string, term: TerminalThemeMode) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.settings.terminalTheme === term ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.settings.terminalTheme === term ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.settings.terminalTheme === term ? this.palette.accent : this.palette.surfaceMuted)
      .borderRadius(14)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.updateTerminalTheme(term);
      })
  }

  @Builder
  nestedChip(label: string, mode: NestedReplyMode) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.settings.nestedReplyMode === mode ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.settings.nestedReplyMode === mode ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.settings.nestedReplyMode === mode ? this.palette.accent : this.palette.surfaceMuted)
      .borderRadius(14)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.updateNestedMode(mode);
      })
  }

  @Builder
  fontChip(label: string, scale: number) {
    Text(label)
      .fontSize(13)
      .fontWeight(Math.abs(this.settings.fontScale - scale) < 0.03 ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(
        Math.abs(this.settings.fontScale - scale) < 0.03 ? this.palette.accentOnSolid : this.palette.textSecondary
      )
      .backgroundColor(
        Math.abs(this.settings.fontScale - scale) < 0.03 ? this.palette.accent : this.palette.surfaceMuted
      )
      .borderRadius(14)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.updateFontScale(scale);
      })
  }
}
