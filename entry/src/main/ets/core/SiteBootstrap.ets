import { util } from '@kit.ArkTS';
import { PostReactions } from '../model/ForumModels';
import { SiteException } from '../model/SiteError';

export interface FloorEditTime {
  relative: string;
  absolute: string;
}

export interface PostConfig {
  reactions: Map<number, PostReactions>;
  blockedCommentIds: Set<number>;
  hotCommentIds: Set<number>;
  ownCommentIds: Set<number>;
  editedTimes: Map<number, FloorEditTime>;
  rawMarkdownByCommentId: Map<number, string>;
  collected: boolean | null;
  collectionCount: number | null;
  postRank: number;
  postTitle: string;
}

export interface BootstrapUser {
  uid: number;
  name: string;
  email: string;
  telegramId: string;
  coin: number;
  stardust: number;
  rank: number;
  isAdmin: boolean;
}

export function createEmptyPostConfig(): PostConfig {
  return {
    reactions: new Map<number, PostReactions>(),
    blockedCommentIds: new Set<number>(),
    hotCommentIds: new Set<number>(),
    ownCommentIds: new Set<number>(),
    editedTimes: new Map<number, FloorEditTime>(),
    rawMarkdownByCommentId: new Map<number, string>(),
    collected: null,
    collectionCount: null,
    postRank: 0,
    postTitle: ''
  };
}

/**
 * Decodes NodeSeek's `<script id="temp-script">BASE64_JSON</script>` bootstrap payload.
 */
export class SiteBootstrap {
  private static readonly ELEMENT_ID: string = 'temp-script';

  static decodeOrNull(html: string): string | null {
    const encoded = SiteBootstrap.extractEncodedText(html);
    if (encoded.length === 0) {
      return null;
    }
    return SiteBootstrap.decodeBase64Utf8(encoded);
  }

  static decodeOrThrow(html: string): string {
    const encoded = SiteBootstrap.extractEncodedText(html);
    if (encoded.length === 0) {
      throw new SiteException('login_required');
    }
    const decoded = SiteBootstrap.decodeBase64Utf8(encoded);
    if (!decoded) {
      throw new SiteException('unparsable', 'Failed to decode __config__ base64');
    }
    return decoded;
  }

  static extractEncodedText(html: string): string {
    const lower = html.toLowerCase();
    let searchFrom = 0;
    while (searchFrom < html.length) {
      const idIdx = lower.indexOf(SiteBootstrap.ELEMENT_ID, searchFrom);
      if (idIdx < 0) {
        return '';
      }
      const afterId = idIdx + SiteBootstrap.ELEMENT_ID.length;
      let tagStart = idIdx - 1;
      while (tagStart >= 0 && html.charAt(tagStart) !== '<' && html.charAt(tagStart) !== '>') {
        tagStart--;
      }
      if (tagStart >= 0 && html.charAt(tagStart) === '<' && lower.startsWith('<script', tagStart)) {
        const tagEnd = html.indexOf('>', afterId);
        if (tagEnd > afterId) {
          const closeStart = lower.indexOf('</script', tagEnd + 1);
          if (closeStart > tagEnd) {
            return html.slice(tagEnd + 1, closeStart).trim();
          }
        }
      }
      searchFrom = afterId;
    }
    return '';
  }

  static decodeBase64Utf8(encoded: string): string | null {
    try {
      const clean = encoded.replace(/\s+/g, '');
      const padded = clean.length % 4 === 0
        ? clean
        : clean + '='.repeat(4 - (clean.length % 4));
      const helper = new util.Base64Helper();
      const bytes = helper.decodeSync(padded);
      const decoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
      return decoder.decodeToString(bytes);
    } catch (_e) {
      return null;
    }
  }

