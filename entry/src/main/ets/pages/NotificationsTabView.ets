import promptAction from '@ohos.promptAction';
import { ForumNotification, MessageConversation, NotificationCounts } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteErrorKind, SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { InboxRepository } from '../services/InboxRepository';
import { SessionService } from '../services/SessionService';
import { UserAvatarView } from '../components/UserAvatarView';
import { StatusView } from '../components/StatusView';

@Component
export struct NotificationsTabView {
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;
  @StorageProp('selfUid') selfUid: number = 0;

  @State activeSubTab: number = 0; // 0 = 互动, 1 = 私信
  @State counts: NotificationCounts = { replies: 0, mentions: 0, messages: 0, overlap: 0 };
  @State interactions: ForumNotification[] = [];
  @State conversations: MessageConversation[] = [];
  @State isLoading: boolean = false;
  @State isRefreshing: boolean = false;
  @State errorMessage: string = '';
  @State errorKind: SiteErrorKind | '' = '';

  private readonly inbox: InboxRepository = InboxRepository.getInstance();
  private readonly session: SessionService = SessionService.getInstance();

  onOpenPostFloor?: (postId: number, floor: number, title: string) => void;
  onOpenMessageThread?: (uid: number, userName: string) => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge', url: string, title: string) => void;

  aboutToAppear(): void {
    void this.loadActiveTab(false);
  }

  onSessionChanged(): void {
    void this.loadActiveTab(false);
  }

  private async loadActiveTab(pullRefresh: boolean): Promise<void> {
    if (!this.session.isSignedIn()) {
      this.interactions = [];
      this.conversations = [];
      this.errorKind = 'login_required';
      this.errorMessage = '登录后即可查看回复、@我 与站内私信';
      this.isRefreshing = false;
      this.isLoading = false;
      return;
    }

    this.errorMessage = '';
    this.errorKind = '';
    if (pullRefresh) {
      this.isRefreshing = true;
    } else {
      this.isLoading = true;
    }

    try {
      try {
        this.counts = await this.inbox.refreshUnreadCounts();
      } catch (_e) {
        // continue loading list even if count failed
      }
      if (this.activeSubTab === 0) {
        this.interactions = await this.inbox.fetchMergedInteractions(1);
      } else {
        this.conversations = await this.inbox.fetchConversations(this.selfUid);
      }
    } catch (e) {
      const err = e as Error;
      this.errorKind = err instanceof SiteException ? err.kind : 'unknown';
      this.errorMessage = SiteException.toUserMessage(err);
    } finally {
      this.isLoading = false;
      this.isRefreshing = false;
    }
  }

  private async handleMarkAllRead(): Promise<void> {
    try {
      if (this.activeSubTab === 0) {
        await this.inbox.markAllInteractionsRead();
      } else {
        await this.inbox.markAllMessagesRead();
      }
      promptAction.showToast({ message: '已全部标为已读' });
      await this.loadActiveTab(false);
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    }
  }

  private interactionsBadge(): number {
    return Math.max(0, this.counts.replies + this.counts.mentions - this.counts.overlap);
  }

