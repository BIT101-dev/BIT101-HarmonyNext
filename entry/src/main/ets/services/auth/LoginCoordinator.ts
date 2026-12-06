import type { CookieDump } from '../../core/network/cookieJar';
import { ApiError } from '../../core/network/httpClient';
import { Logger } from '../../utils/Logger';
import { AuthRepository, VerifyResult } from './authRepository';
import {
  Bit101LoginFlowParams,
  Bit101LoginFlowResult,
  loginBit101AndVerifyWebvpn,
} from './bit101LoginFlow';
import { AuthFlowError, classifyAuthFailure, toAuthFlowError } from './AuthFailure';
import { authenticationSession } from './AuthenticationSession';
import { commitSessionWrites } from './SessionCommit';
import { communityTokenExpiry, emptyCommunityRetryState } from './CommunitySessionPolicy';
import {
  BitSsoLoginMode,
  createBitSsoSessionAuto,
} from '../lexue/BitSsoAuto';
import BitSsoSession from '../lexue/BitSsoSession';
import { syncUserCalendar } from '../lexue/CalendarService';
import { LoginSessionState, TokenStore } from '../storage/tokenStore';
import { LexueCookieStore } from '../storage/LexueCookieStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import { prepareFreeClassroomSession } from '../jw/freeClassroomSession';
import {
  globalSmsChallengeCoordinator,
  SmsCodeHandler,
} from './SmsChallengeCoordinator';

export const LOGIN_WEBVPN_LEXUE_BASE =
  'https://webvpn.bit.edu.cn/https/77726476706e69737468656265737421fcf25989227e6a596a468ca88d1b203b';
export const LOGIN_WEBVPN_PORTAL_URL = 'https://webvpn.bit.edu.cn/';
export const LOGIN_INNER_LEXUE_BASE = 'https://lexue.bit.edu.cn';

export interface LoginCoordinatorSso {
  loginSchoolIdentity(username: string, password: string): Promise<void>;
  isIdentityVerified(): boolean;
  connectLexue(): Promise<void>;
  loginToLexue(username: string, password: string): Promise<void>;
  isFullyLoggedIn(): boolean;
  getCookieHeaderFor(url: string): string | undefined;
  getCookieDump(): CookieDump;
}

export interface LoginCoordinatorStage {
  username: string;
  mode: BitSsoLoginMode;
  webvpnCookie: string;
  lexueCookieDump: CookieDump;
}

