import { TeachingCenterPool } from '../school/TeachingCenterPool';
import { TeachingCenterRecovery, runTeachingCenterOperation } from '../school/TeachingCenterRecovery';
import { TeachingCenterScope, TeachingCenterIdentityReader } from '../school/TeachingCenterScope';
import { teachingCenterJson, requireTeachingCenterRows } from '../school/TeachingCenterResponse';
import { prepareTeachingCenter } from '../school/TeachingCenterWarmup';
import RcpSession from '../../core/network/rcpSession';
import SimpleCookieJar, { CookieDump } from '../../core/network/cookieJar';
import { Logger } from '../../utils/Logger';
import { LexueCookieStore } from '../storage/LexueCookieStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import type { SchoolLoginMode } from '../school/SchoolAuthTypes';
import type { ExamScheduleItem } from '../schoolSchedule/ScheduleModels';
import {
  JXZXEHALLAPP_INNER_BASE,
  JXZXEHALLAPP_WEBVPN_BASE,
} from './freeClassroomRepository';
import { normalizeSchoolTermCode } from '../schoolSchedule/termUtils';

const logger = new Logger('CourseExamRepository');

const USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

export interface ExamApiRow {
  JASMC?: string;
  KSSJMS?: string;
  KSRQ?: string;
  ZWH?: string;
  KSMC?: string;
  XNXQDM_DISPLAY?: string;
  KCM?: string;
  ZJJSXM?: string;
  KCH?: string;
}

interface ExamApiResponse {
  datas?: {
    cxxsksap?: {
      rows?: ExamApiRow[];
    };
  };
}

export interface ExamTimeRange {
  beginTime: string;
  endTime: string;
}

export interface ExamScheduleRepositoryOptions {
  baseUrl?: string;
  mode?: SchoolLoginMode;
  debug?: boolean;
  cookieDump?: CookieDump;
  timeoutMs?: number;
  client?: RcpSession;
  identityReader?: TeachingCenterIdentityReader;
  recovery?: TeachingCenterRecovery | null;
  teachingPool?: TeachingCenterPool;
  cookieLoader?: (mode: SchoolLoginMode) => Promise<CookieDump | null>;
  clientFactory?: (jar: SimpleCookieJar) => RcpSession;
}

export function getExamBaseUrlForMode(mode: SchoolLoginMode): string {
  return mode === 'inner' ? JXZXEHALLAPP_INNER_BASE : JXZXEHALLAPP_WEBVPN_BASE;
}

function normalizeClock(value: string): string {
  const parts = value.trim().split(':');
  if (parts.length < 2) {
    return '';
  }
  const hour = Number(parts[0]);
  const minute = Number(parts[1]);
  if (!Number.isInteger(hour) || !Number.isInteger(minute) || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return '';
  }
  return `${hour < 10 ? '0' : ''}${hour}:${minute < 10 ? '0' : ''}${minute}`;
}

function dateISOFromExamDate(value: string): string {
  const match = /^(\d{4}-\d{2}-\d{2})/.exec(value.trim());
  return match ? match[1] : '';
}

function extractCourseName(value: string): string {
  const text = value.trim();
  if (text.length === 0) {
    return '';
  }
  const leading = /^\[[^\]]+\](.+)$/.exec(text);
  if (leading && leading[1].trim().length > 0) {
    return leading[1].trim();
  }
  const trailing = /^(.+)\[[^\]]+\]$/.exec(text);
  if (trailing && trailing[1].trim().length > 0) {
    return trailing[1].trim();
  }
  return text;
}

function buildExamId(item: ExamScheduleItem): string {
  const keyCourse = item.courseId.length > 0 ? item.courseId : item.name;
  return `${item.term}:${keyCourse}:${item.dateISO}:${item.beginTime}:${item.endTime}`;
}

function toFormUrlEncoded(fields: Record<string, string>): string {
  const keys = Object.keys(fields);
  const parts: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i];
    parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(fields[key]));
  }
  return parts.join('&');
}



export function parseExamTimeRange(value: string): ExamTimeRange {
  const match = /(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})/.exec(value);
  if (!match) {
    return { beginTime: '', endTime: '' };
  }
  return {
    beginTime: normalizeClock(match[1]),
    endTime: normalizeClock(match[2]),
  };
}

