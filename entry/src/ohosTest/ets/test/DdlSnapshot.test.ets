import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { describe, it, expect } from '@ohos/hypium';
import fs from '@ohos.file.fs';
import { DdlFileBackend } from '../../../main/ets/services/storage/DdlDataPlatform';
import { DdlDataRepository, DdlLegacyData, DdlCalendarDownload } from '../../../main/ets/services/deadline/DdlDataRepository';
import { AuthenticationSession } from '../../../main/ets/services/auth/AuthenticationSession';

class FixtureFiles extends DdlFileBackend {
  constructor(ctx: common.Context, directory: string) { super(ctx, directory); }
  async legacy(): Promise<DdlLegacyData> { return { items: '[]', hadCalendar: false }; }
  async clearLegacy(): Promise<void> {}
}
export default function ddlSnapshotDeviceTest() {
  describe('DDL snapshot real filesystem', () => {
    it('reopens one committed calendar snapshot ignores interrupted temp files and retains personal completion on logout', 0, async () => {
      const ctx = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const root = ctx.cacheDir + '/parity-ddl-' + Date.now();
      fs.mkdirSync(root);
      const session = new AuthenticationSession();
      let owner: string | null = 'fixture';
      const backend = new FixtureFiles(ctx, root);
      const repo = new DdlDataRepository({ backend, session, username: async () => owner });
      const result: DdlCalendarDownload = { baseUrl: 'https://lexue.bit.edu.cn', subscribeUrl: 'fixture-url',
        icsText: ['BEGIN:VCALENDAR', 'BEGIN:VEVENT', 'UID:work', 'SUMMARY:作业',
          'DTSTART:20261210T090000', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n') };
      try {
        const manual = await repo.addManual({ title: '个人事项', time: 1, done: true,
          courseName: '', description: '', location: '' }, 1);
        await repo.sync('fixture', async () => result);
        const path = root + '/bit101/deadline/snapshot-v1.json.tmp';
        const interrupted = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        try { fs.writeSync(interrupted.fd, '{partial'); fs.fsyncSync(interrupted.fd); }
        finally { fs.closeSync(interrupted); }
        const reopened = new DdlDataRepository({ backend: new FixtureFiles(ctx, root), session, username: async () => owner });
        const committed = await reopened.view();
        expect(committed.rawIcs).assertEqual(result.icsText); expect(committed.events.length).assertEqual(1);
        expect(committed.items.length).assertEqual(2);
        expect(committed.urls[result.baseUrl].url).assertEqual('fixture-url');
        owner = 'other';
        expect((await reopened.view()).items.length).assertEqual(1);
        expect((await reopened.view()).rawIcs).assertEqual(null);
        owner = null; session.beginLogout(); await reopened.clearImported(); session.endLogout();
        const loggedOut = await new DdlDataRepository({ backend: new FixtureFiles(ctx, root), session,
          username: async () => owner }).view();
        expect(loggedOut.items.length).assertEqual(1);
        expect(loggedOut.items[0].uid).assertEqual(manual.uid); expect(loggedOut.items[0].done).assertTrue();
        expect(loggedOut.rawIcs).assertEqual(null); expect(loggedOut.events.length).assertEqual(0);
        expect(Object.keys(loggedOut.urls).length).assertEqual(0);
        expect(fs.accessSync(path)).assertFalse();
      } finally {
        const directory = root + '/bit101/deadline';
        for (const name of ['snapshot-v1.json', 'snapshot-v1.json.tmp']) {
          const path = directory + '/' + name; if (fs.accessSync(path)) fs.unlinkSync(path);
        }
        fs.rmdirSync(directory); fs.rmdirSync(root + '/bit101'); fs.rmdirSync(root);
      }
    });
  });
}
