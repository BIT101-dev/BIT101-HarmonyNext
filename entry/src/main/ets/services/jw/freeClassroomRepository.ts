import { TeachingCenterPool } from '../school/TeachingCenterPool';
import { TeachingCenterRecovery, runTeachingCenterOperation, runTeachingCenterWithSession, TeachingCenterResult } from '../school/TeachingCenterRecovery';
import { TeachingCenterScope, TeachingCenterIdentityReader } from '../school/TeachingCenterScope';
import { teachingCenterJson, requireTeachingCenterRows, TeachingCenterError } from '../school/TeachingCenterResponse';
import { prepareTeachingCenter } from '../school/TeachingCenterWarmup';
import RcpSession from '../../core/network/rcpSession';
import SimpleCookieJar, { CookieDump } from '../../core/network/cookieJar';
import { Logger } from '../../utils/Logger';
import { AuthFlowError } from '../auth/AuthFailure';
import { LexueCookieStore } from '../storage/LexueCookieStore';
import { SchoolCookieStore } from '../storage/SchoolCookieStore';
import type { SchoolLoginMode } from '../school/SchoolAuthTypes';
import type { PeriodTime } from './periodTimes';

const logger = new Logger('FreeClassroom');

export const JXZXEHALLAPP_WEBVPN_BASE =
  'https://webvpn.bit.edu.cn/https/77726476706e69737468656265737421faef5b842238695c720999bcd6572a216b231105adc27d';
export const JXZXEHALLAPP_INNER_BASE = 'https://jxzxehallapp.bit.edu.cn';

const USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

export interface CampusInfo {
  displayName: string;
  code: string;
}

export interface BuildingInfo {
  buildingName: string;
  buildingIndex: string;
  campusName: string;
  campusCode: string;
}

export interface ClassroomInfo {
  classroomName: string;
  busyTimeStr: string | null;
}

export interface PeriodRange {
  start: number;
  end: number;
}

export interface FreeClassroomQuery {
  termCode: string;
  buildingId: string;
  date: string;
  periods: number[];
}

export interface ClassroomQueryParams {
  XQDM: string;
  JXLDM: string;
  RQ: string;
  XNXQDM: string;
  XNDM: string;
}

export interface FreeClassroomRow {
  classroomName: string;
  busyPeriods: number[];
  freePeriods: number[];
  freePeriodsText: string;
}

export interface ClassroomBusyStatus {
  isFreeNow: boolean;
  statusText: string;
  detailText: string;
  sortKey: number;
}

interface CampusApiRow {
  MC?: string;
  DM?: string;
}

interface CampusApiResponse {
  datas?: {
    ggzdpx?: {
      rows?: CampusApiRow[];
    };
  };
}

interface BuildingApiRow {
  JXLMC?: string;
  JXLDM?: string;
  XXXQDM_DISPLAY?: string;
  XXXQDM?: string;
}

interface BuildingApiResponse {
  datas?: {
    cxjxl?: {
      rows?: BuildingApiRow[];
    };
  };
}

interface ClassroomApiRow {
  JASMC?: string;
  ZYJC?: string | null;
}

interface ClassroomApiResponse {
  datas?: {
    cxkxjasqk?: {
      rows?: ClassroomApiRow[];
    };
  };
}

export interface FreeClassroomRepositoryOptions {
  baseUrl?: string;
  mode?: SchoolLoginMode;
  debug?: boolean;
  cookieDump?: CookieDump;
  timeoutMs?: number;
  client?: RcpSession;
  identityReader?: TeachingCenterIdentityReader;
  recovery?: TeachingCenterRecovery | null;
  teachingPool?: TeachingCenterPool;
  clientFactory?: (jar: SimpleCookieJar) => RcpSession;
  cookieLoader?: (mode: SchoolLoginMode) => Promise<CookieDump | null>;
  routeRepository?: (mode: SchoolLoginMode) => FreeClassroomRepository;
}

