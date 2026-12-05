import { ScheduleLocalStore } from '../schoolSchedule/ScheduleLocalStore';
import { createDdlDataRepository } from '../storage/DdlDataPlatform';
import { publishScheduleWidgets } from '../schoolSchedule/ScheduleWidgetPublisher';
import { TeachingCenterOperationError } from '../school/TeachingCenterRecovery';
import { TeachingCenterError } from '../school/TeachingCenterResponse';
import { ApiError, HttpClient } from '../../core/network/httpClient';
import { Logger } from '../../utils/Logger';
import { createBitSsoSessionAuto } from '../lexue/BitSsoAuto';
import { FreeClassroomRepository } from '../jw/freeClassroomRepository';
import { detectSchoolLoginMode } from '../school/SchoolNetworkProbe';
import type { SchoolLoginMode } from '../school/SchoolAuthTypes';
import { LexueCookieStore } from '../storage/LexueCookieStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import { TokenStore } from '../storage/tokenStore';
import { AuthFlowError, classifyAuthFailure } from './AuthFailure';
import { clearWebLoginData } from './WebLogout';
import { refreshSavedLogin } from './AutomaticLogin';
import { RefreshResult } from './LoginRefreshCoordinator';
import { authenticationSession } from './AuthenticationSession';
import { drainAuthenticationRefresh } from '../../core/network/AuthRetryHook';

const WEBVPN_LEXUE_BASE =
  'https://webvpn.bit.edu.cn/https/77726476706e69737468656265737421fcf25989227e6a596a468ca88d1b203b';

export interface LoginDomainHealth {
  ok: boolean;
  status?: LoginHealthStatus;
  message: string;
}

export type LoginHealthStatus = 'valid' | 'invalid' | 'unknown' | 'degraded';

export interface LoginHealthSummary {
  ok: boolean;
  statusText: string;
  toastText: string;
  detail: string;
  bit101: LoginDomainHealth;
  school: LoginDomainHealth;
  jxzx: LoginDomainHealth;
  lexue?: LoginDomainHealth;
}

export interface LoginHealthCheckOptions {
  clearWhenInvalid?: boolean;
}

interface HealthCheckOperation {
  revision: number;
  communityVersion: number;
  schoolVersion: number;
  result: Promise<LoginHealthSummary>;
}

function domainStatus(health: LoginDomainHealth): LoginHealthStatus {
  return health.status ?? (health.ok ? 'valid' : 'invalid');
}

export function shouldClearLoginDomain(health: LoginDomainHealth): boolean {
  return domainStatus(health) === 'invalid';
}

export type LoginRequiredOperation<T> = () => Promise<T>;
export type LoginRequiredHealthCheck = () => Promise<LoginHealthSummary>;
export type LoginHealthRequirement = 'all' | 'core' | 'jxzx';

function canRetryForRequirement(summary: LoginHealthSummary, requirement: LoginHealthRequirement): boolean {
  if (requirement === 'core') {
    return summary.school.ok && (summary.lexue?.ok ?? true);
  }
  if (requirement === 'jxzx') {
    return summary.school.ok && summary.jxzx.ok;
  }
  return summary.ok;
}

function failureMessageForRequirement(summary: LoginHealthSummary, requirement: LoginHealthRequirement): string {
  if (
    (requirement === 'all' && (domainStatus(summary.bit101) === 'unknown' ||
      domainStatus(summary.bit101) === 'degraded')) ||
    domainStatus(summary.school) === 'unknown' ||
    domainStatus(summary.school) === 'degraded'
  ) {
    return '网络异常，登录状态暂时无法确认';
  }
  if (requirement === 'jxzx' && summary.school.ok && !summary.jxzx.ok) {
    return '教务应用登录态不可用，请重新登录后再试';
  }
  if (requirement === 'core' && !summary.school.ok) {
    return '学校登录态不可用，请重新登录后再试';
  }
  if (requirement === 'core' && summary.lexue && !summary.lexue.ok) {
    return '乐学暂不可用，校园身份已保留，请稍后重试';
  }
  return 'check login failed';
}

