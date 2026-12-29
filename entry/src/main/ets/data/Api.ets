import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { Session, User } from './Session';
import { JianYinAuth } from './JianYinAuth';
import { JObj, parseJson, jObj, jStr, Mutex, errText } from './Json';
import { AppDns } from './AppDns';

/** 与接口版本策略对齐：请求显式声明契约版本，响应头会回显 X-API-Version。 */
const API_VERSION = 'v1';

export class ApiException extends Error {
  readonly status: number;
  /** 服务端稳定机器可读错误码（响应体 error 字段），网络错误时为空。 */
  readonly errorCode: string;
  /** 服务端请求排障标识（响应体 request_id 字段），网络错误时为空。 */
  readonly requestId: string;

  constructor(status: number, message: string, errorCode: string = '', requestId: string = '') {
    super(message);
    this.status = status;
    this.errorCode = errorCode;
    this.requestId = requestId;
  }
}

export class LoginResult {
  readonly user: User | null;
  readonly accessToken: string;
  readonly refreshToken: string;

  constructor(user: User | null, accessToken: string, refreshToken: string) {
    this.user = user;
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }
}

class RawResponse {
  readonly status: number;
  readonly text: string;

  constructor(status: number, text: string) {
    this.status = status;
    this.text = text;
  }
}

/** 全局 HTTP 客户端：统一 /api/v1 前缀、Bearer 鉴权与 401 自动刷新重试。 */
export class ApiClient {
  private refreshMutex = new Mutex();

  async getObject(path: string, params: Map<string, string> = new Map(), auth: boolean = true): Promise<JObj> {
    const data = await this.request('GET', path, params, null, auth);
    return (data instanceof Object && !(data instanceof Array)) ? data as JObj : {} as JObj;
  }

  async getArray(path: string, params: Map<string, string> = new Map(), auth: boolean = true): Promise<Object[]> {
    const data = await this.request('GET', path, params, null, auth);
    return data instanceof Array ? data as Object[] : [];
  }

  async postObject(path: string, body: Record<string, Object> | null = null, auth: boolean = true): Promise<JObj> {
    const data = await this.request('POST', path, new Map(), body, auth);
    return (data instanceof Object && !(data instanceof Array)) ? data as JObj : {} as JObj;
  }

  async patchObject(path: string, body: Record<string, Object> | null = null, auth: boolean = true): Promise<JObj> {
    const data = await this.request('PATCH', path, new Map(), body, auth);
    return (data instanceof Object && !(data instanceof Array)) ? data as JObj : {} as JObj;
  }

  async putObject(path: string, body: Record<string, Object> | null = null, auth: boolean = true): Promise<JObj> {
    const data = await this.request('PUT', path, new Map(), body, auth);
    return (data instanceof Object && !(data instanceof Array)) ? data as JObj : {} as JObj;
  }

  async deleteObject(path: string, auth: boolean = true): Promise<JObj> {
    const data = await this.request('DELETE', path, new Map(), null, auth);
    return (data instanceof Object && !(data instanceof Array)) ? data as JObj : {} as JObj;
  }

  /** multipart 上传单个文件；401 时与普通请求一样刷新一次令牌。 */
  async uploadFile(path: string, params: Map<string, string>, fieldName: string, fileName: string,
    contentType: string, data: ArrayBuffer, idempotencyKey: string = ''): Promise<JObj> {
    // 自己拼 multipart 体：`multiFormDataList` 在部分平台实现不一致，服务端会解析失败。
    const boundary = `----JianYinForm${Date.now().toString(16)}`;
    const body = buildMultipartBody(boundary, fieldName, safeFileName(fileName, contentType),
      contentType, data);
    const url = this.buildUrl(path, params);
    const tokenUsed = JianYinAuth.accessToken();
    let response = await this.executeUpload(url, tokenUsed, body, boundary, idempotencyKey);
    if (response.status === 401 && JianYinAuth.refreshToken().length > 0) {
      await this.refreshAccessToken(tokenUsed);
      response = await this.executeUpload(url, JianYinAuth.accessToken(), body, boundary, idempotencyKey);
    }
    const parsed = this.parse(response, true);
    return (parsed instanceof Object && !(parsed instanceof Array)) ? parsed as JObj : {} as JObj;
  }

  async login(account: string, password: string): Promise<LoginResult> {
    const body: Record<string, Object> = {
      'account': account,
      'password': password,
    };
    const data = await this.postObject('/auth/login', body, false);
    return this.parseLogin(data);
  }

