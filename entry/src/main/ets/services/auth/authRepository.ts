// entry/src/main/ets/services/auth/authRepository.ts
import { HttpClient, ApiError, HttpRequest, HttpResponse } from '../../core/network/httpClient';
import { encryptPassword } from './encryptPassword';
import { TokenStore } from '../storage/tokenStore';
import { md5HexLower } from './encryptPassword';
import { globalSmsChallengeCoordinator, SmsCodeHandler } from './SmsChallengeCoordinator';
import { AuthFlowError } from './AuthFailure';

interface Bit101LoginResp { fake_cookie?: string }


export interface InitVerifyResp {
  captcha?: string;   // 可为空串
  cookie: string;     // REQUIRED
  salt: string;       // REQUIRED
  execution: string;  // REQUIRED
}
export interface VerifyPayload {
  isActive?: () => boolean;
  sid: string;
  salt: string;
  password: string;   // encrypted Base64
  execution: string;
  cookie: string;
  captcha: string;    // 可为空串
}
export interface VerifyResult {
  ok: boolean;
  status: number;
  body: Record<string, unknown> | string;
  setCookie?: string;
  sessionCookie?: string;
}

function readVerifyField(body: Record<string, unknown> | string, key: string): string {
  if (typeof body !== 'object' || body === null) return '';
  const value = (body as Record<string, unknown>)[key];
  return value === undefined || value === null ? '' : String(value);
}

export interface AuthRepositoryOptions {
  smsCodeHandler?: SmsCodeHandler;
  baseUrl?: string; // 默认生产地址
  userAgent?: string;
  http?: AuthHttpSource;
}

export interface AuthHttpSource {
  request<T>(req: HttpRequest): Promise<HttpResponse<T>>;
}

export class AuthRepository {
  private smsCodeHandler: SmsCodeHandler;
  private http: AuthHttpSource;
  private tokenStore: TokenStore;

  constructor(opts?: AuthRepositoryOptions) {
    this.smsCodeHandler = opts?.smsCodeHandler ?? globalSmsChallengeCoordinator.createHandler();
    const baseUrl = (opts?.baseUrl ?? 'https://bit101.flwfdd.xyz').replace(/\/$/, '');
    const headers: Record<string, string> = {
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'User-Agent': opts?.userAgent ?? 'BIT101 HarmonyOS/1.0 (ArkTS)',
      'Origin': baseUrl,
      'Referer': baseUrl + '/',
    };
    this.http = opts?.http ?? new HttpClient(baseUrl, headers);
    this.tokenStore = new TokenStore();
  }
  // 登录 BIT101 侧（md5 小写）
  async loginBit101(params: { sid: string; password: string }): Promise<string> {
    const fake = await this.requestBit101Login(params);
    await this.tokenStore.saveFakeCookie(fake);
    return fake;
  }

  async loginBit101Staged(params: { sid: string; password: string }): Promise<string> {
    return await this.requestBit101Login(params);
  }

  async loginBit101DigestStaged(sid: string, digest: string): Promise<string> {
    if (!sid.trim() || !/^[a-f0-9]{32}$/.test(digest)) throw new Error('社区密码摘要格式异常');
    return await this.requestBit101Digest(sid.trim(), digest);
  }

  /** The server issues fake_cookie through /user/register after WebVPN verification. */
  async registerBit101Staged(
    params: { password: string },
    verify: VerifyResult,
  ): Promise<string> {
    const token = readVerifyField(verify.body, 'token');
    const code = readVerifyField(verify.body, 'code');
    if (!verify.ok || !token || !code) throw new Error('BIT101 register: verify token/code missing');
    const res = await this.http.request<Bit101LoginResp>({
      url: '/user/register',
      method: 'POST',
      json: {
        password: md5HexLower(params.password || ''),
        token,
        code,
        login_mode: true,
      },
    });
    const body: any = typeof res.data === 'object' ? res.data : JSON.parse(res.text);
    const fake = body?.fake_cookie ?? body?.fakeCookie ?? body?.data?.fake_cookie ?? body?.data?.fakeCookie;
    if (typeof fake !== 'string' || fake.trim().length === 0) throw new Error('BIT101 register: fake_cookie missing');
    return fake;
  }

