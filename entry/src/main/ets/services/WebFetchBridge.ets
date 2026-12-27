import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { NodeSeekSite } from '../model/SiteConfig';

export interface BridgeHttpResult {
  statusCode: number;
  body: string;
  headers: Map<string, string>;
  location: string;
  transportError: string;
}

export interface BridgeBinaryResult {
  statusCode: number;
  bytes: Uint8Array;
  contentType: string;
  transportError: string;
}

interface PendingFetch {
  resolve: (result: BridgeHttpResult) => void;
  timerId: number;
  requestedUrl: string;
}

/**
 * JS proxy object exposed into the hidden same-origin ArkWeb as `window.__nsFetchBridge`.
 */
export class FetchBridgeProxy {
  private readonly owner: WebFetchBridge;

  constructor(owner: WebFetchBridge) {
    this.owner = owner;
  }

  onFetchResult(reqId: string, payloadJson: string): void {
    this.owner.handleJsCallback(reqId, payloadJson);
  }
}

/**
 * Executes NodeSeek same-origin HTTP requests through HarmonyOS ArkWeb's real Chromium
 * network stack (`fetch(..., { credentials: 'include' })`).
 *
 * Why this exists:
 * `@ohos.net.http` uses a non-browser TLS/HTTP stack that Cloudflare frequently challenges
 * while real ArkWeb passes silently without issuing `cf_clearance`. Routing forum traffic
 * through a hidden 1x1 ArkWeb anchored on `https://www.nodeseek.com/robots.txt` ensures
 * real Chromium TLS JA4 + HTTP/2 + Sec-CH-UA + shared `WebCookieManager` cookies.
 */
export class WebFetchBridge {
  private static instance: WebFetchBridge;
  private controller: webview.WebviewController | null = null;
  private ready: boolean = false;
  private failed: boolean = false;
  private failedAtMs: number = 0;
  private seq: number = 0;
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly pending: Map<string, PendingFetch> = new Map<string, PendingFetch>();
  private readyWaiters: Array<(ok: boolean) => void> = [];
  readonly proxy: FetchBridgeProxy;

  private constructor() {
    this.proxy = new FetchBridgeProxy(this);
  }

  static getInstance(): WebFetchBridge {
    if (!WebFetchBridge.instance) {
      WebFetchBridge.instance = new WebFetchBridge();
    }
    return WebFetchBridge.instance;
  }

  static originBootstrapUrl(): string {
    return `${NodeSeekSite.BASE_URL}/robots.txt`;
  }

  attachController(controller: webview.WebviewController): void {
    this.controller = controller;
  }

