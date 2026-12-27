export type FeedSort = 'replyTime' | 'postTime';

export interface FallbackBoardDef {
  slug: string;
  title: string;
}

export interface PostRoute {
  postId: number;
  page: number;
}

export interface LevelSpan {
  barRank: number;
  floor: number;
  next: number;
}

export type InternalRouteKind = 'post' | 'space' | 'member' | 'notifications' | 'message_thread';

export interface InternalRoute {
  kind: InternalRouteKind;
  postId: number;
  page: number;
  uid: number;
  memberName: string;
  notificationTab: number;
}

export interface StickerGroupDef {
  id: string;
  label: string;
  groupDir: string;
  prefix: string;
  extension: string;
  count: number;
  padWidth: number;
}

export class NodeSeekSite {
  static readonly BASE_URL: string = 'https://www.nodeseek.com';
  static readonly SESSION_URLS: string[] = [
    'https://www.nodeseek.com',
    'https://nodeseek.com'
  ];
  static readonly OWN_HOSTS: string[] = ['www.nodeseek.com', 'nodeseek.com'];
  static readonly TELEGRAM_OAUTH_HOSTS: string[] = ['oauth.telegram.org'];
  static readonly TURNSTILE_SITEKEY: string = '0x4AAAAAAAaNy7leGjewpVyR';

  /**
   * Last-resort UA only when ArkWeb has not reported its real UA yet.
   * NEVER override ArkWeb's own UA with this string.
   */
  static readonly FALLBACK_USER_AGENT: string =
    'Mozilla/5.0 (Phone; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 ArkWeb/4.1.6.1 Mobile';

  static readonly HTML_ACCEPT: string =
    'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8';

  static readonly COMMENTS_PER_PAGE: number = 10;
  static readonly STICKER_PATH: string = '/static/image/sticker/';

  static readonly SESSION_COOKIE_NAMES: string[] = ['session', 'token'];
  static readonly UNREPLAYABLE_COOKIES: string[] = ['sortBy'];

  static readonly CONTENT_MARKERS: string[] = [
    'class="post-list"',
    'class="nsk-post"',
    'class="post-content"',
    'class="comments"'
  ];

  static readonly USABLE_PAGE_MARKERS: string[] = [
    'class="post-list"',
    'class="nsk-post"',
    'class="post-content"',
    'class="comments"',
    'id="nsk-body"',
    'id="temp-script"'
  ];

  static readonly LOGIN_REQUIRED_MARKERS: string[] = [
    '需要注册用户才能查看',
    'Wrong category'
  ];

  static readonly PRIVATE_POST_MARKERS: string[] = [
    '本帖已经被用户设为私有'
  ];

  static readonly SEARCH_TOO_SHORT_MARKERS: string[] = ['搜索词太短'];
  static readonly EMPTY_SEARCH: string = '未找到有效帖子';
  static readonly RATE_LIMIT_MARKERS: string[] = ['每隔2秒可以操作一次'];

  static readonly FALLBACK_BOARDS: FallbackBoardDef[] = [
    { slug: 'daily', title: '日常' },
    { slug: 'tech', title: '技术' },
    { slug: 'info', title: '情报' },
    { slug: 'review', title: '测评' },
    { slug: 'trade', title: '交易' },
    { slug: 'carpool', title: '拼车' },
    { slug: 'promotion', title: '推广' },
    { slug: 'life', title: '生活' },
    { slug: 'dev', title: 'Dev' },
    { slug: 'photo-share', title: '贴图' },
    { slug: 'expose', title: '曝光' },
    { slug: 'inside', title: '内版' },
    { slug: 'sandbox', title: '沙盒' }
  ];

  static readonly STICKER_GROUPS: StickerGroupDef[] = [
    { id: 'ac', label: 'AC娘', groupDir: 'ac', prefix: 'ac', extension: 'png', count: 54, padWidth: 2 },
    { id: 'yct', label: '洋葱头', groupDir: 'yct', prefix: 'yct', extension: 'png', count: 40, padWidth: 3 },
    { id: 'xhj', label: '小黄鸡', groupDir: 'xhj', prefix: 'xhj', extension: 'png', count: 30, padWidth: 3 }
  ];

