import { PostSummary, UserProfile } from './ForumModels';
import { ThemeTokens } from '../common/Theme';

export interface TradeBadgeInfo {
  label: string;
  bg: string;
  color: string;
  isClosed: boolean;
}

export interface CommentItem {
  id: string;
  commentId: number;
  floor: number;
  author: string;
  authorUid: number;
  avatarUrl: string;
  level: number;
  timeAgo: string;
  content: string;
  drumsticks: number;
  liked: boolean;
  upvotes: number;
  upvoted: boolean;
  quoteAuthor: string;
  quoteText: string;
  isOp: boolean;
}

export interface PostItem {
  id: string;
  postId: number;
  title: string;
  category: string;
  categorySlug: string;
  author: string;
  authorUid: number;
  avatarUrl: string;
  avatarColor: string;
  level: number;
  timeAgo: string;
  replies: number;
  views: number;
  summary: string;
  content: string;
  codeSnippet: string;
  isPinned: boolean;
  isAwarded: boolean;
  isLocked: boolean;
  lockLevel: number;
  isRead: boolean;
  newReplyCount: number;
  isLive: boolean;
  comments: CommentItem[];
}

export interface SectionMeta {
  name: string;
  slug: string;
  desc: string;
  todayCount: number;
  pastelKind: 'mist' | 'lavender' | 'coral' | 'cyan';
}

export interface InteractNotification {
  id: string;
  postId: number;
  floor: number;
  actor: string;
  avatarUrl: string;
  avatarColor: string;
  badgeText: string;
  badgeKind: 'lavender' | 'cyan';
  timeAgo: string;
  bodyText: string;
  quoteText: string;
  isUnread: boolean;
}

export interface DmMessageItem {
  id: string;
  fromMe: boolean;
  text: string;
  time: string;
}

export interface DmThreadItem {
  id: string;
  uid: number;
  user: string;
  avatarUrl: string;
  avatarColor: string;
  topic: string;
  time: string;
  unread: number;
  isLive: boolean;
  messages: DmMessageItem[];
}

export interface VpsReminderItem {
  id: string;
  name: string;
  priceSpec: string;
  expiryDate: string;
  daysLeft: number;
}

export interface AccountPreset {
  username: string;
  initial: string;
  avatarColor: string;
  meta: string;
  uid: number;
  tag: string;
}

export interface NavDetailParam {
  postId: number;
  postItem: PostItem | null;
  page: number;
  targetFloor: number;
}

export interface NavDmParam {
  uid: number;
  thread: DmThreadItem | null;
}

export interface NavWebParam {
  url: string;
  title: string;
  mode: 'sign_in' | 'challenge' | 'manage';
}

export interface NavUserParam {
  uid: number;
  userName: string;
}

export interface NavCollectionParam {
  mode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments';
  uid: number;
}

export interface CategoryFilterItem {
  title: string;
  slug: string;
}

const AVATAR_PALETTE: string[] = [
  '#D45B7A', '#006874', '#4F46E5', '#0D9488', '#3B82F6', '#7C3AED', '#EA580C', '#64748B'
];

export class ModelsHelper {
  static readonly FEED_CATEGORIES: CategoryFilterItem[] = [
    { title: '全部', slug: '' },
    { title: '日常', slug: 'daily' },
    { title: '技术', slug: 'tech' },
    { title: '交易', slug: 'trade' },
    { title: '测评', slug: 'review' },
    { title: '情报', slug: 'info' },
    { title: '拼车', slug: 'carpool' },
    { title: '推广', slug: 'promotion' }
  ];

