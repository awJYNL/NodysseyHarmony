import { webview } from '@kit.ArkWeb';
import { NodeSeekSite } from '../model/SiteConfig';

export interface SessionSnapshot {
  isSignedIn: boolean;
  fingerprint: number;
  generation: number;
  hasClearance: boolean;
  cookieCount: number;
}

/**
 * Shared cookie & runtime User-Agent bridge between ArkWeb and @ohos.net.http.
 *
 * Critical NodeSeek / Cloudflare invariants (ported from Nodyssey architecture.md):
 * 1. NEVER override ArkWeb's User-Agent. Read it at runtime via WebviewController.getUserAgent()
 *    and pass that exact string on HTTP requests so UA matches Chromium Sec-CH-UA / userAgentData.
 * 2. Never replay `sortBy` cookie on HTTP requests (causes nginx 503 when signed out).
 * 3. Maintain `colorscheme=light|dark` cookie so `/api/account/getInfo` includes `readme`.
 * 4. Distinguish `peek()` (used during WebView polling) from `sync()` (commits generation change
 *    when closing WebView so mid-challenge HTTP traffic is never fired).
 */
export class SessionService {
  private static instance: SessionService;
  private runtimeUserAgent: string = '';
  private generation: number = 0;
  private lastPublishedFingerprint: number = 0;
  private colorScheme: 'light' | 'dark' = 'light';

  private constructor() {}

  static getInstance(): SessionService {
    if (!SessionService.instance) {
      SessionService.instance = new SessionService();
    }
    return SessionService.instance;
  }

  setRuntimeUserAgent(ua: string): void {
    const trimmed = ua.trim();
    if (trimmed.length > 0 && trimmed !== this.runtimeUserAgent) {
      this.runtimeUserAgent = trimmed;
      AppStorage.setOrCreate('runtimeUserAgent', trimmed);
    }
  }

  getUserAgent(): string {
    if (this.runtimeUserAgent.length > 0) {
      return this.runtimeUserAgent;
    }
    return NodeSeekSite.FALLBACK_USER_AGENT;
  }

  setColorScheme(isDark: boolean): void {
    const next: 'light' | 'dark' = isDark ? 'dark' : 'light';
    this.colorScheme = next;
    try {
      for (let i = 0; i < NodeSeekSite.SESSION_URLS.length; i++) {
        webview.WebCookieManager.configCookieSync(
          NodeSeekSite.SESSION_URLS[i],
          `colorscheme=${next}; Path=/`
        );
      }
    } catch (_e) {
      // ArkWeb engine may not be initialized yet; HTTP header will still inject it.
    }
  }

  /**
   * Reads cookies across both `https://www.nodeseek.com` and `https://nodeseek.com`,
   * deduplicating by name and stripping `sortBy` (unreplayable).
   */
  getCookieMap(): Map<string, string> {
    const map = new Map<string, string>();
    for (let u = 0; u < NodeSeekSite.SESSION_URLS.length; u++) {
      const targetUrl = NodeSeekSite.SESSION_URLS[u];
      try {
        const raw = webview.WebCookieManager.fetchCookieSync(targetUrl);
        if (!raw || raw.trim().length === 0) {
          continue;
        }
        const pairs = raw.split(';');
        for (let i = 0; i < pairs.length; i++) {
          const part = pairs[i].trim();
          if (part.length === 0) {
            continue;
          }
          const eq = part.indexOf('=');
          if (eq <= 0) {
            continue;
          }
          const name = part.slice(0, eq).trim();
          const val = part.slice(eq + 1).trim();
          if (name.length > 0 && !map.has(name)) {
            map.set(name, val);
          }
        }
      } catch (_e) {
        // Ignore if cookie store not ready
      }
    }
    return map;
  }

  /**
   * Builds the `Cookie` header value for HTTP requests to NodeSeek.
   * Strips `sortBy` and guarantees `colorscheme` is present.
   */
  buildHttpCookieHeader(): string {
    const map = this.getCookieMap();
    for (let i = 0; i < NodeSeekSite.UNREPLAYABLE_COOKIES.length; i++) {
      map.delete(NodeSeekSite.UNREPLAYABLE_COOKIES[i]);
    }
    if (!map.has('colorscheme')) {
      map.set('colorscheme', this.colorScheme);
    }
    const parts: string[] = [];
    map.forEach((value: string, key: string) => {
      parts.push(`${key}=${value}`);
    });
    return parts.join('; ');
  }

