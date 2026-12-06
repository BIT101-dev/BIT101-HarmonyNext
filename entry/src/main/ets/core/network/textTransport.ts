import http from '@ohos.net.http';
import { RcpSession } from './rcpSession';
import { isCommunityRequestUrl } from './AuthRetryHook';
import { communityClientHeaders } from './CommunityClientInfo';

export interface TextRequest {
  method: 'GET' | 'POST' | 'PUT' | 'DELETE' | 'PATCH';
  header: Record<string, string>;
  extraData?: string | Uint8Array | ArrayBuffer;
  readTimeout?: number;
  connectTimeout?: number;
}
export interface TextResponse {
  responseCode: number;
  result: string;
  header: Object;
}

export async function requestText(url: string, options: TextRequest): Promise<TextResponse> {
  // RCP supports disabling redirects on API 19. Community metadata stays on its own origin.
  if (isCommunityRequestUrl(url)) {
    const response = await new RcpSession().fetch(options.method, url, {
      headers: options.header, body: options.extraData, autoRedirect: false,
      timeoutMs: options.readTimeout ?? options.connectTimeout ?? 15000,
      connectTimeoutMs: options.connectTimeout,
    });
    return { responseCode: response.statusCode, result: response.bodyText, header: response.headers };
  }
  const client = http.createHttp();
  try {
    const response = await client.request(url, { method: options.method as http.RequestMethod,
      header: await communityClientHeaders(url, options.header), extraData: options.extraData, connectTimeout: options.connectTimeout,
      readTimeout: options.readTimeout });
    return { responseCode: response.responseCode, result: String(response.result ?? ''), header: response.header };
  } finally { client.destroy(); }
}
