// The original jar predates route and account attribution. The scoped jars are authoritative.
const LEGACY_JAR = 'lexue_cookie_jar';
const MIGRATED = 'lexue_cookie_scope_migration_v1';

export interface MigrationPreferences {
  has(key: string): Promise<boolean>;
  delete(key: string): Promise<void>;
  put(key: string, value: boolean): Promise<void>;
  flush(): Promise<void>;
}

export async function migrateLegacyLexueJar(pref: MigrationPreferences): Promise<void> {
  if (await pref.has(MIGRATED)) return;
  if (await pref.has(LEGACY_JAR)) {
    await pref.delete(LEGACY_JAR);
    await pref.flush();
  }
  // Persist the marker only after deletion is durable. Repeating deletion after a restart is safe.
  await pref.put(MIGRATED, true);
  await pref.flush();
}
