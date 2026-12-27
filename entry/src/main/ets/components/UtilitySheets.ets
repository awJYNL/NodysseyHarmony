import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import { ThemeMode, ThemePreset } from '../model/ForumModels';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { SessionService } from '../services/SessionService';
import { WebFetchBridge } from '../services/WebFetchBridge';
import { LocalStoreService } from '../services/LocalStoreService';
import { DohService } from '../services/DohService';

/**
 * Cloudflare & Cookie sync status sheet (`modal-cookie`).
 */
@Component
export struct CookieSyncSheet {
  @Prop tokens: ThemeTokens;
  onOpenChallenge?: () => void;
  onOpenSignIn?: () => void;
  onOpenDns?: () => void;
  onClose?: () => void;

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 14 }) {
        Row() {
          Text('连接状态与 Cookie 同步')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        Column({ space: 8 }) {
          Row() {
            Text('直连引擎')
              .fontSize(12.5)
              .fontColor(this.tokens.textSecondary)
            Blank()
            Text(DohService.getInstance().getLastApplyStatus())
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.statusOkText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 210 })
          }
          .width('100%')

          Row() {
            Text('ArkWeb 网页通道')
              .fontSize(12.5)
              .fontColor(this.tokens.textSecondary)
            Blank()
            Text(WebFetchBridge.getInstance().isReady() ? '已就绪' : '初始化中')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.statusOkText)
          }
          .width('100%')

          Row() {
            Text('登录会话 Cookie')
              .fontSize(12.5)
              .fontColor(this.tokens.textSecondary)
            Blank()
            Text(
              SessionService.getInstance().isSignedIn()
                ? `已登录 (${SessionService.getInstance().peek().cookieCount} 条)`
                : '未登录（游客态）'
            )
              .fontSize(12.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(
                SessionService.getInstance().isSignedIn()
                  ? this.tokens.statusOkText
                  : this.tokens.textMuted
              )
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.bgElevated)
        .borderRadius(16)

        Row({ space: 10 }) {
          Button('重新过盾同步')
            .layoutWeight(1)
            .height(42)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(16)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
              if (this.onOpenChallenge) {
                this.onOpenChallenge();
              }
            })

          Button('账号登录')
            .layoutWeight(1)
            .height(42)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.pastelMistText)
            .backgroundColor(this.tokens.pastelMistBg)
            .borderRadius(16)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
              if (this.onOpenSignIn) {
                this.onOpenSignIn();
              }
            })
        }
        .width('100%')

        Button('免代理直连与 ECH 诊断')
          .width('100%')
          .height(40)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.pastelCyanText)
          .backgroundColor(this.tokens.pastelCyanBg)
          .borderRadius(16)
          .onClick(() => {
            if (this.onClose) {
              this.onClose();
            }
            if (this.onOpenDns) {
              this.onOpenDns();
            }
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * Real NodeSeek account session manager (replaces mock preset account switcher).
 */
@Component
export struct AccountSwitchSheet {
  @Prop tokens: ThemeTokens;
  @Prop signedInName: string = '';
  @Prop signedInUid: number = 0;
  @State showSignOutConfirm: boolean = false;
  onWebSignIn?: () => void;
  onOpenSelfSpace?: () => void;
  onSignOut?: () => void;
  onClose?: () => void;

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Text('账号与会话管理')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        Row({ space: 12 }) {
          Stack() {
            Text(this.signedInName.length > 0 ? this.signedInName.slice(0, 1).toUpperCase() : '?')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .width(42)
          .height(42)
          .borderRadius(14)
          .backgroundColor(SessionService.getInstance().isSignedIn() ? this.tokens.brandPrimary : this.tokens.textMuted)

          Column({ space: 2 }) {
            Text(SessionService.getInstance().isSignedIn() ? (this.signedInName || '已登录用户') : '当前未登录（游客态）')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
            Text(
              SessionService.getInstance().isSignedIn()
                ? (this.signedInUid > 0 ? `UID ${this.signedInUid} · Cookie 会话有效` : 'Cookie 会话有效')
                : '登录后可同步发帖、签到、收藏与站内私信'
            )
              .fontSize(11)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.bgElevated)
        .borderRadius(16)

        if (SessionService.getInstance().isSignedIn() && this.signedInUid > 0) {
          Button('查看我的个人主页')
            .width('100%')
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.pastelMistText)
            .backgroundColor(this.tokens.pastelMistBg)
            .borderRadius(14)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
              if (this.onOpenSelfSpace) {
                this.onOpenSelfSpace();
              }
            })
        }

        Button(SessionService.getInstance().isSignedIn() ? '重新登录 / 切换账号' : '登录 NodeSeek 账号')
          .width('100%')
          .height(42)
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(16)
          .onClick(() => {
            if (this.onClose) {
              this.onClose();
            }
            if (this.onWebSignIn) {
              this.onWebSignIn();
            }
          })

        if (SessionService.getInstance().isSignedIn()) {
          Button('退出当前账号')
            .width('100%')
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.pastelCoralText)
            .backgroundColor(this.tokens.pastelCoralBg)
            .borderRadius(14)
            .onClick(() => {
              this.showSignOutConfirm = true;
            })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })

      // Danger confirmation dialog for Sign Out
      if (this.showSignOutConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#77000000')
            .onClick(() => {
              this.showSignOutConfirm = false;
            })

          Column({ space: 14 }) {
            Text('确认退出当前账号？')
              .fontSize(16.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.badgeCoral)
              .width('100%')
            Text('退出后本机将清理以下数据：\n• NodeSeek 登录态与会话 Cookie\n• 本地缓存的个人资料与未读计数\n• 下次使用需要重新完成登录验证')
              .fontSize(13)
              .lineHeight(20)
              .fontColor(this.tokens.textSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button('取消')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(this.tokens.textPrimary)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(19)
                .onClick(() => {
                  this.showSignOutConfirm = false;
                })
              Button('确认退出')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .backgroundColor(this.tokens.badgeCoral)
                .borderRadius(19)
                .onClick(() => {
                  this.showSignOutConfirm = false;
                  if (this.onClose) {
                    this.onClose();
                  }
                  if (this.onSignOut) {
                    this.onSignOut();
                  }
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 340 })
          .padding(20)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(22)
          .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * Real Image Bed launcher (opens NodeImage or NodeSeek web uploader + Markdown template copy).
 */
@Component
export struct ImageBedSheet {
  @Prop tokens: ThemeTokens;
  onOpenNodeImage?: () => void;
  onOpenNodeSeekUploader?: () => void;
  onClose?: () => void;

  private copyMarkdownTemplate(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, '![图片描述](https://)');
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制 Markdown 图片语法模板' });
    } catch (_e) {
      // ignore
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Text('NodeSeek 快捷图床')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        Row({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.arrow_up_icloud'))
            .fontSize(24)
            .fontColor([this.tokens.brandPrimary])
          Column({ space: 2 }) {
            Text('打开 NodeImage 社区图床')
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
            Text('nodeimage.com · 上传后复制 Markdown 外链回贴即可')
              .fontSize(11)
              .fontColor(this.tokens.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.tokens.brandPrimary])
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.brandSoft)
        .borderRadius(16)
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
          if (this.onOpenNodeImage) {
            this.onOpenNodeImage();
          }
        })

        Row({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.doc_plaintext'))
            .fontSize(22)
            .fontColor([this.tokens.pastelCyanText])
          Column({ space: 2 }) {
            Text('打开 NodeSeek 官方网页发帖/传图')
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.tokens.textPrimary)
            Text('复用当前登录 Cookie，支持网页编辑器原生上传')
              .fontSize(11)
              .fontColor(this.tokens.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.tokens.textMuted])
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.bgElevated)
        .borderRadius(16)
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
          if (this.onOpenNodeSeekUploader) {
            this.onOpenNodeSeekUploader();
          }
        })

        Button('复制 Markdown 图片语法 ![描述](链接)')
          .width('100%')
          .height(38)
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.tokens.textSecondary)
          .backgroundColor(this.tokens.bgElevated)
          .borderRadius(14)
          .onClick(() => {
            this.copyMarkdownTemplate();
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * Preferences & Theme quick sheet (`modal-settings`).
 */
@Component
export struct SettingsSheet {
  @Prop tokens: ThemeTokens;
  @Prop currentThemeMode: ThemeMode = 'auto';
  @Prop currentThemePreset: ThemePreset = 'classic';
  onSelectTheme?: (mode: ThemeMode) => void;
  onSelectPreset?: (preset: ThemePreset) => void;
  onOpenDns?: () => void;
  onOpenFullSettings?: () => void;
  onClose?: () => void;

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Text('偏好设置')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        Row({ space: 8 }) {
          this.modePill('跟随系统', 'auto')
          this.modePill('浅色模式', 'light')
          this.modePill('深色模式', 'dark')
        }
        .width('100%')

        Row({ space: 8 }) {
          this.presetPill('经典青灰', 'classic')
          this.presetPill('纸墨 (Ink Paper)', 'ink_paper')
        }
        .width('100%')

        Row() {
          Column({ space: 2 }) {
            Text('免代理直连与 ECH 诊断')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandPrimary)
            Text('配置 Rust 真 ECH 引擎、美西/日本优选线路与实时自检')
              .fontSize(10.5)
              .fontColor(this.tokens.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.tokens.brandPrimary])
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.brandSoft)
        .borderRadius(16)
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
          if (this.onOpenDns) {
            this.onOpenDns();
          }
        })

        Row() {
          Text('清理本地列表与网页缓存')
            .fontSize(13)
            .fontColor(this.tokens.textPrimary)
            .layoutWeight(1)
          Text('清理')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandPrimary)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.bgElevated)
        .borderRadius(16)
        .onClick(() => {
          void LocalStoreService.getInstance().clearSessionCaches().then(() => {
            promptAction.showToast({ message: '已清理本地缓存' });
          });
          if (this.onClose) {
            this.onClose();
          }
        })

        Row() {
          Text('高级设置（字号 / 屏蔽 / 历史 / 关于）')
            .fontSize(13)
            .fontColor(this.tokens.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.tokens.textMuted])
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.tokens.bgElevated)
        .borderRadius(16)
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
          if (this.onOpenFullSettings) {
            this.onOpenFullSettings();
          }
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  presetPill(label: string, preset: ThemePreset) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.currentThemePreset === preset ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.currentThemePreset === preset ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.currentThemePreset === preset ? this.tokens.brandPrimary : this.tokens.bgElevated)
      .borderRadius(14)
      .height(36)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        if (this.onSelectPreset) {
          this.onSelectPreset(preset);
        }
      })
  }

  @Builder
  modePill(label: string, mode: ThemeMode) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.currentThemeMode === mode ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.currentThemeMode === mode ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.currentThemeMode === mode ? this.tokens.brandPrimary : this.tokens.bgElevated)
      .borderRadius(14)
      .height(36)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        if (this.onSelectTheme) {
          this.onSelectTheme(mode);
        }
      })
  }
}
