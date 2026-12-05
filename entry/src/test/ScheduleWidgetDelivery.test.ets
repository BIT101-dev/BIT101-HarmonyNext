import { describe, it, expect } from '@ohos/hypium';
import { deliverScheduleWidgets, ScheduleWidgetDeliveryDeps } from '../main/ets/services/schoolSchedule/ScheduleWidgetDelivery';
import { ScheduleWidgetPayload, buildScheduleWidgetPayload } from '../main/ets/services/schoolSchedule/ScheduleWidgetModel';
import { AuthFlowError } from '../main/ets/services/auth/AuthFailure';

class Fixture implements ScheduleWidgetDeliveryDeps {
  cards: string[] = ['first', 'second'];
  version: string = 'owner:one';
  active: boolean = true;
  failedId: string = '';
  updates: string[] = [];
  schedules: string[] = [];
  failScheduling: boolean = false;
  reads: number = 0;
  mutation: () => void = () => {};
  async ids(): Promise<string[]> { return this.cards; }
  async stamp(): Promise<string> { return this.version; }
  payload(): ScheduleWidgetPayload { this.reads++; return buildScheduleWidgetPayload([], null, [], new Date(2026, 11, 5)); }
  async update(id: string, payload: ScheduleWidgetPayload): Promise<void> {
    this.updates.push(id); this.mutation();
    if (this.failedId === id) throw new Error('fixture FormKit failure');
  }
  async schedule(id: string, minutes: number): Promise<void> {
    this.schedules.push(id); if (this.failScheduling) throw new Error('fixture periodic refresh');
  }
  async assertActive(): Promise<void> {
    if (!this.active) throw new AuthFlowError('interaction_cancelled', 'fixture');
  }
}
async function failure(f: Fixture): Promise<string> {
  try { await deliverScheduleWidgets(f); return ''; } catch (error) {
    return error instanceof AuthFlowError ? error.kind : (error instanceof Error ? error.message : 'error');
  }
}
export default function scheduleWidgetDeliveryTest() {
  describe('Committed schedule widget delivery', () => {
    it('reads one payload for all cards and deduplicates registration IDs', 0, async () => {
      const f = new Fixture(); f.cards = ['first', 'second', 'first'];
      expect((await deliverScheduleWidgets(f)).updated).assertEqual(2);
      expect(f.reads).assertEqual(1); expect(f.updates.join(',')).assertEqual('first,second');
    });
    it('continues after an unavailable card and reports the failed ID for explicit retry', 0, async () => {
      const f = new Fixture(); f.failedId = 'first';
      const result = await deliverScheduleWidgets(f);
      expect(result.updated).assertEqual(1); expect(result.failed.join(',')).assertEqual('first');
      expect(f.updates.join(',')).assertEqual('first,second');
      f.failedId = ''; f.updates = []; const retry = await deliverScheduleWidgets(f);
      expect(retry.failed.length).assertEqual(0); expect(retry.updated).assertEqual(2);
    });
    it('does not misreport a periodic refresh rejection as a failed form update', 0, async () => {
      const f = new Fixture(); f.failScheduling = true;
      const result = await deliverScheduleWidgets(f);
      expect(result.updated).assertEqual(2); expect(result.failed.length).assertEqual(0);
    });
    it('checks cancellation before the first card and sends nothing', 0, async () => {
      const f = new Fixture(); f.active = false;
      expect(await failure(f)).assertEqual('interaction_cancelled'); expect(f.updates.length).assertEqual(0);
    });
    it('logout during a sent system update stops every later card without swallowing cancellation', 0, async () => {
      const f = new Fixture(); f.mutation = () => { f.active = false; };
      expect(await failure(f)).assertEqual('interaction_cancelled');
      expect(f.updates.join(',')).assertEqual('first'); expect(f.schedules.length).assertEqual(0);
    });
    it('a changed committed schedule stamp rejects a stale payload before updating later cards', 0, async () => {
      const f = new Fixture(); f.mutation = () => { f.version = 'owner:two'; };
      expect(await failure(f)).assertContain('课表或账号已改变');
      expect(f.updates.join(',')).assertEqual('first');
    });
    it('an account change followed by a system failure still stops instead of sending the old payload onward', 0, async () => {
      const f = new Fixture(); f.failedId = 'first'; f.mutation = () => { f.version = 'other:one'; };
      expect(await failure(f)).assertContain('课表或账号已改变');
      expect(f.updates.join(',')).assertEqual('first');
    });
    it('an empty registration set completes without reporting a form update', 0, async () => {
      const f = new Fixture(); f.cards = [];
      const result = await deliverScheduleWidgets(f);
      expect(result.updated).assertEqual(0); expect(result.failed.length).assertEqual(0);
    });
  });
}
