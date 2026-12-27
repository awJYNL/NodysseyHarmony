import promptAction from '@ohos.promptAction';
import { AppSettings, NestedReplyMode, PostContent, PostDetail, ReadingPosition } from '../model/ForumModels';
import { CommentItem, ModelsHelper, PostItem, TradeBadgeInfo } from '../model/Models';
import { extractAllImageUrls } from '../model/RichNode';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteErrorKind, SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { AppPalette } from '../theme/AppTheme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { NestedReplies, NestedReplyGraph, TreeCommentRow } from '../core/NestedReplies';
import { RichContentView } from '../components/RichContentView';
import { CodeBlockView, FullscreenCodeModal } from '../components/CodeBlockView';
import { UserAvatarView } from '../components/UserAvatarView';
import { ImageViewerModal } from '../components/ImageViewerModal';
import { PageJumpSheet } from '../components/PageJumpSheet';
import { ReplyComposerSheet } from '../components/ReplyComposerSheet';

/**
 * High-fidelity PostDetailPage:
 * - Infinite auto-paging (`自动续页` / `手动翻页`) with live visible page tracking
 * - 4-mode nested replies (`关闭 / 归组 / 树状 / 内嵌`) with per-branch collapse, multi-target chips,
 *   conversation drawer + cross-page scan, and quote-origin trace popup with `返回原位` pill
 * - Collapsed floating `[1/N, ^, v]` + `[↩ 回复]` FAB, expandable 9-tool ReplyComposerSheet
 * - Optional signature hiding (`hideSignatures`) and localized timestamps
 */
@Component
export struct PostDetailPage {
  @Prop postId: number = 0;
  @Prop initialPost: PostItem | null = null;
  @Prop initialPage: number = 1;
  @Prop initialFloor: number = 0;
  @Prop initialTitle: string = '';
  @Prop tokens: ThemeTokens;
  @Prop legacyPalette: AppPalette;
  @Prop fontScale: number = 1.0;
  @Prop hideBackButton: boolean = false;

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;
  @StorageProp('sessionGeneration') @Watch('onSessionChanged') sessionGeneration: number = 0;
  @StorageProp('hideSignatures') hideSignatures: boolean = false;
  @StorageProp('nestedReplyMode') @Watch('onStoredNestedModeChanged') storedNestedMode: NestedReplyMode = 'tree';

  @State liveDetail: PostDetail | null = null;
  @State @Watch('rebuildCommentViews') loadedComments: PostContent[] = [];
  @State displayFlatComments: PostContent[] = [];
  @State displayTreeRows: TreeCommentRow[] = [];
  @State displayGroupedRoots: PostContent[] = [];
  @State displayDrawerReplies: PostContent[] = [];
  @State loadedStartPage: number = 1;
  @State loadedEndPage: number = 1;
  @State visiblePage: number = 1;
  @State autoLoadNextPage: boolean = true;
  @State isLoadingNextPage: boolean = false;
  @State isLoadingPrevPage: boolean = false;
  @State autoLoadError: string = '';

  // Nested reply & thread state
  @State @Watch('rebuildCommentViews') replyMode: NestedReplyMode = 'tree';
  @State showModePicker: boolean = false;
  @State @Watch('rebuildCommentViews') collapsedFloors: number[] = [];
  @State @Watch('rebuildCommentViews') drawerRootFloor: number = 0;
  @State scanningMorePages: boolean = false;

  // Quote origin trace popup + return-to-origin capsule
  @State traceTargetFloor: number = -1;
  @State traceSourceFloor: number = -1;
  @State traceContent: PostContent | null = null;
  @State traceLoading: boolean = false;
  @State traceError: string = '';
  @State returnOriginFloor: number = -1;

  @State previewPost: PostItem | null = null;
  @State currentPage: number = 1;
  @State @Watch('rebuildCommentViews') onlyAuthor: boolean = false;
  @State isLoading: boolean = false;
  @State isRefreshing: boolean = false;
  @State skeletonPulse: boolean = false;
  @State errorMessage: string = '';
  @State errorKind: SiteErrorKind | '' = '';
  @State challengeUrl: string = '';
  @State lastReadPos: ReadingPosition | null = null;
  @State hasSavedDraft: boolean = false;

  // Reply Composer Sheet state
  @State showReplySheet: boolean = false;
  @State replyToFloor: number = 0;
  @State replyToAuthor: string = '';
  @State editCommentId: number = 0;
  @State editInitialBody: string = '';

  // Modals
  @State fullCodeText: string = '';
  @State fullCodeTitle: string = '';
  @State showFullCode: boolean = false;
  @State viewerUrls: string[] = [];
  @State viewerIndex: number = 0;
  @State showImageViewer: boolean = false;
  @State showPageJump: boolean = false;
  @State confirmReactionCommentId: number = 0;
  @State confirmReactionAction: 'like' | 'dislike' | '' = '';

  private readonly repo: ForumRepository = ForumRepository.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();
  private readonly scroller: Scroller = new Scroller();
  private loadSeq: number = 0;

