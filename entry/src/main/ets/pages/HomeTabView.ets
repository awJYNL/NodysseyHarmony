import { Board, PostSummary } from '../model/ForumModels';
import { FeedSort, NodeSeekSite } from '../model/SiteConfig';
import { SiteErrorKind, SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ForumRepository } from '../services/ForumRepository';
import { PostCardView } from '../components/PostCardView';
import { StatusView } from '../components/StatusView';

@Component
export struct HomeTabView {
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @Prop selectedPostId: number = 0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;
  @StorageProp('showBlockedContent') showBlockedContent: boolean = false;
  @State boards: Board[] = [ForumRepository.frontPageBoard()];
  @State activeBoardSlug: string = '';
  @State sort: FeedSort = 'replyTime';
  @State posts: PostSummary[] = [];
  @State currentPage: number = 1;
  @State hasNextPage: boolean = true;
  @State isRefreshing: boolean = false;
  @State isLoadingInitial: boolean = true;
  @State isLoadingMore: boolean = false;
  @State errorMessage: string = '';
  @State errorKind: SiteErrorKind | '' = '';
  @State challengeUrl: string = '';

  private readonly repo: ForumRepository = ForumRepository.getInstance();
  private readonly listScroller: Scroller = new Scroller();
  private loadSeq: number = 0;

  onOpenPost?: (post: PostSummary) => void;
  onOpenUser?: (uid: number, name: string) => void;
  onOpenSearch?: () => void;
  onOpenComposer?: (boardSlug: string) => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge', url: string, title: string) => void;

  aboutToAppear(): void {
    void this.initAndLoad();
  }

  onSessionChanged(): void {
    void this.loadFirstPage(true);
  }

  private async initAndLoad(): Promise<void> {
    this.boards = await this.repo.getBoards(false);
    await this.loadFirstPage(false);
  }

