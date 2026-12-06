import type { CookieDump } from '../../core/network/cookieJar';
import type { RcpResponseData } from '../../core/network/rcpSession';
import { SchoolPasswordLoginError } from './SchoolSmsProtocol';

/** A successful HTTP response alone does not establish a school identity. */
export function hasVerifiedSchoolIdentity(response: RcpResponseData, cookies: CookieDump,
  now: number = Date.now(), expectedCallback: string = '', callback: string = ''): boolean {
  if (response.statusCode !== 200 && response.statusCode !== 302 && response.statusCode !== 303) return false;
  const body = response.bodyText ?? '';
  if (/normalLoginForm|secondSmsLoginForm|smsLoginForm|login-page-flowkey|captcha_payload/i.test(body)) return false;
  // A service-bound CAS ticket is also proof when no reusable cookie was issued.
  if ((response.statusCode === 302 || response.statusCode === 303) &&
    expectedCallback.startsWith('https://webvpn.bit.edu.cn/') &&
    callback.split('?')[0] === expectedCallback.split('?')[0] &&
    /[?&]ticket=ST-[A-Za-z0-9_-]+(?:&|$)/.test(callback)) return true;
  return hasActiveSchoolCasCookie(cookies, now);
}

export function hasActiveSchoolCasCookie(cookies: CookieDump, now: number = Date.now()): boolean {
  return cookies.some(cookie => {
    const rawDomain = cookie.domain.toLowerCase();
    const domain = rawDomain.startsWith('.') ? rawDomain.slice(1) : rawDomain;
    return (domain === 'sso.bit.edu.cn' || domain === 'bit.edu.cn') &&
      ['TGC', 'CASTGC', 'SOURCEID_TGC'].includes(cookie.name) && cookie.value.length > 0 &&
      (cookie.expires === undefined || cookie.expires > now);
  });
}

export function assertVerifiedSchoolIdentity(response: RcpResponseData, cookies: CookieDump,
  expectedCallback: string = '', callback: string = ''): void {
  if (!hasVerifiedSchoolIdentity(response, cookies, Date.now(), expectedCallback, callback)) {
    throw new SchoolPasswordLoginError('学校认证结果暂时无法确认，请稍后重试');
  }
}
