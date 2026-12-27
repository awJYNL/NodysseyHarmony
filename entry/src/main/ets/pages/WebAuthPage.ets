import { webview } from '@kit.ArkWeb';
import promptAction from '@ohos.promptAction';
import { NodeSeekSite } from '../model/SiteConfig';
import { AppPalette } from '../theme/AppTheme';
import { SessionService } from '../services/SessionService';
import { WebFetchBridge } from '../services/WebFetchBridge';
import { DohService } from '../services/DohService';

/**
 * Restricted NodeSeek ArkWeb for Login, Cloudflare Managed Challenge, and Web fallback.
 *
 * Security & Cloudflare invariants:
 * - NEVER calls setCustomUserAgent(). Reads real WebView UA via controller.getUserAgent().
 * - Enables first-party and third-party cookies (required by `challenges.cloudflare.com` Turnstile iframe).
 * - Allows NodeSeek, Cloudflare Turnstile/Challenge, Telegram OAuth, and internal `about:blank`/`blob:`/`data:` frames.
 * - Syncs live VPN/proxy state before loading so ArkWeb HTTP DNS never collides with an active VPN.
 * - Polls SessionService.peek() every 500ms; calls SessionService.sync() ONLY on exit.
 */
@Component
export struct WebAuthPage {
  @Prop targetUrl: string = 'https://www.nodeseek.com/signIn.html';
  @Prop pageTitle: string = 'NodeSeek';
  @Prop webMode: 'sign_in' | 'challenge' | 'manage' = 'sign_in';
  @Prop palette: AppPalette;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @State loadProgress: number = 0;
  @State statusHint: string = '';
  @State detectedReady: boolean = false;
  @State effectiveUrl: string = 'https://www.nodeseek.com/';

  private readonly controller: webview.WebviewController = new webview.WebviewController();
  private readonly session: SessionService = SessionService.getInstance();
  private pollTimerId: number = -1;
  private initialSignedIn: boolean = false;
  private initialFp: number = 0;

  onClose?: (sessionChanged: boolean) => void;

  aboutToAppear(): void {
    // Normalize target URL (guard against empty or relative paths)
    const raw = (this.targetUrl ?? '').trim();
    if (raw.length > 0) {
      this.effectiveUrl = NodeSeekSite.absoluteUrl(raw);
    } else {
      this.effectiveUrl = this.webMode === 'sign_in'
        ? `${NodeSeekSite.BASE_URL}${NodeSeekSite.PATH_SIGN_IN_WEB}`
        : `${NodeSeekSite.BASE_URL}/`;
    }

    // Ensure ArkWeb cookies & third-party cookies are enabled (required for Cloudflare Turnstile)
    try {
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
    } catch (_e) {
      // ignore if engine not yet initialized
    }

    // Re-check live VPN/system proxy state so ArkWeb SECURE_ONLY DoH is suspended while VPN is ON
    void DohService.getInstance().refreshProxyState(true);

    const snap = this.session.peek();
    this.initialSignedIn = snap.isSignedIn;
    this.initialFp = snap.fingerprint;
    this.statusHint = this.webMode === 'challenge'
      ? '请完成页面中的 Cloudflare 安全验证，完成后点击右上角「完成」返回'
      : (this.webMode === 'sign_in'
        ? '在官方页面完成登录后，将自动同步会话 Cookie'
        : '仅允许访问 NodeSeek 官方页面');

    this.pollTimerId = setInterval(() => {
      const cur = this.session.peek();
      if (this.webMode === 'sign_in' && !this.initialSignedIn && cur.isSignedIn) {
        this.detectedReady = true;
        this.statusHint = '已检测到登录成功，点击右上角「完成」即可返回应用';
      } else if (this.webMode === 'challenge' && cur.hasClearance && cur.fingerprint !== this.initialFp) {
        this.detectedReady = true;
        this.statusHint = '已获得安全验证凭证，点击右上角「完成」即可刷新页面';
      }
    }, 500);
  }

  aboutToDisappear(): void {
    if (this.pollTimerId >= 0) {
      clearInterval(this.pollTimerId);
      this.pollTimerId = -1;
    }
    this.session.sync(false);
  }

  private finishAndClose(forceRefresh: boolean): void {
    if (this.pollTimerId >= 0) {
      clearInterval(this.pollTimerId);
      this.pollTimerId = -1;
    }
    const beforeFp = this.initialFp;
    const after = this.session.sync(forceRefresh || this.detectedReady);
    if (forceRefresh || this.detectedReady || after.fingerprint !== beforeFp) {
      WebFetchBridge.getInstance().reloadOrigin();
    }
    const changed = forceRefresh || after.fingerprint !== beforeFp || after.isSignedIn !== this.initialSignedIn || this.detectedReady;
    if (this.onClose) {
      this.onClose(changed);
    }
  }

  private matchesDomain(host: string, domain: string): boolean {
    return host === domain || host.endsWith(`.${domain}`);
  }

