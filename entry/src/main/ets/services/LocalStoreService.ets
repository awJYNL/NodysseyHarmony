import { relationalStore } from '@kit.ArkData';
import dataPreferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import {
  AppSettings,
  Board,
  CommentDraft,
  PostDraft,
  PostSummary,
  ReadHistoryEntry,
  ReadingPosition,
  UserProfile
} from '../model/ForumModels';
import { VpsReminderItem } from '../model/Models';

/**
 * Local persistence layer:
 * - SQLite (`relationalStore`) for boards, feed cache, read marks/history, reading positions, cached self profile
 * - Preferences for AppSettings, search history, and post/comment drafts
 */
export class LocalStoreService {
  private static instance: LocalStoreService;
  private rdb: relationalStore.RdbStore | null = null;
  private prefs: dataPreferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private settings: AppSettings = {
    themeMode: 'auto',
    themePreset: 'classic',
    fontScale: 1.0,
    showBlockedContent: false,
    hideSignatures: false,
    terminalTheme: 'follow',
    nestedReplyMode: 'tree',
    readHistoryLimit: 300
  };

  private static readonly DB_NAME: string = 'nodyssey_nodeseek.db';
  private static readonly PREFS_NAME: string = 'nodyssey_prefs';
  private static readonly KEY_SETTINGS: string = 'app_settings_v1';
  private static readonly KEY_SEARCH_HISTORY: string = 'search_history_v1';
  private static readonly KEY_POST_DRAFT: string = 'post_draft_v1';
  private static readonly KEY_COMMENT_DRAFT_PREFIX: string = 'comment_draft_';
  private static readonly KEY_VPS_LIST: string = 'vps_reminders_v1';
  private static readonly KEY_MONITOR_KEYWORDS: string = 'monitor_keywords_v1';
  private static readonly KEY_READ_MARKS: string = 'read_marks_backup_v1';
  private readonly readMarkCache: Map<number, number> = new Map<number, number>();

  private constructor() {}

  static getInstance(): LocalStoreService {
    if (!LocalStoreService.instance) {
      LocalStoreService.instance = new LocalStoreService();
    }
    return LocalStoreService.instance;
  }

  async ensureInitialized(context?: common.UIAbilityContext): Promise<void> {
    if (this.rdb && this.prefs) {
      return;
    }
    if (this.initPromise) {
      await this.initPromise;
      return;
    }
    const ctx = context ?? AppStorage.get<common.UIAbilityContext>('abilityContext');
    if (!ctx) {
      return;
    }
    this.initPromise = this.doInit(ctx);
    try {
      await this.initPromise;
    } finally {
      this.initPromise = null;
    }
  }

