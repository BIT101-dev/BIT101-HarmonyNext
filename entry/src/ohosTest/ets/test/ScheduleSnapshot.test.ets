import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, it, expect } from '@ohos/hypium';
import fs from '@ohos.file.fs';
import { ScheduleLocalStore, ScheduleSnapshot } from '../../../main/ets/services/schoolSchedule/ScheduleLocalStore';
import { loadScheduleWidgetPayload } from '../../../main/ets/services/schoolSchedule/ScheduleWidgetPublisher';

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
      } finally {
        const directory = root + '/bit101/school_schedule';
        for (const filename of ['snapshot-v1.json', 'snapshot-v1.json.tmp', 'custom_schedules.json']) {
          const path = directory + '/' + filename; if (fs.accessSync(path)) fs.unlinkSync(path);
        }
        fs.rmdirSync(directory); fs.rmdirSync(root + '/bit101'); fs.rmdirSync(root);
      }
    });
  });
}