  static readonly SECTIONS_LIST: SectionMeta[] = [
    { name: '日常', slug: 'daily', desc: '灌水闲聊与生活分享', todayCount: 412, pastelKind: 'mist' },
    { name: '技术', slug: 'tech', desc: 'Docker、网络运维与开源', todayCount: 289, pastelKind: 'lavender' },
    { name: '交易', slug: 'trade', desc: '二手 VPS 出收与域名转让', todayCount: 318, pastelKind: 'coral' },
    { name: '测评', slug: 'review', desc: '三网路由、解锁与跑分', todayCount: 164, pastelKind: 'cyan' },
    { name: '情报', slug: 'info', desc: '黑五闪购与主机商促销', todayCount: 95, pastelKind: 'lavender' },
    { name: '推广', slug: 'promotion', desc: '商家官方活动与优惠码', todayCount: 68, pastelKind: 'mist' },
    { name: '拼车', slug: 'carpool', desc: '流媒体与大盘鸡合租', todayCount: 47, pastelKind: 'cyan' },
    { name: '贴图', slug: 'photo-share', desc: '桌面设备与探针秀', todayCount: 35, pastelKind: 'coral' }
  ];

  static pickAvatarColor(name: string): string {
    let hash = 0;
    for (let i = 0; i < name.length; i++) {
      hash = (hash * 31 + name.charCodeAt(i)) >>> 0;
    }
    return AVATAR_PALETTE[hash % AVATAR_PALETTE.length];
  }

  static stripTradePrefix(title: string): string {
    return title.replace(/^\[(出|收|已出|已收|封车)\]\s*/, '').replace(/^【(出|收|已出|已收|封车)】\s*/, '');
  }

  static resolveTradeBadge(post: PostItem, tokens: ThemeTokens): TradeBadgeInfo {
    if (/已出|已收|封车/.test(post.title)) {
      return {
        label: '已结',
        bg: tokens.bgElevated,
        color: tokens.textMuted,
        isClosed: true
      };
    }
    const isTrade = post.category === '交易' || post.categorySlug === 'trade';
    if ((isTrade && post.title.indexOf('出') >= 0) || /^[\[【]出[\]】]/.test(post.title)) {
      return {
        label: '出',
        bg: tokens.pastelCoralBg,
        color: tokens.pastelCoralText,
        isClosed: false
      };
    }
    if ((isTrade && post.title.indexOf('收') >= 0) || /^[\[【]收[\]】]/.test(post.title)) {
      return {
        label: '收',
        bg: tokens.pastelCyanBg,
        color: tokens.pastelCyanText,
        isClosed: false
      };
    }
    if (post.category === '测评' || post.categorySlug === 'review') {
      return {
        label: '测评',
        bg: tokens.pastelLavenderBg,
        color: tokens.pastelLavenderText,
        isClosed: false
      };
    }
    if (post.category === '技术' || post.categorySlug === 'tech' || post.categorySlug === 'dev') {
      return {
        label: post.category || '技术',
        bg: tokens.pastelMistBg,
        color: tokens.pastelMistText,
        isClosed: false
      };
    }
    return {
      label: post.category || '综合',
      bg: tokens.pastelMistBg,
      color: tokens.pastelMistText,
      isClosed: false
    };
  }

  static fromPostSummary(s: PostSummary): PostItem {
    return {
      id: String(s.postId),
      postId: s.postId,
      title: s.title,
      category: s.categoryTitle || '综合',
      categorySlug: s.categorySlug,
      author: s.authorName || 'nodeseek',
      authorUid: s.authorUid,
      avatarUrl: s.avatarUrl,
      avatarColor: ModelsHelper.pickAvatarColor(s.authorName || String(s.postId)),
      level: s.lockLevel > 0 ? s.lockLevel : 0,
      timeAgo: s.lastActiveText || '刚刚',
      replies: s.commentCount,
      views: s.viewCount,
      summary: '',
      content: '',
      codeSnippet: '',
      isPinned: s.isPinned,
      isAwarded: s.isAwarded,
      isLocked: s.isLocked,
      lockLevel: s.lockLevel,
      isRead: s.isRead,
      newReplyCount: s.newReplyCount,
      isLive: true,
      comments: []
    };
  }