export interface LoginCoordinatorDeps {
  loginBit101AndVerifyWebvpn(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult>;
  createBitSsoSessionAuto(): Promise<LoginCoordinatorSsoCreateResult>;
  assertAccount(username: string): Promise<void>;
  commitSchoolSession(stage: LoginCoordinatorStage): Promise<void>;
  saveLexueSession(mode: BitSsoLoginMode, dump: CookieDump): Promise<void>;
  commitCommunitySession(username: string, result: Bit101LoginFlowResult, identity?: boolean): Promise<void>;
  loginCommunityPassword(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult>;
  getCommunitySession(username: string): Promise<Bit101LoginFlowResult | null>;
  prepareFreeClassroomSession(
    username: string,
    password: string,
    mode: BitSsoLoginMode,
    isActive?: () => boolean,
  ): Promise<void>;
  syncUserCalendar(
    username: string,
    mode: BitSsoLoginMode,
    sso: LoginCoordinatorSso,
    isActive?: () => boolean,
  ): Promise<number>;
}

export interface LoginCoordinatorSsoCreateResult {
  mode: BitSsoLoginMode;
  sso: LoginCoordinatorSso;
}

export type LoginPath = 'school' | 'community_identity' | 'community_password';

export interface LoginCoordinatorParams {
  sid: string;
  password: string;
  captcha?: string;
  path?: LoginPath;
  connectCommunity?: boolean;
  onSchoolReady?: () => Promise<void>;
  onCommunityReady?: () => Promise<void>;
  passwordIsDigest?: boolean;
  isActive?: () => boolean;
}

export interface LoginCoordinatorResult {
  ok: boolean;
  bit101Ok: boolean;
  schoolOk: boolean;
  mode: BitSsoLoginMode;
  sso: LoginCoordinatorSso | null;
  bit101: Bit101LoginFlowResult | null;
  syncedCalendarCount: number;
  lexueOk?: boolean;
  teachingCenterOk?: boolean;
  warnings?: string[];
}

function asError(error: Object): Error {
  return error instanceof Error ? error : new Error(String(error));
}

function verificationFailure(verify: VerifyResult): AuthFlowError {
  const apiError = new ApiError(
    'BIT101 WebVPN verification failed',
    verify.status,
    typeof verify.body === 'string' ? verify.body : JSON.stringify(verify.body),
  );
  return new AuthFlowError(classifyAuthFailure(apiError), apiError.message, apiError);
}

class DefaultLoginCoordinatorDeps implements LoginCoordinatorDeps {
  private readonly auth: AuthRepository;
  private readonly tokenStore: TokenStore;
  private readonly debug: boolean;
  private readonly logger: Logger = new Logger('LoginCoordinator');
  private readonly smsCodeHandler: SmsCodeHandler;

  constructor(
    auth: AuthRepository,
    tokenStore: TokenStore,
    debug: boolean,
    smsCodeHandler: SmsCodeHandler,
  ) {
    this.auth = auth;
    this.tokenStore = tokenStore;
    this.debug = debug;
    this.smsCodeHandler = smsCodeHandler;
  }

  async loginBit101AndVerifyWebvpn(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    return await loginBit101AndVerifyWebvpn(this.auth, params, false);
  }

  async createBitSsoSessionAuto(): Promise<LoginCoordinatorSsoCreateResult> {
    return await createBitSsoSessionAuto({
      debug: this.debug,
      webvpnLexueBase: LOGIN_WEBVPN_LEXUE_BASE,
      persistCookies: false,
      smsCodeHandler: this.smsCodeHandler,
    });
  }

  async assertAccount(username: string): Promise<void> {
    const school = await this.tokenStore.getUsername();
    const community = await this.tokenStore.getCommunityUsername();
    if ((school && school !== username) || (community && community !== username)) {
      throw new AuthFlowError('interaction_cancelled', '请先退出当前账号，再切换学号');
    }
  }

  async getCommunitySession(username: string): Promise<Bit101LoginFlowResult | null> {
    if (await this.tokenStore.getCommunityUsername() !== username) return null;
    const cookie = await this.tokenStore.getFakeCookie();
    if (!cookie) return null;
    const expiresAt = communityTokenExpiry(cookie);
    if (expiresAt !== null && expiresAt <= Date.now() + 60000) return null;
    return { ok: true, fakeCookie: cookie, webvpn: { ok: true, status: 200, body: '' } };
  }

  async loginCommunityPassword(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    const cookie = params.passwordIsDigest
      ? await this.auth.loginBit101DigestStaged(params.sid, params.password)
      : await this.auth.loginBit101Staged(params);
    return { ok: true, fakeCookie: cookie, webvpn: { ok: true, status: 200, body: '' } };
  }

  async commitCommunitySession(username: string, result: Bit101LoginFlowResult, identity: boolean = true): Promise<void> {
    await this.assertAccount(username);
    const oldUsername = await this.tokenStore.getCommunityUsername();
    const oldCookie = await this.tokenStore.getFakeCookie();
    const oldToken = await this.tokenStore.getToken();
    const oldUser = await this.tokenStore.getUserInfo<Object>();
    const oldRetry = await this.tokenStore.getCommunityRetryState(username);
    const retry = emptyCommunityRetryState();
    retry.identityRetryAt = identity ? Date.now() + 86400000 : oldRetry.identityRetryAt;
    await commitSessionWrites([
      { apply: () => this.tokenStore.replaceCommunitySession(username, result.fakeCookie, null, null),
        restore: () => this.tokenStore.replaceCommunitySession(oldUsername, oldCookie, oldToken, oldUser) },
      { apply: () => this.tokenStore.saveCommunityRetryState(username, retry),
        restore: () => this.tokenStore.saveCommunityRetryState(username, oldRetry) },
    ], () => this.logger.error('Community login rollback failed'));
  }

  async commitSchoolSession(stage: LoginCoordinatorStage): Promise<void> {
    await this.assertAccount(stage.username);
    const previousTokens: LoginSessionState = await this.tokenStore.getLoginSessionState();
    const previousMode = await this.tokenStore.getSchoolLoginMode();
    const previousIdentity = await this.tokenStore.isSchoolIdentityVerified();
    const lexueStore = new LexueCookieStore(stage.mode);
    const schoolStore = new SchoolCookieStore(stage.mode);
    const previousLexue = await lexueStore.loadCookieDump();
    const previousSchool = await schoolStore.loadCookieDump();
    await commitSessionWrites([
      { apply: () => lexueStore.replaceCookieDump(stage.lexueCookieDump), restore: () => lexueStore.replaceCookieDump(previousLexue) },
      { apply: () => schoolStore.replaceCookieDump(stage.lexueCookieDump), restore: () => schoolStore.replaceCookieDump(previousSchool) },
      { apply: () => this.tokenStore.replaceSchoolSession(stage.username, stage.webvpnCookie, stage.mode),
        restore: () => this.tokenStore.replaceSchoolSession(previousTokens.username, previousTokens.webvpnCookie, previousMode, previousIdentity) },
    ], () => this.logger.error('School login rollback failed'));
  }

  async saveLexueSession(mode: BitSsoLoginMode, dump: CookieDump): Promise<void> {
    await new LexueCookieStore(mode).replaceCookieDump(dump);
  }

  async prepareFreeClassroomSession(
    username: string,
    password: string,
    mode: BitSsoLoginMode,
    isActive?: () => boolean,
  ): Promise<void> {
    await prepareFreeClassroomSession(username, password, mode, this.debug, () => {
      if (isActive && !isActive()) throw new AuthFlowError('interaction_cancelled', '校园会话已改变');
    });
  }

  async syncUserCalendar(
    username: string,
    mode: BitSsoLoginMode,
    sso: LoginCoordinatorSso,
    isActive?: () => boolean,
  ): Promise<number> {
    const baseUrl = mode === 'inner' ? LOGIN_INNER_LEXUE_BASE : LOGIN_WEBVPN_LEXUE_BASE;
    return await syncUserCalendar({
      sso: sso as BitSsoSession,
      username,
      webvpnLexueBase: baseUrl,
      isActive,
    });
  }

}

export class LoginCoordinator {
  private readonly deps: LoginCoordinatorDeps;
  private readonly logger: Logger = new Logger('LoginCoordinator');
  private inFlight: Promise<LoginCoordinatorResult> | null = null;
  private activeParams: LoginCoordinatorParams | null = null;
  private attempt: number = 0;

  cancel(): void { this.attempt += 1; }

  constructor(deps?: LoginCoordinatorDeps, allowInteractive: boolean = true) {
    this.deps = deps ?? new DefaultLoginCoordinatorDeps(
      new AuthRepository({ smsCodeHandler: globalSmsChallengeCoordinator.createHandler({
        allowInteractive, timeoutMs: 120000,
      }) }),
      new TokenStore(),
      false,
      globalSmsChallengeCoordinator.createHandler({
        allowInteractive,
        timeoutMs: 120000,
      }),
    );
  }

  async login(params: LoginCoordinatorParams): Promise<LoginCoordinatorResult> {
    if (this.inFlight !== null) {
      const active = this.activeParams;
      if (!active || active.sid.trim() !== params.sid.trim() || active.password !== params.password ||
        (active.path ?? 'school') !== (params.path ?? 'school') || active.captcha !== params.captcha ||
        active.passwordIsDigest !== params.passwordIsDigest || active.connectCommunity !== params.connectCommunity ||
        active.onSchoolReady !== params.onSchoolReady || active.onCommunityReady !== params.onCommunityReady ||
        active.isActive !== params.isActive) {
        throw new AuthFlowError('interaction_required', '另一个登录请求正在进行，请稍后重试');
      }
      return await this.inFlight;
    }
    this.activeParams = params;
    const operation: Promise<LoginCoordinatorResult> = this.performLogin(params);
    this.inFlight = operation;
    try {
      return await operation;
    } finally {
      if (this.inFlight === operation) {
        this.inFlight = null;
        this.activeParams = null;
      }
    }
  }

  private async performLogin(params: LoginCoordinatorParams): Promise<LoginCoordinatorResult> {
    const username = params.sid.trim();
    if (!username || !params.password) {
      throw new AuthFlowError('invalid_credentials', '请输入学号和密码');
    }
    const revision = authenticationSession.current();
    const attempt = ++this.attempt;
    const path = params.path ?? 'school';
    let schoolVersion = authenticationSession.domainVersion('school');
    let communityVersion = authenticationSession.domainVersion('community');
    const assertActive = (): void => {
      authenticationSession.assertCurrent(revision);
      const domain = path === 'school' ? 'school' : 'community';
      if (authenticationSession.domainVersion(domain) !== (domain === 'school' ? schoolVersion : communityVersion)) {
        throw new AuthFlowError('interaction_cancelled', '此登录已被新的会话替代');
      }
      if (params.isActive && !params.isActive()) throw new AuthFlowError('interaction_cancelled', '已停止自动登录');
      if (attempt !== this.attempt) throw new AuthFlowError('interaction_cancelled', '已取消登录');
    };
    const assertCommunity = (): void => {
      assertActive();
      if (communityVersion !== authenticationSession.domainVersion('community')) {
        throw new AuthFlowError('interaction_cancelled', '社区会话已更新');
      }
    };
    const normalized: Bit101LoginFlowParams = { sid: username, password: params.password,
      captcha: params.captcha, passwordIsDigest: params.passwordIsDigest,
      isActive: () => { assertActive(); return true; } };
    if (params.passwordIsDigest && path !== 'community_password') {
      throw new AuthFlowError('interaction_required', '此登录方式需要原始密码');
    }
    await this.deps.assertAccount(username);
    assertActive();

    if (path !== 'school') {
      try {
        const bit101 = path === 'community_password'
          ? await this.deps.loginCommunityPassword(normalized)
          : await this.deps.loginBit101AndVerifyWebvpn(normalized);
        assertActive();
        if (!bit101.ok || !bit101.fakeCookie) throw verificationFailure(bit101.webvpn);
        await authenticationSession.commit(revision, async () => {
          assertActive();
          await this.deps.commitCommunitySession(username, bit101, path === 'community_identity');
          communityVersion = authenticationSession.domainVersion('community');
          if (path === 'community_password' && params.onCommunityReady) await params.onCommunityReady();
          assertActive();
        });
        return { ok: true, bit101Ok: true, schoolOk: false, mode: 'inner', sso: null, bit101, syncedCalendarCount: 0 };
      } catch (error) { throw toAuthFlowError(asError(error as Object)); }
    }

    let created: LoginCoordinatorSsoCreateResult;
    try {
      created = await this.deps.createBitSsoSessionAuto();
      assertActive();
      await created.sso.loginSchoolIdentity(username, params.password);
      assertActive();
      if (!created.sso.isIdentityVerified()) {
        throw new AuthFlowError('server_transient', '学校身份暂时无法确认');
      }
      const webvpnCookie = created.mode === 'webvpn'
        ? created.sso.getCookieHeaderFor(LOGIN_WEBVPN_PORTAL_URL) ?? '' : '';
      const stage: LoginCoordinatorStage = {
        username, mode: created.mode, webvpnCookie,
        lexueCookieDump: created.sso.getCookieDump(),
      };
      await authenticationSession.commit(revision, async () => {
        assertActive();
        await this.deps.commitSchoolSession(stage);
        schoolVersion = authenticationSession.domainVersion('school');
      });
    } catch (error) { throw toAuthFlowError(asError(error as Object)); }

    // Persist the explicit school credential choice before optional community work.
    if (params.onSchoolReady) {
      await authenticationSession.commit(revision, async () => {
        assertActive();
        const onSchoolReady = params.onSchoolReady;
        if (onSchoolReady) await onSchoolReady();
        assertActive();
      });
    }
    let bit101: Bit101LoginFlowResult | null = null;
    if (params.connectCommunity !== false) {
      try {
        assertCommunity();
        bit101 = await this.deps.getCommunitySession(username);
        assertCommunity();
        const reused = bit101 !== null;
        if (!bit101) bit101 = await this.deps.loginBit101AndVerifyWebvpn({
          ...normalized, isActive: () => { assertCommunity(); return true; },
        });
        assertCommunity();
        if (!bit101.ok || !bit101.fakeCookie) throw verificationFailure(bit101.webvpn);
        const connected = bit101;
        if (!reused) await authenticationSession.commit(revision, async () => {
          assertCommunity();
          await this.deps.commitCommunitySession(username, connected);
          communityVersion = authenticationSession.domainVersion('community');
        });
      } catch (error) {
        bit101 = null;
        this.logger.warn('School login retained; community connection failed, kind=', classifyAuthFailure(asError(error as Object)));
      }
    }
    let syncedCalendarCount = 0;
    let teachingCenterOk = false;
    let lexueOk = false;
    const warnings: string[] = [];
    // Optional business work is skipped when the user has already entered campus.
    assertActive();
    try {
      await authenticationSession.commit(revision, async () => {
        assertActive();
        try { await this.deps.prepareFreeClassroomSession(username, params.password, created.mode,
          () => { assertActive(); return true; }); }
        finally { schoolVersion = authenticationSession.domainVersion('school'); }
      });
      teachingCenterOk = true;
    } catch (error) {
      warnings.push('校园身份已验证，教务暂不可用，可稍后重试');
      this.logger.warn('JXZX warmup failed without blocking school login');
    }
    assertActive();
    try {
      await created.sso.connectLexue();
      assertActive();
      await authenticationSession.commit(revision, async () => {
        assertActive();
        // Persist the upgraded Lexue session without replacing teaching-center cookies.
        try { await this.deps.saveLexueSession(created.mode, created.sso.getCookieDump()); }
        finally { schoolVersion = authenticationSession.domainVersion('school'); }
        lexueOk = true;
      });
      assertActive();
      syncedCalendarCount = await this.deps.syncUserCalendar(username, created.mode, created.sso, () => {
        try { assertActive(); return true; } catch (_) { return false; }
      });
    } catch (error) {
      warnings.push(lexueOk ? '乐学已连接，日历同步失败，可稍后重试' : '校园身份已验证，乐学暂不可用，可稍后重试');
      this.logger.warn('Calendar sync failed without blocking school login');
    }
    assertActive();
    return { ok: true, bit101Ok: bit101 !== null, schoolOk: true, mode: created.mode,
      sso: created.sso, bit101, syncedCalendarCount, lexueOk, teachingCenterOk, warnings };
  }
}