export async function doOperationRequiresLogin<T>(
  operation: LoginRequiredOperation<T>,
  checkLogin: LoginRequiredHealthCheck,
  requirement: LoginHealthRequirement = 'all',
  refresh: () => Promise<RefreshResult> = refreshSavedLogin,
): Promise<T> {
  try {
    return await operation();
  } catch (error) {
    if (error instanceof TeachingCenterOperationError) throw error;
    if (error instanceof AuthFlowError) throw error;
    // Recognized teaching-center business/permission/format errors retain their
    // cause and cache; health checks cannot repair them by authenticating again.
    if (error instanceof TeachingCenterError && error.kind !== 'session_expired') throw error;
    let summary: LoginHealthSummary = await checkLogin();
    if (!canRetryForRequirement(summary, requirement) &&
      ((requirement === 'all' && summary.bit101.status === 'invalid') || summary.school.status === 'invalid' ||
        (requirement !== 'core' && summary.jxzx.status === 'invalid') ||
        (requirement === 'core' && summary.lexue?.status === 'invalid'))) {
      if (await refresh() === 'SUCCESS') summary = await checkLogin();
    }
    if (!canRetryForRequirement(summary, requirement)) {
      throw new Error(failureMessageForRequirement(summary, requirement));
    }
    return await operation();
  }
}

export function buildLoginHealthSummary(
  bit101: LoginDomainHealth,
  school: LoginDomainHealth,
  jxzx?: LoginDomainHealth,
  lexue?: LoginDomainHealth,
): LoginHealthSummary {
  const jxzxHealth: LoginDomainHealth = jxzx ?? {
    ok: true,
    message: '教务应用登录态有效',
  };
  const ok: boolean = bit101.ok && school.ok && jxzxHealth.ok && (lexue?.ok ?? true);
  const anyConnected: boolean = bit101.ok || school.ok;
  const coreUnknown: boolean =
    domainStatus(bit101) === 'unknown' ||
    domainStatus(bit101) === 'degraded' ||
    domainStatus(school) === 'unknown' ||
    domainStatus(school) === 'degraded';
  const detailParts: string[] = [];

  if (!bit101.ok && bit101.message.length > 0) {
    detailParts.push(bit101.message);
  }
  if (!school.ok && school.message.length > 0) {
    detailParts.push(school.message);
  }
  if (!jxzxHealth.ok && jxzxHealth.message.length > 0) {
    detailParts.push(jxzxHealth.message);
  }
  if (lexue && !lexue.ok && lexue.message) detailParts.push(lexue.message);

  return {
    ok,
    statusText: ok ? '已登录' : (anyConnected ? '部分异常' : (coreUnknown ? '状态未知' : '未登录')),
    toastText: ok
      ? '登录状态检查成功'
      : (
        anyConnected ? '已保留已连接账号，其他服务可稍后重试'
          : (coreUnknown ? '网络异常，登录状态未改变' : '登录状态检查失败')
      ),
    detail: detailParts.join('；'),
    bit101,
    school,
    jxzx: jxzxHealth,
    lexue,
  };
}

export class LoginHealthService {
  private static inFlight: HealthCheckOperation | null = null;
  private readonly logger = new Logger('LoginHealthService');
  private readonly store = new TokenStore();
  private readonly http: HttpClient;

  constructor(baseUrl: string = 'https://bit101.flwfdd.xyz') {
    this.http = new HttpClient(baseUrl, {
      'User-Agent': 'BIT101 HarmonyOS/1.0 (ArkTS)',
      'Accept-Language': 'zh-CN,zh;q=0.9',
    });
  }

