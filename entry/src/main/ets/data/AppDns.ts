// @ts-nocheck
// 应用级 DNS 保底。
// 现象：Wi-Fi 网关只下发一个不可用的 DNS 时，系统域名解析失败，接口、封面、播放会一起挂掉；
//      浏览器自带安全 DNS，所以看起来只有本应用不正常。
// 做法：系统解析失败时用公共 DNS（DoH）拿到服务器 IP，写入应用级 DNS 规则，
//      让接口、封面、播放共用同一份解析结果；系统解析正常时不做任何改动。
import { connection, http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IS_HARMONY } from '../platform/BridgeClient';
import { AppSettings, IpPreference } from './AppSettings';

const DOMAIN: number = 0x0000;
const TAG: string = 'JianYinDns';

class AppDnsStore {
  /** 当前网络下已检查过的域名，避免每个请求都重查。 */
  private readyHost: string = '';
  /** 已写入应用级 DNS 规则的域名。 */
  private ruledHosts: string[] = [];
  /** 系统 DNS 解析失败，需要给请求补保底 DNS。 */
  private fallback: boolean = false;
  private running: Promise<void> | null = null;
  private watching: boolean = false;
  /** 必须持有监听对象，否则被回收后网络切换事件就不再回调。 */
  private netConnection: ESObject = null;
  private baseUrlOf: () => string = (): string => '';

  /** 给 http 请求补保底 DNS；系统 DNS 正常时什么都不做。 */
  applyTo(options: ESObject): void {
    if (this.fallback) {
      options.dnsServers = AppSettings.dnsServers.slice(0);
    }
  }

  /** 网络设置里改过兜底 DNS 或 IP 协议后调用：清掉已写入的规则并重新解析。 */
  refresh(): void {
    this.invalidate();
  }