  async registerBit101(params: { password: string }, verify: VerifyResult): Promise<string> {
    const fake = await this.registerBit101Staged(params, verify);
    await this.tokenStore.saveFakeCookie(fake);
    return fake;
  }

  private async requestBit101Login(params: { sid: string; password: string }): Promise<string> {
    const sid = params.sid?.trim();
    const pwdMd5 = md5HexLower(params.password || '');
    if (!sid || !params.password) throw new Error('sid & password required');
    return await this.requestBit101Digest(sid, pwdMd5);
  }

  private async requestBit101Digest(sid: string, pwdMd5: string): Promise<string> {

    const res = await this.http.request<Bit101LoginResp>({
      url: '/user/login',
      method: 'POST',
      json: { sid, password: pwdMd5 }
    });

    // 兼容 {fake_cookie:""} 或 {data:{fake_cookie:""}}
    const body: any = typeof res.data === 'object' ? res.data : JSON.parse(res.text);
    const fake = body?.fake_cookie ?? body?.data?.fake_cookie;
    if (typeof fake !== 'string' || !fake.trim()) throw new Error('BIT101 login: fake_cookie missing');
    return fake;
  }


  // Step 1
  async initVerify(sid: string): Promise<InitVerifyResp> {
    if (!sid) throw new Error('sid required');
    const res = await this.http.request<{ salt: string; execution: string; captcha?: string; cookie?: string } | string>({
      url: '/user/webvpn_verify_init',
      method: 'POST',
      json: { sid },
    });

    if (typeof res.data !== 'object' || res.data === null) {
      throw new ApiError('initVerify: invalid json', res.status, res.text);
    }

    const obj: any = res.data;
    const salt = String(obj.salt || '');
    const execution = String(obj.execution || '');
    const captcha = obj.captcha !== undefined && obj.captcha !== null ? String(obj.captcha) : '';
    let cookie = obj.cookie ? String(obj.cookie) : '';

    // 从响应头兜底
    const sc = (res.headers['set-cookie'] || res.headers['Set-Cookie']) as any;
    if (!cookie && sc) cookie = Array.isArray(sc) ? sc.join('; ') : String(sc);

    if (!salt || !execution || !cookie) {
      throw new ApiError('initVerify: missing fields', res.status, res.text);
    }

    return { captcha, cookie, salt, execution };
  }

  // Step 2
  async verify(payload: VerifyPayload): Promise<VerifyResult> {
    const assertActive = (): void => {
      if (payload.isActive && !payload.isActive()) throw new Error('Authentication no longer active');
    };
    assertActive();
    const headers: Record<string, string> = { Cookie: payload.cookie };

    let res: HttpResponse<Object>;
    try {
      res = await this.http.request<Object>({
        url: '/user/webvpn_verify',
        method: 'POST',
        headers,
        json: {
          sid: payload.sid,
          salt: payload.salt,
          password: payload.password,
          execution: payload.execution,
          cookie: payload.cookie,
          captcha: payload.captcha ?? '',
        }
      });
    } catch (error) {
      if (!(error instanceof ApiError) || error.status !== 409) throw error;
      let challenge: string = '';
      let maskedPhone: string = '';
      try {
        const body = JSON.parse(error.bodyText ?? '') as { challenge?: string; masked_phone?: string };
        if (typeof body.challenge === 'string') challenge = body.challenge;
        if (typeof body.masked_phone === 'string' && /^[0-9*+ -]{3,32}$/.test(body.masked_phone) &&
          body.masked_phone.includes('*')) maskedPhone = body.masked_phone;
      } catch (_) { /* Reject malformed challenges without requesting input. */ }
      if (!challenge.trim()) throw new Error('短信验证响应缺少必要参数');
      assertActive();
      const code = await this.smsCodeHandler({ phone: '', maskedPhone: maskedPhone || '绑定手机',
        purpose: 'community_identity' });
      assertActive();
      if (!code.trim()) throw new Error('短信验证码不能为空');
      try {
        res = await this.http.request<Object>({ url: '/user/webvpn_verify_sms', method: 'POST',
          json: { challenge, code: code.trim() } });
      } catch (smsError) {
        if (smsError instanceof ApiError) {
          let message: string = '';
          try { message = (JSON.parse(smsError.bodyText ?? '') as { msg?: string }).msg ?? ''; }
          catch (_) { /* Preserve unrecognized transport errors. */ }
          if (message === '短信验证码错误或已失效' || message === '短信验证已过期，请重新认证') {
            throw new AuthFlowError('sms_required', '短信验证码错误或已失效', smsError);
          }
        }
        throw smsError;
      }
    }
    assertActive();

    // 解析 set-cookie
    const sc = (res.headers['set-cookie'] || res.headers['Set-Cookie']) as any;
    let setCookieStr = '';
    if (Array.isArray(sc)) setCookieStr = sc.join('; ');
    else if (sc) setCookieStr = String(sc);

    return {
      ok: res.status >= 200 && res.status < 300,
      status: res.status,
      body: (typeof res.data === 'undefined') ? res.text : (res.data as any),
      setCookie: setCookieStr || undefined,
    };
  }

