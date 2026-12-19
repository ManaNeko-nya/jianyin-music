import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export enum ThemeMode {
  System = 'System',
  Light = 'Light',
  Dark = 'Dark',
}

export enum LanguageMode {
  System = 'System',
  Chinese = 'Chinese',
  English = 'English',
}

/** 播放页与小窗的封面取色方式。 */
export enum CoverColorMode {
  Average = 'Average',
  Vivid = 'Vivid',
}

/** 连接服务器时优先使用的地址族。 */
export enum IpPreference {
  Auto = 'Auto',
  Ipv4 = 'Ipv4',
  Ipv6 = 'Ipv6',
}

export function ipPreferenceLabel(pref: IpPreference): string {
  switch (pref) {
    case IpPreference.Ipv4:
      return 'IPv4';
    case IpPreference.Ipv6:
      return 'IPv6';
    default:
      return '两者都要';
  }
}

/** 兜底 DNS 预设：系统域名解析失败时用来查服务器地址。 */
export class DnsPreset {
  readonly name: string;
  readonly endpoint: string;
  readonly servers: string[];

  constructor(name: string, endpoint: string, servers: string[]) {
    this.name = name;
    this.endpoint = endpoint;
    this.servers = servers;
  }
}

export const DNS_PRESETS: DnsPreset[] = [
  new DnsPreset('阿里 DNS', 'https://dns.alidns.com/resolve', ['223.5.5.5', '223.6.6.6']),
  new DnsPreset('腾讯 DNS', 'https://doh.pub/dns-query', ['119.29.29.29', '182.254.116.116']),
];

export const DEFAULT_DOH_ENDPOINT: string = DNS_PRESETS[0].endpoint;
export const DEFAULT_DNS_SERVERS: string[] = DNS_PRESETS[0].servers;

/** 解析用户填写的兜底 DNS 列表：逗号、分号、空格都可以当分隔符。 */
export function splitDnsServers(raw: string): string[] {
  const parts = raw.replace(/，/g, ',').replace(/；/g, ';').split(/[,;\s]+/);
  const list: string[] = [];
  for (const part of parts) {
    const value = part.trim();
    if (value.length > 0) {
      list.push(value);
    }
  }
  return list;
}

export function coverColorModeLabel(mode: CoverColorMode): string {
  switch (mode) {
    case CoverColorMode.Average:
      return '平均色';
    default:
      return '鲜艳色';
  }
}

export function coverColorModeDescription(mode: CoverColorMode): string {
  switch (mode) {
    case CoverColorMode.Average:
      return '整张封面的平均值，颜色更柔和';
    default:
      return '提取封面最鲜明的颜色，底色更有辨识度';
  }
}

export function languageModeLabel(mode: LanguageMode): string {
  switch (mode) {
    case LanguageMode.Chinese:
      return '中文';
    case LanguageMode.English:
      return 'English';
    default:
      return '跟随系统';
  }
}

export function languageModeDescription(mode: LanguageMode): string {
  switch (mode) {
    case LanguageMode.Chinese:
      return '始终使用中文';
    case LanguageMode.English:
      return '始终使用英文';
    default:
      return '随系统语言自动切换';
  }
}

export function themeModeLabel(mode: ThemeMode): string {
  switch (mode) {
    case ThemeMode.System:
      return '跟随系统';
    case ThemeMode.Light:
      return '浅色';
    case ThemeMode.Dark:
      return '深色';
  }
}

export function themeModeDescription(mode: ThemeMode): string {
  switch (mode) {
    case ThemeMode.System:
      return '随手机的深色模式自动切换';
    case ThemeMode.Light:
      return '始终使用亮色界面';
    case ThemeMode.Dark:
      return '始终使用暗色界面';
  }
}

/** 全局应用设置（等价于安卓端 AppSettings 单例 + StateFlow）。 */
/** 播放顺序：顺序播放到队列尾停止，列表循环回到队首，单曲循环重播当前，随机打乱。 */
export enum PlayMode {
  Order = 'Order',
  LoopList = 'LoopList',
  LoopOne = 'LoopOne',
  Shuffle = 'Shuffle',
}

export function playModeLabel(mode: PlayMode): string {
  switch (mode) {
    case PlayMode.Order:
      return '顺序播放';
    case PlayMode.LoopList:
      return '列表循环';
    case PlayMode.LoopOne:
      return '单曲循环';
    case PlayMode.Shuffle:
      return '随机播放';
  }
}

@ObservedV2
export class AppSettingsStore {
  private static readonly KEY_SPEED = 'playback_speed';
  private static readonly KEY_THEME = 'theme_mode';
  private static readonly KEY_PLAY_MODE = 'play_mode';
  private static readonly KEY_LANGUAGE = 'language_mode';
  private static readonly KEY_COVER_COLOR = 'cover_color_mode';
  private static readonly KEY_IP_PREF = 'net_ip_preference';
  private static readonly KEY_DOH_ENDPOINT = 'net_doh_endpoint';
  private static readonly KEY_DNS_SERVERS = 'net_dns_servers';

  private prefs: preferences.Preferences | null = null;

