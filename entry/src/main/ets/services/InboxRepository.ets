import {
  DirectMessage,
  ForumNotification,
  MessageConversation,
  MessageThread,
  NotificationCounts,
  NotificationSourceRef
} from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { MarkdownParser } from '../core/MarkdownParser';
import { HttpTransport } from './HttpTransport';

interface RawMessageItem {
  id: string;
  senderId: number;
  receiverId: number;
  senderName: string;
  receiverName: string;
  content: string;
  isMarkdown: boolean;
  viewed: boolean;
  createdAtMillis: number;
  createdAtText: string;
}

/**
 * Handles Notifications (merged & deduplicated `@me` + `reply-to-me`) and Direct Messages.
 */
export class InboxRepository {
  private static instance: InboxRepository;
  private readonly http: HttpTransport = HttpTransport.getInstance();
  private counts: NotificationCounts = { replies: 0, mentions: 0, messages: 0, overlap: 0 };

  private constructor() {}

  static getInstance(): InboxRepository {
    if (!InboxRepository.instance) {
      InboxRepository.instance = new InboxRepository();
    }
    return InboxRepository.instance;
  }

  getCachedCounts(): NotificationCounts {
    return this.counts;
  }

  clearCounts(): void {
    this.counts = { replies: 0, mentions: 0, messages: 0, overlap: 0 };
    AppStorage.setOrCreate('unreadTotalCount', 0);
  }