interface ClassroomDay { XNXQDM: string; ZC: string; XQ: string; RQ: string; }
interface SchoolClassroomData {
  rows?: Record<string, Object>[];
  totalSize?: string | number;
  ZC?: string | number;
  XQJ?: string | number;
}
interface SchoolClassroomEnvelope { datas?: Record<string, SchoolClassroomData>; }
interface BuildingFilter { name: string; caption: string; builder: string; linkOpt: string; value: string; }
interface ClassroomDayCache { key: string; day: ClassroomDay; }

export function validateClassroomDate(date: string): void {
  const parsed = new Date(date + 'T00:00:00');
  if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(date) || !Number.isFinite(parsed.getTime()) ||
    parsed.getFullYear() !== Number(date.slice(0, 4)) || parsed.getMonth() + 1 !== Number(date.slice(5, 7)) ||
    parsed.getDate() !== Number(date.slice(8, 10))) throw new TeachingCenterError('format', '查询日期无效');
}

export function validateClassroomTimes(times: PeriodTime[]): void {
  if (!times.length || times.length > 13) throw new TeachingCenterError('format', '课程节次时间表为空或无效');
  let previousEnd = -1;
  for (const time of times) {
    if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(time.start) ||
      !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(time.end)) throw new TeachingCenterError('format', '课程节次时间无效');
    const start = parseClockMinutes(time.start); const end = parseClockMinutes(time.end);
    if (end <= start || start < previousEnd) throw new TeachingCenterError('format', '课程节次时间无效');
    previousEnd = end;
  }
}

export function validateClassroomOccupancy(rooms: ClassroomInfo[], count: number): void {
  for (const room of rooms) {
    if (!room.classroomName || room.busyTimeStr !== null && typeof room.busyTimeStr !== 'string') {
      throw new TeachingCenterError('format', '教室占用数据无效');
    }
    for (const text of (room.busyTimeStr ?? '').split(',').filter(value => value.trim().length > 0)) {
      const value = Number(text.trim());
      if (!/^[0-9]+$/.test(text.trim()) || !Number.isInteger(value) || value < 1 || value > count) {
        throw new TeachingCenterError('format', '教室占用节次超出时间表范围');
      }
    }
  }
}

function clampPeriod(n: number): number {
  if (n < 1) return 1;
  if (n > 13) return 13;
  return n;
}

function uniqueSorted(values: number[]): number[] {
  const seen: Record<string, boolean> = {};
  const out: number[] = [];
  for (let i = 0; i < values.length; i++) {
    const n = values[i];
    const key = String(n);
    if (seen[key]) continue;
    seen[key] = true;
    out.push(n);
  }
  out.sort((a: number, b: number) => a - b);
  return out;
}

function parseClockMinutes(text: string): number {
  const parts = text.split(':');
  if (parts.length < 2) return 0;
  const hour = Number(parts[0]);
  const minute = Number(parts[1]);
  if (!Number.isFinite(hour) || !Number.isFinite(minute)) return 0;
  const seconds = parts.length > 2 ? Number(parts[2]) : 0;
  return Math.max(0, Math.min(1439 + 59 / 60,
    Math.floor(hour) * 60 + Math.floor(minute) + (Number.isFinite(seconds) ? Math.max(0, Math.min(59, seconds)) / 60 : 0)));
}

function formatClockMinutes(minutes: number): string {
  const safe = Math.max(0, Math.min(1439, Math.floor(minutes)));
  const hour = Math.floor(safe / 60);
  const minute = safe % 60;
  return `${hour < 10 ? '0' : ''}${hour}:${minute < 10 ? '0' : ''}${minute}`;
}