  /**
   * Persists Set-Cookie values returned by @ohos.net.http back into ArkWeb's WebCookieManager.
   * Deliberately ignores `sortBy` cookies.
   */
  ingestSetCookieHeaders(url: string, setCookieRaw: string | string[] | undefined): void {
    if (!setCookieRaw) {
      return;
    }
    const items: string[] = [];
    if (Array.isArray(setCookieRaw)) {
      for (let i = 0; i < setCookieRaw.length; i++) {
        items.push(setCookieRaw[i]);
      }
    } else if (typeof setCookieRaw === 'string' && setCookieRaw.length > 0) {
      // Split multiple Set-Cookie lines carefully (avoid splitting Expires=Wed, 21 Oct ...)
      const splitCookies = this.splitCombinedSetCookie(setCookieRaw);
      for (let i = 0; i < splitCookies.length; i++) {
        items.push(splitCookies[i]);
      }
    }

    for (let i = 0; i < items.length; i++) {
      const cookieLine = items[i].trim();
      if (cookieLine.length === 0) {
        continue;
      }
      const eq = cookieLine.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const name = cookieLine.slice(0, eq).trim();
      if (NodeSeekSite.UNREPLAYABLE_COOKIES.indexOf(name) >= 0) {
        continue;
      }
      try {
        webview.WebCookieManager.configCookieSync(url, cookieLine);
      } catch (_e) {
        // Ignore invalid cookie lines
      }
    }
    this.flushCookies();
  }

  private splitCombinedSetCookie(header: string): string[] {
    // Handle comma-joined Set-Cookie headers while preserving `Expires=Mon, 01 Jan ...`
    const result: string[] = [];
    let start = 0;
    let i = 0;
    while (i < header.length) {
      if (header.charAt(i) === ',') {
        const rest = header.slice(i + 1);
        // If next non-space token has `name=value` before `;`, it's a new cookie
        if (/^\s*[A-Za-z0-9_!#$%&'*+\-.^`|~]+=/.test(rest)) {
          const piece = header.slice(start, i).trim();
          if (piece.length > 0) {
            result.push(piece);
          }
          start = i + 1;
        }
      }
      i++;
    }
    const tail = header.slice(start).trim();
    if (tail.length > 0) {
      result.push(tail);
    }
    return result;
  }

  private isCloudflareNoise(name: string): boolean {
    if (name === 'cf_clearance') {
      return false;
    }
    const lower = name.toLowerCase();
    return lower.startsWith('__cf') || lower.startsWith('_cf') || lower.startsWith('cf_') || lower === 'colorscheme' || lower === 'sortby';
  }

  /**
   * Read-only inspection used during WebView polling — does NOT bump generation.
   */
  peek(): SessionSnapshot {
    const map = this.getCookieMap();
    let signedIn = false;
    let hasClearance = false;
    const stableEntries: string[] = [];

    map.forEach((value: string, key: string) => {
      const lower = key.toLowerCase();
      if (NodeSeekSite.SESSION_COOKIE_NAMES.indexOf(lower) >= 0 && value.length > 0) {
        signedIn = true;
      }
      if (lower === 'cf_clearance' && value.length > 0) {
        hasClearance = true;
      }
      if (!this.isCloudflareNoise(key)) {
        stableEntries.push(`${key}=${value}`);
      }
    });

    stableEntries.sort();
    const fp = this.hashString(stableEntries.join(';'));
    return {
      isSignedIn: signedIn,
      fingerprint: fp,
      generation: this.generation,
      hasClearance: hasClearance,
      cookieCount: map.size
    };
  }

  /**
   * Publishes session state changes to AppStorage (call when leaving WebAuthPage or after native sign-in/out).
   */
  sync(forceBump: boolean = false): SessionSnapshot {
    this.flushCookies();
    const snap = this.peek();
    if (forceBump || snap.fingerprint !== this.lastPublishedFingerprint) {
      this.lastPublishedFingerprint = snap.fingerprint;
      this.generation += 1;
    }
    const published: SessionSnapshot = {
      isSignedIn: snap.isSignedIn,
      fingerprint: snap.fingerprint,
      generation: this.generation,
      hasClearance: snap.hasClearance,
      cookieCount: snap.cookieCount
    };
    AppStorage.setOrCreate('sessionSignedIn', published.isSignedIn);
    AppStorage.setOrCreate('sessionGeneration', published.generation);
    AppStorage.setOrCreate('sessionFingerprint', published.fingerprint);
    return published;
  }

  isSignedIn(): boolean {
    return this.peek().isSignedIn;
  }

  getFingerprint(): number {
    return this.peek().fingerprint;
  }

  getGeneration(): number {
    return this.generation;
  }

  signOut(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
      this.flushCookies();
    } catch (_e) {
      // Ignore
    }
    this.setColorScheme(this.colorScheme === 'dark');
    this.sync(true);
  }

  flushCookies(): void {
    try {
      webview.WebCookieManager.saveCookieAsync();
    } catch (_e) {
      // Ignore
    }
  }

  private hashString(input: string): number {
    let hash = 2166136261;
    for (let i = 0; i < input.length; i++) {
      hash ^= input.charCodeAt(i);
      hash = Math.imul(hash, 16777619);
    }
    return hash >>> 0;
  }
}
