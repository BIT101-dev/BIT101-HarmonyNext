// entry/src/main/ets/services/jw/timetableRepository.ts
// 获取课程表：/courses/schedule -> 下载 .ics -> 本地解析 VEVENT
// 依赖：@ohos.net.http、TokenStore（读取 webvpn_cookie）
// 日志：全链路详细输出，可用 debug 开关控制

import { requestText } from '../../core/network/textTransport'
import { TokenStore } from '../storage/tokenStore'
import { Logger } from '../../utils/Logger';
import { guardAsyncStorage } from '../storage/storageGuard';

export interface ScheduleLinkResp {
  url: string
  note: string
}

export interface CalendarEvent {
  uid?: string
  summary?: string
  location?: string
  description?: string
  dtstart?: string // ICS 原值
  dtend?: string   // ICS 原值
}

// 尽量安全地解析 JSON，失败时返回 null
function safeJson<T>(txt: string): T | null {
  try { return JSON.parse(txt) as T } catch { return null }
}

export class TimetableRepository {
  private logger = new Logger('Timetable');
  private baseUrl: string
  private debug: boolean

  constructor(baseUrl: string = 'https://bit101.flwfdd.xyz', debug = false,
    private readCookie: () => Promise<string | null> = () => new TokenStore().getWebvpnCookie(),
    private transport: typeof requestText = requestText) {
    this.baseUrl = baseUrl.replace(/\/$/, '')
    this.debug = debug
  }