function formatDurationSeconds(seconds: number): string {
  const safe = Math.max(0, Math.floor(seconds));
  if (safe < 60) {
    return '< 1 分钟';
  }
  if (safe < 60 * 60) {
    return `${Math.floor(safe / 60)} 分钟`;
  }
  const hours = Math.floor(safe / 3600);
  const minutes = Math.floor(safe / 60) % 60;
  return `${hours} 小时${minutes === 0 ? '' : ` ${minutes} 分钟`}`;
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

function mapCampusRows(rows: CampusApiRow[]): CampusInfo[] {
  const out: CampusInfo[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const code = row.DM || '';
    const displayName = row.MC || '';
    if (!code && !displayName) continue;
    out.push({ code, displayName });
  }
  return out;
}

function mapBuildingRows(rows: BuildingApiRow[]): BuildingInfo[] {
  const out: BuildingInfo[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const buildingIndex = row.JXLDM || '';
    const buildingName = row.JXLMC || '';
    if (!buildingIndex && !buildingName) continue;
    out.push({
      buildingName,
      buildingIndex,
      campusName: row.XXXQDM_DISPLAY || '',
      campusCode: row.XXXQDM || '',
    });
  }
  return out;
}

function mapClassroomRows(rows: ClassroomApiRow[]): ClassroomInfo[] {
  const out: ClassroomInfo[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const classroomName = row.JASMC || '';
    if (!classroomName) continue;
    out.push({
      classroomName,
      busyTimeStr: row.ZYJC === undefined ? null : row.ZYJC,
    });
  }
  return out;
}

export function guessCurrentSchoolTermCode(now: Date = new Date()): string {
  const year = now.getFullYear();
  const month = now.getMonth() + 1;
  if (month >= 9) {
    return `${year}-${year + 1}-1`;
  }
  if (month <= 1) {
    return `${year - 1}-${year}-1`;
  }
  return `${year - 1}-${year}-2`;
}

export function resolveFreeClassroomTermCode(scheduleCurrentTerm: string, now: Date = new Date()): string {
  const trimmed = scheduleCurrentTerm.trim();
  if (!/^([0-9]{4})-([0-9]{4})-[12]$/.test(trimmed) ||
    Number(trimmed.slice(5, 9)) !== Number(trimmed.slice(0, 4)) + 1) {
    throw new TeachingCenterError('format', '教学中心未返回有效的当前学期');
  }
  return trimmed;
}

export function visibleFreeClassroomBuildingsForSelectedCampus(
  buildings: BuildingInfo[],
  _selectedCampusCode: string,
): BuildingInfo[] {
  return buildings;
}

export function buildClassroomQueryParams(query: FreeClassroomQuery): ClassroomQueryParams {
  const parts = query.termCode.split('-');
  if (parts.length < 3) {
    throw new Error(`invalid termCode: ${query.termCode}`);
  }
  const termId = parts[parts.length - 1];
  const termYearCode = query.termCode.slice(0, query.termCode.length - termId.length - 1);
  return {
    XQDM: termId,
    JXLDM: query.buildingId,
    RQ: query.date,
    XNXQDM: query.termCode,
    XNDM: termYearCode,
  };
}

export function parseBusyPeriods(busyTimeStr: string | null | undefined): number[] {
  if (!busyTimeStr) return [];
  const raw = busyTimeStr.split(',');
  const parsed: number[] = [];
  for (let i = 0; i < raw.length; i++) {
    const n = Number(raw[i].trim());
    if (!Number.isInteger(n) || n < 1 || n > 13) continue;
    parsed.push(n);
  }
  return uniqueSorted(parsed);
}

export function normalizePeriodRange(range: PeriodRange): PeriodRange {
  const start = clampPeriod(Math.floor(range.start));
  const end = clampPeriod(Math.floor(range.end));
  return start <= end ? { start, end } : { start: end, end: start };
}

export function periodsFromRange(range: PeriodRange): number[] {
  const normalized = normalizePeriodRange(range);
  const out: number[] = [];
  for (let i = normalized.start; i <= normalized.end; i++) {
    out.push(i);
  }
  return out;
}

export function formatFreePeriods(periods: number[]): string {
  const sorted = uniqueSorted(periods);
  if (sorted.length === 0) return '无';

  const parts: string[] = [];
  let groupStart = sorted[0];
  let prev = sorted[0];
  for (let i = 1; i <= sorted.length; i++) {
    const current = sorted[i];
    if (i < sorted.length && current === prev + 1) {
      prev = current;
      continue;
    }
    parts.push(groupStart === prev ? String(groupStart) : `${groupStart}~${prev}`);
    groupStart = current;
    prev = current;
  }
  return parts.join(', ');
}

export function buildFreeClassroomRows(
  classrooms: ClassroomInfo[],
  periodRange: PeriodRange,
  periodCount: number = 13,
): FreeClassroomRow[] {
  const selectedPeriods = periodsFromRange(periodRange);
  const allPeriods: number[] = [];
  const safeCount = Math.max(1, Math.min(13, Math.floor(periodCount)));
  for (let i = 1; i <= safeCount; i++) {
    allPeriods.push(i);
  }

  const out: FreeClassroomRow[] = [];
  for (let i = 0; i < classrooms.length; i++) {
    const classroom = classrooms[i];
    const busyPeriods = parseBusyPeriods(classroom.busyTimeStr);
    let hasBusyInSelection = false;
    for (let j = 0; j < selectedPeriods.length; j++) {
      if (busyPeriods.indexOf(selectedPeriods[j]) >= 0) {
        hasBusyInSelection = true;
        break;
      }
    }
    if (hasBusyInSelection) continue;

    const freePeriods: number[] = [];
    for (let j = 0; j < allPeriods.length; j++) {
      if (busyPeriods.indexOf(allPeriods[j]) < 0) {
        freePeriods.push(allPeriods[j]);
      }
    }
    out.push({
      classroomName: classroom.classroomName,
      busyPeriods,
      freePeriods,
      freePeriodsText: formatFreePeriods(freePeriods),
    });
  }

  out.sort((a: FreeClassroomRow, b: FreeClassroomRow) => a.classroomName.localeCompare(b.classroomName));
  return out;
}

export function buildClassroomDayRows(
  classrooms: ClassroomInfo[],
  periodCount: number = 13,
): FreeClassroomRow[] {
  const allPeriods: number[] = [];
  const safeCount = Math.max(1, Math.min(13, Math.floor(periodCount)));
  for (let i = 1; i <= safeCount; i++) {
    allPeriods.push(i);
  }

  const out: FreeClassroomRow[] = [];
  for (let i = 0; i < classrooms.length; i++) {
    const classroom = classrooms[i];
    const busyPeriods = parseBusyPeriods(classroom.busyTimeStr);
    const freePeriods: number[] = [];
    for (let j = 0; j < allPeriods.length; j++) {
      if (busyPeriods.indexOf(allPeriods[j]) < 0) {
        freePeriods.push(allPeriods[j]);
      }
    }
    out.push({
      classroomName: classroom.classroomName,
      busyPeriods,
      freePeriods,
      freePeriodsText: formatFreePeriods(freePeriods),
    });
  }

  out.sort((a: FreeClassroomRow, b: FreeClassroomRow) => a.classroomName.localeCompare(b.classroomName));
  return out;
}

export function computeClassroomBusyStatus(
  row: FreeClassroomRow,
  periodTimes: PeriodTime[],
  nowClockText: string,
  freeMinutesThreshold: number = 10,
): ClassroomBusyStatus {
  if (periodTimes.length === 0) {
    return {
      isFreeNow: true,
      statusText: '空闲到明天',
      detailText: '',
      sortKey: 24 * 60 * 60,
    };
  }

  const nowMinutes = parseClockMinutes(nowClockText);
  const thresholdMinutes = Math.max(0, Math.floor(freeMinutesThreshold));
  let activeIndex = -1;
  for (let i = 0; i < periodTimes.length; i++) {
    const start = parseClockMinutes(periodTimes[i].start);
    const end = parseClockMinutes(periodTimes[i].end);
    if (nowMinutes >= start && nowMinutes < end) {
      activeIndex = i;
      break;
    }
  }

  const busyPeriodSet: Record<string, boolean> = {};
  for (let i = 0; i < row.busyPeriods.length; i++) {
    busyPeriodSet[String(row.busyPeriods[i])] = true;
  }

  if (activeIndex >= 0 && busyPeriodSet[String(activeIndex + 1)]) {
    let freeAtMinutes = parseClockMinutes(periodTimes[activeIndex].end);
    let lastBusyIndex = activeIndex;
    for (let i = 0; i < row.busyPeriods.length; i++) {
      const nextIndex = row.busyPeriods[i] - 1;
      if (nextIndex <= lastBusyIndex || nextIndex >= periodTimes.length) {
        continue;
      }
      const gapMinutes = parseClockMinutes(periodTimes[nextIndex].start) -
        parseClockMinutes(periodTimes[lastBusyIndex].end);
      if (gapMinutes > 0 && gapMinutes >= thresholdMinutes) {
        break;
      }
      lastBusyIndex = nextIndex;
      freeAtMinutes = parseClockMinutes(periodTimes[nextIndex].end);
    }
    const secondsUntilFree = Math.max(0, (freeAtMinutes - nowMinutes) * 60);
    return {
      isFreeNow: false,
      statusText: `${formatDurationSeconds(secondsUntilFree)} 后空闲`,
      detailText: `(${formatClockMinutes(freeAtMinutes)})`,
      sortKey: -freeAtMinutes * 60,
    };
  }

  let nextBusyMinutes = -1;
  for (let i = 0; i < row.busyPeriods.length; i++) {
    const busyIndex = row.busyPeriods[i] - 1;
    if (busyIndex < 0 || busyIndex >= periodTimes.length) {
      continue;
    }
    const startMinutes = parseClockMinutes(periodTimes[busyIndex].start);
    if (startMinutes > nowMinutes) {
      nextBusyMinutes = startMinutes;
      break;
    }
  }

  if (nextBusyMinutes < 0) {
    return {
      isFreeNow: true,
      statusText: '空闲到明天',
      detailText: '',
      sortKey: 24 * 60 * 60,
    };
  }

  const secondsUntilBusy = Math.max(0, (nextBusyMinutes - nowMinutes) * 60);
  return {
    isFreeNow: secondsUntilBusy >= thresholdMinutes * 60,
    statusText: `还会空闲 ${formatDurationSeconds(secondsUntilBusy)}`,
    detailText: `(直到 ${formatClockMinutes(nextBusyMinutes)})`,
    sortKey: nextBusyMinutes * 60,
  };
}

export function sortFreeClassroomRowsForAndroidDisplay(
  rows: FreeClassroomRow[],
  periodTimes: PeriodTime[],
  nowClockText: string,
  freeMinutesThreshold: number,
  hideBusyClassroom: boolean,
): FreeClassroomRow[] {
  const out: FreeClassroomRow[] = [];
  for (let i = 0; i < rows.length; i++) {
    const status = computeClassroomBusyStatus(rows[i], periodTimes, nowClockText, freeMinutesThreshold);
    if (!hideBusyClassroom || status.isFreeNow) {
      out.push(rows[i]);
    }
  }

  out.sort((a: FreeClassroomRow, b: FreeClassroomRow): number => {
    const aStatus = computeClassroomBusyStatus(a, periodTimes, nowClockText, freeMinutesThreshold);
    const bStatus = computeClassroomBusyStatus(b, periodTimes, nowClockText, freeMinutesThreshold);
    if (aStatus.sortKey !== bStatus.sortKey) {
      return bStatus.sortKey - aStatus.sortKey;
    }
    return a.classroomName.localeCompare(b.classroomName);
  });
  return out;
}

export class FreeClassroomRepository {
  private readonly baseUrl: string;
  private readonly mode: SchoolLoginMode;
  private readonly debug: boolean;
  private readonly jar: SimpleCookieJar;
  private readonly client: RcpSession;
  private readonly scope: TeachingCenterScope;
  private readonly options: FreeClassroomRepositoryOptions;
  private dayCache: ClassroomDayCache | null = null;

  constructor(options?: FreeClassroomRepositoryOptions) {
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

  async restoreWebvpnCookiesFromStorage(): Promise<void> {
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

  private forMode(mode: SchoolLoginMode): FreeClassroomRepository {
    if (mode === this.mode) return this;
    if (this.options.routeRepository) return this.options.routeRepository(mode);
    return new FreeClassroomRepository({ ...this.options, mode, baseUrl: undefined, cookieDump: undefined });
  }

  private async warmup(assertActive: () => void): Promise<void> {
    await prepareTeachingCenter(this.client, this.baseUrl, 'kxjasbyMobile', assertActive);
  }

  async getCampusInfos(): Promise<CampusInfo[]> {
    return (await this.getCampusInfosWithSession()).value;
  }

  async getCampusInfosWithSession(isActive: () => boolean = () => true): Promise<TeachingCenterResult<CampusInfo[]>> {
    return runTeachingCenterWithSession(this.mode, async mode => {
      const repo = this.forMode(mode);
      return repo.getCampusInfosOnce(isActive);
    }, this.options.recovery);
  }

  private async getCampusInfosOnce(isActive: () => boolean): Promise<CampusInfo[]> {
    const guard = (scopeActive: () => void): void => {
      scopeActive();
      if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消校区查询');
    };
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreWebvpnCookiesFromStorage(); },
      async (active) => { await this.warmup(() => guard(active)); }, async (active) => {
        const assertActive = (): void => { guard(active); };
        assertActive();
        const resp = await this.client.get('/jwapp/sys/kxjasbyMobile/modules/jxllb/ggzdpx.do', {
          query: {
            dicCode: 48682,
            SFSY: '1',
            order: '+DM',
          },
        });
      assertActive();
      const parsed = teachingCenterJson<CampusApiResponse>(resp);
      const rows = requireTeachingCenterRows(parsed.datas?.ggzdpx?.rows);
      if (this.debug) {
        logger.info('campus count =', rows.length);
      }
      return mapCampusRows(rows);
      }, { app: 'kxjasbyMobile', baseUrl: this.baseUrl, client: this.client, isActive });
  }

  async getBuildingInfos(campusCode?: string): Promise<BuildingInfo[]> {
    return (await this.getBuildingInfosWithSession(campusCode)).value;
  }

  async getBuildingInfosWithSession(campusCode?: string,
    isActive: () => boolean = () => true): Promise<TeachingCenterResult<BuildingInfo[]>> {
    return runTeachingCenterWithSession(this.mode, async mode => {
      const repo = this.forMode(mode);
      return repo.getBuildingInfosOnce(campusCode, isActive);
    }, this.options.recovery);
  }

  private async getBuildingInfosOnce(campusCode: string | undefined, isActive: () => boolean): Promise<BuildingInfo[]> {
    const guard = (scopeActive: () => void): void => {
      scopeActive();
      if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消教学楼查询');
    };
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreWebvpnCookiesFromStorage(); },
      async (active) => { await this.warmup(() => guard(active)); }, async (active) => {
        const assertActive = (): void => { guard(active); };
        const query: Record<string, string> = {};
        if (campusCode && campusCode.length > 0) {
          query.XXXQDM = campusCode;
        }
        assertActive();
        const resp = await this.client.get('/jwapp/sys/kxjasbyMobile/modules/jxllb/cxjxl.do', { query });
        assertActive();
        const parsed = teachingCenterJson<BuildingApiResponse>(resp);
        const rows = requireTeachingCenterRows(parsed.datas?.cxjxl?.rows);
        if (this.debug) {
          logger.info('building count =', rows.length, 'campusCode =', campusCode || '(all)');
        }
        return mapBuildingRows(rows);
      }, { app: 'kxjasbyMobile', baseUrl: this.baseUrl, client: this.client, isActive });
  }

  async getClassroomInfos(query: FreeClassroomQuery): Promise<ClassroomInfo[]> {
    return runTeachingCenterOperation(this.mode, async mode => {
      const repo = this.forMode(mode);
      return repo.getClassroomInfosOnce(query);
    }, this.options.recovery);
  }

  /** Current school calendar and desktop occupancy query share this jar and one recovery budget. */
  async getCurrentDayClassrooms(buildingId: string, date: string,
    isActive: () => boolean = () => true): Promise<TeachingCenterResult<ClassroomInfo[]>> {
    validateClassroomDate(date);
    if (!buildingId.trim()) throw new TeachingCenterError('format', '教学楼代码为空');
    return runTeachingCenterWithSession(this.mode, async mode => {
      const repo = this.forMode(mode);
      return repo.getCurrentDayClassroomsOnce(buildingId, date, isActive);
    }, this.options.recovery);
  }

  private async schoolClassroomQuery(name: string, fields: Record<string, string>,
    assertActive: () => void): Promise<SchoolClassroomData> {
    assertActive();
    const response = await this.client.post('/jwapp/sys/kxjas/modules/kxjas/' + name + '.do',
      toFormUrlEncoded(fields), { headers: { 'Content-Type': 'application/x-www-form-urlencoded' } });
    assertActive();
    const data = teachingCenterJson<SchoolClassroomEnvelope>(response).datas?.[name];
    if (!data) throw new TeachingCenterError('format', '教学中心未返回预期数据：' + name);
    return data;
  }

  private async getCurrentDayClassroomsOnce(buildingId: string, date: string, isActive: () => boolean): Promise<ClassroomInfo[]> {
    const guard = (active: () => void): void => {
      active();
      if (!isActive()) throw new AuthFlowError('interaction_cancelled', '已取消空教室查询');
    };
    try {
      return await this.scope.run(this.jar, this.mode + ':' + this.baseUrl + ':kxjas',
        async () => { await this.restoreWebvpnCookiesFromStorage(); },
        async active => { await prepareTeachingCenter(this.client, this.baseUrl, 'kxjas', () => guard(active)); },
        async (scopeActive, context) => {
          const active = (): void => { guard(scopeActive); };
          active();
          const key = JSON.stringify([context.key, date]);
          let day: ClassroomDay;
          if (this.dayCache?.key === key) day = this.dayCache.day;
          else {
            this.dayCache = null;
            const current = await this.schoolClassroomQuery('dqxnxqcx', {}, active);
            const row = requireTeachingCenterRows(current.rows)[0];
            if (!row) throw new TeachingCenterError('format', '教学中心未返回当前学期');
            const term = resolveFreeClassroomTermCode(String(row['DM'] ?? ''));
            const year = String(row['XNDM'] ?? ''); const semester = String(row['XQDM'] ?? '');
            if (year !== term.slice(0, 9) || semester !== term.slice(-1)) {
              throw new TeachingCenterError('format', '教学中心学年学期信息不一致');
            }
            const week = await this.schoolClassroomQuery('rqzhzcjc', { RQ: date, XN: year, XQ: semester }, active);
            const number = Number(week.ZC); const weekday = Number(week.XQJ);
            if (!/^-?[0-9]+$/.test(String(week.ZC ?? '').trim()) || !Number.isInteger(number) ||
              !Number.isInteger(weekday) || weekday < 1 || weekday > 7) {
              throw new TeachingCenterError('format', '教学中心未返回日期对应的教学周或星期');
            }
            day = { XNXQDM: term, ZC: String(number), XQ: String(weekday), RQ: date };
            this.dayCache = { key, day };
          }
          const filter: BuildingFilter[] = [{ name: 'JXLDM', caption: '教学楼代码', builder: 'equal',
            linkOpt: 'AND', value: buildingId }];
          const rooms: ClassroomInfo[] = [];
          const names: Set<string> = new Set();
          let previousPage = '';
          let expectedTotal: number | null = null;
          for (let page = 1; page <= 100; page++) {
            active();
            const data = await this.schoolClassroomQuery('cxjsqk', { XNXQDM: day.XNXQDM, ZC: day.ZC,
              XQ: day.XQ, RQ: day.RQ, querySetting: JSON.stringify(filter), '*order': '+JASMC',
              pageSize: '50', pageNumber: String(page) }, active);
            const rows = requireTeachingCenterRows(data.rows);
            const signature = JSON.stringify(rows);
            if (rows.length > 0 && signature === previousPage) throw new TeachingCenterError('format', '教室分页数据重复');
            previousPage = signature;
            if (data.totalSize !== undefined && data.totalSize !== null) {
              const total = Number(data.totalSize);
              if (String(data.totalSize).trim() === '' || !Number.isInteger(total) || total < 0 ||
                expectedTotal !== null && expectedTotal !== total) throw new TeachingCenterError('format', '教室分页总数无效');
              expectedTotal = total;
            }
            for (const row of rows) {
              const name = typeof row['JASMC'] === 'string' ? row['JASMC'] as string : '';
              if (!name || names.has(name)) throw new TeachingCenterError('format', '教室列表名称缺失或重复');
              names.add(name);
              const busy: number[] = [];
              for (let section = 1; section <= 13; section++) {
                const cell = row['JC' + section];
                if (cell !== undefined && cell !== null && typeof cell !== 'string' && typeof cell !== 'number') {
                  throw new TeachingCenterError('format', '教室占用单元格数据无效');
                }
                if (String(cell ?? '').split(',').some(item => item.startsWith('1_'))) busy.push(section);
              }
              rooms.push({ classroomName: name, busyTimeStr: busy.length ? busy.join(',') : null });
            }
            if (expectedTotal !== null) {
              if (rooms.length > expectedTotal) throw new TeachingCenterError('format', '教室分页数量不一致');
              if (rooms.length === expectedTotal) return rooms;
              if (!rows.length) throw new TeachingCenterError('format', '教室分页数据不完整');
            } else if (rows.length < 50) return rooms;
          }
          throw new TeachingCenterError('format', '教学中心返回的教室分页过多');
        }, { app: 'kxjas', baseUrl: this.baseUrl, client: this.client, isActive });
    } catch (error) { this.dayCache = null; throw error; }
  }

  private async getClassroomInfosOnce(query: FreeClassroomQuery): Promise<ClassroomInfo[]> {
    return this.scope.run(this.jar, this.mode + ':' + this.baseUrl,
      async () => { await this.restoreWebvpnCookiesFromStorage(); },
      async (assertActive) => { await this.warmup(assertActive); }, async (assertActive) => {
        const params = buildClassroomQueryParams(query);
        if (this.debug) {
          logger.info('classroom params =', params);
        }
        assertActive();
        const resp = await this.client.post(
          '/jwapp/sys/kxjasbyMobile/kxjasbyController/cxkxjasqk.do',
          toFormUrlEncoded({
            XQDM: params.XQDM,
            JXLDM: params.JXLDM,
            RQ: params.RQ,
            XNXQDM: params.XNXQDM,
            XNDM: params.XNDM,
          }),
          {
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
          },
        );
        assertActive();
        const parsed = teachingCenterJson<ClassroomApiResponse>(resp);
        const rows = requireTeachingCenterRows(parsed.datas?.cxkxjasqk?.rows);
        if (this.debug) {
          logger.info('classroom count =', rows.length, 'buildingId =', query.buildingId);
        }
        return mapClassroomRows(rows);
      }, { app: 'kxjasbyMobile', baseUrl: this.baseUrl, client: this.client });
  }

  async queryFreeClassrooms(
    query: FreeClassroomQuery,
    periodRange: PeriodRange,
  ): Promise<FreeClassroomRow[]> {
    const classrooms = await this.getClassroomInfos(query);
    return buildFreeClassroomRows(classrooms, periodRange, 13);
  }
}
