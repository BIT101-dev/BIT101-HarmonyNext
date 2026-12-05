import { AuthenticationSession, authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { notifyDdlDataChanged } from './DdlDataEvents';
import { Logger } from '../../utils/Logger';
import { parseLexueIcs, LexueCalendarEvent } from '../lexue/LexueCalendarParser';
import { DdlItem, ManualDdlInput, buildDdlItemFromManualInput, createManualDdlUid,
  mergeLexueEventsWithDdlItems, parseDdlItemsJson, sortDdlItemsByTime } from './DdlModels';

export interface DdlUrlEntry { url: string; ts: number; }
export interface DdlDataSnapshot {
  schema: number;
  owner: string;
  items: DdlItem[];
  rawIcs: string | null;
  events: LexueCalendarEvent[];
  lastSync: number | null;
  urls: Record<string, DdlUrlEntry>;
  sequence: number;
  subscriptionVersion: number;
  deleted: Record<string, number>;
  needsRefresh: boolean;
}
export interface DdlLegacyData { items: string; hadCalendar: boolean; urls?: string; }
export interface DdlDataBackend {
  read(): string | null;
  replace(text: string): void;
  legacy(): Promise<DdlLegacyData>;
  clearLegacy(): Promise<void>;
}
export interface DdlIdentity { owner: string | null; revision: number; }
export interface DdlCalendarDownload { icsText: string; subscribeUrl: string; baseUrl: string; }
export interface DdlDataDeps {
  backend: DdlDataBackend;
  username(): Promise<string | null>;
  session?: AuthenticationSession;
}
interface LoadedData { data: DdlDataSnapshot; migrated: boolean; }
interface SyncStamp { sequence: number; subscriptionVersion: number; }
const URL_TTL = 30 * 24 * 3600 * 1000;
// Network syncs share one queue. Manual edits only use the short commit queue below.
let calendarTail: Promise<void> = Promise.resolve();

function emptyData(): DdlDataSnapshot {
  return { schema: 1, owner: '', items: [], rawIcs: null, events: [], lastSync: null,
    urls: {}, sequence: 0, subscriptionVersion: 0, deleted: {}, needsRefresh: false };
}
function cloneData(data: DdlDataSnapshot): DdlDataSnapshot {
  return JSON.parse(JSON.stringify(data)) as DdlDataSnapshot;
}
function resetImported(data: DdlDataSnapshot): void {
  data.owner = ''; data.items = data.items.filter(item => item.source === 'manual');
  data.rawIcs = null; data.events = []; data.lastSync = null; data.urls = {}; data.deleted = {};
  data.subscriptionVersion++;
}
function parseCalendar(text: string): LexueCalendarEvent[] {
  const normalized = text.replace(/^\uFEFF/, '').trim();
  if (!normalized.startsWith('BEGIN:VCALENDAR') || !normalized.endsWith('END:VCALENDAR')) {
    throw new Error('乐学返回的日历不完整，已保留原数据');
  }
  const starts = normalized.match(/^BEGIN:VEVENT\s*$/gm) ?? [];
  const ends = normalized.match(/^END:VEVENT\s*$/gm) ?? [];
  const parsed = parseLexueIcs(normalized);
  if (starts.length !== ends.length || parsed.length !== starts.length) {
    throw new Error('乐学日历包含无效事件，已保留原数据');
  }
  const unique: Map<string, LexueCalendarEvent> = new Map();
  for (const event of parsed) unique.set(event.uid, event);
  return Array.from(unique.values());
}

export class DdlDataRepository {
  private readonly session: AuthenticationSession;
  constructor(private deps: DdlDataDeps) { this.session = deps.session ?? authenticationSession; }

  async capture(expected: string = ''): Promise<DdlIdentity> {
    const revision = this.session.current();
    const owner = await this.deps.username();
    this.session.assertCurrent(revision);
    if (expected.trim() && expected.trim() !== owner) {
      throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
    }
    return { owner, revision };
  }
  async assertIdentity(identity: DdlIdentity): Promise<void> {
    this.session.assertCurrent(identity.revision);
    if (await this.deps.username() !== identity.owner) {
      throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
    }
    this.session.assertCurrent(identity.revision);
  }
  private async load(owner: string | null = null): Promise<LoadedData> {
    const raw = this.deps.backend.read();
    if (raw !== null) {
      const data = JSON.parse(raw) as DdlDataSnapshot;
      if (!data || data.schema !== 1 || typeof data.owner !== 'string' || !Array.isArray(data.items) ||
        !Array.isArray(data.events) || !data.urls || !data.deleted ||
        Array.isArray(data.urls) || Array.isArray(data.deleted) ||
        typeof data.needsRefresh !== 'boolean' ||
        (data.rawIcs !== null && typeof data.rawIcs !== 'string') ||
        (data.lastSync !== null && !Number.isFinite(data.lastSync)) ||
        !Number.isFinite(data.sequence) || data.sequence < 0 ||
        !Number.isFinite(data.subscriptionVersion) || data.subscriptionVersion < 0 ||
        parseDdlItemsJson(JSON.stringify(data.items)).length !== data.items.length) {
        throw new Error('DDL 快照损坏，无法读取');
      }
      return { data, migrated: false };
    }
    const legacy = await this.deps.backend.legacy();
    const original = JSON.parse(legacy.items || '[]') as DdlItem[];
    if (!Array.isArray(original)) throw new Error('旧 DDL 数据损坏，未执行迁移');
    const items = parseDdlItemsJson(JSON.stringify(original));
    if (items.length !== original.length) throw new Error('旧 DDL 数据不完整，未执行迁移');
    const data = emptyData();
    data.items = items.filter(item => item.source === 'manual');
    data.needsRefresh = legacy.hadCalendar || items.some(item => item.source === 'lexue');
    // Only explicitly keyed, valid URLs can retain their known owner. Never adopt default.
    if (owner && owner !== 'default' && legacy.urls) {
      try {
        const urls = JSON.parse(legacy.urls) as Record<string, DdlUrlEntry>;
        for (const key of Object.keys(urls)) {
          const entry = urls[key];
          if (key.startsWith(owner + '|') && entry?.url && Number.isFinite(entry.ts) &&
            Date.now() >= entry.ts && Date.now() - entry.ts <= URL_TTL) {
            data.owner = owner;
            data.urls[key.slice(owner.length + 1)] = entry;
          }
        }
      } catch (_) { /* Unreadable URL caches cannot prove ownership. */ }
    }
    return { data, migrated: true };
  }
  private async cleanupLegacy(): Promise<void> {
    try { await this.deps.backend.clearLegacy(); }
    catch (error) { new Logger('DdlDataRepository').warn('Legacy cleanup deferred after committed snapshot', error); }
  }
  private async transaction<T>(identity: DdlIdentity, write: boolean,
    operation: (data: DdlDataSnapshot) => T, active: () => boolean = () => true): Promise<T> {
    return this.session.commit(identity.revision, async () => {
      await this.assertIdentity(identity);
      const loaded = await this.load(identity.owner);
      const data = cloneData(loaded.data);
      await this.assertIdentity(identity);
      if (!active()) throw new AuthFlowError('interaction_cancelled', '已取消日历操作');
      const result = operation(data);
      await this.assertIdentity(identity);
      if (!active()) throw new AuthFlowError('interaction_cancelled', '已取消日历操作');
      if (write || loaded.migrated) {
        this.deps.backend.replace(JSON.stringify(data));
        notifyDdlDataChanged();
      }
      // A migration marker is already committed; cleanup cannot roll it back.
      if (loaded.migrated) await this.cleanupLegacy();
      return result;
    });
  }
  async view(): Promise<DdlDataSnapshot> {
    const identity = await this.capture();
    return this.transaction(identity, false, data => {
      if (!identity.owner || data.owner !== identity.owner) resetImported(data);
      for (const item of data.items) {
        if (item.source === 'lexue') item.owner = data.owner;
      }
      return data;
    });
  }
  async addManual(input: ManualDdlInput, now: number): Promise<DdlItem> {
    const identity = await this.capture();
    return this.transaction(identity, true, data => {
      data.sequence++;
      const item = buildDdlItemFromManualInput(input, createManualDdlUid(now, data.sequence), now);
      data.items.push(item); data.items = sortDdlItemsByTime(data.items);
      return item;
    });
  }
  async change(uid: string, action: 'done' | 'delete' | 'edit', now: number,
    done: boolean = false, input?: ManualDdlInput, expectedOwner?: string): Promise<void> {
    const identity = await this.capture(expectedOwner);
    await this.transaction(identity, true, data => {
      const source = expectedOwner ? 'lexue' : 'manual';
      if (source === 'lexue' && (!identity.owner || data.owner !== identity.owner)) {
        throw new AuthFlowError('interaction_cancelled', '乐学日程所属账号已改变');
      }
      const index = data.items.findIndex(item => item.uid === uid && item.source === source);
      if (index < 0) throw new Error('日程已被删除，请刷新后重试');
      const item = data.items[index];
      data.sequence++;
      if (action === 'delete') {
        data.items.splice(index, 1);
        if (source === 'lexue') data.deleted['uid:' + uid] = data.sequence;
      } else if (action === 'edit' && input && source === 'manual') {
        const edited = buildDdlItemFromManualInput(input, uid, now);
        if (input.done === undefined) edited.done = item.done;
        data.items[index] = edited;
      } else if (action === 'done') {
        item.done = done; item.updatedAt = now;
      } else throw new Error('无法修改此日程');
      data.items = sortDdlItemsByTime(data.items);
    });
  }
  async replaceManual(items: DdlItem[]): Promise<void> {
    const identity = await this.capture();
    await this.transaction(identity, true, data => {
      data.items = data.items.filter(item => item.source === 'lexue')
        .concat(items.filter(item => item.source === 'manual'));
      data.sequence++;
    });
  }
  async cachedUrl(owner: string, base: string): Promise<string | null> {
    const data = await this.view();
    if (!owner || owner === 'default' || data.owner !== owner) return null;
    const item = data.urls[base];
    return item && Number.isFinite(item.ts) && Date.now() - item.ts >= 0 &&
      Date.now() - item.ts <= URL_TTL ? item.url : null;
  }
  async saveUrl(identity: DdlIdentity, base: string, url: string,
    active: () => boolean = () => true): Promise<void> {
    if (!identity.owner || identity.owner === 'default' || !url) throw new Error('请先连接校园账号');
    await this.transaction(identity, true, data => {
      if (data.owner !== identity.owner) resetImported(data);
      data.owner = identity.owner as string;
      data.urls[base] = { url, ts: Date.now() }; data.subscriptionVersion++;
    }, active);
  }
  async sync(expected: string, source: (assertActive: () => Promise<void>, owner: string) => Promise<DdlCalendarDownload>,
    active: () => boolean = () => true): Promise<number> {
    const identityPromise = this.capture(expected);
    const previous = calendarTail;
    let release: () => void = () => {};
    calendarTail = new Promise<void>(resolve => { release = resolve; });
    try {
      const identity = await identityPromise;
      await previous;
      if (!identity.owner || identity.owner === 'default') throw new AuthFlowError('interaction_required', '请先连接校园账号');
      const check = async (): Promise<void> => {
        await this.assertIdentity(identity);
        if (!active()) throw new AuthFlowError('interaction_cancelled', '已取消日历同步');
      };
      await check();
      const start = await this.transaction(identity, false, (data): SyncStamp => {
        return { sequence: data.sequence, subscriptionVersion: data.subscriptionVersion };
      }, active);
      const download = await source(check, identity.owner);
      await check();
      const events = parseCalendar(download.icsText);
      return await this.transaction(identity, true, data => {
        if (data.subscriptionVersion !== start.subscriptionVersion) {
          throw new AuthFlowError('interaction_cancelled', '订阅链接已更新，请重新同步');
        }
        if (data.owner !== identity.owner) resetImported(data);
        data.owner = identity.owner as string;
        const incoming = events.filter(event => !(data.deleted['uid:' + event.uid] > start.sequence));
        const ids = new Set(incoming.map(event => event.uid));
        const retained = data.items.filter(item => item.source === 'lexue' && !ids.has(item.uid));
        data.items = sortDdlItemsByTime(mergeLexueEventsWithDdlItems(data.items, incoming, Date.now()).concat(retained));
        data.rawIcs = download.icsText; data.events = events; data.lastSync = Date.now();
        data.urls[download.baseUrl] = { url: download.subscribeUrl, ts: Date.now() };
        data.subscriptionVersion++; data.needsRefresh = false;
        return events.length;
      }, active);
    } finally { await previous; release(); }
  }
  /** Caller already holds the authentication lock and has revoked persisted identity. */
  async clearImportedWhileLocked(): Promise<void> {
    const loaded = await this.load();
    resetImported(loaded.data);
    this.deps.backend.replace(JSON.stringify(loaded.data));
    notifyDdlDataChanged();
    await this.cleanupLegacy();
  }
  async clearImported(): Promise<void> {
    await this.session.serialize(async () => { await this.clearImportedWhileLocked(); });
  }
}
