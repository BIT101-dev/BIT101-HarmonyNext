import { TeachingCenterPool } from '../school/TeachingCenterPool';
import { TeachingCenterRecovery, runTeachingCenterOperation } from '../school/TeachingCenterRecovery';
import { SchoolServiceResolutionError } from '../school/SchoolAuthErrors';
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
import { SchoolAuthService } from '../school/SchoolAuthService';
import {
  JXZXEHALLAPP_INNER_BASE,
  JXZXEHALLAPP_WEBVPN_BASE,
} from './freeClassroomRepository';

const logger = new Logger('CourseTermRepository');

const USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

export interface CourseTermRow {
  DM?: string;
}

export interface CurrentTermApiResponse {
  datas?: {
    dqxnxq?: {
      rows?: CourseTermRow[];
    };
  };
}

export interface TermListApiResponse {
  datas?: {
    xnxqcx?: {
      rows?: CourseTermRow[];
    };
  };
}

export interface WeekAndDateRow {
  XQ?: number;
  RQ?: string;
}

export interface WeekAndDateApiResponse {
  data?: WeekAndDateRow[];
}

export interface CourseTermRepositoryOptions {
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


function toFormUrlEncoded(fields: Record<string, string>): string {
  const keys = Object.keys(fields);
  const parts: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i];
    parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(fields[key]));
  }
  return parts.join('&');
}

function isTermCode(value: string): boolean {
  return /^\d{4}-\d{4}-[12]$/.test(value.trim());
}

function isDateISO(value: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(value.trim());
}

export function mapCurrentTermResponse(resp: CurrentTermApiResponse): string {
  const rows = resp.datas?.dqxnxq?.rows || [];
  for (let i = 0; i < rows.length; i++) {
    const term = rows[i].DM || '';
    if (isTermCode(term)) {
      return term;
    }
  }
  const root: any = resp as any;
  const candidates: any[] = [root?.data, root?.rows, root?.currentTerm, root?.term];
  for (let i = 0; i < candidates.length; i++) {
    const value = candidates[i];
    if (typeof value === 'string' && isTermCode(value)) return value;
    if (Array.isArray(value)) {
      for (let j = 0; j < value.length; j++) {
        const candidate = typeof value[j] === 'string' ? value[j] : String(value[j]?.DM || value[j]?.term || value[j]?.code || '');
        if (isTermCode(candidate)) return candidate;
      }
    }
  }
  return '';
}

export function mapTermListResponse(resp: TermListApiResponse): string[] {
  const rows = requireTeachingCenterRows(resp.datas?.xnxqcx?.rows);
  const out: string[] = [];
  const seen: Record<string, boolean> = {};
  for (let i = 0; i < rows.length; i++) {
    const term = rows[i].DM || '';
    if (!isTermCode(term) || seen[term]) {
      continue;
    }
    seen[term] = true;
    out.push(term);
  }
  return out;
}

export function mapFirstDayResponse(resp: WeekAndDateApiResponse): string {
  const rows = resp.data || [];
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].XQ === 1) {
      const date = rows[i].RQ || '';
      return isDateISO(date) ? date : '';
    }
  }
  return '';
}

export class CourseTermRepository {
  private readonly baseUrl: string;
  private readonly mode: SchoolLoginMode;
  private readonly debug: boolean;
  private readonly jar: SimpleCookieJar;
  private readonly client: RcpSession;
  private readonly scope: TeachingCenterScope;
  private readonly options: CourseTermRepositoryOptions;

