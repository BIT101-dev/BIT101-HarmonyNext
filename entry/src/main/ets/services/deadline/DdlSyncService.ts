import { createBitSsoSessionAuto, BitSsoLoginMode } from '../lexue/BitSsoAuto';
import LexueCalendarClient from '../lexue/LexueCalendarClient';
import { AuthFlowError } from '../auth/AuthFailure';
import { createDdlDataRepository } from '../storage/DdlDataPlatform';

const INNER_LEXUE_BASE = 'https://lexue.bit.edu.cn';
const WEBVPN_LEXUE_BASE =
  'https://webvpn.bit.edu.cn/https/77726476706e69737468656265737421fcf25989227e6a596a468ca88d1b203b';
interface SsoUsernameSource { username?: string; getUsername?: () => string; }
export function resolveDdlSyncBaseUrl(mode: BitSsoLoginMode): string {
  return mode === 'inner' ? INNER_LEXUE_BASE : WEBVPN_LEXUE_BASE;
}
export function resolveDdlSyncUsername(currentUsername: string, sso: SsoUsernameSource): string {
  const current = currentUsername.trim();
  if (!current || current === 'default') throw new AuthFlowError('interaction_required', '请先连接校园账号');
  const restored = sso.username || (sso.getUsername ? sso.getUsername() : '');
  if (restored && restored !== current) throw new AuthFlowError('interaction_cancelled', '乐学账号与校园账号不一致');
  return current;
}
export async function syncDdlFromLexue(currentUsername: string,
  isActive: () => boolean = () => true, forceRefresh: boolean = false): Promise<number> {
  const repository = createDdlDataRepository();
  return repository.sync(currentUsername, async (assertActive, owner) => {
    const username = resolveDdlSyncUsername(owner, {});
    await assertActive();
    const session = await createBitSsoSessionAuto({ debug: false, webvpnLexueBase: WEBVPN_LEXUE_BASE });
    await assertActive();
    await session.sso.restoreFromStorage();
    await assertActive();
    if (!session.sso.isFullyLoggedIn()) throw new Error('乐学登录态不可用，请重新连接校园账号');
    const baseUrl = resolveDdlSyncBaseUrl(session.mode);
    const client = new LexueCalendarClient(session.sso, { baseUrl, username,
      persistSubscribeUrl: false, assertActive });
    const download = await client.exportCalendar({ what: 'all', time: 'recentupcoming',
      forceRefreshSubscribeUrl: forceRefresh });
    return { icsText: download.icsText, subscribeUrl: download.subscribeUrl, baseUrl };
  }, isActive);
}
export async function refreshDdlSubscribeUrl(currentUsername: string,
  isActive: () => boolean = () => true): Promise<string> {
  await syncDdlFromLexue(currentUsername, isActive, true);
  const repository = createDdlDataRepository();
  const identity = await repository.capture(currentUsername);
  const data = await repository.view();
  await repository.assertIdentity(identity);
  if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消日历同步');
  const base = Object.keys(data.urls).sort((a, b) => data.urls[b].ts - data.urls[a].ts)[0];
  if (!base || data.owner !== identity.owner) throw new Error('未获取到当前账号的订阅链接');
  return data.urls[base].url;
}