  static createMockPosts(): PostItem[] {
    return [
      {
        id: '1002',
        postId: 1002,
        title: '[出] 瓦工 The Plan v2 剩余价值明盘 450 带原邮',
        category: '交易',
        categorySlug: 'trade',
        author: 'mjj_01',
        authorUid: 10001,
        avatarUrl: '',
        avatarColor: '#D45B7A',
        level: 4,
        timeAgo: '3分钟前',
        replies: 18,
        views: 420,
        summary: '',
        content: '2027年3月到期，17个机房随便切，DC6 CN2 GIA 晚高峰稳如老狗。带原邮出，走社区官方中介或先款，有意直接站内私信。',
        codeSnippet: '',
        isPinned: false,
        isAwarded: false,
        isLocked: false,
        lockLevel: 0,
        isRead: false,
        newReplyCount: 0,
        isLive: false,
        comments: [
          {
            id: 'c1',
            commentId: 1,
            floor: 2,
            author: 'cloud_fan',
            authorUid: 10002,
            avatarUrl: '',
            level: 3,
            timeAgo: '2分钟前',
            content: '好价帮顶，可惜刚收了一台 DC9。',
            drumsticks: 1,
            liked: false,
            upvotes: 2,
            upvoted: false,
            quoteAuthor: '',
            quoteText: '',
            isOp: false
          },
          {
            id: 'c2',
            commentId: 2,
            floor: 3,
            author: 'mjj_01',
            authorUid: 10001,
            avatarUrl: '',
            level: 4,
            timeAgo: '1分钟前',
            content: '感谢老哥帮顶！',
            drumsticks: 2,
            liked: false,
            upvotes: 1,
            upvoted: false,
            quoteAuthor: 'cloud_fan',
            quoteText: '好价帮顶，可惜刚收了一台 DC9。',
            isOp: true
          }
        ]
      },
      {
        id: '1003',
        postId: 1003,
        title: '某家日本 IIJ 晚高峰三网路由实测，附融合怪跑分',
        category: '测评',
        categorySlug: 'review',
        author: 'net_ops',
        authorUid: 10003,
        avatarUrl: '',
        avatarColor: '#006874',
        level: 5,
        timeAgo: '12分钟前',
        replies: 36,
        views: 1280,
        summary: '实测晚高峰 21:30 联通直连延迟 52ms，Netflix / Disney+ 全解锁...',
        content: '入手了一台东京小鸡，测了一下晚高峰表现，联通快乐机实锤，电信略有绕路但还能用。以下是融合怪关键输出：',
        codeSnippet:
          '--------------------- 融合怪流媒体 & 路由简测 ---------------------\n' +
          'IPv4 Unlock :  [✓ Netflix]  [✓ Disney+]  [✓ ChatGPT]\n' +
          '上海电信    :  48.2 ms  ->  IIJ 直连 (晚高峰 2% 丢包)\n' +
          '广州联通    :  52.6 ms  ->  IIJ 直连 (0% 丢包, 跑满 500M)\n' +
          '成都移动    :  61.4 ms  ->  CMI -> IIJ (流畅 4K)',
        isPinned: false,
        isAwarded: true,
        isLocked: false,
        lockLevel: 0,
        isRead: false,
        newReplyCount: 0,
        isLive: false,
        comments: [
          {
            id: 'c3',
            commentId: 3,
            floor: 2,
            author: 'user_a',
            authorUid: 10004,
            avatarUrl: '',
            level: 3,
            timeAgo: '8分钟前',
            content: '联通这延迟看着真香，请问晚高峰单线程能跑多少？',
            drumsticks: 3,
            liked: false,
            upvotes: 4,
            upvoted: false,
            quoteAuthor: '',
            quoteText: '',
            isOp: false
          },
          {
            id: 'c4',
            commentId: 4,
            floor: 3,
            author: 'net_ops',
            authorUid: 10003,
            avatarUrl: '',
            level: 5,
            timeAgo: '5分钟前',
            content: '22:00 实测单线程 220Mbps 左右，油管 4K 秒开无压力。',
            drumsticks: 5,
            liked: false,
            upvotes: 8,
            upvoted: false,
            quoteAuthor: 'user_a',
            quoteText: '联通这延迟看着真香，请问晚高峰单线程能跑多少？',
            isOp: true
          }
        ]
      },
      {
        id: '1005',
        postId: 1005,
        title: '[收] 诚心收一台绿云日本软银 2222，明盘溢价可谈',
        category: '交易',
        categorySlug: 'trade',
        author: 'tokyo_go',
        authorUid: 10005,
        avatarUrl: '',
        avatarColor: '#4F46E5',
        level: 3,
        timeAgo: '28分钟前',
        replies: 6,
        views: 195,
        summary: '',
        content: '要求带原邮，IP 干净无墙，走中介费用我出，有出的老哥请带价私信。',
        codeSnippet: '',
        isPinned: false,
        isAwarded: false,
        isLocked: false,
        lockLevel: 0,
        isRead: false,
        newReplyCount: 0,
        isLive: false,
        comments: []
      },
      {
        id: '1006',
        postId: 1006,
        title: 'Docker Compose 一键部署 Komari 轻量探针教程',
        category: '技术',
        categorySlug: 'tech',
        author: 'dev_lin',
        authorUid: 10006,
        avatarUrl: '',
        avatarColor: '#0D9488',
        level: 4,
        timeAgo: '45分钟前',
        replies: 24,
        views: 870,
        summary: '内存占用不到 30MB，自带高颜值暗黑仪表盘与 Telegram 离线告警...',
        content: '最近把哪吒换成了更轻量的 Komari 探针，小内存 512M 机器跑起来毫无压力，分享一下我的 docker-compose.yml 配置：',
        codeSnippet:
          'services:\n' +
          '  komari:\n' +
          '    image: ghcr.io/komari-monitor/komari:latest\n' +
          '    restart: unless-stopped\n' +
          '    ports:\n' +
          '      - "25774:25774"\n' +
          '    volumes:\n' +
          '      - ./data:/app/data',
        isPinned: false,
        isAwarded: false,
        isLocked: false,
        lockLevel: 0,
        isRead: false,
        newReplyCount: 0,
        isLive: false,
        comments: []
      },
      {
        id: '1004',
        postId: 1004,
        title: '[已出] RackNerd 圣何塞 1C1G 年付 $10.98 传家宝',
        category: '交易',
        categorySlug: 'trade',
        author: 'vps_lover',
        authorUid: 10007,
        avatarUrl: '',
        avatarColor: '#64748B',
        level: 3,
        timeAgo: '1小时前',
        replies: 9,
        views: 315,
        summary: '',
        content: '已出给 3 楼老哥，感谢帮顶，封贴。',
        codeSnippet: '',
        isPinned: false,
        isAwarded: false,
        isLocked: false,
        lockLevel: 0,
        isRead: false,
        newReplyCount: 0,
        isLive: false,
        comments: []
      }
    ];
  }

