import { prepareTeachingCenter } from '../main/ets/services/school/TeachingCenterWarmup';
import { describe, it, expect } from '@ohos/hypium';
import { TeachingCenterRecovery, TeachingCenterRecoveryDeps, SchoolOperationIdentity, SchoolRecoveryResult, TeachingCenterOperationError, isTeachingCenterConnectionFailure } from '../main/ets/services/school/TeachingCenterRecovery';
import { StoredTeachingCenterRecovery, TeachingCenterRecoveryStorage } from '../main/ets/services/school/TeachingCenterRecoveryPlatform';
import { TeachingCenterError } from '../main/ets/services/school/TeachingCenterResponse';
import { SchoolLoginMode } from '../main/ets/services/school/SchoolAuthTypes';
import { authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { CredentialStore, SavedCredentials } from '../main/ets/services/auth/LoginRefreshCoordinator';
import { doOperationRequiresLogin, buildLoginHealthSummary } from '../main/ets/services/auth/LoginHealthService';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { SchoolAuthService, setWebvpnFingerprint } from '../main/ets/services/school/SchoolAuthService';
import { CookieDump } from '../main/ets/core/network/cookieJar';
import { CourseScheduleApiRepository } from '../main/ets/services/jw/courseScheduleApiRepository';

class ConnectionFailure extends Error { code: number; constructor(code: number) { super('fixture connection'); this.code = code; } }
class RecoveryFixture implements TeachingCenterRecoveryDeps {
  account: string | null = 'fixture'; calls: SchoolLoginMode[] = []; hold: Promise<void> | null = null;
  fail: Error | null = null;
  async username(): Promise<string | null> { return this.account; }
  async recover(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult> {
    this.calls.push(mode); if (this.hold) await this.hold;
    if (this.fail) throw this.fail;
    authenticationSession.assertCurrent(identity.revision);
    authenticationSession.changed('school'); return { mode, version: authenticationSession.domainVersion('school') };
  }
}
class Credentials implements CredentialStore {
  clears: number = 0; account: string = 'fixture';
  async get(): Promise<SavedCredentials | null> { return { username: this.account, password: 'fixture-secret' }; }
  async save(value: SavedCredentials): Promise<void> {}
  async clear(): Promise<void> { this.clears++; }
}
class RecoveryStorage implements TeachingCenterRecoveryStorage {
  account: string = 'fixture'; writes: number = 0; logins: number = 0;
  hold: Promise<void> | null = null;
  async getUsername(): Promise<string | null> { return this.account; }
  async save(mode: SchoolLoginMode, cookies: CookieDump): Promise<void> { this.writes++; authenticationSession.changed('school'); }
  async authenticate(username: string, password: string, mode: SchoolLoginMode, active: () => void): Promise<CookieDump> {
    this.logins++; if (this.hold) await this.hold; active(); return [];
  }
}
class FingerprintClient extends RcpSession {
  status: number = 302; requests: number = 0; redirect: boolean | undefined = true;
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.requests++; this.redirect = options?.autoRedirect;
    expect(url).assertContain('/set-fingerprint'); expect(options?.query?.['fingerprint']).assertEqual('fixture');
    return { statusCode: this.status, headers: { location: '/login' }, bodyText: '' };
  }
}
class RepoClient extends RcpSession {
  calls: number = 0; business: number = 0;
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> { return { statusCode: 200, headers: {}, bodyText: '' }; }
  async post(url: string, body?: string | ArrayBuffer | Uint8Array | Record<string, Object>, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.business++; if (this.business === 1) return { statusCode: 401, headers: {}, bodyText: '' };
    return { statusCode: 200, headers: {}, bodyText: '{"datas":{"cxxszhxqkb":{"rows":[]}}}' };
  }
}
class Courses extends CourseScheduleApiRepository { async restoreCookiesFromStorage(): Promise<void> {} }
class CallbackClient extends RcpSession {
  paths: string[] = []; rejectLanding: boolean = false;
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url);
    if (url.includes('sso.bit.edu.cn')) return { statusCode: 302, headers: { location: 'https://jxzxehallapp.bit.edu.cn/app?ticket=ST-fixture' }, bodyText: '' };
    if (url.includes('ticket=ST-fixture')) return { statusCode: 403, headers: {}, bodyText: 'Illegal refferer' };
    if (url.endsWith('/app') && this.paths.filter(path => path.endsWith('/app')).length === 1) return { statusCode: 302, headers: { location: 'https://sso.bit.edu.cn/cas/login?service=https%3A%2F%2Fjxzxehallapp.bit.edu.cn%2Fapp' }, bodyText: '' };
    return { statusCode: this.rejectLanding ? 403 : 200, headers: {}, bodyText: this.rejectLanding ? '<html>没有权限</html>' : '' };
  }
}
async function failure(operation: () => Promise<Object>): Promise<string> {
  try { await operation(); return ''; } catch (error) {
    if (error instanceof AuthFlowError) return error.kind;
    if (error instanceof TeachingCenterError) return error.kind;
    return 'other';
  }
}
function identity(): SchoolOperationIdentity { return { username: 'fixture', revision: authenticationSession.current(), version: authenticationSession.domainVersion('school') }; }
export default function teachingCenterRecoveryTest() {
  describe('Teaching center shared recovery budget', () => {
    it('recovers explicit expiry once in the same route without checking other business domains', 0, async () => {
      const f = new RecoveryFixture(); const recovery = new TeachingCenterRecovery(f); let calls = 0;
      expect(await recovery.run('inner', async mode => { calls++; if (calls === 1) throw new TeachingCenterError('session_expired', 'fixture'); return mode; })).assertEqual('inner');
      expect(calls).assertEqual(2); expect(f.calls.join(',')).assertEqual('inner');
    });
    it('DNS connect and timeout switch to the alternate route once', 0, async () => {
      for (const code of [1007900006, 1007900007, 1007900028]) {
        const f = new RecoveryFixture(); let calls = 0;
        expect(await new TeachingCenterRecovery(f).run('webvpn', async mode => { if (++calls === 1) throw new ConnectionFailure(code); return mode; })).assertEqual('inner');
        expect(calls).assertEqual(2); expect(f.calls.join(',')).assertEqual('inner');
      }
    });
    it('expiry followed by connection failure cannot consume another route retry', 0, async () => {
      const f = new RecoveryFixture(); let calls = 0;
      expect(await failure(async () => new TeachingCenterRecovery(f).run('inner', async () => {
        if (++calls === 1) throw new TeachingCenterError('session_expired', 'fixture'); throw new ConnectionFailure(1007900007);
      }))).assertEqual('connection'); expect(calls).assertEqual(2); expect(f.calls.length).assertEqual(1);
    });
    it('connection failure followed by expiry cannot authenticate again', 0, async () => {
      const f = new RecoveryFixture(); let calls = 0;
      expect(await failure(async () => new TeachingCenterRecovery(f).run('inner', async () => {
        if (++calls === 1) throw new ConnectionFailure(1007900007); throw new TeachingCenterError('session_expired', 'fixture');
      }))).assertEqual('session_expired'); expect(calls).assertEqual(2); expect(f.calls.length).assertEqual(1);
    });
    it('concurrent old-session failures share one renewal', 0, async () => {
      const f = new RecoveryFixture(); let release: () => void = () => {}; f.hold = new Promise<void>(resolve => { release = resolve; });
      const recovery = new TeachingCenterRecovery(f); const counts: number[] = [0, 0];
      const operations = [0, 1].map(index => recovery.run('inner', async () => { if (++counts[index] === 1) throw new TeachingCenterError('session_expired', 'fixture'); return 'ok'; }));
      while (!f.calls.length) await new Promise<void>(resolve => setTimeout(resolve, 1)); release();
      expect((await Promise.all(operations)).join(',')).assertEqual('ok,ok'); expect(f.calls.length).assertEqual(1);
    });
    it('a late 401 from the same rejected version reuses the completed recovery', 0, async () => {
      const f = new RecoveryFixture(); const recovery = new TeachingCenterRecovery(f); let release: () => void = () => {};
      const hold = new Promise<void>(resolve => { release = resolve; }); let lateCalls = 0;
      const late = recovery.run('inner', async () => { if (++lateCalls === 1) { await hold; throw new TeachingCenterError('session_expired', 'late'); } return 'ok'; });
      let calls = 0; await recovery.run('inner', async () => { if (++calls === 1) throw new TeachingCenterError('session_expired', 'first'); return 'ok'; });
      release(); expect(await late).assertEqual('ok'); expect(f.calls.length).assertEqual(1);
    });
    it('permission source gateway parse and unrelated errors never recover', 0, async () => {
      for (const error of [new TeachingCenterError('access_denied', ''), new TeachingCenterError('referer', ''), new TeachingCenterError('http', ''),
        new TeachingCenterError('format', ''), new TeachingCenterError('business', ''), new ConnectionFailure(1007900035), new Error('timeout in a parsing label')]) {
        const f = new RecoveryFixture(); await failure(async () => new TeachingCenterRecovery(f).run('inner', async () => { throw error; })); expect(f.calls.length).assertEqual(0);
      }
      expect(isTeachingCenterConnectionFailure(new AuthFlowError('interaction_cancelled', 'timeout'))).assertFalse();
    });
    it('failed recovery does not rerun business or erase credentials', 0, async () => {
      const f = new RecoveryFixture(); f.fail = new Error('server unavailable'); let calls = 0;
      expect(await failure(async () => new TeachingCenterRecovery(f).run('inner', async () => { calls++; throw new TeachingCenterError('session_expired', ''); }))).assertEqual('connection');
      expect(calls).assertEqual(1); expect(f.calls.length).assertEqual(1);
    });
    it('logout while recovery waits prevents a retry', 0, async () => {
      const f = new RecoveryFixture(); let release: () => void = () => {}; f.hold = new Promise<void>(resolve => { release = resolve; }); let calls = 0;
      const pending = failure(async () => new TeachingCenterRecovery(f).run('inner', async () => { calls++; throw new TeachingCenterError('session_expired', ''); }));
      while (!f.calls.length) await new Promise<void>(resolve => setTimeout(resolve, 1)); authenticationSession.invalidate(); release();
      expect(await pending).assertEqual('interaction_cancelled'); expect(calls).assertEqual(1);
    });
    it('account replacement before a 401 never starts recovery', 0, async () => {
      const f = new RecoveryFixture();
      expect(await failure(async () => new TeachingCenterRecovery(f).run('inner', async () => { f.account = 'other'; throw new TeachingCenterError('session_expired', ''); }))).assertEqual('interaction_cancelled');
      expect(f.calls.length).assertEqual(0);
    });
    it('the outer operation wrapper cannot add a third business call', 0, async () => {
      const f = new RecoveryFixture(); const recovery = new TeachingCenterRecovery(f); let calls = 0; let checks = 0;
      const result = await failure(async () => doOperationRequiresLogin(async () => recovery.run('inner', async () => {
        calls++; throw new TeachingCenterError('session_expired', 'fixture');
      }), async () => { checks++; return buildLoginHealthSummary({ ok: true, message: '' }, { ok: true, message: '' }); }, 'jxzx'));
      expect(result).assertEqual('session_expired'); expect(calls).assertEqual(2); expect(checks).assertEqual(0);
    });
    it('the production recovery commits business cookies after validation without clearing saved secrets', 0, async () => {
      const credentials = new Credentials(); const storage = new RecoveryStorage();
      const result = await new StoredTeachingCenterRecovery(credentials, storage).recover(identity(), 'webvpn');
      expect(result.mode).assertEqual('webvpn'); expect(storage.logins).assertEqual(1); expect(storage.writes).assertEqual(1); expect(credentials.clears).assertEqual(0);
    });
    it('the production recovery rejects logout before persistence and rejects another account credentials', 0, async () => {
      const credentials = new Credentials(); const storage = new RecoveryStorage(); let release: () => void = () => {};
      storage.hold = new Promise<void>(resolve => { release = resolve; });
      const pending = failure(async () => new StoredTeachingCenterRecovery(credentials, storage).recover(identity(), 'inner'));
      while (!storage.logins) await new Promise<void>(resolve => setTimeout(resolve, 1)); authenticationSession.invalidate(); release();
      expect(await pending).assertEqual('interaction_cancelled'); expect(storage.writes).assertEqual(0);
      credentials.account = 'other'; expect(await failure(async () => new StoredTeachingCenterRecovery(credentials, storage).recover(identity(), 'inner'))).assertEqual('interaction_required');
      expect(storage.logins).assertEqual(1); expect(credentials.clears).assertEqual(0);
    });
    it('normal WebVPN fingerprint redirects do not count as expired business sessions', 0, async () => {
      const client = new FingerprintClient(); await setWebvpnFingerprint(client, 'fixture');
      expect(client.requests).assertEqual(1); expect(client.redirect).assertFalse();
      client.status = 500; expect(await failure(async () => { await setWebvpnFingerprint(client, 'fixture'); return ''; })).assertEqual('http');
    });
    it('a teaching-center callback source error is followed by an independent verified home', 0, async () => {
      const client = new CallbackClient(); const auth = new SchoolAuthService({ client });
      auth.restoreCookieDump([{ name: 'TGC', value: 'fixture', domain: 'sso.bit.edu.cn', path: '/', secure: true, httpOnly: true }]);
      await auth.loginInnerTargetWithSession('https://jxzxehallapp.bit.edu.cn/app', 'jxzxehall');
      await prepareTeachingCenter(client, 'https://jxzxehallapp.bit.edu.cn');
      expect(client.paths.length).assertEqual(7);
      client.rejectLanding = true;
      expect(await failure(async () => { await prepareTeachingCenter(client, 'https://jxzxehallapp.bit.edu.cn'); return ''; })).assertEqual('access_denied');
    });
    it('the main-login preflight validates all teaching resources before reporting success', 0, async () => {
      const client = new CallbackClient();
      const auth = new SchoolAuthService();
      await auth.validateTeachingCenterSession('https://jxzxehallapp.bit.edu.cn', 'kxjasbyMobile', client);
      expect(client.paths.length).assertEqual(4);
      client.rejectLanding = true;
      expect(await failure(async () => {
        await auth.validateTeachingCenterSession('https://jxzxehallapp.bit.edu.cn', 'kxjasbyMobile', client);
        return '';
      })).assertEqual('access_denied');
    });
    it('a non-teaching callback source error is never treated as an authenticated landing', 0, async () => {
      const client = new CallbackClient(); const auth = new SchoolAuthService({ client });
      auth.restoreCookieDump([{ name: 'TGC', value: 'fixture', domain: 'sso.bit.edu.cn', path: '/', secure: true, httpOnly: true }]);
      expect(await failure(async () => auth.loginInnerTargetWithSession('https://jxzxehallapp.bit.edu.cn/app', 'lexue'))).assertEqual('other');
    });
    it('the actual course repository renews and reissues a 401 business request once', 0, async () => {
      const f = new RecoveryFixture(); const client = new RepoClient();
      const repo = new Courses({ client, recovery: new TeachingCenterRecovery(f), identityReader: { username: async () => 'fixture' } });
      expect((await repo.getCourses('2026-2027-1')).length).assertEqual(0); expect(client.business).assertEqual(2); expect(f.calls.length).assertEqual(1);
    });
  });
}
