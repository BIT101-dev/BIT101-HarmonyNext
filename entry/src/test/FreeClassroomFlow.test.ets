import { describe, it, expect } from '@ohos/hypium';
import { AuthenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { TeachingCenterResult } from '../main/ets/services/school/TeachingCenterRecovery';
import { SchoolLoginMode } from '../main/ets/services/school/SchoolAuthTypes';
import { BuildingInfo, CampusInfo, ClassroomInfo, computeClassroomBusyStatus, buildClassroomDayRows,
  validateClassroomTimes } from '../main/ets/services/jw/freeClassroomRepository';
import { FreeClassroomQueryService, FreeClassroomQueryDeps, classroomDate } from '../main/ets/services/jw/freeClassroomQueryService';
import { FreeClassroomPageModel, FreeClassroomPageState, nextClassroomChange } from '../main/ets/services/jw/freeClassroomPageModel';
import { PeriodTime } from '../main/ets/services/jw/periodTimes';

const BUILDING: BuildingInfo = { buildingIndex: 'A', buildingName: '教学楼', campusCode: '1', campusName: '校区' };
const OTHER: BuildingInfo = { buildingIndex: 'B', buildingName: '另一栋', campusCode: '1', campusName: '校区' };
function morning(): PeriodTime[] {
  return [{ start: '08:00', end: '08:45' }, { start: '08:50', end: '09:35' }, { start: '09:55', end: '10:40' }];
}
class Gate {
  release: () => void = () => {};
  start: () => void = () => {};
  hold: Promise<void> = new Promise<void>(resolve => { this.release = resolve; });
  ready: Promise<void> = new Promise<void>(resolve => { this.start = resolve; });
  async wait(): Promise<void> { this.start(); await this.hold; }
}
class Fixture implements FreeClassroomQueryDeps {
  session: AuthenticationSession = new AuthenticationSession();
  account: string | null = 'owner';
  clock: number = new Date(2026, 8, 14, 8, 10).getTime();
  roomCalls: number = 0;
  buildingCalls: number = 0;
  campusCalls: number = 0;
  modeCalls: number = 0;
  routes: SchoolLoginMode[] = [];
  dates: string[] = [];
  roomGate: Gate | null = null;
  buildingGate: Gate | null = null;
  failRooms: boolean = false;
  failBuildings: boolean = false;
  recovered: boolean = false;
  staleReceipt: boolean = false;
  rows: ClassroomInfo[] = [{ classroomName: '101', busyTimeStr: '1,2' }];
  times: PeriodTime[] = morning();
  campus: string = '1';
  view: FreeClassroomPageState = { loading: false, error: '', buildings: [], expanded: [], rooms: [] };
  service: FreeClassroomQueryService = new FreeClassroomQueryService(this);
  now(): number { return this.clock; }
  async username(): Promise<string | null> { return this.account; }
  async mode(): Promise<SchoolLoginMode> { this.modeCalls++; return 'inner'; }
  async campuses(mode: SchoolLoginMode): Promise<TeachingCenterResult<CampusInfo[]>> {
    this.campusCalls++;
    return { value: [{ code: '1', displayName: '校区' }], mode, version: this.session.domainVersion('school') };
  }
  async buildings(mode: SchoolLoginMode, campus: string): Promise<TeachingCenterResult<BuildingInfo[]>> {
    this.buildingCalls++; const version = this.session.domainVersion('school');
    if (this.buildingGate) await this.buildingGate.wait();
    if (this.failBuildings) throw new Error('fixture buildings offline');
    return { value: [BUILDING, OTHER], mode, version };
  }
  async rooms(mode: SchoolLoginMode, building: string, date: string,
    active: () => boolean): Promise<TeachingCenterResult<ClassroomInfo[]>> {
    this.roomCalls++; this.routes.push(mode); this.dates.push(date);
    let version = this.session.domainVersion('school');
    if (this.roomGate) await this.roomGate.wait();
    if (!active()) throw new AuthFlowError('interaction_cancelled', 'fixture');
    if (this.failRooms) throw new Error('fixture rooms offline');
    if (this.recovered) {
      this.recovered = false; this.session.changed('school');
      if (!this.staleReceipt) version = this.session.domainVersion('school');
      mode = 'webvpn';
    }
    return { value: this.rows, mode, version };
  }
  model(): FreeClassroomPageModel {
    return new FreeClassroomPageModel({ queries: this.service, now: () => this.clock,
      times: () => this.times, version: () => this.session.domainVersion('school'),
      campus: () => this.campus, changed: state => { this.view = state; } });
  }
}
async function failure(operation: () => Promise<void>): Promise<string> {
  try { await operation(); return ''; } catch (error) {
    return error instanceof AuthFlowError ? error.kind : (error instanceof Error ? error.message : 'error');
  }
}
export default function freeClassroomFlowTest() {
  describe('Free classroom shared queries and page lifecycle', () => {
    it('shares one same-building request and returns independent caller copies', 0, async () => {
      const f = new Fixture(); f.roomGate = new Gate();
      const first = f.service.getRooms('A', 3); await f.roomGate.ready;
      const second = f.service.getRooms('A', 3); f.roomGate.release();
      const results = await Promise.all([first, second]);
      expect(f.roomCalls).assertEqual(1); results[0].value[0].classroomName = 'mutated';
      expect(results[1].value[0].classroomName).assertEqual('101');
      expect((await f.service.getRooms('A', 3)).value[0].classroomName).assertEqual('101');
    });
    it('retains an empty successful result as a same-day cache hit', 0, async () => {
      const f = new Fixture(); f.rows = [];
      expect((await f.service.getRooms('A', 3)).value.length).assertEqual(0);
      await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(1);
    });
    it('keeps building campus and period-count request keys separate', 0, async () => {
      const f = new Fixture();
      await Promise.all([f.service.getBuildings('1'), f.service.getBuildings('2')]);
      await Promise.all([f.service.getRooms('A', 3), f.service.getRooms('B', 3), f.service.getRooms('A', 13)]);
      expect(f.buildingCalls).assertEqual(2); expect(f.roomCalls).assertEqual(3);
    });
    it('does not issue any business request without a school account', 0, async () => {
      const f = new Fixture(); f.account = null;
      expect(await failure(async () => { await f.service.getBuildings('1'); })).assertEqual('interaction_required');
      expect(f.modeCalls).assertEqual(0); expect(f.buildingCalls).assertEqual(0);
    });
    it('one cancelled consumer does not cancel another visible consumer sharing the request', 0, async () => {
      const f = new Fixture(); f.roomGate = new Gate(); let active = true;
      const first = failure(async () => { await f.service.getRooms('A', 3, () => active); });
      await f.roomGate.ready; const second = f.service.getRooms('A', 3);
      // Let the second caller register before withdrawing the first.
      await f.service.getCampuses(); active = false; f.roomGate.release();
      expect(await first).assertEqual('interaction_cancelled'); expect((await second).value.length).assertEqual(1);
      expect(f.roomCalls).assertEqual(1);
    });
    it('does not cache a result when all request consumers leave', 0, async () => {
      const f = new Fixture(); f.roomGate = new Gate(); let active = true;
      const pending = failure(async () => { await f.service.getRooms('A', 3, () => active); });
      await f.roomGate.ready; active = false; f.roomGate.release();
      expect(await pending).assertEqual('interaction_cancelled');
      f.roomGate = null; await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(2);
    });
    it('accepts the recovery receipt version and reuses its actual route for subsequent queries', 0, async () => {
      const f = new Fixture(); f.recovered = true;
      const result = await f.service.getRooms('A', 3);
      expect(result.mode).assertEqual('webvpn'); expect(result.version).assertEqual(1);
      await f.service.getRooms('B', 3); expect(f.routes.join(',')).assertEqual('inner,webvpn');
    });
    it('rejects a result stamped by the previous school session', 0, async () => {
      const f = new Fixture(); f.recovered = true; f.staleReceipt = true;
      expect(await failure(async () => { await f.service.getRooms('A', 3); })).assertEqual('interaction_cancelled');
      await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(2);
    });
    it('checks session version again immediately before UI publication', 0, async () => {
      const f = new Fixture(); const result = await f.service.getRooms('A', 3); let published = false;
      f.session.changed('school');
      expect(await failure(async () => {
        await f.service.publish(result, () => true, () => { published = true; });
      })).assertEqual('interaction_cancelled'); expect(published).assertFalse();
    });
    it('rejects late logout and unannounced account changes without caching the old response', 0, async () => {
      for (const logout of [false, true]) {
        const f = new Fixture(); f.roomGate = new Gate();
        const pending = failure(async () => { await f.service.getRooms('A', 3); }); await f.roomGate.ready;
        f.account = 'other'; if (logout) f.session.invalidate();
        f.roomGate.release(); expect(await pending).assertEqual('interaction_cancelled');
        f.roomGate = null; await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(2);
      }
    });
    it('uses a new date and session cache after midnight instead of returning yesterday data', 0, async () => {
      const f = new Fixture(); await f.service.getRooms('A', 3);
      f.clock = new Date(2026, 8, 15, 0, 1).getTime();
      await f.service.getRooms('A', 3);
      f.session.changed('school'); await f.service.getRooms('A', 3);
      expect(f.roomCalls).assertEqual(3); expect(f.dates.join(',')).assertEqual('2026-09-14,2026-09-15,2026-09-15');
    });
    it('does not cache a request that finishes on a different date', 0, async () => {
      const f = new Fixture(); f.roomGate = new Gate();
      const pending = failure(async () => { await f.service.getRooms('A', 3); }); await f.roomGate.ready;
      f.clock += 86400000; f.roomGate.release();
      expect(await pending).assertEqual('interaction_cancelled');
      f.roomGate = null; await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(2);
    });
    it('does not cache malformed occupancy and permits a manual retry', 0, async () => {
      const f = new Fixture();
      for (const busy of ['oops', '0', '99', '2.5']) {
        f.rows = [{ classroomName: '101', busyTimeStr: busy }];
        expect((await failure(async () => { await f.service.getRooms('A', 3); })).length > 0).assertTrue();
      }
      f.rows = [{ classroomName: '101', busyTimeStr: null }];
      await f.service.getRooms('A', 3); expect(f.roomCalls).assertEqual(5);
    });
    it('failure stops automatic refresh until an explicit room retry', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1');
      f.failRooms = true; await model.toggle(BUILDING);
      for (let tick = 0; tick < 10; tick++) { f.clock += 60000; await model.tick(); }
      expect(f.roomCalls).assertEqual(1); expect(f.view.rooms[0].errorText).assertContain('offline');
      f.failRooms = false; await model.load(BUILDING);
      expect(f.roomCalls).assertEqual(2); expect(f.view.rooms[0].hasResult).assertTrue();
    });
    it('a failed refresh retains same-day rows but never automatically resends', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); await model.toggle(BUILDING);
      f.failRooms = true; await model.load(BUILDING, true);
      expect(f.view.rooms[0].rows.length).assertEqual(1);
      await model.tick(); expect(f.roomCalls).assertEqual(2);
      f.failRooms = false; await model.toggle(BUILDING); await model.toggle(BUILDING);
      expect(f.roomCalls).assertEqual(3); expect(f.view.rooms[0].errorText).assertEqual('');
    });
    it('building failure stays retryable and a stale campus response cannot replace the new page', 0, async () => {
      const f = new Fixture(); const model = f.model(); f.failBuildings = true;
      await model.start('1'); expect(f.view.error).assertContain('offline');
      f.failBuildings = false; await model.start('1', true); expect(f.view.buildings.length).assertEqual(2);
      f.buildingGate = new Gate(); const old = model.start('1', true); await f.buildingGate.ready;
      f.campus = '2'; f.buildingGate.release(); await old;
      expect(f.view.buildings.length).assertEqual(2); // Existing committed rows remain until campus selection is applied.
      f.buildingGate = null; await model.start('2'); expect(f.view.error).assertEqual('');
    });
    it('repeated expansion shares the active request and completion after collapse is quiet', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); f.roomGate = new Gate();
      const first = model.toggle(BUILDING); await f.roomGate.ready;
      const duplicate = model.load(BUILDING, true); await model.toggle(BUILDING);
      f.roomGate.release(); await first; await duplicate;
      expect(f.roomCalls).assertEqual(1); expect(f.view.expanded.length).assertEqual(0);
      expect(f.view.rooms[0].rows.length).assertEqual(0); expect(f.view.rooms[0].errorText).assertEqual('');
    });
    it('leaving the page clears loading and rejects a late building result', 0, async () => {
      const f = new Fixture(); const model = f.model(); f.buildingGate = new Gate();
      const pending = model.start('1'); await f.buildingGate.ready;
      model.stop(); f.buildingGate.release(); await pending;
      expect(f.view.loading).assertFalse(); expect(f.view.error).assertEqual(''); expect(f.view.buildings.length).assertEqual(0);
    });
    it('leaving the page rejects late rooms and an explicit later visit can retry', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); f.roomGate = new Gate();
      const pending = model.toggle(BUILDING); await f.roomGate.ready; model.stop(); f.roomGate.release(); await pending;
      expect(f.view.rooms.length).assertEqual(0); f.roomGate = null;
      await model.start('1'); await model.toggle(BUILDING); expect(f.roomCalls).assertEqual(2);
    });
    it('boundary ticks recalculate availability from the shared daily data without another HTTP request', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); await model.toggle(BUILDING);
      f.clock = new Date(2026, 8, 14, 8, 45).getTime(); await model.tick();
      expect(f.roomCalls).assertEqual(1);
      expect(f.view.rooms[0].cacheValidUntilMs).assertEqual(new Date(2026, 8, 14, 8, 50).getTime());
      f.clock = new Date(2026, 8, 15, 0, 1).getTime(); await model.tick();
      expect(f.roomCalls).assertEqual(2); expect(f.view.rooms[0].date).assertEqual('2026-09-15');
    });
    it('empty classrooms are valid cached results and refresh at the next day boundary', 0, async () => {
      const f = new Fixture(); f.rows = []; const model = f.model();
      await model.start('1'); await model.toggle(BUILDING); expect(f.view.rooms[0].hasResult).assertTrue();
      await model.tick(); expect(f.roomCalls).assertEqual(1);
      f.clock += 86400000; await model.tick(); expect(f.roomCalls).assertEqual(2);
    });
    it('invalid or failing timetable reads do not cache partial room results', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); f.times = [];
      await model.toggle(BUILDING); expect(f.roomCalls).assertEqual(0);
      expect(f.view.rooms[0].errorText.length > 0).assertTrue();
      f.times = morning(); await model.load(BUILDING);
      expect(f.view.rooms[0].hasResult).assertTrue();
      let rejected = false;
      try { validateClassroomTimes([{ start: '09:00', end: '08:00' }]); } catch (_) { rejected = true; }
      expect(rejected).assertTrue();
    });
    it('rejects a timetable changed while rooms are in flight', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); f.roomGate = new Gate();
      const pending = model.toggle(BUILDING); await f.roomGate.ready;
      f.times = [{ start: '10:00', end: '11:00' }]; f.roomGate.release(); await pending;
      expect(f.view.rooms[0].hasResult).assertFalse(); expect(f.view.rooms[0].errorText).assertEqual('');
    });
    it('invalidating school session removes displayed room results and obtains data for the new session', 0, async () => {
      const f = new Fixture(); const model = f.model(); await model.start('1'); await model.toggle(BUILDING);
      f.session.changed('school'); model.invalidateSession();
      expect(f.view.rooms[0].rows.length).assertEqual(0); await model.tick(); expect(f.roomCalls).assertEqual(2);
    });
    it('uses half-open occupied periods and does not join a break equal to the threshold', 0, () => {
      const row = buildClassroomDayRows([{ classroomName: '101', busyTimeStr: '1,2,3' }], 3)[0];
      expect(computeClassroomBusyStatus(row, morning(), '08:10', 10).detailText).assertEqual('(09:35)');
      expect(computeClassroomBusyStatus(row, morning(), '08:10', 5).detailText).assertEqual('(08:45)');
      const separated = buildClassroomDayRows([{ classroomName: '101', busyTimeStr: '1,3' }], 3)[0];
      expect(computeClassroomBusyStatus(separated, morning(), '08:45', 5).isFreeNow).assertTrue();
      expect(computeClassroomBusyStatus(separated, morning(), '10:40', 5).statusText).assertEqual('空闲到明天');
    });
    it('classifies exact threshold seconds and zero-threshold continuous periods correctly', 0, () => {
      const row = buildClassroomDayRows([{ classroomName: '101', busyTimeStr: '2' }], 3)[0];
      expect(computeClassroomBusyStatus(row, morning(), '08:45:00', 5).isFreeNow).assertTrue();
      expect(computeClassroomBusyStatus(row, morning(), '08:45:01', 5).isFreeNow).assertFalse();
      const touching: PeriodTime[] = [{ start: '08:00', end: '08:45' }, { start: '08:45', end: '09:30' }];
      const occupied = buildClassroomDayRows([{ classroomName: '101', busyTimeStr: '1,2' }], 2)[0];
      expect(computeClassroomBusyStatus(occupied, touching, '08:10', 0).detailText).assertEqual('(09:30)');
    });
    it('computes next local midnight after the final period and rejects invalid calendars before querying', 0, async () => {
      const f = new Fixture();
      expect(nextClassroomChange(new Date(2026, 8, 14, 23, 59).getTime(), morning()))
        .assertEqual(new Date(2026, 8, 15).getTime());
      expect(classroomDate(f.clock)).assertEqual('2026-09-14');
      expect((await failure(async () => { await f.service.getRooms('A', 0); })).length > 0).assertTrue();
      expect(f.roomCalls).assertEqual(0);
    });
  });
}
