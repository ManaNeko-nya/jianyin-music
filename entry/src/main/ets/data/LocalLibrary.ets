import { fileIo as fs, picker, statfs } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { image } from '@kit.ImageKit';
import { LocalMetadata, mergeLocalMetadata, parseLocalMetadata } from './LocalTags';
import { IS_ANDROID, requestAndroidAudioPick, setPickedAudioHandler, whenBridgeReady } from '../platform/BridgeClient';
import { JArr, JObj, jInt, jObjAt, jStr, parseJsonArray } from './Json';
import { LocalPlaylists } from './LocalPlaylists';

/** 导入时自动解析、仅供内部读取的扩展元数据；不向用户提供编辑入口。 */
export class LocalTrackMeta {
  albumArtist: string = '';
  year: string = '';
  genre: string = '';
  trackNumber: number = 0;
  coverMime: string = 'image/jpeg';
  metaUpdatedAt: number = 0;
}

/** 元数据表的一行：一首导入到应用私有目录的本地音频及其自动解析的全部内嵌信息。 */
export class LocalTrackRecord {
  readonly id: number;
  readonly title: string;
  readonly artist: string;
  readonly album: string;
  readonly durationMs: number;
  readonly path: string;
  readonly addedAt: number;
  /** 内嵌歌词（LRC 或纯文本）；没有则为空串。 */
  readonly lyrics: string;
  /** 从内嵌封面导出的图片路径（应用私有目录）；没有则为空串。 */
  readonly coverPath: string;
  readonly meta: LocalTrackMeta;

  constructor(id: number, title: string, artist: string, album: string,
    durationMs: number, path: string, addedAt: number, lyrics: string = '', coverPath: string = '',
    meta: LocalTrackMeta = new LocalTrackMeta()) {
    this.id = id;
    this.title = title;
    this.artist = artist;
    this.album = album;
    this.durationMs = durationMs;
    this.path = path;
    this.addedAt = addedAt;
    this.lyrics = lyrics;
    this.coverPath = coverPath;
    this.meta = meta;
  }
}

interface LocalTrackJson {
  id: number;
  title: string;
  artist: string;
  album: string;
  durationMs: number;
  path: string;
  addedAt: number;
  lyrics: string;
  coverPath: string;
  albumArtist?: string;
  year?: string;
  genre?: string;
  trackNumber?: number;
  coverMime?: string;
  metaUpdatedAt?: number;
}

/**
 * 本地音乐库：由「本地音乐」插件独占使用。
 * 文件复制到应用 filesDir/local_music/files；导入时一次解析标题、艺人、专辑、专辑艺人、
 * 年份、流派、曲号、时长、歌词与封面，作为只读元数据表写入 library.json，
 * 封面导出到 filesDir/local_music/covers。不依赖任何远端服务，也不需要网络权限。
 */
@ObservedV2
export class LocalLibraryStore {
  private root: string = '';
  private filesDirPath: string = '';
  private coversDirPath: string = '';
  private indexFile: string = '';
  private records: LocalTrackRecord[] = [];
  private ready: boolean = false;
  /** 曲库内容变化时自增，供根页面刷新本地歌曲列表。 */
  @Trace version: number = 0;

  init(context: ESObject): void {
    try {
      const base = context.filesDir as string;
      if (base === undefined || base === null || base.length === 0) {
        this.ready = false;
        return;
      }
      this.root = `${base}/local_music`;
      this.filesDirPath = `${this.root}/files`;
      this.coversDirPath = `${this.root}/covers`;
      this.indexFile = `${this.root}/library.json`;
      this.ensureDir(this.root);
      this.ensureDir(this.filesDirPath);
      this.ensureDir(this.coversDirPath);
      this.load();
      this.ready = true;
      // 旧版本曲库没有完整元数据，后台按新解析器补齐一次，之后不再重复。
      this.migrateMetadata();
    } catch (err) {
      this.ready = false;
    }
  }

  isReady(): boolean {
    return this.ready;
  }

  all(): LocalTrackRecord[] {
    return this.records;
  }

  count(): number {
    return this.records.length;
  }

