import { Album, ArtistRef } from './Models';
import { LocalTrackRecord } from './LocalLibrary';

/**
 * 本地曲库的「专辑 / 艺人」聚合表。
 * 完全由导入时解析出的元数据推导，只读、不落库、不提供用户编辑入口；
 * 同一首歌的艺人/专辑标题决定稳定 ID，因此协议切换或重启后仍可跳转。
 */

export class LocalAlbumGroup {
  readonly id: number;
  readonly title: string;
  readonly artistId: number;
  readonly artistName: string;
  readonly artists: ArtistRef[];
  readonly tracks: LocalTrackRecord[];
  coverUrl: string;
  year: number | null;
  tags: string[];
  addedAt: number;

  constructor(id: number, title: string, artistId: number, artistName: string,
    artists: ArtistRef[], coverUrl: string, year: number | null, tags: string[], addedAt: number) {
    this.id = id;
    this.title = title;
    this.artistId = artistId;
    this.artistName = artistName;
    this.artists = artists;
    this.tracks = [];
    this.coverUrl = coverUrl;
    this.year = year;
    this.tags = tags;
    this.addedAt = addedAt;
  }

  toAlbum(): Album {
    return new Album(this.id, this.artistId, this.title, this.coverUrl, this.artistName,
      'album', this.year !== null ? String(this.year) : '', this.year, null,
      this.tracks.length, '', this.tags.slice(), this.artists.slice());
  }
}

export class LocalArtistGroup {
  readonly id: number;
  readonly name: string;
  readonly tracks: LocalTrackRecord[];
  readonly albumGroups: LocalAlbumGroup[];
  coverUrl: string;

  constructor(id: number, name: string) {
    this.id = id;
    this.name = name;
    this.tracks = [];
    this.albumGroups = [];
    this.coverUrl = '';
  }

  toAlbums(): Album[] {
    const seen: Set<number> = new Set<number>();
    const list: Album[] = [];
    for (const group of this.albumGroups) {
      if (seen.has(group.id)) {
        continue;
      }
      seen.add(group.id);
      list.push(group.toAlbum());
    }
    return list;
  }
}

export class LocalCatalogData {
  readonly albums: LocalAlbumGroup[];
  readonly artists: LocalArtistGroup[];
  readonly albumByKey: Map<string, LocalAlbumGroup>;
  readonly albumById: Map<number, LocalAlbumGroup>;
  readonly artistByKey: Map<string, LocalArtistGroup>;
  readonly artistById: Map<number, LocalArtistGroup>;

  constructor(albums: LocalAlbumGroup[], artists: LocalArtistGroup[],
    albumByKey: Map<string, LocalAlbumGroup>, albumById: Map<number, LocalAlbumGroup>,
    artistByKey: Map<string, LocalArtistGroup>, artistById: Map<number, LocalArtistGroup>) {
    this.albums = albums;
    this.artists = artists;
    this.albumByKey = albumByKey;
    this.albumById = albumById;
    this.artistByKey = artistByKey;
    this.artistById = artistById;
  }
}

/** 稳定正整数 ID：仅用于本地聚合页跳转，不依赖数据库自增。 */
export function localTagId(prefix: string, raw: string): number {
  let hash = 5381;
  const input = `${prefix}${raw.toLowerCase()}`;
  for (let i = 0; i < input.length; i++) {
    hash = ((hash * 33) ^ input.charCodeAt(i)) >>> 0;
  }
  return (hash % 2000000000) + 1;
}

/** 拆分多艺人标签（常见分隔符）；空串返回空数组。 */
export function splitLocalArtists(raw: string): string[] {
  const parts = raw.split(/[\/;；、,，]/);
  const out: string[] = [];
  for (const part of parts) {
    const name = part.trim();
    if (name.length > 0 && out.indexOf(name) < 0) {
      out.push(name);
    }
  }
  return out;
}

