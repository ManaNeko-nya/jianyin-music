import { Api } from './Api';
import { Session } from './Session';
import { JObj, jStr, jInt, errText } from './Json';
import { ProviderKind, PROVIDER_JIANYIN } from './ProviderTypes';

class CachedLink {
  readonly url: string;
  readonly expiresAt: number;

  constructor(url: string, expiresAt: number) {
    this.url = url;
    this.expiresAt = expiresAt;
  }
}

/** 用令牌换取短期签名媒体链接，并按有效期缓存。 */
export class MediaLinkStore {
  private cache: Map<string, CachedLink> = new Map<string, CachedLink>();
  private pending: Map<string, Promise<string>> = new Map<string, Promise<string>>();

  imageUrl(path: string): Promise<string> {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Promise.resolve(path);
    }
    const key = `${Session.baseUrl}|img|${path}`;
    return this.resolve(key, (): Promise<JObj> => Api.postObject('/media/link', { 'path': path }));
  }

  audioUrl(trackId: number, directUrl: string): Promise<string> {
    if (directUrl.startsWith('http://') || directUrl.startsWith('https://')) {
      return Promise.resolve(directUrl);
    }
    const kind: ProviderKind = Session.providerKind;
    if (kind !== PROVIDER_JIANYIN) {
      return Promise.resolve(Session.mediaUrl(directUrl));
    }
    const key = `${Session.baseUrl}|audio|${trackId}`;
    return this.resolve(key,
      (): Promise<JObj> => Api.postObject(`/tracks/${trackId}/audio-link`, null));
  }

  private resolve(key: string, load: () => Promise<JObj>): Promise<string> {
    const cached = this.cache.get(key);
    if (cached !== undefined && cached.expiresAt > Date.now() + 30000) {
      return Promise.resolve(cached.url);
    }
    const existing = this.pending.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const task = this.fetch(key, load);
    this.pending.set(key, task);
    return task;
  }

  private async fetch(key: string, load: () => Promise<JObj>): Promise<string> {
    try {
      const data = await load();
      const url = Session.mediaUrl(jStr(data, 'url'));
      if (url.length === 0) {
        throw new Error('服务器未返回媒体链接');
      }
      const expiresIn = jInt(data, 'expires_in', 0);
      const ttl = expiresIn > 0 ? expiresIn : 3600;
      this.cache.set(key, new CachedLink(url, Date.now() + ttl * 1000));
      return url;
    } catch (err) {
      throw new Error(errText(err, '获取媒体链接失败'));
    } finally {
      this.pending.delete(key);
    }
  }
}

export const MediaLinks: MediaLinkStore = new MediaLinkStore();
