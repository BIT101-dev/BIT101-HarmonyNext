import { describe, it, expect } from '@ohos/hypium';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { CookieDump } from '../main/ets/core/network/cookieJar';
import { TeachingCenterIdentityReader } from '../main/ets/services/school/TeachingCenterScope';
import { TeachingCenterRecovery, TeachingCenterRecoveryDeps, SchoolOperationIdentity,
  SchoolRecoveryResult } from '../main/ets/services/school/TeachingCenterRecovery';
import { TeachingCenterError } from '../main/ets/services/school/TeachingCenterResponse';
import { FreeClassroomRepository } from '../main/ets/services/jw/freeClassroomRepository';
import { FreeClassroomQueryService } from '../main/ets/services/jw/freeClassroomQueryService';
import { SchoolLoginMode } from '../main/ets/services/school/SchoolAuthTypes';
import { authenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';

class Identity implements TeachingCenterIdentityReader {
  account: string | null = 'fixture';
  async username(): Promise<string | null> { return this.account; }
}
class ConnectionFailure extends Error { code: number = 1007900007; constructor() { super('fixture connection'); } }
function response(bodyText: string, statusCode: number = 200): RcpResponseData {
  return { statusCode, bodyText, headers: {} };
}
class Client extends RcpSession {
  paths: string[] = [];
  bodies: string[] = [];
  current: string = '{"datas":{"dqxnxqcx":{"rows":[{"DM":"2026-2027-1","XNDM":"2026-2027","XQDM":"1"}]}}}';
  week: string = '{"datas":{"rqzhzcjc":{"ZC":"2","XQJ":"1"}}}';
  pages: string[] = ['{"datas":{"cxjsqk":{"rows":[{"JASMC":"A101","JC1":"1_1,0_2","JC3":"1_9"}],"totalSize":1}}}'];
  fail: string = '';
  status: number = 500;
  failCount: number = 0;
  roomEffect: () => void = () => {};
  metadataEffect: () => void = () => {};
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url);
    if (url.endsWith('cxjxl.do')) {
      this.metadataEffect();
      if (this.fail && url.includes(this.fail) && this.failCount-- > 0) return response('', this.status);
      return response('{"datas":{"cxjxl":{"rows":[]}}}');
    }
    return response('<html>资源</html>');
  }
  async post(url: string, body?: string | ArrayBuffer | Uint8Array | Record<string, Object>,
    options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url); this.bodies.push(String(body ?? ''));
    if (this.fail && url.includes(this.fail) && this.failCount-- > 0) {
      if (this.status === 0) throw new ConnectionFailure();
      return response(this.status === 403 ? '<html>无权访问</html>' : '', this.status);
    }
    if (url.endsWith('dqxnxqcx.do')) return response(this.current);
    if (url.endsWith('rqzhzcjc.do')) return response(this.week);
    if (url.endsWith('cxjsqk.do')) {
      this.roomEffect();
      const match = /(?:^|&)pageNumber=([0-9]+)/.exec(String(body ?? ''));
      const page = match ? Number(match[1]) : 1;
      return response(this.pages[Math.min(page - 1, this.pages.length - 1)]);
    }
    return response('{}');
  }
  count(name: string): number { return this.paths.filter(path => path.includes(name)).length; }
}
class Recovery implements TeachingCenterRecoveryDeps {
  calls: number = 0;
  private owner: Identity;
  constructor(owner: Identity) { this.owner = owner; }
  async username(): Promise<string | null> { return this.owner.username(); }
  async recover(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult> {
    this.calls++; authenticationSession.assertCurrent(identity.revision); authenticationSession.changed('school');
    return { mode, version: authenticationSession.domainVersion('school') };
  }
}
class Fixture {
  client: Client = new Client();
  owner: Identity = new Identity();
  cookies: CookieDump = [{ name: 'SESSION', value: 'fixture', domain: 'jxzxehallapp.bit.edu.cn',
    path: '/', secure: true, httpOnly: true }];
  recoverer: Recovery = new Recovery(this.owner);
  recovery: TeachingCenterRecovery = new TeachingCenterRecovery(this.recoverer);
  repository(recovery: TeachingCenterRecovery | null = null): FreeClassroomRepository {
    return new FreeClassroomRepository({ mode: 'inner', client: this.client, identityReader: this.owner,
      cookieLoader: async () => this.cookies, recovery });
  }
}
async function failure(operation: () => Promise<void>): Promise<string> {
  try { await operation(); return ''; } catch (error) {
    if (error instanceof AuthFlowError || error instanceof TeachingCenterError) return error.kind;
    return error instanceof Error ? error.message : 'error';
  }
}
export default function freeClassroomProtocolTest() {
  describe('Actual current-school-calendar classroom protocol', () => {
    it('queries school term and week then maps occupied JC columns across pages', 0, async () => {
      const f = new Fixture();
      f.client.pages = [
        '{"datas":{"cxjsqk":{"rows":[{"JASMC":"A101","JC1":"1_1,0_2","JC3":"1_9"}],"totalSize":2}}}',
        '{"datas":{"cxjsqk":{"rows":[{"JASMC":"A102","JC1":"0_1"}],"totalSize":2}}}',
      ];
      const result = await f.repository().getCurrentDayClassrooms('A', '2026-09-14');
      expect(result.value.map(room => room.classroomName).join(',')).assertEqual('A101,A102');
      expect(result.value[0].busyTimeStr).assertEqual('1,3'); expect(result.value[1].busyTimeStr).assertEqual(null);
      expect(f.client.count('kxjas/*default/index.do')).assertEqual(1);
      const queries = f.client.bodies.filter(body => body.includes('pageNumber='));
      expect(queries.length).assertEqual(2);
      expect(decodeURIComponent(queries[0])).assertContain('XNXQDM=2026-2027-1&ZC=2&XQ=1&RQ=2026-09-14');
      expect(decodeURIComponent(queries[0])).assertContain('"value":"A"');
      expect(queries[1]).assertContain('pageNumber=2');
      expect(f.client.count('kxjasbyController')).assertEqual(0);
    });
    it('shares calendar once per date jar and session while querying different buildings', 0, async () => {
      const f = new Fixture(); const repo = f.repository();
      await Promise.all([repo.getCurrentDayClassrooms('A', '2026-09-14'), repo.getCurrentDayClassrooms('B', '2026-09-14')]);
      expect(f.client.count('dqxnxqcx.do')).assertEqual(1); expect(f.client.count('rqzhzcjc.do')).assertEqual(1);
      await repo.getCurrentDayClassrooms('A', '2026-09-15');
      expect(f.client.count('dqxnxqcx.do')).assertEqual(2); expect(f.client.count('rqzhzcjc.do')).assertEqual(2);
    });
    it('refreshes calendar on changed cookie content but not expiry drift', 0, async () => {
      const f = new Fixture(); const repo = f.repository();
      f.cookies[0].expires = Date.now() + 100000; await repo.getCurrentDayClassrooms('A', '2026-09-14');
      f.cookies[0].expires = Date.now() + 200000; await repo.getCurrentDayClassrooms('B', '2026-09-14');
      expect(f.client.count('dqxnxqcx.do')).assertEqual(1);
      f.cookies[0].value = 'changed'; await repo.getCurrentDayClassrooms('A', '2026-09-14');
      expect(f.client.count('dqxnxqcx.do')).assertEqual(2);
    });
    it('refreshes calendar after school version and account changes', 0, async () => {
      const f = new Fixture(); const repo = f.repository();
      await repo.getCurrentDayClassrooms('A', '2026-09-14'); authenticationSession.changed('school');
      await repo.getCurrentDayClassrooms('B', '2026-09-14'); f.owner.account = 'another';
      await repo.getCurrentDayClassrooms('A', '2026-09-14');
      expect(f.client.count('dqxnxqcx.do')).assertEqual(3);
    });
    it('fails an absent or inconsistent current school term without guessing or querying classrooms', 0, async () => {
      for (const current of ['{"datas":{"dqxnxqcx":{"rows":[]}}}',
        '{"datas":{"dqxnxqcx":{"rows":[{"DM":"2026-2027-1","XNDM":"2025-2026","XQDM":"1"}]}}}']) {
        const f = new Fixture(); f.client.current = current;
        expect(await failure(async () => { await f.repository().getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
        expect(f.client.count('rqzhzcjc.do')).assertEqual(0); expect(f.client.count('cxjsqk.do')).assertEqual(0);
      }
    });
    it('rejects missing week or invalid weekday before occupancy and can retry after correction', 0, async () => {
      const f = new Fixture(); const repo = f.repository();
      for (const week of ['{"datas":{"rqzhzcjc":{"XQJ":"1"}}}', '{"datas":{"rqzhzcjc":{"ZC":null,"XQJ":"1"}}}',
        '{"datas":{"rqzhzcjc":{"ZC":"2","XQJ":"8"}}}']) {
        f.client.week = week;
        expect(await failure(async () => { await repo.getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
      }
      expect(f.client.count('cxjsqk.do')).assertEqual(0);
      f.client.week = '{"datas":{"rqzhzcjc":{"ZC":"2","XQJ":"1"}}}';
      expect((await repo.getCurrentDayClassrooms('A', '2026-09-14')).value.length).assertEqual(1);
    });
    it('refuses impossible dates before sending network requests', 0, async () => {
      const f = new Fixture();
      expect(await failure(async () => { await f.repository().getCurrentDayClassrooms('A', '2026-02-30'); })).assertEqual('format');
      expect(f.client.paths.length).assertEqual(0);
    });
    it('allows a valid empty occupancy page and rejects missing rows', 0, async () => {
      const f = new Fixture(); const repo = f.repository();
      f.client.pages = ['{"datas":{"cxjsqk":{"rows":[],"totalSize":0}}}'];
      expect((await repo.getCurrentDayClassrooms('A', '2026-09-14')).value.length).assertEqual(0);
      f.client.pages = ['{"datas":{"cxjsqk":{}}}'];
      expect(await failure(async () => { await repo.getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
      f.client.pages = ['{"datas":{"cxjsqk":{"rows":[{"JASMC":"A101","JC1":{"unexpected":"occupied"}}],"totalSize":1}}}'];
      expect(await failure(async () => { await repo.getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
    });
    it('rejects an empty page before total size instead of caching partial results', 0, async () => {
      const f = new Fixture(); f.client.pages = ['{"datas":{"cxjsqk":{"rows":[],"totalSize":20}}}'];
      expect(await failure(async () => { await f.repository().getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
      expect(f.client.count('cxjsqk.do')).assertEqual(1);
    });
    it('rejects repeated pages changing totals and duplicate classroom names', 0, async () => {
      for (const second of [
        '{"datas":{"cxjsqk":{"rows":[{"JASMC":"A101"}],"totalSize":2}}}',
        '{"datas":{"cxjsqk":{"rows":[{"JASMC":"A102"}],"totalSize":3}}}',
      ]) {
        const f = new Fixture(); f.client.pages = ['{"datas":{"cxjsqk":{"rows":[{"JASMC":"A101"}],"totalSize":2}}}', second];
        expect(await failure(async () => { await f.repository().getCurrentDayClassrooms('A', '2026-09-14'); })).assertEqual('format');
        expect(f.client.count('cxjsqk.do')).assertEqual(2);
      }
    });
    it('uses one bounded session recovery for the entire calendar and occupancy chain', 0, async () => {
      const f = new Fixture(); f.client.fail = 'cxjsqk'; f.client.status = 401; f.client.failCount = 1;
      const result = await f.repository(f.recovery).getCurrentDayClassrooms('A', '2026-09-14');
      expect(f.recoverer.calls).assertEqual(1); expect(f.client.count('cxjsqk.do')).assertEqual(2);
      expect(f.client.count('dqxnxqcx.do')).assertEqual(2);
      expect(result.version).assertEqual(authenticationSession.domainVersion('school'));
    });
    it('a recovered route receipt survives the real repository-to-query-cache path', 0, async () => {
      const f = new Fixture(); f.client.fail = 'cxjsqk'; f.client.status = 0; f.client.failCount = 1;
      const repo = f.repository(f.recovery);
      const service = new FreeClassroomQueryService({ username: async () => f.owner.username(), mode: async () => 'inner',
        campuses: async () => repo.getCampusInfosWithSession(),
        buildings: async (_mode, campus) => repo.getBuildingInfosWithSession(campus),
        rooms: async (_mode, building, date, active) => repo.getCurrentDayClassrooms(building, date, active),
        now: () => new Date(2026, 8, 14).getTime() });
      const result = await service.getRooms('A', 13);
      expect(result.mode).assertEqual('webvpn'); expect(f.recoverer.calls).assertEqual(1);
      expect(f.client.count('cxjsqk.do')).assertEqual(2);
      await service.getRooms('A', 13); expect(f.client.count('cxjsqk.do')).assertEqual(2);
    });
    it('retains the recovered route jar and calendar for the next building request', 0, async () => {
      const f = new Fixture(); f.client.fail = 'cxjsqk'; f.client.status = 0; f.client.failCount = 1;
      const pool: Map<SchoolLoginMode, FreeClassroomRepository> = new Map();
      const repository = (mode: SchoolLoginMode): FreeClassroomRepository => {
        let value = pool.get(mode);
        if (!value) {
          value = new FreeClassroomRepository({ mode, client: f.client, identityReader: f.owner,
            recovery: f.recovery, cookieLoader: async () => f.cookies, routeRepository: repository });
          pool.set(mode, value);
        }
        return value;
      };
      const result = await repository('inner').getCurrentDayClassrooms('A', '2026-09-14');
      await repository(result.mode).getCurrentDayClassrooms('B', '2026-09-14');
      expect(result.mode).assertEqual('webvpn'); expect(f.recoverer.calls).assertEqual(1);
      expect(f.client.count('dqxnxqcx.do')).assertEqual(2);
      expect(f.client.count('cxjsqk.do')).assertEqual(3);
    });
    it('does not add another recovery when the retry also fails', 0, async () => {
      const f = new Fixture(); f.client.fail = 'cxjsqk'; f.client.status = 401; f.client.failCount = 2;
      expect(await failure(async () => { await f.repository(f.recovery).getCurrentDayClassrooms('A', '2026-09-14'); }))
        .assertEqual('session_expired');
      expect(f.recoverer.calls).assertEqual(1); expect(f.client.count('cxjsqk.do')).assertEqual(2);
    });
    it('permission and server failures never authenticate or return a successful empty list', 0, async () => {
      for (const status of [403, 500]) {
        const f = new Fixture(); f.client.fail = 'cxjsqk'; f.client.status = status; f.client.failCount = 1;
        expect((await failure(async () => { await f.repository(f.recovery).getCurrentDayClassrooms('A', '2026-09-14'); })).length > 0).assertTrue();
        expect(f.recoverer.calls).assertEqual(0); expect(f.client.count('cxjsqk.do')).assertEqual(1);
      }
    });
    it('cancelled consumers stop pagination without reporting a server failure', 0, async () => {
      const f = new Fixture(); let active = true; f.client.roomEffect = () => { active = false; };
      expect(await failure(async () => {
        await f.repository(f.recovery).getCurrentDayClassrooms('A', '2026-09-14', () => active);
      })).assertEqual('interaction_cancelled'); expect(f.recoverer.calls).assertEqual(0);
    });
    it('rejects an account changed after the occupancy response before returning any rows', 0, async () => {
      const f = new Fixture(); f.client.roomEffect = () => { f.owner.account = 'other'; };
      expect(await failure(async () => { await f.repository().getCurrentDayClassrooms('A', '2026-09-14'); }))
        .assertEqual('interaction_cancelled');
    });
    it('does not authenticate for a late metadata 401 after the page consumer leaves', 0, async () => {
      const f = new Fixture(); let active = true;
      f.client.fail = 'cxjxl'; f.client.status = 401; f.client.failCount = 1;
      f.client.metadataEffect = () => { active = false; };
      expect(await failure(async () => {
        await f.repository(f.recovery).getBuildingInfosWithSession('1', () => active);
      })).assertEqual('interaction_cancelled');
      expect(f.recoverer.calls).assertEqual(0);
    });
  });
}
