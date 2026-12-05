import { describe, it, expect } from '@ohos/hypium';
import SimpleCookieJar, { CookieDump } from '../main/ets/core/network/cookieJar';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { TeachingCenterPool, TeachingCenterPreparation } from '../main/ets/services/school/TeachingCenterPool';
import { TeachingCenterScope, TeachingCenterIdentityReader } from '../main/ets/services/school/TeachingCenterScope';
import { AuthenticationSession, authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { TeachingCenterError } from '../main/ets/services/school/TeachingCenterResponse';
import { CourseTermRepository } from '../main/ets/services/jw/courseTermRepository';
import { CourseScheduleApiRepository } from '../main/ets/services/jw/courseScheduleApiRepository';
import { ExamScheduleRepository } from '../main/ets/services/jw/examScheduleRepository';
import { FreeClassroomRepository } from '../main/ets/services/jw/freeClassroomRepository';
import { TeachingCenterRecovery, TeachingCenterRecoveryDeps, SchoolOperationIdentity,
  SchoolRecoveryResult } from '../main/ets/services/school/TeachingCenterRecovery';
import { SchoolLoginMode } from '../main/ets/services/school/SchoolAuthTypes';

const BASE = 'https://jxzxehallapp.bit.edu.cn';
function cookies(value: string = 'input', expires?: number): CookieDump {
  return [{ name: 'SESSION', value, domain: 'jxzxehallapp.bit.edu.cn', path: '/', secure: true, httpOnly: true, expires }];
}
// Local Hypium mocks @ohos.url; inspect actual jar entries here. Device coverage also verifies URL headers.
function cookieValues(jar: SimpleCookieJar): string {
  return jar.dump().filter(cookie => !cookie.expires || cookie.expires > Date.now())
    .map(cookie => cookie.name + '=' + cookie.value).join('; ');
}
class Gate {
  release: () => void = () => {};
  start: () => void = () => {};
  ready: Promise<void> = new Promise<void>(resolve => { this.start = resolve; });
  hold: Promise<void> = new Promise<void>(resolve => { this.release = resolve; });
  async wait(): Promise<void> { this.start(); await this.hold; }
}
class Client extends RcpSession {
  paths: string[] = [];
  headers: string[] = [];
  failPath: string = '';
  hold: Gate | null = null;
  readonly jar: SimpleCookieJar;
  constructor(jar: SimpleCookieJar) { super({ cookieJar: jar }); this.jar = jar; }
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url); this.headers.push(cookieValues(this.jar));
    if (this.hold) await this.hold.wait();
    if (this.failPath && url.includes(this.failPath)) return { statusCode: 503, headers: {}, bodyText: '' };
    this.jar.updateFromSetCookie(BASE + url, 'business=shared; Domain=jxzxehallapp.bit.edu.cn; Path=/; Secure; HttpOnly');
    return { statusCode: 200, headers: {}, bodyText: '' };
  }
}
class Fixture {
  session: AuthenticationSession = new AuthenticationSession();
  pool: TeachingCenterPool = new TeachingCenterPool(this.session);
  owner: string | null = 'owner';
  input: CookieDump = cookies();
  first: SimpleCookieJar = new SimpleCookieJar();
  second: SimpleCookieJar = new SimpleCookieJar();
  firstClient: Client = new Client(this.first);
  secondClient: Client = new Client(this.second);
  bootstraps: number = 0;
  restoreFail: boolean = false;
  async run(jar: SimpleCookieJar = this.first, client: Client = this.firstClient,
    app: string = 'wdkbby', route: string = 'inner', base: string = BASE,
    operation: (active: () => void) => Promise<string> = async () => cookieValues(jar)): Promise<string> {
    const preparation: TeachingCenterPreparation = { app, baseUrl: base, client,
      bootstrap: async active => { active(); this.bootstraps++; } };
    return this.pool.run(jar, route, async () => this.owner, async () => {
      if (this.restoreFail) throw new Error('fixture source read');
      jar.restoreFromDump(this.input);
    }, preparation, operation);
  }
  count(path: string): number {
    return this.firstClient.paths.concat(this.secondClient.paths).filter(value => value.includes(path)).length;
  }
}
async function failure(operation: () => Promise<void>): Promise<string> {
  try { await operation(); return ''; } catch (error) {
    if (error instanceof AuthFlowError || error instanceof TeachingCenterError) return error.kind;
    return error instanceof Error ? error.message : 'error';
  }
}
class Identity implements TeachingCenterIdentityReader {
  async username(): Promise<string | null> { return 'fixture'; }
}
class ProductionClient extends RcpSession {
  static paths: string[] = [];
  static requests: string[] = [];
  static rejected: number = 0;
  private jar: SimpleCookieJar;
  constructor(jar: SimpleCookieJar) { super({ cookieJar: jar }); this.jar = jar; }
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    ProductionClient.paths.push(url);
    ProductionClient.requests.push(cookieValues(this.jar));
    this.jar.updateFromSetCookie(BASE + url, 'business=shared; Domain=jxzxehallapp.bit.edu.cn; Path=/; Secure; HttpOnly');
    if (url.includes('dqxnxq.do')) return { statusCode: 200, headers: {}, bodyText: '{"currentTerm":"2026-2027-1"}' };
    if (url.includes('ggzdpx')) return { statusCode: 200, headers: {}, bodyText: '{"datas":{"ggzdpx":{"rows":[]}}}' };
    return { statusCode: 200, headers: {}, bodyText: '' };
  }
  async post(url: string, body?: string | ArrayBuffer | Uint8Array | Record<string, Object>,
    options?: RcpRequestOptions): Promise<RcpResponseData> {
    ProductionClient.paths.push(url);
    ProductionClient.requests.push(cookieValues(this.jar));
    if (url.includes('cxxszhxqkb') && ProductionClient.rejected-- > 0) {
      return { statusCode: 401, headers: {}, bodyText: '' };
    }
    let name = '';
    if (url.includes('cxxszhxqkb')) name = 'cxxszhxqkb';
    if (url.includes('cxxsksap')) name = 'cxxsksap';
    return { statusCode: 200, headers: {}, bodyText: '{"datas":{"' + name + '":{"rows":[]}}}' };
  }
}
class Terms extends CourseTermRepository {
  bootstrapCalls: number = 0;
  async restoreCookiesFromStorage(): Promise<void> {}
  protected async ensureTeachingCenterSession(active: () => void): Promise<void> { active(); this.bootstrapCalls++; }
}
class Courses extends CourseScheduleApiRepository { async restoreCookiesFromStorage(): Promise<void> {} }
class Exams extends ExamScheduleRepository { async restoreCookiesFromStorage(): Promise<void> {} }
class Rooms extends FreeClassroomRepository { async restoreWebvpnCookiesFromStorage(): Promise<void> {} }
class Recovery implements TeachingCenterRecoveryDeps {
  calls: number = 0;
  async username(): Promise<string | null> { return 'fixture'; }
  async recover(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult> {
    this.calls++;
    return authenticationSession.commit(identity.revision, async (): Promise<SchoolRecoveryResult> => {
      authenticationSession.changed('school');
      return { mode, version: authenticationSession.domainVersion('school') };
    });
  }
}

export default function teachingCenterPoolTest() {
  describe('Shared teaching center business initialization and cookies', () => {
    it('restores successful business cookies into a different real transport jar before skipping common warmup', 0, async () => {
      const f = new Fixture(); await f.run();
      const result = await f.run(f.second, f.secondClient, 'wdksapMobile');
      expect(result).assertContain('business=shared');
      expect(f.count('wdkbby/*default')).assertEqual(1);
      expect(f.count('getAppConfig')).assertEqual(1); expect(f.count('i18n')).assertEqual(1);
      expect(f.count('wdksapMobile/*default')).assertEqual(1); expect(f.bootstraps).assertEqual(1);
      expect(f.secondClient.headers[0]).assertContain('business=shared');
    });
    it('serializes different repository consumers of the same route without losing response cookies', 0, async () => {
      const f = new Fixture(); f.firstClient.hold = new Gate();
      const first = f.run(); await f.firstClient.hold.ready;
      const second = f.run(f.second, f.secondClient, 'kxjas');
      expect(f.secondClient.paths.length).assertEqual(0);
      f.firstClient.hold.release(); await first; expect(await second).assertContain('business=shared');
      expect(f.count('getAppConfig')).assertEqual(1);
    });
    it('separates route and base URL while preserving app initialization within a lane', 0, async () => {
      const f = new Fixture(); await f.run();
      await f.run(f.second, f.secondClient, 'wdkbby', 'webvpn');
      await f.run(f.second, f.secondClient, 'wdkbby', 'inner', 'https://other.bit.edu.cn');
      expect(f.count('getAppConfig')).assertEqual(3);
    });
    it('does not merge cookie identity after a path domain or content change', 0, async () => {
      const f = new Fixture(); await f.run();
      f.input[0].value = 'new'; await f.run(f.second, f.secondClient);
      f.input[0].path = '/jwapp'; await f.run();
      f.input[0].domain = 'bit.edu.cn'; await f.run(f.second, f.secondClient);
      expect(f.count('getAppConfig')).assertEqual(4);
    });
    it('ignores source expiry drift but invalidates truly expired shared business cookies', 0, async () => {
      const f = new Fixture(); f.input = cookies('input', Date.now() + 100000); await f.run();
      f.input[0].expires = Date.now() + 200000; await f.run(f.second, f.secondClient);
      expect(f.count('getAppConfig')).assertEqual(1);
      await f.run(f.first, f.firstClient, 'wdkbby', 'inner', BASE, async () => {
        f.first.updateFromSetCookie(BASE, 'short=gone; Max-Age=0; Path=/'); return 'ok';
      });
      await f.run(f.second, f.secondClient); expect(f.count('getAppConfig')).assertEqual(2);
    });
    it('invalidates public and target preparation after any business failure', 0, async () => {
      const f = new Fixture(); await f.run();
      expect(await failure(async () => {
        await f.run(f.second, f.secondClient, 'kxjas', 'inner', BASE, async () => { throw new Error('fixture business'); });
      })).assertEqual('fixture business');
      expect(f.second.dump().length).assertEqual(0);
      await f.run(); expect(f.count('getAppConfig')).assertEqual(2);
      expect(f.bootstraps).assertEqual(2);
    });
    it('failed target initialization never leaves common preparation reusable', 0, async () => {
      const f = new Fixture(); await f.run(); f.secondClient.failPath = 'wdksapMobile';
      expect(await failure(async () => { await f.run(f.second, f.secondClient, 'wdksapMobile'); })).assertEqual('http');
      f.secondClient.failPath = ''; await f.run();
      expect(f.count('getAppConfig')).assertEqual(2);
    });
    it('a failed common resource is retried in full rather than marking partial initialization reusable', 0, async () => {
      const f = new Fixture(); f.firstClient.failPath = 'i18n';
      expect(await failure(async () => { await f.run(); })).assertEqual('http');
      expect(f.count('getAppConfig')).assertEqual(1);
      await f.run(f.second, f.secondClient);
      expect(f.count('wdkbby/*default')).assertEqual(2); expect(f.count('getAppConfig')).assertEqual(2);
    });
    it('propagates deletion of response cookies to the next transport instead of restoring an old business cookie', 0, async () => {
      const f = new Fixture(); await f.run();
      await f.run(f.first, f.firstClient, 'wdkbby', 'inner', BASE, async () => {
        f.first.updateFromSetCookie(BASE, 'business=; Domain=jxzxehallapp.bit.edu.cn; Max-Age=0; Path=/');
        f.first.getCookieHeader(BASE);
        // Local URL mocks can still drop expired entries through the next canonical restore.
        f.first.restoreFromDump(f.first.dump());
        return '';
      });
      const result = await f.run(f.second, f.secondClient);
      expect(result.includes('business=shared')).assertFalse();
    });
    it('restoring persisted cookies failure clears previously committed shared state', 0, async () => {
      const f = new Fixture(); await f.run(); f.restoreFail = true;
      expect(await failure(async () => { await f.run(f.second, f.secondClient); })).assertContain('source read');
      f.restoreFail = false; await f.run(); expect(f.count('getAppConfig')).assertEqual(2);
    });
    it('reinitializes after reauthentication logout and account changes', 0, async () => {
      const f = new Fixture(); await f.run(); f.session.changed('school'); await f.run();
      f.session.invalidate(); await f.run(); f.owner = 'other'; await f.run();
      expect(f.count('getAppConfig')).assertEqual(4);
    });
    it('queued old-account requests do not adopt the next account', 0, async () => {
      const f = new Fixture(); f.firstClient.hold = new Gate();
      const first = failure(async () => { await f.run(); }); await f.firstClient.hold.ready;
      const second = failure(async () => { await f.run(f.second, f.secondClient); });
      f.owner = 'other'; f.session.invalidate(); f.firstClient.hold.release();
      expect(await first).assertEqual('interaction_cancelled'); expect(await second).assertEqual('interaction_cancelled');
      expect(f.secondClient.paths.length).assertEqual(0);
    });
    it('a silent account change during network work discards cookies and late results', 0, async () => {
      const f = new Fixture();
      expect(await failure(async () => {
        await f.run(f.first, f.firstClient, 'wdkbby', 'inner', BASE, async () => { f.owner = 'other'; return 'late'; });
      })).assertEqual('interaction_cancelled');
      await f.run(f.second, f.secondClient); expect(f.count('getAppConfig')).assertEqual(2);
    });
    it('explicit invalidation during warmup prevents remaining resources and business calls', 0, async () => {
      const f = new Fixture(); f.firstClient.hold = new Gate();
      const pending = failure(async () => { await f.run(); }); await f.firstClient.hold.ready;
      f.pool.clear(); f.firstClient.hold.release();
      expect(await pending).assertEqual('interaction_cancelled');
      expect(f.firstClient.paths.length).assertEqual(1);
      await f.run(f.second, f.secondClient); expect(f.count('getAppConfig')).assertEqual(1);
    });
    it('a cancelled queued consumer stops before restore without disturbing a valid completed session', 0, async () => {
      const f = new Fixture(); f.firstClient.hold = new Gate(); let active = true; let restored = false;
      const first = f.run(); await f.firstClient.hold.ready;
      const second = failure(async () => {
        await f.pool.run(f.second, 'inner', async () => f.owner, async () => { restored = true; },
          { app: 'kxjas', client: f.secondClient, baseUrl: BASE, isActive: () => active }, async () => '');
      });
      active = false; f.firstClient.hold.release(); await first;
      expect(await second).assertEqual('interaction_cancelled'); expect(restored).assertFalse();
      await f.run(f.second, f.secondClient); expect(f.count('getAppConfig')).assertEqual(1);
    });
    it('an identity read rejection cannot clear another operation jar while that operation is running', 0, async () => {
      const f = new Fixture(); f.firstClient.hold = new Gate();
      const first = f.run(); await f.firstClient.hold.ready;
      const second = failure(async () => {
        await f.pool.run(f.first, 'inner', async () => { throw new Error('fixture identity'); },
          async () => {}, { app: 'wdkbby', client: f.firstClient, baseUrl: BASE }, async () => '');
      });
      expect(f.first.dump().length).assertEqual(1);
      f.firstClient.hold.release(); await first; expect(await second).assertContain('fixture identity');
      await f.run(f.second, f.secondClient); expect(f.count('getAppConfig')).assertEqual(1);
    });
    it('missing identity does not restore or initialize a business session', 0, async () => {
      const f = new Fixture(); f.owner = null;
      expect(await failure(async () => { await f.run(); })).assertEqual('interaction_required');
      expect(f.firstClient.paths.length).assertEqual(0);
    });
    it('separate scope adapters explicitly sharing a pool reuse actual cookies and app flags', 0, async () => {
      const pool = new TeachingCenterPool(); const owner = new Identity();
      const first = new TeachingCenterScope(owner, pool); const second = new TeachingCenterScope(owner, pool);
      const jarA = new SimpleCookieJar(); const jarB = new SimpleCookieJar();
      const clientA = new Client(jarA); const clientB = new Client(jarB);
      await first.run(jarA, 'inner:' + BASE, async () => { jarA.restoreFromDump(cookies()); }, async () => {},
        async () => '', { app: 'wdkbby', client: clientA, baseUrl: BASE });
      const result = await second.run(jarB, 'inner:' + BASE, async () => { jarB.restoreFromDump(cookies()); }, async () => {},
        async () => cookieValues(jarB), { app: 'wdksapMobile', client: clientB, baseUrl: BASE });
      expect(result).assertContain('business=shared'); expect(clientB.paths.length).assertEqual(1);
    });
    it('real term course exam and room repositories share initialization and response cookies', 0, async () => {
      ProductionClient.paths = []; ProductionClient.requests = [];
      const pool = new TeachingCenterPool(); const owner = new Identity();
      const factory = (jar: SimpleCookieJar): RcpSession => new ProductionClient(jar);
      const terms = new Terms({ mode: 'inner', clientFactory: factory, identityReader: owner, teachingPool: pool, recovery: null });
      const courses = new Courses({ mode: 'inner', clientFactory: factory, identityReader: owner, teachingPool: pool, recovery: null });
      const exams = new Exams({ mode: 'inner', clientFactory: factory, identityReader: owner, teachingPool: pool, recovery: null });
      const rooms = new Rooms({ mode: 'inner', clientFactory: factory, identityReader: owner, teachingPool: pool, recovery: null });
      expect(await terms.getCurrentTerm()).assertEqual('2026-2027-1');
      await courses.getCourses('2026-2027-1'); await exams.getExams('2026-2027-1'); await rooms.getCampusInfos();
      expect(ProductionClient.paths.filter(path => path.includes('getAppConfig')).length).assertEqual(1);
      expect(ProductionClient.paths.filter(path => path.includes('i18n.do')).length).assertEqual(1);
      expect(ProductionClient.paths.filter(path => path.includes('wdksapMobile/*default')).length).assertEqual(1);
      expect(ProductionClient.paths.filter(path => path.includes('kxjasbyMobile/*default')).length).assertEqual(1);
      expect(ProductionClient.requests.slice(1).every(header => header.includes('business=shared'))).assertTrue();
      expect(terms.bootstrapCalls).assertEqual(1);
    });
    it('a shared-pool failure releases its queue before one authentication recovery and business retry', 0, async () => {
      ProductionClient.paths = []; ProductionClient.requests = []; ProductionClient.rejected = 1;
      const pool = new TeachingCenterPool(); const deps = new Recovery(); const recovery = new TeachingCenterRecovery(deps);
      const factory = (jar: SimpleCookieJar): RcpSession => new ProductionClient(jar);
      const courses = new Courses({ mode: 'inner', clientFactory: factory, identityReader: new Identity(),
        teachingPool: pool, recovery, cookieLoader: async () => cookies() });
      expect((await courses.getCourses('2026-2027-1')).length).assertEqual(0);
      expect(deps.calls).assertEqual(1);
      expect(ProductionClient.paths.filter(path => path.includes('cxxszhxqkb')).length).assertEqual(2);
      expect(ProductionClient.paths.filter(path => path.includes('getAppConfig')).length).assertEqual(2);
    });
    it('a second 401 after pool invalidation cannot trigger a third request', 0, async () => {
      ProductionClient.paths = []; ProductionClient.requests = []; ProductionClient.rejected = 2;
      const pool = new TeachingCenterPool(); const deps = new Recovery(); const recovery = new TeachingCenterRecovery(deps);
      const courses = new Courses({ mode: 'inner', clientFactory: jar => new ProductionClient(jar),
        identityReader: new Identity(), teachingPool: pool, recovery, cookieLoader: async () => cookies() });
      expect(await failure(async () => { await courses.getCourses('2026-2027-1'); })).assertEqual('session_expired');
      expect(deps.calls).assertEqual(1);
      expect(ProductionClient.paths.filter(path => path.includes('cxxszhxqkb')).length).assertEqual(2);
      ProductionClient.rejected = 0;
    });
  });
}
