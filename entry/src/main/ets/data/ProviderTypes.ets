/** 内置协议标识：开放字符串，新增协议不再改联合类型。 */
export type ProviderKind = string;

export const PROVIDER_JIANYIN: ProviderKind = 'jianyin';
export const PROVIDER_SUBSONIC: ProviderKind = 'subsonic';

/**
 * 协议声明支持的功能集合：未声明的能力一律按 false 处理，协议只声明自己拥有的功能。
 * 页面只读取这些布尔值，不按协议 kind 判断。
 */
export interface ProviderCapabilityConfig {
  /** 是否支持账户登录（含登录页、游客模式、个人入口）；false 时引导跳过登录，我的页不显示个人入口。 */
  login?: boolean;
  comments?: boolean;
  register?: boolean;
  guest?: boolean;
  playlistReorder?: boolean;
  playlistWrite?: boolean;
  playlists?: boolean;
  lyrics?: boolean;
  account?: boolean;
  profileEdit?: boolean;
  avatarUpload?: boolean;
  changePassword?: boolean;
  search?: boolean;
  /** 是否提供专辑列表与专辑详情（含从曲库元数据聚合出的本地专辑）。 */
  albums?: boolean;
  /** 是否提供艺人详情与艺人曲目（含从曲库元数据聚合出的本地艺人）。 */
  artists?: boolean;
}

export class ProviderCapabilities {
  readonly login: boolean;
  readonly comments: boolean;
  readonly register: boolean;
  readonly guest: boolean;
  readonly playlistReorder: boolean;
  readonly playlistWrite: boolean;
  readonly playlists: boolean;
  readonly lyrics: boolean;
  readonly account: boolean;
  readonly profileEdit: boolean;
  readonly avatarUpload: boolean;
  readonly changePassword: boolean;
  readonly search: boolean;
  readonly albums: boolean;
  readonly artists: boolean;

  constructor(config: ProviderCapabilityConfig) {
    this.login = config.login === true;
    this.comments = config.comments === true;
    this.register = config.register === true;
    this.guest = config.guest === true;
    this.playlistReorder = config.playlistReorder === true;
    this.playlistWrite = config.playlistWrite === true;
    this.playlists = config.playlists === true;
    this.lyrics = config.lyrics === true;
    this.account = config.account === true;
    this.profileEdit = config.profileEdit === true;
    this.avatarUpload = config.avatarUpload === true;
    this.changePassword = config.changePassword === true;
    this.search = config.search === true;
    this.albums = config.albums === true;
    this.artists = config.artists === true;
  }
}

export type FieldType = 'text' | 'password' | 'number';

/** 协议声明的配置/登录字段；通用表单按此渲染，不为单个协议写布局。 */
export class FieldSchema {
  readonly key: string;
  readonly label: string;
  readonly type: FieldType;
  readonly required: boolean;
  readonly placeholder: string;
  readonly hint: string;
  readonly defaultValue: string;
  /** 该字段按所属协议的地址规则归一化（服务器地址变量声明为 true）。 */
  readonly normalizeBase: boolean;

  constructor(key: string, label: string, type: FieldType = 'text', required: boolean = true,
    placeholder: string = '', hint: string = '', defaultValue: string = '',
    normalizeBase: boolean = false) {
    this.key = key;
    this.label = label;
    this.type = type;
    this.required = required;
    this.placeholder = placeholder;
    this.hint = hint;
    this.defaultValue = defaultValue;
    this.normalizeBase = normalizeBase;
  }
}

/** 服务器地址归一化规则：地址规则随协议声明，会话层不再按协议名写分支。 */
export class BaseUrlRules {
  readonly defaultPortForIpv4: number;
  readonly trimSuffixes: string[];
  readonly defaultBase: string;

  constructor(defaultPortForIpv4: number = 0, trimSuffixes: string[] = [],
    defaultBase: string = '') {
    this.defaultPortForIpv4 = defaultPortForIpv4;
    this.trimSuffixes = trimSuffixes;
    this.defaultBase = defaultBase;
  }
}

export function normalizeBaseWithRules(raw: string, rules: BaseUrlRules): string {
  // 全角字符转半角并去掉所有空格（与旧版行为一致）。
  const chars: string[] = [];
  for (const ch of raw.trim()) {
    const code = ch.charCodeAt(0);
    if (code >= 0xFF01 && code <= 0xFF5E) {
      chars.push(String.fromCharCode(code - 0xFEE0));
    } else {
      chars.push(ch);
    }
  }
  let value = chars.join('').split(' ').join('');
  if (value.length === 0) {
    return rules.defaultBase;
  }
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    value = `http://${value}`;
  }
  const schemeEnd = value.indexOf('://') + 3;
  if (schemeEnd <= 3 || schemeEnd >= value.length) {
    return rules.defaultBase;
  }
  const rest = value.substring(schemeEnd);
  const slash = rest.indexOf('/');
  let authority = slash >= 0 ? rest.substring(0, slash) : rest;
  const tail = slash >= 0 ? rest.substring(slash) : '';
  if (rules.defaultPortForIpv4 > 0 && value.startsWith('http://') &&
    /^\d{1,3}(\.\d{1,3}){3}$/.test(authority)) {
    authority += `:${rules.defaultPortForIpv4}`;
  }
  value = value.substring(0, schemeEnd) + authority + tail;
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  for (const suffix of rules.trimSuffixes) {
    if (suffix.length > 0 && value.endsWith(suffix)) {
      value = value.substring(0, value.length - suffix.length);
    }
  }
  return value;
}

/** 内置协议描述符：展示名、能力、设置/登录字段与地址规则全部声明在这里。 */
export class ProviderDescriptor {
  readonly kind: ProviderKind;
  readonly label: string;
  readonly description: string;
  readonly capabilities: ProviderCapabilities;
  readonly configFields: FieldSchema[];
  readonly loginFields: FieldSchema[];
  readonly registerFields: FieldSchema[];
  readonly baseRules: BaseUrlRules;

  constructor(kind: ProviderKind, label: string, description: string,
    capabilities: ProviderCapabilities, configFields: FieldSchema[],
    loginFields: FieldSchema[], registerFields: FieldSchema[],
    baseRules: BaseUrlRules = new BaseUrlRules()) {
    this.kind = kind;
    this.label = label;
    this.description = description;
    this.capabilities = capabilities;
    this.configFields = configFields;
    this.loginFields = loginFields;
    this.registerFields = registerFields;
    this.baseRules = baseRules;
  }

  normalizeBase(raw: string): string {
    return normalizeBaseWithRules(raw, this.baseRules);
  }

  hasConfigField(key: string): boolean {
    for (const field of this.configFields) {
      if (field.key === key) {
        return true;
      }
    }
    return false;
  }
}