  async checkLogin(options?: LoginHealthCheckOptions): Promise<LoginHealthSummary> {
    // Capture only after a pending session commit has finished. The queue is
    // released before waiting for network checks or a potential renewal.
    const operation = await authenticationSession.serialize(async (): Promise<HealthCheckOperation> => {
      const revision = authenticationSession.current();
      const communityVersion = authenticationSession.domainVersion('community');
      const schoolVersion = authenticationSession.domainVersion('school');
      const previous = LoginHealthService.inFlight;
      if (!previous || previous.revision !== revision || previous.communityVersion !== communityVersion ||
        previous.schoolVersion !== schoolVersion) {
        LoginHealthService.inFlight = { revision, communityVersion, schoolVersion, result: this.performHealthCheck() };
      }
      return LoginHealthService.inFlight!;
    });
    let summary: LoginHealthSummary;
    try {
      summary = await operation.result;
    } finally {
      if (LoginHealthService.inFlight === operation) {
        LoginHealthService.inFlight = null;
      }
    }

    if (options?.clearWhenInvalid !== false) {
      await authenticationSession.serialize(async () => {
        if (operation.revision !== authenticationSession.current()) return;
        await this.clearExplicitlyInvalidDomains(summary, operation.communityVersion, operation.schoolVersion);
      });
    }
    return summary;
  }

  protected async performHealthCheck(): Promise<LoginHealthSummary> {
    const bit101: LoginDomainHealth = await this.checkBit101Login();
    const verified = await this.store.isSchoolIdentityVerified();
    const school: LoginDomainHealth = { ok: verified, status: verified ? 'valid' : 'invalid',
      message: verified ? '校园身份已验证' : '校园身份未验证，请登录校园账号' };
    const lexue = await this.checkLexueLogin();
    const jxzx: LoginDomainHealth = await this.checkJxzxLogin();
    return buildLoginHealthSummary(bit101, school, jxzx, lexue);
  }

  async clearLoginState(): Promise<void> {
    authenticationSession.beginLogout();
    try {
      await drainAuthenticationRefresh();
      await authenticationSession.serialize(async () => {
        try {
          await this.store.clear(true);
          AppStorage.setOrCreate('course_schedule_current_term', '');
          AppStorage.setOrCreate('course_schedule_first_day_iso', '');
          const filesDir = AppStorage.get<string>('filesDir');
          if (filesDir) {
            try { new ScheduleLocalStore({ filesDir }).clearSchoolSnapshot(); }
            catch (error) { this.logger.warn('School schedule cleanup deferred; owner checks remain active', error); }
          }
          const cleanup: Array<() => Promise<void>> = [
            async () => { await createDdlDataRepository().clearImportedWhileLocked(); },
            async () => { await new LexueCookieStore('inner').clearCookieDump(); },
            async () => { await new LexueCookieStore('webvpn').clearCookieDump(); },
            async () => { await new SchoolCookieStore('inner').clearCookieDump(); },
            async () => { await new SchoolCookieStore('webvpn').clearCookieDump(); },
            async () => { await clearWebLoginData(); },
          ];
          for (const clear of cleanup) {
            try { await clear(); }
            catch (error) { this.logger.warn('Session cleanup failed after identity revocation', error); }
          }
        } finally { authenticationSession.invalidate(); }
      });
    } finally { authenticationSession.endLogout(); }
    const filesDir = AppStorage.get<string>('filesDir');
    if (filesDir) {
      try { await publishScheduleWidgets(filesDir); }
      catch (error) { this.logger.warn('Logged out; empty widget update deferred', error); }
    }
  }

  private async clearExplicitlyInvalidDomains(summary: LoginHealthSummary, communityVersion: number, schoolVersion: number): Promise<void> {
    if (shouldClearLoginDomain(summary.bit101) && communityVersion === authenticationSession.domainVersion('community')) {
      await this.clearCommunitySession();
    }
    if (schoolVersion !== authenticationSession.domainVersion('school')) return;
    // Business availability must not revoke a previously verified identity.
    if (summary.lexue && shouldClearLoginDomain(summary.lexue)) {
      await this.clearLexueSession();
    }
    if (
      shouldClearLoginDomain(summary.jxzx)
    ) {
      await this.clearTeachingSession();
    }
  }

