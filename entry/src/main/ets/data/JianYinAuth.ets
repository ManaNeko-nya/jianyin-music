import { Session, User } from './Session';
import { JObj, parseJson, jStr } from './Json';
import { PROVIDER_JIANYIN } from './ProviderTypes';

/** 简音协议凭证：由简音协议模块独占读写，Session 只保存不透明文本。 */
export class JianYinCredential {
  readonly access: string;
  readonly refresh: string;

  constructor(access: string, refresh: string) {
    this.access = access;
    this.refresh = refresh;
  }
}

export class JianYinAuth {
  static read(): JianYinCredential {
    const parsed = parseJson(Session.getAuthBlob(PROVIDER_JIANYIN));
    if (parsed === null) {
      return new JianYinCredential('', '');
    }
    return new JianYinCredential(jStr(parsed, 'access', ''), jStr(parsed, 'refresh', ''));
  }

  static accessToken(): string {
    return JianYinAuth.read().access;
  }

  static refreshToken(): string {
    return JianYinAuth.read().refresh;
  }

  static isLoggedIn(): boolean {
    if (Session.guestMode) {
      return false;
    }
    const credential = JianYinAuth.read();
    return credential.access.length > 0 || credential.refresh.length > 0;
  }

  static saveTokens(access: string, refresh: string): void {
    const obj: JObj = {};
    obj['access'] = access;
    obj['refresh'] = refresh;
    Session.setAuthBlob(PROVIDER_JIANYIN, JSON.stringify(obj));
  }

  static saveLogin(access: string, refresh: string, user: User | null): void {
    JianYinAuth.saveTokens(access, refresh);
    if (user !== null) {
      Session.addSavedLogin(PROVIDER_JIANYIN, Session.baseUrl, user.username, user.nickname);
    }
    Session.updateIdentity(user, true, false, true);
  }

  static updateUser(user: User | null): void {
    Session.updateIdentity(user, true, false, false);
  }

  static enterGuest(): void {
    Session.setAuthBlob(PROVIDER_JIANYIN, '');
    Session.updateIdentity(null, false, true, true);
  }

  static clearSession(): void {
    Session.setAuthBlob(PROVIDER_JIANYIN, '');
    Session.updateIdentity(null, false, false, true);
  }
}
