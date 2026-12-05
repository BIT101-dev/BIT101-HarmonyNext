import * as CryptoJSPkg from '../../vendor/crypto-js-4.2.0.js';

export type CommunityRenewalPath = 'reuse' | 'password' | 'identity' | 'wait' | 'interactive';
export interface CommunityRetryState {
  passwordAttempts: number;
  identityAttempts: number;
  passwordRetryAt: number;
  identityRetryAt: number;
  renewalPending: boolean;
  needsLogin: boolean;
}

export function emptyCommunityRetryState(): CommunityRetryState {
  return { passwordAttempts: 0, identityAttempts: 0, passwordRetryAt: 0,
    identityRetryAt: 0, renewalPending: false, needsLogin: false };
}

/** JWT claims only schedule renewal; server responses remain authoritative. */
export function communityTokenExpiry(token: string): number | null {
  try {
    const parts = token.split('.');
    if (parts.length !== 3 || !parts[1]) return null;
    let base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    while (base64.length % 4 !== 0) base64 += '=';
    const crypto = (CryptoJSPkg as any).CryptoJS ?? (CryptoJSPkg as any).default ?? CryptoJSPkg;
    const payload = JSON.parse(crypto.enc.Base64.parse(base64).toString(crypto.enc.Utf8)) as Record<string, Object>;
    const exp = payload['exp'];
    if (typeof exp !== 'number' || !Number.isFinite(exp) || exp <= 0 || exp > Number.MAX_SAFE_INTEGER / 1000) return null;
    return exp * 1000;
  } catch (_) { return null; }
}

export function chooseCommunityRenewal(token: string, hasSchoolPassword: boolean,
  state: CommunityRetryState, now: number, rejected: boolean = false): CommunityRenewalPath {
  const expiry = communityTokenExpiry(token);
  const expiresSoon = expiry !== null && expiry <= now + 60000;
  if (token && !expiresSoon && !rejected) return 'reuse';
  if (state.needsLogin) return 'interactive';
  if (hasSchoolPassword && (expiresSoon || state.renewalPending)) {
    return now < state.identityRetryAt ? 'wait' : 'identity';
  }
  return now < state.passwordRetryAt ? 'wait' : 'password';
}

export function communityRetryAt(now: number, attempt: number, identity: boolean,
  retryAfter: string = ''): number {
  const day = 24 * 60 * 60 * 1000;
  const delay = identity ? day * Math.pow(2, Math.min(4, Math.max(1, attempt)) - 1)
    : attempt <= 1 ? 30 * 60 * 1000 : attempt === 2 ? 2 * 60 * 60 * 1000 : day;
  const seconds = retryAfter.trim() ? Number(retryAfter) : NaN;
  const requested = Number.isFinite(seconds) && seconds >= 0
    ? now + seconds * 1000 : Date.parse(retryAfter);
  return Math.max(now + delay, Number.isFinite(requested) && Number.isSafeInteger(requested) ? requested : 0);
}

export function reserveCommunityRenewal(state: CommunityRetryState, identity: boolean, now: number): CommunityRetryState {
  const next: CommunityRetryState = { ...state };
  if (identity) {
    next.renewalPending = true;
    next.identityAttempts = Math.min(4, state.identityAttempts + 1);
    next.identityRetryAt = communityRetryAt(now, next.identityAttempts, true);
  } else {
    next.passwordAttempts = Math.min(3, state.passwordAttempts + 1);
    next.passwordRetryAt = communityRetryAt(now, next.passwordAttempts, false);
  }
  return next;
}

export function parseCommunityRetryState(raw: string): CommunityRetryState {
  try {
    const value = JSON.parse(raw) as CommunityRetryState;
    const counts = [value.passwordAttempts, value.identityAttempts];
    const dates = [value.passwordRetryAt, value.identityRetryAt];
    if (!counts.every(item => Number.isInteger(item) && item >= 0 && item <= 4) ||
      !dates.every(item => Number.isSafeInteger(item) && item >= 0) ||
      typeof value.renewalPending !== 'boolean' || typeof value.needsLogin !== 'boolean') return emptyCommunityRetryState();
    return value;
  } catch (_) { return emptyCommunityRetryState(); }
}
