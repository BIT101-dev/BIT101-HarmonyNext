import ohosUrl from '@ohos.url';
import { authenticationSession } from '../../services/auth/AuthenticationSession';
import { TokenStore } from '../../services/storage/tokenStore';

export type WebCredentialState = 'unavailable';
export type WebThemeMode = 'light' | 'dark';

export interface WebSessionState {
  fakeCookie: string;
  username: string;
  credentialState: WebCredentialState;
}

export interface WebSessionStore {
  getFakeCookie(): Promise<string | null>;
  getCommunityUsername(): Promise<string | null>;
}

interface ParsedWebUrl {
  protocol: string;
  hostname: string;
  origin: string;
}

interface WebInjectionPayload {
  theme_mode: WebThemeMode;
  fake_cookie: string;
  sid: string;
  origin: string;
  pageLoaded: boolean;
  revision: number;
}

const TRUSTED_HOSTS: string[] = [
  'bit101.cn',
  'bit.edu.cn',
  'flwfdd.xyz',
];

function parseWebUrl(value: string): ParsedWebUrl | null {
  const input: string = value.trim();
  try {
    const parsed: ohosUrl.URL = new ohosUrl.URL(input);
    const platformResult: ParsedWebUrl = {
      protocol: parsed.protocol.toLowerCase(),
      hostname: parsed.hostname.toLowerCase(),
      origin: parsed.origin.toLowerCase(),
    };
    if (platformResult.protocol.length > 0 && platformResult.hostname.length > 0) {
      return platformResult;
    }
  } catch (error) {
  }

  // The host-side Hypium runtime does not implement @ohos.url. Keep a strict
  // http(s)-only fallback so policy tests exercise the same hostname rules.
  const matched: RegExpMatchArray | null = input.match(/^(https?):\/\/([^/?#]+)(?:[/?#]|$)/i);
  if (!matched) {
    return null;
  }
  let authority: string = matched[2].toLowerCase();
  const userInfoEnd: number = authority.lastIndexOf('@');
  if (userInfoEnd >= 0) {
    authority = authority.slice(userInfoEnd + 1);
  }
  if (authority.length === 0 || authority.includes('\\') || /\s/.test(authority)) {
    return null;
  }
  const colonIndex: number = authority.lastIndexOf(':');
  const hostname: string = colonIndex >= 0 ? authority.slice(0, colonIndex) : authority;
  const port: string = colonIndex >= 0 ? authority.slice(colonIndex + 1) : '';
  if (!/^[a-z0-9.-]+$/.test(hostname) || (port.length > 0 && !/^\d+$/.test(port))) {
    return null;
  }
  const protocol: string = matched[1].toLowerCase() + ':';
  const origin: string = protocol + '//' + hostname + (port.length > 0 ? ':' + port : '');
  return {
    protocol,
    hostname,
    origin,
  };
}

function hostMatches(hostname: string, expectedHost: string): boolean {
  return hostname === expectedHost || hostname.endsWith('.' + expectedHost);
}

export function isTrustedWebUrl(value: string): boolean {
  const parsed: ParsedWebUrl | null = parseWebUrl(value);
  if (!parsed || (parsed.protocol !== 'https:' && parsed.protocol !== 'http:')) {
    return false;
  }
  return TRUSTED_HOSTS.some((host: string): boolean => hostMatches(parsed.hostname, host));
}

export function isAllowedInWebView(
  targetUrl: string,
  initialUrl: string,
  allowInitialOrigin: boolean,
): boolean {
  if (targetUrl === 'about:blank') {
    return true;
  }
  if (isTrustedWebUrl(targetUrl)) {
    return true;
  }
  if (!allowInitialOrigin) {
    return false;
  }
  const target: ParsedWebUrl | null = parseWebUrl(targetUrl);
  const initial: ParsedWebUrl | null = parseWebUrl(initialUrl);
  if (!target || !initial) {
    return false;
  }
  return target.origin.length > 0 && target.origin === initial.origin;
}

export function shouldInjectBit101Session(value: string): boolean {
  const parsed: ParsedWebUrl | null = parseWebUrl(value);
  return !!parsed &&
    parsed.protocol === 'https:' &&
    hostMatches(parsed.hostname, 'bit101.cn');
}

export type WebSessionSyncAction = 'none' | 'refresh' | 'reload';

export function buildWebSessionInjectionScript(
  state: WebSessionState, themeMode: WebThemeMode,
  pageUrl: string = 'https://bit101.cn/', pageLoaded: boolean = true, revision: number = 0,
): string {
  if (!shouldInjectBit101Session(pageUrl)) return '(function () { return "none"; })();';
  const payload: WebInjectionPayload = {
    theme_mode: themeMode, fake_cookie: state.fakeCookie, sid: state.username,
    origin: parseWebUrl(pageUrl)!.origin, pageLoaded, revision,
  };
  const payloadJson: string = JSON.stringify(payload)
    .replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
  return '(function () {\n' +
    '  const payload = ' + payloadJson + ';\n' +
    '  if (location.origin !== payload.origin) return "none";\n' +
    '  if ((window.__bit101NativeRevision || 0) > payload.revision) return "none";\n' +
    '  window.__bit101NativeRevision = payload.revision;\n' +
    '  const markerKey = "bit101_native_session";\n' +
    '  let store, previous;\n' +
    '  try { store = JSON.parse(localStorage.getItem("store")); } catch (_) {}\n' +
    '  try { previous = JSON.parse(localStorage.getItem(markerKey)); } catch (_) {}\n' +
    '  if (!store || typeof store !== "object" || Array.isArray(store)) store = {};\n' +
    '  if (!previous || typeof previous.token !== "string" || typeof previous.sid !== "string") previous = null;\n' +
    '  previous = window.__bit101NativeSession || previous;\n' +
    '  if (previous) window.__bit101NativeSession = previous;\n' +
    '  const changed = !previous || previous.token !== payload.fake_cookie || previous.sid !== payload.sid;\n' +
    '  const replace = changed && (payload.fake_cookie || (previous && previous.token));\n' +
    '  const webChanged = !!replace && (store.fake_cookie || "") !== payload.fake_cookie;\n' +
    '  const accountChanged = !previous || previous.sid !== payload.sid || !payload.fake_cookie;\n' +
    '  const renewal = changed && previous && !accountChanged;\n' +
    '  store.theme_mode = payload.theme_mode;\n' +
    '  if (renewal && !payload.pageLoaded) {\n' +
    '    localStorage.setItem("store", JSON.stringify(store));\n' +
    '    return "refresh";\n' +
    '  }\n' +
    '  if (replace) {\n' +
    '    if (payload.fake_cookie) store.fake_cookie = payload.fake_cookie; else delete store.fake_cookie;\n' +
    '  }\n' +
    '  localStorage.setItem("store", JSON.stringify(store));\n' +
    '  window.__bit101NativeSession = { token: payload.fake_cookie, sid: payload.sid };\n' +
    '  localStorage.setItem(markerKey, JSON.stringify(window.__bit101NativeSession));\n' +
    '  const invalidate = previous && (previous.sid !== payload.sid || (previous.token && !payload.fake_cookie));\n' +
    '  return webChanged || invalidate || renewal ? "reload" : "none";\n' +
    '})();';
}

export function parseWebSessionSyncAction(result: string): WebSessionSyncAction {
  if (result === '"reload"' || result === 'reload') return 'reload';
  if (result === '"refresh"' || result === 'refresh') return 'refresh';
  return 'none';
}

export class WebSessionModel {
  private readonly store: WebSessionStore;

  constructor(store?: WebSessionStore) {
    this.store = store ?? new TokenStore();
  }

  async load(): Promise<WebSessionState> {
    return authenticationSession.serialize(async (): Promise<WebSessionState> => {
      const fakeCookie = await this.store.getFakeCookie();
      const username = await this.store.getCommunityUsername();
      return { fakeCookie: fakeCookie ?? '', username: username ?? '', credentialState: 'unavailable' };
    });
  }
}