  protected async clearCommunitySession(): Promise<void> { await this.store.clearBit101Session(); }
  protected async clearLexueSession(): Promise<void> {
    await new LexueCookieStore('inner').clearCookieDump();
    await new LexueCookieStore('webvpn').clearCookieDump();
  }
  protected async clearTeachingSession(): Promise<void> {
    await new SchoolCookieStore('inner').clearCookieDump();
    await new SchoolCookieStore('webvpn').clearCookieDump();
  }

  private async checkBit101Login(): Promise<LoginDomainHealth> {
    const fakeCookie: string | null = await this.store.getFakeCookie();
    if (!fakeCookie || fakeCookie.length === 0) {
      return {
        ok: false,
        status: 'invalid',
        message: 'BIT101 登录态不可用',
      };
    }

    try {
      await this.http.request<void>({
        url: '/user/check',
        method: 'GET',
        headers: {
          'fake-cookie': fakeCookie,
        },
        connectTimeoutMs: 8000,
        readTimeoutMs: 8000,
      });

      return {
        ok: true,
        status: 'valid',
        message: 'BIT101 登录态有效',
      };
    } catch (error) {
      this.logger.warn('BIT101 login health check failed', error);
      const failure = classifyAuthFailure(
        error instanceof Error ? error : new Error(String(error)),
      );
      const invalid = error instanceof ApiError &&
        (error.status === 401 || error.status === 403);
      return {
        ok: false,
        status: invalid ? 'invalid' : (failure === 'server_transient' ? 'degraded' : 'unknown'),
        message: invalid ? 'BIT101 登录态不可用' : 'BIT101 状态暂时无法确认',
      };
    }
  }

  private async checkLexueLogin(): Promise<LoginDomainHealth> {
    try {
      const session = await createBitSsoSessionAuto({
        debug: false,
        webvpnLexueBase: WEBVPN_LEXUE_BASE,
      });
      const stored = await new LexueCookieStore(session.mode).loadCookieDump();
      if (!stored || stored.length === 0) {
        return {
          ok: false,
          status: 'invalid',
          message: '乐学未连接，请重试校园连接',
        };
      }
      await session.sso.restoreFromStorage();

      if (!session.sso.isFullyLoggedIn()) {
        return {
          ok: false,
          status: 'unknown',
          message: '乐学状态暂时无法确认，校园身份保留',
        };
      }

      return {
        ok: true,
        status: 'valid',
        message: '乐学连接有效',
      };
    } catch (error) {
      this.logger.warn('school login health check failed', error);
      return {
        ok: false,
        status: 'unknown',
        message: '乐学状态暂时无法确认，校园身份保留',
      };
    }
  }

  private async checkJxzxLogin(): Promise<LoginDomainHealth> {
    try {
      const mode: SchoolLoginMode = await detectSchoolLoginMode({ debug: false });
      const stored = await new SchoolCookieStore(mode).loadCookieDump();
      if (!stored || stored.length === 0) {
        return {
          ok: false,
          status: 'invalid',
          message: '教务应用登录态不可用',
        };
      }

      const repo = new FreeClassroomRepository({
        mode,
        debug: false,
        timeoutMs: 8000,
      });
      await repo.restoreWebvpnCookiesFromStorage();
      const campuses = await repo.getCampusInfos();
      if (campuses.length === 0) {
        return {
          ok: false,
          status: 'degraded',
          message: '教务应用状态暂时无法确认',
        };
      }

      return {
        ok: true,
        status: 'valid',
        message: '教务应用登录态有效',
      };
    } catch (error) {
      this.logger.warn('JXZX login health check failed', error);
      if (error instanceof TeachingCenterError) {
        return { ok: false, status: error.kind === 'session_expired' ? 'invalid' : 'degraded', message: error.message };
      }
      return {
        ok: false,
        status: 'unknown',
        message: '教务应用状态暂时无法确认',
      };
    }
  }
}