  markOriginReady(loadedUrl: string): void {
    if (!NodeSeekSite.isOwnSiteUrl(loadedUrl)) {
      return;
    }
    this.ready = true;
    this.failed = false;
    AppStorage.setOrCreate('webBridgeReady', true);
    const waiters = this.readyWaiters;
    this.readyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](true);
    }
  }

  markBootstrapFailed(): void {
    if (this.ready) {
      return;
    }
    this.failed = true;
    this.failedAtMs = Date.now();
    AppStorage.setOrCreate('webBridgeReady', false);
    const waiters = this.readyWaiters;
    this.readyWaiters = [];
    for (let i = 0; i < waiters.length; i++) {
      waiters[i](false);
    }
  }

  isReady(): boolean {
    return this.ready && this.controller !== null;
  }

  reloadOrigin(): void {
    if (!this.controller) {
      return;
    }
    this.ready = false;
    this.failed = false;
    try {
      this.controller.loadUrl(WebFetchBridge.originBootstrapUrl());
    } catch (_e) {
      // ignore
    }
  }

  private waitUntilReady(timeoutMs: number): Promise<boolean> {
    if (this.ready && this.controller) {
      return Promise.resolve(true);
    }
    if (this.failed) {
      // Allow retrying origin bootstrap after network/VPN switch (at most once every 3s)
      if (this.controller && Date.now() - this.failedAtMs > 3000) {
        this.reloadOrigin();
      } else {
        return Promise.resolve(false);
      }
    }
    return new Promise<boolean>((resolve) => {
      let settled = false;
      const done = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        resolve(ok);
      };
      const timer = setTimeout(() => {
        done(this.ready && this.controller !== null);
      }, timeoutMs);
      this.readyWaiters.push((ok: boolean) => {
        clearTimeout(timer);
        done(ok);
      });
    });
  }

  /**
   * Executes a same-origin fetch inside ArkWeb. Returns `null` if the bridge is unavailable
   * so callers can fall back to `@ohos.net.http`.
   */
  async execute(
    url: string,
    method: string,
    headers: Record<string, string>,
    body: string | undefined,
    timeoutMs: number,
    clearSortByCookie: boolean
  ): Promise<BridgeHttpResult | null> {
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      return null;
    }
    const isOk = await this.waitUntilReady(6000);
    if (!isOk || !this.controller) {
      return null;
    }

    const reqId = `r_${Date.now()}_${++this.seq}`;
    const safeHeaders: Record<string, string> = {};
    const keys = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const lower = k.toLowerCase();
      // Skip forbidden Fetch API headers; Chromium sets real browser UA/Cookie/Sec-Fetch/Origin/Referer
      if (
        lower === 'user-agent' ||
        lower === 'cookie' ||
        lower === 'origin' ||
        lower === 'referer' ||
        lower === 'upgrade-insecure-requests' ||
        lower.startsWith('sec-')
      ) {
        continue;
      }
      safeHeaders[k] = headers[k];
    }

    const reqSpec = JSON.stringify({
      id: reqId,
      url: url,
      method: method,
      headers: safeHeaders,
      body: body !== undefined && body.length > 0 ? body : null,
      clearSortBy: clearSortByCookie
    });

    const js = `
      (async function() {
        const spec = ${reqSpec};
        try {
          if (spec.clearSortBy) {
            document.cookie = 'sortBy=; Max-Age=0; path=/';
          }
          const init = {
            method: spec.method,
            headers: spec.headers,
            credentials: 'include',
            redirect: 'follow',
            cache: 'no-store'
          };
          if (spec.body !== null && spec.method !== 'GET' && spec.method !== 'HEAD') {
            init.body = spec.body;
          }
          const resp = await fetch(spec.url, init);
          const text = await resp.text();
          const hdrs = {};
          resp.headers.forEach((v, k) => { hdrs[k.toLowerCase()] = v; });
          if (spec.clearSortBy) {
            document.cookie = 'sortBy=; Max-Age=0; path=/';
          }
          window.__nsFetchBridge.onFetchResult(spec.id, JSON.stringify({
            status: resp.status,
            url: resp.url || spec.url,
            headers: hdrs,
            body: text,
            error: ''
          }));
        } catch (err) {
          window.__nsFetchBridge.onFetchResult(spec.id, JSON.stringify({
            status: 0,
            url: spec.url,
            headers: {},
            body: '',
            error: String(err && err.message ? err.message : err)
          }));
        }
      })();
    `;

    return await new Promise<BridgeHttpResult>((resolve) => {
      const timerId = setTimeout(() => {
        if (this.pending.has(reqId)) {
          this.pending.delete(reqId);
          resolve({
            statusCode: 0,
            body: '',
            headers: new Map<string, string>(),
            location: '',
            transportError: 'ArkWeb fetch timeout'
          });
        }
      }, timeoutMs);

      this.pending.set(reqId, {
        resolve: resolve,
        timerId: timerId,
        requestedUrl: url
      });

      try {
        this.controller!.runJavaScript(js).catch((err: Error) => {
          if (this.pending.has(reqId)) {
            clearTimeout(timerId);
            this.pending.delete(reqId);
            resolve({
              statusCode: 0,
              body: '',
              headers: new Map<string, string>(),
              location: '',
              transportError: err.message || 'runJavaScript failed'
            });
          }
        });
      } catch (e) {
        if (this.pending.has(reqId)) {
          clearTimeout(timerId);
          this.pending.delete(reqId);
          resolve({
            statusCode: 0,
            body: '',
            headers: new Map<string, string>(),
            location: '',
            transportError: String(e)
          });
        }
      }
    });
  }

  handleJsCallback(reqId: string, payloadJson: string): void {
    const entry = this.pending.get(reqId);
    if (!entry) {
      return;
    }
    clearTimeout(entry.timerId);
    this.pending.delete(reqId);

    try {
      const parsed = JSON.parse(payloadJson) as Record<string, Object>;
      const errStr = String(parsed['error'] ?? '');
      const status = Number(parsed['status'] ?? 0);
      const finalUrl = String(parsed['url'] ?? '');
      const bodyText = String(parsed['body'] ?? '');
      const headerMap = new Map<string, string>();
      const rawHeaders = parsed['headers'] as Record<string, Object> | undefined;
      if (rawHeaders && typeof rawHeaders === 'object') {
        const keys = Object.keys(rawHeaders);
        for (let i = 0; i < keys.length; i++) {
          const k = keys[i];
          const v = rawHeaders[k];
          if (v !== undefined && v !== null) {
            headerMap.set(k.toLowerCase(), String(v));
          }
        }
      }
      const location = finalUrl.length > 0 && finalUrl !== entry.requestedUrl ? finalUrl : '';
      entry.resolve({
        statusCode: isNaN(status) ? 0 : status,
        body: bodyText,
        headers: headerMap,
        location: location,
        transportError: errStr
      });
    } catch (e) {
      entry.resolve({
        statusCode: 0,
        body: '',
        headers: new Map<string, string>(),
        location: '',
        transportError: `Bridge parse error: ${String(e)}`
      });
    }
  }

  /**
   * Fetches a same-origin binary resource (avatar/sticker/attachment) through ArkWeb's Chromium
   * network stack (`credentials: 'include'`) and returns decoded raw bytes + content-type.
   */
  async fetchBinary(url: string, timeoutMs: number = 15000): Promise<BridgeBinaryResult | null> {
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      return null;
    }
    const isOk = await this.waitUntilReady(4500);
    if (!isOk || !this.controller) {
      return null;
    }

    const reqId = `b_${Date.now()}_${++this.seq}`;
    const reqSpec = JSON.stringify({
      id: reqId,
      url: url
    });

    const js = `
      (async function() {
        const spec = ${reqSpec};
        try {
          const resp = await fetch(spec.url, {
            method: 'GET',
            credentials: 'include',
            redirect: 'follow',
            cache: 'force-cache'
          });
          const ct = resp.headers.get('content-type') || '';
          let b64 = '';
          if (resp.status >= 200 && resp.status < 300) {
            const buf = await resp.arrayBuffer();
            const bytes = new Uint8Array(buf);
            if (bytes.length > 0 && bytes.length <= 6 * 1024 * 1024) {
              const chunks = [];
              const step = 8192;
              for (let i = 0; i < bytes.length; i += step) {
                const slice = bytes.subarray(i, Math.min(i + step, bytes.length));
                chunks.push(String.fromCharCode.apply(null, slice));
              }
              b64 = btoa(chunks.join(''));
            }
          }
          window.__nsFetchBridge.onFetchResult(spec.id, JSON.stringify({
            status: resp.status,
            url: resp.url || spec.url,
            headers: { 'content-type': ct },
            body: b64,
            error: ''
          }));
        } catch (err) {
          window.__nsFetchBridge.onFetchResult(spec.id, JSON.stringify({
            status: 0,
            url: spec.url,
            headers: {},
            body: '',
            error: String(err && err.message ? err.message : err)
          }));
        }
      })();
    `;

    const res = await new Promise<BridgeHttpResult>((resolve) => {
      const timerId = setTimeout(() => {
        if (this.pending.has(reqId)) {
          this.pending.delete(reqId);
          resolve({
            statusCode: 0,
            body: '',
            headers: new Map<string, string>(),
            location: '',
            transportError: 'ArkWeb binary fetch timeout'
          });
        }
      }, timeoutMs);

      this.pending.set(reqId, {
        resolve: resolve,
        timerId: timerId,
        requestedUrl: url
      });

      try {
        this.controller!.runJavaScript(js).catch((err: Error) => {
          if (this.pending.has(reqId)) {
            clearTimeout(timerId);
            this.pending.delete(reqId);
            resolve({
              statusCode: 0,
              body: '',
              headers: new Map<string, string>(),
              location: '',
              transportError: err.message || 'runJavaScript failed'
            });
          }
        });
      } catch (e) {
        if (this.pending.has(reqId)) {
          clearTimeout(timerId);
          this.pending.delete(reqId);
          resolve({
            statusCode: 0,
            body: '',
            headers: new Map<string, string>(),
            location: '',
            transportError: String(e)
          });
        }
      }
    });

    let bytes = new Uint8Array(0);
    if (res.body.length > 0) {
      try {
        bytes = this.base64.decodeSync(res.body);
      } catch (_e) {
        bytes = new Uint8Array(0);
      }
    }
    return {
      statusCode: res.statusCode,
      bytes: bytes,
      contentType: res.headers.get('content-type') ?? '',
      transportError: res.transportError
    };
  }
}
