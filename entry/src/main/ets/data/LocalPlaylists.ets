import { fileIo as fs } from '@kit.CoreFileKit';
import { JArr, JObj, jArr, jInt, jObjAt, jStr, parseJsonArray } from './Json';

/** 本地歌单的一条记录：仅属于当前设备使用者，没有账号/共享/云端字段。 */
export class LocalPlaylistRecord {
  readonly id: number;
  name: string;
  trackIds: number[];
  readonly createdAt: number;
  updatedAt: number;

  constructor(id: number, name: string, trackIds: number[], createdAt: number, updatedAt: number) {
    this.id = id;
    this.name = name;
    this.trackIds = trackIds;
    this.createdAt = createdAt;
    this.updatedAt = updatedAt;
  }
}

interface LocalPlaylistJson {
  id: number;
  name: string;
  trackIds: number[];
  createdAt: number;
  updatedAt: number;
}

/**
 * 本地歌单存储：由「本地音乐」插件独占使用，落盘在 filesDir/local_music/playlists.json。
 * 只保存歌单名与本地曲库 ID 的顺序，不复制音频、不做账号管理。
 */
@ObservedV2
export class LocalPlaylistsStore {
  private indexFile: string = '';
  private items: LocalPlaylistRecord[] = [];
  private ready: boolean = false;
  /** 歌单内容变化时自增，供根页面刷新歌单列表。 */
  @Trace version: number = 0;

  init(context: ESObject): void {
    try {
      const base = context.filesDir as string;
      if (base === undefined || base === null || base.length === 0) {
        this.ready = false;
        return;
      }
      const root = `${base}/local_music`;
      if (!fs.accessSync(root)) {
        fs.mkdirSync(root);
      }
      this.indexFile = `${root}/playlists.json`;
      this.load();
      this.ready = true;
    } catch (err) {
      this.ready = false;
    }
  }

  isReady(): boolean {
    return this.ready;
  }

  all(): LocalPlaylistRecord[] {
    return this.items;
  }

  find(id: number): LocalPlaylistRecord | undefined {
    for (const item of this.items) {
      if (item.id === id) {
        return item;
      }
    }
    return undefined;
  }

  private load(): void {
    this.items = [];
    try {
      if (!fs.accessSync(this.indexFile)) {
        return;
      }
      const items: JArr | null = parseJsonArray(fs.readTextSync(this.indexFile));
      if (items === null) {
        return;
      }
      for (let i = 0; i < items.length; i++) {
        const item: JObj | null = jObjAt(items, i);
        if (item === null) {
          continue;
        }
        const id = jInt(item, 'id', 0);
        const name = jStr(item, 'name', '').trim();
        if (id <= 0 || name.length === 0) {
          continue;
        }
        const rawIds = jArr(item, 'trackIds');
        const trackIds: number[] = [];
        for (let k = 0; k < rawIds.length; k++) {
          const v = rawIds[k];
          if (typeof v === 'number' && v > 0 && trackIds.indexOf(v) < 0) {
            trackIds.push(v);
          }
        }
        this.items.push(new LocalPlaylistRecord(id, name, trackIds,
          jInt(item, 'createdAt', 0), jInt(item, 'updatedAt', 0)));
      }
    } catch (err) {
      this.items = [];
    }
  }

