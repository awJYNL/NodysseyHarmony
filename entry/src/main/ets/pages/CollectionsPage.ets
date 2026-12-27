import promptAction from '@ohos.promptAction';
import { ReadHistoryEntry, SpaceCommentItem, SpaceTopicItem } from '../model/ForumModels';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ProfileRepository } from '../services/ProfileRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { StatusView } from '../components/StatusView';

@Component
export struct CollectionsPage {
  @Prop mode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments' = 'bookmarks';
  @Prop uid: number = 0;
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;

  @State topics: SpaceTopicItem[] = [];
  @State comments: SpaceCommentItem[] = [];
  @State history: ReadHistoryEntry[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State showClearConfirm: boolean = false;

  private readonly profileRepo: ProfileRepository = ProfileRepository.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();

  onBack?: () => void;
  onOpenPost?: (postId: number, floor: number, title: string) => void;

  aboutToAppear(): void {
    void this.load();
  }

  private pageTitle(): string {
    switch (this.mode) {
      case 'bookmarks':
        return '我的收藏';
      case 'history':
        return '浏览历史';
      case 'my_topics':
        return '我的主题';
      default:
        return '我的评论';
    }
  }

  private async load(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      if (this.mode === 'history') {
        this.history = await this.store.getReadHistory(150);
      } else if (this.mode === 'bookmarks') {
        this.topics = await this.profileRepo.fetchCollections(1);
      } else {
        let targetUid = this.uid;
        if (targetUid <= 0) {
          const selfProfile = await this.profileRepo.fetchSelfProfile(false);
          targetUid = selfProfile.uid;
        }
        if (this.mode === 'my_topics') {
          this.topics = await this.profileRepo.fetchUserTopics(targetUid, 1);
        } else {
          this.comments = await this.profileRepo.fetchUserComments(targetUid, 1);
        }
      }
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private async clearHistory(): Promise<void> {
    await this.store.clearReadHistory();
    this.history = [];
    try {
      promptAction.showToast({ message: '已清空浏览历史（帖子已读标记已重置）' });
    } catch (_e) {
      // ignore
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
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
          Text(this.pageTitle())
            .fontSize(16.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
            .layoutWeight(1)

          if (this.mode === 'history' && this.history.length > 0) {
            Text('清空')
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.badgeDanger)
              .onClick(() => {
                this.showClearConfirm = true;
              })
          }
        }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      if (this.isLoading) {
        StatusView({ title: '正在加载...', isLoading: true, palette: this.palette }).layoutWeight(1)
      } else if (this.errorMessage.length > 0) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: '重试',
          palette: this.palette,
          onPrimaryAction: () => {
            void this.load();
          }
        }).layoutWeight(1)
      } else if (this.mode === 'history') {
        if (this.history.length === 0) {
          StatusView({ title: '暂无浏览历史', palette: this.palette }).layoutWeight(1)
        } else {
          List({ space: 10 }) {
            ForEach(this.history, (h: ReadHistoryEntry) => {
              ListItem() {
                Column({ space: 6 }) {
                  Text(h.title || `帖子 #${h.postId}`)
                    .fontSize(15 * this.fontScale)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.textPrimary)
                    .width('100%')
                  Row({ space: 8 }) {
                    if (h.authorName.length > 0) {
                      Text(h.authorName).fontSize(12).fontColor(this.palette.textSecondary)
                    }
                    if (h.categoryTitle.length > 0) {
                      Text(h.categoryTitle).fontSize(12).fontColor(this.palette.accentText)
                    }
                    Blank()
                    Text(`${h.lastSeenCommentCount} 回复`).fontSize(12).fontColor(this.palette.textMuted)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette.surface)
                .borderRadius(16)
                .onClick(() => {
                  if (this.onOpenPost) {
                    this.onOpenPost(h.postId, 0, h.title);
                  }
                })
              }
            }, (h: ReadHistoryEntry) => `rh_${h.postId}`)
          }
          .padding({ left: 12, right: 12, top: 10, bottom: 20 })
          .layoutWeight(1)
        }
      } else if (this.mode === 'my_comments') {
        if (this.comments.length === 0) {
          StatusView({ title: '暂无评论记录', palette: this.palette }).layoutWeight(1)
        } else {
          List({ space: 10 }) {
            ForEach(this.comments, (c: SpaceCommentItem, idx: number) => {
              ListItem() {
                Column({ space: 6 }) {
                  Text(c.postTitle)
                    .fontSize(14.5 * this.fontScale)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.textPrimary)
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
                .borderRadius(16)
                .onClick(() => {
                  if (this.onOpenPost) {
                    this.onOpenPost(c.postId, 0, c.postTitle);
                  }
                })
              }
            }, (c: SpaceCommentItem, idx: number) => `mc_${c.postId}_${idx}`)
          }
          .padding({ left: 12, right: 12, top: 10, bottom: 20 })
          .layoutWeight(1)
        }
      } else {
        if (this.topics.length === 0) {
          StatusView({ title: '暂无内容', palette: this.palette }).layoutWeight(1)
        } else {
          List({ space: 10 }) {
            ForEach(this.topics, (t: SpaceTopicItem) => {
              ListItem() {
                Column({ space: 6 }) {
                  Text(t.title)
                    .fontSize(15 * this.fontScale)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.textPrimary)
                    .width('100%')
                  Row({ space: 8 }) {
                    if (t.categoryTitle.length > 0) {
                      Text(t.categoryTitle)
                        .fontSize(11.5)
                        .fontColor(this.palette.accentText)
                        .backgroundColor(this.palette.accentSoft)
                        .borderRadius(6)
                        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    }
                    if (t.commentCount > 0) {
                      Text(`${t.commentCount} 回复`).fontSize(12).fontColor(this.palette.textMuted)
                    }
                    Blank()
                    Text(`#${t.postId}`).fontSize(11.5).fontColor(this.palette.textMuted)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette.surface)
                .borderRadius(16)
                .onClick(() => {
                  if (this.onOpenPost) {
                    this.onOpenPost(t.postId, 0, t.title);
                  }
                })
              }
            }, (t: SpaceTopicItem) => `col_${t.postId}`)
          }
          .padding({ left: 12, right: 12, top: 10, bottom: 20 })
          .layoutWeight(1)
        }
      }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.canvas)

      if (this.showClearConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#77000000')
            .onClick(() => {
              this.showClearConfirm = false;
            })
          Column({ space: 14 }) {
            Text('确认清空全部浏览历史？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.badgeDanger)
              .width('100%')
            Text('清空后将一并重置本机全部帖子已读变色标记与阅读进度，操作不可撤销。')
              .fontSize(13)
              .lineHeight(20)
              .fontColor(this.palette.textSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button('取消')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontColor(this.palette.textPrimary)
                .backgroundColor(this.palette.surfaceMuted)
                .borderRadius(19)
                .onClick(() => {
                  this.showClearConfirm = false;
                })
              Button('确认清空')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .backgroundColor(this.palette.badgeDanger)
                .borderRadius(19)
                .onClick(() => {
                  this.showClearConfirm = false;
                  void this.clearHistory();
                })
            }
            .width('100%')
          }
          .width('82%')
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
}
