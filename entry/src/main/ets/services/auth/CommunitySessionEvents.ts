type CommunitySessionListener = () => void;
const listeners: Set<CommunitySessionListener> = new Set();
let revision: number = 0;

export function communitySessionRevision(): number { return revision; }
export function observeCommunitySession(listener: CommunitySessionListener): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

/** Notify after persistence; views schedule reads after the commit queue. */
export function notifyCommunitySessionChanged(): void {
  revision++;
  listeners.forEach(listener => {
    try { listener(); } catch (_) { /* A disposed view cannot roll back authentication. */ }
  });
}