  async refreshUnreadCounts(): Promise<NotificationCounts> {
    const body = await this.http.getJson(
      NodeSeekSite.PATH_UNREAD_COUNT,
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const replies = this.readCount(root, ['reply', 'replyCount']);
    const mentions = this.readCount(root, ['atMe', 'at_me', 'mention']);
    const messages = this.readCount(root, ['message', 'messages', 'msg']);
    this.counts = {
      replies: replies,
      mentions: mentions,
      messages: messages,
      overlap: this.counts.overlap
    };
    const total = Math.max(0, replies + mentions - this.counts.overlap) + messages;
    AppStorage.setOrCreate('unreadTotalCount', total);
    return this.counts;
  }

  async fetchMergedInteractions(page: number = 1): Promise<ForumNotification[]> {
    const referer = `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`;
    const results = await Promise.all([
      this.http.getJson(NodeSeekSite.notificationListPath('reply-to-me', page), referer),
      this.http.getJson(NodeSeekSite.notificationListPath('at-me', page), referer)
    ]);

    const replies = this.parseNotificationList(results[0], 'reply-to-me', 'replys');
    const mentions = this.parseNotificationList(results[1], 'at-me', 'atMe');

    // Merge & deduplicate by commentId (fallback: postId + floorNumber)
    const mergedMap = new Map<string, ForumNotification>();
    let overlapUnread = 0;

    const ingest = (list: ForumNotification[]): void => {
      for (let i = 0; i < list.length; i++) {
        const item = list[i];
        const key = item.commentId > 0
          ? `cid:${item.commentId}`
          : (item.postId > 0 && item.floorNumber > 0 ? `pf:${item.postId}:${item.floorNumber}` : `id:${item.id}`);
        const existing = mergedMap.get(key);
        if (!existing) {
          mergedMap.set(key, item);
        } else {
          const combinedSources: NotificationSourceRef[] = [...existing.sources, ...item.sources];
          if (existing.isUnread && item.isUnread) {
            overlapUnread += 1;
          }
          existing.sources = combinedSources;
          existing.isReply = existing.isReply || item.isReply;
          existing.isMention = existing.isMention || item.isMention;
          existing.isUnread = existing.isUnread || item.isUnread;
          if (item.createdAtMillis > existing.createdAtMillis) {
            existing.createdAtMillis = item.createdAtMillis;
            existing.createdAtText = item.createdAtText;
          }
        }
      }
    };

    ingest(replies);
    ingest(mentions);

    this.counts.overlap = overlapUnread;
    const list: ForumNotification[] = [];
    mergedMap.forEach((val: ForumNotification) => {
      list.push(val);
    });
    list.sort((a: ForumNotification, b: ForumNotification) => b.createdAtMillis - a.createdAtMillis);
    return list;
  }

  async markNotificationRead(item: ForumNotification): Promise<void> {
    const referer = `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`;
    const byCategory = new Map<'at-me' | 'reply-to-me', number[]>();
    for (let i = 0; i < item.sources.length; i++) {
      const s = item.sources[i];
      if (!s.isUnread || s.viewedId <= 0) {
        continue;
      }
      const arr = byCategory.get(s.category) ?? [];
      arr.push(s.viewedId);
      byCategory.set(s.category, arr);
    }

    const replyIds = byCategory.get('reply-to-me');
    if (replyIds && replyIds.length > 0) {
      await this.http.postJson(
        NodeSeekSite.markViewedPath('reply-to-me', false),
        JSON.stringify({ replys: replyIds }),
        referer,
        undefined,
        true
      );
    }
    const atIds = byCategory.get('at-me');
    if (atIds && atIds.length > 0) {
      await this.http.postJson(
        NodeSeekSite.markViewedPath('at-me', false),
        JSON.stringify({ atMe: atIds }),
        referer,
        undefined,
        true
      );
    }
    try {
      await this.refreshUnreadCounts();
    } catch (_e) {
      // ignore refresh failure after mark
    }
  }

  async markAllInteractionsRead(): Promise<void> {
    const referer = `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`;
    await Promise.all([
      this.http.postJson(NodeSeekSite.markViewedPath('reply-to-me', true), '', referer, undefined, true),
      this.http.postJson(NodeSeekSite.markViewedPath('at-me', true), '', referer, undefined, true)
    ]);
    await this.refreshUnreadCounts();
  }

  async fetchConversations(selfUid: number): Promise<MessageConversation[]> {
    const referer = `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`;
    const body = await this.http.getJson(NodeSeekSite.notificationListPath('message', 1), referer);
    const root = JSON.parse(body) as Record<string, Object>;
    const rawRows = this.extractMessageRows(root);
    const ownUid = this.inferOwnUid(rawRows, selfUid);

    const grouped = new Map<number, RawMessageItem[]>();
    for (let i = 0; i < rawRows.length; i++) {
      const r = rawRows[i];
      let counterpart = 0;
      if (r.receiverId <= 0) {
        counterpart = r.senderId;
      } else if (r.senderId <= 0) {
        counterpart = r.receiverId;
      } else if (ownUid > 0 && r.senderId === ownUid) {
        counterpart = r.receiverId;
      } else {
        counterpart = r.senderId;
      }
      if (counterpart <= 0) {
        continue;
      }
      const bucket = grouped.get(counterpart) ?? [];
      bucket.push(r);
      grouped.set(counterpart, bucket);
    }

    const conversations: MessageConversation[] = [];
    grouped.forEach((rows: RawMessageItem[], uid: number) => {
      rows.sort((a: RawMessageItem, b: RawMessageItem) => b.createdAtMillis - a.createdAtMillis);
      const newest = rows[0];
      let name = '';
      for (let i = 0; i < rows.length; i++) {
        const candidate = rows[i].senderId === uid ? rows[i].senderName : rows[i].receiverName;
        if (candidate.length > 0) {
          name = candidate;
          break;
        }
      }
      if (name.length === 0) {
        name = `UID ${uid}`;
      }
      const isSystem = name === '系统通知';
      let unreadCount = 0;
      for (let i = 0; i < rows.length; i++) {
        if (!rows[i].viewed && rows[i].senderId === uid) {
          unreadCount += 1;
        }
      }
      conversations.push({
        uid: uid,
        userName: name,
        avatarUrl: isSystem ? '' : NodeSeekSite.avatarUrl(uid),
        snippet: MarkdownParser.flattenPreview(newest.content),
        isSnippetMine: ownUid > 0 && newest.senderId === ownUid,
        updatedAtMillis: newest.createdAtMillis,
        updatedAtText: newest.createdAtText,
        unreadCount: unreadCount,
        isSystem: isSystem
      });
    });

    conversations.sort((a: MessageConversation, b: MessageConversation) => {
      if (a.isSystem !== b.isSystem) {
        return a.isSystem ? -1 : 1;
      }
      return b.updatedAtMillis - a.updatedAtMillis;
    });
    return conversations;
  }

  async fetchMessageThread(uid: number): Promise<MessageThread> {
    const body = await this.http.getJson(
      NodeSeekSite.messageThreadPath(uid),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.messageThreadWebPath(uid)}`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const talkTo = root['talkTo'] as Record<string, Object> | undefined;
    const rawRows = this.extractMessageRows(root);
    rawRows.sort((a: RawMessageItem, b: RawMessageItem) => a.createdAtMillis - b.createdAtMillis);

    const messages: DirectMessage[] = [];
    const unreadIds: number[] = [];
    for (let i = 0; i < rawRows.length; i++) {
      const r = rawRows[i];
      const isMine = r.senderId !== uid;
      messages.push({
        id: r.id || `m_${i}`,
        isMine: isMine,
        content: r.content,
        isMarkdown: r.isMarkdown,
        sentAtMillis: r.createdAtMillis,
        sentAtText: r.createdAtText
      });
      const numId = parseInt(r.id, 10);
      if (!r.viewed && r.senderId === uid && !isNaN(numId) && numId > 0) {
        unreadIds.push(numId);
      }
    }

    const userName = talkTo
      ? String(talkTo['member_name'] ?? talkTo['username'] ?? talkTo['name'] ?? `UID ${uid}`)
      : `UID ${uid}`;
    const level = talkTo ? Number(talkTo['rank'] ?? 0) : 0;
    const createdAt = talkTo ? String(talkTo['created_at'] ?? talkTo['createdAt'] ?? '') : '';

    return {
      uid: uid,
      userName: userName,
      avatarUrl: userName === '系统通知' ? '' : NodeSeekSite.avatarUrl(uid),
      level: isNaN(level) ? 0 : level,
      messages: messages,
      unreadIds: unreadIds,
      createdAt: createdAt
    };
  }

  async markMessagesRead(messageIds: number[]): Promise<void> {
    if (messageIds.length === 0) {
      return;
    }
    await this.http.postJson(
      NodeSeekSite.PATH_MESSAGE_MARK_VIEWED,
      JSON.stringify({ messages: messageIds }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`,
      undefined,
      true
    );
    try {
      await this.refreshUnreadCounts();
    } catch (_e) {
      // ignore
    }
  }

