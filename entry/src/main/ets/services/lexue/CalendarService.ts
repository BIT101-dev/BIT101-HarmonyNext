import BitSsoSession from './BitSsoSession';
import LexueCalendarClient from './LexueCalendarClient';
import { createDdlDataRepository } from '../storage/DdlDataPlatform';

interface SyncConfig {
  sso: BitSsoSession;
  username: string;
  webvpnLexueBase: string;
  isWebVpnMode?: boolean;
  isActive?: () => boolean;
}
// Network staging stays outside the short commit lock shared with DDL edits and logout.
export async function syncUserCalendar(config: SyncConfig): Promise<number> {
  return createDdlDataRepository().sync(config.username, async (assertActive, owner) => {
    const client = new LexueCalendarClient(config.sso, { baseUrl: config.webvpnLexueBase,
      username: owner, assertActive, persistSubscribeUrl: false });
    const result = await client.exportCalendar({ what: 'all', time: 'recentupcoming' });
    return { icsText: result.icsText, subscribeUrl: result.subscribeUrl, baseUrl: config.webvpnLexueBase };
  }, config.isActive);
}
