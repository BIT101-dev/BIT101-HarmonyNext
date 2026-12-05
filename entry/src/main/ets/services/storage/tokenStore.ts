import { notifyCommunitySessionChanged } from '../auth/CommunitySessionEvents';
// entry/src/main/ets/services/storage/tokenStore.ts
// 持久化存储：BIT101 会话（fake_cookie）、WebVPN 会话（cookie）、业务 token 与用户信息
// 依赖：@ohos.data.preferences

import preferences from '@ohos.data.preferences';
import { authenticationSession } from '../auth/AuthenticationSession';
import { clearSavedCredentials } from './CredentialStorePlatform';
import { drainAuthenticationRefresh } from '../../core/network/AuthRetryHook';
import { guardAsyncStorage } from './storageGuard';
import { CommunityRetryState, emptyCommunityRetryState, parseCommunityRetryState } from '../auth/CommunitySessionPolicy';
import { Logger } from '../../utils/Logger';
import { withScheduleLease, writeScheduleIdentity, readScheduleIdentity } from '../schoolSchedule/ScheduleAccess';

const PREF_FILE = 'bit101_prefs';

// 业务 token（若后端在 /user/webvpn_verify 或其他登录接口返回）
const KEY_TOKEN = 'access_token';
// 用户信息（JSON 字符串）
const KEY_USER = 'user_info';
const KEY_USERNAME = 'current_username';
const KEY_COMMUNITY_USERNAME = 'community_username';

// BIT101 自身后台使用的会话 cookie
const KEY_FAKE_COOKIE = 'bit101_fake_cookie';
// 教务(WebVPN)使用的会话 cookie（只有 verify 成功后才写入）
const KEY_WEBVPN_COOKIE = 'webvpn_cookie';
const KEY_SCHOOL_MODE = 'school_login_mode';
const KEY_SCHOOL_IDENTITY = 'school_identity_verified';
const KEY_COMMUNITY_RETRY = 'community_retry_state_v1';

export interface LoginSessionState {
  accessToken: string | null;
  userInfo: Object | null;
  username: string | null;
  fakeCookie: string | null;
  webvpnCookie: string | null;
}

// 可选：其它会话字段，按需扩展
// const KEY_REFRESH_TOKEN = 'refresh_token';

function redact(str: string | null | undefined, keepStart = 4, keepEnd = 3): string {
  if (!str) return '';
  const s = String(str);
  if (s.length <= keepStart + keepEnd) return '*'.repeat(s.length);
  return s.slice(0, keepStart) + '***' + s.slice(-keepEnd);
}

export class TokenStore {
  // 允许在应用启动时注入 stageAbility 上下文，避免某些环境下无法自动获取。
  private static abilityContext: any | null = null;

  /**
   * 在应用初始化（如 EntryAbility.onCreate）时调用：
   *   TokenStore.setAbilityContext(this.context);
   */
  static setAbilityContext(ctx: any) {
    TokenStore.abilityContext = ctx;
  }

  private getAbilityContextOrThrow(): any {
    // 优先使用显式注入的上下文；其次尝试 globalThis.abilityContext（如果你在入口处挂载过）
    const ctx = TokenStore.abilityContext ?? (globalThis as any)?.abilityContext;
    if (!ctx) {
      // 对于部分场景，DevEco 会把 context 暴露到全局。若没有，请在入口显式注入。
      // 例如在 EntryAbility.onCreate 中：
      //   globalThis.abilityContext = this.context;
      //   TokenStore.setAbilityContext(this.context);
      throw new Error('[TokenStore] abilityContext is not set. Call TokenStore.setAbilityContext(context) at startup.');
    }
    return ctx;
  }

  private async getPref() {
    const ctx = this.getAbilityContextOrThrow();
    return await guardAsyncStorage('preferences.getPreferences', async () =>
      await preferences.getPreferences(ctx, PREF_FILE),
    );
  }

  private async withSchoolIdentity<T>(owner: string | null, operation: () => Promise<T>): Promise<T> {
    const filesDir = String(this.getAbilityContextOrThrow().filesDir ?? '');
    if (!filesDir) return operation();
    return withScheduleLease(filesDir, async () => {
      // Revoke cards first; a failed preference write cannot leave an old identity active.
      writeScheduleIdentity(filesDir, null);
      const result = await operation();
      writeScheduleIdentity(filesDir, owner);
      return result;
    });
  }