  private async doInit(ctx: common.UIAbilityContext): Promise<void> {
    try {
      this.prefs = await dataPreferences.getPreferences(ctx, LocalStoreService.PREFS_NAME);
      await this.loadSettingsFromPrefs();
      await this.loadReadMarksFromPrefs();
    } catch (_e) {
      // keep defaults
    }
    try {
      const storeConfig: relationalStore.StoreConfig = {
        name: LocalStoreService.DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      this.rdb = await relationalStore.getRdbStore(ctx, storeConfig);
      await this.createTables();
      await this.hydrateReadMarksFromRdb();
    } catch (_e) {
      // degrade gracefully to preferences + in-memory if DB fails
    }
  }

  private async createTables(): Promise<void> {
    if (!this.rdb) {
      return;
    }
    const statements: string[] = [
      `CREATE TABLE IF NOT EXISTS boards (
        slug TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        admin_only INTEGER DEFAULT 0,
        sort_order INTEGER DEFAULT 0
      )`,
      `CREATE TABLE IF NOT EXISTS cached_posts (
        feed_key TEXT NOT NULL,
        position INTEGER NOT NULL,
        post_id INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        cached_at INTEGER NOT NULL,
        PRIMARY KEY (feed_key, post_id)
      )`,
      `CREATE TABLE IF NOT EXISTS post_read_marks (
        post_id INTEGER PRIMARY KEY,
        title TEXT NOT NULL,
        author_name TEXT,
        category_title TEXT,
        last_seen_comments INTEGER DEFAULT 0,
        read_at INTEGER NOT NULL
      )`,
      `CREATE TABLE IF NOT EXISTS reading_positions (
        post_id INTEGER PRIMARY KEY,
        page INTEGER NOT NULL,
        floor_number INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )`,
      `CREATE TABLE IF NOT EXISTS self_profile (
        slot INTEGER PRIMARY KEY,
        session_fp INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        cached_at INTEGER NOT NULL
      )`
    ];
    for (let i = 0; i < statements.length; i++) {
      await this.rdb.executeSql(statements[i]);
    }
  }

  // --- Settings ------------------------------------------------------------

  getSettings(): AppSettings {
    return {
      themeMode: this.settings.themeMode,
      themePreset: this.settings.themePreset,
      fontScale: this.settings.fontScale,
      showBlockedContent: this.settings.showBlockedContent,
      hideSignatures: this.settings.hideSignatures,
      terminalTheme: this.settings.terminalTheme,
      nestedReplyMode: this.settings.nestedReplyMode,
      readHistoryLimit: this.settings.readHistoryLimit
    };
  }

  private async loadSettingsFromPrefs(): Promise<void> {
    if (!this.prefs) {
      return;
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_SETTINGS, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as Record<string, Object>;
        const mode = String(parsed['themeMode'] ?? 'auto');
        if (mode === 'light' || mode === 'dark' || mode === 'auto') {
          this.settings.themeMode = mode;
        }
        const preset = String(parsed['themePreset'] ?? 'classic');
        if (preset === 'classic' || preset === 'ink_paper') {
          this.settings.themePreset = preset;
        }
        const scale = Number(parsed['fontScale'] ?? 1.0);
        if (!isNaN(scale) && scale >= 0.85 && scale <= 1.35) {
          this.settings.fontScale = scale;
        }
        if (typeof parsed['hideSignatures'] === 'boolean') {
          this.settings.hideSignatures = Boolean(parsed['hideSignatures']);
        }
        const term = String(parsed['terminalTheme'] ?? 'follow');
        if (term === 'follow' || term === 'light' || term === 'dark') {
          this.settings.terminalTheme = term;
        }
        const nested = String(parsed['nestedReplyMode'] ?? 'tree');
        if (nested === 'off' || nested === 'grouped' || nested === 'tree' || nested === 'inline') {
          this.settings.nestedReplyMode = nested;
        }
        const limit = Number(parsed['readHistoryLimit'] ?? 300);
        if (!isNaN(limit) && limit >= 50) {
          this.settings.readHistoryLimit = Math.floor(limit);
        }
      }
    } catch (_e) {
      // ignore
    }
    // showBlockedContent is always in-memory false on startup (Nodyssey invariant)
    this.settings.showBlockedContent = false;
    AppStorage.setOrCreate('appThemeMode', this.settings.themeMode);
    AppStorage.setOrCreate('appThemePreset', this.settings.themePreset);
    AppStorage.setOrCreate('appFontScale', this.settings.fontScale);
    AppStorage.setOrCreate('showBlockedContent', false);
    AppStorage.setOrCreate('hideSignatures', this.settings.hideSignatures);
    AppStorage.setOrCreate('terminalTheme', this.settings.terminalTheme);
    AppStorage.setOrCreate('nestedReplyMode', this.settings.nestedReplyMode);
  }

  async saveSettings(next: AppSettings): Promise<void> {
    this.settings = {
      themeMode: next.themeMode,
      themePreset: next.themePreset,
      fontScale: next.fontScale,
      showBlockedContent: next.showBlockedContent,
      hideSignatures: next.hideSignatures,
      terminalTheme: next.terminalTheme,
      nestedReplyMode: next.nestedReplyMode,
      readHistoryLimit: next.readHistoryLimit
    };
    AppStorage.setOrCreate('appThemeMode', next.themeMode);
    AppStorage.setOrCreate('appThemePreset', next.themePreset);
    AppStorage.setOrCreate('appFontScale', next.fontScale);
    AppStorage.setOrCreate('showBlockedContent', next.showBlockedContent);
    AppStorage.setOrCreate('hideSignatures', next.hideSignatures);
    AppStorage.setOrCreate('terminalTheme', next.terminalTheme);
    AppStorage.setOrCreate('nestedReplyMode', next.nestedReplyMode);
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    const persisted: Record<string, Object> = {
      'themeMode': next.themeMode,
      'themePreset': next.themePreset,
      'fontScale': next.fontScale,
      'hideSignatures': next.hideSignatures,
      'terminalTheme': next.terminalTheme,
      'nestedReplyMode': next.nestedReplyMode,
      'readHistoryLimit': next.readHistoryLimit
    };
    await this.prefs.put(LocalStoreService.KEY_SETTINGS, JSON.stringify(persisted));
    await this.prefs.flush();
  }

