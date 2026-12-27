export type SiteErrorKind =
  | 'cloudflare'
  | 'login_required'
  | 'session_unrecognised'
  | 'level_required'
  | 'private_post'
  | 'query_too_short'
  | 'rate_limited'
  | 'network'
  | 'http'
  | 'unparsable'
  | 'unknown';

export class SiteException extends Error {
  readonly kind: SiteErrorKind;
  readonly detail: string;
  readonly statusCode: number;
  readonly requiredLevel: number;
  readonly challengeUrl: string;

  constructor(
    kind: SiteErrorKind,
    detail: string = '',
    statusCode: number = 0,
    requiredLevel: number = 0,
    challengeUrl: string = ''
  ) {
    super(detail.length > 0 ? detail : kind);
    this.name = 'SiteException';
    this.kind = kind;
    this.detail = detail;
    this.statusCode = statusCode;
    this.requiredLevel = requiredLevel;
    this.challengeUrl = challengeUrl;
  }

  static toUserMessage(error: Object | Error | string | null | undefined): string {
    if (error instanceof SiteException) {
      if (error.detail.length > 0 && (error.kind === 'unknown' || error.kind === 'rate_limited')) {
        return error.detail;
      }
      switch (error.kind) {
        case 'cloudflare':
          return '需要进行 Cloudflare 安全验证';
        case 'login_required':
          return '该内容需要登录 NodeSeek 账号后查看';
        case 'session_unrecognised':
          return '登录会话未能识别，请重试或重新登录';
        case 'level_required':
          return error.requiredLevel > 0
            ? `查看本帖需要 Lv${error.requiredLevel} 及以上权限`
            : '您的账号等级不足，暂时无法查看本帖';
        case 'private_post':
          return '本帖已被作者设为私有，无法查看';
        case 'query_too_short':
          return '搜索关键词太短，请至少输入 2 个字符';
        case 'rate_limited':
          return '操作过于频繁（站点限制 2 秒一次），请稍后再试';
        case 'network':
          return error.detail.length > 0 ? `网络连接失败：${error.detail}` : '网络连接失败，请检查网络或代理设置';
        case 'http':
          return error.detail.length > 0
            ? `服务器返回错误 (${error.statusCode})：${error.detail}`
            : `服务器返回异常状态码 HTTP ${error.statusCode}`;
        case 'unparsable':
          return '页面内容解析失败，可能是站点模板变更或返回了非预期页面';
        default:
          return error.detail.length > 0 ? error.detail : '请求失败，请稍后重试';
      }
    }
    if (error instanceof Error) {
      return error.message || '操作失败';
    }
    return String(error ?? '未知错误');
  }
}
