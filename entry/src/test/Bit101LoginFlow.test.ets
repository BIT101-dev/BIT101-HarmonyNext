import { describe, it, expect } from '@ohos/hypium';
import {
  Bit101LoginFlowAuth,
  Bit101LoginFlowParams,
  loginBit101AndVerifyWebvpn,
} from '../main/ets/services/auth/bit101LoginFlow';
import { AuthHttpSource, AuthRepository, VerifyResult } from '../main/ets/services/auth/authRepository';
import { ApiError, HttpRequest, HttpResponse } from '../main/ets/core/network/httpClient';
import { SmsChallengeCancelledError, SmsChallengeInteractionRequiredError } from '../main/ets/services/auth/SmsChallengeCoordinator';
import { classifyAuthFailure } from '../main/ets/services/auth/AuthFailure';

class AuthHttpFixture implements AuthHttpSource {
  calls: HttpRequest[] = [];
  response: string = '{"fake_cookie":"fixture-session"}';
  rejection: ApiError | null = null;
  smsRejection: ApiError | null = null;

  async request<T>(req: HttpRequest): Promise<HttpResponse<T>> {
    this.calls.push(req);
    if (this.rejection) { const error = this.rejection; this.rejection = null; throw error; }
    if (req.url === '/user/webvpn_verify_sms' && this.smsRejection) throw this.smsRejection;
    return { status: 200, headers: {}, text: this.response, data: JSON.parse(this.response) as T };
  }
}

class FakeAuth implements Bit101LoginFlowAuth {
  readonly calls: string[] = [];
  webvpnOk: boolean = true;

  async loginBit101(params: Bit101LoginFlowParams): Promise<string> {
    this.calls.push(`loginBit101:${params.sid}:${params.password}`);
    return 'fake-cookie';
  }

  async loginViaWebVpnVerify(params: Bit101LoginFlowParams): Promise<VerifyResult> {
    this.calls.push(`loginViaWebVpnVerify:${params.sid}:${params.password}:${params.captcha ?? ''}`);
    return {
      ok: this.webvpnOk,
      status: this.webvpnOk ? 200 : 500,
      body: '',
    };
  }

  async loginBit101Staged(params: Bit101LoginFlowParams): Promise<string> {
    this.calls.push(`loginBit101Staged:${params.sid}:${params.password}`);
    return 'staged-fake-cookie';
  }

  async loginViaWebVpnVerifyStaged(params: Bit101LoginFlowParams): Promise<VerifyResult> {
    this.calls.push(`loginViaWebVpnVerifyStaged:${params.sid}:${params.password}:${params.captcha ?? ''}`);
    return {
      ok: this.webvpnOk,
      status: this.webvpnOk ? 200 : 500,
      body: '',
      sessionCookie: 'staged-cookie',
    };
  }

  async registerBit101(params: Bit101LoginFlowParams, verify: VerifyResult): Promise<string> {
    this.calls.push('registerBit101:' + params.password);
    return 'fake-cookie';
  }

  async registerBit101Staged(params: Bit101LoginFlowParams, verify: VerifyResult): Promise<string> {
    this.calls.push('registerBit101Staged:' + params.password);
    return 'staged-fake-cookie';
  }
}

