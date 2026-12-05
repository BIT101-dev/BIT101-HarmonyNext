import { describe, it, expect } from '@ohos/hypium';
import { DdlDataRepository, DdlDataBackend, DdlLegacyData, DdlCalendarDownload, DdlDataSnapshot } from '../main/ets/services/deadline/DdlDataRepository';
import { DdlItem, ManualDdlInput } from '../main/ets/services/deadline/DdlModels';
import { AuthenticationSession } from '../main/ets/services/auth/AuthenticationSession';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';

const BASE = 'https://lexue.bit.edu.cn';
function personal(uid: string = 'manual', done: boolean = true): DdlItem {
  return { uid, source: 'manual', title: uid, courseName: '', startTime: 1000, endTime: 1000,
    description: '', location: '', done, updatedAt: 1 };
}
function input(title: string): ManualDdlInput {
  return { title, courseName: '', time: 1000, description: '', location: '' };
}
function download(uid: string = 'work', title: string = '作业'): DdlCalendarDownload {
  const events = uid ? ['BEGIN:VEVENT', 'UID:' + uid, 'SUMMARY:' + title,
    'DTSTART:20261210T090000', 'END:VEVENT'] : [];
  return { icsText: ['BEGIN:VCALENDAR', 'VERSION:2.0'].concat(events).concat(['END:VCALENDAR']).join('\r\n'),
    subscribeUrl: BASE + '/calendar/export_execute.php?fixture=' + uid, baseUrl: BASE };
}
class Backend implements DdlDataBackend {
  raw: string | null = null;
  temporary: string = '';
  old: DdlLegacyData = { items: JSON.stringify([personal()]), hadCalendar: false };
  writes: number = 0;
  cleanups: number = 0;
  fail: boolean = false;
  readFail: boolean = false;
  cleanupFail: boolean = false;
  read(): string | null { if (this.readFail) throw new Error('fixture read failed'); return this.raw; }
  replace(text: string): void {
    this.temporary = text.slice(0, 20);
    if (this.fail) throw new Error('fixture disk full');
    this.raw = text; this.temporary = ''; this.writes++;
  }
  async legacy(): Promise<DdlLegacyData> { return this.old; }
  async clearLegacy(): Promise<void> { this.cleanups++; if (this.cleanupFail) throw new Error('fixture cleanup'); }
}
class Fixture {
  backend: Backend = new Backend();
  session: AuthenticationSession = new AuthenticationSession();
  owner: string | null = 'owner';
  repo(): DdlDataRepository {
    return new DdlDataRepository({ backend: this.backend, session: this.session, username: async () => this.owner });
  }
  async seed(): Promise<void> { await this.repo().sync('owner', async () => download('old')); }
}
class Gate {
  release: () => void = () => {};
  start: () => void = () => {};
  hold: Promise<void> = new Promise<void>(resolve => { this.release = resolve; });
  ready: Promise<void> = new Promise<void>(resolve => { this.start = resolve; });
  async wait(): Promise<void> { this.start(); await this.hold; }
}
async function failure(operation: () => Promise<void>): Promise<string> {
  try { await operation(); return ''; } catch (error) {
    return error instanceof AuthFlowError ? error.kind : (error instanceof Error ? error.message : 'error');
  }
}

