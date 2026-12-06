import { describe, it, expect } from '@ohos/hypium';
import type { CookieDump } from '../main/ets/core/network/cookieJar';
import {
  LoginCoordinator,
  LoginCoordinatorDeps,
  LoginCoordinatorParams,
  LoginCoordinatorSso,
  LoginCoordinatorSsoCreateResult,
  LoginCoordinatorStage,
} from '../main/ets/services/auth/LoginCoordinator';
import {
  Bit101LoginFlowParams,
  Bit101LoginFlowResult,
} from '../main/ets/services/auth/bit101LoginFlow';
import { AuthFlowError, AuthFailureKind } from '../main/ets/services/auth/AuthFailure';
import { VerifyResult } from '../main/ets/services/auth/authRepository';
import { BitSsoLoginMode } from '../main/ets/services/lexue/BitSsoAuto';
import { SmsChallengeCoordinator, SmsCodeHandler } from '../main/ets/services/auth/SmsChallengeCoordinator';
import { AuthenticationSession, authenticationSession } from '../main/ets/services/auth/AuthenticationSession';

class FakeSso implements LoginCoordinatorSso {
  readonly calls: string[];
  ready: boolean = true;
  loginError: AuthFlowError | null = null;
  smsHandler: SmsCodeHandler | null = null;
  lexueError: Error | null = null;
  loginBarrier: Promise<void> | null = null;

  async loginSchoolIdentity(username: string, password: string): Promise<void> {
    await this.loginToLexue(username, password);
  }
  isIdentityVerified(): boolean { return this.ready; }
  async connectLexue(): Promise<void> { if (this.lexueError) throw this.lexueError; }

  constructor(calls: string[]) {
    this.calls = calls;
  }

  async loginToLexue(username: string, password: string): Promise<void> {
    if (this.loginBarrier) await this.loginBarrier;
    this.calls.push('sso.loginToLexue:' + username + ':' + password);
    if (this.smsHandler) {
      const code = await this.smsHandler({ phone: '13800000000', maskedPhone: '138****0000', purpose: 'password_second_factor' });
      if (code !== '123456') throw new AuthFlowError('sms_required', '短信验证码错误，请重试');
    }
    if (this.loginError) {
      throw this.loginError;
    }
  }

  isFullyLoggedIn(): boolean {
    this.calls.push('sso.isFullyLoggedIn');
    return this.ready;
  }

  getCookieHeaderFor(url: string): string | undefined {
    this.calls.push('sso.getCookieHeaderFor:' + url);
    return 'webvpn-cookie=ok';
  }

  getCookieDump(): CookieDump {
    this.calls.push('sso.getCookieDump');
    return [];
  }
}

class FakeDeps implements LoginCoordinatorDeps {
  readonly calls: string[] = [];
  readonly sso: FakeSso = new FakeSso(this.calls);
  bit101Error: AuthFlowError | null = null;
  freeClassroomError: Error | null = null;
  calendarError: Error | null = null;
  calendarCommit: (() => Promise<number>) | null = null;
  loginDelayMs: number = 0;
  commitCount: number = 0;
  versionCommits: boolean = false;
  passwordBarrier: Promise<void> | null = null;