export default function bit101LoginFlowTest() {
  describe('BIT101 login flow', () => {
    it('keeps rejected SMS codes distinct from transient backend failures', 0, async () => {
      const http = new AuthHttpFixture();
      http.rejection = new ApiError('HTTP 409', 409, '{"challenge":"opaque"}');
      http.smsRejection = new ApiError('HTTP 500', 500, '{"msg":"短信验证码错误或已失效"}');
      const auth = new AuthRepository({ http, smsCodeHandler: async () => 'fixture' });
      let kind = '';
      try { await auth.verify({ sid: 'fixture', salt: 'salt', password: 'encrypted',
        execution: 'flow', cookie: 'cookie', captcha: '' }); }
      catch (error) { kind = classifyAuthFailure(error as Error); }
      expect(kind).assertEqual('sms_required'); expect(http.calls.length).assertEqual(2);
    });
    it('rejects malformed challenges without prompting or submitting SMS', 0, async () => {
      for (const raw of ['{}', '{"challenge":42}', '{"challenge":" "}']) {
        const http = new AuthHttpFixture();
        http.rejection = new ApiError('HTTP 409', 409, raw);
        let prompts = 0; let rejected = false;
        const auth = new AuthRepository({ http, smsCodeHandler: async () => { prompts++; return 'fixture'; } });
        try { await auth.verify({ sid: 'fixture', salt: 'salt', password: 'encrypted',
          execution: 'flow', cookie: 'cookie', captcha: '' }); } catch (_) { rejected = true; }
        expect(rejected).assertTrue(); expect(prompts).assertEqual(0); expect(http.calls.length).assertEqual(1);
      }
    });
    it('stops an SMS continuation when authentication ends while waiting', 0, async () => {
      const http = new AuthHttpFixture();
      http.rejection = new ApiError('HTTP 409', 409, '{"challenge":"opaque"}');
      let active = true; let rejected = false;
      const auth = new AuthRepository({ http, smsCodeHandler: async () => { active = false; return 'fixture'; } });
      try { await auth.verify({ sid: 'fixture', salt: 'salt', password: 'encrypted',
        execution: 'flow', cookie: 'cookie', captcha: '', isActive: () => active }); } catch (_) { rejected = true; }
      expect(rejected).assertTrue(); expect(http.calls.length).assertEqual(1);
    });
    it('resumes a real backend SMS challenge without repeating password verification', 0, async () => {
      const http = new AuthHttpFixture();
      http.rejection = new ApiError('HTTP 409', 409,
        '{"challenge":"opaque-fixture","masked_phone":"138****0000"}');
      http.response = '{"token":"proof","code":"proof-code","webvpn_cookie":"school-fixture"}';
      let prompts = 0;
      const auth = new AuthRepository({ http, smsCodeHandler: async request => {
        prompts++; expect(request.phone).assertEqual('');
        expect(request.maskedPhone).assertEqual('138****0000'); return ' fixture-code ';
      } });
      const result = await auth.verify({ sid: 'fixture', salt: 'salt', password: 'encrypted',
        execution: 'flow', cookie: 'cookie', captcha: '' });
      expect(result.ok).assertTrue(); expect(prompts).assertEqual(1);
      expect(http.calls.length).assertEqual(2);
      expect(http.calls[1].url).assertEqual('/user/webvpn_verify_sms');
      const payload = http.calls[1].json as Record<string, Object>;
      expect(payload['challenge']).assertEqual('opaque-fixture');
      expect(payload['code']).assertEqual('fixture-code');
      expect(payload['password']).assertUndefined();
    });
    it('keeps cancelled and noninteractive SMS requests from submitting a code', 0, async () => {
      const cancellations: Error[] = [new SmsChallengeCancelledError(), new SmsChallengeInteractionRequiredError()];
      for (const cancellation of cancellations) {
        const http = new AuthHttpFixture();
        http.rejection = new ApiError('HTTP 409', 409, '{"challenge":"opaque-fixture"}');
        const auth = new AuthRepository({ http, smsCodeHandler: async () => { throw cancellation; } });
        let caught = false;
        try { await auth.verify({ sid: 'fixture', salt: 'salt', password: 'encrypted',
          execution: 'flow', cookie: 'cookie', captcha: '' }); } catch (error) { caught = error === cancellation; }
        expect(caught).assertTrue(); expect(http.calls.length).assertEqual(1);
      }
    });
    it('stops automatic identity login before register when foreground is lost', 0, async () => {
      const auth = new FakeAuth();
      let checks = 0; let failed = false;
      try {
        await loginBit101AndVerifyWebvpn(auth, { sid: 'fixture', password: 'fixture',
          isActive: () => ++checks === 1 }, false);
      } catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect(auth.calls.length).assertEqual(1);
      expect(auth.calls[0].startsWith('loginViaWebVpnVerifyStaged:')).assertTrue();
    });
    it('sends a verified digest without hashing it again and rejects malformed tokens', 0, async () => {
      const http = new AuthHttpFixture();
      const auth = new AuthRepository({ http });
      const digest = '8fe4c11451281c094a6578e6ddbf5eed';
      expect(await auth.loginBit101DigestStaged(' fixture ', digest)).assertEqual('fixture-session');
      expect((http.calls[0].json as Record<string, Object>)['password']).assertEqual(digest);
      expect((http.calls[0].json as Record<string, Object>)['sid']).assertEqual('fixture');
      for (const raw of ['{}', '{"fake_cookie":{}}', '{"fake_cookie":" "}']) {
        http.response = raw;
        let failed = false;
        try { await auth.loginBit101DigestStaged('fixture', digest); } catch (_) { failed = true; }
        expect(failed).assertTrue();
      }
    });
    it('exchanges verification token and code with loginMode without persisting staged cookies', 0, async () => {
      const http = new AuthHttpFixture();
      const auth = new AuthRepository({ http });
      const verify: VerifyResult = { ok: true, status: 200, body: { token: 'fixture-token', code: '123456' } };
      expect(await auth.registerBit101Staged({ password: 'pw' }, verify)).assertEqual('fixture-session');
      expect(http.calls.length).assertEqual(1);
      expect(http.calls[0].url).assertEqual('/user/register');
      expect(http.calls[0].method).assertEqual('POST');
      const body = http.calls[0].json as Record<string, Object>;
      expect(body['password']).assertEqual('8fe4c11451281c094a6578e6ddbf5eed');
      expect(body['token']).assertEqual('fixture-token');
      expect(body['code']).assertEqual('123456');
      expect(body['login_mode']).assertTrue();
    });

    it('rejects missing verification fields before sending register and malformed fake cookies', 0, async () => {
      const http = new AuthHttpFixture();
      const auth = new AuthRepository({ http });
      const verify: VerifyResult = { ok: true, status: 200, body: { token: 'fixture-token' } };
      let failed = false;
      try { await auth.registerBit101Staged({ password: 'pw' }, verify); } catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect(http.calls.length).assertEqual(0);
      verify.body = { token: 'fixture-token', code: '123456' };
      for (const response of ['{}', '{"fake_cookie":{}}', '{"fake_cookie":" "}']) {
        http.response = response;
        failed = false;
        try { await auth.registerBit101Staged({ password: 'pw' }, verify); } catch (_) { failed = true; }
        expect(failed).assertTrue();
      }
    });

    it('exchanges a successful WebVPN verification for a BIT101 fake cookie', 0, async () => {
      const auth = new FakeAuth();

      const result = await loginBit101AndVerifyWebvpn(auth, {
        sid: ' 1120230036 ',
        password: 'pw',
        captcha: 'captcha-code',
      });

      expect(result.ok).assertTrue();
      expect(result.fakeCookie).assertEqual('fake-cookie');
      expect(auth.calls.join('|')).assertEqual(
        'loginViaWebVpnVerify:1120230036:pw:captcha-code|registerBit101:pw',
      );
    });

    it('does not register a BIT101 session when WebVPN verification fails', 0, async () => {
      const auth = new FakeAuth();
      auth.webvpnOk = false;

      const result = await loginBit101AndVerifyWebvpn(auth, {
        sid: '1120230036',
        password: 'pw',
      });

      expect(result.ok).assertFalse();
      expect(result.fakeCookie).assertEqual('');
      expect(auth.calls.join('|')).assertEqual('loginViaWebVpnVerify:1120230036:pw:');
    });

    it('keeps staged login results in memory when persistence is disabled', 0, async () => {
      const auth = new FakeAuth();

      const result = await loginBit101AndVerifyWebvpn(auth, {
        sid: '1120230036',
        password: 'pw',
      }, false);

      expect(result.fakeCookie).assertEqual('staged-fake-cookie');
      expect(result.webvpn.sessionCookie).assertEqual('staged-cookie');
      expect(auth.calls.join('|')).assertEqual(
        'loginViaWebVpnVerifyStaged:1120230036:pw:|registerBit101Staged:pw',
      );
    });
  });
}
