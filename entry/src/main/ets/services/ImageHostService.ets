import http from '@ohos.net.http';
import dataPreferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { HttpTransport } from './HttpTransport';
import { SessionService } from './SessionService';

export type ImageHostProviderId = 'nodeimage' | 'lsky' | 'easyimage' | 'smms' | 'imgbb' | 'custom';

export interface ImageHostProviderMeta {
  id: ImageHostProviderId;
  label: string;
  hint: string;
  needsSiteUrl: boolean;
  browsable: boolean;
  defaultWebUrl: string;
  tokenPlaceholder: string;
  sitePlaceholder: string;
}

export interface CustomHostFields {
  fileField: string;
  headerName: string;
  headerValue: string;
  formFields: string;
  urlPath: string;
  urlPrefix: string;
}

export interface ProviderSavedConfig {
  siteUrl: string;
  token: string;
  custom: CustomHostFields;
}

export interface HostedImageItem {
  id: string;
  fileName: string;
  url: string;
  sizeBytes: number;
  uploadTime: string;
  deleteToken: string;
}

interface StoredImageHostState {
  activeProvider: ImageHostProviderId;
  configs: Record<string, ProviderSavedConfig>;
}

interface RawHttpResult {
  statusCode: number;
  body: string;
  setCookies: string[];
}

export const IMAGE_HOST_PROVIDERS: ImageHostProviderMeta[] = [
  {
    id: 'nodeimage',
    label: 'NodeImage · 论坛常用',
    hint: '网页版编辑器用的那家。支持用当前论坛账号一键连接，也可手动粘贴 nodeimage.com 的 API Key',
    needsSiteUrl: false,
    browsable: true,
    defaultWebUrl: 'https://www.nodeimage.com',
    tokenPlaceholder: '粘贴 NodeImage 64 位 API Key',
    sitePlaceholder: ''
  },
  {
    id: 'lsky',
    label: '兰空图床 Lsky Pro · 自建',
    hint: '支持 Lsky Pro V2 接口，在图床「设置 → 接口」生成 Token，支持上传、列表浏览与删除',
    needsSiteUrl: true,
    browsable: true,
    defaultWebUrl: '',
    tokenPlaceholder: '粘贴 Lsky Pro Token（无需手写 Bearer）',
    sitePlaceholder: 'https://img.example.com'
  },
  {
    id: 'easyimage',
    label: '简单图床 EasyImage · 自建',
    hint: '需在图床后台「图床安全 → 高级设置」中开启 API 上传（仅支持上传，无远程列表接口）',
    needsSiteUrl: true,
    browsable: false,
    defaultWebUrl: '',
    tokenPlaceholder: '粘贴 EasyImage API Token',
    sitePlaceholder: 'https://img.example.com'
  },
  {
    id: 'smms',
    label: 'SM.MS · 公共',
    hint: '免费公共图床，在 sm.ms/home/apitoken 获取 Secret Token，支持上传、历史记录与删除',
    needsSiteUrl: false,
    browsable: true,
    defaultWebUrl: 'https://sm.ms/home/apitoken',
    tokenPlaceholder: '粘贴 SM.MS Secret Token',
    sitePlaceholder: ''
  },
  {
    id: 'imgbb',
    label: 'imgbb · 公共',
    hint: '免费公共图床，在 api.imgbb.com 获取 API Key（官方 API 仅支持上传）',
    needsSiteUrl: false,
    browsable: false,
    defaultWebUrl: 'https://api.imgbb.com/',
    tokenPlaceholder: '粘贴 imgbb API Key',
    sitePlaceholder: ''
  },
  {
    id: 'custom',
    label: '自定义图床 · 手动配置',
    hint: '兼容 PicGo 自定义 Web 图床协议：自定义上传地址、文件字段名、请求头与返回 JSON 路径',
    needsSiteUrl: true,
    browsable: false,
    defaultWebUrl: '',
    tokenPlaceholder: '',
    sitePlaceholder: 'https://img.example.com/api/upload'
  }
];

function defaultCustomFields(): CustomHostFields {
  return {
    fileField: 'file',
    headerName: '',
    headerValue: '',
    formFields: '',
    urlPath: 'url',
    urlPrefix: ''
  };
}

function emptyProviderConfig(): ProviderSavedConfig {
  return {
    siteUrl: '',
    token: '',
    custom: defaultCustomFields()
  };
}

/**
 * Full native multi-provider Image Host service:
 * - NodeImage (incl. one-tap NodeSeek cAuth API key sync + upload + v1 list + v1 delete)
 * - Lsky Pro V2 (upload + list + delete)
 * - EasyImage 2.0 (upload)
 * - SM.MS (upload + history + delete)
 * - imgbb (upload)
 * - Custom multipart web uploader
 */
