import { Session } from './Session';
import { errText } from './Json';
import { MediaLink } from './MediaLink';
import { MusicRepository } from './MusicRepository';

class CachedLink {
  readonly url: string;
  readonly cacheable: boolean;
  readonly expiresAt: number;

  constructor(url: string, cacheable: boolean, expiresAt: number) {
    this.url = url;
    this.cacheable = cacheable;
    this.expiresAt = expiresAt;
  }
}

/**
 * 通用媒体链接缓存：只负责按协议/地址缓存与去重；
 * 具体是直链还是短期签名链接、是否允许持久化缓存由各协议模块的 resolveImageUrl/resolveAudioUrl 决定。
 */
export class MediaLinkStore {
  private cache: Map<string, CachedLink> = new Map<string, CachedLink>();
  private pending: Map<string, Promise<MediaLink>> = new Map<string, Promise<MediaLink>>();

  /** 应用内刷新时清空内存缓存与在途表，避免旧协议媒体地址残留。 */
  clearMemory(): void {
    this.cache = new Map<string, CachedLink>();
    this.pending = new Map<string, Promise<MediaLink>>();
  }

  private isAbsolute(path: string): boolean {
    return path.startsWith('http://') || path.startsWith('https://');
  }

  /** 获取图片链接及其缓存许可；组件可据此跳过封面缓存。 */
  imageLink(path: string): Promise<MediaLink> {
    if (path.length === 0) {
      return Promise.resolve(new MediaLink('', 0, false));
    }
    if (this.isAbsolute(path)) {
      return Promise.resolve(new MediaLink(path, 0, true));
    }
    const key = `${Session.providerKind}|${Session.baseUrl}|img|${path}`;
    return this.resolve(key, (): Promise<MediaLink> => MusicRepository.resolveImageUrl(path));
  }

  imageUrl(path: string): Promise<string> {
    return this.imageLink(path).then((link: MediaLink): string => link.url);
  }

  /** 该封面是否允许写入应用缓存。 */
  imageCacheable(path: string): Promise<boolean> {
    return this.imageLink(path).then((link: MediaLink): boolean => link.cacheable);
  }

  audioUrl(trackId: number, directUrl: string): Promise<string> {
    if (directUrl.length === 0) {
      return Promise.resolve('');
    }
    if (this.isAbsolute(directUrl)) {
      return Promise.resolve(directUrl);
    }
    const key = `${Session.providerKind}|${Session.baseUrl}|audio|${trackId}`;
    return this.resolve(key, (): Promise<MediaLink> => MusicRepository.resolveAudioUrl(trackId, directUrl))
      .then((link: MediaLink): string => link.url);
  }

  private resolve(key: string, load: () => Promise<MediaLink>): Promise<MediaLink> {
    const cached = this.cache.get(key);
    if (cached !== undefined && cached.expiresAt > Date.now() + 30000) {
      return Promise.resolve(new MediaLink(cached.url, 0, cached.cacheable));
    }
    const existing = this.pending.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const task = this.fetch(key, load);
    this.pending.set(key, task);
    return task;
  }

  private async fetch(key: string, load: () => Promise<MediaLink>): Promise<MediaLink> {
    try {
      const link = await load();
      if (link.url.length === 0) {
        throw new Error('服务器未返回媒体链接');
      }
      const ttl = link.expiresInSec > 0 ? link.expiresInSec : 3600;
      this.cache.set(key, new CachedLink(link.url, link.cacheable, Date.now() + ttl * 1000));
      return link;
    } catch (err) {
      throw new Error(errText(err, '获取媒体链接失败'));
    } finally {
      this.pending.delete(key);
    }
  }
}

export const MediaLinks: MediaLinkStore = new MediaLinkStore();
