// entry/src/main/ets/services/lexue/LexueCalendarClient.ts

import BitSsoSession from './BitSsoSession';
import RcpSession, { RcpResponseData } from '../../core/network/rcpSession';
import { LexueCalendarStore } from '../storage/LexueCalendarStore';
import { Logger } from '../../utils/Logger';
import { createDdlDataRepository } from '../storage/DdlDataPlatform';
import { AuthFlowError } from '../auth/AuthFailure';

export type CalendarExportWhat = 'all' | 'categories' | 'courses' | 'groups' | 'user';
export type CalendarExportTime = 'weeknow' | 'monthnow' | 'recentupcoming' | 'custom';

export interface LexueCalendarExportOptions {
  what?: CalendarExportWhat;
  time?: CalendarExportTime;
  forceRefreshSubscribeUrl?: boolean;
}

export interface LexueCalendarClientOptions {
  baseUrl?: string;   // 默认 https://lexue.bit.edu.cn
  debug?: boolean;
  username?: string;
  assertActive?: () => Promise<void>;
  persistSubscribeUrl?: boolean;
}

/**
 * export 执行结果：包含订阅 URL 和 ICS 文本
 */
export interface LexueCalendarExportResult {
  subscribeUrl: string;
  icsText: string;
}

/**
 * Lexue 日历导出客户端（鸿蒙版）
 * 步骤与 lexue_calendar.py 对齐：
 *  1) 依赖外部的 BitSsoSession（必须已经登录到乐学）
 *  2) GET /calendar/export.php 解析 sesskey
 *  3) POST /calendar/export.php（generateurl）生成订阅 URL
 *  4) GET export_execute.php?... 拉取 ICS
 */
export class LexueCalendarClient {
  private logger = new Logger('LexueCalendarClient');
  private readonly baseUrl: string;
  private readonly debug: boolean;
  private readonly sso: BitSsoSession;
  private readonly http: RcpSession;
  private readonly username?: string;                // ✅ 新增
  private readonly calendarStore: LexueCalendarStore; // ✅ 新增
  private readonly externalCheck?: () => Promise<void>;
  private readonly persistSubscribeUrl: boolean;

  constructor(sso: BitSsoSession, options?: LexueCalendarClientOptions) {
    this.sso = sso;
    this.baseUrl = options?.baseUrl ?? 'https://lexue.bit.edu.cn';
    this.debug = !!options?.debug;
    this.http = sso.getHttpClient();
    this.username = options?.username;
    this.calendarStore = new LexueCalendarStore();
    this.externalCheck = options?.assertActive;
    this.persistSubscribeUrl = options?.persistSubscribeUrl !== false;
  }
  private looksLikeIcs(text: string | undefined | null): boolean {
    if (!text) return false;
    let s = text;
    // 去掉 UTF-8 BOM 和前导空白
    if (s.charCodeAt(0) === 0xfeff) {
      s = s.slice(1);
    }
    s = s.trimStart();
    return s.startsWith('BEGIN:VCALENDAR');
  }
  private htmlDecode(text: string): string {
    if (!text) {
      return '';
    }
    return text
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&#39;/g, "'");
  }

  /**
   * 拉取 ICS 文本（包含所有课表/DDL）
   * 约定：调用前 BitSsoSession 已经 loginToLexue 成功。
   */
  async exportCalendar(
    options?: LexueCalendarExportOptions,
  ): Promise<LexueCalendarExportResult> {
    const repository = createDdlDataRepository();
    const identity = await repository.capture(this.username ?? '');
    if (!identity.owner || identity.owner === 'default') throw new AuthFlowError('interaction_required', '请先连接校园账号');
    const check = async (): Promise<void> => {
      if (this.externalCheck) await this.externalCheck();
      await repository.assertIdentity(identity);
    };
    await check();
    const what: CalendarExportWhat = options?.what ?? 'all';
    const time: CalendarExportTime = options?.time ?? 'recentupcoming';

    if (!this.sso.isFullyLoggedIn()) {
      this.logger.warn('BitSsoSession 尚未完全登录，后续请求可能被重定向到登录页。');
    }

    // ========== Fast Path：优先尝试使用缓存订阅 URL ==========
    if (this.username && !options?.forceRefreshSubscribeUrl) {
      try {
        const cachedUrl = await this.calendarStore.getCachedSubscribeUrl(
          this.username,
          this.baseUrl,
        );
        await check();
        if (cachedUrl) {
          this.logger.debug('FastPath: 使用当前账号的缓存订阅 URL');

          const fastResp: RcpResponseData = await this.http.get(cachedUrl, {
            autoRedirect: true,
            collectTimeInfo: false,
          });
          await check();

          this.logger.debug('FastPath GET ICS status =', fastResp.statusCode);

          if (
            fastResp.statusCode === 200 &&
            this.looksLikeIcs(fastResp.bodyText)
          ) {
            const icsText = fastResp.bodyText ?? '';
            return {
              subscribeUrl: cachedUrl,
              icsText,
            };
          } else  {
            this.logger.debug('FastPath: 缓存 URL 不可用，fallback 到正常流程');
          }
        } else if (this.debug) {
          this.logger.debug('FastPath: 没有缓存订阅 URL');
        }
      } catch (e) {
        if (e instanceof AuthFlowError) throw e;
        this.logger.warn('FastPath: 使用缓存订阅 URL 时异常，fallback 到正常流程：', e);
      }
    }

    // 1) GET /calendar/export.php -> 解析 sesskey
    await check();
    const exportPage = await this.http.get(`${this.baseUrl}/calendar/export.php`, {
      autoRedirect: true,
      collectTimeInfo: false,
      headers: {
        Referer: `${this.baseUrl}/`,
      },
    });
    await check();

    this.logger.debug('GET export.php status =', exportPage.statusCode);

    if (exportPage.statusCode !== 200) {
      throw new Error(
        `[LexueCalendarClient] 加载导出页失败：HTTP ${exportPage.statusCode}`,
      );
    }

    const sesskey = this.parseSesskey(exportPage.bodyText ?? '');
    if (!sesskey) {
      throw new Error('[LexueCalendarClient] 未能从导出页解析到 sesskey');
    }

    // 2) POST /calendar/export.php（generateurl）
    const form: Record<string, string> = {
      sesskey,
      _qf__core_calendar_export_form: '1',
      'events[exportevents]': what,
      'period[timeperiod]': time,
      // 这里必须是中文的按钮文字，否则 Moodle 可能不认：
      generateurl: '获取日历网址',
    };
    const body = this.toFormUrlEncoded(form);
    await check();

    const postResp: RcpResponseData = await this.http.post(
      `${this.baseUrl}/calendar/export.php`,
      body,
      {
        autoRedirect: false, // 关键：我们要自己看 Location
        collectTimeInfo: false,
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          Origin: this.baseUrl,
          Referer: `${this.baseUrl}/calendar/export.php`,
        },
      },
    );
    await check();

