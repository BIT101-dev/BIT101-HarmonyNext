import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, it, expect } from '@ohos/hypium';
import fs from '@ohos.file.fs';
import { ScheduleLocalStore, ScheduleSnapshot } from '../../../main/ets/services/schoolSchedule/ScheduleLocalStore';
import { loadScheduleWidgetPayload } from '../../../main/ets/services/schoolSchedule/ScheduleWidgetPublisher';
import { acquireScheduleLease, withScheduleLease, readScheduleIdentity, writeScheduleIdentity } from '../../../main/ets/services/schoolSchedule/ScheduleAccess';
import { PeriodTimesStore } from '../../../main/ets/services/jw/periodTimesStore';
import { getDefaultPeriodTimes } from '../../../main/ets/services/jw/periodTimes';

export default function scheduleSnapshotDeviceTest() {
  describe('Schedule snapshot real filesystem', () => {
    it('atomically replaces an existing snapshot and ignores an interrupted temporary file after reopen', 0, () => {
      const ctx = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const root = ctx.cacheDir + '/parity-snapshot-' + Date.now();
      fs.mkdirSync(root);
      const store = new ScheduleLocalStore({ filesDir: root });
      const old: ScheduleSnapshot = { schema: 1, owner: 'fixture', coursesTerm: '2026-2027-1',
        info: { term: '2026-2027-1', firstDayISO: '2026-08-31' }, courses: [], exams: [] };
      try {
        store.saveSnapshot(old);
        const temporary = root + '/bit101/school_schedule/snapshot-v1.json.tmp';
        const interrupted = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        try { fs.writeSync(interrupted.fd, '{partial'); fs.fsyncSync(interrupted.fd); } finally { fs.closeSync(interrupted); }
        const reopened = new ScheduleLocalStore({ filesDir: root });
        expect(reopened.loadScheduleInfo('fixture')?.firstDayISO).assertEqual('2026-08-31');
        const next = reopened.loadSnapshot(); next.info = { term: '2026-2027-1', firstDayISO: '2026-09-07' };
        reopened.saveSnapshot(next);
        expect(new ScheduleLocalStore({ filesDir: root }).loadScheduleInfo('fixture')?.firstDayISO).assertEqual('2026-09-07');
        expect(fs.accessSync(temporary)).assertFalse();
        expect(reopened.loadScheduleInfo('other')).assertEqual(null);
        expect(reopened.loadScheduleInfo()).assertEqual(null);
        expect(loadScheduleWidgetPayload(root, 'fixture').deck.cacheReady).assertTrue();
        expect(loadScheduleWidgetPayload(root, 'other').deck.cacheReady).assertFalse();
        expect(loadScheduleWidgetPayload(root).deck.cards.length).assertEqual(0);
        reopened.saveCustomSchedules([{ id: 'personal', title: 'personal', subtitle: '', description: '',
          dateISO: '2026-12-05', beginTime: '09:00', endTime: '10:00', updatedAt: 1 }]);
        reopened.clearSchoolSnapshot();
        const loggedOut = new ScheduleLocalStore({ filesDir: root });
        expect(loggedOut.loadScheduleInfo('fixture')).assertEqual(null);
        expect(loggedOut.loadCustomSchedules()[0].id).assertEqual('personal');
        expect(loadScheduleWidgetPayload(root, 'fixture').deck.cacheReady).assertFalse();
        const snapshotPath = root + '/bit101/school_schedule/snapshot-v1.json';
        const broken = fs.openSync(snapshotPath, fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        try { fs.writeSync(broken.fd, '{broken'); } finally { fs.closeSync(broken); }
        expect(new ScheduleLocalStore({ filesDir: root }).loadCourses('fixture').length).assertEqual(0);
      } finally {
        const directory = root + '/bit101/school_schedule';
        for (const filename of ['snapshot-v1.json', 'snapshot-v1.json.tmp', 'snapshot-v1.backup.json',
          'snapshot-v1.backup.json.tmp', 'custom_schedules.json', 'access.lock']) {
          const path = directory + '/' + filename; if (fs.accessSync(path)) fs.unlinkSync(path);
        }
        fs.rmdirSync(directory); fs.rmdirSync(root + '/bit101'); fs.rmdirSync(root);
      }
    });
    it('excludes independently opened handles while publishing and identity mutation wait for the same file lease', 0, async () => {
      const ctx = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const root = ctx.cacheDir + '/parity-schedule-lock-' + Date.now(); fs.mkdirSync(root);
      const store = new ScheduleLocalStore({ filesDir: root });
      const lease = acquireScheduleLease(root);
      try {
        let blocked = false;
        try { const other = acquireScheduleLease(root); other.close(); } catch (_) { blocked = true; }
        expect(blocked).assertTrue();
        let writeBlocked = false;
        try { store.clearSchoolSnapshot(); } catch (_) { writeBlocked = true; }
        expect(writeBlocked).assertTrue();
        let timesBlocked = false;
        try { new PeriodTimesStore({ filesDir: root }).save(getDefaultPeriodTimes()); } catch (_) { timesBlocked = true; }
        expect(timesBlocked).assertTrue();
        writeScheduleIdentity(root, 'fixture');
        const original = readScheduleIdentity(root);
        let changed = false;
        const update = withScheduleLease(root, async () => { writeScheduleIdentity(root, null); changed = true; });
        await new Promise<void>(resolve => setTimeout(resolve, 60));
        expect(changed).assertFalse(); expect(readScheduleIdentity(root)?.epoch).assertEqual(original?.epoch);
        lease.close(); await update;
        expect(changed).assertTrue(); expect(readScheduleIdentity(root)?.owner).assertEqual(null);
        expect(readScheduleIdentity(root)?.epoch === original?.epoch).assertFalse();
        await store.withAccess(async () => {
          store.clearSchoolSnapshot();
          expect(store.loadSnapshot().owner).assertEqual('');
        });
        new PeriodTimesStore({ filesDir: root }).save(getDefaultPeriodTimes());
        expect(new PeriodTimesStore({ filesDir: root }).load().length).assertEqual(13);
      } finally {
        lease.close();
        const directory = root + '/bit101/school_schedule';
        for (const filename of ['access.lock', 'identity-v1.json', 'identity-v1.json.tmp',
          'snapshot-v1.json', 'snapshot-v1.json.tmp', 'snapshot-v1.backup.json']) {
          const path = directory + '/' + filename; if (fs.accessSync(path)) fs.unlinkSync(path);
        }
        for (const filename of ['period_times.json', 'period_times.json.tmp']) {
          const path = root + '/' + filename; if (fs.accessSync(path)) fs.unlinkSync(path);
        }
        fs.rmdirSync(directory); fs.rmdirSync(root + '/bit101'); fs.rmdirSync(root);
      }
    });
  });
}
