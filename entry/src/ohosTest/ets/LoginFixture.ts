import { LoginCoordinatorDeps, LoginCoordinatorSso, LoginCoordinatorSsoCreateResult, LoginCoordinatorStage } from '../../main/ets/services/auth/LoginCoordinator';
import { Bit101LoginFlowParams, Bit101LoginFlowResult } from '../../main/ets/services/auth/bit101LoginFlow';
import { CookieDump } from '../../main/ets/core/network/cookieJar';
import { BitSsoLoginMode } from '../../main/ets/services/lexue/BitSsoAuto';
import { globalSmsChallengeCoordinator } from '../../main/ets/services/auth/SmsChallengeCoordinator';
import { AuthFlowError } from '../../main/ets/services/auth/AuthFailure';

class SsoFixture implements LoginCoordinatorSso {
  ready: boolean = false;
  async loginSchoolIdentity(_username: string, _password: string): Promise<void> {
    this.ready = false;
    const code = await globalSmsChallengeCoordinator.createHandler({ timeoutMs: 60000 })({
      phone: '', maskedPhone: '本机测试手机', purpose: 'password_second_factor',
    });
    if (code !== '123456') throw new AuthFlowError('sms_required', '测试验证码被拒绝');
    this.ready = true;
  }
  isIdentityVerified(): boolean { return this.ready; }
  async connectLexue(): Promise<void> { throw new Error('Fixture business is unavailable'); }
  async loginToLexue(username: string, password: string): Promise<void> { await this.loginSchoolIdentity(username, password); }
  isFullyLoggedIn(): boolean { return false; }
  getCookieHeaderFor(_url: string): string | undefined { return undefined; }
  getCookieDump(): CookieDump { return []; }
}
export class LoginFixture implements LoginCoordinatorDeps {
  schoolCommits: number = 0;
  communityCommits: number = 0;
  communityStarts: number = 0;
  private sso = new SsoFixture();
  async assertAccount(_username: string): Promise<void> {}
  async createBitSsoSessionAuto(): Promise<LoginCoordinatorSsoCreateResult> { return { mode: 'inner', sso: this.sso }; }
  async commitSchoolSession(_stage: LoginCoordinatorStage): Promise<void> { this.schoolCommits++; }
  async commitCommunitySession(_username: string, _result: Bit101LoginFlowResult): Promise<void> { this.communityCommits++; }
  async saveLexueSession(_mode: BitSsoLoginMode, _dump: CookieDump): Promise<void> {}
  async getCommunitySession(_username: string): Promise<Bit101LoginFlowResult | null> { return null; }
  async loginBit101AndVerifyWebvpn(_params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    this.communityStarts++;
    await new Promise<void>(resolve => setTimeout(resolve, 12000));
    return { ok: true, fakeCookie: 'fixture-only', webvpn: { ok: true, status: 200, body: '' } };
  }
  async loginCommunityPassword(_params: Bit101LoginFlowParams): Promise<Bit101LoginFlowResult> {
    return { ok: true, fakeCookie: 'fixture-only', webvpn: { ok: true, status: 200, body: '' } };
  }
  async prepareFreeClassroomSession(_username: string, _password: string, _mode: BitSsoLoginMode): Promise<void> {
    throw new Error('Fixture teaching center unavailable');
  }
  async syncUserCalendar(_username: string, _mode: BitSsoLoginMode, _sso: LoginCoordinatorSso): Promise<number> { return 0; }
}
