import promptAction from '@ohos.promptAction';
import { SpaceCommentItem, SpaceTopicItem, UserProfile } from '../model/ForumModels';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ProfileRepository } from '../services/ProfileRepository';
import { MarkdownParser } from '../core/MarkdownParser';
import { UserAvatarView } from '../components/UserAvatarView';
import { RichContentView } from '../components/RichContentView';
import { StatusView } from '../components/StatusView';

@Component
export struct UserSpacePage {
  @Prop uid: number = 0;
  @Prop initialName: string = '';
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('selfUid') selfUid: number = 0;

  @State profile: UserProfile | null = null;
  @State activeTab: number = 0; // 0=主页Readme, 1=主题, 2=评论
  @State topics: SpaceTopicItem[] = [];
  @State comments: SpaceCommentItem[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State followBusy: boolean = false;

  private readonly repo: ProfileRepository = ProfileRepository.getInstance();

  onBack?: () => void;
  onOpenPost?: (postId: number, floor: number, title: string) => void;
  onOpenMessageThread?: (uid: number, name: string) => void;

  aboutToAppear(): void {
    void this.loadSpace();
  }

  private async loadSpace(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      this.profile = await this.repo.fetchUserProfile(this.uid);
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private async loadTabContent(tab: number): Promise<void> {
    this.activeTab = tab;
    try {
      if (tab === 1 && this.topics.length === 0) {
        this.topics = await this.repo.fetchUserTopics(this.uid, 1);
      } else if (tab === 2 && this.comments.length === 0) {
        this.comments = await this.repo.fetchUserComments(this.uid, 1);
      }
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    }
  }

  private async toggleFollow(): Promise<void> {
    if (!this.profile || this.followBusy) {
      return;
    }
    const next = !(this.profile.followed === true);
    this.followBusy = true;
    try {
      await this.repo.setFollowUser(this.uid, next);
      this.profile = {
        uid: this.profile.uid,
        name: this.profile.name,
        avatarUrl: this.profile.avatarUrl,
        rank: this.profile.rank,
        createdAt: this.profile.createdAt,
        chickenCount: this.profile.chickenCount,
        starCount: this.profile.starCount,
        streakDays: this.profile.streakDays,
        bio: this.profile.bio,
        readme: this.profile.readme,
        topicCount: this.profile.topicCount,
        commentCount: this.profile.commentCount,
        followed: next,
        isAdmin: this.profile.isAdmin
      };
      try {
        promptAction.showToast({ message: next ? '已关注' : '已取消关注' });
      } catch (_e) {
        // ignore
      }
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    } finally {
      this.followBusy = false;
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
        Text(this.profile?.name || this.initialName || `UID ${this.uid}`)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      if (this.isLoading && !this.profile) {
        StatusView({ title: '正在加载用户空间...', isLoading: true, palette: this.palette })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0 && !this.profile) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: '重试',
          palette: this.palette,
          onPrimaryAction: () => {
            void this.loadSpace();
          }
        })
          .layoutWeight(1)
      } else if (this.profile) {
        Scroll() {
          Column({ space: 14 }) {
            // Profile card
            Column({ space: 12 }) {
              Row({ space: 14 }) {
                UserAvatarView({
                  imageUrl: this.profile.avatarUrl,
                  displayName: this.profile.name,
                  avatarSize: 58
                })
                Column({ space: 4 }) {
                  Row({ space: 8 }) {
                    Text(this.profile.name)
                      .fontSize(18)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.textPrimary)
                    if (this.profile.rank > 0) {
                      Text(`Lv${this.profile.rank}`)
                        .fontSize(11.5)
                        .fontColor(this.palette.accentText)
                        .backgroundColor(this.palette.accentSoft)
                        .borderRadius(8)
                        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    }
                  }
                  Text(`UID ${this.profile.uid}${this.profile.createdAt ? ' · 加入于 ' + this.profile.createdAt.slice(0, 10) : ''}`)
                    .fontSize(12)
                    .fontColor(this.palette.textMuted)
                  if (this.profile.bio.length > 0) {
                    Text(this.profile.bio)
                      .fontSize(13)
                      .fontColor(this.palette.textSecondary)
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
              }
              .width('100%')

              Row({ space: 12 }) {
                Text(`🍗 ${this.profile.chickenCount}`)
                  .fontSize(13)
                  .fontColor(this.palette.textSecondary)
                Text(`⭐ ${this.profile.starCount}`)
                  .fontSize(13)
                  .fontColor(this.palette.textSecondary)
                Text(`主题 ${this.profile.topicCount}`)
                  .fontSize(13)
                  .fontColor(this.palette.textSecondary)
                Text(`评论 ${this.profile.commentCount}`)
                  .fontSize(13)
                  .fontColor(this.palette.textSecondary)
              }
              .width('100%')

              if (this.selfUid !== this.uid) {
                Row({ space: 10 }) {
                  Button(this.profile.followed === true ? '已关注' : '关注')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(13.5)
                    .fontColor(this.profile.followed === true ? this.palette.textPrimary : this.palette.accentOnSolid)
                    .backgroundColor(this.profile.followed === true ? this.palette.surfaceMuted : this.palette.accent)
                    .borderRadius(19)
                    .enabled(!this.followBusy)
                    .onClick(() => {
                      void this.toggleFollow();
                    })
                  Button('发私信')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(13.5)
                    .fontColor(this.palette.accentText)
                    .backgroundColor(this.palette.accentSoft)
                    .borderRadius(19)
                    .onClick(() => {
                      if (this.onOpenMessageThread && this.profile) {
                        this.onOpenMessageThread(this.profile.uid, this.profile.name);
                      }
                    })
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette.surface)
            .borderRadius(18)
            .border({ width: 0.6, color: this.palette.border })

            // Sub tabs
            Row({ space: 8 }) {
              this.tabPill('个人简介', 0)
              this.tabPill('主题', 1)
              this.tabPill('评论', 2)
            }
            .width('100%')

            if (this.activeTab === 0) {
              Column() {
                if (this.profile.readme.length > 0) {
                  RichContentView({
                    nodes: MarkdownParser.parse(this.profile.readme),
                    palette: this.palette,
                    fontScale: this.fontScale
                  })
                } else {
                  Text('该用户暂未填写 Readme 个人简介')
                    .fontSize(13.5)
                    .fontColor(this.palette.textMuted)
                    .padding({ top: 16, bottom: 16 })
                }
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.palette.surface)
              .borderRadius(16)
              .border({ width: 0.6, color: this.palette.border })
            } else if (this.activeTab === 1) {
              if (this.topics.length === 0) {
                StatusView({ title: '暂无公开主题', palette: this.palette })
              } else {
                Column({ space: 10 }) {
                  ForEach(this.topics, (t: SpaceTopicItem) => {
                    Column({ space: 6 }) {
                      Text(t.title)
                        .fontSize(15 * this.fontScale)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.textPrimary)
                        .width('100%')
                      Row({ space: 10 }) {
                        if (t.categoryTitle.length > 0) {
                          Text(t.categoryTitle).fontSize(12).fontColor(this.palette.accentText)
                        }
                        Text(`${t.commentCount} 回复`).fontSize(12).fontColor(this.palette.textMuted)
                        Text(t.createdAtText.slice(0, 10)).fontSize(12).fontColor(this.palette.textMuted)
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(this.palette.surface)
                    .borderRadius(14)
                    .onClick(() => {
                      if (this.onOpenPost) {
                        this.onOpenPost(t.postId, 0, t.title);
                      }
                    })
                  }, (t: SpaceTopicItem) => `ut_${t.postId}`)
                }
              }
            } else {
              if (this.comments.length === 0) {
                StatusView({ title: '暂无公开评论', palette: this.palette })
              } else {
                Column({ space: 10 }) {
                  ForEach(this.comments, (c: SpaceCommentItem, idx: number) => {
                    Column({ space: 6 }) {
                      Text(c.postTitle)
                        .fontSize(14 * this.fontScale)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                      if (c.snippet.length > 0) {
                        Text(c.snippet)
                          .fontSize(13 * this.fontScale)
                          .fontColor(this.palette.textSecondary)
                          .maxLines(3)
                          .width('100%')
                      }
                      Text(`${c.floor} · ${c.createdAtText.slice(0, 10)}`)
                        .fontSize(11.5)
                        .fontColor(this.palette.textMuted)
                        .width('100%')
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(this.palette.surface)
                    .borderRadius(14)
                    .onClick(() => {
                      if (this.onOpenPost) {
                        this.onOpenPost(c.postId, 0, c.postTitle);
                      }
                    })
                  }, (c: SpaceCommentItem, idx: number) => `uc_${c.postId}_${idx}`)
                }
              }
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
  tabPill(label: string, idx: number) {
    Text(label)
      .fontSize(13.5)
      .fontWeight(this.activeTab === idx ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.activeTab === idx ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.activeTab === idx ? this.palette.accent : this.palette.surface)
      .borderRadius(16)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.loadTabContent(idx);
      })
  }
}