  private save(): void {
    try {
      const list: LocalPlaylistJson[] = [];
      for (const item of this.items) {
        list.push({
          id: item.id,
          name: item.name,
          trackIds: item.trackIds,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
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

  private nextId(): number {
    let max = 0;
    for (const item of this.items) {
      if (item.id > max) {
        max = item.id;
      }
    }
    return max + 1;
  }

  private commit(): void {
    this.save();
    this.version = this.version + 1;
  }

  create(name: string): LocalPlaylistRecord {
    const trimmed = name.trim();
    if (trimmed.length === 0) {
      throw new Error('歌单名称不能为空');
    }
    const now = Date.now();
    const record = new LocalPlaylistRecord(this.nextId(), trimmed, [], now, now);
    this.items.push(record);
    this.commit();
    return record;
  }

  rename(id: number, name: string): LocalPlaylistRecord {
    const trimmed = name.trim();
    if (trimmed.length === 0) {
      throw new Error('歌单名称不能为空');
    }
    const record = this.find(id);
    if (record === undefined) {
      throw new Error('未找到该歌单');
    }
    record.name = trimmed;
    record.updatedAt = Date.now();
    this.commit();
    return record;
  }

  delete(id: number): void {
    const idx = this.items.findIndex((item: LocalPlaylistRecord): boolean => item.id === id);
    if (idx < 0) {
      throw new Error('未找到该歌单');
    }
    this.items.splice(idx, 1);
    this.commit();
  }

  /** 按完整 ID 列表重排歌单顺序。 */
  reorder(ids: number[]): void {
    if (ids.length !== this.items.length) {
      return;
    }
    const byId = new Map<number, LocalPlaylistRecord>();
    for (const item of this.items) {
      byId.set(item.id, item);
    }
    const next: LocalPlaylistRecord[] = [];
    for (const id of ids) {
      const item = byId.get(id);
      if (item !== undefined) {
        next.push(item);
      }
    }
    if (next.length !== this.items.length) {
      return;
    }
    this.items = next;
    this.commit();
  }

  addTracks(id: number, trackIds: number[]): void {
    const record = this.find(id);
    if (record === undefined) {
      throw new Error('未找到该歌单');
    }
    let changed = false;
    for (const trackId of trackIds) {
      if (trackId > 0 && record.trackIds.indexOf(trackId) < 0) {
        record.trackIds.push(trackId);
        changed = true;
      }
    }
    if (changed) {
      record.updatedAt = Date.now();
      this.commit();
    }
  }

  removeTracks(id: number, trackIds: number[]): void {
    const record = this.find(id);
    if (record === undefined) {
      throw new Error('未找到该歌单');
    }
    const before = record.trackIds.length;
    record.trackIds = record.trackIds.filter((trackId: number): boolean => trackIds.indexOf(trackId) < 0);
    if (record.trackIds.length !== before) {
      record.updatedAt = Date.now();
      this.commit();
    }
  }

  /** 按完整曲目 ID 列表重排歌单内顺序。 */
  reorderTracks(id: number, trackIds: number[]): void {
    const record = this.find(id);
    if (record === undefined) {
      throw new Error('未找到该歌单');
    }
    if (trackIds.length !== record.trackIds.length) {
      return;
    }
    const existing = new Set<number>(record.trackIds);
    for (const trackId of trackIds) {
      if (!existing.has(trackId)) {
        return;
      }
    }
    record.trackIds = trackIds.slice();
    record.updatedAt = Date.now();
    this.commit();
  }

  /** 删除本地歌曲时同步清理歌单引用，避免留下无法播放的幽灵曲目。 */
  pruneTracks(ids: number[]): void {
    if (ids.length === 0) {
      return;
    }
    let changed = false;
    for (const item of this.items) {
      const before = item.trackIds.length;
      item.trackIds = item.trackIds.filter((trackId: number): boolean => ids.indexOf(trackId) < 0);
      if (item.trackIds.length !== before) {
        item.updatedAt = Date.now();
        changed = true;
      }
    }
    if (changed) {
      this.commit();
    }
  }

  /** 一键清空本地曲库时清空所有歌单曲目，但保留歌单本身。 */
  clearTracks(): void {
    let changed = false;
    for (const item of this.items) {
      if (item.trackIds.length > 0) {
        item.trackIds = [];
        item.updatedAt = Date.now();
        changed = true;
      }
    }
    if (changed) {
      this.commit();
    }
  }
}

export const LocalPlaylists: LocalPlaylistsStore = new LocalPlaylistsStore();