  async register(username: string, password: string, nickname: string): Promise<LoginResult> {
    const body: Record<string, Object> = {
      'username': username,
      'password': password,
    };
    if (nickname.trim().length > 0) {
      body['nickname'] = nickname;
    }
    const data = await this.postObject('/auth/register', body, false);
    return this.parseLogin(data);
  }

  async logout(): Promise<void> {
    try {
      const body: Record<string, Object> = { 'refresh_token': JianYinAuth.refreshToken() };
      await this.postObject('/auth/logout', body);
    } catch (err) {
    }
  }

  private parseLogin(data: JObj): LoginResult {
    const tokenJson = jObj(data, 'tokens');
    return new LoginResult(
      User.from(jObj(data, 'user')),
      tokenJson !== null ? jStr(tokenJson, 'access_token', '') : '',
      tokenJson !== null ? jStr(tokenJson, 'refresh_token', '') : '',
    );
  }

  private async request(method: string, path: string, params: Map<string, string>,
    body: Record<string, Object> | null, auth: boolean, retried: boolean = false): Promise<Object | null> {
    const tokenUsed = auth ? JianYinAuth.accessToken() : '';
    const response = await this.execute(method, this.buildUrl(path, params), tokenUsed, body);
    if (response.status === 401 && auth && !retried && JianYinAuth.refreshToken().length > 0) {
      await this.refreshAccessToken(tokenUsed);
      return this.request(method, path, params, body, auth, true);
    }
    return this.parse(response, auth);
  }

  private async refreshAccessToken(failedAccess: string): Promise<void> {
    await this.refreshMutex.lock(async (): Promise<void> => {
      if (JianYinAuth.accessToken() !== failedAccess) {
        return;
      }
      const body: Record<string, Object> = { 'refresh_token': JianYinAuth.refreshToken() };
      const response = await this.execute(
        'POST', this.buildUrl('/auth/refresh', new Map()), '', body);
      const json = parseJson(response.text);
      const data = json !== null ? jObj(json, 'data') : null;
      const access = data !== null ? jStr(data, 'access_token', '') : '';
      const refresh = data !== null ? jStr(data, 'refresh_token', '') : '';
      if (response.status >= 400 || access.length === 0 || refresh.length === 0) {
        JianYinAuth.clearSession();
        throw new ApiException(401, '登录已过期，请重新登录',
          json !== null ? jStr(json, 'error', '') : '',
          json !== null ? jStr(json, 'request_id', '') : '');
      }
      JianYinAuth.saveTokens(access, refresh);
    });
  }

  private parse(response: RawResponse, auth: boolean): Object | null {
    if (response.text.trim().length === 0) {
      if (response.status >= 400) {
        throw new ApiException(response.status, `服务器响应异常（HTTP ${response.status}）`);
      }
      return null;
    }
    const json = parseJson(response.text);
    if (json === null) {
      throw new ApiException(response.status, '服务器返回了非 JSON 响应');
    }
    const code = this.optInt(json, 'code', response.status);
    if (response.status >= 400 || code !== 0) {
      // 只有携带令牌的请求 401 才视为会话失效；游客接口 401 不能把已登录会话清掉。
      // 已经没有任何凭证时不再 clear，避免 dataVersion 反复递增导致首页死循环。
      if (response.status === 401 && auth &&
        (JianYinAuth.accessToken().length > 0 || JianYinAuth.refreshToken().length > 0 || Session.guestMode)) {
        JianYinAuth.clearSession();
      }
      throw new ApiException(response.status, jStr(json, 'message', '请求失败'),
        jStr(json, 'error', ''), jStr(json, 'request_id', ''));
    }
    const data = json['data'];
    if (data === undefined || data === null) {
      return null;
    }
    return data;
  }

  private optInt(o: JObj, key: string, def: number): number {
    const v = o[key];
    if (typeof v === 'number') {
      return v;
    }
    return def;
  }

  private buildUrl(path: string, params: Map<string, string>): string {
    const normalized = path.startsWith('/') ? path : `/${path}`;
    let builder = `${trimSlash(Session.baseUrl)}/api/v1${normalized}`;
    let first = true;
    params.forEach((value: string, key: string): void => {
      if (value.length === 0) {
        return;
      }
      builder += first ? '?' : '&';
      builder += encodeURIComponent(key);
      builder += '=';
      builder += encodeURIComponent(value);
      first = false;
    });
    return builder;
  }

