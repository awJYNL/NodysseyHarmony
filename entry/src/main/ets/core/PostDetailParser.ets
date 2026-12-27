import { HtmlDom, HtmlNode } from './HtmlDom';
import { RichContentParser } from './RichContentParser';
import { FloorEditTime, PostConfig, SiteBootstrap } from './SiteBootstrap';
import { PostContent, PostDetail } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';

/**
 * Parses NodeSeek post detail pages (`/post-{postId}-{page}`), combining HTML markup with
 * per-floor reaction/block/edit/markdown state from `<script id="temp-script">`.
 */
export class PostDetailParser {
  static parse(html: string, postId: number, page: number, validatePage: boolean = false): PostDetail {
    const config = SiteBootstrap.parsePostConfig(html);
    const doc = HtmlDom.parseMainBody(html);

    let titleLink: HtmlNode | null = null;
    let titleFallback: HtmlNode | null = null;
    let bodyItem: HtmlNode | null = null;
    const commentItems: HtmlNode[] = [];
    let pager: HtmlNode | null = null;
    let hasAwardCorner = false;

    const walkTitle = (el: HtmlNode): void => {
      if (el.isText) {
        return;
      }
      if (el.tag === 'a' && titleLink === null && el.hasClass('post-title-link')) {
        titleLink = el;
      }
      if (el.tag === 'h1' && titleFallback === null) {
        titleFallback = el;
      }
      for (let i = 0; i < el.children.length; i++) {
        walkTitle(el.children[i]);
      }
    };

    const walkDoc = (el: HtmlNode, inPostWrapper: boolean): void => {
      if (el.isText) {
        return;
      }
      if (el.tag === 'article' && el.hasClass('post-content')) {
        return;
      }
      if (el.tag === 'div') {
        if (el.hasClass('signature')) {
          return;
        }
        if (titleLink === null && el.hasClass('post-title')) {
          walkTitle(el);
        }
        if (inPostWrapper && !hasAwardCorner && el.hasClass('award-corner')) {
          hasAwardCorner = true;
        }
        if (bodyItem === null && el.hasClass('nsk-post')) {
          const children = el.elementChildren();
          for (let i = 0; i < children.length; i++) {
            if (children[i].tag === 'div' && children[i].hasClass('content-item')) {
              bodyItem = children[i];
              break;
            }
          }
        }
        if (pager === null && el.hasClass('nsk-pager')) {
          pager = el;
        }
        const nextWrapper = inPostWrapper || el.hasClass('nsk-post-wrapper');
        for (let i = 0; i < el.children.length; i++) {
          walkDoc(el.children[i], nextWrapper);
        }
        return;
      }
      if (el.tag === 'ul' && el.hasClass('comments')) {
        const children = el.elementChildren();
        for (let i = 0; i < children.length; i++) {
          if (children[i].tag === 'li' && children[i].hasClass('content-item')) {
            commentItems.push(children[i]);
          }
        }
        return;
      }
      for (let i = 0; i < el.children.length; i++) {
        walkDoc(el.children[i], inPostWrapper);
      }
    };

    walkDoc(doc, false);

    const titleLinkNode = titleLink as HtmlNode | null;
    const titleFallbackNode = titleFallback as HtmlNode | null;
    const bodyNode = bodyItem as HtmlNode | null;
    const pagerNode = pager as HtmlNode | null;

    if (validatePage) {
      const linkedRoute = titleLinkNode ? NodeSeekSite.parsePostRoute(titleLinkNode.attr('href')) : null;
      if (
        (linkedRoute && linkedRoute.postId !== postId) ||
        (page === 1 && bodyNode === null) ||
        (page > 1 && commentItems.length === 0)
      ) {
        throw new SiteException('unparsable', 'Post detail structure mismatch');
      }
    }

    const title = titleLinkNode
      ? titleLinkNode.getText()
      : (titleFallbackNode ? titleFallbackNode.getText() : config.postTitle);

    const body = bodyNode ? PostDetailParser.parseContent(bodyNode, true, config) : null;
    const comments: PostContent[] = [];
    for (let i = 0; i < commentItems.length; i++) {
      comments.push(PostDetailParser.parseContent(commentItems[i], false, config));
    }

    let totalPages = 1;
    let hasNextPage = false;
    if (pagerNode) {
      const walkPager = (el: HtmlNode): void => {
        if (el.isText) {
          return;
        }
        if ((el.tag === 'a' || el.tag === 'span') && el.hasClass('pager-pos')) {
          const hrefRoute = NodeSeekSite.parsePostRoute(el.attr('href'));
          const p = hrefRoute ? hrefRoute.page : PostDetailParser.digitsToInt(el.getText());
          if (validatePage && el.hasClass('pager-cur') && p > 0 && p !== page) {
            throw new SiteException('unparsable', 'Post pager mismatch');
          }
          if (p > totalPages) {
            totalPages = p;
          }
        }
        if (!hasNextPage && el.tag === 'a' && el.hasClass('pager-next') && el.hasAttr('href')) {
          hasNextPage = true;
        }
        for (let i = 0; i < el.children.length; i++) {
          walkPager(el.children[i]);
        }
      };
      walkPager(pagerNode);
    }

    return {
      postId: postId,
      title: title,
      rank: config.postRank,
      body: body,
      comments: comments,
      page: page,
      totalPages: totalPages > page ? totalPages : page,
      hasNextPage: hasNextPage,
      collected: config.collected,
      collectionCount: config.collectionCount,
      isAwarded: body !== null ? hasAwardCorner : null
    };
  }

