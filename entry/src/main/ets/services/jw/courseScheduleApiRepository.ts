import { TeachingCenterPool } from '../school/TeachingCenterPool';
import { TeachingCenterRecovery, runTeachingCenterOperation } from '../school/TeachingCenterRecovery';
import { TeachingCenterScope, TeachingCenterIdentityReader } from '../school/TeachingCenterScope';
import { teachingCenterJson, requireTeachingCenterRows, TeachingCenterError } from '../school/TeachingCenterResponse';
import { prepareTeachingCenter } from '../school/TeachingCenterWarmup';
import RcpSession from '../../core/network/rcpSession';
import SimpleCookieJar, { CookieDump } from '../../core/network/cookieJar';
import { Logger } from '../../utils/Logger';
import { LexueCookieStore } from '../storage/LexueCookieStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import { TokenStore } from '../storage/tokenStore';
import type { SchoolLoginMode } from '../school/SchoolAuthTypes';
import type { CourseScheduleItem } from '../schoolSchedule/ScheduleModels';
import {
  JXZXEHALLAPP_INNER_BASE,
  JXZXEHALLAPP_WEBVPN_BASE,
} from './freeClassroomRepository';

const logger = new Logger('CourseScheduleApiRepository');

const USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

export interface CourseScheduleApiRow {
  XNXQDM?: string;
  KCM?: string;
  SKJS?: string;
  JASMC?: string;
  YPSJDD?: string;
  SKZC?: string;
  SKXQ?: number;
  KSJC?: number;
  JSJC?: number;
  XXXQMC?: string;
  KCH?: string;
  XF?: number;
  XS?: number;
  KCXZDM_DISPLAY?: string;
  KCLBDM_DISPLAY?: string;
  KKDWDM_DISPLAY?: string;
}

export interface CourseScheduleApiResponse {
  datas?: {
    cxxszhxqkb?: {
      rows?: CourseScheduleApiRow[];
    };
  };
}

export function mapCourseScheduleApiResponse(
  payload: CourseScheduleApiResponse,
  fallbackTerm: string,
): CourseScheduleItem[] {
  const rows = requireTeachingCenterRows(payload.datas?.cxxszhxqkb?.rows);
  const courses = mapCourseScheduleApiRows(rows, fallbackTerm);
  // An incomplete non-empty payload must not replace a verified cache with an empty schedule.
  if (rows.length > 0 && courses.length === 0) {
    throw new TeachingCenterError('format', '教学中心课程安排不完整，已保留原课表');
  }
  return courses;
}

export interface CourseScheduleApiRepositoryOptions {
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

export function getCourseBaseUrlForMode(mode: SchoolLoginMode): string {
  return mode === 'inner' ? JXZXEHALLAPP_INNER_BASE : JXZXEHALLAPP_WEBVPN_BASE;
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


function weeksFromBitset(value: string): string {
  let weeks = '';
  for (let i = 0; i < value.length; i++) {
    if (value.charAt(i) === '1') {
      weeks += `[${i + 1}]`;
    }
  }
  return weeks;
}

function buildCourseId(row: CourseScheduleApiRow, term: string, weeks: string): string {
  const number = row.KCH || row.KCM || 'course';
  const weekKey = weeks.replace(/\]\[/g, '-').replace(/\[/g, '').replace(/\]/g, '');
  const slot = `${term}:${number}:${row.SKXQ || 0}:${row.KSJC || 0}:${row.JSJC || 0}:${weekKey}`;
  return slot + ':' + encodeURIComponent((row.SKJS || '').trim()) + ':' +
    encodeURIComponent((row.JASMC || '').trim()) + ':' + encodeURIComponent((row.XXXQMC || '').trim());
}

export function mapCourseScheduleApiRows(
  rows: CourseScheduleApiRow[],
  fallbackTerm: string,
): CourseScheduleItem[] {
  const out: CourseScheduleItem[] = [];
  const seenIds: Record<string, boolean> = {};
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const term = row.XNXQDM || fallbackTerm;
    const name = row.KCM || '';
    const weekday = row.SKXQ || 0;
    const startSection = row.KSJC || 0;
    const endSection = row.JSJC || 0;
    if (term.length === 0 || name.length === 0 || weekday < 1 || weekday > 7 || startSection < 1 || endSection < startSection) {
      continue;
    }
    const weeks = weeksFromBitset(row.SKZC || '');
    if (weeks.length === 0) {
      continue;
    }
    const id = buildCourseId(row, term, weeks);
    if (seenIds[id]) {
      continue;
    }
    seenIds[id] = true;
    out.push({
      id,
      term,
      name,
      teacher: row.SKJS || '',
      classroom: row.JASMC || '',
      description: row.YPSJDD || '',
      weeks,
      weekday,
      startSection,
      endSection,
      campus: row.XXXQMC || '',
      number: row.KCH || '',
      credit: row.XF || 0,
      hour: row.XS || 0,
      type: row.KCXZDM_DISPLAY || '',
      category: row.KCLBDM_DISPLAY || '',
      department: row.KKDWDM_DISPLAY || '',
    });
  }
  return out;
}

export class CourseScheduleApiRepository {
  private readonly baseUrl: string;
  private readonly mode: SchoolLoginMode;
  private readonly debug: boolean;
  private readonly jar: SimpleCookieJar;
  private readonly client: RcpSession;
  private readonly scope: TeachingCenterScope;
  private readonly options: CourseScheduleApiRepositoryOptions;

