import { Board, PostSummary, UserSearchResult } from '../model/ForumModels';
import { FeedSort, NodeSeekSite } from '../model/SiteConfig';
import { SiteErrorKind, SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { PostCardView } from '../components/PostCardView';
import { UserAvatarView } from '../components/UserAvatarView';
import { StatusView } from '../components/StatusView';

@Component
export struct SearchPage {
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;

  @State query: string = '';
  @State searchMode: 'posts' | 'users' | 'local' = 'posts';
  @State boards: Board[] = [];
  @State selectedBoardSlug: string = '';
  @State sort: FeedSort = 'replyTime';
  @State history: string[] = [];

  @State postResults: PostSummary[] = [];
  @State userResults: UserSearchResult[] = [];
  @State currentPage: number = 1;
  @State hasNextPage: boolean = false;
  @State isSearching: boolean = false;
  @State isLoadingMore: boolean = false;
  @State hasSearched: boolean = false;
  @State errorMessage: string = '';
  @State errorKind: SiteErrorKind | '' = '';

  private readonly repo: ForumRepository = ForumRepository.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();

  onBack?: () => void;
  onOpenPost?: (post: PostSummary) => void;
  onOpenUser?: (uid: number, name: string) => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge', url: string, title: string) => void;

  aboutToAppear(): void {
    void this.initSearch();
  }

  private async initSearch(): Promise<void> {
    this.history = await this.store.getSearchHistory();
    this.boards = await this.repo.getBoards(false);
  }

  private async runSearch(customQuery?: string): Promise<void> {
    const q = (customQuery !== undefined ? customQuery : this.query).trim();
    if (q.length === 0) {
      return;
    }
    this.query = q;
    this.isSearching = true;
    this.hasSearched = true;
    this.errorMessage = '';
    this.errorKind = '';
    this.currentPage = 1;
    this.hasNextPage = false;

    try {
      this.history = await this.store.addSearchHistory(q);
      if (this.searchMode === 'local') {
        this.postResults = await this.store.searchCachedPosts(q);
      } else if (this.searchMode === 'users') {
        this.userResults = await this.repo.searchUsers(q);
      } else {
        const res = await this.repo.searchPosts(q, 1, this.selectedBoardSlug, this.sort);
        this.postResults = res.posts;
        this.hasNextPage = res.hasNextPage;
      }
    } catch (e) {
      const err = e as Error;
      this.errorKind = err instanceof SiteException ? err.kind : 'unknown';
      this.errorMessage = SiteException.toUserMessage(err);
    } finally {
      this.isSearching = false;
    }
  }

  private async loadMorePosts(): Promise<void> {
    if (this.searchMode !== 'posts' || this.isLoadingMore || !this.hasNextPage) {
      return;
    }
    this.isLoadingMore = true;
    try {
      const next = this.currentPage + 1;
      const res = await this.repo.searchPosts(this.query, next, this.selectedBoardSlug, this.sort);
      this.postResults = [...this.postResults, ...res.posts];
      this.currentPage = next;
      this.hasNextPage = res.hasNextPage;
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoadingMore = false;
    }
  }

  build() {
    Column() {
      // Search bar header
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(this.palette.textPrimary)
          .padding({ left: 4, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onBack) {
              this.onBack();
            }
          })

        TextInput({ placeholder: '搜索帖子、关键词或用户名（至少 2 字）', text: this.query })
          .layoutWeight(1)
          .height(38)
          .fontSize(14)
          .fontColor(this.palette.textPrimary)
          .placeholderColor(this.palette.textMuted)
          .backgroundColor(this.palette.surfaceElevated)
          .borderRadius(19)
          .padding({ left: 14, right: 14 })
          .enterKeyType(EnterKeyType.Search)
          .onChange((v: string) => {
            this.query = v;
          })
          .onSubmit(() => {
            void this.runSearch();
          })

        Button('搜索')
          .height(36)
          .fontSize(13)
          .fontColor(this.palette.accentOnSolid)
          .backgroundColor(this.palette.accent)
          .borderRadius(18)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            void this.runSearch();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)

      // Mode segment + sort
      Row({ space: 8 }) {
        this.modeChip('帖子', 'posts')
        this.modeChip('用户', 'users')
        this.modeChip('本地缓存', 'local')
        Blank()
        if (this.searchMode === 'posts') {
          Text(this.sort === 'replyTime' ? '按回复' : '按发帖')
            .fontSize(12)
            .fontColor(this.palette.accentText)
            .backgroundColor(this.palette.accentSoft)
            .borderRadius(12)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .onClick(() => {
              this.sort = this.sort === 'replyTime' ? 'postTime' : 'replyTime';
              if (this.query.trim().length >= 2) {
                void this.runSearch();
              }
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      // Board filter strip for remote post search
      if (this.searchMode === 'posts' && this.boards.length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.boards, (b: Board) => {
              Text(b.title)
                .fontSize(12)
                .fontColor(
                  this.selectedBoardSlug === b.slug ? this.palette.accentOnSolid : this.palette.textSecondary
                )
                .backgroundColor(
                  this.selectedBoardSlug === b.slug ? this.palette.accent : this.palette.surface
                )
                .borderRadius(12)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .onClick(() => {
                  this.selectedBoardSlug = b.slug;
                  if (this.query.trim().length >= 2) {
                    void this.runSearch();
                  }
                })
            }, (b: Board) => `sb_${b.slug || 'all'}`)
          }
          .padding({ left: 16, right: 16, top: 8, bottom: 6 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      // Recent search history before first search
      if (!this.hasSearched && this.history.length > 0) {
        Column({ space: 10 }) {
          Row() {
            Text('最近搜索')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.textSecondary)
            Blank()
            Text('清空')
              .fontSize(12.5)
              .fontColor(this.palette.textMuted)
              .onClick(() => {
                void this.store.clearSearchHistory().then(() => {
                  this.history = [];
                });
              })
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.history, (item: string) => {
              Text(item)
                .fontSize(13)
                .fontColor(this.palette.textPrimary)
                .backgroundColor(this.palette.surface)
                .border({ width: 0.6, color: this.palette.border })
                .borderRadius(14)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 8 })
                .onClick(() => {
                  void this.runSearch(item);
                })
            }, (item: string) => `hist_${item}`)
          }
          .width('100%')
        }
        .width('100%')
        .padding(16)
      }

      // Results area
      if (this.isSearching) {
        StatusView({ title: '正在搜索...', isLoading: true, palette: this.palette })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: this.errorKind === 'login_required'
            ? '前往登录'
            : (this.errorKind === 'cloudflare' ? '安全验证' : '重试'),
          palette: this.palette,
          onPrimaryAction: () => {
            if (this.errorKind === 'login_required' && this.onOpenWebAuth) {
              this.onOpenWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
            } else if (this.errorKind === 'cloudflare' && this.onOpenWebAuth) {
              this.onOpenWebAuth('challenge', `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
            } else {
              void this.runSearch();
            }
          }
        })
          .layoutWeight(1)
      } else if (this.hasSearched && this.searchMode === 'users') {
        if (this.userResults.length === 0) {
          StatusView({ title: '未找到匹配的用户', palette: this.palette }).layoutWeight(1)
        } else {
          List({ space: 10 }) {
            ForEach(this.userResults, (u: UserSearchResult) => {
              ListItem() {
                Row({ space: 12 }) {
                  UserAvatarView({ imageUrl: u.avatarUrl, displayName: u.name, avatarSize: 42 })
                  Column({ space: 3 }) {
                    Row({ space: 6 }) {
                      Text(u.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.textPrimary)
                      if (u.rank > 0) {
                        Text(`Lv${u.rank}`)
                          .fontSize(11)
                          .fontColor(this.palette.accentText)
                          .backgroundColor(this.palette.accentSoft)
                          .borderRadius(6)
                          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                      }
                    }
                    Text(u.bio || `UID ${u.uid}`)
                      .fontSize(12.5)
                      .fontColor(this.palette.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette.surface)
                .borderRadius(16)
                .onClick(() => {
                  if (this.onOpenUser) {
                    this.onOpenUser(u.uid, u.name);
                  }
                })
              }
            }, (u: UserSearchResult) => `su_${u.uid}`)
          }
          .padding({ left: 12, right: 12, top: 10, bottom: 16 })
          .layoutWeight(1)
        }
      } else if (this.hasSearched) {
        if (this.postResults.length === 0) {
          StatusView({ title: '未找到匹配的帖子', palette: this.palette }).layoutWeight(1)
        } else {
          List({ space: 10 }) {
            ForEach(this.postResults, (post: PostSummary) => {
              ListItem() {
                PostCardView({
                  post: post,
                  palette: this.palette,
                  fontScale: this.fontScale,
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
            }, (post: PostSummary) => `sp_${post.postId}`)

            if (this.hasNextPage) {
              ListItem() {
                Row() {
                  Button(this.isLoadingMore ? '加载中...' : '加载下一页')
                    .height(36)
                    .fontSize(13)
                    .fontColor(this.palette.accentText)
                    .backgroundColor(this.palette.accentSoft)
                    .borderRadius(18)
                    .enabled(!this.isLoadingMore)
                    .onClick(() => {
                      void this.loadMorePosts();
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 10, bottom: 20 })
              }
            }
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 16 })
          .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  modeChip(label: string, mode: 'posts' | 'users' | 'local') {
    Text(label)
      .fontSize(13)
      .fontWeight(this.searchMode === mode ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.searchMode === mode ? this.palette.accentOnSolid : this.palette.textSecondary)
      .backgroundColor(this.searchMode === mode ? this.palette.accent : this.palette.surfaceMuted)
      .borderRadius(14)
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .onClick(() => {
        this.searchMode = mode;
        if (this.query.trim().length > 0) {
          void this.runSearch();
        }
      })
  }
}