  onBack?: () => void;
  onOpenPost?: (postId: number, page: number, floor: number) => void;
  onOpenUser?: (uid: number, name: string) => void;
  onOpenWebAuth?: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) => void;
  onOpenExternalUrl?: (url: string) => void;
  onOpenImageHost?: () => void;

  aboutToAppear(): void {
    this.replyMode = this.storedNestedMode;
    const startPage = this.initialFloor > 0
      ? NodeSeekSite.pageOfFloor(this.initialFloor)
      : Math.max(1, this.initialPage);
    this.currentPage = startPage;
    this.loadedStartPage = startPage;
    this.loadedEndPage = startPage;
    this.visiblePage = startPage;

    if (this.initialPost) {
      this.previewPost = this.initialPost;
    }
    void this.refreshDraftFlag();
    if (this.initialPost && !this.initialPost.isLive) {
      this.isLoading = false;
    } else {
      void this.initLiveLoad();
    }
  }

  onSessionChanged(): void {
    if (!this.previewPost || this.previewPost.isLive) {
      void this.loadLivePage(this.currentPage, 0, false);
    }
  }

  onStoredNestedModeChanged(): void {
    this.replyMode = this.storedNestedMode;
  }

  private async setNestedMode(mode: NestedReplyMode): Promise<void> {
    this.replyMode = mode;
    this.showModePicker = false;
    const cur = this.store.getSettings();
    const next: AppSettings = {
      themeMode: cur.themeMode,
      themePreset: cur.themePreset,
      fontScale: cur.fontScale,
      showBlockedContent: cur.showBlockedContent,
      hideSignatures: cur.hideSignatures,
      terminalTheme: cur.terminalTheme,
      nestedReplyMode: mode,
      readHistoryLimit: cur.readHistoryLimit
    };
    await this.store.saveSettings(next);
  }

  private modeLabel(mode: NestedReplyMode): string {
    switch (mode) {
      case 'grouped':
        return '归组';
      case 'tree':
        return '树状';
      case 'inline':
        return '内嵌';
      default:
        return '关闭';
    }
  }

  private toggleBranchCollapse(floorNum: number): void {
    const idx = this.collapsedFloors.indexOf(floorNum);
    if (idx >= 0) {
      const next: number[] = [];
      for (let i = 0; i < this.collapsedFloors.length; i++) {
        if (i !== idx) {
          next.push(this.collapsedFloors[i]);
        }
      }
      this.collapsedFloors = next;
    } else {
      this.collapsedFloors = [...this.collapsedFloors, floorNum];
    }
  }

  private rebuildCommentViews(): void {
    const visible = this.visibleLiveComments();
    const graph = NestedReplies.buildGraph(visible);
    const collapsedSet = new Set<number>(this.collapsedFloors);
    this.displayFlatComments = visible;
    this.displayTreeRows = NestedReplies.buildTreeRows(visible, graph, collapsedSet);
    this.displayGroupedRoots = NestedReplies.buildGroupedRoots(visible, graph);
    this.displayDrawerReplies = this.drawerRootFloor > 0
      ? (graph.descendantsByRoot.get(this.drawerRootFloor) ?? [])
      : [];
  }

  private buildReplyGraph(): NestedReplyGraph {
    return NestedReplies.buildGraph(this.visibleLiveComments());
  }

  private buildTreeRows(): TreeCommentRow[] {
    const visible = this.visibleLiveComments();
    const graph = NestedReplies.buildGraph(visible);
    const collapsedSet = new Set<number>(this.collapsedFloors);
    return NestedReplies.buildTreeRows(visible, graph, collapsedSet);
  }

  private buildGroupedRoots(): PostContent[] {
    const visible = this.visibleLiveComments();
    const graph = NestedReplies.buildGraph(visible);
    return NestedReplies.buildGroupedRoots(visible, graph);
  }

  private getDrawerReplies(rootFloor: number): PostContent[] {
    const graph = this.buildReplyGraph();
    return graph.descendantsByRoot.get(rootFloor) ?? [];
  }

  private getDrawerRootComment(rootFloor: number): PostContent | null {
    for (let i = 0; i < this.loadedComments.length; i++) {
      if (this.loadedComments[i].floorNumber === rootFloor) {
        return this.loadedComments[i];
      }
    }
    return null;
  }

  /**
   * Scans remaining unloaded pages in the thread (up to 6 pages per tap) so cross-page replies
   * surface inside the conversation drawer / tree view.
   */
  private async scanRemainingPagesForConversation(): Promise<void> {
    if (!this.liveDetail || this.scanningMorePages || this.loadedEndPage >= this.liveDetail.totalPages) {
      return;
    }
    this.scanningMorePages = true;
    try {
      const maxToScan = Math.min(this.liveDetail.totalPages, this.loadedEndPage + 6);
      while (this.liveDetail && this.loadedEndPage < maxToScan) {
        await this.loadNextPageAppend();
        if (this.autoLoadError.length > 0) {
          break;
        }
      }
    } finally {
      this.scanningMorePages = false;
    }
  }

  /**
   * Opens the in-place Quote Origin Trace floating card for `#targetFloor` without immediately
   * losing the user's reading position.
   */
  private async openQuoteTrace(targetFloor: number, sourceFloor: number): Promise<void> {
    if (targetFloor < 0) {
      return;
    }
    this.traceTargetFloor = targetFloor;
    this.traceSourceFloor = sourceFloor;
    this.traceError = '';

    // 1. Check OP (#0)
    if (targetFloor === 0 && this.liveDetail && this.liveDetail.body) {
      this.traceContent = this.liveDetail.body;
      this.traceLoading = false;
      return;
    }
    // 2. Check already loaded comments
    for (let i = 0; i < this.loadedComments.length; i++) {
      if (this.loadedComments[i].floorNumber === targetFloor) {
        this.traceContent = this.loadedComments[i];
        this.traceLoading = false;
        return;
      }
    }

    // 3. Fetch the page containing `#targetFloor` on the fly
    this.traceContent = null;
    this.traceLoading = true;
    try {
      const targetPage = targetFloor === 0 ? 1 : NodeSeekSite.pageOfFloor(targetFloor);
      const data = await this.repo.fetchPostDetail(this.postId, targetPage);
      if (this.traceTargetFloor !== targetFloor) {
        return;
      }
      if (targetFloor === 0 && data.body) {
        this.traceContent = data.body;
      } else {
        let found: PostContent | null = null;
        for (let i = 0; i < data.comments.length; i++) {
          if (data.comments[i].floorNumber === targetFloor) {
            found = data.comments[i];
            break;
          }
        }
        if (found) {
          this.traceContent = found;
        } else {
          this.traceError = `未在第 ${targetPage} 页找到 #${targetFloor} 楼（可能已删除）`;
        }
      }
    } catch (e) {
      if (this.traceTargetFloor === targetFloor) {
        this.traceError = SiteException.toUserMessage(e as Error);
      }
    } finally {
      if (this.traceTargetFloor === targetFloor) {
        this.traceLoading = false;
      }
    }
  }

  private jumpFromTraceToFloor(): void {
    const target = this.traceTargetFloor;
    const origin = this.traceSourceFloor;
    this.traceTargetFloor = -1;
    this.traceContent = null;
    if (origin >= 0 && origin !== target) {
      this.returnOriginFloor = origin;
    }
    if (target === 0) {
      this.scroller.scrollEdge(Edge.Top);
    } else if (target > 0) {
      this.jumpToFloorOrPage(target);
    }
  }

  private async refreshDraftFlag(): Promise<void> {
    if (this.postId <= 0) {
      this.hasSavedDraft = false;
      return;
    }
    const draft = await this.store.getCommentDraft(this.postId);
    this.hasSavedDraft = draft !== null && draft.body.trim().length > 0;
  }

  private async initLiveLoad(): Promise<void> {
    this.lastReadPos = await this.store.getReadingPosition(this.postId);
    await this.loadLivePage(this.currentPage, this.initialFloor, false);
  }

  private async loadLivePage(page: number, scrollFloor: number, pullRefresh: boolean): Promise<void> {
    const seq = ++this.loadSeq;
    this.errorMessage = '';
    this.errorKind = '';
    this.challengeUrl = '';
    this.autoLoadError = '';
    this.isLoadingNextPage = false;
    this.isLoadingPrevPage = false;
    if (pullRefresh) {
      this.isRefreshing = true;
    } else {
      this.isLoading = true;
    }

    try {
      const data = await this.repo.fetchPostDetail(this.postId, page);
      if (seq !== this.loadSeq) {
        return;
      }
      this.liveDetail = data;
      this.loadedComments = [...data.comments];
      const pageChanged = this.currentPage !== data.page;
      this.currentPage = data.page;
      this.loadedStartPage = data.page;
      this.loadedEndPage = data.page;
      this.visiblePage = data.page;
      void this.store.saveReadingPosition(this.postId, data.page, scrollFloor > 0 ? scrollFloor : 0);
      if (scrollFloor > 0) {
        this.scrollToLiveFloor(scrollFloor);
      } else if (pageChanged && !pullRefresh) {
        setTimeout(() => {
          this.scroller.scrollEdge(Edge.Top);
        }, 60);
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
      this.errorMessage = SiteException.toUserMessage(err);
    } finally {
      if (seq === this.loadSeq) {
        this.isLoading = false;
        this.isRefreshing = false;
      }
    }
  }

  private async loadNextPageAppend(): Promise<void> {
    if (!this.liveDetail || this.isLoading || this.isRefreshing || this.isLoadingNextPage) {
      return;
    }
    const nextPage = this.loadedEndPage + 1;
    if (nextPage > this.liveDetail.totalPages) {
      return;
    }
    const seq = this.loadSeq;
    this.isLoadingNextPage = true;
    this.autoLoadError = '';
    try {
      const data = await this.repo.fetchPostDetail(this.postId, nextPage);
      if (seq !== this.loadSeq || !this.liveDetail) {
        return;
      }
      const existingIds = new Set<number>();
      const existingFloors = new Set<number>();
      for (let i = 0; i < this.loadedComments.length; i++) {
        const c = this.loadedComments[i];
        if (c.commentId > 0) {
          existingIds.add(c.commentId);
        }
        if (c.floorNumber > 0) {
          existingFloors.add(c.floorNumber);
        }
      }
      const merged: PostContent[] = [...this.loadedComments];
      for (let i = 0; i < data.comments.length; i++) {
        const item = data.comments[i];
        const dupById = item.commentId > 0 && existingIds.has(item.commentId);
        const dupByFloor = item.commentId <= 0 && item.floorNumber > 0 && existingFloors.has(item.floorNumber);
        if (!dupById && !dupByFloor) {
          merged.push(item);
          if (item.commentId > 0) {
            existingIds.add(item.commentId);
          }
          if (item.floorNumber > 0) {
            existingFloors.add(item.floorNumber);
          }
        }
      }
      this.loadedComments = merged;
      this.loadedEndPage = data.page;
      const mergedTotal = Math.max(this.liveDetail.totalPages, data.totalPages);
      this.liveDetail = {
        postId: this.liveDetail.postId,
        title: this.liveDetail.title || data.title,
        rank: this.liveDetail.rank,
        body: this.liveDetail.body ?? data.body,
        comments: merged,
        page: data.page,
        totalPages: mergedTotal,
        hasNextPage: data.page < mergedTotal,
        collected: data.collected !== null ? data.collected : this.liveDetail.collected,
        collectionCount: (data.collectionCount !== null && data.collectionCount > 0)
          ? data.collectionCount
          : this.liveDetail.collectionCount,
        isAwarded: this.liveDetail.isAwarded ?? data.isAwarded
      };
    } catch (e) {
      if (seq === this.loadSeq) {
        this.autoLoadError = `第 ${nextPage} 页加载失败：${SiteException.toUserMessage(e as Error)}`;
      }
    } finally {
      if (seq === this.loadSeq) {
        this.isLoadingNextPage = false;
      }
    }
  }

  private async loadPrevPagePrepend(): Promise<void> {
    if (!this.liveDetail || this.isLoading || this.isLoadingPrevPage || this.loadedStartPage <= 1) {
      return;
    }
    const prevPage = this.loadedStartPage - 1;
    const seq = this.loadSeq;
    this.isLoadingPrevPage = true;
    try {
      const data = await this.repo.fetchPostDetail(this.postId, prevPage);
      if (seq !== this.loadSeq || !this.liveDetail) {
        return;
      }
      const existingIds = new Set<number>();
      for (let i = 0; i < this.loadedComments.length; i++) {
        if (this.loadedComments[i].commentId > 0) {
          existingIds.add(this.loadedComments[i].commentId);
        }
      }
      const fresh: PostContent[] = [];
      for (let i = 0; i < data.comments.length; i++) {
        const item = data.comments[i];
        if (item.commentId <= 0 || !existingIds.has(item.commentId)) {
          fresh.push(item);
        }
      }
      const merged: PostContent[] = [...fresh, ...this.loadedComments];
      this.loadedComments = merged;
      this.loadedStartPage = data.page;
      if (data.page === 1 && data.body && !this.liveDetail.body) {
        this.liveDetail = {
          postId: this.liveDetail.postId,
          title: this.liveDetail.title || data.title,
          rank: this.liveDetail.rank,
          body: data.body,
          comments: merged,
          page: this.liveDetail.page,
          totalPages: Math.max(this.liveDetail.totalPages, data.totalPages),
          hasNextPage: this.liveDetail.hasNextPage,
          collected: this.liveDetail.collected,
          collectionCount: this.liveDetail.collectionCount,
          isAwarded: this.liveDetail.isAwarded ?? data.isAwarded
        };
      }
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    } finally {
      if (seq === this.loadSeq) {
        this.isLoadingPrevPage = false;
      }
    }
  }

  private scrollToLiveFloor(floorNum: number): void {
    const hasOp = this.liveDetail !== null && this.liveDetail.body !== null;
    const hasPrevChip = this.liveDetail !== null && this.loadedStartPage > 1 && this.autoLoadNextPage;
    const baseOffset = (hasOp ? 1 : 0) + 1 + (hasPrevChip ? 1 : 0);

    if (this.replyMode === 'tree') {
      const rows = this.buildTreeRows();
      for (let i = 0; i < rows.length; i++) {
        if (rows[i].comment.floorNumber === floorNum) {
          setTimeout(() => {
            this.scroller.scrollToIndex(baseOffset + i, true);
          }, 120);
          return;
        }
      }
    } else if (this.replyMode === 'grouped') {
      const roots = this.buildGroupedRoots();
      const graph = this.buildReplyGraph();
      const targetRoot = graph.rootOfFloor.get(floorNum) ?? floorNum;
      for (let i = 0; i < roots.length; i++) {
        if (roots[i].floorNumber === targetRoot) {
          setTimeout(() => {
            this.scroller.scrollToIndex(baseOffset + i, true);
          }, 120);
          return;
        }
      }
    } else {
      const visible = this.visibleLiveComments();
      for (let i = 0; i < visible.length; i++) {
        if (visible[i].floorNumber === floorNum) {
          setTimeout(() => {
            this.scroller.scrollToIndex(baseOffset + i, true);
          }, 120);
          return;
        }
      }
    }
  }

  private jumpToFloorOrPage(floorNum: number): void {
    const targetPage = NodeSeekSite.pageOfFloor(floorNum);
    if (targetPage >= this.loadedStartPage && targetPage <= this.loadedEndPage) {
      this.scrollToLiveFloor(floorNum);
    } else {
      void this.loadLivePage(targetPage, floorNum, false);
    }
  }

  private handleScrollIndex(firstIndex: number): void {
    if (!this.liveDetail || this.loadedComments.length === 0) {
      return;
    }
    const visible = this.visibleLiveComments();
    if (visible.length === 0) {
      return;
    }
    const hasOp = this.liveDetail.body !== null;
    const hasPrevChip = this.loadedStartPage > 1 && this.autoLoadNextPage;
    const baseOffset = (hasOp ? 1 : 0) + 1 + (hasPrevChip ? 1 : 0);
    const commentIdx = firstIndex - baseOffset;
    let nextVisiblePage = this.loadedStartPage;
    if (commentIdx >= 0 && commentIdx < visible.length) {
      const fl = visible[commentIdx].floorNumber;
      if (fl > 0) {
        nextVisiblePage = NodeSeekSite.pageOfFloor(fl);
      }
    } else if (commentIdx >= visible.length) {
      nextVisiblePage = this.loadedEndPage;
    }
    if (nextVisiblePage !== this.visiblePage) {
      this.visiblePage = nextVisiblePage;
      this.currentPage = nextVisiblePage;
      void this.store.saveReadingPosition(this.postId, nextVisiblePage, 0);
    }
  }

  private totalPages(): number {
    if (this.liveDetail) {
      return Math.max(1, this.liveDetail.totalPages);
    }
    return 1;
  }

  private displayCommentCount(): number {
    if (!this.liveDetail) {
      return this.visiblePreviewComments().length;
    }
    if (this.onlyAuthor) {
      return this.visibleLiveComments().length;
    }
    const totalP = this.liveDetail.totalPages;
    if (totalP <= 1 || (this.loadedStartPage === 1 && this.loadedEndPage >= totalP)) {
      return this.loadedComments.length;
    }
    const previewReplies = this.previewPost ? this.previewPost.replies : 0;
    const estimated = Math.max(this.loadedComments.length, (totalP - 1) * NodeSeekSite.COMMENTS_PER_PAGE);
    return Math.max(previewReplies, estimated);
  }

  private collectMentionCandidates(): string[] {
    const out: string[] = [];
    const pushUnique = (name: string): void => {
      const t = name.trim();
      if (t.length > 0 && out.indexOf(t) < 0) {
        out.push(t);
      }
    };
    if (this.liveDetail) {
      if (this.liveDetail.body) {
        pushUnique(this.liveDetail.body.authorName);
      }
      for (let i = 0; i < this.loadedComments.length && out.length < 24; i++) {
        pushUnique(this.loadedComments[i].authorName);
      }
    } else if (this.previewPost) {
      pushUnique(this.previewPost.author);
      for (let i = 0; i < this.previewPost.comments.length && out.length < 24; i++) {
        pushUnique(this.previewPost.comments[i].author);
      }
    }
    return out;
  }

  private openReplySheet(floor: number = 0, author: string = '', editId: number = 0, editBody: string = ''): void {
    this.replyToFloor = floor;
    this.replyToAuthor = author;
    this.editCommentId = editId;
    this.editInitialBody = editBody;
    this.showReplySheet = true;
  }

  private resolvedBadge(): TradeBadgeInfo {
    const sample: PostItem = this.previewPost ?? {
      id: String(this.postId),
      postId: this.postId,
      title: this.liveDetail?.title || this.initialTitle || '',
      category: this.liveDetail?.body?.categoryTitle || '帖子',
      categorySlug: '',
      author: this.liveDetail?.body?.authorName || '',
      authorUid: 0,
      avatarUrl: '',
      avatarColor: '#006874',
      level: 0,
      timeAgo: '',
      replies: 0,
      views: 0,
      summary: '',
      content: '',
      codeSnippet: '',
      isPinned: false,
      isAwarded: false,
      isLocked: false,
      lockLevel: 0,
      isRead: false,
      newReplyCount: 0,
      isLive: true,
      comments: []
    };
    return ModelsHelper.resolveTradeBadge(sample, this.tokens);
  }

  private visibleLiveComments(): PostContent[] {
    if (!this.liveDetail) {
      return [];
    }
    if (!this.onlyAuthor) {
      return this.loadedComments;
    }
    const out: PostContent[] = [];
    for (let i = 0; i < this.loadedComments.length; i++) {
      if (this.loadedComments[i].isOriginalPoster) {
        out.push(this.loadedComments[i]);
      }
    }
    return out;
  }

  private visiblePreviewComments(): CommentItem[] {
    if (!this.previewPost) {
      return [];
    }
    if (!this.onlyAuthor) {
      return this.previewPost.comments;
    }
    const out: CommentItem[] = [];
    for (let i = 0; i < this.previewPost.comments.length; i++) {
      if (this.previewPost.comments[i].author === this.previewPost.author) {
        out.push(this.previewPost.comments[i]);
      }
    }
    return out;
  }

  private handleLinkClick(url: string): void {
    const internal = NodeSeekSite.parseInternalRoute(url);
    if (internal) {
      if (internal.kind === 'post' && this.onOpenPost) {
        this.onOpenPost(internal.postId, internal.page, 0);
        return;
      }
      if (internal.kind === 'space' && this.onOpenUser) {
        this.onOpenUser(internal.uid, '');
        return;
      }
    }
    const unwrapped = NodeSeekSite.unwrapJumpUrl(url);
    if (NodeSeekSite.isTrustedWebViewUrl(unwrapped) && this.onOpenWebAuth) {
      this.onOpenWebAuth('manage', unwrapped, 'NodeSeek 网页');
    } else if (this.onOpenExternalUrl) {
      this.onOpenExternalUrl(unwrapped);
    }
  }

  private openImageGallery(clickedUrl: string): void {
    const all: string[] = [];
    if (this.liveDetail) {
      if (this.liveDetail.body) {
        const bUrls = extractAllImageUrls(this.liveDetail.body.nodes);
        for (let i = 0; i < bUrls.length; i++) {
          if (all.indexOf(bUrls[i]) < 0) {
            all.push(bUrls[i]);
          }
        }
      }
      for (let c = 0; c < this.loadedComments.length; c++) {
        const cUrls = extractAllImageUrls(this.loadedComments[c].nodes);
        for (let i = 0; i < cUrls.length; i++) {
          if (all.indexOf(cUrls[i]) < 0) {
            all.push(cUrls[i]);
          }
        }
      }
    }
    if (all.indexOf(clickedUrl) < 0) {
      all.unshift(clickedUrl);
    }
    this.viewerUrls = all;
    this.viewerIndex = Math.max(0, all.indexOf(clickedUrl));
    this.showImageViewer = true;
  }

  private async handleSubmitReply(text: string, editCid: number): Promise<void> {
    if (text.trim().length === 0) {
      return;
    }

    if (this.liveDetail) {
      try {
        if (editCid > 0) {
          await this.repo.editComment(this.postId, editCid, text);
          this.showReplySheet = false;
          this.editCommentId = 0;
          this.editInitialBody = '';
          try {
            promptAction.showToast({ message: '评论已修改' });
          } catch (_e) {
            // ignore
          }
          await this.refreshSingleCommentInPlace(editCid);
          return;
        }

        const newFloor = await this.repo.publishComment(this.postId, text);
        this.showReplySheet = false;
        this.replyToFloor = 0;
        this.replyToAuthor = '';
        this.hasSavedDraft = false;
        try {
          promptAction.showToast({ message: newFloor > 0 ? `已发布至 #${newFloor} 楼` : '评论发表成功' });
        } catch (_e) {
          // ignore
        }

        const targetPage = newFloor > 0 ? NodeSeekSite.pageOfFloor(newFloor) : this.liveDetail.totalPages;
        if (this.autoLoadNextPage && targetPage >= this.loadedStartPage && targetPage <= this.loadedEndPage + 1) {
          await this.mergePageInPlace(targetPage, newFloor);
        } else {
          await this.loadLivePage(targetPage, newFloor > 0 ? newFloor : 0, false);
        }
      } catch (e) {
        try {
          promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
        } catch (_e) {
          // ignore
        }
      }
      return;
    }

    if (this.previewPost) {
      const nextComment: CommentItem = {
        id: `c_${Date.now()}`,
        commentId: Date.now(),
        floor: this.previewPost.comments.length + 2,
        author: 'nodyssey_dev',
        authorUid: 88423,
        avatarUrl: '',
        level: 1,
        timeAgo: '刚刚',
        content: text,
        drumsticks: 0,
        liked: false,
        upvotes: 0,
        upvoted: false,
        quoteAuthor: '',
        quoteText: '',
        isOp: false
      };
      this.previewPost = {
        id: this.previewPost.id,
        postId: this.previewPost.postId,
        title: this.previewPost.title,
        category: this.previewPost.category,
        categorySlug: this.previewPost.categorySlug,
        author: this.previewPost.author,
        authorUid: this.previewPost.authorUid,
        avatarUrl: this.previewPost.avatarUrl,
        avatarColor: this.previewPost.avatarColor,
        level: this.previewPost.level,
        timeAgo: this.previewPost.timeAgo,
        replies: this.previewPost.replies + 1,
        views: this.previewPost.views,
        summary: this.previewPost.summary,
        content: this.previewPost.content,
        codeSnippet: this.previewPost.codeSnippet,
        isPinned: this.previewPost.isPinned,
        isAwarded: this.previewPost.isAwarded,
        isLocked: this.previewPost.isLocked,
        lockLevel: this.previewPost.lockLevel,
        isRead: this.previewPost.isRead,
        newReplyCount: this.previewPost.newReplyCount,
        isLive: this.previewPost.isLive,
        comments: [...this.previewPost.comments, nextComment]
      };
      this.showReplySheet = false;
      this.replyToFloor = 0;
      this.replyToAuthor = '';
      try {
        promptAction.showToast({ message: '评论发表成功' });
      } catch (_e) {
        // ignore
      }
    }
  }

  private async mergePageInPlace(page: number, scrollFloor: number): Promise<void> {
    if (!this.liveDetail) {
      return;
    }
    try {
      const data = await this.repo.fetchPostDetail(this.postId, page);
      const byId = new Map<number, PostContent>();
      for (let i = 0; i < data.comments.length; i++) {
        if (data.comments[i].commentId > 0) {
          byId.set(data.comments[i].commentId, data.comments[i]);
        }
      }
      const updated: PostContent[] = [];
      const seenIds = new Set<number>();
      for (let i = 0; i < this.loadedComments.length; i++) {
        const cur = this.loadedComments[i];
        const repl = cur.commentId > 0 ? byId.get(cur.commentId) : undefined;
        const item = repl ?? cur;
        updated.push(item);
        if (item.commentId > 0) {
          seenIds.add(item.commentId);
        }
      }
      for (let i = 0; i < data.comments.length; i++) {
        const item = data.comments[i];
        if (item.commentId <= 0 || !seenIds.has(item.commentId)) {
          updated.push(item);
        }
      }
      this.loadedComments = updated;
      if (data.page > this.loadedEndPage) {
        this.loadedEndPage = data.page;
      }
      const nextTotal = Math.max(this.liveDetail.totalPages, data.totalPages);
      this.liveDetail = {
        postId: this.liveDetail.postId,
        title: this.liveDetail.title,
        rank: this.liveDetail.rank,
        body: data.page === 1 && data.body ? data.body : this.liveDetail.body,
        comments: updated,
        page: this.loadedEndPage,
        totalPages: nextTotal,
        hasNextPage: this.loadedEndPage < nextTotal,
        collected: this.liveDetail.collected,
        collectionCount: this.liveDetail.collectionCount,
        isAwarded: this.liveDetail.isAwarded
      };
      if (scrollFloor > 0 && this.drawerRootFloor === 0) {
        this.scrollToLiveFloor(scrollFloor);
      }
    } catch (_e) {
      await this.loadLivePage(page, scrollFloor, false);
    }
  }

  private async refreshSingleCommentInPlace(commentId: number): Promise<void> {
    if (!this.liveDetail) {
      return;
    }
    let targetPage = this.visiblePage;
    if (this.liveDetail.body && this.liveDetail.body.commentId === commentId) {
      targetPage = 1;
    } else {
      for (let i = 0; i < this.loadedComments.length; i++) {
        if (this.loadedComments[i].commentId === commentId && this.loadedComments[i].floorNumber > 0) {
          targetPage = NodeSeekSite.pageOfFloor(this.loadedComments[i].floorNumber);
          break;
        }
      }
    }
    await this.mergePageInPlace(targetPage, 0);
  }

  private async executeReaction(commentId: number, action: 'upvote' | 'like' | 'dislike'): Promise<void> {
    try {
      const res = await this.repo.reactToComment(this.postId, commentId, action);
      try {
        promptAction.showToast({ message: res.message || (action === 'like' ? '已投喂 1 个鸡腿 🍗' : '操作成功') });
      } catch (_e) {
        // ignore
      }
      await this.refreshSingleCommentInPlace(commentId);
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    }
  }

  private async toggleCollect(): Promise<void> {
    if (!this.liveDetail || this.liveDetail.collected === null) {
      return;
    }
    try {
      const res = await this.repo.toggleCollection(this.postId, !this.liveDetail.collected);
      this.liveDetail = {
        postId: this.liveDetail.postId,
        title: this.liveDetail.title,
        rank: this.liveDetail.rank,
        body: this.liveDetail.body,
        comments: this.loadedComments,
        page: this.liveDetail.page,
        totalPages: this.liveDetail.totalPages,
        hasNextPage: this.liveDetail.hasNextPage,
        collected: res.collected,
        collectionCount: res.postCollectionCount,
        isAwarded: this.liveDetail.isAwarded
      };
      try {
        promptAction.showToast({ message: res.collected ? '已加入收藏' : '已取消收藏' });
      } catch (_e) {
        // ignore
      }
    } catch (e) {
      try {
        promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
      } catch (_e) {
        // ignore
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // 1. Frosted-glass top header
        Row({ space: 8 }) {
          if (!this.hideBackButton && this.onBack) {
            Stack() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(18)
                .fontColor([this.tokens.iconColor])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.tokens.bgCard)
            .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            .shadow({ radius: this.tokens.isInkPaper ? 0 : 8, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
            .onClick(() => {
              if (this.onBack) {
                this.onBack();
              }
            })
          }

          Text(this.resolvedBadge().label)
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.resolvedBadge().color)
            .backgroundColor(this.resolvedBadge().bg)
            .borderRadius(14)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })

          Blank()

          if (this.liveDetail && this.liveDetail.collected !== null) {
            Stack() {
              SymbolGlyph(this.liveDetail.collected ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                .fontSize(16)
                .fontColor([this.liveDetail.collected ? '#F59E0B' : this.tokens.iconColor])
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.tokens.bgCard)
            .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            .onClick(() => {
              void this.toggleCollect();
            })
          }

          Text(this.onlyAuthor ? '已看楼主' : '只看楼主')
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.onlyAuthor ? this.tokens.brandOnSolid : this.tokens.textSecondary)
            .backgroundColor(this.onlyAuthor ? this.tokens.brandPrimary : this.tokens.bgCard)
            .borderRadius(16)
            .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .shadow({ radius: this.tokens.isInkPaper ? 0 : 8, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
            .onClick(() => {
              this.onlyAuthor = !this.onlyAuthor;
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: this.safeAreaTop + 8, bottom: 10 })
        .backgroundColor(this.tokens.glassBg)
        .backgroundBlurStyle(BlurStyle.Thin)
        .border({ width: { bottom: 0.6 }, color: this.tokens.borderSubtle })

        // 2. Main scrollable body
        if (this.isLoading && !this.liveDetail && !this.previewPost) {
          Column({ space: 10 }) {
            LoadingProgress().width(36).height(36).color(this.tokens.brandPrimary)
            Text('正在加载帖子内容...').fontSize(13).fontColor(this.tokens.textSecondary)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.errorMessage.length > 0 && !this.liveDetail && (!this.previewPost || this.previewPost.content.length === 0)) {
          Column({ space: 12 }) {
            Text(this.errorMessage)
              .fontSize(14)
              .fontColor(this.tokens.textPrimary)
              .textAlign(TextAlign.Center)
            Row({ space: 10 }) {
              if (this.errorKind === 'cloudflare' || this.errorKind === 'login_required') {
                Button(this.errorKind === 'cloudflare' ? '前往安全验证' : '前往登录')
                  .height(36)
                  .fontSize(13)
                  .fontColor(this.tokens.brandOnSolid)
                  .backgroundColor(this.tokens.brandPrimary)
                  .borderRadius(18)
                  .onClick(() => {
                    if (this.onOpenWebAuth) {
                      this.onOpenWebAuth(
                        this.errorKind === 'cloudflare' ? 'challenge' : 'sign_in',
                        this.errorKind === 'cloudflare'
                          ? (this.challengeUrl || `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(this.postId, this.currentPage)}`)
                          : `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`,
                        this.errorKind === 'cloudflare' ? 'Cloudflare 安全验证' : '登录 NodeSeek'
                      );
                    }
                  })
              }
              Button('重试')
                .height(36)
                .fontSize(13)
                .fontColor(this.tokens.textPrimary)
                .backgroundColor(this.tokens.bgCard)
                .borderRadius(18)
                .onClick(() => {
                  void this.loadLivePage(this.currentPage, 0, false);
                })
            }
          }
          .width('100%')
          .padding(32)
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Refresh({ refreshing: $$this.isRefreshing }) {
            List({ space: 10, scroller: this.scroller }) {
              // OP Main Card (Live OR Preview)
              if (this.liveDetail && this.liveDetail.body) {
                ListItem() {
                  this.renderLiveOpCard(this.liveDetail.body)
                }
              } else if (this.previewPost) {
                ListItem() {
                  this.renderPreviewOpCard(this.previewPost)
                }
              }

              // Comments header: hidden during initial skeleton load (no fake `评论 · 0`!)
              if (this.liveDetail || (!this.isLoading && this.previewPost && !this.previewPost.isLive)) {
                ListItem() {
                  Column({ space: 8 }) {
                    Row({ space: 6 }) {
                      Text(`评论 · ${this.displayCommentCount()}`)
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.tokens.textPrimary)

                      Blank()

                      if (this.liveDetail) {
                        Row({ space: 3 }) {
                          Text(`楼中楼·${this.modeLabel(this.replyMode)}`)
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.replyMode !== 'off' ? this.tokens.brandPrimary : this.tokens.textSecondary)
                          Text(this.showModePicker ? '▴' : '▾')
                            .fontSize(10.5)
                            .fontColor(this.replyMode !== 'off' ? this.tokens.brandPrimary : this.tokens.textMuted)
                        }
                        .padding({ left: 9, right: 8, top: 4, bottom: 4 })
                        .borderRadius(10)
                        .backgroundColor(this.replyMode !== 'off' ? this.tokens.brandSoft : this.tokens.bgCard)
                        .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                        .onClick(() => {
                          this.showModePicker = !this.showModePicker;
                        })

                        Text(this.autoLoadNextPage ? '自动续页' : '手动翻页')
                          .fontSize(11.5)
                          .fontWeight(this.autoLoadNextPage ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.autoLoadNextPage ? this.tokens.brandPrimary : this.tokens.textMuted)
                          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                          .borderRadius(10)
                          .backgroundColor(this.autoLoadNextPage ? this.tokens.brandSoft : Color.Transparent)
                          .onClick(() => {
                            this.autoLoadNextPage = !this.autoLoadNextPage;
                            try {
                              promptAction.showToast({
                                message: this.autoLoadNextPage ? '已开启评论自动续页' : '已切换为手动翻页'
                              });
                            } catch (_e) {
                              // ignore
                            }
                          })
                      }
                    }
                    .width('100%')

                    if (this.showModePicker) {
                      Row({ space: 6 }) {
                        this.nestedModeChip('关闭', 'off')
                        this.nestedModeChip('归组', 'grouped')
                        this.nestedModeChip('树状', 'tree')
                        this.nestedModeChip('内嵌', 'inline')
                      }
                      .width('100%')
                      .padding(4)
                      .backgroundColor(this.tokens.bgCard)
                      .borderRadius(12)
                      .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                    }
                  }
                  .width('100%')
                  .padding({ left: 4, right: 4, top: 4, bottom: 2 })
                }
              }

              // Prepend previous page chip when jumped to page > 1
              if (this.liveDetail && this.loadedStartPage > 1 && this.autoLoadNextPage) {
                ListItem() {
                  Row({ space: 6 }) {
                    if (this.isLoadingPrevPage) {
                      LoadingProgress().width(16).height(16).color(this.tokens.brandPrimary)
                      Text(`正在加载第 ${this.loadedStartPage - 1} 页...`)
                        .fontSize(12)
                        .fontColor(this.tokens.textSecondary)
                    } else {
                      Text(`加载上一页 (第 ${this.loadedStartPage - 1} 页)`)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.tokens.brandPrimary)
                    }
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 8, bottom: 8 })
                  .backgroundColor(this.tokens.bgCard)
                  .borderRadius(14)
                  .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                  .onClick(() => {
                    void this.loadPrevPagePrepend();
                  })
                }
              }

              // Live comments across 4 modes (direct @State arrays for reliable ArkUI ForEach diffing)
              if (this.liveDetail) {
                if (this.displayFlatComments.length === 0) {
                  ListItem() {
                    this.emptyCommentsCard()
                  }
                } else if (this.replyMode === 'tree') {
                  ForEach(this.displayTreeRows, (row: TreeCommentRow, idx: number) => {
                    ListItem() {
                      this.renderTreeCommentRow(row)
                    }
                  }, (row: TreeCommentRow, idx: number) =>
                    `tr_${row.comment.commentId}_${idx}_${row.depth}_${row.isCollapsed}_${row.hiddenCount}_${row.comment.reactions?.likeCount ?? 0}_${this.hideSignatures}`
                  )
                } else if (this.replyMode === 'grouped') {
                  ForEach(this.displayGroupedRoots, (cmt: PostContent, idx: number) => {
                    ListItem() {
                      this.renderLiveCommentCard(cmt, true)
                    }
                  }, (cmt: PostContent, idx: number) =>
                    `gr_${cmt.commentId}_${idx}_${this.loadedComments.length}_${cmt.reactions?.likeCount ?? 0}_${this.hideSignatures}`
                  )
                } else {
                  ForEach(this.displayFlatComments, (cmt: PostContent, idx: number) => {
                    ListItem() {
                      this.renderLiveCommentCard(cmt, this.replyMode === 'inline')
                    }
                  }, (cmt: PostContent, idx: number) =>
                    `lc_${cmt.commentId}_${idx}_${this.replyMode}_${this.loadedComments.length}_${cmt.reactions?.likeCount ?? 0}_${this.hideSignatures}`
                  )
                }
              } else if (this.isLoading) {
                // Smooth skeleton comment placeholders while live thread is loading
                if (!this.previewPost || this.previewPost.replies > 0) {
                  ListItem() {
                    this.renderSkeletonCommentCard()
                  }
                  if (!this.previewPost || this.previewPost.replies > 1) {
                    ListItem() {
                      this.renderSkeletonCommentCard()
                    }
                  }
                }
              } else if (this.errorMessage.length > 0) {
                ListItem() {
                  Column({ space: 10 }) {
                    Text(this.errorMessage)
                      .fontSize(13)
                      .fontColor(this.tokens.textSecondary)
                      .textAlign(TextAlign.Center)
                    Row({ space: 10 }) {
                      if (this.errorKind === 'cloudflare' || this.errorKind === 'login_required') {
                        Button(this.errorKind === 'cloudflare' ? '前往安全验证' : '前往登录')
                          .height(34)
                          .fontSize(12.5)
                          .fontColor(this.tokens.brandOnSolid)
                          .backgroundColor(this.tokens.brandPrimary)
                          .borderRadius(17)
                          .onClick(() => {
                            if (this.onOpenWebAuth) {
                              this.onOpenWebAuth(
                                this.errorKind === 'cloudflare' ? 'challenge' : 'sign_in',
                                this.errorKind === 'cloudflare'
                                  ? (this.challengeUrl || `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(this.postId, this.currentPage)}`)
                                  : `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`,
                                this.errorKind === 'cloudflare' ? 'Cloudflare 安全验证' : '登录 NodeSeek'
                              );
                            }
                          })
                      }
                      Button('重试')
                        .height(34)
                        .fontSize(12.5)
                        .fontColor(this.tokens.textPrimary)
                        .backgroundColor(this.tokens.bgElevated)
                        .borderRadius(17)
                        .onClick(() => {
                          void this.loadLivePage(this.currentPage, 0, false);
                        })
                    }
                  }
                  .width('100%')
                  .padding(24)
                  .backgroundColor(this.tokens.bgCard)
                  .borderRadius(ThemeManager.CARD_RADIUS)
                  .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
                  .alignItems(HorizontalAlign.Center)
                }
              } else if (this.previewPost && !this.previewPost.isLive) {
                if (this.visiblePreviewComments().length === 0) {
                  ListItem() {
                    this.emptyCommentsCard()
                  }
                } else {
                  ForEach(this.visiblePreviewComments(), (c: CommentItem) => {
                    ListItem() {
                      this.renderPreviewCommentCard(c)
                    }
                  }, (c: CommentItem) => `pc_${c.id}_${c.drumsticks}`)
                }
              }

              // Bottom auto-paging footer OR manual pagination bar
              if (this.liveDetail && this.liveDetail.totalPages > 1) {
                if (this.autoLoadNextPage) {
                  ListItem() {
                    this.renderAutoPageFooter()
                  }
                } else {
                  ListItem() {
                    Row({ space: 10 }) {
                      Button('上一页')
                        .layoutWeight(1)
                        .height(36)
                        .fontSize(12.5)
                        .fontColor(this.currentPage > 1 ? this.tokens.textPrimary : this.tokens.textMuted)
                        .backgroundColor(this.tokens.bgCard)
                        .borderRadius(14)
                        .enabled(this.currentPage > 1)
                        .onClick(() => {
                          if (this.currentPage > 1) {
                            void this.loadLivePage(this.currentPage - 1, 0, false);
                          }
                        })

                      Text(`${this.currentPage} / ${this.liveDetail.totalPages}`)
                        .fontSize(12.5)
                        .fontFamily(ThemeManager.MONO_FONT)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.tokens.brandPrimary)
                        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                        .backgroundColor(this.tokens.brandSoft)
                        .borderRadius(14)
                        .onClick(() => {
                          this.showPageJump = true;
                        })

                      Button('下一页')
                        .layoutWeight(1)
                        .height(36)
                        .fontSize(12.5)
                        .fontColor(this.currentPage < this.liveDetail.totalPages ? this.tokens.brandOnSolid : this.tokens.textMuted)
                        .backgroundColor(this.currentPage < this.liveDetail.totalPages ? this.tokens.brandPrimary : this.tokens.bgCard)
                        .borderRadius(14)
                        .enabled(this.currentPage < this.liveDetail.totalPages)
                        .onClick(() => {
                          if (this.liveDetail && this.currentPage < this.liveDetail.totalPages) {
                            void this.loadLivePage(this.currentPage + 1, 0, false);
                          }
                        })
                    }
                    .width('100%')
                    .padding({ top: 4, bottom: 4 })
                  }
                }
              }

              ListItem() {
                Column().height(112)
              }
            }
            .width('100%')
            .height('100%')
            .padding({ left: 14, right: 14, top: 12 })
            .scrollBar(BarState.Off)
            .onScrollIndex((start: number, _end: number) => {
              this.handleScrollIndex(start);
            })
            .onReachEnd(() => {
              if (this.autoLoadNextPage && this.liveDetail && this.loadedEndPage < this.liveDetail.totalPages) {
                void this.loadNextPageAppend();
              }
            })
          }
          .onRefreshing(() => {
            if (!this.previewPost || this.previewPost.isLive) {
              void this.loadLivePage(this.loadedStartPage, 0, true);
            } else {
              this.isRefreshing = false;
            }
          })
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.tokens.bgPage)

      // 3a. Bottom-left floating `↩ 返回原位` capsule after jumping from a quote trace
      if (this.returnOriginFloor >= 0 && !this.showReplySheet && !this.showImageViewer && !this.showFullCode && this.drawerRootFloor === 0 && this.traceTargetFloor < 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.undo'))
            .fontSize(14)
            .fontColor([this.tokens.brandOnSolid])
          Text(this.returnOriginFloor === 0 ? '返回主楼' : `返回原位 #${this.returnOriginFloor}`)
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandOnSolid)
          Text('×')
            .fontSize(14)
            .fontColor(this.tokens.brandOnSolid)
            .padding({ left: 4 })
            .onClick(() => {
              this.returnOriginFloor = -1;
            })
        }
        .padding({ left: 13, right: 12, top: 9, bottom: 9 })
        .backgroundColor(this.tokens.brandPrimary)
        .borderRadius(20)
        .shadow({ radius: 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })
        .position({ left: 16, bottom: Math.max(20, this.safeAreaBottom + 16) })
        .onClick(() => {
          const orig = this.returnOriginFloor;
          this.returnOriginFloor = -1;
          if (orig === 0) {
            this.scroller.scrollEdge(Edge.Top);
          } else {
            this.jumpToFloorOrPage(orig);
          }
        })
      }

      // 3b. Collapsed state: Right-side floating page/scroll stack + `[↩ 回复]` FAB (hidden while skeleton loading)
      if (!(this.isLoading && !this.liveDetail) && !this.showReplySheet && !this.showImageViewer && !this.showFullCode && !this.showPageJump && this.drawerRootFloor === 0 && this.traceTargetFloor < 0) {
        Column({ space: 12 }) {
          Column() {
            if (this.liveDetail && this.liveDetail.totalPages > 1) {
              Column({ space: 0 }) {
                Text(`${this.visiblePage}`)
                  .fontSize(12.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.textPrimary)
                Text(`/${this.totalPages()}`)
                  .fontSize(10)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textMuted)
              }
              .width(40)
              .height(44)
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                this.showPageJump = true;
              })

              Divider().color(this.tokens.borderSubtle).strokeWidth(0.6).width(24)
            }

            Stack() {
              SymbolGlyph($r('sys.symbol.chevron_up'))
                .fontSize(16)
                .fontColor([this.tokens.textSecondary])
            }
            .width(40)
            .height(36)
            .onClick(() => {
              this.scroller.scrollEdge(Edge.Top);
            })

            Divider().color(this.tokens.borderSubtle).strokeWidth(0.6).width(24)

            Stack() {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(16)
                .fontColor([this.tokens.textSecondary])
            }
            .width(40)
            .height(36)
            .onClick(() => {
              this.scroller.scrollEdge(Edge.Bottom);
            })
          }
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(16)
          .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
          .shadow({ radius: this.tokens.isInkPaper ? 0 : 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })

          Row({ space: 7 }) {
            SymbolGlyph($r('sys.symbol.undo'))
              .fontSize(17)
              .fontColor([this.tokens.pastelCyanText])
            Text(this.hasSavedDraft ? '回复 · 草稿' : '回复')
              .fontSize(14.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.pastelCyanText)
          }
          .padding({ left: 16, right: 18, top: 13, bottom: 13 })
          .backgroundColor(this.tokens.pastelCyanBg)
          .borderRadius(18)
          .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
          .shadow({ radius: this.tokens.isInkPaper ? 0 : 18, color: this.tokens.shadowColor, offsetX: 0, offsetY: 6 })
          .onClick(() => {
            this.openReplySheet(0, '', 0, '');
          })
        }
        .alignItems(HorizontalAlign.End)
        .position({ right: 16, bottom: Math.max(18, this.safeAreaBottom + 14) })
      }

      // 4. Nested Conversation Drawer (楼中楼完整对话抽屉)
      if (this.drawerRootFloor > 0) {
        this.renderConversationDrawer()
      }

      // 5. Quote Origin Trace Popup (原位溯源浮卡)
      if (this.traceTargetFloor >= 0) {
        this.renderQuoteTraceOverlay()
      }

      // 6. Expanded Reply Composer Sheet overlay
      if (this.showReplySheet) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showReplySheet = false;
              void this.refreshDraftFlag();
            })

          ReplyComposerSheet({
            postId: this.postId,
            editCommentId: this.editCommentId,
            replyToFloor: this.replyToFloor,
            replyToAuthor: this.replyToAuthor,
            initialBody: this.editInitialBody,
            mentionCandidates: this.collectMentionCandidates(),
            tokens: this.tokens,
            legacyPalette: this.legacyPalette,
            fontScale: this.fontScale,
            onSubmit: async (body: string, editCid: number) => {
              await this.handleSubmitReply(body, editCid);
            },
            onClose: () => {
              this.showReplySheet = false;
              void this.refreshDraftFlag();
            },
            onOpenImageHost: this.onOpenImageHost
          })
        }
        .width('100%')
        .height('100%')
      }

      // Fullscreen terminal code overlay
      if (this.showFullCode) {
        FullscreenCodeModal({
          code: this.fullCodeText,
          title: this.fullCodeTitle,
          tokens: this.tokens,
          onClose: () => {
            this.showFullCode = false;
          }
        })
      }

      // Page jump sheet
      if (this.showPageJump && this.liveDetail) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.showPageJump = false;
            })
          PageJumpSheet({
            currentPage: this.visiblePage,
            totalPages: this.liveDetail.totalPages,
            lastRead: this.lastReadPos,
            palette: this.legacyPalette,
            onJumpPage: (p: number) => {
              this.showPageJump = false;
              void this.loadLivePage(p, 0, false);
            },
            onJumpFloor: (f: number) => {
              this.showPageJump = false;
              this.jumpToFloorOrPage(f);
            },
            onClose: () => {
              this.showPageJump = false;
            }
          })
        }
        .width('100%')
        .height('100%')
      }

      // Spend confirmation dialog
      if (this.confirmReactionAction.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#77000000')
            .onClick(() => {
              this.confirmReactionAction = '';
            })
          Column({ space: 14 }) {
            Text(this.confirmReactionAction === 'like' ? '确认投喂鸡腿？' : '确认投反对票？')
              .fontSize(16.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
            Text(
              this.confirmReactionAction === 'like'
                ? '投喂 1 个鸡腿给该楼层作者（不可撤销，每日免费额度内免扣）。'
                : '反对将消耗 2 个鸡腿且不可撤销。'
            )
              .fontSize(13.5)
              .fontColor(this.tokens.textSecondary)
              .lineHeight(20)
            Row({ space: 10 }) {
              Button('取消')
                .layoutWeight(1)
                .height(38)
                .fontColor(this.tokens.textPrimary)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(19)
                .onClick(() => {
                  this.confirmReactionAction = '';
                })
              Button('确认')
                .layoutWeight(1)
                .height(38)
                .fontColor(this.tokens.brandOnSolid)
                .backgroundColor(this.tokens.brandPrimary)
                .borderRadius(19)
                .onClick(() => {
                  const cid = this.confirmReactionCommentId;
                  const act = this.confirmReactionAction as 'like' | 'dislike';
                  this.confirmReactionAction = '';
                  void this.executeReaction(cid, act);
                })
            }
            .width('100%')
          }
          .width('82%')
          .constraintSize({ maxWidth: 340 })
          .padding(20)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(22)
        }
        .width('100%')
        .height('100%')
      }

      // Fullscreen image viewer
      if (this.showImageViewer) {
        ImageViewerModal({
          urls: this.viewerUrls,
          initialIndex: this.viewerIndex,
          onClose: () => {
            this.showImageViewer = false;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  nestedModeChip(label: string, mode: NestedReplyMode) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.replyMode === mode ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.replyMode === mode ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.replyMode === mode ? this.tokens.brandPrimary : Color.Transparent)
      .borderRadius(9)
      .height(30)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        void this.setNestedMode(mode);
      })
  }

  @Builder
  renderTreeCommentRow(row: TreeCommentRow) {
    Column() {
      Column() {
        Column({ space: 7 }) {
        // Parent reply context strip + cross-page badge + branch collapse toggle
        if (row.parentFloor > 0 || row.hasChildren) {
          Row({ space: 6 }) {
            if (row.parentFloor > 0) {
              Text(`↳ 回复 #${row.parentFloor}${row.parentAuthor.length > 0 ? ' @' + row.parentAuthor : ''}`)
                .fontSize(10.5)
                .fontColor(this.tokens.brandPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .onClick(() => {
                  void this.openQuoteTrace(row.parentFloor, row.comment.floorNumber);
                })
            }
            if (row.isCrossPage) {
              Text(`第${row.pageNumber}页`)
                .fontSize(9.5)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.pastelCyanText)
                .backgroundColor(this.tokens.pastelCyanBg)
                .borderRadius(5)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            }
            Blank()
            if (row.hasChildren) {
              Text(row.isCollapsed ? `⊕ 展开 ${row.hiddenCount} 条` : '⊖ 收起分支')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.brandSoft)
                .borderRadius(8)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .onClick(() => this.toggleBranchCollapse(row.comment.floorNumber))
            }
          }
          .width('100%')
        }

        // Main comment content
        this.renderCommentInner(row.comment)

        // Multi-target quick preview chips (`同时回复 #N / 主楼`)
        if (row.otherTargets.length > 0) {
          Row({ space: 6 }) {
            Text('同时回复:')
              .fontSize(10.5)
              .fontColor(this.tokens.textMuted)
            ForEach(row.otherTargets.slice(0, 3), (tf: number) => {
              Text(tf === 0 ? '主楼' : `#${tf}`)
                .fontSize(10.5)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.brandSoft)
                .borderRadius(8)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .onClick(() => {
                  void this.openQuoteTrace(tf, row.comment.floorNumber);
                })
            }, (tf: number) => `mt_${row.comment.floorNumber}_${tf}`)
          }
          .width('100%')
        }

        // Multi-page tree scan shortcut on root items with children
        if (row.depth === 0 && row.hasChildren && this.liveDetail && this.loadedEndPage < this.liveDetail.totalPages) {
          Row() {
            Text('查看完整对话 · 可扫描其余页 ›')
              .fontSize(11)
              .fontColor(this.tokens.brandPrimary)
          }
          .width('100%')
          .padding({ top: 2 })
          .onClick(() => {
            this.drawerRootFloor = row.comment.floorNumber;
          })
        }
      }
      .width('100%')
      .padding(row.depth > 0 ? 11 : 14)
      .backgroundColor(row.depth > 0 ? this.tokens.quoteBgStep1 : this.tokens.bgCard)
      .borderRadius(row.depth > 0 ? 15 : ThemeManager.CARD_RADIUS)
      .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
      .shadow({ radius: (this.tokens.isInkPaper || row.depth > 0) ? 0 : 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
      }
      .width('100%')
      .padding(row.depth > 0 ? { left: 10 } : { left: 0 })
      .border(row.depth > 0 ? { width: { left: 2.5 }, color: this.tokens.quoteLineColor } : { width: 0 })
    }
    .width('100%')
    .padding(row.depth > 0 ? { left: (row.depth - 1) * 12 + 4 } : { left: 0 })
  }

  @Builder
  renderNestedPreviewPod(rootFloor: number, replies: PostContent[]) {
    Column({ space: 5 }) {
      ForEach(replies.slice(0, 2), (rep: PostContent) => {
        Row({ space: 4 }) {
          Text(`${rep.authorName}:`)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandPrimary)
          Text(NestedReplies.cleanPreviewText(rep, 60))
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }, (rep: PostContent) => `pod_${rep.commentId}_${rep.floorNumber}`)

      Row() {
        Text(`共 ${replies.length} 条楼中楼回复 · 查看对话 ›`)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.tokens.brandPrimary)
        Blank()
        if (this.liveDetail && this.loadedEndPage < this.liveDetail.totalPages) {
          Text('可扫其余页')
            .fontSize(10)
            .fontColor(this.tokens.textMuted)
        }
      }
      .width('100%')
      .padding({ top: 2 })
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(this.tokens.quoteBgStep1)
    .border({ width: { left: 2.5, top: 0.5, right: 0.5, bottom: 0.5 }, color: this.tokens.borderSubtle })
    .borderRadius(12)
    .onClick(() => {
      this.drawerRootFloor = rootFloor;
    })
  }

  @Builder
  renderConversationDrawer() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.drawerRootFloor = 0;
        })

      Column({ space: 10 }) {
        // Drag handle
        Row() {
          Column().width(36).height(4).borderRadius(2).backgroundColor(this.tokens.borderSubtle)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)

        Row() {
          Text(`#${this.drawerRootFloor} 楼对话 (${this.getDrawerReplies(this.drawerRootFloor).length + 1})`)
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
            .layoutWeight(1)

          if (this.liveDetail && this.loadedEndPage < this.liveDetail.totalPages) {
            Button(this.scanningMorePages ? '扫描中...' : '扫描其余页')
              .height(28)
              .fontSize(11)
              .fontColor(this.tokens.brandPrimary)
              .backgroundColor(this.tokens.brandSoft)
              .borderRadius(14)
              .padding({ left: 10, right: 10 })
              .enabled(!this.scanningMorePages)
              .margin({ right: 8 })
              .onClick(() => {
                void this.scanRemainingPagesForConversation();
              })
          }

          Stack() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(17)
              .fontColor([this.tokens.textSecondary])
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.drawerRootFloor = 0;
          })
        }
        .width('100%')

        List({ space: 8 }) {
          if (this.getDrawerRootComment(this.drawerRootFloor) !== null) {
            ListItem() {
              Column() {
                this.renderCommentInner(this.getDrawerRootComment(this.drawerRootFloor)!)
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.tokens.bgElevated)
              .borderRadius(14)
              .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            }
          }

          ForEach(this.displayDrawerReplies, (rep: PostContent) => {
            ListItem() {
              Column() {
                this.renderCommentInner(rep)
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(14)
              .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
            }
          }, (rep: PostContent) => `dr_${rep.commentId}_${rep.floorNumber}`)
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
        .scrollBar(BarState.Off)

        // Quick reply inside drawer
        Button(`回复 #${this.drawerRootFloor} 楼对话`)
          .width('100%')
          .height(40)
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(20)
          .onClick(() => {
            const rootCmt = this.getDrawerRootComment(this.drawerRootFloor);
            const fl = this.drawerRootFloor;
            const author = rootCmt ? rootCmt.authorName : '';
            this.openReplySheet(fl, author, 0, '');
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: Math.max(20, this.safeAreaBottom + 10) })
      .backgroundColor(this.tokens.bgPage)
      .borderRadius({ topLeft: 24, topRight: 24 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  renderQuoteTraceOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => {
          this.traceTargetFloor = -1;
        })

      Column({ space: 12 }) {
        Row() {
          Text(this.traceTargetFloor === 0 ? '溯源 · 主楼' : `溯源 · #${this.traceTargetFloor} 楼`)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
            .layoutWeight(1)
          Stack() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(16)
              .fontColor([this.tokens.textSecondary])
          }
          .width(28)
          .height(28)
          .onClick(() => {
            this.traceTargetFloor = -1;
          })
        }
        .width('100%')

        if (this.traceLoading) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.tokens.brandPrimary)
            Text(`正在定位 #${this.traceTargetFloor} 楼内容...`)
              .fontSize(12.5)
              .fontColor(this.tokens.textSecondary)
          }
          .padding({ top: 18, bottom: 18 })
          .justifyContent(FlexAlign.Center)
          .width('100%')
        } else if (this.traceError.length > 0) {
          Text(this.traceError)
            .fontSize(13)
            .fontColor(this.tokens.badgeCoral)
            .padding({ top: 12, bottom: 12 })
        } else if (this.traceContent !== null) {
          Scroll() {
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                UserAvatarView({
                  imageUrl: this.traceContent.avatarUrl,
                  displayName: this.traceContent.authorName || 'N',
                  avatarSize: 28,
                  cornerRadius: 8,
                  fallbackColor: ModelsHelper.pickAvatarColor(this.traceContent.authorName)
                })
                Column({ space: 1 }) {
                  Text(`@${this.traceContent.authorName}`)
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.textPrimary)
                  Text(ThemeManager.localizeTime(this.traceContent.createdAtText))
                    .fontSize(10.5)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textMuted)
                }
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')

              RichContentView({
                nodes: this.traceContent.nodes,
                palette: this.legacyPalette,
                fontScale: this.fontScale * 0.94,
                onLinkClick: (url: string) => this.handleLinkClick(url),
                onImageClick: (url: string) => this.openImageGallery(url)
              })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: 300 })
          .width('100%')
        }

        Row({ space: 10 }) {
          Button('关闭')
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontColor(this.tokens.textPrimary)
            .backgroundColor(this.tokens.bgElevated)
            .borderRadius(18)
            .onClick(() => {
              this.traceTargetFloor = -1;
            })

          Button(this.traceTargetFloor === 0 ? '跳转主楼' : `跳转至 #${this.traceTargetFloor} 楼`)
            .layoutWeight(1)
            .height(36)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(18)
            .onClick(() => this.jumpFromTraceToFloor())
        }
        .width('100%')
      }
      .width('88%')
      .constraintSize({ maxWidth: 380 })
      .padding(18)
      .backgroundColor(this.tokens.bgCard)
      .borderRadius(22)
      .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
      .shadow({ radius: 24, color: this.tokens.shadowColor, offsetX: 0, offsetY: 8 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  renderAutoPageFooter() {
    Row({ space: 8 }) {
      if (this.isLoadingNextPage) {
        LoadingProgress().width(16).height(16).color(this.tokens.brandPrimary)
        Text(`正在自动续页 · 加载第 ${this.loadedEndPage + 1} / ${this.totalPages()} 页...`)
          .fontSize(12)
          .fontColor(this.tokens.textSecondary)
      } else if (this.autoLoadError.length > 0) {
        Text(`${this.autoLoadError}，点击重试`)
          .fontSize(12)
          .fontColor(this.tokens.badgeCoral)
      } else if (this.loadedEndPage < this.totalPages()) {
        Text(`继续上滑自动加载第 ${this.loadedEndPage + 1} / ${this.totalPages()} 页`)
          .fontSize(12)
          .fontColor(this.tokens.brandPrimary)
      } else {
        Text(`已加载全部 ${this.totalPages()} 页评论`)
          .fontSize(11.5)
          .fontColor(this.tokens.textMuted)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 10, bottom: 10 })
    .onClick(() => {
      if (!this.isLoadingNextPage && this.loadedEndPage < this.totalPages()) {
        void this.loadNextPageAppend();
      }
    })
  }

  @Builder
  renderLiveOpCard(op: PostContent) {
    Column({ space: 12 }) {
      Text(this.liveDetail?.title || this.initialTitle)
        .fontSize(17.5 * this.fontScale)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.tokens.textPrimary)
        .lineHeight(24 * this.fontScale)
        .copyOption(CopyOptions.LocalDevice)
        .width('100%')

      Row({ space: 10 }) {
        UserAvatarView({
          imageUrl: op.avatarUrl,
          displayName: op.authorName || 'N',
          avatarSize: 36,
          cornerRadius: 11,
          fallbackColor: ModelsHelper.pickAvatarColor(op.authorName)
        })

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(`@${op.authorName}`)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
            Text('楼主')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.pastelMistText)
              .backgroundColor(this.tokens.pastelMistBg)
              .borderRadius(5)
              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
          }
          Text(ThemeManager.localizeTime(op.createdAtText || '刚刚'))
            .fontSize(11)
            .fontFamily(ThemeManager.MONO_FONT)
            .fontColor(this.tokens.textMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .onClick(() => {
          if (op.authorUid > 0 && this.onOpenUser) {
            this.onOpenUser(op.authorUid, op.authorName);
          }
        })
      }
      .width('100%')
      .padding({ bottom: 10 })
      .border({ width: { bottom: 0.6 }, color: this.tokens.borderSubtle })

      RichContentView({
        nodes: op.nodes,
        palette: this.legacyPalette,
        fontScale: this.fontScale,
        onLinkClick: (url: string) => this.handleLinkClick(url),
        onImageClick: (url: string) => this.openImageGallery(url),
        onQuoteFloorClick: (fl: string) => {
          const num = NodeSeekSite.parseFloorNumber(fl);
          if (num >= 0) {
            void this.openQuoteTrace(num, 0);
          }
        }
      })

      // Optional OP signature (hidden when `hideSignatures` is ON)
      if (!this.hideSignatures && op.signatureNodes && op.signatureNodes.length > 0) {
        Column({ space: 6 }) {
          Divider().color(this.tokens.borderSubtle).strokeWidth(0.6)
          RichContentView({
            nodes: op.signatureNodes,
            palette: this.legacyPalette,
            fontScale: this.fontScale * 0.85,
            compact: true,
            onLinkClick: (url: string) => this.handleLinkClick(url),
            onImageClick: (url: string) => this.openImageGallery(url)
          })
        }
        .width('100%')
        .opacity(0.82)
      }

      if (op.reactions) {
        Row({ space: 10 }) {
          this.liveReactionChip(`👍 ${op.reactions.upvoteCount}`, op.reactions.upvoted, () => {
            void this.executeReaction(op.commentId, 'upvote');
          })
          this.liveReactionChip(`🍗 投喂 ${op.reactions.likeCount}`, op.reactions.liked, () => {
            this.confirmReactionCommentId = op.commentId;
            this.confirmReactionAction = 'like';
          })
          this.liveReactionChip(`👎 ${op.reactions.dislikeCount}`, op.reactions.disliked, () => {
            this.confirmReactionCommentId = op.commentId;
            this.confirmReactionAction = 'dislike';
          })
        }
        .width('100%')
        .padding({ top: 4 })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .shadow({ radius: this.tokens.isInkPaper ? 0 : 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })
  }

  @Builder
  renderPreviewOpCard(post: PostItem) {
    Column({ space: 12 }) {
      // Category pill inside card (matches Nodyssey skeleton layout)
      Row() {
        Text(this.resolvedBadge().label)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedBadge().color)
          .backgroundColor(this.resolvedBadge().bg)
          .borderRadius(8)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      }
      .width('100%')

      Text(post.title)
        .fontSize(18 * this.fontScale)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.tokens.textPrimary)
        .lineHeight(25 * this.fontScale)
        .width('100%')

      Row({ space: 10 }) {
        UserAvatarView({
          imageUrl: post.avatarUrl,
          displayName: post.author || 'N',
          avatarSize: 36,
          cornerRadius: 11,
          fallbackColor: post.avatarColor
        })

        Column({ space: 5 }) {
          Row({ space: 6 }) {
            Text(post.author)
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
            if (post.level > 0) {
              Text(`Lv.${post.level}`)
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.pastelCyanText)
                .backgroundColor(this.tokens.pastelCyanBg)
                .borderRadius(5)
                .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            }
          }
          if (this.isLoading) {
            Row()
              .width(78)
              .height(10)
              .borderRadius(5)
              .backgroundColor(this.tokens.bgElevated)
              .opacity(this.skeletonPulse ? 0.45 : 0.95)
              .animation({
                duration: 850,
                iterations: -1,
                playMode: PlayMode.Alternate,
                curve: Curve.EaseInOut
              })
          } else {
            Text(`${ThemeManager.localizeTime(post.timeAgo)} · ${post.views} 阅读`)
              .fontSize(11)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textMuted)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ bottom: 6 })

      if (post.content.length > 0) {
        Text(post.content)
          .fontSize(14 * this.fontScale)
          .fontColor(this.tokens.textPrimary)
          .lineHeight(22 * this.fontScale)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      } else if (this.isLoading) {
        // 4 clean breathing skeleton lines matching Nodyssey post loading state
        Column({ space: 12 }) {
          Row()
            .width('100%')
            .height(13)
            .borderRadius(6.5)
            .backgroundColor(this.tokens.bgElevated)
          Row()
            .width('92%')
            .height(13)
            .borderRadius(6.5)
            .backgroundColor(this.tokens.bgElevated)
          Row()
            .width('96%')
            .height(13)
            .borderRadius(6.5)
            .backgroundColor(this.tokens.bgElevated)
          Row()
            .width('64%')
            .height(13)
            .borderRadius(6.5)
            .backgroundColor(this.tokens.bgElevated)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 4, bottom: 6 })
        .opacity(this.skeletonPulse ? 0.42 : 0.95)
        .animation({
          duration: 850,
          iterations: -1,
          playMode: PlayMode.Alternate,
          curve: Curve.EaseInOut
        })
        .onAppear(() => {
          this.skeletonPulse = true;
        })
      }

      if (post.codeSnippet.length > 0) {
        CodeBlockView({
          code: post.codeSnippet,
          title: 'bash / 融合怪输出',
          tokens: this.tokens,
          fontScale: this.fontScale,
          onFullscreen: (c: string, t: string) => {
            this.fullCodeText = c;
            this.fullCodeTitle = `${t} (全屏终端视图)`;
            this.showFullCode = true;
          }
        })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .shadow({ radius: this.tokens.isInkPaper ? 0 : 14, color: this.tokens.shadowColor, offsetX: 0, offsetY: 4 })
  }

  @Builder
  renderSkeletonCommentCard() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Row()
          .width(28)
          .height(28)
          .borderRadius(9)
          .backgroundColor(this.tokens.bgElevated)
        Column({ space: 5 }) {
          Row()
            .width(86)
            .height(11)
            .borderRadius(5)
            .backgroundColor(this.tokens.bgElevated)
          Row()
            .width(52)
            .height(9)
            .borderRadius(4.5)
            .backgroundColor(this.tokens.bgElevated)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Row()
        .width('94%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.tokens.bgElevated)
      Row()
        .width('68%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.tokens.bgElevated)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .opacity(this.skeletonPulse ? 0.42 : 0.92)
    .animation({
      duration: 850,
      iterations: -1,
      playMode: PlayMode.Alternate,
      curve: Curve.EaseInOut
    })
  }

  @Builder
  renderCommentInner(cmt: PostContent) {
    Column({ space: 8 }) {
      Row() {
        Row({ space: 7 }) {
          UserAvatarView({
            imageUrl: cmt.avatarUrl,
            displayName: cmt.authorName || 'N',
            avatarSize: 28,
            cornerRadius: 8,
            fallbackColor: ModelsHelper.pickAvatarColor(cmt.authorName)
          })
          Column({ space: 1 }) {
            Row({ space: 5 }) {
              Text(`@${cmt.authorName}`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(cmt.isOriginalPoster ? this.tokens.brandPrimary : this.tokens.textPrimary)
              if (cmt.isOriginalPoster) {
                Text('楼主')
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.pastelMistText)
                  .backgroundColor(this.tokens.pastelMistBg)
                  .borderRadius(5)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              }
            }
            Text(ThemeManager.localizeTime(cmt.createdAtText))
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (cmt.authorUid > 0 && this.onOpenUser) {
            this.onOpenUser(cmt.authorUid, cmt.authorName);
          }
        })
        Blank()
        Text(cmt.floor || `#${cmt.floorNumber}`)
          .fontSize(11)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontColor(this.tokens.textMuted)
      }
      .width('100%')

      RichContentView({
        nodes: cmt.nodes,
        palette: this.legacyPalette,
        fontScale: this.fontScale * 0.95,
        onLinkClick: (url: string) => this.handleLinkClick(url),
        onImageClick: (url: string) => this.openImageGallery(url),
        onQuoteFloorClick: (fl: string) => {
          const num = NodeSeekSite.parseFloorNumber(fl);
          if (num >= 0) {
            void this.openQuoteTrace(num, cmt.floorNumber);
          }
        }
      })

      // Optional user signature (hidden cleanly when `hideSignatures` is ON)
      if (!this.hideSignatures && cmt.signatureNodes && cmt.signatureNodes.length > 0) {
        Column({ space: 4 }) {
          Divider().color(this.tokens.borderSubtle).strokeWidth(0.5)
          RichContentView({
            nodes: cmt.signatureNodes,
            palette: this.legacyPalette,
            fontScale: this.fontScale * 0.82,
            compact: true,
            onLinkClick: (url: string) => this.handleLinkClick(url),
            onImageClick: (url: string) => this.openImageGallery(url)
          })
        }
        .width('100%')
        .opacity(0.78)
      }

      Row() {
        Row({ space: 10 }) {
          if (cmt.reactions) {
            Text(`👍 ${cmt.reactions.upvoteCount}`)
              .fontSize(11)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(cmt.reactions.upvoted ? this.tokens.brandPrimary : this.tokens.textMuted)
              .onClick(() => {
                void this.executeReaction(cmt.commentId, 'upvote');
              })
            Text(`🍗 ${cmt.reactions.likeCount}`)
              .fontSize(11)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontWeight(FontWeight.Medium)
              .fontColor(cmt.reactions.liked ? this.tokens.brandPrimary : this.tokens.textSecondary)
              .onClick(() => {
                this.confirmReactionCommentId = cmt.commentId;
                this.confirmReactionAction = 'like';
              })
          }
        }
        Blank()
        Row({ space: 12 }) {
          if (cmt.isMine && cmt.commentId > 0) {
            Text('编辑')
              .fontSize(11.5)
              .fontColor(this.tokens.brandPrimary)
              .onClick(() => {
                this.openReplySheet(cmt.floorNumber, cmt.authorName, cmt.commentId, cmt.rawMarkdown);
              })
          }
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.undo'))
              .fontSize(12)
              .fontColor([this.tokens.textSecondary])
            Text('回复')
              .fontSize(11.5)
              .fontColor(this.tokens.textSecondary)
          }
          .onClick(() => {
            this.openReplySheet(cmt.floorNumber, cmt.authorName, 0, '');
          })
        }
      }
      .width('100%')
      .padding({ top: 2 })
    }
    .width('100%')
  }

  @Builder
  renderLiveCommentCard(cmt: PostContent, showNestedPod: boolean) {
    Column({ space: 8 }) {
      this.renderCommentInner(cmt)

      if (showNestedPod && cmt.floorNumber > 0 && this.getDrawerReplies(cmt.floorNumber).length > 0) {
        this.renderNestedPreviewPod(cmt.floorNumber, this.getDrawerReplies(cmt.floorNumber))
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .shadow({ radius: this.tokens.isInkPaper ? 0 : 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
  }

  @Builder
  renderPreviewCommentCard(c: CommentItem) {
    Column({ space: 8 }) {
      Row() {
        Row({ space: 6 }) {
          Text(`@${c.author}`)
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(c.isOp ? this.tokens.brandPrimary : this.tokens.textPrimary)
          if (c.isOp) {
            Text('楼主')
              .fontSize(9.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.pastelMistText)
              .backgroundColor(this.tokens.pastelMistBg)
              .borderRadius(5)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          }
        }
        Blank()
        Text(`#${c.floor}`)
          .fontSize(11)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontColor(this.tokens.textMuted)
      }
      .width('100%')

      if (c.quoteText.length > 0) {
        Row() {
          Column()
            .width(3)
            .height(22)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(2)
            .margin({ right: 8 })
          Text(`@${c.quoteAuthor}：${c.quoteText}`)
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .backgroundColor(this.tokens.bgPage)
        .borderRadius(12)
      }

      Text(c.content)
        .fontSize(13 * this.fontScale)
        .fontColor(this.tokens.textPrimary)
        .lineHeight(20 * this.fontScale)
        .width('100%')

      Row() {
        Text(ThemeManager.localizeTime(c.timeAgo))
          .fontSize(10.5)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontColor(this.tokens.textMuted)
        Blank()
        Row({ space: 14 }) {
          Text(`🍗 ${c.drumsticks}`)
            .fontSize(11.5)
            .fontFamily(ThemeManager.MONO_FONT)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tokens.brandPrimary)
            .onClick(() => {
              c.drumsticks += 1;
              try {
                promptAction.showToast({ message: `已给 #${c.floor} 投喂 1 个鸡腿` });
              } catch (_e) {
                // ignore
              }
            })
          Text('回复')
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
            .onClick(() => {
              this.openReplySheet(c.floor, c.author, 0, '');
            })
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .shadow({ radius: this.tokens.isInkPaper ? 0 : 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
  }

  @Builder
  emptyCommentsCard() {
    Column() {
      Text('暂无评论，来抢个沙发吧')
        .fontSize(12.5)
        .fontColor(this.tokens.textMuted)
    }
    .width('100%')
    .padding(26)
    .backgroundColor(this.tokens.bgCard)
    .borderRadius(ThemeManager.CARD_RADIUS)
    .border({ width: this.tokens.cardBorderWidth, color: this.tokens.borderSubtle })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  liveReactionChip(label: string, active: boolean, onTap: () => void) {
    Text(label)
      .fontSize(11.5)
      .fontFamily(ThemeManager.MONO_FONT)
      .fontColor(active ? this.tokens.brandPrimary : this.tokens.textSecondary)
      .backgroundColor(active ? this.tokens.brandSoft : this.tokens.bgElevated)
      .borderRadius(12)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .onClick(() => onTap())
  }
}
