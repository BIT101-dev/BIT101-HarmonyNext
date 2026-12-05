import { TeachingCenterRecovery, registerTeachingCenterRecovery, drainTeachingCenterRecovery } from '../school/TeachingCenterRecovery';
import { StoredTeachingCenterRecovery } from '../school/TeachingCenterRecoveryPlatform';
import { common } from '@kit.AbilityKit';
import { LoginCoordinator } from './LoginCoordinator';
import { LoginRefreshCoordinator, SavedCredentials, RefreshLogin, RefreshResult } from './LoginRefreshCoordinator';
import { createSecureCredentialStore, createCommunityCredentialStore } from '../storage/CredentialStorePlatform';
import { connection } from '@kit.NetworkKit';
import { CommunityAutoRefresh, CommunityAutoRefreshDeps } from './CommunityAutoRefresh';
import { registerAuthRetryHook, AuthRetryHook, CommunityRequestSession, RejectedCommunityRequest } from '../../core/network/AuthRetryHook';
import { TokenStore } from '../storage/tokenStore';
import { CommunityRecovery, CommunityRecoveryLogin } from './CommunityRecovery';

class BackgroundLogin implements RefreshLogin {
  private loginCoordinator = new LoginCoordinator(undefined, false);
  async login(credentials: SavedCredentials): Promise<void> {
    await this.loginCoordinator.login({ sid: credentials.username, password: credentials.password,
      path: 'school', connectCommunity: false });
  }
}
let coordinator: LoginRefreshCoordinator | null = null;
let pending: Promise<RefreshResult> | null = null;
let communityRecovery: CommunityRecovery | null = null;
let automatic: CommunityAutoRefresh | null = null;
let foreground: boolean = false;
let manualAuthentication: boolean = false;
class AutomaticConditions implements CommunityAutoRefreshDeps {
  async online(): Promise<boolean> {
    try {
      if (!await connection.hasDefaultNet()) return false;
      const capabilities = await connection.getNetCapabilities(await connection.getDefaultNet());
      return capabilities.networkCap.includes(connection.NetCap.NET_CAPABILITY_VALIDATED);
    } catch (_) { return false; }
  }
  async refresh(isActive: () => boolean): Promise<void> {
    if (communityRecovery) await communityRecovery.refresh(false, isActive);
  }
}
export function setAutomaticLoginForeground(value: boolean): void {
  foreground = value;
  automatic?.setForeground(value && !manualAuthentication);
}
export function pauseAutomaticLoginForManualAuthentication(value: boolean): void {
  manualAuthentication = value;
  automatic?.setForeground(foreground && !value);
}
class CommunityLogin implements CommunityRecoveryLogin {
  private coordinator = new LoginCoordinator(undefined, false);
  async login(username: string, password: string, identity: boolean, passwordIsDigest?: boolean,
    isActive?: () => boolean): Promise<void> {
    await this.coordinator.login({ sid: username, password,
      path: identity ? 'community_identity' : 'community_password', passwordIsDigest, isActive });
  }
}
class SavedLoginRetry implements AuthRetryHook {
  async readSession(): Promise<CommunityRequestSession> {
    const store = new TokenStore();
    return { username: await store.getCommunityUsername(), cookie: await store.getFakeCookie() };
  }
  async drain(): Promise<void> {
    if (pending) await pending;
    await drainTeachingCenterRecovery();
    if (communityRecovery) await communityRecovery.drain();
  }
  async refreshCookie(request: RejectedCommunityRequest): Promise<string | null> {
    return communityRecovery ? await communityRecovery.refresh(true, undefined, request) : null;
  }
}
export function initializeAutomaticLogin(context: common.Context): void {
  registerTeachingCenterRecovery(new TeachingCenterRecovery(new StoredTeachingCenterRecovery(createSecureCredentialStore(context))));
  coordinator = new LoginRefreshCoordinator(createSecureCredentialStore(context), new BackgroundLogin());
  communityRecovery = new CommunityRecovery(new TokenStore(), createSecureCredentialStore(context), new CommunityLogin(),
    () => Date.now(), createCommunityCredentialStore(context));
  automatic?.setForeground(false);
  automatic = new CommunityAutoRefresh(new AutomaticConditions());
  automatic.setForeground(foreground && !manualAuthentication);
  registerAuthRetryHook(new SavedLoginRetry());
}
export async function refreshSavedLogin(): Promise<RefreshResult> {
  if (pending) return 'BUSY';
  if (!coordinator) return 'INTERACTION_REQUIRED';
  pending = coordinator.refresh();
  try { return await pending; } finally { pending = null; }
}