  async initializeScheduleIdentity(): Promise<void> {
    const filesDir = String(this.getAbilityContextOrThrow().filesDir ?? '');
    if (!filesDir) return;
    await withScheduleLease(filesDir, async () => {
      if (!readScheduleIdentity(filesDir)) writeScheduleIdentity(filesDir, await this.getUsername());
    });
  }

  // ---------- Access Token ----------
  async saveToken(token: string) {
    const pref = await this.getPref();
    await guardAsyncStorage('TokenStore.saveToken', async () => {
      await pref.put(KEY_TOKEN, token);
      await pref.flush();
    });
  }

  async getToken(): Promise<string | null> {
    const pref = await this.getPref();
    return await guardAsyncStorage('TokenStore.getToken', async () =>
      (await pref.get(KEY_TOKEN, null)) as (string | null),
    );
  }

  // ---------- User Info ----------
  async saveUserInfo(user: unknown) {
    const pref = await this.getPref();
    await guardAsyncStorage('TokenStore.saveUserInfo', async () => {
      await pref.put(KEY_USER, JSON.stringify(user ?? {}));
      await pref.flush();
    });
  }

  async getUserInfo<T = any>(): Promise<T | null> {
    const pref = await this.getPref();
    const raw = await guardAsyncStorage('TokenStore.getUserInfo', async () =>
      (await pref.get(KEY_USER, null)) as (string | null),
    );
    if (!raw) return null;
    try {
      return JSON.parse(raw) as T;
    } catch {
      return null;
    }
  }

  async saveUsername(username: string) {
    const pref = await this.getPref();
    const previous = await pref.get(KEY_USERNAME, null);
    authenticationSession.changed('school');
    await this.withSchoolIdentity(username.trim(), async () => guardAsyncStorage('TokenStore.saveUsername', async () => {
      await pref.put(KEY_USERNAME, username.trim());
      await pref.flush();
    }));
    if (previous !== username.trim()) authenticationSession.identityChanged();
  }

  async getUsername(): Promise<string | null> {
    if (authenticationSession.isLoggingOut()) return null;
    const pref = await this.getPref();
    return await guardAsyncStorage('TokenStore.getUsername', async () =>
      (await pref.get(KEY_USERNAME, null)) as (string | null),
    );
  }

  async getCommunityUsername(): Promise<string | null> {
    const pref = await this.getPref();
    const username = await guardAsyncStorage('TokenStore.getCommunityUsername', async () =>
      (await pref.get(KEY_COMMUNITY_USERNAME, null)) as string | null,
    );
    // Legacy sessions authenticated both domains under current_username.
    return username ?? (await this.isLoggedInBit101() ? await this.getUsername() : null);
  }

  async getCommunityRetryState(username: string): Promise<CommunityRetryState> {
    const pref = await this.getPref();
    const raw = await guardAsyncStorage('TokenStore.getCommunityRetryState', async () =>
      await pref.get(KEY_COMMUNITY_RETRY, '') as string);
    try {
      const record = JSON.parse(raw) as { username: string; state: CommunityRetryState };
      return record.username === username ? parseCommunityRetryState(JSON.stringify(record.state)) : emptyCommunityRetryState();
    } catch (_) { return emptyCommunityRetryState(); }
  }

  async saveCommunityRetryState(username: string, state: CommunityRetryState): Promise<void> {
    const pref = await this.getPref();
    await guardAsyncStorage('TokenStore.saveCommunityRetryState', async () => {
      await pref.put(KEY_COMMUNITY_RETRY, JSON.stringify({ username, state }));
      await pref.flush();
    });
  }

  async replaceCommunitySession(username: string | null, fakeCookie: string | null,
    accessToken: string | null, userInfo: Object | null): Promise<void> {
    const pref = await this.getPref();
    authenticationSession.changed('community');
    await guardAsyncStorage('TokenStore.replaceCommunitySession', async () => {
      const values: Array<[string, string | null]> = [
        [KEY_COMMUNITY_USERNAME, username], [KEY_FAKE_COOKIE, fakeCookie],
        [KEY_TOKEN, accessToken], [KEY_USER, userInfo === null ? null : JSON.stringify(userInfo)],
      ];
      for (const [key, value] of values) {
        if (!value) await pref.delete(key);
        else await pref.put(key, value);
      }
      await pref.flush();
    });
    notifyCommunitySessionChanged();
  }

