import {
  Board,
  PostDetail,
  PostListPage,
  PostSummary,
  UserSearchResult,
  VoteItemModel,
  VoteModel
} from '../model/ForumModels';
import { FeedSort, NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { PostListParser } from '../core/PostListParser';
import { PostDetailParser } from '../core/PostDetailParser';
import { HttpTransport } from './HttpTransport';
import { LocalStoreService } from './LocalStoreService';

export interface ReactionResult {
  success: boolean;
  current: number;
  coin: number;
  message: string;
}

export interface CollectionResult {
  collected: boolean;
  postCollectionCount: number;
}

export class ForumRepository {
  private static instance: ForumRepository;
  private readonly http: HttpTransport = HttpTransport.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();
  private boardsLastRefreshedMs: number = 0;

  private constructor() {}

  static getInstance(): ForumRepository {
    if (!ForumRepository.instance) {
      ForumRepository.instance = new ForumRepository();
    }
    return ForumRepository.instance;
  }

  static frontPageBoard(): Board {
    return { slug: '', title: '综合', description: '', adminOnly: false };
  }

  async getBoards(forceRefresh: boolean = false): Promise<Board[]> {
    const cached = await this.store.getCachedBoards();
    const now = Date.now();
    const isFresh = this.boardsLastRefreshedMs > 0 && now - this.boardsLastRefreshedMs < 12 * 3600 * 1000;

    if (!forceRefresh && isFresh && cached.length > 0) {
      return [ForumRepository.frontPageBoard(), ...cached];
    }

    try {
      const body = await this.http.getJson(NodeSeekSite.PATH_CATEGORIES);
      const parsed = JSON.parse(body) as Record<string, Object>;
      const data = parsed['data'];
      if (Boolean(parsed['success']) && Array.isArray(data) && data.length > 0) {
        const remote: Board[] = [];
        for (let i = 0; i < data.length; i++) {
          const item = data[i] as Record<string, Object>;
          const key = String(item['key'] ?? '').trim();
          const title = String(item['cn_text'] ?? key).trim();
          if (key.length > 0) {
            remote.push({
              slug: key,
              title: title,
              description: String(item['description'] ?? '').trim(),
              adminOnly: Boolean(item['adminOnly'])
            });
          }
        }
        if (remote.length > 0) {
          await this.store.replaceBoards(remote);
          this.boardsLastRefreshedMs = now;
          return [ForumRepository.frontPageBoard(), ...remote];
        }
      }
    } catch (_e) {
      // Fallback to cached or static boards
    }

    if (cached.length > 0) {
      return [ForumRepository.frontPageBoard(), ...cached];
    }

    const fallback: Board[] = [];
    for (let i = 0; i < NodeSeekSite.FALLBACK_BOARDS.length; i++) {
      const b = NodeSeekSite.FALLBACK_BOARDS[i];
      fallback.push({ slug: b.slug, title: b.title, description: '', adminOnly: false });
    }
    return [ForumRepository.frontPageBoard(), ...fallback];
  }

  async getCachedFeed(boardSlug: string, sort: FeedSort): Promise<PostSummary[]> {
    const key = `${boardSlug || 'all'}_${sort}`;
    const posts = await this.store.getCachedFeed(key);
    return await this.enrichWithReadMarks(posts);
  }

  async fetchFeedPage(boardSlug: string, page: number, sort: FeedSort): Promise<PostListPage> {
    const path = NodeSeekSite.listPath(boardSlug, page, sort);
    const html = await this.http.getHtml(path, `${NodeSeekSite.BASE_URL}/`, false);
    const parsed = PostListParser.parse(html, page, true, false);
    const enriched = await this.enrichWithReadMarks(parsed.posts);
    const feedKey = `${boardSlug || 'all'}_${sort}`;
    if (page === 1) {
      await this.store.saveCachedFeed(feedKey, enriched, true);
    }
    return {
      posts: enriched,
      page: parsed.page,
      hasNextPage: parsed.hasNextPage,
      totalPages: parsed.totalPages
    };
  }

  async fetchAwardPage(page: number): Promise<PostListPage> {
    const path = NodeSeekSite.awardPath(page);
    const html = await this.http.getHtml(path, `${NodeSeekSite.BASE_URL}/`, false);
    const parsed = PostListParser.parse(html, page, false, false);
    const enriched = await this.enrichWithReadMarks(parsed.posts);
    return {
      posts: enriched,
      page: parsed.page,
      hasNextPage: parsed.hasNextPage,
      totalPages: parsed.totalPages
    };
  }

  async fetchPostDetail(postId: number, page: number = 1): Promise<PostDetail> {
    const path = NodeSeekSite.postPath(postId, page);
    const html = await this.http.getHtml(path, `${NodeSeekSite.BASE_URL}/`, false);
    const detail = PostDetailParser.parse(html, postId, page, true);

    // Record read mark snapshot
    if (detail.title.length > 0) {
      const totalEstimatedComments =
        detail.totalPages > 1
          ? (detail.totalPages - 1) * NodeSeekSite.COMMENTS_PER_PAGE + detail.comments.length
          : detail.comments.length;
      const author = detail.body ? detail.body.authorName : '';
      const cat = detail.body ? detail.body.categoryTitle : '';
      await this.store.markPostRead(postId, detail.title, author, cat, totalEstimatedComments);
    }
    return detail;
  }

  async reactToComment(
    postId: number,
    commentId: number,
    action: 'upvote' | 'like' | 'dislike'
  ): Promise<ReactionResult> {
    const payload = JSON.stringify({
      commentId: commentId,
      action: 'add'
    });
    const resp = await this.http.postJson(
      NodeSeekSite.reactionApiPath(action),
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(postId, 1)}`,
      undefined,
      true
    );
    let root: Record<string, Object> | null = null;
    try {
      root = JSON.parse(resp.body) as Record<string, Object>;
    } catch (_e) {
      throw new SiteException('unparsable', 'Reaction response invalid');
    }
    const success = Boolean(root['success']);
    const message = String(root['message'] ?? '').trim();
    if (!success) {
      throw new SiteException('unknown', message.length > 0 ? message : '操作被站点拒绝');
    }
    return {
      success: true,
      current: Number(root['current'] ?? 0),
      coin: Number(root['coin'] ?? 0),
      message: message
    };
  }

  async toggleCollection(postId: number, collect: boolean): Promise<CollectionResult> {
    const payload = JSON.stringify({
      postId: postId,
      action: collect ? 'add' : 'remove'
    });
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_COLLECTION,
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(postId, 1)}`,
      undefined,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '收藏操作失败'));
    }
    return {
      collected: collect,
      postCollectionCount: Number(root['postCollectionCount'] ?? 0)
    };
  }

  async publishComment(postId: number, content: string): Promise<number> {
    const extra = new Map<string, string>();
    extra.set('Csrf-Token', HttpTransport.generateCsrfToken());
    const payload = JSON.stringify({
      content: content.trim(),
      mode: 'new-comment',
      postId: postId
    });
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_NEW_COMMENT,
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(postId, 1)}`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '发表评论失败'));
    }
    const hash = String(root['redirectHash'] ?? '');
    return NodeSeekSite.parseFloorNumber(hash);
  }

  async editComment(postId: number, commentId: number, content: string): Promise<void> {
    const extra = new Map<string, string>();
    extra.set('Csrf-Token', HttpTransport.generateCsrfToken());
    const payload = JSON.stringify({
      content: content.trim(),
      mode: 'edit-comment',
      commentId: commentId
    });
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_EDIT_COMMENT,
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(postId, 1)}`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '编辑评论失败'));
    }
  }

  async publishDiscussion(
    title: string,
    content: string,
    boardSlug: string,
    rank: number
  ): Promise<number> {
    const extra = new Map<string, string>();
    extra.set('Csrf-Token', HttpTransport.generateCsrfToken());
    const payload = JSON.stringify({
      title: title.trim(),
      content: content.trim(),
      category: boardSlug,
      rank: rank,
      mode: 'new-discussion'
    });
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_NEW_DISCUSSION,
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NEW_DISCUSSION_WEB}`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '发布主题失败'));
    }
    const redirect = String(root['redirect'] ?? root['url'] ?? '');
    const route = NodeSeekSite.parsePostRoute(redirect);
    if (route) {
      return route.postId;
    }
    const idVal = Number(root['postId'] ?? root['id'] ?? 0);
    return isNaN(idVal) ? 0 : Math.floor(idVal);
  }

  async editDiscussion(postId: number, title: string, content: string, rank: number): Promise<void> {
    const extra = new Map<string, string>();
    extra.set('Csrf-Token', HttpTransport.generateCsrfToken());
    const payload = JSON.stringify({
      title: title.trim(),
      content: content.trim(),
      postId: postId,
      rank: rank,
      mode: 'edit-discussion'
    });
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_EDIT_DISCUSSION,
      payload,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.postPath(postId, 1)}`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '编辑主题失败'));
    }
  }

  async searchPosts(
    query: string,
    page: number = 1,
    boardSlug: string = '',
    sort: FeedSort = 'replyTime'
  ): Promise<PostListPage> {
    const trimmed = query.trim();
    if (trimmed.length < 2) {
      throw new SiteException('query_too_short');
    }
    const path = NodeSeekSite.postSearchPath(trimmed, page, boardSlug, sort);
    const html = await this.http.getHtml(path, `${NodeSeekSite.BASE_URL}/`, true);
    const parsed = PostListParser.parse(html, page, true, true);
    const enriched = await this.enrichWithReadMarks(parsed.posts);
    return {
      posts: enriched,
      page: parsed.page,
      hasNextPage: parsed.hasNextPage,
      totalPages: parsed.totalPages
    };
  }

  async searchUsers(query: string): Promise<UserSearchResult[]> {
    const trimmed = query.trim();
    if (trimmed.length < 2) {
      throw new SiteException('query_too_short');
    }
    const body = await this.http.getJson(NodeSeekSite.userSearchApiPath(trimmed));
    const root = JSON.parse(body) as Record<string, Object>;
    if (root['success'] === false) {
      const msg = String(root['message'] ?? '');
      if (msg.indexOf('过短') >= 0 || msg.indexOf('太短') >= 0) {
        throw new SiteException('query_too_short', msg);
      }
      throw new SiteException('unknown', msg || '搜索用户失败');
    }
    const list = (root['members'] ?? root['data'] ?? root['users']) as Object[] | undefined;
    const out: UserSearchResult[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const u = list[i] as Record<string, Object>;
        const uid = Number(u['member_id'] ?? u['uid'] ?? u['id'] ?? 0);
        if (uid <= 0) {
          continue;
        }
        out.push({
          uid: uid,
          name: String(u['member_name'] ?? u['username'] ?? u['name'] ?? `UID ${uid}`),
          avatarUrl: NodeSeekSite.avatarUrl(uid),
          rank: Number(u['rank'] ?? 0),
          bio: String(u['bio'] ?? '').trim()
        });
      }
    }
    return out;
  }

  async resolveMemberNameToUid(name: string): Promise<number> {
    const loc = await this.http.resolveRedirectLocation(NodeSeekSite.memberMentionPath(name));
    return NodeSeekSite.parseUid(loc);
  }

  async fetchVote(voteId: number): Promise<VoteModel> {
    const body = await this.http.getJson(NodeSeekSite.voteInfoPath(voteId), `${NodeSeekSite.BASE_URL}/`, true);
    const root = JSON.parse(body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '无法读取投票'));
    }
    const v = (root['vote'] ?? root['data'] ?? root) as Record<string, Object>;
    const rawItems = v['items'] as Object[] | undefined;
    const items: VoteItemModel[] = [];
    let total = 0;
    let hasVoted = false;
    if (Array.isArray(rawItems)) {
      for (let i = 0; i < rawItems.length; i++) {
        const it = rawItems[i] as Record<string, Object>;
        const cnt = Number(it['count'] ?? 0);
        const voted = Boolean(it['voted']);
        if (voted) {
          hasVoted = true;
        }
        total += cnt;
        items.push({
          id: Number(it['id'] ?? 0),
          text: String(it['text'] ?? it['content'] ?? ''),
          count: cnt,
          voted: voted
        });
      }
    }
    return {
      id: Number(v['id'] ?? voteId),
      title: String(v['title'] ?? '投票'),
      uid: Number(v['uid'] ?? 0),
      isPublic: Boolean(v['isPublic']),
      locked: Boolean(v['locked']),
      multiple: Boolean(v['multiple']),
      hasVoted: hasVoted || Boolean(v['hasVoted']),
      totalVotes: total,
      items: items
    };
  }

  async submitVote(itemIds: number[]): Promise<void> {
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_VOTE_SUBMIT,
      JSON.stringify({ ids: itemIds }),
      `${NodeSeekSite.BASE_URL}/`,
      undefined,
      true,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (!Boolean(root['success'])) {
      throw new SiteException('unknown', String(root['message'] ?? '投票提交失败'));
    }
  }

  private async enrichWithReadMarks(posts: PostSummary[]): Promise<PostSummary[]> {
    const markMap = await this.store.getReadMarkMap();
    const out: PostSummary[] = [];
    for (let i = 0; i < posts.length; i++) {
      const p = posts[i];
      const seenCount = markMap.get(p.postId);
      const isRead = seenCount !== undefined;
      const delta = seenCount !== undefined && p.commentCount > seenCount ? p.commentCount - seenCount : 0;
      out.push({
        postId: p.postId,
        title: p.title,
        authorName: p.authorName,
        authorUid: p.authorUid,
        avatarUrl: p.avatarUrl,
        categoryTitle: p.categoryTitle,
        categorySlug: p.categorySlug,
        viewCount: p.viewCount,
        commentCount: p.commentCount,
        lastActiveText: p.lastActiveText,
        lastActiveTitle: p.lastActiveTitle,
        lastCommenterName: p.lastCommenterName,
        isPinned: p.isPinned,
        isAwarded: p.isAwarded,
        isBlocked: p.isBlocked,
        isLocked: p.isLocked,
        lockLevel: p.lockLevel,
        isRead: isRead,
        newReplyCount: delta
      });
    }
    return out;
  }
}