  static parseBootstrapUser(html: string): BootstrapUser | null {
    const decoded = SiteBootstrap.decodeOrNull(html);
    if (!decoded) {
      return null;
    }
    try {
      const root = JSON.parse(decoded) as Record<string, Object>;
      const userObj = root['user'] as Record<string, Object> | undefined;
      if (!userObj || typeof userObj !== 'object') {
        return null;
      }
      const uid = SiteBootstrap.toNum(userObj['member_id'] ?? userObj['uid'] ?? userObj['id']);
      if (uid <= 0) {
        return null;
      }
      const roles = userObj['roles'];
      let isAdmin = false;
      if (Array.isArray(roles)) {
        for (let i = 0; i < roles.length; i++) {
          const r = String(roles[i]).toLowerCase();
          if (r === 'admin' || r === 'moderator' || r === 'mod') {
            isAdmin = true;
          }
        }
      }
      return {
        uid: uid,
        name: SiteBootstrap.toStr(userObj['member_name'] ?? userObj['username'] ?? userObj['name']),
        email: SiteBootstrap.toStr(userObj['email']),
        telegramId: SiteBootstrap.toStr(userObj['telegram_id']),
        coin: SiteBootstrap.toNum(userObj['coin']),
        stardust: SiteBootstrap.toNum(userObj['stardust']),
        rank: SiteBootstrap.toNum(userObj['rank']),
        isAdmin: isAdmin
      };
    } catch (_e) {
      return null;
    }
  }

  static parsePostConfig(html: string): PostConfig {
    const config = createEmptyPostConfig();
    const decoded = SiteBootstrap.decodeOrNull(html);
    if (!decoded) {
      return config;
    }
    try {
      const root = JSON.parse(decoded) as Record<string, Object>;
      const postData = root['postData'] as Record<string, Object> | undefined;
      if (!postData || typeof postData !== 'object') {
        return config;
      }
      config.postTitle = SiteBootstrap.toStr(postData['title']);
      config.postRank = SiteBootstrap.toNum(postData['rank']);
      if (typeof postData['collected'] === 'boolean') {
        config.collected = Boolean(postData['collected']);
      }
      if (postData['collectionCount'] !== undefined && postData['collectionCount'] !== null) {
        const cnt = SiteBootstrap.toNum(postData['collectionCount'], -1);
        if (cnt >= 0) {
          config.collectionCount = cnt;
        }
      }

      const comments = postData['comments'];
      if (Array.isArray(comments)) {
        for (let i = 0; i < comments.length; i++) {
          const c = comments[i] as Record<string, Object>;
          if (!c || typeof c !== 'object') {
            continue;
          }
          const cid = SiteBootstrap.toNum(c['commentId']);
          if (cid <= 0) {
            continue;
          }
          config.reactions.set(cid, {
            likeCount: SiteBootstrap.toNum(c['likeCount']),
            dislikeCount: SiteBootstrap.toNum(c['dislikeCount']),
            upvoteCount: SiteBootstrap.toNum(c['upvoteCount']),
            liked: Boolean(c['liked']),
            disliked: Boolean(c['disliked']),
            upvoted: Boolean(c['upvoted'])
          });
          if (Boolean(c['blocked'])) {
            config.blockedCommentIds.add(cid);
          }
          if (Boolean(c['hot'])) {
            config.hotCommentIds.add(cid);
          }
          const poster = c['poster'] as Record<string, Object> | undefined;
          if (poster && typeof poster === 'object' && Boolean(poster['isMe'])) {
            config.ownCommentIds.add(cid);
          }
          const md = SiteBootstrap.toStr(c['markdown']);
          if (md.length > 0) {
            config.rawMarkdownByCommentId.set(cid, md);
          }
          const timeObj = c['time'] as Record<string, Object> | undefined;
          if (timeObj && typeof timeObj === 'object') {
            const edDate = SiteBootstrap.toStr(timeObj['editedDate']);
            const edRel = SiteBootstrap.toStr(timeObj['editedDateRel']);
            const edAbs = SiteBootstrap.toStr(timeObj['editedDateFormated']);
            if (edDate.length > 0 || edRel.length > 0 || edAbs.length > 0) {
              config.editedTimes.set(cid, { relative: edRel, absolute: edAbs });
            }
          }
        }
      }
    } catch (_e) {
      // Never lose post rendering over malformed __config__
    }
    return config;
  }

  private static toStr(val: Object | undefined | null): string {
    if (val === undefined || val === null) {
      return '';
    }
    return String(val).trim();
  }

  private static toNum(val: Object | undefined | null, fallback: number = 0): number {
    if (val === undefined || val === null) {
      return fallback;
    }
    const n = Number(val);
    return isNaN(n) ? fallback : Math.floor(n);
  }
}
