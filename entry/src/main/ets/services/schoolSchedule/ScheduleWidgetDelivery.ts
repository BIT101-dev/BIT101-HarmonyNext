import { ScheduleWidgetPayload } from './ScheduleWidgetModel';

export interface ScheduleWidgetDeliveryResult { updated: number; failed: string[]; }
export interface ScheduleWidgetDeliveryDeps {
  ids(): Promise<string[]>;
  stamp(): Promise<string>;
  payload(): ScheduleWidgetPayload;
  update(id: string, payload: ScheduleWidgetPayload): Promise<void>;
  schedule(id: string, minutes: number): Promise<void>;
  assertActive(): Promise<void>;
}
export class ScheduleWidgetDeliveryChanged extends Error {
  constructor() { super('课表或账号已改变，请重新刷新卡片'); this.name = 'ScheduleWidgetDeliveryChanged'; }
}
/** A caller holds the shared filesystem lease through each asynchronous FormKit update. */
export async function deliverScheduleWidgets(deps: ScheduleWidgetDeliveryDeps): Promise<ScheduleWidgetDeliveryResult> {
  await deps.assertActive();
  const stamp = await deps.stamp();
  const check = async (): Promise<void> => {
    await deps.assertActive();
    if (await deps.stamp() !== stamp) throw new ScheduleWidgetDeliveryChanged();
    await deps.assertActive();
  };
  const ids = Array.from(new Set(await deps.ids()));
  await check();
  const result: ScheduleWidgetDeliveryResult = { updated: 0, failed: [] };
  if (!ids.length) return result;
  const payload = deps.payload();
  for (const id of ids) {
    await check();
    try { await deps.update(id, payload); result.updated++; }
    catch (_) { result.failed.push(id); }
    await check();
    try { await deps.schedule(id, payload.refreshMinutes); } catch (_) { /* Periodic updates remain available. */ }
  }
  return result;
}
