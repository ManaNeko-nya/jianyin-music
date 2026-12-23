import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { AppDns } from './AppDns';
import { Session } from './Session';
import { MediaCache } from './MediaCache';
import { MediaLinks } from './MediaLinks';

/** 解码后最长边（vp/pixel）；封面显示尺寸远小于此，再大只是浪费内存。 */
const MAX_SIDE: number = 640;
/** 缓存上限；超出按最早使用淘汰。 */
const MAX_ENTRIES: number = 32;

/**
 * 封面统一走应用自己的 http 通道下载再解码。
 * 不用 Image(url) 直接加载：那条链路走 ArkUI 自带的图片网络栈，
 * 与我们配好的 DNS 保底、证书信任都不是同一套，局域网下会静默失败。
 * 同时把原始图片写入磁盘缓存，重启应用或再次打开播放器时不再重复请求。
 */
class ImageCacheStore {
  private entries: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private order: string[] = [];
  private pending: Map<string, Promise<image.PixelMap | null>> = new Map<string, Promise<image.PixelMap | null>>();

  /** 按封面路径加载：优先内存 → 磁盘缓存 → 网络，网络结果落盘。 */
  loadCover(path: string): Promise<image.PixelMap | null> {
    if (path.length === 0) {
      return Promise.resolve(null);
    }
    const key = MediaCache.artworkKey(path);
    const memKey = `cover:${key}`;
    const hit = this.entries.get(memKey);
    if (hit !== undefined) {
      this.touch(memKey);
      return Promise.resolve(hit);
    }
    const running = this.pending.get(memKey);
    if (running !== undefined) {
      return running;
    }
    const task = this.fetchCover(path, key, memKey);
    this.pending.set(memKey, task);
    return task;
  }

  private async fetchCover(path: string, key: string, memKey: string): Promise<image.PixelMap | null> {
    try {
      const diskPath = MediaCache.artworkFile(key);
      if (diskPath !== null) {
        const cached = MediaCache.readBytes(diskPath);
        if (cached !== null) {
          const pixelMap = await decode(cached);
          if (pixelMap !== null) {
            this.put(memKey, pixelMap);
            return pixelMap;
          }
        }
      }
      const url = await MediaLinks.imageUrl(path);
      if (url.length === 0) {
        return null;
      }
      const bytes = await this.download(url);
      if (bytes === null) {
        return null;
      }
      MediaCache.saveArtwork(key, bytes);
      const pixelMap = await decode(bytes);
      if (pixelMap !== null) {
        this.put(memKey, pixelMap);
      }
      return pixelMap;
    } catch (err) {
      return null;
    } finally {
      this.pending.delete(memKey);
    }
  }

  /** 直接按完整 URL 加载（不落盘），保留给需要临时图片的场景。 */
  load(url: string): Promise<image.PixelMap | null> {
    if (url.length === 0) {
      return Promise.resolve(null);
    }
    const hit = this.entries.get(url);
    if (hit !== undefined) {
      this.touch(url);
      return Promise.resolve(hit);
    }
    const running = this.pending.get(url);
    if (running !== undefined) {
      return running;
    }
    const task = this.fetch(url);
    this.pending.set(url, task);
    return task;
  }

  private async download(url: string): Promise<ArrayBuffer | null> {
    try {
      await AppDns.ensure(Session.baseUrl);
      const client = http.createHttp();
      try {
        const options: http.HttpRequestOptions = {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: 15000,
          readTimeout: 30000,
          usingCache: true,
        };
        AppDns.applyTo(options);
        const response = await client.request(url, options);
        if (response.responseCode < 200 || response.responseCode >= 300) {
          return null;
        }
        const buffer = response.result as ArrayBuffer;
        if (buffer === undefined || buffer === null || buffer.byteLength === 0) {
          return null;
        }
        return buffer;
      } finally {
        client.destroy();
      }
    } catch (err) {
      return null;
    }
  }

  private async fetch(url: string): Promise<image.PixelMap | null> {
    try {
      const buffer = await this.download(url);
      if (buffer === null) {
        return null;
      }
      const pixelMap = await decode(buffer);
      if (pixelMap !== null) {
        this.put(url, pixelMap);
      }
      return pixelMap;
    } catch (err) {
      return null;
    } finally {
      this.pending.delete(url);
    }
  }

  /** 清理内存缓存；磁盘文件由 MediaCache.clear() 删除。 */
  clearMemory(): void {
    for (const key of Array.from(this.entries.keys())) {
      const value = this.entries.get(key);
      if (value !== undefined) {
        this.release(value);
      }
    }
    this.entries.clear();
    this.order = [];
  }

  private put(url: string, pixelMap: image.PixelMap): void {
    const old = this.entries.get(url);
    if (old !== undefined) {
      this.release(old);
      this.entries.delete(url);
    }
    this.entries.set(url, pixelMap);
    this.order.push(url);
    while (this.order.length > MAX_ENTRIES) {
      const evicted = this.order.shift();
      if (evicted === undefined) {
        break;
      }
      if (evicted === url) {
        continue;
      }
      const value = this.entries.get(evicted);
      if (value !== undefined) {
        this.entries.delete(evicted);
        this.release(value);
      }
    }
  }

  private touch(url: string): void {
    const idx = this.order.indexOf(url);
    if (idx >= 0) {
      this.order.splice(idx, 1);
      this.order.push(url);
    }
  }

  private release(pixelMap: image.PixelMap): void {
    try {
      pixelMap.release();
    } catch (err) {
    }
  }
}

async function decode(buffer: ArrayBuffer): Promise<image.PixelMap | null> {
  const source = image.createImageSource(buffer);
  if (source === null || source === undefined) {
    return null;
  }
  try {
    const info = await source.getImageInfo();
    const width = info.size.width;
    const height = info.size.height;
    if (width <= 0 || height <= 0) {
      return null;
    }
    const scale = Math.min(1, MAX_SIDE / Math.max(width, height));
    const pixelMap = await source.createPixelMap({
      desiredSize: {
        width: Math.max(1, Math.round(width * scale)),
        height: Math.max(1, Math.round(height * scale)),
      },
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
    });
    return pixelMap !== undefined ? pixelMap : null;
  } catch (err) {
    return null;
  } finally {
    source.release();
  }
}

export const ImageCache: ImageCacheStore = new ImageCacheStore();
