import promptAction from '@ohos.promptAction';
import { CategoryFilterItem, ModelsHelper, PostItem } from '../model/Models';
import { FeedSort, NodeSeekSite } from '../model/SiteConfig';
import { SiteErrorKind, SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { PostCard } from '../components/PostCard';

export const AWARD_FEED_SLUG: string = '__award__';

/**
 * Tab 1: 广场 (Home Feed)
 * - Direct `@State displayPosts` & `@State pinnedPosts` arrays so HarmonyOS ArkUI `ForEach`
 *   reliably diffs pull-to-refresh updates and instant read-card tinting.
 * - Extracts all pinned threads into compact top rows so the first card is always the newest live post.
 */
@Component
export struct FeedPage {
  @Prop tokens: ThemeTokens;
  @Prop fontScale: number = 1.0;
  @Prop selectedPostId: number = 0;
  @Prop checkedIn: boolean = false;
  @Link activeCategorySlug: string;
  @Link activeCategoryTitle: string;
  @Link activeFeedSort: FeedSort;
  @Prop @Watch('onLocalPublishedChanged') localPublishedPosts: PostItem[] = [];

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onExternalReload') sessionGeneration: number = 0;
  @StorageProp('feedFilterToken') @Watch('onExternalReload') feedFilterToken: number = 0;
  @StorageProp('feedSearchToken') @Watch('onExternalSearch') feedSearchToken: number = 0;
  @StorageProp('readHistoryVersion') @Watch('onReadHistoryChanged') readHistoryVersion: number = 0;

  @State showSearchBar: boolean = false;
  @State searchKeyword: string = '';
  @State pinnedPosts: PostItem[] = [];
  @State posts: PostItem[] = [];
  @State displayPosts: PostItem[] = [];
  @State currentPage: number = 1;
  @State hasNextPage: boolean = true;
  @State isRefreshing: boolean = false;
  @State isLoading: boolean = false;
  @State isLoadingMore: boolean = false;
  @State errorBanner: string = '';
  @State errorKind: SiteErrorKind | '' = '';
  @State challengeUrl: string = '';

  private readonly repo: ForumRepository = ForumRepository.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();
  private readonly scroller: Scroller = new Scroller();
  private loadSeq: number = 0;

  onOpenPost?: (post: PostItem) => void;
  onCheckIn?: () => void;
  onOpenCompose?: () => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge', url: string, title: string) => void;

  aboutToAppear(): void {
    void this.loadFirstPage(false);
  }

  onLocalPublishedChanged(): void {
    this.rebuildDisplayPosts();
  }

  onExternalReload(): void {
    this.showSearchBar = false;
    this.searchKeyword = '';
    void this.loadFirstPage(false);
  }

  onExternalSearch(): void {
    const q = (AppStorage.get<string>('pendingFeedSearchQuery') ?? '').trim();
    if (q.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingFeedSearchQuery', '');
    this.showSearchBar = true;
    this.searchKeyword = q;
    void this.runRemoteSearch();
  }

  onReadHistoryChanged(): void {
    this.applySyncReadCacheToLists();
  }

  private cloneWithRead(p: PostItem, isRead: boolean, newReplyCount: number): PostItem {
    return {
      id: p.id,
      postId: p.postId,
      title: p.title,
      category: p.category,
      categorySlug: p.categorySlug,
      author: p.author,
      authorUid: p.authorUid,
      avatarUrl: p.avatarUrl,
      avatarColor: p.avatarColor,
      level: p.level,
      timeAgo: p.timeAgo,
      replies: p.replies,
      views: p.views,
      summary: p.summary,
      content: p.content,
      codeSnippet: p.codeSnippet,
      isPinned: p.isPinned,
      isAwarded: p.isAwarded,
      isLocked: p.isLocked,
      lockLevel: p.lockLevel,
      isRead: isRead,
      newReplyCount: newReplyCount,
      isLive: p.isLive,
      comments: p.comments
    };
  }

  private applySyncReadCacheToLists(): void {
    let pinnedChanged = false;
    const nextPinned: PostItem[] = [];
    for (let i = 0; i < this.pinnedPosts.length; i++) {
      const p = this.pinnedPosts[i];
      const isRead = this.store.isPostReadSync(p.postId);
      if (p.isRead !== isRead) {
        pinnedChanged = true;
        nextPinned.push(this.cloneWithRead(p, isRead, isRead ? 0 : p.newReplyCount));
      } else {
        nextPinned.push(p);
      }
    }
    if (pinnedChanged) {
      this.pinnedPosts = nextPinned;
    }

    let postsChanged = false;
    const nextPosts: PostItem[] = [];
    for (let i = 0; i < this.posts.length; i++) {
      const p = this.posts[i];
      const isRead = this.store.isPostReadSync(p.postId);
      if (p.isRead !== isRead) {
        postsChanged = true;
        nextPosts.push(this.cloneWithRead(p, isRead, isRead ? 0 : p.newReplyCount));
      } else {
        nextPosts.push(p);
      }
    }
    if (postsChanged) {
      this.posts = nextPosts;
    }
    this.rebuildDisplayPosts();
  }

  private rebuildDisplayPosts(): void {
    const combined: PostItem[] = [...this.localPublishedPosts, ...this.posts];
    const q = this.searchKeyword.trim().toLowerCase();
    const out: PostItem[] = [];
    for (let i = 0; i < combined.length; i++) {
      const p = combined[i];
      const isRead = p.isRead || this.store.isPostReadSync(p.postId);
      if (q.length > 0) {
        if (
          p.title.toLowerCase().indexOf(q) < 0 &&
          p.author.toLowerCase().indexOf(q) < 0 &&
          p.summary.toLowerCase().indexOf(q) < 0
        ) {
          continue;
        }
      }
      out.push(isRead !== p.isRead ? this.cloneWithRead(p, isRead, isRead ? 0 : p.newReplyCount) : p);
    }
    this.displayPosts = out;
  }

  private markPostReadLocally(target: PostItem): void {
    // 1. Update in-memory store immediately
    this.store.markPostReadImmediate(target.postId, target.replies);
    // 2. Update local state arrays synchronously so ArkUI re-renders that exact card right away
    this.applySyncReadCacheToLists();
    // 3. Persist asynchronously to Preferences + SQLite
    void this.store.markPostRead(
      target.postId,
      target.title,
      target.author,
      target.category,
      target.replies
    );
  }

  private async loadFirstPage(isPullRefresh: boolean): Promise<void> {
    const seq = ++this.loadSeq;
    this.errorBanner = '';
    this.errorKind = '';
    this.challengeUrl = '';

    if (isPullRefresh) {
      this.isRefreshing = true;
    } else if (this.posts.length === 0) {
      if (this.activeCategorySlug !== AWARD_FEED_SLUG) {
        const cached = await this.repo.getCachedFeed(this.activeCategorySlug, this.activeFeedSort);
        if (seq !== this.loadSeq) {
          return;
        }
        if (cached.length > 0) {
          const mapped: PostItem[] = [];
          for (let i = 0; i < cached.length; i++) {
            mapped.push(ModelsHelper.fromPostSummary(cached[i]));
          }
          this.applyFeedRows(mapped);
        } else {
          this.isLoading = true;
        }
      } else {
        this.isLoading = true;
      }
    }

    try {
      const pageRes = this.activeCategorySlug === AWARD_FEED_SLUG
        ? await this.repo.fetchAwardPage(1)
        : await this.repo.fetchFeedPage(this.activeCategorySlug, 1, this.activeFeedSort);
      if (seq !== this.loadSeq) {
        return;
      }
      const mapped: PostItem[] = [];
      for (let i = 0; i < pageRes.posts.length; i++) {
        mapped.push(ModelsHelper.fromPostSummary(pageRes.posts[i]));
      }
      this.applyFeedRows(mapped);
      this.currentPage = 1;
      this.hasNextPage = pageRes.hasNextPage;
      this.errorBanner = '';
      if (isPullRefresh) {
        try {
          promptAction.showToast({ message: `已刷新 · 最新 ${this.posts.length} 条主题` });
        } catch (_e) {
          // ignore
        }
      }
    } catch (e) {
      if (seq !== this.loadSeq) {
        return;
      }
      const err = e as Error;
      if (err instanceof SiteException) {
        this.errorKind = err.kind;
        this.challengeUrl = err.challengeUrl;
      } else {
        this.errorKind = 'unknown';
      }
      this.errorBanner = SiteException.toUserMessage(err);
      if (isPullRefresh) {
        try {
          promptAction.showToast({ message: `刷新失败：${this.errorBanner}` });
        } catch (_e) {
          // ignore
        }
      }
    } finally {
      if (seq === this.loadSeq) {
        this.isRefreshing = false;
        this.isLoading = false;
      }
    }
  }

  private async loadNextPage(): Promise<void> {
    if (this.isLoadingMore || this.isRefreshing || !this.hasNextPage) {
      return;
    }
    const seq = this.loadSeq;
    const nextPage = this.currentPage + 1;
    this.isLoadingMore = true;
    try {
      const pageRes = this.activeCategorySlug === AWARD_FEED_SLUG
        ? await this.repo.fetchAwardPage(nextPage)
        : await this.repo.fetchFeedPage(this.activeCategorySlug, nextPage, this.activeFeedSort);
      if (seq !== this.loadSeq) {
        return;
      }
      const existing = new Set<number>();
      for (let i = 0; i < this.pinnedPosts.length; i++) {
        existing.add(this.pinnedPosts[i].postId);
      }
      for (let i = 0; i < this.posts.length; i++) {
        existing.add(this.posts[i].postId);
      }
      const merged: PostItem[] = [...this.posts];
      for (let i = 0; i < pageRes.posts.length; i++) {
        if (!existing.has(pageRes.posts[i].postId)) {
          merged.push(ModelsHelper.fromPostSummary(pageRes.posts[i]));
        }
      }
      this.posts = merged;
      this.currentPage = nextPage;
      this.hasNextPage = pageRes.hasNextPage;
      this.rebuildDisplayPosts();
    } catch (_e) {
      // keep current posts intact
    } finally {
      if (seq === this.loadSeq) {
        this.isLoadingMore = false;
      }
    }
  }

  private applyFeedRows(rows: PostItem[]): void {
    const pinned: PostItem[] = [];
    const regular: PostItem[] = [];
    const seen = new Set<number>();
    for (let i = 0; i < rows.length; i++) {
      const raw = rows[i];
      if (seen.has(raw.postId)) {
        continue;
      }
      seen.add(raw.postId);
      const isRead = raw.isRead || this.store.isPostReadSync(raw.postId);
      const item = isRead !== raw.isRead ? this.cloneWithRead(raw, isRead, isRead ? 0 : raw.newReplyCount) : raw;
      if (item.isPinned) {
        pinned.push(item);
      } else {
        regular.push(item);
      }
    }
    this.pinnedPosts = pinned;
    this.posts = regular;
    this.rebuildDisplayPosts();
  }

  private async runRemoteSearch(): Promise<void> {
    const q = this.searchKeyword.trim();
    if (q.length < 2) {
      promptAction.showToast({ message: '远程搜索请至少输入 2 个字符' });
      return;
    }
    this.isLoading = true;
    this.errorBanner = '';
    this.pinnedPosts = [];
    const searchBoard = this.activeCategorySlug === AWARD_FEED_SLUG ? '' : this.activeCategorySlug;
    try {
      const res = await this.repo.searchPosts(q, 1, searchBoard, this.activeFeedSort);
      const mapped: PostItem[] = [];
      for (let i = 0; i < res.posts.length; i++) {
        mapped.push(ModelsHelper.fromPostSummary(res.posts[i]));
      }
      this.posts = mapped;
      this.hasNextPage = res.hasNextPage;
      this.currentPage = 1;
      this.rebuildDisplayPosts();
    } catch (e) {
      this.errorBanner = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private handleBannerAction(): void {
    if (this.errorKind === 'cloudflare' && this.onOpenWebAuth) {
      this.onOpenWebAuth('challenge', this.challengeUrl || `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
    } else if (this.errorKind === 'login_required' && this.onOpenWebAuth) {
      this.onOpenWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
    } else {
      void this.loadFirstPage(false);
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        // 1. Top header: NodeSeek + Sort Toggle + Search Circle + Check-in Pill
        Column() {
          Row() {
            Text(this.activeCategorySlug === AWARD_FEED_SLUG ? '精华合集' : 'NodeSeek')
              .fontSize(21)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
              .onClick(() => {
                this.scroller.scrollEdge(Edge.Top);
              })

            Blank()

            Row({ space: 8 }) {
              if (this.activeCategorySlug !== AWARD_FEED_SLUG) {
                Text(this.activeFeedSort === 'replyTime' ? '新回复' : '新发帖')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.tokens.textSecondary)
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(17)
                  .backgroundColor(this.tokens.bgCard)
                  .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                  .textAlign(TextAlign.Center)
                  .shadow({ radius: this.tokens.isInkPaper ? 0 : 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
                  .onClick(() => {
                    this.activeFeedSort = this.activeFeedSort === 'replyTime' ? 'postTime' : 'replyTime';
                    this.posts = [];
                    this.displayPosts = [];
                    void this.loadFirstPage(false);
                  })
              }

              Stack() {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(16)
                  .fontColor([this.tokens.iconColor])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.tokens.bgCard)
              .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
              .shadow({ radius: this.tokens.isInkPaper ? 0 : 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
              .onClick(() => {
                this.showSearchBar = !this.showSearchBar;
                if (!this.showSearchBar && this.searchKeyword.length > 0) {
                  this.searchKeyword = '';
                  void this.loadFirstPage(false);
                }
              })

              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.checkmark_calendar'))
                  .fontSize(14)
                  .fontColor([this.checkedIn ? this.tokens.pastelMistText : this.tokens.brandOnSolid])
                Text(this.checkedIn ? '已签' : '签到')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.checkedIn ? this.tokens.pastelMistText : this.tokens.brandOnSolid)
              }
              .height(34)
              .padding({ left: 13, right: 13 })
              .borderRadius(17)
              .backgroundColor(this.checkedIn ? this.tokens.pastelMistBg : this.tokens.brandPrimary)
              .shadow({ radius: this.tokens.isInkPaper ? 0 : 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
              .onClick(() => {
                if (this.onCheckIn) {
                  this.onCheckIn();
                }
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.showSearchBar) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .fontColor([this.tokens.textMuted])
              TextInput({ placeholder: '搜索标题、作者、VPS 关键词...', text: this.searchKeyword })
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(this.tokens.textPrimary)
                .placeholderColor(this.tokens.textMuted)
                .backgroundColor(Color.Transparent)
                .enterKeyType(EnterKeyType.Search)
                .onChange((v: string) => {
                  this.searchKeyword = v;
                  this.rebuildDisplayPosts();
                })
                .onSubmit(() => {
                  void this.runRemoteSearch();
                })
              if (this.searchKeyword.length > 0) {
                Text('搜全站')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.tokens.brandPrimary)
                  .onClick(() => {
                    void this.runRemoteSearch();
                  })
                Text('清除')
                  .fontSize(11.5)
                  .fontColor(this.tokens.textMuted)
                  .onClick(() => {
                    this.searchKeyword = '';
                    void this.loadFirstPage(false);
                  })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 2, bottom: 2 })
            .margin({ top: 10 })
            .backgroundColor(this.tokens.bgCard)
            .borderRadius(16)
            .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            .shadow({ radius: this.tokens.isInkPaper ? 0 : 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
          }

          // 2. Category horizontal capsule strip
          Scroll() {
            Row({ space: 8 }) {
              ForEach(ModelsHelper.FEED_CATEGORIES, (cat: CategoryFilterItem) => {
                Text(cat.title)
                  .fontSize(12.5)
                  .fontWeight(this.activeCategorySlug === cat.slug ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(
                    this.activeCategorySlug === cat.slug
                      ? this.tokens.brandOnSolid
                      : this.tokens.textSecondary
                  )
                  .backgroundColor(
                    this.activeCategorySlug === cat.slug
                      ? this.tokens.brandPrimary
                      : this.tokens.bgCard
                  )
                  .borderRadius(16)
                  .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                  .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                  .onClick(() => {
                    if (this.activeCategorySlug !== cat.slug) {
                      this.activeCategorySlug = cat.slug;
                      this.activeCategoryTitle = cat.title;
                      this.posts = [];
                      this.displayPosts = [];
                      this.pinnedPosts = [];
                      this.currentPage = 1;
                      this.hasNextPage = true;
                      void this.loadFirstPage(false);
                    } else {
                      this.scroller.scrollEdge(Edge.Top);
                    }
                  })
              }, (cat: CategoryFilterItem) => `fcat_${cat.slug || 'all'}`)

              Text('精华')
                .fontSize(12.5)
                .fontWeight(this.activeCategorySlug === AWARD_FEED_SLUG ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(
                  this.activeCategorySlug === AWARD_FEED_SLUG
                    ? this.tokens.brandOnSolid
                    : this.tokens.textSecondary
                )
                .backgroundColor(
                  this.activeCategorySlug === AWARD_FEED_SLUG
                    ? this.tokens.brandPrimary
                    : this.tokens.bgCard
                )
                .borderRadius(16)
                .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .onClick(() => {
                  if (this.activeCategorySlug !== AWARD_FEED_SLUG) {
                    this.activeCategorySlug = AWARD_FEED_SLUG;
                    this.activeCategoryTitle = '精华';
                    this.posts = [];
                    this.displayPosts = [];
                    this.pinnedPosts = [];
                    this.currentPage = 1;
                    this.hasNextPage = true;
                    void this.loadFirstPage(false);
                  } else {
                    this.scroller.scrollEdge(Edge.Top);
                  }
                })
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 12 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 8 })

        if (this.errorBanner.length > 0) {
          Row({ space: 10 }) {
            Text(this.errorBanner)
              .fontSize(11.5)
              .fontColor(this.tokens.pastelCoralText)
              .layoutWeight(1)
              .maxLines(2)
            Text(
              this.errorKind === 'cloudflare'
                ? '去验证'
                : (this.errorKind === 'login_required' ? '去登录' : '重试')
            )
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandPrimary)
              .onClick(() => this.handleBannerAction())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .backgroundColor(this.tokens.pastelCoralBg)
        }

        // 3. Feed Scroll Area
        Refresh({ refreshing: $$this.isRefreshing }) {
          List({ space: 10, scroller: this.scroller }) {
            // Compact pinned announcement strip (all pinned posts separated from live feed)
            ForEach(this.pinnedPosts, (pin: PostItem) => {
              ListItem() {
                Row({ space: 8 }) {
                  Text('置顶')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.pastelMistText)
                    .backgroundColor(this.tokens.pastelMistBg)
                    .borderRadius(6)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })

                  Text(pin.title)
                    .fontSize(12.5 * this.fontScale)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(pin.isRead ? this.tokens.textSecondary : this.tokens.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([this.tokens.textMuted])
                }
                .width('100%')
                .padding({ left: 14, right: 12, top: 11, bottom: 11 })
                .backgroundColor(pin.isRead ? this.tokens.bgCardRead : this.tokens.bgCard)
                .borderRadius(ThemeManager.CARD_RADIUS)
                .border({
                  width: this.tokens.cardBorderWidth,
                  color: pin.isRead ? this.tokens.borderCardRead : this.tokens.borderSubtle
                })
                .shadow({ radius: this.tokens.isInkPaper ? 0 : 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
                .onClick(() => {
                  this.markPostReadLocally(pin);
                  if (this.onOpenPost) {
                    this.onOpenPost(pin);
                  }
                })
              }
            }, (pin: PostItem) => `pin_${pin.id}_${pin.isRead ? 'R' : 'U'}`)

            if (this.isLoading && this.displayPosts.length === 0) {
              ListItem() {
                Column({ space: 10 }) {
                  LoadingProgress().width(34).height(34).color(this.tokens.brandPrimary)
                  Text('正在同步 NodeSeek 实时内容...')
                    .fontSize(12.5)
                    .fontColor(this.tokens.textSecondary)
                }
                .width('100%')
                .padding({ top: 48, bottom: 48 })
                .alignItems(HorizontalAlign.Center)
              }
            } else if (this.displayPosts.length === 0) {
              ListItem() {
                Column({ space: 10 }) {
                  Text(this.errorBanner.length > 0 ? '加载失败，请点击上方重试或检查网络直连设置' : '暂无匹配的帖子')
                    .fontSize(13)
                    .fontColor(this.tokens.textMuted)
                    .textAlign(TextAlign.Center)
                  Button('重新加载')
                    .height(34)
                    .fontSize(12)
                    .fontColor(this.tokens.brandOnSolid)
                    .backgroundColor(this.tokens.brandPrimary)
                    .borderRadius(17)
                    .padding({ left: 18, right: 18 })
                    .onClick(() => {
                      void this.loadFirstPage(false);
                    })
                }
                .width('100%')
                .padding(32)
                .backgroundColor(this.tokens.bgCard)
                .borderRadius(ThemeManager.CARD_RADIUS)
                .alignItems(HorizontalAlign.Center)
              }
            } else {
              ForEach(this.displayPosts, (post: PostItem) => {
                ListItem() {
                  PostCard({
                    post: post,
                    tokens: this.tokens,
                    fontScale: this.fontScale,
                    isSelected: this.selectedPostId === post.postId,
                    isRead: post.isRead,
                    onSelect: (p: PostItem) => {
                      this.markPostReadLocally(p);
                      if (this.onOpenPost) {
                        this.onOpenPost(p);
                      }
                    }
                  })
                }
              }, (post: PostItem) => `fp_${post.id}_${post.replies}_${post.views}_${post.timeAgo}_${post.isRead ? 'R' : 'U'}`)
            }

            ListItem() {
              Row() {
                if (this.isLoadingMore) {
                  LoadingProgress().width(18).height(18).color(this.tokens.brandPrimary).margin({ right: 6 })
                  Text('加载下一页...').fontSize(12).fontColor(this.tokens.textSecondary)
                } else if (this.displayPosts.length > 0 && !this.hasNextPage) {
                  Text('已加载全部内容')
                    .fontSize(11.5)
                    .fontColor(this.tokens.textMuted)
                }
              }
              .width('100%')
              .padding({ top: 8, bottom: 88 })
              .justifyContent(FlexAlign.Center)
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 14, right: 14, top: 4 })
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            void this.loadNextPage();
          })
        }
        .onRefreshing(() => {
          void this.loadFirstPage(true);
        })
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.tokens.bgPage)

      // 4. Floating Compose FAB
      Stack() {
        SymbolGlyph($r('sys.symbol.pencil_line'))
          .fontSize(22)
          .fontColor([this.tokens.brandOnSolid])
      }
      .width(50)
      .height(50)
      .borderRadius(25)
      .backgroundColor(this.tokens.brandPrimary)
      .shadow({ radius: this.tokens.isInkPaper ? 0 : 18, color: '#44006874', offsetX: 0, offsetY: 6 })
      .margin({ right: 16, bottom: 76 })
      .onClick(() => {
        if (this.onOpenCompose) {
          this.onOpenCompose();
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
