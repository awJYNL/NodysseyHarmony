import { webview } from '@kit.ArkWeb';
import { common, ConfigurationConstant, Want } from '@kit.AbilityKit';
import promptAction from '@ohos.promptAction';
import { AppSettings, ThemeMode, ThemePreset, UserProfile } from '../model/ForumModels';
import {
  DmThreadItem,
  NavCollectionParam,
  NavDetailParam,
  NavDmParam,
  NavUserParam,
  NavWebParam,
  PostItem,
  VpsReminderItem
} from '../model/Models';
import { FeedSort, NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { AppTheme } from '../theme/AppTheme';
import { SessionService } from '../services/SessionService';
import { WebFetchBridge } from '../services/WebFetchBridge';
import { LocalStoreService } from '../services/LocalStoreService';
import { InboxRepository } from '../services/InboxRepository';
import { ProfileRepository } from '../services/ProfileRepository';
import { AWARD_FEED_SLUG, FeedPage } from './FeedPage';
import { MessagesPage } from './MessagesPage';
import { DmChatPage } from './DmChatPage';
import { ProfilePage } from './ProfilePage';
import { PostDetailPage } from './PostDetailPage';
import { UserSpacePage } from './UserSpacePage';
import { CollectionsPage } from './CollectionsPage';
import { GrowthPage } from './GrowthPage';
import { SettingsPage } from './SettingsPage';
import { WebAuthPage } from './WebAuthPage';
import { NetworkDnsPage } from './NetworkDnsPage';
import { ImageHostPage } from './ImageHostPage';
import { FollowPage } from './FollowPage';
import { InvitePage } from './InvitePage';
import { TermsPage } from './TermsPage';
import { ComposePostSheet } from '../components/ComposePostSheet';
import { RemainingValueSheet } from '../components/RemainingValueSheet';
import { KeywordMonitorSheet } from '../components/KeywordMonitorSheet';
import { VpsExpirySheet } from '../components/VpsExpirySheet';
import {
  AccountSwitchSheet,
  CookieSyncSheet,
  SettingsSheet
} from '../components/UtilitySheets';

@Entry
@Component
struct Index {
  @StorageProp('windowWidthVp') windowWidthVp: number = 390;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;
  @StorageProp('appThemeMode') appThemeMode: ThemeMode = 'auto';
  @StorageProp('appThemePreset') appThemePreset: ThemePreset = 'classic';
  @StorageProp('systemColorMode') systemColorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
  @StorageProp('appFontScale') appFontScale: number = 1.0;
  @StorageProp('unreadTotalCount') unreadTotalCount: number = 0;
  @StorageProp('deepLinkToken') @Watch('onDeepLinkReceived') deepLinkToken: number = 0;

  @State currentTab: number = 0; // 0=广场, 1=消息, 2=我的
  @State activeCategorySlug: string = '';
  @State activeCategoryTitle: string = '全部';
  @State activeFeedSort: FeedSort = 'replyTime';
  @State msgSubTab: number = 0;
  @State selectedPostId: number = 0;

  // Real persisted & live session states
  @State checkedIn: boolean = false;
  @State drumsticks: number = 0;
  @State signedInName: string = '';
  @State signedInUid: number = 0;
  @State localPublishedPosts: PostItem[] = [];
  @State keywords: string[] = [];
  @State vpsList: VpsReminderItem[] = [];
  @State hasPostDraft: boolean = false;

  // Active bottom sheet modal id: '', 'compose', 'calc', 'keywords', 'vps', 'cookie', 'accounts', 'imgbed', 'settings'
  @State activeModal: string = '';

  private readonly navPathStack: NavPathStack = new NavPathStack();
  private readonly tabsController: TabsController = new TabsController();
  private readonly uaWarmerController: webview.WebviewController = new webview.WebviewController();
  private readonly session: SessionService = SessionService.getInstance();
  private readonly fetchBridge: WebFetchBridge = WebFetchBridge.getInstance();

  aboutToAppear(): void {
    ThemeManager.applySystemBars(this.appThemeMode, this.systemColorMode, this.appThemePreset);
    void this.loadPersistedTools();
    if (this.session.isSignedIn()) {
      void InboxRepository.getInstance().refreshUnreadCounts().catch(() => {
        // silent background check
      });
    }
    this.onDeepLinkReceived();
  }

  private async loadPersistedTools(): Promise<void> {
    const store = LocalStoreService.getInstance();
    const results = await Promise.all([
      store.getVpsList(),
      store.getMonitorKeywords(),
      store.getPostDraft()
    ]);
    this.vpsList = results[0];
    this.keywords = results[1];
    const draft = results[2];
    this.hasPostDraft = draft !== null && (draft.title.trim().length > 0 || draft.body.trim().length > 0);
  }

  private async refreshDraftState(): Promise<void> {
    const draft = await LocalStoreService.getInstance().getPostDraft();
    this.hasPostDraft = draft !== null && (draft.title.trim().length > 0 || draft.body.trim().length > 0);
  }

  onDeepLinkReceived(): void {
    const url = AppStorage.get<string>('pendingDeepLinkUrl') ?? '';
    if (url.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingDeepLinkUrl', '');
    const route = NodeSeekSite.parseInternalRoute(url);
    if (!route) {
      return;
    }
    if (route.kind === 'post') {
      this.openPostById(route.postId, route.page, 0);
    } else if (route.kind === 'message_thread') {
      this.openDmByUid(route.uid);
    } else if (route.kind === 'notifications') {
      this.switchTab(1);
    }
  }

  private tokens(): ThemeTokens {
    return ThemeManager.getTokens(this.appThemeMode, this.systemColorMode, this.appThemePreset);
  }

  private legacyPalette() {
    return AppTheme.getPalette(this.appThemeMode, this.systemColorMode, this.appThemePreset);
  }

  private switchTab(idx: number): void {
    this.currentTab = idx;
    this.tabsController.changeIndex(idx);
  }

  private jumpToBoard(slug: string, title: string, sort: FeedSort = 'replyTime'): void {
    this.activeCategorySlug = slug;
    this.activeCategoryTitle = title;
    this.activeFeedSort = sort;
    const tok = AppStorage.get<number>('feedFilterToken') ?? 0;
    AppStorage.setOrCreate('feedFilterToken', tok + 1);
    this.switchTab(0);
  }

  private jumpToAwardFeed(): void {
    this.activeCategorySlug = AWARD_FEED_SLUG;
    this.activeCategoryTitle = '精华';
    const tok = AppStorage.get<number>('feedFilterToken') ?? 0;
    AppStorage.setOrCreate('feedFilterToken', tok + 1);
    this.switchTab(0);
  }

  private triggerFeedSearch(keyword: string, boardSlug: string = ''): void {
    this.activeCategorySlug = boardSlug;
    this.activeCategoryTitle = boardSlug.length > 0 ? boardSlug : '全部';
    AppStorage.setOrCreate('pendingFeedSearchQuery', keyword);
    const tok = AppStorage.get<number>('feedSearchToken') ?? 0;
    AppStorage.setOrCreate('feedSearchToken', tok + 1);
    this.switchTab(0);
  }

  private openPost(post: PostItem): void {
    this.selectedPostId = post.postId;
    LocalStoreService.getInstance().markPostReadImmediate(post.postId, post.replies);
    const param: NavDetailParam = {
      postId: post.postId,
      postItem: post,
      page: 1,
      targetFloor: 0
    };
    if (this.windowWidthVp >= 680 && this.navPathStack.size() > 0) {
      this.navPathStack.replacePathByName('PostDetail', param);
    } else {
      this.navPathStack.pushPathByName('PostDetail', param);
    }
  }

  private openPostById(postId: number, page: number, floor: number): void {
    this.selectedPostId = postId;
    LocalStoreService.getInstance().markPostReadImmediate(postId, 0);
    const param: NavDetailParam = {
      postId: postId,
      postItem: null,
      page: page,
      targetFloor: floor
    };
    this.navPathStack.pushPathByName('PostDetail', param);
  }

  private openDmThread(thread: DmThreadItem): void {
    const param: NavDmParam = { uid: thread.uid, thread: thread };
    this.navPathStack.pushPathByName('DmChat', param);
  }

  private openDmByUid(uid: number): void {
    const param: NavDmParam = { uid: uid, thread: null };
    this.navPathStack.pushPathByName('DmChat', param);
  }

  private openWebAuth(mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string): void {
    const param: NavWebParam = { url: url, title: title, mode: mode };
    this.navPathStack.pushPathByName('WebAuth', param);
  }

  private async setThemeMode(mode: ThemeMode): Promise<void> {
    const cur = LocalStoreService.getInstance().getSettings();
    const next: AppSettings = {
      themeMode: mode,
      themePreset: cur.themePreset,
      fontScale: cur.fontScale,
      showBlockedContent: cur.showBlockedContent,
      hideSignatures: cur.hideSignatures,
      terminalTheme: cur.terminalTheme,
      nestedReplyMode: cur.nestedReplyMode,
      readHistoryLimit: cur.readHistoryLimit
    };
    await LocalStoreService.getInstance().saveSettings(next);
    ThemeManager.applySystemBars(mode, this.systemColorMode, cur.themePreset);
  }

  private async setThemePreset(preset: ThemePreset): Promise<void> {
    const cur = LocalStoreService.getInstance().getSettings();
    const next: AppSettings = {
      themeMode: cur.themeMode,
      themePreset: preset,
      fontScale: cur.fontScale,
      showBlockedContent: cur.showBlockedContent,
      hideSignatures: cur.hideSignatures,
      terminalTheme: cur.terminalTheme,
      nestedReplyMode: cur.nestedReplyMode,
      readHistoryLimit: cur.readHistoryLimit
    };
    await LocalStoreService.getInstance().saveSettings(next);
    ThemeManager.applySystemBars(cur.themeMode, this.systemColorMode, preset);
    promptAction.showToast({ message: preset === 'ink_paper' ? '已切换至纸墨 (Ink Paper) 主题' : '已切换至经典青灰主题' });
  }

  private toggleQuickTheme(): void {
    const isDark = ThemeManager.resolveIsDark(this.appThemeMode, this.systemColorMode);
    const next: ThemeMode = isDark ? 'light' : 'dark';
    void this.setThemeMode(next);
    promptAction.showToast({ message: next === 'dark' ? '已切换至深色模式' : '已切换至浅色青灰风' });
  }

  private async handleCheckIn(): Promise<void> {
    if (!this.session.isSignedIn()) {
      promptAction.showToast({ message: '请先登录 NodeSeek 账号后再签到' });
      this.openWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
      return;
    }
    if (this.checkedIn) {
      this.navPathStack.pushPathByName('Growth', null);
      return;
    }
    try {
      const res = await ProfileRepository.getInstance().signInAttendance(true);
      this.checkedIn = true;
      if (res.gain > 0) {
        this.drumsticks += res.gain;
      }
      promptAction.showToast({ message: res.message || '签到成功' });
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    }
  }

  private async handleSignOut(): Promise<void> {
    this.session.signOut();
    await LocalStoreService.getInstance().clearSessionCaches();
    this.checkedIn = false;
    this.drumsticks = 0;
    this.signedInName = '';
    this.signedInUid = 0;
    AppStorage.setOrCreate('unreadTotalCount', 0);
    promptAction.showToast({ message: '已退出当前账号' });
  }

  private openExternalUrl(url: string): void {
    try {
      const ctx = AppStorage.get<common.UIAbilityContext>('abilityContext');
      if (!ctx) {
        return;
      }
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      };
      void ctx.startAbility(want).catch(() => {
        // ignore
      });
    } catch (_e) {
      // ignore
    }
  }

  @Builder
  tabBarItem(title: string, icon: Resource, activeIcon: Resource, idx: number, badgeCount: number) {
    Column({ space: 3 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        SymbolGlyph(this.currentTab === idx ? activeIcon : icon)
          .fontSize(22)
          .fontColor([this.currentTab === idx ? this.tokens().brandPrimary : this.tokens().textSecondary])
          .padding({ left: 10, right: 10, top: 2 })

        if (badgeCount > 0) {
          Text(badgeCount > 99 ? '99+' : `${badgeCount}`)
            .fontSize(9.5)
            .fontWeight(FontWeight.Bold)
            .fontFamily(ThemeManager.MONO_FONT)
            .fontColor('#FFFFFF')
            .backgroundColor(this.tokens().badgeCoral)
            .borderRadius(8)
            .constraintSize({ minWidth: 16, minHeight: 16 })
            .textAlign(TextAlign.Center)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
        }
      }
      Text(title)
        .fontSize(10.5)
        .fontWeight(this.currentTab === idx ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.currentTab === idx ? this.tokens().brandPrimary : this.tokens().textSecondary)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  renderNavDestination(name: string, param: Object) {
    if (name === 'PostDetail') {
      NavDestination() {
        PostDetailPage({
          postId: (param as NavDetailParam).postId,
          initialPost: (param as NavDetailParam).postItem,
          initialPage: (param as NavDetailParam).page,
          initialFloor: (param as NavDetailParam).targetFloor,
          initialTitle: (param as NavDetailParam).postItem ? (param as NavDetailParam).postItem!.title : '',
          tokens: this.tokens(),
          legacyPalette: this.legacyPalette(),
          fontScale: this.appFontScale,
          hideBackButton: this.windowWidthVp >= 680,
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenPost: (pid: number, pg: number, fl: number) => this.openPostById(pid, pg, fl),
          onOpenUser: (uid: number, uname: string) => {
            const p: NavUserParam = { uid: uid, userName: uname };
            this.navPathStack.pushPathByName('UserSpace', p);
          },
          onOpenWebAuth: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) =>
            this.openWebAuth(mode, url, title),
          onOpenExternalUrl: (url: string) => this.openExternalUrl(url),
          onOpenImageHost: () => {
            this.navPathStack.pushPathByName('ImageHost', 'open');
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'DmChat') {
      NavDestination() {
        DmChatPage({
          uid: (param as NavDmParam).uid,
          initialThread: (param as NavDmParam).thread,
          tokens: this.tokens(),
          onBack: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'WebAuth') {
      NavDestination() {
        WebAuthPage({
          targetUrl: (param as NavWebParam).url,
          pageTitle: (param as NavWebParam).title,
          webMode: (param as NavWebParam).mode,
          palette: this.legacyPalette(),
          onClose: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'UserSpace') {
      NavDestination() {
        UserSpacePage({
          uid: (param as NavUserParam).uid,
          initialName: (param as NavUserParam).userName,
          palette: this.legacyPalette(),
          fontScale: this.appFontScale,
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenPost: (pid: number, fl: number, _t: string) => this.openPostById(pid, 1, fl),
          onOpenMessageThread: (uid: number, _n: string) => this.openDmByUid(uid)
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'Collections') {
      NavDestination() {
        CollectionsPage({
          mode: (param as NavCollectionParam).mode,
          uid: (param as NavCollectionParam).uid,
          palette: this.legacyPalette(),
          fontScale: this.appFontScale,
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenPost: (pid: number, fl: number, _t: string) => this.openPostById(pid, 1, fl)
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'Growth') {
      NavDestination() {
        GrowthPage({
          palette: this.legacyPalette(),
          fontScale: this.appFontScale,
          onBack: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'Settings') {
      NavDestination() {
        SettingsPage({
          palette: this.legacyPalette(),
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenTerms: () => {
            this.navPathStack.pushPathByName('Terms', null);
          },
          onOpenWebAuth: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) =>
            this.openWebAuth(mode, url, title)
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'NetworkDns') {
      NavDestination() {
        NetworkDnsPage({
          tokens: this.tokens(),
          onBack: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'ImageHost') {
      NavDestination() {
        ImageHostPage({
          tokens: this.tokens(),
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenExternalUrl: (url: string) => this.openExternalUrl(url)
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'FollowList') {
      NavDestination() {
        FollowPage({
          tokens: this.tokens(),
          initialTab: Number(param ?? 0),
          onBack: () => {
            this.navPathStack.pop();
          },
          onOpenUser: (uid: number, uname: string) => {
            const p: NavUserParam = { uid: uid, userName: uname };
            this.navPathStack.pushPathByName('UserSpace', p);
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'Invite') {
      NavDestination() {
        InvitePage({
          tokens: this.tokens(),
          onBack: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    } else if (name === 'Terms') {
      NavDestination() {
        TermsPage({
          tokens: this.tokens(),
          onBack: () => {
            this.navPathStack.pop();
          }
        })
      }
      .hideTitleBar(true)
      .backgroundColor(this.tokens().bgPage)
    }
  }

  build() {
    Stack() {
      // Hidden 1x1 ArkWeb Chromium Fetch Bridge & UA reader
      Web({ src: WebFetchBridge.originBootstrapUrl(), controller: this.uaWarmerController })
        .width(1)
        .height(1)
        .opacity(0)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .fileAccess(false)
        .mixedMode(MixedMode.None)
        .javaScriptProxy({
          object: this.fetchBridge.proxy,
          name: '__nsFetchBridge',
          methodList: ['onFetchResult'],
          controller: this.uaWarmerController
        })
        .hitTestBehavior(HitTestMode.None)
        .onControllerAttached(() => {
          this.fetchBridge.attachController(this.uaWarmerController);
          try {
            const ua = this.uaWarmerController.getUserAgent();
            this.session.setRuntimeUserAgent(ua);
          } catch (_e) {
            // ignore
          }
        })
        .onPageEnd((event) => {
          if (event && event.url) {
            this.fetchBridge.markOriginReady(event.url);
          }
        })
        .onErrorReceive((event) => {
          if (event && event.request && event.request.isMainFrame()) {
            this.fetchBridge.markBootstrapFailed();
          }
        })

      // One-to-Many Adaptive Navigation
      Navigation(this.navPathStack) {
        Tabs({ barPosition: BarPosition.End, index: this.currentTab, controller: this.tabsController }) {
          // Tab 0: 广场
          TabContent() {
            FeedPage({
              tokens: this.tokens(),
              fontScale: this.appFontScale,
              selectedPostId: this.selectedPostId,
              checkedIn: this.checkedIn,
              activeCategorySlug: $activeCategorySlug,
              activeCategoryTitle: $activeCategoryTitle,
              activeFeedSort: $activeFeedSort,
              localPublishedPosts: this.localPublishedPosts,
              onOpenPost: (p: PostItem) => this.openPost(p),
              onCheckIn: () => {
                void this.handleCheckIn();
              },
              onOpenCompose: () => {
                this.activeModal = 'compose';
              },
              onOpenWebAuth: (mode: 'sign_in' | 'challenge', url: string, title: string) =>
                this.openWebAuth(mode, url, title)
            })
          }
          .tabBar(this.tabBarItem('广场', $r('sys.symbol.house'), $r('sys.symbol.house_fill'), 0, 0))

          // Tab 1: 消息
          TabContent() {
            MessagesPage({
              tokens: this.tokens(),
              drumsticks: this.drumsticks,
              activeSubTab: $msgSubTab,
              onOpenPostFloor: (pid: number, fl: number) =>
                this.openPostById(pid, fl > 0 ? NodeSeekSite.pageOfFloor(fl) : 1, fl),
              onOpenDmChat: (t: DmThreadItem) => this.openDmThread(t),
              onMarkAllRead: () => {
                AppStorage.setOrCreate('unreadTotalCount', 0);
              },
              onOpenSignIn: () => {
                this.openWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
              }
            })
          }
          .tabBar(this.tabBarItem('消息', $r('sys.symbol.bell'), $r('sys.symbol.bell_fill'), 1, this.unreadTotalCount))

          // Tab 2: 我的
          TabContent() {
            ProfilePage({
              tokens: this.tokens(),
              checkedIn: this.checkedIn,
              drumsticks: $drumsticks,
              vpsExpiringCount: this.vpsList.filter((v: VpsReminderItem) => v.daysLeft <= 14).length,
              hasTradeUnread: this.unreadTotalCount > 0,
              hasPostDraft: this.hasPostDraft,
              onCheckIn: () => {
                void this.handleCheckIn();
              },
              onToggleTheme: () => this.toggleQuickTheme(),
              onOpenModal: (id: string) => {
                this.activeModal = id;
              },
              onOpenMyTrade: () => {
                this.msgSubTab = 1;
                this.switchTab(1);
              },
              onOpenCollection: (mode: 'bookmarks' | 'history' | 'my_topics' | 'my_comments', uid: number) => {
                const p: NavCollectionParam = { mode: mode, uid: uid };
                this.navPathStack.pushPathByName('Collections', p);
              },
              onOpenGrowth: () => {
                this.navPathStack.pushPathByName('Growth', null);
              },
              onOpenNetworkDns: () => {
                this.navPathStack.pushPathByName('NetworkDns', null);
              },
              onOpenImageHost: () => {
                this.navPathStack.pushPathByName('ImageHost', null);
              },
              onOpenFollowList: (initialTab: number) => {
                this.navPathStack.pushPathByName('FollowList', initialTab);
              },
              onOpenInvite: () => {
                this.navPathStack.pushPathByName('Invite', null);
              },
              onOpenTerms: () => {
                this.navPathStack.pushPathByName('Terms', null);
              },
              onOpenSelfSpace: (uid: number, uname: string) => {
                const p: NavUserParam = { uid: uid, userName: uname };
                this.navPathStack.pushPathByName('UserSpace', p);
              },
              onOpenFullSettings: () => {
                this.navPathStack.pushPathByName('Settings', null);
              },
              onOpenWebPage: (mode: 'sign_in' | 'challenge' | 'manage', url: string, title: string) =>
                this.openWebAuth(mode, url, title),
              onOpenAwardFeed: () => this.jumpToAwardFeed(),
              onOpenBoard: (slug: string, title: string) => this.jumpToBoard(slug, title, 'replyTime'),
              onOpenSearch: (kw: string, slug: string) => this.triggerFeedSearch(kw, slug),
              onProfileLoaded: (p: UserProfile | null) => {
                this.signedInName = p ? p.name : '';
                this.signedInUid = p ? p.uid : 0;
              }
            })
          }
          .tabBar(this.tabBarItem('我的', $r('sys.symbol.person'), $r('sys.symbol.person_fill'), 2, 0))
        }
        .barHeight(60 + this.safeAreaBottom * 0.5)
        .barBackgroundColor(this.tokens().glassBg)
        .barBackgroundBlurStyle(BlurStyle.Thin)
        .barOverlap(true)
        .scrollable(false)
        .onChange((idx: number) => {
          this.currentTab = idx;
        })
        .width('100%')
        .height('100%')
      }
      .mode(NavigationMode.Auto)
      .navBarWidth(380)
      .hideTitleBar(true)
      .hideToolBar(true)
      .navDestination(this.renderNavDestination)
      .width('100%')
      .height('100%')
      .backgroundColor(this.tokens().bgPage)

      // Bottom Drawer Modals
      if (this.activeModal === 'compose') {
        ComposePostSheet({
          tokens: this.tokens(),
          currentAuthor: this.signedInName,
          onClose: () => {
            this.activeModal = '';
          },
          onRequireSignIn: () => {
            this.openWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
          },
          onOpenImageHost: () => {
            this.activeModal = '';
            this.navPathStack.pushPathByName('ImageHost', null);
          },
          onDraftChanged: () => {
            void this.refreshDraftState();
          },
          onPublished: (newPost: PostItem, remoteId: number) => {
            this.activeModal = '';
            this.localPublishedPosts = [newPost, ...this.localPublishedPosts];
            if (remoteId > 0) {
              this.openPostById(remoteId, 1, 0);
            }
          }
        })
      } else if (this.activeModal === 'calc') {
        RemainingValueSheet({
          tokens: this.tokens(),
          onClose: () => {
            this.activeModal = '';
          }
        })
      } else if (this.activeModal === 'keywords') {
        KeywordMonitorSheet({
          tokens: this.tokens(),
          keywords: $keywords,
          onOpenPost: (p: PostItem) => this.openPost(p),
          onClose: () => {
            this.activeModal = '';
          }
        })
      } else if (this.activeModal === 'vps') {
        VpsExpirySheet({
          tokens: this.tokens(),
          vpsList: $vpsList,
          onClose: () => {
            this.activeModal = '';
          }
        })
      } else if (this.activeModal === 'cookie') {
        CookieSyncSheet({
          tokens: this.tokens(),
          onOpenChallenge: () => {
            this.openWebAuth('challenge', `${NodeSeekSite.BASE_URL}/`, 'Cloudflare 安全验证');
          },
          onOpenSignIn: () => {
            this.openWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
          },
          onOpenDns: () => {
            this.navPathStack.pushPathByName('NetworkDns', null);
          },
          onClose: () => {
            this.activeModal = '';
          }
        })
      } else if (this.activeModal === 'accounts') {
        AccountSwitchSheet({
          tokens: this.tokens(),
          signedInName: this.signedInName,
          signedInUid: this.signedInUid,
          onWebSignIn: () => {
            this.openWebAuth('sign_in', `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`, '登录 NodeSeek');
          },
          onOpenSelfSpace: () => {
            if (this.signedInUid > 0) {
              const p: NavUserParam = { uid: this.signedInUid, userName: this.signedInName };
              this.navPathStack.pushPathByName('UserSpace', p);
            }
          },
          onSignOut: () => {
            void this.handleSignOut();
          },
          onClose: () => {
            this.activeModal = '';
          }
        })
      } else if (this.activeModal === 'settings') {
        SettingsSheet({
          tokens: this.tokens(),
          currentThemeMode: this.appThemeMode,
          currentThemePreset: this.appThemePreset,
          onSelectTheme: (m: ThemeMode) => {
            void this.setThemeMode(m);
          },
          onSelectPreset: (p: ThemePreset) => {
            void this.setThemePreset(p);
          },
          onOpenDns: () => {
            this.navPathStack.pushPathByName('NetworkDns', null);
          },
          onOpenFullSettings: () => {
            this.navPathStack.pushPathByName('Settings', null);
          },
          onClose: () => {
            this.activeModal = '';
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens().bgPage)
  }
}
