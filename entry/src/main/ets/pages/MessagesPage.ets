import promptAction from '@ohos.promptAction';
import { ForumNotification, MessageConversation } from '../model/ForumModels';
import { DmThreadItem, InteractNotification, ModelsHelper } from '../model/Models';
import { SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { InboxRepository } from '../services/InboxRepository';
import { SessionService } from '../services/SessionService';
import { UserAvatarView } from '../components/UserAvatarView';

/**
 * Tab 2: 消息 (Messages) — real live NodeSeek interactions & Direct Messages (2-tab: 互动提醒 / 站内私信).
 */
@Component
export struct MessagesPage {
  @Prop tokens: ThemeTokens;
  @Prop drumsticks: number = 0;
  @Link activeSubTab: number; // 0=互动提醒, 1=站内私信
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;
  @StorageProp('selfUid') selfUid: number = 0;

  @State interactions: InteractNotification[] = [];
  @State dmThreads: DmThreadItem[] = [];
  @State isSignedIn: boolean = false;
  @State isRefreshing: boolean = false;
  @State isLoading: boolean = false;
  @State interactError: string = '';
  @State dmError: string = '';

  private rawNotifications: Map<string, ForumNotification> = new Map<string, ForumNotification>();
  private readonly inbox: InboxRepository = InboxRepository.getInstance();
  private readonly session: SessionService = SessionService.getInstance();

  onOpenPostFloor?: (postId: number, floor: number) => void;
  onOpenDmChat?: (thread: DmThreadItem) => void;
  onMarkAllRead?: () => void;
  onOpenSignIn?: () => void;

  aboutToAppear(): void {
    if (this.activeSubTab > 1) {
      this.activeSubTab = 1;
    }
    void this.loadLiveInbox(false);
  }

  onSessionChanged(): void {
    void this.loadLiveInbox(false);
  }

  private async loadLiveInbox(pullRefresh: boolean): Promise<void> {
    this.isSignedIn = this.session.isSignedIn();
    if (!this.isSignedIn) {
      this.interactions = [];
      this.dmThreads = [];
      this.interactError = '';
      this.dmError = '';
      this.isRefreshing = false;
      this.isLoading = false;
      return;
    }
    if (pullRefresh) {
      this.isRefreshing = true;
    } else if (this.interactions.length === 0 && this.dmThreads.length === 0) {
      this.isLoading = true;
    }

    await Promise.all([
      this.loadInteractionsOnly(),
      this.loadDmsOnly()
    ]);

    this.isRefreshing = false;
    this.isLoading = false;
  }

  private async loadInteractionsOnly(): Promise<void> {
    this.interactError = '';
    try {
      const liveInteracts: ForumNotification[] = await this.inbox.fetchMergedInteractions(1);
      const mappedInteracts: InteractNotification[] = [];
      const rawMap = new Map<string, ForumNotification>();
      for (let i = 0; i < liveInteracts.length; i++) {
        const it = liveInteracts[i];
        rawMap.set(it.id, it);
        const actionDesc = it.isReply && it.isMention
          ? '回复并 @了你'
          : (it.isMention ? '@了你' : '回复了你');
        mappedInteracts.push({
          id: it.id,
          postId: it.postId,
          floor: it.floorNumber,
          actor: it.actorName,
          avatarUrl: it.avatarUrl,
          avatarColor: ModelsHelper.pickAvatarColor(it.actorName),
          badgeText: it.isMention && !it.isReply ? '@了你' : '回复了你',
          badgeKind: it.isMention && !it.isReply ? 'cyan' : 'lavender',
          timeAgo: it.createdAtText || '刚刚',
          bodyText: `在帖子《${it.threadTitle || '#' + it.postId}》${it.floor} 中${actionDesc}`,
          quoteText: '',
          isUnread: it.isUnread
        });
      }
      this.rawNotifications = rawMap;
      this.interactions = mappedInteracts;
    } catch (e) {
      this.interactError = SiteException.toUserMessage(e as Error);
    }
  }

  private async loadDmsOnly(): Promise<void> {
    this.dmError = '';
    try {
      const liveConvs: MessageConversation[] = await this.inbox.fetchConversations(this.selfUid);
      const mappedDms: DmThreadItem[] = [];
      for (let i = 0; i < liveConvs.length; i++) {
        const c = liveConvs[i];
        // Filter out official/system notices per user preference
        if (c.isSystem) {
          continue;
        }
        const preview = c.snippet.length > 0
          ? (c.isSnippetMine ? `你：${c.snippet}` : c.snippet)
          : '点击查看私信详情';
        mappedDms.push({
          id: `live_dm_${c.uid}`,
          uid: c.uid,
          user: c.userName,
          avatarUrl: c.avatarUrl,
          avatarColor: ModelsHelper.pickAvatarColor(c.userName),
          topic: '站内私信会话',
          time: c.updatedAtText || '刚刚',
          unread: c.unreadCount,
          isLive: true,
          messages: [{
            id: `last_${c.uid}`,
            fromMe: c.isSnippetMine,
            text: preview,
            time: c.updatedAtText || ''
          }]
        });
      }
      this.dmThreads = mappedDms;
    } catch (e) {
      this.dmError = SiteException.toUserMessage(e as Error);
    }
  }

  private async handleMarkAllRead(): Promise<void> {
    if (!this.session.isSignedIn()) {
      promptAction.showToast({ message: '请先登录 NodeSeek 账号' });
      if (this.onOpenSignIn) {
        this.onOpenSignIn();
      }
      return;
    }
    try {
      await Promise.all([
        this.inbox.markAllInteractionsRead(),
        this.inbox.markAllMessagesRead()
      ]);
    } catch (_e) {
      // ignore
    }
    const nextInteracts: InteractNotification[] = [];
    for (let i = 0; i < this.interactions.length; i++) {
      const it = this.interactions[i];
      nextInteracts.push({
        id: it.id,
        postId: it.postId,
        floor: it.floor,
        actor: it.actor,
        avatarUrl: it.avatarUrl,
        avatarColor: it.avatarColor,
        badgeText: it.badgeText,
        badgeKind: it.badgeKind,
        timeAgo: it.timeAgo,
        bodyText: it.bodyText,
        quoteText: it.quoteText,
        isUnread: false
      });
    }
    this.interactions = nextInteracts;

    const nextDms: DmThreadItem[] = [];
    for (let i = 0; i < this.dmThreads.length; i++) {
      const d = this.dmThreads[i];
      nextDms.push({
        id: d.id,
        uid: d.uid,
        user: d.user,
        avatarUrl: d.avatarUrl,
        avatarColor: d.avatarColor,
        topic: d.topic,
        time: d.time,
        unread: 0,
        isLive: d.isLive,
        messages: d.messages
      });
    }
    this.dmThreads = nextDms;
    if (this.onMarkAllRead) {
      this.onMarkAllRead();
    }
    promptAction.showToast({ message: '全部消息已标为已读' });
  }

  build() {
    Column() {
      // Header
      Column() {
        Row() {
          Text('消息')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('全部已读')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tokens.brandPrimary)
            .backgroundColor(this.tokens.bgCard)
            .borderRadius(16)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .shadow({ radius: 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
            .onClick(() => {
              void this.handleMarkAllRead();
            })
        }
        .width('100%')

        // 2-segment capsule: 互动提醒 / 站内私信
        Row({ space: 6 }) {
          this.subTabPill('互动提醒', 0)
          this.subTabPill('站内私信', 1)
        }
        .width('100%')
        .padding(4)
        .margin({ top: 12 })
        .backgroundColor(this.tokens.bgCard)
        .borderRadius(16)
        .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

      if (!this.isSignedIn) {
        Column({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.bell'))
            .fontSize(36)
            .fontColor([this.tokens.textMuted])
          Text('登录后查看实时互动提醒与站内私信')
            .fontSize(13)
            .fontColor(this.tokens.textSecondary)
            .textAlign(TextAlign.Center)
          Button('登录 NodeSeek 账号')
            .height(40)
            .padding({ left: 24, right: 24 })
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(20)
            .onClick(() => {
              if (this.onOpenSignIn) {
                this.onOpenSignIn();
              }
            })
        }
        .width('100%')
        .padding({ left: 32, right: 32, top: 72 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
          List({ space: 10 }) {
            if (this.activeSubTab === 0) {
              if (this.interactError.length > 0 && this.interactions.length === 0) {
                ListItem() {
                  this.errorBox(this.interactError, () => {
                    void this.loadInteractionsOnly();
                  })
                }
              } else if (this.isLoading && this.interactions.length === 0) {
                ListItem() {
                  this.loadingBox()
                }
              } else if (this.interactions.length === 0) {
                ListItem() {
                  this.emptyBox('暂无互动提醒（下拉刷新）')
                }
              } else {
                ForEach(this.interactions, (item: InteractNotification) => {
                  ListItem() {
                    Column({ space: 8 }) {
                      Row() {
                        Row({ space: 8 }) {
                          UserAvatarView({
                            imageUrl: item.avatarUrl,
                            displayName: item.actor,
                            avatarSize: 28,
                            cornerRadius: 9,
                            fallbackColor: item.avatarColor
                          })

                          Text(`@${item.actor}`)
                            .fontSize(13)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.tokens.textPrimary)

                          Text(item.badgeText)
                            .fontSize(10.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(
                              item.badgeKind === 'cyan'
                                ? this.tokens.pastelCyanText
                                : this.tokens.pastelLavenderText
                            )
                            .backgroundColor(
                              item.badgeKind === 'cyan'
                                ? this.tokens.pastelCyanBg
                                : this.tokens.pastelLavenderBg
                            )
                            .borderRadius(6)
                            .padding({ left: 7, right: 7, top: 2, bottom: 2 })

                          if (item.isUnread) {
                            Column()
                              .width(7)
                              .height(7)
                              .borderRadius(4)
                              .backgroundColor(this.tokens.badgeCoral)
                          }
                        }

                        Blank()

                        Text(item.timeAgo)
                          .fontSize(10.5)
                          .fontFamily(ThemeManager.MONO_FONT)
                          .fontColor(this.tokens.textMuted)
                      }
                      .width('100%')

                      Text(item.bodyText)
                        .fontSize(13)
                        .fontColor(this.tokens.textPrimary)
                        .lineHeight(20)
                        .width('100%')
                    }
                    .width('100%')
                    .padding(14)
                    .backgroundColor(this.tokens.bgCard)
                    .borderRadius(ThemeManager.CARD_RADIUS)
                    .border({ width: 0.8, color: this.tokens.borderSubtle })
                    .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
                    .onClick(() => {
                      const raw = this.rawNotifications.get(item.id);
                      if (raw && raw.isUnread) {
                        void this.inbox.markNotificationRead(raw).catch(() => {
                          // ignore
                        });
                      }
                      if (item.postId > 0 && this.onOpenPostFloor) {
                        this.onOpenPostFloor(item.postId, item.floor);
                      }
                    })
                  }
                }, (item: InteractNotification) => `${item.id}_${item.isUnread}`)
              }
            } else {
              if (this.dmError.length > 0 && this.dmThreads.length === 0) {
                ListItem() {
                  this.errorBox(this.dmError, () => {
                    void this.loadDmsOnly();
                  })
                }
              } else if (this.isLoading && this.dmThreads.length === 0) {
                ListItem() {
                  this.loadingBox()
                }
              } else if (this.dmThreads.length === 0) {
                ListItem() {
                  this.emptyBox('暂无站内私信（下拉刷新）')
                }
              } else {
                ForEach(this.dmThreads, (thread: DmThreadItem) => {
                  ListItem() {
                    this.dmRow(thread)
                  }
                }, (thread: DmThreadItem) => `${thread.id}_${thread.unread}_${thread.time}`)
              }
            }

            ListItem() {
              Column().height(84)
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 14, right: 14, top: 4 })
          .scrollBar(BarState.Off)
        }
        .onRefreshing(() => {
          void this.loadLiveInbox(true);
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }

  @Builder
  dmRow(thread: DmThreadItem) {
    Row({ space: 12 }) {
      UserAvatarView({
        imageUrl: thread.avatarUrl,
        displayName: thread.user,
        avatarSize: 42,
        cornerRadius: 14,
        fallbackColor: thread.avatarColor
      })

      Column({ space: 4 }) {
        Row() {
          Text(`@${thread.user}`)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text(thread.time)
            .fontSize(10.5)
            .fontFamily(ThemeManager.MONO_FONT)
            .fontColor(this.tokens.textMuted)
        }
        .width('100%')

        Text(
          thread.messages.length > 0
            ? thread.messages[thread.messages.length - 1].text
            : thread.topic
        )
          .fontSize(12)
          .fontColor(this.tokens.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (thread.unread > 0) {
        Text(`${thread.unread}`)
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontColor('#FFFFFF')
          .backgroundColor(this.tokens.badgeCoral)
          .borderRadius(10)
          .constraintSize({ minWidth: 18, minHeight: 18 })
          .textAlign(TextAlign.Center)
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: 0.8, color: this.tokens.borderSubtle })
    .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
    .onClick(() => {
      thread.unread = 0;
      if (this.onOpenDmChat) {
        this.onOpenDmChat(thread);
      }
    })
  }

  @Builder
  subTabPill(label: string, idx: number) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.activeSubTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeSubTab === idx ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.activeSubTab === idx ? this.tokens.brandPrimary : Color.Transparent)
      .borderRadius(12)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        this.activeSubTab = idx;
        if (idx === 1 && this.dmThreads.length === 0 && !this.isRefreshing) {
          void this.loadDmsOnly();
        } else if (idx === 0 && this.interactions.length === 0 && !this.isRefreshing) {
          void this.loadInteractionsOnly();
        }
      })
  }

  @Builder
  loadingBox() {
    Column({ space: 8 }) {
      LoadingProgress().width(28).height(28).color(this.tokens.brandPrimary)
      Text('正在同步消息...').fontSize(12.5).fontColor(this.tokens.textMuted)
    }
    .width('100%')
    .padding(36)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  errorBox(msg: string, onRetry: () => void) {
    Column({ space: 10 }) {
      Text(msg)
        .fontSize(13)
        .fontColor(this.tokens.badgeCoral)
        .textAlign(TextAlign.Center)
      Button('重新同步')
        .height(34)
        .fontSize(12.5)
        .fontColor(this.tokens.brandOnSolid)
        .backgroundColor(this.tokens.brandPrimary)
        .borderRadius(17)
        .onClick(() => onRetry())
    }
    .width('100%')
    .padding(28)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  emptyBox(msg: string) {
    Column() {
      Text(msg).fontSize(13).fontColor(this.tokens.textMuted)
    }
    .width('100%')
    .padding(36)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .alignItems(HorizontalAlign.Center)
  }
}
