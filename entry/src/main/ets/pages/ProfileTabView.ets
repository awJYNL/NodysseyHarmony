import promptAction from '@ohos.promptAction';
import { UserProfile } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ProfileRepository } from '../services/ProfileRepository';
import { SessionService } from '../services/SessionService';
import { LocalStoreService } from '../services/LocalStoreService';
import { InboxRepository } from '../services/InboxRepository';
import { UserAvatarView } from '../components/UserAvatarView';

@Component
export struct ProfileTabView {
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;

  @State profile: UserProfile | null = null;
  @State isSignedIn: boolean = false;
  @State isLoading: boolean = false;
  @State errorMessage: string = '';
  @State signingAttendance: boolean = false;
  @State showSignInChoice: boolean = false;

  private readonly profileRepo: ProfileRepository = ProfileRepository.getInstance();
  private readonly session: SessionService = SessionService.getInstance();

  onOpenWebAuth?: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) => void;
  onOpenUserSpace?: (uid: number, name: string) => void;
  onOpenCollection?: (mode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments', uid: number) => void;
  onOpenGrowth?: () => void;
  onOpenSettings?: () => void;

  aboutToAppear(): void {
    void this.loadProfile(false);
  }

  onSessionChanged(): void {
    void this.loadProfile(true);
  }

  private async loadProfile(force: boolean): Promise<void> {
    this.isSignedIn = this.session.isSignedIn();
    this.errorMessage = '';
    if (!this.isSignedIn) {
      this.profile = null;
      return;
    }
    this.isLoading = true;
    try {
      this.profile = await this.profileRepo.fetchSelfProfile(force);
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private async doAttendance(random: boolean): Promise<void> {
    this.showSignInChoice = false;
    if (this.signingAttendance) {
      return;
    }
    this.signingAttendance = true;
    try {
      const res = await this.profileRepo.signInAttendance(random);
      promptAction.showToast({ message: res.message });
      await this.loadProfile(true);
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.signingAttendance = false;
    }
  }

  private handleSignOut(): void {
    this.session.signOut();
    this.profileRepo.clearMemoryProfile();
    InboxRepository.getInstance().clearCounts();
    void LocalStoreService.getInstance().clearSessionCaches();
    this.profile = null;
    this.isSignedIn = false;
    promptAction.showToast({ message: '已退出登录' });
  }

  private levelProgressPercent(): number {
    if (!this.profile || this.profile.rank <= 0) {
      return 0;
    }
    const span = NodeSeekSite.levelChickenSpan(this.profile.rank);
    const denom = Math.max(1, span.next - span.floor);
    const ratio = (this.profile.chickenCount - span.floor) / denom;
    return Math.max(0, Math.min(100, Math.round(ratio * 100)));
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Scroll() {
        Column({ space: 14 }) {
          // Header
          Row() {
            Text('我的')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.textPrimary)
            Blank()
            Text('设置')
              .fontSize(14)
              .fontColor(this.palette.accent)
              .padding({ left: 10, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                if (this.onOpenSettings) {
                  this.onOpenSettings();
                }
              })
          }
          .width('100%')
          .padding({ top: this.safeAreaTop + 10 })

          // Account Card
          if (!this.isSignedIn) {
            Column({ space: 12 }) {
              Text('欢迎使用 Nodyssey for HarmonyOS')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.textPrimary)
              Text('登录 NodeSeek 账号后可解锁发帖、评论、表态、收藏、每日签到与私信通知。会话 Cookie 仅保存在本地 ArkWeb 安全存储中。')
                .fontSize(13.5)
                .fontColor(this.palette.textSecondary)
                .lineHeight(20)
              Row({ space: 10 }) {
                Button('登录 NodeSeek')
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(14.5)
                  .fontColor(this.palette.accentOnSolid)
                  .backgroundColor(this.palette.accent)
                  .borderRadius(21)
                  .onClick(() => {
                    if (this.onOpenWebAuth) {
                      this.onOpenWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
                    }
                  })
                Button('过盾验证')
                  .height(42)
                  .fontSize(14)
                  .fontColor(this.palette.accentText)
                  .backgroundColor(this.palette.accentSoft)
                  .borderRadius(21)
                  .padding({ left: 16, right: 16 })
                  .onClick(() => {
                    if (this.onOpenWebAuth) {
                      this.onOpenWebAuth('challenge', `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
                    }
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(18)
            .backgroundColor(this.palette.surface)
            .borderRadius(20)
            .border({ width: 0.6, color: this.palette.border })
            .alignItems(HorizontalAlign.Start)
          } else {
            Column({ space: 14 }) {
              Row({ space: 14 }) {
                UserAvatarView({
                  imageUrl: this.profile?.avatarUrl ?? '',
                  displayName: this.profile?.name ?? 'N',
                  avatarSize: 56
                })
                Column({ space: 4 }) {
                  Row({ space: 8 }) {
                    Text(this.profile?.name || (this.isLoading ? '正在获取资料...' : '已登录用户'))
                      .fontSize(18)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.textPrimary)
                    if (this.profile && this.profile.rank > 0) {
                      Text(`Lv${this.profile.rank}`)
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.accentText)
                        .backgroundColor(this.palette.accentSoft)
                        .borderRadius(8)
                        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    }
                  }
                  Text(this.profile ? `UID ${this.profile.uid}${this.profile.bio ? ' · ' + this.profile.bio : ''}` : this.errorMessage)
                    .fontSize(12.5)
                    .fontColor(this.palette.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .onClick(() => {
                  if (this.profile && this.onOpenUserSpace) {
                    this.onOpenUserSpace(this.profile.uid, this.profile.name);
                  }
                })

                Text('刷新')
                  .fontSize(12.5)
                  .fontColor(this.palette.accent)
                  .onClick(() => {
                    void this.loadProfile(true);
                  })
              }
              .width('100%')

              if (this.profile) {
                // Level progress bar
                Column({ space: 5 }) {
                  Row() {
                    Text(`Lv${this.profile.rank} 升级进度`)
                      .fontSize(12)
                      .fontColor(this.palette.textSecondary)
                    Blank()
                    Text(`${this.profile.chickenCount} / ${NodeSeekSite.levelChickenSpan(this.profile.rank).next} 🍗`)
                      .fontSize(12)
                      .fontColor(this.palette.textMuted)
                  }
                  .width('100%')
                  Progress({ value: this.levelProgressPercent(), total: 100, type: ProgressType.Linear })
                    .width('100%')
                    .height(6)
                    .color(this.palette.accent)
                    .backgroundColor(this.palette.surfaceMuted)
                }
                .width('100%')

                // Stats row
                Row() {
                  this.statCell('🍗 鸡腿', `${this.profile.chickenCount}`)
                  this.statCell('⭐ 星辰', `${this.profile.starCount}`)
                  this.statCell('主题', `${this.profile.topicCount}`)
                  this.statCell('评论', `${this.profile.commentCount}`)
                }
                .width('100%')
                .padding({ top: 4 })

                // Daily attendance button
                Row({ space: 10 }) {
                  Button(this.signingAttendance ? '签到中...' : '每日签到')
                    .layoutWeight(1)
                    .height(40)
                    .fontSize(14)
                    .fontColor(this.palette.accentOnSolid)
                    .backgroundColor(this.palette.accent)
                    .borderRadius(20)
                    .enabled(!this.signingAttendance)
                    .onClick(() => {
                      this.showSignInChoice = true;
                    })
                  Button('成长与额度')
                    .height(40)
                    .fontSize(13.5)
                    .fontColor(this.palette.accentText)
                    .backgroundColor(this.palette.accentSoft)
                    .borderRadius(20)
                    .padding({ left: 16, right: 16 })
                    .onClick(() => {
                      if (this.onOpenGrowth) {
                        this.onOpenGrowth();
                      }
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(18)
            .backgroundColor(this.palette.surface)
            .borderRadius(20)
            .border({ width: 0.6, color: this.palette.border })
          }

          // Quick directory
          Column() {
            this.menuRow('★ 我的收藏', '查看收藏的主题列表', () => {
              if (this.onOpenCollection) {
                this.onOpenCollection('bookmarks', this.profile?.uid ?? 0);
              }
            })
            Divider().color(this.palette.divider).margin({ left: 16, right: 16 })
            this.menuRow('🕒 浏览历史', '本地记录已读帖子与新回复提示', () => {
              if (this.onOpenCollection) {
                this.onOpenCollection('history', this.profile?.uid ?? 0);
              }
            })
            if (this.isSignedIn && this.profile) {
              Divider().color(this.palette.divider).margin({ left: 16, right: 16 })
              this.menuRow('📝 我的主题', '管理我发布过的帖子', () => {
                if (this.onOpenCollection && this.profile) {
                  this.onOpenCollection('my_topics', this.profile.uid);
                }
              })
              Divider().color(this.palette.divider).margin({ left: 16, right: 16 })
              this.menuRow('💬 我的评论', '查看近期发布的回复记录', () => {
                if (this.onOpenCollection && this.profile) {
                  this.onOpenCollection('my_comments', this.profile.uid);
                }
              })
              Divider().color(this.palette.divider).margin({ left: 16, right: 16 })
              this.menuRow('👤 我的公开空间', '查看个人主页与 Readme', () => {
                if (this.onOpenUserSpace && this.profile) {
                  this.onOpenUserSpace(this.profile.uid, this.profile.name);
                }
              })
            }
          }
          .width('100%')
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })

          // System & settings section
          Column() {
            this.menuRow('⚙️ 外观与系统设置', '深浅色主题、字号、缓存与诊断', () => {
              if (this.onOpenSettings) {
                this.onOpenSettings();
              }
            })
            if (this.isSignedIn) {
              Divider().color(this.palette.divider).margin({ left: 16, right: 16 })
              this.menuRow('🚪 退出当前账号', '清除本地会话 Cookie 与账户缓存', () => this.handleSignOut(), true)
            }
          }
          .width('100%')
          .backgroundColor(this.palette.surface)
          .borderRadius(18)
          .border({ width: 0.6, color: this.palette.border })
        }
        .padding({ left: 16, right: 16, bottom: 28 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.canvas)

      // Attendance mode dialog (Random vs Fixed +5)
      if (this.showSignInChoice) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#77000000')
            .onClick(() => {
              this.showSignInChoice = false;
            })
          Column({ space: 14 }) {
            Text('选择今日签到方式')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.textPrimary)
            Text('NodeSeek 每日支持「随机试试手气」或「稳妥领取 5 个鸡腿」，每天仅可签到一次。')
              .fontSize(13.5)
              .fontColor(this.palette.textSecondary)
              .lineHeight(20)
            Button('🎲 随机鸡腿（试试手气）')
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontColor(this.palette.accentOnSolid)
              .backgroundColor(this.palette.accent)
              .borderRadius(21)
              .onClick(() => {
                void this.doAttendance(true);
              })
            Button('🍗 固定领取 +5 鸡腿')
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontColor(this.palette.accentText)
              .backgroundColor(this.palette.accentSoft)
              .borderRadius(21)
              .onClick(() => {
                void this.doAttendance(false);
              })
            Text('取消')
              .fontSize(14)
              .fontColor(this.palette.textMuted)
              .padding({ top: 4 })
              .onClick(() => {
                this.showSignInChoice = false;
              })
          }
          .width('84%')
          .constraintSize({ maxWidth: 340 })
          .padding(20)
          .backgroundColor(this.palette.surface)
          .borderRadius(20)
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  statCell(label: string, val: string) {
    Column({ space: 2 }) {
      Text(val)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.textPrimary)
      Text(label)
        .fontSize(11.5)
        .fontColor(this.palette.textMuted)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  menuRow(title: string, subtitle: string, onTap: () => void, danger: boolean = false) {
    Row() {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(15 * this.fontScale)
          .fontWeight(FontWeight.Medium)
          .fontColor(danger ? this.palette.badgeDanger : this.palette.textPrimary)
        Text(subtitle)
          .fontSize(12)
          .fontColor(this.palette.textMuted)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('›')
        .fontSize(18)
        .fontColor(this.palette.textMuted)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(() => onTap())
  }
}
