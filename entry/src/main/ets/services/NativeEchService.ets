import nodysseyNet from 'libnodyssey_net.so';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';

export interface NativeResolverSpec {
  url: string;
  bootstrap: string[];
}

export interface NativeSmartNetwork {
  transport: string;
  generation: number;
  directory: string;
}

export interface NativeSmartConfig {
  alternate: NativeResolverSpec;
  network: NativeSmartNetwork;
}

export interface NativeEchSettings {
  resolvers: NativeResolverSpec[];
  ipv6: boolean;
  smart?: NativeSmartConfig;
}

export interface NativeLookupFacts {
  resolver: number | null;
  smart: boolean;
  cached: boolean;
  config: boolean;
  millis: number | null;
}

export interface NativeRequestFacts {
  stage: string;
  ech: string;
  ip: string;
  lookup: NativeLookupFacts | null;
}

export interface NativeEchResponse {
  statusCode: number;
  body: string;
  headers: Map<string, string>;
  setCookies: string[];
  location: string;
  error: string;
  facts: NativeRequestFacts;
}

export interface NativeBinaryResponse {
  statusCode: number;
  bytes: Uint8Array;
  contentType: string;
  location: string;
  setCookies: string[];
  error: string;
}

export interface NativeDohLookupResult {
  ok: boolean;
  millis: number;
  ips: string[];
  hasEch: boolean;
  echBytes: number;
  ttl: number;
  error: string;
}

interface NativeRequestPayload {
  url: string;
  method: string;
  headers: string[][];
  body: string;
  settings: NativeEchSettings;
  probe: boolean;
  max_body: number;
}

interface NativeDohPayload {
  host: string;
  resolver: NativeResolverSpec;
  ipv6: boolean;
}

/**
 * ArkTS wrapper around the Rust `nodyssey-network` N-API library (`libnodyssey_net.so`).
 * Executes RFC 8484 wire-format DoH + rustls (AWS-LC HPKE) ECH + US-West/Japan SmartRoute
 * completely off the ArkTS UI thread via N-API async work.
 */
export class NativeEchService {
  private static instance: NativeEchService;
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly encoder: util.TextEncoder = new util.TextEncoder();
  private readonly decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

  private constructor() {}

  static getInstance(): NativeEchService {
    if (!NativeEchService.instance) {
      NativeEchService.instance = new NativeEchService();
    }
    return NativeEchService.instance;
  }

  isAvailable(): boolean {
    try {
      return nodysseyNet.isAvailable() === true;
    } catch (_e) {
      return false;
    }
  }

  getCacheDirectory(): string {
    const ctx = AppStorage.get<common.UIAbilityContext>('abilityContext');
    if (ctx && ctx.cacheDir && ctx.cacheDir.length > 0) {
      return ctx.cacheDir;
    }
    return '/data/storage/el2/base/haps/entry/cache';
  }

  async execute(
    url: string,
    method: string,
    headers: Record<string, string>,
    body: string | undefined,
    settings: NativeEchSettings,
    probe: boolean = false,
    maxBodyBytes: number = 16 * 1024 * 1024
  ): Promise<NativeEchResponse> {
    const headerPairs: string[][] = [];
    const keys = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = headers[k];
      if (v !== undefined && v !== null) {
        headerPairs.push([k, v]);
      }
    }

    let bodyBase64 = '';
    if (body && body.length > 0) {
      const encoded = this.encoder.encodeInto(body);
      bodyBase64 = this.base64.encodeToStringSync(encoded);
    }

    const payload: NativeRequestPayload = {
      url: url,
      method: method,
      headers: headerPairs,
      body: bodyBase64,
      settings: settings,
      probe: probe,
      max_body: maxBodyBytes
    };