  @Trace speed: number = 1;
  @Trace themeMode: ThemeMode = ThemeMode.System;
  @Trace playMode: PlayMode = PlayMode.Order;
  @Trace languageMode: LanguageMode = LanguageMode.System;
  @Trace coverColorMode: CoverColorMode = CoverColorMode.Vivid;
  @Trace ipPreference: IpPreference = IpPreference.Auto;
  @Trace dohEndpoint: string = DEFAULT_DOH_ENDPOINT;
  @Trace dnsServers: string[] = DEFAULT_DNS_SERVERS.slice(0);

  init(context: common.Context): void {
    this.prefs = preferences.getPreferencesSync(context, { name: 'app_settings' });
    this.speed = this.getFloat(AppSettingsStore.KEY_SPEED, 1);
    this.themeMode = this.parseTheme(this.getString(AppSettingsStore.KEY_THEME, 'System'));
    this.playMode = this.parsePlayMode(this.getString(AppSettingsStore.KEY_PLAY_MODE, 'Order'));
    this.languageMode = this.parseLanguage(this.getString(AppSettingsStore.KEY_LANGUAGE, 'System'));
    this.coverColorMode = this.parseCoverColor(
      this.getString(AppSettingsStore.KEY_COVER_COLOR, CoverColorMode.Vivid));
    this.ipPreference = this.parseIpPreference(
      this.getString(AppSettingsStore.KEY_IP_PREF, IpPreference.Auto));
    this.dohEndpoint = this.getString(AppSettingsStore.KEY_DOH_ENDPOINT, DEFAULT_DOH_ENDPOINT);
    const servers = splitDnsServers(this.getString(AppSettingsStore.KEY_DNS_SERVERS, ''));
    this.dnsServers = servers.length > 0 ? servers : DEFAULT_DNS_SERVERS.slice(0);
  }

  private parseIpPreference(raw: string): IpPreference {
    switch (raw) {
      case IpPreference.Ipv4:
        return IpPreference.Ipv4;
      case IpPreference.Ipv6:
        return IpPreference.Ipv6;
      default:
        return IpPreference.Auto;
    }
  }

  private parseCoverColor(raw: string): CoverColorMode {
    return raw === CoverColorMode.Average ? CoverColorMode.Average : CoverColorMode.Vivid;
  }

  private parseLanguage(raw: string): LanguageMode {
    switch (raw) {
      case 'Chinese':
        return LanguageMode.Chinese;
      case 'English':
        return LanguageMode.English;
      default:
        return LanguageMode.System;
    }
  }

  private parsePlayMode(raw: string): PlayMode {
    switch (raw) {
      case 'LoopList':
        return PlayMode.LoopList;
      case 'LoopOne':
        return PlayMode.LoopOne;
      case 'Shuffle':
        return PlayMode.Shuffle;
      default:
        return PlayMode.Order;
    }
  }

  private parseTheme(raw: string): ThemeMode {
    switch (raw) {
      case 'Light':
        return ThemeMode.Light;
      case 'Dark':
        return ThemeMode.Dark;
      default:
        return ThemeMode.System;
    }
  }

  private getString(key: string, def: string): string {
    if (this.prefs === null) {
      return def;
    }
    try {
      const v = this.prefs.getSync(key, def);
      return typeof v === 'string' ? v : def;
    } catch (err) {
      return def;
    }
  }

  private getFloat(key: string, def: number): number {
    if (this.prefs === null) {
      return def;
    }
    try {
      const v = this.prefs.getSync(key, def);
      return typeof v === 'number' ? v : def;
    } catch (err) {
      return def;
    }
  }

  private putString(key: string, value: string): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flush();
    } catch (err) {
    }
  }

  private putFloat(key: string, value: number): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flush();
    } catch (err) {
    }
  }

  setSpeed(value: number): void {
    const safe = Math.min(Math.max(value, 0.5), 2.5);
    this.speed = safe;
    this.putFloat(AppSettingsStore.KEY_SPEED, safe);
  }

  setThemeMode(mode: ThemeMode): void {
    this.themeMode = mode;
    this.putString(AppSettingsStore.KEY_THEME, mode);
  }

  setPlayMode(mode: PlayMode): void {
    this.playMode = mode;
    this.putString(AppSettingsStore.KEY_PLAY_MODE, mode);
  }

  setLanguageMode(mode: LanguageMode): void {
    this.languageMode = mode;
    this.putString(AppSettingsStore.KEY_LANGUAGE, mode);
  }

  setCoverColorMode(mode: CoverColorMode): void {
    this.coverColorMode = mode;
    this.putString(AppSettingsStore.KEY_COVER_COLOR, mode);
  }

  setIpPreference(pref: IpPreference): void {
    this.ipPreference = pref;
    this.putString(AppSettingsStore.KEY_IP_PREF, pref);
  }

  /** 保存兜底 DNS：端点或服务器列表留空时退回预设值。 */
  setDnsConfig(endpoint: string, servers: string[]): void {
    const trimmed = endpoint.trim();
    this.dohEndpoint = trimmed.length > 0 ? trimmed : DEFAULT_DOH_ENDPOINT;
    this.dnsServers = servers.length > 0 ? servers : DEFAULT_DNS_SERVERS.slice(0);
    this.putString(AppSettingsStore.KEY_DOH_ENDPOINT, this.dohEndpoint);
    this.putString(AppSettingsStore.KEY_DNS_SERVERS, this.dnsServers.join(','));
  }
}

export const AppSettings: AppSettingsStore = new AppSettingsStore();
