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

/** 单首音频缓存上限：超过后仍可在线播放，但不再整首落盘。 */
const MAX_AUDIO_FILE_BYTES: number = 120 * 1024 * 1024;
/** 音频缓存目录总量上限：达到后停止新增缓存，避免长期占满设备存储。 */
const MAX_AUDIO_CACHE_BYTES: number = 512 * 1024 * 1024;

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
 *
 * 统一缓存读取契约：所有接入缓存的内容（封面、封面取色、音频等）都必须先查缓存，
 * 命中即直接用缓存返回，不再换取签名链接、不发起任何网络请求；
 * 只有缓存未命中才允许走协议解析链接与下载，并把结果落盘供下次直接命中。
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

  async readBytesAsync(path: string): Promise<ArrayBuffer | null> {
    let file: fileIo.File | null = null;
    try {
      const stat = await fileIo.stat(path);
      if (stat.size <= 0) {
        return null;
      }
      const buffer = new ArrayBuffer(stat.size);
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      const read = await fileIo.read(file.fd, buffer);
      if (read <= 0) {
        return null;
      }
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

  private async writeBytesAsync(path: string, data: ArrayBuffer): Promise<boolean> {
    if (data.byteLength <= 0) {
      return false;
    }
    const part = `${path}.part`;
    let file: fileIo.File | null = null;
    try {
      try {
        if (await fileIo.access(part)) {
          await fileIo.unlink(part);
        }
      } catch (err) {
      }
      file = await fileIo.open(part, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      await fileIo.write(file.fd, data);
      await fileIo.close(file);
      file = null;
      try {
        if (await fileIo.access(path)) {
          await fileIo.unlink(path);
        }
      } catch (err) {
      }
      await fileIo.rename(part, path);
      return true;
    } catch (err) {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (closeErr) {
        }
      }
      try {
        if (await fileIo.access(part)) {
          await fileIo.unlink(part);
        }
      } catch (cleanupErr) {
      }
      return false;
    }
  }

  async saveArtwork(key: string, data: ArrayBuffer): Promise<void> {
    if (!this.ready) {
      return;
    }
    this.ensureDir(this.dirPath('artwork'));
    await this.writeBytesAsync(`${this.dirPath('artwork')}/${key}`, data);
  }

  private audioDirBytes(): number {
    return this.scanDir(this.dirPath('audio'))[1];
  }

  /** 播放时后台流式把当前歌曲写入磁盘，避免整首音频进入内存。 */
  cacheAudio(key: string, url: string): void {
    if (!this.ready || url.length === 0 || this.audioPending.has(key) || this.audioFile(key) !== null) {
      return;
    }
    if (this.audioDirBytes() >= MAX_AUDIO_CACHE_BYTES) {
      return;
    }
    const generation = this.generation;
    this.audioPending.add(key);
    this.downloadToFile(key, url, generation).catch((): void => {
    }).finally((): void => {
      this.audioPending.delete(key);
    });
  }

  private async downloadToFile(key: string, url: string, generation: number): Promise<void> {
    await AppDns.ensure(Session.baseUrl);
    const dir = this.dirPath('audio');
    this.ensureDir(dir);
    const finalPath = `${dir}/${key}`;
    const partPath = `${finalPath}.part`;
    const client = http.createHttp();
    let file: fileIo.File | null = null;
    let writeChain: Promise<void> = Promise.resolve();
    let received = 0;
    let aborted = false;
    let writeFailed = false;
    const onData = (chunk: ArrayBuffer): void => {
      if (aborted || chunk.byteLength <= 0) {
        return;
      }
      const copy = chunk.slice(0);
      writeChain = writeChain.then(async (): Promise<void> => {
        if (aborted || writeFailed || generation !== this.generation || file === null) {
          return;
        }
        if (received + copy.byteLength > MAX_AUDIO_FILE_BYTES) {
          aborted = true;
          return;
        }
        await fileIo.write(file.fd, copy);
        received += copy.byteLength;
      }).catch((): void => {
        writeFailed = true;
      });
    };
    try {
      try {
        if (await fileIo.access(partPath)) {
          await fileIo.unlink(partPath);
        }
      } catch (err) {
      }
      file = await fileIo.open(partPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      client.on('dataReceive', onData);
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        connectTimeout: 15000,
        readTimeout: 180000,
        usingCache: false,
      };
      AppDns.applyTo(options);
      const status = await client.requestInStream(url, options);
      await writeChain;
      client.off('dataReceive', onData);
      if (file !== null) {
        await fileIo.close(file);
        file = null;
      }
      if (status < 200 || status >= 300 || received <= 0 || aborted || writeFailed || generation !== this.generation) {
        try {
          if (await fileIo.access(partPath)) {
            await fileIo.unlink(partPath);
          }
        } catch (err) {
        }
        return;
      }
      try {
        if (await fileIo.access(finalPath)) {
          await fileIo.unlink(finalPath);
        }
      } catch (err) {
      }
      await fileIo.rename(partPath, finalPath);
    } catch (err) {
      try {
        client.off('dataReceive', onData);
      } catch (offErr) {
      }
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (closeErr) {
        }
      }
      try {
        if (await fileIo.access(partPath)) {
          await fileIo.unlink(partPath);
        }
      } catch (cleanupErr) {
      }
    } finally {
      client.destroy();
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
