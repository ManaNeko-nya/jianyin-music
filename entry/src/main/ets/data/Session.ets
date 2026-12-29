import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { JObj, parseJson, parseJsonArray, jObjAt, jStr, jBool } from './Json';
import { ProviderKind, PROVIDER_JIANYIN, PROVIDER_SUBSONIC } from './ProviderTypes';

export class User {
  readonly id: string;
  readonly username: string;
  readonly nickname: string;
  readonly avatarUrl: string;
  readonly role: string;

  constructor(id: string, username: string, nickname: string, avatarUrl: string, role: string) {
    this.id = id;
    this.username = username;
    this.nickname = nickname;
    this.avatarUrl = avatarUrl;
    this.role = role;
  }

  get displayName(): string {
    return this.nickname.length > 0 ? this.nickname : this.username;
  }

  static from(json: JObj | null): User | null {
    if (json === null) {
      return null;
    }
    return new User(
      jStr(json, 'id'),
      jStr(json, 'username'),
      jStr(json, 'nickname', jStr(json, 'username')),
      jStr(json, 'avatar_url'),
      jStr(json, 'role', 'user'),
    );
  }

  toJson(): string {
    const obj: Record<string, Object> = {
      'id': this.id,
      'username': this.username,
      'nickname': this.nickname,
      'avatar_url': this.avatarUrl,
      'role': this.role,
    };
    return JSON.stringify(obj);
  }
}

/** 本机缓存的登录：只存服务类型、服务器与用户名，供登录页快捷填充，不含令牌。 */
export class SavedLogin {
  readonly kind: ProviderKind;
  readonly baseUrl: string;
  readonly username: string;
  readonly nickname: string;

  constructor(kind: ProviderKind, baseUrl: string, username: string, nickname: string) {
    this.kind = kind;
    this.baseUrl = baseUrl;
    this.username = username;
    this.nickname = nickname;
  }

  get key(): string {
    return `${this.kind}|${this.baseUrl}|${this.username}`;
  }

  get host(): string {
    if (this.baseUrl.length === 0) {
      return this.kind;
    }
    try {
      const idx = this.baseUrl.indexOf('://');
      const after = idx >= 0 ? this.baseUrl.substring(idx + 3) : this.baseUrl;
      const trimmed = after.replace(/\/+$/, '');
      return trimmed.length > 0 ? trimmed : this.baseUrl;
    } catch (err) {
      return this.baseUrl;
    }
  }
}

/**
 * 全局会话：只负责当前生效协议、通用配置读写、不透明凭证存取与登录身份状态。
 * 凭证内容的结构由各协议自己的 auth 模块解释；Session 不再认识任何协议专属字段。
 * @ObservedV2 让 user / dataVersion 等变化自动刷新观察它的 UI。
 */
@ObservedV2
export class SessionStore {
  private static readonly KEY_PROVIDER = 'provider_kind';
  private static readonly KEY_ONBOARDING = 'onboarding_done';
  private static readonly KEY_ACCOUNTS = 'accounts';
  private static readonly KEY_CONFIG_PREFIX = 'provider_config_';
  private static readonly KEY_AUTH_PREFIX = 'provider_auth_';
  private static readonly KEY_IDENTITY_PREFIX = 'provider_identity_';

  private prefs: preferences.Preferences | null = null;

  @Trace user: User | null = null;
  @Trace savedLogins: SavedLogin[] = [];
  @Trace providerKind: ProviderKind = '';
  @Trace guestMode: boolean = false;
  @Trace loggedIn: boolean = false;
  /** 当前协议配置里的服务器地址缓存，供界面与网络层直接读取。 */
  @Trace activeBaseUrl: string = '';
  /** 登录/登出/资料变化时自增，根页面据此重建数据视图模型。 */
  @Trace dataVersion: number = 0;
  /** 是否已完成首次引导（含隐私协议确认）。 */
  @Trace onboardingDone: boolean = false;

