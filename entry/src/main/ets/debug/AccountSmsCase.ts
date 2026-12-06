import { DebugCase } from './DebugCase';
import { loadDebugCredentials } from './DebugCredentials';
import { AuthRepository } from '../services/auth/authRepository';
import { SmsChallengeCancelledError } from '../services/auth/SmsChallengeCoordinator';
import { TokenStore } from '../services/storage/tokenStore';
import { ApiError } from '../core/network/httpClient';
import { classifyAuthFailure } from '../services/auth/AuthFailure';

/** Real backend challenges; staged verification must preserve both active domains. */
export class AccountSmsCase extends DebugCase {
  readonly name = 'Real SMS cancel and rejection';
  async run(): Promise<void> {
    const credentials = loadDebugCredentials();
    const store = new TokenStore();
    const cookie = await store.getFakeCookie();
    const school = await store.getUsername();
    try {
      let cancelled = false;
      const cancel = new AuthRepository({ smsCodeHandler: async () => { throw new SmsChallengeCancelledError(); } });
      try { await cancel.loginViaWebVpnVerifyStaged({ sid: credentials.TEST_USERNAME, password: credentials.TEST_PASSWORD }); }
      catch (error) {
        cancelled = error instanceof SmsChallengeCancelledError;
        if (!cancelled) this.logWarn('CANCEL failed kind=' + classifyAuthFailure(error as Error));
      }
      this.assertTrue(cancelled, 'Expected cancellation of a live backend SMS challenge');
      this.assertTrue(await store.getFakeCookie() === cookie && await store.getUsername() === school,
        'SMS cancellation changed the active session');
      this.logInfo('CANCEL preservedDomains=true');
      let rejected = false; let prompted = false;
      const invalid = new AuthRepository({ smsCodeHandler: async () => { prompted = true; return '000000'; } });
      try { await invalid.loginViaWebVpnVerifyStaged({ sid: credentials.TEST_USERNAME, password: credentials.TEST_PASSWORD }); }
      catch (error) {
        const kind = classifyAuthFailure(error as Error);
        rejected = prompted && (kind === 'sms_required' || (error instanceof ApiError && error.status === 500));
        this.logInfo('REJECT kind=' + kind + ' prompted=' + prompted);
      }
      this.assertTrue(rejected, 'Expected rejection of an incorrect code on a live SMS challenge');
      this.assertTrue(await store.getFakeCookie() === cookie && await store.getUsername() === school,
        'SMS rejection changed the active session');
      this.logInfo('INVALID preservedDomains=true');
    } finally { credentials.TEST_PASSWORD = ''; }
  }
}