  private isAllowedUrl(url: string): boolean {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return true;
    }
    const lower = trimmed.toLowerCase();
    // Allow internal browser / Turnstile interstitial schemes
    if (
      lower === 'about:blank' ||
      lower.startsWith('about:') ||
      lower.startsWith('blob:') ||
      lower.startsWith('data:') ||
      lower.startsWith('javascript:')
    ) {
      return true;
    }
    if (NodeSeekSite.isTrustedWebViewUrl(trimmed)) {
      return true;
    }
    const host = NodeSeekSite.extractHost(trimmed);
    if (host.length === 0) {
      return false;
    }
    // Allow all NodeSeek subdomains (including HTTP->HTTPS HSTS upgrades)
    if (this.matchesDomain(host, 'nodeseek.com')) {
      return true;
    }
    // Allow Cloudflare Turnstile / Managed Challenge & captcha verification domains
    if (
      this.matchesDomain(host, 'cloudflare.com') ||
      this.matchesDomain(host, 'cloudflareinsights.com') ||
      this.matchesDomain(host, 'hcaptcha.com') ||
      this.matchesDomain(host, 'recaptcha.net') ||
      this.matchesDomain(host, 'gstatic.com') ||
      this.matchesDomain(host, 'google.com')
    ) {
      return true;
    }
    // Allow Telegram OAuth (used by NodeSeek sign-in & account binding)
    if (this.matchesDomain(host, 'telegram.org')) {
      return true;
    }
    if (this.webMode === 'manage' && this.matchesDomain(host, 'nodeimage.com')) {
      return true;
    }
    return false;
  }

  build() {
    Column() {
      // Header bar
      Row({ space: 8 }) {
        Text('取消')
          .fontSize(14)
          .fontColor(this.palette.textSecondary)
          .padding({ left: 4, right: 6, top: 4, bottom: 4 })
          .onClick(() => this.finishAndClose(false))

        Text(this.pageTitle)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.Center)

        Text('刷新')
          .fontSize(13.5)
          .fontColor(this.palette.accent)
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            try {
              this.controller.refresh();
            } catch (_e) {
              // ignore
            }
          })

        Button(this.detectedReady ? '完成 ✓' : '完成')
          .height(32)
          .fontSize(13)
          .fontColor(this.palette.accentOnSolid)
          .backgroundColor(this.detectedReady ? this.palette.badgeSuccess : this.palette.accent)
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .onClick(() => this.finishAndClose(true))
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)

      if (this.loadProgress > 0 && this.loadProgress < 100) {
        Progress({ value: this.loadProgress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2.5)
          .color(this.palette.accent)
      }

      if (this.statusHint.length > 0) {
        Row() {
          Text(this.statusHint)
            .fontSize(12)
            .fontColor(this.detectedReady ? this.palette.badgeSuccess : this.palette.textSecondary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 7, bottom: 7 })
        .backgroundColor(this.detectedReady ? this.palette.badgeSuccessSoft : this.palette.surfaceElevated)
      }

      Web({ src: this.effectiveUrl, controller: this.controller })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .fileAccess(false)
        .mixedMode(MixedMode.None)
        .onControllerAttached(() => {
          try {
            webview.WebCookieManager.putAcceptCookieEnabled(true);
            webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
            // Read native ArkWeb UA without overriding it!
            const ua = this.controller.getUserAgent();
            this.session.setRuntimeUserAgent(ua);
          } catch (_e) {
            // ignore
          }
        })
        .onProgressChange((event) => {
          if (event) {
            this.loadProgress = event.newProgress;
          }
        })
        .onPageEnd(() => {
          this.session.flushCookies();
          if (this.webMode === 'challenge' && !this.detectedReady) {
            this.controller.runJavaScript(
              '!!(document.querySelector(".post-list") || document.getElementById("nsk-body") || document.getElementById("temp-script"))'
            ).then((res: string) => {
              if (res === 'true') {
                this.detectedReady = true;
                this.statusHint = '页面已正常访问，点击右上角「完成」即可返回刷新';
              }
            }).catch(() => {
              // ignore
            });
          }
        })
        .onErrorReceive((event) => {
          if (event && event.request && event.request.isMainFrame()) {
            const info = event.error ? event.error.getErrorInfo() : '页面加载失败';
            this.statusHint = `加载异常：${info}，可点击右上角「刷新」重试`;
          }
        })
        .onLoadIntercept((event) => {
          if (!event || !event.data) {
            return false;
          }
          const reqUrl = event.data.getRequestUrl();
          const isMainFrame = event.data.isMainFrame();
          if (isMainFrame && reqUrl.length > 0 && !this.isAllowedUrl(reqUrl)) {
            const host = NodeSeekSite.extractHost(reqUrl);
            try {
              promptAction.showToast({
                message: host.length > 0
                  ? `已拦截非站内跳转 (${host})`
                  : '已拦截非 NodeSeek 站内跳转'
              });
            } catch (_e) {
              // ignore
            }
            return true;
          }
          return false;
        })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }
}
