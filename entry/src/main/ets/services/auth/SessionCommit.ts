export interface SessionWrite {
  apply(): Promise<void>;
  restore(): Promise<void>;
}

/** Call under the authentication commit lock. Include the failing step: a flush can fail after a put. */
export async function commitSessionWrites(steps: SessionWrite[], rollbackFailed: () => void): Promise<void> {
  let attempted = 0;
  try {
    for (const step of steps) {
      attempted++;
      await step.apply();
    }
  } catch (error) {
    while (attempted > 0) {
      try { await steps[--attempted].restore(); }
      catch (_) { rollbackFailed(); }
    }
    throw error;
  }
}
