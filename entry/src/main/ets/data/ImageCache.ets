import { http } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { AppDns } from './AppDns';
import { Session } from './Session';
import { MediaCache } from './MediaCache';
import { MediaLinks } from './MediaLinks';

/** 解码后最长边（vp/pixel）；封面显示尺寸远小于此，再大只是浪费内存。 */
const MAX_SIDE: number = 640;
/** 缓存上限；超出按最早使用淘汰。 */
const MAX_ENTRIES: number = 32;

interface CoverBytes {
  bytes: ArrayBuffer;
  cacheable: boolean;
}

/**
 * 封面统一走应用自己的 http 通道下载再解码。
 * 不用 Image(url) 直接加载：那条链路走 ArkUI 自带的图片网络栈，
 * 与我们配好的 DNS 保底、证书信任都不是同一套，局域网下会静默失败。
 *
 * 缓存读取契约：内存 → 磁盘 → 换取签名链接 → 下载 → 落盘。
 * 只要命中内存或磁盘缓存，就直接用缓存返回，既不请求 /media/link 也不请求图片本身；
 * 显示封面与取色共用同一份缓存与在途去重，不允许出现第二条绕过缓存的加载路径。
 */
class ImageCacheStore {
  private entries: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private order: string[] = [];
  private pending: Map<string, Promise<image.PixelMap | null>> = new Map<string, Promise<image.PixelMap | null>>();
  private bytesPending: Map<string, Promise<CoverBytes | null>> = new Map<string, Promise<CoverBytes | null>>();

  /** 同步命中内存封面：组件出现时直接复用，避免先清空再异步重载造成闪烁。 */
  peekCover(path: string, allowCache: boolean = true): image.PixelMap | null {
    if (!allowCache || path.length === 0) {
      return null;
    }
    const memKey = `cover:${MediaCache.artworkKey(path)}`;
    const hit = this.entries.get(memKey);
    if (hit !== undefined) {
      this.touch(memKey);
      return hit;
    }
    return null;
  }

  /**
   * 按封面路径加载。
   * allowCache 由组件声明，且必须同时满足协议声明的 MediaLink.cacheable：
   * 允许时走 内存 → 磁盘 → 网络 并落盘；不允许时只读源地址，不占用内存与磁盘缓存。
   * 内存与磁盘命中都不需要换取签名链接，避免 GuoBeng 等协议每次加载都请求 /media/link。
   */
  loadCover(path: string, allowCache: boolean = true): Promise<image.PixelMap | null> {
    if (path.length === 0) {
      return Promise.resolve(null);
    }
    const cached = this.peekCover(path, allowCache);
    if (cached !== null) {
      return Promise.resolve(cached);
    }
    const key = MediaCache.artworkKey(path);
    const memKey = `cover:${key}`;
    const pendingKey = allowCache ? memKey : `nocache:${memKey}`;
    const running = this.pending.get(pendingKey);
    if (running !== undefined) {
      return running;
    }
    const task = this.resolveCover(path, allowCache, key, memKey, pendingKey);
    this.pending.set(pendingKey, task);
    return task;
  }

  private async resolveCover(path: string, allowCache: boolean, key: string,
    memKey: string, pendingKey: string): Promise<image.PixelMap | null> {
    try {
      const data = await this.readCoverBytes(path, allowCache, key);
      if (data === null) {
        return null;
      }
      const pixelMap = await decode(data.bytes);
      if (pixelMap !== null && data.cacheable) {
        this.put(memKey, pixelMap);
      }
      return pixelMap;
    } catch (err) {
      return null;
    } finally {
      this.pending.delete(pendingKey);
    }
  }

  /** 取色专用：与封面显示共用磁盘缓存，直接解码到 side×side 小图。 */
  async loadSampleBytes(path: string, side: number, allowCache: boolean = true): Promise<Uint8Array | null> {
    if (path.length === 0) {
      return null;
    }
    try {
      const key = MediaCache.artworkKey(path);
      const data = await this.readCoverBytes(path, allowCache, key);
      if (data === null) {
        return null;
      }
      return await decodeSample(data.bytes, side);
    } catch (err) {
      return null;
    }
  }