  // 封装的高阶登录：init → encrypt → verify → 保存会话（若后端返回 token）
  async loginViaWebVpnVerify(params: { sid: string; password: string; captcha?: string; isActive?: () => boolean }): Promise<VerifyResult> {
    return await this.loginViaWebVpnVerifyInternal(params, true);
  }

  async loginViaWebVpnVerifyStaged(params: { sid: string; password: string; captcha?: string; isActive?: () => boolean }): Promise<VerifyResult> {
    return await this.loginViaWebVpnVerifyInternal(params, false);
  }

  private async loginViaWebVpnVerifyInternal(
    params: { sid: string; password: string; captcha?: string; isActive?: () => boolean },
    persist: boolean,
  ): Promise<VerifyResult> {
    const { sid, password } = params;
    if (!sid || !password) throw new Error('sid & password required');

    const init = await this.initVerify(sid);
    if (params.isActive && !params.isActive()) throw new Error('Authentication no longer active');
    const encrypted = encryptPassword(password, init.salt);
    const ret = await this.verify({
      sid,
      salt: init.salt,
      password: encrypted,
      execution: init.execution,
      cookie: init.cookie,
      captcha: params.captcha ?? init.captcha ?? '',
      isActive: params.isActive,
    });

    // ☆ 只有 verify ok 才把 init.cookie 作为生效 cookie 落盘
    ret.sessionCookie = readVerifyField(ret.body, 'webvpn_cookie') || init.cookie;
    if (persist && ret.ok && ret.sessionCookie) {
      await this.tokenStore.saveWebvpnCookie(ret.sessionCookie);
    }

    // （可选）保存业务 token/user
    // （可选）保存业务 token/user
    try {
      const body = ret.body as any;
      const token = body?.token || body?.data?.token;
      let user = body?.user || body?.data?.user;

      // ⭐ 确保 user 里有 sid 字段
      if (user && typeof user === 'object' && !(user as any).sid) {
        (user as any).sid = sid;
      }

      if (persist && token) await this.tokenStore.saveToken(token);
      if (persist && user) await this.tokenStore.saveUserInfo(user);
    } catch {}


    return ret;
  }


  async getAccessToken(): Promise<string | null> {
    return this.tokenStore.getToken();
  }

  async logout(): Promise<void> {
    await this.tokenStore.clear();
  }
  // 一键登录两个系统：先 BIT101，再 WebVPN（或反过来也可以）
  // 返回对象里带上两枚 cookie 以便 UI/调试
  async loginBoth(params: { sid: string; password: string; captcha?: string }):
    Promise<{ bit101FakeCookie: string; webvpnCookie: string; webvpn: VerifyResult }> {

    const webvpn = await this.loginViaWebVpnVerify(params);
    if (!webvpn.ok) throw new ApiError('WebVPN verification failed', webvpn.status);
    const fake = await this.registerBit101(params, webvpn);

    // 从 Store 里拿最终写入的 cookie（确保 verify 成功后才有意义）
    const webvpnCookie = (await this.tokenStore.getWebvpnCookie()) || '';

    return { bit101FakeCookie: fake, webvpnCookie, webvpn };
  }
  async getSessionCookies(): Promise<{ fakeCookie: string | null; webvpnCookie: string | null }> {
    return {
      fakeCookie: await this.tokenStore.getFakeCookie(),
      webvpnCookie: await this.tokenStore.getWebvpnCookie()
    };
  }


}
