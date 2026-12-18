import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { AppDns } from './AppDns';
import { Session } from './Session';

/** 解码后最长边（vp/pixel）；封面显示尺寸远小于此，再大只是浪费内存。 */
const MAX_SIDE: number = 640;
/** 缓存上限；超出按最早使用淘汰。 */
const MAX_ENTRIES: number = 32;

/**
 * 封面统一走应用自己的 http 通道下载再解码。
 * 不用 Image(url) 直接加载：那条链路走 ArkUI 自带的图片网络栈，
 * 与我们配好的 DNS 保底、证书信任都不是同一套，局域网下会静默失败。
 */
class ImageCacheStore {
  private entries: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private order: string[] = [];
  private pending: Map<string, Promise<image.PixelMap | null>> = new Map<string, Promise<image.PixelMap | null>>();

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

  private async fetch(url: string): Promise<image.PixelMap | null> {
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
        const pixelMap = await decode(buffer);
        if (pixelMap !== null) {
          this.put(url, pixelMap);
        }
        return pixelMap;
      } finally {
        client.destroy();
      }
    } catch (err) {
      return null;
    } finally {
      this.pending.delete(url);
    }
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
    });
    return pixelMap !== undefined ? pixelMap : null;
  } catch (err) {
    return null;
  } finally {
    source.release();
  }
}

export const ImageCache: ImageCacheStore = new ImageCacheStore();