  private static parseContent(el: HtmlNode, isBody: boolean, config: PostConfig): PostContent {
    const rawCid = el.attr('data-comment-id');
    const parsedCid = parseInt(rawCid, 10);
    const commentId = isNaN(parsedCid) ? 0 : parsedCid;

    let avatarImg: HtmlNode | null = null;
    let authorLink: HtmlNode | null = null;
    let hasPosterBadge = false;
    const badges: string[] = [];
    let createdAt: HtmlNode | null = null;
    let contentInfo: HtmlNode | null = null;
    let categoryLink: HtmlNode | null = null;
    let floorLink: HtmlNode | null = null;
    let hasHotBadge = false;
    let articleEl: HtmlNode | null = null;
    let signatureEl: HtmlNode | null = null;

    const walk = (
      node: HtmlNode,
      inAvatar: boolean,
      inAuthorInfo: boolean,
      inDateCreated: boolean,
      inCategory: boolean,
      inFloorWrapper: boolean
    ): void => {
      if (node.isText) {
        return;
      }
      if (node.tag === 'article' && node.hasClass('post-content')) {
        if (articleEl === null) {
          articleEl = node;
        }
        return;
      }
      if (node.tag === 'div') {
        if (node.hasClass('signature')) {
          if (signatureEl === null) {
            signatureEl = node;
          }
          return;
        }
        if (contentInfo === null && node.hasClass('content-info')) {
          contentInfo = node;
        }
      }
      if (node.tag === 'img' && inAvatar && avatarImg === null) {
        avatarImg = node;
        return;
      }
      if (node.tag === 'a') {
        if (authorLink === null && node.hasClass('author-name')) {
          authorLink = node;
        }
        if (inCategory && categoryLink === null) {
          categoryLink = node;
        }
        if (floorLink === null && node.hasClass('floor-link')) {
          floorLink = node;
        }
      }
      if (node.tag === 'time' && inDateCreated && createdAt === null) {
        createdAt = node;
      }

      if (inAuthorInfo) {
        if (!hasPosterBadge && node.hasClass('is-poster')) {
          hasPosterBadge = true;
        }
        if (node.hasClass('nsk-badge') || node.hasClass('role-tag')) {
          const txt = node.getText();
          if (txt.length > 0 && badges.indexOf(txt) < 0) {
            badges.push(txt);
          }
        }
      }
      if (inFloorWrapper && !hasHotBadge && node.hasClass('hot-badge')) {
        hasHotBadge = true;
      }

      const nextAvatar = inAvatar || (node.tag === 'div' && node.hasClass('avatar-wrapper'));
      const nextAuthor = inAuthorInfo || (node.tag === 'div' && node.hasClass('author-info'));
      const nextDate = inDateCreated || (node.tag === 'span' && node.hasClass('date-created'));
      const nextCat = inCategory || (node.tag === 'span' && node.hasClass('content-category'));
      const nextFloor = inFloorWrapper || (node.tag === 'div' && node.hasClass('floor-link-wrapper'));

      for (let i = 0; i < node.children.length; i++) {
        walk(node.children[i], nextAvatar, nextAuthor, nextDate, nextCat, nextFloor);
      }
    };

    for (let i = 0; i < el.children.length; i++) {
      walk(el.children[i], false, false, false, false, false);
    }

    const avatarNode = avatarImg as HtmlNode | null;
    const authorNode = authorLink as HtmlNode | null;
    const createdNode = createdAt as HtmlNode | null;
    const infoNode = contentInfo as HtmlNode | null;
    const catNode = categoryLink as HtmlNode | null;
    const floorNode = floorLink as HtmlNode | null;

    let edited: FloorEditTime | null = commentId > 0 ? (config.editedTimes.get(commentId) ?? null) : null;
    if (!edited && infoNode) {
      edited = PostDetailParser.findEditedMarker(infoNode);
    }

    const floorText = floorNode ? floorNode.getText() : (isBody ? '#0' : '');
    const floorNumber = isBody ? 0 : NodeSeekSite.parseFloorNumber(floorText);

    const authorUid = authorNode ? NodeSeekSite.parseUid(authorNode.attr('href')) : 0;
    const rawAvatar = avatarNode ? NodeSeekSite.absoluteUrl(avatarNode.attr('src')) : '';
    const avatarUrl = rawAvatar.length > 0 ? rawAvatar : (authorUid > 0 ? NodeSeekSite.avatarUrl(authorUid) : '');

    return {
      commentId: commentId,
      floor: floorText,
      floorNumber: floorNumber >= 0 ? floorNumber : (isBody ? 0 : -1),
      authorName: authorNode ? authorNode.getText() : '',
      authorUid: authorUid,
      avatarUrl: avatarUrl,
      isOriginalPoster: isBody || hasPosterBadge,
      badges: badges,
      createdAtText: createdNode ? createdNode.getText() : '',
      createdAtTitle: createdNode ? createdNode.attr('title').trim() : '',
      categoryTitle: catNode ? catNode.getText() : '',
      nodes: RichContentParser.parse(articleEl),
      rawMarkdown: commentId > 0 ? (config.rawMarkdownByCommentId.get(commentId) ?? '') : '',
      isEdited: edited !== null,
      editedAtText: edited ? edited.relative : '',
      editedAtTitle: edited ? edited.absolute : '',
      signatureNodes: RichContentParser.parse(signatureEl),
      reactions: commentId > 0 ? (config.reactions.get(commentId) ?? null) : null,
      isBlocked: el.hasClass('blocked-comment') || (commentId > 0 && config.blockedCommentIds.has(commentId)),
      isMine: commentId > 0 && config.ownCommentIds.has(commentId),
      isHot: !isBody && (hasHotBadge || (commentId > 0 && config.hotCommentIds.has(commentId)))
    };
  }