  private ensureDir(path: string): void {
    try {
      if (!fs.accessSync(path)) {
        fs.mkdirSync(path);
      }
    } catch (err) {
    }
  }

  /** 为旧索引补齐导入时未落库的元数据；不阻塞启动，完成后刷新曲库版本。 */
  private migrateMetadata(): void {
    const pending: LocalTrackRecord[] = [];
    for (const record of this.records) {
      if (record.meta.metaUpdatedAt <= 0) {
        pending.push(record);
      }
    }
    if (pending.length === 0) {
      return;
    }
    this.runMigration(pending).catch((): void => {
    });
  }

  private async runMigration(pending: LocalTrackRecord[]): Promise<void> {
    let changed = false;
    for (const old of pending) {
      try {
        const parsed = await this.readMetadata(old.path, old.title);
        const updated = new LocalTrackRecord(old.id, parsed.title, parsed.artist, parsed.album,
          parsed.durationMs, old.path, old.addedAt, parsed.lyrics, parsed.coverPath, parsed.meta);
        const idx = this.records.indexOf(old);
        if (idx < 0) {
          continue;
        }
        this.records[idx] = updated;
        if (old.coverPath.length > 0 && old.coverPath !== updated.coverPath) {
          try {
            if (fs.accessSync(old.coverPath)) {
              fs.unlinkSync(old.coverPath);
            }
          } catch (err) {
          }
        }
        changed = true;
      } catch (err) {
      }
    }
    if (changed) {
      this.save();
      this.version = this.version + 1;
    }
  }

  private load(): void {
    this.records = [];
    try {
      if (!fs.accessSync(this.indexFile)) {
        return;
      }
      const text = fs.readTextSync(this.indexFile);
      const items: JArr | null = parseJsonArray(text);
      if (items === null) {
        return;
      }
      for (let i = 0; i < items.length; i++) {
        const item: JObj | null = jObjAt(items, i);
        if (item === null) {
          continue;
        }
        const path = jStr(item, 'path', '');
        if (path.length === 0 || !fs.accessSync(path)) {
          continue;
        }
        const coverPath = jStr(item, 'coverPath', '');
        const coverExists = coverPath.length > 0 && fs.accessSync(coverPath);
        const meta = new LocalTrackMeta();
        meta.albumArtist = jStr(item, 'albumArtist', '');
        meta.year = jStr(item, 'year', '');
        meta.genre = jStr(item, 'genre', '');
        meta.trackNumber = jInt(item, 'trackNumber', 0);
        meta.coverMime = jStr(item, 'coverMime', 'image/jpeg');
        meta.metaUpdatedAt = jInt(item, 'metaUpdatedAt', 0);
        this.records.push(new LocalTrackRecord(jInt(item, 'id', 0), jStr(item, 'title', ''),
          jStr(item, 'artist', ''), jStr(item, 'album', ''), jInt(item, 'durationMs', 0),
          path, jInt(item, 'addedAt', 0), jStr(item, 'lyrics', ''),
          coverExists ? coverPath : '', meta));
      }
    } catch (err) {
      this.records = [];
    }
  }