export default function ddlDataTest() {
  describe('Owned atomic Lexue calendar and serial DDL commits', () => {
    it('migrates personal DDL and done state while excluding unowned calendar imports', 0, async () => {
      const f = new Fixture(); const imported = personal('unknown'); imported.source = 'lexue';
      f.backend.old = { items: JSON.stringify([personal(), imported]), hadCalendar: true };
      const data = await f.repo().view();
      expect(data.items.length).assertEqual(1); expect(data.items[0].done).assertTrue();
      expect(data.needsRefresh).assertTrue(); expect(data.rawIcs).assertEqual(null);
      expect(data.events.length).assertEqual(0); expect(f.backend.cleanups).assertEqual(1);
      await f.repo().view(); expect(f.backend.cleanups).assertEqual(1);
    });
    it('retains only explicit current-owner valid URL keys during legacy migration', 0, async () => {
      const f = new Fixture();
      f.backend.old.urls = '{"owner|' + BASE + '":{"url":"owned","ts":' + Date.now() +
        '},"other|' + BASE + '":{"url":"other","ts":' + Date.now() +
        '},"default|' + BASE + '":{"url":"unknown","ts":' + Date.now() + '}}';
      expect(await f.repo().cachedUrl('owner', BASE)).assertEqual('owned');
      expect(await f.repo().cachedUrl('other', BASE)).assertEqual(null);
      expect(await f.repo().cachedUrl('default', BASE)).assertEqual(null);
    });
    it('retries a failed migration without clearing legacy personal data', 0, async () => {
      const f = new Fixture(); f.backend.fail = true;
      expect(await failure(async () => { await f.repo().view(); })).assertContain('disk full');
      expect(f.backend.raw).assertEqual(null); expect(f.backend.cleanups).assertEqual(0);
      f.backend.fail = false;
      expect((await f.repo().view()).items[0].done).assertTrue(); expect(f.backend.cleanups).assertEqual(1);
    });
    it('commits the migration marker before best-effort legacy cleanup', 0, async () => {
      const f = new Fixture(); f.backend.cleanupFail = true;
      expect((await f.repo().view()).items.length).assertEqual(1);
      await f.repo().view(); expect(f.backend.cleanups).assertEqual(1);
    });
    it('never overwrites malformed legacy data or a failed read with an empty snapshot', 0, async () => {
      const f = new Fixture(); f.backend.old.items = '{broken';
      expect((await failure(async () => { await f.repo().view(); })).length > 0).assertTrue();
      expect(f.backend.raw).assertEqual(null);
      f.backend.readFail = true;
      expect(await failure(async () => { await f.repo().view(); })).assertContain('read failed');
      expect(f.backend.writes).assertEqual(0);
    });
    it('atomically commits raw ICS events imported DDL and its URL', 0, async () => {
      const f = new Fixture(); const result = download();
      expect(await f.repo().sync('owner', async () => result)).assertEqual(1);
      const data = await f.repo().view();
      expect(data.rawIcs).assertEqual(result.icsText); expect(data.events[0].uid).assertEqual('work');
      expect(data.items.find(row => row.source === 'lexue')?.owner).assertEqual('owner');
      expect(data.urls[BASE].url).assertEqual(result.subscribeUrl);
      expect(data.lastSync !== null).assertTrue(); expect(data.needsRefresh).assertFalse();
    });
    it('rejects a damaged committed snapshot without overwriting personal data', 0, async () => {
      const f = new Fixture(); await f.seed();
      const original = JSON.parse(f.backend.raw ?? '{}') as DdlDataSnapshot;
      original.items[0].startTime = Number.NaN; f.backend.raw = JSON.stringify(original);
      const damaged = f.backend.raw;
      expect((await failure(async () => { await f.repo().view(); })).length > 0).assertTrue();
      expect((await failure(async () => { await f.repo().addManual(input('new'), 2); })).length > 0).assertTrue();
      expect(f.backend.raw).assertEqual(damaged);
    });
    it('treats remote UIDs as opaque keys for completion and concurrent deletion', 0, async () => {
      const f = new Fixture();
      await f.repo().sync('owner', async () => download('__proto__'));
      await f.repo().change('__proto__', 'done', 2, true, undefined, 'owner');
      await f.repo().sync('owner', async () => download('__proto__'));
      expect((await f.repo().view()).items.find(row => row.source === 'lexue')?.done).assertTrue();
      const gate = new Gate();
      const pending = f.repo().sync('owner', async () => { await gate.wait(); return download('__proto__'); });
      await gate.ready; await f.repo().change('__proto__', 'delete', 3, false, undefined, 'owner');
      gate.release(); await pending;
      expect((await f.repo().view()).items.filter(row => row.source === 'lexue').length).assertEqual(0);
    });
    it('rejects missing and default identities before any download', 0, async () => {
      const f = new Fixture(); let calls = 0;
      for (const owner of [null, '', 'default']) {
        f.owner = owner;
        expect(await failure(async () => {
          await f.repo().sync('', async () => { calls++; return download(); });
        })).assertEqual('interaction_required');
      }
      expect(calls).assertEqual(0); expect(f.backend.raw).assertEqual(null);
    });
    it('keeps the old entire snapshot and URL when atomic replacement fails', 0, async () => {
      const f = new Fixture(); await f.seed(); const before = f.backend.raw; f.backend.fail = true;
      expect(await failure(async () => { await f.repo().sync('owner', async () => download()); })).assertContain('disk full');
      expect(f.backend.raw).assertEqual(before);
      f.backend.fail = false; expect((await f.repo().view()).events[0].uid).assertEqual('old');
      await f.repo().sync('owner', async () => download());
      expect((await f.repo().view()).events[0].uid).assertEqual('work');
    });
    it('keeps data for HTML truncated and unmappable calendar responses', 0, async () => {
      const f = new Fixture(); await f.seed(); const before = f.backend.raw;
      for (const text of ['<html>login</html>', 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT',
        download().icsText.replace('20261210T090000', '20260230T090000'),
        download().icsText.replace('END:VEVENT', 'DTEND:20261209T090000\r\nEND:VEVENT'),
        'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x\r\nEND:VEVENT\r\nEND:VCALENDAR']) {
        const result = download(); result.icsText = text;
        expect((await failure(async () => { await f.repo().sync('owner', async () => result); })).length > 0).assertTrue();
        expect(f.backend.raw).assertEqual(before);
      }
    });
    it('deduplicates event UIDs and accepts a genuinely empty calendar without deleting prior DDL', 0, async () => {
      const f = new Fixture(); const result = download();
      const event = result.icsText.slice(result.icsText.indexOf('BEGIN:VEVENT'), result.icsText.indexOf('END:VCALENDAR'));
      result.icsText = result.icsText.replace('END:VCALENDAR', event + 'END:VCALENDAR');
      expect(await f.repo().sync('owner', async () => result)).assertEqual(1);
      expect((await f.repo().view()).items.filter(row => row.source === 'lexue').length).assertEqual(1);
      expect(await f.repo().sync('owner', async () => download(''))).assertEqual(0);
      expect((await f.repo().view()).items.filter(row => row.source === 'lexue').length).assertEqual(1);
    });
    it('preserves manual edits additions and latest completion changes made during download', 0, async () => {
      const f = new Fixture(); await f.seed(); const gate = new Gate();
      const pending = f.repo().sync('owner', async () => { await gate.wait(); return download('old', '作业新版'); });
      await gate.ready;
      await f.repo().change('old', 'done', 2, true, undefined, 'owner');
      await f.repo().change('manual', 'edit', 3, false, input('edited'));
      await f.repo().addManual(input('added'), 4);
      gate.release(); await pending;
      const data = await f.repo().view();
      expect(data.items.find(row => row.uid === 'old')?.done).assertTrue();
      expect(data.items.find(row => row.uid === 'old')?.title).assertEqual('作业新版');
      expect(data.items.find(row => row.uid === 'manual')?.title).assertEqual('edited');
      expect(data.items.find(row => row.uid === 'manual')?.done).assertTrue();
      expect(data.items.some(row => row.title === 'added')).assertTrue();
    });
    it('does not resurrect DDL deleted while a download is in flight', 0, async () => {
      const f = new Fixture(); await f.seed(); const gate = new Gate();
      const pending = f.repo().sync('owner', async () => { await gate.wait(); return download('old'); });
      await gate.ready; await f.repo().change('old', 'delete', 2, false, undefined, 'owner');
      await f.repo().change('manual', 'delete', 3);
      gate.release(); await pending;
      expect((await f.repo().view()).items.length).assertEqual(0);
      // A later explicit sync may import the server item again, matching the existing product model.
      await f.repo().sync('owner', async () => download('old'));
      expect((await f.repo().view()).items.length).assertEqual(1);
    });
    it('serializes concurrent personal additions from separate repository instances without UID collisions', 0, async () => {
      const f = new Fixture();
      const added = await Promise.all([f.repo().addManual(input('one'), 10), f.repo().addManual(input('two'), 10)]);
      expect(added[0].uid === added[1].uid).assertFalse();
      expect((await f.repo().view()).items.length).assertEqual(3);
    });
    it('does not recreate an item when its queued edit follows a delete', 0, async () => {
      const f = new Fixture(); await f.repo().view();
      const removed = f.repo().change('manual', 'delete', 2);
      const edited = failure(async () => { await f.repo().change('manual', 'edit', 3, false, input('late')); });
      await removed; expect(await edited).assertContain('已被删除');
      expect((await f.repo().view()).items.length).assertEqual(0);
    });
    it('rejects an old subscription result after a newer URL is saved', 0, async () => {
      const f = new Fixture(); await f.seed(); const gate = new Gate();
      const pending = failure(async () => {
        await f.repo().sync('owner', async () => { await gate.wait(); return download(); });
      });
      await gate.ready; const repo = f.repo(); await repo.saveUrl(await repo.capture(), BASE, 'new-url');
      gate.release(); expect(await pending).assertEqual('interaction_cancelled');
      expect(await f.repo().cachedUrl('owner', BASE)).assertEqual('new-url');
      expect((await f.repo().view()).events[0].uid).assertEqual('old');
    });
    it('serializes network syncs without blocking personal edits and releases the queue after failure', 0, async () => {
      const f = new Fixture(); const gate = new Gate(); let secondStarted = false;
      const first = failure(async () => {
        await f.repo().sync('owner', async () => { await gate.wait(); throw new Error('network'); });
      });
      await gate.ready;
      const second = f.repo().sync('owner', async () => { secondStarted = true; return download(); });
      await f.repo().addManual(input('during wait'), 12);
      expect(secondStarted).assertFalse(); gate.release(); expect(await first).assertEqual('network');
      await second; expect(secondStarted).assertTrue();
      expect((await f.repo().view()).items.some(row => row.title === 'during wait')).assertTrue();
    });
    it('rejects a late response after logout and clears all imported data while retaining personal done state', 0, async () => {
      const f = new Fixture(); await f.seed(); const gate = new Gate();
      const pending = failure(async () => {
        await f.repo().sync('owner', async () => { await gate.wait(); return download(); });
      });
      await gate.ready; f.session.beginLogout(); f.owner = null; await f.repo().clearImported(); f.session.endLogout();
      gate.release(); expect(await pending).assertEqual('interaction_cancelled');
      const data = await f.repo().view();
      expect(data.items.length).assertEqual(1); expect(data.items[0].done).assertTrue();
      expect(data.rawIcs).assertEqual(null); expect(data.events.length).assertEqual(0);
      expect(Object.keys(data.urls).length).assertEqual(0); expect(data.lastSync).assertEqual(null);
    });
    it('hides every imported field after cleanup failure when identity is absent or different', 0, async () => {
      const f = new Fixture(); await f.seed(); f.backend.fail = true;
      expect(await failure(async () => { await f.repo().clearImported(); })).assertContain('disk full');
      for (const owner of [null, 'other']) {
        f.owner = owner; const data = await f.repo().view();
        expect(data.items.length).assertEqual(1); expect(data.rawIcs).assertEqual(null);
        expect(data.events.length).assertEqual(0); expect(Object.keys(data.urls).length).assertEqual(0);
      }
      f.backend.fail = false; await f.repo().clearImported();
    });
    it('does not copy completion state across accounts sharing the same remote UID', 0, async () => {
      const f = new Fixture(); await f.seed(); await f.repo().change('old', 'done', 2, true, undefined, 'owner');
      f.owner = 'other'; expect((await f.repo().view()).items.length).assertEqual(1);
      expect(await failure(async () => {
        await f.repo().change('old', 'done', 3, false, undefined, 'owner');
      })).assertEqual('interaction_cancelled');
      await f.repo().sync('other', async () => download('old'));
      const imported = (await f.repo().view()).items.find(row => row.source === 'lexue');
      expect(imported?.done).assertFalse(); expect(imported?.owner).assertEqual('other');
    });
    it('rejects account changes even without an invalidation notification', 0, async () => {
      const f = new Fixture(); await f.seed(); const before = f.backend.raw;
      expect(await failure(async () => {
        await f.repo().sync('owner', async () => { f.owner = 'other'; return download(); });
      })).assertEqual('interaction_cancelled');
      expect(f.backend.raw).assertEqual(before);
    });
    it('rejects cancelled pages without committing staged data and permits a later retry', 0, async () => {
      const f = new Fixture(); await f.seed(); const before = f.backend.raw; let active = true;
      expect(await failure(async () => {
        await f.repo().sync('owner', async () => { active = false; return download(); }, () => active);
      })).assertEqual('interaction_cancelled');
      expect(f.backend.raw).assertEqual(before);
      await f.repo().sync('owner', async () => download());
      expect((await f.repo().view()).events[0].uid).assertEqual('work');
    });
    it('does not transfer a queued old-account sync to a newly authenticated account', 0, async () => {
      const f = new Fixture(); const gate = new Gate(); let queuedCalls = 0;
      const first = failure(async () => {
        await f.repo().sync('owner', async () => { await gate.wait(); return download(); });
      });
      await gate.ready;
      const second = failure(async () => {
        await f.repo().sync('owner', async () => { queuedCalls++; return download(); });
      });
      f.session.invalidate(); f.owner = 'other'; gate.release();
      expect(await first).assertEqual('interaction_cancelled'); expect(await second).assertEqual('interaction_cancelled');
      expect(queuedCalls).assertEqual(0);
    });
    it('ignores future and expired URL cache timestamps and keeps routes separate', 0, async () => {
      const f = new Fixture(); await f.seed();
      const repo = f.repo(); await repo.saveUrl(await repo.capture(), 'webvpn', 'vpn');
      expect(await repo.cachedUrl('owner', 'webvpn')).assertEqual('vpn');
      const data = JSON.parse(f.backend.raw ?? '{}') as DdlDataSnapshot;
      const urls = data.urls;
      urls[BASE] = { url: 'future', ts: Date.now() + 100000 };
      urls['webvpn'] = { url: 'expired', ts: Date.now() - 31 * 86400000 };
      f.backend.raw = JSON.stringify(data);
      expect(await repo.cachedUrl('owner', BASE)).assertEqual(null);
      expect(await repo.cachedUrl('owner', 'webvpn')).assertEqual(null);
    });
  });
}
