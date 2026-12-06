import { describe, it, expect } from '@ohos/hypium';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { CredentialStore, SavedCredentials, RefreshLogin, LoginRefreshCoordinator, retryAfterLoginRefresh } from '../main/ets/services/auth/LoginRefreshCoordinator';
import { HuksCredentialCipher } from '../main/ets/services/storage/HuksCredentialCipher';
import { CredentialBackend, CredentialCipher, CredentialCodec, SecureCredentialStore } from '../main/ets/services/storage/SecureCredentialStore';
import { util } from '@kit.ArkTS';
import { applyLoginCredentialChoice } from '../main/ets/services/auth/LoginCredentialPolicy';
import { chooseCommunityRenewal, communityRetryAt, communityTokenExpiry, emptyCommunityRetryState,
  reserveCommunityRenewal, parseCommunityRetryState, CommunityRetryState } from '../main/ets/services/auth/CommunitySessionPolicy';
import { CommunityRecovery, CommunityRecoveryStore, CommunityRecoveryLogin } from '../main/ets/services/auth/CommunityRecovery';
import { ApiError } from '../main/ets/core/network/httpClient';
import { authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { applyCommunityCredentialChoice } from '../main/ets/services/auth/CommunityCredentialPolicy';
import { CommunityAutoRefresh, CommunityAutoRefreshDeps } from '../main/ets/services/auth/CommunityAutoRefresh';

class CommunityFixture implements CommunityRecoveryStore, CommunityRecoveryLogin {
  state: CommunityRetryState = emptyCommunityRetryState();
  token: string = '';
  calls: boolean[] = [];
  secrets: string[] = [];
  digests: boolean[] = [];
  failure: AuthFlowError | null = null;
  delay: Promise<void> | null = null;
  async getCommunityUsername(): Promise<string | null> { return 'fixture'; }
  async getUsername(): Promise<string | null> { return 'fixture'; }
  async getFakeCookie(): Promise<string | null> { return this.token; }
  async getCommunityRetryState(username: string): Promise<CommunityRetryState> { return parseCommunityRetryState(JSON.stringify(this.state)); }
  async saveCommunityRetryState(username: string, state: CommunityRetryState): Promise<void> { this.state = parseCommunityRetryState(JSON.stringify(state)); }
  async login(username: string, password: string, identity: boolean, passwordIsDigest?: boolean): Promise<void> {
    this.calls.push(identity);
    this.secrets.push(password);
    this.digests.push(!!passwordIsDigest);
    if (this.delay) await this.delay;
    if (this.failure) throw this.failure;
    this.token = 'new-session';
  }
}
class Backend implements CredentialBackend {
  value: string = '';
  async read(): Promise<string> { return this.value; }
  async write(value: string): Promise<void> { this.value = value; }
  async remove(): Promise<void> { this.value = ''; }
}
class Cipher implements CredentialCipher {
  bytes: Uint8Array = new Uint8Array();
  async encrypt(value: Uint8Array): Promise<string> { this.bytes = value.slice(); return 'encrypted'; }
  async decrypt(value: string): Promise<Uint8Array> { return this.bytes.slice(); }
}
class Codec implements CredentialCodec {
  encode(value: string): Uint8Array { return new Uint8Array(value.split('').map(char => char.charCodeAt(0))); }
  decode(value: Uint8Array): string { let result = ''; for (const byte of value) result += String.fromCharCode(byte); return result; }
}
class Credentials implements CredentialStore {
  present: boolean = true; clears: number = 0; reads: number = 0;
  async save(value: SavedCredentials): Promise<void> {}
  async get(): Promise<SavedCredentials | null> { this.reads++; return this.present ? { username: 'fixture', password: 'fixture' } : null; }
  async clear(): Promise<void> { this.clears++; this.present = false; }
}
class Login implements RefreshLogin {
  failure: AuthFlowError | null = null; calls: number = 0; pending: Promise<void> | null = null;
  async login(value: SavedCredentials): Promise<void> { this.calls++; if (this.failure) throw this.failure; if (this.pending) await this.pending; }
}
class AutoConditions implements CommunityAutoRefreshDeps {
  connected: boolean = false;
  calls: number = 0;
  checks: number = 0;
  waiting: Promise<boolean> | null = null;
  async online(): Promise<boolean> { this.checks++; return this.waiting ? await this.waiting : this.connected; }
  async refresh(active: () => boolean): Promise<void> { if (active()) this.calls++; }
}
export default function credentialTest() {
  describe('Credential refresh', () => {
    it('recovery rejects a mismatched request account token or revision before reading credentials', 0, async () => {
      const fixture = new CommunityFixture(); fixture.token = 'current-token';
      const credentials = new Credentials();
      const recovery = new CommunityRecovery(fixture, credentials, fixture, () => 1000);
      const revision = authenticationSession.current();
      expect(await recovery.refresh(true, undefined, { username: 'other', cookie: 'current-token', revision })).assertNull();
      expect(await recovery.refresh(true, undefined, { username: 'fixture', cookie: 'rejected-old-token', revision })).assertNull();
      expect(await recovery.refresh(true, undefined, { username: 'fixture', cookie: 'current-token', revision: revision - 1 })).assertNull();
      expect(credentials.reads).assertEqual(0); expect(fixture.calls.length).assertEqual(0);
      expect(fixture.state.passwordAttempts).assertEqual(0);
    });
    it('periodic reuse of a valid token never decrypts credentials or starts login', 0, async () => {
      const fixture = new CommunityFixture(); fixture.token = 'opaque-valid-session';
      const credentials = new Credentials();
      const recovery = new CommunityRecovery(fixture, credentials, fixture, () => 1000, credentials);
      expect(await recovery.refresh(false)).assertEqual('opaque-valid-session');
      expect(await recovery.refresh(false)).assertEqual('opaque-valid-session');
      expect(credentials.reads).assertEqual(0);
      expect(fixture.calls.length).assertEqual(0);
    });
    it('stores only a verified community digest and clears it on opt-out', 0, async () => {
      const backend = new Backend();
      const store = new SecureCredentialStore(backend, new Cipher(), new Codec());
      await applyCommunityCredentialChoice(store, true, 'fixture', 'pw');
      expect(backend.value).assertEqual('encrypted');
      expect((await store.get())?.password).assertEqual('8fe4c11451281c094a6578e6ddbf5eed');
      await applyCommunityCredentialChoice(store, false, 'fixture', 'pw');
      expect(await store.get()).assertNull();
    });
    it('prefers a verified community digest without requiring school credentials', 0, async () => {
      const fixture = new CommunityFixture();
      const school = new Credentials(); school.present = false;
      const store = new SecureCredentialStore(new Backend(), new Cipher(), new Codec());
      await applyCommunityCredentialChoice(store, true, 'fixture', 'pw');
      const recovery = new CommunityRecovery(fixture, school, fixture, () => 1000, store);
      expect(await recovery.refresh()).assertEqual('new-session');
      expect(fixture.secrets[0]).assertEqual('8fe4c11451281c094a6578e6ddbf5eed');
      expect(fixture.digests[0]).assertTrue();
      expect(fixture.calls[0]).assertFalse();
    });
    it('a successful identity renewal does not overwrite the community digest', 0, async () => {
      const fixture = new CommunityFixture(); fixture.token = 'h.eyJleHAiOjEwMDB9.s';
      const store = new SecureCredentialStore(new Backend(), new Cipher(), new Codec());
      await applyCommunityCredentialChoice(store, true, 'fixture', 'pw');
      const recovery = new CommunityRecovery(fixture, new Credentials(), fixture, () => 950000, store);
      await recovery.refresh();
      expect(fixture.calls[0]).assertTrue();
      expect(fixture.digests[0]).assertFalse();
      expect((await store.get())?.password).assertEqual('8fe4c11451281c094a6578e6ddbf5eed');
    });
    it('does not use another account digest and promotes fallback only after password success', 0, async () => {
      const fixture = new CommunityFixture();
      const store = new SecureCredentialStore(new Backend(), new Cipher(), new Codec());
      await applyCommunityCredentialChoice(store, true, 'other', 'pw');
      const school = new Credentials(); school.present = false;
      const recovery = new CommunityRecovery(fixture, school, fixture, () => 1000, store);
      expect(await recovery.refresh()).assertNull();
      expect(fixture.calls.length).assertEqual(0);
      school.present = true;
      fixture.failure = new AuthFlowError('server_transient', 'temporary');
      await recovery.refresh();
      expect((await store.get())?.username).assertEqual('other');
      fixture.state = emptyCommunityRetryState(); fixture.failure = null;
      await recovery.refresh();
      expect((await store.get())?.username).assertEqual('fixture');
    });
    it('runs checks only in foreground while online and discards stale connectivity results', 0, async () => {
      const conditions = new AutoConditions();
      const automatic = new CommunityAutoRefresh(conditions);
      await automatic.tick();
      expect(conditions.checks).assertEqual(0);
      automatic.setForeground(true);
      try {
        await new Promise<void>(resolve => setTimeout(resolve, 1));
        expect(conditions.calls).assertEqual(0);
        conditions.connected = true;
        await automatic.tick();
        expect(conditions.calls).assertEqual(1);
        let release: (value: boolean) => void = () => {};
        conditions.waiting = new Promise<boolean>(resolve => { release = resolve; });
        const pending = automatic.tick();
        automatic.setForeground(false);
        release(true); await pending;
        expect(conditions.calls).assertEqual(1);
        await automatic.tick();
        expect(conditions.calls).assertEqual(1);
      } finally { automatic.setForeground(false); }
    });
    it('reserves identity backoff and applies server Retry-After without password fallback', 0, async () => {
      const fixture = new CommunityFixture();
      fixture.token = 'h.eyJleHAiOjEwMDB9.s';
      fixture.failure = new AuthFlowError('rate_limited', 'limited', new ApiError('HTTP 429', 429, '', '172800') as Error);
      const recovery = new CommunityRecovery(fixture, new Credentials(), fixture, () => 950000);
      expect(await recovery.refresh()).assertNull();
      expect(fixture.state.identityRetryAt).assertEqual(950000 + 172800000);
      expect(fixture.state.renewalPending).assertTrue();
      fixture.token = '';
      expect(await recovery.refresh()).assertNull();
      expect(fixture.calls.length).assertEqual(1);
      expect(fixture.calls[0]).assertTrue();
    });
    it('logout invalidation prevents late recovery metadata from being written back', 0, async () => {
      const fixture = new CommunityFixture();
      let release: () => void = () => {};
      fixture.delay = new Promise<void>(resolve => { release = resolve; });
      const recovery = new CommunityRecovery(fixture, new Credentials(), fixture, () => 1000);
      const pending = recovery.refresh();
      while (fixture.calls.length === 0) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.invalidate();
      fixture.state = emptyCommunityRetryState();
      release();
      expect(await pending).assertNull();
      expect(fixture.state.passwordAttempts).assertEqual(0);
    });
    it('routes known expiry to identity and unknown or rejected usable tokens to password', 0, () => {
      const token = 'header.eyJleHAiOjEwMDB9.signature';
      expect(communityTokenExpiry(token)).assertEqual(1000000);
      const state = emptyCommunityRetryState();
      expect(chooseCommunityRenewal(token, true, state, 100)).assertEqual('reuse');
      expect(chooseCommunityRenewal(token, true, state, 950000)).assertEqual('identity');
      expect(chooseCommunityRenewal(token, true, state, 100, true)).assertEqual('password');
      expect(chooseCommunityRenewal('opaque', true, state, 100, true)).assertEqual('password');
      expect(chooseCommunityRenewal(token, false, state, 950000)).assertEqual('password');
      expect(communityTokenExpiry('broken')).assertNull();
      expect(communityTokenExpiry('h.eyJleHAiOiIxMDAwIn0.s')).assertNull();
    });
    it('reserves durable cooldowns and respects longer Retry-After', 0, () => {
      const start = 1000;
      const first = reserveCommunityRenewal(emptyCommunityRetryState(), true, start);
      const restored = parseCommunityRetryState(JSON.stringify(first));
      expect(restored.renewalPending).assertTrue();
      expect(chooseCommunityRenewal('', true, restored, start + 100)).assertEqual('wait');
      expect(chooseCommunityRenewal('', true, restored, first.identityRetryAt)).assertEqual('identity');
      expect(communityRetryAt(start, 4, true)).assertEqual(start + 8 * 86400000);
      expect(communityRetryAt(start, 1, false)).assertEqual(start + 1800000);
      expect(communityRetryAt(start, 2, false)).assertEqual(start + 7200000);
      expect(communityRetryAt(start, 3, false)).assertEqual(start + 86400000);
      expect(communityRetryAt(start, 1, false, '86400')).assertEqual(start + 86400000);
      expect(communityRetryAt(start, 1, false, 'Thu, 01 Jan 1970 03:00:00 GMT')).assertEqual(10800000);
      expect(parseCommunityRetryState('{}').identityAttempts).assertEqual(0);
    });
    it('coalesces renewals and keeps failure cooldown after recreating recovery', 0, async () => {
      const fixture = new CommunityFixture();
      fixture.failure = new AuthFlowError('server_transient', 'temporary');
      let release: () => void = () => {};
      fixture.delay = new Promise<void>(resolve => { release = resolve; });
      const credentials = new Credentials();
      const recovery = new CommunityRecovery(fixture, credentials, fixture, () => 1000);
      const first = recovery.refresh();
      const second = recovery.refresh();
      release();
      await Promise.all([first, second]);
      expect(fixture.calls.length).assertEqual(1);
      expect(fixture.calls[0]).assertFalse();
      const restarted = new CommunityRecovery(fixture, credentials, fixture, () => 2000);
      expect(await restarted.refresh()).assertNull();
      expect(fixture.calls.length).assertEqual(1);
      expect(credentials.clears).assertEqual(0);
    });
    it('renews expired JWT via identity and pauses explicit password rejections', 0, async () => {
      const fixture = new CommunityFixture();
      fixture.token = 'h.eyJleHAiOjEwMDB9.s';
      const credentials = new Credentials();
      const recovery = new CommunityRecovery(fixture, credentials, fixture, () => 950000);
      expect(await recovery.refresh()).assertEqual('new-session');
      expect(fixture.calls[0]).assertTrue();
      expect(fixture.state.identityRetryAt).assertEqual(950000 + 86400000);
      fixture.state = emptyCommunityRetryState();
      fixture.token = '';
      fixture.failure = new AuthFlowError('invalid_credentials', 'rejected', new ApiError('HTTP 500', 500,
        '{"msg":"用户名或密码错误Orz"}') as Error);
      expect(await recovery.refresh()).assertNull();
      expect(fixture.state.needsLogin).assertTrue();
      expect(credentials.clears).assertEqual(0);
    });
    it('community password rejection cannot clear saved school credentials', 0, async () => {
      const credentials = new Credentials();
      const login = new Login();
      login.failure = new AuthFlowError('invalid_credentials', 'community rejected');
      const model = new LoginRefreshCoordinator(credentials, login, false);
      expect(await model.refresh()).assertEqual('FAILED');
      expect(credentials.clears).assertEqual(0);
      expect(credentials.present).assertTrue();
    });
    it('clears the previous identity before opt-in and clears on opt-out', 0, async () => {
      const backend = new Backend(); const store = new SecureCredentialStore(backend, new Cipher(), new Codec());
      await applyLoginCredentialChoice(store, true, { username: 'next-user', password: 'fixture' });
      expect((await store.get())?.username).assertEqual('next-user');
      await applyLoginCredentialChoice(store, false, { username: 'next-user', password: 'fixture' });
      expect(await store.get()).assertNull();
    });
    it('writes only ciphertext and serializes clear after save', 0, async () => {
      const backend = new Backend(); const store = new SecureCredentialStore(backend, new Cipher(), new Codec());
      await store.save({ username: 'fixture', password: 'test-secret' });
      expect(backend.value).assertEqual('encrypted');
      expect((await store.get())?.password).assertEqual('test-secret');
      const save = store.save({ username: 'fixture', password: 'test-secret' });
      const clear = store.clear(); await save; await clear; expect(await store.get()).assertNull();
    });
    it('preserves credentials on transient and interaction failures', 0, async () => {
      const credentials = new Credentials(); const login = new Login(); const model = new LoginRefreshCoordinator(credentials, login);
      credentials.present = false; expect(await model.refresh()).assertEqual('INTERACTION_REQUIRED'); credentials.present = true;
      login.failure = new AuthFlowError('network_transient', 'offline'); expect(await model.refresh()).assertEqual('FAILED');
      login.failure = new AuthFlowError('sms_required', 'sms'); expect(await model.refresh()).assertEqual('INTERACTION_REQUIRED'); expect(credentials.clears).assertEqual(0);
      login.failure = new AuthFlowError('invalid_credentials', 'rejected'); expect(await model.refresh()).assertEqual('FAILED'); expect(credentials.clears).assertEqual(1);
    });
    it('returns BUSY without destroying valid state', 0, async () => {
      const credentials = new Credentials(); const login = new Login(); let resolve: () => void = () => {};
      login.pending = new Promise<void>(done => { resolve = done; }); const model = new LoginRefreshCoordinator(credentials, login);
      const pending = model.refresh(); expect(await model.refresh()).assertEqual('BUSY'); resolve(); expect(await pending).assertEqual('SUCCESS'); expect(credentials.clears).assertEqual(0);
    });
    it('retries authentication failures once and ignores network errors', 0, async () => {
      const login = new Login(); const model = new LoginRefreshCoordinator(new Credentials(), login); let calls = 0;
      try { await retryAfterLoginRefresh(async () => { calls++; throw new Error('auth'); }, error => error.message === 'auth', model); } catch (_) {}
      expect(calls).assertEqual(2); expect(login.calls).assertEqual(1);
      try { await retryAfterLoginRefresh(async () => { throw new Error('offline'); }, error => error.message === 'auth', model); } catch (_) {}
      expect(login.calls).assertEqual(1);
    });
    it('rejects unsupported HUKS envelopes before key operations', 0, async () => {
      let failed = false;
      try { await new HuksCredentialCipher().decrypt('{}'); } catch (_) { failed = true; }
      expect(failed).assertTrue();
    });
  });
}
