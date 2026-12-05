import { authenticationSession } from '../../services/auth/AuthenticationSession';

export interface CommunityRequestSession {
  username: string | null;
  cookie: string | null;
}
export interface RejectedCommunityRequest {
  revision: number;
  username: string;
  cookie: string;
}
export interface AuthRetryHook {
  readSession(): Promise<CommunityRequestSession>;
  refreshCookie(request: RejectedCommunityRequest): Promise<string | null>;
  drain(): Promise<void>;
}
let hook: AuthRetryHook | null = null;
export function registerAuthRetryHook(value: AuthRetryHook | null): void { hook = value; }

export function isCommunityRequestUrl(url: string): boolean {
  return /^https:\/\/bit101\.flwfdd\.xyz(?:[/?#]|$)/i.test(url);
}

/** Snapshot before sending; never assign a later account to an older request. */
export async function captureCommunityRequest(url: string, cookie?: string): Promise<RejectedCommunityRequest | null> {
  const activeHook = hook;
  const revision = authenticationSession.current();
  if (!activeHook || !cookie || !isCommunityRequestUrl(url)) return null;
  return authenticationSession.serialize(async () => {
    const session = await activeHook.readSession();
    if (activeHook !== hook || revision !== authenticationSession.current() ||
      !session.username || session.cookie !== cookie) return null;
    return { revision, username: session.username, cookie };
  });
}

export async function refreshRejectedCookie(request: RejectedCommunityRequest | null): Promise<string | null> {
  const activeHook = hook;
  if (!activeHook || !request) return null;
  const currentCookie = async (): Promise<string | null> => authenticationSession.serialize(async () => {
    const session = await activeHook.readSession();
    if (activeHook !== hook || request.revision !== authenticationSession.current() ||
      session.username !== request.username) return null;
    return session.cookie;
  });
  try {
    const before = await currentCookie();
    if (!before) return null;
    // A concurrent request already renewed this account. Do not authenticate again.
    if (before !== request.cookie) return before;
    const renewed = await activeHook.refreshCookie(request);
    const after = await currentCookie();
    return renewed && after === renewed && renewed !== request.cookie ? renewed : null;
  } catch (_) { return null; }
}
export async function drainAuthenticationRefresh(): Promise<void> { if (hook) await hook.drain(); }
