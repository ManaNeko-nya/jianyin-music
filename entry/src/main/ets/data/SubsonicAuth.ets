import { Session, User } from './Session';
import { JObj, parseJson, jStr } from './Json';
import { PROVIDER_SUBSONIC } from './ProviderTypes';

/** Navidrome / Subsonic 协议凭证：由本协议模块独占读写。 */
export class SubsonicCredential {
  readonly username: string;
  readonly salt: string;
  readonly token: string;

  constructor(username: string, salt: string, token: string) {
    this.username = username;
    this.salt = salt;
    this.token = token;
  }
}

export class SubsonicAuth {
  static read(): SubsonicCredential {
    const parsed = parseJson(Session.getAuthBlob(PROVIDER_SUBSONIC));
    if (parsed === null) {
      return new SubsonicCredential('', '', '');
    }
    return new SubsonicCredential(
      jStr(parsed, 'username', ''),
      jStr(parsed, 'salt', ''),
      jStr(parsed, 'token', ''),
    );
  }

  static isLoggedIn(): boolean {
    if (Session.guestMode) {
      return false;
    }
    const credential = SubsonicAuth.read();
    return credential.username.length > 0 && credential.token.length > 0;
  }

  static saveCredential(username: string, salt: string, token: string): void {
    const obj: JObj = {};
    obj['username'] = username;
    obj['salt'] = salt;
    obj['token'] = token;
    Session.setAuthBlob(PROVIDER_SUBSONIC, JSON.stringify(obj));
  }

  static saveLogin(username: string, salt: string, token: string, user: User | null): void {
    SubsonicAuth.saveCredential(username, salt, token);
    if (user !== null) {
      Session.addSavedLogin(PROVIDER_SUBSONIC, Session.baseUrl, user.username, user.nickname);
    }
    Session.updateIdentity(user, true, false, true);
  }

  static enterGuest(): void {
    Session.setAuthBlob(PROVIDER_SUBSONIC, '');
    Session.updateIdentity(null, false, true, true);
  }

  static clearSession(): void {
    Session.setAuthBlob(PROVIDER_SUBSONIC, '');
    Session.updateIdentity(null, false, false, true);
  }
}