  /** 启动时调用一次：监听网络变化，切换网络后重新解析。 */
  watch(baseUrlOf: () => string): void {
    this.baseUrlOf = baseUrlOf;
    if (!IS_HARMONY || this.watching) {
      return;
    }
    this.watching = true;
    try {
      const netConnection = connection.createNetConnection();
      netConnection.on('netAvailable', (): void => {
        this.invalidate();
      });
      netConnection.on('netLost', (): void => {
        this.invalidate();
      });
      netConnection.register((): void => {
      });
      this.netConnection = netConnection;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'watch failed: %{public}s', String(err));
    }
    this.invalidate();
  }

  /** 每次请求前调用：保证当前服务器域名在本应用内能解析；检查过就直接返回。 */
  async ensure(rawBaseUrl: string, force: boolean = false): Promise<void> {
    const host = hostOf(rawBaseUrl);
    if (!IS_HARMONY || host.length === 0 || isIpLiteral(host)) {
      return;
    }
    if (!force && this.readyHost === host) {
      return;
    }
    if (this.running !== null) {
      try {
        await this.running;
      } catch (err) {
      }
      if (!force && this.readyHost === host) {
        return;
      }
    }
    const task = this.check(host, force);
    this.running = task;
    try {
      await task;
    } finally {
      if (this.running === task) {
        this.running = null;
      }
    }
  }

  /** 请求出现域名解析类失败时清掉检查缓存，下一次请求重新评估；请求本身不重试。 */
  onRequestFailed(error: ESObject): void {
    if (isDnsFailure(error)) {
      this.readyHost = '';
    }
  }

  private invalidate(): void {
    this.readyHost = '';
    this.fallback = false;
    const base = this.baseUrlOf();
    if (base.length > 0) {
      this.ensure(base, true).catch((): void => {
      });
    }
  }

  private async check(host: string, force: boolean): Promise<void> {
    if (force && this.ruledHosts.length > 0) {
      const hosts = this.ruledHosts;
      this.ruledHosts = [];
      for (const ruled of hosts) {
        await this.removeRule(ruled);
      }
    }
    // 以 DoH 的结果为准：系统解析的缓存可能留着早就失效的地址（域名没有 A 记录还在连旧 IPv4），
    // 表现为进程内的请求一直连不上，只能重启应用。
    const ips = await this.resolveByDoh(host);
    if (ips.length > 0) {
      try {
        await connection.addCustomDnsRule(host, ips);
        if (this.ruledHosts.indexOf(host) < 0) {
          this.ruledHosts.push(host);
        }
        hilog.info(DOMAIN, TAG, 'custom dns rule %{public}s -> %{public}s', host, ips.join(','));
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'addCustomDnsRule failed: %{public}s', String(err));
      }
      this.fallback = false;
      this.readyHost = host;
      return;
    }
    if (await this.resolveBySystem(host)) {
      this.fallback = this.ruledHosts.indexOf(host) >= 0;
      this.readyHost = host;
      return;
    }
    hilog.error(DOMAIN, TAG, 'resolve failed: %{public}s', host);
    this.fallback = true;
    this.readyHost = host;
  }

  private async resolveBySystem(host: string): Promise<boolean> {
    try {
      const list: Array<connection.NetAddress> = await connection.getAddressesByName(host);
      return list !== null && list !== undefined && list.length > 0;
    } catch (err) {
      return false;
    }
  }

  private async resolveByDoh(host: string): Promise<string[]> {
    const pref = AppSettings.ipPreference;
    if (pref === IpPreference.Ipv4) {
      return this.queryDoh(host, 'A', 1);
    }
    if (pref === IpPreference.Ipv6) {
      return this.queryDoh(host, 'AAAA', 28);
    }
    const v4 = await this.queryDoh(host, 'A', 1);
    const v6 = await this.queryDoh(host, 'AAAA', 28);
    if (v4.length === 0) {
      return v6;
    }
    if (v6.length === 0) {
      return v4;
    }
    // 双栈域名：设备有可用 IPv6 时优先 IPv6，避免在局域网内去连不可达的公网 IPv4。
    return (await this.hasGlobalIpv6()) ? v6 : v4;
  }

  private async hasGlobalIpv6(): Promise<boolean> {
    try {
      const net = await connection.getDefaultNet();
      const props = await connection.getConnectionProperties(net);
      const links = props.linkAddresses;
      if (links === undefined || links === null) {
        return false;
      }
      for (const link of links) {
        const item = link.address;
        if (item === undefined || item === null || item.address === undefined) {
          continue;
        }
        const address: string = item.address;
        if (item.family === 2 && address.indexOf('fe80') !== 0 && address.indexOf('::1') !== 0) {
          return true;
        }
      }
    } catch (err) {
    }
    return false;
  }

  private async queryDoh(host: string, type: string, wantType: number): Promise<string[]> {
    const client = http.createHttp();
    try {
      const url = `${AppSettings.dohEndpoint}?name=${encodeURIComponent(host)}&type=${type}`;
      const resp = await client.request(url, {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/dns-json' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 3000,
        readTimeout: 3000,
        usingCache: false,
        // 查询端点自身也要靠公共 DNS 解析，否则网关 DNS 坏掉时这里同样查不出去。
        dnsServers: AppSettings.dnsServers.slice(0),
      });
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        return [];
      }
      const text: string = typeof resp.result === 'string' ? resp.result : '';
      const json: ESObject = JSON.parse(text);
      const answers: ESObject[] = json !== null && json !== undefined && json.Answer !== undefined
        ? json.Answer : [];
      const ips: string[] = [];
      for (const item of answers) {
        if (item === null || item === undefined || item.type !== wantType) {
          continue;
        }
        const data: string = typeof item.data === 'string' ? item.data : '';
        if (data.length > 0) {
          ips.push(data);
        }
      }
      return ips;
    } catch (err) {
      return [];
    } finally {
      client.destroy();
    }
  }

  private async removeRule(host: string): Promise<void> {
    try {
      await connection.removeCustomDnsRule(host);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'removeCustomDnsRule failed: %{public}s', String(err));
    }
  }
}

function hostOf(url: string): string {
  const match: RegExpExecArray | null = /^[a-zA-Z]+:\/\/([^/?#]+)/.exec(url);
  if (match === null) {
    return '';
  }
  let authority: string = match[1];
  const at = authority.lastIndexOf('@');
  if (at >= 0) {
    authority = authority.substring(at + 1);
  }
  if (authority.startsWith('[')) {
    const end = authority.indexOf(']');
    return end > 0 ? authority.substring(1, end) : authority;
  }
  const colon = authority.indexOf(':');
  return colon >= 0 ? authority.substring(0, colon) : authority;
}

function isIpLiteral(host: string): boolean {
  if (host.indexOf(':') >= 0) {
    return true;
  }
  return /^\d{1,3}(\.\d{1,3}){3}$/.test(host);
}

/** 2300006 是系统网络栈的“域名无法解析”；部分版本只给文案，所以文案也兜一下。 */
function isDnsFailure(error: ESObject): boolean {
  if (error === null || error === undefined) {
    return false;
  }
  if (Number(error.code) === 2300006) {
    return true;
  }
  const message: string = typeof error.message === 'string' ? error.message.toLowerCase() : '';
  return message.indexOf('resolve') >= 0 || message.indexOf('解析') >= 0;
}

export const AppDns = new AppDnsStore();
