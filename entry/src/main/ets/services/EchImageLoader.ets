import http from '@ohos.net.http';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { NodeSeekSite } from '../model/SiteConfig';
import { DohService } from './DohService';
import { NativeEchService } from './NativeEchService';
import { SessionService } from './SessionService';
import { WebFetchBridge } from './WebFetchBridge';

export type ImageFormat = 'png' | 'jpg' | 'webp' | 'gif' | 'svg' | 'bmp' | 'heic' | 'unknown';

export interface ResolvedAvatar {
  pixelMap: image.PixelMap | null;
  uri: string;
  format: ImageFormat;
}

export interface AvatarDiagResult {
  url: string;
  ok: boolean;
  route: string;
  statusCode: number;
  contentType: string;
  format: ImageFormat;
  bytes: number;
  pixelMapOk: boolean;
  pixelSize: string;
  uriReady: boolean;
  latencyMs: number;
  error: string;
}

interface DownloadOutcome {
  bytes: Uint8Array | null;
  contentType: string;
  statusCode: number;
  route: string;
  error: string;
}

interface FailEntry {
  at: number;
  ttlMs: number;
}

interface DiskCacheHit {
  path: string;
  format: ImageFormat;
}

const KNOWN_EXTS: ImageFormat[] = ['png', 'svg', 'jpg', 'webp', 'gif', 'bmp', 'heic'];

/**
 * Multi-transport cached image & avatar loader for HarmonyOS NEXT:
 *
 * Key NodeSeek quirks handled here:
 * 1. Proxy-free direct mode uses Rust ECH (`NativeEchService`), while ArkUI's built-in `Image(https://...)`
 *    uses the system HTTP stack and fails silently without ECH or Cloudflare cookies.
 * 2. Default NodeSeek avatars at `/avatar/<uid>.png` are actually generated **SVG** (`image/svg+xml`)
 *    with leading whitespace and `<title>` tags — NOT PNGs! Saving them as `.png` or rejecting `'<'`
 *    causes 70%+ of forum avatars to fail.
 * 3. Cloudflare returns HTTP 403 on `/avatar/<uid>.png` if browser headers (`Accept-Language`,
 *    `Sec-Fetch-*`) are missing or when `@ohos.net.http` is challenged under VPN/proxy. We use a
 *    3-tier chain: Rust ECH (with redirect following) -> ArkWeb `WebFetchBridge.fetchBinary()` ->
 *    `@ohos.net.http`.
 * 4. Decodes bytes directly into `image.PixelMap` via `@kit.ImageKit` (supports PNG, JPEG, WebP,
 *    GIF, and SVG 1.1) with local `file://<bundleName>/...<trueExt>` fallback so ArkUI `Image`
 *    never fails due to sandbox URI or extension mismatch.
 */
export class EchImageLoader {
  private static instance: EchImageLoader;
  private readonly uriCache: Map<string, string> = new Map<string, string>();
  private readonly avatarCache: Map<string, ResolvedAvatar> = new Map<string, ResolvedAvatar>();
  private readonly failedCache: Map<string, FailEntry> = new Map<string, FailEntry>();
  private readonly inFlightUri: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private readonly inFlightAvatar: Map<string, Promise<ResolvedAvatar>> =
    new Map<string, Promise<ResolvedAvatar>>();
  private readonly decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private readonly encoder: util.TextEncoder = new util.TextEncoder();
  private cacheDirReady: boolean = false;
  private activeDownloads: number = 0;
  private readonly waitQueue: Array<() => void> = [];
  private lastSessionGen: number = -1;
  private lastVpnState: boolean = false;

  private static readonly MAX_CONCURRENT: number = 6;
  private static readonly MAX_PIXELMAP_CACHE: number = 140;
  private static readonly TRANSIENT_FAIL_TTL_MS: number = 15 * 1000;
  private static readonly NOT_FOUND_TTL_MS: number = 3 * 60 * 1000;

  private constructor() {}

  static getInstance(): EchImageLoader {
    if (!EchImageLoader.instance) {
      EchImageLoader.instance = new EchImageLoader();
    }
    return EchImageLoader.instance;
  }

  clearFailures(): void {
    this.failedCache.clear();
  }

