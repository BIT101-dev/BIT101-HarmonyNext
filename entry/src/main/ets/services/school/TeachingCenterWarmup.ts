import RcpSession from '../../core/network/rcpSession';
import { TeachingCenterError, validateTeachingCenter } from './TeachingCenterResponse';

/** Validate resource responses without requiring HTML/config/i18n to be business JSON. */
export async function prepareTeachingCenter(client: RcpSession, baseUrl: string, app: string = 'wdkbby',
  assertActive: () => void = () => {}, prepared: Set<string> = new Set()): Promise<void> {
  let repaired = false;
  const index = async (name: string): Promise<void> => {
    const path = '/jwapp/sys/' + name + '/*default/index.do';
    assertActive();
    const response = await client.get(path, {
      headers: { Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8', Referer: baseUrl + '/' },
    });
    assertActive();
    try { validateTeachingCenter(response); }
    catch (error) {
      if (!(error instanceof TeachingCenterError) || error.kind !== 'referer' || repaired) throw error;
      // One independent browser-style entry, with no inherited Referer. Never authenticate here.
      repaired = true;
      const retry = await client.get(path, { headers: { Accept: 'text/html,application/xhtml+xml' } });
      assertActive(); validateTeachingCenter(retry);
    }
  };
  if (!prepared.has('wdkbby')) {
    await index('wdkbby');
    assertActive();
    const config = await client.get('/jwapp/sys/funauthapp/api/getAppConfig/wdkbby-5959167891382285.do');
    assertActive(); validateTeachingCenter(config);
    const i18n = await client.get('/jwapp/i18n.do', { query: { appName: 'wdkbby', EMAP_LANG: 'zh' } });
    assertActive(); validateTeachingCenter(i18n);
    prepared.add('wdkbby');
  }
  if (!prepared.has(app)) { await index(app); assertActive(); prepared.add(app); }
}
