import {
  AttendanceBoardEntry,
  AttendanceResult,
  DailyQuota,
  GrowthSnapshot,
  SignInOutcome,
  SpaceCommentItem,
  SpaceTopicItem,
  UserProfile
} from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { SiteBootstrap } from '../core/SiteBootstrap';
import { HtmlDom } from '../core/HtmlDom';
import { HttpTransport } from './HttpTransport';
import { SessionService } from './SessionService';
import { LocalStoreService } from './LocalStoreService';

export interface FollowUserItem {
  uid: number;
  name: string;
  avatarUrl: string;
}

export interface InvitePriceInfo {
  cost: number;
  enabled: boolean;
}

export interface InvitePricing {
  coin: InvitePriceInfo | null;
  stardust: InvitePriceInfo | null;
}

export interface InviteCodeItem {
  code: string;
  applied: boolean;
  createdAtText: string;
}

export interface InviteCodeListResult {
  codes: InviteCodeItem[];
  total: number;
}

export interface InviteBuyResult {
  success: boolean;
  balance: number | null;
  message: string;
}

export class ProfileRepository {
  private static instance: ProfileRepository;
  private readonly http: HttpTransport = HttpTransport.getInstance();
  private readonly session: SessionService = SessionService.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();
  private selfProfile: UserProfile | null = null;

  private constructor() {}

  static getInstance(): ProfileRepository {
    if (!ProfileRepository.instance) {
      ProfileRepository.instance = new ProfileRepository();
    }
    return ProfileRepository.instance;
  }

  getCachedSelfProfileSync(): UserProfile | null {
    return this.selfProfile;
  }

  clearMemoryProfile(): void {
    this.selfProfile = null;
    AppStorage.setOrCreate('selfUid', 0);
    AppStorage.setOrCreate('selfRank', 0);
  }

  async fetchSelfProfile(forceRefresh: boolean = false): Promise<UserProfile> {
    const fp = this.session.getFingerprint();
    if (!forceRefresh && this.selfProfile) {
      return this.selfProfile;
    }
    if (!forceRefresh) {
      const cached = await this.store.getCachedSelfProfile(fp);
      if (cached) {
        this.selfProfile = cached;
        AppStorage.setOrCreate('selfUid', cached.uid);
        AppStorage.setOrCreate('selfRank', cached.rank);
        return cached;
      }
    }

    const html = await this.http.getHtml('/', `${NodeSeekSite.BASE_URL}/`, false);
    const boot = SiteBootstrap.parseBootstrapUser(html);
    if (!boot || boot.uid <= 0) {
      if (this.session.isSignedIn()) {
        throw new SiteException('session_unrecognised');
      }
      throw new SiteException('login_required');
    }

    let merged: UserProfile = {
      uid: boot.uid,
      name: boot.name || `UID ${boot.uid}`,
      avatarUrl: NodeSeekSite.avatarUrl(boot.uid),
      rank: boot.rank,
      createdAt: '',
      chickenCount: boot.coin,
      starCount: boot.stardust,
      streakDays: 0,
      bio: '',
      readme: '',
      topicCount: 0,
      commentCount: 0,
      followed: null,
      isAdmin: boot.isAdmin
    };

    try {
      const full = await this.fetchUserProfile(boot.uid);
      merged = {
        uid: full.uid || merged.uid,
        name: full.name || merged.name,
        avatarUrl: full.avatarUrl || merged.avatarUrl,
        rank: full.rank > 0 ? full.rank : merged.rank,
        createdAt: full.createdAt,
        chickenCount: full.chickenCount > 0 ? full.chickenCount : merged.chickenCount,
        starCount: full.starCount > 0 ? full.starCount : merged.starCount,
        streakDays: full.streakDays,
        bio: full.bio,
        readme: full.readme,
        topicCount: full.topicCount,
        commentCount: full.commentCount,
        followed: null,
        isAdmin: full.isAdmin || merged.isAdmin
      };
    } catch (_e) {
      // Keep bootstrap profile if XHR fails
    }

    this.selfProfile = merged;
    AppStorage.setOrCreate('selfUid', merged.uid);
    AppStorage.setOrCreate('selfRank', merged.rank);
    await this.store.saveSelfProfile(fp, merged);
    return merged;
  }