  private async loadFirstPage(isPullRefresh: boolean): Promise<void> {
    const seq = ++this.loadSeq;
    this.errorMessage = '';
    this.errorKind = '';
    this.challengeUrl = '';

    if (isPullRefresh) {
      this.isRefreshing = true;
    } else {
      const cached = await this.repo.getCachedFeed(this.activeBoardSlug, this.sort);
      if (seq !== this.loadSeq) {
        return;
      }
      if (cached.length > 0) {
        this.posts = cached;
        this.isLoadingInitial = false;
      } else {
        this.isLoadingInitial = true;
      }
    }

    try {
      const res = await this.repo.fetchFeedPage(this.activeBoardSlug, 1, this.sort);
      if (seq !== this.loadSeq) {
        return;
      }
      this.posts = res.posts;
      this.currentPage = 1;
      this.hasNextPage = res.hasNextPage;
      this.errorMessage = '';
      this.errorKind = '';
    } catch (e) {
      if (seq !== this.loadSeq) {
        return;
      }
      this.captureError(e as Error);
    } finally {
      if (seq === this.loadSeq) {
        this.isRefreshing = false;
        this.isLoadingInitial = false;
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
      const res = await this.repo.fetchFeedPage(this.activeBoardSlug, nextPage, this.sort);
      if (seq !== this.loadSeq) {
        return;
      }
      const existingIds = new Set<number>();
      for (let i = 0; i < this.posts.length; i++) {
        existingIds.add(this.posts[i].postId);
      }
      const appended: PostSummary[] = [...this.posts];
      for (let i = 0; i < res.posts.length; i++) {
        if (!existingIds.has(res.posts[i].postId)) {
          appended.push(res.posts[i]);
        }
      }
      this.posts = appended;
      this.currentPage = nextPage;
      this.hasNextPage = res.hasNextPage;
    } catch (e) {
      if (seq === this.loadSeq) {
        this.captureError(e as Error);
      }
    } finally {
      if (seq === this.loadSeq) {
        this.isLoadingMore = false;
      }
    }
  }

  private captureError(err: Error): void {
    if (err instanceof SiteException) {
      this.errorKind = err.kind;
      this.challengeUrl = err.challengeUrl;
    } else {
      this.errorKind = 'unknown';
    }
    this.errorMessage = SiteException.toUserMessage(err);
  }

  private visiblePosts(): PostSummary[] {
    if (this.showBlockedContent) {
      return this.posts;
    }
    const out: PostSummary[] = [];
    for (let i = 0; i < this.posts.length; i++) {
      if (!this.posts[i].isBlocked) {
        out.push(this.posts[i]);
      }
    }
    return out;
  }

  private handlePrimaryErrorAction(): void {
    if (this.errorKind === 'cloudflare' && this.onOpenWebAuth) {
      const url = this.challengeUrl.length > 0 ? this.challengeUrl : `${NodeSeekSite.BASE_URL}/`;
      this.onOpenWebAuth('challenge', url, 'Cloudflare 安全验证');
    } else if ((this.errorKind === 'login_required' || this.errorKind === 'session_unrecognised') && this.onOpenWebAuth) {
      this.onOpenWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
    } else {
      void this.loadFirstPage(false);
    }
  }

  private primaryErrorLabel(): string {
    if (this.errorKind === 'cloudflare') {
      return '前往安全验证';
    }
    if (this.errorKind === 'login_required' || this.errorKind === 'session_unrecognised') {
      return '前往登录';
    }
    return '重新加载';
  }

  build() {
    Column() {
      // Top app bar
      Row({ space: 10 }) {
        Column({ space: 1 }) {
          Text('Nodyssey')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.textPrimary)
          Text('NodeSeek 社区')
            .fontSize(11)
            .fontColor(this.palette.textMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .onClick(() => {
          this.listScroller.scrollEdge(Edge.Top);
        })

        Blank()

        // Sort toggle pill
        Text(this.sort === 'replyTime' ? '最新回复' : '最新发帖')
          .fontSize(12.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.accentText)
          .backgroundColor(this.palette.accentSoft)
          .borderRadius(16)
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .onClick(() => {
            this.sort = this.sort === 'replyTime' ? 'postTime' : 'replyTime';
            void this.loadFirstPage(false);
          })

        // Search button
        Button('搜索')
          .height(32)
          .fontSize(12.5)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceMuted)
          .borderRadius(16)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            if (this.onOpenSearch) {
              this.onOpenSearch();
            }
          })

        // Compose button
        Button('发帖')
          .height(32)
          .fontSize(12.5)
          .fontColor(this.palette.accentOnSolid)
          .backgroundColor(this.palette.accent)
          .borderRadius(16)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            if (this.onOpenComposer) {
              this.onOpenComposer(this.activeBoardSlug);
            }
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.canvas)

      // Board horizontal chip strip
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.boards, (board: Board) => {
            Text(board.title)
              .fontSize(13.5)
              .fontWeight(this.activeBoardSlug === board.slug ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(
                this.activeBoardSlug === board.slug
                  ? this.palette.accentOnSolid
                  : this.palette.textSecondary
              )
              .backgroundColor(
                this.activeBoardSlug === board.slug
                  ? this.palette.accent
                  : this.palette.surface
              )
              .border({
                width: 0.6,
                color: this.activeBoardSlug === board.slug ? this.palette.accent : this.palette.border
              })
              .borderRadius(16)
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .onClick(() => {
                if (this.activeBoardSlug !== board.slug) {
                  this.activeBoardSlug = board.slug;
                  this.posts = [];
                  this.currentPage = 1;
                  this.hasNextPage = true;
                  void this.loadFirstPage(false);
                } else {
                  this.listScroller.scrollEdge(Edge.Top);
                }
              })
          }, (board: Board) => `b_${board.slug || 'front'}`)
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ bottom: 10 })
      .backgroundColor(this.palette.canvas)

      // Error banner if we still have cached posts on screen
      if (this.errorMessage.length > 0 && this.posts.length > 0) {
        Row({ space: 10 }) {
          Text(this.errorMessage)
            .fontSize(12.5)
            .fontColor(this.palette.badgeDanger)
            .layoutWeight(1)
            .maxLines(2)
          Text(this.primaryErrorLabel())
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.accent)
            .onClick(() => this.handlePrimaryErrorAction())
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(this.palette.badgeDangerSoft)
      }

      // Main feed area
      if (this.isLoadingInitial && this.posts.length === 0) {
        StatusView({
          title: '正在加载帖子列表...',
          isLoading: true,
          palette: this.palette
        })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0 && this.posts.length === 0) {
        StatusView({
          title: this.errorMessage,
          subtitle: this.errorKind === 'cloudflare'
            ? '完成一次安全验证后将自动同步 Cookie 并刷新列表'
            : '',
          primaryActionLabel: this.primaryErrorLabel(),
          secondaryActionLabel: this.errorKind === 'cloudflare' || this.errorKind === 'login_required' ? '重试' : '',
          palette: this.palette,
          onPrimaryAction: () => this.handlePrimaryErrorAction(),
          onSecondaryAction: () => {
            void this.loadFirstPage(false);
          }
        })
          .layoutWeight(1)
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
          List({ space: 10, scroller: this.listScroller }) {
            ForEach(this.visiblePosts(), (post: PostSummary) => {
              ListItem() {
                PostCardView({
                  post: post,
                  palette: this.palette,
                  fontScale: this.fontScale,
                  isSelected: this.selectedPostId === post.postId,
                  onSelect: (p: PostSummary) => {
                    if (this.onOpenPost) {
                      this.onOpenPost(p);
                    }
                  },
                  onAuthorClick: (uid: number, name: string) => {
                    if (this.onOpenUser) {
                      this.onOpenUser(uid, name);
                    }
                  }
                })
              }
            }, (post: PostSummary) => `p_${post.postId}_${post.commentCount}_${post.isRead}`)

            ListItem() {
              Row() {
                if (this.isLoadingMore) {
                  LoadingProgress().width(20).height(20).color(this.palette.accent).margin({ right: 8 })
                  Text('正在加载下一页...')
                    .fontSize(13)
                    .fontColor(this.palette.textSecondary)
                } else if (!this.hasNextPage && this.posts.length > 0) {
                  Text('已经到底了')
                    .fontSize(12.5)
                    .fontColor(this.palette.textMuted)
                } else if (this.posts.length > 0) {
                  Text('上拉加载更多')
                    .fontSize(12.5)
                    .fontColor(this.palette.textMuted)
                }
              }
              .width('100%')
              .padding({ top: 14, bottom: 24 })
              .justifyContent(FlexAlign.Center)
            }
          }
          .width('100%')
          .height('100%')
          .padding({ left: 12, right: 12, top: 4 })
          .scrollBar(BarState.Auto)
          .onReachEnd(() => {
            void this.loadNextPage();
          })
        }
        .onRefreshing(() => {
          void this.loadFirstPage(true);
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }
}
