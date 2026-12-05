import fs from '@ohos.file.fs';
import { Logger } from '../../utils/Logger';
import type {
  CourseScheduleItem,
  CustomScheduleItem,
  ExamScheduleItem,
} from './ScheduleModels';
import { normalizeSchoolTermCode } from './termUtils';
import { acquireScheduleLease, replaceScheduleText, withScheduleLease } from './ScheduleAccess';

export interface ScheduleFilesCtx {
  filesDir: string;
  files?: ScheduleFileAccess;
}

export interface ScheduleFileAccess {
  exists(path: string): boolean;
  mkdir(path: string): void;
  read(path: string): string;
  replace(path: string, text: string): void;
}

class LocalScheduleFiles implements ScheduleFileAccess {
  exists(path: string): boolean { return fs.accessSync(path); }
  mkdir(path: string): void { fs.mkdirSync(path); }
  read(path: string): string { return fs.readTextSync(path); }
  replace(path: string, text: string): void {
    replaceScheduleText(path, text);
  }
}

const ROOT_DIR = 'bit101/school_schedule';
const COURSES_FILE = 'courses.json';
const EXAMS_FILE = 'exams.json';
const CUSTOM_FILE = 'custom_schedules.json';
const SCHEDULE_INFO_FILE = 'schedule_info.json';
const SNAPSHOT_FILE = 'snapshot-v1.json';
const BACKUP_FILE = 'snapshot-v1.backup.json';

export class ScheduleSnapshotCorruptError extends Error {
  constructor() { super('课表快照损坏，请重新同步'); this.name = 'ScheduleSnapshotCorruptError'; }
}

export interface ScheduleSnapshot {
  schema: number;
  owner: string;
  generation?: string;
  coursesTerm?: string;
  info: ScheduleCacheInfo | null;
  courses: CourseScheduleItem[];
  exams: ExamScheduleItem[];
}

export interface ScheduleCacheInfo {
  term: string;
  firstDayISO: string;
}

export function parseScheduleCacheInfo(text: string): ScheduleCacheInfo | null {
  try {
    const record = asRecord(JSON.parse(text) as Object);
    if (!record) return null;
    const term = readString(record, 'term');
    const firstDayISO = readString(record, 'firstDayISO');
    if (!/^[0-9]{4}-[0-9]{4}-[12]$/.test(term) || !isValidDateISO(firstDayISO)) return null;
    return { term, firstDayISO };
  } catch (_) {
    return null;
  }
}

export interface CustomScheduleFormInput {
  title: string;
  subtitle: string;
  description: string;
  dateISO: string;
  beginTime: string;
  endTime: string;
  existingId?: string;
  now: number;
}

