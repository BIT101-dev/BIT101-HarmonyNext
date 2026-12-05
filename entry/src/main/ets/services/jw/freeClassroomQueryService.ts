import { AuthenticationSession, authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { TeachingCenterResult } from '../school/TeachingCenterRecovery';
import { SchoolLoginMode } from '../school/SchoolAuthTypes';
import { BuildingInfo, CampusInfo, ClassroomInfo, validateClassroomOccupancy } from './freeClassroomRepository';

export interface FreeClassroomResult<T> extends TeachingCenterResult<T> {
  owner: string;
  revision: number;
  date: string;
}
export interface FreeClassroomQueryDeps {
  username(): Promise<string | null>;
  mode(): Promise<SchoolLoginMode>;
  campuses(mode: SchoolLoginMode, active: () => boolean): Promise<TeachingCenterResult<CampusInfo[]>>;
  buildings(mode: SchoolLoginMode, campus: string, active: () => boolean): Promise<TeachingCenterResult<BuildingInfo[]>>;
  rooms(mode: SchoolLoginMode, building: string, date: string, active: () => boolean): Promise<TeachingCenterResult<ClassroomInfo[]>>;
  session?: AuthenticationSession;
  now?: () => number;
}
interface QueryIdentity { owner: string; revision: number; version: number; mode: SchoolLoginMode; date: string; }
interface QueryFlight<T> { promise: Promise<FreeClassroomResult<T>>; consumers: Set<() => boolean>; }

export function classroomDate(now: number): string {
  const date = new Date(now);
  return String(date.getFullYear()) + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' +
    String(date.getDate()).padStart(2, '0');
}
export class FreeClassroomQueryService {
  private readonly session: AuthenticationSession;
  private readonly now: () => number;
  private entries: Map<string, FreeClassroomResult<Object>> = new Map();
  private flights: Map<string, QueryFlight<Object>> = new Map();
  private routes: Map<string, SchoolLoginMode> = new Map();
  private epoch: number = 0;
  constructor(private deps: FreeClassroomQueryDeps) {
    this.session = deps.session ?? authenticationSession;
    this.now = () => this.deps.now ? this.deps.now() : Date.now();
  }
  clear(): void { this.epoch++; this.entries.clear(); this.routes.clear(); }
  clearCompleted(): void { this.entries.clear(); this.routes.clear(); }
  private routeKey(owner: string, revision: number, version: number): string {
    return JSON.stringify([owner, revision, version]);
  }
  private key(identity: QueryIdentity, kind: string): string {
    return JSON.stringify([identity.owner, identity.revision, identity.version, identity.mode, identity.date, kind]);
  }
  private async identity(): Promise<QueryIdentity> {
    const revision = this.session.current(); const version = this.session.domainVersion('school');
    const owner = await this.deps.username();
    this.session.assertCurrent(revision);
    if (!owner) throw new AuthFlowError('interaction_required', '请先连接校园账号');
    const preferred = this.routes.get(this.routeKey(owner, revision, version));
    const mode = preferred ?? await this.deps.mode();
    this.session.assertCurrent(revision);
    if (version !== this.session.domainVersion('school')) throw new AuthFlowError('interaction_cancelled', '学校会话已改变');
    return { owner, revision, version, mode, date: classroomDate(this.now()) };
  }
  async publish<T>(result: FreeClassroomResult<T>, active: () => boolean, operation: (value: T) => void): Promise<void> {
    await this.session.commit(result.revision, async () => {
      if (await this.deps.username() !== result.owner) throw new AuthFlowError('interaction_cancelled', '校园账号已改变');
      this.session.assertCurrent(result.revision);
      if (!active() || result.version !== this.session.domainVersion('school') ||
        result.date !== classroomDate(this.now())) throw new AuthFlowError('interaction_cancelled', '查询已取消或学校会话已改变');
      operation(result.value);
    });
  }
  private async query<T extends Object>(kind: string, active: () => boolean, force: boolean,
    request: (identity: QueryIdentity, hasConsumer: () => boolean) => Promise<TeachingCenterResult<T>>,
    validate: (value: T) => void = () => {}): Promise<FreeClassroomResult<T>> {
    const identity = await this.identity(); const epoch = this.epoch;
    if (!active()) throw new AuthFlowError('interaction_cancelled', '已取消空教室查询');
    const key = this.key(identity, kind);
    // Keep only today's entries; identity/version/route are still part of every lookup.
    this.entries.forEach((entry, cacheKey) => { if (entry.date !== identity.date) this.entries.delete(cacheKey); });
    const cached = this.entries.get(key) as FreeClassroomResult<T> | undefined;
    if (cached && !force) {
      await this.publish(cached, active, () => {});
      return JSON.parse(JSON.stringify(cached)) as FreeClassroomResult<T>;
    }
    let flight = this.flights.get(key) as QueryFlight<T> | undefined;
    if (!flight) {
      const consumers: Set<() => boolean> = new Set();
      const hasConsumer = (): boolean => epoch === this.epoch && Array.from(consumers).some(check => check());
      const promise = Promise.resolve().then(async (): Promise<FreeClassroomResult<T>> => {
        if (await this.deps.username() !== identity.owner) throw new AuthFlowError('interaction_cancelled', '校园账号已改变');
        if (!hasConsumer() || identity.version !== this.session.domainVersion('school')) {
          throw new AuthFlowError('interaction_cancelled', '已取消空教室查询');
        }
        this.session.assertCurrent(identity.revision);
        const response = await request(identity, hasConsumer);
        validate(response.value);
        const result: FreeClassroomResult<T> = { value: response.value, mode: response.mode, version: response.version,
          owner: identity.owner, revision: identity.revision, date: identity.date };
        await this.publish(result, hasConsumer, () => {
          const current: QueryIdentity = { owner: result.owner, revision: result.revision, version: result.version,
            mode: result.mode, date: result.date };
          this.entries.set(this.key(current, kind), JSON.parse(JSON.stringify(result)) as FreeClassroomResult<Object>);
          this.routes.set(this.routeKey(result.owner, result.revision, result.version), result.mode);
        });
        return result;
      });
      flight = { promise, consumers };
      this.flights.set(key, flight as QueryFlight<Object>);
      const stored = flight;
      promise.then(() => { if (this.flights.get(key) === stored) this.flights.delete(key); },
        () => { if (this.flights.get(key) === stored) this.flights.delete(key); });
    }
    flight.consumers.add(active);
    try {
      const result = await flight.promise;
      await this.publish(result, active, () => {});
      return JSON.parse(JSON.stringify(result)) as FreeClassroomResult<T>;
    } finally { flight.consumers.delete(active); }
  }
  getCampuses(active: () => boolean = () => true, force: boolean = false): Promise<FreeClassroomResult<CampusInfo[]>> {
    return this.query('campuses', active, force, (identity, hasConsumer) => this.deps.campuses(identity.mode, hasConsumer));
  }
  getBuildings(campus: string, active: () => boolean = () => true,
    force: boolean = false): Promise<FreeClassroomResult<BuildingInfo[]>> {
    return this.query('buildings:' + campus, active, force, (identity, hasConsumer) => this.deps.buildings(identity.mode, campus, hasConsumer));
  }
  getRooms(building: string, periodCount: number, active: () => boolean = () => true,
    force: boolean = false): Promise<FreeClassroomResult<ClassroomInfo[]>> {
    if (!Number.isInteger(periodCount) || periodCount < 1 || periodCount > 13) throw new Error('课程节次时间表无效');
    return this.query('rooms:' + JSON.stringify([building, periodCount]), active, force,
      (identity, hasConsumer) => this.deps.rooms(identity.mode, building, identity.date, hasConsumer),
      rooms => validateClassroomOccupancy(rooms, periodCount));
  }
}
