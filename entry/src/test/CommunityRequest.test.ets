import { describe, it, expect } from '@ohos/hypium';
import { ApiError, HttpClient, HttpRequest, HttpResponse } from '../main/ets/core/network/httpClient';
import { Bit101Client } from '../main/ets/core/network/bit101Session';
import { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { AuthRetryHook, CommunityRequestSession, RejectedCommunityRequest, registerAuthRetryHook } from '../main/ets/core/network/AuthRetryHook';
import { authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { LoginHealthService, LoginHealthSummary, buildLoginHealthSummary } from '../main/ets/services/auth/LoginHealthService';

const BASE = 'https://bit101.flwfdd.xyz';

class RetryFixture implements AuthRetryHook {
  username: string = 'account-a';
  cookie: string = 'old-token';
  calls: number = 0;
  duringRefresh: () => Promise<void> = async () => {};
  async readSession(): Promise<CommunityRequestSession> { return { username: this.username, cookie: this.cookie }; }
  async getFakeCookie(): Promise<string | null> { return this.cookie || null; }
  async drain(): Promise<void> {}
  async refreshCookie(request: RejectedCommunityRequest): Promise<string | null> {
    expect(request.username).assertEqual('account-a');
    expect(request.cookie).assertEqual('old-token');
    this.calls++;
    this.cookie = 'renewed-token';
    await this.duringRefresh();
    return 'renewed-token';
  }
}

class WireFixture {
  cookies: string[] = [];
  bodies: string[] = [];
  urls: string[] = [];
  status: number = 401;
  retryStatus: number = 200;
  first: () => Promise<void> = async () => {};
  async send(url: string, headers?: Record<string, string>, body?: Object): Promise<number> {
    this.urls.push(url);
    this.cookies.push(headers?.['fake-cookie'] ?? '');
    this.bodies.push(JSON.stringify(body));
    if (this.cookies.length === 1) { const status = this.status; await this.first(); return status; }
    return this.retryStatus;
  }
}

class FixtureHttp extends HttpClient {
  private wire: WireFixture;
  constructor(wire: WireFixture) { super(BASE); this.wire = wire; }
  protected async requestOnce<T>(req: HttpRequest): Promise<HttpResponse<T>> {
    const status = await this.wire.send(req.url, req.headers, req.json);
    if (status !== 200) throw new ApiError('fixture HTTP rejection', status);
    return { status, headers: {}, text: '' };
  }
}
interface FixtureRcpOptions extends RcpRequestOptions {
  body?: string | ArrayBuffer | Uint8Array | Record<string, Object>;
}
class FixtureRcp extends Bit101Client {
  private wire: WireFixture;
  constructor(wire: WireFixture, fixture: RetryFixture) { super({ baseUrl: BASE }, fixture); this.wire = wire; }
  protected async fetchOnce(
    method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'HEAD' | 'OPTIONS' | 'PATCH',
    url: string, options?: FixtureRcpOptions
  ): Promise<RcpResponseData> {
    return { statusCode: await this.wire.send(url, options?.headers, options?.body), headers: {}, bodyText: '' };
  }
}

async function send(kind: string, wire: WireFixture, fixture: RetryFixture, url: string = '/posters'): Promise<number> {
  if (kind === 'RCP') {
    return (await new FixtureRcp(wire, fixture).post(url, { text: 'fixture-body' },
      { query: { page: 2 }, headers: { 'X-Fixture': 'retained' } })).statusCode;
  }
  try {
    return (await new FixtureHttp(wire).request({ url, method: 'POST',
      headers: { 'fake-cookie': 'old-token' }, json: { text: 'fixture-body' } })).status;
  } catch (error) { if (error instanceof ApiError) return error.status ?? 0; throw error as Error; }
}

class HealthFixture extends LoginHealthService {
  cleared: string[] = [];
  checks: number = 0;
  result: Promise<LoginHealthSummary>;
  constructor(result: Promise<LoginHealthSummary>) { super(); this.result = result; }
  protected async performHealthCheck(): Promise<LoginHealthSummary> { this.checks++; return this.result; }
  protected async clearCommunitySession(): Promise<void> { this.cleared.push('community'); authenticationSession.changed('community'); }
  protected async clearLexueSession(): Promise<void> { this.cleared.push('lexue'); authenticationSession.changed('school'); }
  protected async clearTeachingSession(): Promise<void> { this.cleared.push('teaching'); authenticationSession.changed('school'); }
}
function invalidHealth(): LoginHealthSummary {
  return buildLoginHealthSummary({ ok: false, status: 'invalid', message: '' },
    { ok: true, status: 'valid', message: '' }, { ok: false, status: 'invalid', message: '' },
    { ok: false, status: 'invalid', message: '' });
}

export default function communityRequestTest() {
  describe('Community request session boundaries', () => {
    for (const kind of ['HttpClient', 'RCP']) {
      it(kind + ' retries a rejected request once with the renewed token and original body', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(200);
          expect(fixture.calls).assertEqual(1);
          expect(wire.cookies.join(',')).assertEqual('old-token,renewed-token');
          expect(wire.bodies[0]).assertEqual(wire.bodies[1]);
          expect(wire.urls[0]).assertEqual(wire.urls[1]);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' reuses a newer token for the same account without authenticating', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        wire.first = async () => { fixture.cookie = 'concurrent-token'; };
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(200);
          expect(fixture.calls).assertEqual(0);
          expect(wire.cookies[1]).assertEqual('concurrent-token');
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' refuses an old 401 after account replacement', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        wire.first = async () => { fixture.username = 'account-b'; fixture.cookie = 'other-token'; };
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(401);
          expect(wire.cookies.length).assertEqual(1); expect(fixture.calls).assertEqual(0);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' refuses an old 401 after logout and login to the same account', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        wire.first = async () => { authenticationSession.invalidate(); fixture.cookie = 'new-login-token'; };
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(401);
          expect(wire.cookies.length).assertEqual(1); expect(fixture.calls).assertEqual(0);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' refuses a token returned by renewal after logout', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        fixture.duringRefresh = async () => { authenticationSession.invalidate(); };
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(401);
          expect(wire.cookies.length).assertEqual(1); expect(fixture.calls).assertEqual(1);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' never recovers a non-401 response', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture(); wire.status = 403;
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(403);
          expect(wire.cookies.length).assertEqual(1); expect(fixture.calls).assertEqual(0);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' never recovers school or lookalike origins', 0, async () => {
        const fixture = new RetryFixture();
        registerAuthRetryHook(fixture);
        try {
          for (const url of ['https://webvpn.bit.edu.cn/', 'https://bit101.flwfdd.xyz.evil.example/path', 'http://bit101.flwfdd.xyz/path']) {
            const wire = new WireFixture();
            expect(await send(kind, wire, fixture, url)).assertEqual(401);
            expect(wire.cookies.length).assertEqual(1);
            if (kind === 'RCP') expect(wire.cookies[0]).assertEqual('');
          }
          expect(fixture.calls).assertEqual(0);
        } finally { registerAuthRetryHook(null); }
      });
      it(kind + ' does not retry again when the renewed token is also rejected', 0, async () => {
        const fixture = new RetryFixture(); const wire = new WireFixture();
        wire.retryStatus = 401;
        registerAuthRetryHook(fixture);
        try {
          expect(await send(kind, wire, fixture)).assertEqual(401);
          expect(wire.cookies.length).assertEqual(2); expect(fixture.calls).assertEqual(1);
        } finally { registerAuthRetryHook(null); }
      });
    }
    it('health observations wait for a pending session commit before taking their snapshot', 0, async () => {
      let release: () => void = () => {};
      let entered = false;
      const hold = new Promise<void>(resolve => { release = resolve; });
      const commit = authenticationSession.serialize(async () => { entered = true; await hold; authenticationSession.changed('community'); });
      while (!entered) await new Promise<void>(resolve => setTimeout(resolve, 1));
      const health = new HealthFixture(Promise.resolve(invalidHealth()));
      const pending = health.checkLogin({ clearWhenInvalid: false });
      await new Promise<void>(resolve => setTimeout(resolve, 1));
      expect(health.checks).assertEqual(0);
      release(); await commit; await pending; expect(health.checks).assertEqual(1);
    });
    it('old health results preserve a later community login and school sessions', 0, async () => {
      let release: (summary: LoginHealthSummary) => void = () => {};
      const health = new HealthFixture(new Promise<LoginHealthSummary>(resolve => { release = resolve; }));
      const pending = health.checkLogin();
      while (health.checks === 0) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.changed('community'); authenticationSession.changed('school');
      release(invalidHealth()); await pending;
      expect(health.cleared.length).assertEqual(0);
    });
    it('health results clear only unchanged domains', 0, async () => {
      let release: (summary: LoginHealthSummary) => void = () => {};
      const health = new HealthFixture(new Promise<LoginHealthSummary>(resolve => { release = resolve; }));
      const pending = health.checkLogin();
      while (health.checks === 0) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.changed('community');
      release(invalidHealth()); await pending;
      expect(health.cleared.join(',')).assertEqual('lexue,teaching');
    });
    it('a later health caller starts a fresh check after session replacement', 0, async () => {
      let release: (summary: LoginHealthSummary) => void = () => {};
      const old = new HealthFixture(new Promise<LoginHealthSummary>(resolve => { release = resolve; }));
      const pending = old.checkLogin();
      while (old.checks === 0) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.changed('community'); authenticationSession.changed('school');
      const fresh = new HealthFixture(Promise.resolve(invalidHealth()));
      await fresh.checkLogin({ clearWhenInvalid: false });
      expect(fresh.checks).assertEqual(1);
      release(invalidHealth()); await pending; expect(old.cleared.length).assertEqual(0);
    });
    it('health cleanup ignores an entire observation after logout', 0, async () => {
      let release: (summary: LoginHealthSummary) => void = () => {};
      const health = new HealthFixture(new Promise<LoginHealthSummary>(resolve => { release = resolve; }));
      const pending = health.checkLogin();
      while (health.checks === 0) await new Promise<void>(resolve => setTimeout(resolve, 1));
      authenticationSession.invalidate();
      release(invalidHealth()); await pending; expect(health.cleared.length).assertEqual(0);
    });
  });
}