  private syncEnvironmentInvalidation(): void {
    const gen = SessionService.getInstance().getGeneration();
    const vpn = DohService.getInstance().isProxyOrVpnActive();
    if (this.lastSessionGen !== gen || this.lastVpnState !== vpn) {
      this.lastSessionGen = gen;
      this.lastVpnState = vpn;
      this.failedCache.clear();
    }
  }

  peekCachedUri(url: string): string {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return '';
    }
    return this.uriCache.get(trimmed) ?? '';
  }

  peekCachedAvatar(url: string): ResolvedAvatar | null {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const hit = this.avatarCache.get(trimmed);
    if (hit) {
      return hit;
    }
    return null;
  }

  /**
   * Resolves an avatar URL into a decoded `PixelMap` + local `file://` URI fallback.
   */
  async resolveAvatar(url: string): Promise<ResolvedAvatar> {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return { pixelMap: null, uri: '', format: 'unknown' };
    }
    if (!NodeSeekSite.isOwnSiteUrl(trimmed)) {
      return { pixelMap: null, uri: trimmed, format: 'unknown' };
    }

    this.syncEnvironmentInvalidation();

    const memHit = this.avatarCache.get(trimmed);
    if (memHit) {
      return memHit;
    }

    if (this.isFailedRecently(trimmed)) {
      return { pixelMap: null, uri: '', format: 'unknown' };
    }

    const existing = this.inFlightAvatar.get(trimmed);
    if (existing) {
      return await existing;
    }

    const task = this.loadAvatarInternal(trimmed).finally(() => {
      this.inFlightAvatar.delete(trimmed);
    });
    this.inFlightAvatar.set(trimmed, task);
    return await task;
  }

  /**
   * Resolves a NodeSeek image URL (post attachments, stickers, viewer) to a local `file://` URI
   * with the true detected file extension.
   */
  async resolveImageUri(url: string): Promise<string> {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (!NodeSeekSite.isOwnSiteUrl(trimmed)) {
      return trimmed;
    }

    this.syncEnvironmentInvalidation();

    const memHit = this.uriCache.get(trimmed);
    if (memHit && memHit.length > 0) {
      return memHit;
    }

    if (this.isFailedRecently(trimmed)) {
      return '';
    }

    const diskHit = this.findCachedDiskFile(trimmed);
    if (diskHit !== null) {
      const uri = fileUri.getUriFromPath(diskHit.path);
      this.uriCache.set(trimmed, uri);
      return uri;
    }

    const existing = this.inFlightUri.get(trimmed);
    if (existing) {
      return await existing;
    }

    const task = this.fetchAndCacheUri(trimmed).finally(() => {
      this.inFlightUri.delete(trimmed);
    });
    this.inFlightUri.set(trimmed, task);
    return await task;
  }

  /**
   * Live end-to-end diagnostic check for a single avatar URL (bypasses memory/disk cache).
   */
  async diagnoseAvatar(url: string): Promise<AvatarDiagResult> {
    const start = Date.now();
    const dl = await this.downloadBytesWithFallback(url);
    const elapsed = Date.now() - start;
    if (!dl.bytes || dl.bytes.byteLength < 12) {
      return {
        url: url,
        ok: false,
        route: dl.route,
        statusCode: dl.statusCode,
        contentType: dl.contentType,
        format: 'unknown',
        bytes: dl.bytes ? dl.bytes.byteLength : 0,
        pixelMapOk: false,
        pixelSize: '-',
        uriReady: false,
        latencyMs: elapsed,
        error: dl.error || `HTTP ${dl.statusCode}`
      };
    }

    const fmt = this.detectImageFormat(dl.bytes, dl.contentType);
    if (fmt === 'unknown') {
      return {
        url: url,
        ok: false,
        route: dl.route,
        statusCode: dl.statusCode,
        contentType: dl.contentType,
        format: 'unknown',
        bytes: dl.bytes.byteLength,
        pixelMapOk: false,
        pixelSize: '-',
        uriReady: false,
        latencyMs: elapsed,
        error: '响应不是有效图片 (可能触发校验页)'
      };
    }

    const finalBytes = fmt === 'svg' ? this.normalizeSvgBytes(dl.bytes) : dl.bytes;
    let pixelMapOk = false;
    let pixelSize = '-';
    let decodeErr = '';
    try {
      const pm = await this.decodeToPixelMap(finalBytes, fmt, true);
      if (pm !== null) {
        pixelMapOk = true;
        try {
          const info = await pm.getImageInfo();
          pixelSize = `${info.size.width}x${info.size.height}`;
        } catch (_e) {
          pixelSize = 'OK';
        }
        try {
          await pm.release();
        } catch (_e) {
          // ignore
        }
      }
    } catch (e) {
      decodeErr = String(e);
    }

    const uri = this.writeCacheFile(url, finalBytes, fmt);
    const ok = pixelMapOk || uri.length > 0;
    return {
      url: url,
      ok: ok,
      route: dl.route,
      statusCode: dl.statusCode,
      contentType: dl.contentType || fmt,
      format: fmt,
      bytes: finalBytes.byteLength,
      pixelMapOk: pixelMapOk,
      pixelSize: pixelSize,
      uriReady: uri.length > 0,
      latencyMs: Date.now() - start,
      error: ok ? '' : (decodeErr || '解码与落盘均失败')
    };
  }

  private isFailedRecently(url: string): boolean {
    const entry = this.failedCache.get(url);
    if (!entry) {
      return false;
    }
    if (Date.now() - entry.at < entry.ttlMs) {
      return true;
    }
    this.failedCache.delete(url);
    return false;
  }

  private markFailed(url: string, statusCode: number): void {
    const ttl = statusCode === 404 ? EchImageLoader.NOT_FOUND_TTL_MS : EchImageLoader.TRANSIENT_FAIL_TTL_MS;
    this.failedCache.set(url, { at: Date.now(), ttlMs: ttl });
  }

  private putAvatarCache(url: string, item: ResolvedAvatar): void {
    if (this.avatarCache.size >= EchImageLoader.MAX_PIXELMAP_CACHE) {
      const oldestKey = this.avatarCache.keys().next().value as string | undefined;
      if (oldestKey !== undefined) {
        this.avatarCache.delete(oldestKey);
      }
    }
    this.avatarCache.set(url, item);
  }

  private async loadAvatarInternal(url: string): Promise<ResolvedAvatar> {
    // 1. Check disk cache first (with true extension)
    const diskHit = this.findCachedDiskFile(url);
    if (diskHit !== null) {
      const uri = fileUri.getUriFromPath(diskHit.path);
      this.uriCache.set(url, uri);
      const diskBytes = this.readFileBytes(diskHit.path);
      let pm: image.PixelMap | null = null;
      if (diskBytes !== null && diskBytes.byteLength >= 12) {
        pm = await this.decodeToPixelMap(diskBytes, diskHit.format, true);
      }
      if (pm !== null || uri.length > 0) {
        const resolved: ResolvedAvatar = { pixelMap: pm, uri: uri, format: diskHit.format };
        this.putAvatarCache(url, resolved);
        return resolved;
      }
    }

    // 2. Fetch over network (3-tier: Rust ECH -> ArkWeb -> @ohos.net.http)
    await this.acquireSlot();
    try {
      const dl = await this.downloadBytesWithFallback(url);
      if (!dl.bytes || dl.bytes.byteLength < 12) {
        this.markFailed(url, dl.statusCode);
        return { pixelMap: null, uri: '', format: 'unknown' };
      }

      const fmt = this.detectImageFormat(dl.bytes, dl.contentType);
      if (fmt === 'unknown') {
        this.markFailed(url, dl.statusCode);
        return { pixelMap: null, uri: '', format: 'unknown' };
      }

      const finalBytes = fmt === 'svg' ? this.normalizeSvgBytes(dl.bytes) : dl.bytes;
      const uri = this.writeCacheFile(url, finalBytes, fmt);
      const pm = await this.decodeToPixelMap(finalBytes, fmt, true);

      if (pm === null && uri.length === 0) {
        this.markFailed(url, dl.statusCode);
        return { pixelMap: null, uri: '', format: 'unknown' };
      }

      if (uri.length > 0) {
        this.uriCache.set(url, uri);
      }
      this.failedCache.delete(url);
      const resolved: ResolvedAvatar = { pixelMap: pm, uri: uri, format: fmt };
      this.putAvatarCache(url, resolved);
      return resolved;
    } catch (_e) {
      this.markFailed(url, 0);
      return { pixelMap: null, uri: '', format: 'unknown' };
    } finally {
      this.releaseSlot();
    }
  }

  private async fetchAndCacheUri(url: string): Promise<string> {
    await this.acquireSlot();
    try {
      const dl = await this.downloadBytesWithFallback(url);
      if (!dl.bytes || dl.bytes.byteLength < 12) {
        this.markFailed(url, dl.statusCode);
        return '';
      }
      const fmt = this.detectImageFormat(dl.bytes, dl.contentType);
      if (fmt === 'unknown') {
        this.markFailed(url, dl.statusCode);
        return '';
      }
      const finalBytes = fmt === 'svg' ? this.normalizeSvgBytes(dl.bytes) : dl.bytes;
      const uri = this.writeCacheFile(url, finalBytes, fmt);
      if (uri.length > 0) {
        this.uriCache.set(url, uri);
        this.failedCache.delete(url);
        return uri;
      }
      this.markFailed(url, dl.statusCode);
      return '';
    } catch (_e) {
      this.markFailed(url, 0);
      return '';
    } finally {
      this.releaseSlot();
    }
  }

  private async acquireSlot(): Promise<void> {
    if (this.activeDownloads < EchImageLoader.MAX_CONCURRENT) {
      this.activeDownloads += 1;
      return;
    }
    await new Promise<void>((resolve) => {
      this.waitQueue.push(resolve);
    });
    this.activeDownloads += 1;
  }

  private releaseSlot(): void {
    this.activeDownloads = Math.max(0, this.activeDownloads - 1);
    const next = this.waitQueue.shift();
    if (next) {
      next();
    }
  }

  private buildImageHeaders(): Record<string, string> {
    const session = SessionService.getInstance();
    const headers: Record<string, string> = {};
    headers['User-Agent'] = session.getUserAgent();
    headers['Accept'] = 'image/webp,image/png,image/jpeg,image/svg+xml,image/gif,*/*;q=0.8';
    headers['Accept-Language'] = 'zh-CN,zh;q=0.9,en;q=0.8';
    headers['Referer'] = `${NodeSeekSite.BASE_URL}/`;
    headers['Sec-Fetch-Dest'] = 'image';
    headers['Sec-Fetch-Mode'] = 'no-cors';
    headers['Sec-Fetch-Site'] = 'same-origin';
    const cookieHeader = session.buildHttpCookieHeader();
    if (cookieHeader.length > 0) {
      headers['Cookie'] = cookieHeader;
    }
    return headers;
  }

  private async downloadBytesWithFallback(url: string): Promise<DownloadOutcome> {
    const doh = DohService.getInstance();
    await doh.ensureInitialized();
    await doh.refreshProxyState();

    // Tier 1: Direct mode + Rust Native ECH (with redirect following)
    if (doh.shouldUseNativeEch()) {
      const echRes = await this.downloadViaNativeEch(url);
      if (echRes.bytes !== null && this.detectImageFormat(echRes.bytes, echRes.contentType) !== 'unknown') {
        return echRes;
      }
      // 404 means the account genuinely has no avatar file; do not waste fallback round-trips
      if (echRes.statusCode === 404) {
        return echRes;
      }
      // Otherwise (403 Cloudflare challenge, connection error, etc.) try ArkWeb Chromium bridge
      const webFallback = await this.downloadViaWebBridge(url);
      if (
        webFallback !== null &&
        webFallback.bytes !== null &&
        this.detectImageFormat(webFallback.bytes, webFallback.contentType) !== 'unknown'
      ) {
        return webFallback;
      }
      return echRes;
    }

    // Tier 2 (VPN / system proxy ON or Native ECH OFF): ArkWeb Chromium stack FIRST
    const webRes = await this.downloadViaWebBridge(url);
    if (webRes !== null) {
      if (webRes.statusCode === 404) {
        return webRes;
      }
      if (webRes.bytes !== null && this.detectImageFormat(webRes.bytes, webRes.contentType) !== 'unknown') {
        return webRes;
      }
    }

    // Tier 3: @ohos.net.http fallback
    return await this.downloadViaOhosHttp(url, doh);
  }

  private async downloadViaNativeEch(initialUrl: string): Promise<DownloadOutcome> {
    const doh = DohService.getInstance();
    const native = NativeEchService.getInstance();
    const session = SessionService.getInstance();
    const settings = doh.buildNativeEchSettings();
    let currentUrl = initialUrl;

    for (let hop = 0; hop < 4; hop++) {
      const headers = this.buildImageHeaders();
      const res = await native.executeBinary(currentUrl, headers, settings, 8 * 1024 * 1024);
      if (res.setCookies.length > 0) {
        session.ingestSetCookieHeaders(currentUrl, res.setCookies);
      }
      if (res.error.length > 0 || res.statusCode <= 0) {
        return {
          bytes: null,
          contentType: res.contentType,
          statusCode: res.statusCode,
          route: 'Rust ECH',
          error: res.error || 'ech_failed'
        };
      }
      const isRedirect =
        res.statusCode === 301 ||
        res.statusCode === 302 ||
        res.statusCode === 303 ||
        res.statusCode === 307 ||
        res.statusCode === 308;
      if (isRedirect && res.location.length > 0 && hop < 3) {
        const nextUrl = this.resolveHttpsRedirect(currentUrl, res.location);
        if (nextUrl.length > 0) {
          currentUrl = nextUrl;
          continue;
        }
      }
      if (res.statusCode >= 200 && res.statusCode < 300 && res.bytes.byteLength > 0) {
        return {
          bytes: res.bytes,
          contentType: res.contentType,
          statusCode: res.statusCode,
          route: 'Rust ECH',
          error: ''
        };
      }
      return {
        bytes: null,
        contentType: res.contentType,
        statusCode: res.statusCode,
        route: 'Rust ECH',
        error: `HTTP ${res.statusCode}`
      };
    }

    return {
      bytes: null,
      contentType: '',
      statusCode: 0,
      route: 'Rust ECH',
      error: 'too_many_redirects'
    };
  }

  private async downloadViaWebBridge(url: string): Promise<DownloadOutcome | null> {
    const bridge = WebFetchBridge.getInstance();
    const res = await bridge.fetchBinary(url, 14000);
    if (res === null) {
      return null;
    }
    if (res.transportError.length > 0 || res.statusCode <= 0) {
      return {
        bytes: null,
        contentType: res.contentType,
        statusCode: res.statusCode,
        route: 'ArkWeb',
        error: res.transportError || 'arkweb_failed'
      };
    }
    if (res.statusCode >= 200 && res.statusCode < 300 && res.bytes.byteLength > 0) {
      return {
        bytes: res.bytes,
        contentType: res.contentType,
        statusCode: res.statusCode,
        route: 'ArkWeb',
        error: ''
      };
    }
    return {
      bytes: null,
      contentType: res.contentType,
      statusCode: res.statusCode,
      route: 'ArkWeb',
      error: `HTTP ${res.statusCode}`
    };
  }

  private async downloadViaOhosHttp(url: string, doh: DohService): Promise<DownloadOutcome> {
    const headers = this.buildImageHeaders();
    return await new Promise<DownloadOutcome>((resolve) => {
      const req = http.createHttp();
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: 12000,
        readTimeout: 15000,
        usingCache: true,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      if (!doh.isProxyOrVpnActive()) {
        const dohUrl = doh.getActiveDohUrl();
        if (dohUrl.length > 0) {
          opts.dnsOverHttps = dohUrl;
        }
      }
      req.request(url, opts, (err: BusinessError, data: http.HttpResponse) => {
        req.destroy();
        if (err) {
          resolve({
            bytes: null,
            contentType: '',
            statusCode: 0,
            route: 'System HTTP',
            error: `${err.message || ''} (${err.code})`
          });
          return;
        }
        let ct = '';
        if (data.header) {
          try {
            const rec = data.header as Record<string, Object>;
            const keys = Object.keys(rec);
            for (let i = 0; i < keys.length; i++) {
              if (keys[i].toLowerCase() === 'content-type') {
                ct = String(rec[keys[i]] ?? '');
                break;
              }
            }
          } catch (_e) {
            // ignore
          }
        }
        if (data.responseCode >= 200 && data.responseCode < 300 && data.result instanceof ArrayBuffer && data.result.byteLength > 0) {
          resolve({
            bytes: new Uint8Array(data.result),
            contentType: ct,
            statusCode: data.responseCode,
            route: 'System HTTP',
            error: ''
          });
          return;
        }
        resolve({
          bytes: null,
          contentType: ct,
          statusCode: data.responseCode,
          route: 'System HTTP',
          error: `HTTP ${data.responseCode}`
        });
      });
    });
  }

  private resolveHttpsRedirect(baseUrl: string, location: string): string {
    const trimmed = location.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.startsWith('//')) {
      return `https:${trimmed}`;
    }
    const lower = trimmed.toLowerCase();
    if (lower.startsWith('https://')) {
      return trimmed;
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

  private detectImageFormat(bytes: Uint8Array, contentType: string): ImageFormat {
    if (bytes.length < 12) {
      return 'unknown';
    }
    // PNG: 89 50 4E 47
    if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) {
      return 'png';
    }
    // JPEG: FF D8 FF
    if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
      return 'jpg';
    }
    // GIF: 47 49 46 38
    if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38) {
      return 'gif';
    }
    // WEBP: RIFF....WEBP
    if (
      bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
      bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
    ) {
      return 'webp';
    }
    // BMP: 42 4D
    if (bytes[0] === 0x42 && bytes[1] === 0x4d) {
      return 'bmp';
    }
    // HEIF / AVIF: ....ftyp
    const ctLower = contentType.toLowerCase();
    if (
      ctLower.indexOf('text/html') < 0 &&
      bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70
    ) {
      return 'heic';
    }

    // SVG detection: skip UTF-8 BOM and leading whitespace (NodeSeek SVGs begin with "\n    <svg...")
    let offset = 0;
    if (bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
      offset = 3;
    }
    while (offset < bytes.length && offset < 256 && bytes[offset] <= 0x20) {
      offset += 1;
    }
    if (offset < bytes.length && bytes[offset] === 0x3c) { // '<'
      const sampleEnd = Math.min(bytes.length, offset + 512);
      let head = '';
      try {
        head = this.decoder.decodeToString(bytes.subarray(offset, sampleEnd)).toLowerCase();
      } catch (_e) {
        return 'unknown';
      }
      // Explicitly reject Cloudflare / Nginx HTML error pages
      if (
        head.startsWith('<!doctype html') ||
        head.startsWith('<html') ||
        head.indexOf('<head') >= 0 ||
        head.indexOf('<body') >= 0
      ) {
        return 'unknown';
      }
      if (
        head.startsWith('<svg') ||
        (head.startsWith('<?xml') && head.indexOf('<svg') >= 0) ||
        (ctLower.indexOf('svg') >= 0 && head.indexOf('<svg') >= 0)
      ) {
        return 'svg';
      }
    }

    return 'unknown';
  }

  /**
   * Cleans NodeSeek's generated cartoon SVG so HarmonyOS ImageKit's SVG 1.1 decoder handles it
   * reliably:
   * - strips leading whitespace before `<svg`
   * - removes `<title>...</title>` tags (not in HarmonyOS ImageKit's SVG tag allowlist)
   * - guarantees explicit `width` & `height` attributes on `<svg>`
   */
  private normalizeSvgBytes(bytes: Uint8Array): Uint8Array {
    try {
      let text = this.decoder.decodeToString(bytes).trim();
      text = text.replace(/<title[\s\S]*?<\/title>/gi, '');
      const svgOpen = /<svg\b[^>]*>/i.exec(text);
      if (svgOpen && svgOpen[0]) {
        const tag = svgOpen[0];
        const hasWidth = /\bwidth\s*=/i.test(tag);
        const hasHeight = /\bheight\s*=/i.test(tag);
        if (!hasWidth || !hasHeight) {
          const inject = `${hasWidth ? '' : ' width="280"'}${hasHeight ? '' : ' height="280"'}`;
          const fixedTag = tag.slice(0, tag.length - 1) + inject + '>';
          text = text.slice(0, svgOpen.index) + fixedTag + text.slice(svgOpen.index + tag.length);
        }
      }
      return this.encoder.encodeInto(text);
    } catch (_e) {
      return bytes;
    }
  }

  private async decodeToPixelMap(
    bytes: Uint8Array,
    format: ImageFormat,
    downsampleForAvatar: boolean
  ): Promise<image.PixelMap | null> {
    let imgSrc: image.ImageSource | null = null;
    try {
      const ab = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      imgSrc = image.createImageSource(ab);
      if (!imgSrc) {
        return null;
      }
      if (downsampleForAvatar && format !== 'svg') {
        try {
          const info = await imgSrc.getImageInfo();
          if (info && info.size && (info.size.width > 256 || info.size.height > 256)) {
            const scale = 160 / Math.max(info.size.width, info.size.height);
            const targetW = Math.max(1, Math.round(info.size.width * scale));
            const targetH = Math.max(1, Math.round(info.size.height * scale));
            const opts: image.DecodingOptions = {
              desiredSize: { width: targetW, height: targetH }
            };
            return await imgSrc.createPixelMap(opts);
          }
        } catch (_e) {
          // fall through to default createPixelMap
        }
      }
      return await imgSrc.createPixelMap();
    } catch (_e) {
      return null;
    } finally {
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_e) {
          // ignore
        }
      }
    }
  }

  private cacheDir(): string {
    return `${NativeEchService.getInstance().getCacheDirectory()}/ech_img_cache_v2`;
  }

  private ensureCacheDir(): void {
    if (this.cacheDirReady) {
      return;
    }
    try {
      const dir = this.cacheDir();
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      this.cacheDirReady = true;
    } catch (_e) {
      try {
        fs.mkdirSync(this.cacheDir());
        this.cacheDirReady = true;
      } catch (_e2) {
        this.cacheDirReady = true;
      }
    }
  }

  private findCachedDiskFile(url: string): DiskCacheHit | null {
    const hash = this.fnv1aHex(url);
    const dir = this.cacheDir();
    for (let i = 0; i < KNOWN_EXTS.length; i++) {
      const ext = KNOWN_EXTS[i];
      const candidate = `${dir}/${hash}.${ext}`;
      try {
        if (fs.accessSync(candidate)) {
          const stat = fs.statSync(candidate);
          if (stat.size > 12) {
            return { path: candidate, format: ext };
          }
        }
      } catch (_e) {
        // continue
      }
    }
    return null;
  }

  private readFileBytes(path: string): Uint8Array | null {
    try {
      const stat = fs.statSync(path);
      if (stat.size <= 0 || stat.size > 10 * 1024 * 1024) {
        return null;
      }
      const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      try {
        const buf = new ArrayBuffer(stat.size);
        const readLen = fs.readSync(file.fd, buf);
        if (readLen <= 0) {
          return null;
        }
        return new Uint8Array(buf, 0, readLen);
      } finally {
        fs.closeSync(file);
      }
    } catch (_e) {
      return null;
    }
  }

  private writeCacheFile(url: string, bytes: Uint8Array, format: ImageFormat): string {
    try {
      this.ensureCacheDir();
      const hash = this.fnv1aHex(url);
      const ext = format === 'unknown' ? 'img' : format;
      const diskPath = `${this.cacheDir()}/${hash}.${ext}`;
      const tmpPath = `${diskPath}.tmp`;
      const file = fs.openSync(tmpPath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      try {
        fs.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
      } finally {
        fs.closeSync(file);
      }
      fs.renameSync(tmpPath, diskPath);
      return fileUri.getUriFromPath(diskPath);
    } catch (_e) {
      return '';
    }
  }

  private fnv1aHex(input: string): string {
    let h1 = 0x811c9dc5;
    let h2 = 0x01000193;
    for (let i = 0; i < input.length; i++) {
      const c = input.charCodeAt(i);
      h1 ^= c;
      h1 = Math.imul(h1, 0x01000193) >>> 0;
      h2 ^= (c + i);
      h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
    }
    return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`;
  }
}
