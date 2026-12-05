import { TokenStore } from '../storage/tokenStore';
import { CourseTermRepository } from '../jw/courseTermRepository';
import { CourseScheduleApiRepository } from '../jw/courseScheduleApiRepository';
import { ExamScheduleRepository } from '../jw/examScheduleRepository';
import { detectSchoolLoginMode } from '../school/SchoolNetworkProbe';
import type { SchoolLoginMode } from '../school/SchoolAuthTypes';
import type { CourseScheduleItem, ExamScheduleItem } from './ScheduleModels';
import { ScheduleLocalStore } from './ScheduleLocalStore';
import { ScheduleSync, ScheduleSyncSource } from './ScheduleSync';
import { publishScheduleWidgets } from './ScheduleWidgetPublisher';
import { readScheduleIdentity } from './ScheduleAccess';

class SchoolScheduleSource implements ScheduleSyncSource {
  private terms: CourseTermRepository;
  private courses: CourseScheduleApiRepository;
  private exams: ExamScheduleRepository;
  constructor(mode: SchoolLoginMode) {
    this.terms = new CourseTermRepository({ mode });
    this.courses = new CourseScheduleApiRepository({ mode });
    this.exams = new ExamScheduleRepository({ mode });
  }
  getCurrentTerm(): Promise<string> { return this.terms.getCurrentTerm(); }
  getFirstDay(term: string): Promise<string> { return this.terms.getFirstDay(term); }
  getCourses(term: string): Promise<CourseScheduleItem[]> { return this.courses.getCourses(term); }
  getExams(term: string): Promise<ExamScheduleItem[]> { return this.exams.getExams(term); }
}

export function createScheduleSync(filesDir: string): ScheduleSync {
  const identity = new TokenStore();
  const store = new ScheduleLocalStore({ filesDir });
  const requestedIdentity = readScheduleIdentity(filesDir);
  return new ScheduleSync({
    username: async () => identity.getUsername(),
    source: async () => {
      const stored = await identity.getSchoolLoginMode();
      const mode: SchoolLoginMode = stored === 'inner' || stored === 'webvpn' ? stored : await detectSchoolLoginMode();
      return new SchoolScheduleSource(mode);
    },
    store,
    withAccess: async operation => store.withAccess(async () => {
      const persisted = readScheduleIdentity(filesDir);
      if (!persisted || persisted.epoch !== requestedIdentity?.epoch ||
        persisted.owner !== await identity.getUsername()) throw new Error('课表账号已改变，请重试');
      return operation();
    }),
    applyTerm: (term, firstDay) => {
      AppStorage.setOrCreate('course_schedule_current_term', term);
      AppStorage.setOrCreate('course_schedule_first_day_iso', firstDay);
    },
    publish: async assertActive => { await publishScheduleWidgets(filesDir, assertActive, undefined, true); },
  });
}
