import { TeachingCenterIdentityReader } from '../main/ets/services/school/TeachingCenterScope';
import { CourseScheduleRepository, CourseScheduleLocalStoreLike } from '../main/ets/services/schoolSchedule/CourseScheduleRepository';
import { CourseScheduleItem, ExamScheduleItem, CustomScheduleItem } from '../main/ets/services/schoolSchedule/ScheduleModels';
import { describe, it, expect } from '@ohos/hypium';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../main/ets/core/network/rcpSession';
import { TeachingCenterError, TeachingCenterFailure, teachingCenterJson, validateTeachingCenter } from '../main/ets/services/school/TeachingCenterResponse';
import { prepareTeachingCenter } from '../main/ets/services/school/TeachingCenterWarmup';
import { CourseScheduleApiRepository } from '../main/ets/services/jw/courseScheduleApiRepository';
import { ExamScheduleRepository } from '../main/ets/services/jw/examScheduleRepository';
import { CourseTermRepository } from '../main/ets/services/jw/courseTermRepository';
import { FreeClassroomRepository } from '../main/ets/services/jw/freeClassroomRepository';
import { buildLoginHealthSummary, doOperationRequiresLogin } from '../main/ets/services/auth/LoginHealthService';

class FixtureSchoolIdentity implements TeachingCenterIdentityReader {
  async username(): Promise<string | null> { return 'fixture-school'; }
}
class FixtureRooms extends FreeClassroomRepository { async restoreWebvpnCookiesFromStorage(): Promise<void> {} }
interface MessageContainer { message: string; }
interface ResultContainer { result: MessageContainer; }
interface DataContainer { datas: ResultContainer; }
function response(body: string, status: number = 200, url: string = 'https://jxzxehallapp.bit.edu.cn/api'): RcpResponseData {
  return { statusCode: status, bodyText: body, headers: {}, effectiveUrl: url };
}
function kind(result: RcpResponseData): string {
  try { teachingCenterJson<Object>(result); return 'ok'; }
  catch (error) { if (error instanceof TeachingCenterError) return error.kind; throw error as Error; }
}
class TeachingFixtureClient extends RcpSession {
  paths: string[] = [];
  business: RcpResponseData = response('{}');
  warmup: RcpResponseData = response('not JSON: a valid resource');
  failPath: string = '';
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url);
    if (this.failPath && url.includes(this.failPath)) return response('<html>统一身份认证</html>');
    return url.includes('index.do') || url.includes('getAppConfig') || url.includes('i18n.do') ? this.warmup : this.business;
  }
  async post(url: string, body?: string | ArrayBuffer | Uint8Array | Record<string, Object>, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.paths.push(url); return this.business;
  }
}
class FixtureCourses extends CourseScheduleApiRepository { async restoreCookiesFromStorage(): Promise<void> {} }
class FixtureExams extends ExamScheduleRepository { async restoreCookiesFromStorage(): Promise<void> {} }
class FixtureTerms extends CourseTermRepository {
  async restoreCookiesFromStorage(): Promise<void> {}
  protected async ensureTeachingCenterSession(): Promise<void> {}
}
class CacheFixture implements CourseScheduleLocalStoreLike {
  writes: number = 0;
  courses: CourseScheduleItem[] = JSON.parse('[{"id":"existing-course"}]') as CourseScheduleItem[];
  exams: ExamScheduleItem[] = JSON.parse('[{"id":"existing-exam"}]') as ExamScheduleItem[];
  loadCourses(): CourseScheduleItem[] { return this.courses; }
  loadExams(): ExamScheduleItem[] { return this.exams; }
  loadCustomSchedules(): CustomScheduleItem[] { return []; }
  saveCourses(items: CourseScheduleItem[]): void { this.writes++; this.courses = items; }
  saveExams(items: ExamScheduleItem[]): void { this.writes++; this.exams = items; }
}
async function rejection(operation: () => Promise<void>): Promise<string> {
  try { await operation(); return 'ok'; } catch (error) {
    if (error instanceof TeachingCenterError) return error.kind; throw error as Error;
  }
}
export default function teachingCenterTest() {
  describe('Teaching center response boundaries', () => {
    it('recognizes explicit 401 and ambiguous 403 as expired sessions', 0, () => {
      expect(kind(response('{}', 401))).assertEqual('session_expired');
      expect(kind(response('{}', 403))).assertEqual('session_expired');
    });
    it('preserves explicit HTML and JSON permission denial instead of renewing credentials', 0, () => {
      expect(kind(response('<html>无权访问</html>', 403))).assertEqual('access_denied');
      expect(kind(response('{"message":"没有权限"}', 403))).assertEqual('access_denied');
      expect(kind(response('{"datas":{"result":{"msg":"权限不足"}}}'))).assertEqual('access_denied');
    });
    it('distinguishes referer denial from session expiry', 0, () => {
      for (const body of ['Illegal refferer', 'Illegal Referer', '此页面不能跨域访问']) {
        expect(kind(response(body, 403))).assertEqual('referer');
      }
    });
    it('recognizes final login URLs absolute and relative redirects and login HTML', 0, () => {
      expect(kind(response('', 200, 'https://sso.bit.edu.cn/cas/login'))).assertEqual('session_expired');
      expect(kind(response('<html>用户名密码 login-page-flowkey</html>'))).assertEqual('session_expired');
      const redirect = response('', 302); redirect.headers = { Location: 'https://webvpn.bit.edu.cn/login' };
      expect(kind(redirect)).assertEqual('session_expired');
      redirect.headers = { location: '/cas/login?service=fixture' }; expect(kind(redirect)).assertEqual('session_expired');
      const webvpn = response('', 302, 'https://webvpn.bit.edu.cn/https/fixture'); webvpn.headers = { location: '/login' };
      expect(kind(webvpn)).assertEqual('session_expired');
    });
    it('does not classify ordinary HTML redirects or gateway failures as expired credentials', 0, () => {
      expect(kind(response('<html>maintenance</html>'))).assertEqual('format');
      expect(kind(response('<html>统一身份认证</html>', 503))).assertEqual('http');
      const redirect = response('', 302); redirect.headers = { location: '/fingerprint' };
      expect(kind(redirect)).assertEqual('http');
      expect(kind(response('{}', 429))).assertEqual('http');
    });
    it('recognizes explicit session expiry in response containers', 0, () => {
      for (const message of ['会话已过期', '会话失效', 'session expired', 'invalid session', '未登录', '请先登录']) {
        const payload: DataContainer = { datas: { result: { message } } };
        expect(kind(response(JSON.stringify(payload)))).assertEqual('session_expired');
      }
    });
    it('checks nested failure containers but does not interpret row data as response codes', 0, () => {
      expect(kind(response('{"datas":{"result":{"success":false}}}'))).assertEqual('business');
      expect(kind(response('{"code":500,"message":"fixture"}'))).assertEqual('business');
      expect(kind(response('{"error":"fixture"}'))).assertEqual('business');
      expect(kind(response('{"message":"课表未发布"}'))).assertEqual('business');
      expect(kind(response('{"code":0,"datas":{"result":{"rows":[{"code":500,"message":"无效课名"}]}}}'))).assertEqual('ok');
      expect(kind(response('{"success":true,"code":500}'))).assertEqual('ok');
    });
    it('rejects invalid JSON null arrays and primitive business responses', 0, () => {
      for (const text of ['', 'bad', 'null', '[]', 'true', '1']) expect(kind(response(text))).assertEqual('format');
      expect(kind(response('{}'))).assertEqual('ok');
    });
    it('does not expose raw response bodies in exception messages', 0, () => {
      try { teachingCenterJson<Object>(response('{"success":false,"message":"private-token-fixture"}')); }
      catch (error) { expect((error as Error).message.includes('private-token-fixture')).assertFalse(); }
    });
    it('validates warmup resources without assuming JSON and warms the target app after wdkbby', 0, async () => {
      const client = new TeachingFixtureClient(); await prepareTeachingCenter(client, 'https://fixture', 'wdksapMobile');
      expect(client.paths.length).assertEqual(4);
      expect(client.paths[0]).assertContain('/wdkbby/*default/index.do');
      expect(client.paths[1]).assertContain('getAppConfig'); expect(client.paths[2]).assertContain('i18n.do');
      expect(client.paths[3]).assertContain('/wdksapMobile/*default/index.do');
    });
    it('stops warmup on a failed index config or i18n before contacting business endpoints', 0, async () => {
      for (const path of ['index.do', 'getAppConfig', 'i18n.do']) {
        const client = new TeachingFixtureClient(); client.failPath = path;
        expect(await rejection(async () => { await prepareTeachingCenter(client, 'https://fixture'); })).assertEqual('session_expired');
        expect(client.paths[client.paths.length - 1]).assertContain(path);
      }
    });
    it('course exam term and classroom repositories all use the shared response classification', 0, async () => {
      const client = new TeachingFixtureClient(); client.business = response('{"message":"没有权限"}');
      const courses = new FixtureCourses({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }); const exams = new FixtureExams({ client, recovery: null, identityReader: new FixtureSchoolIdentity() });
      const terms = new FixtureTerms({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }); const rooms = new FixtureRooms({ client, recovery: null, identityReader: new FixtureSchoolIdentity() });
      const operations: Array<() => Promise<void>> = [
        async () => { await courses.getCourses('2026-2027-1'); },
        async () => { await exams.getExams('2026-2027-1'); },
        async () => { await terms.getCurrentTerm(); }, async () => { await terms.getTermList(); },
        async () => { await terms.getFirstDay('2026-2027-1'); },
        async () => { await rooms.getCampusInfos(); }, async () => { await rooms.getBuildingInfos(); },
        async () => { await rooms.getClassroomInfos({ termCode: '2026-2027-1', buildingId: 'fixture', date: '2026-12-05', periods: [] }); },
      ];
      for (const operation of operations) expect(await rejection(operation)).assertEqual('access_denied');
    });
    it('missing rows are invalid data while successful empty results remain empty', 0, async () => {
      const client = new TeachingFixtureClient();
      const courses = new FixtureCourses({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }); const exams = new FixtureExams({ client, recovery: null, identityReader: new FixtureSchoolIdentity() });
      const rooms = new FixtureRooms({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }); const terms = new FixtureTerms({ client, recovery: null, identityReader: new FixtureSchoolIdentity() });
      const operations: Array<() => Promise<void>> = [async () => { await courses.getCourses('2026-2027-1'); },
        async () => { await exams.getExams('2026-2027-1'); }, async () => { await rooms.getCampusInfos(); },
        async () => { await rooms.getBuildingInfos(); }, async () => { await terms.getTermList(); },
        async () => { await terms.getCurrentTerm(); }, async () => { await terms.getFirstDay('2026-2027-1'); }];
      for (const operation of operations) expect(await rejection(operation)).assertEqual('format');
      client.business = response('{"datas":{"cxxszhxqkb":{"rows":[]},"cxxsksap":{"rows":[]},"ggzdpx":{"rows":[]},"cxjxl":{"rows":[]},"xnxqcx":{"rows":[]}}}');
      expect((await courses.getCourses('2026-2027-1')).length).assertEqual(0);
      expect((await exams.getExams('2026-2027-1')).length).assertEqual(0);
      expect((await rooms.getCampusInfos()).length).assertEqual(0); expect((await rooms.getBuildingInfos()).length).assertEqual(0);
      expect((await terms.getTermList()).length).assertEqual(0);
    });
    it('failed classified responses never replace previously confirmed course or exam caches', 0, async () => {
      const client = new TeachingFixtureClient(); const cache = new CacheFixture();
      const repo = new CourseScheduleRepository({ localStore: cache,
        courseSource: new FixtureCourses({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }), examSource: new FixtureExams({ client, recovery: null, identityReader: new FixtureSchoolIdentity() }) });
      for (const body of ['{"message":"没有权限"}', '{"success":false}', '{}', '<html>maintenance</html>']) {
        client.business = response(body);
        expect(await rejection(async () => { await repo.refreshCourses('2026-2027-1', '2026-09-01', []); }) !== 'ok').assertTrue();
        expect(await rejection(async () => { await repo.refreshExams('2026-2027-1'); }) !== 'ok').assertTrue();
      }
      expect(cache.writes).assertEqual(0);
      expect(cache.courses[0].id).assertEqual('existing-course'); expect(cache.exams[0].id).assertEqual('existing-exam');
    });
    it('permission referer HTTP business and parse errors bypass health checks and retries', 0, async () => {
      for (const kind of ['access_denied', 'referer', 'http', 'business', 'format'] as TeachingCenterFailure[]) {
        let operations = 0; let checks = 0; let refreshes = 0;
        expect(await rejection(async () => {
          await doOperationRequiresLogin(async () => { operations++; throw new TeachingCenterError(kind, 'specific fixture reason'); },
            async () => { checks++; return buildLoginHealthSummary({ ok: false, message: '' }, { ok: false, message: '' }); },
            'jxzx', async () => { refreshes++; return 'FAILED'; });
        })).assertEqual(kind);
        expect(operations).assertEqual(1); expect(checks + refreshes).assertEqual(0);
      }
    });
    it('session-expired operations keep the existing single recovery and retry budget', 0, async () => {
      let operations = 0; let checks = 0; let refreshes = 0;
      const result = await doOperationRequiresLogin(async () => {
        operations++; if (operations === 1) throw new TeachingCenterError('session_expired', 'fixture expired'); return 'ok';
      }, async () => { checks++; return buildLoginHealthSummary({ ok: false, status: 'invalid', message: '' },
        { ok: true, message: '' }, { ok: refreshes > 0, status: refreshes ? 'valid' : 'invalid', message: '' }); },
      'jxzx', async () => { refreshes++; return 'SUCCESS'; });
      expect(result).assertEqual('ok'); expect(operations).assertEqual(2); expect(checks).assertEqual(2); expect(refreshes).assertEqual(1);
    });
  });
}