  async loginBit101AndVerifyWebvpn(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    this.calls.push('bit101:' + params.sid + ':' + params.password + ':' + (params.captcha ?? ''));
    if (this.loginDelayMs > 0) {
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, this.loginDelayMs));
    }
    if (this.bit101Error) {
      throw this.bit101Error;
    }
    const webvpn: VerifyResult = {
      ok: true,
      status: 200,
      body: '',
      sessionCookie: 'verify-cookie=ok',
    };
    return {
      fakeCookie: 'fake-cookie',
      webvpn,
      ok: true,
    };
  }

  async createBitSsoSessionAuto(): Promise<LoginCoordinatorSsoCreateResult> {
    this.calls.push('createSso');
    return {
      mode: 'webvpn' as BitSsoLoginMode,
      sso: this.sso,
    };
  }

  async assertAccount(username: string): Promise<void> {}
  async saveLexueSession(mode: BitSsoLoginMode, dump: CookieDump): Promise<void> {}
  async getCommunitySession(username: string): Promise<Bit101LoginFlowResult | null> { return null; }
  async loginCommunityPassword(params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    if (this.passwordBarrier) await this.passwordBarrier;
    this.calls.push('password');
    return { ok: true, fakeCookie: 'password-cookie', webvpn: { ok: true, status: 200, body: '' } };
  }
  async commitSchoolSession(stage: LoginCoordinatorStage): Promise<void> {
    if (this.versionCommits) authenticationSession.changed('school');
    this.commitCount += 1;
    this.calls.push('schoolCommit');
  }
  async commitCommunitySession(username: string, result: Bit101LoginFlowResult): Promise<void> {
    if (this.versionCommits) authenticationSession.changed('community');
    this.calls.push('communityCommit');
  }

  async prepareFreeClassroomSession(
    username: string,
    password: string,
    mode: BitSsoLoginMode,
  ): Promise<void> {
    this.calls.push('freeClassroom:' + username + ':' + password + ':' + mode);
    if (this.freeClassroomError) {
      throw this.freeClassroomError;
    }
  }

  async syncUserCalendar(
    username: string,
    mode: BitSsoLoginMode,
    sso: LoginCoordinatorSso,
  ): Promise<number> {
    this.calls.push('syncCalendar:' + username + ':' + mode + ':' + (sso === this.sso));
    if (this.calendarError) {
      throw this.calendarError;
    }
    if (this.calendarCommit) return this.calendarCommit();
    return 3;
  }
}

async function captureFailureKind(action: () => Promise<void>): Promise<AuthFailureKind | null> {
  try {
    await action();
  } catch (error) {
    if (error instanceof AuthFlowError) {
      return error.kind;
    }
  }
  return null;
}

