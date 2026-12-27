import promptAction from '@ohos.promptAction';
import { UserProfile } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { ProfileRepository } from '../services/ProfileRepository';
import { SessionService } from '../services/SessionService';
import { DohService } from '../services/DohService';
import { UserAvatarView } from '../components/UserAvatarView';

/**
 * Tab 4: 我的 (Profile) — 100% real data & real interactive actions, zero toast-only placeholders.
 */
@Component
export struct ProfilePage {
  @Prop tokens: ThemeTokens;
  @Prop checkedIn: boolean = false;
  @Link drumsticks: number;
  @Prop vpsExpiringCount: number = 0;
  @Prop hasTradeUnread: boolean = false;
  @Prop hasPostDraft: boolean = false;

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;
  @StorageProp('nativeEchActive') nativeEchActive: boolean = true;
  @StorageProp('vpnOrProxyActive') vpnOrProxyActive: boolean = false;

  @State liveProfile: UserProfile | null = null;
  @State starsCount: number = 0;
  @State userLevel: number = 1;
  @State isSignedIn: boolean = false;

  private readonly profileRepo: ProfileRepository = ProfileRepository.getInstance();
  private readonly session: SessionService = SessionService.getInstance();

  onCheckIn?: () => void;
  onToggleTheme?: () => void;
  onOpenModal?: (modalId: string) => void;
  onOpenMyTrade?: () => void;
  onOpenCollection?: (mode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments', uid: number) => void;
  onOpenGrowth?: () => void;
  onOpenNetworkDns?: () => void;
  onOpenImageHost?: () => void;
  onOpenFollowList?: (initialTab: number) => void;
  onOpenInvite?: () => void;
  onOpenTerms?: () => void;
  onOpenSelfSpace?: (uid: number, name: string) => void;
  onOpenFullSettings?: () => void;
  onOpenWebPage?: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) => void;
  onOpenAwardFeed?: () => void;
  onOpenBoard?: (slug: string, title: string) => void;
  onOpenSearch?: (keyword: string, boardSlug: string) => void;
  onProfileLoaded?: (profile: UserProfile | null) => void;

  aboutToAppear(): void {
    void this.loadSelfProfile();
  }

  onSessionChanged(): void {
    void this.loadSelfProfile();
  }

  private async loadSelfProfile(): Promise<void> {
    this.isSignedIn = this.session.isSignedIn();
    if (!this.isSignedIn) {
      this.liveProfile = null;
      this.drumsticks = 0;
      this.starsCount = 0;
      this.userLevel = 1;
      if (this.onProfileLoaded) {
        this.onProfileLoaded(null);
      }
      return;
    }
    try {
      const p = await this.profileRepo.fetchSelfProfile(false);
      this.liveProfile = p;
      this.drumsticks = p.chickenCount;
      this.starsCount = p.starCount;
      this.userLevel = p.rank > 0 ? p.rank : 1;
      if (this.onProfileLoaded) {
        this.onProfileLoaded(p);
      }
    } catch (_e) {
      // Keep current state
    }
  }

  private nextLevelTarget(): number {
    return NodeSeekSite.levelChickenSpan(this.userLevel).next;
  }

  private levelPercent(): number {
    if (!this.isSignedIn) {
      return 0;
    }
    const target = Math.max(1, this.nextLevelTarget());
    return Math.max(0, Math.min(100, Math.round((this.drumsticks / target) * 100)));
  }

  private triggerModal(id: string): void {
    if (this.onOpenModal) {
      this.onOpenModal(id);
    }
  }

