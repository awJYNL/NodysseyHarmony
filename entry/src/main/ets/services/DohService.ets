import dataPreferences from '@ohos.data.preferences';
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { connection } from '@kit.NetworkKit';
import { NodeSeekSite } from '../model/SiteConfig';
import { WebFetchBridge } from './WebFetchBridge';
import {
  NativeEchService,
  NativeEchSettings,
  NativeLookupFacts,
  NativeResolverSpec
} from './NativeEchService';

export interface DohPreset {
  id: string;
  name: string;
  subtitle: string;
  url: string;
  bootstrap: string[];
  supportsSmartRoute: boolean;
}

export interface DohConfig {
  enabled: boolean;
  providerId: string;
  customUrl: string;
  customBootstrap: string;
  strictMode: boolean; // ArkWeb: true = SECURE_ONLY, false = AUTO
  useNativeEch: boolean; // true = Rust rustls + AWS-LC ECH + SmartRoute
  smartRoute: boolean; // true = race US-West & Japan Weishiair DoH and cache winning ECH IP
  includeIPv6: boolean;
}

export interface TraceCheckResult {
  ok: boolean;
  latencyMs: number;
  statusCode: number;
  sni: string;
  tls: string;
  httpVersion: string;
  colo: string;
  ip: string;
  edgeIp: string;
  echStatus: string;
  routeLabel: string;
  error: string;
}

export interface DohLookupResult {
  ok: boolean;
  latencyMs: number;
  resolvedIps: string[];
  hasHttpsRecord: boolean;
  hasEchConfig: boolean;
  echBytes: number;
  ttl: number;
  error: string;
}

export interface NetworkDiagReport {
  timestamp: string;
  dohEnabled: boolean;
  dohUrl: string;
  nativeEchActive: boolean;
  smartRouteActive: boolean;
  dohLookup: DohLookupResult;
  rustEchTrace: TraceCheckResult;
  arkWebTrace: TraceCheckResult;
}

export const WEISHIAIR_US_URL: string = 'https://resolver.weishiair.de/dns-query';
export const WEISHIAIR_JP_URL: string = 'https://resolver-jp.weishiair.de/dns-query';

export const DOH_PRESETS: DohPreset[] = [
  {
    id: 'weishiair',
    name: 'Weishiair DoH（ECH · 美西）',
    subtitle: '推荐 · NodeSeek 优选 CF 地址 + ECH，支持美西/日本自动竞速',
    url: WEISHIAIR_US_URL,
    bootstrap: [],
    supportsSmartRoute: true
  },
  {
    id: 'weishiair_jp',
    name: 'Weishiair DoH（ECH · 日本）',
    subtitle: '日本优选节点 + ECH，支持与美西并发竞速',
    url: WEISHIAIR_JP_URL,
    bootstrap: [],
    supportsSmartRoute: true
  },
  {
    id: 'alidns',
    name: '阿里公共 DNS (DoH)',
    subtitle: '国内稳定解析 · 支持 HTTPS / ECH 记录查询',
    url: 'https://dns.alidns.com/dns-query',
    bootstrap: ['223.5.5.5', '223.6.6.6'],
    supportsSmartRoute: false
  },
  {
    id: 'dnspod',
    name: '腾讯 DNSPod (DoH)',
    subtitle: '国内低延迟加密 DNS',
    url: 'https://doh.pub/dns-query',
    bootstrap: ['1.12.12.12', '120.53.53.53'],
    supportsSmartRoute: false
  },
  {
    id: 'cloudflare',
    name: 'Cloudflare (1.1.1.1 DoH)',
    subtitle: '海外权威 ECH 解析（部分直连网络受限）',
    url: 'https://cloudflare-dns.com/dns-query',
    bootstrap: ['1.1.1.1', '1.0.0.1'],
    supportsSmartRoute: false
  },
  {
    id: 'google',
    name: 'Google Public DNS (DoH)',
    subtitle: '海外加密 DNS',
    url: 'https://dns.google/dns-query',
    bootstrap: ['8.8.8.8', '8.8.4.4'],
    supportsSmartRoute: false
  },
  {
    id: 'custom',
    name: '自定义 DoH (支持自建 edge-smart-doh)',
    subtitle: '填入任意 https://.../dns-query 地址',
    url: '',
    bootstrap: [],
    supportsSmartRoute: false
  }
];