export function mapExamApiRows(rows: ExamApiRow[], fallbackTerm: string): ExamScheduleItem[] {
  const out: ExamScheduleItem[] = [];
  const normalizedTerm = normalizeSchoolTermCode(fallbackTerm);
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const dateISO = dateISOFromExamDate(row.KSRQ || '');
    const range = parseExamTimeRange(row.KSSJMS || '');
    const name = extractCourseName(row.KCM || '');
    if (dateISO.length === 0 || range.beginTime.length === 0 || range.endTime.length === 0 || name.length === 0) {
      continue;
    }
    const item: ExamScheduleItem = {
      id: '',
      term: normalizedTerm,
      name,
      courseId: row.KCH || '',
      teacher: row.ZJJSXM || '',
      classroom: row.JASMC || '',
      dateISO,
      beginTime: range.beginTime,
      endTime: range.endTime,
      examMode: row.KSMC || '',
      seatId: row.ZWH || '',
    };
    item.id = buildExamId(item);
    out.push(item);
  }
  return out;
}

export class ExamScheduleRepository {
  private readonly baseUrl: string;
  private readonly mode: SchoolLoginMode;
  private readonly debug: boolean;
  private readonly jar: SimpleCookieJar;
  private readonly client: RcpSession;
  private readonly scope: TeachingCenterScope;
  private readonly options: ExamScheduleRepositoryOptions;

  constructor(options?: ExamScheduleRepositoryOptions) {
    this.options = options ?? {};
    this.scope = new TeachingCenterScope(options?.identityReader, options?.teachingPool);
    this.mode = options?.mode || 'webvpn';
    const defaultBase = getExamBaseUrlForMode(this.mode);
    this.baseUrl = (options?.baseUrl || defaultBase).replace(/\/+$/, '');
    this.debug = !!options?.debug;
    this.jar = new SimpleCookieJar();
    if (options?.cookieDump) {
      this.jar.restoreFromDump(options.cookieDump);
    }
    this.client = options?.clientFactory ? options.clientFactory(this.jar) : options?.client ?? new RcpSession({
      baseUrl: this.baseUrl,
      debug: this.debug,
      timeoutMs: options?.timeoutMs || 15000,
      defaultHeaders: {
        'User-Agent': USER_AGENT,
        'Accept': 'application/json, text/plain, */*',
      },
      cookieJar: this.jar,
    });
  }

  async restoreCookiesFromStorage(): Promise<void> {
    if (this.options.cookieLoader) {
      this.jar.restoreFromDump(await this.options.cookieLoader(this.mode) ?? []);
      return;
    }
    const schoolStore = new SchoolCookieStore(this.mode);
    const lexueStore = new LexueCookieStore('webvpn');
    const dump = await schoolStore.loadCookieDump() ?? (this.mode === 'webvpn' ? await lexueStore.loadCookieDump() : null);
    this.jar.restoreFromDump(dump ?? []);
  }

  getCookieDump(): CookieDump {
    return this.jar.dump();
  }

  private async warmup(assertActive: () => void): Promise<void> {
    await prepareTeachingCenter(this.client, this.baseUrl, 'wdksapMobile', assertActive);
  }

  async getExams(term: string): Promise<ExamScheduleItem[]> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = mode === this.mode ? this : new ExamScheduleRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
      return repo.getExamsOnce(term);
    }, this.options.recovery);
  }

  private async getExamsOnce(term: string): Promise<ExamScheduleItem[]> {
    const trimmed = term.trim();
    if (trimmed.length === 0) throw new Error('term is empty');
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        assertActive();
        const resp = await this.client.post(
          '/jwapp/sys/wdksapMobile/modules/ksap/cxxsksap.do',
          toFormUrlEncoded({
            XNXQDM: trimmed,
            '*order': '-KSRQ',
          }),
          {
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
          },
        );
        assertActive();
        const parsed = teachingCenterJson<ExamApiResponse>(resp);
        const rows = requireTeachingCenterRows(parsed.datas?.cxxsksap?.rows);
        if (this.debug) {
          logger.info('exam count =', rows.length, 'term =', trimmed);
        }
        return mapExamApiRows(rows, trimmed);
      }, { app: 'wdksapMobile', baseUrl: this.baseUrl, client: this.client });
  }
}
