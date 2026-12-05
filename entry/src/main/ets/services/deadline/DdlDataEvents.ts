const listeners: Set<() => void> = new Set();
export function observeDdlData(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
export function notifyDdlDataChanged(): void {
  listeners.forEach(listener => {
    try { listener(); } catch (_) { /* Disposed views cannot roll back persistence. */ }
  });
}