    this.logger.debug('POST generateurl status =', postResp.statusCode);

    let subscribeUrl: string | undefined;

    // 优先从 Location 拿
    if (
      postResp.statusCode === 302 ||
        postResp.statusCode === 303 ||
        postResp.statusCode === 301
    ) {
      const loc = this.getHeader(postResp.headers, 'location');
      if (loc) {
        subscribeUrl = loc.startsWith('http') ? loc : this.baseUrl + loc;
      }
    }

    // 若没有 Location，再从 HTML 兜底解析
    if (!subscribeUrl) {
      subscribeUrl = this.extractExportUrl(postResp.bodyText ?? '');
    }

    if (!subscribeUrl) {
      throw new Error('[LexueCalendarClient] 未获取到日历订阅 URL');
    }
    subscribeUrl = this.htmlDecode(subscribeUrl);

    // 3) GET 订阅 URL -> ICS 文本
    await check();
    const icsResp: RcpResponseData = await this.http.get(subscribeUrl, {
      autoRedirect: true,
      collectTimeInfo: false,
    });
    await check();

    this.logger.debug('GET ICS status =', icsResp.statusCode);

    if (icsResp.statusCode !== 200) {
      throw new Error(
        `[LexueCalendarClient] ICS 下载失败：HTTP ${icsResp.statusCode}`,
      );
    }

    const icsText = icsResp.bodyText ?? '';
    if (!this.looksLikeIcs(icsText) || !icsText.trimEnd().endsWith('END:VCALENDAR')) {
      throw new Error('乐学返回的日历不完整，已保留原数据');
    }
    if (this.persistSubscribeUrl) await repository.saveUrl(identity, this.baseUrl, subscribeUrl);
    await check();

    return {
      subscribeUrl,
      icsText,
    };
  }

  // ===== 工具函数 =====

  /**
   * 解析 sesskey，与 Python 版 parse_sesskey 对齐
   */
  private parseSesskey(html: string): string | undefined {
    // <input ... name="sesskey" ... value="xxxx">
    let m = html.match(
      /<input[^>]+name=["']sesskey["'][^>]+value=["']([^"']+)["']/i,
    );
    if (m && m[1]) {
      return m[1];
    }
    // M.cfg = {... "sesskey":"xxxx" ...}
    m = html.match(/M\.cfg\s*=\s*\{[^}]*"sesskey"\s*:\s*"([^"]+)"/i);
    if (m && m[1]) {
      return m[1];
    }
    // 兜底："sesskey":"xxxx"
    m = html.match(/"sesskey"\s*:\s*"([^"]+)"/i);
    if (m && m[1]) {
      return m[1];
    }
    return undefined;
  }

  /**
   * 从 HTML 中解析 export_execute.php 订阅 URL
   * 与 Python 版 clean_export_url / extract_export_url_from_html 对齐
   */
  private extractExportUrl(html: string): string | undefined {
    const text = this.htmlDecode(html);

    // 完整绝对 URL
    let m = text.match(
      /https?:\/\/[^<>"'\s]+\/calendar\/export_execute\.php\?[^<>"'\s]+/i,
    );
    if (m && m[0]) {
      return m[0];
    }

    // 相对 URL：/calendar/export_execute.php?...
    m = text.match(/\/calendar\/export_execute\.php\?[^<>"'\s]+/i);
    if (m && m[0]) {
      return this.baseUrl + m[0];
    }

    return undefined;
  }


  /**
   * x-www-form-urlencoded 序列化
   */
  private toFormUrlEncoded(data: Record<string, string>): string {
    const parts: string[] = [];
    for (const key in data) {
      if (!Object.prototype.hasOwnProperty.call(data, key)) continue;
      const v = data[key];
      parts.push(
        encodeURIComponent(key) + '=' + encodeURIComponent(v == null ? '' : v),
      );
    }
    return parts.join('&');
  }

  /**
   * 大小写不敏感地读取 Header
   */
  private getHeader(
    headers: Record<string, unknown>,
    name: string,
  ): string | undefined {
    const target = name.toLowerCase();
    for (const k in headers) {
      if (!Object.prototype.hasOwnProperty.call(headers, k)) continue;
      const v = (headers as any)[k];
      if (k.toLowerCase() === target) {
        if (Array.isArray(v)) {
          return v[0];
        }
        if (typeof v === 'string') {
          return v;
        }
      }
    }
    return undefined;
  }
}

export default LexueCalendarClient;
