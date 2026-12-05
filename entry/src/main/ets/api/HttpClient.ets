/**
 * 轻量 HTTP 封装（为后续抓取教务系统网页做准备）
 *
 * 参考 HiXD (github.com/PollenWang6/HiXD) 的 HttpUtil 思路：
 *  - HarmonyOS NETSTACK 自动跟随 302 时，中间每个重定向响应的 Set-Cookie
 *    都通过 on('headersReceive') 事件先回调。这里逐个收集并保存，
 *    避免"只在最终响应读一次 header"导致登录成功后（302 链中下发的
 *    JSESSIONID）丢失会话 Cookie —— 这是登录后查询失败的最大根因。
 *  - 手动维护会话 Cookie，登录后带上，保证课表/成绩/考试等接口可用。
 */
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { AppState } from '../common/AppState';
import { LogStore } from '../common/LogStore';

export interface HttpResult {
  code: number;
  body: string;
  cookie: string;
}

/** 二进制响应结果（导出 Excel 等）：data 为空表示失败，code/body 用于诊断 */
export interface BinaryResult {
  data: ArrayBuffer | null;
  code: number;
  body: string;
}

export class HttpClient {
  /** 教务系统根地址（不含 /jwglxt，各接口路径已自带）。接入学校真实教务系统时改这里。 */
  static baseUrl: string = 'https://jwxt.usx.edu.cn';
  /** 会话 Cookie */
  private static cookie: string = '';
  /** 功能浏览模式（USE_MOCK）下短路所有网络请求，避免意外访问真实接口 */
  private static offlineMode: boolean = false;
  /** 会话过期自动续期回调（由 JwApi 注册，避免 HttpClient 依赖 JwApi 的循环引用）。
   *  返回 true 表示会话已恢复，可重试原请求。 */
  private static sessionRecovery: (() => Promise<boolean>) | null = null;
  /** 注册会话过期续期回调（JwApi 在模块初始化时调用一次） */
  static setSessionRecovery(fn: () => Promise<boolean>): void {
    HttpClient.sessionRecovery = fn;
  }
  /** 共享的续期任务：refreshAll 并行多请求同时过期时，只续期一次，其余请求一起等待，
   *  避免"第一个续期中、其余跳过续期直接返回登录页"导致部分接口仍解析失败。 */
  private static recoveryPromise: Promise<boolean> | null = null;
  /** 设置离线模式（功能浏览模式启用，HttpClient 所有请求直接返回空结果） */
  static setOfflineMode(value: boolean): void {
    HttpClient.offlineMode = value;
  }

  /** 设置请求会话 Cookie（登录成功后保存，供后续接口携带） */
  static setCookie(value: string): void {
    HttpClient.cookie = value;
  }

  /** 读取当前会话 Cookie */
  static getCookie(): string {
    return HttpClient.cookie;
  }

  /** 清空会话 Cookie（退出登录时调用） */
  static clearCookie(): void {
    HttpClient.cookie = '';
  }

  private static buildHeader(extra: Record<string, string>): Record<string, string> {
    const header: Record<string, string> = {};
    header['User-Agent'] = 'Mozilla/5.0 (Linux; HarmonyOS) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36';
    header['Accept'] = 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8';
    if (HttpClient.cookie.length > 0) {
      header['Cookie'] = HttpClient.cookie;
    }
    const keys: string[] = Object.keys(extra);
    for (let i = 0; i < keys.length; i++) {
      header[keys[i]] = extra[keys[i]];
    }
    return header;
  }

  /**
   * 从 Set-Cookie 响应头解析出 key=value 片段。
   * 多条 cookie 以逗号分隔，但 cookie 值里也可能含逗号，
   * 用"逗号后紧跟非空 key=value"的正则边界分割（参考 HiXD saveResponseCookies）。
   */
  private static parseSetCookies(raw: string): string {
    if (raw.length === 0) {
      return '';
    }
    const pairs: string[] = [];
    // 按 ", key=" 边界分割多条 Set-Cookie
    const parts: string[] = raw.split(/,(?=\s*[^,;=]+=)/);
    for (let i = 0; i < parts.length; i++) {
      const seg: string = parts[i].split(';')[0].trim();
      if (seg.indexOf('=') > 0) {
        pairs.push(seg);
      }
    }
    return pairs.join('; ');
  }