export function localArtistRefs(record: LocalTrackRecord): ArtistRef[] {
  let names = splitLocalArtists(record.artist);
  if (names.length === 0) {
    names = splitLocalArtists(record.meta.albumArtist);
  }
  const out: ArtistRef[] = [];
  for (const name of names) {
    out.push(new ArtistRef(localTagId('artist:', name), name));
  }
  return out;
}

export function localAlbumTitleOf(record: LocalTrackRecord): string {
  return record.album.length > 0 ? record.album : '未知专辑';
}

export function localAlbumKeyOf(record: LocalTrackRecord): string {
  const refs = localArtistRefs(record);
  const primary = refs.length > 0 ? refs[0].name : '';
  return `${localAlbumTitleOf(record).toLowerCase()}|${primary.toLowerCase()}`;
}

function parseYear(raw: string): number | null {
  const match = raw.match(/\d{4}/);
  if (match === null) {
    return null;
  }
  const year = Number(match[0]);
  return !isNaN(year) && year > 0 ? year : null;
}

/** 从当前本地曲库记录构建专辑与艺人索引。 */
export function buildLocalCatalog(records: LocalTrackRecord[]): LocalCatalogData {
  const albumByKey: Map<string, LocalAlbumGroup> = new Map<string, LocalAlbumGroup>();
  const albumById: Map<number, LocalAlbumGroup> = new Map<number, LocalAlbumGroup>();
  const artistByKey: Map<string, LocalArtistGroup> = new Map<string, LocalArtistGroup>();
  const artistById: Map<number, LocalArtistGroup> = new Map<number, LocalArtistGroup>();

  for (const record of records) {
    const title = localAlbumTitleOf(record);
    const refs = localArtistRefs(record);
    const primaryId = refs.length > 0 ? refs[0].id : 0;
    const primaryName = refs.length > 0 ? refs[0].name : '';
    const key = `${title.toLowerCase()}|${primaryName.toLowerCase()}`;
    let album = albumByKey.get(key);
    if (album === undefined) {
      album = new LocalAlbumGroup(localTagId('album:', key), title, primaryId, primaryName,
        refs, '', parseYear(record.meta.year),
        record.meta.genre.length > 0 ? [record.meta.genre] : [], record.addedAt);
      albumByKey.set(key, album);
      albumById.set(album.id, album);
    }
    album.tracks.push(record);
    if (album.coverUrl.length === 0 && record.coverPath.length > 0) {
      album.coverUrl = record.coverPath;
    }
    if (album.year === null && record.meta.year.length > 0) {
      album.year = parseYear(record.meta.year);
    }
    if (record.meta.genre.length > 0 && album.tags.indexOf(record.meta.genre) < 0) {
      album.tags.push(record.meta.genre);
    }
    if (record.addedAt > album.addedAt) {
      album.addedAt = record.addedAt;
    }

    for (const ref of refs) {
      const artistKey = ref.name.toLowerCase();
      let artist = artistByKey.get(artistKey);
      if (artist === undefined) {
        artist = new LocalArtistGroup(ref.id, ref.name);
        artistByKey.set(artistKey, artist);
        artistById.set(artist.id, artist);
      }
      artist.tracks.push(record);
      if (artist.coverUrl.length === 0 && record.coverPath.length > 0) {
        artist.coverUrl = record.coverPath;
      }
      if (artist.albumGroups.indexOf(album) < 0) {
        artist.albumGroups.push(album);
      }
    }
  }

  const albums = Array.from(albumByKey.values()).sort((a: LocalAlbumGroup, b: LocalAlbumGroup): number =>
    b.addedAt - a.addedAt || a.title.localeCompare(b.title));
  const artists = Array.from(artistByKey.values()).sort((a: LocalArtistGroup, b: LocalArtistGroup): number =>
    b.tracks.length - a.tracks.length || a.name.localeCompare(b.name));
  return new LocalCatalogData(albums, artists, albumByKey, albumById, artistByKey, artistById);
}
