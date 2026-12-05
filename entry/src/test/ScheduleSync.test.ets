import { describe, it, expect } from '@ohos/hypium';
import { ScheduleSync, ScheduleSyncDeps, ScheduleSyncSource } from '../main/ets/services/schoolSchedule/ScheduleSync';
import { ScheduleLocalStore, ScheduleSnapshot, ScheduleFileAccess } from '../main/ets/services/schoolSchedule/ScheduleLocalStore';
import { CourseScheduleItem, ExamScheduleItem } from '../main/ets/services/schoolSchedule/ScheduleModels';
import { AuthenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';
import { mapCourseScheduleApiResponse } from '../main/ets/services/jw/courseScheduleApiRepository';

const TERM = '2026-2027-1';
const DAY = '2026-08-31';
function course(id: string): CourseScheduleItem {
  return { id, term: TERM, name: id, teacher: '', classroom: '', description: '', weeks: '[1]',
    weekday: 1, startSection: 1, endSection: 2, campus: '', number: id, credit: 1.5, hour: 24,
    type: '', category: '', department: '' };
}
function exam(id: string): ExamScheduleItem {
  return { id, term: TERM, name: id, courseId: id, teacher: '', classroom: '', dateISO: '2027-01-01',
    beginTime: '09:00', endTime: '11:00', examMode: '', seatId: '' };
}
class Files implements ScheduleFileAccess {
  values: Map<string, string> = new Map();
  fail: boolean = false;
  readFail: boolean = false;
  exists(path: string): boolean { return this.values.has(path); }
  mkdir(path: string): void { this.values.set(path, ''); }
  read(path: string): string { if (this.readFail) throw new Error('fixture read'); return this.values.get(path) ?? ''; }
  replace(path: string, text: string): void {
    this.values.set(path + '.tmp', text.slice(0, 8));
    if (this.fail) throw new Error('fixture disk full');
    this.values.set(path, text);
    this.values.delete(path + '.tmp');
  }
}
class Source implements ScheduleSyncSource {
  calls: string[] = [];
  fail: string = '';
  day: string = DAY;
  courses: CourseScheduleItem[] = [course('new')];
  hold: Promise<void> | null = null;
  started: () => void = () => {};
  async getCurrentTerm(): Promise<string> { this.calls.push('term'); return TERM; }
  async getFirstDay(term: string): Promise<string> {
    this.calls.push('day');
    if (this.fail === 'day') throw new Error('fixture calendar');
    return this.day;
  }
  async getCourses(term: string): Promise<CourseScheduleItem[]> {
    this.calls.push('courses'); this.started();
    if (this.hold) await this.hold;
    if (this.fail === 'courses') throw new Error('fixture courses');
    return this.courses;
  }
  async getExams(term: string): Promise<ExamScheduleItem[]> {
    this.calls.push('exams');
    if (this.fail === 'cancel') throw new AuthFlowError('interaction_cancelled', 'fixture');
    if (this.fail === 'exams') throw new Error('fixture exams');
    return [exam('new')];
  }
}
class Fixture implements ScheduleSyncDeps {
  files: Files = new Files();
  store: ScheduleLocalStore = new ScheduleLocalStore({ filesDir: '/fixture', files: this.files });
  session: AuthenticationSession = new AuthenticationSession();
  net: Source = new Source();
  account: string | null = 'owner';
  published: number = 0;
  applied: number = 0;
  term: string = TERM;
  day: string = DAY;
  publishHold: Promise<void> | null = null;
  publishStarted: () => void = () => {};
  publishFail: boolean = false;
  constructor() {
    this.store.saveSnapshot({ schema: 1, owner: 'owner', coursesTerm: TERM, info: { term: TERM, firstDayISO: DAY },
      courses: [course('old')], exams: [exam('old')] });
  }
  async username(): Promise<string | null> { return this.account; }
  async source(): Promise<ScheduleSyncSource> { return this.net; }
  applyTerm(term: string, day: string): void { this.applied++; this.term = term; this.day = day; }
  async publish(active: () => Promise<void>): Promise<void> {
    this.publishStarted();
    if (this.publishHold) await this.publishHold;
    await active(); this.published++;
    if (this.publishFail) throw new Error('fixture FormKit unavailable');
  }
  sync(): ScheduleSync { return new ScheduleSync(this); }
}
async function failure(run: () => Promise<Object>): Promise<string> {
  try { await run(); return ''; } catch (error) {
    return error instanceof AuthFlowError ? error.kind : (error instanceof Error ? error.message : 'error');
  }
}
export default function scheduleSyncTest() {
  describe('Shared school schedule staging and snapshot commit', () => {
    it('keeps a committed complete snapshot when widget delivery fails and returns a retryable warning', 0, async () => {
      const f = new Fixture(); f.publishFail = true;
      const result = await f.sync().refresh();
      expect(result.widgetWarning).assertContain('课表已保存');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('new');
      expect(f.store.loadExams('owner')[0].id).assertEqual('new');
      expect(f.store.loadScheduleInfo('owner')?.firstDayISO).assertEqual(DAY);
      expect(f.applied).assertEqual(1);
    });
    it('preserves exam and widget warnings independently instead of claiming complete success', 0, async () => {
      const f = new Fixture(); f.net.fail = 'exams'; f.publishFail = true;
      const result = await f.sync().refresh();
      expect(result.examWarning.length > 0).assertTrue(); expect(result.widgetWarning.length > 0).assertTrue();
      expect(f.store.loadExams('owner')[0].id).assertEqual('old');
    });
    it('reopens the previously committed whole backup when the formal snapshot is corrupt', 0, async () => {
      const f = new Fixture(); await f.sync().refresh();
      f.files.values.set('/fixture/bit101/school_schedule/snapshot-v1.json', '{broken');
      const reopened = new ScheduleLocalStore({ filesDir: '/fixture', files: f.files });
      expect(reopened.loadCourses('owner')[0].id).assertEqual('old');
      expect(reopened.loadExams('owner')[0].id).assertEqual('old');
      expect(reopened.loadScheduleInfo('owner')?.firstDayISO).assertEqual(DAY);
      expect(reopened.loadCourses('other').length).assertEqual(0);
    });
    it('rejects malformed individual records instead of showing corrupt courses from a structurally valid snapshot', 0, () => {
      const f = new Fixture();
      const raw = f.store.loadSnapshot(); raw.courses[0].weekday = 0;
      f.files.values.set('/fixture/bit101/school_schedule/snapshot-v1.json', JSON.stringify(raw));
      let rejected = false; try { f.store.loadCourses('owner'); } catch (_) { rejected = true; }
      expect(rejected).assertTrue();
    });
    it('repairs corrupt formal and backup snapshots only after complete successful network staging', 0, async () => {
      const f = new Fixture();
      f.files.values.set('/fixture/bit101/school_schedule/snapshot-v1.json', '{broken');
      f.files.values.set('/fixture/bit101/school_schedule/snapshot-v1.backup.json', '{broken');
      await f.sync().refresh();
      expect(f.store.loadCourses('owner')[0].id).assertEqual('new');
      expect(f.store.loadExams('owner')[0].id).assertEqual('new');
    });
    it('does not repair unknown lost exams by treating partial course success as a complete recovered snapshot', 0, async () => {
      const f = new Fixture(); f.net.fail = 'exams';
      const path = '/fixture/bit101/school_schedule/snapshot-v1.json'; f.files.values.set(path, '{broken');
      expect(await failure(async () => f.sync().refresh())).assertContain('课表快照损坏');
      expect(f.files.values.get(path)).assertEqual('{broken'); expect(f.published).assertEqual(0);
    });
    it('exam or calendar only requests cannot overwrite an unreadable complete schedule', 0, async () => {
      const f = new Fixture(); const path = '/fixture/bit101/school_schedule/snapshot-v1.json';
      f.files.values.set(path, '{broken');
      for (const kind of ['exams', 'calendar']) {
        expect(await failure(async () => f.sync().refresh(kind as 'exams' | 'calendar', TERM))).assertContain('课表快照损坏');
      }
      expect(f.files.values.get(path)).assertEqual('{broken');
    });
    it('a backup write failure aborts the new commit and preserves the last complete formal file', 0, async () => {
      const f = new Fixture(); const path = '/fixture/bit101/school_schedule/snapshot-v1.json';
      const original = f.files.values.get(path); f.files.fail = true;
      expect(await failure(async () => f.sync().refresh())).assertContain('保存课表');
      expect(f.files.values.get(path)).assertEqual(original);
      expect(f.published).assertEqual(0); expect(f.applied).assertEqual(0);
    });
    it('logout empties the recovery backup so later corruption cannot resurrect an old account schedule', 0, async () => {
      const f = new Fixture(); await f.sync().refresh(); f.store.clearSchoolSnapshot();
      f.files.values.set('/fixture/bit101/school_schedule/snapshot-v1.json', '{broken');
      expect(f.store.loadCourses('owner').length).assertEqual(0);
      expect(f.store.loadExams('owner').length).assertEqual(0);
      expect(f.store.loadScheduleInfo('owner')).assertEqual(null);
    });
    it('stores a fresh generation for every committed snapshot without mutating the input object', 0, () => {
      const f = new Fixture(); const first = f.store.loadSnapshot();
      f.store.saveSnapshot(first);
      const second = f.store.loadSnapshot();
      expect(first.generation === second.generation).assertFalse();
      expect(first.owner).assertEqual('owner');
    });
    it('requires an explicit matching owner at every persisted schedule reader', 0, () => {
      const f = new Fixture();
      for (const owner of [null, '', 'other']) {
        expect(f.store.loadCourses(owner).length).assertEqual(0);
        expect(f.store.loadExams(owner).length).assertEqual(0);
        expect(f.store.loadScheduleInfo(owner)).assertEqual(null);
        expect(f.store.hasCachedCourses(TERM, owner)).assertFalse();
      }
      expect(f.store.loadCourses().length).assertEqual(0);
      expect(f.store.loadExams().length).assertEqual(0);
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old');
      expect(f.store.loadExams('owner')[0].id).assertEqual('old');
      expect(f.store.hasCachedCourses(TERM, 'owner')).assertTrue();
    });
    it('leaves unowned legacy files intact without assigning them to the current account', 0, () => {
      const files = new Files();
      const root = '/legacy/bit101/school_schedule/';
      files.values.set(root + 'courses.json', JSON.stringify([course('legacy')]));
      files.values.set(root + 'exams.json', JSON.stringify([exam('legacy')]));
      files.values.set(root + 'schedule_info.json', JSON.stringify({ term: TERM, firstDayISO: DAY }));
      const store = new ScheduleLocalStore({ filesDir: '/legacy', files });
      expect(store.loadCourses('owner').length).assertEqual(0);
      expect(store.loadExams('owner').length).assertEqual(0);
      expect(store.loadScheduleInfo('owner')).assertEqual(null);
      expect(store.hasCachedCourses(TERM, 'owner')).assertFalse();
      expect(files.values.get(root + 'courses.json')).assertEqual(JSON.stringify([course('legacy')]));
    });
    it('does not expose an unowned versioned snapshot to an authenticated account', 0, () => {
      const f = new Fixture(); const snapshot = f.store.loadSnapshot(); snapshot.owner = '';
      f.store.saveSnapshot(snapshot);
      expect(f.store.loadCourses('owner').length).assertEqual(0);
      expect(f.store.loadExams('owner').length).assertEqual(0);
      expect(f.store.hasCachedCourses(TERM, 'owner')).assertFalse();
    });
    it('clears school snapshot idempotently while retaining custom schedules and blocking legacy fallback', 0, () => {
      const f = new Fixture();
      const custom = '[{"id":"custom","title":"personal","dateISO":"2026-12-05","beginTime":"09:00","endTime":"10:00"}]';
      f.files.values.set('/fixture/bit101/school_schedule/custom_schedules.json', custom);
      f.files.values.set('/fixture/bit101/school_schedule/courses.json', JSON.stringify([course('legacy')]));
      f.store.clearSchoolSnapshot(); f.store.clearSchoolSnapshot();
      const restored = new ScheduleLocalStore({ filesDir: '/fixture', files: f.files });
      expect(restored.loadCourses('owner').length).assertEqual(0);
      expect(restored.loadExams('owner').length).assertEqual(0);
      expect(restored.loadScheduleInfo('owner')).assertEqual(null);
      expect(restored.loadCustomSchedules()[0].title).assertEqual('personal');
      expect(restored.loadSnapshot().courses.length).assertEqual(0);
    });
    it('hides residual school data without identity when cleanup fails and allows cleanup retry', 0, () => {
      const f = new Fixture(); f.files.fail = true; let failed = false;
      try { f.store.clearSchoolSnapshot(); } catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect(f.store.loadCourses(null).length).assertEqual(0);
      expect(f.store.loadCourses('other').length).assertEqual(0);
      f.files.fail = false; f.store.clearSchoolSnapshot();
      expect(f.store.loadCourses('owner').length).assertEqual(0);
    });
    it('invalidates view listeners before waiting for persistence and supports disposal', 0, () => {
      const session = new AuthenticationSession(); let cleared = 0;
      const stop = session.observeIdentity(() => { cleared++; });
      const broken = session.observeIdentity(() => { throw new Error('disposed view'); });
      session.invalidate(); expect(cleared).assertEqual(1);
      session.identityChanged(); expect(cleared).assertEqual(2);
      stop(); broken(); session.invalidate(); expect(cleared).assertEqual(2);
    });
    it('revokes school reads during logout before asynchronous drain and restores normal reads afterward', 0, () => {
      const session = new AuthenticationSession();
      const revision = session.current();
      session.beginLogout();
      expect(session.isLoggingOut()).assertTrue();
      expect(session.current() > revision).assertTrue();
      session.endLogout();
      expect(session.isLoggingOut()).assertFalse();
    });
    it('stages term courses and exams then replaces one snapshot and restores decimal credit', 0, async () => {
      const f = new Fixture(); const result = await f.sync().refresh();
      expect(f.net.calls.join(',')).assertEqual('term,day,courses,exams');
      expect(result.examWarning).assertEqual(''); expect(f.published).assertEqual(1);
      const restored = new ScheduleLocalStore({ filesDir: '/fixture', files: f.files });
      expect(restored.loadCourses('owner')[0].credit).assertEqual(1.5);
      expect(restored.loadExams('owner')[0].id).assertEqual('new');
      expect(restored.loadScheduleInfo('owner')?.firstDayISO).assertEqual(DAY);
    });
    it('keeps the complete old snapshot when calendar lookup fails', 0, async () => {
      const f = new Fixture(); f.net.fail = 'day';
      expect(await failure(async () => f.sync().refresh())).assertContain('获取学期开始日期');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old');
      expect(f.net.calls.join(',')).assertEqual('term,day'); expect(f.published).assertEqual(0);
    });
    it('rejects impossible calendar dates before requesting courses', 0, async () => {
      const f = new Fixture(); f.net.day = '2026-02-30';
      expect(await failure(async () => f.sync().refresh())).assertContain('学期或首日无效');
      expect(f.net.calls.indexOf('courses')).assertEqual(-1);
      expect(f.store.loadScheduleInfo('owner')?.firstDayISO).assertEqual(DAY);
    });
    it('keeps courses exams and settings when the course request fails', 0, async () => {
      const f = new Fixture(); f.net.fail = 'courses';
      expect(await failure(async () => f.sync().refresh())).assertContain('获取课程表');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.store.loadExams('owner')[0].id).assertEqual('old');
      expect(f.applied).assertEqual(0); expect(f.net.calls.indexOf('exams')).assertEqual(-1);
    });
    it('commits courses with a warning and preserves exams when exams fail', 0, async () => {
      const f = new Fixture(); f.net.fail = 'exams'; const result = await f.sync().refresh();
      expect(result.examWarning).assertContain('已保留原考试');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('new'); expect(f.store.loadExams('owner')[0].id).assertEqual('old');
      expect(f.net.calls.filter(step => step === 'courses').length).assertEqual(1);
    });
    it('exam-only retry never requests courses and preserves the previous snapshot on failure', 0, async () => {
      const f = new Fixture(); f.net.fail = 'exams';
      expect(await failure(async () => f.sync().refresh('exams', TERM))).assertContain('获取考试安排');
      expect(f.store.loadExams('owner')[0].id).assertEqual('old');
      f.net.fail = ''; await f.sync().refresh('exams', TERM);
      expect(f.net.calls.indexOf('courses')).assertEqual(-1);
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.store.loadExams('owner')[0].id).assertEqual('new');
    });
    it('accepts a verified empty course result as a cache hit', 0, async () => {
      const f = new Fixture(); f.net.courses = []; await f.sync().refresh();
      expect(f.store.loadCourses('owner').length).assertEqual(0); expect(f.store.hasCachedCourses(TERM, 'owner')).assertTrue();
    });
    it('does not convert cancellation into partial success', 0, async () => {
      const f = new Fixture(); f.net.fail = 'cancel';
      expect(await failure(async () => f.sync().refresh())).assertEqual('interaction_cancelled');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.published).assertEqual(0);
    });
    it('propagates disk replacement failure and recovers old courses exams and term after restart', 0, async () => {
      const f = new Fixture(); f.files.fail = true;
      expect(await failure(async () => f.sync().refresh())).assertContain('保存课表');
      expect(f.applied).assertEqual(0); expect(f.published).assertEqual(0);
      const restored = new ScheduleLocalStore({ filesDir: '/fixture', files: f.files });
      expect(restored.loadCourses('owner')[0].id).assertEqual('old'); expect(restored.loadExams('owner')[0].id).assertEqual('old');
      expect(restored.loadScheduleInfo('owner')?.term).assertEqual(TERM);
      f.files.fail = false; await f.sync().refresh(); expect(restored.loadCourses('owner')[0].id).assertEqual('new');
    });
    it('propagates legacy course exam metadata and custom write failures', 0, () => {
      const f = new Fixture(); f.files.fail = true; let failures = 0;
      try { f.store.saveCourses([]); } catch (_) { failures++; }
      try { f.store.saveExams([]); } catch (_) { failures++; }
      try { f.store.saveScheduleInfo({ term: TERM, firstDayISO: DAY }); } catch (_) { failures++; }
      try { f.store.saveCustomSchedules([]); } catch (_) { failures++; }
      expect(failures).assertEqual(4);
    });
    it('does not turn read failure into successful empty data', 0, async () => {
      const f = new Fixture(); f.files.readFail = true;
      expect(await failure(async () => f.sync().refresh())).assertContain('fixture read'); expect(f.published).assertEqual(0);
    });
    it('rejects late work after logout and allows a later refresh to proceed', 0, async () => {
      const f = new Fixture(); let resume: () => void = () => {};
      f.net.hold = new Promise<void>(resolve => { resume = resolve; });
      let started: () => void = () => {}; const ready = new Promise<void>(resolve => { started = resolve; });
      f.net.started = started; const pending = failure(async () => f.sync().refresh()); await ready;
      f.session.invalidate(); resume(); expect(await pending).assertEqual('interaction_cancelled');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.published).assertEqual(0);
      f.net.hold = null; await f.sync().refresh(); expect(f.published).assertEqual(1);
    });
    it('rejects an account change even without revision notification', 0, async () => {
      const f = new Fixture(); f.net.started = () => { f.account = 'other'; };
      expect(await failure(async () => f.sync().refresh())).assertEqual('interaction_cancelled');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old');
    });
    it('serializes separate page instances including their network staging', 0, async () => {
      const f = new Fixture(); let resume: () => void = () => {};
      f.net.hold = new Promise<void>(resolve => { resume = resolve; });
      let started: () => void = () => {}; const ready = new Promise<void>(resolve => { started = resolve; });
      f.net.started = started; const first = f.sync().refresh('courses', TERM); await ready;
      const second = f.sync().refresh('exams', TERM); await Promise.resolve();
      expect(f.net.calls.join(',')).assertEqual('day,courses');
      resume(); await first; await second; expect(f.net.calls.join(',')).assertEqual('day,courses,day,exams');
    });
    it('cancels queued work captured before logout', 0, async () => {
      const f = new Fixture(); let resume: () => void = () => {};
      f.net.hold = new Promise<void>(resolve => { resume = resolve; });
      let started: () => void = () => {}; const ready = new Promise<void>(resolve => { started = resolve; });
      f.net.started = started; const first = failure(async () => f.sync().refresh()); await ready;
      const second = failure(async () => f.sync().refresh()); f.session.invalidate(); resume();
      expect(await first).assertEqual('interaction_cancelled'); expect(await second).assertEqual('interaction_cancelled');
      expect(f.net.calls.filter(step => step === 'courses').length).assertEqual(1);
    });
    it('checks cancellation before publishing a staged card while logout waits for commit', 0, async () => {
      const f = new Fixture(); let resume: () => void = () => {};
      f.publishHold = new Promise<void>(resolve => { resume = resolve; });
      let started: () => void = () => {}; const ready = new Promise<void>(resolve => { started = resolve; });
      f.publishStarted = started; const pending = failure(async () => f.sync().refresh()); await ready;
      f.session.invalidate(); let cleared = false;
      const logout = f.session.serialize(async () => { cleared = true; });
      expect(cleared).assertFalse(); resume(); expect(await pending).assertEqual('interaction_cancelled');
      await logout; expect(cleared).assertTrue(); expect(f.published).assertEqual(0);
    });
    it('does not adopt unknown legacy exams on partial success for a new owner', 0, async () => {
      const f = new Fixture(); const old = f.store.loadSnapshot(); old.owner = ''; f.store.saveSnapshot(old);
      f.net.fail = 'exams'; await f.sync().refresh(); expect(f.store.loadExams('owner').length).assertEqual(0);
    });
    it('updates calendar and term together without fetching or changing course and exam rows', 0, async () => {
      const f = new Fixture(); f.net.day = '2026-09-07';
      await f.sync().refresh('calendar', TERM);
      expect(f.net.calls.join(',')).assertEqual('day');
      expect(f.store.loadScheduleInfo('owner')?.firstDayISO).assertEqual('2026-09-07');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.store.loadExams('owner')[0].id).assertEqual('old');
    });
    it('keeps the old calendar when term snapshot replacement fails midway', 0, async () => {
      const f = new Fixture(); f.net.day = '2026-09-07'; f.files.fail = true;
      expect(await failure(async () => f.sync().refresh('calendar', TERM))).assertContain('保存课表');
      const restored = new ScheduleLocalStore({ filesDir: '/fixture', files: f.files });
      expect(restored.loadScheduleInfo('owner')?.firstDayISO).assertEqual(DAY); expect(f.day).assertEqual(DAY);
      expect(f.published).assertEqual(0);
    });
    it('rejects a page cancellation before its staged network result is committed', 0, async () => {
      const f = new Fixture(); let active = true; f.net.started = () => { active = false; };
      expect(await failure(async () => f.sync().refresh('all', TERM, () => {}, () => active))).assertEqual('interaction_cancelled');
      expect(f.store.loadCourses('owner')[0].id).assertEqual('old'); expect(f.published).assertEqual(0);
    });
    it('does not treat an exam-only empty result as an empty course cache', 0, async () => {
      const f = new Fixture(); const old = f.store.loadSnapshot(); old.owner = 'other'; f.store.saveSnapshot(old);
      await f.sync().refresh('exams', TERM);
      expect(f.store.hasCachedCourses(TERM, 'owner')).assertFalse(); expect(f.store.loadCourses('owner').length).assertEqual(0);
    });
    it('distinguishes malformed non-empty course arrangements from an empty successful list', 0, () => {
      let failed = false;
      try { mapCourseScheduleApiResponse({ datas: { cxxszhxqkb: { rows: [{ KCM: 'incomplete' }] } } }, TERM); }
      catch (_) { failed = true; }
      expect(failed).assertTrue();
      expect(mapCourseScheduleApiResponse({ datas: { cxxszhxqkb: { rows: [] } } }, TERM).length).assertEqual(0);
    });
  });
}
