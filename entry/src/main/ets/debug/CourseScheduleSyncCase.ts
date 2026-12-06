import { TokenStore } from '../services/storage/tokenStore';
import { ScheduleLocalStore } from '../services/schoolSchedule/ScheduleLocalStore';
import { createScheduleSync } from '../services/schoolSchedule/ScheduleSyncPlatform';
import { DebugCase } from './DebugCase';
import { loadDebugCredentials } from './DebugCredentials';

/** Run sync on a signed-in test device, then run readback in a fresh process. */
export class CourseScheduleSyncCase extends DebugCase {
  readonly name: string;

  constructor(private readonly readbackOnly: boolean = false) {
    super();
    this.name = readbackOnly ? 'Read committed course schedule' : 'Sync course schedule';
  }

  async run(): Promise<void> {
    const { TEST_USERNAME } = loadDebugCredentials();
    const account = new TokenStore();
    const owner = await account.getUsername();
    this.assertTrue(!!owner && owner === TEST_USERNAME, 'Sign in to the configured school account first');
    const filesDir = AppStorage.get<string>('filesDir');
    if (!filesDir) throw new Error('Missing app files directory');
    const store = new ScheduleLocalStore({ filesDir });
    if (!this.readbackOnly) {
      const result = await createScheduleSync(filesDir).refresh('all');
      this.assertTrue(!result.examWarning && !result.widgetWarning, 'Schedule sync completed with warnings');
      const saved = store.loadOwnedSnapshot(owner);
      this.assertTrue(saved.info?.term === result.term && saved.info?.firstDayISO === result.firstDay &&
        saved.courses.length === result.courseCount && saved.exams.length === result.examCount,
        'Committed snapshot differs from the sync result');
    }
    const snapshot = store.loadOwnedSnapshot(owner);
    this.assertTrue(!store.usedRecoveryBackup() && !!snapshot.generation && snapshot.owner === owner &&
      !!snapshot.info && snapshot.coursesTerm === snapshot.info.term, 'Expected the current committed school snapshot');
    this.logInfo('snapshot', snapshot.generation, 'term', snapshot.coursesTerm, 'first day', snapshot.info?.firstDayISO,
      'courses', snapshot.courses.length, 'exams', snapshot.exams.length);
    const guest = store.loadOwnedSnapshot(null);
    this.assertTrue(!guest.info && !guest.courses.length && !guest.exams.length, 'Guest can see school data');
  }
}