  constructor(options?: CourseScheduleApiRepositoryOptions) {
    this.options = options ?? {};
    this.scope = new TeachingCenterScope(options?.identityReader, options?.teachingPool);
    this.mode = options?.mode || 'webvpn';
    const defaultBase = getCourseBaseUrlForMode(this.mode);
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
    // LoginCoordinator also persists the WebVPN bootstrap Cookie header in
    // TokenStore. Convert it into the jar so the teaching-center requests
    // work even when no domain-aware dump was written yet.
    if (this.mode === 'webvpn' && (!dump || dump.length === 0)) {
      const header = await new TokenStore().getWebvpnCookie();
      this.jar.restoreFromCookieHeaderForHosts(header, [
        this.baseUrl + '/',
        'https://webvpn.bit.edu.cn/',
        'https://jxzxehallapp.bit.edu.cn/',
      ]);
    }
    if (this.debug) {
      const domains: string[] = [];
      const snapshot = this.jar.dump();
      for (let i = 0; i < snapshot.length; i++) {
        if (domains.indexOf(snapshot[i].domain) < 0) domains.push(snapshot[i].domain);
      }
      logger.info('restored cookies count=', snapshot.length, 'domains=', domains.join(','), 'mode=', this.mode);
    }
  }

  getCookieDump(): CookieDump {
    return this.jar.dump();
  }

  private async warmup(assertActive: () => void): Promise<void> {
    await prepareTeachingCenter(this.client, this.baseUrl, 'wdkbby', assertActive);
  }

  async getCourses(term: string): Promise<CourseScheduleItem[]> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = mode === this.mode ? this : new CourseScheduleApiRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
      return repo.getCoursesOnce(term);
    }, this.options.recovery);
  }

  private async getCoursesOnce(term: string): Promise<CourseScheduleItem[]> {
    const trimmed = term.trim();
    if (trimmed.length === 0) throw new Error('term is empty');
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        assertActive();
        const resp = await this.client.post(
          // Android Course.getCourses keeps the WebVPN host marker on this
          // rewritten endpoint; it is required by some WebVPN gateways.
          this.mode === 'webvpn'
            ? '/jwapp/sys/wdkbby/modules/xskcb/cxxszhxqkb.do?vpn-12-o2-jxzxehallapp.bit.edu.cn'
            : '/jwapp/sys/wdkbby/modules/xskcb/cxxszhxqkb.do',
          toFormUrlEncoded({ XNXQDM: trimmed }),
          {
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
          },
        );
        if (this.debug) logger.info('getCourses HTTP', resp.statusCode, 'term=', trimmed);
        assertActive();
        const parsed = teachingCenterJson<CourseScheduleApiResponse>(resp);
        const courses = mapCourseScheduleApiResponse(parsed, trimmed);
        if (this.debug) {
          logger.info('course count =', courses.length, 'term =', trimmed);
        }
        return courses;
      }, { app: 'wdkbby', baseUrl: this.baseUrl, client: this.client });
  }
}