    const rawJson = await nodysseyNet.executeRequest(JSON.stringify(payload));
    return this.parseExecuteResponse(rawJson);
  }

  async executeBinary(
    url: string,
    headers: Record<string, string>,
    settings: NativeEchSettings,
    maxBodyBytes: number = 8 * 1024 * 1024
  ): Promise<NativeBinaryResponse> {
    const headerPairs: string[][] = [];
    const keys = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = headers[k];
      if (v !== undefined && v !== null) {
        headerPairs.push([k, v]);
      }
    }
    const payload: NativeRequestPayload = {
      url: url,
      method: 'GET',
      headers: headerPairs,
      body: '',
      settings: settings,
      probe: false,
      max_body: maxBodyBytes
    };
    const rawJson = await nodysseyNet.executeRequest(JSON.stringify(payload));
    try {
      const obj = JSON.parse(rawJson) as Record<string, Object>;
      const statusCode = Number(obj['code'] ?? 0);
      const error = obj['error'] ? String(obj['error']) : '';
      let contentType = '';
      let location = '';
      const setCookies: string[] = [];
      const rawHeaders = obj['headers'] as Object[] | undefined;
      if (Array.isArray(rawHeaders)) {
        for (let i = 0; i < rawHeaders.length; i++) {
          const entry = rawHeaders[i] as Object[];
          if (Array.isArray(entry) && entry.length >= 2) {
            const lower = String(entry[0]).toLowerCase();
            const val = String(entry[1]);
            if (lower === 'content-type') {
              contentType = val;
            } else if (lower === 'location') {
              location = val;
            } else if (lower === 'set-cookie') {
              setCookies.push(val);
            }
          }
        }
      }
      const bodyB64 = typeof obj['body'] === 'string' ? String(obj['body']) : '';
      const bytes = bodyB64.length > 0 ? this.base64.decodeSync(bodyB64) : new Uint8Array(0);
      return {
        statusCode: statusCode,
        bytes: bytes,
        contentType: contentType,
        location: location,
        setCookies: setCookies,
        error: error
      };
    } catch (e) {
      return {
        statusCode: 0,
        bytes: new Uint8Array(0),
        contentType: '',
        location: '',
        setCookies: [],
        error: String(e)
      };
    }
  }

  async dohLookup(
    host: string,
    resolver: NativeResolverSpec,
    ipv6: boolean
  ): Promise<NativeDohLookupResult> {
    const payload: NativeDohPayload = {
      host: host,
      resolver: resolver,
      ipv6: ipv6
    };
    const rawJson = await nodysseyNet.dohLookup(JSON.stringify(payload));
    try {
      const parsed = JSON.parse(rawJson) as Record<string, Object>;
      const rawIps = parsed['ips'] as Object[] | undefined;
      const ips: string[] = [];
      if (Array.isArray(rawIps)) {
        for (let i = 0; i < rawIps.length; i++) {
          ips.push(String(rawIps[i]));
        }
      }
      return {
        ok: Boolean(parsed['ok']),
        millis: Number(parsed['millis'] ?? 0),
        ips: ips,
        hasEch: Boolean(parsed['has_ech']),
        echBytes: Number(parsed['ech_bytes'] ?? 0),
        ttl: Number(parsed['ttl'] ?? 0),
        error: parsed['error'] ? String(parsed['error']) : ''
      };
    } catch (e) {
      return {
        ok: false,
        millis: 0,
        ips: [],
        hasEch: false,
        echBytes: 0,
        ttl: 0,
        error: `parse_error: ${String(e)}`
      };
    }
  }

  private parseExecuteResponse(rawJson: string): NativeEchResponse {
    try {
      const obj = JSON.parse(rawJson) as Record<string, Object>;
      const statusCode = Number(obj['code'] ?? 0);
      const error = obj['error'] ? String(obj['error']) : '';
      const headersMap = new Map<string, string>();
      const setCookies: string[] = [];
      let location = '';

      const rawHeaders = obj['headers'] as Object[] | undefined;
      if (Array.isArray(rawHeaders)) {
        for (let i = 0; i < rawHeaders.length; i++) {
          const entry = rawHeaders[i] as Object[];
          if (Array.isArray(entry) && entry.length >= 2) {
            const name = String(entry[0]);
            const val = String(entry[1]);
            const lower = name.toLowerCase();
            if (lower === 'set-cookie') {
              setCookies.push(val);
            } else {
              headersMap.set(lower, val);
              if (lower === 'location') {
                location = val;
              }
            }
          }
        }
      }

      let decodedBody = '';
      const bodyB64 = typeof obj['body'] === 'string' ? String(obj['body']) : '';
      if (bodyB64.length > 0) {
        try {
          const bytes = this.base64.decodeSync(bodyB64);
          decodedBody = this.decoder.decodeToString(bytes);
        } catch (_e) {
          decodedBody = '';
        }
      }

      const rawFacts = obj['facts'] as Record<string, Object> | undefined;
      let lookup: NativeLookupFacts | null = null;
      if (rawFacts && rawFacts['lookup']) {
        const lk = rawFacts['lookup'] as Record<string, Object>;
        lookup = {
          resolver: lk['resolver'] !== undefined && lk['resolver'] !== null ? Number(lk['resolver']) : null,
          smart: Boolean(lk['smart']),
          cached: Boolean(lk['cached']),
          config: Boolean(lk['config']),
          millis: lk['millis'] !== undefined && lk['millis'] !== null ? Number(lk['millis']) : null
        };
      }

      const facts: NativeRequestFacts = {
        stage: rawFacts ? String(rawFacts['stage'] ?? 'UNKNOWN') : 'UNKNOWN',
        ech: rawFacts ? String(rawFacts['ech'] ?? 'Unknown') : 'Unknown',
        ip: rawFacts && rawFacts['ip'] ? String(rawFacts['ip']) : '',
        lookup: lookup
      };

      return {
        statusCode: statusCode,
        body: decodedBody,
        headers: headersMap,
        setCookies: setCookies,
        location: location,
        error: error,
        facts: facts
      };
    } catch (e) {
      return {
        statusCode: 0,
        body: '',
        headers: new Map<string, string>(),
        setCookies: [],
        location: '',
        error: `native_json_parse_error: ${String(e)}`,
        facts: {
          stage: 'NATIVE',
          ech: 'NotEstablished',
          ip: '',
          lookup: null
        }
      };
    }
  }
}