  init(context: common.Context): void {
    this.prefs = preferences.getPreferencesSync(context, { name: 'music_session' });
    this.migrateLegacy();
    this.onboardingDone = this.getString(SessionStore.KEY_ONBOARDING, '') === 'true';
    this.savedLogins = this.parseLogins(this.getString(SessionStore.KEY_ACCOUNTS, ''));
    this.providerKind = this.getString(SessionStore.KEY_PROVIDER, '');
    if (this.providerKind.length > 0) {
      this.loadIdentityFor(this.providerKind);
      this.activeBaseUrl = this.baseUrlFor(this.providerKind);
    } else {
      this.user = null;
      this.loggedIn = false;
      this.guestMode = false;
      this.activeBaseUrl = '';
    }
  }

  // ---- 协议与配置 ----

  hasProvider(): boolean {
    return this.providerKind.length > 0;
  }

  /** 持久化并加载目标协议；仅由首次引导或“切换协议刷新”流程调用。 */
  selectProvider(kind: ProviderKind): void {
    this.providerKind = kind;
    this.putString(SessionStore.KEY_PROVIDER, kind);
    this.loadIdentityFor(kind);
    this.activeBaseUrl = this.baseUrlFor(kind);
  }

  completeOnboarding(): void {
    this.onboardingDone = true;
    this.putString(SessionStore.KEY_ONBOARDING, 'true');
  }

  private configKey(kind: ProviderKind, key: string): string {
    return `${SessionStore.KEY_CONFIG_PREFIX}${kind}:${key}`;
  }

  private authKey(kind: ProviderKind): string {
    return `${SessionStore.KEY_AUTH_PREFIX}${kind}`;
  }

  private identityKey(kind: ProviderKind): string {
    return `${SessionStore.KEY_IDENTITY_PREFIX}${kind}`;
  }

  getConfigValue(kind: ProviderKind, key: string): string {
    return this.getString(this.configKey(kind, key), '');
  }

  setConfigValue(kind: ProviderKind, key: string, value: string): void {
    this.putString(this.configKey(kind, key), value);
    if (kind === this.providerKind && key === 'server') {
      this.activeBaseUrl = value;
    }
  }

  get baseUrl(): string {
    return this.activeBaseUrl;
  }

  baseUrlFor(kind: ProviderKind): string {
    return this.getConfigValue(kind, 'server');
  }

  setBaseUrl(raw: string): void {
    if (this.providerKind.length === 0) {
      return;
    }
    this.putString(this.configKey(this.providerKind, 'server'), raw);
    this.activeBaseUrl = raw;
  }

  mediaUrl(path: string | null): string {
    if (path === null || path.length === 0) {
      return '';
    }
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    return this.baseUrl + (path.startsWith('/') ? path : `/${path}`);
  }

  // ---- 协议不透明凭证：内容与生命周期由协议自己的 auth 模块负责 ----

  getAuthBlob(kind: ProviderKind): string {
    return this.getString(this.authKey(kind), '');
  }

  setAuthBlob(kind: ProviderKind, raw: string): void {
    this.putString(this.authKey(kind), raw);
  }

  // ---- 登录身份（通用 UI 状态；由协议 auth 模块在登录/登出/游客/恢复时更新） ----

  private loadIdentityFor(kind: ProviderKind): void {
    const parsed = parseJson(this.getString(this.identityKey(kind), ''));
    if (parsed !== null) {
      const guest = jBool(parsed, 'guest', false);
      this.guestMode = guest;
      this.loggedIn = !guest && jBool(parsed, 'loggedIn', false);
      this.user = guest ? null : this.parseUser(jStr(parsed, 'user', ''));
      return;
    }
    // 兼容上一版会话格式：凭证 JSON 里同时带有 user/guest 字段，没有独立 identity。
    const legacyAuth = parseJson(this.getString(this.authKey(kind), ''));
    if (legacyAuth !== null && (!this.isNullField(legacyAuth, 'user') || !this.isNullField(legacyAuth, 'guest'))) {
      const guest = jBool(legacyAuth, 'guest', false);
      const user = guest ? null : this.parseUser(jStr(legacyAuth, 'user', ''));
      const hasCredential = jStr(legacyAuth, 'access', '').length > 0 ||
        jStr(legacyAuth, 'refresh', '').length > 0 ||
        (jStr(legacyAuth, 'username', '').length > 0 && jStr(legacyAuth, 'token', '').length > 0);
      this.guestMode = guest;
      this.loggedIn = !guest && hasCredential;
      this.user = user;
      this.writeIdentityFor(kind, this.user, this.loggedIn, guest);
      return;
    }
    this.user = null;
    this.loggedIn = false;
    this.guestMode = false;
  }