export default function loginCoordinatorTest() {
  describe('LoginCoordinator', () => {
    for (const path of ['school', 'community_password']) {
      it('rejects a delayed ' + path + ' login after another coordinator commits the same domain', 0, async () => {
        const old = new FakeDeps();
        const current = new FakeDeps();
        current.versionCommits = true;
        let release: () => void = () => {};
        const barrier = new Promise<void>(resolve => { release = resolve; });
        if (path === 'school') old.sso.loginBarrier = barrier; else old.passwordBarrier = barrier;
        const pending = captureFailureKind(async () => {
          await new LoginCoordinator(old).login({ sid: 'fixture', password: 'fixture',
            path: path === 'school' ? 'school' : 'community_password', connectCommunity: false });
        });
        await new Promise<void>(resolve => setTimeout(resolve, 0));
        const result = await new LoginCoordinator(current).login({ sid: 'fixture', password: 'fixture',
          path: path === 'school' ? 'school' : 'community_password', connectCommunity: false });
        expect(result.ok).assertTrue();
        release();
        expect(await pending).assertEqual('interaction_cancelled');
        expect(old.commitCount).assertEqual(0);
        expect(old.calls.includes('communityCommit')).assertFalse();
      });
    }
    it('saves verified community credentials after password commit but never after identity login', 0, async () => {
      const deps = new FakeDeps();
      let callbacks = 0;
      const verified = async (): Promise<void> => {
        expect(deps.calls.includes('communityCommit')).assertTrue(); callbacks++;
      };
      await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture',
        path: 'community_password', onCommunityReady: verified });
      expect(callbacks).assertEqual(1);
      await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture',
        path: 'community_identity', onCommunityReady: verified });
      expect(callbacks).assertEqual(1);
    });
    it('inactive foreground recovery never contacts authentication or commits credentials', 0, async () => {
      const deps = new FakeDeps(); let callbacks = 0;
      const kind = await captureFailureKind(async () => {
        await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture',
          path: 'community_password', isActive: () => false, onCommunityReady: async () => { callbacks++; } });
      });
      expect(kind).assertEqual('interaction_cancelled');
      expect(deps.calls.length).assertEqual(0);
      expect(callbacks).assertEqual(0);
    });
    it('retains a verified identity when Lexue and teaching center are unavailable', 0, async () => {
      const deps = new FakeDeps();
      deps.sso.lexueError = new Error('Lexue offline');
      deps.freeClassroomError = new Error('access denied');
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
      expect(result.schoolOk).assertTrue();
      expect(result.lexueOk).assertFalse();
      expect(result.teachingCenterOk).assertFalse();
      expect(result.warnings?.length).assertEqual(2);
      expect(result.syncedCalendarCount).assertEqual(0);
      expect(deps.commitCount).assertEqual(1);
      expect(deps.calls.some(call => call.startsWith('syncCalendar:'))).assertFalse();
    });
    it('never commits a response without verified school identity', 0, async () => {
      const deps = new FakeDeps();
      deps.sso.ready = false;
      const kind = await captureFailureKind(async () => {
        await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
      });
      expect(kind).assertEqual('server_transient');
      expect(deps.commitCount).assertEqual(0);
      expect(deps.calls.includes('communityCommit')).assertFalse();
    });
    it('logout invalidation rejects a delayed authentication result', 0, async () => {
      const deps = new FakeDeps();
      deps.loginDelayMs = 20;
      const pending = new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture', path: 'community_identity' });
      await new Promise<void>(resolve => setTimeout(resolve, 5));
      authenticationSession.invalidate();
      const kind = await captureFailureKind(async () => { await pending; });
      expect(kind).assertEqual('interaction_cancelled');
      expect(deps.calls.includes('communityCommit')).assertFalse();
    });
    it('serializes cleanup after an active commit and rejects stale queued commits', 0, async () => {
      const session = new AuthenticationSession();
      const revision = session.current();
      const calls: string[] = [];
      let release: () => void = () => {};
      const hold = new Promise<void>(resolve => { release = resolve; });
      const first = session.commit(revision, async () => { calls.push('commit'); await hold; });
      const stale = session.commit(revision, async () => { calls.push('stale'); });
      session.invalidate();
      const cleanup = session.serialize(async () => { calls.push('cleanup'); });
      release();
      // Invalidation may precede the first queued commit; neither may write.
      await captureFailureKind(async () => { await first; });
      expect(await captureFailureKind(async () => { await stale; })).assertEqual('interaction_cancelled');
      await cleanup;
      expect(calls.includes('stale')).assertFalse();
      expect(calls[calls.length - 1]).assertEqual('cleanup');
    });
    it('cancels an SMS login without committing any domain or starting optional work', 0, async () => {
      const deps = new FakeDeps();
      const sms = new SmsChallengeCoordinator();
      deps.sso.smsHandler = sms.createHandler({ timeoutMs: 0 });
      const stop = sms.subscribe(pending => { if (pending) sms.cancel(pending.id); });
      try {
        const kind = await captureFailureKind(async () => {
          await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
        });
        expect(kind).assertEqual('interaction_cancelled');
        expect(deps.commitCount).assertEqual(0);
        expect(deps.calls.some(call => call.startsWith('freeClassroom:') || call.startsWith('syncCalendar:'))).assertFalse();
        expect(sms.getPending()).assertNull();
      } finally { stop(); }
    });

    it('reports an incorrect SMS code and safely retries with a new challenge', 0, async () => {
      const deps = new FakeDeps();
      const sms = new SmsChallengeCoordinator();
      deps.sso.smsHandler = sms.createHandler({ timeoutMs: 0 });
      let code = '000000';
      const stop = sms.subscribe(pending => { if (pending) sms.submit(pending.id, code); });
      const coordinator = new LoginCoordinator(deps);
      try {
        const kind = await captureFailureKind(async () => {
          await coordinator.login({ sid: 'fixture', password: 'fixture' });
        });
        expect(kind).assertEqual('sms_required');
        expect(deps.commitCount).assertEqual(0);
        code = '123456';
        expect((await coordinator.login({ sid: 'fixture', password: 'fixture' })).ok).assertTrue();
        expect(deps.commitCount).assertEqual(1);
        expect(sms.getPending()).assertNull();
      } finally { stop(); }
    });
    it('commits school before connecting community', 0, async () => {
      const deps = new FakeDeps();
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
      expect(result.ok).assertTrue();
      expect(result.syncedCalendarCount).assertEqual(3);
      expect(deps.calls.indexOf('schoolCommit') < deps.calls.findIndex(call => call.startsWith('bit101:'))).assertTrue();
    });
    it('retains school login when community fails', 0, async () => {
      const deps = new FakeDeps();
      deps.bit101Error = new AuthFlowError('invalid_credentials', 'community rejected');
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
      expect(result.schoolOk).assertTrue();
      expect(result.bit101Ok).assertFalse();
      expect(deps.commitCount).assertEqual(1);
    });
    it('school failure never starts community authentication', 0, async () => {
      const deps = new FakeDeps();
      deps.sso.loginError = new AuthFlowError('network_transient', 'network unavailable');
      const kind = await captureFailureKind(async () => {
        await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture' });
      });
      expect(kind).assertEqual('network_transient');
      expect(deps.commitCount).assertEqual(0);
      expect(deps.calls.some(call => call.startsWith('bit101:'))).assertFalse();
    });
    it('community password login never starts school work', 0, async () => {
      const deps = new FakeDeps();
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture', path: 'community_password' });
      expect(result.schoolOk).assertFalse();
      expect(deps.commitCount).assertEqual(0);
      expect(deps.calls.join('|')).assertEqual('password|communityCommit');
    });
    it('community identity login never starts school work', 0, async () => {
      const deps = new FakeDeps();
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture', path: 'community_identity' });
      expect(result.schoolOk).assertFalse();
      expect(deps.calls.includes('createSso')).assertFalse();
      expect(deps.calls.includes('communityCommit')).assertTrue();
    });
    it('school-only recovery never contacts community', 0, async () => {
      const deps = new FakeDeps();
      await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture', connectCommunity: false });
      expect(deps.calls.some(call => call.startsWith('bit101:'))).assertFalse();
    });
    it('cancelling after school success prevents community commit', 0, async () => {
      const deps = new FakeDeps();
      const coordinator = new LoginCoordinator(deps);
      const kind = await captureFailureKind(async () => {
        await coordinator.login({ sid: 'fixture', password: 'fixture',
          onSchoolReady: async () => { coordinator.cancel(); } });
      });
      expect(kind).assertEqual('interaction_cancelled');
      expect(deps.commitCount).assertEqual(1);
      expect(deps.calls.includes('communityCommit')).assertFalse();
    });

    it('keeps core login committed when JXZX warmup fails', 0, async () => {
      const deps = new FakeDeps();
      deps.freeClassroomError = new Error('JXZX unavailable');
      const coordinator = new LoginCoordinator(deps);

      const result = await coordinator.login({ sid: '1120230036', password: 'pw' });

      expect(result.ok).assertTrue();
      expect(deps.commitCount).assertEqual(1);
      expect(result.syncedCalendarCount).assertEqual(3);
    });

    it('keeps core login committed when calendar sync fails', 0, async () => {
      const deps = new FakeDeps();
      deps.calendarError = new Error('calendar unavailable');
      const coordinator = new LoginCoordinator(deps);

      const result = await coordinator.login({ sid: '1120230036', password: 'pw' });

      expect(result.ok).assertTrue();
      expect(deps.commitCount).assertEqual(1);
      expect(result.syncedCalendarCount).assertEqual(0);
    });
    it('releases the authentication lock before the calendar service commits its own snapshot', 0, async () => {
      const deps = new FakeDeps();
      deps.calendarCommit = async () => authenticationSession.serialize(async () => 7);
      const result = await new LoginCoordinator(deps).login({ sid: 'fixture', password: 'fixture', connectCommunity: false });
      expect(result.syncedCalendarCount).assertEqual(7);
    });

    it('does not merge different accounts paths or credential choices into an active login', 0, async () => {
      const deps = new FakeDeps(); deps.loginDelayMs = 10;
      const coordinator = new LoginCoordinator(deps);
      const first = coordinator.login({ sid: 'fixture-a', password: 'pw', path: 'community_identity' });
      const alternatives: LoginCoordinatorParams[] = [
        { sid: 'fixture-b', password: 'pw', path: 'community_identity' },
        { sid: 'fixture-a', password: 'different', path: 'community_identity' },
        { sid: 'fixture-a', password: 'pw', path: 'community_password' },
      ];
      for (const params of alternatives) {
        expect(await captureFailureKind(async () => { await coordinator.login(params); })).assertEqual('interaction_required');
      }
      expect((await first).ok).assertTrue();
      expect(deps.calls.filter(call => call === 'communityCommit').length).assertEqual(1);
    });

    it('shares one in-flight login across concurrent callers', 0, async () => {
      const deps = new FakeDeps();
      deps.loginDelayMs = 10;
      const coordinator = new LoginCoordinator(deps);

      const first = coordinator.login({ sid: '1120230036', password: 'pw' });
      const second = coordinator.login({ sid: '1120230036', password: 'pw' });
      const results = await Promise.all([first, second]);

      expect(results[0].ok).assertTrue();
      expect(results[1].ok).assertTrue();
      expect(deps.commitCount).assertEqual(1);
      expect(deps.calls.filter((item: string): boolean => item.startsWith('bit101:')).length).assertEqual(1);
    });
  });
}
