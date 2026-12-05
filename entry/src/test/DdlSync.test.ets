import { describe, it, expect } from '@ohos/hypium';
import {
  resolveDdlSyncBaseUrl,
  resolveDdlSyncUsername,
} from '../main/ets/services/deadline/DdlSyncService';
import { hasValidSubscribeUrlCache } from '../main/ets/services/storage/LexueCalendarStore';

class SsoUsernameFieldStub {
  username: string = 'field-user';
}

class SsoUsernameMethodStub {
  getUsername(): string {
    return 'method-user';
  }
}

class SsoNoUsernameStub {
}

export default function ddlSyncTest() {
  describe('DDL sync service', () => {
    it('uses the persisted current account and accepts a matching restored account', 0, () => {
      expect(resolveDdlSyncUsername('field-user', new SsoUsernameFieldStub())).assertEqual('field-user');
      expect(resolveDdlSyncUsername('current-user', new SsoNoUsernameStub())).assertEqual('current-user');
    });
    it('rejects a restored account that differs from the persisted current account', 0, () => {
      let rejected = false;
      try { resolveDdlSyncUsername('other', new SsoUsernameFieldStub()); } catch (_) { rejected = true; }
      expect(rejected).assertTrue();
    });
    it('never adopts an SSO field or method as an unknown account', 0, () => {
      let rejected = 0;
      try { resolveDdlSyncUsername('', new SsoUsernameFieldStub()); } catch (_) { rejected++; }
      try { resolveDdlSyncUsername('', new SsoUsernameMethodStub()); } catch (_) { rejected++; }
      expect(rejected).assertEqual(2);
    });
    it('rejects absent and default accounts', 0, () => {
      let rejected = 0;
      try { resolveDdlSyncUsername('', new SsoNoUsernameStub()); } catch (_) { rejected++; }
      try { resolveDdlSyncUsername('default', new SsoNoUsernameStub()); } catch (_) { rejected++; }
      expect(rejected).assertEqual(2);
    });

    it('uses direct Lexue base URL for inner mode', 0, () => {
      const baseUrl: string = resolveDdlSyncBaseUrl('inner');

      expect(baseUrl).assertEqual('https://lexue.bit.edu.cn');
    });

    it('uses WebVPN Lexue base URL for webvpn mode', 0, () => {
      const baseUrl: string = resolveDdlSyncBaseUrl('webvpn');

      expect(baseUrl.startsWith('https://webvpn.bit.edu.cn/https/')).assertTrue();
    });

    it('detects whether any Lexue subscribe URL cache is still valid', 0, () => {
      const now: number = 100 * 24 * 60 * 60 * 1000;
      const validTs: number = now - 2 * 24 * 60 * 60 * 1000;
      const expiredTs: number = now - 31 * 24 * 60 * 60 * 1000;
      const validRaw: string = '{"user|https://lexue.bit.edu.cn":{"url":"https://lexue.bit.edu.cn/calendar/export_execute.php?token=abc","ts":' +
        validTs.toString() + '}}';
      const expiredRaw: string = '{"user|https://lexue.bit.edu.cn":{"url":"https://lexue.bit.edu.cn/calendar/export_execute.php?token=abc","ts":' +
        expiredTs.toString() + '}}';

      expect(hasValidSubscribeUrlCache(validRaw, now)).assertTrue();
      expect(hasValidSubscribeUrlCache(expiredRaw, now)).assertFalse();
      expect(hasValidSubscribeUrlCache('{bad json', now)).assertFalse();
      expect(hasValidSubscribeUrlCache('', now)).assertFalse();
    });
  });
}