export class ImageHostService {
  private static instance: ImageHostService;
  private prefs: dataPreferences.Preferences | null = null;
  private activeProvider: ImageHostProviderId = 'nodeimage';
  private configs: Map<string, ProviderSavedConfig> = new Map<string, ProviderSavedConfig>();
  private localRecentUploads: Map<string, HostedImageItem[]> = new Map<string, HostedImageItem[]>();
  private initialized: boolean = false;

  private static readonly PREFS_NAME: string = 'nodyssey_imagehost_prefs';
  private static readonly KEY_STATE: string = 'imagehost_state_v1';
  private static readonly NODEIMAGE_API_BASE: string = 'https://api.nodeimage.com';
  private static readonly NODEIMAGE_SITE_URL: string = 'https://www.nodeimage.com';

  private constructor() {}

  static getInstance(): ImageHostService {
    if (!ImageHostService.instance) {
      ImageHostService.instance = new ImageHostService();
    }
    return ImageHostService.instance;
  }

  async ensureInitialized(): Promise<void> {
    if (this.initialized) {
      return;
    }
    const ctx = AppStorage.get<common.UIAbilityContext>('abilityContext');
    if (!ctx) {
      return;
    }
    try {
      this.prefs = await dataPreferences.getPreferences(ctx, ImageHostService.PREFS_NAME);
      const raw = await this.prefs.get(ImageHostService.KEY_STATE, '');
      if (typeof raw === 'string' && raw.length > 0) {
        const parsed = JSON.parse(raw) as StoredImageHostState;
        if (parsed && parsed.activeProvider) {
          this.activeProvider = parsed.activeProvider;
        }
        if (parsed && parsed.configs) {
          const keys = Object.keys(parsed.configs);
          for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            const cfg = parsed.configs[k];
            if (cfg) {
              this.configs.set(k, {
                siteUrl: String(cfg.siteUrl ?? ''),
                token: String(cfg.token ?? ''),
                custom: {
                  fileField: String(cfg.custom?.fileField ?? 'file'),
                  headerName: String(cfg.custom?.headerName ?? ''),
                  headerValue: String(cfg.custom?.headerValue ?? ''),
                  formFields: String(cfg.custom?.formFields ?? ''),
                  urlPath: String(cfg.custom?.urlPath ?? 'url'),
                  urlPrefix: String(cfg.custom?.urlPrefix ?? '')
                }
              });
            }
          }
        }
      }
      this.initialized = true;
    } catch (_e) {
      // keep defaults
    }
  }

  private async persist(): Promise<void> {
    await this.ensureInitialized();
    if (!this.prefs) {
      return;
    }
    const cfgRecord: Record<string, ProviderSavedConfig> = {};
    this.configs.forEach((v: ProviderSavedConfig, k: string) => {
      cfgRecord[k] = v;
    });
    const payload: StoredImageHostState = {
      activeProvider: this.activeProvider,
      configs: cfgRecord
    };
    try {
      await this.prefs.put(ImageHostService.KEY_STATE, JSON.stringify(payload));
      await this.prefs.flush();
    } catch (_e) {
      // ignore
    }
  }

  static getMeta(id: ImageHostProviderId): ImageHostProviderMeta {
    for (let i = 0; i < IMAGE_HOST_PROVIDERS.length; i++) {
      if (IMAGE_HOST_PROVIDERS[i].id === id) {
        return IMAGE_HOST_PROVIDERS[i];
      }
    }
    return IMAGE_HOST_PROVIDERS[0];
  }

  getActiveProvider(): ImageHostProviderId {
    return this.activeProvider;
  }

  async setActiveProvider(id: ImageHostProviderId): Promise<void> {
    this.activeProvider = id;
    await this.persist();
  }

  getConfig(id?: ImageHostProviderId): ProviderSavedConfig {
    const pid = id ?? this.activeProvider;
    const found = this.configs.get(pid);
    if (!found) {
      return emptyProviderConfig();
    }
    return {
      siteUrl: found.siteUrl,
      token: found.token,
      custom: {
        fileField: found.custom.fileField,
        headerName: found.custom.headerName,
        headerValue: found.custom.headerValue,
        formFields: found.custom.formFields,
        urlPath: found.custom.urlPath,
        urlPrefix: found.custom.urlPrefix
      }
    };
  }

  async saveConfig(id: ImageHostProviderId, cfg: ProviderSavedConfig): Promise<void> {
    this.configs.set(id, {
      siteUrl: cfg.siteUrl.trim().replace(/\/+$/, ''),
      token: cfg.token.trim(),
      custom: {
        fileField: cfg.custom.fileField.trim() || 'file',
        headerName: cfg.custom.headerName.trim(),
        headerValue: cfg.custom.headerValue.trim(),
        formFields: cfg.custom.formFields,
        urlPath: cfg.custom.urlPath.trim() || 'url',
        urlPrefix: cfg.custom.urlPrefix.trim()
      }
    });
    await this.persist();
  }

  async disconnect(id: ImageHostProviderId): Promise<void> {
    const cur = this.getConfig(id);
    cur.token = '';
    if (id === 'custom') {
      cur.siteUrl = '';
      cur.custom.headerValue = '';
    }
    this.configs.set(id, cur);
    await this.persist();
  }

  isConfigured(id?: ImageHostProviderId): boolean {
    const pid = id ?? this.activeProvider;
    const cfg = this.getConfig(pid);
    const meta = ImageHostService.getMeta(pid);
    if (meta.needsSiteUrl && !/^https?:\/\/\S+/.test(cfg.siteUrl.trim())) {
      return false;
    }
    if (pid === 'custom') {
      return cfg.custom.fileField.trim().length > 0 && cfg.custom.urlPath.trim().length > 0;
    }
    if (pid === 'nodeimage') {
      return /^[0-9a-fA-F]{32,128}$/.test(cfg.token.trim());
    }
    return cfg.token.trim().length > 0;
  }

  static maskSecret(secret: string): string {
    const trimmed = secret.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.length <= 8) {
      return '••••••••';
    }
    return `${trimmed.slice(0, 4)}……${trimmed.slice(trimmed.length - 4)}`;
  }

  static formatSize(bytes: number): string {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  getWebsiteUrl(id: ImageHostProviderId): string {
    const meta = ImageHostService.getMeta(id);
    if (meta.defaultWebUrl.length > 0) {
      return meta.defaultWebUrl;
    }
    const cfg = this.getConfig(id);
    return cfg.siteUrl.trim();
  }

  /**
   * One-tap NodeImage API Key sync using NodeSeek's official cAuth grant:
   * 1) GET https://www.nodeseek.com/api/cAuth?target=NodeImage (over forum transport)
   * 2) POST https://api.nodeimage.com/api/auth/verify (isolated session, captures Set-Cookie)
   * 3) GET https://api.nodeimage.com/api/user/status
   * 4) GET https://api.nodeimage.com/api/user/api-key
   */
  async syncNodeImageApiKey(): Promise<string> {
    if (!SessionService.getInstance().isSignedIn()) {
      throw new Error('请先登录 NodeSeek 账号后再一键同步密钥');
    }

    const grantBody = await HttpTransport.getInstance().getJson(
      '/api/cAuth?target=NodeImage',
      'https://www.nodeseek.com/connect?target=NodeImage'
    );
    const grant = JSON.parse(grantBody) as Record<string, Object>;
    if (grant['success'] !== true || !grant['data'] || !grant['wtf'] || !grant['sign']) {
      throw new Error('论坛授权未通过，请确认已登录或手动粘贴 API Key');
    }

    const verifyPayload = JSON.stringify({
      data: grant['data'],
      wtf: grant['wtf'],
      sign: grant['sign']
    });

    const ephemeralCookies = new Map<string, string>();
    const baseHeaders: Record<string, string> = {};
    baseHeaders['Accept'] = 'application/json';
    baseHeaders['Origin'] = ImageHostService.NODEIMAGE_SITE_URL;

    // Step 2: verify
    const verifyHeaders: Record<string, string> = {};
    verifyHeaders['Accept'] = 'application/json';
    verifyHeaders['Origin'] = ImageHostService.NODEIMAGE_SITE_URL;
    verifyHeaders['Content-Type'] = 'application/json; charset=utf-8';
    const verifyRes = await this.rawRequest(
      `${ImageHostService.NODEIMAGE_API_BASE}/api/auth/verify`,
      http.RequestMethod.POST,
      verifyHeaders,
      verifyPayload
    );
    this.collectCookies(verifyRes.setCookies, ephemeralCookies);
    if (verifyRes.statusCode < 200 || verifyRes.statusCode >= 300) {
      throw new Error(`NodeImage 授权校验失败 (HTTP ${verifyRes.statusCode})`);
    }
    const verifyObj = JSON.parse(verifyRes.body) as Record<string, Object>;
    if (verifyObj['success'] === false) {
      throw new Error(String(verifyObj['message'] ?? verifyObj['error'] ?? 'NodeImage 拒绝授权'));
    }

    const cookieHeader = this.formatCookieHeader(ephemeralCookies);
    const authedHeaders: Record<string, string> = {};
    authedHeaders['Accept'] = 'application/json';
    authedHeaders['Origin'] = ImageHostService.NODEIMAGE_SITE_URL;
    if (cookieHeader.length > 0) {
      authedHeaders['Cookie'] = cookieHeader;
    }

    // Step 3: status
    const statusRes = await this.rawRequest(
      `${ImageHostService.NODEIMAGE_API_BASE}/api/user/status`,
      http.RequestMethod.GET,
      authedHeaders
    );
    this.collectCookies(statusRes.setCookies, ephemeralCookies);
    if (statusRes.statusCode < 200 || statusRes.statusCode >= 300) {
      throw new Error(`读取 NodeImage 会话状态失败 (HTTP ${statusRes.statusCode})`);
    }
    const statusObj = JSON.parse(statusRes.body) as Record<string, Object>;
    if (statusObj['isAuthenticated'] !== true) {
      throw new Error('NodeImage 未完成授权登录，请重试或手动粘贴 API Key');
    }

    // Step 4: fetch api-key
    const finalHeaders: Record<string, string> = {};
    finalHeaders['Accept'] = 'application/json';
    finalHeaders['Origin'] = ImageHostService.NODEIMAGE_SITE_URL;
    const updatedCookie = this.formatCookieHeader(ephemeralCookies);
    if (updatedCookie.length > 0) {
      finalHeaders['Cookie'] = updatedCookie;
    }

    const keyRes = await this.rawRequest(
      `${ImageHostService.NODEIMAGE_API_BASE}/api/user/api-key`,
      http.RequestMethod.GET,
      finalHeaders
    );
    if (keyRes.statusCode < 200 || keyRes.statusCode >= 300) {
      throw new Error(`获取 API Key 失败 (HTTP ${keyRes.statusCode})`);
    }
    const keyObj = JSON.parse(keyRes.body) as Record<string, Object>;
    if (keyObj['success'] === false) {
      throw new Error(String(keyObj['message'] ?? '获取 API Key 被拒绝'));
    }
    const apiKey = String(keyObj['api_key'] ?? keyObj['apiKey'] ?? '').trim();
    if (!/^[0-9a-fA-F]{32,128}$/.test(apiKey)) {
      throw new Error('返回的 API Key 格式异常，请前往 nodeimage.com 查看');
    }

    const cur = this.getConfig('nodeimage');
    cur.token = apiKey;
    await this.saveConfig('nodeimage', cur);
    return apiKey;
  }

  /**
   * Lists remote images for browsable providers (`nodeimage`, `lsky`, `smms`),
   * or returns locally tracked uploads for upload-only providers.
   */
  async listImages(id?: ImageHostProviderId): Promise<HostedImageItem[]> {
    const pid = id ?? this.activeProvider;
    const cfg = this.getConfig(pid);
    if (!this.isConfigured(pid)) {
      return [];
    }

    if (pid === 'nodeimage') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['X-API-Key'] = cfg.token;
      const res = await this.rawRequest(
        `${ImageHostService.NODEIMAGE_API_BASE}/api/v1/images`,
        http.RequestMethod.GET,
        headers
      );
      this.assertOk(res, '获取 NodeImage 图片列表失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      const rows = root['images'] as Object[] | undefined;
      if (!Array.isArray(rows)) {
        return [];
      }
      const list: HostedImageItem[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row = rows[i] as Record<string, Object>;
        const imgId = String(row['image_id'] ?? row['imageId'] ?? '');
        const links = row['links'] as Record<string, Object> | undefined;
        const directUrl = links && links['direct'] ? String(links['direct']) : String(row['url'] ?? '');
        if (imgId.length > 0 && directUrl.length > 0) {
          list.push({
            id: imgId,
            fileName: String(row['filename'] ?? imgId),
            url: directUrl,
            sizeBytes: Number(row['size'] ?? 0),
            uploadTime: String(row['upload_time'] ?? row['uploadTime'] ?? ''),
            deleteToken: imgId
          });
        }
      }
      return list;
    }

    if (pid === 'lsky') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = this.asBearer(cfg.token);
      const res = await this.rawRequest(`${cfg.siteUrl}/api/v1/images`, http.RequestMethod.GET, headers);
      this.assertOk(res, '获取兰空图床列表失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['status'] === false) {
        throw new Error(String(root['message'] ?? '兰空图床拒绝请求'));
      }
      const dataObj = root['data'] as Record<string, Object> | undefined;
      const rows = (dataObj ? dataObj['data'] : undefined) as Object[] | undefined;
      if (!Array.isArray(rows)) {
        return [];
      }
      const list: HostedImageItem[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row = rows[i] as Record<string, Object>;
        const key = String(row['key'] ?? '');
        const links = row['links'] as Record<string, Object> | undefined;
        const url = links && links['url'] ? String(links['url']) : '';
        if (key.length > 0 && url.length > 0) {
          const kb = Number(row['size'] ?? 0);
          list.push({
            id: key,
            fileName: String(row['origin_name'] ?? row['name'] ?? key),
            url: url,
            sizeBytes: Math.round(kb * 1024),
            uploadTime: String(row['date'] ?? row['human_date'] ?? ''),
            deleteToken: key
          });
        }
      }
      return list;
    }

    if (pid === 'smms') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = cfg.token;
      const res = await this.rawRequest('https://sm.ms/api/v2/upload_history', http.RequestMethod.GET, headers);
      this.assertOk(res, '获取 SM.MS 历史列表失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['success'] === false) {
        throw new Error(String(root['message'] ?? 'SM.MS 返回错误'));
      }
      const rows = root['data'] as Object[] | undefined;
      if (!Array.isArray(rows)) {
        return [];
      }
      const list: HostedImageItem[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row = rows[i] as Record<string, Object>;
        const url = String(row['url'] ?? '');
        const hash = String(row['hash'] ?? '');
        if (url.length > 0) {
          list.push({
            id: hash || url,
            fileName: String(row['filename'] ?? row['storename'] ?? url.split('/').pop() ?? 'image'),
            url: url,
            sizeBytes: Number(row['size'] ?? 0),
            uploadTime: String(row['created_at'] ?? ''),
            deleteToken: hash
          });
        }
      }
      return list;
    }

    return [...(this.localRecentUploads.get(pid) ?? [])];
  }

  /**
   * Deletes an uploaded image from a browsable host.
   */
  async deleteImage(item: HostedImageItem, id?: ImageHostProviderId): Promise<void> {
    const pid = id ?? this.activeProvider;
    const cfg = this.getConfig(pid);
    if (!this.isConfigured(pid)) {
      throw new Error('图床未连接');
    }

    if (pid === 'nodeimage') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['X-API-Key'] = cfg.token;
      const res = await this.rawRequest(
        `${ImageHostService.NODEIMAGE_API_BASE}/api/v1/delete/${encodeURIComponent(item.deleteToken || item.id)}`,
        http.RequestMethod.DELETE,
        headers
      );
      if (res.statusCode !== 404) {
        this.assertOk(res, '删除图片失败');
      }
      return;
    }

    if (pid === 'lsky') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = this.asBearer(cfg.token);
      const res = await this.rawRequest(
        `${cfg.siteUrl}/api/v1/images/${encodeURIComponent(item.deleteToken || item.id)}`,
        http.RequestMethod.DELETE,
        headers
      );
      this.assertOk(res, '删除图片失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['status'] === false) {
        throw new Error(String(root['message'] ?? '兰空图床拒绝删除'));
      }
      return;
    }

    if (pid === 'smms') {
      if (!item.deleteToken) {
        throw new Error('缺少 SM.MS 删除凭证');
      }
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = cfg.token;
      const res = await this.rawRequest(
        `https://sm.ms/api/v2/delete/${encodeURIComponent(item.deleteToken)}`,
        http.RequestMethod.GET,
        headers
      );
      this.assertOk(res, '删除图片失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['success'] === false) {
        throw new Error(String(root['message'] ?? 'SM.MS 拒绝删除'));
      }
      return;
    }

    // Upload-only host: remove from local session list
    const existing = this.localRecentUploads.get(pid) ?? [];
    this.localRecentUploads.set(pid, existing.filter((x: HostedImageItem) => x.id !== item.id));
  }

  /**
   * Opens HarmonyOS native PhotoViewPicker, reads the selected image bytes, and uploads to the active host.
   * Returns `null` if the user cancels selection.
   */
  async pickAndUploadImage(id?: ImageHostProviderId): Promise<HostedImageItem | null> {
    const pid = id ?? this.activeProvider;
    if (!this.isConfigured(pid)) {
      throw new Error('请先配置或连接图床后再上传图片');
    }

    const picker = new photoAccessHelper.PhotoViewPicker();
    const opts = new photoAccessHelper.PhotoSelectOptions();
    opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    opts.maxSelectNumber = 1;

    const picked = await picker.select(opts);
    if (!picked || !picked.photoUris || picked.photoUris.length === 0) {
      return null;
    }
    const uri = picked.photoUris[0];
    return await this.uploadPhotoUri(uri, pid);
  }

  private async uploadPhotoUri(uri: string, pid: ImageHostProviderId): Promise<HostedImageItem> {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    let buffer: ArrayBuffer;
    let fileSize = 0;
    try {
      const stat = fs.statSync(file.fd);
      fileSize = stat.size;
      if (fileSize <= 0) {
        throw new Error('选中的图片文件为空');
      }
      if (fileSize > 20 * 1024 * 1024) {
        throw new Error('图片超过 20 MB，请压缩后上传');
      }
      buffer = new ArrayBuffer(fileSize);
      fs.readSync(file.fd, buffer);
    } finally {
      fs.closeSync(file);
    }

    const rawName = decodeURIComponent(uri.split('/').pop() ?? `photo_${Date.now()}.jpg`);
    const fileName = rawName.indexOf('.') > 0 ? rawName : `${rawName}.jpg`;
    const mime = this.guessMimeType(fileName);

    const uploaded = await this.uploadBytes(pid, fileName, mime, buffer, fileSize);
    if (!ImageHostService.getMeta(pid).browsable) {
      const prev = this.localRecentUploads.get(pid) ?? [];
      this.localRecentUploads.set(pid, [uploaded, ...prev]);
    }
    return uploaded;
  }

  private async uploadBytes(
    pid: ImageHostProviderId,
    fileName: string,
    mime: string,
    data: ArrayBuffer,
    sizeBytes: number
  ): Promise<HostedImageItem> {
    const cfg = this.getConfig(pid);

    if (pid === 'nodeimage') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['X-API-Key'] = cfg.token;
      const parts: http.MultiFormData[] = [{
        name: 'image',
        contentType: mime,
        remoteFileName: fileName,
        data: data
      }];
      const res = await this.rawMultipart(`${ImageHostService.NODEIMAGE_API_BASE}/api/upload`, headers, parts);
      this.assertOk(res, 'NodeImage 上传失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['success'] === false) {
        throw new Error(String(root['message'] ?? 'NodeImage 拒绝上传'));
      }
      const links = root['links'] as Record<string, Object> | undefined;
      const directUrl = links && links['direct'] ? String(links['direct']) : String(root['url'] ?? '');
      if (directUrl.length === 0) {
        throw new Error('NodeImage 未返回图片直链');
      }
      const imgId = String(root['image_id'] ?? root['imageId'] ?? directUrl);
      return {
        id: imgId,
        fileName: String(root['filename'] ?? fileName),
        url: directUrl,
        sizeBytes: Number(root['size'] ?? sizeBytes),
        uploadTime: '刚刚',
        deleteToken: imgId
      };
    }

    if (pid === 'lsky') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = this.asBearer(cfg.token);
      const parts: http.MultiFormData[] = [{
        name: 'file',
        contentType: mime,
        remoteFileName: fileName,
        data: data
      }];
      const res = await this.rawMultipart(`${cfg.siteUrl}/api/v1/upload`, headers, parts);
      this.assertOk(res, '兰空图床上传失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (root['status'] === false) {
        throw new Error(String(root['message'] ?? '兰空图床拒绝上传'));
      }
      const d = root['data'] as Record<string, Object> | undefined;
      const links = d ? d['links'] as Record<string, Object> | undefined : undefined;
      const url = links && links['url'] ? String(links['url']) : '';
      const key = d ? String(d['key'] ?? url) : url;
      if (url.length === 0) {
        throw new Error('兰空图床未返回图片链接');
      }
      return {
        id: key,
        fileName: d ? String(d['origin_name'] ?? d['name'] ?? fileName) : fileName,
        url: url,
        sizeBytes: d && d['size'] ? Math.round(Number(d['size']) * 1024) : sizeBytes,
        uploadTime: '刚刚',
        deleteToken: key
      };
    }

    if (pid === 'easyimage') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      const parts: http.MultiFormData[] = [
        { name: 'token', contentType: 'text/plain', data: cfg.token },
        { name: 'image', contentType: mime, remoteFileName: fileName, data: data }
      ];
      const res = await this.rawMultipart(`${cfg.siteUrl}/api/index.php`, headers, parts);
      this.assertOk(res, 'EasyImage 上传失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      if (String(root['result'] ?? '') !== 'success') {
        throw new Error(String(root['message'] ?? `EasyImage 拒绝上传 (${root['code'] ?? ''})`));
      }
      const url = String(root['url'] ?? '');
      if (url.length === 0) {
        throw new Error('EasyImage 未返回图片链接');
      }
      return {
        id: String(root['id'] ?? root['srcName'] ?? url),
        fileName: String(root['srcName'] ?? fileName),
        url: url,
        sizeBytes: sizeBytes,
        uploadTime: '刚刚',
        deleteToken: ''
      };
    }

    if (pid === 'smms') {
      const headers: Record<string, string> = {};
      headers['Accept'] = 'application/json';
      headers['Authorization'] = cfg.token;
      const parts: http.MultiFormData[] = [{
        name: 'smfile',
        contentType: mime,
        remoteFileName: fileName,
        data: data
      }];
      const res = await this.rawMultipart('https://sm.ms/api/v2/upload', headers, parts);
      this.assertOk(res, 'SM.MS 上传失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      const d = root['data'] as Record<string, Object> | undefined;
      if (root['success'] === false) {
        const repeated = String(root['images'] ?? (d ? d['url'] ?? '' : ''));
        if (String(root['code'] ?? '') === 'image_repeated' && repeated.length > 0) {
          return {
            id: repeated,
            fileName: fileName,
            url: repeated,
            sizeBytes: sizeBytes,
            uploadTime: '已存在',
            deleteToken: ''
          };
        }
        throw new Error(String(root['message'] ?? 'SM.MS 拒绝上传'));
      }
      const url = d ? String(d['url'] ?? '') : '';
      if (url.length === 0) {
        throw new Error('SM.MS 未返回图片链接');
      }
      const hash = d ? String(d['hash'] ?? '') : '';
      return {
        id: hash || url,
        fileName: d ? String(d['filename'] ?? fileName) : fileName,
        url: url,
        sizeBytes: d && d['size'] ? Number(d['size']) : sizeBytes,
        uploadTime: '刚刚',
        deleteToken: hash
      };
    }

    if (pid === 'imgbb') {
      const headers: Record<string, string> = {};
      const parts: http.MultiFormData[] = [
        { name: 'name', contentType: 'text/plain', data: fileName },
        { name: 'image', contentType: mime, remoteFileName: fileName, data: data }
      ];
      const url = `https://api.imgbb.com/1/upload?key=${encodeURIComponent(cfg.token)}`;
      const res = await this.rawMultipart(url, headers, parts);
      this.assertOk(res, 'imgbb 上传失败');
      const root = JSON.parse(res.body) as Record<string, Object>;
      const d = root['data'] as Record<string, Object> | undefined;
      const link = d ? String(d['url'] ?? d['display_url'] ?? '') : '';
      if (link.length === 0) {
        throw new Error('imgbb 未返回图片链接');
      }
      return {
        id: d ? String(d['id'] ?? link) : link,
        fileName: d ? String(d['title'] ?? fileName) : fileName,
        url: link,
        sizeBytes: d && d['size'] ? Number(d['size']) : sizeBytes,
        uploadTime: '刚刚',
        deleteToken: ''
      };
    }

    // Custom uploader
    const headers: Record<string, string> = {};
    headers['Accept'] = 'application/json';
    if (cfg.custom.headerName.length > 0) {
      headers[cfg.custom.headerName] = cfg.custom.headerValue;
    }
    const parts: http.MultiFormData[] = [];
    const lines = cfg.custom.formFields.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      const eq = line.indexOf('=');
      if (eq > 0) {
        const k = line.slice(0, eq).trim();
        const v = line.slice(eq + 1).trim();
        if (k.length > 0) {
          parts.push({ name: k, contentType: 'text/plain', data: v });
        }
      }
    }
    parts.push({
      name: cfg.custom.fileField || 'file',
      contentType: mime,
      remoteFileName: fileName,
      data: data
    });

    const res = await this.rawMultipart(cfg.siteUrl, headers, parts);
    this.assertOk(res, '自定义图床上传失败');
    const parsed: Object = JSON.parse(res.body) as Object;
    const rawLink = this.readJsonPath(parsed, cfg.custom.urlPath);
    if (rawLink.length === 0) {
      throw new Error(`未在路径「${cfg.custom.urlPath}」找到图片链接，返回：${res.body.slice(0, 120)}`);
    }
    const finalUrl = this.applyPrefix(rawLink, cfg.custom.urlPrefix);
    return {
      id: finalUrl,
      fileName: fileName,
      url: finalUrl,
      sizeBytes: sizeBytes,
      uploadTime: '刚刚',
      deleteToken: ''
    };
  }

  private readJsonPath(root: Object, path: string): string {
    const segs = path.trim().split('.');
    let cur: Object | undefined = root;
    for (let i = 0; i < segs.length; i++) {
      if (cur === undefined || cur === null) {
        return '';
      }
      const seg = segs[i].trim();
      if (seg.length === 0) {
        continue;
      }
      if (Array.isArray(cur)) {
        const idx = parseInt(seg, 10);
        if (isNaN(idx) || idx < 0 || idx >= cur.length) {
          return '';
        }
        cur = cur[idx] as Object;
      } else {
        const rec = cur as Record<string, Object>;
        cur = rec[seg];
      }
    }
    return typeof cur === 'string' ? cur.trim() : '';
  }

  private applyPrefix(link: string, prefix: string): string {
    if (prefix.length === 0 || link.startsWith('http://') || link.startsWith('https://')) {
      return link;
    }
    return `${prefix.replace(/\/+$/, '')}/${link.replace(/^\/+/, '')}`;
  }

  private asBearer(token: string): string {
    const t = token.trim();
    return t.toLowerCase().startsWith('bearer ') ? t : `Bearer ${t}`;
  }

  private guessMimeType(fileName: string): string {
    const lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.gif')) {
      return 'image/gif';
    }
    return 'image/jpeg';
  }

  private assertOk(res: RawHttpResult, fallbackMsg: string): void {
    if (res.statusCode === 401 || res.statusCode === 403) {
      throw new Error(`认证失败 (HTTP ${res.statusCode})，请检查 API Key 或重新同步密钥`);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw new Error(`${fallbackMsg} (HTTP ${res.statusCode})`);
    }
  }

  private splitCombinedSetCookie(header: string): string[] {
    const result: string[] = [];
    let start = 0;
    let i = 0;
    while (i < header.length) {
      if (header.charAt(i) === ',') {
        const rest = header.slice(i + 1);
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

  private collectCookies(setCookies: string[], jar: Map<string, string>): void {
    for (let i = 0; i < setCookies.length; i++) {
      const parts = this.splitCombinedSetCookie(setCookies[i]);
      for (let p = 0; p < parts.length; p++) {
        const firstPart = parts[p].split(';')[0].trim();
        const eq = firstPart.indexOf('=');
        if (eq > 0) {
          const k = firstPart.slice(0, eq).trim();
          const v = firstPart.slice(eq + 1).trim();
          if (k.length > 0) {
            jar.set(k, v);
          }
        }
      }
    }
  }

  private formatCookieHeader(jar: Map<string, string>): string {
    const out: string[] = [];
    jar.forEach((v: string, k: string) => {
      out.push(`${k}=${v}`);
    });
    return out.join('; ');
  }

  private rawRequest(
    url: string,
    method: http.RequestMethod,
    headers: Record<string, string>,
    body?: string
  ): Promise<RawHttpResult> {
    return new Promise<RawHttpResult>((resolve, reject) => {
      const req = http.createHttp();
      const opts: http.HttpRequestOptions = {
        method: method,
        header: headers,
        connectTimeout: 20000,
        readTimeout: 25000,
        usingCache: false,
        expectDataType: http.HttpDataType.STRING
      };
      if (body !== undefined && body.length > 0) {
        opts.extraData = body;
      }
      req.request(url, opts, (err: BusinessError, data: http.HttpResponse) => {
        req.destroy();
        if (err) {
          reject(new Error(`网络错误: ${err.message || err.code}`));
          return;
        }
        resolve(this.extractHttpResult(data));
      });
    });
  }

  private rawMultipart(
    url: string,
    headers: Record<string, string>,
    parts: http.MultiFormData[]
  ): Promise<RawHttpResult> {
    return new Promise<RawHttpResult>((resolve, reject) => {
      const req = http.createHttp();
      const merged: Record<string, string> = {};
      const keys = Object.keys(headers);
      for (let i = 0; i < keys.length; i++) {
        merged[keys[i]] = headers[keys[i]];
      }
      merged['Content-Type'] = 'multipart/form-data';

      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: merged,
        multiFormDataList: parts,
        connectTimeout: 30000,
        readTimeout: 60000,
        usingCache: false,
        expectDataType: http.HttpDataType.STRING
      };
      req.request(url, opts, (err: BusinessError, data: http.HttpResponse) => {
        req.destroy();
        if (err) {
          reject(new Error(`上传失败: ${err.message || err.code}`));
          return;
        }
        resolve(this.extractHttpResult(data));
      });
    });
  }

  private extractHttpResult(data: http.HttpResponse): RawHttpResult {
    const setCookies: string[] = [];
    if (data.header) {
      try {
        const rec = data.header as Record<string, Object>;
        const keys = Object.keys(rec);
        for (let i = 0; i < keys.length; i++) {
          if (keys[i].toLowerCase() === 'set-cookie') {
            const v = rec[keys[i]];
            if (Array.isArray(v)) {
              for (let j = 0; j < v.length; j++) {
                setCookies.push(String(v[j]));
              }
            } else if (v !== undefined && v !== null) {
              setCookies.push(String(v));
            }
          }
        }
      } catch (_e) {
        // ignore
      }
    }
    const text = typeof data.result === 'string'
      ? data.result
      : (data.result ? JSON.stringify(data.result) : '');
    return {
      statusCode: data.responseCode,
      body: text,
      setCookies: setCookies
    };
  }
}
