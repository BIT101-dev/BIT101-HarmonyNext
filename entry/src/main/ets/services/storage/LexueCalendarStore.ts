import { LexueCalendarEvent } from '../lexue/LexueCalendarParser';
import { createDdlDataRepository, initDdlDataPlatform } from './DdlDataPlatform';

const URL_CACHE_TTL_MS = 30 * 24 * 3600 * 1000;
interface UrlCacheItem { url: string; ts: number; }
export function hasValidSubscribeUrlCache(raw: string, nowMs: number = Date.now()): boolean {
  try {
    const cache = JSON.parse(raw) as Record<string, UrlCacheItem>;
    return !!cache && Object.keys(cache).some(key => {
      const item = cache[key];
      return !!item?.url && Number.isFinite(item.ts) && nowMs >= item.ts && nowMs - item.ts <= URL_CACHE_TTL_MS;
    });
  } catch (_) { return false; }
}
export class LexueCalendarStore {
  static setAbilityContext(ctx: any): void { initDdlDataPlatform(ctx); }
  async getRawIcs(): Promise<string | null> { return (await createDdlDataRepository().view()).rawIcs; }
  async getEvents(): Promise<LexueCalendarEvent[]> { return (await createDdlDataRepository().view()).events; }
  async getLastSyncTimestamp(): Promise<number | null> { return (await createDdlDataRepository().view()).lastSync; }
  async getCachedSubscribeUrl(userKey: string, baseUrl: string): Promise<string | null> {
    return createDdlDataRepository().cachedUrl(userKey, baseUrl);
  }
  async hasAnyCachedSubscribeUrl(): Promise<boolean> {
    const data = await createDdlDataRepository().view();
    return !!data.owner && hasValidSubscribeUrlCache(JSON.stringify(data.urls));
  }
  async setCachedSubscribeUrl(userKey: string, baseUrl: string, url: string): Promise<void> {
    const repo = createDdlDataRepository();
    await repo.saveUrl(await repo.capture(userKey), baseUrl, url);
  }
  async saveCalendar(icsText: string, subscribeUrl: string, baseUrl: string, owner: string): Promise<void> {
    await createDdlDataRepository().sync(owner, async () => { return { icsText, subscribeUrl, baseUrl }; });
  }
  async clear(): Promise<void> { await createDdlDataRepository().clearImported(); }
}
export function initLexueCalendarStore(ctx: any): void { LexueCalendarStore.setAbilityContext(ctx); }