  /** 封面显示与取色的唯一字节入口：命中磁盘缓存立即返回，绝不换取签名链接。 */
  private readCoverBytes(path: string, allowCache: boolean, key: string): Promise<CoverBytes | null> {
    const pendingKey = allowCache ? `bytes:${key}` : `nocache:bytes:${key}`;
    const running = this.bytesPending.get(pendingKey);
    if (running !== undefined) {
      return running;
    }
    const task = this.fetchCoverBytes(path, allowCache, key, pendingKey);
    this.bytesPending.set(pendingKey, task);
    return task;
  }

  private async fetchCoverBytes(path: string, allowCache: boolean,
    key: string, pendingKey: string): Promise<CoverBytes | null> {
    try {
      if (allowCache) {
        const diskPath = MediaCache.artworkFile(key);
        if (diskPath !== null) {
          const cached = await MediaCache.readBytesAsync(diskPath);
          if (cached !== null) {
            return { bytes: cached, cacheable: true };
          }
        }
      }
      const link = await MediaLinks.imageLink(path);
      if (link.url.length === 0) {
        return null;
      }
      const cacheable = allowCache && link.cacheable;
      // file:// 表示本地插件给出的沙箱文件，其余走 http 下载。
      const bytes = link.url.startsWith('file://')
        ? await this.readLocalFile(link.url.substring(7))
        : await this.download(link.url);
      if (bytes === null) {
        return null;
      }
      if (cacheable) {
        await MediaCache.saveArtwork(key, bytes);
      }
      return { bytes, cacheable };
    } catch (err) {
      return null;
    } finally {
      this.bytesPending.delete(pendingKey);
    }
  }

  private async readLocalFile(path: string): Promise<ArrayBuffer | null> {
    let file: fileIo.File | null = null;
    try {
      if (!(await fileIo.access(path))) {
        return null;
      }
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      const stat = await fileIo.stat(file.fd);
      if (stat.size <= 0) {
        return null;
      }
      const buffer = new ArrayBuffer(stat.size);
      await fileIo.read(file.fd, buffer);
      return buffer;
    } catch (err) {
      return null;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (err) {
        }
      }
    }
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

  /** 清理内存缓存：只丢弃引用，不手动 release PixelMap，避免界面仍持有的对象被提前释放变成空白。 */
  clearMemory(): void {
    this.entries = new Map<string, image.PixelMap>();
    this.order = [];
    this.pending = new Map<string, Promise<image.PixelMap | null>>();
    this.bytesPending = new Map<string, Promise<CoverBytes | null>>();
  }

  private put(url: string, pixelMap: image.PixelMap): void {
    if (this.entries.has(url)) {
      this.touch(url);
      return;
    }
    this.entries.set(url, pixelMap);
    this.order.push(url);
    while (this.order.length > MAX_ENTRIES) {
      const evicted = this.order.shift();
      if (evicted !== undefined) {
        this.entries.delete(evicted);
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

async function decodeSample(buffer: ArrayBuffer, side: number): Promise<Uint8Array | null> {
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
    const scale = Math.min(1, side / Math.max(width, height));
    const sampleWidth = Math.max(1, Math.round(width * scale));
    const sampleHeight = Math.max(1, Math.round(height * scale));
    const pixelMap = await source.createPixelMap({
      desiredSize: { width: sampleWidth, height: sampleHeight },
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
    });
    if (pixelMap === null || pixelMap === undefined) {
      return null;
    }
    try {
      const data = new ArrayBuffer(sampleWidth * sampleHeight * 4);
      await pixelMap.readPixelsToBuffer(data);
      return new Uint8Array(data);
    } finally {
      try {
        pixelMap.release();
      } catch (err) {
      }
    }
  } catch (err) {
    return null;
  } finally {
    source.release();
  }
}

export const ImageCache: ImageCacheStore = new ImageCacheStore();
