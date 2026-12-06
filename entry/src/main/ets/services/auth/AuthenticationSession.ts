import { AuthFlowError } from './AuthFailure';

/** Serializes persistence and rejects authentication work started before logout. */
export class AuthenticationSession {
  private revision: number = 0;
  private tail: Promise<void> = Promise.resolve();
  private communityVersion: number = 0;
  private schoolVersion: number = 0;
  private identityListeners: Set<() => void> = new Set();
  private schoolListeners: Set<() => void> = new Set();
  private loggingOut: boolean = false;

  current(): number { return this.revision; }

  isLoggingOut(): boolean { return this.loggingOut; }

  beginLogout(): void { this.loggingOut = true; this.invalidate(); }

  endLogout(): void { this.loggingOut = false; this.invalidate(); }

  invalidate(): void { this.revision += 1; this.identityChanged(); }

  observeIdentity(listener: () => void): () => void {
    this.identityListeners.add(listener);
    return () => { this.identityListeners.delete(listener); };
  }

  identityChanged(): void {
    this.identityListeners.forEach(listener => {
      try { listener(); } catch (_) { /* A disposed view cannot block logout. */ }
    });
  }

  observeSchoolVersion(listener: () => void): () => void {
    this.schoolListeners.add(listener);
    return () => { this.schoolListeners.delete(listener); };
  }

  domainVersion(domain: 'community' | 'school'): number {
    return domain === 'community' ? this.communityVersion : this.schoolVersion;
  }

  communityGuard(): () => void {
    const revision = this.current();
    const version = this.domainVersion('community');
    return () => {
      this.assertCurrent(revision);
      if (this.loggingOut || version !== this.communityVersion) {
        throw new AuthFlowError('interaction_cancelled', '社区会话已改变，请重试');
      }
    };
  }

  changed(domain: 'community' | 'school'): void {
    if (domain === 'community') this.communityVersion += 1;
    else {
      this.schoolVersion += 1;
      this.schoolListeners.forEach(listener => {
        try { listener(); } catch (_) { /* Views cannot block session persistence. */ }
      });
    }
  }

  assertCurrent(revision: number): void {
    if (revision !== this.revision) {
      throw new AuthFlowError('interaction_cancelled', '登录状态已改变，请重新操作');
    }
  }

  async serialize<T>(operation: () => Promise<T>): Promise<T> {
    const previous = this.tail;
    let release: () => void = () => {};
    this.tail = new Promise<void>(resolve => { release = resolve; });
    await previous;
    try { return await operation(); } finally { release(); }
  }

  async commit<T>(revision: number, operation: () => Promise<T>): Promise<T> {
    return this.serialize(async () => {
      this.assertCurrent(revision);
      return await operation();
    });
  }
}

export const authenticationSession = new AuthenticationSession();