  build() {
    Column() {
      // Header
      Row() {
        Text('消息通知')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)

        if (this.session.isSignedIn()) {
          Text('全部已读')
            .fontSize(13)
            .fontColor(this.palette.accent)
            .padding({ left: 10, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              void this.handleMarkAllRead();
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.canvas)

      // 2-segment bar (互动 / 私信)
      Row({ space: 10 }) {
        this.segmentTab(
          this.interactionsBadge() > 0 ? `互动 (${this.interactionsBadge()})` : '互动',
          0
        )
        this.segmentTab(
          this.counts.messages > 0 ? `私信 (${this.counts.messages})` : '私信',
          1
        )
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 10 })
      .backgroundColor(this.palette.canvas)

      if (this.isLoading && this.interactions.length === 0 && this.conversations.length === 0) {
        StatusView({ title: '正在加载消息...', isLoading: true, palette: this.palette })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: this.errorKind === 'login_required'
            ? '登录 NodeSeek'
            : (this.errorKind === 'cloudflare' ? '前往验证' : '重试'),
          palette: this.palette,
          onPrimaryAction: () => {
            if (this.errorKind === 'login_required' && this.onOpenWebAuth) {
              this.onOpenWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
            } else if (this.errorKind === 'cloudflare' && this.onOpenWebAuth) {
              this.onOpenWebAuth('challenge', `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
            } else {
              void this.loadActiveTab(false);
            }
          }
        })
          .layoutWeight(1)
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
          if (this.activeSubTab === 0) {
            if (this.interactions.length === 0) {
              StatusView({ title: '暂无互动通知', palette: this.palette })
            } else {
              List({ space: 10 }) {
                ForEach(this.interactions, (item: ForumNotification) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      UserAvatarView({
                        imageUrl: item.avatarUrl,
                        displayName: item.actorName,
                        avatarSize: 40
                      })
                      Column({ space: 4 }) {
                        Row({ space: 6 }) {
                          Text(item.actorName)
                            .fontSize(14 * this.fontScale)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.textPrimary)
                          Text(
                            item.isReply && item.isMention
                              ? '回复并 @了我'
                              : (item.isMention ? '@了我' : '回复了主题')
                          )
                            .fontSize(11.5)
                            .fontColor(this.palette.accentText)
                            .backgroundColor(this.palette.accentSoft)
                            .borderRadius(6)
                            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                          Blank()
                          if (item.isUnread) {
                            Column()
                              .width(8)
                              .height(8)
                              .borderRadius(4)
                              .backgroundColor(this.palette.unreadDot)
                          }
                        }
                        .width('100%')

                        Text(item.threadTitle || `帖子 #${item.postId}`)
                          .fontSize(14 * this.fontScale)
                          .fontColor(item.isUnread ? this.palette.textPrimary : this.palette.textSecondary)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')

                        Row({ space: 8 }) {
                          if (item.floor.length > 0) {
                            Text(`楼层 ${item.floor}`)
                              .fontSize(12)
                              .fontColor(this.palette.textMuted)
                          }
                          if (item.createdAtText.length > 0) {
                            Text(item.createdAtText)
                              .fontSize(12)
                              .fontColor(this.palette.textMuted)
                          }
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(this.palette.surface)
                    .borderRadius(16)
                    .border({ width: 0.6, color: this.palette.border })
                    .onClick(() => {
                      if (item.isUnread) {
                        void this.inbox.markNotificationRead(item);
                        item.isUnread = false;
                      }
                      if (item.postId > 0 && this.onOpenPostFloor) {
                        this.onOpenPostFloor(item.postId, item.floorNumber, item.threadTitle);
                      }
                    })
                  }
                }, (item: ForumNotification) => `${item.id}_${item.isUnread}`)
              }
              .width('100%')
              .height('100%')
              .padding({ left: 12, right: 12, top: 4, bottom: 20 })
            }
          } else {
            if (this.conversations.length === 0) {
              StatusView({ title: '暂无私信会话', palette: this.palette })
            } else {
              List({ space: 10 }) {
                ForEach(this.conversations, (conv: MessageConversation) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      if (conv.isSystem) {
                        Stack() {
                          Text('🔔')
                            .fontSize(20)
                        }
                        .width(42)
                        .height(42)
                        .borderRadius(21)
                        .backgroundColor(this.palette.accentSoft)
                      } else {
                        UserAvatarView({
                          imageUrl: conv.avatarUrl,
                          displayName: conv.userName,
                          avatarSize: 42
                        })
                      }

                      Column({ space: 4 }) {
                        Row() {
                          Text(conv.userName)
                            .fontSize(15 * this.fontScale)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.textPrimary)
                            .layoutWeight(1)
                          Text(conv.updatedAtText)
                            .fontSize(11.5)
                            .fontColor(this.palette.textMuted)
                        }
                        .width('100%')

                        Row({ space: 6 }) {
                          Text(conv.isSnippetMine ? `你：${conv.snippet}` : conv.snippet)
                            .fontSize(13 * this.fontScale)
                            .fontColor(this.palette.textSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                          if (conv.unreadCount > 0) {
                            Text(`${conv.unreadCount}`)
                              .fontSize(11)
                              .fontColor('#FFFFFF')
                              .backgroundColor(this.palette.unreadDot)
                              .borderRadius(10)
                              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                          }
                        }
                        .width('100%')
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(this.palette.surface)
                    .borderRadius(16)
                    .border({ width: 0.6, color: this.palette.border })
                    .onClick(() => {
                      if (this.onOpenMessageThread) {
                        this.onOpenMessageThread(conv.uid, conv.userName);
                      }
                    })
                  }
                }, (conv: MessageConversation) => `dm_${conv.uid}_${conv.unreadCount}`)
              }
              .width('100%')
              .height('100%')
              .padding({ left: 12, right: 12, top: 4, bottom: 20 })
            }
          }
        }
        .onRefreshing(() => {
          void this.loadActiveTab(true);
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  segmentTab(label: string, idx: number) {
    Text(label)
      .fontSize(14)
      .fontWeight(this.activeSubTab === idx ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.activeSubTab === idx ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.activeSubTab === idx ? this.palette.accent : this.palette.surface)
      .borderRadius(18)
      .height(36)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        if (this.activeSubTab !== idx) {
          this.activeSubTab = idx;
          void this.loadActiveTab(false);
        }
      })
  }
}