/**
 * Manages Encrypted DNS (DoH), Rust native ECH (`rustls` + AWS-LC HPKE),
 * US-West/Japan SmartRoute caching, ArkWeb `setHttpDns`, and live diagnostics.
 */
export class DohService {
  private static instance: DohService;
  private prefs: dataPreferences.Preferences | null = null;
  private initPromise: Promise<void> | null = null;
  private initialized: boolean = false;
  private networkGeneration: number = 0;
  private vpnOrProxyActive: boolean = false;
  private lastProxyCheckMs: number = 0;
  private netConnWatcher: connection.NetConnection | null = null;
  private config: DohConfig = {
    enabled: true,
    providerId: 'weishiair',
    customUrl: '',
    customBootstrap: '',
    strictMode: true,
    useNativeEch: true,
    smartRoute: true,
    includeIPv6: true
  };
  private lastApplyStatus: string = 'Rust 原生 ECH + 优选线路已就绪';

  private static readonly PREFS_NAME: string = 'nodyssey_doh_prefs';
  private static readonly KEY_CONFIG: string = 'doh_config_v2';

  private constructor() {}

  static getInstance(): DohService {
    if (!DohService.instance) {
      DohService.instance = new DohService();
    }
    return DohService.instance;
  }

  async init(context?: common.UIAbilityContext): Promise<void> {
    if (this.initialized) {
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

  async ensureInitialized(): Promise<void> {
    if (!this.initialized) {
      await this.init();
    }
  }

  private async doInit(ctx: common.UIAbilityContext): Promise<void> {
    try {
      this.prefs = await dataPreferences.getPreferences(ctx, DohService.PREFS_NAME);
      const raw = await this.prefs.get(DohService.KEY_CONFIG, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as Record<string, Object>;
        this.config = {
          enabled: parsed['enabled'] !== false,
          providerId: String(parsed['providerId'] ?? 'weishiair'),
          customUrl: String(parsed['customUrl'] ?? ''),
          customBootstrap: String(parsed['customBootstrap'] ?? ''),
          strictMode: parsed['strictMode'] !== false,
          useNativeEch: parsed['useNativeEch'] !== false,
          smartRoute: parsed['smartRoute'] !== false,
          includeIPv6: parsed['includeIPv6'] !== false
        };
      }
    } catch (_e) {
      // keep defaults
    }
    this.vpnOrProxyActive = this.detectVpnSync();
    await this.refreshProxyState(true);
    this.initialized = true;
    this.applyToArkWeb(false);
    this.startNetworkWatcher();
  }

  private startNetworkWatcher(): void {
    if (this.netConnWatcher !== null) {
      return;
    }
    try {
      const conn = connection.createNetConnection();
      this.netConnWatcher = conn;
      conn.on('netAvailable', () => {
        void this.onNetworkTopologyChanged();
      });
      conn.on('netLost', () => {
        void this.onNetworkTopologyChanged();
      });
      conn.on('netCapabilitiesChange', () => {
        void this.onNetworkTopologyChanged();
      });
      conn.register(() => {
        // registered
      });
    } catch (_e) {
      // ignore if watcher unavailable
    }
  }

  private async onNetworkTopologyChanged(): Promise<void> {
    const prev = this.vpnOrProxyActive;
    await this.refreshProxyState(true);
    if (prev !== this.vpnOrProxyActive) {
      this.resetSmartRouteCache();
      this.applyToArkWeb(true);
    }
  }

  private detectVpnSync(): boolean {
    try {
      const nets = connection.getAllNetsSync();
      for (let i = 0; i < nets.length; i++) {
        const cap = connection.getNetCapabilitiesSync(nets[i]);
        if (cap && Array.isArray(cap.bearerTypes)) {
          for (let j = 0; j < cap.bearerTypes.length; j++) {
            if (cap.bearerTypes[j] === connection.NetBearType.BEARER_VPN) {
              return true;
            }
          }
        }
      }
    } catch (_e) {
      // ignore
    }
    return false;
  }

  /**
   * Detects active VPN (`BEARER_VPN`) or system HTTP proxy (`getDefaultHttpProxy`).
   * Automatically suspends Rust ECH & ArkWeb SECURE_ONLY DoH while VPN/proxy is active
   * so proxy traffic (e.g. Clash / TUN / HTTP proxy) never collides with direct ECH routing.
   */
  async refreshProxyState(force: boolean = false): Promise<boolean> {
    const now = Date.now();
    if (!force && now - this.lastProxyCheckMs < 1500) {
      return this.vpnOrProxyActive;
    }
    this.lastProxyCheckMs = now;
    const prev = this.vpnOrProxyActive;

    let active = this.detectVpnSync();
    if (!active) {
      try {
        const proxy = await connection.getDefaultHttpProxy();
        if (proxy && proxy.host && proxy.host.trim().length > 0 && proxy.port > 0) {
          active = true;
        }
      } catch (_e) {
        // ignore
      }
    }

    this.vpnOrProxyActive = active;
    AppStorage.setOrCreate('vpnOrProxyActive', active);
    if (prev !== active) {
      this.resetSmartRouteCache();
      this.applyToArkWeb(true);
    }
    return active;
  }

  isProxyOrVpnActive(): boolean {
    return this.vpnOrProxyActive;
  }

  getConfig(): DohConfig {
    return {
      enabled: this.config.enabled,
      providerId: this.config.providerId,
      customUrl: this.config.customUrl,
      customBootstrap: this.config.customBootstrap,
      strictMode: this.config.strictMode,
      useNativeEch: this.config.useNativeEch,
      smartRoute: this.config.smartRoute,
      includeIPv6: this.config.includeIPv6
    };
  }

  getLastApplyStatus(): string {
    return this.lastApplyStatus;
  }

  isSmartRouteEligible(providerId?: string): boolean {
    const id = providerId ?? this.config.providerId;
    return id === 'weishiair' || id === 'weishiair_jp';
  }

  shouldUseNativeEch(): boolean {
    if (this.vpnOrProxyActive) {
      return false;
    }
    return (
      this.config.enabled &&
      this.config.useNativeEch &&
      this.getActiveDohUrl().length > 0 &&
      NativeEchService.getInstance().isAvailable()
    );
  }

  getActiveDohUrl(): string {
    if (!this.config.enabled) {
      return '';
    }
    if (this.config.providerId === 'custom') {
      const u = this.config.customUrl.trim();
      return DohService.isValidDohUrl(u) ? u : '';
    }
    for (let i = 0; i < DOH_PRESETS.length; i++) {
      if (DOH_PRESETS[i].id === this.config.providerId) {
        return DOH_PRESETS[i].url;
      }
    }
    return '';
  }

  getActiveBootstrapIps(): string[] {
    if (!this.config.enabled) {
      return [];
    }
    if (this.config.providerId === 'custom') {
      return DohService.parseBootstrapIps(this.config.customBootstrap);
    }
    for (let i = 0; i < DOH_PRESETS.length; i++) {
      if (DOH_PRESETS[i].id === this.config.providerId) {
        return [...DOH_PRESETS[i].bootstrap];
      }
    }
    return [];
  }

  buildNativeEchSettings(): NativeEchSettings {
    const activeUrl = this.getActiveDohUrl();
    const bootstrap = this.getActiveBootstrapIps();
    const primary: NativeResolverSpec = {
      url: activeUrl.length > 0 ? activeUrl : WEISHIAIR_US_URL,
      bootstrap: bootstrap
    };

    const settings: NativeEchSettings = {
      resolvers: [primary],
      ipv6: this.config.includeIPv6
    };

    if (this.config.smartRoute && this.isSmartRouteEligible()) {
      const altUrl = primary.url === WEISHIAIR_US_URL ? WEISHIAIR_JP_URL : WEISHIAIR_US_URL;
      settings.smart = {
        alternate: {
          url: altUrl,
          bootstrap: []
        },
        network: {
          transport: 'OHOS_DEFAULT',
          generation: this.networkGeneration,
          directory: NativeEchService.getInstance().getCacheDirectory()
        }
      };
    }

    return settings;
  }

  resetSmartRouteCache(): void {
    this.networkGeneration += 1;
    try {
      const cachePath = `${NativeEchService.getInstance().getCacheDirectory()}/nodyssey-smart-route.json`;
      if (fs.accessSync(cachePath)) {
        fs.unlinkSync(cachePath);
      }
    } catch (_e) {
      // ignore if file does not exist
    }
  }

  static isValidDohUrl(url: string): boolean {
    const trimmed = url.trim();
    if (!trimmed.toLowerCase().startsWith('https://')) {
      return false;
    }
    const rest = trimmed.slice(8);
    const host = rest.split('/')[0].split('?')[0].trim();
    return host.length > 0 && host.indexOf(' ') < 0;
  }

  static parseBootstrapIps(raw: string): string[] {
    const tokens = raw.split(/[,\s;]+/);
    const out: string[] = [];
    for (let i = 0; i < tokens.length && out.length < 3; i++) {
      const t = tokens[i].trim();
      if (t.length > 0 && (/^\d{1,3}(\.\d{1,3}){3}$/.test(t) || t.indexOf(':') >= 0)) {
        out.push(t);
      }
    }
    return out;
  }

  async saveAndApply(next: DohConfig): Promise<string> {
    const providerChanged =
      next.providerId !== this.config.providerId ||
      next.customUrl.trim() !== this.config.customUrl ||
      next.smartRoute !== this.config.smartRoute ||
      next.includeIPv6 !== this.config.includeIPv6;

    this.config = {
      enabled: next.enabled,
      providerId: next.providerId,
      customUrl: next.customUrl.trim(),
      customBootstrap: next.customBootstrap.trim(),
      strictMode: next.strictMode,
      useNativeEch: next.useNativeEch,
      smartRoute: next.smartRoute,
      includeIPv6: next.includeIPv6
    };
    if (providerChanged) {
      this.resetSmartRouteCache();
    }
    if (this.prefs) {
      try {
        await this.prefs.put(DohService.KEY_CONFIG, JSON.stringify(this.config));
        await this.prefs.flush();
      } catch (_e) {
        // ignore
      }
    }
    this.applyToArkWeb(true);
    return this.lastApplyStatus;
  }

  applyToArkWeb(reloadBridge: boolean): void {
    const activeUrl = this.getActiveDohUrl();
    const nativeReady = NativeEchService.getInstance().isAvailable();
    try {
      if (this.vpnOrProxyActive) {
        // Suspend ArkWeb DoH while system VPN/proxy is active so proxy/Fake-IP DNS works cleanly.
        webview.WebviewController.setHttpDns(webview.SecureDnsMode.OFF, '');
        this.lastApplyStatus = '检测到系统代理/VPN · 已自动切回代理链路';
      } else if (!this.config.enabled || activeUrl.length === 0) {
        webview.WebviewController.setHttpDns(webview.SecureDnsMode.OFF, '');
        this.lastApplyStatus = '未启用（使用系统 DNS）';
      } else {
        const mode = this.config.strictMode
          ? webview.SecureDnsMode.SECURE_ONLY
          : webview.SecureDnsMode.AUTO;
        webview.WebviewController.setHttpDns(mode, activeUrl);
        if (this.config.useNativeEch && nativeReady) {
          const smartLabel = this.config.smartRoute && this.isSmartRouteEligible()
            ? ' + 美西/日本优选竞速'
            : '';
          this.lastApplyStatus = `Rust 真 ECH 引擎生效${smartLabel}`;
        } else {
          this.lastApplyStatus = `ArkWeb DoH 已生效: ${activeUrl}`;
        }
      }
    } catch (e) {
      this.lastApplyStatus = `设置 DoH 失败: ${String(e)}`;
    }
    AppStorage.setOrCreate('dohEnabled', this.config.enabled && activeUrl.length > 0);
    AppStorage.setOrCreate('dohActiveUrl', activeUrl);
    AppStorage.setOrCreate('nativeEchActive', this.shouldUseNativeEch());
    AppStorage.setOrCreate('vpnOrProxyActive', this.vpnOrProxyActive);
    if (reloadBridge) {
      WebFetchBridge.getInstance().reloadOrigin();
    }
  }

  async runDiagnostics(): Promise<NetworkDiagReport> {
    const activeUrl = this.getActiveDohUrl();
    const lookupUrl = activeUrl.length > 0 ? activeUrl : WEISHIAIR_US_URL;
    const bootstrap = activeUrl.length > 0 ? this.getActiveBootstrapIps() : [];

    const results = await Promise.all([
      this.checkWireDohLookup(lookupUrl, bootstrap),
      this.checkRustEchTrace(),
      this.checkArkWebTrace()
    ]);

    const now = new Date();
    const ts = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}:${String(now.getSeconds()).padStart(2, '0')}`;

    return {
      timestamp: ts,
      dohEnabled: this.config.enabled && activeUrl.length > 0,
      dohUrl: activeUrl || lookupUrl,
      nativeEchActive: this.shouldUseNativeEch(),
      smartRouteActive: this.config.smartRoute && this.isSmartRouteEligible(),
      dohLookup: results[0],
      rustEchTrace: results[1],
      arkWebTrace: results[2]
    };
  }

  private async checkWireDohLookup(dohUrl: string, bootstrapIps: string[]): Promise<DohLookupResult> {
    const native = NativeEchService.getInstance();
    if (!native.isAvailable()) {
      return {
        ok: false,
        latencyMs: 0,
        resolvedIps: [],
        hasHttpsRecord: false,
        hasEchConfig: false,
        echBytes: 0,
        ttl: 0,
        error: '原生 Rust 网络库未加载'
      };
    }
    const res = await native.dohLookup(
      'www.nodeseek.com',
      { url: dohUrl, bootstrap: bootstrapIps },
      this.config.includeIPv6
    );
    return {
      ok: res.ok,
      latencyMs: res.millis,
      resolvedIps: res.ips,
      hasHttpsRecord: res.ok,
      hasEchConfig: res.hasEch,
      echBytes: res.echBytes,
      ttl: res.ttl,
      error: res.error
    };
  }

  private async checkRustEchTrace(): Promise<TraceCheckResult> {
    const start = Date.now();
    const native = NativeEchService.getInstance();
    if (!native.isAvailable()) {
      return this.emptyTrace(0, 0, '原生 Rust ECH 库未加载');
    }
    const url = `${NodeSeekSite.BASE_URL}/cdn-cgi/trace`;
    const headers: Record<string, string> = {};
    headers['Accept'] = 'text/plain,*/*';
    headers['User-Agent'] = NodeSeekSite.FALLBACK_USER_AGENT;

    const settings = this.buildNativeEchSettings();
    try {
      const res = await native.execute(url, 'GET', headers, undefined, settings, true, 64 * 1024);
      const elapsed = Date.now() - start;
      const routeLabel = this.describeLookupRoute(res.facts.lookup, settings);
      if (res.error.length > 0 || res.statusCode <= 0) {
        const failed = this.emptyTrace(elapsed, res.statusCode, `${res.facts.stage}:${res.error || 'failed'}`);
        failed.echStatus = res.facts.ech;
        failed.edgeIp = res.facts.ip;
        failed.routeLabel = routeLabel;
        return failed;
      }
      const trace = this.parseTraceBody(res.body, elapsed, res.statusCode);
      trace.echStatus = res.facts.ech;
      trace.edgeIp = res.facts.ip;
      trace.routeLabel = routeLabel;
      return trace;
    } catch (e) {
      return this.emptyTrace(Date.now() - start, 0, String(e));
    }
  }

  private describeLookupRoute(
    lookup: NativeLookupFacts | null,
    settings: NativeEchSettings
  ): string {
    if (!lookup) {
      return '-';
    }
    const cacheTag = lookup.cached ? ' · 缓存命中' : '';
    if (lookup.smart) {
      const primaryIsUs = settings.resolvers.length > 0 && settings.resolvers[0].url === WEISHIAIR_US_URL;
      if (lookup.resolver === 0) {
        return `${primaryIsUs ? '美西线路' : '日本线路'} (优选胜出${cacheTag})`;
      }
      if (lookup.resolver === 1) {
        return `${primaryIsUs ? '日本线路' : '美西线路'} (优选胜出${cacheTag})`;
      }
      return `本地优选${cacheTag}`;
    }
    return `单节点 DoH${cacheTag}`;
  }

  private async checkArkWebTrace(): Promise<TraceCheckResult> {
    const start = Date.now();
    const url = `${NodeSeekSite.BASE_URL}/cdn-cgi/trace`;
    try {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'text/plain,*/*';
      const res = await WebFetchBridge.getInstance().execute(url, 'GET', headers, undefined, 10000, false);
      if (res === null) {
        return this.emptyTrace(Date.now() - start, 0, 'ArkWeb 桥接尚未就绪');
      }
      if (res.transportError.length > 0) {
        return this.emptyTrace(Date.now() - start, res.statusCode, res.transportError);
      }
      return this.parseTraceBody(res.body, Date.now() - start, res.statusCode);
    } catch (e) {
      return this.emptyTrace(Date.now() - start, 0, String(e));
    }
  }

  private parseTraceBody(body: string, latencyMs: number, statusCode: number): TraceCheckResult {
    const kv = new Map<string, string>();
    const lines = body.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      const eq = line.indexOf('=');
      if (eq > 0) {
        kv.set(line.slice(0, eq).trim().toLowerCase(), line.slice(eq + 1).trim());
      }
    }
    const colo = kv.get('colo') ?? '';
    const ip = kv.get('ip') ?? '';
    const sni = kv.get('sni') ?? '';
    const tls = kv.get('tls') ?? '';
    const httpVer = kv.get('http') ?? '';
    const ok = statusCode >= 200 && statusCode < 300 && (colo.length > 0 || ip.length > 0);
    return {
      ok: ok,
      latencyMs: latencyMs,
      statusCode: statusCode,
      sni: sni || 'unknown',
      tls: tls || 'unknown',
      httpVersion: httpVer || 'unknown',
      colo: colo || '-',
      ip: ip || '-',
      edgeIp: '',
      echStatus: '',
      routeLabel: '',
      error: ok ? '' : `HTTP ${statusCode}（未返回 trace 数据）`
    };
  }

  private emptyTrace(latencyMs: number, statusCode: number, err: string): TraceCheckResult {
    return {
      ok: false,
      latencyMs: latencyMs,
      statusCode: statusCode,
      sni: '-',
      tls: '-',
      httpVersion: '-',
      colo: '-',
      ip: '-',
      edgeIp: '',
      echStatus: '',
      routeLabel: '',
      error: err
    };
  }

  static maskIp(ip: string): string {
    if (ip.indexOf('.') >= 0) {
      const parts = ip.split('.');
      if (parts.length === 4) {
        return `${parts[0]}.${parts[1]}.*.*`;
      }
    }
    if (ip.indexOf(':') >= 0 && ip.length > 10) {
      return `${ip.slice(0, 9)}::*`;
    }
    return ip;
  }

  static formatRedactedReport(report: NetworkDiagReport): string {
    return [
      `[Nodyssey HarmonyOS 网络自检 ${report.timestamp}]`,
      `加密 DNS: ${report.dohEnabled ? report.dohUrl : '未启用'} | Rust ECH=${report.nativeEchActive} | 智能优选=${report.smartRouteActive}`,
      `RFC8484 DoH: ${report.dohLookup.ok ? 'OK' : 'FAIL'} (${report.dohLookup.latencyMs}ms) | ECH=${report.dohLookup.hasEchConfig ? report.dohLookup.echBytes + 'B' : '无'} | TTL=${report.dohLookup.ttl}s | IPs=${report.dohLookup.resolvedIps.join(',') || '-'}`,
      `Rust ECH 通道: ${report.rustEchTrace.ok ? 'OK' : 'FAIL'} (${report.rustEchTrace.latencyMs}ms) | ECH=${report.rustEchTrace.echStatus || '-'} | 线路=${report.rustEchTrace.routeLabel || '-'} | 边缘IP=${report.rustEchTrace.edgeIp || '-'} | SNI=${report.rustEchTrace.sni} | TLS=${report.rustEchTrace.tls} | HTTP=${report.rustEchTrace.httpVersion} | 机房=${report.rustEchTrace.colo} | 出口=${DohService.maskIp(report.rustEchTrace.ip)}${report.rustEchTrace.error ? ' | err=' + report.rustEchTrace.error : ''}`,
      `ArkWeb 通道: ${report.arkWebTrace.ok ? 'OK' : 'FAIL'} (${report.arkWebTrace.latencyMs}ms) | SNI=${report.arkWebTrace.sni} | TLS=${report.arkWebTrace.tls} | HTTP=${report.arkWebTrace.httpVersion} | 机房=${report.arkWebTrace.colo} | 出口=${DohService.maskIp(report.arkWebTrace.ip)}${report.arkWebTrace.error ? ' | err=' + report.arkWebTrace.error : ''}`
    ].join('\n');
  }
}
