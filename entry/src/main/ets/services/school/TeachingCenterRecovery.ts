import { authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import { TeachingCenterError } from './TeachingCenterResponse';
import type { SchoolLoginMode } from './SchoolAuthTypes';

let sharedRecovery: TeachingCenterRecovery | null = null;
export function registerTeachingCenterRecovery(recovery: TeachingCenterRecovery | null): TeachingCenterRecovery | null {
  const previous = sharedRecovery; sharedRecovery = recovery; return previous;
}
export async function drainTeachingCenterRecovery(): Promise<void> { if (sharedRecovery) await sharedRecovery.drain(); }
export async function runTeachingCenterOperation<T>(mode: SchoolLoginMode,
  operation: (mode: SchoolLoginMode) => Promise<T>, recovery?: TeachingCenterRecovery | null): Promise<T> {
  const active = recovery === undefined ? sharedRecovery : recovery;
  return active ? active.run(mode, operation) : operation(mode);
}

export interface TeachingCenterResult<T> { value: T; mode: SchoolLoginMode; version: number; }
export async function runTeachingCenterWithSession<T>(mode: SchoolLoginMode,
  operation: (mode: SchoolLoginMode) => Promise<T>, recovery?: TeachingCenterRecovery | null): Promise<TeachingCenterResult<T>> {
  const active = recovery === undefined ? sharedRecovery : recovery;
  if (active) return active.runWithSession(mode, operation);
  const revision = authenticationSession.current();
  const version = authenticationSession.domainVersion('school');
  const value = await operation(mode);
  authenticationSession.assertCurrent(revision);
  if (version !== authenticationSession.domainVersion('school')) throw new AuthFlowError('interaction_cancelled', '学校会话已改变');
  return { value, mode, version };
}

export interface SchoolOperationIdentity {
  username: string;
  revision: number;
  version: number;
}
export interface SchoolRecoveryResult { mode: SchoolLoginMode; version: number; }
export interface TeachingCenterRecoveryDeps {
  username(): Promise<string | null>;
  recover(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult>;
}

export class TeachingCenterOperationError extends TeachingCenterError {
  constructor(error: Error) {
    super(error instanceof TeachingCenterError ? error.kind : 'connection',
      error instanceof TeachingCenterError ? error.message : '学校服务连接失败，请稍后重试');
    this.name = 'TeachingCenterOperationError';
  }
}

/** Only documented RCP DNS/connect/timeout failures may change the route. */
export function isTeachingCenterConnectionFailure(error: Error): boolean {
  if (error instanceof AuthFlowError || error instanceof TeachingCenterError) return false;
  const value = error as Error & { code?: number };
  return [1007900006, 1007900007, 1007900028].includes(value.code ?? 0);
}

interface RecoveryFlight {
  key: string;
  promise: Promise<SchoolRecoveryResult>;
}

/** Shared by all teaching-center repositories; one renewal per rejected identity and route. */
export class TeachingCenterRecovery {
  private flight: RecoveryFlight | null = null;
  private lastKey: string = '';
  private lastResult: SchoolRecoveryResult | null = null;
  constructor(private deps: TeachingCenterRecoveryDeps) {}

  async drain(): Promise<void> {
    if (this.flight) { try { await this.flight.promise; } catch (_) {} }
  }

  private async assertOwner(identity: SchoolOperationIdentity): Promise<void> {
    authenticationSession.assertCurrent(identity.revision);
    if (await this.deps.username() !== identity.username) {
      throw new AuthFlowError('interaction_cancelled', '校园账号已改变，请重新操作');
    }
    authenticationSession.assertCurrent(identity.revision);
  }

  private async renew(identity: SchoolOperationIdentity, mode: SchoolLoginMode): Promise<SchoolRecoveryResult> {
    await this.assertOwner(identity);
    const key = JSON.stringify([identity.username, identity.revision, identity.version, mode]);
    if (this.lastKey === key && this.lastResult &&
      authenticationSession.domainVersion('school') === this.lastResult.version) return this.lastResult;
    if (this.flight) {
      if (this.flight.key !== key) throw new AuthFlowError('interaction_cancelled', '另一个学校会话正在恢复，请重试');
      return this.flight.promise;
    }
    if (authenticationSession.domainVersion('school') !== identity.version) {
      throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
    }
    const promise = this.deps.recover(identity, mode);
    const flight: RecoveryFlight = { key, promise };
    this.flight = flight;
    try {
      const result = await promise;
      await this.assertOwner(identity);
      if (result.version !== authenticationSession.domainVersion('school')) {
        throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
      }
      this.lastKey = key; this.lastResult = result;
      return result;
    } finally { if (this.flight === flight) this.flight = null; }
  }

  async run<T>(mode: SchoolLoginMode, operation: (mode: SchoolLoginMode) => Promise<T>): Promise<T> {
    return (await this.runWithSession(mode, operation)).value;
  }

  async runWithSession<T>(mode: SchoolLoginMode, operation: (mode: SchoolLoginMode) => Promise<T>): Promise<TeachingCenterResult<T>> {
    const revision = authenticationSession.current();
    const identity = await authenticationSession.serialize(async (): Promise<SchoolOperationIdentity> => {
      authenticationSession.assertCurrent(revision);
      const username = await this.deps.username();
      authenticationSession.assertCurrent(revision);
      if (!username) throw new AuthFlowError('interaction_required', '请先连接校园账号');
      return { username, revision, version: authenticationSession.domainVersion('school') };
    });
    try {
      const result = await operation(mode);
      await this.assertOwner(identity);
      if (identity.version !== authenticationSession.domainVersion('school')) {
        throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
      }
      return { value: result, mode, version: identity.version };
    }
    catch (error) {
      const failure = error as Error;
      if (failure instanceof AuthFlowError) throw failure;
      const expired = failure instanceof TeachingCenterError && failure.kind === 'session_expired';
      const connection = isTeachingCenterConnectionFailure(failure);
      if (!expired && !connection) {
        if (failure instanceof TeachingCenterError) throw failure;
        throw new TeachingCenterOperationError(failure);
      }
      // Both paths consume the same single retry. A retry failure is never recovered again.
      try {
        const target: SchoolLoginMode = connection ? (mode === 'inner' ? 'webvpn' : 'inner') : mode;
        const result = await this.renew(identity, target);
        await this.assertOwner(identity);
        if (result.version !== authenticationSession.domainVersion('school')) {
          throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
        }
        const retried = await operation(result.mode);
        await this.assertOwner(identity);
        if (result.version !== authenticationSession.domainVersion('school')) {
          throw new AuthFlowError('interaction_cancelled', '学校会话已改变，请重新操作');
        }
        return { value: retried, mode: result.mode, version: result.version };
      } catch (retryError) {
        if (retryError instanceof AuthFlowError) throw retryError;
        throw new TeachingCenterOperationError(retryError as Error);
      }
    }
  }
}