  static readonly UNICODE_EMOJIS: string[] = [
    '😀', '😂', '🤣', '😊', '😎', '🤔', '😅', '😭', '😤', '🥳',
    '👍', '👎', '👏', '🙏', '🔥', '🍗', '⭐', '🎉', '💡', '❤️',
    '🚀', '💻', '📦', '🛡️', '⚡', '👀', '🤝', '🫡', '🫠', '🤡'
  ];

  // --- Route & Path builders -----------------------------------------------

  static listPath(categorySlug: string, page: number, sort: FeedSort = 'replyTime'): string {
    const safePage = page < 1 ? 1 : page;
    const base = categorySlug.length === 0 ? '' : `/categories/${categorySlug}`;
    const path = safePage === 1 ? (base.length === 0 ? '/' : base) : `${base}/page-${safePage}`;
    return `${path}?sortBy=${sort}`;
  }

  static postPath(postId: number, page: number = 1): string {
    const safePage = page < 1 ? 1 : page;
    return `/post-${postId}-${safePage}`;
  }

  static pageOfFloor(floor: number): number {
    if (floor <= 0) {
      return 1;
    }
    return Math.floor((floor - 1) / NodeSeekSite.COMMENTS_PER_PAGE) + 1;
  }

  static parseFloorNumber(floor: string): number {
    const cleaned = floor.trim().replace(/^#/, '').trim();
    if (!/^\d+$/.test(cleaned)) {
      return -1;
    }
    return parseInt(cleaned, 10);
  }

  static spacePath(uid: number): string {
    return `/space/${uid}`;
  }

  static avatarUrl(uid: number): string {
    return `${NodeSeekSite.BASE_URL}/avatar/${uid}.png`;
  }

  static stickerUrl(groupDir: string, code: string, extension: string): string {
    return `${NodeSeekSite.BASE_URL}${NodeSeekSite.STICKER_PATH}${groupDir}/${code}.${extension}`;
  }

  static isStickerUrl(url: string): boolean {
    return url.indexOf(NodeSeekSite.STICKER_PATH) >= 0;
  }

  static postSearchPath(
    query: string,
    page: number = 1,
    categorySlug: string = '',
    sort: FeedSort = 'replyTime'
  ): string {
    const params: string[] = [];
    params.push(`q=${encodeURIComponent(query)}`);
    if (page > 1) {
      params.push(`page=${page}`);
    }
    if (categorySlug.length > 0) {
      params.push(`category=${encodeURIComponent(categorySlug)}`);
    }
    params.push(`sortBy=${sort}`);
    return `/search?${params.join('&')}`;
  }

  static userSearchApiPath(query: string): string {
    return `/api/account/find/${encodeURIComponent(query)}`;
  }

  static memberMentionPath(name: string): string {
    return `/member?t=${encodeURIComponent(name)}`;
  }

  static awardPath(page: number = 1): string {
    const safePage = page < 1 ? 1 : page;
    return safePage === 1 ? '/award' : `/award/page-${safePage}`;
  }

  static levelChickenSpan(rank: number): LevelSpan {
    const clamped = Math.max(1, Math.min(5, rank));
    return {
      barRank: clamped,
      floor: clamped * clamped * 100,
      next: (clamped + 1) * (clamped + 1) * 100
    };
  }

  // --- JSON API Paths ------------------------------------------------------

  static readonly PATH_CATEGORIES: string = '/api/content/list-categories';
  static readonly PATH_SIGN_IN: string = '/api/account/signIn';
  static readonly PATH_NEW_DISCUSSION: string = '/api/content/new-discussion';
  static readonly PATH_EDIT_DISCUSSION: string = '/api/content/edit-discussion';
  static readonly PATH_NEW_COMMENT: string = '/api/content/new-comment';
  static readonly PATH_EDIT_COMMENT: string = '/api/content/edit-comment';
  static readonly PATH_COLLECTION: string = '/api/statistics/collection';
  static readonly PATH_UNREAD_COUNT: string = '/api/notification/unread-count';
  static readonly PATH_MESSAGE_SEND: string = '/api/notification/message/send';
  static readonly PATH_MESSAGE_MARK_VIEWED: string = '/api/notification/message/markViewed';
  static readonly PATH_MESSAGE_MARK_VIEWED_ALL: string = '/api/notification/message/markViewed?all=true';
  static readonly PATH_PROGRESS_TODAY: string = '/api/progress/today';
  static readonly PATH_FANS_ADD: string = '/api/fans/add';
  static readonly PATH_FANS_DEL: string = '/api/fans/del';
  static readonly PATH_TERMS: string = '/termsofservice';
  static readonly PATH_SIGN_IN_WEB: string = '/signIn.html';
  static readonly PATH_NOTIFICATION_WEB: string = '/notification';
  static readonly PATH_NEW_DISCUSSION_WEB: string = '/new-discussion';

  static reactionApiPath(action: 'upvote' | 'like' | 'dislike'): string {
    return `/api/statistics/${action}`;
  }

  static accountInfoPath(uid: number): string {
    return `/api/account/getInfo/${uid}?readme=1`;
  }

  static discussionListPath(uid: number, page: number = 1): string {
    return `/api/content/list-discussions?uid=${uid}&page=${page < 1 ? 1 : page}`;
  }

  static commentListPath(uid: number, page: number = 1): string {
    return `/api/content/list-comments?uid=${uid}&page=${page < 1 ? 1 : page}`;
  }

  static collectionListPath(page: number = 1): string {
    return `/api/statistics/list-collection?page=${page < 1 ? 1 : page}`;
  }

  static notificationListPath(type: string, page: number = 1): string {
    return `/api/notification/${type}/list?page=${page < 1 ? 1 : page}`;
  }

  static markViewedPath(type: string, all: boolean = false): string {
    return all
      ? `/api/notification/${type}/markViewed?all=true`
      : `/api/notification/${type}/markViewed`;
  }

  static messageThreadPath(uid: number): string {
    return `/api/notification/message/with/${uid}`;
  }

  static messageThreadWebPath(uid: number): string {
    return `/notification#/message?mode=talk&to=${uid}`;
  }

  static attendancePath(random: boolean): string {
    return `/api/attendance?random=${random ? 'true' : 'false'}`;
  }

  static attendanceBoardPath(page: number = 1): string {
    return `/api/attendance/board?page=${page < 1 ? 1 : page}`;
  }

  static creditLedgerPath(page: number = 1): string {
    return `/api/account/credit/page-${page < 1 ? 1 : page}`;
  }

  static voteInfoPath(voteId: number): string {
    return `/api/vote/info/${voteId}`;
  }

  static readonly PATH_VOTE_SUBMIT: string = '/api/vote/voteforitem';

  // --- URL helpers ---------------------------------------------------------

  static absoluteUrl(url: string | null | undefined): string {
    const trimmed = (url ?? '').trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.toLowerCase().startsWith('mailto:')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return `https:${trimmed}`;
    }
    if (trimmed.startsWith('/')) {
      return `${NodeSeekSite.BASE_URL}${trimmed}`;
    }
    return `${NodeSeekSite.BASE_URL}/${trimmed}`;
  }

