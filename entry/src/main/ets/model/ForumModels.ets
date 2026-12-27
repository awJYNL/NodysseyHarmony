import { RichNode } from './RichNode';

export interface Board {
  slug: string;
  title: string;
  description: string;
  adminOnly: boolean;
}

export interface PostSummary {
  postId: number;
  title: string;
  authorName: string;
  authorUid: number;
  avatarUrl: string;
  categoryTitle: string;
  categorySlug: string;
  viewCount: number;
  commentCount: number;
  lastActiveText: string;
  lastActiveTitle: string;
  lastCommenterName: string;
  isPinned: boolean;
  isAwarded: boolean;
  isBlocked: boolean;
  isLocked: boolean;
  lockLevel: number;
  // Local read-mark enrichment
  isRead: boolean;
  newReplyCount: number;
}

export interface PostListPage {
  posts: PostSummary[];
  page: number;
  hasNextPage: boolean;
  totalPages: number;
}

export interface PostReactions {
  likeCount: number;
  dislikeCount: number;
  upvoteCount: number;
  liked: boolean;
  disliked: boolean;
  upvoted: boolean;
}

export interface PostContent {
  commentId: number;
  floor: string;
  floorNumber: number;
  authorName: string;
  authorUid: number;
  avatarUrl: string;
  isOriginalPoster: boolean;
  badges: string[];
  createdAtText: string;
  createdAtTitle: string;
  categoryTitle: string;
  nodes: RichNode[];
  rawMarkdown: string;
  isEdited: boolean;
  editedAtText: string;
  editedAtTitle: string;
  signatureNodes: RichNode[];
  reactions: PostReactions | null;
  isBlocked: boolean;
  isMine: boolean;
  isHot: boolean;
}

export interface PostDetail {
  postId: number;
  title: string;
  rank: number;
  body: PostContent | null;
  comments: PostContent[];
  page: number;
  totalPages: number;
  hasNextPage: boolean;
  collected: boolean | null;
  collectionCount: number | null;
  isAwarded: boolean | null;
}

export interface ReadingPosition {
  postId: number;
  page: number;
  floorNumber: number;
  updatedAt: number;
}

export interface ReadHistoryEntry {
  postId: number;
  title: string;
  authorName: string;
  categoryTitle: string;
  lastSeenCommentCount: number;
  readAt: number;
}

export interface UserProfile {
  uid: number;
  name: string;
  avatarUrl: string;
  rank: number;
  createdAt: string;
  chickenCount: number;
  starCount: number;
  streakDays: number;
  bio: string;
  readme: string;
  topicCount: number;
  commentCount: number;
  followed: boolean | null;
  isAdmin: boolean;
}

export interface UserSearchResult {
  uid: number;
  name: string;
  avatarUrl: string;
  rank: number;
  bio: string;
}

export interface SpaceTopicItem {
  postId: number;
  title: string;
  categoryTitle: string;
  createdAtText: string;
  commentCount: number;
  viewCount: number;
}

export interface SpaceCommentItem {
  postId: number;
  postTitle: string;
  floor: string;
  snippet: string;
  createdAtText: string;
}

export interface NotificationCounts {
  replies: number;
  mentions: number;
  messages: number;
  overlap: number;
}

export interface NotificationSourceRef {
  category: 'at-me' | 'reply-to-me';
  viewedField: 'atMe' | 'replys';
  viewedId: number;
  isUnread: boolean;
}

export interface ForumNotification {
  id: string;
  sources: NotificationSourceRef[];
  commentId: number;
  postId: number;
  floor: string;
  floorNumber: number;
  actorUid: number;
  actorName: string;
  avatarUrl: string;
  threadTitle: string;
  createdAtMillis: number;
  createdAtText: string;
  isReply: boolean;
  isMention: boolean;
  isUnread: boolean;
}

export interface MessageConversation {
  uid: number;
  userName: string;
  avatarUrl: string;
  snippet: string;
  isSnippetMine: boolean;
  updatedAtMillis: number;
  updatedAtText: string;
  unreadCount: number;
  isSystem: boolean;
}

export interface DirectMessage {
  id: string;
  isMine: boolean;
  content: string;
  isMarkdown: boolean;
  sentAtMillis: number;
  sentAtText: string;
}

export interface MessageThread {
  uid: number;
  userName: string;
  avatarUrl: string;
  level: number;
  messages: DirectMessage[];
  unreadIds: number[];
  createdAt: string;
}

export interface DailyQuota {
  used: number;
  total: number;
  isKnown: boolean;
}

export interface GrowthSnapshot {
  level: number;
  chickenCount: number;
  starCount: number;
  postQuota: DailyQuota;
  commentQuota: DailyQuota;
  attendanceQuota: DailyQuota;
  feedingQuota: DailyQuota;
}

export interface AttendanceResult {
  success: boolean;
  gain: number;
  message: string;
}

export interface AttendanceBoardEntry {
  uid: number;
  name: string;
  gain: number;
  timeText: string;
}

export interface PostDraft {
  title: string;
  body: string;
  boardSlug: string;
  boardTitle: string;
  permissionRank: number;
  savedAt: number;
}

export interface CommentDraft {
  postId: number;
  body: string;
  replyToFloor: number;
  replyToAuthor: string;
  savedAt: number;
}

export type ThemeMode = 'auto' | 'light' | 'dark';
export type ThemePreset = 'classic' | 'ink_paper';
export type TerminalThemeMode = 'follow' | 'light' | 'dark';
export type NestedReplyMode = 'off' | 'grouped' | 'tree' | 'inline';

export interface AppSettings {
  themeMode: ThemeMode;
  themePreset: ThemePreset;
  fontScale: number;
  showBlockedContent: boolean;
  hideSignatures: boolean;
  terminalTheme: TerminalThemeMode;
  nestedReplyMode: NestedReplyMode;
  readHistoryLimit: number;
}

export interface VoteItemModel {
  id: number;
  text: string;
  count: number;
  voted: boolean;
}

export interface VoteModel {
  id: number;
  title: string;
  uid: number;
  isPublic: boolean;
  locked: boolean;
  multiple: boolean;
  hasVoted: boolean;
  totalVotes: number;
  items: VoteItemModel[];
}

export interface SignInOutcome {
  success: boolean;
  need2FA: boolean;
  otpSession: string;
  message: string;
}

export interface RouteNavParams {
  postId: number;
  page: number;
  targetFloor: number;
  postTitle: string;
  uid: number;
  userName: string;
  webUrl: string;
  webTitle: string;
  webMode: 'sign_in' | 'challenge' | 'manage';
  editPostId: number;
  editTitle: string;
  editBody: string;
  editRank: number;
  editBoardSlug: string;
  collectionMode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments';
}

export function createEmptyRouteParams(): RouteNavParams {
  return {
    postId: 0,
    page: 1,
    targetFloor: 0,
    postTitle: '',
    uid: 0,
    userName: '',
    webUrl: '',
    webTitle: '',
    webMode: 'sign_in',
    editPostId: 0,
    editTitle: '',
    editBody: '',
    editRank: 0,
    editBoardSlug: '',
    collectionMode: 'bookmarks'
  };
}
