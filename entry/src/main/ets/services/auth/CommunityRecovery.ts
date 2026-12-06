import { AuthFlowError } from './AuthFailure';
import { RejectedCommunityRequest } from '../../core/network/AuthRetryHook';
import { authenticationSession } from './AuthenticationSession';
import { CredentialStore, SavedCredentials } from './LoginRefreshCoordinator';
import { md5HexLower } from './encryptPassword';
import { chooseCommunityRenewal, communityRetryAt, CommunityRetryState,
  emptyCommunityRetryState, reserveCommunityRenewal } from './CommunitySessionPolicy';

export interface CommunityRecoveryStore {
  getCommunityUsername(): Promise<string | null>;
  getUsername(): Promise<string | null>;
  getFakeCookie(): Promise<string | null>;
  getCommunityRetryState(username: string): Promise<CommunityRetryState>;
  saveCommunityRetryState(username: string, state: CommunityRetryState): Promise<void>;
}
export interface CommunityRecoveryLogin {
  login(username: string, password: string, identity: boolean, passwordIsDigest?: boolean,
    isActive?: () => boolean): Promise<void>;
}

/** One in-flight renewal, with cooldown reserved before any authentication request. */
export class CommunityRecovery {
  private pending: Promise<string | null> | null = null;
  constructor(private store: CommunityRecoveryStore, private credentials: CredentialStore,
    private auth: CommunityRecoveryLogin, private now: () => number = () => Date.now(),
    private communityCredentials?: CredentialStore) {}

  async drain(): Promise<void> { if (this.pending) await this.pending; }

  async refresh(rejected: boolean = true, isActive: () => boolean = () => true,
    request?: RejectedCommunityRequest): Promise<string | null> {
    if (this.pending) return this.pending;
    const operation = this.perform(rejected, isActive, request);
    this.pending = operation;
    try { return await operation; } finally { if (this.pending === operation) this.pending = null; }
  }

  private async perform(rejected: boolean, isActive: () => boolean, request?: RejectedCommunityRequest): Promise<string | null> {
    const revision = authenticationSession.current();
    const username = await this.store.getCommunityUsername() ?? await this.store.getUsername();
    if (!username) return null;
    const token = await this.store.getFakeCookie() ?? '';
    if (request && (request.revision !== revision || request.username !== username || request.cookie !== token)) return null;
    authenticationSession.assertCurrent(revision);
    if (!rejected && chooseCommunityRenewal(token, false, emptyCommunityRetryState(), this.now()) === 'reuse') {
      authenticationSession.assertCurrent(revision);
      return isActive() ? token : null;
    }
    let saved: SavedCredentials | null = null;
    let community: SavedCredentials | null = null;
    try {
      try { saved = await this.credentials.get(); } catch (_) { /* Community credentials may still be usable. */ }
      try { community = this.communityCredentials ? await this.communityCredentials.get() : null; }
      catch (_) { /* School credential recovery is independent of this cache. */ }
      const hasSchoolPassword = !!saved && saved.username === username && !!saved.password;
      const hasDigest = !!community && community.username === username && /^[a-f0-9]{32}$/.test(community.password);
      const state = await this.store.getCommunityRetryState(username);
      const path = chooseCommunityRenewal(token, hasSchoolPassword, state, this.now(), rejected);
      if (path === 'reuse') return token;
      if (path === 'wait' || path === 'interactive') return null;
      const identity = path === 'identity';
      if (identity ? !hasSchoolPassword : (!hasDigest && !hasSchoolPassword)) return null;
      const secret = identity ? saved!.password : hasDigest ? community!.password : md5HexLower(saved!.password);
      const reserved = reserveCommunityRenewal(state, identity, this.now());
      await authenticationSession.commit(revision, async () => {
        if (!isActive()) throw new Error('Automatic renewal no longer active');
        await this.store.saveCommunityRetryState(username, reserved);
      });
      try {
        authenticationSession.assertCurrent(revision);
        if (!isActive()) return null;
        await this.auth.login(username, secret, identity, !identity, isActive);
        const success = emptyCommunityRetryState();
        success.identityRetryAt = identity ? this.now() + 24 * 60 * 60 * 1000 : state.identityRetryAt;
        await authenticationSession.commit(revision, async () => {
          // Only a successful password login verifies this digest. Identity
          // renewal never proves that the school and community passwords match.
          if (!identity && this.communityCredentials) {
            await this.communityCredentials.save({ username, password: secret });
          }
          await this.store.saveCommunityRetryState(username, success);
        });
        return await this.store.getFakeCookie();
      } catch (error) {
        if (error instanceof AuthFlowError) {
          if (identity && ['invalid_credentials', 'captcha_required', 'sms_required', 'interaction_required'].includes(error.kind)) {
            reserved.needsLogin = true;
          }
          if (!identity && (error.kind === 'invalid_credentials' ||
            (error.status !== undefined && [400, 401, 403].includes(error.status)))) reserved.needsLogin = true;
          if (error.retryAfter) {
            if (identity) reserved.identityRetryAt = communityRetryAt(this.now(), reserved.identityAttempts, true, error.retryAfter);
            else reserved.passwordRetryAt = communityRetryAt(this.now(), reserved.passwordAttempts, false, error.retryAfter);
          }
        }
        await authenticationSession.commit(revision, async () => {
          await this.store.saveCommunityRetryState(username, reserved);
        });
        return null;
      }
    } catch (_) { return null; }
    finally {
      if (saved) saved.password = '';
      if (community) community.password = '';
    }
  }
}