  private isNullField(o: JObj, key: string): boolean {
    const v = o[key];
    return v === undefined || v === null;
  }

  private writeIdentityFor(kind: ProviderKind, user: User | null, loggedIn: boolean, guest: boolean): void {
    const obj: JObj = {};
    obj['user'] = user !== null ? user.toJson() : '';
    obj['loggedIn'] = loggedIn ? 'true' : 'false';
    obj['guest'] = guest ? 'true' : 'false';
    this.putString(this.identityKey(kind), JSON.stringify(obj));
  }

  /**
   * 由协议 auth 模块调用：更新当前协议的通用登录身份。
   * bumpVersion=false 用于仅更新用户资料（昵称/头像），不触发整页重载。
   */
  updateIdentity(user: User | null, loggedIn: boolean, guest: boolean, bumpVersion: boolean = true): void {
    this.guestMode = guest;
    this.loggedIn = !guest && loggedIn;
    this.user = guest ? null : user;
    if (this.providerKind.length > 0) {
      this.writeIdentityFor(this.providerKind, this.user, this.loggedIn, guest);
    }
    if (bumpVersion) {
      this.dataVersion = this.dataVersion + 1;
    }
  }

  /** 记录一条快捷登录账号（不含任何凭证）。 */
  addSavedLogin(kind: ProviderKind, baseUrl: string, username: string, nickname: string): void {
    if (kind.length === 0 || username.length === 0) {
      return;
    }
    this.upsertLogin(new SavedLogin(kind, baseUrl, username, nickname));
  }

  /** 删除一条快捷填充记录。 */
  removeSavedLogin(key: string): void {
    this.persistLogins(this.savedLogins.filter((a: SavedLogin): boolean => a.key !== key));
  }

  private upsertLogin(login: SavedLogin): void {
    const next = this.savedLogins.filter((a: SavedLogin): boolean => a.key !== login.key);
    next.push(login);
    this.persistLogins(next);
  }

  private persistLogins(list: SavedLogin[]): void {
    this.savedLogins = list;
    const array: Object[] = [];
    for (const login of list) {
      const item: Record<string, Object> = {
        'provider': login.kind,
        'base_url': login.baseUrl,
        'username': login.username,
        'nickname': login.nickname,
      };
      array.push(item);
    }
    this.putString(SessionStore.KEY_ACCOUNTS, JSON.stringify(array));
  }

  // ---- 旧版本偏好迁移（历史 key 的一次性迁移，运行期逻辑不再依赖这些字段） ----

