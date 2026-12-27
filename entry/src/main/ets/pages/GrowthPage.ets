import promptAction from '@ohos.promptAction';
import { AttendanceBoardEntry, DailyQuota, GrowthSnapshot } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ProfileRepository } from '../services/ProfileRepository';
import { StatusView } from '../components/StatusView';

@Component
export struct GrowthPage {
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;

  @State snapshot: GrowthSnapshot | null = null;
  @State board: AttendanceBoardEntry[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State signing: boolean = false;

  private readonly repo: ProfileRepository = ProfileRepository.getInstance();

  onBack?: () => void;

  aboutToAppear(): void {
    void this.load();
  }

  private async load(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      this.snapshot = await this.repo.fetchGrowthSnapshot();
      try {
        this.board = await this.repo.fetchAttendanceBoard(1);
      } catch (_e) {
        // ignore board fetch failure
      }
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private async signIn(random: boolean): Promise<void> {
    if (this.signing) {
      return;
    }
    this.signing = true;
    try {
      const res = await this.repo.signInAttendance(random);
      try {
        promptAction.showToast({ message: res.message });
      } catch (_e) {
        // ignore
      }
      await this.load();
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    } finally {
      this.signing = false;
    }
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
        Text('账户成长与每日签到')
          .fontSize(16.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      if (this.isLoading && !this.snapshot) {
        StatusView({ title: '正在加载成长数据...', isLoading: true, palette: this.palette }).layoutWeight(1)
      } else if (this.errorMessage.length > 0 && !this.snapshot) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: '重试',
          palette: this.palette,
          onPrimaryAction: () => {
            void this.load();
          }
        }).layoutWeight(1)
      } else if (this.snapshot) {
        Scroll() {
          Column({ space: 14 }) {
            // Balance & level card
            Column({ space: 10 }) {
              Row() {
                Text(`当前等级 Lv${this.snapshot.level}`)
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.textPrimary)
                Blank()
                Text(`🍗 ${this.snapshot.chickenCount} · ⭐ ${this.snapshot.starCount}`)
                  .fontSize(14)
                  .fontColor(this.palette.accentText)
              }
              .width('100%')

              Text(`本级区间：${NodeSeekSite.levelChickenSpan(this.snapshot.level).floor} – ${NodeSeekSite.levelChickenSpan(this.snapshot.level).next} 鸡腿`)
                .fontSize(12.5)
                .fontColor(this.palette.textSecondary)

              Row({ space: 10 }) {
                Button(this.signing ? '签到中...' : '🎲 随机签到')
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13.5)
                  .fontColor(this.palette.accentOnSolid)
                  .backgroundColor(this.palette.accent)
                  .borderRadius(20)
                  .enabled(!this.signing)
                  .onClick(() => {
                    void this.signIn(true);
                  })
                Button('🍗 固定 +5 鸡腿')
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13.5)
                  .fontColor(this.palette.accentText)
                  .backgroundColor(this.palette.accentSoft)
                  .borderRadius(20)
                  .enabled(!this.signing)
                  .onClick(() => {
                    void this.signIn(false);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette.surface)
            .borderRadius(18)
            .border({ width: 0.6, color: this.palette.border })

            // Today's 4 Quotas
            Column({ space: 12 }) {
              Text('今日四项额度')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.textPrimary)
                .width('100%')
              this.quotaRow('发帖奖励（鸡腿）', this.snapshot.postQuota)
              this.quotaRow('评论奖励（鸡腿）', this.snapshot.commentQuota)
              this.quotaRow('今日签到（鸡腿）', this.snapshot.attendanceQuota)
              this.quotaRow('免费投喂（次数）', this.snapshot.feedingQuota)
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette.surface)
            .borderRadius(18)
            .border({ width: 0.6, color: this.palette.border })

            // Attendance board
            if (this.board.length > 0) {
              Column({ space: 10 }) {
                Text('今日签到手气榜')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.textPrimary)
                  .width('100%')

                ForEach(this.board.slice(0, 15), (entry: AttendanceBoardEntry, idx: number) => {
                  Row() {
                    Text(`${idx + 1}. ${entry.name}`)
                      .fontSize(13.5)
                      .fontColor(this.palette.textPrimary)
                      .layoutWeight(1)
                    Text(`+${entry.gain} 🍗`)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.badgeGold)
                  }
                  .width('100%')
                  .padding({ top: 4, bottom: 4 })
                }, (entry: AttendanceBoardEntry, idx: number) => `ab_${idx}_${entry.uid}`)
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.palette.surface)
              .borderRadius(18)
              .border({ width: 0.6, color: this.palette.border })
            }
          }
          .padding({ left: 14, right: 14, top: 14, bottom: 28 })
        }
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  quotaRow(label: string, quota: DailyQuota) {
    Column({ space: 4 }) {
      Row() {
        Text(label)
          .fontSize(13.5)
          .fontColor(this.palette.textPrimary)
        Blank()
        Text(quota.isKnown ? `${quota.used} / ${quota.total}` : '未知')
          .fontSize(13)
          .fontColor(this.palette.textSecondary)
      }
      .width('100%')
      Progress({
        value: quota.isKnown && quota.total > 0 ? Math.min(quota.used, quota.total) : 0,
        total: quota.isKnown && quota.total > 0 ? quota.total : 100,
        type: ProgressType.Linear
      })
        .width('100%')
        .height(5)
        .color(this.palette.accent)
        .backgroundColor(this.palette.surfaceMuted)
    }
    .width('100%')
  }
}
