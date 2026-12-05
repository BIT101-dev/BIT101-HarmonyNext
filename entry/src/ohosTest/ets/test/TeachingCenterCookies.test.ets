import { describe, it, expect } from '@ohos/hypium';
import SimpleCookieJar from '../../../main/ets/core/network/cookieJar';
import RcpSession, { RcpRequestOptions, RcpResponseData } from '../../../main/ets/core/network/rcpSession';
import { TeachingCenterPool } from '../../../main/ets/services/school/TeachingCenterPool';
import { AuthenticationSession } from '../../../main/ets/services/auth/AuthenticationSession';

const BASE = 'https://jxzxehallapp.bit.edu.cn';
class CookieClient extends RcpSession {
  headers: string[] = [];
  private jar: SimpleCookieJar;
  constructor(jar: SimpleCookieJar) { super({ cookieJar: jar }); this.jar = jar; }
  async get(url: string, options?: RcpRequestOptions): Promise<RcpResponseData> {
    this.headers.push(this.jar.getCookieHeader(BASE + url) ?? '');
    this.jar.updateFromSetCookie(BASE + url, 'BUSINESS=validated; Path=/; Secure; HttpOnly');
    return { statusCode: 200, headers: {}, bodyText: '<html>resource</html>' };
  }
}
export default function teachingCenterCookiesDeviceTest() {
  describe('Teaching center actual URL and Cookie jar sharing', () => {
    it('sends validated cookies for another repository while preserving domain and path restrictions', 0, async () => {
      const pool = new TeachingCenterPool(new AuthenticationSession());
      const first = new SimpleCookieJar(); const second = new SimpleCookieJar();
      const firstClient = new CookieClient(first); const secondClient = new CookieClient(second);
      const restore = (jar: SimpleCookieJar): void => {
        jar.updateFromSetCookie(BASE, 'SOURCE=fixture; Path=/; Secure; HttpOnly');
      };
      await pool.run(first, 'inner:' + BASE, async () => 'fixture', async () => { restore(first); },
        { app: 'wdkbby', baseUrl: BASE, client: firstClient }, async () => {
          first.updateFromSetCookie(BASE, 'ROOT=ok; Path=/; Secure');
          first.updateFromSetCookie(BASE + '/jwapp/private/', 'PRIVATE=ok; Path=/jwapp/private/; Secure');
          first.updateFromSetCookie('https://lexue.bit.edu.cn/', 'LEXUE=other; Path=/; Secure');
          return '';
        });
      await pool.run(second, 'inner:' + BASE, async () => 'fixture', async () => { restore(second); },
        { app: 'wdksapMobile', baseUrl: BASE, client: secondClient }, async () => {
          const header = second.getCookieHeader(BASE + '/jwapp/sys/wdksapMobile/api');
          expect(header).assertContain('BUSINESS=validated');
          expect(header).assertContain('ROOT=ok');
          expect((header ?? '').includes('PRIVATE=')).assertFalse();
          expect((header ?? '').includes('LEXUE=')).assertFalse();
          expect(second.getCookieHeader(BASE + '/jwapp/private/data')).assertContain('PRIVATE=ok');
          return '';
        });
      expect(firstClient.headers.length).assertEqual(3); expect(secondClient.headers.length).assertEqual(1);
      expect(secondClient.headers[0]).assertContain('BUSINESS=validated');
    });
  });
}
