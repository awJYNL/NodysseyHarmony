import http from '@ohos.net.http';
import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { SessionService } from './SessionService';
import { WebFetchBridge } from './WebFetchBridge';
import { DohService } from './DohService';
import { NativeEchService } from './NativeEchService';

export interface HttpResponseData {
  statusCode: number;
  body: string;
  headers: Map<string, string>;
  location: string;
}

export interface HttpCallOptions {
  method?: http.RequestMethod;
  body?: string;
  referer?: string;
  isJson?: boolean;
  includeOrigin?: boolean;
  dynamicSign?: boolean;
  extraHeaders?: Map<string, string>;
  timeoutMs?: number;
  allowNon2xx?: boolean;
  isSearchRoute?: boolean;
  followRedirects?: boolean;
}

/**
 * NodeSeek HTTP transport supporting:
 * 1. Rust native DoH + rustls (AWS-LC HPKE) ECH + US-West/Japan SmartRoute (`NativeEchService`)
 *    when Encrypted DNS + Native ECH is enabled.
 * 2. ArkWeb Chromium same-origin fetch bridge (`WebFetchBridge`) when Native ECH is disabled.
 * 3. `@ohos.net.http` fallback.
 */
export class HttpTransport {
  private static instance: HttpTransport;
  private readonly session: SessionService = SessionService.getInstance();
  private lastSearchRequestMs: number = 0;

  private constructor() {}

  static getInstance(): HttpTransport {
    if (!HttpTransport.instance) {
      HttpTransport.instance = new HttpTransport();
    }
    return HttpTransport.instance;
  }

  async getHtml(path: string, referer?: string, isSearchRoute: boolean = false): Promise<string> {
    const url = NodeSeekSite.absoluteUrl(path);
    if (isSearchRoute) {
      await this.enforceSearchInterval();
    }
    const resp = await this.executeWithRetry(url, {
      method: http.RequestMethod.GET,
      referer: referer ?? `${NodeSeekSite.BASE_URL}/`,
      isJson: false,
      isSearchRoute: isSearchRoute
    });
    const err = this.detectHtmlFailure(resp.body, resp.statusCode, resp.headers, url, isSearchRoute);
    if (err) {
      throw err;
    }
    return resp.body;
  }

  async getJson(path: string, referer?: string, dynamicSign: boolean = false): Promise<string> {
    const url = NodeSeekSite.absoluteUrl(path);
    const resp = await this.executeWithRetry(url, {
      method: http.RequestMethod.GET,
      referer: referer ?? `${NodeSeekSite.BASE_URL}/`,
      isJson: true,
      dynamicSign: dynamicSign
    });
    this.checkApiAnswer(path, url, resp, false);
    return resp.body;
  }

  async postJson(
    path: string,
    body: string,
    referer?: string,
    extraHeaders?: Map<string, string>,
    allowNon2xx: boolean = false,
    dynamicSign: boolean = false
  ): Promise<HttpResponseData> {
    const url = NodeSeekSite.absoluteUrl(path);
    const resp = await this.executeOnce(url, {
      method: http.RequestMethod.POST,
      body: body,
      referer: referer ?? `${NodeSeekSite.BASE_URL}/`,
      isJson: true,
      includeOrigin: true,
      dynamicSign: dynamicSign,
      extraHeaders: extraHeaders,
      allowNon2xx: allowNon2xx
    });
    this.checkApiAnswer(path, url, resp, allowNon2xx);
    return resp;
  }

  async resolveRedirectLocation(path: string): Promise<string> {
    const url = NodeSeekSite.absoluteUrl(path);
    const resp = await this.executeOnce(url, {
      method: http.RequestMethod.GET,
      referer: `${NodeSeekSite.BASE_URL}/`,
      isJson: false,
      allowNon2xx: true,
      followRedirects: false
    });
    return resp.location;
  }

  static generateCsrfToken(): string {
    const chars = '0123456789abcdef';
    let out = '';
    for (let i = 0; i < 16; i++) {
      out += chars.charAt(Math.floor(Math.random() * 16));
    }
    return out;
  }

