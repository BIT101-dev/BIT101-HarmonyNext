import { AuthenticationSession, authenticationSession } from '../auth/AuthenticationSession';
import { AuthFlowError } from '../auth/AuthFailure';
import type { CourseScheduleItem, ExamScheduleItem } from './ScheduleModels';
import { ScheduleSnapshot, ScheduleSnapshotCorruptError } from './ScheduleLocalStore';
import { enrichExamNamesWithCourses } from './CourseScheduleRepository';

export interface ScheduleSyncStore {
  loadSnapshot(): ScheduleSnapshot;
  saveSnapshot(snapshot: ScheduleSnapshot): void;
}
export interface ScheduleSyncSource {
  getCurrentTerm(): Promise<string>;
  getFirstDay(term: string): Promise<string>;
  getCourses(term: string): Promise<CourseScheduleItem[]>;
  getExams(term: string): Promise<ExamScheduleItem[]>;
}
export interface ScheduleSyncDeps {
  username(): Promise<string | null>;
  source(): Promise<ScheduleSyncSource>;
  store: ScheduleSyncStore;
  publish(assertActive: () => Promise<void>): Promise<void>;
  applyTerm(term: string, firstDay: string): void;
  session?: AuthenticationSession;
  withAccess?: <T>(operation: () => Promise<T>) => Promise<T>;
}
export interface ScheduleSyncResult {
  term: string;
  firstDay: string;
  courseCount: number;
  examCount: number;
  examWarning: string;
  widgetWarning: string;
}
export type ScheduleSyncKind = 'all' | 'courses' | 'exams' | 'calendar';

/** Shared across page/service instances. Network work never holds the authentication commit lock. */
let scheduleTail: Promise<void> = Promise.resolve();

export function validateScheduleTerm(term: string, firstDay: string): void {
  const match = /^([0-9]{4})-([0-9]{4})-[12]$/.exec(term);
  const date = new Date(firstDay + 'T00:00:00');
  if (!match || Number(match[2]) !== Number(match[1]) + 1 ||
    !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(firstDay) || !Number.isFinite(date.getTime()) ||
    date.getFullYear() !== Number(firstDay.slice(0, 4)) ||
    date.getMonth() + 1 !== Number(firstDay.slice(5, 7)) || date.getDate() !== Number(firstDay.slice(8, 10))) {
    throw new Error('学期或首日无效，已保留原课表');
  }
}

export class ScheduleSync {
  private session: AuthenticationSession;
  constructor(private deps: ScheduleSyncDeps) { this.session = deps.session ?? authenticationSession; }

  async refresh(kind: ScheduleSyncKind = 'all', selectedTerm: string = '',
    progress: (step: string) => void = () => {}, isActive: () => boolean = () => true): Promise<ScheduleSyncResult> {
    const revision = this.session.current();
    // Capture identity before queueing; queued work cannot adopt the next account.
    const ownerPromise = this.deps.username();
    const previous = scheduleTail;
    let release: () => void = () => {};
    scheduleTail = new Promise<void>(resolve => { release = resolve; });
    let step = '检查校园账号';
    try {
      const owner = await ownerPromise;
      await previous;
      const assertActive = async (): Promise<void> => {
        this.session.assertCurrent(revision);
        if (!isActive() || !owner || await this.deps.username() !== owner) {
          throw new AuthFlowError('interaction_cancelled', '校园账号或页面状态已改变，请重新操作');
        }
        this.session.assertCurrent(revision);
        if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消课表同步');
      };
      if (!owner) throw new AuthFlowError('interaction_required', '请先连接校园账号');
      await assertActive();
      const source = await this.deps.source();
      await assertActive();
      const nextStep = (value: string): void => { step = value; progress(value); };
      nextStep('获取当前学期');
      const term = selectedTerm.trim() || await source.getCurrentTerm();
      await assertActive();
      nextStep('获取学期开始日期');
      const firstDay = await source.getFirstDay(term);
      await assertActive();
      validateScheduleTerm(term, firstDay);
      let courses: CourseScheduleItem[] | null = null;
      let exams: ExamScheduleItem[] | null = null;
      let examWarning = '';
      if (kind === 'all' || kind === 'courses') {
        nextStep('获取课程表');
        courses = await source.getCourses(term);
        await assertActive();
      }
      if (kind === 'all' || kind === 'exams') {
        nextStep('获取考试安排');
        try { exams = await source.getExams(term); }
        catch (error) {
          if (error instanceof AuthFlowError || kind === 'exams') throw error;
          examWarning = '考试同步失败，已保留原考试：' + (error instanceof Error ? error.message : '请稍后重试');
        }
        await assertActive();
      }
      nextStep('保存课表');
      const commit = async (): Promise<ScheduleSyncResult> => {
        await assertActive();
        let old: ScheduleSnapshot;
        try { old = this.deps.store.loadSnapshot(); }
        catch (error) {
          if (!(error instanceof ScheduleSnapshotCorruptError) || kind !== 'all' || exams === null) throw error;
          old = { schema: 1, owner: '', info: null, courses: [], exams: [] };
        }
        // Unowned legacy data is not assigned to a newly authenticated account.
        const sameOwner = old.owner === owner;
        const nextCourses = courses ?? (sameOwner ? old.courses : []);
        const nextExams = exams === null ? (sameOwner ? old.exams : []) :
          enrichExamNamesWithCourses(exams, nextCourses, term);
        const snapshot: ScheduleSnapshot = { schema: 1, owner, info: { term, firstDayISO: firstDay },
          coursesTerm: courses !== null ? term : (sameOwner ? old.coursesTerm : undefined),
          courses: nextCourses, exams: nextExams };
        await assertActive();
        // One synchronous replacement is the commit point. No fallible preference write follows it.
        this.session.assertCurrent(revision);
        if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消课表同步');
        this.deps.store.saveSnapshot(snapshot);
        this.deps.applyTerm(term, firstDay);
        await assertActive();
        let widgetWarning = '';
        try { await this.deps.publish(assertActive); }
        catch (error) {
          await assertActive();
          widgetWarning = '课表已保存，桌面卡片更新失败，请重试卡片';
        }
        await assertActive();
        return { term, firstDay, courseCount: nextCourses.length, examCount: nextExams.length, examWarning, widgetWarning };
      };
      const result = await this.session.commit(revision, async () =>
        this.deps.withAccess ? this.deps.withAccess(commit) : commit());
      nextStep([result.examWarning, result.widgetWarning].filter(value => !!value).join('；') || '同步完成');
      return result;
    } catch (error) {
      if (error instanceof AuthFlowError) throw error;
      throw new Error(step + '失败：' + (error instanceof Error ? error.message : '请稍后重试'));
    } finally {
      // Also retain queue order if reading the initial identity itself failed.
      await previous;
      release();
    }
  }
}