  static createPinnedAnnouncement(): PostItem {
    return {
      id: '1001',
      postId: 1001,
      title: '交易区防骗指南与中介规则（2026 修订版）',
      category: '交易',
      categorySlug: 'trade',
      author: 'admin',
      authorUid: 1,
      avatarUrl: '',
      avatarColor: '#006874',
      level: 6,
      timeAgo: '置顶',
      replies: 128,
      views: 9420,
      summary: '',
      content: '1. 交易请务必核实站内私信与用户等级；\n2. 高价机器或带原邮账号强烈建议走社区官方担保中介；\n3. 任何引导跳转外部陌生链接支付的行为请立即举报。',
      codeSnippet: '',
      isPinned: true,
      isAwarded: false,
      isLocked: true,
      lockLevel: 0,
      isRead: false,
      newReplyCount: 0,
      isLive: false,
      comments: []
    };
  }

  static createMockInteractions(): InteractNotification[] {
    return [
      {
        id: 'int1',
        postId: 1003,
        floor: 3,
        actor: 'net_ops',
        avatarUrl: '',
        avatarColor: '#006874',
        badgeText: '回复了你',
        badgeKind: 'lavender',
        timeAgo: '5分钟前',
        bodyText: '22:00 实测单线程 220Mbps 左右，油管 4K 秒开无压力。',
        quoteText: '你的评论：联通这延迟看着真香，请问晚高峰单线程能跑多少？',
        isUnread: true
      },
      {
        id: 'int2',
        postId: 1002,
        floor: 2,
        actor: 'mjj_01',
        avatarUrl: '',
        avatarColor: '#D45B7A',
        badgeText: '投喂 🍗 +1',
        badgeKind: 'cyan',
        timeAgo: '22分钟前',
        bodyText: '赞赏了你在《瓦工 The Plan v2 剩余价值明盘 450》中的回复。',
        quoteText: '',
        isUnread: true
      }
    ];
  }

