import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { AppDns } from './AppDns';
import { Session } from './Session';

export interface CacheStats {
  artworkCount: number;
  artworkBytes: number;
  audioCount: number;
  audioBytes: number;
}

/** 简单稳定的字符串哈希，避免把 URL/中文路径直接当成文件名。 */
function hashKey(input: string): string {
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b9;
  for (let i = 0; i < input.length; i++) {
    const c = input.charCodeAt(i);
    h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0;
    h2 = Math.imul(h2 ^ c, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16)}_${h2.toString(16)}`;
}

/**
 * 歌曲与封面的持久化磁盘缓存（应用 cacheDir 下）。
 * 内存中的 PixelMap 缓存由 ImageCache 管理，这里只负责文件。
 */
class MediaCacheStore {
  private root: string = '';
  private ready: boolean = false;
  private generation: number = 0;
  private audioPending: Set<string> = new Set<string>();

  init(context: ESObject): void {
    if (this.ready) {
      return;
    }
    try {
      const cacheBase = context.cacheDir as string;
      if (cacheBase !== undefined && cacheBase !== null && cacheBase.length > 0 && this.initUnder(cacheBase)) {
        return;
      }
      const filesBase = context.filesDir as string;
      if (filesBase !== undefined && filesBase !== null && filesBase.length > 0) {
        this.initUnder(filesBase);
      }
    } catch (err) {
      this.ready = false;
    }
  }

  private initUnder(base: string): boolean {
    try {
      this.root = `${base}/jianyin_media_cache`;
      // mkdirSync 不会自动创建父目录，必须从根目录逐级创建，否则子目录创建失败后缓存会静默失效。
      this.ensureDir(this.root);
      this.ensureDir(`${this.root}/artwork`);
      this.ensureDir(`${this.root}/audio`);
      this.ready = this.dirExists(this.root) && this.dirExists(`${this.root}/artwork`) && this.dirExists(`${this.root}/audio`);
      return this.ready;
    } catch (err) {
      this.ready = false;
      return false;
    }
  }

  private dirExists(path: string): boolean {
    try {
      return fileIo.accessSync(path) && fileIo.statSync(path).isDirectory();
    } catch (err) {
      return false;
    }
  }

  isReady(): boolean {
    return this.ready;
  }

  private ensureDir(path: string): void {
    if (this.dirExists(path)) {
      return;
    }
    try {
      fileIo.mkdirSync(path);
    } catch (err) {
    }
  }

  private dirPath(sub: string): string {
    return `${this.root}/${sub}`;
  }

  private fileExists(path: string): boolean {
    try {
      if (!fileIo.accessSync(path)) {
        return false;
      }
      return fileIo.statSync(path).size > 0;
    } catch (err) {
      return false;
    }
  }

  artworkKey(path: string): string {
    return hashKey(`${Session.providerKind}|${Session.baseUrl}|${path}`);
  }

  audioKey(trackId: number, audioPath: string): string {
    const cleanPath = audioPath.split('?')[0];
    return hashKey(`${Session.providerKind}|${Session.baseUrl}|${trackId}|${cleanPath}`);
  }

  artworkFile(key: string): string | null {
    if (!this.ready) {
      return null;
    }
    const path = `${this.dirPath('artwork')}/${key}`;
    return this.fileExists(path) ? path : null;
  }

  audioFile(key: string): string | null {
    if (!this.ready) {
      return null;
    }
    const path = `${this.dirPath('audio')}/${key}`;
    return this.fileExists(path) ? path : null;
  }

  readBytes(path: string): ArrayBuffer | null {
    let file: fileIo.File | null = null;
    try {
      const stat = fileIo.statSync(path);
      if (stat.size <= 0) {
        return null;
      }
      const buffer = new ArrayBuffer(stat.size);
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const read = fileIo.readSync(file.fd, buffer);
      if (read <= 0) {
        return null;
      }
      return buffer;
    } catch (err) {
      return null;
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
        }
      }
    }
  }

  private writeBytes(path: string, data: ArrayBuffer): boolean {
    if (data.byteLength <= 0) {
      return false;
    }
    const part = `${path}.part`;
    let file: fileIo.File | null = null;
    try {
      try {
        if (fileIo.accessSync(part)) {
          fileIo.unlinkSync(part);
        }
      } catch (err) {
      }
      file = fileIo.openSync(part, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, data);
      fileIo.closeSync(file);
      file = null;
      try {
        if (fileIo.accessSync(path)) {
          fileIo.unlinkSync(path);
        }
      } catch (err) {
      }
      fileIo.renameSync(part, path);
      return true;
    } catch (err) {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
        }
      }
      try {
        if (fileIo.accessSync(part)) {
          fileIo.unlinkSync(part);
        }
      } catch (cleanupErr) {
      }
      return false;
    }
  }

  saveArtwork(key: string, data: ArrayBuffer): void {
    if (!this.ready) {
      return;
    }
    this.ensureDir(this.dirPath('artwork'));
    this.writeBytes(`${this.dirPath('artwork')}/${key}`, data);
  }

  saveAudio(key: string, data: ArrayBuffer): void {
    if (!this.ready) {
      return;
    }
    this.ensureDir(this.dirPath('audio'));
    this.writeBytes(`${this.dirPath('audio')}/${key}`, data);
  }

  /** 播放时后台把当前歌曲下载到磁盘，下次直接走本地文件。 */
  cacheAudio(key: string, url: string): void {
    if (!this.ready || url.length === 0 || this.audioPending.has(key) || this.audioFile(key) !== null) {
      return;
    }
    const generation = this.generation;
    this.audioPending.add(key);
    this.download(url).then((buffer: ArrayBuffer | null): void => {
      if (buffer !== null && generation === this.generation) {
        this.saveAudio(key, buffer);
      }
    }).catch((): void => {
    }).finally((): void => {
      this.audioPending.delete(key);
    });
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
          readTimeout: 180000,
          usingCache: false,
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

  private scanDir(path: string): number[] {
    let count = 0;
    let bytes = 0;
    try {
      if (!fileIo.accessSync(path)) {
        return [0, 0];
      }
      const names = fileIo.listFileSync(path);
      for (const name of names) {
        if (name.endsWith('.part')) {
          continue;
        }
        const full = `${path}/${name}`;
        try {
          const stat = fileIo.statSync(full);
          if (stat.isDirectory()) {
            continue;
          }
          count++;
          bytes += stat.size;
        } catch (err) {
        }
      }
    } catch (err) {
    }
    return [count, bytes];
  }

  stats(): CacheStats {
    if (!this.ready) {
      return { artworkCount: 0, artworkBytes: 0, audioCount: 0, audioBytes: 0 };
    }
    const artwork = this.scanDir(this.dirPath('artwork'));
    const audio = this.scanDir(this.dirPath('audio'));
    return {
      artworkCount: artwork[0],
      artworkBytes: artwork[1],
      audioCount: audio[0],
      audioBytes: audio[1],
    };
  }

  private removeDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        return;
      }
      const names = fileIo.listFileSync(path);
      for (const name of names) {
        const full = `${path}/${name}`;
        try {
          if (fileIo.statSync(full).isDirectory()) {
            this.removeDir(full);
          } else {
            fileIo.unlinkSync(full);
          }
        } catch (err) {
        }
      }
      fileIo.rmdirSync(path);
    } catch (err) {
    }
  }

  clear(): void {
    if (!this.ready) {
      return;
    }
    this.generation++;
    this.removeDir(this.dirPath('artwork'));
    this.removeDir(this.dirPath('audio'));
    this.ensureDir(this.dirPath('artwork'));
    this.ensureDir(this.dirPath('audio'));
  }
}

export const MediaCache = new MediaCacheStore();
