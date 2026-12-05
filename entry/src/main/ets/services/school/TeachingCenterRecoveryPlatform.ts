import type { CookieDump } from '../../core/network/cookieJar';
import type { CredentialStore } from '../auth/LoginRefreshCoordinator';
import { authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { TokenStore } from '../storage/tokenStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import { SchoolAuthService } from './SchoolAuthService';
import type { SchoolLoginMode } from './SchoolAuthTypes';
import { globalSmsChallengeCoordinator } from '../auth/SmsChallengeCoordinator';
import { JXZXEHALLAPP_INNER_BASE, JXZXEHALLAPP_WEBVPN_BASE } from '../jw/freeClassroomRepository';
import { TeachingCenterRecoveryDeps, SchoolOperationIdentity, SchoolRecoveryResult } from './TeachingCenterRecovery';

export interface TeachingCenterRecoveryStorage {
  getUsername(): Promise<string | null>;
  save(mode: SchoolLoginMode, cookies: CookieDump): Promise<void>;
  authenticate(username: string, password: string, mode: SchoolLoginMode, active: () => void): Promise<CookieDump>;
}
class DefaultRecoveryStorage implements TeachingCenterRecoveryStorage {
  async getUsername(): Promise<string | null> { return new TokenStore().getUsername(); }
  async save(mode: SchoolLoginMode, cookies: CookieDump): Promise<void> { await new SchoolCookieStore(mode).saveCookieDump(cookies); }
  async authenticate(username: string, password: string, mode: SchoolLoginMode, active: () => void): Promise<CookieDump> {
    const auth = new SchoolAuthService({ assertActive: active,
      smsCodeHandler: globalSmsChallengeCoordinator.createHandler({ allowInteractive: false }) });
    return auth.loginTeachingCenter(username, password, mode,
      mode === 'inner' ? JXZXEHALLAPP_INNER_BASE : JXZXEHALLAPP_WEBVPN_BASE);
  }
}

export class StoredTeachingCenterRecovery implements TeachingCenterRecoveryDeps {
  private store: TeachingCenterRecoveryStorage;
  constructor(private credentials: CredentialStore, store?: TeachingCenterRecoveryStorage) {
    this.store = store ?? new DefaultRecoveryStorage();
  }
  async username(): Promise<string | null> { return this.store.getUsername(); }
  async recover(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult> {
    const active = (): void => {
      authenticationSession.assertCurrent(identity.revision);
      if (authenticationSession.domainVersion('school') !== identity.version) {
        throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
      }
    };
    active();
    const saved = await this.credentials.get();
    try {
      active();
      if (!saved || saved.username !== identity.username || !saved.password) {
        throw new AuthFlowError('interaction_required', '请重新连接校园账号以恢复教务会话');
      }
      const cookies = await this.store.authenticate(saved.username, saved.password, mode, active);
      active();
      return await authenticationSession.commit(identity.revision, async (): Promise<SchoolRecoveryResult> => {
        active();
        if (await this.store.getUsername() !== identity.username) {
          throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
        }
        active();
        // Only business cookies are replaced. Verified school identity, secrets,
        // Lexue and the community session remain independent.
        await this.store.save(mode, cookies);
        return { mode, version: authenticationSession.domainVersion('school') };
      });
    } finally { if (saved) saved.password = ''; }
  }
}