  private save(): void {
    try {
      const list: LocalTrackJson[] = [];
      for (const record of this.records) {
        list.push({
          id: record.id,
          title: record.title,
          artist: record.artist,
          album: record.album,
          durationMs: record.durationMs,
          path: record.path,
          addedAt: record.addedAt,
          lyrics: record.lyrics,
          coverPath: record.coverPath,
          albumArtist: record.meta.albumArtist,
          year: record.meta.year,
          genre: record.meta.genre,
          trackNumber: record.meta.trackNumber,
          coverMime: record.meta.coverMime,
          metaUpdatedAt: record.meta.metaUpdatedAt,
        });
      }
      const file = fs.openSync(this.indexFile,
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(list));
      } finally {
        fs.closeSync(file);
      }
    } catch (err) {
    }
  }

  private hashId(input: string): number {
    let hash = 5381;
    for (let i = 0; i < input.length; i++) {
      hash = ((hash * 33) ^ input.charCodeAt(i)) >>> 0;
    }
    return (hash % 2000000000) + 1;
  }

  private uniqueId(seed: string): number {
    let id = this.hashId(seed);
    let guard = 0;
    while (guard < 1000) {
      let exists = false;
      for (const record of this.records) {
        if (record.id === id) {
          exists = true;
          break;
        }
      }
      if (!exists) {
        return id;
      }
      id = (id % 2000000000) + 1;
      guard++;
    }
    return Date.now() % 2000000000 + 1;
  }

  private fileNameOf(uri: string): string {
    const clean = uri.split('?')[0];
    const slash = clean.lastIndexOf('/');
    const name = slash >= 0 ? clean.substring(slash + 1) : clean;
    return name.length > 0 ? name : `track_${Date.now()}.mp3`;
  }

  private titleFromFile(fileName: string): string {
    const dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(0, dot) : fileName;
  }

  private extensionOf(fileName: string): string {
    const dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(dot) : '.mp3';
  }

  private async saveCover(key: string, bytes: ArrayBuffer, mime: string = 'image/jpeg'): Promise<string> {
    try {
      this.ensureDir(this.coversDirPath);
      const ext = mime.includes('png') ? '.png' : mime.includes('webp') ? '.webp' : '.jpg';
      const target = `${this.coversDirPath}/${this.hashId(key)}${ext}`;
      const file = await fs.open(target, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        await fs.write(file.fd, bytes);
      } finally {
        await fs.close(file);
      }
      return target;
    } catch (err) {
      return '';
    }
  }

  private async readHeadBytes(path: string, maxBytes: number): Promise<Uint8Array | null> {
    let file: fs.File | null = null;
    try {
      file = await fs.open(path, fs.OpenMode.READ_ONLY);
      const stat = await fs.stat(file.fd);
      const size = Math.min(stat.size, maxBytes);
      if (size <= 0) {
        return null;
      }
      const buffer = new ArrayBuffer(size);
      await fs.read(file.fd, buffer);
      return new Uint8Array(buffer);
    } catch (err) {
      return null;
    } finally {
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (err) {
        }
      }
    }
  }

  /** 从文件尾部读取最多 maxBytes 字节：M4A/MP4 的 moov/©lyr 可能落在文件末尾。 */
  private async readTailBytes(path: string, maxBytes: number): Promise<Uint8Array | null> {
    let file: fs.File | null = null;
    try {
      file = await fs.open(path, fs.OpenMode.READ_ONLY);
      const stat = await fs.stat(file.fd);
      if (stat.size <= maxBytes) {
        return null;
      }
      const offset = stat.size - maxBytes;
      const buffer = new ArrayBuffer(maxBytes);
      await fs.read(file.fd, buffer, { offset: offset, length: maxBytes });
      return new Uint8Array(buffer);
    } catch (err) {
      return null;
    } finally {
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (err) {
        }
      }
    }
  }

  /** 导入时一次性解析全部内嵌标签，写入内部只读元数据表；系统提取器仅作兜底。 */
  private async readMetadata(path: string, fallbackTitle: string): Promise<LocalTrackRecord> {
    const chunkBytes = 16 * 1024 * 1024;
    const parsed = new LocalMetadata();
    const head = await this.readHeadBytes(path, chunkBytes);
    if (head !== null) {
      mergeLocalMetadata(parsed, parseLocalMetadata(head));
    }
    const tail = await this.readTailBytes(path, chunkBytes);
    if (tail !== null) {
      mergeLocalMetadata(parsed, parseLocalMetadata(tail));
    }

    let title = parsed.title.length > 0 ? parsed.title : fallbackTitle;
    let artist = parsed.artist.length > 0 ? parsed.artist : parsed.albumArtist;
    let album = parsed.album;
    let durationMs = parsed.durationMs;
    const lyrics = parsed.lyrics;
    let coverPath = '';
    const coverMime = parsed.coverMime;
    if (parsed.coverBytes !== null && parsed.coverBytes.byteLength > 0) {
      coverPath = await this.saveCover(path, parsed.coverBytes, coverMime);
    }

    // 系统提取器兜底：部分容器格式或编码由平台解码更可靠，只补空缺字段。
    let extractor: media.AVMetadataExtractor | null = null;
    let file: fs.File | null = null;
    try {
      file = await fs.open(path, fs.OpenMode.READ_ONLY);
      const stat = await fs.stat(file.fd);
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      const sysMeta = await extractor.fetchMetadata();
      if (title === fallbackTitle && sysMeta.title !== undefined && sysMeta.title.length > 0) {
        title = sysMeta.title;
      }
      if (artist.length === 0 && sysMeta.artist !== undefined && sysMeta.artist.length > 0) {
        artist = sysMeta.artist;
      }
      if (album.length === 0 && sysMeta.album !== undefined && sysMeta.album.length > 0) {
        album = sysMeta.album;
      }
      if (durationMs <= 0 && sysMeta.duration !== undefined && sysMeta.duration.length > 0) {
        const sysDuration = Number(sysMeta.duration);
        if (!isNaN(sysDuration) && sysDuration > 0) {
          durationMs = sysDuration;
        }
      }
      if (coverPath.length === 0) {
        try {
          const pixelMap = await extractor.fetchAlbumCover();
          if (pixelMap !== undefined && pixelMap !== null) {
            try {
              const coverInfo = await pixelMap.getImageInfo();
              const maxSide = Math.max(coverInfo.size.width, coverInfo.size.height);
              if (maxSide > 640) {
                const scale = 640 / maxSide;
                await pixelMap.scale(scale, scale);
              }
              const packer = image.createImagePacker();
              const options: image.PackingOption = { format: 'image/jpeg', quality: 85 };
              const data = await packer.packToData(pixelMap, options);
              if (data !== undefined && data !== null && data.byteLength > 0) {
                coverPath = await this.saveCover(path, data, 'image/jpeg');
              }
              try {
                await packer.release();
              } catch (err) {
              }
            } catch (err) {
            }
            try {
              await pixelMap.release();
            } catch (err) {
            }
          }
        } catch (err) {
          // 文件没有内嵌封面时按无封面处理。
        }
      }
    } catch (err) {
    } finally {
      if (extractor !== null) {
        try {
          await extractor.release();
        } catch (err) {
        }
      }
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (err) {
        }
      }
    }

    const meta = new LocalTrackMeta();
    meta.albumArtist = parsed.albumArtist;
    meta.year = parsed.year;
    meta.genre = parsed.genre;
    meta.trackNumber = parsed.trackNumber;
    meta.coverMime = coverPath.length > 0 ? coverMime : '';
    meta.metaUpdatedAt = Date.now();
    return new LocalTrackRecord(0, title, artist, album, durationMs, path,
      meta.metaUpdatedAt, lyrics, coverPath, meta);
  }

  private async addImportedFile(path: string, fallbackTitle: string): Promise<void> {
    const record = await this.readMetadata(path, fallbackTitle);
    const saved = new LocalTrackRecord(this.uniqueId(path), record.title, record.artist,
      record.album, record.durationMs, path, record.addedAt, record.lyrics, record.coverPath,
      record.meta);
    this.records.push(saved);
  }

  /** HarmonyOS：系统 AudioViewPicker 选择后复制到应用目录。 */
  private async importHarmony(): Promise<number> {
    const options = new picker.AudioSelectOptions();
    options.maxSelectNumber = 50;
    const audioPicker = new picker.AudioViewPicker();
    const uris = await audioPicker.select(options);
    if (uris === undefined || uris === null || uris.length === 0) {
      return 0;
    }
    let imported = 0;
    for (const uri of uris) {
      try {
        const name = this.fileNameOf(uri);
        const targetName = `${this.hashId(uri)}${this.extensionOf(name)}`;
        const targetPath = `${this.filesDirPath}/${targetName}`;
        const source = await fs.open(uri, fs.OpenMode.READ_ONLY);
        try {
          await fs.copyFile(source.fd, targetPath);
        } finally {
          await fs.close(source);
        }
        await this.addImportedFile(targetPath, this.titleFromFile(name));
        imported++;
      } catch (err) {
      }
    }
    return imported;
  }

  /** Android：壳层用系统文件选择器（audio/*）选中后直接复制到应用目录，再返回路径列表。 */
  private importAndroid(): Promise<number> {
    return new Promise<number>((resolve, reject): void => {
      setPickedAudioHandler((json: string): void => {
        setPickedAudioHandler(null);
        const items = parseJsonArray(json);
        if (items === null || items.length === 0) {
          resolve(0);
          return;
        }
        this.addAndroidPaths(items).then((count: number): void => {
          resolve(count);
        }).catch((err: Object): void => {
          reject(err instanceof Error ? err : new Error('导入失败'));
        });
      });
      const started = requestAndroidAudioPick(this.filesDirPath);
      if (!started) {
        whenBridgeReady((): void => {
          if (!requestAndroidAudioPick(this.filesDirPath)) {
            setPickedAudioHandler(null);
            reject(new Error('无法打开文件选择器'));
          }
        });
      }
    });
  }

  private async addAndroidPaths(items: JArr): Promise<number> {
    let imported = 0;
    for (let i = 0; i < items.length; i++) {
      const item: JObj | null = jObjAt(items, i);
      if (item === null) {
        continue;
      }
      const path = jStr(item, 'path', '');
      if (path.length === 0 || !(await fs.access(path))) {
        continue;
      }
      const name = jStr(item, 'name', '');
      const fallback = name.length > 0 ? this.titleFromFile(name) : '未知歌曲';
      try {
        await this.addImportedFile(path, fallback);
        imported++;
      } catch (err) {
      }
    }
    return imported;
  }

  /** 通过系统文件选择器导入音频文件；返回本次成功导入的数量。 */
  async importAudio(): Promise<number> {
    if (!this.ready) {
      throw new Error('本地音乐库尚未初始化');
    }
    let imported = 0;
    if (IS_ANDROID) {
      imported = await this.importAndroid();
    } else {
      imported = await this.importHarmony();
    }
    if (imported > 0) {
      this.save();
      this.version = this.version + 1;
    }
    return imported;
  }

  /** 删除指定歌曲：同时删除应用目录里的音频文件与索引。 */
  remove(ids: number[]): void {
    const removed: LocalTrackRecord[] = [];
    const kept: LocalTrackRecord[] = [];
    for (const record of this.records) {
      if (ids.indexOf(record.id) >= 0) {
        removed.push(record);
      } else {
        kept.push(record);
      }
    }
    if (removed.length === 0) {
      return;
    }
    for (const record of removed) {
      this.deleteFiles(record);
    }
    this.records = kept;
    this.save();
    LocalPlaylists.pruneTracks(removed.map((record: LocalTrackRecord): number => record.id));
    this.version = this.version + 1;
  }

  private deleteFiles(record: LocalTrackRecord): void {
    try {
      if (fs.accessSync(record.path)) {
        fs.unlinkSync(record.path);
      }
    } catch (err) {
    }
    if (record.coverPath.length > 0) {
      try {
        if (fs.accessSync(record.coverPath)) {
          fs.unlinkSync(record.coverPath);
        }
      } catch (err) {
      }
    }
  }

  /** 清空索引并删除已导入的音频文件与导出的封面。 */
  clear(): void {
    for (const record of this.records) {
      this.deleteFiles(record);
    }
    this.records = [];
    this.save();
    LocalPlaylists.clearTracks();
    this.version = this.version + 1;
  }

  /** 已导入音频文件占用的总字节数。 */
  usedBytes(): number {
    let total = 0;
    for (const record of this.records) {
      try {
        const stat = fs.statSync(record.path);
        total += stat.size;
      } catch (err) {
      }
    }
    return total;
  }

  /** 设备存储总容量（字节）；取不到时返回 0。 */
  deviceTotalBytes(): number {
    try {
      return statfs.getTotalSizeSync(this.filesDirPath.length > 0 ? this.filesDirPath : this.root);
    } catch (err) {
      return 0;
    }
  }
}

export const LocalLibrary: LocalLibraryStore = new LocalLibraryStore();
