import { HtmlDom, HtmlNode } from './HtmlDom';
import { PostListPage, PostSummary } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';

/**
 * Parses NodeSeek topic list pages (`/`, `/page-2`, `/categories/{slug}`, `/search`, `/award`).
 */
export class PostListParser {
  static parse(html: string, page: number, validate: boolean = false, isSearch: boolean = false): PostListPage {
    const doc = HtmlDom.parseMainBody(html);
    const posts: PostSummary[] = [];
    let foundList = false;
    let foundItems = false;
    let hasNextPage = false;
    let maxPage = 0;

    const walk = (el: HtmlNode, inPagination: boolean): void => {
      if (el.isText) {
        return;
      }
      if (el.tag === 'ul' && el.hasClass('post-list')) {
        foundList = true;
        const children = el.elementChildren();
        if (children.length > 0) {
          foundItems = true;
        }
        for (let i = 0; i < children.length; i++) {
          const item = children[i];
          if (item.tag === 'li' && item.hasClass('post-list-item')) {
            const parsed = PostListParser.parseItem(item);
            if (parsed) {
              posts.push(parsed);
            }
          }
        }
        return;
      }
      if (el.tag === 'a' && el.hasClass('pager-next') && el.hasAttr('href')) {
        hasNextPage = true;
      }
      const nowInPagination = inPagination || el.attr('aria-label') === 'pagination';
      if (nowInPagination && el.hasClass('pager-pos')) {
        const num = PostListParser.digitsToInt(el.getText());
        if (validate && el.hasClass('pager-cur') && num > 0 && num !== page) {
          throw new SiteException('unparsable', 'Pager current page mismatch');
        }
        if (num > maxPage) {
          maxPage = num;
        }
      }
      for (let i = 0; i < el.children.length; i++) {
        walk(el.children[i], nowInPagination);
      }
    };

    walk(doc, false);

    if (validate && posts.length === 0) {
      const emptySearch = isSearch && html.indexOf(NodeSeekSite.EMPTY_SEARCH) >= 0;
      if (foundItems || (!foundList && !emptySearch)) {
        throw new SiteException('unparsable', 'No list items parsed');
      }
    }

    // Search pages still render `pager-next` on empty pages, so empty posts always ends paging
    const effectiveHasNext = isSearch ? (hasNextPage && posts.length > 0) : hasNextPage;

    return {
      posts: posts,
      page: page,
      hasNextPage: effectiveHasNext,
      totalPages: maxPage > page ? maxPage : page
    };
  }