  private async enforceSearchInterval(): Promise<void> {
    const now = Date.now();
    const elapsed = now - this.lastSearchRequestMs;
    if (this.lastSearchRequestMs > 0 && elapsed < 2050) {
      await this.delay(2050 - elapsed);
    }
    this.lastSearchRequestMs = Date.now();
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(() => resolve(), ms);
    });
  }

  private async executeWithRetry(url: string, opts: HttpCallOptions): Promise<HttpResponseData> {
    const first = await this.executeOnce(url, opts);
    if (
      (first.statusCode === 502 || first.statusCode === 503 || first.statusCode === 504) &&
      !this.isCloudflareChallenge(first.body, first.headers)
    ) {
      await this.delay(600);
      return await this.executeOnce(url, opts);
    }
    return first;
  }

  private async executeViaNativeEch(
    initialUrl: string,
    initialMethod: string,
    baseHeaders: Record<string, string>,
    initialBody: string | undefined,
    followRedirects: boolean
  ): Promise<HttpResponseData> {
    const doh = DohService.getInstance();
    const native = NativeEchService.getInstance();
    const settings = doh.buildNativeEchSettings();

    let currentUrl = initialUrl;
    let currentMethod = initialMethod;
    let currentBody = initialBody;

    for (let hop = 0; hop < 4; hop++) {
      const reqHeaders: Record<string, string> = {};
      const keys = Object.keys(baseHeaders);
      for (let i = 0; i < keys.length; i++) {
        reqHeaders[keys[i]] = baseHeaders[keys[i]];
      }
      const cookieHeader = this.session.buildHttpCookieHeader();
      if (cookieHeader.length > 0) {
        reqHeaders['Cookie'] = cookieHeader;
      }

      const res = await native.execute(currentUrl, currentMethod, reqHeaders, currentBody, settings, false);
      if (res.setCookies.length > 0) {
        this.session.ingestSetCookieHeaders(currentUrl, res.setCookies);
      }

      if (res.error.length > 0 || res.statusCode <= 0) {
        throw new SiteException(
          'network',
          `ECH 直连失败 (${res.facts.stage}:${res.error || 'connection_failed'})`
        );
      }

      const isRedirect =
        res.statusCode === 301 ||
        res.statusCode === 302 ||
        res.statusCode === 303 ||
        res.statusCode === 307 ||
        res.statusCode === 308;

      if (followRedirects && isRedirect && res.location.length > 0 && hop < 3) {
        const nextUrl = this.resolveSameOriginHttpsRedirect(currentUrl, res.location);
        if (nextUrl.length > 0) {
          currentUrl = nextUrl;
          if (res.statusCode === 301 || res.statusCode === 302 || res.statusCode === 303) {
            currentMethod = 'GET';
            currentBody = undefined;
          }
          continue;
        }
      }

      return {
        statusCode: res.statusCode,
        body: res.body,
        headers: res.headers,
        location: res.location
      };
    }

    throw new SiteException('network', 'ECH 重定向次数过多');
  }

  private resolveSameOriginHttpsRedirect(baseUrl: string, location: string): string {
    const trimmed = location.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.startsWith('//')) {
      const full = `https:${trimmed}`;
      return NodeSeekSite.isOwnSiteUrl(full) ? full : '';
    }
    const lower = trimmed.toLowerCase();
    if (lower.startsWith('https://')) {
      return NodeSeekSite.isOwnSiteUrl(trimmed) ? trimmed : '';
    }
    if (lower.startsWith('http://')) {
      return '';
    }
    if (trimmed.startsWith('/')) {
      return `${NodeSeekSite.BASE_URL}${trimmed}`;
    }
    const lastSlash = baseUrl.lastIndexOf('/');
    const prefix = lastSlash > 8 ? baseUrl.slice(0, lastSlash + 1) : `${NodeSeekSite.BASE_URL}/`;
    return `${prefix}${trimmed}`;
  }

  private async executeOnce(url: string, opts: HttpCallOptions): Promise<HttpResponseData> {
    const method = opts.method ?? http.RequestMethod.GET;
    const isJson = opts.isJson ?? false;
    const ua = this.session.getUserAgent();
    const cookieHeader = this.session.buildHttpCookieHeader();
    const headers: Record<string, string> = {};

    headers['User-Agent'] = ua;
    headers['Accept-Language'] = 'zh-CN,zh;q=0.9,en;q=0.8';
    headers['Referer'] = opts.referer ?? `${NodeSeekSite.BASE_URL}/`;
    if (method === http.RequestMethod.GET) {
      headers['Cache-Control'] = 'no-cache';
      headers['Pragma'] = 'no-cache';
    }
    if (cookieHeader.length > 0) {
      headers['Cookie'] = cookieHeader;
    }

    if (isJson) {
      headers['Accept'] = 'application/json, text/plain, */*';
      headers['X-Requested-With'] = 'XMLHttpRequest';
      headers['Sec-Fetch-Dest'] = 'empty';
      headers['Sec-Fetch-Mode'] = 'cors';
      headers['Sec-Fetch-Site'] = 'same-origin';
      if (opts.body !== undefined && opts.body.length > 0) {
        headers['Content-Type'] = 'application/json; charset=utf-8';
      }
    } else {
      headers['Accept'] = NodeSeekSite.HTML_ACCEPT;
      headers['Sec-Fetch-Dest'] = 'document';
      headers['Sec-Fetch-Mode'] = 'navigate';
      headers['Sec-Fetch-Site'] = 'same-origin';
      headers['Upgrade-Insecure-Requests'] = '1';
    }

    if (opts.includeOrigin) {
      headers['Origin'] = NodeSeekSite.BASE_URL;
    }

    if (opts.extraHeaders) {
      opts.extraHeaders.forEach((val: string, key: string) => {
        headers[key] = val;
      });
    }

    const methodStr = method === http.RequestMethod.POST
      ? 'POST'
      : method === http.RequestMethod.DELETE
        ? 'DELETE'
        : 'GET';

    if (opts.dynamicSign) {
      const bodyStr = opts.body ?? '';
      const sign = await this.computeDynamicSign(methodStr, url, ua, bodyStr);
      if (sign.length > 0) {
        headers['x-dynamic-sign'] = sign;
      }
    }

    // Ensure saved DoH config & live VPN/proxy state are loaded before choosing transport route.
    const doh = DohService.getInstance();
    await doh.ensureInitialized();
    await doh.refreshProxyState();

    // 1. When direct mode + Rust Native ECH is active (no VPN/system proxy), route through rustls ECH.
    if (doh.shouldUseNativeEch()) {
      try {
        const echResp = await this.executeViaNativeEch(
          url,
          methodStr,
          headers,
          opts.body,
          opts.followRedirects !== false
        );
        // If ECH got an unexpected unfollowed 302 while ArkWeb is ready, allow ArkWeb fallback.
        const unexpectedRedirect =
          opts.followRedirects !== false &&
          echResp.statusCode >= 300 &&
          echResp.statusCode < 400;
        if (!unexpectedRedirect) {
          return echResp;
        }
      } catch (echErr) {
        // Re-check if VPN was just enabled mid-request; if not and ArkWeb is not ready, propagate ECH error.
        await doh.refreshProxyState(true);
        if (!doh.isProxyOrVpnActive() && !WebFetchBridge.getInstance().isReady()) {
          throw echErr as Error;
        }
      }
    }

    // 2. Prefer ArkWeb's Chromium network stack (automatically follows HarmonyOS VPN & system HTTP proxy).
    const bridgeRes = await WebFetchBridge.getInstance().execute(
      url,
      methodStr,
      headers,
      opts.body,
      opts.timeoutMs ?? 25000,
      !this.session.isSignedIn()
    );
    if (bridgeRes !== null && bridgeRes.transportError.length === 0 && bridgeRes.statusCode > 0) {
      this.session.flushCookies();
      return {
        statusCode: bridgeRes.statusCode,
        body: bridgeRes.body,
        headers: bridgeRes.headers,
        location: bridgeRes.location
      };
    }

    // 3. Fallback to @ohos.net.http (respecting system VPN/proxy when active; only applying DoH when direct).
    return await new Promise<HttpResponseData>((resolve, reject) => {
      const req = http.createHttp();
      const useCustomDoh = !doh.isProxyOrVpnActive();
      const dohUrl = useCustomDoh ? doh.getActiveDohUrl() : '';
      const bootstrapIps = useCustomDoh ? doh.getActiveBootstrapIps() : [];
      const requestOpts: http.HttpRequestOptions = {
        method: method,
        header: headers,
        connectTimeout: opts.timeoutMs ?? 20000,
        readTimeout: opts.timeoutMs ?? 25000,
        usingCache: false,
        expectDataType: http.HttpDataType.STRING
      };
      if (dohUrl.length > 0) {
        requestOpts.dnsOverHttps = dohUrl;
      }
      if (bootstrapIps.length > 0) {
        requestOpts.dnsServers = bootstrapIps.slice(0, 3);
      }
      if (opts.body !== undefined && opts.body.length > 0) {
        requestOpts.extraData = opts.body;
      }

      req.request(url, requestOpts, (err: BusinessError, data: http.HttpResponse) => {
        req.destroy();
        if (err) {
          reject(new SiteException('network', `${err.message || ''} (${err.code})`));
          return;
        }
        const headerMap = new Map<string, string>();
        let location = '';
        if (data.header) {
          try {
            const rec = data.header as Record<string, Object>;
            const keys = Object.keys(rec);
            for (let i = 0; i < keys.length; i++) {
              const k = keys[i];
              const v = rec[k];
              const lower = k.toLowerCase();
              if (lower === 'set-cookie') {
                if (Array.isArray(v)) {
                  const arr: string[] = [];
                  for (let j = 0; j < v.length; j++) {
                    arr.push(String(v[j]));
                  }
                  this.session.ingestSetCookieHeaders(url, arr);
                } else if (v !== undefined && v !== null) {
                  this.session.ingestSetCookieHeaders(url, String(v));
                }
              }
              if (v !== undefined && v !== null) {
                const strVal = String(v);
                headerMap.set(lower, strVal);
                if (lower === 'location') {
                  location = strVal;
                }
              }
            }
          } catch (_e) {
            // ignore header parse edge cases
          }
        }
        const bodyText = typeof data.result === 'string'
          ? data.result
          : (data.result ? JSON.stringify(data.result) : '');
        resolve({
          statusCode: data.responseCode,
          body: bodyText,
          headers: headerMap,
          location: location
        });
      });
    });
  }

  private async computeDynamicSign(
    method: string,
    url: string,
    userAgent: string,
    body: string
  ): Promise<string> {
    try {
      const payload = `${method}\n\n${url}\n\n${userAgent}\n\n${body}`;
      const encoder = new util.TextEncoder();
      const bytes = encoder.encodeInto(payload);
      const md = cryptoFramework.createMd('SHA1');
      await md.update({ data: bytes });
      const digest = await md.digest();
      const raw = digest.data;
      let hex = '';
      for (let i = 0; i < raw.length; i++) {
        hex += raw[i].toString(16).padStart(2, '0');
      }
      return hex;
    } catch (_e) {
      return '';
    }
  }

  private isCloudflareChallenge(body: string, headers: Map<string, string>): boolean {
    const mitigated = (headers.get('cf-mitigated') ?? '').toLowerCase();
    if (mitigated.indexOf('challenge') >= 0) {
      return true;
    }
    const hasUsable = this.containsAny(body, NodeSeekSite.USABLE_PAGE_MARKERS);
    if (hasUsable) {
      return false;
    }
    if (
      body.indexOf('/cdn-cgi/challenge-platform/') >= 0 ||
      body.indexOf('_cf_chl_opt') >= 0 ||
      body.indexOf('Just a moment...') >= 0 ||
      body.indexOf('Attention Required! | Cloudflare') >= 0 ||
      body.indexOf('Sorry, you have been blocked') >= 0 ||
      body.indexOf('Checking your browser') >= 0
    ) {
      return true;
    }
    return false;
  }

  private detectHtmlFailure(
    html: string,
    statusCode: number,
    headers: Map<string, string>,
    url: string,
    isSearchRoute: boolean
  ): SiteException | null {
    if (this.isCloudflareChallenge(html, headers)) {
      return new SiteException('cloudflare', '', statusCode, 0, url);
    }
    if (statusCode === 429) {
      return new SiteException('rate_limited', '', statusCode);
    }
    if (statusCode === 401) {
      return new SiteException('login_required', '', statusCode);
    }
    if (statusCode >= 200 && statusCode <= 299 && this.containsAny(html, NodeSeekSite.CONTENT_MARKERS)) {
      return null;
    }

    const levelMatch = /查看本帖需要\s*Lv\s*(\d+)/.exec(html);
    if (levelMatch) {
      const lv = levelMatch[1] ? parseInt(levelMatch[1], 10) : 0;
      return new SiteException('level_required', '', statusCode, isNaN(lv) ? 0 : lv);
    }
    if (html.indexOf('升级您的用户等级') >= 0) {
      return new SiteException('level_required', '', statusCode, 0);
    }
    if (this.containsAny(html, NodeSeekSite.PRIVATE_POST_MARKERS)) {
      return new SiteException('private_post', '', statusCode);
    }
    if (this.containsAny(html, NodeSeekSite.LOGIN_REQUIRED_MARKERS)) {
      return new SiteException('login_required', '', statusCode);
    }
    if (
      isSearchRoute &&
      (statusCode === 200 || statusCode === 404) &&
      this.containsAny(html, NodeSeekSite.SEARCH_TOO_SHORT_MARKERS)
    ) {
      return new SiteException('query_too_short', '', statusCode);
    }
    if (this.containsAny(html, NodeSeekSite.RATE_LIMIT_MARKERS)) {
      return new SiteException('rate_limited', '', statusCode);
    }
    if (statusCode < 200 || statusCode > 299) {
      return new SiteException('http', '', statusCode);
    }
    if (this.containsAny(html, NodeSeekSite.USABLE_PAGE_MARKERS)) {
      return null;
    }
    return new SiteException('unparsable', '', statusCode);
  }

  private checkApiAnswer(
    path: string,
    url: string,
    resp: HttpResponseData,
    allowErrorBody: boolean
  ): void {
    if (this.isCloudflareChallenge(resp.body, resp.headers)) {
      throw new SiteException('cloudflare', '', resp.statusCode, 0, url);
    }
    if (resp.statusCode === 429 || this.containsAny(resp.body, NodeSeekSite.RATE_LIMIT_MARKERS)) {
      throw new SiteException('rate_limited', '', resp.statusCode);
    }
    if (resp.statusCode === 401) {
      throw new SiteException('login_required', '', resp.statusCode);
    }
    if (
      resp.statusCode === 500 &&
      this.isSessionScopedPath(path) &&
      resp.body.indexOf('USER NOT FOUND') >= 0
    ) {
      throw new SiteException('login_required', '', resp.statusCode);
    }
    if (!allowErrorBody && (resp.statusCode < 200 || resp.statusCode > 299)) {
      if (resp.statusCode === 403 && !this.isVotePath(path)) {
        throw new SiteException('login_required', '', resp.statusCode);
      }
      const msg = this.extractJsonMessage(resp.body);
      throw new SiteException('http', msg, resp.statusCode);
    }
  }

  private isSessionScopedPath(path: string): boolean {
    return (
      path.startsWith('/api/notification') ||
      path.startsWith('/api/statistics') ||
      path.startsWith('/api/admin') ||
      path.startsWith('/api/account/find')
    );
  }

  private isVotePath(path: string): boolean {
    return path.startsWith('/api/vote');
  }

  private extractJsonMessage(body: string): string {
    try {
      const obj = JSON.parse(body) as Record<string, Object>;
      if (typeof obj['message'] === 'string') {
        return String(obj['message']);
      }
      if (typeof obj['error'] === 'string') {
        return String(obj['error']);
      }
    } catch (_e) {
      // ignore
    }
    return '';
  }

  private containsAny(haystack: string, needles: string[]): boolean {
    for (let i = 0; i < needles.length; i++) {
      if (haystack.indexOf(needles[i]) >= 0) {
        return true;
      }
    }
    return false;
  }
}
