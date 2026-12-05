import preferences from '@ohos.data.preferences';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { common } from '@kit.AbilityKit';
import { Logger } from '../../utils/Logger';
import { TokenStore } from './tokenStore';
import { DdlDataBackend, DdlDataRepository, DdlLegacyData } from '../deadline/DdlDataRepository';

let abilityContext: common.Context | null = null;
export function initDdlDataPlatform(ctx: common.Context): void { abilityContext = ctx; }

export class DdlFileBackend implements DdlDataBackend {
  private path: string;
  constructor(private ctx: common.Context, filesDir: string = ctx.filesDir) {
    const root = filesDir + '/bit101';
    if (!fs.accessSync(root)) fs.mkdirSync(root);
    const directory = root + '/deadline';
    if (!fs.accessSync(directory)) fs.mkdirSync(directory);
    this.path = directory + '/snapshot-v1.json';
  }
  read(): string | null { return fs.accessSync(this.path) ? fs.readTextSync(this.path) : null; }
  replace(text: string): void {
    const bytes = new util.TextEncoder().encodeInto(text);
    const temporary = this.path + '.tmp';
    const file = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
    try {
      if (fs.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) throw new Error('DDL 写入不完整');
      fs.fsyncSync(file.fd);
    } finally { fs.closeSync(file); }
    fs.renameSync(temporary, this.path);
  }
  async legacy(): Promise<DdlLegacyData> {
    const ddl = await preferences.getPreferences(this.ctx, 'ddl_store');
    const calendar = await preferences.getPreferences(this.ctx, 'bit101_prefs');
    const items = await ddl.get('ddl_items_json', '[]') as string;
    const raw = await calendar.get('lexue_calendar_ics_raw', '') as string;
    const events = await calendar.get('lexue_calendar_events_json', '[]') as string;
    const urls = await calendar.get('lexue_calendar_subscribe_url_cache', '') as string;
    return { items, hadCalendar: !!raw || events !== '[]' || !!urls, urls };
  }
  async clearLegacy(): Promise<void> {
    const logger = new Logger('DdlDataPlatform');
    try {
      const ddl = await preferences.getPreferences(this.ctx, 'ddl_store');
      await ddl.delete('ddl_items_json'); await ddl.flush();
    } catch (error) { logger.warn('Legacy DDL cleanup deferred', error); }
    try {
      const calendar = await preferences.getPreferences(this.ctx, 'bit101_prefs');
      for (const key of ['lexue_calendar_ics_raw', 'lexue_calendar_events_json',
        'lexue_calendar_last_sync_ts', 'lexue_calendar_subscribe_url_cache']) await calendar.delete(key);
      await calendar.flush();
    } catch (error) { logger.warn('Legacy calendar cleanup deferred', error); }
  }
}
export function createDdlDataRepository(): DdlDataRepository {
  if (!abilityContext) throw new Error('DDL 存储尚未初始化');
  return new DdlDataRepository({ backend: new DdlFileBackend(abilityContext),
    username: async () => new TokenStore().getUsername() });
}