  private static parseItem(item: HtmlNode): PostSummary | null {
    let titleLink: HtmlNode | null = null;
    let authorLink: HtmlNode | null = null;
    let avatarImg: HtmlNode | null = null;
    let categoryLink: HtmlNode | null = null;
    let viewsEl: HtmlNode | null = null;
    let commentsEl: HtmlNode | null = null;
    let lastActiveEl: HtmlNode | null = null;
    let lastCommenterEl: HtmlNode | null = null;
    let lockIcon: HtmlNode | null = null;
    let isPinned = false;
    let isAwarded = false;
    let isReadOnly = false;

    const walkTitle = (el: HtmlNode, directChild: boolean): void => {
      if (el.isText) {
        return;
      }
      if (el.tag === 'a') {
        if (directChild && titleLink === null && el.hasAttr('href')) {
          titleLink = el;
        }
        if (!isAwarded && el.attr('href') === '/award') {
          isAwarded = true;
        }
      } else if (el.tag === 'use') {
        const href = el.attr('href') || el.attr('xlink:href');
        if (href === '#pin') {
          isPinned = true;
        } else if (href === '#lock' && lockIcon === null) {
          lockIcon = el;
        }
      } else if (el.tag === 'span') {
        if (!isReadOnly && el.ownText() === '只读') {
          isReadOnly = true;
        }
      }
      for (let i = 0; i < el.children.length; i++) {
        walkTitle(el.children[i], false);
      }
    };

    const walkItem = (el: HtmlNode, inPostInfo: boolean): void => {
      if (el.isText) {
        return;
      }
      if (el.tag === 'div') {
        if (el.hasClass('post-title')) {
          for (let i = 0; i < el.children.length; i++) {
            walkTitle(el.children[i], true);
          }
          return;
        }
        const nextInfo = inPostInfo || el.hasClass('post-info');
        for (let i = 0; i < el.children.length; i++) {
          walkItem(el.children[i], nextInfo);
        }
        return;
      }
      if (el.tag === 'img') {
        if (avatarImg === null && (el.hasClass('avatar-normal') || el.attr('src').indexOf('/avatar/') >= 0)) {
          avatarImg = el;
        }
        return;
      }
      if (el.tag === 'span') {
        if (authorLink === null && el.hasClass('info-author')) {
          authorLink = PostListParser.findFirstAnchorWithHref(el);
          return;
        }
        if (viewsEl === null && el.hasClass('info-views')) {
          viewsEl = PostListParser.findFirstTag(el, 'span');
          return;
        }
        if (commentsEl === null && el.hasClass('info-comments-count')) {
          commentsEl = PostListParser.findFirstTag(el, 'span');
          return;
        }
        if (lastCommenterEl === null && el.hasClass('info-last-commenter')) {
          lastCommenterEl = PostListParser.findFirstTag(el, 'a');
          return;
        }
      }
      if (el.tag === 'a') {
        if (lastActiveEl === null && el.hasClass('info-last-comment-time')) {
          lastActiveEl = PostListParser.findFirstTag(el, 'time');
        }
        if (
          categoryLink === null &&
          (el.hasClass('post-category') || (inPostInfo && el.attr('href').indexOf('/categories/') >= 0))
        ) {
          categoryLink = el;
        }
      }
      for (let i = 0; i < el.children.length; i++) {
        walkItem(el.children[i], inPostInfo);
      }
    };

    for (let i = 0; i < item.children.length; i++) {
      walkItem(item.children[i], false);
    }

    if (!titleLink) {
      return null;
    }
    const resolvedTitle = titleLink as HtmlNode;
    const route = NodeSeekSite.parsePostRoute(resolvedTitle.attr('href'));
    if (!route) {
      return null;
    }

    const authorNode = authorLink as HtmlNode | null;
    const avatarNode = avatarImg as HtmlNode | null;
    const categoryNode = categoryLink as HtmlNode | null;
    const viewsNode = viewsEl as HtmlNode | null;
    const commentsNode = commentsEl as HtmlNode | null;
    const lastActiveNode = lastActiveEl as HtmlNode | null;
    const lastCommenterNode = lastCommenterEl as HtmlNode | null;
    const lockNode = lockIcon as HtmlNode | null;

    const catHref = categoryNode ? categoryNode.attr('href') : '';
    const slugIdx = catHref.lastIndexOf('/');
    const categorySlug = slugIdx >= 0 ? catHref.slice(slugIdx + 1).trim() : '';

    const authorUid = authorNode ? NodeSeekSite.parseUid(authorNode.attr('href')) : 0;
    const rawAvatar = avatarNode ? NodeSeekSite.absoluteUrl(avatarNode.attr('src')) : '';
    const avatarUrl = rawAvatar.length > 0 ? rawAvatar : (authorUid > 0 ? NodeSeekSite.avatarUrl(authorUid) : '');

    return {
      postId: route.postId,
      title: resolvedTitle.getText(),
      authorName: authorNode ? authorNode.getText() : '',
      authorUid: authorUid,
      avatarUrl: avatarUrl,
      categoryTitle: categoryNode ? categoryNode.getText() : '',
      categorySlug: categorySlug,
      viewCount: viewsNode ? PostListParser.parseCount(viewsNode.getText()) : 0,
      commentCount: commentsNode ? PostListParser.parseCount(commentsNode.getText()) : 0,
      lastActiveText: lastActiveNode ? lastActiveNode.getText() : '',
      lastActiveTitle: lastActiveNode ? lastActiveNode.attr('title').trim() : '',
      lastCommenterName: lastCommenterNode ? lastCommenterNode.getText() : '',
      isPinned: isPinned,
      isAwarded: isAwarded,
      isBlocked: item.hasClass('blocked-post'),
      isLocked: lockNode !== null || isReadOnly,
      lockLevel: lockNode ? PostListParser.parseLockLevel(lockNode) : 0,
      isRead: false,
      newReplyCount: 0
    };
  }

  private static findFirstTag(root: HtmlNode, tagName: string): HtmlNode | null {
    for (let i = 0; i < root.children.length; i++) {
      const c = root.children[i];
      if (!c.isText) {
        if (c.tag === tagName) {
          return c;
        }
        const nested = PostListParser.findFirstTag(c, tagName);
        if (nested) {
          return nested;
        }
      }
    }
    return null;
  }

  private static findFirstAnchorWithHref(root: HtmlNode): HtmlNode | null {
    for (let i = 0; i < root.children.length; i++) {
      const c = root.children[i];
      if (!c.isText) {
        if (c.tag === 'a' && c.hasAttr('href')) {
          return c;
        }
        const nested = PostListParser.findFirstAnchorWithHref(c);
        if (nested) {
          return nested;
        }
      }
    }
    return null;
  }

  private static parseLockLevel(lockIcon: HtmlNode): number {
    let parent = lockIcon.parent;
    while (parent !== null) {
      if (parent.tag === 'span') {
        return PostListParser.digitsToInt(parent.ownText());
      }
      parent = parent.parent;
    }
    return 0;
  }

  private static digitsToInt(text: string): number {
    const m = /(\d+)/.exec(text);
    if (!m || !m[1]) {
      return 0;
    }
    const n = parseInt(m[1], 10);
    return isNaN(n) ? 0 : n;
  }

  private static parseCount(text: string): number {
    const cleaned = text.trim().replace(/,/g, '').toLowerCase();
    if (cleaned.length === 0) {
      return 0;
    }
    if (/^\d+$/.test(cleaned)) {
      return parseInt(cleaned, 10);
    }
    const last = cleaned.charAt(cleaned.length - 1);
    const num = parseFloat(cleaned.slice(0, -1));
    if (isNaN(num)) {
      return 0;
    }
    if (last === 'k') {
      return Math.round(num * 1000);
    }
    if (last === 'm') {
      return Math.round(num * 1000000);
    }
    return 0;
  }
}