  private requireSignInThen(action: () => void): void {
    if (!this.session.isSignedIn()) {
      promptAction.showToast({ message: '请先登录 NodeSeek 账号' });
      if (this.onOpenWebPage) {
        this.onOpenWebPage('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
      }
      return;
    }
    action();
  }

  build() {
    Column() {
      // Top bar: Connection / ECH status pill + Settings gear
      Row() {
        Row({ space: 6 }) {
          Column()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(this.tokens.statusOkText)
          Text(
            this.vpnOrProxyActive
              ? (this.isSignedIn ? '代理模式 · 已登录' : '代理模式 · 已避让 ECH')
              : (this.nativeEchActive
                ? (this.isSignedIn ? 'ECH 直连 · 已登录' : 'ECH 直连 · 游客态')
                : (this.isSignedIn ? 'CF 正常 · Cookie 有效' : '连接状态 · 点击设置'))
          )
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tokens.statusOkText)
        }
        .padding({ left: 11, right: 11, top: 6, bottom: 6 })
        .backgroundColor(this.tokens.bgCard)
        .borderRadius(16)
        .shadow({ radius: 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
        .onClick(() => this.triggerModal('cookie'))

        Blank()

        Stack() {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(21)
            .fontColor([this.tokens.iconColor])
        }
        .width(34)
        .height(34)
        .onClick(() => this.triggerModal('settings'))
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

      Scroll() {
        Column({ space: 12 }) {
          // 1. User Identity Card
          Column() {
            Row({ space: 12 }) {
              UserAvatarView({
                imageUrl: this.liveProfile ? this.liveProfile.avatarUrl : '',
                displayName: this.liveProfile ? this.liveProfile.name : 'N',
                avatarSize: 48,
                cornerRadius: 16,
                fallbackColor: this.isSignedIn ? this.tokens.avatarCoral : this.tokens.textMuted
              })

              Column({ space: 3 }) {
                Text(this.isSignedIn ? (this.liveProfile ? this.liveProfile.name : '同步资料中...') : '点击登录 NodeSeek')
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(
                  this.liveProfile
                    ? `${this.liveProfile.createdAt ? this.liveProfile.createdAt.slice(0, 7) + ' 注册' : 'NodeSeek 成员'} · UID ${this.liveProfile.uid}`
                    : (this.isSignedIn ? '已同步登录 Cookie' : '登录后解锁签到、发帖、私信与收藏')
                )
                  .fontSize(11)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .onClick(() => {
                if (!this.isSignedIn && this.onOpenWebPage) {
                  this.onOpenWebPage('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
                } else {
                  this.triggerModal('accounts');
                }
              })

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
                  .fontSize(13)
                  .fontColor([this.tokens.textSecondary])
                Text(this.isSignedIn ? '账号' : '登录')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.tokens.textSecondary)
              }
              .padding({ left: 11, right: 11, top: 6, bottom: 6 })
              .backgroundColor(this.tokens.bgPage)
              .borderRadius(16)
              .onClick(() => {
                if (!this.isSignedIn && this.onOpenWebPage) {
                  this.onOpenWebPage('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
                } else {
                  this.triggerModal('accounts');
                }
              })
            }
            .width('100%')

            // 3 Pastel Asset Blocks
            Row({ space: 8 }) {
              this.assetTile('鸡腿', this.isSignedIn ? `${this.drumsticks}` : '--', this.tokens.pastelLavenderBg, this.tokens.pastelLavenderText)
              this.assetTile('星辰', this.isSignedIn ? `${this.starsCount}` : '--', this.tokens.pastelMistBg, this.tokens.pastelMistText)
              this.assetTile('等级', this.isSignedIn ? `Lv ${this.userLevel}` : '--', this.tokens.pastelCyanBg, this.tokens.pastelCyanText)
            }
            .width('100%')
            .margin({ top: 16 })

            // Level progress bar
            Column({ space: 6 }) {
              Progress({ value: this.levelPercent(), total: 100, type: ProgressType.Linear })
                .width('100%')
                .height(6)
                .color(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.bgElevated)

              Text(
                this.isSignedIn
                  ? `${this.drumsticks} / ${this.nextLevelTarget()} · 还差 ${Math.max(0, this.nextLevelTarget() - this.drumsticks)} 升到 Lv${this.userLevel + 1}`
                  : '登录后自动同步实时鸡腿、星辰与等级进度'
              )
                .fontSize(11)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.textSecondary)
                .width('100%')
            }
            .width('100%')
            .margin({ top: 14 })
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })

          // 2. Deep Teal Check-in Banner
          Row() {
            Row({ space: 12 }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.checkmark_calendar'))
                  .fontSize(20)
                  .fontColor(['#FFFFFF'])
              }
              .width(38)
              .height(38)
              .borderRadius(12)
              .backgroundColor('#26FFFFFF')

              Column({ space: 2 }) {
                Text(this.checkedIn ? '今日已签到' : (this.isSignedIn ? '每日签到' : '登录后签到'))
                  .fontSize(14.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                Text(this.checkedIn ? '点击右侧查看签到榜与积分账本' : '随机或固定领取社区鸡腿奖励')
                  .fontSize(11)
                  .fontColor('#CCFFFFFF')
              }
              .alignItems(HorizontalAlign.Start)
            }

            Blank()

            Text('签到榜')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor('#26FFFFFF')
              .borderRadius(14)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .onClick(() => {
                if (this.onOpenGrowth) {
                  this.onOpenGrowth();
                }
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 13, bottom: 13 })
          .borderRadius(18)
          .linearGradient({
            angle: 135,
            colors: this.tokens.isDark
              ? [['#059669', 0.0], ['#047857', 1.0]]
              : [['#006874', 0.0], ['#00525C', 1.0]]
          })
          .shadow({ radius: 16, color: '#3300525C', offsetX: 0, offsetY: 6 })
          .onClick(() => {
            if (this.onCheckIn) {
              this.onCheckIn();
            }
          })

          // 3. Card 1: 个人互动 (4x2 — every button wired to real destination)
          Column({ space: 4 }) {
            Row() {
              this.gridCell('主题帖', $r('sys.symbol.doc_plaintext'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenCollection) {
                    this.onOpenCollection('my_topics', this.liveProfile?.uid ?? 0);
                  }
                });
              })
              this.gridCell('我的评论', $r('sys.symbol.message'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenCollection) {
                    this.onOpenCollection('my_comments', this.liveProfile?.uid ?? 0);
                  }
                });
              })
              this.gridCell('收藏', $r('sys.symbol.bookmark'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenCollection) {
                    this.onOpenCollection('bookmarks', this.liveProfile?.uid ?? 0);
                  }
                });
              })
              this.gridCell('浏览历史', $r('sys.symbol.clock'), false, '', false, () => {
                if (this.onOpenCollection) {
                  this.onOpenCollection('history', this.liveProfile?.uid ?? 0);
                }
              })
            }
            .width('100%')

            Row() {
              this.gridCell('我的关注', $r('sys.symbol.person'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenFollowList) {
                    this.onOpenFollowList(0);
                  }
                });
              })
              this.gridCell('我的粉丝', $r('sys.symbol.person_2'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenFollowList) {
                    this.onOpenFollowList(1);
                  }
                });
              })
              this.gridCell('草稿箱', $r('sys.symbol.pencil_line'), false, '', this.hasPostDraft, () => {
                this.triggerModal('compose');
              })
              this.gridCell('我的交易', $r('sys.symbol.briefcase'), true, '', this.hasTradeUnread, () => {
                if (this.onOpenMyTrade) {
                  this.onOpenMyTrade();
                }
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })

          // 4. Card 2: 极客工具与社区 (4x3 — every single cell is 100% real!)
          Column({ space: 6 }) {
            Row() {
              this.gridCell('关键词蹲机', $r('sys.symbol.scope'), true, '', false, () => this.triggerModal('keywords'))
              this.gridCell(
                'VPS到期',
                $r('sys.symbol.externaldrive'),
                true,
                this.vpsExpiringCount > 0 ? `${this.vpsExpiringCount}临期` : '',
                false,
                () => this.triggerModal('vps')
              )
              this.gridCell('剩余价值\n计算器', $r('sys.symbol.calculator'), true, '', false, () => this.triggerModal('calc'))
              this.gridCell('图床', $r('sys.symbol.arrow_up_icloud'), false, '', false, () => {
                if (this.onOpenImageHost) {
                  this.onOpenImageHost();
                }
              })
            }
            .width('100%')

            Row() {
              this.gridCell('精华合集', $r('sys.symbol.book'), false, '', false, () => {
                if (this.onOpenAwardFeed) {
                  this.onOpenAwardFeed();
                }
              })
              this.gridCell('抽奖帖子', $r('sys.symbol.alarm'), false, '', false, () => {
                if (this.onOpenSearch) {
                  this.onOpenSearch('抽奖', '');
                }
              })
              this.gridCell('成长账本', $r('sys.symbol.star_circle'), false, '', false, () => {
                if (this.onOpenGrowth) {
                  this.onOpenGrowth();
                }
              })
              this.gridCell('个人主页', $r('sys.symbol.person'), false, '', false, () => {
                this.requireSignInThen(() => {
                  const uid = this.liveProfile?.uid ?? 0;
                  if (uid > 0 && this.onOpenSelfSpace) {
                    this.onOpenSelfSpace(uid, this.liveProfile?.name ?? '');
                  } else {
                    promptAction.showToast({ message: '正在同步个人资料，请稍后再试' });
                  }
                });
              })
            }
            .width('100%')

            Row() {
              this.gridCell('商家推广', $r('sys.symbol.cart'), false, '', false, () => {
                if (this.onOpenBoard) {
                  this.onOpenBoard('promotion', '推广');
                }
              })
              this.gridCell('邀请码', $r('sys.symbol.ticket_fill'), false, '', false, () => {
                this.requireSignInThen(() => {
                  if (this.onOpenInvite) {
                    this.onOpenInvite();
                  }
                });
              })
              this.gridCell('免代理直连', $r('sys.symbol.shield_checkered'), true, DohService.getInstance().shouldUseNativeEch() ? 'ECH' : '', false, () => {
                if (this.onOpenNetworkDns) {
                  this.onOpenNetworkDns();
                }
              })
              this.gridCell('社区条款', $r('sys.symbol.message'), false, '', false, () => {
                if (this.onOpenTerms) {
                  this.onOpenTerms();
                }
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })

          // 5. Card 3: 系统设置 (4x1 — all 4 real)
          Row() {
            this.gridCell('偏好设置', $r('sys.symbol.person'), false, '', false, () => this.triggerModal('settings'))
            this.gridCell('免代理自检', $r('sys.symbol.shield_checkered'), false, '', false, () => {
              if (this.onOpenNetworkDns) {
                this.onOpenNetworkDns();
              }
            })
            this.gridCell('主题外观', $r('sys.symbol.paintbrush_pointed'), false, '', false, () => {
              if (this.onToggleTheme) {
                this.onToggleTheme();
              }
            })
            this.gridCell('高级设置', $r('sys.symbol.info_circle'), false, '', false, () => {
              if (this.onOpenFullSettings) {
                this.onOpenFullSettings();
              }
            })
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })
        }
        .padding({ left: 14, right: 14, bottom: 90 })
      }
      .scrollBar(BarState.Off)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }

  @Builder
  assetTile(label: string, val: string, bg: string, fg: string) {
    Column({ space: 4 }) {
      Text(label)
        .fontSize(11)
        .fontColor(fg)
        .opacity(0.8)
      Text(val)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontFamily(ThemeManager.MONO_FONT)
        .fontColor(fg)
    }
    .layoutWeight(1)
    .padding(12)
    .backgroundColor(bg)
    .borderRadius(16)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  gridCell(
    label: string,
    icon: Resource,
    highlight: boolean,
    tagBadge: string,
    redDot: boolean,
    onTap: () => void
  ) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: 6 }) {
        SymbolGlyph(icon)
          .fontSize(21)
          .fontColor([highlight ? this.tokens.brandPrimary : this.tokens.iconColor])
        Text(label)
          .fontSize(11)
          .fontWeight(highlight ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(highlight ? this.tokens.brandPrimary : this.tokens.textPrimary)
          .textAlign(TextAlign.Center)
          .lineHeight(14)
      }
      .width('100%')
      .padding({ top: 10, bottom: 8, left: 2, right: 2 })
      .alignItems(HorizontalAlign.Center)

      if (tagBadge.length > 0) {
        Text(tagBadge)
          .fontSize(8.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.pastelCoralText)
          .backgroundColor(this.tokens.pastelCoralBg)
          .borderRadius(5)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .margin({ top: 3, right: 4 })
      } else if (redDot) {
        Column()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(this.tokens.badgeCoral)
          .margin({ top: 6, right: 14 })
      }
    }
    .layoutWeight(1)
    .borderRadius(14)
    .onClick(() => onTap())
  }
}