  // --- Boards --------------------------------------------------------------

  async getCachedBoards(): Promise<Board[]> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return [];
    }
    const result: Board[] = [];
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql('SELECT slug, title, description, admin_only FROM boards ORDER BY sort_order ASC');
      while (rs.goToNextRow()) {
        result.push({
          slug: rs.getString(0),
          title: rs.getString(1),
          description: rs.getString(2),
          adminOnly: rs.getLong(3) === 1
        });
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return result;
  }

  async replaceBoards(boards: Board[]): Promise<void> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return;
    }
    try {
      await this.rdb.executeSql('DELETE FROM boards');
      for (let i = 0; i < boards.length; i++) {
        const b = boards[i];
        const bucket: relationalStore.ValuesBucket = {
          'slug': b.slug,
          'title': b.title,
          'description': b.description,
          'admin_only': b.adminOnly ? 1 : 0,
          'sort_order': i
        };
        await this.rdb.insert('boards', bucket);
      }
    } catch (_e) {
      // ignore
    }
  }

  // --- Feed Cache ----------------------------------------------------------

  async getCachedFeed(feedKey: string): Promise<PostSummary[]> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return [];
    }
    const result: PostSummary[] = [];
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql(
        'SELECT payload_json FROM cached_posts WHERE feed_key = ? ORDER BY position ASC',
        [feedKey]
      );
      while (rs.goToNextRow()) {
        try {
          const item = JSON.parse(rs.getString(0)) as PostSummary;
          result.push(item);
        } catch (_e) {
          // skip corrupt row
        }
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return result;
  }

  async saveCachedFeed(feedKey: string, posts: PostSummary[], replace: boolean): Promise<void> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return;
    }
    try {
      if (replace) {
        await this.rdb.executeSql('DELETE FROM cached_posts WHERE feed_key = ?', [feedKey]);
      }
      const now = Date.now();
      for (let i = 0; i < posts.length; i++) {
        const p = posts[i];
        await this.rdb.executeSql(
          'INSERT OR REPLACE INTO cached_posts (feed_key, position, post_id, payload_json, cached_at) VALUES (?, ?, ?, ?, ?)',
          [feedKey, i, p.postId, JSON.stringify(p), now]
        );
      }
    } catch (_e) {
      // ignore
    }
  }

  async searchCachedPosts(query: string): Promise<PostSummary[]> {
    await this.ensureInitialized();
    if (!this.rdb || query.trim().length === 0) {
      return [];
    }
    const lower = query.trim().toLowerCase();
    const seen = new Set<number>();
    const matches: PostSummary[] = [];
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql('SELECT post_id, payload_json FROM cached_posts ORDER BY cached_at DESC LIMIT 400');
      while (rs.goToNextRow()) {
        const pid = rs.getLong(0);
        if (seen.has(pid)) {
          continue;
        }
        try {
          const item = JSON.parse(rs.getString(1)) as PostSummary;
          if (
            item.title.toLowerCase().indexOf(lower) >= 0 ||
            item.authorName.toLowerCase().indexOf(lower) >= 0 ||
            item.categoryTitle.toLowerCase().indexOf(lower) >= 0
          ) {
            seen.add(pid);
            matches.push(item);
          }
        } catch (_e) {
          // ignore
        }
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return matches;
  }

  // --- Read Marks & History ------------------------------------------------

  isPostReadSync(postId: number): boolean {
    return postId > 0 && this.readMarkCache.has(postId);
  }

  markPostReadImmediate(postId: number, commentCount: number = 0): void {
    if (postId <= 0) {
      return;
    }
    const prev = this.readMarkCache.get(postId);
    if (prev === undefined || commentCount > prev) {
      this.readMarkCache.set(postId, Math.max(0, commentCount));
    }
    const ver = AppStorage.get<number>('readHistoryVersion') ?? 0;
    AppStorage.setOrCreate('readHistoryVersion', ver + 1);
  }

  private async loadReadMarksFromPrefs(): Promise<void> {
    if (!this.prefs) {
      return;
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_READ_MARKS, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const obj = JSON.parse(raw) as Record<string, Object>;
        const keys = Object.keys(obj);
        for (let i = 0; i < keys.length; i++) {
          const pid = parseInt(keys[i], 10);
          const cnt = Number(obj[keys[i]] ?? 0);
          if (!isNaN(pid) && pid > 0) {
            this.readMarkCache.set(pid, isNaN(cnt) ? 0 : cnt);
          }
        }
        if (this.readMarkCache.size > 0) {
          const ver = AppStorage.get<number>('readHistoryVersion') ?? 0;
          AppStorage.setOrCreate('readHistoryVersion', ver + 1);
        }
      }
    } catch (_e) {
      // ignore
    }
  }

  private async hydrateReadMarksFromRdb(): Promise<void> {
    if (!this.rdb) {
      return;
    }
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql('SELECT post_id, last_seen_comments FROM post_read_marks');
      let added = false;
      while (rs.goToNextRow()) {
        const pid = rs.getLong(0);
        const cnt = rs.getLong(1);
        if (pid > 0 && !this.readMarkCache.has(pid)) {
          this.readMarkCache.set(pid, cnt);
          added = true;
        }
      }
      if (added) {
        const ver = AppStorage.get<number>('readHistoryVersion') ?? 0;
        AppStorage.setOrCreate('readHistoryVersion', ver + 1);
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
  }

  private async saveReadMarksToPrefs(): Promise<void> {
    if (!this.prefs) {
      return;
    }
    try {
      const obj: Record<string, number> = {};
      // Keep most recent 400 read marks in Preferences backup
      const entries: number[][] = [];
      this.readMarkCache.forEach((cnt: number, pid: number) => {
        entries.push([pid, cnt]);
      });
      const start = Math.max(0, entries.length - 400);
      for (let i = start; i < entries.length; i++) {
        obj[String(entries[i][0])] = entries[i][1];
      }
      await this.prefs.put(LocalStoreService.KEY_READ_MARKS, JSON.stringify(obj));
      await this.prefs.flush();
    } catch (_e) {
      // ignore
    }
  }

  async markPostRead(
    postId: number,
    title: string,
    authorName: string,
    categoryTitle: string,
    commentCount: number
  ): Promise<void> {
    if (postId <= 0) {
      return;
    }
    // Always update in-memory cache + UI trigger synchronously first
    this.markPostReadImmediate(postId, commentCount);
    await this.ensureInitialized();
    await this.saveReadMarksToPrefs();
    if (!this.rdb) {
      return;
    }
    try {
      await this.rdb.executeSql(
        'INSERT OR REPLACE INTO post_read_marks (post_id, title, author_name, category_title, last_seen_comments, read_at) VALUES (?, ?, ?, ?, ?, ?)',
        [postId, title, authorName, categoryTitle, commentCount, Date.now()]
      );
    } catch (_e) {
      // ignore
    }
  }

  async getReadMarkMap(): Promise<Map<number, number>> {
    await this.ensureInitialized();
    const map = new Map<number, number>();
    this.readMarkCache.forEach((cnt: number, pid: number) => {
      map.set(pid, cnt);
    });
    if (!this.rdb) {
      return map;
    }
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql('SELECT post_id, last_seen_comments FROM post_read_marks');
      while (rs.goToNextRow()) {
        const pid = rs.getLong(0);
        const cnt = rs.getLong(1);
        if (pid > 0) {
          map.set(pid, cnt);
          this.readMarkCache.set(pid, cnt);
        }
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return map;
  }

  async getReadHistory(limit: number = 100): Promise<ReadHistoryEntry[]> {
    await this.ensureInitialized();
    const list: ReadHistoryEntry[] = [];
    if (!this.rdb) {
      return list;
    }
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql(
        'SELECT post_id, title, author_name, category_title, last_seen_comments, read_at FROM post_read_marks ORDER BY read_at DESC LIMIT ?',
        [limit]
      );
      while (rs.goToNextRow()) {
        list.push({
          postId: rs.getLong(0),
          title: rs.getString(1),
          authorName: rs.getString(2),
          categoryTitle: rs.getString(3),
          lastSeenCommentCount: rs.getLong(4),
          readAt: rs.getLong(5)
        });
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return list;
  }

  async clearReadHistory(): Promise<void> {
    this.readMarkCache.clear();
    const ver = AppStorage.get<number>('readHistoryVersion') ?? 0;
    AppStorage.setOrCreate('readHistoryVersion', ver + 1);
    await this.ensureInitialized();
    if (this.prefs) {
      try {
        await this.prefs.delete(LocalStoreService.KEY_READ_MARKS);
        await this.prefs.flush();
      } catch (_e) {
        // ignore
      }
    }
    if (!this.rdb) {
      return;
    }
    try {
      await this.rdb.executeSql('DELETE FROM post_read_marks');
      await this.rdb.executeSql('DELETE FROM reading_positions');
    } catch (_e) {
      // ignore
    }
  }

  // --- Reading Position ----------------------------------------------------

  async saveReadingPosition(postId: number, page: number, floorNumber: number): Promise<void> {
    await this.ensureInitialized();
    if (!this.rdb || postId <= 0) {
      return;
    }
    try {
      await this.rdb.executeSql(
        'INSERT OR REPLACE INTO reading_positions (post_id, page, floor_number, updated_at) VALUES (?, ?, ?, ?)',
        [postId, page, floorNumber, Date.now()]
      );
    } catch (_e) {
      // ignore
    }
  }

  async getReadingPosition(postId: number): Promise<ReadingPosition | null> {
    await this.ensureInitialized();
    if (!this.rdb || postId <= 0) {
      return null;
    }
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql(
        'SELECT post_id, page, floor_number, updated_at FROM reading_positions WHERE post_id = ?',
        [postId]
      );
      if (rs.goToNextRow()) {
        return {
          postId: rs.getLong(0),
          page: rs.getLong(1),
          floorNumber: rs.getLong(2),
          updatedAt: rs.getLong(3)
        };
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return null;
  }

  // --- Self Profile Cache --------------------------------------------------

  async getCachedSelfProfile(sessionFp: number): Promise<UserProfile | null> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return null;
    }
    let rs: relationalStore.ResultSet | null = null;
    try {
      rs = await this.rdb.querySql(
        'SELECT payload_json FROM self_profile WHERE slot = 1 AND session_fp = ?',
        [sessionFp]
      );
      if (rs.goToNextRow()) {
        return JSON.parse(rs.getString(0)) as UserProfile;
      }
    } catch (_e) {
      // ignore
    } finally {
      if (rs) {
        rs.close();
      }
    }
    return null;
  }

  async saveSelfProfile(sessionFp: number, profile: UserProfile): Promise<void> {
    await this.ensureInitialized();
    if (!this.rdb) {
      return;
    }
    try {
      await this.rdb.executeSql(
        'INSERT OR REPLACE INTO self_profile (slot, session_fp, payload_json, cached_at) VALUES (1, ?, ?, ?)',
        [sessionFp, JSON.stringify(profile), Date.now()]
      );
    } catch (_e) {
      // ignore
    }
  }

  // --- Search History & Drafts ---------------------------------------------

  async getSearchHistory(): Promise<string[]> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return [];
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_SEARCH_HISTORY, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const arr = JSON.parse(raw) as string[];
        return Array.isArray(arr) ? arr : [];
      }
    } catch (_e) {
      // ignore
    }
    return [];
  }

  async addSearchHistory(query: string): Promise<string[]> {
    const trimmed = query.trim();
    const existing = await this.getSearchHistory();
    if (trimmed.length === 0) {
      return existing;
    }
    const next: string[] = [trimmed];
    for (let i = 0; i < existing.length && next.length < 8; i++) {
      if (existing[i] !== trimmed) {
        next.push(existing[i]);
      }
    }
    if (this.prefs) {
      await this.prefs.put(LocalStoreService.KEY_SEARCH_HISTORY, JSON.stringify(next));
      await this.prefs.flush();
    }
    return next;
  }

  async clearSearchHistory(): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    await this.prefs.delete(LocalStoreService.KEY_SEARCH_HISTORY);
    await this.prefs.flush();
  }

  async getPostDraft(): Promise<PostDraft | null> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return null;
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_POST_DRAFT, '');
      if (typeof raw === 'string' && raw.length > 0) {
        return JSON.parse(raw) as PostDraft;
      }
    } catch (_e) {
      // ignore
    }
    return null;
  }

  async savePostDraft(draft: PostDraft): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    await this.prefs.put(LocalStoreService.KEY_POST_DRAFT, JSON.stringify(draft));
    await this.prefs.flush();
  }

  async clearPostDraft(): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    await this.prefs.delete(LocalStoreService.KEY_POST_DRAFT);
    await this.prefs.flush();
  }

  async getCommentDraft(postId: number): Promise<CommentDraft | null> {
    await this.ensureInitialized();
    if (!this.prefs || postId <= 0) {
      return null;
    }
    try {
      const raw = await this.prefs.get(`${LocalStoreService.KEY_COMMENT_DRAFT_PREFIX}${postId}`, '');
      if (typeof raw === 'string' && raw.length > 0) {
        return JSON.parse(raw) as CommentDraft;
      }
    } catch (_e) {
      // ignore
    }
    return null;
  }

  async saveCommentDraft(draft: CommentDraft): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs || draft.postId <= 0) {
      return;
    }
    await this.prefs.put(`${LocalStoreService.KEY_COMMENT_DRAFT_PREFIX}${draft.postId}`, JSON.stringify(draft));
    await this.prefs.flush();
  }

  async clearCommentDraft(postId: number): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs || postId <= 0) {
      return;
    }
    await this.prefs.delete(`${LocalStoreService.KEY_COMMENT_DRAFT_PREFIX}${postId}`);
    await this.prefs.flush();
  }

  // --- VPS Reminders & Keyword Monitor Persistence -------------------------

  static computeDaysLeft(expiryDate: string): number {
    const parsed = Date.parse(`${expiryDate.trim()}T00:00:00`);
    if (isNaN(parsed)) {
      return 0;
    }
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    return Math.round((parsed - todayStart) / (1000 * 60 * 60 * 24));
  }

  async getVpsList(): Promise<VpsReminderItem[]> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return [];
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_VPS_LIST, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as VpsReminderItem[];
        if (Array.isArray(parsed)) {
          const out: VpsReminderItem[] = [];
          for (let i = 0; i < parsed.length; i++) {
            const item = parsed[i];
            out.push({
              id: String(item.id || `vps_${i}`),
              name: String(item.name || ''),
              priceSpec: String(item.priceSpec || ''),
              expiryDate: String(item.expiryDate || ''),
              daysLeft: LocalStoreService.computeDaysLeft(String(item.expiryDate || ''))
            });
          }
          out.sort((a: VpsReminderItem, b: VpsReminderItem) => a.daysLeft - b.daysLeft);
          return out;
        }
      }
    } catch (_e) {
      // ignore
    }
    return [];
  }

  async saveVpsList(items: VpsReminderItem[]): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    const normalized: VpsReminderItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const it = items[i];
      normalized.push({
        id: it.id,
        name: it.name,
        priceSpec: it.priceSpec,
        expiryDate: it.expiryDate,
        daysLeft: LocalStoreService.computeDaysLeft(it.expiryDate)
      });
    }
    normalized.sort((a: VpsReminderItem, b: VpsReminderItem) => a.daysLeft - b.daysLeft);
    await this.prefs.put(LocalStoreService.KEY_VPS_LIST, JSON.stringify(normalized));
    await this.prefs.flush();
  }

  async getMonitorKeywords(): Promise<string[]> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return ['瓦工', 'RN', 'IIJ'];
    }
    try {
      const raw = await this.prefs.get(LocalStoreService.KEY_MONITOR_KEYWORDS, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as string[];
        if (Array.isArray(parsed)) {
          return parsed;
        }
      }
    } catch (_e) {
      // ignore
    }
    return ['瓦工', 'RN', 'IIJ'];
  }

  async saveMonitorKeywords(keywords: string[]): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    await this.prefs.put(LocalStoreService.KEY_MONITOR_KEYWORDS, JSON.stringify(keywords));
    await this.prefs.flush();
  }

  /**
   * Clears session-scoped caches on sign-out or session change (preserving settings).
   */
  async clearSessionCaches(): Promise<void> {
    await this.ensureInitialized();
    if (this.rdb) {
      try {
        await this.rdb.executeSql('DELETE FROM cached_posts');
        await this.rdb.executeSql('DELETE FROM self_profile');
      } catch (_e) {
        // ignore
      }
    }
    await this.clearPostDraft();
  }
}