  constructor(options?: CourseTermRepositoryOptions) {
    this.options = options ?? {};
    this.scope = new TeachingCenterScope(options?.identityReader, options?.teachingPool);
    this.mode = options?.mode || 'webvpn';
    const defaultBase = this.mode === 'inner' ? JXZXEHALLAPP_INNER_BASE : JXZXEHALLAPP_WEBVPN_BASE;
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
      logger.info('TERM_STORE count=', snapshot.length, 'domains=', domains.join(','), 'mode=', this.mode);
    }
  }

  private async warmup(assertActive: () => void): Promise<void> {
    await this.ensureTeachingCenterSession(assertActive);
    assertActive();
    await prepareTeachingCenter(this.client, this.baseUrl, 'wdkbby', assertActive);
  }

  protected async ensureTeachingCenterSession(assertActive: () => void): Promise<void> {
    const stored = this.jar.dump();
    if (!stored || stored.length === 0) return;
    const auth = new SchoolAuthService({ debug: this.debug, userAgent: USER_AGENT, assertActive });
    assertActive();
    auth.restoreCookieDump(stored);
    if (this.debug) logger.info('teaching-center bootstrap stored cookie names=', stored.map((item) => item.name).join(','));
    const targetUrl = `${this.baseUrl}/jwapp/sys/wdkbby/*default/index.do`;
    try {
      if (this.mode === 'inner') {
        await auth.loginInnerTargetWithSession(targetUrl, 'jxzxehall');
      } else {
        await auth.loginWebvpnTarget(targetUrl, 'jxzxehall');
      }
      assertActive();
      const repaired = auth.getCookieDump();
      this.jar.restoreFromDump(repaired);
      if (this.debug) logger.info('teaching-center session ready cookies=', repaired.length);
    } catch (error) {
      assertActive();
      // A target that is already authenticated need not redirect to CAS. Its
      // resource responses below remain the authority on business availability.
      if (!(error instanceof SchoolServiceResolutionError)) throw error;
      if (this.debug) logger.warn('target did not issue a service; validating current business session');
    }
  }

  async getCurrentTerm(): Promise<string> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = mode === this.mode ? this : new CourseTermRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
      return repo.getCurrentTermOnce();
    }, this.options.recovery);
  }

  private async getCurrentTermOnce(): Promise<string> {
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        assertActive();
        const resp = await this.client.get('/jwapp/sys/wdkbby/modules/jshkcb/dqxnxq.do');
        if (this.debug) logger.info('TERM_RESULT status=', resp.statusCode, 'bodyLen=', (resp.bodyText || '').length);
        assertActive();
        const parsed = teachingCenterJson<CurrentTermApiResponse>(resp);
        if (this.debug) {
          const root = parsed as any;
          const dataKeys = root && root.datas && typeof root.datas === 'object' ? Object.keys(root.datas).join(',') : '';
          logger.info('TERM_SHAPE dataKeys=', dataKeys);
        }
        const term = mapCurrentTermResponse(parsed);
        if (term.length === 0) {
          throw new TeachingCenterError('format', '教学中心未返回有效的当前学期，请稍后重试');
        }
        if (this.debug) {
          logger.info('current term =', term);
        }
        return term;
      }, { app: 'wdkbby', baseUrl: this.baseUrl, client: this.client, bootstrap: active => this.ensureTeachingCenterSession(active) });
  }

  async getTermList(): Promise<string[]> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = mode === this.mode ? this : new CourseTermRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
      return repo.getTermListOnce();
    }, this.options.recovery);
  }

  private async getTermListOnce(): Promise<string[]> {
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        assertActive();
        const resp = await this.client.get('/jwapp/sys/wdkbby/modules/jshkcb/xnxqcx.do');
        if (this.debug) logger.info('term list HTTP', resp.statusCode);
        assertActive();
        const terms = mapTermListResponse(teachingCenterJson<TermListApiResponse>(resp));
        if (this.debug) {
          logger.info('term list count =', terms.length);
        }
        return terms;
      }, { app: 'wdkbby', baseUrl: this.baseUrl, client: this.client, bootstrap: active => this.ensureTeachingCenterSession(active) });
  }

  async getFirstDay(term: string): Promise<string> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = mode === this.mode ? this : new CourseTermRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
      return repo.getFirstDayOnce(term);
    }, this.options.recovery);
  }

  private async getFirstDayOnce(term: string): Promise<string> {
    const trimmed = term.trim();
    if (trimmed.length === 0) throw new Error('term is empty');
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        assertActive();
        const resp = await this.client.post(
          '/jwapp/sys/wdkbby/wdkbByController/cxzkbrq.do',
          toFormUrlEncoded({
            requestParamStr: `{"XNXQDM":"${trimmed}","ZC":"1"}`,
          }),
          {
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
          },
        );
        assertActive();
        const firstDay = mapFirstDayResponse(teachingCenterJson<WeekAndDateApiResponse>(resp));
        if (firstDay.length === 0) {
          throw new TeachingCenterError('format', '教学中心未返回有效的学期首日，请稍后重试');
        }
        if (this.debug) {
          logger.info('first day =', firstDay, 'term =', trimmed);
        }
        return firstDay;
      }, { app: 'wdkbby', baseUrl: this.baseUrl, client: this.client, bootstrap: active => this.ensureTeachingCenterSession(active) });
  }
}