  private async execute(method: string, url: string, token: string,
    body: Record<string, Object> | null): Promise<RawResponse> {
    await AppDns.ensure(Session.baseUrl);
    const client = http.createHttp();
    try {
      const header: Record<string, string> = {
        'Accept': 'application/json',
        'X-API-Version': API_VERSION,
      };
      if (token.length > 0) {
        header['Authorization'] = `Bearer ${token}`;
      }
      if (body !== null) {
        header['Content-Type'] = 'application/json; charset=utf-8';
      }
      let requestMethod: http.RequestMethod;
      switch (method) {
        case 'GET':
          requestMethod = http.RequestMethod.GET;
          break;
        case 'POST':
          requestMethod = http.RequestMethod.POST;
          break;
        case 'PATCH':
          requestMethod = http.RequestMethod.PATCH;
          break;
        case 'PUT':
          requestMethod = http.RequestMethod.PUT;
          break;
        case 'DELETE':
          requestMethod = http.RequestMethod.DELETE;
          break;
        default:
          requestMethod = http.RequestMethod.GET;
          break;
      }
      const options: http.HttpRequestOptions = {
        method: requestMethod,
        header: header,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 30000,
        usingCache: false,
      };
      AppDns.applyTo(options);
      if (body !== null) {
        options.extraData = JSON.stringify(body);
      }
      const resp = await client.request(url, options);
      const text = typeof resp.result === 'string' ? resp.result as string : '';
      return new RawResponse(resp.responseCode, text);
    } catch (error) {
      AppDns.onRequestFailed(error);
      throw new ApiException(0, `无法连接 ${hostOf(url)}：${errText(error, '网络错误')}`);
    } finally {
      client.destroy();
    }
  }

  private async executeUpload(url: string, token: string, body: ArrayBuffer,
    boundary: string, idempotencyKey: string = ''): Promise<RawResponse> {
    await AppDns.ensure(Session.baseUrl);
    const client = http.createHttp();
    try {
      const header: Record<string, string> = {
        'Accept': 'application/json',
        'Content-Type': `multipart/form-data; boundary=${boundary}`,
        'X-API-Version': API_VERSION,
      };
      if (token.length > 0) {
        header['Authorization'] = `Bearer ${token}`;
      }
      if (idempotencyKey.length > 0) {
        header['Idempotency-Key'] = idempotencyKey;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: header,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 120000,
        usingCache: false,
        extraData: body,
      };
      AppDns.applyTo(options);
      const resp = await client.request(url, options);
      const text = typeof resp.result === 'string' ? resp.result as string : '';
      return new RawResponse(resp.responseCode, text);
    } catch (error) {
      AppDns.onRequestFailed(error);
      throw new ApiException(0, `无法连接 ${hostOf(url)}：${errText(error, '网络错误')}`);
    } finally {
      client.destroy();
    }
  }
}

function trimSlash(value: string): string {
  let out = value;
  while (out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}

function hostOf(url: string): string {
  const m: RegExpExecArray | null = /^[a-zA-Z]+:\/\/([^/?#]+)/.exec(url);
  if (m === null) {
    return url;
  }
  return m[1];
}

/** 拼一段 multipart 体，字段名、文件名都按服务端要求放在 Content-Disposition 里。 */
function buildMultipartBody(boundary: string, fieldName: string, fileName: string,
  contentType: string, data: ArrayBuffer): ArrayBuffer {
  const encoder = new util.TextEncoder();
  const head = encoder.encodeInto(`--${boundary}\r\n` +
    `Content-Disposition: form-data; name="${fieldName}"; filename="${fileName}"\r\n` +
    `Content-Type: ${contentType}\r\n\r\n`);
  const tail = encoder.encodeInto(`\r\n--${boundary}--\r\n`);
  const payload = new Uint8Array(data);
  const body = new Uint8Array(head.length + payload.length + tail.length);
  body.set(head, 0);
  body.set(payload, head.length);
  body.set(tail, head.length + payload.length);
  return body.buffer;
}

/** 文件名只保留可打印 ASCII，缺扩展名时按 MIME 补；服务端按扩展名判断图片格式。 */
function safeFileName(name: string, contentType: string): string {
  let out = name.replace(/[^\x20-\x7E]/g, '_').replace(/["\\]/g, '_').trim();
  if (out.length === 0) {
    out = 'upload';
  }
  if (out.lastIndexOf('.') <= 0) {
    const lower = contentType.toLowerCase();
    const ext = lower.indexOf('png') >= 0 ? '.png'
      : lower.indexOf('webp') >= 0 ? '.webp'
        : lower.indexOf('gif') >= 0 ? '.gif' : '.jpg';
    out += ext;
  }
  return out;
}

export const Api: ApiClient = new ApiClient();
