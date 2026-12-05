import SimpleCookieJar, { CookieDump } from '../../core/network/cookieJar';
import { authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { TokenStore } from '../storage/tokenStore';
import { TeachingCenterPool, TeachingCenterPreparation, sharedTeachingCenterPool } from './TeachingCenterPool';

export interface TeachingCenterIdentityReader { username(): Promise<string | null>; }
export interface TeachingCenterContext { key: string; username: string; revision: number; version: number; }
class StoredSchoolIdentity implements TeachingCenterIdentityReader {
  async username(): Promise<string | null> { return new TokenStore().getUsername(); }
}

function cookieIdentity(cookies: CookieDump): string {
  return JSON.stringify(cookies.filter(cookie => !cookie.expires || cookie.expires > Date.now()).map(cookie =>
    [cookie.name, cookie.value, cookie.domain, cookie.path, String(cookie.secure), String(cookie.httpOnly)].join('\n')).sort());
}

/** Production callers share validated cookies/preparation through a route pool; legacy callers stay local. */
export class TeachingCenterScope {
  private tail: Promise<void> = Promise.resolve();
  private preparedKey: string = '';
  private preparedCookies: CookieDump = [];
  private owner: TeachingCenterIdentityReader;
  private pool: TeachingCenterPool;
  constructor(owner?: TeachingCenterIdentityReader, pool?: TeachingCenterPool) {
    this.owner = owner ?? new StoredSchoolIdentity();
    this.pool = pool ?? (owner ? new TeachingCenterPool() : sharedTeachingCenterPool);
  }

  async run<T>(jar: SimpleCookieJar, route: string, restore: () => Promise<void>,
    prepare: (assertActive: () => void) => Promise<void>,
    operation: (assertActive: () => void, context: TeachingCenterContext) => Promise<T>,
    preparation?: TeachingCenterPreparation): Promise<T> {
    if (preparation) return this.pool.run(jar, route, () => this.owner.username(), restore, preparation, operation);
    // Capture when requested, so queued work cannot silently adopt a later login.
    const revision = authenticationSession.current();
    const version = authenticationSession.domainVersion('school');
    const previous = this.tail;
    let release: () => void = () => {};
    this.tail = new Promise<void>(resolve => { release = resolve; });
    await previous;
    const assertActive = (): void => {
      authenticationSession.assertCurrent(revision);
      if (version !== authenticationSession.domainVersion('school')) {
        throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
      }
    };
    try {
      const username = await authenticationSession.serialize(async () => {
        assertActive();
        const username = await this.owner.username();
        assertActive();
        return username;
      });
      if (!username) throw new AuthFlowError('interaction_required', '请先连接校园账号');
      assertActive();
      await restore();
      assertActive();
      const key = JSON.stringify([revision, version, username, route, cookieIdentity(jar.dump())]);
      if (this.preparedKey === key && this.preparedCookies.every(cookie => !cookie.expires || cookie.expires > Date.now())) jar.restoreFromDump(this.preparedCookies);
      else {
        this.preparedKey = '';
        await prepare(assertActive);
        assertActive();
      }
      const result = await operation(assertActive, { key, username, revision, version });
      assertActive();
      if (await this.owner.username() !== username) {
        throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
      }
      assertActive();
      this.preparedKey = key;
      this.preparedCookies = jar.dump().filter(cookie => !cookie.expires || cookie.expires > Date.now());
      return result;
    } catch (error) {
      this.preparedKey = ''; this.preparedCookies = []; jar.clear();
      throw error;
    } finally { release(); }
  }
}