  async markAllMessagesRead(): Promise<void> {
    await this.http.postJson(
      NodeSeekSite.PATH_MESSAGE_MARK_VIEWED_ALL,
      '',
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_NOTIFICATION_WEB}`,
      undefined,
      true
    );
    await this.refreshUnreadCounts();
  }

  async sendDirectMessage(uid: number, content: string, markdown: boolean): Promise<void> {
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_MESSAGE_SEND,
      JSON.stringify({
        receiverUid: uid,
        content: content.trim(),
        markdown: markdown
      }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.messageThreadWebPath(uid)}`,
      undefined,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? root['error'] ?? '发送私信失败'));
    }
  }

  private parseNotificationList(
    body: string,
    category: 'at-me' | 'reply-to-me',
    viewedField: 'atMe' | 'replys'
  ): ForumNotification[] {
    const root = JSON.parse(body) as Object;
    if (root && typeof root === 'object' && !Array.isArray(root)) {
      const rec = root as Record<string, Object>;
      if (rec['success'] === false) {
        throw new SiteException('unknown', String(rec['message'] ?? '获取通知失败'));
      }
    }
    const rows = this.findObjectArray(root, [
      'replyList',
      'atList',
      'msgArray',
      'notifications',
      'list',
      'data',
      'atMe',
      'replys'
    ]);
    const out: ForumNotification[] = [];
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      const rowId = Number(r['id'] ?? 0);
      const commentId = Number(r['comment_id'] ?? r['commentId'] ?? 0);
      const postId = Number(r['post_id'] ?? r['postId'] ?? 0);
      const floorNum = Number(r['floor_id'] ?? r['floorId'] ?? 0);
      const actorUid = Number(r['commenter_id'] ?? r['sender_id'] ?? r['uid'] ?? 0);
      const actorName = String(r['commenter_name'] ?? r['sender_name'] ?? r['username'] ?? 'NodeSeek 用户');
      const title = String(r['title'] ?? '').trim();
      const viewed = this.readBoolField(r, ['viewed', 'is_read', 'read'], false);
      const createdRaw = String(r['created_at'] ?? r['createdAt'] ?? '');
      const millis = this.parseTimestampMillis(createdRaw);

      out.push({
        id: rowId > 0 ? `${category}_${rowId}` : `${category}_${postId}_${floorNum}_${i}`,
        sources: [{
          category: category,
          viewedField: viewedField,
          viewedId: rowId,
          isUnread: !viewed
        }],
        commentId: isNaN(commentId) ? 0 : commentId,
        postId: isNaN(postId) ? 0 : postId,
        floor: floorNum > 0 ? `#${floorNum}` : '',
        floorNumber: isNaN(floorNum) ? 0 : floorNum,
        actorUid: isNaN(actorUid) ? 0 : actorUid,
        actorName: actorName,
        avatarUrl: actorUid > 0 ? NodeSeekSite.avatarUrl(actorUid) : '',
        threadTitle: title,
        createdAtMillis: millis,
        createdAtText: this.formatRelativeTime(millis, createdRaw),
        isReply: category === 'reply-to-me',
        isMention: category === 'at-me',
        isUnread: !viewed
      });
    }
    return out;
  }

  private extractMessageRows(root: Object): RawMessageItem[] {
    const rows = this.findObjectArray(root, [
      'msgArray',
      'messageList',
      'conversations',
      'talkArray',
      'messages',
      'list',
      'data'
    ]);
    const out: RawMessageItem[] = [];
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      const content = this.readStringField(r, ['content', 'last_content', 'message', 'excerpt']);
      if (content.length === 0) {
        continue;
      }
      const createdRaw = this.readStringField(r, ['created_at', 'createdAt', 'time', 'sent_at', 'last_time']);
      const millis = this.parseTimestampMillis(createdRaw);
      const sharedName = this.readStringField(r, ['member_name', 'username', 'name']);
      const senderName = this.readStringField(r, ['sender_name', 'from_name']) || sharedName;
      const receiverName = this.readStringField(r, ['receiver_name', 'target_name', 'to_name']) || sharedName;
      out.push({
        id: this.readStringField(r, ['id', 'message_id', 'msg_id', 'max_id']),
        senderId: this.readNumberField(r, ['sender_id', 'from', 'member_id', 'uid', 'senderUid', 'from_uid']),
        receiverId: this.readNumberField(r, ['receiver_id', 'to', 'target_id', 'receiverUid', 'to_uid']),
        senderName: senderName,
        receiverName: receiverName,
        content: content,
        isMarkdown: this.readBoolField(r, ['is_markdown', 'markdown'], true),
        viewed: this.readBoolField(r, ['viewed', 'is_read', 'read'], true),
        createdAtMillis: millis,
        createdAtText: this.formatRelativeTime(millis, createdRaw)
      });
    }
    return out;
  }

  private findObjectArray(node: Object | undefined, preferredKeys: string[]): Record<string, Object>[] {
    if (!node || typeof node !== 'object') {
      return [];
    }
    if (Array.isArray(node)) {
      const arr = node as Object[];
      const objs: Record<string, Object>[] = [];
      for (let i = 0; i < arr.length; i++) {
        const item = arr[i];
        if (item && typeof item === 'object' && !Array.isArray(item)) {
          objs.push(item as Record<string, Object>);
        }
      }
      return objs;
    }
    const rec = node as Record<string, Object>;
    for (let i = 0; i < preferredKeys.length; i++) {
      const k = preferredKeys[i];
      if (rec[k] !== undefined && rec[k] !== null) {
        const found = this.findObjectArray(rec[k], preferredKeys);
        if (found.length > 0) {
          return found;
        }
      }
    }
    const allKeys = Object.keys(rec);
    for (let i = 0; i < allKeys.length; i++) {
      const k = allKeys[i];
      if (preferredKeys.indexOf(k) >= 0) {
        continue;
      }
      const val = rec[k];
      if (val && typeof val === 'object') {
        const found = this.findObjectArray(val, preferredKeys);
        if (found.length > 0) {
          return found;
        }
      }
    }
    return [];
  }

  private readStringField(r: Record<string, Object>, keys: string[]): string {
    for (let i = 0; i < keys.length; i++) {
      const v = r[keys[i]];
      if (v !== undefined && v !== null) {
        const s = String(v).trim();
        if (s.length > 0 && s !== 'null' && s !== 'undefined') {
          return s;
        }
      }
    }
    return '';
  }

  private readNumberField(r: Record<string, Object>, keys: string[]): number {
    for (let i = 0; i < keys.length; i++) {
      const v = r[keys[i]];
      if (v !== undefined && v !== null && v !== '') {
        const n = Number(v);
        if (!isNaN(n) && n > 0) {
          return Math.floor(n);
        }
      }
    }
    return 0;
  }

  private readBoolField(r: Record<string, Object>, keys: string[], defaultValue: boolean): boolean {
    for (let i = 0; i < keys.length; i++) {
      const v = r[keys[i]];
      if (v === undefined || v === null) {
        continue;
      }
      if (typeof v === 'boolean') {
        return v;
      }
      if (typeof v === 'number') {
        return v !== 0;
      }
      const s = String(v).trim().toLowerCase();
      if (s === 'true' || s === '1') {
        return true;
      }
      if (s === 'false' || s === '0') {
        return false;
      }
    }
    return defaultValue;
  }

  private inferOwnUid(rows: RawMessageItem[], knownSelfUid: number): number {
    if (knownSelfUid > 0) {
      return knownSelfUid;
    }
    if (rows.length === 0) {
      return 0;
    }
    let commonSet: number[] = [];
    if (rows[0].senderId > 0) {
      commonSet.push(rows[0].senderId);
    }
    if (rows[0].receiverId > 0 && commonSet.indexOf(rows[0].receiverId) < 0) {
      commonSet.push(rows[0].receiverId);
    }
    for (let i = 1; i < rows.length; i++) {
      const next: number[] = [];
      for (let j = 0; j < commonSet.length; j++) {
        if (commonSet[j] === rows[i].senderId || commonSet[j] === rows[i].receiverId) {
          next.push(commonSet[j]);
        }
      }
      commonSet = next;
    }
    if (commonSet.length === 1) {
      return commonSet[0];
    }
    return rows[0].receiverId;
  }

  private readCount(root: Record<string, Object>, keys: string[]): number {
    const containers: Record<string, Object>[] = [root];
    if (root['unreadCount'] && typeof root['unreadCount'] === 'object') {
      containers.push(root['unreadCount'] as Record<string, Object>);
    }
    if (root['data'] && typeof root['data'] === 'object') {
      containers.push(root['data'] as Record<string, Object>);
    }
    for (let c = 0; c < containers.length; c++) {
      for (let i = 0; i < keys.length; i++) {
        const v = containers[c][keys[i]];
        if (v !== undefined && v !== null) {
          const n = Number(v);
          if (!isNaN(n)) {
            return Math.max(0, Math.floor(n));
          }
        }
      }
    }
    return 0;
  }

  private parseTimestampMillis(raw: string): number {
    if (!raw || raw.length === 0) {
      return 0;
    }
    const asNum = Number(raw);
    if (!isNaN(asNum) && asNum > 1000000000) {
      return asNum < 1000000000000 ? asNum * 1000 : asNum;
    }
    const parsed = Date.parse(raw);
    return isNaN(parsed) ? 0 : parsed;
  }

  private formatRelativeTime(millis: number, fallback: string): string {
    if (millis <= 0) {
      return fallback;
    }
    const diffSec = Math.floor((Date.now() - millis) / 1000);
    if (diffSec < 60) {
      return '刚刚';
    }
    if (diffSec < 3600) {
      return `${Math.floor(diffSec / 60)} 分钟前`;
    }
    if (diffSec < 86400) {
      return `${Math.floor(diffSec / 3600)} 小时前`;
    }
    if (diffSec < 86400 * 30) {
      return `${Math.floor(diffSec / 86400)} 天前`;
    }
    const d = new Date(millis);
    const mm = String(d.getMonth() + 1).padStart(2, '0');
    const dd = String(d.getDate()).padStart(2, '0');
    return `${d.getFullYear()}-${mm}-${dd}`;
  }
}