  private static findEditedMarker(infoEl: HtmlNode): FloorEditTime | null {
    const check = (txt: string): FloorEditTime | null => {
      const m = /^(edited\b|已编辑)(.*)$/i.exec(txt.trim());
      if (!m) {
        return null;
      }
      const rest = (m[2] ?? '').replace(/^[\s:：·\-,，]+/, '').trim();
      return { relative: rest, absolute: '' };
    };

    const own = check(infoEl.ownText());
    if (own) {
      return own;
    }
    const stack: HtmlNode[] = [];
    for (let i = infoEl.children.length - 1; i >= 0; i--) {
      if (!infoEl.children[i].isText) {
        stack.push(infoEl.children[i]);
      }
    }
    while (stack.length > 0) {
      const cur = stack.pop()!;
      const matched = check(cur.ownText());
      if (matched) {
        return matched;
      }
      for (let i = cur.children.length - 1; i >= 0; i--) {
        if (!cur.children[i].isText) {
          stack.push(cur.children[i]);
        }
      }
    }
    return null;
  }

  private static digitsToInt(text: string): number {
    const m = /(\d+)/.exec(text);
    if (!m || !m[1]) {
      return 0;
    }
    const n = parseInt(m[1], 10);
    return isNaN(n) ? 0 : n;
  }
}