  async fetchUserProfile(uid: number): Promise<UserProfile> {
    const body = await this.http.getJson(
      NodeSeekSite.accountInfoPath(uid),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.spacePath(uid)}`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const detail = (root['detail'] ?? root['data'] ?? root['user'] ?? root) as Record<string, Object>;
    const resolvedUid = Number(detail['member_id'] ?? detail['uid'] ?? detail['id'] ?? uid);
    const followedRaw = root['followed'] ?? detail['followed'];

    return {
      uid: resolvedUid > 0 ? resolvedUid : uid,
      name: String(detail['member_name'] ?? detail['username'] ?? detail['name'] ?? `UID ${uid}`),
      avatarUrl: NodeSeekSite.avatarUrl(resolvedUid > 0 ? resolvedUid : uid),
      rank: Number(detail['rank'] ?? 0),
      createdAt: String(detail['created_at'] ?? detail['createdAt'] ?? ''),
      chickenCount: Number(detail['coin'] ?? 0),
      starCount: Number(detail['stardust'] ?? 0),
      streakDays: Number(detail['continuous_attendance'] ?? detail['streak'] ?? 0),
      bio: String(detail['bio'] ?? '').trim(),
      readme: String(detail['readme'] ?? '').trim(),
      topicCount: Number(detail['nPost'] ?? detail['topicCount'] ?? 0),
      commentCount: Number(detail['nComment'] ?? detail['commentCount'] ?? 0),
      followed: typeof followedRaw === 'boolean' ? Boolean(followedRaw) : null,
      isAdmin: false
    };
  }

  async setFollowUser(uid: number, follow: boolean): Promise<void> {
    const path = follow ? NodeSeekSite.PATH_FANS_ADD : NodeSeekSite.PATH_FANS_DEL;
    const resp = await this.http.postJson(
      path,
      JSON.stringify({ followed_member_id: uid }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.spacePath(uid)}`,
      undefined,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '关注操作失败'));
    }
  }

  async fetchUserTopics(uid: number, page: number = 1): Promise<SpaceTopicItem[]> {
    const body = await this.http.getJson(
      NodeSeekSite.discussionListPath(uid, page),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.spacePath(uid)}`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const list = (root['discussions'] ?? root['data'] ?? root['list']) as Object[] | undefined;
    const out: SpaceTopicItem[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const it = list[i] as Record<string, Object>;
        const postId = Number(it['post_id'] ?? it['postId'] ?? it['id'] ?? 0);
        if (postId <= 0) {
          continue;
        }
        out.push({
          postId: postId,
          title: String(it['title'] ?? `帖子 #${postId}`),
          categoryTitle: String(it['category'] ?? it['category_name'] ?? ''),
          createdAtText: String(it['created_at'] ?? it['createdAt'] ?? ''),
          commentCount: Number(it['comments_count'] ?? it['commentCount'] ?? 0),
          viewCount: Number(it['views'] ?? it['viewCount'] ?? 0)
        });
      }
    }
    return out;
  }

  async fetchUserComments(uid: number, page: number = 1): Promise<SpaceCommentItem[]> {
    const body = await this.http.getJson(
      NodeSeekSite.commentListPath(uid, page),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.spacePath(uid)}`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const list = (root['comments'] ?? root['data'] ?? root['list']) as Object[] | undefined;
    const out: SpaceCommentItem[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const it = list[i] as Record<string, Object>;
        const postId = Number(it['post_id'] ?? it['postId'] ?? 0);
        if (postId <= 0) {
          continue;
        }
        const floorNum = Number(it['floor_id'] ?? it['floor'] ?? 0);
        out.push({
          postId: postId,
          postTitle: String(it['title'] ?? it['post_title'] ?? `帖子 #${postId}`),
          floor: floorNum > 0 ? `#${floorNum}` : '',
          snippet: String(it['text'] ?? it['content'] ?? '').trim(),
          createdAtText: String(it['created_at'] ?? it['createdAt'] ?? '')
        });
      }
    }
    return out;
  }

  async fetchCollections(page: number = 1): Promise<SpaceTopicItem[]> {
    const body = await this.http.getJson(NodeSeekSite.collectionListPath(page));
    const root = JSON.parse(body) as Record<string, Object>;
    const list = (root['collections'] ?? root['data'] ?? root['list']) as Object[] | undefined;
    const out: SpaceTopicItem[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const it = list[i] as Record<string, Object>;
        const postId = Number(it['post_id'] ?? it['postId'] ?? it['id'] ?? 0);
        if (postId <= 0) {
          continue;
        }
        out.push({
          postId: postId,
          title: String(it['title'] ?? `帖子 #${postId}`),
          categoryTitle: String(it['category'] ?? ''),
          createdAtText: String(it['created_at'] ?? ''),
          commentCount: Number(it['comments_count'] ?? 0),
          viewCount: Number(it['views'] ?? 0)
        });
      }
    }
    return out;
  }

  async fetchGrowthSnapshot(): Promise<GrowthSnapshot> {
    const profile = await this.fetchSelfProfile(false);
    let postQuota: DailyQuota = { used: 0, total: 20, isKnown: false };
    let commentQuota: DailyQuota = { used: 0, total: 20, isKnown: false };
    let feedingQuota: DailyQuota = { used: 0, total: 0, isKnown: false };
    let attendanceQuota: DailyQuota = { used: 0, total: 20, isKnown: false };

    try {
      const body = await this.http.getJson(
        NodeSeekSite.PATH_PROGRESS_TODAY,
        `${NodeSeekSite.BASE_URL}/progress`
      );
      const root = JSON.parse(body) as Record<string, Object>;
      if (root['success'] !== false) {
        const postCnt = Number(root['postBonusCount'] ?? 0);
        const postMax = Number(root['maxPostBonusCount'] ?? 4);
        const cmtCnt = Number(root['commentBonusCount'] ?? 0);
        const cmtMax = Number(root['maxCommentBonusCount'] ?? 20);
        const feedUsed = Number(root['freeLikeUsed'] ?? 0);
        const feedMax = Number(root['maxFreeLike'] ?? 0);
        // Post bonus is counted in posts on the wire (x5 = chicken legs)
        postQuota = { used: postCnt * 5, total: postMax * 5, isKnown: true };
        commentQuota = { used: cmtCnt, total: cmtMax, isKnown: true };
        feedingQuota = { used: feedUsed, total: feedMax, isKnown: true };
      }
    } catch (_e) {
      // degrade gracefully
    }

    try {
      const boardBody = await this.http.getJson(
        NodeSeekSite.attendanceBoardPath(1),
        `${NodeSeekSite.BASE_URL}/board`
      );
      const boardRoot = JSON.parse(boardBody) as Record<string, Object>;
      const record = boardRoot['record'] as Record<string, Object> | null | undefined;
      if (record && typeof record === 'object') {
        const gain = Number(record['gain'] ?? record['amount'] ?? 0);
        attendanceQuota = { used: gain, total: gain > 0 ? gain : 20, isKnown: true };
      } else {
        attendanceQuota = { used: 0, total: 20, isKnown: true };
      }
    } catch (_e) {
      // ignore
    }

    return {
      level: profile.rank,
      chickenCount: profile.chickenCount,
      starCount: profile.starCount,
      postQuota: postQuota,
      commentQuota: commentQuota,
      attendanceQuota: attendanceQuota,
      feedingQuota: feedingQuota
    };
  }

  async signInAttendance(random: boolean): Promise<AttendanceResult> {
    const resp = await this.http.postJson(
      NodeSeekSite.attendancePath(random),
      '',
      `${NodeSeekSite.BASE_URL}/`,
      undefined,
      true
    );
    try {
      const root = JSON.parse(resp.body) as Record<string, Object>;
      const success = Boolean(root['success']);
      const gain = Number(root['gain'] ?? root['amount'] ?? 0);
      const msg = String(root['message'] ?? root['msg'] ?? '').trim();
      return {
        success: success,
        gain: isNaN(gain) ? 0 : gain,
        message: msg.length > 0 ? msg : (success ? `签到成功，获得 ${gain} 个鸡腿` : '今日已完成签到或请求被拒绝')
      };
    } catch (_e) {
      throw new SiteException('http', '签到响应解析失败', resp.statusCode);
    }
  }

  async fetchAttendanceBoard(page: number = 1): Promise<AttendanceBoardEntry[]> {
    const body = await this.http.getJson(
      NodeSeekSite.attendanceBoardPath(page),
      `${NodeSeekSite.BASE_URL}/board`
    );
    const root = JSON.parse(body) as Record<string, Object>;
    const list = (root['order'] ?? root['board'] ?? root['data']) as Object[] | undefined;
    const out: AttendanceBoardEntry[] = [];
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const it = list[i] as Record<string, Object>;
        out.push({
          uid: Number(it['member_id'] ?? it['uid'] ?? 0),
          name: String(it['member_name'] ?? it['username'] ?? it['name'] ?? '匿名'),
          gain: Number(it['gain'] ?? it['amount'] ?? 0),
          timeText: String(it['created_at'] ?? it['time'] ?? '')
        });
      }
    }
    return out;
  }

  async signInWithCredentials(
    username: string,
    password: string,
    captchaToken: string
  ): Promise<SignInOutcome> {
    const extra = new Map<string, string>();
    extra.set('x-captcha-token', captchaToken);
    extra.set('x-captcha-source', 'turnstile');
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_SIGN_IN,
      JSON.stringify({ username: username.trim(), password: password }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (Boolean(root['need2FA'])) {
      return {
        success: false,
        need2FA: true,
        otpSession: String(root['otp_session'] ?? ''),
        message: '请输入两步验证码 (2FA)'
      };
    }
    if (Boolean(root['success'])) {
      this.session.sync(true);
      return { success: true, need2FA: false, otpSession: '', message: '登录成功' };
    }
    return {
      success: false,
      need2FA: false,
      otpSession: '',
      message: String(root['message'] ?? '登录失败，请检查账号或验证码')
    };
  }

  async submit2FA(otpCode: string, otpSession: string): Promise<SignInOutcome> {
    const resp = await this.http.postJson(
      NodeSeekSite.PATH_SIGN_IN,
      JSON.stringify({ otp_code: otpCode.trim(), otp_session: otpSession }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`,
      undefined,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (Boolean(root['success'])) {
      this.session.sync(true);
      return { success: true, need2FA: false, otpSession: '', message: '登录成功' };
    }
    return {
      success: false,
      need2FA: true,
      otpSession: otpSession,
      message: String(root['message'] ?? '验证码错误')
    };
  }

  async fetchTermsPlainText(): Promise<string> {
    const html = await this.http.getHtml(NodeSeekSite.PATH_TERMS);
    const doc = HtmlDom.parseMainBody(html);
    return doc.getText();
  }

  async fetchTermsParagraphs(): Promise<string[]> {
    const html = await this.http.getHtml(NodeSeekSite.PATH_TERMS);
    const cleaned = html
      .replace(/<script[\s\S]*?<\/script>/gi, '')
      .replace(/<style[\s\S]*?<\/style>/gi, '')
      .replace(/<\/(p|div|h1|h2|h3|h4|li|tr|section|article|br)>/gi, '\n')
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]+>/g, '')
      .replace(/&nbsp;/g, ' ')
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"');
    const lines = cleaned.split('\n');
    const out: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const t = lines[i].replace(/\s+/g, ' ').trim();
      if (t.length >= 2) {
        out.push(t);
      }
    }
    return out;
  }

  async fetchFollowList(followers: boolean): Promise<FollowUserItem[]> {
    if (!this.session.isSignedIn()) {
      throw new SiteException('login_required');
    }
    const apiPath = followers ? '/api/fans/fans' : '/api/fans/follow';
    const referer = `${NodeSeekSite.BASE_URL}${followers ? '/fans?type=fans' : '/fans?type=follow'}`;
    const body = await this.http.getJson(apiPath, referer);
    const root = JSON.parse(body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '读取列表失败'));
    }
    const rows = root['memberList'] as Object[] | undefined;
    if (!Array.isArray(rows)) {
      return [];
    }
    const out: FollowUserItem[] = [];
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i] as Record<string, Object>;
      const uid = Number(r['member_id'] ?? r['uid'] ?? r['user_id'] ?? 0);
      const name = String(r['member_name'] ?? r['username'] ?? r['name'] ?? '').trim();
      if (uid > 0 && name.length > 0) {
        const rawAvatar = String(r['avatar'] ?? r['avatarUrl'] ?? r['avatar_url'] ?? '').trim();
        out.push({
          uid: uid,
          name: name,
          avatarUrl: rawAvatar.length > 0 ? NodeSeekSite.absoluteUrl(rawAvatar) : NodeSeekSite.avatarUrl(uid)
        });
      }
    }
    return out;
  }

  async setFollowRelation(uid: number, follow: boolean): Promise<void> {
    if (!this.session.isSignedIn()) {
      throw new SiteException('login_required');
    }
    const path = follow ? NodeSeekSite.PATH_FANS_ADD : NodeSeekSite.PATH_FANS_DEL;
    const resp = await this.http.postJson(
      path,
      JSON.stringify({ followed_member_id: uid }),
      `${NodeSeekSite.BASE_URL}${NodeSeekSite.spacePath(uid)}`
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '操作失败'));
    }
  }

  async fetchInvitePricing(): Promise<InvitePricing> {
    if (!this.session.isSignedIn()) {
      throw new SiteException('login_required');
    }
    const body = await this.http.getJson('/api/invite/config', `${NodeSeekSite.BASE_URL}/invite`);
    const root = JSON.parse(body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '读取邀请码配置失败'));
    }
    const payment = root['payment'] as Record<string, Object> | undefined;
    const parseEntry = (key: string): InvitePriceInfo | null => {
      if (!payment || !payment[key]) {
        return null;
      }
      const e = payment[key] as Record<string, Object>;
      const cost = Number(e['cost'] ?? -1);
      if (isNaN(cost) || cost < 0) {
        return null;
      }
      return {
        cost: cost,
        enabled: e['enabled'] !== false
      };
    };
    return {
      coin: parseEntry('coin'),
      stardust: parseEntry('stardust')
    };
  }

  async fetchInviteCodes(page: number = 1): Promise<InviteCodeListResult> {
    if (!this.session.isSignedIn()) {
      throw new SiteException('login_required');
    }
    const safePage = page < 1 ? 1 : page;
    const body = await this.http.getJson(`/api/invite/list?page=${safePage}`, `${NodeSeekSite.BASE_URL}/invite`);
    const root = JSON.parse(body) as Record<string, Object>;
    if (root['success'] === false) {
      throw new SiteException('unknown', String(root['message'] ?? '读取邀请码列表失败'));
    }
    const rows = root['data'] as Object[] | undefined;
    const codes: InviteCodeItem[] = [];
    if (Array.isArray(rows)) {
      for (let i = 0; i < rows.length; i++) {
        const r = rows[i] as Record<string, Object>;
        const code = String(r['code'] ?? '').trim();
        if (code.length > 0) {
          codes.push({
            code: code,
            applied: Boolean(r['applied']),
            createdAtText: String(r['created_at'] ?? r['createdAt'] ?? '')
          });
        }
      }
    }
    const total = Number(root['total'] ?? codes.length);
    return {
      codes: codes,
      total: isNaN(total) ? codes.length : total
    };
  }

  async buyInviteCode(currency: 'coin' | 'stardust'): Promise<InviteBuyResult> {
    if (!this.session.isSignedIn()) {
      throw new SiteException('login_required');
    }
    const extra = new Map<string, string>();
    extra.set('x-csrf-challenge', 'simple-token');
    extra.set('Csrf-Token', HttpTransport.generateCsrfToken());
    const resp = await this.http.postJson(
      '/api/invite/buyOne',
      JSON.stringify({ payment: currency }),
      `${NodeSeekSite.BASE_URL}/invite`,
      extra,
      true
    );
    const root = JSON.parse(resp.body) as Record<string, Object>;
    if (root['success'] === false) {
      return {
        success: false,
        balance: null,
        message: String(root['message'] ?? '购买失败')
      };
    }
    if (resp.statusCode === 401 || resp.statusCode === 403) {
      throw new SiteException('login_required');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300 || root['success'] !== true) {
      return {
        success: false,
        balance: null,
        message: String(root['message'] ?? `购买失败 (HTTP ${resp.statusCode})`)
      };
    }
    const balRaw = root[currency];
    const bal = balRaw !== undefined && balRaw !== null ? Number(balRaw) : null;
    return {
      success: true,
      balance: bal !== null && !isNaN(bal) ? bal : null,
      message: '兑换成功，已生成新邀请码'
    };
  }
}