  async replaceSchoolSession(username: string | null, webvpnCookie: string | null,
    mode: string | null, identityVerified: boolean = true): Promise<void> {
    const pref = await this.getPref();
    const previous = await pref.get(KEY_USERNAME, null);
    authenticationSession.changed('school');
    await this.withSchoolIdentity(username, async () => guardAsyncStorage('TokenStore.replaceSchoolSession', async () => {
      const values: Array<[string, string | null]> = [
        [KEY_USERNAME, username], [KEY_WEBVPN_COOKIE, webvpnCookie], [KEY_SCHOOL_MODE, mode],
      ];
      for (const [key, value] of values) {
        if (!value) await pref.delete(key);
        else await pref.put(key, value);
      }
      await pref.put(KEY_SCHOOL_IDENTITY, identityVerified && !!username);
      await pref.flush();
    }));
    if (previous !== username) authenticationSession.identityChanged();
  }

  async isSchoolIdentityVerified(): Promise<boolean> {
    const pref = await this.getPref();
    const explicit = await guardAsyncStorage('TokenStore.isSchoolIdentityVerified', async () =>
      await pref.get(KEY_SCHOOL_IDENTITY, false) as boolean,
    );
    if (await pref.has(KEY_SCHOOL_IDENTITY)) return explicit && !!(await this.getUsername());
    // Older coordinators wrote both the mode and username only after school success.
    return !!(await this.getUsername()) && !!(await this.getSchoolLoginMode());
  }

  async getLoginSessionState(): Promise<LoginSessionState> {
    const accessToken: string | null = await this.getToken();
    const userInfo: Object | null = await this.getUserInfo<Object>();
    const username: string | null = await this.getUsername();
    const fakeCookie: string | null = await this.getFakeCookie();
    const webvpnCookie: string | null = await this.getWebvpnCookie();
    return {
      accessToken,
      userInfo,
      username,
      fakeCookie,
      webvpnCookie,
    };
  }

  async replaceLoginSession(state: LoginSessionState): Promise<void> {
    const pref = await this.getPref();
    authenticationSession.changed('community');
    authenticationSession.changed('school');
    await this.withSchoolIdentity(state.username, async () => guardAsyncStorage('TokenStore.replaceLoginSession', async () => {
      const userInfo: string | null = state.userInfo === null ? null : JSON.stringify(state.userInfo);
      const values: Array<[string, string | null]> = [
        [KEY_TOKEN, state.accessToken],
        [KEY_USER, userInfo],
        [KEY_USERNAME, state.username],
        [KEY_FAKE_COOKIE, state.fakeCookie],
        [KEY_WEBVPN_COOKIE, state.webvpnCookie],
      ];
      for (const [key, value] of values) {
        if (value === null || value.length === 0) {
          await pref.delete(key);
        } else {
          await pref.put(key, value);
        }
      }
      await pref.flush();
    }));
    notifyCommunitySessionChanged();
  }

  async saveSchoolLoginMode(mode: string): Promise<void> {
    const pref = await this.getPref();
    authenticationSession.changed('school');
    await guardAsyncStorage('TokenStore.saveSchoolLoginMode', async () => {
      await pref.put(KEY_SCHOOL_MODE, mode);
      await pref.flush();
    });
  }

  async getSchoolLoginMode(): Promise<string | null> {
    const pref = await this.getPref();
    return await guardAsyncStorage('TokenStore.getSchoolLoginMode', async () =>
      (await pref.get(KEY_SCHOOL_MODE, null)) as string | null,
    );
  }

  async clearBit101Session(): Promise<void> {
    const pref = await this.getPref();
    authenticationSession.changed('community');
    await guardAsyncStorage('TokenStore.clearBit101Session', async () => {
      await pref.delete(KEY_TOKEN);
      await pref.delete(KEY_USER);
      await pref.delete(KEY_FAKE_COOKIE);
      // Expired tokens do not revoke the account or its renewal schedule.
      // Explicit logout clears the username and both credential stores in clear().
      await pref.flush();
    });
    notifyCommunitySessionChanged();
  }