  static extractHost(url: string): string {
    const m = /^https?:\/\/([^\/:?#]+)/i.exec(url.trim());
    if (!m || !m[1]) {
      return '';
    }
    const hostPart = m[1];
    if (hostPart.indexOf('@') >= 0) {
      return '';
    }
    return hostPart.toLowerCase();
  }

  static isTrustedWebViewUrl(url: string): boolean {
    if (!url.trim().toLowerCase().startsWith('https://')) {
      return false;
    }
    const host = NodeSeekSite.extractHost(url);
    return NodeSeekSite.OWN_HOSTS.indexOf(host) >= 0;
  }

  static isTelegramOAuthUrl(url: string): boolean {
    if (!url.trim().toLowerCase().startsWith('https://')) {
      return false;
    }
    const host = NodeSeekSite.extractHost(url);
    return NodeSeekSite.TELEGRAM_OAUTH_HOSTS.indexOf(host) >= 0;
  }

  static isOwnSiteUrl(url: string): boolean {
    const host = NodeSeekSite.extractHost(url);
    return NodeSeekSite.OWN_HOSTS.indexOf(host) >= 0;
  }

  static unwrapJumpUrl(url: string): string {
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      return url;
    }
    const m = /\/jump\?[^#]*\bto=([^&#]+)/i.exec(url);
    if (!m || !m[1]) {
      return url;
    }
    try {
      const decoded = decodeURIComponent(m[1]);
      return decoded.length > 0 ? decoded : url;
    } catch (_e) {
      return url;
    }
  }

  static parsePostRoute(href: string | null | undefined): PostRoute | null {
    if (!href || href.length === 0) {
      return null;
    }
    const m = /\/post-(\d+)(?:-(\d+))?/.exec(href);
    if (!m || !m[1]) {
      return null;
    }
    const postId = parseInt(m[1], 10);
    const page = m[2] ? parseInt(m[2], 10) : 1;
    if (isNaN(postId) || postId <= 0) {
      return null;
    }
    return { postId: postId, page: isNaN(page) || page < 1 ? 1 : page };
  }

  static parseUid(href: string | null | undefined): number {
    if (!href || href.length === 0) {
      return 0;
    }
    const m = /\/space\/(\d+)/.exec(href);
    if (!m || !m[1]) {
      return 0;
    }
    const uid = parseInt(m[1], 10);
    return isNaN(uid) ? 0 : uid;
  }

  static parseInternalRoute(url: string): InternalRoute | null {
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      return null;
    }
    const unwrapped = NodeSeekSite.unwrapJumpUrl(url);
    if (unwrapped !== url) {
      return NodeSeekSite.parseInternalRoute(unwrapped);
    }
    const postRoute = NodeSeekSite.parsePostRoute(url);
    if (postRoute) {
      return {
        kind: 'post',
        postId: postRoute.postId,
        page: postRoute.page,
        uid: 0,
        memberName: '',
        notificationTab: 0
      };
    }
    const uid = NodeSeekSite.parseUid(url);
    if (uid > 0) {
      return {
        kind: 'space',
        postId: 0,
        page: 1,
        uid: uid,
        memberName: '',
        notificationTab: 0
      };
    }
    const memberMatch = /\/member\?[^#]*\bt=([^&#]+)/i.exec(url);
    if (memberMatch && memberMatch[1]) {
      let decodedName = memberMatch[1];
      try {
        decodedName = decodeURIComponent(memberMatch[1]);
      } catch (_e) {
        // ignore
      }
      return {
        kind: 'member',
        postId: 0,
        page: 1,
        uid: 0,
        memberName: decodedName,
        notificationTab: 0
      };
    }
    if (/\/notification(?:$|[?#])/i.test(url)) {
      const talkMatch = /#\/message\?[^#]*\bto=(\d+)/i.exec(url);
      if (talkMatch && talkMatch[1]) {
        return {
          kind: 'message_thread',
          postId: 0,
          page: 1,
          uid: parseInt(talkMatch[1], 10),
          memberName: '',
          notificationTab: 1
        };
      }
      const isMsg = /#\/message/i.test(url);
      return {
        kind: 'notifications',
        postId: 0,
        page: 1,
        uid: 0,
        memberName: '',
        notificationTab: isMsg ? 1 : 0
      };
    }
    return null;
  }
}
