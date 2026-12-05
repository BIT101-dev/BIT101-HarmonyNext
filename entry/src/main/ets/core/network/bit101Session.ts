// 引用基础类（注意路径，假设类定义在同级目录的 RcpSession.ts 或 rcpSession.ts 中）
// 如果你的文件名是小写 rcpSession.ts，请保持 import { RcpSession } from './rcpSession';
// entry/src/main/ets/core/network/bit101Session.ts
import { RcpSession, RcpSessionOptions, RcpRequestOptions, RcpResponseData } from './rcpSession';
import { TokenStore } from '../../services/storage/tokenStore';
import { captureCommunityRequest, isCommunityRequestUrl, refreshRejectedCookie } from './AuthRetryHook';
import { authenticationSession } from '../../services/auth/AuthenticationSession';

// 生产环境地址
export const RCP_BASE_URL = 'https://bit101.flwfdd.xyz';

export interface Bit101CookieStore {
  getFakeCookie(): Promise<string | null>;
}

/**
 * 继承 RcpSession，专门用于 BIT101 业务
 * 作用：自动拦截请求，注入 fake-cookie
 */
export class Bit101Client extends RcpSession {
  constructor(options?: RcpSessionOptions, private tokenStore: Bit101CookieStore = new TokenStore()) {
    super(options);
  }

  async fetch(
    method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'HEAD' | 'OPTIONS' | 'PATCH',
    url: string,
    options?: RcpRequestOptions & { body?: any }
  ): Promise<RcpResponseData> {

    const finalUrl = this.buildUrl(url);
    const headers: Record<string, string> = { ...options?.headers };
    const fakeCookie = isCommunityRequestUrl(finalUrl) ? await this.tokenStore.getFakeCookie() : null;
    if (fakeCookie) headers['fake-cookie'] = fakeCookie;
    const snapshot = await captureCommunityRequest(finalUrl, headers['fake-cookie']);
    const request = { ...options, headers };
    // RcpSession consumes the response and closes its transport before recovery.
    const response = await this.fetchOnce(method, url, request);
    if (response.statusCode !== 401 || !snapshot) return response;
    const cookie = await refreshRejectedCookie(snapshot);
    if (!cookie || snapshot.revision !== authenticationSession.current()) return response;
    return this.fetchOnce(method, url, { ...request, headers: { ...headers, 'fake-cookie': cookie } });
  }

  protected async fetchOnce(
    method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'HEAD' | 'OPTIONS' | 'PATCH',
    url: string, options?: RcpRequestOptions & { body?: any }
  ): Promise<RcpResponseData> {
    return super.fetch(method, url, options);
  }
  async put(url: string, options?: RcpRequestOptions & { body?: any }): Promise<RcpResponseData> {
    return this.fetch('PUT', url, options);
  }
}

// 导出这个专用的实例
export const bit101Session = new Bit101Client({
  baseUrl: RCP_BASE_URL,
  debug: true, // 开发时开启
  timeoutMs: 10000,
  defaultHeaders: {
    'Accept': 'application/json',
    'User-Agent': 'BIT101 HarmonyOS/1.0'
  }
});