function asRecord(value: Object | null): Record<string, Object> | null {
  if (!value || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object>;
}

function readString(record: Record<string, Object>, key: string): string {
  const value = record[key];
  return typeof value === 'string' ? value : '';
}

function readNumber(record: Record<string, Object>, key: string): number {
  const value = record[key];
  return typeof value === 'number' && Number.isFinite(value) ? value : 0;
}

function isValidClock(value: string): boolean {
  return /^([01]\d|2[0-3]):([0-5]\d)$/.test(value);
}

function isValidDateISO(value: string): boolean {
  const date = new Date(value + 'T00:00:00');
  return /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(date.getTime()) &&
    date.getFullYear() === Number(value.slice(0, 4)) && date.getMonth() + 1 === Number(value.slice(5, 7)) &&
    date.getDate() === Number(value.slice(8, 10));
}

function clockMinutes(value: string): number {
  if (!isValidClock(value)) {
    return -1;
  }
  return Number(value.slice(0, 2)) * 60 + Number(value.slice(3, 5));
}

function parseJsonArray(text: string): Object[] {
  try {
    const parsed = JSON.parse(text) as Object;
    return Array.isArray(parsed) ? parsed : [];
  } catch (_) {
    return [];
  }
}

function parseCourse(value: Object): CourseScheduleItem | null {
  const record = asRecord(value);
  if (!record) return null;
  const id = readString(record, 'id');
  const name = readString(record, 'name');
  const weekday = readNumber(record, 'weekday');
  const startSection = readNumber(record, 'startSection');
  const endSection = readNumber(record, 'endSection');
  if (id.length === 0 || name.length === 0 || weekday < 1 || weekday > 7 || startSection < 1 || endSection < startSection) {
    return null;
  }
  return {
    id,
    term: normalizeSchoolTermCode(readString(record, 'term')),
    name,
    teacher: readString(record, 'teacher'),
    classroom: readString(record, 'classroom'),
    description: readString(record, 'description'),
    weeks: readString(record, 'weeks'),
    weekday,
    startSection,
    endSection,
    campus: readString(record, 'campus'),
    number: readString(record, 'number'),
    credit: readNumber(record, 'credit'),
    hour: readNumber(record, 'hour'),
    type: readString(record, 'type'),
    category: readString(record, 'category'),
    department: readString(record, 'department'),
    rawUid: readString(record, 'rawUid'),
  };
}

function parseExam(value: Object): ExamScheduleItem | null {
  const record = asRecord(value);
  if (!record) return null;
  const id = readString(record, 'id');
  const name = readString(record, 'name');
  const dateISO = readString(record, 'dateISO');
  const beginTime = readString(record, 'beginTime');
  const endTime = readString(record, 'endTime');
  if (id.length === 0 || name.length === 0 || !isValidDateISO(dateISO) || !isValidClock(beginTime) || !isValidClock(endTime)) {
    return null;
  }
  return {
    id,
    term: normalizeSchoolTermCode(readString(record, 'term')),
    name,
    courseId: readString(record, 'courseId'),
    teacher: readString(record, 'teacher'),
    classroom: readString(record, 'classroom'),
    dateISO,
    beginTime,
    endTime,
    examMode: readString(record, 'examMode'),
    seatId: readString(record, 'seatId'),
  };
}

function parseCustom(value: Object): CustomScheduleItem | null {
  const record = asRecord(value);
  if (!record) return null;
  const id = readString(record, 'id');
  const title = readString(record, 'title');
  const dateISO = readString(record, 'dateISO');
  const beginTime = readString(record, 'beginTime');
  const endTime = readString(record, 'endTime');
  if (id.length === 0 || title.length === 0 || !isValidDateISO(dateISO) || !isValidClock(beginTime) || !isValidClock(endTime)) {
    return null;
  }
  return {
    id,
    title,
    subtitle: readString(record, 'subtitle'),
    description: readString(record, 'description'),
    dateISO,
    beginTime,
    endTime,
    updatedAt: readNumber(record, 'updatedAt'),
  };
}

export function parseCourseScheduleItemsJson(text: string): CourseScheduleItem[] {
  const out: CourseScheduleItem[] = [];
  for (const value of parseJsonArray(text)) {
    const item = parseCourse(value);
    if (item) out.push(item);
  }
  return out;
}

export function parseExamScheduleItemsJson(text: string): ExamScheduleItem[] {
  const out: ExamScheduleItem[] = [];
  for (const value of parseJsonArray(text)) {
    const item = parseExam(value);
    if (item) out.push(item);
  }
  return out;
}

export function parseCustomScheduleItemsJson(text: string): CustomScheduleItem[] {
  const out: CustomScheduleItem[] = [];
  for (const value of parseJsonArray(text)) {
    const item = parseCustom(value);
    if (item) out.push(item);
  }
  return out;
}

export function upsertCustomSchedule(items: CustomScheduleItem[], item: CustomScheduleItem): CustomScheduleItem[] {
  const out: CustomScheduleItem[] = [];
  let updated = false;
  for (const existing of items) {
    if (existing.id === item.id) {
      out.push(item);
      updated = true;
    } else {
      out.push(existing);
    }
  }
  if (!updated) {
    out.push(item);
  }
  return out;
}

export function deleteCustomSchedule(items: CustomScheduleItem[], id: string): CustomScheduleItem[] {
  return items.filter((item) => item.id !== id);
}

export function createValidatedCustomSchedule(input: CustomScheduleFormInput): CustomScheduleItem | null {
  const title = input.title.trim();
  const subtitle = input.subtitle.trim();
  const description = input.description.trim();
  const dateISO = input.dateISO.trim();
  const beginTime = input.beginTime.trim();
  const endTime = input.endTime.trim();
  const begin = clockMinutes(beginTime);
  const end = clockMinutes(endTime);

  if (title.length === 0 || !isValidDateISO(dateISO) || begin < 0 || end <= begin) {
    return null;
  }

  const existingId = input.existingId ? input.existingId.trim() : '';
  return {
    id: existingId.length > 0 ? existingId : `custom-${input.now}`,
    title,
    subtitle,
    description,
    dateISO,
    beginTime,
    endTime,
    updatedAt: input.now,
  };
}

export class ScheduleLocalStore {
  private logger = new Logger('ScheduleLocalStore');
  private readonly rootDir: string;
  private readonly files: ScheduleFileAccess;
  private readonly filesDir: string;
  private readonly useFileLock: boolean;
  private accessDepth: number = 0;
  private recovered: boolean = false;

  usedRecoveryBackup(): boolean { return this.recovered; }

  constructor(ctx: ScheduleFilesCtx) {
    this.filesDir = ctx.filesDir; this.useFileLock = !ctx.files;
    this.files = ctx.files ?? new LocalScheduleFiles();
    const base = ctx.filesDir.endsWith('/') ? ctx.filesDir.slice(0, ctx.filesDir.length - 1) : ctx.filesDir;
    const bit101Dir = this.join(base, 'bit101');
    this.ensureDir(bit101Dir);
    this.rootDir = this.join(bit101Dir, 'school_schedule');
    this.ensureDir(this.rootDir);
  }

  private join(a: string, b: string): string {
    return a.endsWith('/') ? `${a}${b}` : `${a}/${b}`;
  }

  private exists(path: string): boolean {
    return this.files.exists(path);
  }

  private ensureDir(dir: string): void {
    if (this.exists(dir)) {
      return;
    }
    try {
      this.files.mkdir(dir);
    } catch (error) {
      this.logger.warn('mkdir failed:', dir, error);
      throw error;
    }
  }

  private path(fileName: string): string {
    return this.join(this.rootDir, fileName);
  }

  private readText(path: string): string {
    if (!this.exists(path)) {
      return '[]';
    }
    try {
      return this.files.read(path);
    } catch (error) {
      this.logger.warn('read failed:', path, error);
      throw error;
    }
  }

  private writeJson(path: string, value: Object): void {
    try {
      this.files.replace(path, JSON.stringify(value));
    } catch (error) {
      this.logger.error('write failed:', path, error);
      throw error;
    }
  }

  private parseSnapshot(text: string): ScheduleSnapshot {
    let snapshot: ScheduleSnapshot;
    try { snapshot = JSON.parse(text) as ScheduleSnapshot; } catch (_) { throw new ScheduleSnapshotCorruptError(); }
    if (!snapshot || snapshot.schema !== 1 || typeof snapshot.owner !== 'string' ||
      !Array.isArray(snapshot.courses) || !Array.isArray(snapshot.exams) ||
      (snapshot.info !== null && !parseScheduleCacheInfo(JSON.stringify(snapshot.info))) ||
      (snapshot.coursesTerm !== undefined && !/^[0-9]{4}-[0-9]{4}-[12]$/.test(snapshot.coursesTerm)) ||
      (snapshot.generation !== undefined && typeof snapshot.generation !== 'string') ||
      parseCourseScheduleItemsJson(JSON.stringify(snapshot.courses)).length !== snapshot.courses.length ||
      parseExamScheduleItemsJson(JSON.stringify(snapshot.exams)).length !== snapshot.exams.length) {
      throw new ScheduleSnapshotCorruptError();
    }
    if (snapshot.courses.some(item => !Number.isInteger(item.weekday) || !Number.isInteger(item.startSection) ||
      !Number.isInteger(item.endSection) || !Number.isFinite(item.credit) || !Number.isFinite(item.hour))) {
      throw new ScheduleSnapshotCorruptError();
    }
    return snapshot;
  }

  loadSnapshot(): ScheduleSnapshot {
    this.recovered = false;
    if (this.exists(this.path(SNAPSHOT_FILE))) {
      const text = this.readText(this.path(SNAPSHOT_FILE));
      try { return this.parseSnapshot(text); }
      catch (error) {
        if (!(error instanceof ScheduleSnapshotCorruptError) || !this.exists(this.path(BACKUP_FILE))) throw error;
        // Backup is a whole previously committed snapshot, never an uncommitted temporary file.
        const backup = this.parseSnapshot(this.readText(this.path(BACKUP_FILE)));
        this.recovered = true;
        return backup;
      }
    }
    return { schema: 1, owner: '', info: parseScheduleCacheInfo(this.readText(this.path(SCHEDULE_INFO_FILE))),
      courses: parseCourseScheduleItemsJson(this.readText(this.path(COURSES_FILE))),
      exams: parseExamScheduleItemsJson(this.readText(this.path(EXAMS_FILE))) };
  }

  private access(operation: () => void): void {
    if (!this.useFileLock || this.accessDepth > 0) { operation(); return; }
    const lease = acquireScheduleLease(this.filesDir);
    try { this.accessDepth++; operation(); } finally { this.accessDepth--; lease.close(); }
  }

  async withAccess<T>(operation: () => Promise<T>): Promise<T> {
    const run = async (): Promise<T> => {
      this.accessDepth++;
      try { return await operation(); } finally { this.accessDepth--; }
    };
    return this.useFileLock ? withScheduleLease(this.filesDir, run) : run();
  }

  snapshotStamp(): string {
    return JSON.stringify([this.exists(this.path(SNAPSHOT_FILE)) ? this.readText(this.path(SNAPSHOT_FILE)) : '',
      this.exists(this.path(BACKUP_FILE)) ? this.readText(this.path(BACKUP_FILE)) : '']);
  }

  saveSnapshot(snapshot: ScheduleSnapshot): void {
    this.parseSnapshot(JSON.stringify(snapshot));
    this.access(() => {
      // Read/IO errors propagate. Only a corrupt record can be replaced by a complete newly fetched snapshot.
      if (this.exists(this.path(SNAPSHOT_FILE))) {
        const text = this.readText(this.path(SNAPSHOT_FILE));
        try {
          const previous = this.parseSnapshot(text);
          this.writeJson(this.path(BACKUP_FILE), previous);
        } catch (error) { if (!(error instanceof ScheduleSnapshotCorruptError)) throw error; }
      }
      const next = JSON.parse(JSON.stringify(snapshot)) as ScheduleSnapshot;
      next.generation = String(Date.now()) + '-' + String(Math.random());
      this.writeJson(this.path(SNAPSHOT_FILE), next);
    });
  }

  loadOwnedSnapshot(owner: string | null): ScheduleSnapshot {
    const empty: ScheduleSnapshot = { schema: 1, owner: '', info: null, courses: [], exams: [] };
    if (!owner || !owner.trim()) return empty;
    const snapshot = this.loadSnapshot();
    // Neither a logged-in account nor a legacy filename proves who fetched the rows.
    return snapshot.owner === owner ? snapshot : empty;
  }

  clearSchoolSnapshot(): void {
    // A committed empty snapshot also prevents fallback to the unowned legacy files.
    this.access(() => {
      const empty: ScheduleSnapshot = { schema: 1, owner: '', info: null, courses: [], exams: [] };
      this.writeJson(this.path(BACKUP_FILE), empty);
      this.writeJson(this.path(SNAPSHOT_FILE), empty);
    });
  }

  loadCourses(owner: string | null = null): CourseScheduleItem[] {
    return this.loadOwnedSnapshot(owner).courses;
  }

  saveCourses(items: CourseScheduleItem[]): void {
    const snapshot = this.loadSnapshot();
    snapshot.courses = items;
    snapshot.coursesTerm = items.length > 0 ? items[0].term : snapshot.info?.term;
    this.saveSnapshot(snapshot);
  }

  loadScheduleInfo(owner: string | null = null): ScheduleCacheInfo | null {
    return this.loadOwnedSnapshot(owner).info;
  }

  saveScheduleInfo(info: ScheduleCacheInfo): void {
    const snapshot = this.loadSnapshot();
    snapshot.info = info;
    this.saveSnapshot(snapshot);
  }

  hasCachedCourses(term: string, owner: string | null = null): boolean {
    return this.loadOwnedSnapshot(owner).coursesTerm === term;
  }

  loadExams(owner: string | null = null): ExamScheduleItem[] {
    return this.loadOwnedSnapshot(owner).exams;
  }

  saveExams(items: ExamScheduleItem[]): void {
    const snapshot = this.loadSnapshot();
    snapshot.exams = items;
    this.saveSnapshot(snapshot);
  }

  loadCustomSchedules(): CustomScheduleItem[] {
    return parseCustomScheduleItemsJson(this.readText(this.path(CUSTOM_FILE)));
  }

  saveCustomSchedules(items: CustomScheduleItem[]): void {
    this.writeJson(this.path(CUSTOM_FILE), items);
  }
}
