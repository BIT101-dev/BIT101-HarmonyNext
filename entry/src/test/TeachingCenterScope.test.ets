import { describe, it, expect } from '@ohos/hypium';
import SimpleCookieJar, { CookieDump } from '../main/ets/core/network/cookieJar';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { TeachingCenterScope, TeachingCenterIdentityReader } from '../main/ets/services/school/TeachingCenterScope';
import { prepareTeachingCenter } from '../main/ets/services/school/TeachingCenterWarmup';
import { TeachingCenterError } from '../main/ets/services/school/TeachingCenterResponse';
import { authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { SchoolAuthService } from '../main/ets/services/school/SchoolAuthService';
import { CourseTermRepository } from '../main/ets/services/jw/courseTermRepository';
import { FreeClassroomRepository } from '../main/ets/services/jw/freeClassroomRepository';
import { doOperationRequiresLogin, buildLoginHealthSummary } from '../main/ets/services/auth/LoginHealthService';

class Identity implements TeachingCenterIdentityReader {
  account: string | null = 'a';
  async username(): Promise<string | null> { return this.account; }
}
function cookies(value: string, expires?: number): CookieDump {
  return [{ name: 'session', value, domain: 'jxzxehallapp.bit.edu.cn', path: '/', secure: true, httpOnly: true, expires }];
}
class ScopeFixture {
  owner: Identity = new Identity(); jar: SimpleCookieJar = new SimpleCookieJar();
  scope: TeachingCenterScope = new TeachingCenterScope(this.owner);
  source: CookieDump = cookies('input'); prepares: number = 0; operations: number = 0;
  waiting: Promise<void> | null = null; fail: boolean = false;
  async run(route: string = 'inner'): Promise<string> {
    return this.scope.run(this.jar, route, async () => { this.jar.restoreFromDump(this.source); },
      async (active) => { this.prepares++; if (this.waiting) await this.waiting; active(); this.jar.restoreFromDump(cookies('prepared')); },
      async (active) => { active(); this.operations++; if (this.fail) throw new Error('fixture failure'); return this.jar.dump()[0].value; });
  }
}
class WarmupClient extends RcpSession {
  paths: string[] = []; referers: string[] = []; rejects: number = 1;
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url); this.referers.push(options?.headers?.['Referer'] ?? '');
    if (this.rejects-- > 0) return { statusCode: 403, bodyText: 'Illegal refferer', headers: {} };
    return { statusCode: 200, bodyText: '', headers: {} };
  }
}
class SessionOnlyClient extends RcpSession {
  paths: string[] = [];
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url);
    if (url.includes('sso.bit.edu.cn')) return { statusCode: 200, bodyText: '<html>login</html>', headers: {} };
    return { statusCode: 302, bodyText: '', headers: { location: 'https://sso.bit.edu.cn/cas/login?service=https%3A%2F%2Fjxzxehallapp.bit.edu.cn%2Fapp' } };
  }
}
class TermClient extends RcpSession {
  paths: string[] = []; failed: boolean = false; hold: Promise<void> | null = null;
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url); if (this.hold) await this.hold;
    if (url.includes('dqxnxq')) return { statusCode: 200, headers: {}, bodyText: this.failed ? '{}' : '{"currentTerm":"2026-2027-1"}' };
    if (url.includes('xnxqcx')) return { statusCode: 200, headers: {}, bodyText: '{"datas":{"xnxqcx":{"rows":[]}}}' };
    if (url.includes('ggzdpx')) return { statusCode: 200, headers: {}, bodyText: '{"datas":{"ggzdpx":{"rows":[]}}}' };
    return { statusCode: 200, headers: {}, bodyText: '' };
  }
}
class Terms extends CourseTermRepository {
  bootstraps: number = 0;
  async restoreCookiesFromStorage(): Promise<void> {}
  protected async ensureTeachingCenterSession(active: () => void): Promise<void> { active(); this.bootstraps++; }
}
class Rooms extends FreeClassroomRepository { async restoreWebvpnCookiesFromStorage(): Promise<void> {} }
async function cancelled(operation: () => Promise<Object>): Promise<string> {
  try { await operation(); return ''; } catch (error) { return error instanceof AuthFlowError ? error.kind : 'other'; }
}
export default function teachingCenterScopeTest() {
  describe('Teaching center preparation identity', () => {
    it('serializes concurrent operations in one jar and reuses prepared business cookies', 0, async () => {
      const f = new ScopeFixture(); expect((await Promise.all([f.run(), f.run()])).join(',')).assertEqual('prepared,prepared');
      expect(f.prepares).assertEqual(1); expect(f.operations).assertEqual(2);
    });
    it('invalidates preparation when route account or cookie content changes', 0, async () => {
      const f = new ScopeFixture(); await f.run(); await f.run('webvpn');
      f.owner.account = 'b'; await f.run('webvpn'); f.source = cookies('new-input'); await f.run('webvpn');
      expect(f.prepares).assertEqual(4);
    });
    it('ignores cookie expiry timestamp drift but not content or scope changes', 0, async () => {
      const f = new ScopeFixture(); f.source = cookies('input', Date.now() + 100000); await f.run();
      f.source = cookies('input', Date.now() + 200000); await f.run(); expect(f.prepares).assertEqual(1);
      f.source[0].path = '/jwapp'; await f.run(); expect(f.prepares).assertEqual(2);
    });
    it('reprepares after failure and does not retain a failed transport jar', 0, async () => {
      const f = new ScopeFixture(); await f.run(); f.fail = true;
      try { await f.run(); } catch (_) {}
      expect(f.jar.dump().length).assertEqual(0); f.fail = false; await f.run(); expect(f.prepares).assertEqual(2);
    });
    it('school reauthentication invalidates preparation even for identical cookies', 0, async () => {
      const f = new ScopeFixture(); await f.run(); authenticationSession.changed('school'); await f.run();
      expect(f.prepares).assertEqual(2);
    });
    it('logout during warmup stops later business calls and discards late cookies', 0, async () => {
      const f = new ScopeFixture(); let release: () => void = () => {};
      f.waiting = new Promise<void>(resolve => { release = resolve; }); const pending = cancelled(() => f.run());
      while (!f.prepares) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.invalidate(); release(); expect(await pending).assertEqual('interaction_cancelled');
      expect(f.operations).assertEqual(0); expect(f.jar.dump().length).assertEqual(0);
    });
    it('queued requests cannot adopt a later school login', 0, async () => {
      const f = new ScopeFixture(); let release: () => void = () => {};
      f.waiting = new Promise<void>(resolve => { release = resolve; });
      const first = cancelled(() => f.run()); const queued = cancelled(() => f.run());
      while (!f.prepares) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.changed('school'); release();
      expect(await first).assertEqual('interaction_cancelled'); expect(await queued).assertEqual('interaction_cancelled');
      expect(f.operations).assertEqual(0);
    });
    it('a late business result is rejected when its account changes without changing the token', 0, async () => {
      const owner = new Identity(); const scope = new TeachingCenterScope(owner); const jar = new SimpleCookieJar();
      const result = await cancelled(async () => scope.run(jar, 'inner', async () => { jar.restoreFromDump(cookies('a')); },
        async () => {}, async () => { owner.account = 'b'; return 'late-a-result'; }));
      expect(result).assertEqual('interaction_cancelled'); expect(jar.dump().length).assertEqual(0);
    });
    it('failure while loading persisted cookies clears previously prepared state', 0, async () => {
      const f = new ScopeFixture(); await f.run();
      try { await f.scope.run(f.jar, 'inner', async () => { throw new Error('read failed'); }, async () => {}, async () => ''); } catch (_) {}
      expect(f.jar.dump().length).assertEqual(0); await f.run(); expect(f.prepares).assertEqual(2);
    });
    it('missing school identity fails before restoring cookies or making requests', 0, async () => {
      const f = new ScopeFixture(); f.owner.account = null;
      expect(await cancelled(() => f.run())).assertEqual('interaction_required'); expect(f.prepares).assertEqual(0);
    });
    it('one referer failure opens the same home independently and continues preparation', 0, async () => {
      const client = new WarmupClient(); await prepareTeachingCenter(client, 'https://fixture');
      expect(client.paths.length).assertEqual(4); expect(client.paths[0]).assertEqual(client.paths[1]);
      expect(client.referers[0]).assertEqual('https://fixture/'); expect(client.referers[1]).assertEqual('');
    });
    it('repeated referer failure stops after one independent retry without authentication', 0, async () => {
      const client = new WarmupClient(); client.rejects = 2; let kind = '';
      try { await prepareTeachingCenter(client, 'https://fixture'); } catch (error) { kind = (error as TeachingCenterError).kind; }
      expect(kind).assertEqual('referer'); expect(client.paths.length).assertEqual(2);
    });
    it('session-only target bootstrap never sends blank credentials to a TGT endpoint', 0, async () => {
      const client = new SessionOnlyClient(); const auth = new SchoolAuthService({ client });
      const dump = cookies('cas'); dump[0].domain = 'sso.bit.edu.cn'; dump[0].name = 'TGC'; auth.restoreCookieDump(dump);
      let failed = false; try { await auth.loginInnerTargetWithSession('https://jxzxehallapp.bit.edu.cn/app', 'jxzxehall'); } catch (_) { failed = true; }
      expect(failed).assertTrue(); expect(client.paths.length).assertEqual(2);
      expect(client.paths.some(path => path.includes('/cas/v1/tickets'))).assertFalse();
    });
    it('term queries reuse one target bootstrap and prepare again after malformed business data', 0, async () => {
      const client = new TermClient(); const terms = new Terms({ client, recovery: null, identityReader: new Identity() });
      await terms.getCurrentTerm(); await terms.getTermList(); expect(terms.bootstraps).assertEqual(1);
      client.failed = true; try { await terms.getCurrentTerm(); } catch (_) {}
      client.failed = false; await terms.getCurrentTerm(); expect(terms.bootstraps).assertEqual(2);
    });
    it('classroom repositories restore and prepare once across repeated campus queries', 0, async () => {
      const client = new TermClient(); const rooms = new Rooms({ client, recovery: null, identityReader: new Identity() });
      await rooms.getCampusInfos(); await rooms.getCampusInfos(); expect(client.paths.length).assertEqual(6);
    });
    it('cancelled school operations bypass health checks and cannot retry as a new account', 0, async () => {
      let checks = 0; let operations = 0;
      const kind = await cancelled(async () => doOperationRequiresLogin(async () => {
        operations++; throw new AuthFlowError('interaction_cancelled', 'changed');
      }, async () => { checks++; return buildLoginHealthSummary({ ok: true, message: '' }, { ok: true, message: '' }); }, 'jxzx'));
      expect(kind).assertEqual('interaction_cancelled'); expect(checks).assertEqual(0); expect(operations).assertEqual(1);
    });
  });
}