  async clearSchoolSession(): Promise<void> {
    const pref = await this.getPref();
    authenticationSession.changed('school');
    await guardAsyncStorage('TokenStore.clearSchoolSession', async () => {
      await pref.delete(KEY_WEBVPN_COOKIE);
      await pref.delete(KEY_SCHOOL_MODE);
      await pref.delete(KEY_SCHOOL_IDENTITY);
      await pref.flush();
    });
  }

  // ---------- BIT101 fake_cookie ----------
  async saveFakeCookie(v: string) {
    const pref = await this.getPref();
    authenticationSession.changed('community');
    await guardAsyncStorage('TokenStore.saveFakeCookie', async () => {
      await pref.put(KEY_FAKE_COOKIE, v);
      await pref.flush();
    });
    notifyCommunitySessionChanged();
  }

  async getFakeCookie(): Promise<string | null> {
    const pref = await this.getPref();
    return await guardAsyncStorage('TokenStore.getFakeCookie', async () =>
      (await pref.get(KEY_FAKE_COOKIE, null)) as (string | null),
    );
  }

  // ---------- WebVPN cookie ----------
  async saveWebvpnCookie(v: string) {
    const pref = await this.getPref();
    authenticationSession.changed('school');
    await guardAsyncStorage('TokenStore.saveWebvpnCookie', async () => {
      await pref.put(KEY_WEBVPN_COOKIE, v);
      await pref.flush();
    });
  }

  async getWebvpnCookie(): Promise<string | null> {
    const pref = await this.getPref();
    return await guardAsyncStorage('TokenStore.getWebvpnCookie', async () =>
      (await pref.get(KEY_WEBVPN_COOKIE, null)) as (string | null),
    );
  }

  // ---------- Helpers ----------
  async isLoggedInBit101(): Promise<boolean> {
    const fake = await this.getFakeCookie();
    return !!(fake && fake.length > 0);
  }

  async isLoggedInWebvpn(): Promise<boolean> {
    const cookie = await this.getWebvpnCookie();
    return !!(cookie && cookie.length > 0);
  }

  /**
   * 清空所有会话信息（登出）
   */
  async clear(refreshAlreadyDrained: boolean = false) {
    if (!refreshAlreadyDrained) await drainAuthenticationRefresh();
    const pref = await this.getPref();
    authenticationSession.changed('community');
    authenticationSession.changed('school');
    await this.withSchoolIdentity(null, async () => guardAsyncStorage('TokenStore.clear', async () => {
      await pref.delete(KEY_TOKEN);
      await pref.delete(KEY_USER);
      await pref.delete(KEY_USERNAME);
      await pref.delete(KEY_COMMUNITY_USERNAME);
      await pref.delete(KEY_FAKE_COOKIE);
      await pref.delete(KEY_COMMUNITY_RETRY);
      await pref.delete(KEY_WEBVPN_COOKIE);
      await pref.delete(KEY_SCHOOL_MODE);
      await pref.delete(KEY_SCHOOL_IDENTITY);
      await pref.flush();
    }));
    notifyCommunitySessionChanged();
    authenticationSession.identityChanged();
    try { await clearSavedCredentials(); }
    catch (error) { new Logger('TokenStore').warn('Credential cleanup failed after identity revocation', error); }
  }

  /**
   * 便于调试时查看当前存储快照（会对敏感字段脱敏）
   */
  async dumpSnapshot(): Promise<Record<string, string | null>> {
    const [token, fake, webvpn, userStr] = await Promise.all([
      this.getToken(),
      this.getFakeCookie(),
      this.getWebvpnCookie(),
      (async () => {
        const pref = await this.getPref();
        return await guardAsyncStorage('TokenStore.dumpSnapshot.userInfo', async () =>
          (await pref.get(KEY_USER, null)) as (string | null),
        );
      })()
    ]);

    return {
      access_token: token ? redact(token) : null,
      bit101_fake_cookie: fake ? redact(fake) : null,
      webvpn_cookie: webvpn ? redact(webvpn) : null,
      user_info_len: userStr ? String(userStr.length) : null
    };
  }

}

/**
 * 可选：在应用入口快速初始化上下文
 * 例：
 *   // EntryAbility.onCreate():
 *   initTokenStore(this.context);
 */
export function initTokenStore(ctx: any) {
  TokenStore.setAbilityContext(ctx);
}