  static createMockDmThreads(): DmThreadItem[] {
    return [
      {
        id: 'dm1',
        uid: 10001,
        user: 'mjj_01',
        avatarUrl: '',
        avatarColor: '#D45B7A',
        topic: '瓦工 The Plan v2 剩余价值出',
        time: '2分钟前',
        unread: 2,
        isLive: false,
        messages: [
          { id: 'm1', fromMe: false, text: '老哥，The Plan v2 还在的，带原邮 450 明盘。', time: '09:36' },
          { id: 'm2', fromMe: true, text: '可以走官方中介吗？费用我出。', time: '09:38' },
          { id: 'm3', fromMe: false, text: '没问题，你开好中介贴把链接发我即可。', time: '09:39' }
        ]
      },
      {
        id: 'dm2',
        uid: 10007,
        user: 'vps_lover',
        avatarUrl: '',
        avatarColor: '#006874',
        topic: '原邮过户确认',
        time: '1小时前',
        unread: 1,
        isLive: false,
        messages: [
          { id: 'm4', fromMe: false, text: '原邮密码和辅助邮箱已经发你了，请尽快修改。', time: '08:20' }
        ]
      }
    ];
  }

  static createDefaultVpsList(): VpsReminderItem[] {
    return [
      { id: 'v1', name: 'RackNerd 圣何塞 1C1G', priceSpec: '$10.98/年', expiryDate: '2026-12-30', daysLeft: 6 },
      { id: 'v2', name: 'BandwagonHOST The Plan v2', priceSpec: '$92.00/年', expiryDate: '2027-03-18', daysLeft: 84 },
      { id: 'v3', name: '日本东京 IIJ 快乐机', priceSpec: '¥199/年', expiryDate: '2027-09-01', daysLeft: 251 }
    ];
  }

  static createDefaultAccounts(): AccountPreset[] {
    return [
      {
        username: 'nodyssey_dev',
        initial: 'N',
        avatarColor: '#D45B7A',
        meta: '2023年6月 注册 · UID 88423',
        uid: 88423,
        tag: '主号'
      },
      {
        username: 'mjj_backup',
        initial: 'M',
        avatarColor: '#006874',
        meta: '2024年11月 注册 · UID 10942',
        uid: 10942,
        tag: '小号'
      }
    ];
  }

  static defaultProfileFallback(): UserProfile {
    return {
      uid: 88423,
      name: 'nodyssey_dev',
      avatarUrl: '',
      rank: 1,
      createdAt: '2023-06-01',
      chickenCount: 344,
      starCount: 4,
      streakDays: 12,
      bio: '',
      readme: '',
      topicCount: 12,
      commentCount: 86,
      followed: null,
      isAdmin: false
    };
  }
}