  private migrateLegacy(): void {
    const oldBase = this.getString('base_url', '');
    const oldSubBase = this.getString('subsonic_base_url', '');
    const oldAccess = this.getString('access_token', '');
    const oldRefresh = this.getString('refresh_token', '');
    const oldSubUser = this.getString('subsonic_username', '');
    const oldSubSalt = this.getString('subsonic_salt', '');
    const oldSubToken = this.getString('subsonic_token', '');
    const oldUser = this.getString('user', '');
    const oldGuest = this.getBool('guest_mode', false);
    const hasLegacy = oldBase.length > 0 || oldSubBase.length > 0 || oldAccess.length > 0 ||
      oldRefresh.length > 0 || oldSubUser.length > 0 || oldSubSalt.length > 0 ||
      oldSubToken.length > 0 || oldUser.length > 0 || oldGuest;
    if (!hasLegacy) {
      return;
    }
    let kind = this.getString(SessionStore.KEY_PROVIDER, '');
    if (kind.length === 0) {
      kind = (oldSubBase.length > 0 || oldSubUser.length > 0 || oldSubToken.length > 0)
        ? PROVIDER_SUBSONIC : PROVIDER_JIANYIN;
      this.putString(SessionStore.KEY_PROVIDER, kind);
    }
    if (oldBase.length > 0 && this.getString(this.configKey(PROVIDER_JIANYIN, 'server'), '').length === 0) {
      this.putString(this.configKey(PROVIDER_JIANYIN, 'server'), oldBase);
    }
    if (oldSubBase.length > 0 && this.getString(this.configKey(PROVIDER_SUBSONIC, 'server'), '').length === 0) {
      this.putString(this.configKey(PROVIDER_SUBSONIC, 'server'), oldSubBase);
    }
    if (kind === PROVIDER_JIANYIN) {
      if (this.getString(this.authKey(PROVIDER_JIANYIN), '').length === 0 &&
        (oldAccess.length > 0 || oldRefresh.length > 0)) {
        const obj: JObj = {};
        obj['access'] = oldAccess;
        obj['refresh'] = oldRefresh;
        this.putString(this.authKey(PROVIDER_JIANYIN), JSON.stringify(obj));
      }
      if (this.getString(this.identityKey(PROVIDER_JIANYIN), '').length === 0 &&
        (oldAccess.length > 0 || oldRefresh.length > 0 || oldUser.length > 0 || oldGuest)) {
        this.writeIdentityFor(PROVIDER_JIANYIN,
          oldGuest ? null : this.parseUser(oldUser),
          !oldGuest && (oldAccess.length > 0 || oldRefresh.length > 0),
          oldGuest);
      }
    } else if (kind === PROVIDER_SUBSONIC) {
      if (this.getString(this.authKey(PROVIDER_SUBSONIC), '').length === 0 &&
        (oldSubUser.length > 0 || oldSubSalt.length > 0 || oldSubToken.length > 0)) {
        const obj: JObj = {};
        obj['username'] = oldSubUser;
        obj['salt'] = oldSubSalt;
        obj['token'] = oldSubToken;
        this.putString(this.authKey(PROVIDER_SUBSONIC), JSON.stringify(obj));
      }
      if (this.getString(this.identityKey(PROVIDER_SUBSONIC), '').length === 0 &&
        (oldSubUser.length > 0 || oldSubToken.length > 0 || oldGuest)) {
        this.writeIdentityFor(PROVIDER_SUBSONIC,
          oldGuest ? null : this.parseUser(oldUser),
          !oldGuest && oldSubUser.length > 0 && oldSubToken.length > 0,
          oldGuest);
      }
    }
    if (this.getString(SessionStore.KEY_ONBOARDING, '').length === 0) {
      this.putString(SessionStore.KEY_ONBOARDING, 'true');
    }
    const legacyKeys: string[] = [
      'base_url', 'subsonic_base_url', 'access_token', 'refresh_token',
      'subsonic_username', 'subsonic_salt', 'subsonic_token', 'user', 'guest_mode',
    ];
    for (const key of legacyKeys) {
      this.deleteKey(key);
    }
  }

  private parseUser(raw: string): User | null {
    if (raw.length === 0) {
      return null;
    }
    try {
      return User.from(parseJson(raw));
    } catch (err) {
      return null;
    }
  }

  private parseLogins(raw: string): SavedLogin[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed = parseJsonArray(raw);
      if (parsed === null) {
        return [];
      }
      const list: SavedLogin[] = [];
      for (let index = 0; index < parsed.length; index++) {
        const item = jObjAt(parsed, index);
        if (item === null) {
          continue;
        }
        const baseUrl = jStr(item, 'base_url');
        const username = jStr(item, 'username');
        if (username.length === 0) {
          continue;
        }
        const kind: ProviderKind = jStr(item, 'provider', PROVIDER_JIANYIN);
        list.push(new SavedLogin(kind, baseUrl, username, jStr(item, 'nickname', username)));
      }
      return list;
    } catch (err) {
      return [];
    }
  }

  // ---- preferences 基础读写 ----

  private getBool(key: string, def: boolean): boolean {
    if (this.prefs === null) {
      return def;
    }
    try {
      const v = this.prefs.getSync(key, def);
      return typeof v === 'boolean' ? v : def;
    } catch (err) {
      return def;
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

  private deleteKey(key: string): void {
    if (this.prefs === null) {
      return;
    }
    try {
      this.prefs.deleteSync(key);
      this.prefs.flush();
    } catch (err) {
    }
  }
}

export const Session: SessionStore = new SessionStore();