  // 1) 请求 /courses/schedule 拿 .ics 下载链接
  async getScheduleLink(): Promise<ScheduleLinkResp> {
    const cookie = await this.readCookie()
    if (!cookie) {
      throw new Error('缺少 WebVPN 会话，请先完成教务登录')
    }

    const url = this.baseUrl + '/courses/schedule'
    if (this.debug) {
      this.logger.debug('GET', url);
    }

    const res = await guardAsyncStorage('TimetableRepository.getScheduleLink', async () =>
      await this.transport(url, {
        method: 'GET',
        header: {
          'Accept': 'application/json, text/plain, */*',
          'User-Agent': 'BIT101 HarmonyOS/1.0 (ArkTS)',
          // OpenAPI 指定使用 header: webvpn-cookie
          'webvpn-cookie': cookie,
        },
        readTimeout: 15000,
        connectTimeout: 15000
      }),
    )

    const code = res.responseCode
    const body = String(res.result ?? '')

    if (this.debug) {
      this.logger.debug('/courses/schedule -> HTTP', code);
    }

    if (code < 200 || code >= 300) {
      throw new Error(`/courses/schedule HTTP ${code}`)
    }

    // 兼容 { url, note } 或 { data: { url, note } }
    const obj = safeJson<{ url?: string; note?: string; data?: { url?: string; note?: string } }>(body)
    if (!obj) throw new Error('返回不是 JSON')
    const link = (obj.url ?? obj.data?.url) || ''
    const note = (obj.note ?? obj.data?.note) || ''
    if (typeof link !== 'string' || !/^https?:\/\//i.test(link)) throw new Error('缺少有效的 .ics 下载地址')

    if (this.debug) {
      this.logger.debug('ics url found:', link);
      if (note) this.logger.debug('note:', note);
    }

    return { url: link, note }
  }

  // 2) 下载 ICS 文本
  async downloadIcs(icsUrl: string): Promise<string> {
    if (this.debug) {
      this.logger.debug('Download ICS:', icsUrl);
    }
    const res = await guardAsyncStorage('TimetableRepository.downloadIcs', async () =>
      await this.transport(icsUrl, {
        method: 'GET',
        header: {
          'Accept': 'text/calendar, text/plain, */*',
          'User-Agent': 'BIT101 HarmonyOS/1.0 (ArkTS)',
          'Referer': this.baseUrl + '/'
        },
        readTimeout: 20000,
        connectTimeout: 15000
      }),
    )
    const code = res.responseCode
    const text = String(res.result ?? '')

    if (this.debug) {
      this.logger.debug('ICS HTTP', code, 'length=', text.length);
    }

    if (code < 200 || code >= 300) {
      throw new Error(`下载 ICS 失败 HTTP ${code}`)
    }
    if (!text.trimStart().startsWith('BEGIN:VCALENDAR') || !text.trimEnd().endsWith('END:VCALENDAR')) {
      throw new Error('课表日历内容不完整');
    }
    return text
  }

  // 3) 解析 ICS（支持行折叠；提取 VEVENT 常见字段）
  parseIcs(icsText: string): CalendarEvent[] {
    if (!icsText) return []
    const lines = this.unfoldIcs(icsText)
    const events: CalendarEvent[] = []
    let cur: CalendarEvent | null = null

    for (let i = 0; i < lines.length; i++) {
      const raw = lines[i]
      const colon = raw.indexOf(':')
      const hasColon = colon >= 0
      const keyPart = hasColon ? raw.slice(0, colon) : raw
      const valPart = hasColon ? raw.slice(colon + 1) : ''

      // 去掉参数（如 DTSTART;TZID=Asia/Shanghai）
      const semi = keyPart.indexOf(';')
      const key = semi >= 0 ? keyPart.slice(0, semi) : keyPart

      if (key === 'BEGIN' && valPart === 'VEVENT') {
        cur = {}
      } else if (key === 'END' && valPart === 'VEVENT') {
        if (cur) events.push(cur)
        cur = null
      } else if (cur) {
        if (key === 'UID') cur.uid = valPart
        else if (key === 'SUMMARY') cur.summary = this.unescapeIcs(valPart)
        else if (key === 'LOCATION') cur.location = this.unescapeIcs(valPart)
        else if (key === 'DESCRIPTION') cur.description = this.unescapeIcs(valPart)
        else if (key === 'DTSTART') cur.dtstart = valPart
        else if (key === 'DTEND') cur.dtend = valPart
      }
    }

    if (this.debug) {
      this.logger.info('Parsed events count:', events.length);
    }
    return events
  }

  // 4) 组合：请求链接 + 下载 + 解析
  async getScheduleEvents(): Promise<{ note: string; events: CalendarEvent[] }> {
    const link = await this.getScheduleLink()
    const ics = await this.downloadIcs(link.url)
    const events = this.parseIcs(ics)

    if (this.debug) {
      // 打印前 3 个事件概要
      const previewCount = Math.min(events.length, 3)
      for (let i = 0; i < previewCount; i++) {
        const e = events[i]
        this.logger.debug(
          `ev#${i + 1}:`,
          e.summary ?? '(未命名)',
          '|',
          `${this.formatIcsDate(e.dtstart)} ~ ${this.formatIcsDate(e.dtend)}`,
          '|',
          e.location ?? ''
        );
      }
    }

    return { note: link.note, events }
  }

  // ----- ICS 工具 -----
  private unfoldIcs(text: string): string[] {
    // 行折叠：以空格或制表符开头的行拼接到前一行
    const raw = text.replace(/\r\n/g, '\n').split('\n')
    const out: string[] = []
    for (let i = 0; i < raw.length; i++) {
      const line = raw[i]
      if (out.length > 0 && (line.startsWith(' ') || line.startsWith('\t'))) {
        out[out.length - 1] = out[out.length - 1] + line.slice(1)
      } else {
        out.push(line)
      }
    }
    return out
  }

  private unescapeIcs(s: string): string {
    return s
      .replace(/\\n/g, '\n')
      .replace(/\\,/g, ',')
      .replace(/\\;/g, ';')
      .replace(/\\\\/g, '\\')
  }

  // 把 ICS 的时间（如 20250930T090000Z / 20250930T090000）渲染为人类可读
  formatIcsDate(ics: string | undefined): string {
    if (!ics) return ''
    const z = ics.endsWith('Z')
    const core = z ? ics.slice(0, -1) : ics
    const y = core.slice(0, 4)
    const m = core.slice(4, 6)
    const d = core.slice(6, 8)
    if (core.length <= 8) return `${y}-${m}-${d}`
    const T = core.indexOf('T')
    const hh = core.slice(T + 1, T + 3)
    const mm = core.slice(T + 3, T + 5)
    const hasSec = core.length >= T + 7
    const ss = hasSec ? core.slice(T + 5, T + 7) : ''
    return `${y}-${m}-${d} ${hh}:${mm}${hasSec ? ':' + ss : ''}${z ? 'Z' : ''}`
  }
}