  /** 把新收到的 cookie 合并进会话（同名覆盖），返回合并后的完整 cookie */
  private static mergeCookies(setCookieHeader: string): string {
    if (setCookieHeader.length === 0) {
      return HttpClient.cookie;
    }
    const fresh: string = HttpClient.parseSetCookies(setCookieHeader);
    if (fresh.length === 0) {
      return HttpClient.cookie;
    }
    // 合并：已有 cookie 保留，新 cookie 同名覆盖
    const map: Record<string, string> = {};
    const existing: string[] = HttpClient.cookie.split(';');
    for (let i = 0; i < existing.length; i++) {
      const kv: string = existing[i].trim();
      const eq: number = kv.indexOf('=');
      if (eq > 0) {
        map[kv.substring(0, eq)] = kv.substring(eq + 1);
      }
    }
    const freshPairs: string[] = fresh.split(';');
    for (let i = 0; i < freshPairs.length; i++) {
      const kv: string = freshPairs[i].trim();
      const eq: number = kv.indexOf('=');
      if (eq > 0) {
        map[kv.substring(0, eq)] = kv.substring(eq + 1);
      }
    }
    const keys: string[] = Object.keys(map);
    const out: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      out.push(`${keys[i]}=${map[keys[i]]}`);
    }
    HttpClient.cookie = out.join('; ');
    return HttpClient.cookie;
  }

  /**
   * 判断响应是否为"会话过期被踢回登录页"：HTTP 200 但响应体是登录页 HTML。
   * 教务接口会话失效时服务端不返回 401，而是 200 + 登录页面，客户端当 JSON 解析就报
   * "SyntaxError Invalid Token"，表现为"刷新失败/日历刷不出来"。据此识别并自动续期。
   */
  private static isLoginPageHtml(body: string): boolean {
    if (body.length === 0) {
      return false;
    }
    // 登录页 HTML 可能很大（实测约 31 万字符，login.js 在近 2 万字符处），取前 3 万足够覆盖特征；
    // 正常数据接口返回 JSON，不会含 <html + "教学管理信息服务平台" 组合，据此判定不会误伤。
    const head: string = body.substring(0, 30000);
    return head.indexOf('login_slogin') >= 0 || head.indexOf('/cas/login') >= 0 ||
      head.indexOf('login.js') >= 0 || (head.indexOf('<html') >= 0 && head.indexOf('教学管理信息服务平台') >= 0);
  }

  private static async request(url: string, method: http.RequestMethod, body: string,
    extraHeader: Record<string, string>, retried: boolean = false): Promise<HttpResult> {
    // 功能浏览模式默认断网；隐藏调试模式（AppState.debugNetwork）开启后允许联网
    if (HttpClient.offlineMode && !AppState.debugNetwork) {
      return { code: 0, body: '', cookie: HttpClient.cookie };
    }
    const t0: number = Date.now();
    const client: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: method,
        header: HttpClient.buildHeader(extraHeader),
        extraData: body,
        connectTimeout: 15000,
        readTimeout: 20000,
        expectDataType: http.HttpDataType.STRING
      };
      // 关键：拦截重定向链上每个响应的 Set-Cookie，立即合并进会话。
      // HarmonyOS 自动跟随 302 时，登录成功的 JSESSIONID 正是在重定向
      // 响应头里下发，若不在此收集，最终 response.header 里会丢失。
      client.on('headersReceive', (header: Object) => {
        try {
          const hdr: Record<string, Object> = header as Record<string, Object>;
          const sc: Object | undefined = hdr['set-cookie'] ?? hdr['Set-Cookie'];
          if (sc !== undefined) {
            HttpClient.mergeCookies(String(sc));
          }
        } catch (e) {
          // 单次拦截失败不影响请求
        }
      });
      const response: http.HttpResponse = await client.request(url, options);
      let text: string = '';
      if (typeof response.result === 'string') {
        text = response.result as string;
      } else {
        text = JSON.stringify(response.result);
      }
      const cost: number = Date.now() - t0;
      // 日志调试：对齐开发者工具网络面板——URL / Method / 状态 / 请求头 / 响应头 / 耗时 / 响应片段
      const reqHeaders: Record<string, string> = HttpClient.buildHeader(extraHeader);
      LogStore.logNet('网络', '请求', '成功',
        {
          method: HttpClient.methodName(method),
          url: url,
          status: `${response.responseCode}`,
          cost: `${cost}ms`,
          reqHeaders: LogStore.reqHeaderSummary(reqHeaders),
          respHeaders: LogStore.respHeaderSummary(response.header as Object),
          body: text
        });
      // 会话过期自动续期：HTTP 200 但响应是登录页 HTML → 用 CASTGC 静默换取新会话，重试一次。
      // 仅在非续期流程、已注册回调、且是教务数据请求（/jwglxt 下非 login 接口）时触发。
      const isLoginHtml: boolean = response.responseCode === 200 && HttpClient.isLoginPageHtml(text);
      const isDataApi: boolean = url.indexOf('/jwglxt/') >= 0 && url.indexOf('login') < 0;
      const recovery: (() => Promise<boolean>) | null = HttpClient.sessionRecovery;
      if (isLoginHtml && isDataApi && !retried && recovery !== null) {
        LogStore.log('会话', '过期', '检测到登录页', `重试前: ${url.substring(url.indexOf('/jwglxt'))}`);
        // 并发共享同一次续期：多个请求同时过期时只创建一个续期任务
        if (HttpClient.recoveryPromise === null) {
          HttpClient.recoveryPromise = recovery()
            .then((ok: boolean): boolean => ok)
            .catch((e: Error): boolean => false);
        }
        const recovered: boolean = await HttpClient.recoveryPromise;
        HttpClient.recoveryPromise = null;
        if (recovered) {
          AppState.sessionExpired = false;
          LogStore.log('会话', '续期', '成功', '已用 CASTGC 换取新会话，重发原请求');
          return await HttpClient.request(url, method, body, extraHeader, true);
        }
        // 票据失效，自动续期救不回来：置位让首页弹"登录已过期"提示（而非误导性的网络错误）
        AppState.sessionExpired = true;
        LogStore.log('会话', '续期', '失败', 'CASTGC 失效，已标记会话过期，等待首页引导重登');
      }
      return { code: response.responseCode as number, body: text, cookie: HttpClient.cookie };
    } catch (e) {
      const cost: number = Date.now() - t0;
      // 日志调试：增强网络异常诊断——区分超时类型、记录网络模式与超时配置，便于定位"无法登录/无数据"根因
      const errCode: string = String((e as Record<string, Object>)['code'] ?? '');
      const errMsg: string = String((e as Record<string, Object>)['message'] ?? '');
      // 2300028=Operation timeout（连接/读取超时）；2300006/2300007=网络不可达；2300041=DNS 解析失败
      let errKind: string = '网络异常';
      if (errCode === '2300028') {
        errKind = '请求超时（连接或读取超时，20s）——多为网络不通/网关拦截/服务器慢';
      } else if (errCode === '2300006' || errCode === '2300007') {
        errKind = '网络不可达（无网络/网络被禁用）';
      } else if (errCode === '2300041') {
        errKind = 'DNS 解析失败（域名无法解析）';
      }
      const netMode: string = HttpClient.offlineMode ?
        (AppState.debugNetwork ? '功能浏览-调试联网' : '功能浏览-断网') : '真实联网';
      LogStore.logNet('网络', '请求', '异常',
        {
          method: HttpClient.methodName(method),
          url: url,
          status: '',
          cost: `${cost}ms`,
          error: `${errKind}（${errCode} ${errMsg}）`,
          detail: `网络模式=${netMode} 超时配置=connect 15s/read 20s 服务器=${url.indexOf('://') >= 0 ? HttpClient.hostOf(url) : '同域'}`
        });
      throw e as Error;
    } finally {
      client.destroy();
    }
  }

  /** 提取 URL 的 host（日志诊断用） */
  static hostOf(url: string): string {
    const idx: number = url.indexOf('://');
    if (idx < 0) {
      return url;
    }
    const rest: string = url.substring(idx + 3);
    const slash: number = rest.indexOf('/');
    return slash >= 0 ? rest.substring(0, slash) : rest;
  }

  /** RequestMethod → 名称（日志用） */
  static methodName(m: http.RequestMethod): string {
    if (m === http.RequestMethod.GET) {
      return 'GET';
    }
    if (m === http.RequestMethod.POST) {
      return 'POST';
    }
    if (m === http.RequestMethod.PUT) {
      return 'PUT';
    }
    if (m === http.RequestMethod.DELETE) {
      return 'DELETE';
    }
    return 'OTHER';
  }

  /** 发送 GET 请求，返回响应 JSON 与状态码 */
  static get(path: string): Promise<HttpResult> {
    const url: string = path.startsWith('http') ? path : `${HttpClient.baseUrl}${path}`;
    return HttpClient.request(url, http.RequestMethod.GET, '', {});
  }

  /**
   * 拉取图片（验证码）并返回 base64（不含 data: 前缀）。
   * 验证码图片与会话 Cookie 绑定，这里复用同一会话，确保用户输入的验证码与服务端一致。
   * 失败时返回空字符串。
   */
  static async getImageBase64(path: string): Promise<string> {
    if (HttpClient.offlineMode && !AppState.debugNetwork) {
      return '';
    }
    const url: string = path.startsWith('http') ? path : `${HttpClient.baseUrl}${path}`;
    const client: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: HttpClient.buildHeader({ 'Accept': 'image/png,image/jpeg,image/*' }),
        connectTimeout: 15000,
        readTimeout: 20000,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      client.on('headersReceive', (header: Object) => {
        try {
          const hdr: Record<string, Object> = header as Record<string, Object>;
          const sc: Object | undefined = hdr['set-cookie'] ?? hdr['Set-Cookie'];
          if (sc !== undefined) {
            HttpClient.mergeCookies(String(sc));
          }
        } catch (e) {
          // ignore
        }
      });
      const response: http.HttpResponse = await client.request(url, options);
      if (response.responseCode === 200 && response.result instanceof ArrayBuffer) {
        const buf: ArrayBuffer = response.result as ArrayBuffer;
        const bytes: Uint8Array = new Uint8Array(buf);
        return new util.Base64Helper().encodeToString(bytes);
      }
    } catch (e) {
      // 验证码获取失败时返回空串，由上层决定是否提示
    } finally {
      client.destroy();
    }
    return '';
  }

  /** 表单提交，教务系统登录基本都用这个 */
  static postForm(path: string, form: Record<string, string>): Promise<HttpResult> {
    return HttpClient.postFormExtra(path, form, {});
  }

  /** 表单提交（可附加自定义请求头，如 X-Requested-With 等） */
  static postFormExtra(path: string, form: Record<string, string>,
    extraHeader: Record<string, string>): Promise<HttpResult> {
    const url: string = path.startsWith('http') ? path : `${HttpClient.baseUrl}${path}`;
    // 日志调试：记录脱敏表单参数（密码/账号打码），便于复现请求
    LogStore.logNet('网络', '表单', '提交',
      {
        method: 'POST',
        url: url,
        params: LogStore.paramsSummary(form, ['mm', 'yhm', 'password'])
      });
    const keys: string[] = Object.keys(form);
    const parts: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      parts.push(`${encodeURIComponent(keys[i])}=${encodeURIComponent(form[keys[i]])}`);
    }
    const header: Record<string, string> = {};
    header['Content-Type'] = 'application/x-www-form-urlencoded';
    const extraKeys: string[] = Object.keys(extraHeader);
    for (let i = 0; i < extraKeys.length; i++) {
      header[extraKeys[i]] = extraHeader[extraKeys[i]];
    }
    return HttpClient.request(url, http.RequestMethod.POST, parts.join('&'), header);
  }

  /**
   * 表单提交，返回二进制（ArrayBuffer）响应（导出 Excel 等）。
   * 失败时 data 为 null，code/body 提供诊断（body 截断前 600 字符）。
   */
  static async postFormBinary(path: string, form: Record<string, string>,
    extraHeader: Record<string, string>): Promise<BinaryResult> {
    const fail: BinaryResult = { data: null, code: 0, body: '' };
    if (HttpClient.offlineMode && !AppState.debugNetwork) {
      return fail;
    }
    const url: string = path.startsWith('http') ? path : `${HttpClient.baseUrl}${path}`;
    const keys: string[] = Object.keys(form);
    const parts: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      parts.push(`${encodeURIComponent(keys[i])}=${encodeURIComponent(form[keys[i]])}`);
    }
    const header: Record<string, string> = {};
    header['Content-Type'] = 'application/x-www-form-urlencoded';
    const extraKeys: string[] = Object.keys(extraHeader);
    for (let i = 0; i < extraKeys.length; i++) {
      header[extraKeys[i]] = extraHeader[extraKeys[i]];
    }
    const client: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: HttpClient.buildHeader(header),
        extraData: parts.join('&'),
        connectTimeout: 15000,
        // 导出 Excel 等二进制接口可能较慢，放宽读取超时避免大数据量时误判失败
        readTimeout: 60000,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      client.on('headersReceive', (h: Object) => {
        try {
          const hdr: Record<string, Object> = h as Record<string, Object>;
          const sc: Object | undefined = hdr['set-cookie'] ?? hdr['Set-Cookie'];
          if (sc !== undefined) {
            HttpClient.mergeCookies(String(sc));
          }
        } catch (e) {
          // ignore
        }
      });
      const t0bin: number = Date.now();
      const response: http.HttpResponse = await client.request(url, options);
      const code: number = response.responseCode as number;
      if (code === 200 && response.result instanceof ArrayBuffer) {
        // 日志调试：记录二进制请求成功（导出 xlsx 是否真正下载到数据）
        try {
          const arr: ArrayBuffer = response.result as ArrayBuffer;
          LogStore.logNet('网络', '二进制', '成功',
            {
              method: 'POST',
              url: url,
              status: `${code}`,
              cost: `${Date.now() - t0bin}ms`,
              body: `xlsx ${arr.byteLength} bytes`
            });
        } catch (e) {
          // ignore
        }
        return { data: response.result as ArrayBuffer, code: code, body: '' };
      }
      // 失败：非 200 或 result 不是二进制（如被重定向到登录页返回 HTML）
      let diag: string = '';
      if (typeof response.result === 'string') {
        diag = (response.result as string).substring(0, 600);
      }
      // 日志调试：记录二进制请求失败的状态码与响应片段（导出 Excel 失败时用于定位网关/会话问题）
      try {
        LogStore.logNet('网络', '二进制', '失败',
          {
            method: 'POST',
            url: url,
            status: `${code}`,
            cost: `${Date.now() - t0bin}ms`,
            body: diag.length > 0 ? diag : '(非文本响应/无响应体)'
          });
      } catch (e) {
        // ignore
      }
      return { data: null, code: code, body: diag };
    } catch (e) {
      return fail;
    } finally {
      client.destroy();
    }
  }
}
