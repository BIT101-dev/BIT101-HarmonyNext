import SimpleCookieJar, { CookieDump } from '../../core/network/cookieJar';
import RcpSession from '../../core/network/rcpSession';
import { AuthenticationSession, authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { prepareTeachingCenter } from './TeachingCenterWarmup';

export interface TeachingCenterPreparation {
  app: string;
  baseUrl: string;
  client: RcpSession;
  bootstrap?: (assertActive: () => void) => Promise<void>;
  isActive?: () => boolean;
}
export interface TeachingCenterPoolContext { key: string; username: string; revision: number; version: number; }
interface SharedLane {
  tail: Promise<void>;
  epoch: number;
  identity: string;
  cookies: CookieDump;
  prepared: Set<string>;
}
interface RequestedOwner { owner: string | null; error: Error | null; }
export function teachingCookieIdentity(cookies: CookieDump): string {
  return JSON.stringify(cookies.filter(cookie => !cookie.expires || cookie.expires > Date.now()).map(cookie =>
    [cookie.name, cookie.value, cookie.domain, cookie.path, String(cookie.secure), String(cookie.httpOnly)]).sort((a, b) =>
    JSON.stringify(a).localeCompare(JSON.stringify(b))));
}
function clearLane(lane: SharedLane): void {
  lane.epoch++; lane.identity = ''; lane.cookies = []; lane.prepared.clear();
}

/** Shared business cookies are restored into each real transport jar before initialization is reused. */
export class TeachingCenterPool {
  private lanes: Map<string, SharedLane> = new Map();
  private session: AuthenticationSession;
  constructor(session: AuthenticationSession = authenticationSession) { this.session = session; }

  clear(): void { this.lanes.forEach(lane => clearLane(lane)); }

  async run<T>(jar: SimpleCookieJar, route: string, username: () => Promise<string | null>,
    restore: () => Promise<void>, preparation: TeachingCenterPreparation,
    operation: (active: () => void, context: TeachingCenterPoolContext) => Promise<T>): Promise<T> {
    const revision = this.session.current();
    const version = this.session.domainVersion('school');
    const requestedOwner = username().then((owner): RequestedOwner => { return { owner, error: null }; },
      (error): RequestedOwner => { return { owner: null, error: error as Error }; });
    // App names do not split the lane; inner/webvpn and distinct base URLs do.
    const laneKey = JSON.stringify([route.split(':')[0], preparation.baseUrl.replace(/\/+$/, '')]);
    let lane = this.lanes.get(laneKey);
    if (!lane) {
      lane = { tail: Promise.resolve(), epoch: 0, identity: '', cookies: [], prepared: new Set() };
      this.lanes.set(laneKey, lane);
    }
    const shared = lane;
    const previous = shared.tail;
    let release: () => void = () => {};
    shared.tail = new Promise<void>(resolve => { release = resolve; });
    let acquired = false;
    let touched = false;
    try {
      await previous; acquired = true;
      const requested = await requestedOwner;
      if (requested.error) throw requested.error;
      const owner = requested.owner;
      const active = (): void => {
        this.session.assertCurrent(revision);
        if (version !== this.session.domainVersion('school')) {
          throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
        }
        if (preparation.isActive && !preparation.isActive()) throw new AuthFlowError('interaction_cancelled', '已取消教务查询');
      };
      active();
      if (!owner) throw new AuthFlowError('interaction_required', '请先连接校园账号');
      if (await username() !== owner) throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
      active();
      // Never retain source cookies or old transport mutations across a restore failure.
      touched = true;
      jar.clear();
      await restore();
      active();
      if (await username() !== owner) throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
      active();
      const input = jar.dump();
      const identity = JSON.stringify([owner, revision, version, teachingCookieIdentity(input)]);
      if (shared.identity !== identity || shared.cookies.some(cookie => cookie.expires !== undefined && cookie.expires <= Date.now())) {
        clearLane(shared); shared.identity = identity;
        shared.cookies = JSON.parse(JSON.stringify(input)) as CookieDump;
      }
      const epoch = shared.epoch;
      const assertActive = (): void => {
        active();
        if (shared.epoch !== epoch) throw new AuthFlowError('interaction_cancelled', '教务共享会话已失效');
      };
      jar.restoreFromDump(shared.cookies);
      // The calendar repository may bootstrap a target with existing SSO. Do this only
      // before the common initialization has been validated, never once per repository.
      if (!shared.prepared.has('wdkbby') && preparation.bootstrap) await preparation.bootstrap(assertActive);
      assertActive();
      await prepareTeachingCenter(preparation.client, preparation.baseUrl, preparation.app, assertActive, shared.prepared);
      assertActive();
      const result = await operation(assertActive, {
        key: JSON.stringify([identity, epoch, teachingCookieIdentity(jar.dump())]), username: owner, revision, version });
      assertActive();
      if (await username() !== owner) throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
      assertActive();
      shared.cookies = JSON.parse(JSON.stringify(jar.dump())) as CookieDump;
      return result;
    } catch (error) {
      // Queued stale work must not invalidate a later account's already committed session.
      if (acquired && touched) clearLane(shared);
      jar.clear();
      throw error;
    } finally { await previous; release(); }
  }
}

export const sharedTeachingCenterPool = new TeachingCenterPool();
authenticationSession.observeIdentity(() => { sharedTeachingCenterPool.clear(); });
authenticationSession.observeSchoolVersion(() => { sharedTeachingCenterPool.clear(); });
