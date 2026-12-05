import { DdlItem, ManualDdlInput, listVisibleDdlItems } from '../deadline/DdlModels';
import { createDdlDataRepository, initDdlDataPlatform } from './DdlDataPlatform';

export class DdlStore {
  static setAbilityContext(ctx: any): void { initDdlDataPlatform(ctx); }
  async getItems(): Promise<DdlItem[]> { return (await createDdlDataRepository().view()).items; }
  // Debug restoration only replaces personal data. Imports require a complete calendar commit.
  async saveItems(items: DdlItem[]): Promise<void> { await createDdlDataRepository().replaceManual(items); }
  async getVisibleItems(nowMs: number, retentionDays: number = 0): Promise<DdlItem[]> {
    return listVisibleDdlItems(await this.getItems(), nowMs, retentionDays);
  }
  async addManual(input: ManualDdlInput, updatedAt: number = Date.now()): Promise<DdlItem> {
    return createDdlDataRepository().addManual(input, updatedAt);
  }
  async updateManual(uid: string, input: ManualDdlInput, updatedAt: number = Date.now()): Promise<void> {
    await createDdlDataRepository().change(uid, 'edit', updatedAt, false, input);
  }
  async setDone(uid: string, done: boolean, updatedAt: number = Date.now(), owner?: string): Promise<void> {
    await createDdlDataRepository().change(uid, 'done', updatedAt, done, undefined, owner);
  }
  async delete(uid: string, owner?: string): Promise<void> {
    await createDdlDataRepository().change(uid, 'delete', Date.now(), false, undefined, owner);
  }
  async needsCalendarRefresh(): Promise<boolean> { return (await createDdlDataRepository().view()).needsRefresh; }
  async clear(): Promise<void> { await createDdlDataRepository().replaceManual([]); }
}
export function initDdlStore(ctx: any): void { DdlStore.setAbilityContext(ctx); }
