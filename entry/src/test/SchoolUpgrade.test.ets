import { describe, expect, it } from '@ohos/hypium';
import { migrateLegacyLexueJar, MigrationPreferences } from '../main/ets/services/storage/LegacyLexueMigration';
import { communityClientHeaders } from '../main/ets/core/network/CommunityClientInfo';
import { commitSessionWrites, SessionWrite } from '../main/ets/services/auth/SessionCommit';
import { TimetableRepository } from '../main/ets/services/jw/timetableRepository';
import { SemesterCache, SemesterRepository, SemesterId } from '../main/ets/services/jw/semesterRepository';
import { SemesterSnapshot } from '../main/ets/services/storage/semesterStore';
import { ToInstancesDeps } from '../main/ets/services/jw/normalize';
import { AuthenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { TextResponse } from '../main/ets/core/network/textTransport';

class UpgradeFixture implements MigrationPreferences {
  disk: Set<string> = new Set(['lexue_cookie_jar', 'lexue_cookie_jar_inner', 'school_cookie_jar_webvpn',
    'bit101_fake_cookie', 'current_username', 'ddl_items_json']);
  pending: Set<string> = new Set(this.disk);
  flushes: number = 0;
  failAt: number = 0;
  async has(key: string): Promise<boolean> { return this.pending.has(key); }
  async delete(key: string): Promise<void> { this.pending.delete(key); }
  async put(key: string, value: boolean): Promise<void> { if (value) this.pending.add(key); }
  async flush(): Promise<void> {
    this.flushes++;
    if (this.flushes === this.failAt) throw new Error('fixture disk error');
    this.disk = new Set(this.pending);
  }
}

export default function schoolUpgradeTest() {
  describe('School session upgrade and community client metadata', () => {
    it('community profile guards reject replaced sessions and logout but permit unrelated school updates', 0, () => {
      const session = new AuthenticationSession();
      const first = session.communityGuard();
      session.changed('school');
      first();
      session.changed('community');
      let replaced = false;
      try { first(); } catch (_) { replaced = true; }
      expect(replaced).assertTrue();
      const second = session.communityGuard();
      session.beginLogout();
      let loggedOut = false;
      try { second(); } catch (_) { loggedOut = true; }
      expect(loggedOut).assertTrue();
    });
    it('maps legacy calendar records, retains confirmed data after an error and accepts a valid empty calendar', 0, async () => {
      const link = 'https://fixture.invalid/calendar.ics';
      let body = ['BEGIN:VCALENDAR', 'BEGIN:VEVENT', 'UID:x', 'SUMMARY:Course', 'LOCATION:R1',
        'DTSTART:20261206T100000', 'DTEND:20261206T110000', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
      let status = 200;
      let downloads = 0;
      const timetable = new TimetableRepository('https://fixture.invalid', false, async () => 'fixture', async (url, options) => {
        if (url === link) { downloads++; expect(options.header['webvpn-cookie'] === undefined).assertTrue(); }
        return { responseCode: url === link ? status : 200, header: {}, result: url === link ? body : '{"data":{"url":"https://fixture.invalid/calendar.ics"}}' };
      });
      let saved: SemesterSnapshot | null = null;
      const cache: SemesterCache = { loadSemester: async () => saved, saveSemester: async value => { saved = value; } };
      const dates: ToInstancesDeps = { parseIcsToDate: () => new Date(2026, 11, 6), periodIndexByStart: () => 1,
        periodSpanByStartEnd: () => 1, sanitizeLocation: text => text ?? '', trimTitle: text => text ?? '',
        fmtDateISO: () => '2026-12-06', weekStartISOOf: () => '2026-11-30' };
      const repo = new SemesterRepository(timetable, { filesDir: '' }, dates, cache);
      const term: SemesterId = { id: 'fixture-term' };
      const first = await repo.getSemester(term);
      expect(first.semester.instances[0].room).assertEqual('R1');
      expect(first.semester.instances[0].title).assertEqual('Course');
      expect((await repo.getSemester(term)).fromCache).assertTrue();
      expect(downloads).assertEqual(1);
      for (const code of [200, 503]) {
        status = code; body = '';
        let rejected = false;
        try { await repo.getSemester(term, true); } catch (_) { rejected = true; }
        expect(rejected).assertTrue();
        expect((await repo.getSemester(term)).semester.instances.length).assertEqual(1);
      }
      status = 200; body = 'BEGIN:VCALENDAR\r\nEND:VCALENDAR';
      expect((await repo.getSemester(term, true)).semester.instances.length).assertEqual(0);
    });
    it('rejects legacy timetable link errors and refuses requests without a saved school session', 0, async () => {
      let calls = 0;
      let status = 200;
      let body = '';
      const transport = async (): Promise<TextResponse> => {
        calls++; return { responseCode: status, result: body, header: {} };
      };
      let missing = false;
      try { await new TimetableRepository('https://fixture.invalid', false, async () => null, transport).getScheduleLink(); }
      catch (_) { missing = true; }
      expect(missing).assertTrue(); expect(calls).assertEqual(0);
      const repo = new TimetableRepository('https://fixture.invalid', false, async () => 'fixture', transport);
      for (const code of [200, 503]) {
        status = code;
        for (const invalid of ['', '{}', '{"url":"file:///etc/passwd"}']) {
          body = invalid; let rejected = false;
          try { await repo.getScheduleLink(); } catch (_) { rejected = true; }
          expect(rejected).assertTrue();
        }
      }
      status = 200; body = '{"url":"https://fixture.invalid/calendar.ics","note":"fixture"}';
      expect((await repo.getScheduleLink()).note).assertEqual('fixture');
    });
    it('rolls back partial writes at every boundary and continues after a restoration error', 0, async () => {
      for (const boundary of [0, 1, 2]) {
        const values = [0, 0, 0];
        let errors = 0;
        const steps: SessionWrite[] = values.map((_, i): SessionWrite => ({
          apply: async () => { values[i] = 1; if (i === boundary) throw new Error('write failed'); },
          restore: async () => { values[i] = 0; if (i === boundary) throw new Error('restore failed'); },
        }));
        let message = '';
        try { await commitSessionWrites(steps, () => { errors++; }); } catch (error) { message = (error as Error).message; }
        expect(message).assertEqual('write failed');
        expect(errors).assertEqual(1);
        expect(values.join(',')).assertEqual('0,0,0');
      }
    });
    it('recovers after either flush fails and preserves scoped sessions and user data', 0, async () => {
      for (const failAt of [1, 2]) {
        const prefs = new UpgradeFixture();
        prefs.failAt = failAt;
        let failed = false;
        try { await migrateLegacyLexueJar(prefs); } catch (_) { failed = true; }
        expect(failed).assertTrue();
        prefs.pending = new Set(prefs.disk);
        await migrateLegacyLexueJar(prefs);
        expect(prefs.disk.has('lexue_cookie_jar')).assertFalse();
        for (const key of ['lexue_cookie_jar_inner', 'school_cookie_jar_webvpn', 'bit101_fake_cookie',
          'current_username', 'ddl_items_json', 'lexue_cookie_scope_migration_v1']) expect(prefs.disk.has(key)).assertTrue();
        const count = prefs.flushes;
        await migrateLegacyLexueJar(prefs);
        expect(prefs.flushes).assertEqual(count);
      }
    });
    it('adds the installed version on the exact API origin and strips metadata elsewhere', 0, async () => {
      const input: Record<string, string> = { 'x-bit101-version': 'old', 'X-BIT101-PLATFORM': 'android', 'Accept': 'application/json' };
      const api = await communityClientHeaders('https://bit101.flwfdd.xyz/version', input, async () => '1.8.3');
      expect(api['X-BIT101-Version']).assertEqual('1.8.3');
      expect(api['X-BIT101-Platform']).assertEqual('harmonyos');
      for (const url of ['https://lexue.bit.edu.cn/', 'https://bit101.flwfdd.xyz.example/', 'http://bit101.flwfdd.xyz/']) {
        const headers = await communityClientHeaders(url, input, async () => { throw new Error('unneeded metadata lookup'); });
        expect(Object.keys(headers).join(',')).assertEqual('Accept');
      }
    });
  });
}
