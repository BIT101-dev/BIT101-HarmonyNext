import type { RcpResponseData } from '../../core/network/rcpSession';

export type TeachingCenterFailure = 'session_expired' | 'access_denied' | 'referer' | 'http' | 'business' | 'format' | 'connection';

export class TeachingCenterError extends Error {
  readonly kind: TeachingCenterFailure;
  readonly status?: number;
  constructor(kind: TeachingCenterFailure, message: string, status?: number) {
    super(message); this.name = 'TeachingCenterError'; this.kind = kind; this.status = status;
  }
}

export function isSchoolLoginUrl(value: string): boolean {
  const match = /^https?:\/\/([^/?#]+)([^?#]*)/i.exec(value);
  if (!match) return false;
  const host = match[1].toLowerCase();
  const path = match[2].toLowerCase();
  return host === 'sso.bit.edu.cn' || /\/(?:cas|auth-protocol-core)\/login\/?$/.test(path) ||
    (host === 'webvpn.bit.edu.cn' && path === '/login');
}

function header(response: RcpResponseData, name: string): string {
  const key = Object.keys(response.headers).find(key => key.toLowerCase() === name);
  if (!key) return '';
  const value = response.headers[key];
  return Array.isArray(value) ? String(value[0] ?? '') : String(value ?? '');
}

function primitive(obj: any, name: string): string {
  const key = Object.keys(obj).find(key => key.toLowerCase() === name);
  const value = key ? obj[key] : undefined;
  return typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean' ? String(value).trim() : '';
}

/** Inspect response containers only; course records can legitimately have code/message fields. */
function checkBusiness(value: any, depth: number = 0): void {
  if (!value || typeof value !== 'object' || Array.isArray(value) || depth > 16) return;
  const explicit = primitive(value, 'error');
  const message = explicit || primitive(value, 'msg') || primitive(value, 'message');
  if (/无权访问|没有权限|权限不足|access denied|permission denied/i.test(message)) {
    throw new TeachingCenterError('access_denied', '学校教务服务返回无权访问，请通过学校官方课表入口确认权限');
  }
  if (/会话.*(?:过期|失效)|session expired|invalid session/i.test(message) ||
    ['未登录', '请先登录', '用户未登录'].includes(message)) {
    throw new TeachingCenterError('session_expired', '教学中心会话已失效，请重新连接校园账号');
  }
  const success = primitive(value, 'success').toLowerCase();
  const code = primitive(value, 'code');
  if (explicit || success === 'false' || (success !== 'true' &&
    (/失败|错误|异常|未发布|无效|不可用|failed|failure|error|invalid|unavailable/i.test(message) ||
      (code !== '' && /^-?\d+$/.test(code) && ![0, 1, 200].includes(Number(code)))))) {
    // Do not echo server data, HTML or account details into logs and UI.
    throw new TeachingCenterError('business', /未发布/.test(message) ? '学校尚未发布所查询的数据，请稍后重试' :
      /不可用|unavailable/i.test(message) ? '教学中心业务暂不可用，请稍后重试' : '教学中心业务请求失败，请稍后重试');
  }
  for (const key of Object.keys(value)) {
    if (!['rows', 'items', 'records', 'courses', 'list'].includes(key.toLowerCase())) checkBusiness(value[key], depth + 1);
  }
}

export function validateTeachingCenter(response: RcpResponseData): void {
  const text = (response.bodyText || '').slice(0, 16384);
  if (/Illegal refferer|Illegal referer|此页面不能跨域访问/i.test(text)) {
    throw new TeachingCenterError('referer', '教学中心页面来源校验失败，请重试');
  }
  const html = /<html\b|<!doctype html/i.test(text);
  if (html && /无权访问|没有权限|权限不足|access denied|permission denied/i.test(text)) {
    throw new TeachingCenterError('access_denied', '学校教务服务返回无权访问，请通过学校官方课表入口确认权限');
  }
  if (response.statusCode === 401 || response.statusCode === 403) {
    try { checkBusiness(JSON.parse(response.bodyText)); } catch (error) {
      if (error instanceof TeachingCenterError && error.kind === 'access_denied') throw error;
    }
    throw new TeachingCenterError('session_expired', '教学中心会话已失效，请重新连接校园账号', response.statusCode);
  }
  // Server/gateway errors must never trigger password authentication.
  if (response.statusCode >= 500) throw new TeachingCenterError('http', '教学中心接口返回 HTTP ' + response.statusCode, response.statusCode);
  const effective = String(response.effectiveUrl ?? '');
  const location = header(response, 'location');
  if (isSchoolLoginUrl(effective) || isSchoolLoginUrl(location) ||
    /^\/(?:cas\/login|auth-protocol-core\/login)(?:[?#]|$)/i.test(location) ||
    (location.split('?')[0] === '/login' && /^https:\/\/webvpn\.bit\.edu\.cn(?:[/:]|$)/i.test(effective)) ||
    (html && /统一身份认证|用户名密码|cas\/login|login-page-flowkey|normalLoginForm/i.test(text))) {
    throw new TeachingCenterError('session_expired', '教学中心会话已失效，请重新连接校园账号');
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw new TeachingCenterError('http', '教学中心接口返回 HTTP ' + response.statusCode, response.statusCode);
  }
}

export function teachingCenterJson<T>(response: RcpResponseData): T {
  validateTeachingCenter(response);
  let parsed: any;
  try { parsed = JSON.parse(response.bodyText); } catch (_) {
    throw new TeachingCenterError('format', '教学中心返回了无法识别的数据，请稍后重试');
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new TeachingCenterError('format', '教学中心返回了无法识别的数据，请稍后重试');
  }
  checkBusiness(parsed);
  return parsed as T;
}

export function requireTeachingCenterRows<T>(rows: T[] | undefined): T[] {
  if (!Array.isArray(rows)) throw new TeachingCenterError('format', '教学中心响应缺少结果列表，请稍后重试');
  return rows;
}
